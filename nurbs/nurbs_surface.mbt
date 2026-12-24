// `solidcore-nurbs/src/spline.rs`, the rest of it: `NurbsSurface`; and
// `spline/parameter_line.rs`.

///|
/// A rational tensor-product B-spline (NURBS) surface. Control point `(i, j)` (i
/// along u, j along v) is `ctrl[j·count_u + i]`; the domain is `[knots_u[p],
/// knots_u[n]] × …`. Valid by construction.
#derive(Eq, Debug)
struct NurbsSurface {
  degree : (Int32, Int32)
  knots : (Array[Double], Array[Double])
  count : (Int32, Int32)
  ctrl : Array[@geom.HPoint]
}

///|
/// A surface from Cartesian points and positive weights (one per point, u
/// fastest).
pub fn NurbsSurface::new(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  points : ArrayView[@values.Vec3],
  weights : ArrayView[Double],
) -> NurbsSurface raise SplineError {
  NurbsSurface::from_homogeneous(
    degree,
    knots,
    weighted_points(points, weights),
  )
}

///|
/// A surface from homogeneous control points (u fastest).
pub fn NurbsSurface::from_homogeneous(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  ctrl : ArrayView[@geom.HPoint],
) -> NurbsSurface raise SplineError {
  fn controls(p : Int32, kn : ArrayView[Double]) -> Int32 raise SplineError {
    if p <= 0 || p > MAX_SPLINE_DEGREE {
      raise Unsupported("degree \{p} (1 to \{MAX_SPLINE_DEGREE})")
    }
    check_knots(kn)
    let n = kn.length() - p - 1
    if n <= p {
      raise Invalid("too few knots for the degree")
    }
    if !(kn[p] < kn[n]) {
      raise Invalid("the surface's domain is empty")
    }
    n
  }

  let nu = controls(degree.0, knots.0)
  let nv = controls(degree.1, knots.1)
  // (each below 2^14, so the product is exact)
  if nu * nv > MAX_SURFACE_POINTS {
    raise TooLarge("more than \{MAX_SURFACE_POINTS} control points")
  }
  if ctrl.length() != nu * nv {
    raise Invalid("\{ctrl.length()} control points, expected \{nu * nv}")
  }
  if ctrl.any(h => !h.is_finite() || !(h.w > 0.0)) {
    raise Invalid("control points must be finite with positive weights")
  }
  {
    degree,
    knots: (knots.0.to_owned(), knots.1.to_owned()),
    count: (nu, nv),
    ctrl: ctrl.to_owned(),
  }
}

///|
/// Point and first partial derivatives in the spline's own parameter domain.
pub fn NurbsSurface::derivs(
  self : NurbsSurface,
  uv : (Double, Double),
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  let (du, dv) = self.domain()
  let outside = (t : Double, d : (Double, Double)) => {
    !t.is_finite() || t < d.0 || t > d.1
  }
  if outside(uv.0, du) || outside(uv.1, dv) {
    return None
  }
  nurbs_derivs(self.degree, self.knots(), self.count, self.ctrl, uv)
}

///|
pub fn NurbsSurface::degree(self : NurbsSurface) -> (Int32, Int32) {
  self.degree
}

///|
pub fn NurbsSurface::knots(
  self : NurbsSurface,
) -> (ArrayView[Double], ArrayView[Double]) {
  (self.knots.0, self.knots.1)
}

///|
/// Control point counts along u and v.
pub fn NurbsSurface::count(self : NurbsSurface) -> (Int32, Int32) {
  self.count
}

///|
pub fn NurbsSurface::homogeneous(
  self : NurbsSurface,
) -> ArrayView[@geom.HPoint] {
  self.ctrl
}

///|
/// The control net.
pub fn NurbsSurface::net(self : NurbsSurface) -> Grid[@geom.HPoint] {
  Grid::checked(self.count, self.ctrl.copy())
}

///|
/// Control point `(i, j)`.
pub fn NurbsSurface::point(
  self : NurbsSurface,
  i : Int32,
  j : Int32,
) -> @geom.HPoint {
  self.ctrl.get(j * self.count.0 + i).unwrap_or(@geom.hpoint_zero)
}

///|
/// The largest distance of a control point from the first: the size of the whole
/// surface, also where its corners coincide or lie along one line (a tube's all
/// lie on its seam). Every point of the surface is within it of the first control
/// point, by the convex hull of the net.
pub fn NurbsSurface::reach(self : NurbsSurface) -> Double {
  let points = self.ctrl.filter_map(h => h.project())
  guard points is [first, .. rest] else { return 0.0 }
  rest.fold(init=0.0, (m, p) => m.fmax(p.dist(first)))
}

