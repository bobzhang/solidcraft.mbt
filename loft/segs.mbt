// Ported from solidcore-kernel prism/profile.rs (`Seg2::area_term`, `conic_factor`,
// `conic_segment`) and solidcore-sweep sweep/loft_sections.rs ("Plane vectors", "Segments"):
// what the matching of a loft's sections asks of their segments. A homogeneous point of the
// plane is a `Vec3` of x·w, y·w and w.

///|
/// The pieces a curved segment's length and area integrals are summed over.
const PIECES : Int32 = 16

///|
/// How close a curved segment's parameter is found for a length along it, as a share of the
/// segment's length.
const LENGTH_TOL : Double = 1.0e-12

///|
/// How many chords a curved segment's nearest point is found on.
const CHORDS : Int32 = 8

///|
/// How many times its own length a loop must lie from the plane's origin before its area and
/// centre are summed about its first point rather than the origin.
const FAR_LOOP : Double = 100.0

///|
fn dot2(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn len2(a : @values.Vec2) -> Double {
  dot2(a, a)
}

///|
fn len_of(a : @values.Vec2) -> Double {
  len2(a).sqrt()
}

///|
fn dist(a : @values.Vec2, b : @values.Vec2) -> Double {
  len_of(a - b)
}

///|
fn finite2(a : @values.Vec2) -> Bool {
  a.x.is_finite() && a.y.is_finite()
}

///|
fn unit2(a : @values.Vec2) -> @values.Vec2? {
  let l = len_of(a)
  if l > 0.0 && l.is_finite() {
    Some(a.scale(1.0 / l))
  } else {
    None
  }
}

///|
fn from_angle(t : Double) -> @values.Vec2 {
  v2(@det.cos(t), @det.sin(t))
}

///|
fn angle2(a : @values.Vec2) -> Double {
  @det.atan2(a.y, a.x)
}

///|
fn cross2(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
fn undefined2() -> @values.Vec2 {
  v2(@double.not_a_number, @double.not_a_number)
}

///|
/// The one homogeneous Bézier span of a segment; empty for an arc.
fn span_of(s : @values.Seg2) -> Array[@values.Vec3] {
  let h = (p : @values.Vec2, w : Double) => v3(p.x * w, p.y * w, w)
  match s {
    Line(a~, b~) => [h(a, 1.0), h(b, 1.0)]
    Arc(..) => []
    Cubic(p0~, p1~, p2~, p3~) =>
      [h(p0, 1.0), h(p1, 1.0), h(p2, 1.0), h(p3, 1.0)]
    Conic(a~, apex~, b~, w~) => [h(a, 1.0), h(apex, w), h(b, 1.0)]
    Bezier(p) => p.map(q => h(q, 1.0))
  }
}

///|
fn casteljau(span : Array[@values.Vec3], t : Double) -> @values.Vec3 {
  let mut q = span
  while q.length() > 1 {
    let from = q
    q = Array::makei(from.length() - 1, i => {
      from[i] + (from[i + 1] - from[i]).scale(t)
    })
  }
  q
  .get(0)
  .unwrap_or(
    v3(@double.not_a_number, @double.not_a_number, @double.not_a_number),
  )
}

///|
fn plane_point_of(h : @values.Vec3) -> @values.Vec2 {
  v2(h.x / h.z, h.y / h.z)
}

///|
fn seg_point(s : @values.Seg2, t : Double) -> @values.Vec2 {
  match s {
    Line(a~, b~) => a + (b - a).scale(t)
    Arc(center~, radius~, start~, sweep~) =>
      center + from_angle(start + sweep * t).scale(radius)
    _ => plane_point_of(casteljau(span_of(s), t))
  }
}

///|
fn seg_start(s : @values.Seg2) -> @values.Vec2 {
  match s {
    Line(a~, ..) | Conic(a~, ..) => a
    Cubic(p0~, ..) => p0
    Arc(center~, radius~, start~, ..) =>
      center + from_angle(start).scale(radius)
    Bezier(p) => p.get(0).unwrap_or(undefined2())
  }
}

///|
fn seg_end(s : @values.Seg2) -> @values.Vec2 {
  match s {
    Line(b~, ..) | Conic(b~, ..) => b
    Cubic(p3~, ..) => p3
    Arc(center~, radius~, start~, sweep~) =>
      center + from_angle(start + sweep).scale(radius)
    Bezier(p) => p.last().unwrap_or(undefined2())
  }
}

///|
fn seg_reversed(s : @values.Seg2) -> @values.Seg2 {
  match s {
    Line(a~, b~) => Line(a=b, b=a)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center~, radius~, start=start + sweep, sweep=-sweep)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=p3, p1=p2, p2=p1, p3=p0)
    Conic(a~, apex~, b~, w~) => Conic(a=b, apex~, b=a, w~)
    Bezier(p) => Bezier(p.rev())
  }
}

