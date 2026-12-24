// The surfaces of revolution of `solidcore-hlr/src/hlr/surface.rs`: a profile turned about an axis.

///|
/// A surface of revolution: chart (angle, profile parameter).
priv struct Rev {
  o : Vec3
  a : Vec3
  e1 : Vec3
  e2 : Vec3
  profile : C3
  dom : Pair
  theta : Pair
  closed : Bool
  /// Profile samples `(s, r, h)`.
  samples : Array[(Double, Double, Double)]
  rmax : Double
  hrange : Pair
  /// A tighter box of the surface when it was charted from a spline patch: that patch's control hull,
  /// which a part turn fills less than the turned profile's box does.
  hull : (Vec3, Vec3)?
  /// How far the true axis may lie from `o` and `a` (moved and tilted, in length at the profile): 0
  /// for an axis given as data, the net's proof allowance when the axis was found from a spline patch.
  axis_slack : Double
}

///|
fn Rev::new(
  o : Vec3,
  axis : Vec3,
  e1 : Vec3?,
  profile : C3,
  angle : Pair,
) -> Rev raise HlrError {
  guard axis.normalized() is Some(a) else {
    raise Unsupported("zero revolution axis")
  }
  let dom = profile.domain()
  let start = profile.at(dom.0)
  let e1 = match e1 {
    Some(e) => e
    None => {
      let w = start - o
      match (w - a.scale(w.dot(a))).normalized() {
        Some(e) => e
        None => perp(a)
      }
    }
  }
  let e2 = a.cross(e1)
  let closed = start.dist(profile.at(dom.1)) <= 1.0e-9 * (1.0 + start.dist(o))
  let n = 512
  let samples = []
  let mut rmax = 0.0
  let mut hlo = MAX
  let mut hhi = -MAX
  for i in 0..<(n + 1) {
    let s = dom.0 + (dom.1 - dom.0) * i.to_double() / n.to_double()
    let p = profile.at(s)
    if !p.is_finite() {
      raise Unsupported("non-finite revolution profile")
    }
    let (r, h) = radius_height(p, o, a)
    rmax = rmax.fmax(r)
    hlo = hlo.fmin(h)
    hhi = hhi.fmax(h)
    samples.push((s, r, h))
  }
  if !(rmax.is_finite() && hlo.is_finite() && hhi.is_finite()) {
    raise Unsupported("non-finite revolution profile")
  }
  // The chart's angle is measured from e1; a full turn is [0, 2pi).
  let theta = if angle.1 - angle.0 >= TAU - 1.0e-9 { (0.0, TAU) } else { angle }
  {
    o,
    a,
    e1,
    e2,
    profile,
    dom,
    theta,
    closed,
    samples,
    rmax,
    hrange: (hlo, hhi),
    hull: None,
    axis_slack: 0.0,
  }
}

///|
/// The chart's size: its radius and height.
fn Rev::extent(self : Rev) -> Double {
  1.0 + self.rmax + (self.hrange.1 - self.hrange.0)
}

///|
fn Rev::bound(self : Rev) -> (Vec3, Vec3)? {
  if self.hull is Some(_) {
    return self.hull
  }
  // Radial distance is convex, so its maximum over the profile's hull is at a vertex.
  let pts = match self.profile {
    Line(a~, b~) => [a, b]
    Polyline(p) => p
    Spline(points~, ..) =>
      points.filter(h => h.w > 0.0).map(h => h.xyz().over(h.w))
    Arc(o~, x~, y~, r~, ..) => {
      // The whole circle's bounding square in its plane.
      let m = r.0.fmax(r.1)
      let x = x.scale(m)
      let y = y.scale(m)
      [o + x + y, o + x - y, o - x + y, o - x - y]
    }
  }
  let mut rmax = 0.0
  let mut h0 = MAX
  let mut h1 = -MAX
  for p in pts {
    let (r, h) = radius_height(p, self.o, self.a)
    rmax = rmax.fmax(r)
    h0 = h0.fmin(h)
    h1 = h1.fmax(h)
  }
  if !(h1 >= h0) {
    return None
  }
  let c0 = self.o + self.a.scale(h0)
  let c1 = self.o + self.a.scale(h1)
  let ext = (k : Double) => rmax * (1.0 - k * k).fmax(0.0).sqrt()
  let e = vec3(ext(self.a.x), ext(self.a.y), ext(self.a.z))
  Some((c0.min(c1) - e, c0.max(c1) + e))
}

