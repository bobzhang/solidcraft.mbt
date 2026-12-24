// `solidcore-tess/src/mesher/motorcycle.rs`: the free-boundary motorcycle graph of a trimmed
// face (Lyon, Campen, Bommes & Kobbelt, "Parametrization Quantization with Free Boundaries for
// Trimmed Quad Meshing", ACM TOG 38(4), 2019, §4; after Eppstein, Goodrich, Kim & Tamstorf,
// "Motorcycle Graphs: Canonical Quad Mesh Partitioning", SGP 2008).
//
// Peaks (Def. 4.1) are boundary nodes where u or v is a local extremum; a node in a flat run
// counts only where the value differs on one side. A peak is concave where the face lies beyond
// the extremum. Only concave peaks spawn motorcycles (Def. 4.2): a u-peak one along u, a v-peak
// one along v, into the face. All move at once at the same speed (in the surface's metric) along
// their iso-line; each stops where it reaches the boundary, a trace another motorcycle laid
// earlier, or another motorcycle head-on (both stop where they meet). The traces cut the face
// into patches that are rectangles with corners cut by free boundary.

///|
/// A trace: the iso-line `axis` = `at` (0: u = at, running along v; 1: v = at, running
/// along u) from `from` to `to` in the other parameter (`from < to`).
#warnings("-unused_field")
priv struct Trace {
  axis : Int32
  at : Double
  from : Double
  to : Double
  /// The boundary node (peak) it starts from.
  start : Int32
  /// Its start and end points in (u, v).
  a : @values.Vec2
  b : @values.Vec2
  /// Where it stopped.
  end : TraceEnd
}

///|
/// Where a motorcycle stopped.
priv enum TraceEnd {
  /// On the boundary segment between these two boundary nodes.
  Boundary(Int32, Int32)
  /// On the trace with this index (a T-node).
  Trace(Int32)
  /// Head-on with the trace with this index (both end at one point).
  HeadOn(Int32)
}

///|
/// Most motorcycles one face spawns (the pairwise events grow with their square).
const MAX_MOTORCYCLES : Int32 = 512

///|
priv struct Moto {
  /// Origin (metric).
  o : @values.Vec2
  /// Direction of travel: the parameter (0: u, 1: v) and its sign.
  d : Int32
  sign : Double
  /// Boundary node it starts on (its own segments are not a crash).
  node : Int32
  /// Distance to the boundary along its way, and the segment it reaches there.
  mut reach : Double
  mut hit : (Int32, Int32)
}

///|
/// A stop that may happen: when, whose, where, the one whose trace stops it and when it
/// passed there, or the one it meets head-on.
priv struct Crash {
  t : Double
  who : Int32
  cause : (Int32, Double)?
  partner : Int32?
}

///|
/// The segments of closed loops, by their two nodes.
fn loop_sides(loops : Array[(Int32, Int32)]) -> Array[(Int32, Int32)] {
  let out = []
  for r in loops {
    let n = r.1 - r.0
    for k in 0..<n {
      out.push((r.0 + k, r.0 + (k + 1) % n))
    }
  }
  out
}

