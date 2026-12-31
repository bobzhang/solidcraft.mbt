// What a cut whose walls cross a bend takes from the sheet, seen square through its thickness and
// laid flat: ported from `shadow` and `Folded` of crates/doc/src/sheet_surface_shadow.rs, for walls
// that are planes and cylinders. Its outline is made of the walls' edges on either side of the sheet,
// the edges between two walls, and the walls' folds, where they turn edge-on to the thickness.

///|
/// Where a point lies in a sheet: how deep under its face, the way deeper, and where in the flat.
priv struct Sunk {
  w : Double
  deeper : @values.Vec3
  at : @values.Vec2
}

///|
/// One piece of the folded sheet's material.
priv enum Carrier {
  Slab(place~ : @geom.Rigid3, back~ : @geom.Rigid3, laid~ : @geom.Rigid2)
  Roll(
    axis~ : Axis,
    along~ : @values.Vec3,
    sign~ : Double,
    frame~ : JointFrame,
    neutral~ : Double,
    setback~ : Double,
    /// The angles its points are read at lie within half a turn of it.
    middle~ : Double,
  )
  Flare(Funnel)
}

///|
priv struct FoldedSheet {
  pieces : Array[(Carrier, @values.Region2)]
  t : Double
}

///|
fn Sheet::folded_pieces(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
) -> FoldedSheet raise SheetError {
  let places = self.places()
  let carriers : Array[(Carrier, @values.Region2)] = []
  for p in pieces {
    let carrier = match p.0 {
      OfPanel(i) | TabOf(panel=i, ..) => {
        let place = at(places, i)
        match at(self.panels, i).wound {
          Some({ form: Drum(joint, bend), .. }) =>
            Roll(
              axis=bend_axis(self.rule, joint, bend, place, 0.0, 0.0),
              along=place_dir(place, joint.a.dir),
              sign=if bend.toward { 1.0 } else { -1.0 },
              frame=JointFrame::of(joint.a, at(flat.places, i)),
              neutral=bend.neutral(self.rule),
              setback=0.0,
              middle=bend.angle / 2.0,
            )
          Some({ form: Cone(c), .. }) =>
            Flare({ ..c, back: at(flat.places, i).inverse(), })
          None => Slab(place~, back=place.inverse(), laid=at(flat.places, i))
        }
      }
      OfZone(z) => {
        let zone = at(flat.zones, z)
        guard self.bend(zone.joint) is Some((joint, bend)) else {
          raise Broken("a zone of no bend")
        }
        let place = at(places, joint.a.panel)
        Roll(
          axis=bend_axis(self.rule, joint, bend, place, 0.0, 0.0),
          along=place_dir(place, joint.a.dir),
          sign=if bend.toward { 1.0 } else { -1.0 },
          frame=zone.frame,
          neutral=bend.neutral(self.rule),
          setback=bend.setback(self.rule),
          middle=0.0,
        )
      }
    }
    carriers.push((carrier, p.1))
  }
  { pieces: carriers, t: self.rule.thickness, }
}

///|
fn Carrier::depth(self : Carrier, p : @values.Vec3) -> Sunk? {
  match self {
    Slab(place~, back~, laid~) => {
      let q = back.point(p)
      Some({ w: q.z, deeper: place.z, at: laid.point(v2(q.x, q.y)), })
    }
    Roll(axis~, along~, sign~, frame~, neutral~, setback~, middle~) => {
      let q = p - axis.o
      let (c, s) = (q.dot(axis.x), q.dot(axis.y))
      let rho = @det.hypot(c, s)
      guard rho > 0.0 else { return None }
      let phi = @det.atan2(s, c)
      let phi = if phi < middle - PI { phi + TAU } else { phi }
      let out = axis.x.scale(c / rho) + axis.y.scale(s / rho)
      Some({
        w: (axis.r - rho) * sign,
        deeper: out.scale(-sign),
        at: frame.at(q.dot(along), phi * neutral - setback),
      })
    }
    Flare(c) => c.sunk(p)
  }
}

///|
/// Where a point lies in a sheet rolled as a cone; None on its axis.
fn Funnel::sunk(self : Funnel, p : @values.Vec3) -> Sunk? {
  let off = p - self.place.shift
  guard (off - self.place.z.scale(off.dot(self.place.z))).normalized()
    is Some(out) else {
    return None
  }
  let (at, w) = self.flat_point(p)
  Some({
    w,
    deeper: (self.place.z.scale(self.sin) - out.scale(self.cos)).scale(
      self.side,
    ),
    at,
  })
}

///|
fn outline_distance(g : @values.Region2, p : @values.Vec2) -> Double {
  edges_in_order(g).fold(init=@double.infinity, (d, s) => fmin(d, off_seg(s, p)))
}

///|
/// The piece that holds the thickness through `p`, or comes nearest, and `p`'s place in it.
fn FoldedSheet::read(self : FoldedSheet, p : @values.Vec3) -> (Int32, Sunk)? {
  let mut best : (Double, Int32, Sunk)? = None
  for k, piece in self.pieces {
    guard piece.0.depth(p) is Some(d) &&
      d.at.x.is_finite() &&
      d.at.y.is_finite() &&
      d.w.is_finite() else {
      continue
    }
    let past = fmax(-d.w, 0.0) + fmax(d.w - self.t, 0.0)
    if best is Some(b) && past >= b.0 {
      continue
    }
    let off = if piece.1.holds(d.at) {
      0.0
    } else {
      outline_distance(piece.1, d.at)
    }
    let off = off + past
    if !(best is Some(b) && off >= b.0) {
      best = Some((off, k, d))
    }
  }
  best.map(b => (b.1, b.2))
}

///|
/// The plane that holds `p` and where the flat has it; None in a bend.
fn FoldedSheet::rigid(
  self : FoldedSheet,
  p : @values.Vec3,
) -> (@geom.Rigid3, @geom.Rigid2)? {
  guard self.read(p) is Some((k, _)) else { return None }
  match self.pieces.get(k) {
    Some((Slab(place~, laid~, ..), _)) => Some((place, laid))
    _ => None
  }
}

///|
/// What an edge of a wall is to the sheet.
priv enum EdgeKind {
  /// On one of its two sides.
  Rim(far~ : Bool, wall~ : Int32)
  /// Between two walls.
  Between(Int32, Int32)
  /// Along an edge the sheet had.
  Boundary(wall~ : Int32)
}

