// New in this port: where the original's `Turn::Auto` (solidcore-ops's blend.rs) sweeps a
// round about a side edge instead of mitring it. Swept turns are not built here, so a fillet
// that asks for them is covered only where there are none. The original sweeps where the side
// edge and the rounds differ in convexity, the rounds are of one radius and the side edge is
// straight and square to them; all but the first is left out here, so this says yes to more.

///|
/// Whether two of the picked edges turn at a sharp side edge that the rolling ball can pass: one
/// that is convex where they are concave, or the other way round.
pub fn turns_to_sweep(
  body : @brep.Brep,
  picks : EdgePicks,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Bool raise DressError {
  let draft = Draft::hollow(body)
  let (edges, _) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let edges = if tangent_chain {
    chain_of(draft, edges, past_creases=true)
  } else {
    edges
  }
  let picked = edges.map(e => e.1)
  let at_vertex : Map[Int32, Array[Int32]] = Map([])
  for i, e in draft.edges {
    let ends = if e.ends.0 == e.ends.1 {
      [e.ends.0]
    } else {
      [e.ends.0, e.ends.1]
    }
    for v in ends {
      match at_vertex.get(v) {
        Some(list) => list.push(i)
        None => at_vertex[v] = [i]
      }
    }
  }
  for _, here in at_vertex {
    let rounds = here.filter(e => picked.contains(e))
    guard rounds.length() >= 2 else { continue }
    for side in here {
      guard !picked.contains(side) && draft.convex(side) is Some(out) else {
        continue
      }
      if rounds.any(e => draft.convex(e) is Some(ridge) && ridge != out) {
        return true
      }
    }
  }
  false
}
