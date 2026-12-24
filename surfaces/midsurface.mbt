// Midsurface of flat walls: crates/doc/src/midsurface.rs (`pair_of`, `make_sheets`,
// `join_flat`, `surface_bodies`) with the kernel's joints (solidcore-kernel's
// surface/mid_joint.rs, surface/face_pair.rs). By other means here: what two outlines share,
// from solids one unit thick over them (the original has a boolean of plane regions). Not
// covered: drafted, round and free-form walls, outlines with other curves than arcs, bores at a
// slant. The original also reports the faces in no pair; this doesn't.

///|
/// What to look for and build (`Options` and `Build`).
pub(all) struct MidSpec {
  min_thickness : Double
  max_thickness : Double
  carry_holes : Bool
  /// Holes no larger across than this are filled over; 0 keeps all.
  suppress_holes_below : Double
  stitch : Bool
}

///|
/// The kernel's zone tolerance (mm) and the sine of its angular tolerance, half a degree.
const ZONE : Double = 1.0e-5

///|
let ang_sine : Double = @det.sin(0.5 * PI / 180.0)

///|
priv struct Flat {
  plane : @values.Plane
  /// Out of the material.
  out : @values.Vec3
  region : @values.Region2
}

///|
/// A pair of parallel faces across material.
priv struct Wall2 {
  faces : (Int32, Int32)
  /// A point halfway, and the way to the first face.
  mid : (@values.Vec3, @values.Vec3)
  frame : @values.Plane
  shared : Array[@values.Region2]
  filled_over : Double
  notes : Array[String]
}

///|
priv struct Sheet2 {
  pair : Int32
  mut corners : Array[@values.Vec3]
  /// The corners before any joint.
  before : Array[@values.Vec3]
  outline : @values.Loop2
  curved : Bool
  mut collapsed : Bool
  frame : @values.Plane
  holes : Array[@values.Loop2]
  notes : Array[String]
  mut by_joint : Bool
}

///|
priv struct Line3 {
  point : @values.Vec3
  way : @values.Vec3
}

///|
fn in_plane(p : @values.Plane, q : @values.Vec3) -> @values.Vec2 {
  v2((q - p.origin).dot(p.x), (q - p.origin).dot(p.y))
}

///|
fn from_plane(p : @values.Plane, q : @values.Vec2) -> @values.Vec3 {
  p.origin + p.x.scale(q.x) + p.y.scale(q.y)
}

///|
/// The signed area inside a loop of lines and arcs.
fn loop_area(l : @values.Loop2) -> Double {
  let mut sum = 0.0
  for s in l.segs {
    let a = s.start()
    let b = s.end()
    sum += (a.x * b.y - a.y * b.x) / 2.0
    if s is Arc(radius~, sweep~, ..) {
      sum += radius * radius * (sweep - @det.sin(sweep)) / 2.0
    }
  }
  sum
}

///|
fn area_of(rs : Array[@values.Region2]) -> Double {
  let mut sum = 0.0
  for r in rs {
    sum += loop_area(r.outer).abs()
    for h in r.holes {
      sum -= loop_area(h).abs()
    }
  }
  sum
}

///|
/// The face's outline seen on `plane`, one parallel to it.
fn Net::region_on(
  self : Net,
  f : NFace,
  plane : @values.Plane,
) -> @values.Region2 raise SurfacesError {
  let n = plane.x.cross(plane.y)
  let loops = f.loops.map(l => {
    let segs = l.map(u => {
      let e = at(self.edges, u.edge)
      let form = e.form()
      let s : @values.Seg2 = match e.curve {
        Line(..) =>
          Line(
            a=in_plane(plane, at(self.vertices, e.ends.0).point),
            b=in_plane(plane, at(self.vertices, e.ends.1).point),
          )
        _ =>
          match form.round() {
            Some((frame, radius)) => {
              let up = frame.x_axis.cross(frame.y_axis).dot(n)
              if up.abs() < 1.0 - 1.0e-9 {
                raise NotCovered("an outline leaning off its plane")
              }
              let start = @det.atan2(
                frame.x_axis.dot(plane.y),
                frame.x_axis.dot(plane.x),
              )
              let turn = if e.ends.0 == e.ends.1 {
                @values.TAU
              } else {
                let d = at(self.vertices, e.ends.1).point - frame.origin
                let t = @det.atan2(d.dot(frame.y_axis), d.dot(frame.x_axis))
                if t <= 0.0 {
                  t + @values.TAU
                } else {
                  t
                }
              }
              Arc(
                center=in_plane(plane, frame.origin),
                radius~,
                start~,
                sweep=if up > 0.0 { turn } else { -turn },
              )
            }
            None => raise NotCovered("a wall whose outline has free curves")
          }
      }
      if u.forward {
        s
      } else {
        s.turned_back()
      }
    })
    // the original draws a whole circle as two halves
    let segs = match segs {
      [Arc(center~, radius~, start~, sweep~)] => {
        let half = sweep / 2.0
        [
          @values.Seg2::Arc(center~, radius~, start~, sweep=half),
          Arc(center~, radius~, start=start + half, sweep=half),
        ]
      }
      segs => segs
    }
    ({ segs, } : @values.Loop2)
  })
  let mut big = 0
  for i, l in loops {
    if loop_area(l).abs() > loop_area(at(loops, big)).abs() {
      big = i
    }
  }
  let turned = (l : @values.Loop2, left : Bool) => {
    if (loop_area(l) > 0.0) == left {
      l
    } else {
      l.run_back()
    }
  }
  let holes = []
  for i, l in loops {
    if i != big {
      holes.push(turned(l, false))
    }
  }
  { outer: turned(at(loops, big), true), holes, }
}

///|
fn outline_why(e : @extrude.ExtrudeError) -> String {
  match e {
    Invalid(s) | Failed(s) => s
  }
}

