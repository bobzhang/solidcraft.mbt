// The spline surfaces of `solidcore-hlr/src/hlr/surface.rs`: a patch with a sample grid that seeds
// Newton iterations, and the quadric, torus or revolution it may be.

///|
priv struct Patch {
  s : Net
  dom : (Pair, Pair)
  g : Int32
  /// `(g+1)²` samples, u fastest.
  grid : Array[Vec3]
}

///|
fn Patch::new(
  u : Array[Double],
  v : Array[Double],
  rows : Array[Array[HPoint]],
) -> Patch raise HlrError {
  guard Net::new(u, v, rows) is Some(s) else {
    raise Unsupported("spline surface")
  }
  let g = (4 * s.count.0.max(s.count.1)).max(16).min(64)
  let grid = []
  let patch = { s, dom: s.domain(), g, grid, }
  for j in 0..<(g + 1) {
    for i in 0..<(g + 1) {
      let p = patch.point(patch.grid_uv(i, j))
      if !p.is_finite() {
        raise Unsupported("spline surface evaluation")
      }
      grid.push(p)
    }
  }
  patch
}

///|
fn between(d : Pair, f : Double) -> Double {
  d.0 + (d.1 - d.0) * f
}

///|
fn Patch::grid_uv(self : Patch, i : Int32, j : Int32) -> Pair {
  let f = (d : Pair, x : Int32) => {
    d.0 + (d.1 - d.0) * x.to_double() / self.g.to_double()
  }
  (f(self.dom.0, i), f(self.dom.1, j))
}

///|
fn Patch::clamp(self : Patch, uv : Pair) -> Pair {
  (
    clamp_to(uv.0, self.dom.0.0, self.dom.0.1),
    clamp_to(uv.1, self.dom.1.0, self.dom.1.1),
  )
}

///|
fn Patch::point(self : Patch, uv : Pair) -> Vec3 {
  let (u, v) = self.clamp(uv)
  match self.s.eval(u, v) {
    Some(p) => p
    None =>
      vec3(@double.not_a_number, @double.not_a_number, @double.not_a_number)
  }
}

///|
fn Patch::partials(self : Patch, uv : Pair) -> (Vec3, Vec3) {
  let fd = (k : Int32) => {
    let (d0, d1) = pick(self.dom, k)
    let h = (d1 - d0) * 1.0e-6
    let x = pick(uv, k)
    let a = (x - h).fmax(d0)
    let b = (x + h).fmin(d1)
    if b - a <= 0.0 {
      vec3_zero
    } else {
      (self.point(with_entry(uv, k, b)) - self.point(with_entry(uv, k, a))).over(
        b - a,
      )
    }
  }
  (fd(0), fd(1))
}

///|
fn Patch::inverse(self : Patch, p : Vec3, hint : Pair?) -> Pair? {
  let mut uv = match hint {
    Some(h) => self.clamp(h)
    None => {
      let mut best = 0
      let mut near = MAX
      for k, q in self.grid {
        let d = q.dist(p)
        if d < near {
          best = k
          near = d
        }
      }
      self.grid_uv(best % (self.g + 1), best / (self.g + 1))
    }
  }
  for _ in 0..<40 {
    let (su, sv) = self.partials(uv)
    let r = self.point(uv) - p
    let a = su.dot(su)
    let b = su.dot(sv)
    let c = sv.dot(sv)
    let det = a * c - b * b
    if det.abs() <= 1.0e-300 {
      break
    }
    let gu = su.dot(r)
    let gv = sv.dot(r)
    let du = (gu * c - gv * b) / det
    let dv = (gv * a - gu * b) / det
    let next = self.clamp((uv.0 - du, uv.1 - dv))
    let moved = (next.0 - uv.0).abs() + (next.1 - uv.1).abs()
    uv = next
    if moved <= 1.0e-15 * (1.0 + uv.0.abs() + uv.1.abs()) {
      break
    }
  }
  if uv.0.is_finite() && uv.1.is_finite() {
    Some(uv)
  } else {
    None
  }
}

