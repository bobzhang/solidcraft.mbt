// Ported from untessellator-rs v0.4.0 (commit 5934bc11), brep.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// The curves that edges run along.

///|
/// A place with an axis, and a direction square to it.
priv struct Frame {
  origin : Vec3
  axis : Vec3
  toward : Vec3
}

///|
fn Frame::new(origin : Vec3, axis : Vec3, toward : Vec3) -> Frame {
  { origin, axis, toward: normalize(toward - axis.scale(dot(toward, axis))), }
}

///|
/// An edge's curve, from its start to its end.
priv enum EdgeCurve {
  Line(origin~ : Vec3, dir~ : Vec3, length~ : Double)
  Circle(frame~ : Frame, radius~ : Double)
  /// Its knots each as often as they count.
  Spline(degree~ : Int32, control~ : Array[Vec3], knots~ : Array[Double])
}

///|
/// How far the points turn round the axis, and whether each step turns the same way.
fn turn_of(p : Array[Vec3], centre : Vec3, axis : Vec3) -> (Double, Bool) {
  let mut sum = 0.0
  let mut one_way = true
  for i in 1..<p.length() {
    let turn = dot(cross(p[i - 1] - centre, p[i] - centre), axis)
    sum += turn
    if !(turn > 0.0) {
      one_way = false
    }
  }
  (sum, one_way)
}

///|
/// The line or circle through both ends exactly, run as the points go.
fn Meeting::edge(self : Meeting, p : Array[Vec3]) -> EdgeCurve {
  let a = p[0]
  let z = p[p.length() - 1]
  match self {
    Line(dir~, ..) => {
      let length = norm(z - a)
      Line(
        origin=a,
        dir=if length > 0.0 { (z - a).scale(1.0 / length) } else { dir },
        length=most(length, 1.0e-12),
      )
    }
    Circle(centre~, axis~, radius~) => {
      let middle = if p.length() >= 3 {
        p[p.length() / 2]
      } else {
        self.nearest((a + z).scale(0.5))
      }
      let (centre, axis, radius) = match circle_through(a, middle, z) {
        Some((c, n, r)) if a != z && dot(n, axis).abs() > 0.5 =>
          (c, if dot(n, axis) >= 0.0 { n } else { -n }, r)
        _ => (centre, axis, radius)
      }
      let axis = if turn_of(p, centre, axis).0 >= 0.0 { axis } else { -axis }
      Circle(frame=Frame::new(centre, axis, p[0] - centre), radius~)
    }
  }
}

///|
/// The curve through the points: a line or circle when all are on one, else a spline.
fn curve_through(
  p : Array[Vec3],
  on : Array[Surface],
  tol : Double,
) -> EdgeCurve {
  let a = p[0]
  let d = p[p.length() - 1] - a
  let length = norm(d)
  if length > tol && p.all(q => norm(cross(q - a, d)) / length <= tol) {
    return Line(origin=a, dir=d.scale(1.0 / length), length~)
  }
  if p.length() >= 3 {
    let n = p.length() - 1
    let (i, j) = if length <= tol { (n / 3, 2 * n / 3) } else { (n / 2, n) }
    if circle_through(p[0], p[i], p[j]) is Some((c, axis, radius)) &&
      p.all(q => {
        dot(q - c, axis).abs() <= tol && (norm(q - c) - radius).abs() <= tol
      }) &&
      turn_of(p, c, axis).1 {
      return Circle(frame=Frame::new(c, axis, a - c), radius~)
    }
  }
  spline_through(p, on, tol)
}

///|
/// The cubic through the points, or lower for few; a polyline when that strays from a surface
/// between them.
fn spline_through(
  p : Array[Vec3],
  on : Array[Surface],
  tol : Double,
) -> EdgeCurve {
  let n = p.length()
  let degree = if n < 4 { n - 1 } else { 3 }
  let t = [0.0]
  for i in 1..<n {
    t.push(t[i - 1] + most(norm(p[i] - p[i - 1]), 1.0e-300))
  }
  let total = t[n - 1]
  for i in 0..<n {
    t[i] = t[i] / total
  }
  if degree > 1 {
    let knots = Array::make(degree + 1, 0.0)
    for j in 1..<(n - degree) {
      let mut sum = 0.0
      for k in j..<(j + degree) {
        sum += t[k]
      }
      knots.push(sum / degree.to_double())
    }
    for _ in 0..<=degree {
      knots.push(1.0)
    }
    if interpolate(knots, degree, t, p) is Some(control) {
      let mut stays = true
      for i in 1..<n {
        if stays {
          let q = spline_point(knots, degree, control, 0.5 * (t[i - 1] + t[i]))
          stays = on.all(s => s.distance(q).abs() <= tol)
        }
      }
      if stays {
        return Spline(degree~, control~, knots~)
      }
    }
  }
  Spline(degree=1, control=p.copy(), knots=[0.0, ..t, 1.0])
}

