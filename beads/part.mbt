// A part as a weld asks about it: its faces and edges near a point.

///|
/// How close counts as touching.
pub const TOUCH = 0.05

///|
/// A body where it lies in the design.
pub struct Part {
  name : String
  brep : @brep.Brep
  priv mut caster : @boolean.Caster?
  priv mut nearness : @faces.Nearness?
  priv mut lines : Array[(Array[Int32], Array[Vec3])]?
  priv mut box : (Vec3, Vec3)?
  /// The angles round edges go from and to, by edge.
  priv arcs : Map[Int32, (Double, Double)]
  /// The bead this is a pass of, counted from 1; 0 for no pass.
  priv mut pass_of : Int32
  /// The pieces it was glued from, lying apart.
  priv mut made_of : Array[Part]
  /// A simpler body that holds it, asked where it can't be intersected itself.
  priv mut held_in : Part?
}

///|
pub fn Part::new(name : String, brep : @brep.Brep) -> Part {
  {
    name,
    brep,
    caster: None,
    nearness: None,
    lines: None,
    box: None,
    arcs: Map([]),
    pass_of: 0,
    made_of: [],
    held_in: None,
  }
}

///|
fn Part::caster(self : Part) -> @boolean.Caster raise Refusal {
  if self.caster is Some(c) {
    return c
  }
  let c = made(() => @boolean.Caster::new(self.brep))
  self.caster = Some(c)
  c
}

///|
/// How near a face a point is for its round edges to be asked themselves.
const ROUND_EDGE = 2.0

///|
/// How far `p` is from each face.
fn Part::distances(self : Part, p : Vec3) -> Array[Double] raise Refusal {
  let near = match self.nearness {
    Some(n) => n
    None => {
      let n = made(() => @faces.Nearness::of(self.brep))
      self.nearness = Some(n)
      n
    }
  }
  let far = made(() => near.distances(p))
  // the faces are read from a mesh, which leaves a round edge by its chords
  for i, edge in self.brep.edges {
    guard edge.curve is Circle(frame~, radius~) &&
      edge.uses.any(u => far[u.face] > 1.0e-9 && far[u.face] < ROUND_EDGE) else {
      continue
    }
    let v = p - frame.origin
    let (x, y) = (dot(v, frame.x_axis), dot(v, frame.y_axis))
    let around = @det.atan2(y, x)
    let (from, to) = self.arc(i, frame)
    let turns = ((from - around) / (2.0 * PI)).ceil()
    if around + 2.0 * PI * turns > to {
      continue
    }
    let up = dot(v, cross(frame.x_axis, frame.y_axis))
    let off = @det.hypot((x * x + y * y).sqrt() - radius, up)
    for u in edge.uses {
      far[u.face] = far[u.face].min(off)
    }
  }
  far
}

///|
/// The angles round `frame` the round edge `i` goes from and to.
fn Part::arc(
  self : Part,
  i : Int32,
  frame : @brep.Frame,
) -> (Double, Double) raise Refusal {
  let edge = self.brep.edges[i]
  if edge.curve is Circle(radius~, ..) && edge.nurbs is None {
    return (edge.interval.0 / radius, edge.interval.1 / radius)
  }
  if self.arcs.get(i) is Some(arc) {
    return arc
  }
  // its interval is a spline's: read off points on it
  let mut from = 0.0
  let mut to = 0.0
  for k, q in self.rim(i) {
    let v = q - frame.origin
    let at = @det.atan2(dot(v, frame.y_axis), dot(v, frame.x_axis))
    if k == 0 {
      from = at
      to = at
    } else {
      let step = at - to
      to += step - 2.0 * PI * (step / (2.0 * PI)).round()
    }
  }
  let arc = (from.min(to), from.max(to))
  self.arcs[i] = arc
  arc
}