///|
fn Patch::ray(
  self : Patch,
  p0 : Vec3,
  d : Vec3,
  range : Pair,
  out : Array[Hit],
) -> Unit {
  let ep = perp(d)
  let eq = d.cross(ep)
  let q2 = (p : Vec3) => ((p - p0).dot(ep), (p - p0).dot(eq))
  let g = self.g
  let start = out.length()
  let proj = self.grid.map(q2)
  for j in 0..<g {
    for i in 0..<g {
      let k = j * (g + 1) + i
      let (x0, y0) = proj[k]
      let (x1, y1) = proj[k + 1]
      let (x2, y2) = proj[k + g + 1]
      let (x3, y3) = proj[k + g + 2]
      let lx = x0.fmin(x1).fmin(x2).fmin(x3)
      let hx = x0.fmax(x1).fmax(x2).fmax(x3)
      let ly = y0.fmin(y1).fmin(y2).fmin(y3)
      let hy = y0.fmax(y1).fmax(y2).fmax(y3)
      let pad = 0.25 * (hx - lx).fmax(hy - ly)
      if lx - pad > 0.0 || hx + pad < 0.0 || ly - pad > 0.0 || hy + pad < 0.0 {
        continue
      }
      let a = self.grid_uv(i, j)
      let b = self.grid_uv(i + 1, j + 1)
      let mut uv = (0.5 * (a.0 + b.0), 0.5 * (a.1 + b.1))
      let mut ok = false
      for _ in 0..<40 {
        let f = q2(self.point(uv))
        let (su, sv) = self.partials(uv)
        let j11 = su.dot(ep)
        let j12 = sv.dot(ep)
        let j21 = su.dot(eq)
        let j22 = sv.dot(eq)
        let det = j11 * j22 - j12 * j21
        if det.abs() <= 1.0e-300 {
          break
        }
        let du = (f.0 * j22 - f.1 * j12) / det
        let dv = (f.1 * j11 - f.0 * j21) / det
        uv = self.clamp((uv.0 - du, uv.1 - dv))
        if du.abs() + dv.abs() <= 1.0e-14 * (1.0 + uv.0.abs() + uv.1.abs()) {
          let r = q2(self.point(uv))
          ok = r.0.abs() + r.1.abs() <= 1.0e-9 * (1.0 + self.size_hint())
          break
        }
      }
      // Keep roots inside this cell (with slack) so neighbouring cells don't repeat them.
      let su = (b.0 - a.0) * 1.0e-6
      let sv = (b.1 - a.1) * 1.0e-6
      if !ok ||
        uv.0 < a.0 - su ||
        uv.0 > b.0 + su ||
        uv.1 < a.1 - sv ||
        uv.1 > b.1 + sv {
        continue
      }
      let lam = (self.point(uv) - p0).dot(d)
      if lam >= range.0 &&
        lam <= range.1 &&
        !out[start:].any(h => (h.lam - lam).abs() <= 1.0e-9 * (1.0 + lam)) {
        let (su, sv) = self.partials(uv)
        let grazing = match su.cross(sv).normalized() {
          Some(n) => n.dot(d).abs() < 1.0e-6
          None => true
        }
        out.push({ lam, uv, grazing, })
      }
    }
  }
}

///|
fn Patch::size_hint(self : Patch) -> Double {
  self.grid[0].dist(self.grid[self.grid.length() - 1])
}

