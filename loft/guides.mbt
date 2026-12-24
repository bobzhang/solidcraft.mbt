// Ported from solidcore-sweep: sweep/loft_sections.rs (`circle_pinned`, `along_loop`,
// `started_by_share`, "Connectors and rails") and sweep/loft_sections/points.rs
// (`section_point_nearest`): how one or two guide rails turn the pairing of smooth sections. A
// rail cuts nothing: it turns a full circle's breaks, and the start of a section that is one
// smooth run, so that the rail's points pair.

///|
/// A point of a section's outline: its segment and how far along that segment's own parameter.
priv struct SectionPoint {
  piece : Int32
  fraction : Double
}

///|
/// A point a circle's breaks keep where it follows a loop: `x` the followed loop's vertex number
/// it lies at (a fraction of the way along the segment after it), `angle` its direction from the
/// circle's centre in the circle's plane.
priv struct Pin {
  x : Double
  angle : Double
}

///|
/// The segment of `l` nearest the plane point `p`, and where along it.
fn nearest_segment(
  l : Traced,
  p : @values.Vec2,
) -> (Int32, Double) raise LoftError {
  let mut best : (Int32, Double, Double)? = None
  for e, s in l.segs {
    let (t, d) = nearest_closely(s, p)
    match best {
      Some(b) if !(d < b.2) => ()
      _ => best = Some((e, t, d))
    }
  }
  guard best is Some((e, t, _)) else { unpaired() }
  (e, t)
}

///|
/// The point of the section `segs` on `plane` nearest `p`.
fn section_point(
  plane : @values.Plane,
  segs : Array[@values.Seg2],
  p : @values.Vec3,
) -> SectionPoint raise LoftError {
  let d = p - plane.origin
  let there = v2(d.dot(plane.x), d.dot(plane.y))
  let (piece, fraction) = nearest_segment({ segs, from: [], hard: [], }, there)
  { piece, fraction, }
}

///|
/// The point of `l` nearest the plane point `p`: how far along the loop it is from its start,
/// and the loop's length.
fn along_loop(l : Traced, p : @values.Vec2) -> (Double, Double) raise LoftError {
  let (e, t) = nearest_segment(l, p)
  let lengths = l.segs.map(seg_length)
  let mut along = 0.0
  for i in 0..<e {
    along = along + lengths[i]
  }
  along = along + length_to(l.segs[e], t)
  let total = sum_of(lengths)
  guard total > 0.0 && total.is_finite() && along.is_finite() else {
    unpaired()
  }
  (along, total)
}

///|
/// The closed loop `l` (one smooth run) started so that its point nearest `here` lies at the
/// same share of its length from the start as the point of `other` nearest `there` lies along
/// `other` from its start: a rail through both pairs them.
fn started_by_share(
  l : Traced,
  here : @values.Vec2,
  other : Traced,
  there : @values.Vec2,
) -> Traced raise LoftError {
  let (at_other, total_other) = along_loop(other, there)
  let (place, total) = along_loop(l, here)
  let start = rem_euclid(place - at_other / total_other * total, total)
  let mut before = 0.0
  let last = l.segs.length() - 1
  for e, s in l.segs {
    let len = seg_length(s)
    if start < before + len || e == last {
      return started_at(l, e, param_at(s, start - before, len))
    }
    before = before + len
  }
  unpaired()
}

///|
fn[T] rails_cross() -> T raise LoftError {
  raise Invalid(
    "two guide rails meet the loft's sections in different orders round them",
  )
}