///|
/// The parts of the plane in both `a` and `b`, or in `a` and not `b`.
fn regions_of(
  a : Array[@values.Region2],
  b : Array[@values.Region2],
  op : @boolean.Op,
  slack : Double,
) -> Array[@values.Region2] raise SurfacesError {
  let solid = (r : @values.Region2) => {
    @extrude.extrude_region(@values.plane_xy, r, 0.0, 1.0).brep catch {
      e => raise NotCovered("comparing two outlines: \{outline_why(e)}")
    }
  }
  let run = (x : @brep.Brep, y : @brep.Brep, op : @boolean.Op) => {
    let r = @boolean.boolean(x, y, op) catch {
      e => raise NotCovered("comparing two outlines: \{e.message()}")
    }
    r.body
  }
  let caps = (body : @brep.Brep) => {
    let net = Net::new(0.0)
    net.add(body, i => Some(same_face(0, i, Kept))) |> ignore
    let out = []
    for f in net.faces {
      guard f.surface is Plane(origin~, u_axis~, v_axis~) else { continue }
      let n = unit_of(u_axis.cross(v_axis))
      if n.z.abs() > 0.5 && origin.z.abs() < 0.5 {
        out.push(net.region_on(f, @values.plane_xy))
      }
    }
    out
  }
  let out = []
  for r in a {
    match op {
      Intersection =>
        for s in b {
          if run(solid(r), solid(s), op) is Some(m) {
            out.append(caps(m))
          }
        }
      _ => {
        let mut left = Some(solid(r))
        for s in b {
          if left is Some(m) {
            left = run(m, solid(s), op)
          }
        }
        if left is Some(m) {
          out.append(caps(m))
        }
      }
    }
  }
  canonical_regions(out, slack)
}

///|
/// A point's place in the canonical order: its cell on a grid of `tol`, then itself.
fn point_key(p : @values.Vec2, tol : Double) -> Array[Double] {
  let cell = (c : Double) => {
    let r = (c / tol).abs()
    let r = (r + 0.5).floor()
    (if c < 0.0 { -r } else { r }) + 0.0
  }
  [cell(p.x), cell(p.y), p.x, p.y]
}

///|
/// Port of `start_at_smallest_with_data`: the loop from its smallest corner, and its key with
/// the size of its area.
fn from_smallest(
  l : @values.Loop2,
  tol : Double,
) -> (Array[Double], @values.Loop2) {
  let mut best = 0
  let mut key : Array[Double] = []
  for i, s in l.segs {
    let k = point_key(s.start(), tol)
    if i == 0 || k < key {
      best = i
      key = k
    }
  }
  key.push(-loop_area(l).abs())
  (key, { segs: [..l.segs[best:], ..l.segs[:best]], })
}

///|
/// Port of `canonical_with_data`: the regions, their holes and their loops' corners in an order
/// of their own, however they were made.
fn canonical_regions(
  regions : Array[@values.Region2],
  tol : Double,
) -> Array[@values.Region2] {
  let keyed = regions.map(r => {
    let (key, outer) = from_smallest(r.outer, tol)
    let holes = r.holes.map(h => from_smallest(h, tol))
    holes.sort_by((a, b) => a.0.compare(b.0))
    let region : @values.Region2 = { outer, holes: holes.map(h => h.1), }
    (key, region)
  })
  keyed.sort_by((a, b) => a.0.compare(b.0))
  keyed.map(x => x.1)
}

///|
fn contains2(r : @values.Region2, p : @values.Vec2) -> Bool {
  @profile.Region2Geom::contains(r, p)
}

///|
/// Whether `p` lies at least `margin` from each edge of `r`.
fn clear_of_edges(
  r : @values.Region2,
  p : @values.Vec2,
  margin : Double,
) -> Bool {
  let mut near = @double.infinity
  for l in r.loops() {
    for s in l.segs {
      let ends = fmin(p.dist2(s.start()), p.dist2(s.end()))
      let d = match s {
        Line(a~, b~) => {
          let w = b - a
          let t = (p - a).dot2(w) / w.dot2(w)
          if t > 0.0 && t < 1.0 {
            p.dist2(a + w.scale(t))
          } else {
            ends
          }
        }
        // the whole circle: nearer than the arc at most
        Arc(center~, radius~, ..) =>
          fmin((p.dist2(center) - radius).abs(), ends)
        _ => ends
      }
      near = fmin(near, d)
    }
  }
  near >= margin
}

///|
/// Whether two outlines come within a millionth of each other. An arc counts as its whole circle
/// where it may only be near.
fn touching(a : @values.Loop2, b : @values.Loop2) -> Bool {
  let alone = (l : @values.Loop2) => {
    ({ outer: l, holes: [], } : @values.Region2)
  }
  let points = a.segs.map(s => s.start())
  for s in a.segs {
    guard s is Arc(center~, radius~, ..) else { continue }
    for t in b.segs {
      let toward = match t {
        Line(a=p, b=q) => {
          let w = q - p
          p + w.scale((center - p).dot2(w) / w.dot2(w)) - center
        }
        Arc(center=other, ..) => other - center
        _ => continue
      }
      let far = toward.len2()
      if far > 1.0e-12 {
        points.push(center + toward.scale(radius / far))
        points.push(center - toward.scale(radius / far))
      }
    }
  }
  points.iter().any(p => !clear_of_edges(alone(b), p, 1.0e-6)) ||
  b.segs.iter().any(s => !clear_of_edges(alone(a), s.start(), 1.0e-6))
}

///|
/// Whether two straight edges of `l` run along each other.
fn doubles_back(l : @values.Loop2) -> Bool {
  for i, s in l.segs {
    guard s is Line(a~, b~) else { continue }
    let w = b - a
    let long = w.len2()
    if long <= 1.0e-9 {
      continue
    }
    for t in l.segs[:i] {
      guard t is Line(a=c, b=d) else { continue }
      let off = (p : @values.Vec2) => (w.cross2(p - a) / long).abs()
      let along = (p : @values.Vec2) => w.dot2(p - a) / long
      if off(c) < 1.0e-5 && off(d) < 1.0e-5 {
        let from = fmax(0.0, fmin(along(c), along(d)))
        let to = fmin(long, fmax(along(c), along(d)))
        if to - from > 1.0e-5 {
          return true
        }
      }
    }
  }
  false
}

///|
/// How far a face's outline reaches from its plane's point.
fn Flat::reach(self : Flat) -> Double {
  let mut far = 0.0
  for s in self.region.outer.segs {
    let more = if s is Arc(radius~, ..) { 2.0 * radius } else { 0.0 }
    let p = s.start()
    far = fmax(far, fmax(p.x.abs(), p.y.abs()) + more)
  }
  far * 1.4142135623730951
}