///|
/// The derivative of a homogeneous Bézier span's point, as a plane vector.
fn span_derivative(sp : Array[@values.Vec3], t : Double) -> @values.Vec2 {
  if sp.length() < 2 {
    return undefined2()
  }
  let d = (sp.length() - 1).to_double()
  let p = casteljau(sp, t)
  let dp = casteljau(
    Array::makei(sp.length() - 1, i => (sp[i + 1] - sp[i]).scale(d)),
    t,
  )
  let (x, y) = (p.x / p.z, p.y / p.z)
  v2((dp.x - x * dp.z) / p.z, (dp.y - y * dp.z) / p.z)
}

///|
/// The derivative of a segment at its parameter `t`.
fn seg_derivative(s : @values.Seg2, t : Double) -> @values.Vec2 {
  match s {
    Line(a~, b~) => b - a
    Arc(radius~, start~, sweep~, ..) => {
      let u = from_angle(start + sweep * t)
      v2(-u.y, u.x).scale(radius * sweep)
    }
    Cubic(p0~, p1~, p2~, p3~) => {
      let d0 = (p1 - p0).scale(3.0)
      let d1 = (p2 - p1).scale(3.0)
      let d2 = (p3 - p2).scale(3.0)
      let q0 = d0 + (d1 - d0).scale(t)
      let q1 = d1 + (d2 - d1).scale(t)
      q0 + (q1 - q0).scale(t)
    }
    _ => span_derivative(span_of(s), t)
  }
}

///|
/// A curve's control points in the plane (a line's ends; none for an arc).
fn controls(s : @values.Seg2) -> Array[@values.Vec2] {
  match s {
    Line(a~, b~) => [a, b]
    Arc(..) => []
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    Conic(a~, apex~, b~, ..) => [a, apex, b]
    Bezier(p) => p
  }
}

///|
/// The unit tangent at the parameter `t` (0 or 1): where the derivative there is zero, its
/// limit; else along the chord, else +x.
fn seg_tangent(s : @values.Seg2, t : Double) -> @values.Vec2 {
  if unit2(seg_derivative(s, t)) is Some(u) {
    return u
  }
  let c = controls(s)
  if t <= 0.0 {
    if c.get(0) is Some(first) {
      for i in 1..<c.length() {
        if unit2(c[i] - first) is Some(u) {
          return u
        }
      }
    }
  } else if c.last() is Some(last) {
    for i in 2..<=c.length() {
      if unit2(last - c[c.length() - i]) is Some(u) {
        return u
      }
    }
  }
  unit2(seg_end(s) - seg_start(s)).unwrap_or(v2(1.0, 0.0))
}

///|
/// `f` summed over a segment's parameter range by Gauss-Legendre on `PIECES` pieces.
fn integrate(f : (Double) -> Double) -> Double {
  let mut sum = 0.0
  let n = PIECES.to_double()
  for k in 0..<PIECES {
    let a = k.to_double() / n
    let b = (k + 1).to_double() / n
    let mid = 0.5 * (a + b)
    let half = 0.5 * (b - a)
    for x in @nurbs.gauss_8 {
      sum = sum + x.1 * half * f(mid + half * x.0)
    }
  }
  sum
}

///|
fn seg_length(s : @values.Seg2) -> Double {
  match s {
    Line(a~, b~) => dist(a, b)
    Arc(radius~, sweep~, ..) => (radius * sweep).abs()
    _ => integrate(t => len_of(seg_derivative(s, t)))
  }
}