///|
fn EdgeKind::walls(self : EdgeKind) -> Array[Int32] {
  match self {
    Rim(wall~, ..) | Boundary(wall~) => [wall]
    Between(a, b) => [a, b]
  }
}

///|
/// Whether a stretch whose walls widen the hole as `wide` says lies on the outline.
fn EdgeKind::shows(self : EdgeKind, wide : Array[Bool]) -> Bool {
  match (self, wide) {
    (Rim(far~, ..), [w]) => w == far
    (Between(_, _), [a, b]) => a != b
    _ => false
  }
}

///|
priv struct WallEdge {
  e : Int32
  kind : EdgeKind
  edge : @brep.Edge
  samples : Array[(Double, @values.Vec3)]
  /// Where a wall turns edge-on along it, and which.
  corners : Array[(Double, Int32)]
}

///|
priv enum FoldEnd {
  Known(Int32)
  Found(Int32, Double)
}

///|
priv struct ShadowReader {
  now : @brep.Brep
  ways : Array[Bool]
  sheet : FoldedSheet
  name : String
  /// Points this near are one.
  tol : Double
  sag : Double
  /// How far a fold steps at most.
  step : Double
  /// The walls' loops, as points.
  rings : Map[Int32, Array[Array[@values.Vec3]]]
}

///|
/// Points of a fold followed at most.
const MAX_FOLD_POINTS : Int32 = 20000

///|
fn ShadowReader::lost(self : ShadowReader) -> SheetError {
  Refused("a fold of a wall of the cut on \{self.name} can't be followed")
}

///|
fn ShadowReader::unread(self : ShadowReader) -> SheetError {
  Refused("a wall of the cut on \{self.name} can't be read")
}

///|
/// The point of wall `f`'s surface nearest `p`, and the way out of the material there.
fn ShadowReader::onto(
  self : ShadowReader,
  f : Int32,
  p : @values.Vec3,
  reach : Double,
) -> (@values.Vec3, @values.Vec3)? {
  guard self.now.faces.get(f) is Some(face) && self.ways.get(f) is Some(way) else {
    return None
  }
  let sign = if way { 1.0 } else { -1.0 }
  let (on, n) = match face.surface {
    Plane(origin~, u_axis~, v_axis~) => {
      guard u_axis.cross(v_axis).normalized() is Some(n) else { return None }
      (p - n.scale((p - origin).dot(n)), n)
    }
    PlaneThrough(origin~, u_point~, v_point~) => {
      guard (u_point - origin).cross(v_point - origin).normalized() is Some(n) else {
        return None
      }
      (p - n.scale((p - origin).dot(n)), n)
    }
    Cylinder(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let off = p - frame.origin
      let foot = axis.scale(off.dot(axis))
      guard (off - foot).normalized() is Some(n) else { return None }
      (frame.origin + foot + n.scale(radius), n)
    }
    _ => return None
  }
  if on.dist(p) <= reach {
    Some((on, n.scale(sign)))
  } else {
    None
  }
}

