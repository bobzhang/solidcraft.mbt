// `sketch.rs`, the part on the curves of a sketch segment (`Seg2`): its ends,
// points, end directions, reversal, polyline and box, and de Casteljau in the
// plane. What the rest of that file says of planes, `plane_geom.mbt` has.
//
// The original keeps a Bézier segment as a fixed array of `MAX_BEZIER_CTRL` points
// and its degree; here it is the list of its control points. A list longer than
// `MAX_BEZIER_CTRL` is cut there, as the original holds the degree to
// `MAX_BEZIER_DEGREE`; an empty one is a point at the origin.

///|
/// Smallest radius, positive curve weight or absolute sweep accepted when checking
/// a sketch curve.
pub const MIN_POSITIVE : Double = 1.0e-12

///|
/// Rust's `f64::copysign`: `x` with the sign of `sign`.
fn copysign(x : Double, sign : Double) -> Double {
  let top = 0x8000000000000000UL
  ((x.reinterpret_as_uint64() & (top ^ 0xffffffffffffffffUL)) |
  (sign.reinterpret_as_uint64() & top)).reinterpret_as_double()
}

///|
/// Rust's `f64::signum`: 1 or -1, by the sign bit; NaN for NaN. (Core's gives 0 for
/// a zero.)
fn signum(x : Double) -> Double {
  if x.is_nan() {
    x
  } else {
    copysign(1.0, x)
  }
}

///|
/// The control points a Bézier segment uses: the first `MAX_BEZIER_CTRL` of `p`.
pub fn bezier_controls(p : ArrayView[@values.Vec2]) -> ArrayView[@values.Vec2] {
  p.clamped_view(end=@values.MAX_BEZIER_CTRL)
}

///|
/// The sketch point `q` of plane `p` in space as a homogeneous point of weight `w`:
/// the form a rational spline's control points take.
pub fn plane_to_world_weighted(
  p : @values.Plane,
  q : @values.Vec2,
  w : Double,
) -> HPoint {
  HPoint::weighted(p.to_world(q), w)
}

///|
/// De Casteljau on plane control points at `t`: the point, and the control points
/// of the parts before and after it. The origin and no points for none.
pub fn casteljau(
  c : ArrayView[@values.Vec2],
  t : Double,
) -> (@values.Vec2, Array[@values.Vec2], Array[@values.Vec2]) {
  let left : Array[@values.Vec2] = []
  let right : Array[@values.Vec2] = []
  let mut w = c.to_owned()
  while (w.get(0), w.last()) is (Some(first), Some(last)) {
    left.push(first)
    right.push(last)
    w = Array::makei(w.length() - 1, i => w[i].lerp(w[i + 1], t))
  }
  right.rev_in_place()
  (left.last().unwrap_or(@values.vec2_zero), left, right)
}

///|
/// The point of a circle at `angle`.
fn on_circle(
  center : @values.Vec2,
  radius : Double,
  angle : Double,
) -> @values.Vec2 {
  center + from_angle(angle).scale(radius)
}

///|
/// Where the segment starts.
pub fn seg_start(s : @values.Seg2) -> @values.Vec2 {
  match s {
    Line(a~, ..) | Conic(a~, ..) => a
    Cubic(p0~, ..) => p0
    Bezier(p) => p.get(0).unwrap_or(@values.vec2_zero)
    Arc(center~, radius~, start~, ..) => on_circle(center, radius, start)
  }
}

///|
/// Where the segment ends.
pub fn seg_end(s : @values.Seg2) -> @values.Vec2 {
  match s {
    Line(b~, ..) | Conic(b~, ..) => b
    Cubic(p3~, ..) => p3
    Bezier(p) => bezier_controls(p).last().unwrap_or(@values.vec2_zero)
    Arc(center~, radius~, start~, sweep~) =>
      on_circle(center, radius, start + sweep)
  }
}

