// New in this port, not ported: rounds and chamfers of a circular rim, where a cylinder with a
// seam meets a flat face square to its axis: a torus or a cone. The original's engine is
// solidcore-ops/src/blend.rs over solidcore-blend; the definition written for a torus is the
// one it writes (docs/native-brep.md, "Blend").

///|
fn flipped(curve : @brep.Curve2) -> @brep.Curve2 {
  match curve {
    Spline(knots~, points~) =>
      Spline(knots~, points=points.map(p => v2(p.y, p.x)))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(p => v3(p.y, p.x, p.z)),
      )
  }
}

///|
/// The face with its natural normal out of the body: a reversed face on a spline form has its
/// u and v exchanged, and its loops run the other way.
fn DFace::facing_out(self : DFace) -> DFace raise DressError {
  guard !self.forward &&
    self.nurbs is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) else {
    return self
  }
  let across = at(homogeneous, 0).length()
  let net : Array[Array[@geom.HPoint]] = []
  for j in 0..<across {
    let row : Array[@geom.HPoint] = []
    for r in homogeneous {
      row.push(at(r, j))
    }
    net.push(row)
  }
  let loops = self.loops.map(l => {
    l.rev().map(q => { ..q, forward: !q.forward, pcurve: flipped(q.pcurve), })
  })
  {
    ..self,
    nurbs: Some(
      RationalSpline(u_knots=v_knots, v_knots=u_knots, homogeneous=net),
    ),
    domain: (self.domain.1, self.domain.0),
    loops,
    forward: true,
  }
}

///|
/// Whether an edge is a rim this file blends: a circle between a flat face and a cylinder.
fn is_rim(draft : Draft, edge : Int32) -> Bool raise DressError {
  let e = at(draft.edges, edge)
  guard e.curve is Circle(..) && e.ends.0 == e.ends.1 else { return false }
  let (a, b) = draft.edge_faces(edge)
  let (f, g) = (at(draft.faces, a).surface, at(draft.faces, b).surface)
  (f is Plane(..) && g is Cylinder(..)) || (f is Cylinder(..) && g is Plane(..))
}

