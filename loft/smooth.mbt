// Ported from solidcore-sweep: sweep/loft_sections/runs.rs, "Tangent joints between runs".
// The joints the skin would crease along made tangent across the sections, each run recomposed
// exactly at twice its degree. The Bernstein composition is raykholo's (SolidCraft #16850).

///|
/// A run's end as the skin sees it: the derivative in space and the weight's relative slope,
/// both per unit of the run's parameter, and the relative rounding uncertainty of the first.
priv struct RunEnd {
  d : @values.Vec3
  slope : Double
  rel_err : Double
}

///|
fn Chain::run_end(self : Chain, at_end : Bool) -> RunEnd? {
  let total = sum_of(self.widths)
  let k = if at_end { self.spans.length() - 1 } else { 0 }
  guard self.spans.get(k) is Some(span) && self.widths.get(k) is Some(width) else {
    return None
  }
  let p = span.length() - 1
  if p < 1 {
    return None
  }
  let (h, other) = if at_end {
    (span[p], span[p - 1])
  } else {
    (span[0], span[1])
  }
  if !(h.w > 0.0 && other.w > 0.0) {
    return None
  }
  let scale = p.to_double() * total / width
  let here = h_point(h)
  let neighbor = h_point(other)
  let diff = if at_end { here - neighbor } else { neighbor - here }
  let d = diff.scale(scale * (other.w / h.w))
  let dw = if at_end { h.w - other.w } else { other.w - h.w }
  let slope = scale * dw / h.w
  let leg = diff.len()
  let mut coord = here.x.abs()
  for
    x in [
      here.y.abs(),
      here.z.abs(),
      neighbor.x.abs(),
      neighbor.y.abs(),
      neighbor.z.abs(),
    ] {
    coord = fmax(coord, x)
  }
  let rel_err = if leg > 0.0 { 8.0 * EPSILON * coord / leg } else { 0.0 }
  if d.is_finite() && slope.is_finite() && rel_err.is_finite() {
    Some({ d, slope, rel_err, })
  } else {
    None
  }
}

///|
/// The Bernstein coefficients of the product of two polynomials in Bernstein form.
fn bernstein_product(a : Array[Double], b : Array[Double]) -> Array[Double] {
  let m = a.length() - 1
  let n = b.length() - 1
  if m < 0 || n < 0 {
    return []
  }
  Array::makei(m + n + 1, k => {
    let mut c = 0.0
    for i, ai in a {
      let j = k - i
      if j < 0 {
        break
      }
      if j <= n {
        c = c + @nurbs.binomial(m, i) * @nurbs.binomial(n, j) * ai * b[j]
      }
    }
    c / @nurbs.binomial(m + n, k)
  })
}

///|
/// The homogeneous control points (degree `2p`) of `D^p · C(N / D)` for the Bézier span `C`
/// and the quadratics `n` and `d` (Bernstein coefficients).
fn compose(
  span : Array[@geom.HPoint],
  n : Array[Double],
  d : Array[Double],
) -> Array[@geom.HPoint] {
  let p = span.length() - 1
  let m = [d[0] - n[0], d[1] - n[1], d[2] - n[2]]
  let n_pow = [[1.0]]
  let m_pow = [[1.0]]
  for i in 0..<p {
    n_pow.push(bernstein_product(n_pow[i], n))
    m_pow.push(bernstein_product(m_pow[i], m))
  }
  let terms = Array::makei(p + 1, i => {
    let c = @nurbs.binomial(p, i)
    bernstein_product(n_pow[i], m_pow[p - i]).map(x => c * x)
  })
  Array::makei(2 * p + 1, l => {
    let mut acc = hp(0.0, 0.0, 0.0, 0.0)
    for i, h in span {
      let w = terms[i][l]
      acc = hp(
        acc.x + w * h.x,
        acc.y + w * h.y,
        acc.z + w * h.z,
        acc.w + w * h.w,
      )
    }
    acc
  })
}