///|
/// The relative rounding allowed in an identity that is exact in real numbers: a few dozen ulps, for
/// the handful of rounded operations between the stored values and the comparison.
const ROUNDING : Double = 1.4210854715202004e-14

///|
/// The angle of the half-plane through the axis that holds the whole profile, measured from `e1` about
/// `a`: a line's ends, an arc's plane and every point of it, or a spline's control points all in it (a
/// spline lies in the hull of its control points), to the rounding. `None` for any other profile, or
/// one that reaches across the axis or leaves the half-plane by more than the rounding, as a profile
/// turned off its meridian does.
fn Rev::meridian_angle(self : Rev) -> Double? {
  // To the rounding only, bounded coordinate by coordinate. Radial parts are taken from the axis's foot
  // at the profile's start, not from `o`, which may lie anywhere on the axis. The foot, a point's
  // offset from it and its radial part round to ε of the coordinates they come from, so the rounding
  // of a dot with a unit `dir` is `ROUNDING` times `err(p, dir)`: the coordinates along `dir` only, as
  // a far translation along the axis leaves the coordinates across it exact, plus the offset's own
  // length.
  let o = self.o
  let a = self.a
  // A stored point of the profile, not an evaluated one, whose own rounding would not be counted.
  let p0 = match self.profile {
    Line(a~, ..) => a
    Arc(o~, ..) => o
    Spline(points~, ..) => {
      guard points.get(0) is Some(h) && h.w > 0.0 else { return None }
      h.xyz().over(h.w)
    }
    Polyline(_) => return None
  }
  let t = (p0 - o).dot(a)
  let foot = o + a.scale(t)
  let abs = (v : Vec3) => vec3(v.x.abs(), v.y.abs(), v.z.abs())
  let reach_t = t.abs() + (abs(p0) + abs(o)).dot(abs(a))
  let foot_err = abs(o) + abs(a).scale(reach_t) + abs(foot)
  let flat = (w : Vec3) => w - a.scale(w.dot(a))
  let radial = (p : Vec3) => flat(p - foot)
  let err = (p : Vec3, dir : Vec3) => {
    (abs(p) + foot_err).dot(abs(dir)) + 4.0 * (p - foot).len()
  }
  // The allowance for a dot with `dir`: its rounding, and how far the axis may lie off.
  let tol = (p : Vec3, dir : Vec3) => ROUNDING * err(p, dir) + self.axis_slack
  // A unit `e` from the radial part `r` of `p` is off by err(p, side) / |r| across the plane, which
  // turns into a residual of that times another radial part's length.
  let in_plane = (items : Array[(Vec3, Double)], e : Vec3, turn : Double) => {
    let side = a.cross(e)
    items.all(it => it.0.dot(side).abs() <= it.1 + it.0.len() * turn)
  }
  let angle_of = (e : Vec3) => @det.atan2(e.dot(self.e2), e.dot(self.e1))
  if self.profile is Arc(o=c, x~, y~, r~, range~) {
    // A circular or elliptic arc in the plane through the axis at its centre's angle, or at its widest
    // point's where its centre is on the axis: c + x r0 cos t + y r1 sin t there, and its distance out
    // along that plane's radial e never below 0 over `range` (the least of A + B cos t + C sin t, at
    // the ends or where the sum turns). The vectors u and v round to ε of their own length.
    let u = x.scale(r.0)
    let v = y.scale(r.1)
    let centre = radial(c)
    let mut found : (Vec3, Double)? = None
    match centre.normalized() {
      Some(e) => found = Some((e, tol(c, a.cross(e)) / centre.len()))
      None =>
        for w in [u, v, u + v, u - v] {
          let f = flat(w)
          if f.normalized() is Some(e) {
            found = Some(
              (e, (ROUNDING * 8.0 * w.len() + self.axis_slack) / f.len()),
            )
            break
          }
        }
    }
    guard found is Some((e, turn)) else { return None }
    let side = a.cross(e)
    let items = [
      (centre, tol(c, side)),
      (flat(u), ROUNDING * 4.0 * u.len() + self.axis_slack),
      (flat(v), ROUNDING * 4.0 * v.len() + self.axis_slack),
    ]
    if !in_plane(items, e, turn) {
      return None
    }
    let a0 = centre.dot(e)
    let b0 = u.dot(e)
    let c0 = v.dot(e)
    let f = (t : Double) => {
      let (sin, cos) = @det.sin_cos(t)
      a0 + b0 * cos + c0 * sin
    }
    let lowest = @det.atan2(-c0, -b0)
    let mut least = f(range.0).fmin(f(range.1))
    let k = ((range.0 - lowest) / TAU).ceil()
    if lowest + k * TAU <= range.1 {
      least = least.fmin(f(lowest))
    }
    let tol = tol(c, e) + ROUNDING * 4.0 * (u.len() + v.len()) + self.axis_slack
    return if least >= -tol { Some(angle_of(e)) } else { None }
  }
  let pts = match self.profile {
    Line(a~, b~) => [a, b]
    Spline(points~, ..) => {
      if points.any(h => !(h.w > 0.0)) {
        return None
      }
      points.map(h => h.xyz().over(h.w))
    }
    _ => return None
  }
  let mut far = pts[0]
  for p in pts {
    if total_cmp(radial(p).len(), radial(far).len()) >= 0 {
      far = p
    }
  }
  guard radial(far).normalized() is Some(e) else { return None }
  let side = a.cross(e)
  let turn = tol(far, side) / radial(far).len()
  let items = pts.map(p => (radial(p), tol(p, side)))
  if in_plane(items, e, turn) && pts.all(p => radial(p).dot(e) >= -tol(p, e)) {
    Some(angle_of(e))
  } else {
    None
  }
}

