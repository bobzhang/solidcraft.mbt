// Port of crates/feature-plastic/src/emboss/strip.rs, and `crossings` and `bernstein_roots` of
// emboss.rs: profiles cut at the seams of a wall and the planes tangent to it, in lengths round
// the wall and heights. Each seam is the line x = c, and the strip between seams is a zone (zone
// i lies between seam lines i - 1 and i, seams in increasing x).

///|
/// Where a loop crosses a seam line: the line, and the height there.
priv struct Crossing {
  line : Int32
  z : Double
}

///|
/// One piece of a profile segment, inside one zone, and the crossing it ends on, if it does.
priv struct StripCut {
  seg : @values.Seg2
  zone : Int32
  ends : Crossing?
}

///|
/// The parameters where a segment crosses the line at `x`.
fn seam_crossings(seg : @values.Seg2, x : Double) -> Array[Double] {
  let out : Array[Double] = []
  let budget = Ref(4096)
  match seg {
    Line(a~, b~) =>
      if (b.x - a.x).abs() > 0.0 {
        out.push((x - a.x) / (b.x - a.x))
      }
    Arc(center~, radius~, start~, sweep~) => {
      let k = (x - center.x) / radius
      if k.abs() <= 1.0 && sweep != 0.0 {
        let phi = @det.acos(k)
        let (lo, hi) = if sweep > 0.0 {
          (start, start + sweep)
        } else {
          (start + sweep, start)
        }
        for base in [phi, -phi] {
          let mut m = ((lo - base) / @values.TAU).floor()
          while base + m * @values.TAU <= hi && out.length() < 8 {
            out.push((base + m * @values.TAU - start) / sweep)
            m += 1.0
          }
        }
      }
    }
    Cubic(p0~, p1~, p2~, p3~) =>
      halved_roots(
        [p0.x - x, p1.x - x, p2.x - x, p3.x - x],
        0.0,
        1.0,
        budget,
        out,
      )
    Bezier(p) => halved_roots(p.map(q => q.x - x), 0.0, 1.0, budget, out)
    Conic(a~, apex~, b~, w~) =>
      halved_roots([a.x - x, w * (apex.x - x), b.x - x], 0.0, 1.0, budget, out)
  }
  out.filter(t => @values.is_finite(t) && t > 1.0e-12 && t < 1.0 - 1.0e-12)
}

///|
/// The roots in (`lo`, `hi`) of the polynomial with Bernstein coefficients `c` there, by halving
/// wherever the coefficients change sign, to 1e-13 (or out of `budget` halvings).
fn halved_roots(
  c : Array[Double],
  lo : Double,
  hi : Double,
  budget : Ref[Int32],
  out : Array[Double],
) -> Unit {
  if c.is_empty() || c.all(x => x > 0.0) || c.all(x => x < 0.0) {
    return
  }
  if hi - lo < 1.0e-13 || budget.val == 0 {
    let t = 0.5 * (lo + hi)
    if !(out.last() is Some(l) && !(t - l > 1.0e-10)) {
      out.push(t)
    }
    return
  }
  budget.val -= 1
  let left : Array[Double] = []
  let right : Array[Double] = []
  let mut row = c
  while row.length() > 0 {
    left.push(row[0])
    right.push(row[row.length() - 1])
    let above = row
    row = Array::makei(above.length() - 1, i => 0.5 * (above[i] + above[i + 1]))
  }
  right.rev_in_place()
  let mid = 0.5 * (lo + hi)
  halved_roots(left, lo, mid, budget, out)
  halved_roots(right, mid, hi, budget, out)
}

///|
/// Loop `lp` cut at the seam lines (`cut_loop`). A profile that touches a seam without crossing
/// it cleanly (a corner within `touch` of the line, a segment along it, a crossing tangent to
/// it) is refused.
fn cut_loop(
  lp : @values.Loop2,
  seams : Array[Double],
  touch : Double,
) -> Array[StripCut] raise Failure {
  let refuse = () => {
    wrap_refused(
      "a profile touches the seam between the cylinder and a tangent plane: move it clear or across",
    )
  }
  let zone = (x : Double) => seams.filter(c => c < x).length()
  let out : Array[StripCut] = []
  for seg in lp.segs {
    let (from, to) = (@geom.seg_start(seg), @geom.seg_end(seg))
    if seams.any(c => (from.x - c).abs() <= touch || (to.x - c).abs() <= touch) {
      raise refuse()
    }
    let ts : Array[(Double, Int32)] = []
    for line, c in seams {
      for t in seam_crossings(seg, c) {
        let h = 1.0e-5
        let (t0, t1) = (fmax(t - h, 0.0), fmin(t + h, 1.0))
        let d = @geom.seg_point_at(seg, t1) - @geom.seg_point_at(seg, t0)
        if d.x.abs() <= 1.0e-6 * d.len() {
          raise refuse()
        }
        ts.push((t, line))
      }
    }
    ts.sort_by((a, b) => a.0.compare(b.0))
    for i in 1..<ts.length() {
      if ts[i].0 - ts[i - 1].0 < 1.0e-9 {
        raise refuse()
      }
    }
    let mut t0 = 0.0
    for i in 0..<=ts.length() {
      let (t, line) = match ts.get(i) {
        Some((t, line)) => (t, Some(line))
        None => (1.0, None)
      }
      let piece = if t0 == 0.0 && t == 1.0 {
        seg
      } else {
        @profile.Seg2Geom::part(seg, t0, t)
      }
      out.push({
        seg: piece,
        zone: zone(@geom.seg_point_at(piece, 0.5).x),
        ends: line.map(line => { line, z: @geom.seg_point_at(seg, t).y, }),
      })
      t0 = t
    }
  }
  out
}

