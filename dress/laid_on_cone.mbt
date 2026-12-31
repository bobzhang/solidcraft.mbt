// New in this port, not ported: a chamfer round a ball or a torus from a flat face square to its
// axis is a cone. `canal_build.mbt` makes it by sections as it does any other; here it gets its
// own surface, as SolidCraft writes it, so that its halves count as one face.

///|
/// The face on the cone about the line along `normal` through the origin of `about`, where its net
/// lies on one; `on_flat`: a point of the flat face.
fn DFace::laid_on_cone(
  self : DFace,
  about : @brep.Frame,
  normal : @values.Vec3,
  on_flat : @values.Vec3,
) -> DFace raise DressError {
  guard self.surface is RationalSpline(..) else { return self }
  let z = unit_of(normal)
  let center = about.origin + z.scale((on_flat - about.origin).dot(z))
  let level = about.x_axis - z.scale(about.x_axis.dot(z))
  let x = if level.len() > 0.5 {
    unit_of(level)
  } else {
    unit_of(about.y_axis - z.scale(about.y_axis.dot(z)))
  }
  let y = z.cross(x)
  // how far out and how high
  let place = (s : Double, t : Double) => {
    let d = surface_at(self.surface, s, t).0 - center
    let h = d.dot(z)
    ((d - z.scale(h)).len(), h)
  }
  let (r0, h0) = place(0.0, 0.0)
  let (r1, h1) = place(0.0, 1.0)
  guard (h1 - h0).abs() > 1.0e-6 && (r1 - r0).abs() > 1.0e-6 else {
    return self
  }
  for i in 0..<=32 {
    let s = i.to_double() / 32.0
    let (a, h) = place(s, 0.0)
    let (b, k) = place(s, 1.0)
    guard (a - r0).abs() < 2.0e-7 &&
      (h - h0).abs() < 2.0e-7 &&
      (b - r1).abs() < 2.0e-7 &&
      (k - h1).abs() < 2.0e-7 else {
      return self
    }
  }
  let slope = (r1 - r0) / (h1 - h0)
  // (its parameters stay those of the sections)
  {
    ..self,
    surface: Cone(
      frame={ origin: center, x_axis: x, y_axis: y, },
      radius_at_origin=r0 - h0 * slope,
      half_angle=@det.atan(slope),
    ),
    nurbs: Some(self.surface),
  }
}
