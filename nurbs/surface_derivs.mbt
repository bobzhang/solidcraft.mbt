// `solidcore-nurbs/src/plan.rs`: only `nurbs_derivs` (and `rational`), which
// `NurbsSurface::derivs` reads. The rest of the plan evaluator is not here.
//
// Reference: Piegl & Tiller, *The NURBS Book* (2nd ed.), §4.5 (derivatives of a
// rational surface).

///|
/// The point and derivative of a rational function from its homogeneous value
/// and derivative.
fn rational(
  a : @geom.HPoint,
  da : @geom.HPoint,
) -> (@values.Vec3, @values.Vec3)? {
  let w = a.w
  if !(w.abs() > 1.0e-300) {
    return None
  }
  let p : @values.Vec3 = { x: a.x / w, y: a.y / w, z: a.z / w, }
  let d = (da.xyz() - p.scale(da.w)).scale(1.0 / w)
  if p.is_finite() && d.is_finite() {
    Some((p, d))
  } else {
    None
  }
}

///|
/// The square root of the double's epsilon, 2⁻²⁶.
const ROOT_EPSILON : Double = 1.4901161193847656e-8

///|
/// Whether a direction's degree, count and knots fit together.
fn evaluable(p : Int32, n : Int32, knots : ArrayView[Double]) -> Bool {
  p >= 1 && p <= MAX_SPLINE_DEGREE && n > p && knots.length() == n + p + 1
}

///|
/// Evaluate a tensor spline's point and first partials from its homogeneous
/// controls.
pub fn nurbs_derivs(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  count : (Int32, Int32),
  ctrl : ArrayView[@geom.HPoint],
  uv : (Double, Double),
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  let (pu, pv) = degree
  let (nu, nv) = count
  let (ku, kv) = knots
  let (u, v) = uv
  if !evaluable(pu, nu, ku) ||
    !evaluable(pv, nv, kv) ||
    nu.to_int64() * nv.to_int64() != ctrl.length().to_int64() {
    return None
  }
  let su = span_of(ku, pu, nu, u)
  let sv = span_of(kv, pv, nv, v)
  guard basis_ders(ku, su, pu, u) is Some((bu, dbu)) &&
    basis_ders(kv, sv, pv, v) is Some((bv, dbv)) else {
    return None
  }
  // (a span is `p` or more and below `n`: every control read below is there)
  let u0 = su - pu
  let v0 = sv - pv
  let mut s = @geom.hpoint_zero
  let mut s_u = @geom.hpoint_zero
  let mut s_v = @geom.hpoint_zero
  let mut max_xyz = 0.0
  let mut max_weight = 0.0
  for b in 0..<(pv + 1) {
    let start = (v0 + b) * nu + u0
    for a in 0..<(pu + 1) {
      let c = ctrl[start + a]
      max_xyz = max_xyz.fmax(c.x.abs()).fmax(c.y.abs()).fmax(c.z.abs())
      max_weight = max_weight.fmax(c.w.abs())
      s = s + c.scale(bu[a] * bv[b])
      s_u = s_u + c.scale(dbu[a] * bv[b])
      s_v = s_v + c.scale(bu[a] * dbv[b])
    }
  }
  if rational(s, s_u) is Some((point, du)) && rational(s, s_v) is Some((_, dv)) {
    // Each quotient derivative subtracts p * W' from the weighted control sum. If
    // cancellation can consume half the significand, differentiate control
    // differences instead. This also keeps a constant pole row exact.
    let norm = (v : @values.Vec3) => v.x.abs().fmax(v.y.abs()).fmax(v.z.abs())
    let sum_abs = (b : FixedArray[Double], p : Int32) => {
      let mut sum = 0.0
      for k in 0..<(p + 1) {
        sum += b[k].abs()
      }
      sum
    }
    let scale = (max_xyz + norm(point) * max_weight) / s.w.abs() * ROOT_EPSILON
    if norm(du) > scale * sum_abs(dbu, pu) * sum_abs(bv, pv) &&
      norm(dv) > scale * sum_abs(dbv, pv) * sum_abs(bu, pu) {
      return Some((point, du, dv))
    }
  }
  let bdu = FixedArray::make(W, 0.0)
  let bdv = FixedArray::make(W, 0.0)
  if !basis_funs(ku, su, pu - 1, u, bdu) || !basis_funs(kv, sv, pv - 1, v, bdv) {
    return None
  }
  let mut s_u = @geom.hpoint_zero
  let mut s_v = @geom.hpoint_zero
  // Differentiate control points before summing. In particular, a constant pole
  // row has an exactly zero tangent, without cancelling large terms.
  for b in 0..<(pv + 1) {
    for a in 0..<pu {
      let i = u0 + a
      let k = (v0 + b) * nu + i
      let denominator = ku[i + pu + 1] - ku[i + 1]
      if denominator > 0.0 {
        let weight = bdu[a] * bv[b] * pu.to_double() / denominator
        s_u = s_u + (ctrl[k + 1] - ctrl[k]).scale(weight)
      }
    }
  }
  for b in 0..<pv {
    for a in 0..<(pu + 1) {
      let j = v0 + b
      let k = j * nu + u0 + a
      let denominator = kv[j + pv + 1] - kv[j + 1]
      if denominator > 0.0 {
        let weight = bu[a] * bdv[b] * pv.to_double() / denominator
        s_v = s_v + (ctrl[k + nu] - ctrl[k]).scale(weight)
      }
    }
  }
  guard rational(s, s_u) is Some((p, du)) && rational(s, s_v) is Some((_, dv)) else {
    return None
  }
  Some((p, du, dv))
}