///|
/// The length of a segment from its start to its parameter `t` (in [0, 1]).
fn length_to(s : @values.Seg2, t : Double) -> Double {
  match s {
    Line(a~, b~) => dist(a, b) * t
    Arc(radius~, sweep~, ..) => (radius * sweep).abs() * t
    _ => integrate(u => t * len_of(seg_derivative(s, t * u)))
  }
}

///|
fn is_plain(s : @values.Seg2) -> Bool {
  s is (Line(..) | Arc(..))
}

///|
/// The parameter of the point a length `d` along a segment of length `l` from its start.
fn param_at(s : @values.Seg2, d : Double, l : Double) -> Double {
  if !(l > 0.0) {
    return 0.5
  }
  let share = d / l
  if is_plain(s) || !(share > 0.0 && share < 1.0) {
    return share
  }
  let mut lo = 0.0
  let mut hi = 1.0
  let mut t = share
  for _ in 0..<100 {
    let f = length_to(s, t) - d
    if !f.is_finite() {
      return share
    }
    if f.abs() <= LENGTH_TOL * l {
      break
    }
    if f > 0.0 {
      hi = t
    } else {
      lo = t
    }
    let next = t - f / len_of(seg_derivative(s, t))
    t = if next > lo && next < hi { next } else { 0.5 * (lo + hi) }
  }
  t
}

///|
/// A homogeneous span split at `t` by de Casteljau.
fn split_plane_span(
  sp : Array[@values.Vec3],
  t : Double,
) -> (Array[@values.Vec3], Array[@values.Vec3]) {
  let left : Array[@values.Vec3] = []
  let right : Array[@values.Vec3] = []
  let mut q = sp
  while q.get(0) is Some(first) && q.last() is Some(last) {
    left.push(first)
    right.push(last)
    let from = q
    q = Array::makei(from.length() - 1, i => {
      from[i] + (from[i + 1] - from[i]).scale(t)
    })
  }
  right.rev_in_place()
  (left, right)
}

///|
/// A conic's homogeneous control points as a segment (end weights scaled to one).
fn conic_of(h : Array[@values.Vec3]) -> @values.Seg2? {
  guard h is [p0, p1, p2] else { return None }
  let w = p1.z / (p0.z * p2.z).sqrt()
  if !w.is_finite() {
    return None
  }
  Some(
    Conic(
      a=plane_point_of(p0),
      apex=plane_point_of(p1),
      b=plane_point_of(p2),
      w~,
    ),
  )
}

///|
/// A segment split at its parameter `t`: the piece before and the piece after.
fn seg_split(s : @values.Seg2, t : Double) -> (@values.Seg2, @values.Seg2)? {
  match s {
    Line(a~, b~) => {
      let m = a + (b - a).scale(t)
      Some((Line(a~, b=m), Line(a=m, b~)))
    }
    Arc(center~, radius~, start~, sweep~) => {
      let first = sweep * t
      Some(
        (
          Arc(center~, radius~, start~, sweep=first),
          Arc(center~, radius~, start=start + first, sweep=sweep - first),
        ),
      )
    }
    Conic(..) => {
      let (l, r) = split_plane_span(span_of(s), t)
      guard conic_of(l) is Some(l) && conic_of(r) is Some(r) else {
        return None
      }
      Some((l, r))
    }
    Cubic(..) => {
      let (l, r) = split_plane_span(span_of(s), t)
      guard l.map(plane_point_of) is [a, b, c, d] &&
        r.map(plane_point_of) is [e, f, g, h] else {
        return None
      }
      Some((Cubic(p0=a, p1=b, p2=c, p3=d), Cubic(p0=e, p1=f, p2=g, p3=h)))
    }
    Bezier(_) => {
      let (l, r) = split_plane_span(span_of(s), t)
      Some((Bezier(l.map(plane_point_of)), Bezier(r.map(plane_point_of))))
    }
  }
}

///|
/// A segment's length, or no less than it (a Bézier's control polygon).
fn seg_reach(s : @values.Seg2) -> Double {
  match s {
    Line(_) | Arc(..) => seg_length(s)
    _ => {
      let c = controls(s)
      let mut sum = 0.0
      for i in 1..<c.length() {
        sum = sum + dist(c[i - 1], c[i])
      }
      sum
    }
  }
}