///|
/// The full circle `circle` re-split at the vertices of the loop `followed` it follows (in that
/// loop's order: counter-clockwise in its plane, clockwise when `back`), keeping the `pins`.
/// Each vertex lands where `circle_breaks` puts it, turned and spread so that each pin's
/// followed place lands at its angle: between two pins in order, each break at the same share of
/// the angle between them.
fn circle_pinned(
  circle : Traced,
  back : Bool,
  followed : Traced,
  angles : Array[Double],
  fractions : Array[Double],
  pins : Array[Pin],
) -> Traced raise LoftError {
  let n = followed.segs.length()
  guard circle.segs.get(0) is Some(Arc(center~, radius~, ..)) &&
    n > 0 &&
    !pins.is_empty() else {
    unpaired()
  }
  let sign = if back { -1.0 } else { 1.0 }
  let nf = n.to_double()
  // The unturned break of each followed vertex, measured along the travel: increasing over one
  // turn.
  let along = angles.map(a => sign * a)
  let today = match (if along.length() == n { one_turn(along) } else { None }) {
    Some(run) => run
    None => {
      let start = match along.get(0) {
        Some(a) if a.is_finite() => a
        _ => 0.0
      }
      let f = if usable_fractions(n, fractions) {
        fractions
      } else {
        Array::makei(n, i => i.to_double() / nf)
      }
      f.map(f => start + TAU * f)
    }
  }
  // The unturned angle of a place `x` round the followed loop (any number of turns on): between
  // the breaks of the segment it is on, by the segment's parameter.
  let today_at = (x : Double) => {
    let turns = (x / nf).floor()
    let r = x - turns * nf
    let mut k = fmax(r.floor(), 0.0).to_int()
    if k > n - 1 {
      k = n - 1
    }
    let t = r - k.to_double()
    let a = today[k]
    let b = if k + 1 < n { today[k + 1] } else { today[0] + TAU }
    a + t * (b - a) + TAU * turns
  }
  let lengths = followed.segs.map(seg_length)
  let total = sum_of(lengths)
  let along = (x : Double) => {
    let mut e = fmax(x.floor(), 0.0).to_int()
    if e > n - 1 {
      e = n - 1
    }
    let mut before = 0.0
    for i in 0..<e {
      before = before + lengths[i]
    }
    before + length_to(followed.segs[e], clamp(x - e.to_double(), 0.0, 1.0))
  }
  // The pins in order round the followed loop, their angles along the travel unwrapped to
  // increase within one turn: otherwise two of them cross.
  let kept : Array[Pin] = []
  for p in stable_sort(pins, (a, b) => total_cmp(a.x, b.x)) {
    let q : Pin = { ..p, angle: sign * p.angle, }
    guard kept.last() is Some(last) else {
      kept.push(q)
      continue
    }
    let step = rem_euclid(q.angle - last.angle, TAU)
    let gap = (along(q.x) - along(last.x)).abs()
    let same_here = fmin(gap, total - gap) < MIN_EDGE
    let same_there = radius.abs() * fmin(step, TAU - step) < MIN_EDGE
    if same_here && same_there {
      continue
    }
    if same_here || same_there {
      rails_cross()
    }
    let angle = last.angle + step
    if angle >= kept[0].angle + TAU - MIN_SWEEP {
      rails_cross()
    }
    kept.push({ ..q, angle, })
  }
  // Each vertex at its share of the unturned angle between the pins either side of it.
  let turned : Array[Double] = []
  for i in 0..<n {
    let xi = i.to_double()
    let mut from = -1
    for j, p in kept {
      if p.x <= xi + 1.0e-12 {
        from = j
      }
    }
    let wrapped = from < 0
    let x = if wrapped { xi + nf } else { xi }
    if wrapped {
      from = kept.length() - 1
    }
    let p = kept[from]
    let (qx, qa) = match kept.get(from + 1) {
      Some(q) => (q.x, q.angle)
      None => (kept[0].x + nf, kept[0].angle + TAU)
    }
    let span = today_at(qx) - today_at(p.x)
    if !(span > 0.0 && span.is_finite()) {
      rails_cross()
    }
    let phi = p.angle + (today_at(x) - today_at(p.x)) * (qa - p.angle) / span
    turned.push(if wrapped { phi - TAU } else { phi })
  }
  let lo = turned[0]
  for i in 1..<n {
    if !(turned[i] - turned[i - 1] > MIN_SWEEP) {
      rails_cross()
    }
  }
  if !(turned[n - 1] - lo < TAU - MIN_SWEEP) {
    rails_cross()
  }
  let segs : Array[@values.Seg2] = Array::makei(n, i => {
    let a = turned[i]
    let b = if i + 1 < n { turned[i + 1] } else { lo + TAU }
    Arc(center~, radius~, start=sign * a, sweep=sign * (b - a))
  })
  let from = arc_overlaps(segs, circle.segs).map(js => {
    united(js.map(j => circle.from.get(j).unwrap_or([])))
  })
  { segs, from, hard: [], }
}