///|
/// Each edge: the faces beside it, and points along it.
pub fn Part::edges(
  self : Part,
) -> Array[(Array[Int32], Array[Vec3])] raise Refusal {
  if self.lines is Some(lines) {
    return lines
  }
  let size = @tess.body_size(self.brep)
  let tolerance = @mesh.MeshTolerance::display(size)
  let lines = []
  for i, edge in self.brep.edges {
    let faces = []
    for use_ in edge.uses {
      if !faces.contains(use_.face) {
        faces.push(use_.face)
      }
    }
    let points = made(() => {
      @tess.edge_curve_points(self.brep, i, tolerance, size)
    })
    lines.push((faces, points))
  }
  self.lines = Some(lines)
  lines
}

///|
/// Points along an edge, close together on a curved one.
fn Part::rim(self : Part, edge : Int32) -> Array[Vec3] raise Refusal {
  let one = self.brep.edges[edge]
  if one.curve is Line(..) {
    return self.edges()[edge].1
  }
  let points = made(() => {
    @tess.curve_points(one.parameters(), one.interval, {
      chord: 1.0e-5,
      angle: Some(0.02),
    })
  })
  if one.vertices.0 == one.vertices.1 {
    points[points.length() - 1] = points[0]
  }
  points
}

///|
/// The box round the body.
fn Part::bounds(self : Part) -> (Vec3, Vec3) raise Refusal {
  if self.box is Some(box) {
    return box
  }
  let caster = self.caster()
  let mut lo = vec3(1.0e300, 1.0e300, 1.0e300)
  let mut hi = -lo
  for i in 0..<self.brep.faces.length() {
    let (a, b) = made(() => caster.face_box(i))
    lo = vec3(lo.x.min(a.x), lo.y.min(a.y), lo.z.min(a.z))
    hi = vec3(hi.x.max(b.x), hi.y.max(b.y), hi.z.max(b.z))
  }
  self.box = Some((lo, hi))
  (lo, hi)
}

///|
/// Whether the box round the body lies farther than `reach` from `p`.
fn Part::beyond(self : Part, p : Vec3, reach : Double) -> Bool raise Refusal {
  let (lo, hi) = self.bounds()
  p.x < lo.x - reach ||
  p.y < lo.y - reach ||
  p.z < lo.z - reach ||
  p.x > hi.x + reach ||
  p.y > hi.y + reach ||
  p.z > hi.z + reach
}

///|
/// How far `p` is from the body's faces; infinite past `reach`.
fn Part::distance(
  self : Part,
  p : Vec3,
  reach : Double,
) -> Double raise Refusal {
  if self.beyond(p, reach) {
    return @double.infinity
  }
  self.distances(p).fold(init=@double.infinity, (a, b) => a.min(b))
}

///|
/// The face nearest `p` within `reach`.
fn Part::face_within(
  self : Part,
  p : Vec3,
  reach : Double,
  tight~ : Bool = false,
) -> Int32? raise Refusal {
  if self.beyond(p, reach) {
    return None
  }
  let mut best : (Int32, Double)? = None
  for i, d in self.distances(p) {
    if d > reach {
      continue
    }
    if best is Some(b) {
      let same = tight && (d - b.1).abs() <= SAME_DISTANCE
      if (if same { !self.loose(b.0) || self.loose(i) } else { d >= b.1 }) {
        continue
      }
    }
    best = Some((i, d))
  }
  best.map(b => b.0)
}

///|
/// Two faces nearer to equally far than this are equally far.
const SAME_DISTANCE = 1.0e-12