///|
fn translated(s : @values.Seg2, by : @values.Vec2) -> @values.Seg2 {
  match s {
    Line(a~, b~) => Line(a=a + by, b=b + by)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center=center + by, radius~, start~, sweep~)
    Cubic(p0~, p1~, p2~, p3~) =>
      Cubic(p0=p0 + by, p1=p1 + by, p2=p2 + by, p3=p3 + by)
    Conic(a~, apex~, b~, w~) => Conic(a=a + by, apex=apex + by, b=b + by, w~)
    Bezier(p) => Bezier(p.map(q => q + by))
  }
}

///|
/// The loop, and the point it was moved by so that sums about the origin keep their precision:
/// one far from the origin for its size is moved to its first point.
fn about_start(
  segs : Array[@values.Seg2],
) -> (Array[@values.Seg2], @values.Vec2) {
  let zero = v2(0.0, 0.0)
  guard segs.get(0) is Some(first) else { return (segs, zero) }
  let o = seg_start(first)
  if dist(o, zero) <= FAR_LOOP * sum_of(segs.map(seg_reach)) {
    return (segs, zero)
  }
  let back = o.scale(-1.0)
  (segs.map(s => translated(s, back)), o)
}

///|
/// `θ - sin θ`, and whether it was read directly.
fn theta_less_sine(theta : Double) -> (Double, Bool) {
  if theta.abs() >= 0.5 {
    return (theta - @det.sin(theta), true)
  }
  let t2 = theta * theta
  let mut f = 1.0
  for d in [210.0, 156.0, 110.0, 72.0, 42.0, 20.0] {
    f = 1.0 - t2 / d * f
  }
  (theta * t2 / 6.0 * f, false)
}

///|
/// The area between a rational quadratic arc of middle weight `w` and its chord, over its
/// control triangle's.
fn conic_factor(w : Double) -> Double? {
  if !(w.is_finite() && w > 1.0e-9 && w < 1.0e9) {
    return None
  }
  let e = 1.0 - w
  if e.abs() <= 0.5 {
    let mut beta = 1.0 / 3.0
    let mut power = 1.0
    let mut sum = 0.0
    for k in 0..<60 {
      let kf = k.to_double()
      sum = sum + (kf + 1.0) * power * beta
      power = power * (2.0 * e)
      beta = beta *
        ((kf + 3.0) * (kf + 1.0) / ((2.0 * kf + 4.0) * (2.0 * kf + 5.0)))
    }
    return Some(2.0 * w * sum)
  }
  let f = if w < 1.0 {
    let phi = @det.acos(w)
    let s = @det.sin(phi)
    w * (phi - w * s) / (s * s * s)
  } else {
    let psi = @det.acosh(w)
    let s = @det.sinh(psi)
    w * (w * s - psi) / (s * s * s)
  }
  if f.is_finite() {
    Some(f)
  } else {
    None
  }
}

///|
/// The arc-to-chord region of a rational quadratic arc of weight `w`: its area over the control
/// triangle's, and its centroid's share of the median from the chord's midpoint to the apex.
fn conic_segment(w : Double) -> (Double, Double)? {
  guard conic_factor(w) is Some(f) else { return None }
  let e = 1.0 - w
  let lifted = if e.abs() <= 0.5 {
    let mut beta = 1.0 / 20.0
    let mut power = 1.0
    let mut sum = 0.0
    for k in 1..<60 {
      let kf = k.to_double()
      sum = sum + 2.0 * (kf + 1.0) * power * beta
      power = power * (2.0 * e)
      beta = beta *
        ((kf + 3.0) * (kf + 1.0) / ((2.0 * kf + 4.0) * (2.0 * kf + 5.0)))
    }
    (-2.0 / 3.0 + 2.0 * w * sum) / -(1.0 + w)
  } else {
    (f - 2.0 / 3.0) / (w * w - 1.0)
  }
  let share = w * w * lifted / f
  if share.is_finite() {
    Some((f, share))
  } else {
    None
  }
}

