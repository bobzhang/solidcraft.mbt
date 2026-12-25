// New in this port, not ported: rounds of valleys larger than the wall beside them, as at the
// foot of a boss lower than the radius. The original's ball then touches the floor and the
// wall's far edge, and nothing of the wall is left (what its app gives; its executives come to it
// by the overflow across a cliff). That is the round of the same radius of a body whose wall
// leans about its far edge until the ball touches it there, which takes exactly all of the wall.

///|
/// A wall that leans: its new plane's normal out of the body, a direction in it, and a point.
priv struct Leaning {
  along : @values.Vec3
  normal : @values.Vec3
  point : @values.Vec3
  /// Along the floor away from the wall, and how far that way the round would touch it beside a
  /// wall high enough.
  away : @values.Vec3
  whole : Double
}

///|
/// The far edge's distance from the blended edge on a wall that is a rectangle with it as one
/// side; nothing of any other face.
fn Draft::low_wall(
  self : Draft,
  s : Strip,
  face : Int32,
  into : @values.Vec3,
) -> (Double, Int32)? raise DressError {
  let f = at(self.faces, face)
  guard f.surface is Plane(..) && f.loops is [l] && l.length() == 4 else {
    return None
  }
  guard place_of(l, q => q.edge == s.edge) is Some(k) else { return None }
  for q in l {
    let e = at(self.edges, q.edge)
    guard e.curve is Line(..) && e.nurbs is None else { return None }
  }
  let beyond = at(l, (k + 2) % 4).edge
  let far = at(self.edges, beyond)
  let a = at(self.vertices, far.ends.0).point - s.start
  let b = at(self.vertices, far.ends.1).point - s.start
  let (h, g) = (a.dot(into), b.dot(into))
  // the two sides square to the edge, or the round would end elsewhere on the far edge
  guard (h - g).abs() < 1.0e-9 && h > 0.0 else { return None }
  let (one, other) = self.edge_faces(beyond)
  Some((h, if one == face { other } else { one }))
}

///|
/// The wall of a round's strip that is lower than the round needs, leaning.
fn Draft::leaning_wall(
  self : Draft,
  s : Strip,
  r : Double,
) -> (Int32, Leaning)? raise DressError {
  let mut found : (Int32, Leaning)? = None
  for side in [0, 2] {
    let (_, into, back) = s.side_values(side)
    let face = if side == 0 { s.faces.0 } else { s.faces.1 }
    guard self.low_wall(s, face, into) is Some((high, top)) &&
      high < back - 1.0e-7 else {
      continue
    }
    guard found is None else { raise too_large() }
    let (out, away, _) = s.side_values(2 - side)
    // the far edge from the blended one: over the floor and along it
    let foot = into.scale(high)
    let up = foot.dot(out)
    let under = r * r - (r - up) * (r - up)
    guard up > 1.0e-7 && under > 0.0 else { raise too_large() }
    let center = away.scale(foot.dot(away) + under.sqrt()) + out.scale(r)
    let normal = unit_of(center - foot)
    // where what is left there would be sharper than square the original's app builds something
    // else, with the wall carried on
    guard normal.dot(self.flat_face(top).1) >= -1.0e-9 else {
      raise too_large()
    }
    let (_, _, whole) = s.side_values(2 - side)
    found = Some(
      (face, { along: s.d, normal, point: s.start + foot, away, whole, }),
    )
  }
  found
}