///|
/// The point at parameter `t` (0…1).
pub fn seg_point_at(s : @values.Seg2, t : Double) -> @values.Vec2 {
  match s {
    Line(a~, b~) => a.lerp(b, t)
    Arc(center~, radius~, start~, sweep~) =>
      on_circle(center, radius, start + sweep * t)
    Cubic(p0~, p1~, p2~, p3~) => {
      let u = 1.0 - t
      p0.scale(u * u * u) +
      p1.scale(3.0 * u * u * t) +
      p2.scale(3.0 * u * t * t) +
      p3.scale(t * t * t)
    }
    Conic(a~, apex~, b~, w~) => {
      let u = 1.0 - t
      let d = u * u + 2.0 * w * u * t + t * t
      (a.scale(u * u) + apex.scale(2.0 * w * u * t) + b.scale(t * t)).over(
        d.fmax(1.0e-300),
      )
    }
    Bezier(p) => casteljau(bezier_controls(p), t).0
  }
}

///|
/// The first of `ways` that has a direction, made unit; x when none has.
fn first_direction(ways : ArrayView[@values.Vec2]) -> @values.Vec2 {
  for way in ways {
    if way.normalized() is Some(unit) {
      return unit
    }
  }
  @values.vec2_x
}

///|
/// The unit direction the segment leaves its start in (x for a segment with none).
pub fn seg_start_tangent(s : @values.Seg2) -> @values.Vec2 {
  match s {
    Line(a~, b~) => first_direction([b - a])
    Arc(start~, sweep~, ..) =>
      Vec2Geom::perp(from_angle(start)).scale(signum(sweep))
    Cubic(p0~, p1~, p2~, ..) => first_direction([p1 - p0, p2 - p0])
    Conic(a~, apex~, b~, ..) => first_direction([apex - a, b - a])
    Bezier(p) => {
      let first = seg_start(s)
      first_direction(bezier_controls(p).map(q => q - first))
    }
  }
}

///|
/// The unit direction the segment arrives at its end in (x for a segment with
/// none).
pub fn seg_end_tangent(s : @values.Seg2) -> @values.Vec2 {
  match s {
    Line(a~, b~) => first_direction([b - a])
    Arc(start~, sweep~, ..) =>
      Vec2Geom::perp(from_angle(start + sweep)).scale(signum(sweep))
    Cubic(p1~, p2~, p3~, ..) => first_direction([p3 - p2, p3 - p1])
    Conic(a~, apex~, b~, ..) => first_direction([b - apex, b - a])
    Bezier(p) => {
      let last = seg_end(s)
      let ways = bezier_controls(p).map(q => last - q)
      ways.rev_in_place()
      first_direction(ways)
    }
  }
}

///|
/// The segment the other way round.
pub fn seg_reversed(s : @values.Seg2) -> @values.Seg2 {
  match s {
    Line(a~, b~) => Line(a=b, b=a)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center~, radius~, start=start + sweep, sweep=-sweep)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=p3, p1=p2, p2=p1, p3=p0)
    Conic(a~, apex~, b~, w~) => Conic(a=b, apex~, b=a, w~)
    Bezier(p) => {
      let q = bezier_controls(p).to_owned()
      q.rev_in_place()
      Bezier(q)
    }
  }
}

///|
/// How many chords (fractional) keep a polyline of the segment within `tol` of it.
pub fn seg_chords(s : @values.Seg2, tol : Double) -> Double {
  // A chord over 1/k of t strays at most an eighth of the second derivative's bound
  // over k².
  let bound = (d2 : Double) => @det.sqrt(d2 / (8.0 * tol))
  // The second difference of three control points.
  let bend = (a : @values.Vec2, b : @values.Vec2, c : @values.Vec2) => {
    (a - b.scale(2.0) + c).len()
  }
  match s {
    Line(..) => 1.0
    Arc(radius~, sweep~, ..) =>
      sweep.abs() /
      (if tol < radius {
        2.0 * @det.acos((1.0 - tol / radius).clamp(min=-1.0, max=1.0))
      } else {
        @values.TAU / 8.0
      })
    Cubic(p0~, p1~, p2~, p3~) =>
      bound(bend(p0, p1, p2).fmax(bend(p1, p2, p3)) * 6.0)
    Conic(a~, apex~, b~, w~) => bound(bend(a, apex, b) * 2.0 * w.fmax(1.0))
    Bezier(p) => {
      // Second derivative ≤ n(n−1) × the largest second difference of the controls.
      let c = bezier_controls(p)
      let n = (c.length() - 1).to_double()
      let mut widest = 0.0
      for i in 2..<c.length() {
        widest = widest.fmax(bend(c[i - 2], c[i - 1], c[i]))
      }
      bound(widest * n * (n - 1.0))
    }
  }
}

