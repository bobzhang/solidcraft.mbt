// Where a living hinge's rows run through the plate. Ported from
// `crates/feature-cell-grid/src/living_hinge/near.rs` (how near a row comes to an edge) and
// `spans.rs` beside it (a row's stretches of material).
//
// Points are in the hinge's frame: `x` along the slots, `y` across the rows.

///|
/// An edge of the area this near the plate's edge lies on it.
const HINGE_ON_EDGE : Double = 1.0e-4

///|
/// Edges that turn no more than this where they meet are one chain of the plate's edge.
const HINGE_SMOOTH : Double = 1.0e-6

///|
/// The shallowest crossing (60 degrees) a slot runs out through.
const HINGE_MIN_CROSSING : Double = 1.0471975511965976

///|
priv enum HingeEdge {
  Line(@values.Vec2, @values.Vec2)
  /// A chord of another curve, within `GRID_CHORD` of it.
  Chord(@values.Vec2, @values.Vec2)
  Arc(
    center~ : @values.Vec2,
    radius~ : Double,
    start~ : Double,
    sweep~ : Double,
  )
}

///|
/// An open interval along a row.
type Reach = (Double, Double)

///|
/// What of the row lies within `q` of the point.
fn disc_reach(p : @values.Vec2, v : Double, q : Double) -> Reach? {
  let dy = (p.y - v).abs()
  if dy.is_nan() || dy >= q {
    return None
  }
  let h = ((q - dy) * (q + dy)).sqrt()
  Some((p.x - h, p.x + h))
}

///|
/// What of the row lies within `q` of the segment.
fn line_reach(
  a : @values.Vec2,
  b : @values.Vec2,
  v : Double,
  q : Double,
) -> Reach? {
  let d = b - a
  let len = @det.hypot(d.x, d.y)
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for end in [disc_reach(a, v, q), disc_reach(b, v, q)] {
    if end is Some((l, h)) {
      lo = fmin(lo, l)
      hi = fmax(hi, h)
    }
  }
  if len > 0.0 {
    // The band beside it, seen from `a`, so that large coordinates keep their clearance.
    let n = @values.vec2(-d.y / len * q, d.x / len * q)
    let corners = [n, d + n, d - n, -n]
    let row = v - a.y
    for k, p in corners {
      let r = corners[(k + 1) % 4]
      let (y0, y1) = (p.y - row, r.y - row)
      if y0 == y1 {
        if y0 == 0.0 {
          lo = fmin(lo, a.x + fmin(p.x, r.x))
          hi = fmax(hi, a.x + fmax(p.x, r.x))
        }
      } else if (y0 <= 0.0) != (y1 <= 0.0) || y0 == 0.0 || y1 == 0.0 {
        let u = p.x + (r.x - p.x) * (y0 / (y0 - y1))
        lo = fmin(lo, a.x + u)
        hi = fmax(hi, a.x + u)
      }
    }
  }
  if lo < hi {
    Some((lo, hi))
  } else {
    None
  }
}

///|
/// What of the row lies within `q` of the arc.
fn arc_reach(
  center : @values.Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
  v : Double,
  q : Double,
) -> Array[Reach] {
  let dy = v - center.y
  let out : Array[Reach] = []
  let outer = radius + q
  if dy.abs() < outer {
    let far = ((outer - dy.abs()) * (outer + dy.abs())).sqrt()
    let inner = radius - q
    let bands : Array[Reach] = if inner > 0.0 && dy.abs() < inner {
      let near = ((inner - dy.abs()) * (inner + dy.abs())).sqrt()
      [(-far, -near), (near, far)]
    } else {
      [(-far, far)]
    }
    // The row leaves the arc's sector only where it crosses the ray to an end.
    let cuts = [0.0]
    for a in [start, start + sweep] {
      let (s, c) = @det.sin_cos(a)
      if s != 0.0 && dy / s > 0.0 {
        cuts.push(dy * c / s)
      }
    }
    for band in bands {
      let (l, h) = band
      let points = [l, h, ..cuts.filter(x => l < x && x < h)]
      points.sort()
      for k in 0..<(points.length() - 1) {
        let (x0, x1) = (points[k], points[k + 1])
        if x1 > x0 && arc_sweeps(start, sweep, @det.atan2(dy, (x0 + x1) / 2.0)) {
          out.push((center.x + x0, center.x + x1))
        }
      }
    }
  }
  for a in [start, start + sweep] {
    if disc_reach(arc_place(center, radius, a), v, q) is Some(end) {
      out.push(end)
    }
  }
  joined_reaches(out)
}

///|
/// Open intervals in order, those that overlap or touch as one.
fn joined_reaches(all : Array[Reach]) -> Array[Reach] {
  let ordered = all.filter(r => r.0 < r.1)
  stable_sort(ordered, (a, b) => a.0.compare(b.0))
  let out : Array[Reach] = []
  for r in ordered {
    match out.last() {
      Some(last) if r.0 <= last.1 =>
        out[out.length() - 1] = (last.0, fmax(last.1, r.1))
      _ => out.push(r)
    }
  }
  out
}