///|
/// A wall's points as numbers on it: across and up, `across` measured from `from` round a cylinder.
fn on_wall(
  s : @brep.Surface,
  from : @values.Vec3,
) -> ((@values.Vec3) -> @values.Vec2)? {
  let flat = (origin : @values.Vec3, u : @values.Vec3, v : @values.Vec3) => {
    guard u.normalized() is Some(x) && u.cross(v).normalized() is Some(n) else {
      return None
    }
    let y = n.cross(x)
    Some((p : @values.Vec3) => v2((p - origin).dot(x), (p - origin).dot(y)))
  }
  match s {
    Plane(origin~, u_axis~, v_axis~) => flat(origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      flat(origin, u_point - origin, v_point - origin)
    Cylinder(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let q = from - frame.origin
      guard (q - axis.scale(q.dot(axis))).normalized() is Some(x) else {
        return None
      }
      let y = axis.cross(x)
      Some(p => {
        let q = p - frame.origin
        v2(@det.atan2(q.dot(y), q.dot(x)) * radius, q.dot(axis))
      })
    }
    _ => None
  }
}

///|
/// How far `p`, a point of wall `f`'s surface, is from the wall's edges, and whether it is on the
/// wall: a line up from it crosses the wall's edges an odd number of times.
fn ShadowReader::on_face(
  self : ShadowReader,
  f : Int32,
  p : @values.Vec3,
) -> (Double, Bool) {
  guard self.rings.get(f) is Some(rings) &&
    on_wall(self.now.faces[f].surface, p) is Some(chart) else {
    return (0.0, false)
  }
  let half = match self.now.faces[f].surface {
    Cylinder(radius~, ..) => TAU / 2.0 * radius
    _ => @double.infinity
  }
  let c = chart(p)
  let mut near = @double.infinity
  let mut odd = false
  for ring in rings {
    for i in 1..<ring.length() {
      let (a, b) = (ring[i - 1], ring[i])
      let d = b - a
      let along = if d.dot(d) > 0.0 {
        fmin(fmax((p - a).dot(d) / d.dot(d), 0.0), 1.0)
      } else {
        0.0
      }
      near = fmin(near, p.dist(a + d.scale(along)))
      let (a, b) = (chart(a) - c, chart(b) - c)
      // the far side of a cylinder is behind the point
      if (a.x > 0.0) == (b.x > 0.0) || (a.x - b.x).abs() > half {
        continue
      }
      if a.y + (b.y - a.y) * (-a.x / (b.x - a.x)) > 0.0 {
        odd = !odd
      }
    }
  }
  (near, odd)
}

///|
fn ShadowReader::contains(
  self : ShadowReader,
  f : Int32,
  p : @values.Vec3,
) -> Bool {
  let (near, odd) = self.on_face(f, p)
  odd || near <= self.tol * 10.0
}

///|
/// How wall `f` leans at its point `p`: above 0 where the hole widens going deeper.
fn ShadowReader::lean(
  self : ShadowReader,
  f : Int32,
  p : @values.Vec3,
) -> Double? {
  guard self.onto(f, p, self.tol * 10.0) is Some((_, n)) &&
    self.sheet.read(p) is Some((_, d)) else {
    return None
  }
  Some(n.dot(d.deeper) - EDGE_ON)
}

///|
fn ShadowReader::widens(
  self : ShadowReader,
  f : Int32,
  p : @values.Vec3,
) -> Bool raise SheetError {
  guard self.lean(f, p) is Some(h) else { raise self.unread() }
  h > 0.0
}

///|
/// Where wall `f`'s leaning changes along an edge between `a`, where it is `wide`, and `b`.
fn ShadowReader::corner(
  self : ShadowReader,
  e : @brep.Edge,
  f : Int32,
  a : Double,
  wide : Bool,
  b : Double,
) -> Double raise SheetError {
  let mut a = a
  let mut b = b
  for _ in 0..<64 {
    let m = 0.5 * (a + b)
    if self.widens(f, edge_point(e, m)) == wide {
      a = m
    } else {
      b = m
    }
  }
  0.5 * (a + b)
}

///|
fn by_place(a : (Double, Int32), b : (Double, Int32)) -> Int32 {
  a.0.compare(b.0)
}

///|
fn ShadowReader::find_corners(
  self : ShadowReader,
  edge : WallEdge,
) -> Unit raise SheetError {
  for f in edge.kind.walls() {
    let wide = edge.samples.map(s => self.widens(f, s.1))
    let kept : Array[Double] = []
    for i in 1..<wide.length() {
      if wide[i - 1] == wide[i] {
        continue
      }
      let t = self.corner(
        edge.edge,
        f,
        edge.samples[i - 1].0,
        wide[i - 1],
        edge.samples[i].0,
      )
      // two as good as one: the fold only touches the edge
      if kept.last() is Some(last) &&
        edge_point(edge.edge, last).dist(edge_point(edge.edge, t)) <=
        self.tol * 10.0 {
        let _ = kept.pop()
      } else {
        kept.push(t)
      }
    }
    for t in kept {
      edge.corners.push((t, f))
    }
  }
  stable_sort(edge.corners, by_place)
}

///|
/// Counts the changes of a wall's leaning where one edge ends and the next starts, which rounding puts
/// on either, on both or between them: an even number is none, an odd one.
fn ShadowReader::corners_between(
  self : ShadowReader,
  walls : Array[Int32],
  edges : Array[WallEdge],
) -> Unit raise SheetError {
  for f in walls {
    for l in at(self.now.faces, f).loops {
      guard l is Edges(edges=uses) else { continue }
      // none for a seam, which has no other face
      let ends = uses.map(u => {
        edges
        .search_by(e => e.e == u.edge)
        .map(i => {
          let (t0, t1) = edges[i].edge.interval
          if u.forward {
            (i, t0, t1)
          } else {
            (i, t1, t0)
          }
        })
      })
      for k in 0..<ends.length() {
        guard ends[k] is Some(one) &&
          ends[(k + 1) % ends.length()] is Some(next) else {
          continue
        }
        let (a, b) = (edges[one.0], edges[next.0])
        let (p, q) = (edge_point(a.edge, one.2), edge_point(b.edge, next.1))
        let by_vertex = (e : WallEdge, p : @values.Vec3, c : (Double, Int32)) => {
          c.1 == f && edge_point(e.edge, c.0).dist(p) <= self.tol * 10.0
        }
        let found = a.corners.filter(c => by_vertex(a, p, c)).length() +
          (if one.0 == next.0 {
            0
          } else {
            b.corners.filter(c => by_vertex(b, q, c)).length()
          })
        let jumps = self.widens(f, p) != self.widens(f, q)
        let odd = (found % 2 == 1) != jumps
        if found == (if odd { 1 } else { 0 }) {
          continue
        }
        for side in [(a, p), (b, q)] {
          let (e, p) = side
          let kept = e.corners.filter(c => !by_vertex(e, p, c))
          e.corners.clear()
          e.corners.append(kept)
        }
        if odd {
          a.corners.push((one.2, f))
          stable_sort(a.corners, by_place)
        }
      }
    }
  }
}

///|
/// Wall `f`'s normal at `p`, and the way on it the leaning grows fastest, scaled by how fast.
fn ShadowReader::slope(
  self : ShadowReader,
  f : Int32,
  p : @values.Vec3,
) -> (@values.Vec3, @values.Vec3)? {
  guard self.onto(f, p, self.tol * 10.0) is Some((_, n)) else { return None }
  let pick = if n.x.abs() < 0.9 { v3(1.0, 0.0, 0.0) } else { v3(0.0, 1.0, 0.0) }
  guard (pick - n.scale(pick.dot(n))).normalized() is Some(e1) else {
    return None
  }
  let e2 = n.cross(e1)
  let d = fmax(self.step * 1.0e-4, self.tol)
  let h = (x : @values.Vec3) => {
    match self.onto(f, x, d * 4.0) {
      Some((on, _)) => self.lean(f, on)
      None => None
    }
  }
  let across = (e : @values.Vec3) => {
    guard h(p + e.scale(d)) is Some(a) && h(p - e.scale(d)) is Some(b) else {
      return None
    }
    Some((a - b) / (2.0 * d))
  }
  guard across(e1) is Some(du) && across(e2) is Some(dv) else { return None }
  Some((n, e1.scale(du) + e2.scale(dv)))
}

///|
/// `p` moved onto wall `f`'s fold, from near it.
fn ShadowReader::settle(
  self : ShadowReader,
  f : Int32,
  p : @values.Vec3,
) -> @values.Vec3? {
  let mut p = p
  for _ in 0..<30 {
    guard self.lean(f, p) is Some(h) else { return None }
    // a flat wall square to the next panel stays at -EDGE_ON there but for rounding
    if h.abs() <= EDGE_ON * 1.001 {
      return Some(p)
    }
    guard self.slope(f, p) is Some((_, g)) else { return None }
    let gg = g.dot(g)
    guard gg > 1.0e-300 else { return None }
    guard self.onto(f, p - g.scale(h / gg), self.step * 4.0) is Some((q, _)) else {
      return None
    }
    p = q
  }
  if self.lean(f, p) is Some(h) && h.abs() <= 1.0e-9 {
    Some(p)
  } else {
    None
  }
}

///|
/// The way into wall `f` from its point `p` on `edge`: square to the edge, on the wall.
fn ShadowReader::into_wall(
  self : ShadowReader,
  f : Int32,
  edge : WallEdge,
  t : Double,
  p : @values.Vec3,
) -> @values.Vec3? raise SheetError {
  let mut forward = None
  for l in at(self.now.faces, f).loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      if u.edge == edge.e && forward is None {
        forward = Some(u.forward)
      }
    }
  }
  guard forward is Some(forward) else { return None }
  let (t0, t1) = edge.edge.interval
  let h = 1.0e-6 * (t1 - t0).abs()
  let a = edge_point(edge.edge, fmax(t - h, t0))
  let b = edge_point(edge.edge, fmin(t + h, t1))
  guard (b - a).normalized() is Some(along) &&
    self.onto(f, p, self.tol * 10.0) is Some((_, n)) else {
    return None
  }
  let natural = if at(self.ways, f) { n } else { -n }
  natural.cross(if forward { along } else { -along }).normalized()
}

