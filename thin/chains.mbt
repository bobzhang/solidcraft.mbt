// The curves of a wall walked into chains. Ported from `chains` of `crates/sketch/src/thin.rs`.
// The vertices are looked up one by one (the original's grid finds the same ones).

///|
/// A run of segments end to end, oriented as the wall's sides are measured.
priv struct Chain {
  segs : Array[@values.Seg2]
  /// The vertex at each segment's start and end.
  vertices : Array[(Int32, Int32)]
  /// Whether the last segment ends where the first starts.
  closed : Bool
  /// Whether no other segment meets the chain: it is closed, or both its ends are free.
  alone : Bool
}

///|
/// The segments walked into chains: maximal runs through vertices where exactly two segments
/// meet, each oriented as the wall is measured.
fn chains(segs : Array[(Int32, @values.Seg2)]) -> Array[Chain] {
  let vertices : Array[@values.Vec2] = []
  let vertex = (p : @values.Vec2) => {
    match vertices.search_by(v => v.dist(p) <= MERGE_TOL) {
      Some(i) => i
      None => {
        vertices.push(p)
        vertices.length() - 1
      }
    }
  }
  let ends = segs.map(s => {
    let a = vertex(s.1.start())
    let b = vertex(s.1.end())
    (a, b)
  })
  // Each vertex's segment ends: (segment, whether it's the segment's start).
  let at : Array[Array[(Int32, Bool)]] = Array::makei(vertices.length(), _ => [])
  for e, pair in ends {
    at[pair.0].push((e, true))
    at[pair.1].push((e, false))
  }
  let used = Array::make(segs.length(), false)
  // Walk from a segment entered at its start (or its end), through vertices of degree 2.
  let walk = (first : Int32, first_from_start : Bool) => {
    let run = []
    let mut e = first
    let mut from_start = first_from_start
    for _ in 0..<segs.length() {
      if used[e] {
        break
      }
      used[e] = true
      run.push((e, !from_start))
      let far = if from_start { ends[e].1 } else { ends[e].0 }
      if at[far].length() != 2 {
        break
      }
      match at[far].search_by(x => !(x.0 == e && x.1 != from_start)) {
        Some(k) => {
          e = at[far][k].0
          from_start = at[far][k].1
        }
        None => break
      }
    }
    run
  }
  let runs = []
  for here in at {
    if here.length() == 2 {
      continue
    }
    for x in here {
      if !used[x.0] {
        runs.push((walk(x.0, x.1), false))
      }
    }
  }
  for e in 0..<segs.length() {
    if !used[e] {
      runs.push((walk(e, true), true))
    }
  }
  let out = []
  for entry in runs {
    let (run, closed) = entry
    let oriented = (run : Array[(Int32, Bool)]) => {
      run.map(r => if r.1 { segs[r.0].1.reversed() } else { segs[r.0].1 })
    }
    let path = oriented(run)
    guard path is [first, ..] else { continue }
    let length = path.fold(init=0.0, (sum, s) => sum + s.length())
    // Summed about the chain's first point, not the sketch origin.
    let o = first.start()
    let still = @profile.ArcMap::turn(0.0, false)
    let area = path.fold(init=0.0, (sum, s) => {
      sum + s.mapped(p => p - o, still).area_term()
    })
    let backwards = if area.abs() > 1.0e-9 * length * length {
      area < 0.0
    } else {
      // Straight: the way the first listed curve of the chain was drawn.
      let mut lowest = run[0]
      for r in run {
        if segs[r.0].0 < segs[lowest.0].0 {
          lowest = r
        }
      }
      lowest.1
    }
    let run = if backwards {
      let turned = run.map(r => (r.0, !r.1))
      turned.rev_in_place()
      turned
    } else {
      run
    }
    let vertices = run.map(r => {
      let (a, b) = ends[r.0]
      if r.1 {
        (b, a)
      } else {
        (a, b)
      }
    })
    let alone = closed ||
      (
        vertices is [first, ..] &&
        vertices is [.., last] &&
        at[first.0].length() == 1 &&
        at[last.1].length() == 1
      )
    out.push({ segs: oriented(run), vertices, closed, alone, })
  }
  out
}
