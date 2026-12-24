// New in this port, not ported: rounds and chamfers of a valley whose foot ends on an edge of the
// body, as at the foot of a drafted wall that reaches the side of its block. Four faces meet
// there: the two of the valley, the block's side and the wall's own end, which leans back from
// it. SolidCraft's app closes the blend with the wall's end, carried on (its volumes say so).
// So the block is made longer past that side for a while, which leaves three faces at the corner,
// and the piece put on is cut off again.

///|
/// A flat face of straight edges alone, as an outline in its own plane, counter-clockwise about
/// its outward normal.
fn Draft::flat_outline(
  self : Draft,
  face : Int32,
) -> (@values.Plane, @values.Region2) raise DressError {
  let other = () => NotCovered(FOUR_FACES)
  let (o, n) = self.flat_face(face)
  guard at(self.faces, face).loops is [ring] else { raise other() }
  let side = if n.x.abs() < 0.6 { v3(1.0, 0.0, 0.0) } else { v3(0.0, 1.0, 0.0) }
  let x = unit_of(n.cross(side))
  let y = n.cross(x)
  let points : Array[@values.Vec2] = []
  for q in ring {
    guard at(self.edges, q.edge).curve is Line(..) else { raise other() }
    let p = at(self.vertices, q.start(self)).point - o
    points.push(v2(p.dot(x), p.dot(y)))
  }
  if turned_area(points) < 0.0 {
    points.rev_in_place()
  }
  ({ origin: o, x, y, }, { outer: @values.Loop2::polygon(points), holes: [], })
}

///|
/// The sides of the body that valleys among the cuts end on together with another face, one that
/// leans back from the side.
fn Draft::sides_past_feet(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[Int32] raise DressError {
  let other = () => NotCovered(FOUR_FACES)
  let corners = self.corners()
  let sides : Array[Int32] = []
  for c in cuts {
    guard self.convex(c.1) == Some(false) &&
      at(self.edges, c.1).curve is Line(..) else {
      raise other()
    }
    let (a, b) = self.edge_faces(c.1)
    let ends = at(self.edges, c.1).ends
    for v in [ends.0, ends.1] {
      let here = at(corners, v)
      if here.length() == 3 {
        continue
      }
      guard here.length() == 4 else { raise other() }
      let others : Array[Int32] = []
      for h in here {
        if h.0 != a && h.0 != b && !others.contains(h.0) {
          others.push(h.0)
        }
      }
      guard others is [f, g] else { raise other() }
      // the side meets one face of the valley in a ridge, the wall's end the other
      let mut side : Int32? = None
      for i, e in self.edges {
        if e.ends.0 != v && e.ends.1 != v {
          continue
        }
        let (p, q) = self.edge_faces(i)
        for s in [(f, g), (g, f)] {
          if (p == s.0 && q == s.1) || (p == s.1 && q == s.0) {
            // the edge between the two lies in the plane of the valley's face the side meets
            let m = e.middle()
            for own in [a, b] {
              let (o, n) = self.flat_face(own)
              if (m - o).dot(n).abs() < 1.0e-7 &&
                self.meet_in_ridge(s.0, own, v) {
                guard side is None else { raise other() }
                side = Some(s.0)
              }
            }
          }
        }
      }
      guard side is Some(s) else { raise other() }
      let (_, m) = self.flat_face(s)
      let (_, n) = self.flat_face(if s == f { g } else { f })
      let up = (self.vertices[v].point - at(self.edges, c.1).middle()).dot(m)
      // the wall's end faces the side's way, tilted back from it
      guard up > 1.0e-6 && n.dot(m) > 1.0e-3 else { raise other() }
      if !sides.contains(s) {
        sides.push(s)
      }
    }
  }
  sides
}

///|
/// Whether the faces meet in a ridge that ends at `v`.
fn Draft::meet_in_ridge(
  self : Draft,
  f : Int32,
  g : Int32,
  v : Int32,
) -> Bool raise DressError {
  for i, e in self.edges {
    if e.ends.0 == v || e.ends.1 == v {
      let (p, q) = self.edge_faces(i)
      if (p == f && q == g) || (p == g && q == f) {
        return self.convex(i) == Some(true)
      }
    }
  }
  false
}

///|
/// `blend` on the body made longer past the sides its valleys' feet end on, and that cut off
/// again. For "a blend that ends where other than three faces meet", where `blend` raises it.
fn blend_past_sides(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let other = () => NotCovered(FOUR_FACES)
  let draft = Draft::of(body)
  let sides = draft.sides_past_feet(cuts)
  guard !sides.is_empty() else { raise other() }
  let mut far = 0.0
  for c in cuts {
    far = fmax(
      far,
      match c.2 {
        Round(r) => r
        Flat(a, b) => fmax(a, b)
      },
    )
  }
  let (whole, _) = draft.measure()
  // each piece, and which of its faces lies on the side it is put on
  let pieces : Array[(@brep.Brep, Int32, Int32)] = []
  let mut long = body
  let mut names : Array[FaceFrom?] = Array::makei(body.faces.length(), i => {
    Some(Operand(i))
  })
  let mut more = 0.0
  for s in sides {
    let (plane, region) = draft.flat_outline(s)
    let made = @extrude.extrude_region(plane, region, 0.0, far) catch {
      Invalid(m) | Failed(m) => raise NotCovered("a side made longer: \{m}")
    }
    guard place_of(made.origins, o => o is StartCap) is Some(base) else {
      raise other()
    }
    more += Draft::reading(made.brep).measure().0
    let (next, from) = combined(long, made.brep, Union)
    let after : Array[FaceFrom?] = []
    for o in from {
      after.push(
        match o {
          [(0, i), ..] => at(names, i)
          _ => None
        },
      )
    }
    long = next
    names = after
    pieces.push((made.brep, base, s))
  }
  let now = Draft::of(long)
  let (v, _) = now.measure()
  guard (v - whole - more).abs() <= 1.0e-9 * (whole + more) else {
    raise other()
  }
  let here : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    let middle = at(draft.edges, c.1).middle()
    here.push((c.0, now.line_through(middle), c.2))
  }
  let made = blend(long, here)
  let (filled, _) = Draft::reading(made.body).measure()
  let mut solid = made.body
  let mut faces : Array[FaceFrom?] = made.faces.map(f => {
    match f {
      Operand(i) => names.get(i).unwrap_or(None)
      Blend(edge~, pick~) =>
        match place_of(here, h => h.1 == edge) {
          Some(k) => Some(Blend(edge=cuts[k].1, pick~))
          None => None
        }
      _ => None
    }
  })
  for p in pieces {
    let (next, from) = combined(solid, p.0, Difference)
    let after : Array[FaceFrom?] = []
    for o in from {
      after.push(
        match o {
          [(0, i), ..] => at(faces, i)
          [(1, i), ..] if i == p.1 => Some(Operand(p.2))
          _ => None
        },
      )
    }
    solid = next
    faces = after
  }
  let done = Draft::of(solid)
  let (v, _) = done.measure()
  guard (v - filled + more).abs() <= 1.0e-9 * whole else { raise other() }
  done.check_joined()
  let out : Array[FaceFrom] = []
  for f in faces {
    guard f is Some(f) else { raise other() }
    out.push(f)
  }
  solid.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: solid, faces: out, warning: made.warning, }
}