///|
/// The rounds of valleys, some of whose walls are lower than they need, held at those walls' far
/// edges.
fn blend_held(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let leaning : Map[Int32, Leaning] = Map([])
  let feet : Map[Int32, Bool] = Map([])
  for c in cuts {
    guard c.2 is Round(r) && at(draft.edges, c.1).curve is Line(..) else {
      raise too_large()
    }
    let s = strip_of(draft, c.0, c.1, c.2, None)
    guard s.concave && s.arc is None && s.bent is None else {
      raise too_large()
    }
    guard draft.leaning_wall(s, r) is Some((face, wall)) else { continue }
    guard !leaning.contains(face) else { raise too_large() }
    leaning[face] = wall
    let (a, b) = at(draft.edges, c.1).ends
    // two that meet the original's app builds at some radii and refuses at others next to them
    guard !cuts
      .iter()
      .any(o => {
        o.1 != c.1 &&
        ({
          let ends = draft.edges[o.1].ends
          ends.0 == a || ends.0 == b || ends.1 == a || ends.1 == b
        })
      }) else {
      raise too_large()
    }
    feet[a] = true
    feet[b] = true
  }
  guard leaning.length() > 0 else { raise too_large() }
  let old = draft.vertices.map(v => v.point)
  // where the walls' feet come to
  let corners = draft.corners()
  for v, _ in feet {
    guard at(corners, v) is [a, b, c] else { raise too_large() }
    let here = at(draft.vertices, v).point
    // a face's normal, and how far off this place it now is
    let off = (c : (Int32, Int32, Int32)) => {
      match leaning.get(c.0) {
        Some(w) => (w.normal, (w.point - here).dot(w.normal))
        None => (draft.flat_face(c.0).1, 0.0)
      }
    }
    let to = planes_meet(here, off(a), off(b), off(c))
    draft.vertices[v] = { ..at(draft.vertices, v), point: to, }
  }
  // between walls that close in on it the original's app gives a round up before it has no
  // length left: at 22 hundredths of the edge's, and not at 29
  for c in cuts {
    let (a, b) = at(draft.edges, c.1).ends
    guard at(draft.edges, c.1).curve is Line(start~, end~) else {
      raise too_large()
    }
    let (p, q) = (at(draft.vertices, a).point, at(draft.vertices, b).point)
    let (one, other) = draft.edge_faces(c.1)
    let wall = match leaning.get(one) {
      Some(w) => Some(w)
      None => leaning.get(other)
    }
    guard wall is Some(wall) else { continue }
    let before = (end - start).len()
    let after = (q - p).dot(end - start) / before
    let way = (p - at(old, a)).dot(wall.away)
    guard way > 0.0 &&
      before - (before - after) * wall.whole / way >= 0.285 * before else {
      raise too_large()
    }
  }
  let moved : Array[Bool] = draft.edges.map(e => {
    feet.contains(e.ends.0) || feet.contains(e.ends.1)
  })
  for i, e in draft.edges {
    guard at(moved, i) else { continue }
    guard e.curve is Line(start~, end~) && e.nurbs is None else {
      raise too_large()
    }
    let (p, q) = (
      at(draft.vertices, e.ends.0).point,
      at(draft.vertices, e.ends.1).point,
    )
    // (an edge along a face the wall leans away over is used up)
    guard (q - p).dot(end - start) > 1.0e-9 else { raise too_large() }
    draft.edges[i] = { ..e, curve: Line(start=p, end=q), interval: (0.0, 1.0), }
  }
  for i, f in draft.faces {
    guard f.loops.iter().any(l => l.iter().any(q => moved[q.edge])) else {
      continue
    }
    guard f.surface is Plane(..) else { raise too_large() }
    let surface = match leaning.get(i) {
      Some(w) => {
        let n = if f.forward { w.normal } else { -w.normal }
        @brep.Surface::Plane(
          origin=w.point,
          u_axis=w.along,
          v_axis=n.cross(w.along),
        )
      }
      None => f.surface
    }
    let loops : Array[Array[DUse]] = []
    for l in f.loops {
      let uses : Array[DUse] = []
      for q in l {
        uses.push({
          ..q,
          pcurve: plane_pcurve(surface, at(draft.edges, q.edge)),
        })
      }
      loops.push(uses)
    }
    check_loops_apart(loops)
    draft.faces[i] = if leaning.contains(i) {
      { ..f, surface, nurbs: None, domain: around(loops), loops, }
    } else {
      { ..f, loops, }.reaching()
    }
  }
  let leant = draft.finish()
  let now = Draft::hollow(leant.body)
  let there = found_again(draft, now, cuts, e => e)
  let made = blend_edges(leant.body, there, warning)
  // by the numbers of the body that was given
  let faces : Array[FaceFrom] = []
  for f in made.faces {
    faces.push(
      match f {
        Operand(i) => at(leant.faces, i)
        Blend(edge~, pick~) => {
          guard place_of(there, c => c.1 == edge) is Some(k) else {
            raise Broken("a blend without its edge")
          }
          Blend(edge=at(cuts, k).1, pick~)
        }
        Corner(v) => {
          let p = at(now.vertices, v).point
          guard place_of(draft.vertices, w => (w.point - p).len() < 1.0e-9)
            is Some(w) else {
            raise Broken("a corner without its place")
          }
          Corner(w)
        }
        f => f
      },
    )
  }
  { ..made, faces, }
}