///|
/// The parameter domain `((u0, u1), (v0, v1))`.
pub fn NurbsSurface::domain(
  self : NurbsSurface,
) -> ((Double, Double), (Double, Double)) {
  (
    (self.knots.0[self.degree.0], self.knots.0[self.count.0]),
    (self.knots.1[self.degree.1], self.knots.1[self.count.1]),
  )
}

///|
/// The point at `(u, v)`, which must lie in the domain.
pub fn NurbsSurface::eval(
  self : NurbsSurface,
  u : Double,
  v : Double,
) -> @values.Vec3 raise SplineError {
  guard tensor_point(self.degree, self.knots(), self.count, self.ctrl, (u, v))
    is Some(p) else {
    raise Invalid(
      "the surface cannot be evaluated at (\{shown(u)}, \{shown(v)})",
    )
  }
  p
}

///|
/// An exact rational isoparametric curve segment. `dir` is its varying parameter;
/// the other parameter is fixed. The returned ends are clamped.
pub fn NurbsSurface::iso_curve_segment(
  self : NurbsSurface,
  dir : Dir,
  fixed : Double,
  range : (Double, Double),
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  let along = dir.pick(0, 1)
  let across = 1 - along
  let p = on(self.degree, across)
  let knots = on(self.knots, across)
  guard find_span(knots, p, on(self.count, across), fixed) is Some(span) else {
    raise Invalid("isocurve parameter is outside the surface")
  }
  let (low, high) = on(self.domain(), across)
  let fixed = fixed.held(low, high)
  let side = if fixed == high { Left } else { Right }
  let first = span - p
  let basis = Array::makei(p + 1, k => {
    let i = first + k
    local_basis_array(knots[i:i + p + 2], fixed, side, 0)[0]
  })
  let ctrl = Array::makei(on(self.count, along), i => {
    let mut point = @geom.hpoint_zero
    for j, weight in basis {
      let k = first + j
      let c = if along == 0 { self.point(i, k) } else { self.point(k, i) }
      point = point + c.scale(weight)
    }
    point
  })
  restrict_authored(on(self.degree, along), on(self.knots, along), ctrl, range)
}

///|
/// The lines of control points along `d`, one per index across it.
fn NurbsSurface::rows(
  self : NurbsSurface,
  d : Int32,
) -> Array[Array[@geom.HPoint]] {
  let len = on(self.count, d)
  Array::makei(on(self.count, 1 - d), line => {
    Array::makei(len, k => {
      if d == 0 {
        self.point(k, line)
      } else {
        self.point(line, k)
      }
    })
  })
}

///|
/// This surface with every line of control points along `d` remade by `f`, which
/// gives each its new knots (the same for every line) and points.
fn NurbsSurface::along(
  self : NurbsSurface,
  d : Int32,
  f : (Array[@geom.HPoint]) -> (Array[Double], Array[@geom.HPoint]) raise SplineError,
) -> NurbsSurface raise SplineError {
  let mut knots = []
  let rows = self
    .rows(d)
    .map(row => {
      let (k, r) = f(row)
      knots = k
      r
    })
  let width = match rows {
    [first, ..] => first.length()
    [] => 0
  }
  if rows.any(r => r.length() != width) {
    raise Invalid("incomplete restricted control row")
  }
  let ctrl = if d == 0 {
    rows.flatten()
  } else {
    let ctrl = []
    for j in 0..<width {
      for row in rows {
        ctrl.push(row[j])
      }
    }
    ctrl
  }
  let (ku, kv) = with_on(self.knots, d, knots)
  NurbsSurface::from_homogeneous(self.degree, (ku, kv), ctrl)
}

///|
/// The same surface with the knot `x` inserted once in direction `dir` (`S` = u).
pub fn NurbsSurface::insert_knot(
  self : NurbsSurface,
  dir : Dir,
  x : Double,
) -> NurbsSurface raise SplineError {
  let d = dir.pick(0, 1)
  let p = on(self.degree, d)
  let knots = on(self.knots, d)
  self.along(d, row => insert_knot(p, knots, row, x))
}

