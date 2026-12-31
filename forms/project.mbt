// Points put on a line or a plane, given or the one that fits them best. Ported from
// `solidcore/crates/solidcore-forms/src/form_cage/projection.rs`.

///|
#derive(Eq)
pub(all) enum Projection {
  Line
  Plane
}

///|
fn bounded(p : @values.Vec3) -> Bool {
  p.is_finite() &&
  p.x.abs() <= 1.0e5 &&
  p.y.abs() <= 1.0e5 &&
  p.z.abs() <= 1.0e5
}

///|
/// A vector of length 1, `None` for one of hardly any length.
fn unit(v : @values.Vec3) -> @values.Vec3? {
  let length = v.length()
  if length.is_finite() && length > 1.0e-9 {
    Some(v.over(length))
  } else {
    None
  }
}

///|
/// The feet of the points on a line along `direction` or a plane across it, through `origin`.
/// Without a direction the line or plane fits the points best; without an origin it goes through
/// their middle.
pub fn project(
  points : Array[@values.Vec3],
  tool : Projection,
  direction? : @values.Vec3,
  origin? : @values.Vec3,
) -> Array[@values.Vec3] raise FormError {
  let least = if tool is Line { 2 } else { 3 }
  if points.length() < least ||
    points.length() > MAX_POINTS ||
    !points.all(bounded) ||
    (origin is Some(o) && !bounded(o)) {
    misfit("select enough finite points within the Form coordinate budget")
  }
  let center = centroid(points)
  let axis = match direction {
    Some(d) =>
      match unit(d) {
        Some(axis) => axis
        None => misfit("projection direction must be finite and nonzero")
      }
    None => principal_axis(points, center, tool)
  }
  let origin = origin.unwrap_or(center)
  points.map(p => {
    let component = axis.scale((p - origin).dot(axis))
    let foot = match tool {
      Line => origin + component
      Plane => p - component
    }
    if !bounded(foot) {
      misfit("projected points exceed the Form coordinate budget")
    }
    foot
  })
}

///|
fn principal_axis(
  points : Array[@values.Vec3],
  center : @values.Vec3,
  tool : Projection,
) -> @values.Vec3 raise FormError {
  let mut scale = 0.0
  for p in points {
    let d = (p - center).length()
    if d > scale {
      scale = d
    }
  }
  if scale < 1.0e-10 {
    misfit("coincident points do not define a best-fit direction")
  }
  let zero = @values.vec3(0, 0, 0)
  let rows = [zero, zero, zero]
  let n = points.length().to_double()
  for p in points {
    let q = (p - center).over(scale)
    for i, a in [q.x, q.y, q.z] {
      rows[i] = rows[i] + @values.vec3(a * q.x / n, a * q.y / n, a * q.z / n)
    }
  }
  let eigen = @geom.symmetric3((rows[0], rows[1], rows[2])) catch {
    why => refuse(why.to_string())
  }
  let (smallest, middle, largest) = eigen.values
  let gap = if tool is Line { largest - middle } else { middle - smallest }
  let size = if largest.abs() > 1.0e-14 { largest.abs() } else { 1.0e-14 }
  if gap.abs() < 1.0e-10 * size {
    misfit("selection has no unique best-fit direction; specify an axis")
  }
  let (x, y, z) = eigen.vectors
  let axis = if tool is Line {
    @values.vec3(x.z, y.z, z.z)
  } else {
    @values.vec3(x.x, y.x, z.x)
  }
  match unit(axis) {
    Some(axis) => axis
    None => misfit("invalid best-fit direction")
  }
}