///|
/// The body with one rim blended.
fn blend_rim(
  body : @brep.Brep,
  pick : Int32,
  edge : Int32,
  cut : Cut,
  curvature~ : Bool = false,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let e = at(draft.edges, edge)
  guard e.curve is Circle(frame~, radius~) else {
    raise NotCovered("a blend of a curve that isn't a circle")
  }
  let (along, against) = draft.edge_faces(edge)
  let (flat, wall) = if at(draft.faces, along).surface is Plane(..) {
    (along, against)
  } else {
    (against, along)
  }
  let (_, n) = draft.flat_face(flat)
  // a hole's wall is turned over: its two parameters change places, so that it faces out
  let wall_face = at(draft.faces, wall).facing_out()
  guard wall_face.surface is Cylinder(frame=cylinder, ..) else {
    raise NotCovered("a rim of a surface that isn't a cylinder")
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  guard axis.cross(n).len() < 1.0e-9 &&
    axis.cross(cylinder.x_axis.cross(cylinder.y_axis)).len() < 1.0e-9 else {
    raise NotCovered("a rim that isn't square to its cylinder")
  }
  // the loops: the wall's is seam, rim, seam and the far end; the flat face's is the rim alone
  // (the far end may be in several pieces, where the rest of the body meets the wall, and the
  // wall may have openings of its own)
  guard wall_face.loops is [ring, .. openings] && ring.length() >= 4 else {
    raise NotCovered("a rim of a cylinder that isn't a whole one")
  }
  let round = ring.length()
  guard place_of(ring, q => q.edge == edge) is Some(rim_at) else {
    raise Broken("a rim its wall doesn't have")
  }
  let seam = at(ring, (rim_at + 1) % round)
  guard at(ring, (rim_at + round - 1) % round).edge == seam.edge &&
    seam.edge != edge else {
    raise NotCovered("a rim without a seam")
  }
  guard at(draft.edges, seam.edge).curve is Line(start=seam_start, end=seam_end) else {
    raise NotCovered("a cylinder with a curved seam")
  }
  let flat_face = at(draft.faces, flat)
  guard place_of(flat_face.loops, l => l.iter().any(q => q.edge == edge))
    is Some(rim_loop) &&
    at(flat_face.loops, rim_loop).length() == 1 else {
    raise NotCovered("a rim that is part of a longer loop")
  }
  let x = frame.x_axis
  let y = frame.y_axis
  let corner = at(draft.vertices, e.ends.0).point
  guard (corner - (frame.origin + x.scale(radius))).len() < 1.0e-6 else {
    raise NotCovered("a rim that doesn't start at its frame")
  }
  // the wall's outward side, and whether it stands on the flat face's outer side
  let wall_n = {
    let use_ = at(ring, rim_at)
    let (uv, _) = pcurve_at(use_.pcurve, e.interval.0)
    let (_, su, sv) = surface_at(
      wall_face.nurbs.unwrap_or(wall_face.surface),
      uv.x,
      uv.y,
    )
    let w = unit_of(su.cross(sv))
    if wall_face.forward {
      w
    } else {
      -w
    }
  }
  let bulge = if wall_n.dot(x) > 0.0 { 1.0 } else { -1.0 }
  let old = at(draft.edges, seam.edge)
  let far = at(
      draft.vertices,
      if old.ends.0 == e.ends.0 {
        old.ends.1
      } else {
        old.ends.0
      },
    ).point
  let up = if (far - corner).dot(n) > 0.0 { 1.0 } else { -1.0 }
  let concave = up > 0.0
  let (on_flat, on_wall) = match cut {
    Round(r) => (r, r)
    Flat(a, b) => if flat == along { (a, b) } else { (b, a) }
  }
  // a ridge's blend eats into the flat face's own side of the wall, a valley's out of it
  let toward = if concave { bulge } else { -bulge }
  let flat_radius = radius + toward * on_flat
  // as large as the disc it rims, a round takes all of it and is half a ball, a chamfer a cone
  // up to its apex: the face goes, and one point is left of it
  let whole = flat_radius.abs() <= 1.0e-9 * (1.0 + radius) &&
    toward < 0.0 &&
    !curvature &&
    flat_face.loops.length() == 1
  let flat_radius = if whole { 0.0 } else { flat_radius }
  guard whole || flat_radius > 1.0e-6 else { raise too_large() }
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let flat_center = frame.origin
  let wall_center = frame.origin + n.scale(up * on_wall)
  let flat_point = flat_center + x.scale(flat_radius)
  let wall_point = wall_center + x.scale(radius)
  let flat_vertex = draft.vertex(flat_point, tolerance)
  let wall_vertex = draft.vertex(wall_point, tolerance)
  let flat_rim = if whole {
    -1
  } else {
    draft.edge(
      circle_edge(flat_center, x, y, flat_radius, flat_vertex, tolerance),
    )
  }
  let wall_rim = draft.edge(
    circle_edge(wall_center, x, y, radius, wall_vertex, tolerance),
  )
  // round the axis, then from side 0 to side 1: whichever way round points out of the body
  let across = if frame.x_axis.cross(frame.y_axis).dot(n) > 0.0 {
    up * on_wall
  } else {
    -up * on_wall
  }
  // from the wall to the flat face the section runs (toward * on_flat, -across); the natural
  // normal of (round, that) is (-across, -toward * on_flat) in (out, axis), and it leans the
  // way the wall faces
  let wall_first = -across * bulge > 0.0
  let smooth = if curvature { Some(Smooth::of(0.5 * PI)) } else { None }
  let seam_edge = match cut {
    Round(_) =>
      draft.edge({
        curve: match smooth {
          Some(s) => s.curve(wall_point, corner, flat_point)
          None => quarter(wall_point, corner, flat_point, half_root)
        },
        nurbs: None,
        interval: (0.0, 1.0),
        ends: (wall_vertex, flat_vertex),
        tolerance,
      })
    Flat(_, _) => {
      let step = (flat_point - wall_point).scale(1.0 / on_wall)
      let (start, interval) = if wall_first {
        (wall_point, (0.0, on_wall))
      } else {
        (flat_point, (-on_wall, 0.0))
      }
      draft.edge({
        curve: Line(start~, end=start + step),
        nurbs: None,
        interval,
        ends: (wall_vertex, flat_vertex),
        tolerance,
      })
    }
  }
  let seam_interval = at(draft.edges, seam_edge).interval
  let first = if wall_first { wall_rim } else { flat_rim }
  let last = if wall_first { flat_rim } else { wall_rim }
  let one = (0.0, 1.0)
  let up_seam = (u : Double) => {
    if wall_first {
      straight2(seam_interval, v2(u, 0.0), v2(u, 1.0))
    } else {
      straight2(seam_interval, v2(u, 1.0), v2(u, 0.0))
    }
  }
  let loop_ : Array[DUse] = [
    {
      edge: first,
      forward: true,
      pcurve: straight2(one, v2(0.0, 0.0), v2(1.0, 0.0)),
    },
    { edge: seam_edge, forward: wall_first, pcurve: up_seam(1.0), },
    {
      edge: last,
      forward: false,
      pcurve: straight2(one, v2(0.0, 1.0), v2(1.0, 1.0)),
    },
    { edge: seam_edge, forward: !wall_first, pcurve: up_seam(0.0), },
  ].filter(q => q.edge >= 0)
  let flat_net = circle_net(flat_center, x, y, flat_radius)
  let wall_net = circle_net(wall_center, x, y, radius)
  let corner_net = circle_net(flat_center, x, y, radius)
  let net : Array[Array[@geom.HPoint]] = []
  for i, p in flat_net {
    let q = at(wall_net, i)
    let (a, b) = if wall_first { (q, p) } else { (p, q) }
    net.push(
      match cut {
        Round(_) if smooth is Some(s) => s.net(a, at(corner_net, i), b)
        Round(_) => [a, corner_net[i].scale(half_root), b]
        Flat(_, _) => [a, b]
      },
    )
  }
  let across_knots = match cut {
    Round(_) if curvature => smooth_knots()
    Round(_) => [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
    Flat(_, _) => [0.0, 0.0, 1.0, 1.0]
  }
  // the wall's part of the old rim's place, moved along the axis to the new rim
  let run = seam_end - seam_start
  let t = (wall_point - seam_start).dot(run) / run.dot(run)
  let at_end = old.ends.1 == e.ends.0
  let trimmed = if at_end {
    { ..old, interval: (old.interval.0, t), ends: (old.ends.0, wall_vertex), }
  } else {
    { ..old, interval: (t, old.interval.1), ends: (wall_vertex, old.ends.1), }
  }
  guard trimmed.interval.1 - trimmed.interval.0 > 1.0e-9 else {
    raise too_large()
  }
  draft.edges[seam.edge] = trimmed
  let (seam_uv, _) = pcurve_at(seam.pcurve, t)
  let (rim_a, _) = pcurve_at(at(ring, rim_at).pcurve, e.interval.0)
  let (rim_b, _) = pcurve_at(at(ring, rim_at).pcurve, e.interval.1)
  let rim_line = if (rim_a.x - rim_b.x).abs() > (rim_a.y - rim_b.y).abs() {
    straight2(one, v2(rim_a.x, seam_uv.y), v2(rim_b.x, seam_uv.y))
  } else {
    straight2(one, v2(seam_uv.x, rim_a.y), v2(seam_uv.x, rim_b.y))
  }
  let wall_loop : Array[DUse] = []
  for q in ring {
    wall_loop.push(
      if q.edge == edge {
        { edge: wall_rim, forward: q.forward, pcurve: rim_line, }
      } else if q.edge == seam.edge {
        { ..q, pcurve: recut(q.pcurve, trimmed.interval), }
      } else {
        q
      },
    )
  }
  if round > 4 || openings.length() > 0 {
    check_loops_apart([wall_loop, ..openings])
  }
  let flat_loops = flat_face.loops.copy()
  if whole {
    flat_loops.clear()
  } else {
    flat_loops[rim_loop] = [
      {
        edge: flat_rim,
        forward: at(at(flat_face.loops, rim_loop), 0).forward,
        pcurve: plane_pcurve(flat_face.surface, at(draft.edges, flat_rim)),
      },
    ]
  }
  // the rim of a tube whose two blends take all of it
  let all = !whole && draft.is_pressed({ ..flat_face, loops: flat_loops, })
  if !all {
    check_loops_apart(flat_loops)
  }
  // Seen in the bodies SolidCraft makes: a valley's round on a body with faces turned over
  // gives the faces anew, in the order of a walk; without such faces the order isn't this one.
  let walked = concave &&
    cut is Round(_) &&
    draft.faces.iter().any(f => !f.forward)
  if walked && rim_loop > 0 {
    // a valley's new rim is the last of the flat face's loops
    let moved = flat_loops.remove(rim_loop)
    flat_loops.push(moved)
  }
  let form : @brep.Surface = RationalSpline(
    u_knots=quarter_knots(1.0),
    v_knots=across_knots,
    homogeneous=net,
  )
  let surface = match cut {
    Round(_) if curvature => form
    Round(r) => {
      let center = wall_center + x.scale(flat_radius)
      let flat_support = support(flat_face, center, flat_point)
      let wall_support = support(
        { ..wall_face, loops: [wall_loop], },
        center,
        wall_point,
      )
      let flat_uv = {
        guard flat_face.surface is Plane(origin~, u_axis~, v_axis~) else {
          raise Broken("a flat face that isn't")
        }
        on_plane(origin, u_axis, v_axis, flat_point)
      }
      let wall_uv = pcurve_at(rim_line, 0.0).0
      let sides = [(flat_support, flat_uv), (wall_support, wall_uv)]
      if wall_first {
        sides.rev_in_place()
      }
      @brep.Surface::Blend(definition=torus_definition(r, center, sides))
    }
    Flat(_, _) =>
      Cone(
        frame={ origin: wall_center, x_axis: x, y_axis: y, },
        radius_at_origin=radius,
        half_angle=if across > 0.0 {
          -@det.atan2(flat_radius - radius, across)
        } else {
          @det.atan2(flat_radius - radius, -across)
        },
      )
  }
  let blend : DFace = {
    surface,
    nurbs: if curvature {
      None
    } else {
      Some(form)
    },
    domain: (one, one),
    loops: [loop_],
    forward: true,
    from: Blend(edge~, pick~),
  }
  if cut is Round(_) {
    // the original's round makes the whole body anew, no face turned over
    for i, f in draft.faces {
      if !f.forward && f.nurbs is Some(RationalSpline(..)) {
        // run backwards from the same first edge
        let out = f.facing_out()
        let loops : Array[Array[DUse]] = []
        for l in out.loops {
          loops.push(rotated(l, l.length() - 1))
        }
        draft.faces[i] = { ..out, loops, }
      }
    }
  }
  draft.faces[wall] = {
    ..wall_face,
    loops: [rotated(wall_loop, rim_at), ..openings],
  }
  draft.faces[flat] = { ..flat_face, loops: flat_loops, }
  draft.faces.push(blend)
  let count = draft.faces.length()
  let order = if whole {
    []
  } else if rim_loop == 0 || walked {
    draft.walk_order(if cut is Round(_) { wall } else { flat })
  } else {
    [count - 1, ..Array::makei(count - 1, i => i)]
  }
  // the ring between the corner and the blend, by Pappus
  let ring_volume = match cut {
    Round(r) if smooth is Some(s) =>
      2.0 * PI * r * r * (radius * s.area + toward * r * s.moments.0)
    Round(r) => {
      let side = toward * -1.0
      let square = r * r * (flat_radius + side * r / 2.0)
      let disc = PI * r * r / 4.0 * (flat_radius + side * 4.0 * r / (3.0 * PI))
      2.0 * PI * (square - disc)
    }
    Flat(_, _) => PI * on_flat * on_wall * (radius + toward * on_flat / 3.0)
  }
  let expected = if concave {
    before + ring_volume
  } else {
    before - ring_volume
  }
  let round = if cut is Round(r) && !curvature { r } else { 0.0 }
  let taken = [
    rim_taken(
      flat_center,
      n,
      x,
      radius,
      flat_point - corner,
      wall_point - corner,
      flat_point - corner + (wall_point - corner),
      round,
      [flat, wall],
    ),
  ]
  if all {
    let clear = draft.pressed([flat], in_place=true)
    clear.check_clear(draft.taken_beside(clear, taken))
  } else {
    draft.check_clear(taken)
  }
  if whole {
    ignore(draft.faces.remove(flat))
    let from = if flat < wall { wall - 1 } else { wall }
    return draft
      .reordered(draft.walk_order(from))
      .checked(v => (v - expected).abs() <= 1.0e-9 * before.abs())
  }
  let built = draft.reordered(order)
  let built = if all {
    guard place_of(order, i => i == flat) is Some(i) else {
      raise Broken("a face without its place")
    }
    built.pressed([i])
  } else {
    built
  }
  built.checked(v => (v - expected).abs() <= 1.0e-9 * before.abs())
}

///|
/// A blend's support as its definition writes it, and how far the ball's centre is from it
/// along its natural normal.
fn support(
  face : DFace,
  center : @values.Vec3,
  contact : @values.Vec3,
) -> (Json, Double) raise DressError {
  let numbers = (a : Array[Double]) => Json::array(a.map(x => Json::number(x)))
  let point = (p : @values.Vec3) => numbers([p.x, p.y, p.z])
  match face.surface {
    Plane(origin~, u_axis~, v_axis~) => {
      let ((u0, u1), (v0, v1)) = face.domain
      let points : Array[Json] = []
      for u in [u0, u1] {
        for v in [v0, v1] {
          points.push(point(origin + u_axis.scale(u) + v_axis.scale(v)))
        }
      }
      let form : Map[String, Json] = {
        "points": Json::array(points),
        "u_count": 2,
        "u_degree": 1,
        "u_knots": numbers([u0, u0, u1, u1]),
        "v_count": 2,
        "v_degree": 1,
        "v_knots": numbers([v0, v0, v1, v1]),
        "weights": null,
      }
      let json : Json = {
        "Nurbs": { "form": Json::object(form), "kind": "Plane" },
      }
      (json, (center - contact).dot(u_axis.cross(v_axis)))
    }
    Cylinder(frame~, radius~) => {
      guard face.nurbs is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) else {
        raise NotCovered("a cylinder without its spline form")
      }
      let form = net_record(u_knots, v_knots, homogeneous)
      let json : Json = {
        "Nurbs": {
          "form": Json::object(form),
          "kind": "Cylinder",
          "revolution": {
            "origin": point(frame.origin),
            "radius": Json::number(radius),
            "semi_angle_deg": 0.0,
            "x_axis": point(frame.x_axis),
            "y_axis": point(frame.y_axis),
          },
        },
      }
      let ((u0, u1), (v0, v1)) = face.domain
      let (p, su, sv) = surface_at(
        face.nurbs.unwrap_or(face.surface),
        0.5 * (u0 + u1),
        0.5 * (v0 + v1),
      )
      // the natural normal is along the radius, out or in
      let z = frame.x_axis.cross(frame.y_axis)
      let radial = p - frame.origin
      let radial = radial - z.scale(radial.dot(z))
      let sign = if su.cross(sv).dot(radial) > 0.0 { 1.0 } else { -1.0 }
      let c = contact - frame.origin
      let c = unit_of(c - z.scale(c.dot(z)))
      (json, sign * (center - contact).dot(c))
    }
    Sphere(frame~, ..) => {
      guard face.nurbs is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) else {
        raise NotCovered("a ball without its spline form")
      }
      let form = net_record(u_knots, v_knots, homogeneous)
      let json : Json = {
        "Nurbs": { "form": Json::object(form), "kind": "Sphere" },
      }
      let ((u0, u1), (v0, v1)) = face.domain
      let (p, su, sv) = surface_at(
        face.nurbs.unwrap_or(face.surface),
        0.5 * (u0 + u1),
        0.5 * (v0 + v1),
      )
      let sign = if su.cross(sv).dot(p - frame.origin) > 0.0 {
        1.0
      } else {
        -1.0
      }
      let out = unit_of(contact - frame.origin)
      (json, sign * (center - contact).dot(out))
    }
    _ => raise NotCovered("a round on such a face")
  }
}