///|
/// The recognised form, checked over the whole patch: on each knot span the implicit equation of a
/// surface of degree d, multiplied out by the weight, is a polynomial of degree d p by d q in the
/// span's parameters, so it is zero everywhere when zero at d p + 1 by d q + 1 points. It is checked at
/// d p + 3 by d q + 3 Chebyshev points of every span and the span's corners. A cone also needs a signed
/// height bound, since its implicit equation vanishes on both sides of its tip.
fn Patch::analytic(self : Patch, tol : Double) -> AnalyticSurface {
  let an = self.candidate(tol)
  if an is (Other | Plane) {
    return an
  }
  let size = match hull_box(self.s.ctrl) {
    Some((lo, hi)) => (hi - lo).len().fmax(1.0e-9)
    None => 1.0
  }
  let degree = if an is Torus(..) { 4 } else { 2 }
  let spans = (knots : Array[Double], dom : Pair) => {
    let cuts = knots.filter(x => x > dom.0 && x < dom.1)
    cuts.push(dom.0)
    cuts.push(dom.1)
    sorted_distinct(cuts)
  }
  let nodes = (deg : Int32, cuts : Array[Double]) => {
    let n = degree * deg + 3
    let out = []
    for i in 0..<(cuts.length() - 1) {
      let s0 = cuts[i]
      let s1 = cuts[i + 1]
      let mid = 0.5 * (s0 + s1)
      let half = 0.5 * (s1 - s0)
      out.push(s0)
      out.push(s1)
      for k in 0..<n {
        out.push(
          mid +
          half * @det.cos(PI * (2 * k + 1).to_double() / (2 * n).to_double()),
        )
      }
    }
    out
  }
  // As for circles (`as_circle`): the largest distance at the points, times the tensor Lebesgue constant
  // (below 16) and the weights' spread to the power d, bounds the distance anywhere on the patch.
  let mut w_min = MAX
  let mut w_max = -MAX
  for h in self.s.ctrl {
    w_min = w_min.fmin(h.w)
    w_max = w_max.fmax(h.w)
  }
  if !(w_min > 0.0 && w_max.is_finite()) {
    return Other
  }
  let us = nodes(self.s.degree.0, spans(self.s.knots.0, self.dom.0))
  let vs = nodes(self.s.degree.1, spans(self.s.knots.1, self.dom.1))
  let mut far = 0.0
  for v in vs {
    for u in us {
      far = far.fmax(an.distance(self.point((u, v))))
    }
  }
  let bound = 16.0 * @det.powi(w_max / w_min, degree) * far
  if !(bound <= tol * size) {
    return Other
  }
  match an {
    // A sphere so large that rounding in a point's distance from it (a few ulps of `r`) passes the
    // tolerance tells nothing: four nearly coplanar grid points give one, and every point then lies
    // "on" it.
    Sphere(r~, ..) => if !(64.0 * EPSILON * r <= tol * size) { return Other }
    // Reflecting a point of negative height onto the opening side moves it twice its depth. Charge that
    // distance to the remaining fit tolerance.
    Cone(apex~, a~, ..) =>
      if !self.s.above_plane(apex, a, 0.5 * (tol * size - bound)) {
        return Other
      }
    _ => ()
  }
  an
}

///|
/// The circle of a row of the net, or the point it is.
priv enum Ring {
  Pole(Vec3)
  Circle(Vec3, Vec3, C3)
}

///|
/// What a row of control points on `knots` is: a point, a circle, or neither.
fn ring_of(
  row : Array[HPoint],
  knots : Array[Double],
  tol : Double,
  size : Double,
) -> Ring? {
  let cart = row.map(h => h.xyz().over(h.w))
  guard cart.get(0) is Some(first) else { return None }
  if cart.all(p => p.dist(first) <= tol * size) {
    return Some(Pole(first))
  }
  let curve = spline(knots, row) catch { _ => return None }
  match as_circle(curve, tol) {
    Some((o, n, _)) => Some(Circle(o, n, curve))
    None => None
  }
}