///|
fn Rev::rh(self : Rev, s : Double) -> Pair {
  radius_height(self.profile.at(s), self.o, self.a)
}

///|
fn Rev::rh_d(self : Rev, s : Double) -> Pair {
  // Exact for line and arc profiles: a one-sided difference at the domain's ends misses zeros that sit
  // there (a half torus's equators). A difference for the rest.
  if self.profile is (Line(..) | Arc(..)) {
    let dw = self.profile.d1(s)
    let w = self.profile.at(s) - self.o
    let radial = w - self.a.scale(w.dot(self.a))
    let r = radial.len()
    if r > 1.0e-12 * (1.0 + self.rmax) {
      return (radial.dot(dw) / r, dw.dot(self.a))
    }
  }
  let h = (self.dom.1 - self.dom.0) * 1.0e-7
  let a = (s - h).fmax(self.dom.0)
  let b = (s + h).fmin(self.dom.1)
  if b - a <= 0.0 {
    return (0.0, 0.0)
  }
  let p = self.rh(a)
  let q = self.rh(b)
  ((q.0 - p.0) / (b - a), (q.1 - p.1) / (b - a))
}

///|
fn Rev::point(self : Rev, uv : Pair) -> Vec3 {
  let (r, h) = self.rh(uv.1)
  let (sin, cos) = @det.sin_cos(uv.0)
  self.o + self.a.scale(h) + (self.e1.scale(cos) + self.e2.scale(sin)).scale(r)
}

