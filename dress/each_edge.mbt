// New in this port, not ported: which picked edge each piece of a round belongs to. Where bosses
// or holes interrupt a circle its round is made all the way round and cut out again
// (`islands.mbt`), and the pieces are then of one torus. The original rolls a ball along each
// edge by itself and keeps with each round where the ball starts, so that its pieces stay faces
// of their own, however smoothly they run on (seen in the bodies of the designs it saved).

///|
/// The body with each piece of a torus named by its own edge of `cuts`, edges of `body`, and
/// with that edge's own record.
fn by_each_edge(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  made : Dressed,
) -> Dressed raise DressError {
  guard cuts.length() > 1 else { return made }
  let pieces : Array[Int32] = []
  for i, f in made.faces {
    if f is Blend(..) && at(made.body.faces, i).surface is Blend(..) {
      pieces.push(i)
    }
  }
  // the pieces that have a record in common with another
  let shared = pieces.filter(i => {
    pieces
    .iter()
    .any(j => i != j && made.body.faces[i].surface == made.body.faces[j].surface)
  })
  guard !shared.is_empty() else { return made }
  let before = Draft::hollow(body)
  let after = Draft::hollow(made.body)
  let faces = made.faces.copy()
  let solid = made.body.faces.copy()
  let own : Array[(Int32, (Int32, Int32, Cut))] = []
  for i in shared {
    let f = at(after.faces, i)
    let ((u0, u1), (v0, v1)) = f.domain
    let (middle, _, _) = surface_at(
      f.nurbs.unwrap_or(f.surface),
      0.5 * (u0 + u1),
      0.5 * (v0 + v1),
    )
    let mut nearest : (Double, (Int32, Int32, Cut))? = None
    for c in cuts {
      let far = at(before.edges, c.1).distance_to(middle)
      if nearest is None || (nearest is Some(n) && far < n.0) {
        nearest = Some((far, c))
      }
    }
    guard nearest is Some((_, c)) else { return made }
    own.push((i, c))
  }
  // all of one edge: that edge's round cut in pieces
  for o in own {
    let (i, c) = o
    guard c.2 is Round(r) &&
      own
      .iter()
      .any(p => {
        p.1.1 != c.1 &&
        made.body.faces[p.0].surface == made.body.faces[i].surface
      }) else {
      continue
    }
    guard at(made.body.faces, i).surface is Blend(definition~) &&
      torus_of(definition) is Ring(center~, axis~, major~, ..) else {
      continue
    }
    let e = at(before.edges, c.1)
    // the ball starts where the piece does, which may be past the edge's own end
    let from_axis = (p : @values.Vec3) => {
      let r = p - center
      unit_of(r - axis.scale(r.dot(axis)))
    }
    let middle = from_axis(e.middle())
    let curve = e.nurbs.unwrap_or(e.curve)
    let (t0, t1) = e.interval
    let along = curve_at(curve, 0.5 * (t0 + t1)).1
    let across = axis.cross(middle)
    let across = if across.dot(along) < 0.0 { -across } else { across }
    let mut out = middle
    let mut least = 0.0
    for l in at(after.faces, i).loops {
      for q in l {
        let r = from_axis(at(after.vertices, q.start(after)).point)
        let turn = @det.atan2(r.dot(across), r.dot(middle))
        if turn < least {
          least = turn
          out = r
        }
      }
    }
    let ball = center + out.scale(major)
    let (a, b) = before.edge_faces(c.1)
    // the flat face first or the wall, as it was
    let flat_first = definition
      is Object(
        { "exact_round": Object({ "supports": Array([one, ..]), .. }), .. },
      ) &&
      one is Object({ "Nurbs": Object({ "kind": String("Plane"), .. }), .. })
    let (a, b) = if (at(before.faces, a).surface is Plane(..)) == flat_first {
      (a, b)
    } else {
      (b, a)
    }
    let sides : Array[((Json, Double), @values.Vec2)] = []
    for k in [a, b] {
      let face = at(before.faces, k)
      let (uv, contact) = match face.surface {
        Plane(origin~, u_axis~, v_axis~) => {
          let n = u_axis.cross(v_axis)
          let contact = ball - n.scale((ball - origin).dot(n))
          (on_plane(origin, u_axis, v_axis, contact), contact)
        }
        Cylinder(frame~, radius~) => {
          let up = axis.scale((ball - frame.origin).dot(axis))
          let contact = frame.origin + up + out.scale(radius)
          (face.foot(contact).0, contact)
        }
        _ => raise NotCovered("a round on such a face")
      }
      sides.push((support(face, ball, contact), uv))
    }
    let along_v = definition
      is Object(
        {
          "exact_round": Object(
            { "leader_map": Object({ "along_v": True, .. }), .. },
          ),
          ..
        },
      )
    solid[i] = {
      ..solid[i],
      surface: Blend(definition=torus_definition(r, ball, sides, along_v~)),
    }
    faces[i] = Blend(edge=c.1, pick=c.0)
  }
  { ..made, body: { ..made.body, faces: solid, }, faces, }
}
