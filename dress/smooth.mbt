// The section of a curvature-continuous round between two flat faces, or a flat face and a wall
// round an axis square to it: ported from `gn_form_t` (form.rs), `gn_area_integrand`,
// `gn_area_sum`, `gn_target` (tay.rs) and `gn_equal_area_w_solve` (section.rs) of
// solidcore-kernel/src/blend/fillet_section at order 2, in doubles. There the faces' jets are
// straight, so that a section is a mean of its two contacts and its corner. The rest is new.

///|
/// `SM_GN_AREA_N`: the composite Simpson rule's number of intervals.
const AREA_PARTS : Int32 = 2048

///|
/// The section as Bernstein coefficients of degree 7: the place at `t` is
/// `(from(t) P + to(t) Q + corner(t) C) / weight(t)` for the contacts P and Q and the corner C,
/// `weight` being the sum of the three. `area` and the moments are those of the region between
/// it and its corner, in the coordinates that are 0 at C and 1 at P or at Q.
priv struct Smooth {
  from : Array[Double]
  to : Array[Double]
  corner : Array[Double]
  weight : Array[Double]
  area : Double
  /// Of the part of the way to P, and to Q.
  moments : (Double, Double)
}

///|
/// `C(p, i)`.
fn binomial(p : Int32, i : Int32) -> Double {
  let mut c = 1.0
  for m in 1..<=i {
    c = c * (p - i + m).to_double() / m.to_double()
  }
  (c + 0.5).floor()
}

///|
/// The product of two polynomials in Bernstein form.
fn bernstein_product(
  a : Array[Double],
  b : Array[Double],
) -> Array[Double] raise DressError {
  let p = a.length() - 1
  let q = b.length() - 1
  let out = Array::make(p + q + 1, 0.0)
  for i in 0..<=p {
    for j in 0..<=q {
      out[i + j] = at(out, i + j) +
        binomial(p, i) *
        binomial(q, j) /
        binomial(p + q, i + j) *
        at(a, i) *
        at(b, j)
    }
  }
  out
}

///|
/// Twice the area a section of thumbweight `w` takes off, over that of its corner's
/// parallelogram.
fn smooth_area(w : Double) -> Double {
  let mut sum = 0.0
  for i in 0..<=AREA_PARTS {
    let t = i.to_double() / AREA_PARTS.to_double()
    let u = 1.0 - t
    let tn = t * t * t
    let un = u * u * u
    let d = un + tn
    let d1 = 1.0 - w + w * t
    let d2 = 1.0 - w * t
    let v = 1.0 - w
    let part = v *
      v *
      tn *
      un *
      (4.0 * d1 * d2 + t * u * w * (2.0 - w)) /
      (d * d * d1 * d1 * d2 * d2)
    let c = if i == 0 || i == AREA_PARTS {
      1.0
    } else if i % 2 != 0 {
      4.0
    } else {
      2.0
    }
    sum += c * part
  }
  sum / (3.0 * AREA_PARTS.to_double())
}

///|
/// The thumbweight with which the section takes off what the circle does, `u` half the angle
/// between the circle's radii to its contacts.
fn equal_area_thumbweight(u : Double) -> Double raise DressError {
  guard u > 0.0 && u < 0.5 * PI else {
    raise NotCovered("a smooth round between faces at this angle")
  }
  let (s, c) = @det.sin_cos(u)
  let target = (s - u * c) / (s * s * s)
  let mut lo = -1.0
  let mut hi = 1.0 - 1.0e-9
  let mut held = target >= smooth_area(hi)
  while held && smooth_area(lo) < target {
    hi = lo
    lo = 2.0 * lo - 1.0
    held = lo >= -1.0e3
  }
  guard held else {
    raise NotCovered("a smooth round between faces at this angle")
  }
  for _ in 0..<200 {
    if !(hi - lo > 1.0e-15 * (1.0 - lo)) {
      break
    }
    let mid = 0.5 * (lo + hi)
    if smooth_area(mid) > target {
      lo = mid
    } else {
      hi = mid
    }
  }
  0.5 * (lo + hi)
}