///|
/// The Bernstein coefficients, piece by piece, of the C1 piecewise quadratic on the breaks `x`
/// that starts at `v0` with slope `s0`, ends with slope `s1` and rises by `total`.
fn c1_quadratic(
  x : Array[Double],
  v0 : Double,
  s0 : Double,
  s1 : Double,
  total : Double,
) -> Array[Array[Double]]? {
  let w = Array::makei(x.length() - 1, i => x[i + 1] - x[i])
  let slopes = match w {
    [w0, w1] => {
      let g = (total - s0 * w0 / 2.0 - s1 * w1 / 2.0) / ((w0 + w1) / 2.0)
      [s0, g, s1]
    }
    [w0, w1, w2] => {
      let g = (total - s0 * w0 / 2.0 - s1 * w2 / 2.0) /
        (w0 / 2.0 + w1 + w2 / 2.0)
      [s0, g, g, s1]
    }
    _ => return None
  }
  let out : Array[Array[Double]] = []
  let mut v = v0
  for i, wi in w {
    let a = slopes[i]
    let b = slopes[i + 1]
    let next = v + (a + b) * wi / 2.0
    out.push([v, v + a * wi / 2.0, next])
    v = next
  }
  out[out.length() - 1][2] = v0 + total
  if out.iter().all(c => c.iter().all(x => x.is_finite())) {
    Some(out)
  } else {
    None
  }
}

///|
/// What one end of a span asks of its recomposition: the slope its new parameter leaves (or
/// reaches) it with, and whether its weight is made stationary there.
priv struct EndAsk {
  slope : Double
  flat : Bool
}

///|
/// An end left as it was.
let as_is : EndAsk = { slope: 1.0, flat: false, }

///|
/// The Bézier span `span` recomposed so that its new parameter leaves its start as `start` asks
/// and reaches its end as `end` asks, cut at the inner breaks `knots`: the new spans and their
/// widths as fractions of the span, or `None` where the certificate fails.
fn recomposed(
  span : Array[@geom.HPoint],
  knots : Array[Double],
  start : EndAsk?,
  end : EndAsk?,
) -> (Array[Array[@geom.HPoint]], Array[Double])? {
  let p = span.length() - 1
  if p < 1 {
    return None
  }
  let pf = p.to_double()
  let om0 = pf * (span[1].w - span[0].w) / span[0].w
  let om1 = pf * (span[p].w - span[p - 1].w) / span[p].w
  let stationary = (ask : EndAsk, om : Double) => {
    if ask.flat {
      -ask.slope * om / pf
    } else {
      0.0
    }
  }
  let x = [0.0]
  x.append(knots)
  x.push(1.0)
  let (ns, ds) = if knots.is_empty() {
    match (start, end) {
      (Some(a), None) => {
        let d0 = stationary(a, om0)
        ([[0.0, a.slope / 2.0, 1.0]], [[1.0, 1.0 + d0 / 2.0, 1.0]])
      }
      (None, Some(b)) => {
        let d1 = stationary(b, om1)
        ([[0.0, 1.0 - (b.slope + d1) / 2.0, 1.0]], [[1.0, 1.0 - d1 / 2.0, 1.0]])
      }
      _ => return None
    }
  } else {
    let a = start.unwrap_or(as_is)
    let b = end.unwrap_or(as_is)
    let d0 = stationary(a, om0)
    let d1 = stationary(b, om1)
    guard c1_quadratic(x, 0.0, a.slope, b.slope + d1, 1.0) is Some(ns) else {
      return None
    }
    let ds = if d0 == 0.0 && d1 == 0.0 {
      ns.map(_ => [1.0, 1.0, 1.0])
    } else {
      guard c1_quadratic(x, 1.0, d0, d1, 0.0) is Some(ds) else { return None }
      ds
    }
    (ns, ds)
  }
  let pieces : Array[Array[@geom.HPoint]] = []
  for i, n in ns {
    let d = ds[i]
    let wronskian = [
      2.0 * (n[1] * d[0] - n[0] * d[1]),
      n[2] * d[0] - n[0] * d[2],
      2.0 * (n[2] * d[1] - n[1] * d[2]),
    ]
    if !(d.iter().all(c => c.is_finite() && c > 0.0) &&
      n.iter().all(c => c.is_finite()) &&
      wronskian.iter().all(c => c > 0.0)) {
      return None
    }
    pieces.push(compose(span, n, d))
  }
  Some((pieces, Array::makei(x.length() - 1, i => x[i + 1] - x[i])))
}