///|
/// The traces of the face bounded by `loops` (ranges of `boundary`, even-odd), in
/// (u, v), measured in the metric `scale`. Two motorcycles coming at each other on lines
/// less than `snap` apart (in the metric) meet head-on: a polygon's extreme node is only near
/// the curve's true extreme, so the two extremes facing each other across a gap (one hole
/// above another) are rarely on exactly one line. Empty when there is no concave peak.
fn traces(
  boundary : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  scale : @values.Vec2,
  snap : Double,
) -> Array[Trace] {
  if !(scale.is_finite() && scale.x > 0.0 && scale.y > 0.0) {
    return []
  }
  let p = boundary.map(q => @values.Vec2::{
    x: q.x * scale.x,
    y: q.y * scale.y,
  })
  let bbox = ParamBox::of(p)
  let extent = (bbox.u.1 - bbox.u.0).fmax(bbox.v.1 - bbox.v.0)
  if !(extent.is_finite() && extent > 0.0) {
    return []
  }
  // Values this close are one (a node on an iso-line edge carries projection rounding).
  let eps = extent * 1.0e-9
  let segs = loop_sides(loops)
  let inside = (q : @values.Vec2) => {
    let mut odd = false
    for s in segs {
      let a = p[s.0]
      let b = p[s.1]
      if (a.y > q.y) != (b.y > q.y) &&
        q.x < a.x + (q.y - a.y) / (b.y - a.y) * (b.x - a.x) {
        odd = !odd
      }
    }
    odd
  }
  // Peaks and their motorcycles.
  let motos : Array[Moto] = []
  for r in loops {
    let n = r.1 - r.0
    if n < 3 {
      continue
    }
    for k in 0..<n {
      let a = p[r.0 + (k + n - 1) % n]
      let b = p[r.0 + k]
      let c = p[r.0 + (k + 1) % n]
      for d in 0..<2 {
        let before = comp(a, d) - comp(b, d)
        let after = comp(c, d) - comp(b, d)
        let flat = (x : Double) => x.abs() <= eps
        // A (non-strict) minimum higher on one side, or maximum lower on one side.
        let level = flat(before) && flat(after)
        let min = (before > eps || flat(before)) &&
          (after > eps || flat(after)) &&
          !level
        let max = (before < -eps || flat(before)) &&
          (after < -eps || flat(after)) &&
          !level
        let sign = match (min, max) {
          (true, false) => -1.0
          (false, true) => 1.0
          _ => continue
        }
        // Concave: the face lies beyond the extremum.
        if !inside(with_comp(b, d, comp(b, d) + sign * extent * 1.0e-6)) {
          continue
        }
        if motos.length() >= MAX_MOTORCYCLES {
          return []
        }
        motos.push({ o: b, d, sign, node: r.0 + k, reach: inf, hit: (0, 0), })
      }
    }
  }
  if motos.is_empty() {
    return []
  }
  // Where each would reach the boundary.
  for m in motos {
    let e = 1 - m.d
    for s in segs {
      if s.0 == m.node || s.1 == m.node {
        continue
      }
      let a = p[s.0]
      let b = p[s.1]
      // The segment crosses the line other = o[e] at parameter s along d.
      let ae = comp(a, e)
      let be = comp(b, e)
      let oe = comp(m.o, e)
      let ad = comp(a, m.d)
      let bd = comp(b, m.d)
      let od = comp(m.o, m.d)
      if oe < ae.fmin(be) || oe > ae.fmax(be) {
        continue
      }
      // A segment along the line itself is reached at its nearer end ahead.
      let ahead = (x : Double) => (x - od) * m.sign
      let t = if (be - ae).abs() <= eps {
        let mut t = inf
        for x in [ahead(ad), ahead(bd)] {
          if x > eps {
            t = t.fmin(x)
          }
        }
        t
      } else {
        ahead(ad + (oe - ae) / (be - ae) * (bd - ad))
      }
      if t > eps && t < m.reach {
        m.reach = t
        m.hit = s
      }
    }
  }
  // Events in time order.
  let events : Array[Crash] = []
  for i, m in motos {
    if m.reach.is_finite() {
      events.push({ t: m.reach, who: i, cause: None, partner: None, })
    }
    for j in (i + 1)..<motos.length() {
      let n = motos[j]
      if m.d != n.d {
        // Crossing: m's line is other = m.o[1 - m.d]; n travels along n.d = 1 - m.d.
        let on_m = (comp(n.o, m.d) - comp(m.o, m.d)) * m.sign
        let on_n = (comp(m.o, n.d) - comp(n.o, n.d)) * n.sign
        if on_m > eps && on_m < m.reach && on_n > eps && on_n < n.reach {
          // The later one stops on the earlier one's trace (a tie stops both).
          if on_m >= on_n {
            events.push({
              t: on_m,
              who: i,
              cause: Some((j, on_n)),
              partner: None,
            })
          }
          if on_n >= on_m {
            events.push({
              t: on_n,
              who: j,
              cause: Some((i, on_m)),
              partner: None,
            })
          }
        }
      } else if m.sign != n.sign &&
        (comp(m.o, 1 - m.d) - comp(n.o, 1 - n.d)).abs() <= eps.fmax(snap) {
        // Head-on on one line: they meet halfway if each would get there.
        let gap = (comp(n.o, m.d) - comp(m.o, m.d)) * m.sign
        let half = 0.5 * gap
        if gap > eps && half < m.reach && half < n.reach {
          events.push({ t: half, who: i, cause: None, partner: Some(j), })
        }
      }
    }
  }
  stable_sort(events, (a, b) => total_cmp(a.t, b.t))
  let stop : Array[(Double, TraceEnd)?] = Array::make(motos.length(), None)
  for ev in events {
    if stop[ev.who] is Some(_) {
      continue
    }
    // The trace is there only if its motorcycle got that far.
    if ev.cause is Some((c, passed)) && stop[c] is Some((s, _)) && s < passed {
      continue
    }
    let how : TraceEnd = match (ev.cause, ev.partner) {
      (Some((c, _)), _) => Trace(c)
      (None, Some(j)) => HeadOn(j)
      (None, None) => {
        let (a, b) = motos[ev.who].hit
        Boundary(a, b)
      }
    }
    if ev.partner is Some(j) {
      if stop[j] is Some(_) {
        continue
      }
      stop[j] = Some((ev.t, HeadOn(ev.who)))
    }
    stop[ev.who] = Some((ev.t, how))
  }
  // Output indices of the motorcycles that stopped (all do: each reaches the boundary).
  let place = Array::make(motos.length(), -1)
  let mut count = 0
  for i, s in stop {
    if s is Some(_) {
      place[i] = count
      count += 1
    }
  }
  let uv = (q : @values.Vec2) => @values.Vec2::{
    x: q.x / scale.x,
    y: q.y / scale.y,
  }
  let out = []
  for i, m in motos {
    guard stop[i] is Some((len, how)) else { continue }
    let a = comp(m.o, m.d)
    let b = comp(m.o, m.d) + m.sign * len
    // The trace runs along d, so it lies on the iso-line of the other parameter.
    let axis = 1 - m.d
    let end : TraceEnd = match how {
      Boundary(_, _) => how
      Trace(c) => Trace(place[c])
      HeadOn(j) => HeadOn(place[j])
    }
    out.push({
      axis,
      at: comp(m.o, axis) / comp(scale, axis),
      from: a.fmin(b) / comp(scale, m.d),
      to: a.fmax(b) / comp(scale, m.d),
      start: m.node,
      a: uv(m.o),
      b: uv(with_comp(m.o, m.d, b)),
      end,
    })
  }
  out
}
