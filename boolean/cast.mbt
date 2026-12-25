// Not a port (see error.mbt): a body asked where lines meet it. It answers what the original's
// `solidcore-ops/src/probe.rs` answers for its wall scan (`wall_scan.rs`), on this engine's own form
// of the body.

///|
/// A body read once for many questions.
struct Caster {
  work : Work
}

///|
/// Where a ray meets a face: the face's place in the body, the point, and how far along.
pub(all) struct Hit {
  face : Int32
  point : @values.Vec3
  distance : Double
}

///|
pub fn Caster::new(b : @brep.Brep) -> Caster raise BooleanError {
  let work = Work::new(dmax(b.tolerance, 2.0e-5), b.faces.length())
  work.read(b, 0)
  { work, }
}

///|
/// Where the half line from `p` along the unit `d` meets the body's faces, their edges included, in
/// the faces' order. A face it only grazes isn't met.
pub fn Caster::hits(
  self : Caster,
  p : @values.Vec3,
  d : @values.Vec3,
) -> Array[Hit] raise BooleanError {
  let out = []
  for f in self.work.faces {
    if !f.box.hit(p, d) {
      continue
    }
    if f.srf is Other(name) {
      raise NotCovered("a ray at a \{name} face")
    }
    guard f.srf.ray(p, d) is Some(ts) else { continue }
    for t in ts {
      if t < 0.0 {
        continue
      }
      let q = along(p, t, d)
      if !(self.work.place(f, q) is Out) {
        out.push({ face: f.idx, point: q, distance: t, })
      }
    }
  }
  out
}

///|
fn Caster::face(self : Caster, face : Int32) -> Fac raise BooleanError {
  for f in self.work.faces {
    if f.idx == face {
      return f
    }
  }
  raise BadOperand("the body has no face \{face}")
}

///|
/// The unit normal of a face at a point of it, out of the material.
pub fn Caster::outward(
  self : Caster,
  face : Int32,
  p : @values.Vec3,
) -> @values.Vec3 raise BooleanError {
  self.face(face).outward(p)
}

///|
/// Whether a point lies on a face, an edge of it included.
pub fn Caster::on_face(
  self : Caster,
  face : Int32,
  p : @values.Vec3,
  tolerance : Double,
) -> Bool raise BooleanError {
  let f = self.face(face)
  f.srf.dist(p).abs() <= tolerance && !(self.work.place(f, p) is Out)
}

///|
/// Whether a point of a flat face's plane lies inside its outline or on it, over its holes too.
pub fn Caster::within_outline(
  self : Caster,
  face : Int32,
  p : @values.Vec3,
  tolerance : Double,
) -> Bool raise BooleanError {
  let f = self.face(face)
  if f.srf.dist(p).abs() > tolerance {
    return false
  }
  match self.work.place(f, p) {
    Out => ()
    _ => return true
  }
  let q = self.work.chart_in(f, p)
  let mut most = 0.0
  let mut outer = None
  for path in self.work.path(f) {
    let area = path_area(path).0.abs()
    if area > most {
      most = area
      outer = Some(path)
    }
  }
  match outer {
    Some(path) => inside_path(f.srf, [path], q)
    None => false
  }
}

///|
/// The principal curvatures of a face at a point of it, the larger first, positive where the material
/// bulges out; `None` on a free-form face.
pub fn Caster::curvatures(
  self : Caster,
  face : Int32,
  p : @values.Vec3,
) -> (Double, Double)? raise BooleanError {
  let f = self.face(face)
  let ordered = (a : Double, b : Double) => if a >= b { (a, b) } else { (b, a) }
  // the gradient of every surface here points away from its axis, its centre or its tube
  let side = if f.outward(p).dot(f.srf.grad(p)) > 0.0 { 1.0 } else { -1.0 }
  match f.srf {
    Plane(..) => Some((0.0, 0.0))
    Cylinder(_, r~) => Some(ordered(side / r, 0.0))
    Cone(a, r0~, k~, c~) => {
      let r = r0 + k * (p - a.o).dot(a.z)
      if r <= 0.0 {
        return None
      }
      Some(ordered(side * c / r, 0.0))
    }
    Sphere(_, r~) => Some((side / r, side / r))
    Torus(a, big~, r~) => {
      let d = p - a.o
      let across = d - a.z.scale(d.dot(a.z))
      let far = across.len()
      if far <= 0.0 {
        return None
      }
      Some(ordered(side / r, side * (far - big) / (r * far)))
    }
    _ => None
  }
}

///|
/// Whether a face is flat.
pub fn Caster::flat(self : Caster, face : Int32) -> Bool raise BooleanError {
  self.face(face).srf is Plane(..)
}

///|
/// The corners of a box round a face.
pub fn Caster::face_box(
  self : Caster,
  face : Int32,
) -> (@values.Vec3, @values.Vec3) raise BooleanError {
  let b = self.face(face).box
  (@values.vec3(b.x0, b.y0, b.z0), @values.vec3(b.x1, b.y1, b.z1))
}
