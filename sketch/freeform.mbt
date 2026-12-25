// Ellipses, conics and splines with the unknowns at trial values. Ported from
// the free-form parts of `State` and from `touch_gap` and
// `point_on_bspline_gradient` in `crates/sketch/src/solver.rs`, and from
// `add_curve` and `smooth_ends` in `crates/sketch/src/model.rs`.
//
// Not ported: `spline_memo`, which keeps the shape of a spline between
// evaluations and changes no result.

///|
/// Add a curve over points the sketch holds; its index.
pub fn Sketch::add_curve(
  self : Sketch,
  kind : CurveKind,
  id? : String,
) -> Int32 raise SketchError {
  let (prefix, kind) = self.checked_curve(kind)
  let id = self.curve_id(id, prefix)
  self.push_curve(id, kind)
}

///|
/// A curve that the sketch can take, with the letter its ids start with; raises for one that
/// is no curve.
fn Sketch::checked_curve(
  self : Sketch,
  kind : CurveKind,
) -> (String, CurveKind) raise SketchError {
  if kind.point_ids().any(p => p < 0 || p >= self.points.length()) {
    raise Invalid("curve point out of range")
  }
  match kind {
    Line(..) => ("l", kind)
    Circle(r~, ..) => {
      if !radius_in_range(r) {
        raise Invalid("radius \{r}")
      }
      ("c", kind)
    }
    Arc(..) => ("a", kind)
    Ellipse(c~, m~, r~) => {
      if m == c || !radius_in_range(r) {
        raise Invalid("degenerate ellipse")
      }
      ("e", kind)
    }
    Spline(pts~, control~, degree~, periodic~, nurbs~, handles~) => {
      if nurbs is Some(own) {
        if !control || periodic {
          raise Invalid("only an open control spline has its own knots")
        }
        own.check(pts.length(), degree)
      }
      if pts.length() < 2 ||
        pts.length() > MAX_SPLINE_POINTS ||
        degree < 1 ||
        degree > @values.MAX_BEZIER_DEGREE {
        raise Invalid("a spline needs 2 to 500 points and degree 1 to 9")
      }
      if periodic && control {
        validate_closed_control(pts.length(), degree)
      } else if periodic {
        if degree != 3 {
          raise Invalid("periodic mode requires a cubic fit spline")
        }
        periodic_beziers(self.places(pts)) |> ignore
      }
      if !handles.is_empty() {
        let expected = pts.length() - (if periodic { 1 } else { 0 })
        if control || handles.length() != expected || !own_handles(pts, handles) {
          raise Invalid("invalid spline tangent handles")
        }
        fit_beziers_with_handles(
          self.places(pts),
          self.places(handles),
          periodic,
        )
        |> ignore
      }
      (
        "s",
        Spline(
          pts=pts.copy(),
          control~,
          degree~,
          periodic~,
          nurbs~,
          handles=handles.copy(),
        ),
      )
    }
    Conic(rho~, ..) => {
      if !(rho > 1.0e-6 && rho < 1.0 - 1.0e-6) {
        raise Invalid("rho must be between 0 and 1")
      }
      ("n", kind)
    }
  }
}

///|
fn Sketch::places(
  self : Sketch,
  points : Array[Int32],
) -> Array[@values.Vec2] raise SketchError {
  points.map(i => {
    match self.point(i) {
      Some(p) => p
      None => raise SketchError::Invalid("missing spline point")
    }
  })
}

///|
/// Is each handle a point of its own.
fn own_handles(pts : Array[Int32], handles : Array[Int32]) -> Bool {
  let seen = Map([])
  for p in pts {
    seen[p] = ()
  }
  for h in handles {
    if seen.contains(h) {
      return false
    }
    seen[h] = ()
  }
  true
}

///|
/// The ends at which two different open curves meet: one point, two that are
/// coincident, or two at one place.
pub fn Sketch::smooth_ends(
  self : Sketch,
  a : Int32,
  b : Int32,
) -> (Int32, Int32)? {
  guard a != b &&
    self.curves.get(a) is Some(ca) &&
    self.curves.get(b) is Some(cb) &&
    ca.kind.ends() is Some((a0, a1)) &&
    cb.kind.ends() is Some((b0, b1)) else {
    return None
  }
  let pairs = [(a0, b0), (a0, b1), (a1, b0), (a1, b1)]
  for pair in pairs {
    if pair.0 == pair.1 {
      return Some(pair)
    }
  }
  for pair in pairs {
    let (pa, pb) = pair
    let linked = self.constraints.any(c => {
      c.kind is Coincident(p~, q~) &&
      ((p == pa && q == pb) || (p == pb && q == pa))
    })
    if linked {
      return Some(pair)
    }
  }
  for pair in pairs {
    if (self.point(pair.0), self.point(pair.1)) is (Some(p), Some(q)) &&
      p.dist(q) < 1.0e-6 {
      return Some(pair)
    }
  }
  None
}