///|
/// A rational net as a blend's definition writes it.
fn net_record(
  u_knots : Array[Double],
  v_knots : Array[Double],
  homogeneous : Array[Array[@geom.HPoint]],
) -> Map[String, Json] raise DressError {
  let numbers = (a : Array[Double]) => Json::array(a.map(x => Json::number(x)))
  let points : Array[Json] = []
  let weights : Array[Double] = []
  for row in homogeneous {
    for h in row {
      points.push(numbers([h.x, h.y, h.z]))
      weights.push(h.w)
    }
  }
  let across = at(homogeneous, 0).length()
  {
    "points": Json::array(points),
    "u_count": Json::number(homogeneous.length().to_double()),
    "u_degree": Json::number(
      (u_knots.length() - homogeneous.length() - 1).to_double(),
    ),
    "u_knots": numbers(u_knots),
    "v_count": Json::number(across.to_double()),
    "v_degree": Json::number((v_knots.length() - across - 1).to_double()),
    "v_knots": numbers(v_knots),
    "weights": numbers(weights),
  }
}

///|
/// The definition of a torus rolled between two supports, with where the ball first touches
/// each: `exact_round`, as the original writes it.
fn torus_definition(
  radius : Double,
  center : @values.Vec3,
  sides : Array[((Json, Double), @values.Vec2)],
  along_v~ : Bool = false,
) -> Json {
  let numbers = (a : Array[Double]) => Json::array(a.map(x => Json::number(x)))
  {
    "exact_round": {
      "class": "Circle",
      "inputs": {
        "ball_on_collapsed": true,
        "centre": numbers([center.x, center.y, center.z]),
        "offsets": numbers(sides.map(s => s.0.1)),
        "radii_can_change": false,
        "tol": 1.0e-5,
        "uv": Json::array(sides.map(s => numbers([s.1.x, s.1.y]))),
      },
      "leader": null,
      "leader_map": { "a": 0.0, "along_v": Json::boolean(along_v), "b": 1.0 },
      "net_kind": "Torus",
      "order": 1,
      "radius": Json::number(radius),
      "supports": Json::array(sides.map(s => s.0.0)),
    },
  }
}