///|
/// Wall `f`'s fold from `from`, a corner on its edge `start` (its place among `edges` and where on
/// it), to one of `ends` or a corner it finds.
fn ShadowReader::follow_fold(
  self : ShadowReader,
  f : Int32,
  from : @values.Vec3,
  start : (Int32, Double)?,
  ends : Array[@values.Vec3],
  edges : Array[WallEdge],
) -> (Array[@values.Vec3], FoldEnd) raise SheetError {
  let way = (p : @values.Vec3, before : @values.Vec3?) => {
    guard self.slope(f, p) is Some((n, g)) && n.cross(g).normalized() is Some(w) else {
      return None
    }
    match before {
      Some(v) if w.dot(v) < 0.0 => Some(-w)
      _ => Some(w)
    }
  }
  guard way(from, None) is Some(w0) else { raise self.lost() }
  let side = match start {
    Some((i, t)) =>
      match self.into_wall(f, at(edges, i), t, from) {
        Some(m) if w0.dot(m).abs() > 1.0e-9 => Some(w0.dot(m))
        _ => None
      }
    None => None
  }
  let probe = (w : @values.Vec3) => {
    match self.onto(f, from + w.scale(self.step * 0.1), self.step) {
      Some((p, _)) => self.contains(f, p)
      None => false
    }
  }
  let mut dir = match side {
    Some(d) => if d < 0.0 { -w0 } else { w0 }
    None =>
      if probe(w0) {
        w0
      } else if probe(-w0) {
        -w0
      } else {
        raise self.lost()
      }
  }
  let path = [from]
  let mut p = from
  let mut step = self.step
  while path.length() < MAX_FOLD_POINTS {
    let away = path.length() > 3
    let mut ahead : (Double, Int32)? = None
    for i, e in ends {
      let d = e.dist(p)
      if d <= step * 1.5 &&
        // (one far to the side is another fold's: the original takes that too)
        (e - p).dot(dir) > (if d > self.tol * 10.0 { 0.5 * d } else { 0.0 }) &&
        (away || e.dist(from) > self.tol) &&
        !(ahead is Some(a) && a.0 <= d) {
        ahead = Some((d, i))
      }
    }
    if ahead is Some((_, i)) {
      path.push(ends[i])
      return (path, Known(i))
    }
    let next = match self.onto(f, p + dir.scale(step), step * 4.0) {
      Some((g, _)) =>
        match self.settle(f, g) {
          Some(x) =>
            match way(x, Some(dir)) {
              Some(w) if w.dot(dir) >= @det.cos(TAU / 40.0) => Some((x, w))
              _ => None
            }
          None => None
        }
      None => None
    }
    guard next is Some((x, w)) else {
      if step <= self.tol * 10.0 {
        raise self.lost()
      }
      step *= 0.5
      continue
    }
    let (near, odd) = self.on_face(f, x)
    if !(odd || near <= self.tol * 10.0 || near > step * 2.0) {
      // off the wall: over the edge nearest, unless the fold only touches it
      let mut over : (Double, Int32)? = None
      for i, e in edges {
        guard e.kind.walls().contains(f) else { continue }
        let mut d = @double.infinity
        for k in 1..<e.samples.length() {
          let (a, b) = (e.samples[k - 1].1, e.samples[k].1)
          let along = fmin(
            fmax((x - a).dot(b - a) / (b - a).dot(b - a), 0.0),
            1.0,
          )
          d = fmin(d, x.dist(a.lerp(b, along)))
        }
        if !(over is Some(o) && o.0 <= d) {
          over = Some((d, i))
        }
      }
      guard over is Some((_, i)) else { raise self.lost() }
      if self.crossing(edges[i], f, x) is Some(t) {
        path.push(edge_point(edges[i].edge, t))
        return (path, Found(i, t))
      }
    }
    path.push(x)
    if w.dot(dir) > @det.cos(TAU / 160.0) {
      step = fmin(step * 1.5, self.step)
    }
    p = x
    dir = w
  }
  raise self.lost()
}

///|
/// Where wall `f`'s leaning changes on `edge` near `x`; None where it leans one way there.
fn ShadowReader::crossing(
  self : ShadowReader,
  edge : WallEdge,
  f : Int32,
  x : @values.Vec3,
) -> Double? raise SheetError {
  let mut k = 0
  for i, s in edge.samples {
    if s.1.dist(x) < edge.samples[k].1.dist(x) {
      k = i
    }
  }
  let lo = Int32::max(k - 3, 0)
  let hi = Int32::min(k + 3, edge.samples.length() - 1)
  for i in (lo + 1)..<=hi {
    let (a, b) = (edge.samples[i - 1], edge.samples[i])
    let wide = self.widens(f, a.1)
    if wide != self.widens(f, b.1) {
      return Some(self.corner(edge.edge, f, a.0, wide, b.0))
    }
  }
  None
}

