// Ported from solidcore-blend/src/blend/chamfer_side.rs (`sides_kept_along_chains_tied`) and
// crates/kernel-solidcore/src/blend.rs (`first_directions`, `flipped_first_faces`) of SolidCraft:
// the face a chamfer of two sizes has its first along. The directions the latter hands on, so
// that each turn of a blend made in turns finds the same face again, have no counterpart here.

///|
/// How far apart an edge's two leans must be for the edge to set its chain's side.
const LEAN_APART : Double = 1.0e-9

///|
/// How far the normals of an edge's two faces lean up, the face it runs back on first.
fn Draft::leans(
  self : Draft,
  edge : Int32,
) -> ((Int32, Double), (Int32, Double)) raise DressError {
  let (along, against) = self.edge_faces(edge)
  (
    (against, self.normal_of(against, edge).z),
    (along, self.normal_of(along, edge).z),
  )
}

///|
/// The first face of each edge, and whether no edge that leans set it.
fn sides_kept(
  draft : Draft,
  edges : Array[Int32],
  leans : Array[((Int32, Double), (Int32, Double))],
) -> Array[(Int32, Bool)] raise DressError {
  let apart = (i : Int32) => {
    let (a, b) = at(leans, i)
    (b.1 - a.1).abs() > LEAN_APART
  }
  let first = leans.mapi((i, l) => {
    if apart(i) && l.1.1 > l.0.1 {
      l.1.0
    } else {
      l.0.0
    }
  })
  let set = edges.map(_ => false)
  let tied = edges.map(_ => true)
  // the face `j` takes beside `i`, where they share one
  let beside = (i : Int32, j : Int32) => {
    let (a, b) = at(leans, i)
    let (c, d) = at(leans, j)
    let own = at(first, i)
    let other = if own == a.0 { b.0 } else { a.0 }
    if c.0 == own || d.0 == own {
      Some(own)
    } else if c.0 == other {
      Some(d.0)
    } else if d.0 == other {
      Some(c.0)
    } else {
      None
    }
  }
  let runs_on = (e : Int32, f : Int32) => {
    let ends = at(draft.edges, e).ends
    let other = at(draft.edges, f).ends
    let mut on = false
    for v in [ends.0, ends.1] {
      on = on ||
        ((other.0 == v || other.1 == v) && draft.turn_at(e, f, v) < CHAIN_ANGLE)
    }
    on
  }
  // along each tangent chain, first those an edge that leans sets
  for leaning in [true, false] {
    for root in 0..<edges.length() {
      if apart(root) != leaning || at(set, root) {
        continue
      }
      set[root] = true
      tied[root] = !leaning
      let queue = [root]
      let mut next = 0
      while queue.get(next) is Some(i) {
        next += 1
        for j in 0..<edges.length() {
          if !at(set, j) &&
            beside(i, j) is Some(side) &&
            runs_on(at(edges, i), at(edges, j)) {
            first[j] = side
            set[j] = true
            tied[j] = !leaning
            queue.push(j)
          }
        }
      }
    }
  }
  // those left keep one side across the faces they share
  let done = edges.map(_ => false)
  let free = (i : Int32) => !apart(i) && at(tied, i) && !at(done, i)
  for root in 0..<edges.length() {
    if !free(root) {
      continue
    }
    done[root] = true
    let queue = [root]
    let mut next = 0
    while queue.get(next) is Some(i) {
      next += 1
      for j in 0..<edges.length() {
        if free(j) && beside(i, j) is Some(side) {
          first[j] = side
          done[j] = true
          queue.push(j)
        }
      }
    }
  }
  first.mapi((i, f) => (f, at(tied, i)))
}

///|
/// The face each edge's chamfer has its first size along: the one that faces up most, down most
/// with `flip`, on one side along a tangent chain; where both do alike, the one the edge runs
/// back on, its other with `flip`.
fn first_faces(
  draft : Draft,
  edges : Array[Int32],
  flip : Bool,
) -> Array[Int32] raise DressError {
  // an edge picked twice is one
  let once : Array[Int32] = []
  for e in edges {
    if !once.contains(e) {
      once.push(e)
    }
  }
  let leans : Array[((Int32, Double), (Int32, Double))] = []
  for e in once {
    leans.push(draft.leans(e))
  }
  let kept = sides_kept(draft, once, leans)
  let chosen = if flip {
    let down = sides_kept(
      draft,
      once,
      leans.map(l => ((l.0.0, -l.0.1), (l.1.0, -l.1.1))),
    )
    kept.mapi((i, k) => {
      let (a, b) = at(leans, i)
      if !k.1 {
        at(down, i).0
      } else if k.0 == a.0 {
        b.0
      } else {
        a.0
      }
    })
  } else {
    kept.map(k => k.0)
  }
  let out : Array[Int32] = []
  for e in edges {
    guard place_of(once, f => f == e) is Some(i) else {
      raise Broken("a chamfer without its first face")
    }
    out.push(at(chosen, i))
  }
  out
}
