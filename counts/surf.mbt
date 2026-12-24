// Ported from solidcore/crates/cad-geom/src/surf.rs (`Surf`), and from
// crates/kernel-api/src/brep_values.rs (`surf_from`), crates/kernel-solidcore/src/offset.rs
// (`surf_of`, `record_face_sense`) and solidcore-kernel/src/eval/label.rs (`form_turns`).

///|
/// The analytic surface a face lies on, with its outward side.
priv enum Surf {
  /// Outward normal and offset: n·x = d.
  Plane(n~ : Vec3, d~ : Double)
  /// Axis point and direction, radius; `convex` when the outward normal points away from the
  /// axis.
  Cylinder(o~ : Vec3, a~ : Vec3, r~ : Double, convex~ : Bool)
  /// Centre and radius.
  Sphere(c~ : Vec3, r~ : Double, convex~ : Bool)
  /// Apex, unit axis (into the cone, away from the apex) and half-angle.
  Cone(v~ : Vec3, a~ : Vec3, half~ : Double, convex~ : Bool)
  /// Centre, unit axis, the radius of the tube's centre circle and the tube's.
  Torus(o~ : Vec3, a~ : Vec3, big~ : Double, r~ : Double, convex~ : Bool)
}

///|
/// The unit vector of `x × y`, `None` for parallel or zero axes.
fn unit_cross(x : Vec3, y : Vec3) -> Vec3? {
  match @geom.UnitVec3::new(x.cross(y)) {
    Some(u) => Some(u.vec())
    None => None
  }
}

///|
fn Surf::plane(origin : Vec3, u : Vec3, v : Vec3, out : Bool) -> Surf? {
  guard unit_cross(u, v) is Some(n) else { return None }
  let n = n.scale(if out { 1.0 } else { -1.0 })
  Some(Plane(n~, d=n.dot(origin)))
}

///|
/// What surface `surface` is, for a face whose normal out of the material is the surface's own
/// when `out` (`None` for a free-form surface).
fn Surf::from(surface : @brep.Surface, out : Bool) -> Surf? {
  let axis = (f : @brep.Frame) => unit_cross(f.x_axis, f.y_axis)
  match surface {
    Plane(origin~, u_axis~, v_axis~) => Surf::plane(origin, u_axis, v_axis, out)
    PlaneThrough(origin~, u_point~, v_point~) =>
      Surf::plane(origin, u_point - origin, v_point - origin, out)
    Cylinder(frame~, radius~) =>
      match axis(frame) {
        Some(a) => Some(Cylinder(o=frame.origin, a~, r=radius, convex=out))
        None => None
      }
    Sphere(frame~, radius~) =>
      Some(Sphere(c=frame.origin, r=radius, convex=out))
    BallPatch(center~, radius~) => Some(Sphere(c=center, r=radius, convex=out))
    Cone(frame~, radius_at_origin~, half_angle~) =>
      match axis(frame) {
        Some(z) =>
          Some(
            Cone(
              v=frame.origin + z.scale(-radius_at_origin / @det.tan(half_angle)),
              a=if half_angle > 0.0 { z } else { -z },
              half=half_angle.abs(),
              convex=out,
            ),
          )
        None => None
      }
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      match axis(frame) {
        Some(a) =>
          Some(
            Torus(
              o=frame.origin,
              a~,
              big=major_radius,
              r=minor_radius,
              convex=out,
            ),
          )
        None => None
      }
    Spline(..)
    | RationalSpline(..)
    | PlacedRevolution(..)
    | Blend(..)
    | Sweep(..) => None
  }
}

///|
/// Whether `other` is this surface, with the same outward side, within `tol`.
fn Surf::same(self : Surf, other : Surf, tol : Double) -> Bool {
  match (self, other) {
    (Plane(n~, d~), Plane(n=m, d=e)) =>
      n.dot(m) > 1.0 - 1.0e-9 && (d - e).abs() < tol
    (Cylinder(o~, a~, r~, convex~), Cylinder(o=o2, a=a2, r=r2, convex=c2)) => {
      let across = o2 - o
      a.dot(a2).abs() > 1.0 - 1.0e-9 &&
      (r - r2).abs() < tol &&
      convex == c2 &&
      (across - a.scale(across.dot(a))).len() < tol
    }
    (Sphere(c~, r~, convex~), Sphere(c=c2, r=r2, convex=k2)) =>
      c.dist(c2) < tol && (r - r2).abs() < tol && convex == k2
    (Cone(v~, a~, half~, convex~), Cone(v=v2, a=a2, half=h2, convex=k2)) =>
      v.dist(v2) < tol &&
      a.dot(a2) > 1.0 - 1.0e-9 &&
      (half - h2).abs() < 1.0e-9 &&
      convex == k2
    (
      Torus(o~, a~, big~, r~, convex~),
      Torus(o=o2, a=a2, big=b2, r=r2, convex=k2),
    ) =>
      o.dist(o2) < tol &&
      a.dot(a2).abs() > 1.0 - 1.0e-9 &&
      (big - b2).abs() < tol &&
      (r - r2).abs() < tol &&
      convex == k2
    _ => false
  }
}

///|
/// Whether a face's NURBS form turns its natural normal against its surface's (away from the
/// axis of a cylinder or cone, the centre of a sphere, the tube's centre circle of a torus), at
/// the middle of its domain. `Some(false)` without a form, and for a blend or a sweep, whose
/// form is its geometry; `None` where the form does not evaluate there.
fn form_turns(face : @brep.Face) -> Bool? {
  if face.surface is (Blend(..) | Sweep(..)) {
    return Some(false)
  }
  guard face.nurbs is Some(form) else { return Some(false) }
  let ((u0, u1), (v0, v1)) = face.domain
  guard surface_derivs(form, 0.5 * (u0 + u1), 0.5 * (v0 + v1))
    is Some((p, su, sv)) else {
    return None
  }
  let radial = (f : @brep.Frame) => {
    let z = f.x_axis.cross(f.y_axis)
    let d = p - f.origin
    d - z.scale(d.dot(z) / z.dot(z))
  }
  let outward = match face.surface {
    Cylinder(frame~, ..) | Cone(frame~, ..) => radial(frame)
    Sphere(frame~, ..) => p - frame.origin
    BallPatch(center~, ..) => p - center
    Torus(frame~, major_radius~, ..) => {
      guard radial(frame).normalized() is Some(r) else { return None }
      p - (frame.origin + r.scale(major_radius))
    }
    _ => return None
  }
  let along = su.cross(sv).dot(outward)
  if along.abs() > 0.0 {
    Some(along < 0.0)
  } else {
    None
  }
}
