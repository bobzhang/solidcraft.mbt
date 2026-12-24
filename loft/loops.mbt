// Ported from solidcore-kernel: nurbs/b_spline_curve/p2.rs (`create_by_joining`) and
// nurbs/crv_tool/p2.rs (`make_compatible_mapped`): a section's loop as one curve, its runs one
// after the other over one unit of the parameter each, and the sections' loops on one degree
// and one knot vector. The degree is raised through the polar forms, not NLib's algorithm.

///|
fn largest(p : @values.Vec3) -> Double {
  fmax(fmax(p.x.abs(), p.y.abs()), p.z.abs())
}

///|
/// The polar form of the Bézier piece `span` over `[a, b]` at `args`.
fn polar(
  span : Array[@geom.HPoint],
  a : Double,
  b : Double,
  args : Array[Double],
) -> @geom.HPoint raise LoftError {
  let mut row = span
  for t in args {
    let from = row
    let s = (t - a) / (b - a)
    row = Array::makei(from.length() - 1, i => {
      combine2(1.0 - s, from[i], s, from[i + 1])
    })
  }
  at(row, 0)
}

///|
/// The curve one degree higher, each inner knot once more: the same curve, as smooth.
fn SectionCurve::raised(self : SectionCurve) -> SectionCurve raise LoftError {
  let p = self.degree
  let (spans, _) = beziers(self)
  let distinct : Array[Double] = []
  let knots : Array[Double] = []
  for i, u in self.knots {
    if i == 0 || u != self.knots[i - 1] {
      distinct.push(u)
      knots.push(u)
    }
    knots.push(u)
  }
  let n = knots.length() - p - 2
  let points : Array[@geom.HPoint] = []
  for j in 0..<n {
    if j == 0 {
      points.push(at(self.points, 0))
      continue
    }
    if j == n - 1 {
      points.push(at(self.points, self.points.length() - 1))
      continue
    }
    let args = Array::makei(p + 1, i => knots[j + 1 + i])
    // a piece among those the arguments reach
    let first = at(args, 0)
    let last = at(args, p)
    let mut k = 0
    while k + 1 < spans.length() && at(distinct, k + 1) <= first {
      k = k + 1
    }
    if first == last && k > 0 && at(distinct, k) == first {
      // all at one knot: its own point
      points.push(at(at(spans, k), 0))
      continue
    }
    let a = at(distinct, k)
    let b = at(distinct, k + 1)
    let mut sum = hp(0.0, 0.0, 0.0, 0.0)
    for omit in 0..<=p {
      let rest : Array[Double] = []
      for i, t in args {
        if i != omit {
          rest.push(t)
        }
      }
      let q = polar(at(spans, k), a, b, rest)
      sum = hp(sum.x + q.x, sum.y + q.y, sum.z + q.z, sum.w + q.w)
    }
    let d = (p + 1).to_double()
    let made = hp(sum.x / d, sum.y / d, sum.z / d, sum.w / d)
    points.push(if self.is_rational() { made } else { { ..made, w: 1.0, } })
  }
  { degree: p + 1, knots, points, }
}

///|
fn SectionCurve::is_rational(self : SectionCurve) -> Bool {
  !self.points.iter().all(h => h.w == 1.0)
}

///|
fn SectionCurve::raised_to(
  self : SectionCurve,
  degree : Int32,
) -> SectionCurve raise LoftError {
  let mut c = self
  while c.degree < degree {
    c = c.raised()
  }
  c
}

///|
/// The curve seen the other way, on the same interval.
fn SectionCurve::reversed(self : SectionCurve) -> SectionCurve {
  let n = self.knots.length()
  let a = self.knots.get(0).unwrap_or(0.0)
  let b = self.knots.get(n - 1).unwrap_or(1.0)
  {
    degree: self.degree,
    knots: Array::makei(n, i => {
      let u = self.knots[n - 1 - i]
      if u == a {
        b
      } else if u == b {
        a
      } else {
        a + b - u
      }
    }),
    points: self.points.rev(),
  }
}

///|
fn SectionCurve::first(self : SectionCurve) -> @values.Vec3 raise LoftError {
  h_point(at(self.points, 0))
}

///|
fn SectionCurve::last(self : SectionCurve) -> @values.Vec3 raise LoftError {
  h_point(at(self.points, self.points.length() - 1))
}

///|
/// The runs of a loop, each on [0, 1], end to end as one curve on [0, n].
fn joined_loop(runs : Array[SectionCurve]) -> SectionCurve raise LoftError {
  let mut degree = 1
  let mut rational = false
  for c in runs {
    if c.degree > degree {
      degree = c.degree
    }
    rational = rational || c.is_rational()
  }
  if degree > MATCHED_MAX_DEGREE {
    raise Unsupported("a loft section of degree \{degree}")
  }
  let knots : Array[Double] = []
  let points : Array[@geom.HPoint] = []
  for i, given in runs {
    let c = given.raised_to(degree)
    let offset = i.to_double()
    if points.is_empty() {
      points.push(at(c.points, 0))
      for _ in 0..<=degree {
        knots.push(0.0)
      }
    } else {
      let last = at(points, points.length() - 1)
      let p = h_point(last)
      let gap = (p - c.first()).len()
      guard gap <= EFF_ZERO_SQRT * 1000.0 * (1.0 + largest(p)) else {
        raise Failed("the curves of a section do not meet")
      }
    }
    let scale = if rational {
      let last = at(points, points.length() - 1).w
      let w = at(c.points, 0).w
      if (last - w).abs() > EFF_ZERO {
        last / w
      } else {
        1.0
      }
    } else {
      1.0
    }
    for k in 1..<c.points.length() {
      points.push(
        if scale == 1.0 {
          c.points[k]
        } else {
          h_scaled(c.points[k], scale)
        },
      )
    }
    for k in (degree + 1)..<(c.knots.length() - 1) {
      knots.push(c.knots[k] + offset)
    }
  }
  knots.push(runs.length().to_double())
  let out : SectionCurve = { degree, knots, points, }
  check_curve(out)
  out
}

///|
/// The sections' loops on one degree and one knot vector, all rational or none. Distinct knots
/// of two sections so near that the original would move them together are refused.
fn compatible(
  given : Array[SectionCurve],
) -> Array[SectionCurve] raise LoftError {
  let mut degree = 1
  for c in given {
    if c.degree > degree {
      degree = c.degree
    }
  }
  let curves : Array[SectionCurve] = []
  for c in given {
    // weights all alike are none
    let w = at(c.points, 0).w
    let c = if w != 1.0 && c.points.iter().all(h => h.w == w) {
      {
        ..c,
        points: c.points
        .map(h => h_scaled(h, 1.0 / w))
        .map(h => { ..h, w: 1.0, }),
      }
    } else {
      c
    }
    curves.push(c.raised_to(degree))
  }
  let all : Array[Double] = []
  for c in curves {
    for e in interior(degree, c.knots) {
      if !all.contains(e.0) {
        all.push(e.0)
      }
    }
  }
  all.sort()
  let range = at(at(curves, 0).knots, at(curves, 0).knots.length() - 1)
  let everywhere = (u : Double) => curves.iter().all(c => c.knots.contains(u))
  for i in 1..<all.length() {
    if all[i] - all[i - 1] <= range / 1000.0 &&
      !(everywhere(all[i]) && everywhere(all[i - 1])) {
      raise Unsupported(
        "loft sections whose knots nearly meet (the original moves such knots together)",
      )
    }
  }
  onto_union(degree, curves)
}
