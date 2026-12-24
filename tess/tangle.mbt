// `solidcore-tess/src/mesher/tangle.rs`: where a face's sampled boundary crosses itself:
// chords of its loops, in the face's parameters, that cross another chord of the face although
// the curves they stand for do not.

///|
/// Two chords cross only where each one's ends lie strictly either side of the
/// other, by more than this fraction of the product of their lengths.
const STRADDLE : Double = 1.0e-10

///|
/// One chord of a loop, or a copy of it whole periods along.
priv struct UvChord {
  /// The chord's place in the face: its loop and its first node.
  at : (Int32, Int32)
  a : @values.Vec2
  b : @values.Vec2
  /// The chord's end nodes in space.
  ends : (@values.Vec3, @values.Vec3)
}

///|
/// A directed crossing, retaining the other chord's identity. `end` identifies a
/// touching endpoint of the other chord (0 or 1); proper crossings have none (−1).
priv struct Event {
  at : (Int32, Int32)
  other : (Int32, Int32)
  end : Int32
  fraction : Double
}

///|
/// The chords (loop, first node) of `loops` that cross another chord of the face,
/// each once and in order. On a closed surface the boundary crosses itself where
/// any copies of two chords, whole periods apart, cross; chords ending on a pole
/// (within `reach`) are left out.
fn crossing_chords(
  s : EvalSurface,
  reach : Double,
  loops : Array[UvLoop],
) -> Array[(Int32, Int32)] {
  let out = crossing_events(s, reach, loops).map(e => e.at)
  out.sort()
  out.dedup()
  out
}

