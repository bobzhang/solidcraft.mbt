// Ported from crates/kernel-solidcore/src/placement.rs (`moved`): a finished body carried
// from the XY plane to the sketch's by the rigid motion between them.

///|
/// The body moved from the XY plane onto `plane`.
fn Extruded::placed(
  self : Extruded,
  plane : Plane,
) -> Extruded raise ExtrudeError {
  let n = plane.normal()
  let { origin: o, x, y, } = plane
  let direction = (d : Vec3) => {
    (
      {
        x: x.x * d.x + y.x * d.y + n.x * d.z,
        y: x.y * d.x + y.y * d.y + n.y * d.z,
        z: x.z * d.x + y.z * d.y + n.z * d.z,
      } : Vec3)
  }
  let point = (p : Vec3) => direction(p) + o
  let homogeneous = (q : HPoint) => {
    let r = direction({ x: q.x, y: q.y, z: q.z, })
    (
      { x: r.x + q.w * o.x, y: r.y + q.w * o.y, z: r.z + q.w * o.z, w: q.w, } :
      HPoint)
  }
  let axes = (u : Vec3, v : Vec3) => {
    let (a, b, _) = @geom.unit_ortho_vectors(u, Some(v)) catch {
      _ => raise Failed("the body can't be placed on its plane")
    }
    (a, b)
  }
  let frame = (f : @brep.Frame) => {
    let (x_axis, y_axis) = axes(direction(f.x_axis), direction(f.y_axis))
    ({ origin: point(f.origin), x_axis, y_axis, } : @brep.Frame)
  }
  let curve = (c : @brep.Curve) => {
    match c {
      Line(start~, end~) =>
        @brep.Curve::Line(start=point(start), end=point(end))
      Circle(frame=f, radius~) => Circle(frame=frame(f), radius~)
      Spline(knots~, points~) => Spline(knots~, points=points.map(point))
      RationalSpline(knots~, homogeneous=h) =>
        RationalSpline(knots~, homogeneous=h.map(homogeneous))
      _ =>
        raise ExtrudeError::Failed(
          "the body has a curve that can't be placed on its plane",
        )
    }
  }
  let surface = (s : @brep.Surface) => {
    match s {
      Plane(origin~, u_axis~, v_axis~) => {
        let (a, b) = (@geom.vector_length(u_axis), @geom.vector_length(v_axis))
        let (mu, mv) = (direction(u_axis), direction(v_axis))
        let (u_axis, v_axis) = if u_axis.dot(v_axis).abs() > gamma(3) * a * b {
          (mu, mv)
        } else {
          let (p, q) = axes(mu, unit_or_z(mv))
          (p.scale(a), q.scale(b))
        }
        @brep.Surface::Plane(origin=point(origin), u_axis~, v_axis~)
      }
      Cylinder(frame=f, radius~) => Cylinder(frame=frame(f), radius~)
      Cone(frame=f, radius_at_origin~, half_angle~) =>
        Cone(frame=frame(f), radius_at_origin~, half_angle~)
      Spline(u_knots~, v_knots~, points~) =>
        Spline(u_knots~, v_knots~, points=points.map(row => row.map(point)))
      RationalSpline(u_knots~, v_knots~, homogeneous=h) =>
        RationalSpline(
          u_knots~,
          v_knots~,
          homogeneous=h.map(row => row.map(homogeneous)),
        )
      _ =>
        raise ExtrudeError::Failed(
          "the body has a surface that can't be placed on its plane",
        )
    }
  }
  let faces = []
  for f in self.brep.faces {
    faces.push({
      ..f,
      surface: surface(f.surface),
      nurbs: match f.nurbs {
        Some(s) => Some(surface(s))
        None => None
      },
    })
  }
  let edges = []
  for e in self.brep.edges {
    edges.push({
      ..e,
      curve: curve(e.curve),
      nurbs: match e.nurbs {
        Some(c) => Some(curve(c))
        None => None
      },
    })
  }
  let vertices = self.brep.vertices.map(v => { ..v, point: point(v.point), })
  { ..self, brep: { ..self.brep, faces, edges, vertices, }, }
}