///|
/// The section for a round whose normals turn by `turn` from one face to the other.
fn Smooth::of(turn : Double) -> Smooth raise DressError {
  let w = equal_area_thumbweight(0.5 * turn)
  let product = (list : Array[Array[Double]]) => {
    let mut out = [1.0]
    for f in list {
      out = bernstein_product(out, f)
    }
    out
  }
  let a = [1.0, 0.0, 0.0, 0.0]
  let b = [0.0, 0.0, 0.0, 1.0]
  let down = [1.0, 1.0 - w]
  let up = [1.0 - w, 1.0]
  // each face's place and its slope, the slope back from the corner to the contact
  let place0 = product([a, down, down, up, up])
  let slope0 = product([a, down, down, [0.0, 1.0], up])
  let place1 = product([b, up, up, down, down])
  let slope1 = product([b, up, up, [1.0, 0.0], down])
  let from = Array::makei(8, i => {
    place0.get(i).unwrap_or(0.0) - slope0.get(i).unwrap_or(0.0)
  })
  let to = Array::makei(8, i => {
    place1.get(i).unwrap_or(0.0) - slope1.get(i).unwrap_or(0.0)
  })
  let corner = Array::makei(8, i => {
    slope0.get(i).unwrap_or(0.0) + slope1.get(i).unwrap_or(0.0)
  })
  let weight = Array::makei(8, i => {
    place0.get(i).unwrap_or(0.0) + place1.get(i).unwrap_or(0.0)
  })
  guard weight.all(h => h > 0.0) else {
    raise NotCovered("a smooth round between faces at this angle")
  }
  let out = { from, to, corner, weight, area: 0.0, moments: (0.0, 0.0), }
  let mut area = 0.0
  let mut m = 0.0
  let mut n = 0.0
  for i in 0..<16 {
    let lo = i.to_double() / 16.0
    gauss(lo, lo + 0.0625, (t, h) => {
      let (x, y) = out.parts(t)
      let (dx, dy) = out.slopes(t)
      area += h * 0.5 * (x * dy - y * dx)
      m += h * 0.5 * x * x * dy
      n -= h * 0.5 * y * y * dx
    })
  }
  { ..out, area, moments: (m, n), }
}

///|
/// A Bernstein polynomial's value and slope.
fn bernstein_at(net : Array[Double], t : Double) -> (Double, Double) {
  let row = net.copy()
  let mut slope = 0.0
  for n = row.length() - 1; n > 0; n = n - 1 {
    if n == 1 {
      slope = (row[1] - row[0]) * (net.length() - 1).to_double()
    }
    for i in 0..<n {
      row[i] = row[i] * (1.0 - t) + row[i + 1] * t
    }
  }
  (row[0], slope)
}

///|
/// How far the section's place at `t` is along the way from the corner to each contact.
fn Smooth::parts(self : Smooth, t : Double) -> (Double, Double) {
  let w = bernstein_at(self.weight, t).0
  (bernstein_at(self.from, t).0 / w, bernstein_at(self.to, t).0 / w)
}

///|
/// The slopes of `parts`.
fn Smooth::slopes(self : Smooth, t : Double) -> (Double, Double) {
  let (w, dw) = bernstein_at(self.weight, t)
  let of = (net : Array[Double]) => {
    let (p, dp) = bernstein_at(net, t)
    (dp - p * dw / w) / w
  }
  (of(self.from), of(self.to))
}

///|
/// The clamped knots of one span of degree 7 over [0, 1].
fn smooth_knots(degree~ : Int32 = 7) -> Array[Double] {
  Array::makei(2 * degree + 2, i => if i <= degree { 0.0 } else { 1.0 })
}

///|
/// The control points of the section from `p` to `q` about `corner`, whatever the plane it is
/// carried to.
fn Smooth::net(
  self : Smooth,
  p : @geom.HPoint,
  corner : @geom.HPoint,
  q : @geom.HPoint,
) -> Array[@geom.HPoint] raise DressError {
  let out : Array[@geom.HPoint] = []
  for i in 0..<8 {
    let (a, c, b) = (at(self.from, i), at(self.corner, i), at(self.to, i))
    out.push({
      x: a * p.x + c * corner.x + b * q.x,
      y: a * p.y + c * corner.y + b * q.y,
      z: a * p.z + c * corner.z + b * q.z,
      w: a * p.w + c * corner.w + b * q.w,
    })
  }
  out
}

///|
/// The section as a curve.
fn Smooth::curve(
  self : Smooth,
  p : @values.Vec3,
  corner : @values.Vec3,
  q : @values.Vec3,
) -> @brep.Curve raise DressError {
  RationalSpline(
    knots=smooth_knots(),
    homogeneous=self.net(
      weighted(p, 1.0),
      weighted(corner, 1.0),
      weighted(q, 1.0),
    ),
  )
}

///|
/// The same curve in its strip's parameters: across from `u0` to `u1`, and along at the
/// section's mean of `v`.
fn Smooth::pcurve(
  self : Smooth,
  u : (Double, Double),
  v : (Double, Double, Double),
) -> @brep.Curve2 raise DressError {
  let across = bernstein_product(self.weight, [u.0, u.1])
  let along = bernstein_product(
    Array::makei(8, i => {
      self.from[i] * v.0 + self.corner[i] * v.1 + self.to[i] * v.2
    }),
    [1.0, 1.0],
  )
  let weight = bernstein_product(self.weight, [1.0, 1.0])
  let net = []
  for i in 0..<9 {
    net.push(v3(at(across, i), at(along, i), at(weight, i)))
  }
  RationalSpline(knots=smooth_knots(degree=8), homogeneous=net)
}