///|
/// A point of wall `f`'s fold between `a`, where the wall widens the hole, and `b`.
fn ShadowReader::seed(
  self : ShadowReader,
  f : Int32,
  a : @values.Vec3,
  b : @values.Vec3,
) -> @values.Vec3 raise SheetError {
  let on = (s : Double) => {
    self.onto(f, a + (b - a).scale(s), a.dist(b)).map(x => x.0)
  }
  let mut before : (Double, Bool)? = None
  for k in 0..<=64 {
    let s = k.to_double() / 64.0
    guard on(s) is Some(p) else { continue }
    let (near, odd) = self.on_face(f, p)
    guard odd || near <= self.tol * 10.0 || near > a.dist(b) / 32.0 else {
      continue
    }
    let wide = self.widens(f, p)
    if before is Some((s0, w0)) && w0 != wide {
      let mut lo = s0
      let mut hi = s
      for _ in 0..<64 {
        let m = 0.5 * (lo + hi)
        guard on(m) is Some(x) else { raise self.lost() }
        if self.widens(f, x) == w0 {
          lo = m
        } else {
          hi = m
        }
      }
      guard on(0.5 * (lo + hi)) is Some(x) && self.settle(f, x) is Some(x) else {
        raise self.lost()
      }
      return x
    }
    before = Some((s, wide))
  }
  raise self.lost()
}

///|
/// A piece of the outline: its points in space, its segments in the flat where they are known, and
/// the wall it is of.
priv struct Outlined {
  points : Array[@values.Vec3]
  /// Halfway along its edge from its first point to its third, and from its last to the one two
  /// before it.
  even : (@values.Vec3?, @values.Vec3?)
  segs : Array[@values.Seg2]
  wall : Int32
}

///|
/// The line or arc that an edge from `a` to `b` in the plane `place` is in the flat, if it is one.
fn plain_part(
  e : @brep.Edge,
  a : Double,
  b : Double,
  place : @geom.Rigid3,
  laid : @geom.Rigid2,
) -> Array[@values.Seg2] raise SheetError {
  let back = place.inverse()
  let pts = Array::makei(17, k => {
    let q = back.point(edge_point(e, a + (b - a) * k.to_double() / 16.0))
    laid.point(v2(q.x, q.y))
  })
  let (s, end, q, r) = (pts[0], pts[16], pts[5], pts[10])
  let on = 1.0e-9 + 1.0e-12 * s.dist2(end)
  let line : @values.Seg2 = Line(a=s, b=end)
  if s.dist2(end) > on && pts.all(p => off_seg(line, p) <= on) {
    return [line]
  }
  let (u, v) = (q - s, r - s)
  let den = 2.0 * u.cross2(v)
  guard den.abs() > 1.0e-12 else { return [] }
  let (uu, vv) = (u.dot2(u), v.dot2(v))
  let center = s + v2(v.y * uu - u.y * vv, u.x * vv - v.x * uu).scale(1.0 / den)
  let radius = s.dist2(center)
  guard pts.all(x => (x.dist2(center) - radius).abs() <= on) else { return [] }
  let angle = (x : @values.Vec2) => @det.atan2((x - center).y, (x - center).x)
  let mut sweep = 0.0
  for i in 1..<pts.length() {
    let d = angle(pts[i]) - angle(pts[i - 1]) + PI
    sweep += d - (d / TAU).floor() * TAU - PI
  }
  let n = if sweep.abs() > PI { 2 } else { 1 }
  Array::makei(n, k => {
    Arc(
      center~,
      radius~,
      start=angle(s) + sweep * k.to_double() / n.to_double(),
      sweep=sweep / n.to_double(),
    )
  })
}