///|
/// What of the row lies within `q` of the edge.
fn HingeEdge::reach(self : HingeEdge, v : Double, q : Double) -> Array[Reach] {
  match self {
    Line(a, b) => line_reach(a, b, v, q).map_or([], r => [r])
    Chord(a, b) => line_reach(a, b, v, q + GRID_CHORD).map_or([], r => [r])
    Arc(center~, radius~, start~, sweep~) =>
      arc_reach(center, radius, start, sweep, v, q)
  }
}

///|
fn edges_reach(
  edges : Array[HingeEdge],
  v : Double,
  q : Double,
) -> Array[Reach] {
  let out = []
  for e in edges {
    out.append(e.reach(v, q))
  }
  joined_reaches(out)
}

///|
/// The parts of a centre line outside the open intervals `zone`.
fn outside_zone(a0 : Double, a1 : Double, zone : Array[Reach]) -> Array[Reach] {
  let out = []
  let mut from = a0
  for r in zone {
    let (lo, hi) = r
    if hi - GRID_GRAZE <= from || hi <= lo + 2.0 * GRID_GRAZE {
      continue
    }
    if lo + GRID_GRAZE >= a1 {
      break
    }
    if lo + GRID_GRAZE > from {
      out.push((from, fmin(lo, a1)))
    }
    from = fmax(from, hi)
  }
  if from <= a1 {
    out.push((from, a1))
  }
  out
}

///|
/// Whether a row crosses the plate's edge cleanly at `x`: steeply, once, and near no other edge.
fn clean_crossing(
  x : Double,
  air_below : Bool,
  rho : Double,
  chain : Array[Reach],
  crossings : Array[Double],
  others : Array[Reach],
) -> Bool {
  guard chain.iter().find_first(r => r.0 < x && x < r.1) is Some((lo, hi)) else {
    return false
  }
  let into = if air_below { hi - x } else { x - lo }
  into <= rho / @det.sin(HINGE_MIN_CROSSING) + GRID_GRAZE &&
  !crossings.any(c => (c - x).abs() > HINGE_ON_EDGE && lo < c && c < hi) &&
  !others.any(r => r.0 < hi && lo < r.1)
}

///|
/// A stretch of material along a row. An open end is the plate's edge, with air past it, on the
/// chain of edges that is named where it is known.
priv struct RowSpan {
  lo : Double
  hi : Double
  lo_open : Bool
  hi_open : Bool
  lo_chain : Int32?
  hi_chain : Int32?
}

///|
/// Where the edge crosses the row. A point on the row counts as below it.
fn HingeEdge::crossings(self : HingeEdge, v : Double) -> Array[Double] {
  match self {
    Line(a, b) | Chord(a, b) =>
      if (a.y > v) != (b.y > v) {
        let t = (v - a.y) / (b.y - a.y)
        [a.x + t * (b.x - a.x)]
      } else {
        []
      }
    Arc(center~, radius~, start~, sweep~) => {
      let sweep = sweep.clamp(min=-@values.TAU, max=@values.TAU)
      let end = start + sweep
      let (lo, hi) = (fmin(start, end), fmax(start, end))
      let quarter = HALF_TURN / 2.0
      let cuts = [lo]
      // A full turn has at most three of the circle's top and bottom inside it.
      let first = ((lo - quarter) / HALF_TURN).ceil()
      for k in 0..<4 {
        let a = quarter + (first + k.to_double()) * HALF_TURN
        if a >= hi {
          break
        }
        if a > lo {
          cuts.push(a)
        }
      }
      cuts.push(hi)
      let dy = v - center.y
      let dx = fmax(radius * radius - dy * dy, 0.0).sqrt()
      let out = []
      for k in 0..<(cuts.length() - 1) {
        let (a, b) = (cuts[k], cuts[k + 1])
        if (arc_place(center, radius, a).y > v) !=
          (arc_place(center, radius, b).y > v) {
          let right = @det.cos((a + b) / 2.0) >= 0.0
          out.push(if right { center.x + dx } else { center.x - dx })
        }
      }
      out
    }
  }
}

///|
/// Its way at its first or its last end.
fn HingeEdge::way(self : HingeEdge, last : Bool) -> @values.Vec2 {
  match self {
    Line(a, b) | Chord(a, b) => {
      let d = b - a
      d.over(@det.hypot(d.x, d.y))
    }
    Arc(start~, sweep~, ..) => {
      let (s, c) = @det.sin_cos(if last { start + sweep } else { start })
      if sweep < 0.0 {
        @values.vec2(s, -c)
      } else {
        @values.vec2(-s, c)
      }
    }
  }
}

///|
fn runs_smoothly(from : HingeEdge, to : HingeEdge) -> Bool {
  let (a, b) = (from.way(true), to.way(false))
  @det.atan2(a.cross(b), a.dot(b)).abs() <= HINGE_SMOOTH
}