///|
fn Net::flat(self : Net, i : Int32) -> Flat raise SurfacesError {
  let f = at(self.faces, i)
  guard f.surface is Plane(origin~, ..) else {
    raise NotCovered("the midsurface of a wall with \{kind_of(f.surface)}")
  }
  // the original's frame, seen into the material (`Plane::from_normal`)
  let out = f.facing(origin)
  guard @geom.plane_from_normal(origin, -out) is Some(plane) else {
    raise NotCovered("a face of the body has no plane")
  }
  { plane, out, region: self.region_on(f, plane), }
}

///|
/// `pair_of`, for faces the design names.
fn Net::thin_wall(
  self : Net,
  body : @brep.Brep,
  faces : (Int32, Int32),
  spec : MidSpec,
  tol : Double,
) -> Wall2 raise SurfacesError {
  let (f, g) = faces
  let apart = () => {
    Refused(
      "midsurface: faces \{f} and \{g} no longer face each other within the thickness limits",
    )
  }
  if f == g {
    raise apart()
  }
  let a = self.flat(f)
  let b = self.flat(g)
  let (ua, ub) = (a.out, b.out)
  let reach = fmax(
    a.reach(),
    (b.plane.origin - a.plane.origin).len() + b.reach(),
  )
  if ua.dot(ub) >= 0.0 {
    raise apart()
  }
  if ua.cross(ub).len() > ZONE / fmax(reach, ZONE) {
    raise NotCovered("the midsurface of a wall whose sides lean apart")
  }
  let gap = (a.plane.origin - b.plane.origin).dot(ub) / ua.dot(ub)
  if !(gap.is_finite() && gap > ZONE) ||
    gap < spec.min_thickness - tol ||
    gap > spec.max_thickness + tol {
    raise apart()
  }
  let mid = (a.plane.origin - ua.scale(gap * 0.5), ua)
  let slack = fmin(fmax(tol, 1.0e-9), 1.0e-4)
  let b_in_a = self.region_on(at(self.faces, g), a.plane)
  let alone = (r : @values.Region2) => {
    ({ outer: r.outer, holes: [], } : @values.Region2)
  }
  let openings = (r : @values.Region2) => {
    r.holes.map(h => ({ outer: h.run_back(), holes: [], } : @values.Region2))
  }
  let outline = regions_of(
    [alone(a.region)],
    [alone(b_in_a)],
    Intersection,
    slack,
  )
  if area_of(outline) <= tol * tol {
    raise apart()
  }
  // the body's edges between the two faces
  let margin = fmin(tol * 100.0, gap * 0.25)
  let between : Array[(@values.Vec3, @values.Vec2)] = []
  for e in self.edges {
    for k in 0..<=8 {
      let (t0, t1) = e.interval
      let (p, _) = curve_at(
        e.parameters(),
        t0 + (t1 - t0) * k.to_double() / 8.0,
      )
      let depth = (a.plane.origin - p).dot(ua)
      if depth > margin && depth < gap - margin {
        between.push((p, in_plane(a.plane, p)))
      }
    }
  }
  let inside = (r : @values.Region2) => {
    for x in between {
      if contains2(r, x.1) && clear_of_edges(r, x.1, margin) {
        return Some(x.0)
      }
    }
    None
  }
  let say = (p : @values.Vec3) => {
    "(\{places(p.x, 3)}, \{places(p.y, 3)}, \{places(p.z, 3)})"
  }
  let notes = []
  // openings in both faces, with nothing but air between
  let through = []
  let (holes_a, holes_b) = (openings(a.region), openings(b_in_a))
  if !holes_a.is_empty() && !holes_b.is_empty() {
    for r in regions_of(holes_a, holes_b, Intersection, slack) {
      let top = from_plane(a.plane, @profile.Region2Geom::interior_point(r))
      let line = Array::makei(15, k => {
        top - ua.scale(gap * (k + 1).to_double() / 16.0)
      })
      let held = @boolean.contains(body, line) catch {
        e => raise NotCovered("telling a hole from a pin: \{e.message()}")
      }
      if held.contains(true) {
        continue
      }
      match inside(r) {
        None => through.push(r)
        Some(p) =>
          notes.push(
            "was built over a bore: stepped: an opening through faces \{f} and \{g} narrows between them (an edge of the body at \{say(p)}); it is filled over, not cut out",
          )
      }
    }
  }
  let shared = if through.is_empty() {
    outline
  } else {
    regions_of(outline, through, Difference, slack)
  }
  let overlap = area_of(shared)
  if overlap <= tol * tol {
    raise apart()
  }
  let both = if holes_a.is_empty() && holes_b.is_empty() {
    overlap
  } else {
    area_of(regions_of([a.region], [b_in_a], Intersection, slack))
  }
  let share = both /
    fmax(fmin(area_of([a.region]), area_of([b_in_a])), 1.0e-300)
  if share < 0.5 {
    notes.push(
      "covers only part of them: partial: the faces overlap on only \{places(share * 100.0, 0)}% of the smaller one",
    )
  }
  for r in shared {
    if inside(r) is Some(p) {
      notes.push(
        "was built though it is blocked: an edge of the body runs between faces \{f} and \{g} at \{say(p)}, inside the wall the sheet would span",
      )
      break
    }
  }
  {
    faces,
    mid,
    frame: a.plane,
    shared,
    filled_over: if overlap - both > tol * tol {
      overlap - both
    } else {
      0.0
    },
    notes,
  }
}

///|
/// The greatest distance across a hole.
fn hole_size(h : @values.Loop2) -> Double {
  let points = []
  for s in h.segs {
    match s {
      Arc(center~, radius~, start~, sweep~) =>
        for k in 0..<64 {
          let t = start + sweep * k.to_double() / 64.0
          points.push(center + v2(@det.cos(t), @det.sin(t)).scale(radius))
        }
      s => points.push(s.start())
    }
  }
  let mut far = 0.0
  for p in points {
    for q in points {
      far = fmax(far, p.dist2(q))
    }
  }
  far
}

///|
/// Port of `planes_meeting`.
fn planes_meeting(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
) -> Line3? raise SurfacesError {
  let along = a.1.cross(b.1)
  let square = along.dot(along)
  if square <= ang_sine * ang_sine {
    return None
  }
  let point = (b.1.cross(along).scale(a.0.dot(a.1)) +
  along.cross(a.1).scale(b.0.dot(b.1))).scale(1.0 / square)
  guard (point - a.0).dot(a.1).abs() <= ZONE &&
    (point - b.0).dot(b.1).abs() <= ZONE else {
    return None
  }
  Some({ point, way: unit_of(along), })
}