///|
/// What the walls `walls` of `now` cut through the sheet, in the flat, and the wall at each edge.
/// `outline`: the sheet's before.
fn shadow(
  r : ShadowReader,
  walls : Array[Int32],
  outline : Array[@values.Region2],
) -> (Array[@values.Region2], Array[(@values.Seg2, Int32)]) raise SheetError {
  let t = r.sheet.t
  let edges : Array[WallEdge] = []
  let seen : Set[Int32] = Set([])
  let mut bounded = false
  let level = r.tol * 10.0
  for f in walls {
    let mut near = false
    let mut far = false
    let depths = []
    for l in at(r.now.faces, f).loops {
      guard l is Edges(edges=used) else { continue }
      for u in used {
        let edge = at(r.now.edges, u.edge)
        guard edge.uses.search_by(o => o.face != f) is Some(i) else { continue }
        let other = edge.uses[i].face
        let samples = rim_points(edge, r.sag)
        let ws = samples.map(s => {
          guard r.sheet.read(s.1) is Some((_, d)) else { raise r.unread() }
          d.w
        })
        depths.append(ws)
        let kind : EdgeKind = if walls.contains(other) {
          Between(Int32::min(f, other), Int32::max(f, other))
        } else if ws.all(w => w.abs() <= level) {
          near = true
          Rim(far=false, wall=f)
        } else if ws.all(w => (w - t).abs() <= level) {
          far = true
          Rim(far=true, wall=f)
        } else {
          bounded = true
          Boundary(wall=f)
        }
        if !seen.contains(u.edge) {
          seen.insert(u.edge)
          edges.push({ e: u.edge, kind, edge, samples, corners: [], })
        }
      }
    }
    if !(near && far) {
      let flat = depths.all(w => (w - depths[0]).abs() <= level)
      raise Refused(
        if flat {
          "leaves a recess in \{r.name}: not supported yet at a slant, on a roll or in a bend"
        } else {
          "leaves walls that are not square to the sheet and don't run through it on \{r.name}: not supported yet (a rounded or chamfered face edge, a drill point)"
        },
      )
    }
  }
  if bounded && (outline.is_empty() || !r.aligned(walls)) {
    raise Refused(
      "reaches the edge of \{r.name}: not supported yet at a slant, on a roll or across a bend",
    )
  }
  for e in edges {
    r.find_corners(e)
  }
  r.corners_between(walls, edges)
  let pieces : Array[Outlined] = []
  for f in walls {
    let open : Array[(@values.Vec3, Int32, Double)] = []
    for i, e in edges {
      for c in e.corners {
        if c.1 == f {
          open.push((edge_point(e.edge, c.0), i, c.0))
        }
      }
    }
    let turned = !open.is_empty()
    while open.pop() is Some((from, i, at_)) {
      let (points, end) = r.follow_fold(
        f,
        from,
        Some((i, at_)),
        open.map(o => o.0),
        edges,
      )
      match end {
        Known(i) => ignore(open.remove(i))
        Found(i, t) => {
          edges[i].corners.push((t, f))
          stable_sort(edges[i].corners, by_place)
        }
      }
      pieces.push({ points, even: (None, None), segs: [], wall: f, })
    }
    if turned {
      continue
    }
    // edges that lean both ways with no corner on them: a fold all round inside the wall
    let wide = []
    let narrow = []
    for e in edges {
      guard e.kind.walls().contains(f) else { continue }
      for s in e.samples {
        guard r.lean(f, s.1) is Some(h) else { raise r.unread() }
        if h > 1.0e-6 {
          wide.push(s.1)
        } else if h < -1.0e-6 {
          narrow.push(s.1)
        }
      }
    }
    let mut pair : (Double, @values.Vec3, @values.Vec3)? = None
    for a in wide {
      for b in narrow {
        let d = a.dist(b)
        if !(pair is Some(p) && p.0 <= d) {
          pair = Some((d, a, b))
        }
      }
    }
    if pair is Some((_, a, b)) {
      let from = r.seed(f, a, b)
      let (points, _) = r.follow_fold(f, from, None, [from], edges)
      pieces.push({ points, even: (None, None), segs: [], wall: f, })
    }
  }
  for edge in edges {
    let (t0, t1) = edge.edge.interval
    let cuts = [t0]
    for c in [..edge.corners.map(c => c.0), t1] {
      if (c - cuts[cuts.length() - 1]).abs() > 1.0e-12 * (t1 - t0).abs() {
        cuts.push(c)
      }
    }
    for i in 1..<cuts.length() {
      let (a, b) = (cuts[i - 1], cuts[i])
      let mid = edge_point(edge.edge, 0.5 * (a + b))
      let kinds = edge.kind.walls()
      if !edge.kind.shows(kinds.map(f => r.widens(f, mid))) {
        continue
      }
      let points = [edge_point(edge.edge, a)]
      let ts = [a]
      for s in edge.samples {
        if s.0 > a && s.0 < b {
          points.push(s.1)
          ts.push(s.0)
        }
      }
      ts.push(b)
      let n = ts.length()
      let even = if n >= 4 {
        (
          Some(edge_point(edge.edge, 0.5 * (a + ts[2]))),
          Some(edge_point(edge.edge, 0.5 * (b + ts[n - 3]))),
        )
      } else {
        (None, None)
      }
      points.push(edge_point(edge.edge, b))
      let inside = [0.25, 0.5, 0.75].map(u => {
        r.sheet.rigid(edge_point(edge.edge, a + (b - a) * u))
      })
      let segs = match inside {
        [Some(k), Some(l), Some(m)] if k == l && l == m =>
          plain_part(edge.edge, a, b, k.0, k.1)
        _ => []
      }
      pieces.push({ points, even, segs, wall: kinds[0], })
    }
  }
  let (loops, behind) = r.assemble(pieces, if bounded { outline } else { [] })
  let regions = nested_loops(loops)
  let reach = if bounded {
    fmax(r.tol * 100.0, r.sag * 2.0)
  } else {
    r.tol * 100.0
  }
  for e in edges {
    guard e.kind is Rim(..) else { continue }
    for s in e.samples {
      guard r.sheet.read(s.1) is Some((_, d)) else { raise r.unread() }
      if !regions.any(g => g.holds(d.at) || outline_distance(g, d.at) <= reach) {
        raise r.overlap()
      }
    }
  }
  (regions, behind)
}

///|
fn ShadowReader::overlap(self : ShadowReader) -> SheetError {
  Refused("its walls on \{self.name} overlap in the flat: not supported yet")
}

///|
/// Whether each wall lies square to a flat panel or along it, a cylinder by its axis.
fn ShadowReader::aligned(self : ShadowReader, walls : Array[Int32]) -> Bool {
  let normals = []
  for p in self.sheet.pieces {
    if p.0 is Slab(place~, ..) {
      normals.push(place.z)
    }
  }
  walls.all(f => {
    let way = match self.now.faces[f].surface {
      Plane(u_axis~, v_axis~, ..) => u_axis.cross(v_axis)
      PlaneThrough(origin~, u_point~, v_point~) =>
        (u_point - origin).cross(v_point - origin)
      Cylinder(frame~, ..) => frame.x_axis.cross(frame.y_axis)
      _ => return false
    }
    guard way.normalized() is Some(w) else { return false }
    normals.any(n => {
      let a = @det.atan2(w.cross(n).len(), w.dot(n))
      a <= 1.0e-4 || a >= PI - 1.0e-4 || (a - PI / 2.0).abs() <= 1.0e-4
    })
  })
}

///|
/// Closed outlines as regions: each inside another is a hole of the smallest around it.
fn nested_loops(
  loops : Array[@values.Loop2],
) -> Array[@values.Region2] raise SheetError {
  let loops = loops.map(l => l.ccw())
  stable_sort(loops, (a, b) => {
    b.signed_area().abs().compare(a.signed_area().abs())
  })
  let regions : Array[@values.Region2] = []
  let solid = (l : @values.Loop2) => {
    ({ outer: l, holes: [], } : @values.Region2)
  }
  for l in loops {
    let p = at(l.segs, 0).point_at(0.5)
    let mut around = -1
    for i, g in regions {
      if solid(g.outer).holds(p) {
        around = i
      }
    }
    if around >= 0 && !regions[around].holes.any(h => solid(h.ccw()).holds(p)) {
      regions[around].holes.push(l.run_back())
    } else {
      regions.push(solid(l))
    }
  }
  regions
}

///|
/// What a cut says that ends inside the thickness and goes through all the same.
pub const NO_FLOOR : String = "ends inside the sheet's thickness where it runs along the sheet, but goes right through there, as in SolidCraft; for a groove with a floor, cut it before the bend. SolidCraft refuses some such cuts, and may not unfold the sheet when one is centred exactly where a bend starts"

