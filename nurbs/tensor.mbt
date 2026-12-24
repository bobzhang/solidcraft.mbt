// `solidcore-nurbs/src/tensor.rs`: a rational tensor-product surface read at a
// parameter, on plain knots and homogeneous controls: the size check of its
// knots and controls (`tensor_dimensions`) and the point (`tensor_point`).

///|
const TENSOR_MAX_POINTS : Int32 = 0x10_0000

///|
const TENSOR_MAX_KNOTS : Int32 = 0x4000

///|
/// Why a tensor's knots and controls are refused.
#derive(Eq, Debug)
pub(all) suberror TensorRefusal {
  /// A degree outside `1..=16`.
  Degree
  /// More knots than the tensor takes.
  Storage
  /// Too few knots for the degree.
  Knots
  /// The controls are not `count.0 × count.1`, or too many.
  SurfaceDefinition
}

///|
/// The control counts `(u, v)` of a tensor of these degrees and knots with `len`
/// controls.
pub fn tensor_dimensions(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  len : Int32,
) -> (Int32, Int32) raise TensorRefusal {
  let along = (degree : Int32, knots : ArrayView[Double]) => {
    if degree < 1 || degree > 16 {
      raise TensorRefusal::Degree
    }
    if knots.length() > TENSOR_MAX_KNOTS {
      raise TensorRefusal::Storage
    }
    let n = knots.length() - degree - 1
    if n <= degree {
      raise TensorRefusal::Knots
    }
    n
  }
  let nu = along(degree.0, knots.0)
  let nv = along(degree.1, knots.1)
  // (each at most 2^14, so the product is exact)
  if nu * nv != len || len > TENSOR_MAX_POINTS {
    raise SurfaceDefinition
  }
  (nu, nv)
}

///|
/// Read a validated positive tensor at its original parameter, preserving the
/// local-basis and homogeneous accumulation order of the authoring evaluator.
pub fn tensor_point(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  count : (Int32, Int32),
  controls : ArrayView[@geom.HPoint],
  uv : (Double, Double),
) -> @values.Vec3? {
  let sized = tensor_dimensions(degree, knots, controls.length()) catch {
    _ => return None
  }
  if sized != count {
    return None
  }
  guard tensor_axis(degree.0, count.0, knots.0, uv.0) is Some((u0, bu)) &&
    tensor_axis(degree.1, count.1, knots.1, uv.1) is Some((v0, bv)) else {
    return None
  }
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  let mut w = 0.0
  for b, nj in bv {
    for a, ni in bu {
      let h = controls[(v0 + b) * count.0 + (u0 + a)]
      let n = ni * nj
      x += h.x * n
      y += h.y * n
      z += h.z * n
      w += h.w * n
    }
  }
  let p : @values.Vec3 = { x: x / w, y: y / w, z: z / w, }
  if w.abs() > MIN_POSITIVE && p.is_finite() {
    Some(p)
  } else {
    None
  }
}

///|
/// The first control alive at `parameter` along one direction, and the values of
/// the `p + 1` basis functions there. (`knots.length()` is `n + p + 1`.)
fn tensor_axis(
  p : Int32,
  n : Int32,
  knots : ArrayView[Double],
  parameter : Double,
) -> (Int32, Array[Double])? {
  guard find_span(knots, p, n, parameter) is Some(span) else { return None }
  let lo = knots[p]
  let hi = knots[n]
  if !lo.is_finite() || !hi.is_finite() || lo >= hi {
    return None
  }
  let t = parameter.fmax(lo).fmin(hi)
  let side = if t >= hi { Left } else { Right }
  let first = span - p
  Some(
    (
      first,
      Array::makei(p + 1, k => {
        let i = first + k
        local_basis_array(knots[i:i + p + 2], t, side, 0)[0]
      }),
    ),
  )
}