///|
/// Crossing events, with the fraction along each chord where it meets the other.
fn crossing_events(
  s : EvalSurface,
  reach : Double,
  loops : Array[UvLoop],
) -> Array[Event] {
  let dom = s.domain()
  let chords : Array[UvChord] = []
  for li, l in loops {
    let n = l.uv.length()
    if n < 3 {
      continue
    }
    for k in 0..<n {
      let next = (k + 1) % n
      let mut a = l.uv[k]
      let mut b = l.uv[next]
      if !(a.is_finite() && b.is_finite()) ||
        s.any_pole(a, reach) ||
        s.any_pole(b, reach) {
        continue
      }
      // The closing chord of a loop that winds round the surface ends at the copy
      // of its first node nearest its last; every chord then starts in one period.
      for d in 0..<2 {
        guard dom.period_of(d) is Some(per) else { continue }
        let ad = comp(a, d)
        let bd = unwrap_near(comp(b, d), ad, Some(per))
        let back = (ad.fmin(bd) / per).floor() * per
        a = with_comp(a, d, ad - back)
        b = with_comp(b, d, bd - back)
      }
      chords.push({ at: (li, k), a, b, ends: (l.pts[k], l.pts[next]), })
    }
  }
  // Two chords' copies can only cross where one of them is moved a period along
  // at most: each chord also as its copies a period along.
  for d in 0..<2 {
    guard dom.period_of(d) is Some(per) else { continue }
    for i in 0..<chords.length() {
      let c = chords[i]
      chords.push({
        ..c,
        a: with_comp(c.a, d, comp(c.a, d) + per),
        b: with_comp(c.b, d, comp(c.b, d) + per),
      })
    }
  }
  // Two chords that end on one node, the same point in space, meet there and
  // nowhere else, as adjacent chords do.
  let meet = (x : UvChord, y : UvChord) => {
    x.ends.0 == y.ends.0 ||
    x.ends.0 == y.ends.1 ||
    x.ends.1 == y.ends.0 ||
    x.ends.1 == y.ends.1
  }
  let adjacent = (p : (Int32, Int32), q : (Int32, Int32)) => {
    let n = loops[p.0].uv.length()
    p.0 == q.0 && (p.1 == q.1 || (p.1 + 1) % n == q.1 || (q.1 + 1) % n == p.1)
  }
  // Sweep along u: only chords whose u ranges overlap can cross.
  let lo = chords.map(c => c.a.x.fmin(c.b.x))
  let order = Array::makei(chords.length(), i => i)
  order.sort_by((i, j) => {
    let c = total_cmp(lo[i], lo[j])
    if c == 0 {
      i.compare(j)
    } else {
      c
    }
  })
  let out : Array[Event] = []
  for i in 0..<order.length() {
    let x = chords[order[i]]
    let hi = x.a.x.fmax(x.b.x)
    let x_lo = x.a.y.fmin(x.b.y)
    let x_hi = x.a.y.fmax(x.b.y)
    for j in (i + 1)..<order.length() {
      if lo[order[j]] > hi {
        break
      }
      let y = chords[order[j]]
      if y.a.y.fmin(y.b.y) > x_hi ||
        x_lo > y.a.y.fmax(y.b.y) ||
        adjacent(x.at, y.at) ||
        meet(x, y) {
        continue
      }
      if segments_cross(x.a, x.b, y.a, y.b) {
        let r = x.b - x.a
        let s = y.b - y.a
        let q = y.a - x.a
        let den = r.cross(s)
        let fx = q.cross(s) / den
        let fy = q.cross(r) / den
        // A fraction is kept only where it names a point strictly inside its
        // chord.
        if fx > 0.0 && fx < 1.0 {
          out.push({ at: x.at, other: y.at, end: -1, fraction: fx, })
        }
        if fy > 0.0 && fy < 1.0 {
          out.push({ at: y.at, other: x.at, end: -1, fraction: fy, })
        }
      }
      // A node of one chord lying on the other (inside it, not at its ends) is no
      // crossing, but no triangulation can keep both as constraints either: split
      // that chord at the node's projection. (Not where the two chords run along
      // one line: a seam's two uses.)
      for pair in [(x, y), (y, x)] {
        let (a, b) = pair
        if runs_along(a.a, a.b, b.a, b.b) {
          continue
        }
        for end in 0..<2 {
          let q = if end == 0 { b.a } else { b.b }
          if lies_on(a.a, a.b, q) {
            let d = a.b - a.a
            out.push({
              at: a.at,
              other: b.at,
              end,
              fraction: (q - a.a).dot(d) / d.dot(d),
            })
          }
        }
      }
    }
  }
  stable_sort(out, (a, b) => {
    let c = (a.at, a.other, a.end).compare((b.at, b.other, b.end))
    if c == 0 {
      total_cmp(a.fraction, b.fraction)
    } else {
      c
    }
  })
  let once : Array[Event] = []
  for e in out {
    if once.last() is Some(l) &&
      l.at == e.at &&
      l.other == e.other &&
      l.end == e.end {
      continue
    }
    once.push(e)
  }
  once
}

///|
/// Whether `q` lies on the segment `ab` within `STRADDLE` (of the segment's
/// squared length, off its line) strictly between its ends.
fn lies_on(a : @values.Vec2, b : @values.Vec2, q : @values.Vec2) -> Bool {
  let d = b - a
  let len2 = d.dot(d)
  if !(len2 > 0.0) {
    return false
  }
  let off = d.cross(q - a).abs()
  let along = d.dot(q - a) / len2
  off <= 1.0e3 * STRADDLE * len2 && along > 0.0 && along < 1.0
}

///|
/// Whether `c` and `d` both lie on the line of `ab`.
fn runs_along(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Bool {
  let r = b - a
  let len2 = r.dot(r)
  let off = (q : @values.Vec2) => r.cross(q - a).abs()
  len2 > 0.0 &&
  off(c) <= 1.0e3 * STRADDLE * len2 &&
  off(d) <= 1.0e3 * STRADDLE * len2
}

///|
/// Whether the segments `ab` and `cd` cross: each one's ends strictly either side
/// of the other.
fn segments_cross(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Bool {
  let eps = STRADDLE * (b - a).len() * (d - c).len()
  let side = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    let o = (q - p).cross(r - p)
    if o > eps {
      1
    } else if o < -eps {
      -1
    } else {
      0
    }
  }
  side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0
}