///|
fn round_next(i : Int32, n : Int32) -> Int32 {
  if i + 1 >= n {
    0
  } else {
    i + 1
  }
}

///|
fn round_before(i : Int32, n : Int32) -> Int32 {
  if i == 0 {
    n - 1
  } else {
    i - 1
  }
}

///|
/// Port of `sides_along`: a line, or a stretch of one, its length given.
fn sides_along(
  polygon : Array[@values.Vec3],
  origin : @values.Vec3,
  way : @values.Vec3,
  length : Double?,
  slack : Double,
) -> Array[Int32] {
  let on = (p : @values.Vec3) => {
    let r = p - origin
    let t = r.dot(way)
    (r - way.scale(t)).len() <= slack &&
    (match length {
      Some(l) => t >= -slack && t <= l + slack
      None => true
    })
  }
  let out = []
  let n = polygon.length()
  for k in 0..<n {
    let a = polygon[k]
    let b = polygon[round_next(k, n)]
    let l = (b - a).len()
    if l > slack && (b - a).cross(way).len() / l <= ang_sine && on(a) && on(b) {
      out.push(k)
    }
  }
  out
}

///|
fn sides_on_line(polygon : Array[@values.Vec3], line : Line3) -> Array[Int32] {
  sides_along(polygon, line.point, line.way, None, ZONE)
}

///|
priv enum EdgeMove {
  Moved(Array[@values.Vec3])
  NotParallel
  Folds
  Collapsed
  Crosses
}

///|
/// Where two lines of a plane cross.
fn crossing(
  p : @values.Vec3,
  d : @values.Vec3,
  q : @values.Vec3,
  e : @values.Vec3,
) -> @values.Vec3? raise SurfacesError {
  let n = d.cross(e)
  let square = n.dot(n)
  if square <= ang_sine * ang_sine {
    return None
  }
  let r = q - p
  let one = p + d.scale(r.cross(e).dot(n) / square)
  let two = q + e.scale(r.cross(d).dot(n) / square)
  guard (one - two).len() <= ZONE else {
    raise Broken("the line is not in the polygon's plane")
  }
  Some(one)
}

///|
/// Port of `move_edge_onto_line`.
fn move_edge(
  polygon : Array[@values.Vec3],
  k : Int32,
  line : Line3,
) -> EdgeMove raise SurfacesError {
  let n = polygon.length()
  let k1 = round_next(k, n)
  let kp = round_before(k, n)
  let kq = round_next(k1, n)
  let (a, b, p, q) = (polygon[k], polygon[k1], polygon[kp], polygon[kq])
  if (b - a).len() <= ZONE {
    return Collapsed
  }
  let own = unit_of(b - a)
  if own.cross(line.way).len() > ang_sine {
    return NotParallel
  }
  if (a - p).len() <= ZONE || (q - b).len() <= ZONE {
    return Collapsed
  }
  let first = unit_of(a - p)
  let second = unit_of(q - b)
  guard crossing(p, first, line.point, line.way) is Some(new_a) &&
    crossing(b, second, line.point, line.way) is Some(new_b) else {
    return NotParallel
  }
  if (new_a - p).dot(first) < -ZONE ||
    (q - new_b).dot(second) < -ZONE ||
    (new_b - new_a).dot(own) < -ZONE {
    return Folds
  }
  let moved = polygon.copy()
  moved[k] = new_a
  moved[k1] = new_b
  let normal = unit_of(first.cross(line.way))
  let across = normal.cross(line.way)
  let flat = moved.map(x => {
    v2((x - new_a).dot(line.way), (x - new_a).dot(across))
  })
  let side = (i : Int32) => (flat[i], flat[round_next(i, n)])
  let parted = (
    s : (@values.Vec2, @values.Vec2),
    t : (@values.Vec2, @values.Vec2),
  ) => {
    let d = s.1 - s.0
    let l = d.len2()
    if !(l > ZONE) {
      return false
    }
    let from = (c : @values.Vec2) => {
      (d.x * (c.y - s.0.y) - d.y * (c.x - s.0.x)) / l
    }
    let x = from(t.0)
    let y = from(t.1)
    (x > ZONE && y < -ZONE) || (x < -ZONE && y > ZONE)
  }
  for c in [kp, k, k1] {
    for j in 0..<n {
      if j == c || j == round_before(c, n) || j == round_next(c, n) {
        continue
      }
      if parted(side(c), side(j)) && parted(side(j), side(c)) {
        return Crosses
      }
    }
  }
  Moved(moved)
}

///|
fn corners_area(corners : Array[@values.Vec3]) -> Double {
  let mut sum = v3(0.0, 0.0, 0.0)
  for i in 1..<(corners.length() - 1) {
    sum = sum + (corners[i] - corners[0]).cross(corners[i + 1] - corners[0])
  }
  sum.len() / 2.0
}

///|
/// Port of `absorbed`.
fn Sheet2::absorbed(self : Sheet2, matching : Double) -> Bool {
  self.by_joint &&
  self.corners != self.before &&
  corners_area(self.corners) <= matching * matching
}

///|
priv enum Went {
  Moved
  Joined
  Apart
  Kept(String)
}

///|
/// Port of `join_side`; `rim`: onto the face closing the wall, not onto another wall's sheet.
fn Sheet2::join_side(
  self : Sheet2,
  k : Int32,
  line : Line3,
  rim : Bool,
  matching : Double,
) -> Went raise SurfacesError {
  if self.absorbed(matching) {
    return Joined
  }
  if rim && sides_on_line(self.corners, line).contains(k) {
    return Joined
  }
  match move_edge(self.corners, k, line) {
    Moved(corners) => {
      self.corners = corners
      Moved
    }
    NotParallel => Apart
    Folds => Kept(FOLDS)
    Collapsed => Kept(CLOSED_UP)
    Crosses => Kept(CROSSES)
  }
}

///|
const NO_EDGE : String = "no edge of this sheet lies along it, so the two sheets may not meet"

///|
const NOT_PARALLEL : String = "this sheet's edge there is not parallel to the line the two halfway planes meet in (further from it than the angular tolerance), or an edge beside it is parallel to that line and never reaches it, so the sheet keeps its own edge there"

