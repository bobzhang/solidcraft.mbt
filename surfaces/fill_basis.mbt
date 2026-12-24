// The rows of a tensor patch with fixed weights: each derivative of the patch at a point as a
// sum over its control points. Ported from
// solidcore/crates/solidcore-nurbs/src/form_fill/basis.rs (`TensorBasis`). New in this port:
// the exact partials of a face's surface (`fill_partials`), which the original's kernel has of
// its own.

///|
/// Highest order of a derivative along both ways together.
const FILL_MAX_ORDER : Int32 = 5

///|
/// Control point `(i, j)`, i along u, and its coefficient.
priv struct FillTerm {
  i : Int32
  j : Int32
  c : Double
}

///|
priv struct FillAxis {
  degree : Int32
  knots : Array[Double]
  count : Int32
}

///|
priv struct FillBasis {
  u : FillAxis
  v : FillAxis
  /// Control point `(i, j)`'s is at `i + u.count j`.
  weights : Array[Double]
  rational : Bool
}

///|
fn FillAxis::new(
  degree : Int32,
  knots : Array[Double],
) -> FillAxis raise SurfacesError {
  let count = knots.length() - degree - 1
  guard degree >= 1 &&
    degree <= 16 &&
    count > degree &&
    count <= 2048 &&
    knots.all(k => k.is_finite()) else {
    raise NotCovered("a spline of this degree or size beside a patch")
  }
  for i in 1..<knots.length() {
    guard at(knots, i - 1) <= at(knots, i) else {
      raise Broken("a spline's knots fall")
    }
  }
  let lo = at(knots, 0)
  let hi = at(knots, knots.length() - 1)
  guard lo < hi && at(knots, degree) == lo && at(knots, count) == hi else {
    raise NotCovered("a spline whose knots don't end on its ends")
  }
  for i in 1..<count {
    guard at(knots, i) < at(knots, i + degree) else {
      raise NotCovered("a spline that comes apart at a knot")
    }
  }
  { degree, knots, count, }
}

///|
/// The B-splines that aren't zero at `t`, their derivatives of order `order`: the first one's
/// index and the values, from the left of `t` where `left`.
fn FillAxis::basis(
  self : FillAxis,
  t : Double,
  order : Int32,
  left : Bool,
) -> (Int32, Array[Double]) raise SurfacesError {
  guard t.is_finite() else { raise Broken("a patch asked at no parameter") }
  let lo = at(self.knots, 0)
  let hi = at(self.knots, self.knots.length() - 1)
  let t = fmin(fmax(t, lo), hi)
  let from_left = (left && t > lo) || t >= hi
  // How many knots are below `t` (at or below it from the right).
  let mut a = 0
  let mut b = self.knots.length()
  while a < b {
    let m = (a + b) / 2
    let k = at(self.knots, m)
    if k < t || (!from_left && k <= t) {
      a = m + 1
    } else {
      b = m
    }
  }
  let span = a - 1
  guard span >= self.degree && span < self.count else {
    raise Broken("a parameter off a patch's spans")
  }
  let first = span - self.degree
  let side = if from_left { @nurbs.Side::Left } else { @nurbs.Side::Right }
  let values = []
  for i in first..<=span {
    let d = @nurbs.local_basis_array(
      self.knots[i:i + self.degree + 2],
      t,
      side,
      order,
    )
    let x = if order < d.length() { d[order] } else { 0.0 }
    guard x.is_finite() else { raise Broken("a patch's basis is not finite") }
    values.push(x)
  }
  (first, values)
}

///|
fn FillBasis::new(
  u : FillAxis,
  v : FillAxis,
  weights : Array[Double],
) -> FillBasis raise SurfacesError {
  guard weights.length() == u.count * v.count &&
    weights.all(w => w.is_finite() && w > 0.0) else {
    raise NotCovered("a patch whose weights aren't all positive")
  }
  { u, v, weights, rational: weights.any(w => w != 1.0), }
}

///|
/// The coefficients of `∂^(du+dv) S / ∂u^du ∂v^dv` at `(u, v)` on the control points it depends
/// on. On a rational patch these are the derivatives of the rational basis
/// `R_ij = w_ij N_i N_j / W`, by the Leibniz rule for `w_ij N_i N_j = R_ij W`.
fn FillBasis::row(
  self : FillBasis,
  uv : @values.Vec2,
  orders : (Int32, Int32),
  left~ : (Bool, Bool) = (false, false),
) -> Array[FillTerm] raise SurfacesError {
  let (du, dv) = orders
  guard du >= 0 && dv >= 0 && du + dv <= FILL_MAX_ORDER else {
    raise Broken("a patch's derivative of too high an order")
  }
  let out = []
  if !self.rational {
    let (iu, bu) = self.u.basis(uv.x, du, left.0)
    let (iv, bv) = self.v.basis(uv.y, dv, left.1)
    for b, nv in bv {
      for a, nu in bu {
        out.push({ i: iu + a, j: iv + b, c: nu * nv, })
      }
    }
    return out
  }
  let bu = []
  let bv = []
  let mut iu = 0
  let mut iv = 0
  for k in 0..<=du {
    let (i, row) = self.u.basis(uv.x, k, left.0)
    iu = i
    bu.push(row)
  }
  for k in 0..<=dv {
    let (i, row) = self.v.basis(uv.y, k, left.1)
    iv = i
    bv.push(row)
  }
  let size = FILL_MAX_ORDER + 1
  let wd = Array::make(size * size, 0.0)
  let wide = bu[0].length()
  let high = bv[0].length()
  for b in 0..<high {
    for a in 0..<wide {
      let w = at(self.weights, (iv + b) * self.u.count + iu + a)
      for k in 0..<=du {
        for l in 0..<=dv {
          wd[k * size + l] += w * bu[k][a] * bv[l][b]
        }
      }
    }
  }
  let w0 = wd[0]
  guard w0.is_finite() && w0 > 0.0 else {
    raise NotCovered("a patch whose weights vanish")
  }
  for b in 0..<high {
    for a in 0..<wide {
      let w = at(self.weights, (iv + b) * self.u.count + iu + a)
      let r = Array::make(size * size, 0.0)
      for total in 0..<=(du + dv) {
        for k in 0..<=du.min(total) {
          let l = total - k
          if l > dv {
            continue
          }
          let mut x = w * bu[k][a] * bv[l][b]
          for i in 0..<=k {
            for j in 0..<=l {
              if i == 0 && j == 0 {
                continue
              }
              x -= @nurbs.binomial(k, i) *
                @nurbs.binomial(l, j) *
                wd[i * size + j] *
                r[(k - i) * size + l - j]
            }
          }
          r[k * size + l] = x / w0
        }
      }
      let c = r[du * size + dv]
      guard c.is_finite() else {
        raise Broken("a patch's derivative is not finite")
      }
      out.push({ i: iu + a, j: iv + b, c, })
    }
  }
  out
}

