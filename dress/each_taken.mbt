// New in this port, not ported: rounds of ridges that meet at a corner beside a curved face, the
// corner's third edge staying sharp. The original's blend executives (solidcore-blend) trim the
// two bands with each other; where they have one radius the ball that runs into the corner on the
// one is the ball that leaves it on the other, and what is left of the body is what each round
// leaves by itself. So each is made alone, and the bodies are cut with each other.

///|
/// The body with each of the ridges `cuts` rounded, two at most at a corner.
fn blend_each_taken(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("rounds that aren't taken off one by one")
  guard cuts.length() >= 2 && cuts.length() <= 16 else { raise no() }
  let draft = Draft::hollow(body)
  guard at(cuts, 0).2 is Round(radius) else { raise no() }
  let meets : Map[Int32, Int32] = Map([])
  for c in cuts {
    guard c.2 is Round(r) && r == radius && draft.convex(c.1) == Some(true) else {
      raise no()
    }
    let (a, b) = at(draft.edges, c.1).ends
    for v in [a, b] {
      meets[v] = meets.get(v).unwrap_or(0) + 1
    }
  }
  let corners = draft.corners()
  for v, n in meets {
    guard n == 1 || (n == 2 && at(corners, v).length() == 3) else { raise no() }
  }
  let mut done : Dressed? = None
  for c in cuts {
    let one = blend(body, [c])
    guard done is Some(before) else {
      done = Some({ ..one, warning, })
      continue
    }
    let (made, from) = combined(before.body, one.body, Intersection)
    let faces = from.map(o => {
      let mut found : FaceFrom? = None
      for k in o {
        let own = if k.0 == 0 {
          at(before.faces, k.1)
        } else {
          at(one.faces, k.1)
        }
        // a face of the body that both have, or a round
        guard found is None || found == Some(own) else { raise no() }
        found = Some(own)
      }
      guard found is Some(own) else { raise Broken("a face of no origin") }
      own
    })
    done = Some({ body: made, faces, warning, })
  }
  guard done is Some(done) else { raise no() }
  // no round may be lost
  for c in cuts {
    guard done.faces.iter().any(f => f is Blend(edge~, ..) && edge == c.1) else {
      raise no()
    }
  }
  done
}