///|
const FOLDS : String = "moving this sheet's edge onto the line would turn an edge round and fold the sheet over itself, so the sheet keeps its own edge there"

///|
const MOVED_OFF : String = "this sheet's edge there was moved onto its joint with another sheet, on another line (the wall it meets steps in thickness there, say), so the two sheets do not meet"

///|
const CLOSED_BESIDE : String = "a later move of the edge beside this sheet's edge there closed it up to a point, so the two sheets meet at a point only"

///|
const RIM_NOT_PARALLEL : String = "it is not parallel to the line the halfway plane meets that face in (further from it than the angular tolerance), or an edge beside it is parallel to that line and never reaches it, so the sheet keeps its own edge there"

///|
const RIM_SLIGHT : String = "that face is within the angular tolerance of the halfway plane, so where they meet is not placed and the sheet keeps its own edge there"

///|
const CROSSES : String = "moving this sheet's edge onto the line would carry it across another edge of the sheet (the line runs through a notch in it), so the sheet keeps its own edge there"

///|
const CLOSED_UP : String = "an edge beside this sheet's edge there was already closed up by another joint, so where the edge would end on the line is not known and the sheet keeps its own edge there"

///|
priv enum Target {
  Joint(Int32, Int32)
  Rim(Int32)
}

///|
/// What `join_flat` keeps while it works.
priv struct Joining {
  sheets : Array[Sheet2]
  /// (owner, other, joined)
  meets : Array[(Int32, Int32, Bool)]
  kept : Array[(Int32, Int32, String)]
  placed : Map[(Int32, Int32), Array[(Line3, (Int32, Int32))]]
}

///|
fn Joining::keep(
  self : Joining,
  owner : Int32,
  other : Int32,
  why : String,
) -> Unit {
  if !self.kept.iter().any(x => x.0 == owner && x.1 == other) {
    self.kept.push((owner, other, why))
  }
}

///|
fn Joining::meet(
  self : Joining,
  owner : Int32,
  other : Int32,
  joined : (Bool) -> Bool,
) -> Unit {
  for i, x in self.meets {
    if x.0 == owner && x.1 == other {
      self.meets[i] = (owner, other, joined(x.2))
      return
    }
  }
  self.meets.push((owner, other, joined(false)))
}

///|
/// Port of `moved_off`.
fn Joining::moved_off(self : Joining, n : Int32, k : Int32) -> Unit {
  let corners = self.sheets[n].corners
  let count = corners.length()
  for
    x in [
      (k, MOVED_OFF),
      (round_before(k, count), CLOSED_BESIDE),
      (round_next(k, count), CLOSED_BESIDE),
    ] {
    guard self.placed.get((n, x.0)) is Some(lines) else { continue }
    let still = []
    for l in lines {
      if sides_on_line(corners, l.0).contains(x.0) {
        still.push(l)
      } else {
        let (owner, other) = l.1
        if self.meets.iter().any(m => m.0 == owner && m.1 == other) {
          self.meet(owner, other, _ => false)
        }
        self.keep(owner, other, x.1)
      }
    }
    self.placed[(n, x.0)] = still
  }
}

///|
fn Sheet2::say(self : Sheet2, note : String) -> Unit {
  if !self.notes.contains(note) {
    self.notes.push(note)
  }
}

///|
fn rim_note(face : Int32, why : String) -> String {
  "its edge where face \{face} closes the wall was not moved onto that face: \{why}"
}

///|
/// One move and what follows from it. False where the kernel does not make it (yet).
fn Joining::move_side(
  self : Joining,
  n : Int32,
  k : Int32,
  line : Line3,
  on : Target,
  matching : Double,
) -> (Bool, String) raise SurfacesError {
  let sheet = self.sheets[n]
  let went = sheet.join_side(k, line, on is Rim(_), matching)
  match (went, on) {
    (Kept(why), _) => return (false, why)
    (Apart, Joint(owner, other)) => self.keep(owner, other, NOT_PARALLEL)
    (Apart, Rim(g)) => sheet.say(rim_note(g, RIM_NOT_PARALLEL))
    (Moved, Joint(owner, other)) => {
      sheet.by_joint = true
      self.moved_off(n, k)
      let at = self.placed.get((n, k)).unwrap_or([])
      at.push((line, (owner, other)))
      self.placed[(n, k)] = at
      self.meet(owner, other, _ => true)
    }
    (Moved, Rim(_)) => self.moved_off(n, k)
    (Joined, Joint(owner, other)) => self.meet(owner, other, _ => true)
    (Joined, Rim(_)) => ()
  }
  (true, "")
}

