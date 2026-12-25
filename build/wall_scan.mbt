// Whether a plate can sit flat on a body's face, and what a bolt hole square to that face would pass
// through: rays along the face's inward normal through points of its plane, and along scan lines the
// places where the answer changes, by bisection. Ported from
// `solidcore/crates/solidcore-ops/src/wall_scan.rs`; the rays are `@boolean.Caster`'s.

///|
/// The most points one query judges.
const MAX_WALL_POINTS : Int32 = 4096

///|
/// The most scan lines one query takes.
const MAX_WALL_LINES : Int32 = 256

///|
/// The most faces one query's mating face has.
const MAX_WALL_FACES : Int32 = 64

///|
/// The deepest a query looks past the face, mm.
const MAX_WALL_REACH : Double = 2000.0

///|
/// The cosine of a 14% slope, `1 / sqrt(1 + 0.14²)`: a wall's far face tilted up to this from the
/// face's plane is still a wall a plate's bolts can pass (taper washers take the slope).
const TAPER_COS : Double = 0.9903417466743302

///|
/// The cosine below which a far face is sloped, not parallel.
const PARALLEL_COS : Double = 0.999999999

///|
/// The cosine below which a hit is a graze: the ray neither enters nor leaves there.
const GRAZE_COS : Double = 1.0e-9

///|
/// The curvature (1/mm) at or below which a face is flat.
const FLAT_CURVATURE : Double = 1.0e-6

///|
/// How closely a scan line's boundaries are bisected, mm: the body's zone tolerance when that is
/// coarser.
const WALL_LINE_TOLERANCE : Double = 0.01

///|
/// The segments each scan line is sampled in before its boundaries are bisected.
const WALL_LINE_SEGMENTS : Int32 = 64

///|
/// The most bisection steps per boundary.
const WALL_BISECTIONS : Int32 = 64

///|
/// The most boundaries looked for between two samples of a scan line.
const WALL_BOUNDARIES : Int32 = 8

///|
/// The most hits one ray reads.
const MAX_WALL_HITS : Int32 = 256

///|
/// The rays across the face's box, each way, that look for its back faces.
const BACK_GRID : Int32 = 12

///|
/// What a wall scan is asked: points and lines in the plane of the body's mating face.
priv struct WallQuery {
  /// The mating face: one face, or coplanar faces of the body.
  faces : Array[Int32]
  /// A point on the face's plane: the plane's coordinates start there.
  origin : @values.Vec3
  /// Unit, in the face's plane; `x × y` points into the member.
  x : @values.Vec3
  y : @values.Vec3
  /// The member's axis: the tube test runs in the plane square to it.
  section_axis : @values.Vec3
  /// How deep to look past the face, and how far in front of it material counts as proud, mm.
  reach : Double
  front : Double
  points : Array[@values.Vec2]
  lines : Array[(@values.Vec2, @values.Vec2)]
}

///|
/// What a ray through one point of the plane meets.
#derive(Eq)
priv enum WallVerdict {
  /// It enters by the face and passes one wall (or, for a tube, a wall, the enclosed hollow and one
  /// more wall), whose far faces are parallel to the plane within a 14% slope.
  Flat
  /// It enters by a concave curved face: a root radius.
  RootRadius
  /// It enters by a convex curved face: a corner radius.
  CornerRadius
  /// It enters by the face, but the material goes on past the wall's back face, or ends on a face that
  /// is not parallel to the plane within a 14% slope.
  Behind
  /// It misses the face, outside its outer boundary.
  Off
  /// It misses the face inside its outer boundary: one of its holes.
  Open
  /// Material stands in front of the plane, within `front`.
  Proud
}

///|
/// Where a scan line's verdict starts: 0 at the line's first point and 1 at its second.
priv struct WallRun {
  from : Double
  verdict : WallVerdict
}

///|
/// What a wall scan found.
priv struct WallScan {
  /// The first wall's thickness at the plane's origin; 0 when the face has no back face.
  thickness : Double
  /// A second wall across an enclosed hollow: the member is a tube.
  tube : Bool
  /// The back face nearest the origin slopes (up to 14%): taper washers.
  taper : Bool
  points : Array[WallVerdict]
  /// Per point, how deep a flat ray leaves the member, mm from the plane; 0 for any other verdict.
  exits : Array[Double]
  /// One list per line, its runs in order along it.
  lines : Array[Array[WallRun]]
}

///|
/// A back face: a planar face facing `z` within a 14% slope, behind the face and overlapping it.
priv struct WallBack {
  face : Int32
  point : @values.Vec3
  normal : @values.Vec3
  cos : Double
}