///|
/// A segment's term of Green's integral; not a number where it has none.
fn area_term(s : @values.Seg2) -> Double {
  match s {
    Line(a~, b~) => (a.x * b.y - a.y * b.x) * 0.5
    Arc(center=c, radius=r, start~, sweep~) => {
      // two readings, about the centre and from the chord: the one with the smaller bound
      let end = start + sweep
      let (s0, c0) = (@det.sin(start), @det.cos(start))
      let (s1, c1) = (@det.sin(end), @det.cos(end))
      let turned = r * r * sweep + r * c.x * (s1 - s0) + -(r * c.y * (c1 - c0))
      let size = r * r * sweep.abs() + 2.0 * r * (c.x.abs() + c.y.abs())
      let turn = gamma(1) * r * end.abs()
      let about = (gamma(16) * size + turn * (c.x.abs() + c.y.abs())) * 0.5
      let (a, b) = (seg_start(s), seg_end(s))
      let (p, q) = (a.x * b.y, a.y * b.x)
      let ax = gamma(4) * (c.x.abs() + r)
      let ay = gamma(4) * (c.y.abs() + r)
      let (bx, by) = (ax + turn, ay + turn)
      let ends = ax * b.y.abs() +
        ay * b.x.abs() +
        bx * a.y.abs() +
        by * a.x.abs() +
        ax * by +
        ay * bx
      let (g, direct) = theta_less_sine(sweep)
      let segment = r * r * g * 0.5
      let seg_err = gamma(24) *
        r *
        r *
        0.5 *
        (g.abs() + (if direct { sweep.abs() + 1.0 } else { 0.0 }))
      let value = (p - q) * 0.5 + segment
      let chord = gamma(3) * (p.abs() + q.abs()) * 0.5 +
        ends * 0.5 +
        seg_err +
        gamma(2) * value.abs()
      if chord < about {
        value
      } else {
        turned * 0.5
      }
    }
    Conic(a~, apex~, b~, w~) => {
      let tri = cross2(apex - a, b - a) * 0.5
      match conic_factor(w) {
        Some(f) => (a.x * b.y - a.y * b.x) * 0.5 + tri * f
        None => @double.not_a_number
      }
    }
    _ => {
      // Green's integral of the Bézier by its Bernstein products
      let c = controls(s)
      let n = c.length() - 1
      if n < 1 {
        return @double.not_a_number
      }
      let d = Array::makei(n, i => (c[i + 1] - c[i]).scale(n.to_double()))
      let mut sum = 0.0
      for i in 0..<=n {
        for j in 0..<n {
          let f = @nurbs.binomial(n, i) *
            @nurbs.binomial(n - 1, j) /
            @nurbs.binomial(2 * n - 1, i + j)
          sum = sum + (c[i].x * d[j].y - c[i].y * d[j].x) * f
        }
      }
      sum / (2 * n).to_double() * 0.5
    }
  }
}

///|
/// A loop's signed area (counter-clockwise positive).
fn loop_area(segs : Array[@values.Seg2]) -> Double {
  sum_of(about_start(segs).0.map(area_term))
}

///|
/// A loop's centroid by area; with no area, the mean of its vertices.
fn loop_centroid(segs : Array[@values.Seg2]) -> @values.Vec2 {
  let (near, o) = about_start(segs)
  let area = loop_area(segs)
  let mut sx = 0.0
  let mut sy = 0.0
  let chord = (a : @values.Vec2, b : @values.Vec2) => {
    (
      (b.y - a.y) / 6.0 * (a.x * a.x + a.x * b.x + b.x * b.x),
      -(b.x - a.x) / 6.0 * (a.y * a.y + a.y * b.y + b.y * b.y),
    )
  }
  for s in near {
    match s {
      Line(a~, b~) => {
        let (x, y) = chord(a, b)
        sx = sx + x
        sy = sy + y
        continue
      }
      Conic(a~, apex~, b~, w~) =>
        if conic_segment(w) is Some((f, share)) {
          let (x, y) = chord(a, b)
          let mid = (a + b).scale(0.5)
          let c = mid + (apex - mid).scale(share)
          let region = cross2(apex - a, b - a) * 0.5 * f
          sx = sx + (x + region * c.x)
          sy = sy + (y + region * c.y)
          continue
        }
      _ => ()
    }
    sx = sx +
      integrate(t => {
        let p = seg_point(s, t)
        0.5 * p.x * p.x * seg_derivative(s, t).y
      })
    sy = sy -
      integrate(t => {
        let p = seg_point(s, t)
        0.5 * p.y * p.y * seg_derivative(s, t).x
      })
  }
  let c = v2(sx * (1.0 / area), sy * (1.0 / area))
  if area.abs() > 0.0 && finite2(c) {
    return o + c
  }
  let n = if near.length() > 1 { near.length() } else { 1 }
  let mut sum = v2(0.0, 0.0)
  for s in near {
    sum = sum + seg_start(s)
  }
  o + sum.scale(1.0 / n.to_double())
}

