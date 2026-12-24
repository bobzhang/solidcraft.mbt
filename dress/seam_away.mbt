// New in this port, not ported: blends round a post's foot or rim whose wall has its seam so near
// the end of the edge that a blend takes all there is of the edge between the two. The original
// (solidcore-blend/src/blend/seam_pieces.rs) reads the pieces a seam cuts an edge into as one;
// here the wall gets its seam elsewhere first.

///|
/// The edges `cuts` blended by `blend` on the body with the seam of their round wall elsewhere.
fn blend_seam_away(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a wall whose seam stays where it is")
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let mut wall : Int32? = None
  for c in cuts {
    guard at(draft.edges, c.1).curve is Circle(..) else { continue }
    let (a, b) = draft.edge_faces(c.1)
    for f in [a, b] {
      if at(draft.faces, f).surface is Cylinder(..) {
        wall = Some(wall.unwrap_or(f))
      }
    }
  }
  guard wall is Some(wall) else { raise no() }
  let run = cuts.filter(c => at(draft.edges, c.1).curve is Circle(..))
  guard draft.unseamed(wall, run.map(c => c.1)) is Some((moved, gone)) else {
    raise no()
  }
  // the same body still
  let base = moved.checked(v => (v - before).abs() <= 1.0e-9 * before.abs())
  let now = Draft::hollow(base.body)
  let here : Array[(Int32, Int32, Cut)] = []
  let picked : Array[Int32] = []
  for c in cuts {
    let middle = at(moved.edges, gone.get(c.1).unwrap_or(c.1)).middle()
    let mut found : Int32? = None
    for i, e in now.edges {
      if (e.middle() - middle).len() < 1.0e-9 {
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise no() }
    if !here.iter().any(h => h.1 == edge) {
      here.push((c.0, edge, c.2))
      picked.push(c.1)
    }
  }
  guard here.length() < cuts.length() else { raise no() }
  let made = blend(base.body, here)
  let faces = made.faces.map(f => {
    match f {
      Operand(i) => at(base.faces, i)
      Blend(edge~, pick~) => {
        guard place_of(here, h => h.1 == edge) is Some(k) else {
          raise Broken("a blend without its edge")
        }
        Blend(edge=at(picked, k), pick~)
      }
      other => other
    }
  })
  { ..made, faces, warning, }
}

///|
/// The widest stretch of a circle once round in `turn` that none of `runs` covers.
fn widest_gap(
  runs : Array[(Double, Double)],
  turn : Double,
) -> (Double, Double)? {
  let sorted = runs.map(r => {
    let by = -(r.0 / turn).floor() * turn
    (r.0 + by, r.1 + by)
  })
  sorted.sort_by((a, b) => a.0.compare(b.0))
  guard sorted.get(0) is Some(first) else { return None }
  let mut best : (Double, Double)? = None
  let mut end = first.1
  for r in [..sorted[1:], (first.0 + turn, first.1 + turn)] {
    if r.0 > end &&
      (best is None || (best is Some((a, b)) && r.0 - end > b - a)) {
      best = Some((end, r.0))
    }
    end = fmax(end, r.1)
  }
  best
}