///|
/// The least distance between neighbouring control points of the spans, in space.
fn least_gap(spans : Array[Array[@geom.HPoint]]) -> Double {
  let mut least = @double.infinity
  for s in spans {
    for i in 1..<s.length() {
      least = fmin(least, (h_point(s[i]) - h_point(s[i - 1])).len())
    }
  }
  least
}

///|
/// The joints between the runs (`(left, right)`), loop by loop, a closed loop's seam last.
fn joints(
  loops : Array[(Int32, Int32)],
  closed : Bool,
) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  for l in loops {
    for k in (l.0 + 1)..<l.1 {
      out.push((k - 1, k))
    }
    if closed && l.1 > l.0 {
      out.push((l.1 - 1, l.0))
    }
  }
  out
}

///|
/// What a joint between two runs is across the sections.
priv enum Joint {
  /// No joint for the skin to keep.
  Free
  /// Tangent in every section that is, and already a joint the skin is tangent across.
  Kept
  /// Tangent in two or more sections with their proportions differing: the slopes each of those
  /// sections' runs take at it, (end of the left run, start of the right).
  Matched(Array[(Double, Double)?])
}

///|
fn intervals_agree(items : Array[(Double, Double)]) -> Bool {
  let mut lo = @double.neg_infinity
  let mut hi = @double.infinity
  for x in items {
    if !(x.0.is_finite() && x.1.is_finite()) {
      return false
    }
    lo = fmax(lo, x.0)
    hi = fmin(hi, x.1)
  }
  lo <= hi
}

///|
/// What the joint `(left, right)` is, over the sections where it is tangent.
fn joint_kind(all : Array[Array[Chain]], left : Int32, right : Int32) -> Joint {
  let ends : Array[(RunEnd, RunEnd)] = []
  let tangent : Array[Bool] = []
  for s in all {
    guard s.get(left) is Some(l) && s.get(right) is Some(r) else { return Free }
    guard l.spans.last() is Some(ls) &&
      ls.last() is Some(a) &&
      r.spans.get(0) is Some(rs) &&
      rs.get(0) is Some(b) else {
      return Free
    }
    let a = h_point(a)
    if (a - h_point(b)).len() > JOINT_GAP * (1.0 + a.len()) {
      return Free
    }
    guard l.run_end(true) is Some(le) && r.run_end(false) is Some(re) else {
      return Free
    }
    let meets = smooth(le.d, re.d)
    tangent.push(meets)
    if meets {
      ends.push((le, re))
    }
  }
  if ends.length() < 2 {
    return Free
  }
  let rho = ends.map(e => e.1.d.len() / e.0.d.len())
  if rho.iter().any(x => !(x.is_finite() && x > 0.0)) {
    return Free
  }
  let rhos : Array[(Double, Double)] = []
  let kappas : Array[(Double, Double)] = []
  let mut logs = 0.0
  for i, x in rho {
    let (l, r) = ends[i]
    let e = fmax(ONE_DERIVATIVE, l.rel_err + r.rel_err)
    rhos.push((x * fmax(1.0 - e, 0.0), x * (1.0 + e)))
    logs = logs + @det.ln(x)
    let v = r.slope - x * l.slope
    let e = fmax(ONE_DERIVATIVE, (l.rel_err + r.rel_err) * x * l.slope.abs())
    kappas.push((v - e, v + e))
  }
  let mean = @det.exp(logs / rho.length().to_double())
  if intervals_agree(rhos) && intervals_agree(kappas) {
    return Kept
  }
  let straight = (run : Int32) => {
    let mut yes = true
    for i, s in all {
      if tangent[i] {
        yes = yes && s[run].degree == 1
      }
    }
    yes
  }
  let target = if straight(right) {
    rho.fold(init=@double.neg_infinity, fmax)
  } else if straight(left) {
    rho.fold(init=@double.infinity, fmin)
  } else {
    mean
  }
  let slopes : Array[(Double, Double)?] = []
  let mut next = 0
  for t in tangent {
    if t {
      let q = target / rho[next]
      next = next + 1
      slopes.push(Some((fmin(1.0 / q, 1.0), fmin(q, 1.0))))
    } else {
      slopes.push(None)
    }
  }
  Matched(slopes)
}