///|
/// Points where the wall `s` runs along the sheet of `carrier`, its normal square to it: on lines
/// that reach as far as `rim`, points of the wall's edges, or single ones.
fn Carrier::met_flat(
  self : Carrier,
  s : @brep.Surface,
  rim : Array[@values.Vec3],
) -> Array[@values.Vec3] {
  let line = (o : @values.Vec3, dir : @values.Vec3) => {
    let mut lo = @double.infinity
    let mut hi = -@double.infinity
    for p in rim {
      let t = (p - o).dot(dir)
      lo = fmin(lo, t)
      hi = fmax(hi, t)
    }
    guard lo < hi && hi.is_finite() && lo.is_finite() else { return [] }
    Array::makei(WALL_STEPS - 1, k => {
      o +
      dir.scale(lo + (hi - lo) * (k + 1).to_double() / WALL_STEPS.to_double())
    })
  }
  let unit = (a : @values.Vec3, b : @values.Vec3) => a.cross(b).normalized()
  let flat = (o : @values.Vec3, n : @values.Vec3?) => {
    // (in a flat piece such a wall is a floor all over: `refuse_floor`)
    guard self is Roll(axis~, along~, ..) &&
      n is Some(n) &&
      n.dot(along).abs() <= 1.0e-6 else {
      return []
    }
    line(axis.o + n.scale((o - axis.o).dot(n)), along)
  }
  match s {
    Plane(origin~, u_axis~, v_axis~) => flat(origin, unit(u_axis, v_axis))
    PlaneThrough(origin~, u_point~, v_point~) =>
      flat(origin, unit(u_point - origin, v_point - origin))
    Cylinder(frame~, radius~) => {
      guard unit(frame.x_axis, frame.y_axis) is Some(a) else { return [] }
      match self {
        Slab(place~, ..) => {
          guard place.z.dot(a).abs() <= 1.0e-6 &&
            (place.z - a.scale(place.z.dot(a))).normalized() is Some(n) else {
            return []
          }
          [
            ..line(frame.origin + n.scale(radius), a),
            ..line(frame.origin - n.scale(radius), a),
          ]
        }
        Roll(axis~, along~, ..) => {
          let off = frame.origin - axis.o
          let across = a.cross(along)
          if across.len() <= 1.0e-6 {
            guard (off - a.scale(off.dot(a))).normalized() is Some(n) else {
              return []
            }
            return [
              ..line(frame.origin + n.scale(radius), a),
              ..line(frame.origin - n.scale(radius), a),
            ]
          }
          guard across.normalized() is Some(n) else { return [] }
          // the cylinder's axis where it passes the bend's nearest
          let t = off.cross(along).dot(across) / across.dot(across)
          let near = frame.origin - a.scale(t)
          [near + n.scale(radius), near - n.scale(radius)]
        }
        Flare(_) => []
      }
    }
    _ => []
  }
}

///|
/// How many steps a line along a wall is looked at in.
const WALL_STEPS : Int32 = 64

///|
/// The lines along a round wall nearest the two sides of a flat piece it leans in: where each starts
/// on the face that reaches as far as `rim`, a step along it, and how much deeper each step is.
fn Carrier::leaning_lines(
  self : Carrier,
  s : @brep.Surface,
  rim : Array[@values.Vec3],
) -> Array[(@values.Vec3, @values.Vec3, Double)] {
  guard s is Cylinder(frame~, radius~) &&
    self is Slab(place~, ..) &&
    frame.x_axis.cross(frame.y_axis).normalized() is Some(a) else {
    return []
  }
  let lean = place.z.dot(a)
  guard lean.abs() > 1.0e-6 && (place.z - a.scale(lean)).normalized() is Some(n) else {
    return []
  }
  let mut lo = @double.infinity
  let mut hi = -@double.infinity
  for p in rim {
    let t = (p - frame.origin).dot(a)
    lo = fmin(lo, t)
    hi = fmax(hi, t)
  }
  guard lo < hi && hi.is_finite() && lo.is_finite() else { return [] }
  let step = (hi - lo) / WALL_STEPS.to_double()
  [n.scale(radius), n.scale(-radius)].map(off => {
    (frame.origin + off + a.scale(lo), a.scale(step), step * lean)
  })
}

///|
/// Whether one of `walls` runs along the sheet somewhere inside its thickness, in the pieces
/// `reach`, or leans so little that it ends there: what it leaves standing the shadow takes too.
fn ShadowReader::ends_inside(
  self : ShadowReader,
  walls : Array[Int32],
  reach : Set[Int32],
) -> Bool {
  let level = self.tol * 10.0
  for f in walls {
    guard self.now.faces.get(f) is Some(face) else { continue }
    let rim = []
    for ring in self.rings.get(f).unwrap_or([]) {
      rim.append(ring)
    }
    for k in reach {
      guard self.sheet.pieces.get(k) is Some((carrier, _)) else { continue }
      for p in carrier.met_flat(face.surface, rim) {
        if self.sheet.read(p) is Some((on, d)) &&
          on == k &&
          d.w > level &&
          d.w < self.sheet.t - level &&
          self.contains(f, p) {
          return true
        }
      }
      for line in carrier.leaning_lines(face.surface, rim) {
        let (start, step, deeper) = line
        // how deep the wall is at each step, where it is inside the thickness
        let depths = Array::makei(WALL_STEPS + 1, i => {
          let p = start + step.scale(i.to_double())
          guard self.sheet.read(p) is Some((on, d)) &&
            d.w > level &&
            d.w < self.sheet.t - level &&
            self.contains(f, p) else {
            return None
          }
          Some((on, d.w))
        })
        for i, here in depths {
          guard here is Some((on, w)) && on == k else { continue }
          for way in [1, -1] {
            // It ends before it comes out at a side.
            let next = w + deeper * way.to_double()
            if next > level &&
              next < self.sheet.t - level &&
              depths.get(i + way).unwrap_or(None) is None {
              return true
            }
          }
        }
      }
    }
  }
  false
}

///|
/// Refuses the flat face `f` of `now` where it is a floor in a panel's thickness: a recess that
/// reaches into a bend has no one place in the flat.
fn Sheet::refuse_floor(
  self : Sheet,
  now : @brep.Brep,
  f : Int32,
  sag : Double,
  level : Double,
) -> Unit raise SheetError {
  let t = self.rule.thickness
  let points = []
  for l in at(now.faces, f).loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      for p in rim_points(at(now.edges, u.edge), sag) {
        points.push(p.1)
      }
    }
  }
  for i, place in self.all_charts() {
    if at(self.panels, i).wound is Some(_) {
      continue
    }
    let back = place.inverse()
    let depths = points.map(p => back.point(p).z)
    guard depths.get(0) is Some(depth) else { continue }
    if depths.all(z => (z - depth).abs() <= level) &&
      depth >= -level &&
      depth <= t + level {
      raise Refused(
        "leaves a recess reaching into a bend from \{shown_name(at(self.panels, i))}: not supported yet",
      )
    }
  }
}