///|
/// Where a ray enters or leaves the body's material.
priv struct WallCrossing {
  face : Int32
  point : @values.Vec3
  distance : Double
  entering : Bool
  normal : @values.Vec3
  cos : Double
}

///|
/// One ray's verdict, whether it crossed a tube's hollow, and for a flat one how deep it leaves.
priv struct WallColumn {
  verdict : WallVerdict
  tube : Bool
  exit : Double
}

///|
fn WallColumn::only(verdict : WallVerdict) -> WallColumn {
  { verdict, tube: false, exit: 0.0, }
}

///|
/// The face's frame and the query's numbers, checked.
priv struct WallFrame {
  body : @boolean.Caster
  faces : Array[Int32]
  origin : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  /// Into the member.
  z : @values.Vec3
  /// Across the member's section, square to `z`: `None` when the member's axis runs along `z`.
  w : @values.Vec3?
  front : Double
  /// How far along a ray the scan reads hits.
  far : Double
  tol : Double
  mut backs : Array[WallBack]
  /// The face is a plane and the query's plane is its plane.
  mut outline : Bool
  /// The faces met so far: a planar one's outward normal, `None` for a curved one.
  mut planes : Map[Int32, @values.Vec3?]
  /// Whether the space between a wall's back face and the next face entered is enclosed.
  hollows : Map[(Int32, Int32), Bool]
}

///|
fn wall_middle(a : Double, b : Double) -> Double {
  a + (b - a) / 2.0
}

///|
fn wall_failure(e : @boolean.BooleanError) -> Failure {
  match e {
    NotCovered(why) => NotCovered(why)
    _ => NotCovered("scanning the wall behind a plate (\{e.message()})")
  }
}

///|
/// What a ray along the hole axis meets at `q`'s points and along its lines (`wall_scan`). `None` for
/// a query the original refuses: a number not finite, a face the body doesn't have, `x` and `y` along
/// one line, or more than a limit allows.
fn wall_scan(
  brep : @brep.Brep,
  q : WallQuery,
  tol : Double,
) -> WallScan? raise Failure {
  let finite = (v : @values.Vec2) => v.x.is_finite() && v.y.is_finite()
  if !(q.origin.is_finite() &&
    q.x.is_finite() &&
    q.y.is_finite() &&
    q.section_axis.is_finite() &&
    q.points.iter().all(finite) &&
    q.lines.iter().all(l => finite(l.0) && finite(l.1)) &&
    q.reach > 0.0 &&
    q.reach <= MAX_WALL_REACH &&
    q.front >= 0.0 &&
    q.front <= MAX_WALL_REACH &&
    q.points.length() <= MAX_WALL_POINTS &&
    q.lines.length() <= MAX_WALL_LINES &&
    !q.faces.is_empty() &&
    q.faces.length() <= MAX_WALL_FACES &&
    q.faces.iter().all(i => i >= 0 && i < brep.faces.length())) {
    return None
  }
  guard q.x.cross(q.y).normalized() is Some(z) else { return None }
  let f : WallFrame = {
    body: @boolean.Caster::new(brep) catch {
      e => raise wall_failure(e)
    },
    faces: q.faces,
    origin: q.origin,
    x: q.x,
    y: q.y,
    z,
    w: q.section_axis.cross(z).normalized(),
    front: q.front,
    far: q.front + q.reach,
    tol,
    backs: [],
    outline: false,
    planes: Map([]),
    hollows: Map([]),
  }
  Some(f.scan(q)) catch {
    e => raise wall_failure(e)
  }
}

///|
fn WallFrame::scan(
  self : WallFrame,
  q : WallQuery,
) -> WallScan raise @boolean.BooleanError {
  self.find_backs()
  // the faces the back faces' rays met: where every line starts from
  let met = self.planes.copy()
  let (thickness, taper) = match self.nearest_back(self.origin) {
    Some((d, b)) => (d, b.cos < PARALLEL_COS)
    None => (0.0, false)
  }
  let mut tube = false
  let points = []
  let exits = []
  for at in q.points {
    let c = self.column(at)
    tube = tube || c.tube
    points.push(c.verdict)
    exits.push(c.exit)
  }
  let lines = []
  for line in q.lines {
    // each line its own: what the points or the lines before it met decides nothing of it
    self.planes = met.copy()
    self.hollows.clear()
    let (runs, through) = self.runs(line)
    tube = tube || through
    lines.push(runs)
  }
  { thickness, tube, taper, points, exits, lines, }
}