///|
/// Profile parameters where component `k` of the profile's (r, h) tangent vanishes: sign changes between
/// samples, refined by bisection, exact zeros at samples, and for a closed profile the change across the
/// seam where its ends meet.
fn Rev::roots(self : Rev, ss : Array[Double], k : Int32) -> Array[Double] {
  let f = (s : Double) => pick(self.rh_d(s), k)
  let vals = ss.map(f)
  let scale = vals.fold(init=0.0, (m, v) => m.fmax(v.abs())).fmax(1.0e-300)
  let zero = (v : Double) => v.abs() <= 1.0e-12 * scale
  let n = ss.length()
  let span = self.dom.1 - self.dom.0
  let mut out = []
  let pairs = Array::makei((n - 1).max(0), i => (i, i + 1))
  if self.closed && n > 2 {
    // The last sample repeats the first; the pair across the seam is (n-1, 1).
    pairs.push((n - 2, 1))
  }
  for i, sv in vals {
    if zero(sv) && !(self.closed && i + 1 == n) {
      out.push(ss[i])
    }
  }
  let wrap = (x : Double) => if x > self.dom.1 { x - span } else { x }
  for pair in pairs {
    let a = vals[pair.0]
    let b = vals[pair.1]
    let sa = ss[pair.0]
    let sb = ss[pair.1]
    if zero(a) || zero(b) || sign_of(a) == sign_of(b) {
      continue
    }
    // Across the seam, walk sb forward a period so the interval is increasing.
    let mut lo = sa
    let mut hi = if sb < sa { sb + span } else { sb }
    let mut flo = a
    for _ in 0..<60 {
      let mid = 0.5 * (lo + hi)
      let fm = f(wrap(mid))
      if sign_of(fm) == sign_of(flo) && !zero(fm) {
        lo = mid
        flo = fm
      } else {
        hi = mid
      }
    }
    out.push(wrap(0.5 * (lo + hi)))
  }
  out.sort_by(total_cmp)
  out = dedup_by(out, (x, y) => (x - y).abs() <= 1.0e-9 * span)
  // A closed profile's start and end are one point: one root there, not two.
  if self.closed && out.length() > 1 {
    if (out[0] + span - out[out.length() - 1]).abs() <= 1.0e-9 * span {
      ignore(out.pop())
    }
  }
  out
}

///|
/// The whole parallel circles at profile parameters `at`.
fn Rev::parallels(
  self : Rev,
  at : Array[Double],
  out : Array[(C3, Double)],
) -> Unit {
  for s in at {
    let (r, h) = self.rh(s)
    if r > 1.0e-12 {
      out.push(
        (
          Arc(
            o=self.o + self.a.scale(h),
            x=self.e1,
            y=self.e2,
            r=(r, r),
            range=(0.0, TAU),
          ),
          0.0,
        ),
      )
    }
  }
}

