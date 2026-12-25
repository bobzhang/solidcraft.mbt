// Shells whose wall can't stand as it was built. New in this port: the original cuts what is round
// a pocket off where the body is opened and joins walls that meet, this port doesn't yet.

///|
/// The faces a shell opens: which, the planes of the flat ones, each a point on it and the way out
/// of the body, and whether any is round.
priv struct Openings {
  faces : Array[Int32]
  planes : Array[(@values.Vec3, @values.Vec3)]
  round : Bool
}

///|
/// The faces of `solid` picked at `picks`.
fn Openings::of(
  solid : @brep.Brep,
  picks : Array[@values.Vec3],
) -> Openings raise Failure {
  let faces = []
  let planes = []
  let mut round = false
  let size = exact_size(solid)
  for p in picks {
    let far = face_distances(solid, p)
    let near = far.fold(init=@double.infinity, fmin)
    for i, d in far {
      if d <= near + saved_reach(size) && solid.faces.get(i) is Some(face) {
        faces.push(i)
        match flat_side(face.surface) {
          Some((on, n)) => {
            let q = @faces.point_inside(solid, i) catch { _ => p }
            planes.push((on, if enters(solid, q, n) { -n } else { n }))
          }
          None => round = true
        }
      }
    }
  }
  { faces, planes, round, }
}

///|
/// Whether `p` lies more than `hair` outside the plane of an opened face.
fn Openings::beyond(self : Openings, p : @values.Vec3, hair : Double) -> Bool {
  self.planes.any(plane => (p - plane.0).dot(plane.1) > hair)
}

///|
/// Refuses the shells whose wall can't stand as it was built: `hollow`, made from `solid` with a
/// wall reaching `inwards` into it and `outwards` out of it, opened at `picks`.
fn check_hollow(
  solid : @brep.Brep,
  hollow : @brep.Brep,
  picks : Array[@values.Vec3],
  inwards~ : Double,
  outwards~ : Double,
) -> Unit raise Failure {
  let open = Openings::of(solid, picks)
  let hair = 1.0e-6 * (1.0 + exact_size(solid))
  if inwards > 0.0 {
    if sticks_out(solid, hollow, open, hair, outwards) {
      raise NotCovered(
        "hollowing a pocket that ends nearer to an opened face than the wall is thick",
      )
    }
    if crowds(solid, hollow, open, hair, inwards) {
      raise NotCovered("hollowing walls that run into each other")
    }
  }
}

///|
/// Whether a corner of `hollow` lies nearer to a face of `solid` that isn't opened than the wall is
/// thick: it is then inside the wall of that face, which runs on to the plane it opens at.
fn crowds(
  solid : @brep.Brep,
  hollow : @brep.Brep,
  open : Openings,
  hair : Double,
  wall : Double,
) -> Bool raise Failure {
  // The flat walls beside an opened face: a point of each, the way in, and their edge there.
  let beside = []
  for edge in solid.edges {
    guard edge.curve is Line(..) &&
      edge.uses.map(u => u.face)[:] is [f, g] &&
      open.faces.contains(f) != open.faces.contains(g) else {
      continue
    }
    let i = if open.faces.contains(f) { g } else { f }
    guard solid.faces.get(i) is Some(face) &&
      flat_side(face.surface) is Some((on, n)) &&
      solid.vertices.get(edge.vertices.0) is Some(a) &&
      solid.vertices.get(edge.vertices.1) is Some(b) else {
      continue
    }
    let q = @faces.point_inside(solid, i) catch { _ => a.point }
    let into = if enters(solid, q, n) { n } else { -n }
    beside.push((on, into, a.point, b.point - a.point))
  }
  for v in hollow.vertices {
    for wall_ in beside {
      let (on, into, a, along) = wall_
      let deep = (v.point - on).dot(into)
      let foot = v.point - into.scale(deep)
      let at = (foot - a).dot(along)
      if deep > 10.0 * hair &&
        deep < wall - 10.0 * hair &&
        at > 0.0 &&
        at < along.dot(along) &&
        open.beyond(foot, 10.0 * hair) &&
        !open.beyond(v.point, hair) &&
        (foot - a).cross(along).len() < wall * along.len() {
        return true
      }
    }
    let mut near = @double.infinity
    for i, d in face_distances(solid, v.point) {
      if !open.faces.contains(i) {
        near = fmin(near, d)
      }
    }
    if near > 10.0 * hair && near < wall - 10.0 * hair {
      return true
    }
  }
  false
}