///|
/// Port of `join_flat`: the sheets' sides moved onto the lines their halfway planes meet in, and
/// onto the faces closing the walls.
fn Net::join_flat(
  self : Net,
  walls : Array[Wall2],
  sheets : Array[Sheet2],
  matching : Double,
) -> Unit raise SurfacesError {
  let pairs_of : Array[Array[Int32]] = self.faces.map(_ => [])
  for i, p in walls {
    pairs_of[p.faces.0].push(i)
    pairs_of[p.faces.1].push(i)
  }
  let sheets_of : Array[Array[Int32]] = walls.map(_ => [])
  for n, s in sheets {
    if !s.curved {
      sheets_of[s.pair].push(n)
    }
  }
  // the faces of each edge
  let on : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        if !at(on, u.edge).contains(i) {
          on[u.edge].push(i)
        }
      }
    }
  }
  let borders = (g : Int32, x : Int32) => {
    on.iter().any(fs => fs.contains(g) && fs.contains(x))
  }
  // the sides of the sheets along each edge, before any joint
  let ends = (e : NEdge) => {
    (at(self.vertices, e.ends.0).point, at(self.vertices, e.ends.1).point)
  }
  let whole_sides : Map[(Int32, Int32), Bool] = Map([])
  let along : Array[Array[(Int32, Int32, Bool)]] = []
  for e, edge in self.edges {
    let found = []
    along.push(found)
    guard on[e] is [fa, fb] else { continue }
    let (p0, p1) = ends(edge)
    let holding = []
    for f in [fa, fb] {
      for i in pairs_of[f] {
        if !holding.contains(i) {
          holding.push(i)
        }
      }
    }
    for i in holding {
      let (m, z) = walls[i].mid
      let s0 = p0 - z.scale((p0 - m).dot(z))
      let s1 = p1 - z.scale((p1 - m).dot(z))
      let length = (s1 - s0).len()
      if length <= matching {
        continue
      }
      for n in sheets_of[i] {
        let before = sheets[n].before
        for
          k in sides_along(before, s0, unit_of(s1 - s0), Some(length), matching) {
          let a = before[k]
          let b = before[round_next(k, before.length())]
          let near = (x : @values.Vec3, y : @values.Vec3) => {
            (x.x - y.x).abs() <= matching &&
            (x.y - y.y).abs() <= matching &&
            (x.z - y.z).abs() <= matching
          }
          let whole = (near(a, s0) && near(b, s1)) ||
            (near(a, s1) && near(b, s0))
          if whole {
            whole_sides[(n, k)] = true
          }
          found.push((n, k, whole))
        }
      }
    }
  }
  let sides = (e : Int32, n : Int32) => {
    let out = []
    for x in along[e] {
      if x.0 == n && (x.2 || !whole_sides.contains((n, x.1))) {
        out.push(x.1)
      }
    }
    out
  }
  let runs_along = (e : Int32, i : Int32) => {
    sheets_of[i].iter().any(n => !sides(e, n).is_empty())
  }
  let owners = (e : Int32, f : Int32) => {
    let all = pairs_of[f]
    if all.length() < 2 {
      return all
    }
    let run = all.filter(i => runs_along(e, i))
    if run.is_empty() {
      all
    } else {
      run
    }
  }
  let work : Joining = { sheets, meets: [], kept: [], placed: Map([]), }
  let mut waiting : Array[(Int32, Int32, Line3, Target)] = []
  let kinks : Array[(Int32, Int32, Double)] = []
  for e in 0..<self.edges.length() {
    guard on[e] is [fa, fb] else { continue }
    for ia in owners(e, fa) {
      for ib in owners(e, fb) {
        if ia == ib {
          continue
        }
        let (pa, pb) = (walls[ia], walls[ib])
        guard planes_meeting(pa.mid, pb.mid) is Some(line) else {
          let sine = pa.mid.1.cross(pb.mid.1).len()
          let shares = [pa.faces.0, pa.faces.1]
            .iter()
            .any(f => f == pb.faces.0 || f == pb.faces.1)
          if !shares && sine > 1.0e-9 {
            let (lo, hi) = if ia < ib { (ia, ib) } else { (ib, ia) }
            if !kinks.iter().any(x => x.0 == lo && x.1 == hi) {
              kinks.push((lo, hi, @det.atan2(sine, 1.0) * 180.0 / PI))
            }
          }
          continue
        }
        for who in [(ia, ib), (ib, ia)] {
          let (owner, other) = who
          work.meet(owner, other, x => x)
          for n in sheets_of[owner] {
            for k in sides(e, n) {
              if !work.move_side(n, k, line, Joint(owner, other), matching).0 {
                waiting.push((n, k, line, Joint(owner, other)))
              }
            }
          }
        }
      }
    }
    for x in [(fa, fb), (fb, fa)] {
      let (f, g) = x
      if !pairs_of[g].is_empty() {
        continue
      }
      for i in pairs_of[f] {
        let p = walls[i]
        if !runs_along(e, i) || !borders(g, p.faces.0) || !borders(g, p.faces.1) {
          continue
        }
        let face = at(self.faces, g)
        guard face.surface is Plane(origin~, ..) else { continue }
        let line = planes_meeting(p.mid, (origin, face.facing(origin)))
        for n in sheets_of[i] {
          let ks = sides(e, n)
          if ks.is_empty() {
            continue
          }
          guard line is Some(line) else {
            sheets[n].say(rim_note(g, RIM_SLIGHT))
            continue
          }
          for k in ks {
            if !work.move_side(n, k, line, Rim(g), matching).0 {
              waiting.push((n, k, line, Rim(g)))
            }
          }
        }
      }
    }
  }
  // the moves not made, again while any is
  while !waiting.is_empty() {
    let still = []
    let mut made = false
    for w in waiting {
      let (done, why) = work.move_side(w.0, w.1, w.2, w.3, matching)
      if done {
        made = true
      } else {
        still.push((w, why))
      }
    }
    if made {
      waiting = still.map(x => x.0)
      continue
    }
    for x in still {
      match x.0.3 {
        Joint(owner, other) => work.keep(owner, other, x.1)
        Rim(g) => sheets[x.0.0].say(rim_note(g, x.1))
      }
    }
    break
  }
  // a side on the line after all
  for m in work.meets.copy() {
    let (owner, other, joined) = m
    if !joined &&
      planes_meeting(walls[owner].mid, walls[other].mid) is Some(line) &&
      sheets_of[owner]
      .iter()
      .any(n => !sides_on_line(sheets[n].corners, line).is_empty()) {
      work.meet(owner, other, _ => true)
    }
  }
  for s in sheets {
    if !s.curved && s.absorbed(matching) {
      s.collapsed = true
    }
  }
  let standing = (i : Int32) => {
    sheets_of[i].iter().any(n => !sheets[n].collapsed)
  }
  let first = (i : Int32, note : String) => {
    for n in sheets_of[i] {
      if !sheets[n].collapsed {
        sheets[n].say(note)
        break
      }
    }
  }
  let named = (i : Int32) => {
    "the sheet of faces [\{walls[i].faces.0}, \{walls[i].faces.1}]"
  }
  for m in work.meets {
    let (owner, other, joined) = m
    if !joined && standing(owner) && standing(other) {
      let mut why = NO_EDGE
      for k in work.kept {
        if k.0 == owner && k.1 == other {
          why = k.2
        }
      }
      first(owner, "a joint with \{named(other)} was not made: \{why}")
    }
  }
  for x in kinks {
    for w in [(x.0, x.1), (x.1, x.0)] {
      first(
        w.0,
        "it meets \{named(w.1)} at \{places(x.2, 3)} degrees, within the angular tolerance of one plane: no joint line is made between them, so each sheet keeps its own edge there",
      )
    }
  }
}