///|
/// cos(theta - phi) = dr (a.d) / (dh rho) along the profile; see `S3::rev_silhouette`.
fn Rev::silhouette(self : Rev, d : Vec3) -> Array[(C3, Double)] {
  let d1 = d.dot(self.e1)
  let d2 = d.dot(self.e2)
  let da = d.dot(self.a)
  let rho = (d1 * d1 + d2 * d2).sqrt()
  let phi = @det.atan2(d2, d1)
  let n = 720
  let span = self.dom.1 - self.dom.0
  let mut ss = Array::makei(n + 1, i => {
    self.dom.0 + span * i.to_double() / n.to_double()
  })
  let out = []
  if rho <= 1.0e-12 {
    // Along the axis: circles where the profile runs parallel to the axis (dr = 0).
    self.parallels(self.roots(ss, 0), out)
    return out
  }
  // The silhouette exists where |dr (a.d)| <= |dh| rho; near the axis direction those intervals shrink
  // around the zeros of dr, which are sampled so none is stepped over.
  ss.append(self.roots(ss, 0))
  ss.sort_by(total_cmp)
  ss = dedup_by(ss, (x, y) => (x - y).abs() <= 1.0e-15 * span)
  if da.abs() <= 1.0e-12 {
    // Square to the axis: where the profile runs radially (dh = 0) the normal is the axis, square to d
    // for every angle, so the whole parallel circle is a silhouette.
    self.parallels(self.roots(ss, 1), out)
  }
  // Square to the axis to the rounding of the dot of two unit vectors (a few ulps), not merely nearly so:
  // off square the r' (a.d) term moves the silhouette off the meridian by r r' (a.d) / |h'|, which grows
  // without bound where the profile runs radially.
  if da.abs() <= 4.0 * EPSILON {
    // Square to the axis the silhouette is where the meridian plane faces d sideways, at φ ± π/2 for every
    // profile point. A profile in one half-plane through the axis is then the silhouette turned there,
    // exactly: the profile curve itself under a rotation.
    if self.meridian_angle() is Some(at) {
      for sign in [1.0, -1.0] {
        let turn = phi + sign * FRAC_PI_2 - at
        let a = self.a
        let (s, c) = @det.sin_cos(turn)
        let dir = (v : Vec3) => {
          v.scale(c) + a.cross(v).scale(s) + a.scale(a.dot(v) * (1.0 - c))
        }
        let point = (p : Vec3) => self.o + dir(p - self.o)
        out.push((self.profile.placed(point, dir), 0.0)) catch {
          _ => ()
        }
      }
      return out
    }
  }
  let c = (s : Double) => {
    let t = self.rh_d(s)
    if t.1.abs() <= 1.0e-300 {
      infinity
    } else {
      t.0 * da / (t.1 * rho)
    }
  }
  let at = (sign : Double, s : Double) => {
    self.point((phi + sign * @det.acos(clamp_to(c(s), -1.0, 1.0)), s))
  }
  // The parameter between a (|c| <= 1) and b (|c| > 1) where |c| = 1.
  let edge = (a : Double, b : Double) => {
    let mut lo = a
    let mut hi = b
    for _ in 0..<60 {
      let mid = 0.5 * (lo + hi)
      if c(mid).abs() <= 1.0 {
        lo = mid
      } else {
        hi = mid
      }
    }
    lo
  }
  // Chords are halved where their middle is further than this from the curve; the angle moves fastest
  // where a branch starts or ends, so uniform samples alone are coarse there.
  let target = 1.0e-7 * self.extent()
  let inside = ss.map(s => c(s).abs() <= 1.0)
  // One polyline per branch while |c| <= 1.
  for sign in [1.0, -1.0] {
    let mut run : Array[Double] = []
    let flush = (run : Array[Double]) => {
      if run.length() < 2 {
        return
      }
      let mut run = run
      let mut pts = run.map(s => at(sign, s))
      for _ in 0..<40 {
        let next = [run[0]]
        let next_pts = [pts[0]]
        let mut split = false
        for i in 0..<(run.length() - 1) {
          let m = 0.5 * (run[i] + run[i + 1])
          if next.length() < 65536 {
            let pm = at(sign, m)
            if pm.dist_to_segment(pts[i], pts[i + 1]) > target {
              next.push(m)
              next_pts.push(pm)
              split = true
            }
          }
          next.push(run[i + 1])
          next_pts.push(pts[i + 1])
        }
        run = next
        pts = next_pts
        if !split {
          break
        }
      }
      let mut dev = 0.0
      for i in 0..<(run.length() - 1) {
        dev = dev.fmax(
          at(sign, 0.5 * (run[i] + run[i + 1])).dist_to_segment(
            pts[i],
            pts[i + 1],
          ),
        )
      }
      out.push((Polyline(pts), dev))
    }
    for i, s in ss {
      if inside[i] {
        if i > 0 && !inside[i - 1] {
          run.push(edge(s, ss[i - 1]))
        }
        run.push(s)
      } else if i > 0 && inside[i - 1] {
        run.push(edge(ss[i - 1], s))
        flush(run)
        run = []
      }
    }
    flush(run)
  }
  out
}

///|
fn square_gap(p : Pair, q : Pair) -> Double {
  let x = p.0 - q.0
  let y = p.1 - q.1
  x * x + y * y
}

///|
/// Closest profile parameter to `(r, h)`, with the squared distance.
fn Rev::closest(self : Rev, q : Pair) -> Pair {
  if self.profile is Line(..) {
    let p0 = self.rh(self.dom.0)
    let p1 = self.rh(self.dom.1)
    let e = (p1.0 - p0.0, p1.1 - p0.1)
    let l2 = e.0 * e.0 + e.1 * e.1
    let t = if l2 > 0.0 {
      clamp_to(((q.0 - p0.0) * e.0 + (q.1 - p0.1) * e.1) / l2, 0.0, 1.0)
    } else {
      0.0
    }
    let s = self.dom.0 + (self.dom.1 - self.dom.0) * t
    return (s, square_gap(self.rh(s), q))
  }
  // Coarse scan, then the finer samples around the best coarse one.
  let n = self.samples.length()
  let mut best = 0
  let mut near = MAX
  for i = 0; i < n; i = i + 8 {
    let (_, r, h) = self.samples[i]
    let d2 = square_gap((r, h), q)
    if d2 < near {
      best = i
      near = d2
    }
  }
  let coarse = best
  for i in (coarse - 8).max(0)..<(coarse + 9).min(n) {
    let (_, r, h) = self.samples[i]
    let d2 = square_gap((r, h), q)
    if d2 < near {
      best = i
      near = d2
    }
  }
  self.descend(q, self.samples[best].0)
}

