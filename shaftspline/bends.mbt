// What an outline needs of a B-spline: its range and breaks, points on it, and where its
// derivatives lie. Ported from `crates/feature-shaft-spline/src/bspline.rs`.

///|
const MAX_DEGREE : Int32 = 9

///|
/// The range of a spline, if the numbers describe one.
fn spline_range(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
) -> (Double, Double) raise Failure {
  let n = control.length()
  guard degree >= 1 &&
    degree <= MAX_DEGREE &&
    n > degree &&
    n <= MAX_CURVE_POINTS &&
    knots.length() == n + degree + 1 &&
    knots.iter().all(is_finite) &&
    control.iter().all(p => p.is_finite()) else {
    raise Invalid(NotASpline)
  }
  for i in 1..<knots.length() {
    guard knots[i] >= knots[i - 1] else { raise Invalid(NotASpline) }
  }
  let (from, to) = (knots[degree], knots[n])
  guard from < to else { raise Invalid(NotASpline) }
  for i in 0..<(knots.length() - degree) {
    guard !(knots[i] == knots[i + degree] && knots[i] > from && knots[i] < to) else {
      raise Invalid(NotASpline)
    }
  }
  (from, to)
}

///|
/// A spline whose clamped ends are its first and last control points exactly.
priv struct Checked {
  curve : Spline
  from : Double
  to : Double
  start : Point?
  end : Point?
}

///|
fn Checked::new(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
) -> Checked raise Failure {
  let (from, to) = spline_range(degree, knots, control)
  let n = control.length()
  let clamped_start = knots[0] == from && knots[degree + 1] > from
  let clamped_end = knots[knots.length() - 1] == to && knots[n - 1] < to
  {
    curve: Spline::new(degree, knots, control),
    from,
    to,
    start: if clamped_start {
      Some(control[0])
    } else {
      None
    },
    end: if clamped_end {
      Some(control[n - 1])
    } else {
      None
    },
  }
}

///|
fn Checked::point(self : Checked, t : Double) -> Point raise Failure {
  if t.is_nan() {
    raise Invalid(NotASpline)
  }
  let t = smaller(larger(t, self.from), self.to)
  if t == self.from {
    if self.start is Some(p) {
      return p
    }
  } else if t == self.to {
    if self.end is Some(p) {
      return p
    }
  }
  self.curve.at_with_slope(t, false).0 catch {
    Unusable => raise Invalid(NotASpline)
  }
}

///|
fn span_of(degree : Int32, knots : Array[Double], t : Double) -> Int32 {
  knot_span(degree, knots, t).unwrap_or(degree)
}

///|
/// The ends of its range and the different knots between them.
fn spline_breaks(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
) -> Array[Double] raise Failure {
  let (from, to) = spline_range(degree, knots, control)
  let out = [from]
  for k in knots {
    if k > from && k < to && k > out[out.length() - 1] {
      out.push(k)
    }
  }
  out.push(to)
  out
}

///|
type Box = (Ivl, Ivl)

///|
fn differences(a : Box, b : Box, factor : Ivl, gap : Ivl) -> Box {
  (factor * (b.0 - a.0) / gap, factor * (b.1 - a.1) / gap)
}

///|
/// The derivatives over a whole span of knots.
fn span_bend(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
  span : Int32,
) -> Bend {
  if !(degree >= 1 && degree <= MAX_DEGREE) ||
    span >= control.length() ||
    span < degree {
    return Bend::unknown()
  }
  let start = span - degree
  let p = exact(degree.to_double())
  let q : Array[Box?] = Array::makei(degree, k => {
    let j = start + k
    let (high, low) = (knots[j + degree + 1], knots[j + 1])
    if high == low {
      return None
    }
    let gap = exact(high) - exact(low)
    let (a, b) = (control[j], control[j + 1])
    Some(
      differences((exact(a.x), exact(a.y)), (exact(b.x), exact(b.y)), p, gap),
    )
  })
  let first = hull(q.iter().filter_map(b => b))
  let second = if degree == 1 {
    (Ivl::point(0.0), Ivl::point(0.0))
  } else {
    let lower = exact((degree - 1).to_double())
    let r : Array[Box] = []
    for k in 0..<(degree - 1) {
      let j = start + k
      let (high, low) = (knots[j + degree + 1], knots[j + 2])
      if q[k] is Some(a) && q[k + 1] is Some(b) && high != low {
        r.push(differences(a, b, lower, exact(high) - exact(low)))
      }
    }
    hull(r.iter())
  }
  {
    first,
    second,
    second_size: if degree == 1 {
      0.0
    } else {
      magnitude(second)
    },
  }
}