///|
/// The face of a solid at `p` within a hundred-thousandth of its size, `None` off the body. Told
/// only where it is sure: on a flat face and clear of its edges, or off every face.
pub fn face_on(
  body : @brep.Brep,
  p : @values.Vec3,
) -> Int32? raise SurfacesError {
  let tol = fmax(@tess.body_size(body) * 1.0e-5, 1.0e-5)
  let net = Net::new(0.0)
  net.add(body, i => Some(same_face(0, i, Kept))) |> ignore
  let mut unsure = false
  for i, f in net.faces {
    match f.surface {
      Plane(origin~, u_axis=x, v_axis=y) => {
        let plane : @values.Plane = { origin, x, y, }
        if (p - origin).dot(unit_of(x.cross(y))).abs() > tol {
          continue
        }
        let region = net.region_on(f, plane) catch {
          NotCovered(_) => {
            unsure = true
            continue
          }
          e => raise e
        }
        let q = in_plane(plane, p)
        if !clear_of_edges(region, q, 2.0 * tol) {
          unsure = true
        } else if contains2(region, q) {
          return Some(i)
        }
      }
      Cylinder(frame~, radius~) => {
        let d = p - frame.origin
        let r = v2(d.dot(frame.x_axis), d.dot(frame.y_axis)).len2()
        if (r - radius).abs() <= tol {
          unsure = true
        }
      }
      Sphere(frame~, radius~) =>
        if ((p - frame.origin).len() - radius).abs() <= tol {
          unsure = true
        }
      _ => unsure = true
    }
  }
  if unsure {
    raise NotCovered(
      "telling which face a point near an edge or on a curve is on",
    )
  }
  None
}

///|
/// The sheets of `walls`, joined.
fn Net::sheets_of(
  net : Net,
  walls : Array[Wall2],
  spec : MidSpec,
  tol : Double,
) -> Array[Sheet2] raise SurfacesError {
  let sheets : Array[Sheet2] = []
  for i, w in walls {
    let (m, z) = w.mid
    let origin = w.frame.origin - z.scale((w.frame.origin - m).dot(z))
    let frame = { ..w.frame, origin, }
    for r in w.shared {
      let corners = r.outer.segs.map(s => from_plane(frame, s.start()))
      let holes = []
      if spec.carry_holes {
        let below = spec.suppress_holes_below
        for h in r.holes {
          if below > 0.0 {
            let size = hole_size(h)
            // the original reads arcs at a ten-thousandth of the hole's size
            if size > below - 1.0e-9 && size < below * 1.0003 + 1.0e-9 {
              raise NotCovered("a hole just as wide as those to fill over")
            }
            if size < below {
              continue
            }
          }
          holes.push(h)
        }
      }
      let notes = []
      if w.filled_over > 0.0 {
        notes.push(
          "filled over \{places(w.filled_over, 1)} mm² of openings that do not go straight through (in one face only, or closed or narrowing between the faces: a boss, rib, pocket or counterbore stands there): model that part separately",
        )
      }
      sheets.push({
        pair: i,
        corners,
        before: corners.copy(),
        outline: r.outer,
        curved: r.outer.segs.iter().any(s => !(s is Line(..))),
        collapsed: false,
        frame,
        holes,
        notes,
        by_joint: false,
      })
    }
  }
  net.join_flat(walls, sheets, tol * 100.0)
  sheets
}

///|
/// The flat bodies of `sheets`, each with its pair.
fn patches_of(
  sheets : Array[Sheet2],
  walls : Array[Wall2],
  spec : MidSpec,
  slack : Double,
) -> Array[(Int32, Made)] raise SurfacesError {
  let bad = (m : String) => Refused("midsurface: \{m}")
  let patches : Array[(Int32, Made)] = []
  for s in sheets {
    if s.collapsed {
      continue
    }
    let regions : Array[@values.Region2] = if s.curved {
      [{ outer: s.outline, holes: s.holes, }]
    } else {
      let points = []
      for c in s.corners {
        let p = in_plane(s.frame, c)
        if points.last() is Some(q) && p.dist2(q) <= 1.0e-7 {
          continue
        }
        points.push(p)
      }
      if points.length() > 1 &&
        points[0].dist2(points[points.length() - 1]) <= 1.0e-7 {
        ignore(points.pop())
      }
      if points.length() < 3 {
        let (f, g) = walls[s.pair].faces
        raise bad(
          "the sheet of faces [\{f}, \{g}] has fewer than three distinct corners",
        )
      }
      let outer = @values.Loop2::polygon(points)
      let alone : @values.Region2 = { outer, holes: [], }
      if s.holes.is_empty() {
        [alone]
      } else {
        // a joint can cut across a hole
        let cut : Array[@values.Region2] = s.holes.map(h => {
          outer: h.run_back(),
          holes: [],
        })
        if area_of(regions_of(cut, [alone], Difference, slack)) <= 1.0e-14 {
          [{ outer, holes: s.holes, }]
        } else {
          regions_of([alone], cut, Difference, slack)
        }
      }
    }
    for r in regions {
      for i, h in r.holes {
        let others = [r.outer, ..r.holes[:i]]
        if others.iter().any(l => touching(h, l)) {
          // the original's kernel finds fault with such a sheet
          raise NotCovered("a sheet whose hole touches its outline")
        }
      }
      for l in r.loops() {
        for i, s in l.segs {
          if l.segs[:i].iter().any(t => t.start().dist2(s.start()) <= 1.0e-6) {
            raise NotCovered("a sheet whose outline touches itself")
          }
        }
      }
      if doubles_back(r.outer) {
        // the original's kernel refuses to sew such a sheet
        if spec.stitch {
          raise bad(
            "sewing the sheets: a sheet's outline runs back along itself, where a wall ends inside it",
          )
        }
        raise NotCovered("a sheet cut open along a line")
      }
      patches.push((s.pair, patch(s.frame, r)))
    }
  }
  patches
}

///|
/// The mean of the corners of a face, by which it is known again.
fn middle(body : @brep.Brep, face : Int32) -> @values.Vec3 raise SurfacesError {
  let mut sum = v3(0.0, 0.0, 0.0)
  let mut n = 0.0
  for l in at(body.faces, face).loops {
    if l is Edges(edges=uses) {
      for u in uses {
        let (a, b) = at(body.edges, u.edge).vertices
        sum = sum + at(body.vertices, a).point + at(body.vertices, b).point
        n += 2.0
      }
    }
  }
  sum.scale(1.0 / fmax(n, 1.0))
}

