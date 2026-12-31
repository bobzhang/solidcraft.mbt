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
}

///|
pub fn Part::new(name : String, brep : @brep.Brep) -> Part {
  { name, brep, caster: None, nearness: None, lines: None, box: None, }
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
  made(() => near.distances(p))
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
) -> Int32? raise Refusal {
  if self.beyond(p, reach) {
    return None
  }
  let mut best : (Int32, Double)? = None
  for i, d in self.distances(p) {
    if d <= reach && (best is None || (best is Some(b) && d < b.1)) {
      best = Some((i, d))
    }
  }
  best.map(b => b.0)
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
/// The point of a flat face's surface nearest `p`. The surface ends where the face's parameters
/// do: at a wall's edges, but some way out from a cap's.
fn Part::on_flat(self : Part, face : Int32, p : Vec3) -> Vec3? raise Refusal {
  let f = self.brep.faces[face]
  if f.nurbs is None {
    let on = match f.surface {
      Plane(origin~, u_axis~, v_axis~) => Some((origin, u_axis, v_axis))
      PlaneThrough(origin~, u_point~, v_point~) =>
        Some((origin, u_point - origin, v_point - origin))
      _ => None
    }
    if on is Some((origin, x, y)) && dot(x, y).abs() < 1.0e-9 {
      let ((u0, u1), (v0, v1)) = f.domain
      let at = (axis : Vec3, lo : Double, hi : Double) => {
        (dot(p - origin, axis) / dot(axis, axis)).max(lo).min(hi)
      }
      return Some(origin + x.scale(at(x, u0, u1)) + y.scale(at(y, v0, v1)))
    }
  }
  let n = self.normal(face, p)
  self
  .edges()
  .iter()
  .filter(e => e.0.contains(face) && e.1.length() > 0)
  .head()
  .map(e => p - n.scale(dot(p - e.1[0], n)))
}

///|
/// The point of a face's surface nearest `p`, where that is within `reach` of both `p` and the
/// face itself: for a flat face it may lie beyond its outline.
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
    guard self.on_flat(face, p) is Some(q) else { return None }
    return if length(q - p) <= reach && self.distances(q)[face] <= reach {
      Some(q)
    } else {
      None
    }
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
  if foot is Some(q) && length(q - p) <= d + slack {
    return Some(q)
  }
  // else on its outline
  let mut best : (Double, Vec3)? = None
  for e in self.edges() {
    if e.0.contains(face) &&
      on_chain(p, e.1) is Some(near) &&
      (best is None || (best is Some(b) && near.0 < b.0)) {
      best = Some(near)
    }
  }
  match best {
    Some((far, q)) if far <= d + 1.0e-3 * (1.0 + d) => Some(q)
    _ =>
      match made(() => caster.on_face(face, p, 1.0e-6)) {
        true => Some(p)
        false => uncovered("a weld beside a curved face")
      }
  }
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
  made(() => @boolean.measure(self.brep)).0
}

///|
/// `a op b`; `None` where nothing is left.
fn combined(a : Part, b : Part, op : @boolean.Op) -> Part? raise Refusal {
  made(() => @boolean.boolean(a.brep, b.brep, op)).body.map(brep => {
    Part::new(a.name, brep)
  })
}

///|
/// Whether `p` lies on edge `index`, within a touch.
pub fn Part::on_edge(
  self : Part,
  index : Int32,
  p : Vec3,
) -> Bool raise Refusal {
  self.edges().get(index) is Some(e) &&
  on_chain(p, e.1) is Some((d, _)) &&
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
