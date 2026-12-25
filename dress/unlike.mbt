// New in this port, not ported: rounds of three edges at one corner, one of which turns the other
// way, as the two outer edges and the inner one where a step meets the front of a block. The original
// (solidcore-blend) closes such a corner with a piece of a ring about the odd round's axis. That is
// the body the odd edge rounded first gives, and the other two after it, on round its end: the app
// was found to give the same for both.

///|
const UNLIKE : String = "unlike rounds at one corner"

///|
/// The picked edges that go first: those that turn the other way at a corner of three, and all that
/// meet one of them elsewhere.
fn Draft::odd_ones(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[Bool] raise DressError {
  let no = NotCovered(UNLIKE)
  let round_at : Array[Array[Int32]] = self.vertices.map(_ => [])
  let concave : Array[Bool] = []
  for k, c in cuts {
    guard c.2 is Round(_) && self.convex(c.1) is Some(convex) else { raise no }
    concave.push(!convex)
    let ends = at(self.edges, c.1).ends
    at(round_at, ends.0).push(k)
    at(round_at, ends.1).push(k)
  }
  // which picks hang together, but across such a corner
  let group = Array::makei(cuts.length(), k => k)
  let join = (a : Int32, b : Int32) => {
    let (from, to) = (group[a], group[b])
    for i, g in group {
      if g == from {
        group[i] = to
      }
    }
  }
  let odd : Array[(Int32, Int32)] = []
  for list in round_at {
    if list is [a, b, c] {
      let (x, y, z) = (at(concave, a), at(concave, b), at(concave, c))
      if x != y || y != z {
        let (one, p, q) = if y == z {
          (a, b, c)
        } else if x == z {
          (b, a, c)
        } else {
          (c, a, b)
        }
        odd.push((one, p))
        join(p, q)
        continue
      }
    }
    for k in 1..<list.length() {
      join(at(list, 0), at(list, k))
    }
  }
  guard !odd.is_empty() else { raise no }
  let first = Array::make(cuts.length(), false)
  for o in odd {
    for i, g in group {
      if g == group[o.0] {
        first[i] = true
      }
    }
  }
  for o in odd {
    guard !first[o.1] else { raise no }
  }
  first
}

///|
/// Rounds the odd edges, then the others with what now runs on from them.
fn blend_odd_first(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = NotCovered(UNLIKE)
  let draft = Draft::hollow(body)
  let goes = draft.odd_ones(cuts)
  let first : Array[(Int32, Int32, Cut)] = []
  let rest : Array[(Int32, Int32, Cut)] = []
  for k, c in cuts {
    guard c.2 is Round(r) &&
      at(cuts, 0).2 is Round(all) &&
      (r - all).abs() < 1.0e-9 &&
      at(draft.edges, c.1).curve is Line(..) else {
      raise no
    }
    if at(goes, k) {
      first.push(c)
    } else {
      rest.push(c)
    }
  }
  let once = blend(body, first)
  // what is left of each of the others
  let now = Draft::hollow(once.body)
  let picked : Array[(Int32, Int32)] = []
  for k, c in rest {
    let (a, b) = at(draft.edges, c.1).ends
    let (a, b) = (at(draft.vertices, a).point, at(draft.vertices, b).point)
    let d = unit_of(b - a)
    let on = (p : @values.Vec3) => {
      let r = p - a
      let s = r.dot(d)
      s > -1.0e-7 &&
      s < (b - a).len() + 1.0e-7 &&
      (r - d.scale(s)).len() < 1.0e-7
    }
    let mut found : Int32? = None
    for i, e in now.edges {
      if e.curve is Line(..) &&
        on(at(now.vertices, e.ends.0).point) &&
        on(at(now.vertices, e.ends.1).point) {
        guard found is None else { raise no }
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise no }
    picked.push((k, edge))
  }
  let chain = chain_of(now, picked)
  let last = chain.map(p => (p.0, p.1, rest[p.0].2))
  let made = blend(once.body, last)
  // the corner of the body as it was that lies nearest
  let corner = (p : @values.Vec3) => {
    let mut best = 0
    for i, v in draft.vertices {
      if (v.point - p).len() < (draft.vertices[best].point - p).len() {
        best = i
      }
    }
    best
  }
  let faces = made.faces.map(f => {
    match f {
      Operand(i) => at(once.faces, i)
      Blend(edge~, ..) => {
        guard place_of(chain, p => p.1 == edge) is Some(k) else { raise no }
        if k < picked.length() {
          let c = at(rest, k)
          Blend(edge=c.1, pick=c.0)
        } else {
          Corner(corner(at(now.edges, edge).middle()))
        }
      }
      Corner(v) => Corner(corner(at(now.vertices, v).point))
      _ => raise no
    }
  })
  { body: made.body, faces, warning, }
}