///|
/// Restrict a tensor rectangle to a unit chart. Its corners are ordered origin, U
/// end, opposite, V end, allowing axis swaps and reversals. Knot insertion in
/// homogeneous coordinates preserves the rational skin.
pub fn NurbsSurface::restricted_chart(
  self : NurbsSurface,
  corners : (
    (Double, Double),
    (Double, Double),
    (Double, Double),
    (Double, Double),
  ),
) -> NurbsSurface raise SplineError {
  let (origin, u, opposite, v) = corners
  let varying = if u.0 == origin.0 { 1 } else { 0 }
  let other = 1 - varying
  let finite = (c : (Double, Double)) => c.0.is_finite() && c.1.is_finite()
  if !(finite(origin) && finite(u) && finite(opposite) && finite(v)) ||
    on(u, varying) == on(origin, varying) ||
    on(u, other) != on(origin, other) ||
    on(v, varying) != on(origin, varying) ||
    on(v, other) == on(origin, other) ||
    on(opposite, varying) != on(u, varying) ||
    on(opposite, other) != on(v, other) {
    raise Invalid("tensor restriction needs four ordered rectangle corners")
  }
  let ranges = (
    (origin.0.fmin(opposite.0), origin.0.fmax(opposite.0)),
    (origin.1.fmin(opposite.1), origin.1.fmax(opposite.1)),
  )
  let mut surface = self
  for axis in 0..<2 {
    let p = on(surface.degree, axis)
    let knots = on(surface.knots, axis)
    let range = on(ranges, axis)
    let lines = on(surface.count, 1 - axis)
    surface = surface.along(axis, row => {
      let (k, r) = restrict_authored(p, knots, row, range)
      // (at most 2^14 lines of at most 2^14)
      if lines * r.length() > MAX_SURFACE_POINTS {
        raise TooLarge("restricted tensor control budget exceeded")
      }
      (k, r)
    })
  }
  let whole = surface
  let axes = (varying, other)
  let reversed = (
    on(u, varying) < on(origin, varying),
    on(v, other) < on(origin, other),
  )
  let degree = (on(whole.degree, varying), on(whole.degree, other))
  let count = (on(whole.count, varying), on(whole.count, other))
  let unit = (d : Int32) => {
    let axis = on(axes, d)
    let (low, high) = on(ranges, axis)
    let length = high - low
    if on(reversed, d) {
      on(whole.knots, axis).rev().map(k => (high - k) / length)
    } else {
      on(whole.knots, axis).map(k => (k - low) / length)
    }
  }
  let ctrl = []
  for j in 0..<count.1 {
    for i in 0..<count.0 {
      let a = if reversed.0 { count.0 - 1 - i } else { i }
      let b = if reversed.1 { count.1 - 1 - j } else { j }
      ctrl.push(
        if varying == 0 {
          whole.point(a, b)
        } else {
          whole.point(b, a)
        },
      )
    }
  }
  NurbsSurface::from_homogeneous(degree, (unit(0), unit(1)), ctrl)
}

///|
/// The same surface on the same domain with clamped knot vectors (`p + 1` equal
/// knots at each end, so the boundary curves are given by the boundary rows of
/// control points): each row of control points clamped in turn (`clamp_row`).
pub fn NurbsSurface::clamped(
  self : NurbsSurface,
) -> NurbsSurface raise SplineError {
  let mut s = self
  for d in 0..<2 {
    let p = on(s.degree, d)
    let knots = on(s.knots, d)
    s = s.along(d, row => clamp_row(p, knots, row))
  }
  s
}

///|
/// `restrict_row`, every refusal of it `Invalid` with its words.
fn restrict_authored(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  range : (Double, Double),
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  restrict_row(p, knots, ctrl, range) catch {
    e => raise Invalid(e.message())
  }
}

///|
/// Exact rational curve `S(a + t·(b - a))`, with knot cuts represented as Bézier
/// pieces.
pub fn NurbsSurface::parameter_line(
  self : NurbsSurface,
  a : (Double, Double),
  b : (Double, Double),
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  self.parameter_line_bounded(a, b, Ref(0x7fff_ffff_ffff_ffffL))
}

///|
/// Charge the shared knot-scan, crossing and tensor-product work budget.
pub fn NurbsSurface::parameter_line_bounded(
  self : NurbsSurface,
  a : (Double, Double),
  b : (Double, Double),
  remaining : Ref[Int64],
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  extract_parameter_line(
    self.degree,
    self.knots(),
    self.count,
    self.ctrl,
    a,
    b,
    remaining,
  )
}