///|
/// The plane's point at `at`.
fn WallFrame::on(self : WallFrame, at : @values.Vec2) -> @values.Vec3 {
  self.origin + self.x.scale(at.x) + self.y.scale(at.y)
}

///|
/// A box's extent along `d` from the plane's origin.
fn WallFrame::span(
  self : WallFrame,
  box : (@values.Vec3, @values.Vec3),
  d : @values.Vec3,
) -> (Double, Double) {
  let (lo, hi) = box
  let mut a = @double.infinity
  let mut z = @double.neg_infinity
  for x in [lo.x, hi.x] {
    for y in [lo.y, hi.y] {
      for w in [lo.z, hi.z] {
        let t = (@values.vec3(x, y, w) - self.origin).dot(d)
        a = fmin(a, t)
        z = fmax(z, t)
      }
    }
  }
  (a, z)
}

///|
/// The face's back faces, found by a grid of rays across the box of each of its faces (`backs`).
fn WallFrame::find_backs(self : WallFrame) -> Unit raise @boolean.BooleanError {
  let out : Array[WallBack] = []
  let mut flat = true
  for i in self.faces {
    flat = flat && self.body.flat(i)
  }
  let mut level = flat
  let mut entered = false
  // each face's own box, so a narrow face beside a wide gap (a flange toe) is not missed
  for face in self.faces {
    let box = self.body.face_box(face)
    let sx = self.span(box, self.x)
    let sy = self.span(box, self.y)
    let along = (s : (Double, Double), i : Int32) => {
      s.0 +
      (s.1 - s.0) * ((2 * i + 1).to_double() / (2 * BACK_GRID).to_double())
    }
    for i in 0..<BACK_GRID {
      for j in 0..<BACK_GRID {
        let on = self.on(@values.vec2(along(sx, i), along(sy, j)))
        let hits = self.crossings(on + self.z.scale(-self.front))
        guard hits.get(0) is Some(entry) &&
          entry.entering &&
          self.faces.contains(entry.face) else {
          continue
        }
        entered = true
        level = level && (entry.distance - self.front).abs() <= self.tol
        for c in hits[1:] {
          if !c.entering &&
            c.cos >= TAPER_COS &&
            c.distance - self.front > self.tol &&
            !out.iter().any(b => b.face == c.face) &&
            self.flat(c) {
            out.push({
              face: c.face,
              point: c.point,
              normal: c.normal,
              cos: c.cos,
            })
          }
        }
      }
    }
  }
  self.outline = level && entered
  self.backs = out
}

///|
/// The back face nearest the plane at `on`, along `z`, with its distance there.
fn WallFrame::nearest_back(
  self : WallFrame,
  on : @values.Vec3,
) -> (Double, WallBack)? {
  let mut best = None
  for b in self.backs {
    let c = self.z.dot(b.normal)
    if c == 0.0 {
      continue
    }
    let d = (b.point - on).dot(b.normal) / c
    if !(d > self.tol) {
      continue
    }
    match best {
      Some((least, _)) if least <= d => ()
      _ => best = Some((d, b))
    }
  }
  best
}

///|
/// The ray along `z` through plane point `at`, from `front` in front of the plane (`column`).
fn WallFrame::column(
  self : WallFrame,
  at : @values.Vec2,
) -> WallColumn raise @boolean.BooleanError {
  let on = self.on(at)
  let start = on + self.z.scale(-self.front)
  let hits = self.crossings(start)
  guard hits.get(0) is Some(first) else { return self.open_or_off(on, None) }
  if !first.entering {
    return WallColumn::only(Proud)
  }
  let depth = first.distance - self.front
  // in front of the plane only a root radius rises out of the face (anything else standing there, a
  // round bar or a lug, is proud); behind it only a corner radius falls away
  if depth < -self.tol {
    return WallColumn::only(
      if self.bend(first, depth) is Some(RootRadius) {
        RootRadius
      } else {
        Proud
      },
    )
  }
  if depth > self.tol {
    return if self.bend(first, depth) is Some(CornerRadius) {
      WallColumn::only(CornerRadius)
    } else {
      self.open_or_off(on, Some(depth))
    }
  }
  let mut on_face = self.faces.contains(first.face)
  for i in self.faces {
    on_face = on_face || self.body.on_face(i, on, self.tol)
  }
  if !on_face {
    return WallColumn::only(self.bend(first, depth).unwrap_or(Off))
  }
  self.wall(on, start, hits)
}