///|
/// The chain each edge of the loops belongs to: a run of edges that meet smoothly.
fn edge_chains(loops : Array[Array[HingeEdge]]) -> Array[Array[Int32]] {
  let mut next = 0
  loops.map(ring => {
    let first = next
    let ids = []
    for k, e in ring {
      if k > 0 && !runs_smoothly(ring[k - 1], e) {
        next += 1
      }
      ids.push(next)
    }
    if ring is [head, .., last] {
      let id = next
      if id != first && runs_smoothly(last, head) {
        for k, own in ids {
          if own == id {
            ids[k] = first
          }
        }
      }
    }
    if !ring.is_empty() {
      next += 1
    }
    ids
  })
}

///|
fn row_crossings(loops : Array[Array[HingeEdge]], v : Double) -> Array[Double] {
  let out = []
  for ring in loops {
    for e in ring {
      out.append(e.crossings(v))
    }
  }
  out.sort()
  out
}

///|
/// The plate's crossings with a row, each with its chain, in order.
fn chain_crossings(
  loops : Array[Array[HingeEdge]],
  chains : Array[Array[Int32]],
  v : Double,
) -> Array[(Double, Int32)] {
  let out = []
  for i, ring in loops {
    for k, e in ring {
      for x in e.crossings(v) {
        out.push((x, chains[i][k]))
      }
    }
  }
  stable_sort(out, (a, b) => a.0.compare(b.0))
  out
}

///|
/// The row's stretches where the area and the plate overlap.
fn row_spans(
  field : Array[Array[HingeEdge]],
  plate : Array[Array[HingeEdge]],
  v : Double,
) -> Array[RowSpan] {
  let over_field = row_crossings(field, v)
  let on_plate = chain_crossings(plate, edge_chains(plate), v)
  let over_plate = on_plate.map(c => c.0)
  let cuts = [..over_field, ..over_plate]
  cuts.sort()
  cuts.dedup()
  let inside = (crossings : Array[Double], x : Double) => {
    crossings.filter(c => c < x).length() % 2 == 1
  }
  let stretches : Array[Reach] = []
  for k in 0..<(cuts.length() - 1) {
    let (lo, hi) = (cuts[k], cuts[k + 1])
    let mid = (lo + hi) / 2.0
    if !(inside(over_field, mid) && inside(over_plate, mid)) {
      continue
    }
    match stretches.last() {
      // A rounding between an edge of the area and one of the plate parts nothing.
      Some(last) if lo - last.1 <= HINGE_ON_EDGE =>
        stretches[stretches.length() - 1] = (last.0, hi)
      _ => stretches.push((lo, hi))
    }
  }
  // An end at the plate's edge is moved onto it.
  let at_edge = (x : Double) => {
    let mut best : (Double, Int32)? = None
    for c in on_plate {
      let d = (c.0 - x).abs()
      if d <= HINGE_ON_EDGE &&
        (match best {
          Some(b) => d < (b.0 - x).abs()
          None => true
        }) {
        best = Some(c)
      }
    }
    best
  }
  stretches.map(s => {
    let (lo, hi) = (at_edge(s.0), at_edge(s.1))
    {
      lo: lo.map_or(s.0, c => c.0),
      hi: hi.map_or(s.1, c => c.0),
      lo_open: lo is Some(_),
      hi_open: hi is Some(_),
      lo_chain: lo.map(c => c.1),
      hi_chain: hi.map(c => c.1),
    }
  })
}

///|
/// The spans with only the ends open whose crossing is clean.
fn clean_ends(
  spans : Array[RowSpan],
  plate : Array[Array[HingeEdge]],
  closed : Array[HingeEdge],
  v : Double,
  rho : Double,
  closed_reach : Double,
) -> Array[RowSpan] {
  let chains = edge_chains(plate)
  let crossings = row_crossings(plate, v)
  let near_closed = edges_reach(closed, v, closed_reach)
  let clean = (x : Double, chain : Int32, air_below : Bool) => {
    let own = []
    let others = []
    for i, ring in plate {
      for k, e in ring {
        (if chains[i][k] == chain { own } else { others }).push(e)
      }
    }
    let others = [..edges_reach(others, v, rho), ..near_closed]
    clean_crossing(
      x,
      air_below,
      rho,
      edges_reach(own, v, rho),
      crossings,
      others,
    )
  }
  spans.map(s => {
    let lo_kept = !(s.lo_open && s.lo_chain is Some(c) && !clean(s.lo, c, true))
    let hi_kept = !(s.hi_open && s.hi_chain is Some(c) && !clean(s.hi, c, false))
    {
      ..s,
      lo_open: s.lo_open && lo_kept,
      lo_chain: if lo_kept {
        s.lo_chain
      } else {
        None
      },
      hi_open: s.hi_open && hi_kept,
      hi_chain: if hi_kept {
        s.hi_chain
      } else {
        None
      },
    }
  })
}

///|
/// What of the row no slot may enter: too near a closed edge of the area or the plate's edge.
fn row_zone(
  plate : Array[Array[HingeEdge]],
  closed : Array[HingeEdge],
  v : Double,
  rho : Double,
  closed_reach : Double,
) -> Array[Reach] {
  let out = edges_reach(closed, v, closed_reach)
  for ring in plate {
    out.append(edges_reach(ring, v, rho))
  }
  joined_reaches(out)
}