///|
/// The patch as a surface of revolution, when it is one: each row of its control net one way (a row across
/// the profile's direction) the net of a circle about one axis, as a revolve makes it (rows of rational
/// arcs, a row on the axis where the profile meets it). Its profile is then the patch's boundary at the
/// start of the turning direction, read exactly from the net, and its silhouettes are traced along that
/// profile (`Rev::silhouette`) rather than on a grid, which misses one that runs along the seam or along a
/// grid line. Every grid point must lie on the revolution to `tol` of the patch's size.
fn Patch::revolution(self : Patch, tol : Double) -> Rev? {
  guard hull_box(self.s.ctrl) is Some((lo, hi)) else { return None }
  let size = (hi - lo).len().fmax(1.0e-9)
  let (nu, nv) = self.s.count
  for k in 0..<2 {
    // The boundary at the start of the turning direction is a curve of the net only where the knots are
    // clamped there.
    let kk = pick(self.s.knots, k)
    let pk = pick(self.s.degree, k)
    if (0).until(pk + 1).any(i => kk[i] != kk[0]) {
      continue
    }
    let at = (t : Int32, m : Int32) => {
      if k == 0 {
        self.s.ctrl[m * nu + t]
      } else {
        self.s.ctrl[t * nu + m]
      }
    }
    let (nk, nm) = if k == 0 { (nu, nv) } else { (nv, nu) }
    let rows = Array::makei(nm, m => Array::makei(nk, t => at(t, m)))
    // Every row a circle about one axis, or a point (a pole) on it.
    let mut axis : (Vec3, Vec3, C3)? = None
    let poles = []
    let mut ok = true
    for r in rows {
      match ring_of(r, kk, tol, size) {
        Some(Pole(p)) => poles.push(p)
        Some(Circle(o, n, curve)) =>
          match axis {
            None => axis = Some((o, n, curve))
            Some((o0, a0, _)) =>
              if n.cross(a0).len() > 1.0e-9 ||
                radius_height(o, o0, a0).0 > tol * size {
                ok = false
              }
          }
        None => ok = false
      }
      if !ok {
        break
      }
    }
    guard axis is Some((o, a, circle)) && ok else { continue }
    if poles.any(p => radius_height(p, o, a).0 > tol * size) {
      continue
    }
    // Every row the same turn of its start: one angular basis for the whole net, so the patch is the
    // profile turned, between the grid points too.
    guard one_turn(rows, kk, o, a) is Some(axis_slack) else { continue }
    // The profile: the boundary at the start of the turn, exactly.
    let profile = spline(pick(self.s.knots, 1 - k), rows.map(r => r[0])) catch {
      _ => return None
    }
    // The angle, from the start of a circle row: turning about +a, unwrapped.
    let (t0, t1) = circle.domain()
    let start = circle.at(t0) - o
    guard (start - a.scale(start.dot(a))).normalized() is Some(e1) else {
      return None
    }
    let angle = (p : Vec3, a : Vec3) => {
      let w = p - o
      @det.atan2(w.dot(a.cross(e1)), w.dot(e1))
    }
    let a = if angle(circle.at(t0 + (t1 - t0) / 64.0), a) < 0.0 {
      -a
    } else {
      a
    }
    let mut turned = 0.0
    let mut last = 0.0
    let mut back = false
    for i in 1..<257 {
      let t = unwrapped(
        angle(circle.at(t0 + (t1 - t0) * i.to_double() / 256.0), a),
        last,
      )
      if t - last < -1.0e-9 {
        back = true
        break
      }
      turned += t - last
      last = t
    }
    if back || !(turned > 0.0 && turned <= TAU + 1.0e-9) {
      continue
    }
    let rev = Rev::new(o, a, Some(e1), profile, (0.0, turned.fmin(TAU))) catch {
      _ => continue
    }
    if self.grid.all(p => rev.point(rev.inverse(p, None)).dist(p) <= tol * size) {
      return Some({ ..rev, hull: Some((lo, hi)), axis_slack, })
    }
  }
  None
}

