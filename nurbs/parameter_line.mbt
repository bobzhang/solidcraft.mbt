// `solidcore-nurbs/src/parameter_line.rs`: the knot-vector half of an exact
// straight parameter-line restriction: one local basis split by a new knot
// (`split_basis`) and one local basis's Bernstein coefficients on a knot-free
// interval (`basis_bezier`), on plain knots, and the restriction of a positive
// rational tensor to one straight UV segment (`extract_parameter_line`, `extract`
// there). `NurbsSurface::parameter_line` is on it.

///|
/// Coefficients when a single local basis is split by one new knot.
pub fn split_basis(
  knots : ArrayView[Double],
  knot : Double,
) -> (Double, Double)? {
  let degree = knots.length() - 2
  if degree < 0 {
    return None
  }
  let first = knots[0]
  let second = knots[1]
  let before_last = knots[degree]
  let last = knots[degree + 1]
  if !(knot >= first && knot <= last) {
    return None
  }
  Some(
    (
      if knot >= before_last {
        1.0
      } else {
        (knot - first) / (before_last - first)
      },
      if knot <= second {
        1.0
      } else {
        (last - knot) / (last - second)
      },
    ),
  )
}

///|
/// Insert one local knot and retain the first and last original-size vectors.
fn split_local_knots(
  knots : ArrayView[Double],
  knot : Double,
) -> (Array[Double], Array[Double]) {
  let at = knots.search_by(value => value > knot).unwrap_or(knots.length())
  let merged = knots.to_owned()
  merged.insert(at, knot)
  (merged[:knots.length()].to_owned(), merged[1:].to_owned())
}

///|
/// Bernstein coefficients of one local B-spline basis on a knot-free interval.
pub fn basis_bezier(
  knots : ArrayView[Double],
  a : Double,
  b : Double,
) -> Array[Double] raise SplineError {
  let degree = knots.length() - 2
  if degree < 0 {
    raise Invalid("a basis function needs at least two knots")
  }
  if degree > MAX_SPLINE_DEGREE {
    raise Unsupported("degree \{degree} (at most \{MAX_SPLINE_DEGREE})")
  }
  check_knots(knots)
  if !(a.is_finite() && b.is_finite() && a < b) {
    raise Invalid("a Bézier interval must be finite and non-empty")
  }
  if knots.any(value => value > a && value < b) {
    raise Invalid("a knot lies inside the Bézier interval")
  }
  let output = Array::make(degree + 1, 0.0)
  let work = [(knots.to_owned(), 1.0)]
  let mut steps = 0
  while work.pop() is Some((knots, coefficient)) {
    steps += 1
    if steps > 4096 {
      raise TooLarge("Bézier extraction did not converge")
    }
    let lo = knots[0]
    let hi = knots[degree + 1]
    if hi <= a || lo >= b || coefficient == 0.0 {
      continue
    }
    let insert = if knots.any(value => value < a) {
      Some(a)
    } else if knots.any(value => value > b) {
      Some(b)
    } else {
      None
    }
    if insert is Some(knot) {
      guard split_basis(knots, knot) is Some((first, second)) else {
        raise Invalid("knot insertion outside the support")
      }
      let (left, right) = split_local_knots(knots, knot)
      work.push((left, coefficient * first))
      work.push((right, coefficient * second))
    } else {
      let slot = knots.count(b) - 1
      if slot >= 0 && slot <= degree {
        output[slot] = output[slot] + coefficient
      }
    }
  }
  output
}

///|
/// One homogeneous control row of degree `p` restricted exactly to `range`, with
/// clamped knots there: the authored-row restriction of solidcore's
/// `eval::pcurve` (its `segment_guide`), for the app's spline charts. A refusal
/// reads as the kernel's error did (`eval::pcurve::segment_guide: <kind>:
/// <reason>`).
pub fn restrict_row(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  range : (Double, Double),
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  check_knots(knots)
  segment_guide_data(p, knots, ctrl, range.0, range.1) catch {
    e => {
      let (kind, reason) = e.kernel_reason()
      raise Invalid("eval::pcurve::segment_guide: \{kind.words()}: \{reason}")
    }
  }
}

///|
fn charge(remaining : Ref[Int64], work : Int64) -> Unit raise SplineError {
  let left = remaining.val - work
  if left < 0L {
    raise TooLarge("parameter-line extraction exceeded its shared work budget")
  }
  remaining.val = left
}

///|
/// A knot of one direction a parameter line crosses: where on the line, the
/// direction and the knot.
priv struct Crossing {
  t : Double
  d : Int32
  knot : Double
}

///|
/// A parameter on the line where one polynomial piece ends and the next starts:
/// each coordinate a knot's own value where the line crosses it.
priv struct LineCut {
  t : Double
  mut uv : (Double, Double)
  mut crossed : (Bool, Bool)
}