///|
/// The wall entered at `on` by the first of `hits`: flat when its material ends on the nearest back
/// face there.
fn WallFrame::wall(
  self : WallFrame,
  on : @values.Vec3,
  start : @values.Vec3,
  hits : Array[WallCrossing],
) -> WallColumn raise @boolean.BooleanError {
  let behind = WallColumn::only(Behind)
  guard hits.get(1) is Some(exit) else { return behind }
  if exit.cos < TAPER_COS || !self.flat(exit) {
    return behind
  }
  guard self.nearest_back(on) is Some((depth, _)) else { return behind }
  if exit.distance - self.front > depth + self.tol {
    return behind
  }
  let open : WallColumn = {
    verdict: Flat,
    tube: false,
    exit: exit.distance - self.front,
  }
  guard hits.get(2) is Some(next) else { return open }
  // the hollow between one pair of faces is tested once for the points and once a line
  let pair = (exit.face, next.face)
  let enclosed = match self.hollows.get(pair) {
    Some(e) => e
    None => {
      let e = self.enclosed(
        start + self.z.scale(wall_middle(exit.distance, next.distance)),
      )
      self.hollows[pair] = e
      e
    }
  }
  if !enclosed {
    return open
  }
  // a tube: the far wall the same way, entered and left by faces parallel to the plane
  guard hits.get(3) is Some(far) else { return behind }
  if next.cos > -TAPER_COS ||
    far.cos < TAPER_COS ||
    !self.flat(next) ||
    !self.flat(far) {
    return behind
  }
  { verdict: Flat, tube: true, exit: far.distance - self.front, }
}

///|
/// Where the ray from `from` along `z` enters and leaves the material within `far`, nearest first; a
/// graze, or a hit that neither enters from outside nor leaves from inside, is passed over.
fn WallFrame::crossings(
  self : WallFrame,
  from : @values.Vec3,
) -> Array[WallCrossing] raise @boolean.BooleanError {
  let hits = self.body
    .hits(from, self.z)
    .filter(h => h.distance >= 0.0 && h.distance <= self.far)
  let order = Array::makei(hits.length(), i => i)
  order.sort_by((a, b) => {
    let c = hits[a].distance.compare(hits[b].distance)
    if c != 0 {
      c
    } else {
      a.compare(b)
    }
  })
  let out : Array[WallCrossing] = []
  for k, i in order {
    if k >= MAX_WALL_HITS {
      break
    }
    let h = hits[i]
    let normal = self.outward(h.face, h.point)
    let cos = normal.dot(self.z)
    let inside = out.last() is Some({ entering: true, .. })
    let entering = cos < -GRAZE_COS
    let leaving = cos > GRAZE_COS
    // the first crossing may leave: the ray started in the material
    if (entering && !inside) || (leaving && (inside || out.is_empty())) {
      out.push({
        face: h.face,
        point: h.point,
        distance: h.distance,
        entering,
        normal,
        cos,
      })
    }
  }
  out
}

///|
/// The outward normal of `face` at `at`: a planar face's asked once a scan.
fn WallFrame::outward(
  self : WallFrame,
  face : Int32,
  at : @values.Vec3,
) -> @values.Vec3 raise @boolean.BooleanError {
  if self.planes.get(face) is Some(Some(n)) {
    return n
  }
  let n = self.body.outward(face, at)
  if !self.planes.contains(face) {
    self.planes[face] = if self.body.flat(face) { Some(n) } else { None }
  }
  n
}

///|
/// Whether the face the ray crosses at `c` is flat there.
fn WallFrame::flat(
  self : WallFrame,
  c : WallCrossing,
) -> Bool raise @boolean.BooleanError {
  if self.planes.get(c.face) is Some(Some(_)) {
    return true
  }
  match self.body.curvatures(c.face, c.point) {
    Some((k1, k2)) => k1.abs() <= FLAT_CURVATURE && k2.abs() <= FLAT_CURVATURE
    None => raise NotCovered("the wall behind a plate with a free-form face")
  }
}

///|
/// A radius entered at `c`, `depth` from the plane: concave a root radius, convex a corner radius;
/// `None` for a flat face, or one farther from the plane than its own radius.
fn WallFrame::bend(
  self : WallFrame,
  c : WallCrossing,
  depth : Double,
) -> WallVerdict? raise @boolean.BooleanError {
  if self.planes.get(c.face) is Some(Some(_)) {
    return None
  }
  guard self.body.curvatures(c.face, c.point) is Some((k1, k2)) else {
    raise NotCovered("the wall behind a plate with a free-form face")
  }
  let (verdict, k) = if k2 < -FLAT_CURVATURE {
    (WallVerdict::RootRadius, k2.abs())
  } else if k1 > FLAT_CURVATURE {
    (CornerRadius, k1)
  } else {
    return None
  }
  if depth.abs() * k <= 1.0 + 1.0e-9 {
    Some(verdict)
  } else {
    None
  }
}