///|
/// Cylinder, cone, sphere and torus candidates from iso-curves and grid samples.
fn Patch::candidate(self : Patch, tol : Double) -> AnalyticSurface {
  let size = self.size_hint().fmax(1.0e-9)
  // The points of the iso-curve along direction `k` at `x` of the other.
  let iso = (k : Int32, x : Double, n : Int32) => {
    let d = pick(self.dom, k)
    Array::makei(n + 1, i => {
      let t = d.0 + (d.1 - d.0) * i.to_double() / n.to_double()
      self.point(if k == 0 { (t, x) } else { (x, t) })
    })
  }
  let straight = (p : Array[Vec3]) => {
    let a = p[0]
    match (p[p.length() - 1] - a).normalized() {
      Some(e) =>
        p.all(q => (q - a - e.scale((q - a).dot(e))).len() <= tol * size)
      None => false
    }
  }
  let circle_of = (k : Int32, x : Double) => {
    // Fit through exact surface points, then verify densely.
    let pts = iso(k, x, 32)
    let a = pts[0]
    let u = pts[16] - a
    let v = pts[8] - a
    let n = u.cross(v)
    let n2 = n.len2()
    // Nearly collinear relative to the points' own spacing.
    if n2 <= 1.0e-24 * u.len2() * v.len2() {
      return None
    }
    let c = a +
      (v.scale(u.len2()) - u.scale(v.len2())).cross(n).scale(1.0 / (2.0 * n2))
    guard n.normalized() is Some(nn) else { return None }
    let r = c.dist(a)
    if pts.all(q => {
        (q.dist(c) - r).abs() <= tol * r && (q - c).dot(nn).abs() <= tol * r
      }) {
      Some((c, nn, r))
    } else {
      None
    }
  }
  for dirs in [(1, 0), (0, 1)] {
    let (line_dir, circ_dir) = dirs
    let fractions = [0.0, 0.5, 1.0]
    let circ = pick(self.dom, circ_dir)
    if !fractions.all(f => straight(iso(line_dir, between(circ, f), 24))) {
      continue
    }
    let line = pick(self.dom, line_dir)
    guard fractions.map(f => circle_of(circ_dir, between(line, f)))
      is [Some(c0), Some(_), Some(c2)] else {
      continue
    }
    guard (c2.0 - c0.0).normalized() is Some(axis) else { continue }
    if c0.1.cross(axis).len() > tol {
      continue
    }
    if (c0.2 - c2.2).abs() <= tol * c0.2 {
      return Cylinder(p=c0.0, a=axis, r=c0.2)
    }
    let dr = (c2.2 - c0.2) / c0.0.dist(c2.0)
    let half = @det.atan(dr.abs())
    let a = if dr > 0.0 { axis } else { -axis }
    return Cone(apex=c0.0 - a.scale(c0.2 / dr.abs()), a~, half~)
  }
  // Sphere: every grid point equidistant from the centre of four spread points. Several spreads are
  // tried: on a patch closed around (a full band) the corners meet at its seam.
  let g = self.g
  let at = (i : Int32, j : Int32) => self.grid[j * (g + 1) + i]
  let spreads = [
    (at(0, 0), at(g, 0), at(g / 2, g / 2), at(0, g)),
    (at(0, 0), at(g / 2, 0), at(g / 4, g), at(3 * g / 4, g / 2)),
    (at(g / 3, 0), at(0, g / 2), at(2 * g / 3, g), at(g, g / 3)),
  ]
  for q in spreads {
    guard sphere_centre(q.0, q.1, q.2, q.3) is Some(c) else { continue }
    let r = c.dist(q.0)
    if r > 0.0 && self.grid.all(p => (p.dist(c) - r).abs() <= tol * r) {
      return Sphere(c~, r~)
    }
  }
  // Torus: circles both ways, a meridian giving the tube's centre and radius and a parallel the axis; then
  // every grid point on that torus.
  for dirs in [(0, 1), (1, 0)] {
    let (meridian, parallel) = dirs
    guard circle_of(meridian, between(pick(self.dom, parallel), 0.5)) is Some(m) &&
      circle_of(parallel, between(pick(self.dom, meridian), 0.5)) is Some(p) else {
      continue
    }
    let a = p.1
    let minor = m.2
    let c = p.0 + a.scale((m.0 - p.0).dot(a))
    let major = m.0.dist(c)
    if !(major > 0.0 && minor > 0.0) {
      continue
    }
    let on = self.grid.all(q => {
      let (rho, h) = radius_height(q, c, a)
      (@det.hypot(rho - major, h) - minor).abs() <= tol * (major + minor)
    })
    if on {
      return Torus(c~, a~, major~, minor~)
    }
  }
  Other
}

///|
fn sphere_centre(a : Vec3, b : Vec3, c : Vec3, d : Vec3) -> Vec3? {
  // Solve 2(p_i - a).x = |p_i|^2 - |a|^2 for i = b, c, d.
  let r0 = b - a
  let r1 = c - a
  let r2 = d - a
  let h0 = (b.len2() - a.len2()) * 0.5
  let h1 = (c.len2() - a.len2()) * 0.5
  let h2 = (d.len2() - a.len2()) * 0.5
  let det = r0.dot(r1.cross(r2))
  if det.abs() <= 1.0e-18 * (1.0 + r0.len() * r1.len() * r2.len()) {
    return None
  }
  let x = (r1.cross(r2).scale(h0) +
  r2.cross(r0).scale(h1) +
  r0.cross(r1).scale(h2)).over(det)
  if x.is_finite() {
    Some(x)
  } else {
    None
  }
}

