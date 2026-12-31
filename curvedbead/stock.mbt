// A part's faces as the bead builder reads them: each face's surface and its rim (the edges round
// it, sampled once), read the first time a leg reaches the face. Ported from
// `crates/weld-curved/src/stock.rs`.

///|
/// Points read along each rim edge.
const RIM_POINTS = 24

///|
/// How near (mm) a rim point must come to a section plane to count as on it.
const ON_PLANE = 1.0e-9

///|
/// How near (mm) the plane a crossing is found.
const FOUND = 1.0e-12

///|
/// One edge of a face's rim.
priv struct Rim {
  edge : Int32
  /// The face across the edge; `None` where the edge has no second face.
  other : Int32?
  curve : EdgeCurve
  us : Array[Double]
  ps : Array[Vec3]
  lo : Vec3
  hi : Vec3
}

///|
/// A point of the edge near its middle.
fn Rim::middle(self : Rim) -> Vec3 {
  self.ps[self.ps.length() / 2]
}

///|
/// The way the edge runs near `p` (a point of it), from the points read along it.
fn Rim::along(self : Rim, p : Vec3) -> Vec3? {
  let mut nearest = 0
  let mut least = @double.infinity
  for i, q in self.ps {
    let d = (q - p).len()
    if d < least {
      least = d
      nearest = i
    }
  }
  let last = self.ps.length() - 1
  (self.ps[(nearest + 1).min(last)] - self.ps[(nearest - 1).max(0)]).normalized()
}

///|
/// Whether every point of the edge is further than `reach` from `p` (by its box).
fn Rim::far(self : Rim, p : Vec3, reach : Double) -> Bool {
  let gap = (x : Double, lo : Double, hi : Double) => {
    (lo - x).max(x - hi).max(0.0)
  }
  let dx = gap(p.x, self.lo.x, self.hi.x)
  let dy = gap(p.y, self.lo.y, self.hi.y)
  let dz = gap(p.z, self.lo.z, self.hi.z)
  dx * dx + dy * dy + dz * dz > reach * reach
}

///|
/// Where the edge crosses the plane through `on` square to `t`, added to `out`: where it passes
/// from one side to the other, and an end of it that lies on the plane with the edge leaving the
/// plane at once. An edge that lies in the plane (a leg that runs along its face's rim) crosses
/// nothing.
fn Rim::crossings(self : Rim, on : Vec3, t : Vec3, out : Array[Vec3]) -> Unit {
  let g = (p : Vec3) => (p - on).dot(t)
  let side = self.ps.map(g)
  let on_plane = (i : Int32) => side[i].abs() <= ON_PLANE
  // the last sample off the plane before `i`
  let mut before = -1
  let mut i = 0
  while i < side.length() {
    if on_plane(i) {
      let start = i
      while i < side.length() && on_plane(i) {
        i += 1
      }
      if i - start == 1 && (start == 0 || i == side.length()) {
        out.push(self.ps[start])
      }
      continue
    }
    if before >= 0 && (side[before] < 0.0) != (side[i] < 0.0) {
      // between two samples off the plane when they are neighbours, else at the middle of the
      // samples on the plane between them
      let found = if before + 1 == i {
        self.root(g, (self.us[before], self.us[i]), (side[before], side[i]))
      } else {
        Some(self.ps[(before + i) / 2])
      }
      if found is Some(p) {
        out.push(p)
      }
    }
    before = i
    i += 1
  }
}

///|
/// The edge's point between parameters `u` where `g` (of opposite signs there) is 0: secant steps
/// kept inside the bracket (the Illinois rule).
fn Rim::root(
  self : Rim,
  g : (Vec3) -> Double,
  u : (Double, Double),
  gs : (Double, Double),
) -> Vec3? {
  let mut a = u.0
  let mut b = u.1
  let mut ga = gs.0
  let mut gb = gs.1
  let mut best = None
  for _ in 0..<60 {
    let mut m = b - gb * (b - a) / (gb - ga)
    if !(m > a.min(b) && m < a.max(b)) {
      m = 0.5 * (a + b)
    }
    guard self.curve.point(m) is Some(p) else { return None }
    let gm = g(p)
    best = Some(p)
    if gm.abs() <= FOUND ||
      (b - a).abs() <= 1.0e-15 * (a.abs() + b.abs()).max(1.0) {
      break
    }
    if (gm < 0.0) != (gb < 0.0) {
      a = b
      ga = gb
    } else {
      ga *= 0.5
    }
    b = m
    gb = gm
  }
  best
}