///|
/// The sum a row is over the control points `net`.
fn FillBasis::apply(
  self : FillBasis,
  net : Array[@values.Vec3],
  row : Array[FillTerm],
) -> @values.Vec3 raise SurfacesError {
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  for t in row {
    let p = at(net, t.j * self.u.count + t.i)
    x += p.x * t.c
    y += p.y * t.c
    z += p.z * t.c
  }
  guard x.is_finite() && y.is_finite() && z.is_finite() else {
    raise Broken("a patch is not finite")
  }
  v3(x, y, z)
}

///|
/// The unit normal, `None` where the patch has none.
fn FillBasis::normal(
  self : FillBasis,
  net : Array[@values.Vec3],
  uv : @values.Vec2,
) -> @values.Vec3? raise SurfacesError {
  let a = self.apply(net, self.row(uv, (1, 0)))
  let b = self.apply(net, self.row(uv, (0, 1)))
  let n = a.cross(b)
  let l = n.len()
  if l > 1.0e-9 && l.is_finite() {
    Some(v3(n.x / l, n.y / l, n.z / l))
  } else {
    None
  }
}

///|
/// The `k`th derivative of `cos t x + sin t y` along the frame's axes.
fn turned_axis(frame : @brep.Frame, t : Double, k : Int32) -> @values.Vec3 {
  let c = @det.cos(t)
  let s = @det.sin(t)
  let (a, b) = match k % 4 {
    0 => (c, s)
    1 => (-s, c)
    2 => (-c, -s)
    _ => (s, -c)
  }
  frame.x_axis.scale(a) + frame.y_axis.scale(b)
}

///|
/// The exact partials `S^(i,j)`, `i + j <= order`, of a face's surface at `(u, v)`, at
/// `i (FILL_MAX_ORDER + 1) + j`.
fn fill_partials(
  surface : @brep.Surface,
  uv : @values.Vec2,
  order : Int32,
) -> Array[@values.Vec3] raise SurfacesError {
  let size = FILL_MAX_ORDER + 1
  let out = Array::make(size * size, v3(0.0, 0.0, 0.0))
  match surface {
    Plane(..) | PlaneThrough(..) => {
      let (p, a, b) = surface_at(surface, uv.x, uv.y)
      out[0] = p
      out[size] = a
      out[1] = b
    }
    Cylinder(frame~, ..) | Cone(frame~, ..) => {
      let (p, _, along) = surface_at(surface, uv.x, uv.y)
      let (r, slope) = match surface {
        Cylinder(radius~, ..) => (radius, 0.0)
        Cone(radius_at_origin~, half_angle~, ..) => {
          let slope = @det.sin(half_angle) / @det.cos(half_angle)
          (radius_at_origin + uv.y * slope, slope)
        }
        _ => (0.0, 0.0)
      }
      out[0] = p
      out[1] = along
      for k in 1..<=order {
        let d = turned_axis(frame, uv.x, k)
        out[k * size] = d.scale(r)
        out[k * size + 1] = d.scale(slope)
      }
    }
    Spline(..) | RationalSpline(..) => {
      let (basis, net) = fill_net(surface)
      for i in 0..<=order {
        for j in 0..<=(order - i) {
          out[i * size + j] = basis.apply(net, basis.row(uv, (i, j)))
        }
      }
    }
    _ =>
      raise NotCovered(
        "meeting a face on a surface of a kind not read here with g2 or more",
      )
  }
  out
}

///|
/// A spline surface as fixed weights and points.
fn fill_net(
  surface : @brep.Surface,
) -> (FillBasis, Array[@values.Vec3]) raise SurfacesError {
  let (u_knots, v_knots, rows) = match surface {
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(r => r.map(p => hp(p, 1.0))))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    _ => raise Broken("a surface that is no spline")
  }
  let cu = rows.length()
  let cv = at(rows, 0).length()
  let u = FillAxis::new(u_knots.length() - cu - 1, u_knots)
  let v = FillAxis::new(v_knots.length() - cv - 1, v_knots)
  let weights = []
  let net = []
  for j in 0..<cv {
    for i in 0..<cu {
      let h = at(at(rows, i), j)
      weights.push(h.w)
      net.push(plain(h))
    }
  }
  (FillBasis::new(u, v, weights), net)
}