///|
/// The joints inside a column of runs where the weight's rate jumps and that the skin would
/// crease along, per section: those where not every section has the same jump there.
fn weight_kinks(column : Array[Chain]) -> Array[Array[Int32]] {
  let kinks : Array[Array[(Int32, Double, Double)]] = column.map(c => {
    let total = sum_of(c.widths)
    let mut from = 0.0
    let out : Array[(Int32, Double, Double)] = []
    for j in 0..<(c.spans.length() - 1) {
      let left = c.spans[j]
      let right = c.spans[j + 1]
      let wl = c.widths[j]
      let wr = c.widths[j + 1]
      from = from + wl
      let rational = left.iter().any(h => h.w != 1.0) ||
        right.iter().any(h => h.w != 1.0)
      match (weight_slope(left, true), weight_slope(right, false)) {
        (Some(ol), Some(or)) => {
          let ol = ol * total / wl
          let or = or * total / wr
          if rational &&
            (or - ol).abs() >
            ONE_DERIVATIVE * fmax(fmax(ol.abs(), or.abs()), 1.0) {
            out.push((j + 1, from / total, or - ol))
          }
        }
        _ => ()
      }
    }
    out
  })
  kinks.map(own => {
    let out : Array[Int32] = []
    for e in own {
      let (j, u, jump) = e
      let shared = kinks
        .iter()
        .all(other => {
          other
          .iter()
          .any(x => {
            (x.1 - u).abs() <= ONE_DERIVATIVE &&
            (x.2 - jump).abs() <= ONE_DERIVATIVE * fmax(jump.abs(), 1.0)
          })
        })
      if !shared {
        out.push(j)
      }
    }
    out
  })
}

///|
/// The joints the skin would crease along made tangent across the sections, in one
/// recomposition of each run from its own degree to twice that. A joint that cannot be
/// certified is left as it is.
fn smooth_joints(
  all : Array[Array[Chain]],
  loops : Array[(Int32, Int32)],
  closed : Bool,
) -> Array[Array[Chain]] {
  let n = match all.get(0) {
    Some(s) => s.length()
    None => 0
  }
  if all.length() < 2 || all.iter().any(s => s.length() != n) {
    return all
  }
  let kinds : Array[((Int32, Int32), Joint)] = joints(loops, closed).map(j => {
    (j, joint_kind(all, j.0, j.1))
  })
  let kinks = Array::makei(n, k => weight_kinks(all.map(s => s[k])))
  for _ in 0..<=n {
    match rebuilt(all, kinds, kinks, closed) {
      Ok(made) => return made
      Err(run) => {
        for i, e in kinds {
          let (j, kind) = e
          if (j.0 == run || j.1 == run) && kind is Matched(_) {
            kinds[i] = (j, Kept)
          }
        }
        if run < n {
          kinks[run] = kinks[run].map(_ => [])
        }
      }
    }
  }
  all
}