///|
/// A point the ray misses the face at: in one of the face's holes when it lies inside the outer loop of
/// one of its faces, else off the face. When the query's plane is not the face's, in one of its holes
/// when rays along the plane, halfway through the wall there, meet the body every way (`open_or_off`).
fn WallFrame::open_or_off(
  self : WallFrame,
  on : @values.Vec3,
  entry : Double?,
) -> WallColumn raise @boolean.BooleanError {
  if self.outline {
    for face in self.faces {
      if self.body.within_outline(face, on, self.tol) {
        return WallColumn::only(Open)
      }
    }
    return WallColumn::only(Off)
  }
  let wall = match self.nearest_back(on) {
    Some((d, _)) => wall_middle(0.0, d)
    None => 10.0 * self.tol
  }
  let depth = match entry {
    Some(e) => fmin(wall, wall_middle(0.0, e))
    None => wall
  }
  let behind = on + self.z.scale(depth)
  for d in [self.x, -self.x, self.y, -self.y] {
    if !self.body.hits(behind, d).iter().any(h => h.distance > 0.0) {
      return WallColumn::only(Off)
    }
  }
  WallColumn::only(Open)
}

///|
/// Whether the space at `at` is enclosed by the body in the member's section plane: rays across it,
/// along `z`, along `w` and between them, all meet the body.
fn WallFrame::enclosed(
  self : WallFrame,
  at : @values.Vec3,
) -> Bool raise @boolean.BooleanError {
  guard self.w is Some(w) else { return false }
  for
    way in [
      (0.0, 1.0),
      (0.0, -1.0),
      (1.0, 1.0),
      (1.0, -1.0),
      (-1.0, 1.0),
      (-1.0, -1.0),
    ] {
    let (s, t) = way
    guard (self.z.scale(s) + w.scale(t)).normalized() is Some(d) else {
      return false
    }
    if !self.body.hits(at, d).iter().any(h => h.distance > 0.0) {
      return false
    }
  }
  true
}

///|
/// The runs along a line, sampled and each change between neighbouring samples bisected, and whether a
/// sample crossed a tube's hollow (`runs`).
fn WallFrame::runs(
  self : WallFrame,
  line : (@values.Vec2, @values.Vec2),
) -> (Array[WallRun], Bool) raise @boolean.BooleanError {
  let (a, b) = line
  let length = self.on(a).dist(self.on(b))
  let bracket = fmax(WALL_LINE_TOLERANCE, self.tol)
  let lerp = (s : Double) => {
    @values.vec2(a.x + (b.x - a.x) * s, a.y + (b.y - a.y) * s)
  }
  let first = self.column(a)
  let mut tube = first.tube
  let mut from = 0.0
  let mut now = first.verdict
  let out : Array[WallRun] = [{ from: 0.0, verdict: now, }]
  for i in 1..<=WALL_LINE_SEGMENTS {
    let to = i.to_double() / WALL_LINE_SEGMENTS.to_double()
    let sample = self.column(lerp(to))
    tube = tube || sample.tube
    let next = sample.verdict
    for _ in 0..<WALL_BOUNDARIES {
      if now == next {
        break
      }
      let mut lo = from
      let mut hi = to
      let mut after = next
      for _ in 0..<WALL_BISECTIONS {
        if !((hi - lo) * length > bracket) {
          break
        }
        let mid = wall_middle(lo, hi)
        let v = self.column(lerp(mid)).verdict
        if v == now {
          lo = mid
        } else {
          hi = mid
          after = v
        }
      }
      push_run(out, hi, after, length, self.tol)
      from = hi
      now = after
    }
    from = to
    now = next
  }
  (out, tube)
}

///|
/// `out` with a run of `verdict` from `from`: a run before it narrower than ten zone tolerances takes
/// `verdict` instead, and a run repeating the one before it is folded into that one (`push_run`).
fn push_run(
  out : Array[WallRun],
  from : Double,
  verdict : WallVerdict,
  length : Double,
  tol : Double,
) -> Unit {
  match out.last() {
    Some(last) if !((from - last.from) * length > 10.0 * tol) =>
      out[out.length() - 1] = { from: last.from, verdict, }
    _ => out.push({ from, verdict, })
  }
  let n = out.length()
  if n >= 2 && out[n - 2].verdict == verdict {
    out.pop() |> ignore
  }
}
