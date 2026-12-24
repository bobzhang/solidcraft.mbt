// Ported from solidcore-ops's blend.rs (`full_round_in_turns`): rounds of one radius, some of
// which have no length, as those of a plate's upright edges with all its edges rounded by half
// its thickness, whose two corner balls are one. Built in two turns: those short edges first,
// then the rest with the arcs that the first turn left on the faces it rounds to.

///|
/// `cuts` in two turns, those `short` first; `draft` is the body's.
fn blend_in_two(
  body : @brep.Brep,
  draft : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  short : Array[Bool],
  warning : String,
) -> Dressed raise DressError {
  guard cuts is [(_, _, Round(radius)), ..] &&
    cuts.iter().all(c => c.2 is Round(r) && r == radius) else {
    raise too_large()
  }
  let first : Array[(Int32, Int32, Cut)] = []
  let rest : Array[(Int32, Int32, Cut)] = []
  for k, c in cuts {
    (if at(short, k) { first } else { rest }).push(c)
  }
  // where two of them meet a face comes to a point between balls: refused
  let met : Array[Int32] = []
  for c in first {
    let (a, b) = at(draft.edges, c.1).ends
    guard !met.contains(a) && !met.contains(b) else { raise too_large() }
    met.push(a)
    met.push(b)
  }
  guard !rest.is_empty() else { raise too_large() }
  let one = blend_edges(body, first, "")
  let now = Draft::hollow(one.body)
  let next : Array[(Int32, Int32, Cut)] = []
  // what each edge of the second turn makes
  let names : Map[Int32, FaceFrom] = Map([])
  for i, e in now.edges {
    let (a, b) = now.edge_faces(i)
    let from = (at(one.faces, a), at(one.faces, b))
    match from {
      (Operand(x), Operand(y)) => {
        let middle = e.middle()
        for c in rest {
          let faces = draft.edge_faces(c.1)
          if (faces == (x, y) || faces == (y, x)) &&
            at(draft.edges, c.1).distance_to(middle) <= 1.0e-7 {
            next.push((c.0, i, c.2))
            names[i] = Blend(edge=c.1, pick=c.0)
          }
        }
      }
      (Blend(edge~, pick~), Operand(_)) | (Operand(_), Blend(edge~, pick~)) => {
        // an end of a short round
        guard e.curve is Circle(..) && now.convex(i) == Some(true) else {
          continue
        }
        let ends = at(draft.edges, edge).ends
        let near = (v : Int32) => {
          (at(draft.vertices, v).point - e.middle()).len()
        }
        let v = if near(ends.0) < near(ends.1) { ends.0 } else { ends.1 }
        next.push((pick, i, Round(radius)))
        names[i] = Corner(v)
      }
      _ => ()
    }
  }
  guard next.length() == rest.length() + 2 * first.length() else {
    raise too_large()
  }
  let made = blend_edges(one.body, next, warning, rolling=true)
  let faces = made.faces.map(f => {
    match f {
      Operand(i) => one.faces[i]
      Blend(edge~, ..) => names.get(edge).unwrap_or(f)
      _ => f
    }
  })
  { ..made, faces, }
}