///|
/// Whether a flat face's surface runs on past its outline, as an end of a swept body does. At an
/// edge the original finds the other face, whose surface ends there.
fn Part::loose(self : Part, face : Int32) -> Bool raise Refusal {
  let f = self.brep.faces[face]
  let (origin, x, y) = match f.surface {
    Plane(origin~, u_axis~, v_axis~) => (origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (origin, u_point - origin, v_point - origin)
    _ => return false
  }
  if f.nurbs is Some(_) {
    return false
  }
  let mut far = @double.neg_infinity
  for e in self.edges() {
    if e.0.contains(face) {
      for p in e.1 {
        far = far.max(dot(p - origin, x) / dot(x, x))
      }
    }
  }
  far < f.domain.0.1 - 1.0e-6 * (f.domain.0.1 - f.domain.0.0) &&
  dot(x, y).abs() < 1.0e-9
}

///|
fn Part::flat(self : Part, face : Int32) -> Bool raise Refusal {
  let caster = self.caster()
  made(() => caster.flat(face))
}

///|
fn Part::normal(self : Part, face : Int32, at : Vec3) -> Vec3 raise Refusal {
  let caster = self.caster()
  made(() => caster.outward(face, at))
}

///|
/// The point of a face nearest `p`, where that is within `reach`.
fn Part::nearest(
  self : Part,
  face : Int32,
  p : Vec3,
  reach : Double,
) -> Vec3? raise Refusal {
  if self.beyond(p, reach) {
    return None
  }
  let d = self.distances(p)[face]
  if d > reach {
    return None
  }
  if self.flat(face) {
    let n = self.normal(face, p)
    guard self
      .edges()
      .iter()
      .find_first(e => e.0.contains(face) && !e.1.is_empty())
      is Some(e) else {
      return None
    }
    let q = p - n.scale(dot(p - e.1[0], n))
    if self.distances(q)[face] <= 1.0e-7 {
      return Some(q)
    }
    return self.on_outline(face, p).map(near => near.1)
  }
  let caster = self.caster()
  let slack = 1.0e-7 * (1.0 + d)
  let foot = match self.brep.faces[face].surface {
    Cylinder(frame~, radius~) => {
      let axis = cross(frame.x_axis, frame.y_axis)
      let v = p - frame.origin
      let up = axis.scale(dot(v, axis))
      unit(v - up).map(out => frame.origin + up + out.scale(radius))
    }
    _ => None
  }
  // one nearer than the face is lies past its end
  if foot is Some(q) && (length(q - p) - d).abs() <= 10.0 * slack {
    return Some(q)
  }
  // else on its outline
  let outline = self.on_outline(face, p)
  // on an end square to the axis exactly, not on the chord of its rim
  if foot is Some(foot) &&
    outline is Some((_, q)) &&
    self.brep.faces[face].surface is Cylinder(frame~, ..) {
    let axis = cross(frame.x_axis, frame.y_axis)
    let square = foot + axis.scale(dot(q - foot, axis))
    if (length(square - p) - d).abs() <= 10.0 * slack {
      return Some(square)
    }
  }
  match outline {
    Some((far, q)) if far <= d + 1.0e-3 * (1.0 + d) => Some(q)
    _ if foot is Some(q) && length(q - p) <= d + slack => Some(q)
    _ =>
      match made(() => caster.on_face(face, p, 1.0e-6)) {
        true => Some(p)
        false => uncovered("a weld beside a curved face")
      }
  }
}

///|
/// The point of a face's edges nearest `p`, and how far it is.
fn Part::on_outline(
  self : Part,
  face : Int32,
  p : Vec3,
) -> (Double, Vec3)? raise Refusal {
  let mut best : (Double, Vec3)? = None
  for e in self.edges() {
    if e.0.contains(face) &&
      on_chain(p, e.1) is Some(near) &&
      (best is None || (best is Some(b) && near.0 < b.0)) {
      best = Some(near)
    }
  }
  best
}

///|
/// The point of a face nearest `p` within `reach`, and the face's normal there.
fn Part::on(
  self : Part,
  face : Int32,
  p : Vec3,
  reach : Double,
) -> (Vec3, Vec3)? raise Refusal {
  match self.nearest(face, p, reach) {
    Some(q) => Some((q, self.normal(face, q)))
    None => None
  }
}

///|
fn Part::touches(self : Part, p : Vec3) -> Bool raise Refusal {
  self.face_within(p, TOUCH) is Some(_)
}

///|
fn Part::inside(self : Part, p : Vec3) -> Bool raise Refusal {
  !self.beyond(p, 0.0) && made(() => @boolean.contains(self.brep, [p]))[0]
}

///|
/// Where the half line from `p` along the unit `d` meets the body, nearest first.
fn Part::hits(
  self : Part,
  p : Vec3,
  d : Vec3,
) -> Array[@boolean.Hit] raise Refusal {
  let caster = self.caster()
  let hits = made(() => caster.hits(p, d))
  hits.sort_by((a, b) => a.distance.compare(b.distance))
  hits
}

///|
fn Part::volume(self : Part) -> Double raise Refusal {
  made(() => {
    @boolean.measure(self.brep).0 catch {
      NotCovered(_) => @tess.measure(self.brep).volume
      e => raise e
    }
  })
}

///|
/// `a op b`; `None` where nothing is left.
fn combined(a : Part, b : Part, op : @boolean.Op) -> Part? raise Refusal {
  made(() => @boolean.boolean(a.brep, b.brep, op)).body.map(brep => {
    let one = Part::new(a.name, brep)
    // what is left of a pass is still one of its bead's
    if !(op is Union) {
      one.pass_of = a.pass_of
    }
    one
  })
}

///|
/// What two bodies share. One glued from pieces that can't be intersected whole is tried piece by
/// piece: none of them sharing anything is an answer too. So is a share of up to `least` between the
/// simpler bodies that hold them.
fn shared_by(a : Part, b : Part, least : Double) -> Part? raise Refusal {
  combined(a, b, Intersection) catch {
    NotCovered(_) as why => {
      if a.held_in is Some(_) || b.held_in is Some(_) {
        let (p, q) = (a.held_in.unwrap_or(a), b.held_in.unwrap_or(b))
        if combined(p, q, Intersection) is Some(common) &&
          common.volume() > least {
          raise why
        }
        return None
      }
      if a.made_of.is_empty() && b.made_of.is_empty() {
        raise why
      }
      for p in (if a.made_of.is_empty() { [a] } else { a.made_of }) {
        for q in (if b.made_of.is_empty() { [b] } else { b.made_of }) {
          if boxes_meet(p, q) && combined(p, q, Intersection) is Some(_) {
            raise why
          }
        }
      }
      None
    }
    e => raise e
  }
}

///|
/// Whether `p` lies on edge `index`, within a touch.
pub fn Part::on_edge(
  self : Part,
  index : Int32,
  p : Vec3,
) -> Bool raise Refusal {
  index >= 0 &&
  index < self.brep.edges.length() &&
  on_chain(p, self.rim(index)) is Some((d, _)) &&
  d <= TOUCH
}

///|
/// Whether `p` lies on face `index`, within a touch.
pub fn Part::on_face(
  self : Part,
  index : Int32,
  p : Vec3,
) -> Bool raise Refusal {
  self.distances(p).get(index) is Some(d) && d <= TOUCH
}

///|
/// The middle of an edge along its length.
pub fn Part::edge_middle(self : Part, index : Int32) -> Vec3 raise Refusal {
  let points = self.edges()[index].1
  let mut total = 0.0
  for i in 0..<(points.length() - 1) {
    total += length(points[i + 1] - points[i])
  }
  let mut left = total / 2.0
  for i in 0..<(points.length() - 1) {
    let d = points[i + 1] - points[i]
    let l = length(d)
    if left <= l && l > 0.0 {
      return points[i] + d.scale(left / l)
    }
    left -= l
  }
  points[0]
}

///|
/// A point of a face well inside it: the middle of its roomiest triangle.
pub fn Part::middle(self : Part, face : Int32) -> Vec3 raise Refusal {
  let mesh = made(() => @tess.tessellate(self.brep, Display(Normal)))
  let mut best = vec3(0.0, 0.0, 0.0)
  let mut widest = -1.0
  for k, t in mesh.triangles {
    if mesh.face_of_triangle[k] != face {
      continue
    }
    let a = mesh.positions[t.0]
    let b = mesh.positions[t.1]
    let c = mesh.positions[t.2]
    let (la, lb, lc) = (length(b - c), length(c - a), length(a - b))
    let around = la + lb + lc
    let radius = length(cross(b - a, c - a)) / around
    if radius > widest {
      widest = radius
      best = (a.scale(la) + b.scale(lb) + c.scale(lc)).scale(1.0 / around)
    }
  }
  if widest < 0.0 {
    uncovered("a weld on a face with no area")
  }
  best
}

///|
/// Whether `p`, in the plane of a flat face, lies over one of its holes, clear of the outline.
fn Part::over_hole(self : Part, face : Int32, p : Vec3) -> Bool raise Refusal {
  let loops = self.brep.faces[face].loops
  if loops.length() < 2 || !self.flat(face) {
    return false
  }
  let n = self.normal(face, p)
  guard unit(cross(n, vec3(n.y, n.z, n.x + 1.0))) is Some(x) else {
    return false
  }
  let y = cross(n, x)
  // how many of the loops go round the point: the outline and one hole
  let mut round = 0
  for one in loops {
    guard one is Edges(edges~) else { continue }
    let mut turn = 0.0
    for e in edges {
      let points = self.edges()[e.edge].1
      for i in 0..<(points.length() - 1) {
        let (a, b) = (points[i] - p, points[i + 1] - p)
        let (a, b) = if e.forward { (a, b) } else { (b, a) }
        let (ax, ay, bx, by) = (dot(a, x), dot(a, y), dot(b, x), dot(b, y))
        turn += @det.atan2(ax * by - ay * bx, ax * bx + ay * by)
      }
    }
    if turn.abs() > PI {
      round += 1
    }
  }
  round >= 2
}

///|
/// Which loop of a face is its outline: the one that reaches farthest.
fn Part::outline(self : Part, face : Int32) -> Int32 raise Refusal {
  let mut best = 0
  let mut widest = -1.0
  for k, one in self.brep.faces[face].loops {
    guard one is Edges(edges~) else { continue }
    let mut lo = vec3(1.0e300, 1.0e300, 1.0e300)
    let mut hi = -lo
    for e in edges {
      for p in self.edges()[e.edge].1 {
        lo = vec3(lo.x.min(p.x), lo.y.min(p.y), lo.z.min(p.z))
        hi = vec3(hi.x.max(p.x), hi.y.max(p.y), hi.z.max(p.z))
      }
    }
    let wide = length(hi - lo)
    if wide > widest {
      widest = wide
      best = k
    }
  }
  best
}

///|
/// Where a line in the plane of a flat face crosses the face's rim, from `root`, in order, and how
/// steeply: the sine of the angle there.
fn Part::crossings(
  self : Part,
  face : Int32,
  root : Vec3,
  along : Vec3,
) -> Array[(Double, Double)] raise Refusal {
  let n = self.normal(face, root)
  let side = cross(n, along)
  let out = []
  for i, e in self.edges() {
    if !e.0.contains(face) {
      continue
    }
    let one = self.brep.edges[i]
    if !(one.curve is Line(..)) {
      self.curve_crossings(i, root, along, side, out)
      continue
    }
    for i in 0..<(e.1.length() - 1) {
      let (p, q) = (e.1[i] - root, e.1[i + 1] - root)
      let (a, b) = (dot(p, side), dot(q, side))
      if a.abs() > ON_FACE && b.abs() > ON_FACE && a * b > 0.0 {
        continue
      }
      let (s, t) = (dot(p, along), dot(q, along))
      if a != b {
        out.push(
          (
            if s == t {
              s
            } else {
              s + (t - s) * (a / (a - b))
            },
            (b - a).abs() / length(q - p),
          ),
        )
      }
    }
  }
  out.sort_by((a, b) => a.0.compare(b.0))
  out
}

///|
/// Into how many parts a curved edge is cut to look for its crossings with a line.
const CURVE_CUTS = 128

///|
fn Part::curve_crossings(
  self : Part,
  edge : Int32,
  root : Vec3,
  along : Vec3,
  side : Vec3,
  out : Array[(Double, Double)],
) -> Unit raise Refusal {
  let one = self.brep.edges[edge]
  let curve = one.parameters()
  let (first, last) = one.interval
  // the points along a stretch of the curve run from its start to its end
  let at = (t : Double) => {
    let (stretch, end) = if t < last {
      ((t, last), false)
    } else {
      ((first, last), true)
    }
    let points = made(() => {
      @tess.curve_points(curve, stretch, { chord: 1.0e3, angle: None, })
    })
    points[if end { points.length() - 1 } else { 0 }] - root
  }
  let place = (k : Int32) => {
    first + (last - first) * k.to_double() / CURVE_CUTS.to_double()
  }
  let mut from = at(first)
  for k in 0..<CURVE_CUTS {
    let to = at(place(k + 1))
    let below = dot(from, side) < 0.0
    if below != (dot(to, side) < 0.0) {
      let mut lo = place(k)
      let mut hi = place(k + 1)
      for _ in 0..<HALVINGS {
        let mid = 0.5 * (lo + hi)
        if (dot(at(mid), side) < 0.0) == below {
          lo = mid
        } else {
          hi = mid
        }
      }
      let chord = to - from
      let step = (place(k + 1) - place(k)) * 1.0e-3
      let beside = at((lo - step).max(first.min(last))) -
        at((lo + step).min(first.max(last)))
      let run = if length(beside) > 0.0 { beside } else { chord }
      out.push(
        (dot(at(0.5 * (lo + hi)), along), dot(run, side).abs() / length(run)),
      )
    }
    from = to
  }
}

///|
/// The edge nearest `p`, within a touch.
pub fn Part::edge_at(self : Part, p : Vec3) -> Int32? raise Refusal {
  let mut best : (Int32, Double)? = None
  for i, e in self.edges() {
    if on_chain(p, e.1) is Some((d, _)) &&
      d <= TOUCH &&
      !(best is Some((_, least)) && least <= d) {
      best = Some((i, d))
    }
  }
  best.map(b => b.0)
}

///|
/// The face nearest `p`, within a touch.
pub fn Part::face_at(self : Part, p : Vec3) -> Int32? raise Refusal {
  self.face_within(p, TOUCH, tight=true)
}

///|
/// A straight edge of a flat face: a point on it, and the way into the face square to it.
pub struct FaceEdge {
  origin : Vec3
  inward : Vec3
}

///|
/// An edge of a flat face; `None` where either isn't straight or it doesn't bound the face.
pub fn Part::face_edge(
  self : Part,
  edge : Int32,
  face : Int32,
) -> FaceEdge? raise Refusal {
  let (beside, points) = self.edges()[edge]
  if !beside.contains(face) || !self.flat(face) || points.length() < 2 {
    return None
  }
  let (a, b) = (points[0], points[points.length() - 1])
  guard unit(b - a) is Some(along) &&
    points.iter().all(p => length(p - on_segment(p, a, b)) <= 1.0e-9) else {
    return None
  }
  let middle = between(a, b, 0.5)
  guard unit(cross(self.normal(face, middle), along)) is Some(side) else {
    return None
  }
  let step = (0.01 * length(b - a)).min(1.0e-3)
  for d in [side, -side] {
    if self.distances(middle + d.scale(step))[face] <= step * 0.1 {
      return Some({ origin: a, inward: d, })
    }
  }
  None
}

///|
/// How far `p` is from an edge.
pub fn Part::edge_distance(
  self : Part,
  edge : Int32,
  p : Vec3,
) -> Double raise Refusal {
  match on_chain(p, self.rim(edge)) {
    Some((d, _)) => d
    None => @double.infinity
  }
}

///|
/// The point of a face nearest `p`.
pub fn Part::nearest_on(
  self : Part,
  face : Int32,
  p : Vec3,
) -> Vec3? raise Refusal {
  self.nearest(face, p, 1.0e9)
}