///|
/// The exact pieces of a curve from its start, in the way it runs: a circle from
/// the right and an ellipse from the end of its major axis, counter-clockwise.
pub fn Sketch::exact_pieces(self : Sketch, ci : Int32) -> Array[@values.Seg2] {
  self.at_rest().segs(ci)
}

///|
/// Points along a free-form curve; none for the other kinds.
pub fn Sketch::polyline(self : Sketch, ci : Int32) -> Array[@values.Vec2] {
  self.at_rest().poly(ci)
}

///|
fn Sketch::is_freeform(self : Sketch, c : Int32) -> Bool {
  match self.curves.get(c) {
    Some(c) => c.kind.is_freeform()
    None => false
  }
}

///|
/// The radius of a circle or arc, or the minor radius of an ellipse.
fn State::radius_of(self : State, c : Int32) -> Double {
  match self.sk.curves.get(c) {
    Some({ kind: Ellipse(r~, ..), .. }) => {
      let v = self.lay.radius_var(c)
      if v >= 0 {
        self.x[v]
      } else {
        r
      }
    }
    _ => self.round(c).1
  }
}

///|
/// The major and minor radii of an ellipse.
fn State::ellipse_axes(self : State, c : Int32) -> (Double, Double)? {
  match self.sk.curves.get(c) {
    Some({ kind: Ellipse(c=centre, m~, ..), .. }) =>
      Some((self.p(centre).dist(self.p(m)), self.radius_of(c)))
    _ => None
  }
}

///|
fn State::poly(self : State, c : Int32) -> Array[@values.Vec2] {
  guard self.sk.curves.get(c) is Some(curve) else { return [] }
  match curve.kind {
    Ellipse(c=centre, m~, ..) =>
      ellipse_polyline(self.p(centre), self.p(m), self.radius_of(c))
    Spline(..) => self.spline(c).map(s => s.polyline()).unwrap_or([])
    Conic(a~, b~, apex~, rho~) =>
      conic_polyline(self.p(a), self.p(apex), self.p(b), rho)
    _ => []
  }
}

///|
/// The exact pieces of a curve of any kind, from its start.
fn State::segs(self : State, c : Int32) -> Array[@values.Seg2] {
  guard self.sk.curves.get(c) is Some(curve) else { return [] }
  match curve.kind {
    Line(a~, b~) => [Line(a=self.p(a), b=self.p(b))]
    Circle(..) => {
      let (center, radius) = self.round(c)
      [Arc(center~, radius~, start=0.0, sweep=@values.TAU)]
    }
    Arc(c=centre, a~, ..) => {
      let (center, radius) = self.round(c)
      let start = (self.p(a) - self.p(centre)).angle()
      let sweep = self.arc_sweep(c).abs()
      let sweep = if sweep <= 1.0e-12 { @values.TAU } else { sweep }
      [Arc(center~, radius~, start~, sweep~)]
    }
    Ellipse(c=centre, m~, ..) => {
      let center = self.p(centre)
      let u = self.p(m) - center
      let v = u
        .perp()
        .normalized()
        .unwrap_or(@values.vec2_zero)
        .scale(self.radius_of(c))
      let corner = [u, v, -u, -v, u]
      Array::makei(4, i => {
        let (x, y) = (corner[i], corner[i + 1])
        Conic(a=center + x, apex=center + x + y, b=center + y, w=0.5.sqrt())
      })
    }
    Spline(..) => self.spline(c).map(s => s.segs()).unwrap_or([])
    Conic(a~, b~, apex~, rho~) =>
      [Conic(a=self.p(a), apex=self.p(apex), b=self.p(b), w=conic_weight(rho))]
  }
}