///|
/// A face as it is read once from the solid.
priv struct Told {
  /// `None` for a face that is no plane or cylinder.
  surf : Surf?
  rims : Array[Rim]
}

///|
/// One face of a part, with what the legs of one root learned of it.
priv struct Face {
  surf : Surf?
  rims : Array[Rim]
  /// What was said of a leg that starts on a rim edge (by its edge): the side of the edge the leg
  /// set off to, and whether it stayed on the face. One question to an edge: a leg setting off to
  /// the same side later stays or leaves as that one did.
  starts : Map[Int32, (Bool, Bool)]
  /// The other part found just past a sharp rim edge (by its edge, its place in the joint's
  /// others): the next leg over that edge asks by formula first.
  beyond : Map[Int32, Int32]
  /// Whether the face lies to the left of a rim edge (by its edge) as the edge runs, looked at
  /// from outside the part: one question for an edge.
  left : Map[Int32, Bool]
}

///|
/// A part's solid, with what was read of it so far: one for all the roots on it.
pub struct Body {
  brep : @brep.Brep
  priv caster : @boolean.Caster
  priv boxes : Array[(Vec3, Vec3)]
  priv shapes : Map[Int32, Told]
  /// The first question about it that could not be answered.
  priv mut broken : Refusal?
}

///|
pub fn Body::new(brep : @brep.Brep) -> Body raise Refusal {
  let caster = made(() => @boolean.Caster::new(brep))
  let boxes = made(() => {
    let all = []
    for f in 0..<brep.faces.length() {
      all.push(caster.face_box(f))
    }
    all
  })
  { brep, caster, boxes, shapes: Map([]), broken: None, }
}

///|
/// Raises what a question asked along the way ended in.
fn Body::check(self : Body) -> Unit raise Refusal {
  if self.broken is Some(why) {
    raise why
  }
}

///|
/// Whether `p` lies on a face, within `reach`.
fn Body::lies_on(self : Body, face : Int32, p : Vec3, reach : Double) -> Bool {
  guard self.boxes.get(face) is Some((lo, hi)) else { return false }
  if p.x < lo.x - reach ||
    p.y < lo.y - reach ||
    p.z < lo.z - reach ||
    p.x > hi.x + reach ||
    p.y > hi.y + reach ||
    p.z > hi.z + reach {
    return false
  }
  made(() => self.caster.on_face(face, p, reach)) catch {
    why => {
      if self.broken is None {
        self.broken = Some(why)
      }
      false
    }
  }
}

///|
/// Whether `p` lies on any of the faces, within `reach`.
fn Body::on_skin(self : Body, p : Vec3, reach : Double) -> Bool {
  for f in 0..<self.boxes.length() {
    if self.lies_on(f, p, reach) {
      return true
    }
  }
  false
}

///|
/// Whether each of `points`, none of them on a face, lies inside.
fn Body::inside(self : Body, points : Array[Vec3]) -> Array[Bool] {
  if points.is_empty() {
    return []
  }
  made(() => @boolean.contains(self.brep, points)) catch {
    why => {
      if self.broken is None {
        self.broken = Some(why)
      }
      points.map(_ => false)
    }
  }
}

///|
/// A face's surface and rim, read the first time they are asked for.
fn Body::shape(self : Body, f : Int32) -> Told {
  if self.shapes.get(f) is Some(shape) {
    return shape
  }
  let shape = { surf: self.surface(f), rims: self.rims(f), }
  self.shapes[f] = shape
  shape
}