///|
/// The sheet with what `now`, its body after a cut, lost to walls that cross its bends at a slant
/// or in a curve.
fn Sheet::read_across(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  now : @brep.Brep,
  names : Array[String],
  feature : String,
) -> Made raise SheetError {
  let was = self.body(feature~).body
  let size = size_of_body(was)
  let tol = fmin(fmax(size * 1.0e-7, 1.0e-7), 1.0e-3)
  let sag = fmax(size * 1.0e-4, 1.0e-4)
  let sheet = self.folded_pieces(flat, pieces)
  let outline = union_all(pieces.map(p => p.1))
  let t = self.rule.thickness
  // the faces the cut made: neither on the sheet's sides nor all along its outline
  let walls = []
  for f, face in now.faces {
    let mut over = true
    let mut under = true
    let mut old = true
    for l in face.loops {
      guard l is Edges(edges~) else {
        raise NotCovered("a cut with a wall that ends in a point")
      }
      for u in edges {
        let e = at(now.edges, u.edge)
        // a line may cross the sheet between two points of a side or of the outline
        let middle = edge_point(e, (e.interval.0 + e.interval.1) / 2.0)
        for p in [..rim_points(e, sag).map(p => p.1), middle] {
          guard sheet.read(p) is Some((_, d)) else {
            raise NotCovered(NOT_SQUARE)
          }
          over = over && d.w.abs() <= tol * 10.0
          under = under && (d.w - t).abs() <= tol * 10.0
          old = old &&
            outline.any(r => outline_distance(r, d.at) <= tol * 100.0)
        }
      }
    }
    if !over && !under && !old {
      guard face.surface is (Plane(..) | PlaneThrough(..) | Cylinder(..)) else {
        raise NotCovered("a cut that crosses a bend with walls like these")
      }
      walls.push(f)
    }
  }
  // each the walls of one cut through the sheet, which meet along edges
  let left = walls.copy()
  let has_rolls = self.panels.any(p => p.wound is Some(_))
  // flat panels cut square, out to their edges
  let square = []
  let gone : Array[@values.Region2] = []
  let edges : Array[(@values.Seg2, String)] = []
  let mut ends_inside = false
  while left.pop() is Some(first) {
    let group = [first]
    let mut i = 0
    while i < group.length() {
      for l in now.faces[group[i]].loops {
        guard l is Edges(edges~) else { continue }
        for u in edges {
          for o in at(now.edges, u.edge).uses {
            if left.search_by(f => f == o.face) is Some(k) {
              group.push(left.remove(k))
            }
          }
        }
      }
      i += 1
    }
    group.sort()
    let rings : Map[Int32, Array[Array[@values.Vec3]]] = Map([])
    let reach : Set[Int32] = Set([])
    for f in group {
      let own = []
      for l in now.faces[f].loops {
        guard l is Edges(edges~) else { continue }
        let ring = []
        for u in edges {
          let e = at(now.edges, u.edge)
          for p in rim_points(e, sag) {
            if sheet.read(p.1) is Some((k, _)) {
              reach.insert(k)
            }
          }
          let points = rim_points(e, tol * 10.0).map(p => p.1)
          if !u.forward {
            points.rev_in_place()
          }
          ring.append(points)
        }
        own.push(ring)
      }
      rings[f] = own
    }
    let named = []
    let mut rolled = false
    for k, p in pieces {
      if !reach.contains(k) {
        continue
      }
      rolled = rolled || !(sheet.pieces[k].0 is Slab(..))
      let name = match p.0 {
        OfPanel(i) | TabOf(panel=i, ..) => shown_name(at(self.panels, i))
        OfZone(z) => "bend \{z + 1}"
      }
      if !named.contains(name) {
        named.push(name)
      }
    }
    let name = match named {
      [] => "the sheet"
      [one] => one
      [.. rest, last] => "\{rest.to_owned().join(", ")} and \{last}"
    }
    let r : ShadowReader = {
      now,
      ways: facings(now),
      sheet,
      name,
      tol,
      sag,
      step: fmax(fmin(size_of_body(now) * 0.01, 1.0), sag * 10.0),
      rings,
    }
    let several = named.length() > 1
    let across = several || rolled
    // in one panel only, an outline that reaches the sheet's is refused, as there
    let (regions, behind) = shadow(r, group, if several { outline } else { [] }) catch {
      Refused(_) as e =>
        match [..reach] {
          // the panel's two sides tell what went through it
          [k] if !across &&
            has_rolls &&
            at(pieces, k).0 is (OfPanel(i) | TabOf(panel=i, ..)) => {
            if !square.contains(i) {
              square.push(i)
            }
            continue
          }
          _ => raise if across { e } else { NotCovered(NOT_SQUARE) }
        }
      e => raise e
    }
    if across && r.ends_inside(group, reach) {
      ends_inside = true
    }
    // a floor that runs out through a bend meets both sides, as a wall does
    if across {
      for f in group {
        self.refuse_floor(now, f, sag, tol * 10.0)
      }
    }
    for g in regions {
      if gone.any(o => !common(o, g).is_empty()) {
        raise NotCovered("cuts across a bend that overlap in the flat")
      }
    }
    gone.append(regions)
    for b in behind {
      edges.push((b.0, names.get(b.1).unwrap_or("")))
    }
  }
  // what the shadow takes besides
  let slack = area_of(gone) * t
  let across = gone.copy()
  for i in square {
    let (more, behind) = self.gone_square(i, flat, pieces, now)
    for g in more {
      let met = area_of([g]) - area_of(minus([g], across))
      if met >= area_of([g]) - AGREES {
        continue
      }
      guard met <= AGREES else {
        raise NotCovered("cuts across a bend that overlap in the flat")
      }
      gone.push(g)
    }
    for b in behind {
      edges.push((b.0, names.get(b.1).unwrap_or("")))
    }
  }
  if gone.is_empty() {
    raise NotCovered(NOT_SQUARE)
  }
  let made = self.cut_flat(flat, pieces, gone, edges, now, feature, slack)
  if ends_inside {
    { ..made, notes: [..made.notes, NO_FLOOR], }
  } else {
    made
  }
}