///|
/// A run of a loop inside one zone, from the crossing it enters by to the one it leaves by.
priv struct StripRun {
  segs : Array[@values.Seg2]
  from : Crossing
  to : Crossing
}

///|
/// The pieces of a cut loop in a zone: its runs there, or the whole loop when it crosses no seam
/// and lies in the zone (`runs_in`).
fn runs_in(
  cut : Array[StripCut],
  zone : Int32,
) -> (Array[StripRun], Array[@values.Seg2]?) {
  let n = cut.length()
  let mut last = -1
  for i, c in cut {
    if c.ends is Some(_) {
      last = i
    }
  }
  if last < 0 {
    let whole = n > 0 && cut.all(c => c.zone == zone)
    return ([], if whole { Some(cut.map(c => c.seg)) } else { None })
  }
  let runs : Array[StripRun] = []
  let mut from = cut[last].ends
  let mut segs : Array[@values.Seg2] = []
  for k in 1..<=n {
    let c = cut[(last + k) % n]
    segs.push(c.seg)
    if c.ends is Some(to) {
      if from is Some(from) && c.zone == zone {
        runs.push({ segs, from, to, })
      }
      segs = []
      from = Some(to)
    }
  }
  (runs, None)
}

///|
/// The loops a zone's runs close into along the seam lines (`trace`): on each line the ends met
/// there, in height order, pair off as the intervals of the line inside the region.
fn trace_runs(
  runs : Array[StripRun],
  seams : Array[Double],
) -> Array[Array[@values.Seg2]] raise Failure {
  let bad = () => wrap_refused("profile pieces at a seam do not pair")
  // The crossing, the run, and whether the run arrives there.
  let ends : Array[(Crossing, Int32, Bool)] = []
  for i, r in runs {
    ends.push((r.to, i, true))
    ends.push((r.from, i, false))
  }
  ends.sort_by((a, b) => {
    let c = a.0.line.compare(b.0.line)
    if c != 0 {
      c
    } else {
      a.0.z.compare(b.0.z)
    }
  })
  let next : Array[(Int32, @values.Seg2)?] = Array::make(runs.length(), None)
  for k = 0; k < ends.length(); k = k + 2 {
    guard ends.get(k) is Some(a) &&
      ends.get(k + 1) is Some(b) &&
      a.0.line == b.0.line &&
      a.2 != b.2 else {
      raise bad()
    }
    let (arrive, leave) = if a.2 { (a, b) } else { (b, a) }
    let c = seams[a.0.line]
    next[arrive.1] = Some(
      (
        leave.1,
        Line(a=@values.vec2(c, arrive.0.z), b=@values.vec2(c, leave.0.z)),
      ),
    )
  }
  let seen = Array::make(runs.length(), false)
  let loops = []
  for start in 0..<runs.length() {
    if seen[start] {
      continue
    }
    let lp : Array[@values.Seg2] = []
    let mut i = start
    while !seen[i] {
      seen[i] = true
      lp.append(runs[i].segs)
      guard next[i] is Some((j, chord)) else { raise bad() }
      lp.push(chord)
      i = j
    }
    if i != start {
      raise bad()
    }
    loops.push(lp)
  }
  loops
}

///|
/// A region's parts in each zone between the seam lines.
fn cut_at_seams(
  region : @values.Region2,
  seams : Array[Double],
  touch : Double,
) -> Array[Array[@values.Region2]] raise Failure {
  let turned = (l : @values.Loop2, ccw : Bool) => {
    if (l.signed_area() > 0.0) == ccw {
      l
    } else {
      ({ segs: l.segs.map(@geom.seg_reversed).rev(), } : @values.Loop2)
    }
  }
  let cuts = [cut_loop(turned(region.outer, true), seams, touch)]
  for hole in region.holes {
    cuts.push(cut_loop(turned(hole, false), seams, touch))
  }
  let zones = []
  for zone in 0..<=seams.length() {
    let runs : Array[StripRun] = []
    let loops : Array[@values.Loop2] = []
    for cut in cuts {
      let (more, whole) = runs_in(cut, zone)
      runs.append(more)
      if whole is Some(segs) {
        loops.push({ segs, })
      }
    }
    for segs in trace_runs(runs, seams) {
      loops.push({ segs, })
    }
    let outers = loops.filter(l => l.signed_area() > 0.0)
    let parts : Array[@values.Region2] = outers.map(outer => {
      ({ outer, holes: [], } : @values.Region2)
    })
    for hole in loops {
      if hole.signed_area() > 0.0 {
        continue
      }
      let at = @geom.seg_start(hole.segs[0])
      guard outers.search_by(o => o.contains(at)) is Some(i) else {
        raise wrap_refused("profile pieces at a seam do not pair")
      }
      parts[i].holes.push(hole)
    }
    zones.push(parts)
  }
  zones
}