///|
/// Along one direction, the coefficients on `[from, to]` (reversed when it runs
/// down) of the basis functions of `span`: each function's Bernstein
/// coefficients, or its value repeated where the direction does not vary.
fn line_coefficients(
  knots : ArrayView[Double],
  degree : Int32,
  span : Int32,
  from : Double,
  to : Double,
  polynomial_degree : Int32,
) -> Array[Array[Double]] raise SplineError {
  let hi = knots[knots.length() - degree - 1]
  Array::makei(degree + 1, k => {
    let i = span - degree + k
    let own = knots[i:i + degree + 2]
    if from == to {
      let side = if from >= hi { Left } else { Right }
      Array::make(
        polynomial_degree + 1,
        local_basis_array(own, from, side, 0)[0],
      )
    } else {
      let values = basis_bezier(own, from.fmin(to), from.fmax(to))
      if to < from {
        values.rev_in_place()
      }
      values
    }
  })
}

///|
/// Borrow an authoritative tensor and restrict it to one straight UV segment. The
/// result is a packed piecewise-Bézier rational curve on `[0, 1]`.
pub fn extract_parameter_line(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  count : (Int32, Int32),
  controls : ArrayView[@geom.HPoint],
  a : (Double, Double),
  b : (Double, Double),
  remaining : Ref[Int64],
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  if degree.0 <= 0 ||
    degree.0 > MAX_SPLINE_DEGREE ||
    degree.1 <= 0 ||
    degree.1 > MAX_SPLINE_DEGREE ||
    count.0 <= degree.0 ||
    count.1 <= degree.1 ||
    count.0.to_int64() * count.1.to_int64() != controls.length().to_int64() ||
    controls.length() > MAX_SURFACE_POINTS ||
    knots.0.length() != count.0 + degree.0 + 1 ||
    knots.1.length() != count.1 + degree.1 + 1 {
    raise Invalid("invalid parameter-line tensor dimensions")
  }
  let outside = (d : Int32) => {
    let lo = on(knots, d)[on(degree, d)]
    let hi = on(knots, d)[on(count, d)]
    let a = on(a, d)
    let b = on(b, d)
    !a.is_finite() || !b.is_finite() || a < lo || a > hi || b < lo || b > hi
  }
  if a == b || outside(0) || outside(1) {
    raise Invalid(
      "a parameter line needs distinct finite endpoints inside the surface domain",
    )
  }
  let delta = (b.0 - a.0, b.1 - a.1)
  let degrees = (
    if delta.0 == 0.0 {
      0
    } else {
      degree.0
    },
    if delta.1 == 0.0 {
      0
    } else {
      degree.1
    },
  )
  let output_degree = degrees.0 + degrees.1
  if output_degree > MAX_SPLINE_DEGREE {
    raise Unsupported("parameter-line degree exceeds the curve evaluator")
  }
  charge(remaining, (knots.0.length() + knots.1.length()).to_int64())
  check_knots(knots.0)
  check_knots(knots.1)
  let cuts = line_cuts(degree, knots, count, controls, a, b, delta, remaining)
  let work = cuts.length().to_int64() *
    (degree.0 + 1).to_int64() *
    (degree.1 + 1).to_int64() *
    (degrees.0 + 1).to_int64() *
    (degrees.1 + 1).to_int64()
  if cuts.length() > 257 || work > 2_000_000L {
    raise TooLarge("parameter-line extraction budget exceeded")
  }
  charge(remaining, work)
  guard tensor_point(degree, knots, count, controls, a) is Some(origin) else {
    raise Invalid(
      "the surface cannot be evaluated at (\{shown(a.0)}, \{shown(a.1)})",
    )
  }
  let output_knots = Array::make(output_degree + 1, 0.0)
  let output : Array[@geom.HPoint] = []
  let mut previous_scale = 0.0
  for piece in 1..<cuts.length() {
    let from = cuts[piece - 1].uv
    let to = cuts[piece].uv
    fn span_on(d : Int32) -> Int32 raise SplineError {
      let axis = on(knots, d)
      let low = on(from, d).fmin(on(to, d))
      let high = on(from, d).fmax(on(to, d))
      guard find_span(axis, on(degree, d), on(count, d), low) is Some(span) else {
        raise Invalid("parameter-line span is outside the surface")
      }
      if axis[span + 1] < high {
        raise Invalid(
          "a knot crossing could not be resolved within the parameter line",
        )
      }
      span
    }

    let su = span_on(0)
    let sv = span_on(1)
    let u = line_coefficients(knots.0, degree.0, su, from.0, to.0, degrees.0)
    let v = line_coefficients(knots.1, degree.1, sv, from.1, to.1, degrees.1)
    let points = Array::make(output_degree + 1, @geom.hpoint_zero)
    for j, vc in v {
      for i, uc in u {
        let c = controls[(sv - degree.1 + j) * count.0 + su - degree.0 + i]
        let point : @geom.HPoint = {
          x: c.x - origin.x * c.w,
          y: c.y - origin.y * c.w,
          z: c.z - origin.z * c.w,
          w: c.w,
        }
        for vj, cv in vc {
          for ui, cu in uc {
            let factor = binomial(degrees.0, ui) *
              binomial(degrees.1, vj) /
              binomial(output_degree, ui + vj)
            points[ui + vj] = points[ui + vj] + point.scale(cu * cv * factor)
          }
        }
      }
    }
    guard points[0].project() is Some(start) else {
      raise Invalid("parameter-line endpoint weights vanish")
    }
    let mut scale = 0.0
    for p in points {
      if p.project() is Some(p) {
        scale = scale.fmax(p.dist(start))
      }
    }
    if output.last() is Some(previous) {
      guard previous.project() is Some(p) else {
        raise Invalid("parameter-line endpoint weights vanish")
      }
      if p.dist(start) > 1.0e-9 * previous_scale.fmax(scale) {
        raise Unsupported("parameter line crosses a discontinuous surface")
      }
      let weight = previous.w / points[0].w
      points.map_in_place(p => p.scale(weight))
    }
    previous_scale = scale
    if points.any(p => !p.is_finite() || p.w <= 0.0) {
      raise Invalid("parameter-line weights must remain positive and finite")
    }
    output.append(if piece > 1 { points[1:] } else { points[:] })
    if piece + 1 == cuts.length() {
      output_knots.append(Array::make(output_degree + 1, 1.0))
    } else {
      output_knots.append(Array::make(output_degree, cuts[piece].t))
    }
  }
  let output = output.map(p => {
    let moved : @geom.HPoint = {
      x: p.x + origin.x * p.w,
      y: p.y + origin.y * p.w,
      z: p.z + origin.z * p.w,
      w: p.w + 0.0,
    }
    if !moved.is_finite() {
      raise SplineError::Invalid("parameter-line controls must be finite")
    }
    moved
  })
  (output_knots, output)
}