///|
/// How far rounding can move a point worked out on a span.
fn span_rounding(
  degree : Int32,
  control : Array[Point],
  span : Int32,
) -> Double {
  if !(degree >= 1 && degree <= MAX_DEGREE) ||
    span < degree ||
    span >= control.length() {
    return @double.infinity
  }
  let mut largest = 0.0
  for i in (span - degree)..<=span {
    let p = control[i]
    if !p.is_finite() {
      return @double.infinity
    }
    largest = larger(largest, larger(p.x.abs(), p.y.abs()))
  }
  let count = degree * 12 + 4
  let rounding = (exact(2.0) *
    exact(@geom.gamma(count.to_uint64())) *
    exact(largest)).hi
  if rounding.is_nan() {
    @double.infinity
  } else {
    rounding
  }
}

///|
fn hull(boxes : Iter[Box]) -> Box {
  let mut out : Box? = None
  for b in boxes {
    out = match out {
      Some(o) => Some((o.0.hull(b.0), o.1.hull(b.1)))
      None => Some(b)
    }
  }
  out.unwrap_or((Ivl::whole(), Ivl::whole()))
}

///|
/// The derivatives over `[lo, hi]`, a part of a span.
fn stretch_bend(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
  span : Int32,
  lo : Double,
  hi : Double,
) -> Bend {
  if !(degree >= 1 && degree <= MAX_DEGREE) || span + 1 >= knots.length() {
    return Bend::unknown()
  }
  let whole = span_bend(degree, knots, control, span)
  if !(knots[span] <= lo && lo < hi && hi <= knots[span + 1]) {
    return Bend::unknown()
  }
  if span < degree || span >= control.length() {
    return whole
  }
  let bezier : Array[Box] = Array::makei(degree + 1, i => {
    blossom(degree, knots, control, span - degree, lo, hi, i)
  })
  let width = exact(hi) - exact(lo)
  let differing = (points : Array[Box], factor : Ivl) => {
    Array::makei(points.length() - 1, i => {
      differences(points[i], points[i + 1], factor, width)
    })
  }
  let q = differing(bezier, exact(degree.to_double()))
  let first = cut(hull(q.iter()), whole.first)
  if degree == 1 {
    return { ..whole, first, }
  }
  let r = differing(q, exact((degree - 1).to_double()))
  let size = r.fold(init=0.0, (m, v) => larger(m, magnitude(v)))
  {
    first,
    second: cut(hull(r.iter()), whole.second),
    second_size: if size < whole.second_size {
      size
    } else {
      whole.second_size
    },
  }
}

///|
/// The Bézier control point `i` of the stretch `[lo, hi]`.
fn blossom(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
  first : Int32,
  lo : Double,
  hi : Double,
  i : Int32,
) -> Box {
  let d : Array[Box] = Array::makei(degree + 1, k => {
    let p = control[first + k]
    (exact(p.x), exact(p.y))
  })
  for level in 1..<=degree {
    let u = exact(if level + i <= degree { lo } else { hi })
    for k = degree; k >= level; k = k - 1 {
      let low = exact(knots[first + k])
      let high = exact(knots[first + k + degree + 1 - level])
      let share = (u - low) / (high - low)
      let (a, b) = (d[k - 1], d[k])
      d[k] = (a.0 + share * (b.0 - a.0), a.1 + share * (b.1 - a.1))
    }
  }
  d[degree]
}

///|
/// Where both hold; the other where they do not meet.
fn cut(one : Box, other : Box) -> Box {
  let both = (a : Ivl, b : Ivl) => {
    let lo = larger(a.lo, b.lo)
    let hi = smaller(a.hi, b.hi)
    if lo <= hi {
      between(lo, hi)
    } else {
      b
    }
  }
  (both(one.0, other.0), both(one.1, other.1))
}