///|
/// A part as one root's sections read it.
priv struct Part {
  body : Body
  faces : Map[Int32, Face]
}

///|
fn Part::new(body : Body) -> Part {
  { body, faces: Map([]), }
}

///|
fn Part::face(self : Part, f : Int32) -> Face {
  if self.faces.get(f) is Some(face) {
    return face
  }
  let { surf, rims, } = self.body.shape(f)
  let face = { surf, rims, starts: Map([]), beyond: Map([]), left: Map([]), }
  self.faces[f] = face
  face
}

///|
/// A face's surface when it is a plane or a cylinder.
fn Body::surface(self : Body, f : Int32) -> Surf? {
  guard self.brep.faces.get(f) is Some(face) else { return None }
  guard self.rim_point(f) is Some(p) else { return None }
  let outward = () => {
    made(() => self.caster.outward(f, p)) catch {
      why => {
        if self.broken is None {
          self.broken = Some(why)
        }
        vec3_zero
      }
    }
  }
  match face.surface {
    Plane(..) | PlaneThrough(..) => Some(Plane(point=p, normal=outward()))
    Cylinder(frame~, radius~) => {
      guard frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
        return None
      }
      let v = p - frame.origin
      let out = if (v - axis.scale(v.dot(axis))).dot(outward()) >= 0.0 {
        1.0
      } else {
        -1.0
      }
      Some(Cylinder(origin=frame.origin, axis~, radius~, out~))
    }
    _ => None
  }
}

///|
/// The middle of the first edge round a face.
fn Body::rim_point(self : Body, f : Int32) -> Vec3? {
  for one in self.brep.faces[f].loops {
    if one is Edges(edges~) {
      for e in edges {
        if EdgeCurve::of(self.brep.edges[e.edge]) is Some(curve) {
          let (a, b) = curve.interval
          return curve.point(0.5 * (a + b))
        }
      }
    }
  }
  None
}

///|
/// The edges round a face, each once; a seam (an edge the face uses on both sides) is no rim.
fn Body::rims(self : Body, f : Int32) -> Array[Rim] {
  let out : Array[Rim] = []
  guard self.brep.faces.get(f) is Some(face) else { return out }
  for one in face.loops {
    guard one is Edges(edges~) else { continue }
    for e in edges {
      if out.any(r => r.edge == e.edge) {
        continue
      }
      let edge = self.brep.edges[e.edge]
      let other = match edge.uses {
        [a, b] if a.face == f && b.face == f => continue
        [a, b] => Some(if a.face == f { b.face } else { a.face })
        _ => None
      }
      guard EdgeCurve::of(edge) is Some(curve) else { continue }
      let (u0, u1) = curve.interval
      let us = Array::makei(RIM_POINTS + 1, k => {
        u0 + (u1 - u0) * k.to_double() / RIM_POINTS.to_double()
      })
      let ps = []
      for u in us {
        if curve.point(u) is Some(p) {
          ps.push(p)
        }
      }
      if ps.length() != us.length() {
        continue
      }
      let mut lo = ps[0]
      let mut hi = ps[0]
      for p in ps {
        lo = lowest(lo, p)
        hi = highest(hi, p)
      }
      out.push({ edge: e.edge, other, curve, us, ps, lo, hi, })
    }
  }
  out
}

///|
fn lowest(a : Vec3, b : Vec3) -> Vec3 {
  vec3(a.x.min(b.x), a.y.min(b.y), a.z.min(b.z))
}

///|
fn highest(a : Vec3, b : Vec3) -> Vec3 {
  vec3(a.x.max(b.x), a.y.max(b.y), a.z.max(b.z))
}

///|
/// The point at the middle of an edge's parameter.
pub fn Body::edge_middle(self : Body, edge : Int32) -> @values.Vec3? {
  guard self.brep.edges.get(edge) is Some(e) && EdgeCurve::of(e) is Some(curve) else {
    return None
  }
  curve.point(0.5 * (curve.interval.0 + curve.interval.1))
}