///|
/// Whether the loop is one full circle: arcs of one centre and radius, each starting where the
/// one before ends, all turning the same way, and together once round.
fn is_circle(segs : Array[@values.Seg2]) -> Bool {
  guard segs.get(0) is Some(Arc(center=c, radius=r, sweep=w, ..)) else {
    return false
  }
  let mut turned = 0.0
  let mut last : Double? = None
  for s in segs {
    guard s is Arc(center~, radius~, start~, sweep~) else { return false }
    if !(dist(center, c) < 1.0e-9 &&
      (radius - r).abs() < 1.0e-9 &&
      sweep * w > 0.0) {
      return false
    }
    if last is Some(end) {
      let gap = rem_euclid(start - end, TAU)
      if !(fmin(gap, TAU - gap) < 1.0e-9) {
        return false
      }
    }
    turned = turned + sweep
    last = Some(start + sweep)
  }
  (turned.abs() - TAU).abs() < 1.0e-9
}

///|
/// The parameter of the point of `s` nearest the plane point `p`; for a curve (neither a line
/// nor an arc), of the polyline through its points at the parameters k / `CHORDS`.
fn nearest(
  s : @values.Seg2,
  chord : Array[@values.Vec2],
  p : @values.Vec2,
) -> Double {
  match s {
    Line(a~, b~) => {
      let d = b - a
      let t = dot2(p - a, d) / len2(d)
      if t.is_finite() {
        clamp(t, 0.0, 1.0)
      } else {
        0.0
      }
    }
    Arc(center~, start~, sweep~, ..) => {
      let w = sweep.abs()
      if !(w > 0.0) || dist(p, center) == 0.0 {
        return 0.5
      }
      // how far round the arc, in its direction of travel, the point's direction lies
      let along = (angle2(p - center) - start) *
        (if sweep < 0.0 { -1.0 } else { 1.0 })
      let u = rem_euclid(along, TAU)
      if u <= w {
        u / w
      } else if TAU - u < u - w {
        0.0
      } else {
        1.0
      }
    }
    _ => {
      let mut least = @double.infinity
      let mut best = 0.0
      let n = CHORDS.to_double()
      let of = (k : Int32) => {
        chord.get(k).unwrap_or_else(() => seg_point(s, k.to_double() / n))
      }
      for k in 0..<CHORDS {
        let t0 = k.to_double() / n
        let t1 = (k + 1).to_double() / n
        let a = of(k)
        let d = of(k + 1) - a
        let u = clamp(dot2(p - a, d) / len2(d), 0.0, 1.0)
        let u = if u.is_finite() { u } else { 0.0 }
        let gap = dist(p, a + d.scale(u))
        if gap < least {
          least = gap
          best = t0 + (t1 - t0) * u
        }
      }
      best
    }
  }
}

///|
/// The parameter of the point of `s` nearest `p`, and how far it is: a line's and an arc's in
/// closed form, a curve's by golden-section search from the nearest of 64 even points.
fn nearest_closely(s : @values.Seg2, p : @values.Vec2) -> (Double, Double) {
  let d = (t : Double) => dist(seg_point(s, t), p)
  let t = if is_plain(s) {
    nearest(s, [], p)
  } else {
    let mut k = 0
    let mut least = d(0.0)
    for a in 1..<=64 {
      let x = d(a.to_double() / 64.0)
      if total_cmp(x, least) < 0 {
        least = x
        k = a
      }
    }
    let step = 1.0 / 64.0
    let mut lo = fmax(k.to_double() * step - step, 0.0)
    let mut hi = fmin(k.to_double() * step + step, 1.0)
    let g = 0.5 * (5.0.sqrt() - 1.0)
    for _ in 0..<80 {
      let x = hi - g * (hi - lo)
      let y = lo + g * (hi - lo)
      if d(x) < d(y) {
        hi = y
      } else {
        lo = x
      }
    }
    0.5 * (lo + hi)
  }
  (t, d(t))
}
