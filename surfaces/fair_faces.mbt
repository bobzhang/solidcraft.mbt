// The spline faces of a body faired in place: `fair_faces` of crates/kernel-solidcore/src/fair.rs.
// The fairing itself is in network/fair.mbt.

///|
/// The faces of `body` at `picked` faired: the control points inside each face's net move to the
/// least bending, within the tolerance of `opts`; its edges, their vertices and every other face
/// stay as they are.
pub fn fair_faces(
  body : @brep.Brep,
  picked : Array[Int32],
  opts : @network.FairOptions,
) -> (Made, @network.FairReport) raise SurfacesError {
  let count = body.faces.length()
  if count == 0 {
    raise Refused("the body has no faces")
  }
  let once : Array[Int32] = []
  for i in picked {
    if i < 0 || i >= count {
      raise Refused("no face \{i}: the body has \{count}")
    }
    if !once.contains(i) {
      once.push(i)
    }
  }
  if once.is_empty() {
    raise Refused("pick the faces to fair")
  }
  let net = Net::of(body, 0)
  let reports = []
  for i in once {
    let face = at(net.faces, i)
    // a face kept with its definition goes on as the net it was made with
    let surface = match (face.surface, face.nurbs) {
      (Sweep(..), Some(n)) => n
      (s, _) => s
    }
    let (points, u_knots, v_knots) = match surface {
      Spline(u_knots~, v_knots~, points~) =>
        (
          points.map(r => {
            r.map(p => ({ x: p.x, y: p.y, z: p.z, w: 1.0, } : @geom.HPoint))
          }),
          u_knots,
          v_knots,
        )
      RationalSpline(u_knots~, v_knots~, homogeneous~) =>
        (homogeneous, u_knots, v_knots)
      Sweep(..) | Blend(..) =>
        raise NotCovered("fairing a face kept by its definition")
      _ =>
        raise Refused(
          "face \{i} is not a B-spline face: a plane, cylinder, cone, sphere, torus or revolution has no control points to fair",
        )
    }
    let width = match points {
      [first, ..] => first.length()
      [] => 0
    }
    let degree = (
      u_knots.length() - points.length() - 1,
      v_knots.length() - width - 1,
    )
    let (moved, report) = @network.fair_net(
      degree,
      (u_knots, v_knots),
      points,
      opts,
    ) catch {
      FairInvalid(why) => raise Refused(why)
      FairTooLarge(why) =>
        raise Unfit("the operation failed: not supported yet: \{why}")
    }
    reports.push(report)
    if report.steps == 0 && report.movement == 0.0 {
      continue
    }
    net.faces[i] = {
      ..face,
      surface: match surface {
        Spline(..) =>
          Spline(
            u_knots~,
            v_knots~,
            points=moved.map(r => r.map(p => v3(p.x, p.y, p.z))),
          )
        _ => RationalSpline(u_knots~, v_knots~, homogeneous=moved)
      },
      nurbs: None,
      from: same_face(0, i, Modified),
    }
  }
  (net.made(), @network.FairReport::together(reports))
}