///|
/// Points along the segment from its start to its end, every chord within `tol` of
/// it (at most 4096 chords).
pub fn seg_polyline(s : @values.Seg2, tol : Double) -> Array[@values.Vec2] {
  if s is Line(a~, b~) {
    return [a, b]
  }
  let tol = (if s is Arc(radius~, ..) {
    tol.fmax(radius.abs() * 1.0e-6)
  } else {
    tol
  }).fmax(1.0e-9)
  let n = seg_chords(s, tol).ceil().to_int().clamp(min=2, max=4096)
  Array::makei(n + 1, i => seg_point_at(s, i.to_double() / n.to_double()))
}

///|
/// A box `(low, high)` round every point `seg_point_at` gives on the segment for
/// `t` in 0…1, before round-off: a line's ends, an arc's whole circle, the control
/// points of a cubic, of a Bézier and of a conic of weight >= 0 (each point is a
/// mix of them with weights >= 0 that sum to 1). `None` when one of those is not
/// finite, or for a conic of another weight.
pub fn seg_hull(s : @values.Seg2) -> (@values.Vec2, @values.Vec2)? {
  let points : ArrayView[@values.Vec2] = match s {
    Line(a~, b~) => [a, b]
    Arc(center~, radius~, ..) => {
      let r = @values.vec2(radius.abs(), radius.abs())
      [center - r, center + r]
    }
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    Conic(a~, apex~, b~, w~) =>
      if w >= 0.0 && w.is_finite() {
        [a, apex, b]
      } else {
        return None
      }
    Bezier([]) => [@values.vec2_zero]
    Bezier(p) => bezier_controls(p)
  }
  let mut low = @values.vec2(@double.infinity, @double.infinity)
  let mut high = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  for p in points {
    if !p.is_finite() {
      return None
    }
    low = { x: low.x.fmin(p.x), y: low.y.fmin(p.y), }
    high = { x: high.x.fmax(p.x), y: high.y.fmax(p.y), }
  }
  Some((low, high))
}

///|
/// The box round the segments' `seg_hull`s, grown by `pad` and by 1e-9 of (1 + its
/// largest coordinate) for the round-off of the points: every point `seg_point_at`
/// computes on them for `t` in 0…1 lies in it at least `pad` from its sides. `None`
/// for no segment, a segment without a hull, or a box that is not finite.
pub fn segs_reach(
  segs : ArrayView[@values.Seg2],
  pad : Double,
) -> (@values.Vec2, @values.Vec2)? {
  let mut low = @values.vec2(@double.infinity, @double.infinity)
  let mut high = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  for s in segs {
    guard seg_hull(s) is Some((l, h)) else { return None }
    low = { x: low.x.fmin(l.x), y: low.y.fmin(l.y), }
    high = { x: high.x.fmax(h.x), y: high.y.fmax(h.y), }
  }
  let extent = low.x
    .abs()
    .fmax(low.y.abs())
    .fmax(high.x.abs())
    .fmax(high.y.abs())
  let d = pad + 1.0e-9 * (1.0 + extent)
  let low = low - @values.vec2(d, d)
  let high = high + @values.vec2(d, d)
  if low.x <= high.x && low.y <= high.y && low.is_finite() && high.is_finite() {
    Some((low, high))
  } else {
    None
  }
}

///|
/// Whether a point `seg_point_at` computes on `s` can lie within `near` of a point
/// on `other`: `false` only when the boxes round them (`segs_reach`, the one of
/// `other` grown by `near`) are apart, so no point of `s` comes that close to
/// `other`. `true` when either has no box, as nothing can then be ruled out.
pub fn segs_may_meet(
  s : @values.Seg2,
  other : @values.Seg2,
  near : Double,
) -> Bool {
  guard segs_reach([s], 0.0) is Some((low, high)) &&
    segs_reach([other], near) is Some((other_low, other_high)) else {
    return true
  }
  low.x <= other_high.x &&
  other_low.x <= high.x &&
  low.y <= other_high.y &&
  other_low.y <= high.y
}