///|
/// Newton's method for the profile parameter closest to `(r, h)`, from `s`, with the squared distance.
fn Rev::descend(self : Rev, q : Pair, start : Double) -> Pair {
  let mut s = start
  let on = @det.powi(1.0e-13 * self.extent(), 2)
  for _ in 0..<30 {
    let p = self.rh(s)
    // On the profile to rounding: no step can do better.
    if square_gap(p, q) <= on {
      break
    }
    let d = self.rh_d(s)
    let f = (p.0 - q.0) * d.0 + (p.1 - q.1) * d.1
    let fp = d.0 * d.0 + d.1 * d.1
    if fp <= 1.0e-300 {
      break
    }
    let next = clamp_to(s - f / fp, self.dom.0, self.dom.1)
    let done = (next - s).abs() <= 1.0e-15 * (1.0 + s.abs())
    s = next
    if done {
      break
    }
  }
  (s, square_gap(self.rh(s), q))
}

///|
fn Rev::inverse(self : Rev, p : Vec3, hint : Pair?) -> Pair {
  let w = p - self.o
  let h = w.dot(self.a)
  let radial = w - self.a.scale(h)
  let r = radial.len()
  let theta = if r > 1.0e-12 * (1.0 + self.rmax) {
    @det.atan2(radial.dot(self.e2), radial.dot(self.e1))
  } else {
    match hint {
      Some(u) => u.0
      None => 0.0
    }
  }
  // Along a boundary the previous point's profile parameter is a start a step or two from this one's.
  // Newton's method from there is taken when it lands on the profile, within 1e-7 of the chart's size; else
  // the whole profile is searched.
  let near = @det.powi(1.0e-7 * self.extent(), 2)
  let mut s : Double? = None
  if hint is Some((_, s0)) && s0.is_finite() {
    let (at, d2) = self.descend((r, h), clamp_to(s0, self.dom.0, self.dom.1))
    if d2 <= near {
      s = Some(at)
    }
  }
  let s = match s {
    Some(s) => s
    None => self.closest((r, h)).0
  }
  // Of a part of a turn, the copy nearest its middle: an end rounds either way.
  let t = if self.theta.1 - self.theta.0 >= TAU - 1.0e-9 {
    rem_euclid(theta, TAU)
  } else {
    unwrapped(theta, 0.5 * (self.theta.0 + self.theta.1))
  }
  (t, s)
}

///|
/// Signed distance of `(r, h)` from the profile, or `None` beyond an open profile's ends.
fn Rev::signed(self : Rev, q : Pair) -> Double? {
  let (s, d2) = self.closest(q)
  let at_end = !self.closed &&
    (
      (s - self.dom.0).abs() <= 1.0e-12 * (1.0 + s.abs()) ||
      (s - self.dom.1).abs() <= 1.0e-12 * (1.0 + s.abs())
    )
  let p = self.rh(s)
  let t = self.rh_d(s)
  if at_end {
    // Beyond the end the normal distance is undefined unless q projects onto it.
    let along = (q.0 - p.0) * t.0 + (q.1 - p.1) * t.1
    let outward = if (s - self.dom.0).abs() < (s - self.dom.1).abs() {
      -along
    } else {
      along
    }
    if outward > 1.0e-12 * (1.0 + self.rmax) {
      return None
    }
  }
  let cross = t.0 * (q.1 - p.1) - t.1 * (q.0 - p.0)
  Some(sign_of(cross) * d2.sqrt())
}

