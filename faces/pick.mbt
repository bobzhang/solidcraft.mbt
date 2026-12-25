// New in this port, not ported: how far a point is from each face, for features that pick their
// faces by a point. The original (`faces_within`, `face_index_at` and `nearest_on_face` of
// crates/doc/src) asks its kernel, or the face's mesh.

///|
/// A body made ready to ask how far points are from its faces.
struct Nearness {
  mesh : @tess.BodyMesh
  sups : Array[Sup]
  size : Double
}

///|
pub fn Nearness::of(body : @brep.Brep) -> Nearness raise FacesError {
  let mesh = @tess.tessellate(body, Display(Fine)) catch {
    e => raise Broken("the body: \{e.message()}")
  }
  let mut lo = v3(1.0e300, 1.0e300, 1.0e300)
  let mut hi = -lo
  for q in mesh.positions {
    lo = v3(fmin(lo.x, q.x), fmin(lo.y, q.y), fmin(lo.z, q.z))
    hi = v3(fmax(hi.x, q.x), fmax(hi.y, q.y), fmax(hi.z, q.z))
  }
  {
    mesh,
    sups: body.faces.map(f => Sup::of(f.surface)),
    size: (hi - lo).len(),
  }
}

///|
/// How far `p` is from each face of the body, its edges included. Exact for flat faces and for
/// round ones where the face lies right under the point; else within the mesh's own error.
pub fn Nearness::distances(
  self : Nearness,
  p : @values.Vec3,
) -> Array[Double] raise FacesError {
  if !p.is_finite() {
    raise Refused("the point is not finite")
  }
  let { mesh, sups, size, } = self
  // where each face's surface is nearest the point
  let feet = sups.map(s => {
    match s {
      Other(_) => None
      _ => {
        let foot = p - s.grad(p).scale(s.dist(p))
        if foot.is_finite() {
          Some(foot)
        } else {
          None
        }
      }
    }
  })
  let near = Array::make(sups.length(), 1.0e300)
  let under = Array::make(sups.length(), 1.0e300)
  for k, t in mesh.triangles {
    let i = at(mesh.face_of_triangle, k)
    let a = at(mesh.positions, t.0)
    let b = at(mesh.positions, t.1)
    let c = at(mesh.positions, t.2)
    near[i] = fmin(near[i], from_triangle(p, a, b, c))
    if feet[i] is Some(foot) {
      under[i] = fmin(under[i], from_triangle(foot, a, b, c))
    }
  }
  near.mapi((i, d) => {
    let slack = match sups[i] {
      Plane(_, _) => 1.0e-9 * (1.0 + size)
      _ => 2.0e-3 * size
    }
    let straight = sups[i].dist(p).abs()
    if under[i] <= slack && straight < 1.0e29 {
      straight
    } else {
      d
    }
  })
}

///|
/// `Nearness::distances` of one point.
pub fn distances(
  body : @brep.Brep,
  p : @values.Vec3,
) -> Array[Double] raise FacesError {
  if !p.is_finite() {
    raise Refused("the point is not finite")
  }
  Nearness::of(body).distances(p)
}

///|
fn from_triangle(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> Double {
  let ab = b - a
  let ac = c - a
  let n = ab.cross(ac)
  let nn = n.dot(n)
  if nn > 0.0 {
    let ap = p - a
    let v = ap.cross(ac).dot(n) / nn
    let w = ab.cross(ap).dot(n) / nn
    if v >= 0.0 && w >= 0.0 && v + w <= 1.0 {
      return (ap.dot(n) / nn.sqrt()).abs()
    }
  }
  let side = (q : @values.Vec3, r : @values.Vec3) => {
    let d = r - q
    let l = d.dot(d)
    let t = if l > 0.0 { fmin(fmax((p - q).dot(d) / l, 0.0), 1.0) } else { 0.0 }
    (q + d.scale(t) - p).len()
  }
  fmin(side(a, b), fmin(side(b, c), side(c, a)))
}

///|
/// A point well inside a face, on its surface.
pub fn point_inside(
  body : @brep.Brep,
  face : Int32,
) -> @values.Vec3 raise FacesError {
  match inner_points(body, [face]).get(face) {
    Some(p) => p
    None => raise Refused("there is no face \{face}")
  }
}
