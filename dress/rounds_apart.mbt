// New in this port, not ported: rounds of one radius along part of a ring that the wall's seam
// cuts in two. As `ring_pieces.mbt` says of curvature-continuous ones, the original
// (solidcore-blend) keeps the two pieces as faces of their own where both are longer than the
// round's radius.

///|
/// `made`, with the two pieces of a ring as rolled balls of their own where the original has them so.
fn rounds_apart(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  made : Dressed,
) -> Dressed raise DressError {
  guard cuts.iter().any(c => c.2 is Round(_)) else { return made }
  let draft = Draft::hollow(body)
  let cuts = draft.with_pieces(cuts)
  let after = Draft::hollow(made.body)
  let faces = made.body.faces.copy()
  let mut changed = false
  for i, c in cuts {
    guard c.2 is Round(radius) && draft.arc_length(c.1) is Some(long) else {
      continue
    }
    for j in 0..<i {
      let o = at(cuts, j)
      let (a, b) = at(draft.edges, c.1).ends
      let (p, q) = at(draft.edges, o.1).ends
      guard (a == p || a == q) != (b == p || b == q) &&
        draft.arc_length(o.1) is Some(other) &&
        draft.wall_beside(c.1) is Some(wall) &&
        draft.wall_beside(o.1) is Some(next) &&
        draft.one_cylinder(wall, next) &&
        draft.on_circle(o.1, at(draft.edges, c.1).middle()) &&
        fmin(long, other) > radius * (1.0 + 1.0e-6) else {
        continue
      }
      let mine : Array[Int32] = []
      let theirs : Array[Int32] = []
      for k, f in made.faces {
        if f is Blend(edge~, ..) {
          if edge == c.1 {
            mine.push(k)
          } else if edge == o.1 {
            theirs.push(k)
          }
        }
      }
      guard (mine, theirs) is ([k], [m]) else { continue }
      // (records of two rolled balls are two faces already)
      guard at(faces, k).surface is Torus(..) &&
        at(faces, m).surface is Torus(..) else {
        continue
      }
      for p in [(k, c.1), (m, o.1)] {
        faces[p.0] = {
          ..at(faces, p.0),
          surface: draft.rolled(p.1, after, p.0),
        }
      }
      changed = true
    }
  }
  if changed {
    { ..made, body: { ..made.body, faces, }, }
  } else {
    made
  }
}

///|
/// The torus of `after`'s face `index` as the ball that rolls along `edge` between its two faces;
/// `start`: which way from the axis it starts, where that is known.
fn Draft::rolled(
  self : Draft,
  edge : Int32,
  after : Draft,
  index : Int32,
  start? : @values.Vec3,
) -> @brep.Surface raise DressError {
  let f = at(after.faces, index)
  guard f.surface is Torus(frame~, major_radius~, minor_radius~, ..) else {
    raise Broken("a round that is no torus")
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let from_axis = (p : @values.Vec3) => {
    let r = p - frame.origin
    unit_of(r - axis.scale(r.dot(axis)))
  }
  let ((u0, u1), (v0, v1)) = f.domain
  let (mid, du, dv) = surface_at(
    f.nurbs.unwrap_or(f.surface),
    0.5 * (u0 + u1),
    0.5 * (v0 + v1),
  )
  let around = axis.cross(from_axis(mid))
  let along_v = dv.dot(around).abs() * du.len() >
    du.dot(around).abs() * dv.len()
  // the ball starts where the piece does along its edge, which may be past the edge's own end
  let e = at(self.edges, edge)
  let middle = from_axis(e.middle())
  let (t0, t1) = e.interval
  let along = curve_at(e.nurbs.unwrap_or(e.curve), 0.5 * (t0 + t1)).1
  let across = axis.cross(middle)
  let across = if across.dot(along) < 0.0 { -across } else { across }
  let mut out = middle
  let mut least = 0.0
  for l in f.loops {
    for q in l {
      let r = from_axis(at(after.vertices, q.start(after)).point)
      let turn = @det.atan2(r.dot(across), r.dot(middle))
      if turn < least {
        least = turn
        out = r
      }
    }
  }
  let out = start.unwrap_or(out)
  let ball = frame.origin + out.scale(major_radius)
  let (a, b) = self.edge_faces(edge)
  let sides : Array[((Json, Double), @values.Vec2)] = []
  for k in [a, b] {
    let face = at(self.faces, k)
    let (uv, contact) = match face.surface {
      Plane(origin~, u_axis~, v_axis~) => {
        let n = u_axis.cross(v_axis)
        let contact = ball - n.scale((ball - origin).dot(n))
        (on_plane(origin, u_axis, v_axis, contact), contact)
      }
      Cylinder(frame=wall, radius~) => {
        let up = axis.scale((ball - wall.origin).dot(axis))
        let contact = wall.origin + up + out.scale(radius)
        (face.foot(contact).0, contact)
      }
      Sphere(frame=wall, radius~) => {
        let contact = wall.origin + unit_of(ball - wall.origin).scale(radius)
        (face.foot(contact).0, contact)
      }
      _ => raise NotCovered("a round on such a face")
    }
    sides.push((support(face, ball, contact), uv))
  }
  Blend(definition=torus_definition(minor_radius, ball, sides, along_v~))
}

///|
/// How long an edge is that is part of a circle.
fn Draft::arc_length(self : Draft, edge : Int32) -> Double? raise DressError {
  let e = at(self.edges, edge)
  guard e.curve is Circle(radius~, ..) && e.ends.0 != e.ends.1 else {
    return None
  }
  // from its middle: the chord to there is of half the arc
  let half = (e.middle() - at(self.vertices, e.ends.0).point).len()
  Some(4.0 * radius * @det.asin(fmin(0.5 * half / radius, 1.0)))
}