///|
/// The signed distance from a free-form curve, exactly: along the chords of its
/// polyline, a point on the curve would be off it.
fn State::freeform_dist(self : State, c : Int32, q : @values.Vec2) -> Double {
  guard self.sk.curves.get(c) is Some(curve) else { return 0.0 }
  match curve.kind {
    Ellipse(c=centre, m~, ..) => {
      let center = self.p(centre)
      let u = self.p(m) - center
      let a = u.len()
      let r = self.radius_of(c)
      if a <= 1.0e-12 || r <= 1.0e-12 {
        return q.dist(center)
      }
      let delta = q - center
      let x = delta.dot(u) / (a * a)
      let y = delta.cross(u) / (a * r)
      return (@det.hypot(x, y) - 1.0) * fmin(a, r)
    }
    Spline(..) => {
      guard self.spline(c) is Some(s) && s.p.length() >= 2 else {
        return match self.spline(c) {
          Some({ p: [p], .. }) => q.dist(p)
          _ => q.dist(@values.vec2_zero)
        }
      }
      // The chords of a general weighted spline would pull a point off it.
      if s.is_general() {
        guard s.rational_closest(q) is Some((at, along)) else {
          return @double.infinity
        }
        let delta = q - at
        return if along.cross(delta) >= 0.0 {
          delta.len()
        } else {
          -delta.len()
        }
      }
      if s.closest(q) is Some(hit) {
        return hit.signed_dist
      }
    }
    _ => ()
  }
  let segs = self.segs(c)
  let order = segs.mapi((i, seg) => (seg_ctrl_aabb_dist2(seg, q), i))
  order.sort_by((a, b) => {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else {
      a.1.compare(b.1)
    }
  })
  let mut best = @double.infinity
  let mut signed = @double.infinity
  let mut at = segs.length()
  for entry in order {
    let (lb2, i) = entry
    if @values.is_finite(best) {
      let tol = best + 1.0e-12 * (1.0 + best)
      if lb2 > tol * tol {
        break
      }
    }
    let seg = segs[i]
    let t = seg.closest_param(q)
    let delta = q - seg.point_at(t)
    let d = delta.len()
    if d < best || (d == best && i < at) {
      best = d
      signed = if seg.derivative(t).cross(delta) >= 0.0 { d } else { -d }
      at = i
    }
  }
  if @values.is_finite(best) {
    signed
  } else {
    polyline_signed_dist(self.poly(c), q)
  }
}

///|
/// The curvature vector of a curve at its point `p`, towards the centre.
fn State::curvature_at(self : State, c : Int32, p : Int32) -> @values.Vec2 {
  guard self.sk.curves.get(c) is Some(curve) else { return @values.vec2_zero }
  match curve.kind {
    Line(..) | Ellipse(..) => @values.vec2_zero
    Circle(..) | Arc(..) => {
      let (cc, r) = self.round(c)
      (cc - self.p(p)).over(fmax(r * r, 1.0e-24))
    }
    Spline(pts~, ..) =>
      match self.spline(c) {
        Some(s) => end_curvature(t => s.point(t), at_last_point(pts, p))
        None => @values.vec2_zero
      }
    Conic(a~, b~, apex~, rho~) => {
      let (pa, pb, px) = (self.p(a), self.p(b), self.p(apex))
      end_curvature(t => conic_point(pa, px, pb, rho, t), p == b)
    }
  }
}

///|
fn at_last_point(pts : Array[Int32], p : Int32) -> Bool {
  pts is [first, .., last] && last == p && first != p
}

///|
/// The way a curve runs where it is nearest `q`, of any length.
fn State::direction_nearest(
  self : State,
  c : Int32,
  q : @values.Vec2,
) -> @values.Vec2? {
  if self.spline(c) is Some(s) && s.is_general() {
    return s.rational_closest(q).map(hit => hit.1)
  }
  let mut best : (Double, @values.Vec2)? = None
  for seg in self.segs(c) {
    let t = seg.closest_param(q)
    let d = q.dist(seg.point_at(t))
    if best is None || (best is Some((b, _)) && d < b) {
      best = Some((d, seg.derivative(t)))
    }
  }
  best.map(b => b.1)
}

///|
/// The unit tangent of a curve at the point `p`: at an end of an open free-form
/// curve that is its own, else where the curve is nearest.
fn State::tangent_at(self : State, c : Int32, p : Int32) -> @values.Vec2? {
  guard self.sk.curves.get(c) is Some(curve) else { return None }
  let own_end = curve.kind.ends() is Some((s, e)) && (p == s || p == e)
  match curve.kind {
    Line(a~, b~) => (self.p(b) - self.p(a)).normalized()
    Circle(..) | Arc(..) => (self.p(p) - self.round(c).0).perp().normalized()
    Spline(pts~, ..) if own_end =>
      match self.spline(c) {
        Some(s) => s.end_tangent(at_last_point(pts, p))
        None => None
      }
    Conic(a~, b~, apex~, ..) if own_end =>
      if p == a {
        (self.p(apex) - self.p(a)).normalized()
      } else {
        (self.p(b) - self.p(apex)).normalized()
      }
    _ =>
      match self.direction_nearest(c, self.p(p)) {
        Some(d) => d.normalized()
        None => None
      }
  }
}