///|
/// Whether `hollow`, made from `solid` by a wall reaching `out` beyond its faces (0 for a wall
/// inwards), comes out through an opened face: the wall round a pocket whose floor is nearer to
/// that face than the wall goes in does.
fn sticks_out(
  solid : @brep.Brep,
  hollow : @brep.Brep,
  open : Openings,
  hair : Double,
  out : Double,
) -> Bool raise Failure {
  if open.planes.is_empty() && !open.round {
    return false
  }
  let ways = open.planes.map(plane => plane.1)
  if open.round {
    ways.append([@values.vec3_x, @values.vec3_y, @values.vec3_z])
  }
  let step = skin_step(solid)
  // The wall can only come out through an opened face.
  let ask = []
  for p in outer_spots(hollow, ways) {
    if !open.round && !open.beyond(p, hair) {
      continue
    }
    let away = face_distances(solid, p).fold(init=@double.infinity, fmin)
    if out > 0.0 && away > out - hair {
      // On the wall's own outside.
      continue
    }
    if away > step {
      ask.push(p)
    } else if away > hair && open.beyond(p, hair) {
      // Too near the skin to ask on which side of it.
      return true
    }
  }
  if ask.is_empty() {
    return false
  }
  @boolean.contains(solid, ask).any(inside => !inside) catch {
    _ => ask.any(p => open.beyond(p, hair))
  }
}

///|
/// Points of a body that reach farthest along each of `ways` and against it, and some between:
/// its corners, where its edges turn back and where its balls and rings do.
fn outer_spots(
  brep : @brep.Brep,
  ways : Array[@values.Vec3],
) -> Array[@values.Vec3] raise Failure {
  let spots = brep.vertices.map(v => v.point)
  spots.append(edge_middles(brep))
  for edge in brep.edges {
    if edge.parameters() is (Line(..) | SurfaceIntersection(..)) {
      continue
    }
    for way in ways {
      turning_points(edge, way, p => spots.push(p))
    }
  }
  for i, face in brep.faces {
    let own = match face.surface {
      Sphere(frame={ origin: centre, .. }, radius~)
      | BallPatch(center=centre, radius~) =>
        ways.map(way => centre + way.scale(radius)) +
        ways.map(way => centre - way.scale(radius))
      Torus(frame~, major_radius~, minor_radius~, ..) =>
        match @geom.directed_unit(frame.x_axis.cross(frame.y_axis)) {
          Some(z) =>
            turned_spots(
              frame.origin,
              z,
              frame.x_axis,
              major_radius,
              minor_radius,
              ways,
            )
          None => []
        }
      Blend(definition~) =>
        match blend_torus(definition) {
          Some((centre, z, major, minor)) =>
            match perpendicular(z) {
              Some(x) => turned_spots(centre, z, x, major, minor, ways)
              None => []
            }
          None => []
        }
      _ => []
    }
    for p in own {
      if face_distances(brep, p).get(i) is Some(far) &&
        far <= 1.0e-7 * (1.0 + p.len()) {
        spots.push(p)
      }
    }
    if flat_side(face.surface) is None {
      spots.push(@faces.point_inside(brep, i)) catch {
        _ => ()
      }
    }
  }
  spots
}

///|
/// The points of a ring that reach farthest along each of `ways`, `x` one of its radial
/// directions.
fn turned_spots(
  centre : @values.Vec3,
  z : @values.Vec3,
  x : @values.Vec3,
  major : Double,
  minor : Double,
  ways : Array[@values.Vec3],
) -> Array[@values.Vec3] {
  let spots = []
  for way in ways {
    let flat = way - z.scale(way.dot(z))
    let outs = if flat.len() < 1.0e-9 {
      [x, -x, z.cross(x), -z.cross(x)]
    } else {
      let out = flat.scale(1.0 / flat.len())
      [out, -out]
    }
    for out in outs {
      let ring = centre + out.scale(major)
      spots.push(ring + way.scale(minor))
      spots.push(ring - way.scale(minor))
    }
  }
  spots
}