///|
/// Whether two sewings of the same sheets count alike. Counted as people see them: faces level
/// with one another are one only where they face the same way.
fn sewn_alike(a : @brep.Brep, b : @brep.Brep) -> Bool raise SurfacesError {
  let seen = (x : @brep.Brep) => {
    @counts.merged(x) catch {
      e => raise Broken(e.message())
    }
  }
  a.faces.length() == b.faces.length() &&
  a.edges.length() == b.edges.length() &&
  a.vertices.length() == b.vertices.length() &&
  seen(a) == seen(b)
}

///|
/// The faces with an edge along which more than two sheets meet.
fn crowded_faces(body : @brep.Brep) -> Array[Int32] raise SurfacesError {
  let net = Net::new(0.0)
  net.add(body, i => Some(same_face(0, i, Kept))) |> ignore
  let count = net.uses()
  let crowded = net.edges.map(_ => false)
  for i, a in net.edges {
    for j in 0..<i {
      let b = at(net.edges, j)
      let turned = a.ends == (b.ends.1, b.ends.0)
      if count[i] + count[j] > 2 &&
        (a.ends == b.ends || turned) &&
        !(course(a, b, turned, 1.0e-4) is Apart) {
        put(crowded, i, true)
        put(crowded, j, true)
      }
    }
  }
  let out = []
  for i, f in net.faces {
    if f.loops.iter().any(l => l.iter().any(u => crowded[u.edge])) {
      out.push(i)
    }
  }
  out
}

///|
/// The sheets halfway between the pairs of faces given, one body sewn from them, or a body for
/// each where `stitch` is off.
pub fn midsurface(
  body : @brep.Brep,
  pairs : Array[(Int32, Int32)],
  spec : MidSpec,
) -> Array[Made] raise SurfacesError {
  let bad = (m : String) => Refused("midsurface: \{m}")
  guard spec.min_thickness.is_finite() &&
    spec.max_thickness.is_finite() &&
    spec.suppress_holes_below.is_finite() else {
    raise bad("every limit must be a finite number")
  }
  if spec.min_thickness < 0.0 || spec.max_thickness <= spec.min_thickness {
    raise bad(
      "thickness must run from 0 or more up to a larger value, and the other limits cannot be negative",
    )
  }
  if spec.suppress_holes_below < 0.0 {
    raise bad(
      "the size below which holes are filled must be a finite number, zero or more",
    )
  }
  if pairs.is_empty() {
    raise Refused(
      "Midsurface: `faces` must hold two points for each pair of faces",
    )
  }
  if boundary_edges(body) > 0 {
    raise NotCovered("the midsurface of an open sheet")
  }
  let net = Net::new(0.0)
  net.add(body, i => Some(same_face(0, i, Kept))) |> ignore
  let tol = fmax(@tess.body_size(body) * 1.0e-6, 1.0e-6)
  let slack = fmin(fmax(tol, 1.0e-9), 1.0e-4)
  let walls : Array[Wall2] = []
  for p in pairs {
    if walls.iter().any(w => w.faces == p || w.faces == (p.1, p.0)) {
      continue
    }
    guard p.0 >= 0 &&
      p.1 >= 0 &&
      p.0 < net.faces.length() &&
      p.1 < net.faces.length() else {
      raise Broken("a face that isn't there")
    }
    // as the analysis lists them, the lower first
    let p = if p.0 < p.1 { p } else { (p.1, p.0) }
    walls.push(net.thin_wall(body, p, spec, tol))
  }
  let sheets = net.sheets_of(walls, spec, tol)
  let notes = []
  for w in walls {
    for n in w.notes {
      notes.push("the sheet of faces [\{w.faces.0}, \{w.faces.1}] \{n}")
    }
  }
  let gone = sheets.iter().filter(s => s.collapsed).count()
  if gone > 0 {
    notes.push(
      "\{gone} short walls lie within the plate they join and were absorbed into it (no sheet of their own)",
    )
  }
  let loose = sheets.iter().filter(s => s.curved).count()
  if loose > 0 {
    notes.push(
      "\{loose} sheets have curved outlines: where they meet other sheets they are not extended or trimmed",
    )
  }
  for s in sheets {
    if !s.collapsed {
      let (f, g) = walls[s.pair].faces
      for n in s.notes {
        let sep = if n.has_prefix("filled over") { "" } else { ":" }
        notes.push("the sheet of faces [\{f}, \{g}]\{sep} \{n}")
      }
    }
  }
  if gone == sheets.length() {
    let why = notes.iter().join("; ")
    raise Refused("Midsurface: nothing to build: \{why}")
  }
  let patches = patches_of(sheets, walls, spec, slack)
  if patches is [(_, one)] {
    return [{ ..one, notes, }]
  }
  if !spec.stitch {
    return patches.mapi((i, p) => if i == 0 { { ..p.1, notes, } } else { p.1 })
  }
  let made = stitch(patches.map(p => p.1.body), 0.0)
  let crowded = crowded_faces(made.body)
  if !crowded.is_empty() {
    // Which sheets are sewn, and which way each faces, hang on which face of its pair comes
    // first in the original's order, which isn't known: built only where that is all one.
    let turns : Array[(Int32, Wall2)] = []
    for i, w in walls {
      let mut any = false
      for p in patches {
        if p.0 == i {
          let m = middle(p.1.body, 0)
          for k in crowded {
            any = any || middle(made.body, k).dist(m) < 1.0e-6
          }
        }
      }
      if !any {
        continue
      }
      let (f, g) = w.faces
      turns.push((i, net.thin_wall(body, (g, f), spec, tol)))
    }
    if turns.length() > 8 {
      raise NotCovered(
        "sewing more than eight walls that meet several to an edge",
      )
    }
    for k in 1..<(1 << turns.length()) {
      let other = walls.copy()
      for b, t in turns {
        if ((k >> b) & 1) == 1 {
          other[t.0] = t.1
        }
      }
      let sheets = net.sheets_of(other, spec, tol)
      let patches = patches_of(sheets, other, spec, slack)
      let again = stitch(patches.map(p => p.1.body), 0.0)
      if !sewn_alike(made.body, again.body) {
        raise NotCovered(
          "sewing more than two sheets along one edge, where the order of the body's faces decides which two",
        )
      }
    }
  }
  // the patches' faces come from nothing
  let faces = made.faces.map(_ => {
    ({ origins: [], change: Generated, } : @brep.FaceHistory)
  })
  [{ body: made.body, faces, notes, }]
}