///|
/// The sections' chains with every run that is asked anything recomposed, or the run whose
/// recomposition failed.
fn rebuilt(
  all : Array[Array[Chain]],
  kinds : Array[((Int32, Int32), Joint)],
  kinks : Array[Array[Array[Int32]]],
  closed : Bool,
) -> Result[Array[Array[Chain]], Int32] {
  let out = all.map(s => s.copy())
  let n = kinks.length()
  for run in 0..<n {
    let polynomial = all
      .iter()
      .all(s => s[run].spans.iter().all(x => x.iter().all(h => h.w == 1.0)))
    let asked = (at_end : Bool) => {
      for e in kinds {
        let (j, kind) = e
        if (if at_end { j.0 } else { j.1 }) == run && kind is Matched(s) {
          let v : Array[Double?] = s.map(x => {
            match x {
              Some(x) => Some(if at_end { x.0 } else { x.1 })
              None => None
            }
          })
          if polynomial && v.iter().all(x => x is None || x == Some(1.0)) {
            return None
          }
          return Some(v)
        }
      }
      None
    }
    let start = asked(false)
    let end = asked(true)
    let inner = kinks[run]
    if start is None && end is None && inner.iter().all(x => x.is_empty()) {
      continue
    }
    let free = (at_end : Bool) => {
      for e in kinds {
        let (j, kind) = e
        if (if at_end { j.0 } else { j.1 }) == run {
          return kind is Free
        }
      }
      !closed
    }
    let column = all.map(s => s[run])
    let mut first_least = @double.infinity
    let mut last_least = @double.infinity
    for c in column {
      let total = sum_of(c.widths)
      first_least = fmin(first_least, c.widths[0] / total)
      last_least = fmin(last_least, c.widths[c.widths.length() - 1] / total)
    }
    let ms = 0.5 * first_least
    let me = 1.0 - 0.5 * last_least
    for k, c in column {
      let p = c.degree
      if 2 * p > MATCHED_MAX_DEGREE {
        return Err(run)
      }
      let flats = inner.get(k).unwrap_or([])
      let total = sum_of(c.widths)
      let count = c.spans.length()
      let spans : Array[Array[@geom.HPoint]] = []
      let widths : Array[Double] = []
      let mut lo = 0.0
      for i, span in c.spans {
        let w = c.widths[i]
        let from = lo / total
        let to = (lo + w) / total
        lo = lo + w
        let flat : EndAsk = { slope: 1.0, flat: true, }
        let mut a : EndAsk? = if flats.contains(i) { Some(flat) } else { None }
        let mut b : EndAsk? = if flats.contains(i + 1) {
          Some(flat)
        } else {
          None
        }
        let mut knots : Array[Double] = []
        if i == 0 && start is Some(v) && v.get(k) is Some(Some(s)) {
          a = Some({ slope: s, flat: true, })
          knots.push((ms - from) / (to - from))
        }
        if i + 1 == count && end is Some(v) && v.get(k) is Some(Some(s)) {
          b = Some({ slope: s, flat: true, })
          let x = (me - from) / (to - from)
          if knots.last() != Some(x) {
            knots.push(x)
          }
        }
        if a is None && b is None {
          let mut s = span
          while s.length() < 2 * p + 1 {
            s = elevated(s)
          }
          spans.push(s)
          widths.push(w)
          continue
        }
        let one_end = count == 1 &&
          (
            (a is Some(_) && b is None && free(true)) ||
            (b is Some(_) && a is None && free(false))
          )
        if one_end {
          knots = []
        } else if knots.is_empty() {
          knots.push(0.5)
        }
        for i, x in knots {
          if !(x > 0.0 && x < 1.0) || (i > 0 && !(x > knots[i - 1])) {
            return Err(run)
          }
        }
        if !one_end {
          a = Some(a.unwrap_or(as_is))
          b = Some(b.unwrap_or(as_is))
        }
        guard recomposed(span, knots, a, b) is Some((pieces, fractions)) else {
          return Err(run)
        }
        if least_gap(pieces) < MIN_CONTROL_GAP {
          return Err(run)
        }
        spans.append(pieces)
        for f in fractions {
          widths.push(f * w)
        }
      }
      out[k][run] = {
        degree: 2 * p,
        spans,
        widths,
        pieces: c.pieces,
        given: None,
        joined: true,
      }
    }
  }
  Ok(out)
}