///|
/// Whether `rows` (each a row of homogeneous control points across the turn, circles about the axis through
/// `o` along `a`, or points on it) are one turn of their starts: every row's start in one half-plane through
/// the axis, and each control point its start's point turned and scaled as the widest row's is, at its
/// height, with the weights in the same ratios. The net is then the profile's net times one circle's, so the
/// surface is the profile turned exactly, not only where a grid samples it. Both to the rounding only:
/// lengths to `ROUNDING` times the net's reach from the world origin, and weight ratios to `ROUNDING`. The
/// widest row, on `knots`, must itself be a circle to the rounding (`circle_to_rounding`). Returns how far
/// the true axis may lie from the given one, at most, as the net proves it only to the rounding; `None` when
/// the net is no turn.
fn one_turn(
  rows : Array[Array[HPoint]],
  knots : Array[Double],
  o : Vec3,
  a : Vec3,
) -> Double? {
  let cart = (q : HPoint) => q.xyz().over(q.w) - o
  let mut reach = o.len()
  for r in rows {
    if r.is_empty() {
      return None
    }
    for q in r {
      if !(q.w > 0.0) {
        return None
      }
      reach = reach.fmax(q.xyz().over(q.w).len())
    }
  }
  let len = ROUNDING * 2.0 * reach
  // The reference row: the one whose start is furthest from the axis, setting the half-plane and the
  // circle's basis with the least relative rounding.
  let mut reference = []
  let mut radial = vec3_zero
  for r in rows {
    let v = cart(r[0])
    let w = v - a.scale(v.dot(a))
    if reference.is_empty() || total_cmp(w.len(), radial.len()) >= 0 {
      reference = r
      radial = w
    }
  }
  if !(radial.len() > len) {
    return None
  }
  guard radial.normalized() is Some(e1) else { return None }
  let b = a.cross(e1)
  let to_frame = (v : Vec3) => (v.dot(e1), v.dot(b), v.dot(a))
  let rw = reference[0].w
  let r0 = to_frame(cart(reference[0])).0
  // The circle's basis: each control point's place across and along e1 per unit radius, and its weight per
  // the start's.
  let basis = reference.map(q => {
    let (x, y, _) = to_frame(cart(q))
    (x / r0, y / r0, q.w / rw)
  })
  if !circle_to_rounding(reference, knots, o, e1, b, r0, reach) {
    return None
  }
  let same = rows.all(r => {
    let (x0, y0, h0) = to_frame(cart(r[0]))
    let w0 = r[0].w
    if !(r.length() == basis.length() && y0.abs() <= len && x0 >= -len) {
      return false
    }
    for i, q in r {
      let (bx, by, bw) = basis[i]
      let (x, y, h) = to_frame(cart(q))
      if !((x - x0 * bx).abs() <= len &&
        (y - x0 * by).abs() <= len &&
        (h - h0).abs() <= len &&
        (q.w - w0 * bw).abs() <= ROUNDING * (w0 * bw).abs()) {
        return false
      }
    }
    true
  })
  // How far the true axis may lie from the given one: off by δ, the ring's identity is off by about 2 r0 δ
  // w², within its 12 reach² w² allowance only for δ up to 6 reach² / r0; tilted by α, a row's controls rise
  // by α r0, within `len` only for α up to 2 len / r0, which moves a point up to 2 reach along the axis by 8
  // reach² / r0, all times `ROUNDING`.
  if same {
    Some(ROUNDING * (14.0 * reach * reach / r0 + 2.0 * reach))
  } else {
    None
  }
}

///|
/// Whether the row `ctrl` on `knots` is the circle of radius `r0` about the axis through `o` in the plane of
/// `e1` and `b`, to the rounding. On each Bézier piece of degree p, with X, Y its homogeneous coordinates
/// along `e1` and `b` from the axis and W its weight, X² + Y² − r0² W² is a polynomial of degree 2p whose
/// Bernstein coefficients are c_k = Σ_{i+j=k} C(p,i) C(p,j) / C(2p,k) (X_i X_j + Y_i Y_j − r0² W_i W_j). It
/// vanishes identically exactly when every c_k does. Each is a convex combination of products of coordinates
/// within `reach` times the weight, so each rounds to `ROUNDING` times 12 reach² w²; the height is checked
/// by the caller.
fn circle_to_rounding(
  ctrl : Array[HPoint],
  knots : Array[Double],
  o : Vec3,
  e1 : Vec3,
  b : Vec3,
  r0 : Double,
  reach : Double,
) -> Bool {
  let pieces = pieces(knots, ctrl)
  !pieces.is_empty() &&
  pieces.all(piece => {
    let terms = piece.ctrl.map(h => {
      let v = h.xyz() - o.scale(h.w)
      (v.dot(e1), v.dot(b), h.w)
    })
    let p = terms.length() - 1
    let w_max = terms.fold(init=0.0, (m, t) => m.fmax(t.2))
    let tol = ROUNDING * 12.0 * reach * reach * w_max * w_max
    if terms.any(t => !(t.2 > 0.0)) {
      return false
    }
    for k in 0..<(2 * p + 1) {
      let mut c = 0.0
      for i in (k - p).max(0)..<(k.min(p) + 1) {
        let ti = terms[i]
        let tj = terms[k - i]
        c += binomial(p, i) *
          binomial(p, k - i) /
          binomial(2 * p, k) *
          (ti.0 * tj.0 + ti.1 * tj.1 - r0 * r0 * ti.2 * tj.2)
      }
      if !(c.abs() <= tol) {
        return false
      }
    }
    true
  })
}
