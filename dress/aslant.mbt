// New in this port, not ported: the sweep along a straight path aslant to the profile. The
// original's linear sweep (solidcore-kernel/src/primitive/primitive_creation/p1/primitives.rs)
// makes the same walls: flat along a line, a ruled spline along an arc or a curve.

///|
/// The profile carried along `along`: the upright extrusion between the same two planes, leant
/// over.
fn sweep_aslant(
  plane : @values.Plane,
  region : @values.Region2,
  along : @values.Vec3,
) -> Dressed raise DressError {
  let normal = plane.x.cross(plane.y)
  let height = along.dot(normal)
  guard height.abs() > 1.0e-6 else {
    raise NotCovered("a straight path that hardly leaves the profile's plane")
  }
  let upright = sweep_line(plane, region, 0.0, height)
  let draft = Draft::of(upright.body)
  let lean = (along - normal.scale(height)).scale(1.0 / height)
  let moved = (p : @values.Vec3) => {
    p + lean.scale((p - plane.origin).dot(normal))
  }
  let net = (h : @geom.HPoint) => {
    let up = (h.x - plane.origin.x * h.w) * normal.x +
      (h.y - plane.origin.y * h.w) * normal.y +
      (h.z - plane.origin.z * h.w) * normal.z
    let p : @geom.HPoint = {
      x: h.x + lean.x * up,
      y: h.y + lean.y * up,
      z: h.z + lean.z * up,
      w: h.w,
    }
    p
  }
  let curve = (c : @brep.Curve) => {
    match c {
      Line(start~, end~) =>
        @brep.Curve::Line(start=moved(start), end=moved(end))
      Spline(knots~, points~) => Spline(knots~, points=points.map(moved))
      RationalSpline(knots~, homogeneous~) =>
        RationalSpline(knots~, homogeneous=homogeneous.map(net))
      // on a cap, which only shifts
      Circle(frame~, radius~) =>
        Circle(frame={ ..frame, origin: moved(frame.origin), }, radius~)
      _ => c
    }
  }
  let out = Draft::new(draft.tolerance)
  for v in draft.vertices {
    out.vertices.push({ ..v, point: moved(v.point), })
  }
  for e in draft.edges {
    guard e.curve is (Line(..) | Spline(..) | RationalSpline(..) | Circle(..)) else {
      raise NotCovered("a profile curve carried aslant")
    }
    if e.curve is Circle(frame~, ..) {
      guard frame.x_axis.cross(frame.y_axis).cross(normal).len() < 1.0e-12 else {
        raise NotCovered("a profile curve carried aslant")
      }
    }
    out.edges.push({ ..e, curve: curve(e.curve), nurbs: e.nurbs.map(curve), })
  }
  for i, f in draft.faces {
    let from = at(upright.faces, i)
    let form = f.nurbs.unwrap_or(f.surface)
    match form {
      Plane(origin~, u_axis~, v_axis~) => {
        let (o, a, b) = (
          moved(origin),
          moved(origin + u_axis),
          moved(origin + v_axis),
        )
        let u = unit_of(a - o)
        let v = unit_of(b - o - u.scale((b - o).dot(u)))
        let surface : @brep.Surface = Plane(origin=o, u_axis=u, v_axis=v)
        let loops = []
        for l in f.loops {
          let uses = []
          for q in l {
            uses.push({
              ..q,
              pcurve: plane_pcurve(surface, at(out.edges, q.edge)),
            })
          }
          loops.push(uses)
        }
        let ((u0, u1), (v0, v1)) = around(loops)
        out.faces.push({
          surface,
          nurbs: None,
          domain: ((u0, u1), (v0, v1)),
          loops,
          forward: f.forward,
          from,
        })
      }
      Spline(u_knots~, v_knots~, points~) =>
        out.faces.push({
          ..f,
          surface: Spline(
            u_knots~,
            v_knots~,
            points=points.map(r => r.map(moved)),
          ),
          nurbs: None,
          from,
        })
      RationalSpline(u_knots~, v_knots~, homogeneous~) =>
        out.faces.push({
          ..f,
          surface: RationalSpline(
            u_knots~,
            v_knots~,
            homogeneous=homogeneous.map(r => r.map(net)),
          ),
          nurbs: None,
          from,
        })
      _ => raise NotCovered("a wall carried aslant")
    }
  }
  let (area, _) = region_area(plane, region)
  let expected = area * height.abs()
  out.checked(v => (v - expected).abs() <= 1.0e-9 * expected)
}