///|
/// The ends of the line's polynomial pieces, in order: its start, each parameter
/// where it crosses a knot of a direction it varies along, and its end. Sizes and
/// knots are checked already.
fn line_cuts(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  count : (Int32, Int32),
  controls : ArrayView[@geom.HPoint],
  a : (Double, Double),
  b : (Double, Double),
  delta : (Double, Double),
  remaining : Ref[Int64],
) -> Array[LineCut] raise SplineError {
  let crossings : Array[Crossing] = []
  for d in 0..<2 {
    let axis = on(knots, d)
    let dd = on(delta, d)
    if dd == 0.0 {
      continue
    }
    let ad = on(a, d)
    let bd = on(b, d)
    let p = on(degree, d)
    for group in axis.chunk_by((a, b) => a == b) {
      let knot = group[0]
      if !(knot > ad.fmin(bd) && knot < ad.fmax(bd)) {
        continue
      }
      if group.length() > p {
        let other = on(count, 1 - d)
        charge(remaining, other.to_int64())
        let next = partition_point(axis, value => value <= knot) - p - 1
        let previous = next - 1
        // (both rows are inside the net: `knot` lies between the domain's ends)
        if previous < 0 || next >= on(count, d) {
          raise Invalid("missing discontinuous boundary row")
        }
        let nu = count.0
        for i in 0..<other {
          let (q, r) = if d == 0 {
            (i * nu + previous, i * nu + next)
          } else {
            (previous * nu + i, next * nu + i)
          }
          if controls[q] != controls[r] {
            raise Unsupported("parameter line crosses a discontinuous surface")
          }
        }
      }
      let t = (knot - ad) / dd
      if !(0.0 < t && t < 1.0) {
        raise Invalid("a knot crossing rounds to a parameter-line endpoint")
      }
      crossings.push({ t, d, knot, })
    }
  }
  let n = crossings.length() + 2
  let mut log = 0
  while n >> (log + 1) > 0 {
    log += 1
  }
  charge(remaining, n.to_int64() * (2 * (1 + log)).to_int64())
  // (by t, and where two are at one the order they were found in, u's first)
  crossings.sort_by((x, y) => {
    match total_cmp(x.t, y.t) {
      0 => if x.d != y.d { x.d - y.d } else { total_cmp(x.knot, y.knot) }
      c => c
    }
  })
  let mut last : LineCut = { t: 0.0, uv: a, crossed: (false, false), }
  let cuts = [last]
  for crossing in crossings {
    let { t, d, knot, } = crossing
    if last.t != t {
      last = {
        t,
        uv: (a.0 + delta.0 * t, a.1 + delta.1 * t),
        crossed: (false, false),
      }
      cuts.push(last)
    }
    if on(last.crossed, d) && on(last.uv, d) != knot {
      raise Invalid("distinct knot crossings round to the same parameter")
    }
    last.uv = with_on(last.uv, d, knot)
    last.crossed = with_on(last.crossed, d, true)
  }
  cuts.push({ t: 1.0, uv: b, crossed: (false, false), })
  cuts
}