///|
/// The control points of the spline that passes `p` at `t`, by elimination within the band of
/// numbers that aren't nought.
fn interpolate(
  knots : Array[Double],
  degree : Int32,
  t : Array[Double],
  p : Array[Vec3],
) -> Array[Vec3]? {
  let n = p.length()
  let rows = t.map(u => basis(knots, degree, n, u))
  let mut band = 0
  for i, row in rows {
    let s = row.0
    let left = (i - s).abs()
    let right = (s + degree - i).abs()
    band = larger(band, larger(left, right))
  }
  let a = zeros(n, 2 * band + 1)
  for i, row in rows {
    for j, v in row.1 {
      a[i][row.0 + j + band - i] = v
    }
  }
  let x = p.copy()
  for j in 0..<n {
    let pivot = a[j][band]
    if !(pivot.abs() > 1.0e-14) {
      return None
    }
    let end = smaller(n, j + band + 1)
    for i in (j + 1)..<end {
      let f = a[i][j + band - i] / pivot
      if f == 0.0 {
        continue
      }
      for k in j..<end {
        a[i][k + band - i] -= f * a[j][k + band - j]
      }
      x[i] = x[i] - x[j].scale(f)
    }
  }
  for back in 0..<n {
    let j = n - 1 - back
    let mut v = x[j]
    for k in (j + 1)..<smaller(n, j + band + 1) {
      v = v - x[k].scale(a[j][k + band - j])
    }
    x[j] = v.scale(1.0 / a[j][band])
  }
  if x.all(is_finite_point) {
    Some(x)
  } else {
    None
  }
}

///|
fn spline_point(
  knots : Array[Double],
  degree : Int32,
  control : Array[Vec3],
  u : Double,
) -> Vec3 {
  let (first, weights) = basis(knots, degree, control.length(), u)
  let mut sum = vec3_zero
  for j, w in weights {
    sum = sum + control[first + j].scale(w)
  }
  sum
}

///|
/// The basis functions that aren't nought at `u`, and the first one's control point.
fn basis(
  knots : Array[Double],
  degree : Int32,
  n : Int32,
  u : Double,
) -> (Int32, FixedArray[Double]) {
  let mut span = degree
  while span < n - 1 && knots[span + 1] <= u {
    span += 1
  }
  let out : FixedArray[Double] = FixedArray::make(degree + 1, 0.0)
  out[0] = 1.0
  let left : FixedArray[Double] = FixedArray::make(degree + 1, 0.0)
  let right : FixedArray[Double] = FixedArray::make(degree + 1, 0.0)
  for j in 1..<=degree {
    left[j] = u - knots[span + 1 - j]
    right[j] = knots[span + j] - u
    let mut saved = 0.0
    for k in 0..<j {
      let den = right[k + 1] + left[j - k]
      let part = if den != 0.0 { out[k] / den } else { 0.0 }
      out[k] = saved + right[k + 1] * part
      saved = left[j - k] * part
    }
    out[j] = saved
  }
  (span - degree, out)
}

///|
/// The circle through three points: its centre, axis and radius.
fn circle_through(a : Vec3, b : Vec3, c : Vec3) -> (Vec3, Vec3, Double)? {
  let u = b - a
  let v = c - a
  let n = cross(u, v)
  let nn = dot(n, n)
  if !(nn > 1.0e-24 * dot(u, u) * dot(v, v)) {
    return None
  }
  let off = (cross(n, u).scale(dot(v, v)) + cross(v, n).scale(dot(u, u))).scale(
    0.5 / nn,
  )
  Some((a + off, n.scale(1.0 / nn.sqrt()), norm(off)))
}

///|
fn larger(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn smaller(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}