///|
/// What a tangency brings to zero, from the signed gaps between one curve's
/// samples and the other curve: the extremum of the gap nearest zero, refined by
/// a parabola. Where the curves cross the gap is zero too, but is no extremum.
/// The ends of an open curve count as extrema.
fn touch_gap(gaps : Array[Double], closed : Bool) -> Double {
  let n = gaps.length()
  let mut best = @double.infinity
  let mut found = false
  fn offer(v : Double) {
    if !found || v.abs() < best.abs() {
      best = v
      found = true
    }
  }

  for i, g in gaps {
    if !closed && (i == 0 || i == n - 1) {
      continue
    }
    let (p, q) = (gaps[(i + n - 1) % n], gaps[(i + 1) % n])
    if !((g >= p && g >= q) || (g <= p && g <= q)) {
      continue
    }
    let bend = p - 2.0 * g + q
    let v = if bend.abs() > 1.0e-15 {
      g - (q - p) * (q - p) / (8.0 * bend)
    } else {
      g
    }
    offer(if @values.is_finite(v) { v } else { g })
  }
  if !closed && gaps is [first, ..] {
    offer(first)
    offer(gaps[n - 1])
  }
  if found {
    best
  } else {
    0.0
  }
}

///|
/// The touch of two curves, one of them free-form, that share no point.
fn State::freeform_touch(self : State, a : Int32, b : Int32) -> Double {
  let (f, o) = if self.sk.is_freeform(a) { (a, b) } else { (b, a) }
  let poly = self.poly(f)
  let closed = poly is [first, _, .., last] && first.dist(last) < 1.0e-9
  if closed {
    poly.pop() |> ignore
  }
  let gaps = if self.sk.is_line(o) {
    let (p0, p1) = self.line(o)
    poly.map(q => line_dist(q, p0, p1))
  } else if self.sk.is_freeform(o) {
    let other = self.poly(o)
    poly.map(q => polyline_signed_dist(other, q))
  } else {
    let (cc, r) = self.round(o)
    poly.map(q => q.dist(cc) - r)
  }
  let d = touch_gap(gaps, closed)
  if @values.is_finite(d) {
    d
  } else {
    0.0
  }
}

///|
/// The residuals of a tangency and equal curvature where two curves meet. The
/// curvatures differ across the tangent only, once it is shared; without a
/// tangent both components are asked for.
fn State::smooth_residuals(
  self : State,
  a : Int32,
  b : Int32,
  out : Array[Double],
) -> Unit {
  guard self.sk.smooth_ends(a, b) is Some((pa, pb)) else {
    out.push(0.0)
    out.push(0.0)
    return
  }
  let k = self.curvature_at(a, pa) - self.curvature_at(b, pb)
  let (turn, t) = match (self.tangent_at(a, pa), self.tangent_at(b, pb)) {
    (Some(u), Some(v)) => (u.cross(v) * 10.0, u)
    (Some(t), None) | (None, Some(t)) => (0.0, t)
    (None, None) => {
      out.push(k.x * 100.0)
      out.push(k.y * 100.0)
      return
    }
  }
  out.push(turn)
  out.push(k.dot(t.perp()) * 100.0)
}

///|
/// The exact derivatives of a point held on a control spline, by unknown, where
/// its nearest place is inside the curve and the only one.
fn State::bspline_gradient(self : State, b : Block) -> Array[(Int32, Double)]? {
  guard b is User(_, PointOnCurve(p~, c~)) &&
    self.sk.curves.get(c) is Some({ kind: Spline(pts~, control=true, ..), .. }) &&
    self.spline(c) is Some(s) &&
    s.closest(self.p(p)) is Some(hit) &&
    hit.analytic_grad_ok else {
    return None
  }
  let grad : Array[(Int32, Double)] = []
  fn add(v : Int32, d : Double) {
    if d == 0.0 {
      return
    }
    for i, entry in grad {
      if entry.0 == v {
        grad[i] = (v, entry.1 + d)
        return
      }
    }
    grad.push((v, d))
  }

  fn point(p : Int32, share : Double) {
    let v = self.lay.var_of(p)
    if v >= 0 {
      add(v, share * hit.normal.x)
      add(v + 1, share * hit.normal.y)
    }
  }

  point(p, 1.0)
  for r, i in hit.cp_indices {
    point(pts[i], -hit.basis[r])
  }
  Some(grad)
}