///|
fn Rev::ray(
  self : Rev,
  p0 : Vec3,
  d : Vec3,
  range : Pair,
  out : Array[Hit],
) -> Unit {
  // Clip the ray to the bounding cylinder, coarsely, by sampling.
  let pad = 1.0e-6 * self.extent()
  let n = 400
  let f = (lam : Double) => {
    let q = radius_height(p0 + d.scale(lam), self.o, self.a)
    if q.0 > self.rmax + pad ||
      q.1 < self.hrange.0 - pad ||
      q.1 > self.hrange.1 + pad {
      None
    } else {
      self.signed(q)
    }
  }
  // Values within the noise floor carry no sign (a ray tangent at its start, say).
  let floor = 1.0e-9 * self.extent()
  let mut prev : Pair? = None
  let minima : Array[Pair] = []
  let mut last : Double? = None
  let mut falling = false
  let at = (i : Int32) => {
    range.0 + (range.1 - range.0) * i.to_double() / n.to_double()
  }
  for i in 0..<(n + 1) {
    let lam = at(i)
    let v = f(lam)
    if prev is Some((la, fa)) &&
      v is Some(fb) &&
      fa.abs() > floor &&
      fb.abs() > floor &&
      sign_of(fa) != sign_of(fb) {
      let mut lo = la
      let mut hi = lam
      let mut flo = fa
      for _ in 0..<80 {
        let mid = 0.5 * (lo + hi)
        match f(mid) {
          Some(fm) if sign_of(fm) == sign_of(flo) => {
            lo = mid
            flo = fm
          }
          Some(_) => hi = mid
          None => break
        }
      }
      let lam = 0.5 * (lo + hi)
      if lam >= range.0 {
        out.push({
          lam,
          uv: self.inverse(p0 + d.scale(lam), None),
          grazing: false,
        })
      }
    }
    // Interior dips only: the range's first sample is never a minimum.
    match v {
      Some(fb) => {
        let a = fb.abs()
        if last is Some(l) {
          if falling && a > l {
            minima.push((at(i - 1), l))
          }
          falling = a < l
        }
        last = Some(a)
        if fb.abs() > floor {
          prev = Some((lam, fb))
        }
      }
      None => {
        falling = false
        last = None
        prev = None
      }
    }
  }
  // Near-tangent rays: a dip close to zero without a sign change.
  let tol = 1.0e-4 * (1.0 + self.rmax)
  for m in minima {
    let (lam, a) = m
    if a < tol &&
      lam >= range.0 &&
      !out.any(h => {
        (h.lam - lam).abs() < 2.0 * (range.1 - range.0) / n.to_double()
      }) {
      out.push({
        lam,
        uv: self.inverse(p0 + d.scale(lam), None),
        grazing: true,
      })
    }
  }
}

///|
fn Rev::analytic(self : Rev, tol : Double) -> AnalyticSurface {
  let size = self.rmax.fmax(self.hrange.1 - self.hrange.0).fmax(1.0e-9)
  let (_, r0, h0) = self.samples[0]
  let (_, r1, h1) = self.samples[self.samples.length() - 1]
  // A straight profile: cylinder (constant r), cone, or a plane square to the axis.
  let e = (r1 - r0, h1 - h0)
  let el = (e.0 * e.0 + e.1 * e.1).sqrt()
  let straight = el > 0.0 &&
    self.samples.all(p => {
      ((p.1 - r0) * e.1 - (p.2 - h0) * e.0).abs() / el <= tol * size
    })
  if straight {
    if e.0.abs() <= tol * el {
      return Cylinder(p=self.o, a=self.a, r=r0)
    }
    if e.1.abs() <= tol * el {
      return Plane
    }
    // Apex where r = 0 on the line.
    let t = -r0 / e.0
    let h_apex = h0 + t * e.1
    let a = if e.1 * e.0 > 0.0 { self.a } else { -self.a }
    return Cone(
      apex=self.o + self.a.scale(h_apex),
      a~,
      half=@det.asin(e.0.abs() / el),
    )
  }
  // A circular profile: sphere when its centre is on the axis, torus otherwise.
  if as_circle(self.profile, tol) is Some((c, _, r)) {
    let (rc, h) = radius_height(c, self.o, self.a)
    let c = self.o + self.a.scale(h)
    if rc <= tol * size {
      return Sphere(c~, r~)
    }
    return Torus(c~, a=self.a, major=rc, minor=r)
  }
  Other
}
