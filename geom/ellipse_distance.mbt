// `ellipse_distance.rs`: the closest points between an ellipse, whole or over a
// range of its parameter, and a point, a segment, a circle or circular arc, an
// unbounded plane or another whole ellipse, on the ellipse itself rather than on a
// polyline drawn through it. (Its `Target`, `Closest`, `Cancelled`, `closest`,
// `closest_over` and constants have `Ellipse`, `ellipse_` or `ELLIPSE_` before
// their names here.)
//
// The ellipse is `c + u·cos t + v·sin t`, over `t` in `[lo, hi]` (at most one turn).
//
// - A point: Eberly's robust distance to an ellipse, the bracketed root of the
//   quartic in the ellipse's own axes (D. Eberly, "Distance from a Point to an
//   Ellipse, an Ellipsoid, or a Hyperellipsoid", Geometric Tools, 2013). It is
//   global by construction. A point off the ellipse's plane uses its projection
//   onto it; the height adds in quadrature. Over a range that leaves out Eberly's
//   foot, the branch-and-bound below.
// - A plane: the signed height of the ellipse over it is `h + R·cos(t − φ)`, so the
//   least distance is `max(0, |h| − R)`, a closed form. Over a range that leaves out
//   where it is reached, the branch-and-bound below.
// - A segment, a circle or arc, or another ellipse: a certified branch-and-bound over
//   `t`. The distance from a moving point to a fixed set is 1-Lipschitz in the point,
//   and on an interval of `t` the point moves at most `L` per radian, its greatest
//   speed there (see `Ellipse::speed_bound`). So on an interval of width `w`, the
//   distance at its middle minus `L·w/2` is a lower bound for the whole interval. The
//   search splits the interval with the least lower bound until the best distance
//   found is within `ELLIPSE_TOLERANCE` times the ellipse's size of the least lower
//   bound, or until `ELLIPSE_SPLIT_CAP` splits. The point of the other set nearest a
//   point of the ellipse is a closed form for a segment, a circle and an arc, and
//   Eberly's for another ellipse. The caller's `cancelled` is asked every
//   `ELLIPSE_CANCEL_POLL` splits, so a live measurement stays cancellable. Where the
//   bound closes the answer is certified (up to the rounding of each distance, a few
//   ulps of the coordinates, far below the tolerance); where the cap stops it,
//   `certified` is false and `gap` says how much lower the true distance could still
//   be.

///|
/// An ellipse: its centre and its semi-major and semi-minor axis vectors.
#derive(Eq, Debug)
pub(all) struct Ellipse {
  /// The centre.
  center : @values.Vec3
  /// From the centre to the end of the major axis (any axis will do: the two need
  /// only be perpendicular).
  u : @values.Vec3
  /// From the centre to the end of the other axis.
  v : @values.Vec3
}

///|
/// What an ellipse is measured against.
#derive(Eq, Debug)
pub(all) enum EllipseTarget {
  /// A point.
  Point(@values.Vec3)
  /// The segment between two points.
  Segment(@values.Vec3, @values.Vec3)
  /// A whole circle: its centre, the normal of its plane and its radius.
  Circle(center~ : @values.Vec3, axis~ : UnitVec3, radius~ : Double)
  /// A circular arc: from `center + radius·start`, `angle` radians round `axis` by
  /// the right hand. `start` is the unit direction from the centre to its start,
  /// perpendicular to `axis`; `angle` is in `(0, 2π]`.
  Arc(
    center~ : @values.Vec3,
    axis~ : UnitVec3,
    start~ : @values.Vec3,
    radius~ : Double,
    angle~ : Double,
  )
  /// A plane that runs on for ever (a datum plane): a point on it and its normal.
  Plane(point~ : @values.Vec3, normal~ : UnitVec3)
  /// Another whole ellipse.
  Ellipse(Ellipse)
}

///|
/// The closest points of an ellipse and a target, and whether the search proved
/// them closest.
#derive(Eq, Debug)
pub(all) struct EllipseClosest {
  /// The distance between `on_ellipse` and `on_target`.
  distance : Double
  /// The point on the ellipse.
  on_ellipse : @values.Vec3
  /// The point on the target.
  on_target : @values.Vec3
  /// The ellipse's parameter `t` at `on_ellipse`, within the range asked.
  parameter : Double
  /// True where a closed form gave the answer or the search's lower bound closed to
  /// within `ELLIPSE_TOLERANCE` of it; false where the search stopped at
  /// `ELLIPSE_SPLIT_CAP` first.
  certified : Bool
  /// How much lower than `distance` the true closest distance could be: 0 for a
  /// closed form, at most `ELLIPSE_TOLERANCE` times the ellipse's size where
  /// certified, and the bound left open where not.
  gap : Double
}

///|
/// How close the branch-and-bound's best distance must come to its least lower
/// bound, relative to the ellipse's size (its greatest speed in `t`, the semi-major
/// axis for perpendicular axes).
pub const ELLIPSE_TOLERANCE : Double = 1.0e-9

///|
/// The most intervals the branch-and-bound splits before it gives up on closing the
/// bound. Real cases close in at most about 160 000 (a line nearly along a 500 by
/// 100 ellipse's flat side); what can't close is a distance that is the same all
/// round, such as a round ellipse against a circle about the same centre, where
/// every interval must shrink to the tolerance.
pub const ELLIPSE_SPLIT_CAP : Int32 = 400000

///|
/// The intervals a whole turn's search starts from (a range, its share, at least
/// one).
const ELLIPSE_START : Int32 = 64

///|
/// Splits between two asks of the caller's `cancelled`.
pub const ELLIPSE_CANCEL_POLL : Int32 = 1024

///|
/// The search was stopped by its caller's `cancelled`.
#derive(Eq, Debug)
pub(all) suberror EllipseCancelled

///|
/// Golden-section steps that polish the best parameter once the bound has closed:
/// each keeps 0.618 of the bracket, so 100 take it far below rounding.
const POLISH_STEPS : Int32 = 100

///|
/// The most bisection steps of Eberly's root: one per bit of a double's range. The
/// bisection stops sooner, once the midpoint equals an end.
const ROOT_STEPS : Int32 = 1100

///|
/// The ellipse in the plane through `center` with normal `normal`, its major axis
/// running to `major_end` and its other semi-axis `minor_radius` long, as a sketch
/// draws one. `None` for a major axis of no length or along the normal.
pub fn Ellipse::in_plane(
  center : @values.Vec3,
  major_end : @values.Vec3,
  normal : UnitVec3,
  minor_radius : Double,
) -> Ellipse? {
  let u = major_end - center
  guard normal.vec().cross(u).normalized() is Some(way) else { return None }
  let v = way.scale(minor_radius)
  if u.is_finite() && v.is_finite() {
    Some({ center, u, v, })
  } else {
    None
  }
}

///|
/// The ellipse `origin + a·cos t·x_axis + b·sin t·y_axis`, as an ellipse record has
/// it (the same parameter).
pub fn Ellipse::from_frame(
  origin : @values.Vec3,
  x_axis : @values.Vec3,
  y_axis : @values.Vec3,
  a : Double,
  b : Double,
) -> Ellipse {
  { center: origin, u: x_axis.scale(a), v: y_axis.scale(b), }
}

///|
/// The point at parameter `t`: `c + u·cos t + v·sin t`.
pub fn Ellipse::at(self : Ellipse, t : Double) -> @values.Vec3 {
  self.center + self.u.scale(@det.cos(t)) + self.v.scale(@det.sin(t))
}

///|
/// The ellipse's own axes: the semi-axis lengths `a ≥ b ≥ 0` and the unit vectors
/// along them. The major direction is `None` for an ellipse shrunk to its centre,
/// the minor one for an ellipse flattened to a segment. `u` and `v` need not be
/// perpendicular: turning `t` by `½·atan2(2u·v, |u|² − |v|²)` makes them so.
fn Ellipse::axes(
  self : Ellipse,
) -> (Double, Double, @values.Vec3?, @values.Vec3?) {
  let { u, v, .. } = self
  let uu = u.len2()
  let vv = v.len2()
  let uv = u.dot(v)
  let (major, minor) = if uv == 0.0 {
    if vv > uu {
      (v, u)
    } else {
      (u, v)
    }
  } else {
    let (s, c) = @det.sin_cos(0.5 * @det.atan2(2.0 * uv, uu - vv))
    (u.scale(c) + v.scale(s), v.scale(c) - u.scale(s))
  }
  (major.len(), minor.len(), major.normalized(), minor.normalized())
}

///|
/// The point of the ellipse nearest `p`, by Eberly's robust method in the ellipse's
/// own axes: global, with no sampling. A point off the ellipse's plane is measured
/// by its projection onto it.
pub fn Ellipse::nearest(self : Ellipse, p : @values.Vec3) -> @values.Vec3 {
  let (a, b, du, dv) = self.axes()
  let w = p - self.center
  guard du is Some(du) else { return self.center }
  let x = w.dot(du)
  guard dv is Some(dv) else {
    // `a` is finite and above zero, as the major axis has a direction.
    return self.center + du.scale(x.clamp(min=-a, max=a))
  }
  let y = w.dot(dv)
  let (qx, qy) = nearest_in_quadrant(a, b, x.abs(), y.abs())
  self.center + du.scale(copysign(qx, x)) + dv.scale(copysign(qy, y))
}

///|
/// The parameter `t` of a point `q` on the ellipse: `cos t` and `sin t` solve
/// `u·cos t + v·sin t = q − c` in the least-squares sense. `None` for an ellipse
/// with no area (its axes parallel, or one of no length), where `t` is not fixed by
/// the point.
fn Ellipse::param_of(self : Ellipse, q : @values.Vec3) -> Double? {
  let w = q - self.center
  let uu = self.u.len2()
  let vv = self.v.len2()
  let uv = self.u.dot(self.v)
  let det = uu * vv - uv * uv
  if det.is_nan() || det <= 1.0e-24 * uu * vv {
    return None
  }
  let wu = w.dot(self.u)
  let wv = w.dot(self.v)
  let c = (vv * wu - uv * wv) / det
  let s = (uu * wv - uv * wu) / det
  let t = @det.atan2(s, c)
  if t.is_finite() {
    Some(t)
  } else {
    None
  }
}

///|
/// The most the point moves per radian while `t` runs over `[lo, hi]`. Its speed
/// squared is `|u|²sin²t + |v|²cos²t − 2u·v·sin t·cos t`, at most
/// `|u|²S² + |v|²C² + 2|u·v|·S·C` with `S` and `C` the greatest `|sin t|` and
/// `|cos t|` on the interval. Over a whole turn this is at most `max(|u|, |v|)` for
/// perpendicular axes.
fn Ellipse::speed_bound(self : Ellipse, lo : Double, hi : Double) -> Double {
  let uu = self.u.len2()
  let vv = self.v.len2()
  let uv = self.u.dot(self.v).abs()
  let s = greatest_abs(@det.sin, lo, hi, FRAC_PI_2)
  let c = greatest_abs(@det.cos, lo, hi, 0.0)
  @det.sqrt(uu * s * s + vv * c * c + 2.0 * uv * s * c)
}

///|
/// The greatest `|g(t)|` for `t` in `[lo, hi]`, where `g` is `sin` or `cos`, whose
/// `|g|` reaches 1 at `peak + kπ` and is monotonic between: 1 if the interval holds
/// such a point, else the larger end.
fn greatest_abs(
  g : (Double) -> Double,
  lo : Double,
  hi : Double,
  peak : Double,
) -> Double {
  let k = ((lo - peak) / PI).ceil()
  if peak + k * PI <= hi {
    1.0
  } else {
    g(lo).abs().fmax(g(hi).abs())
  }
}

///|
/// Eberly's nearest point on the ellipse `x²/e0² + y²/e1² = 1` (`e0 ≥ e1 > 0`) to
/// `(y0, y1)`, both non-negative. The nearest point is
/// `(r0·y0/(s + r0), y1/(s + 1))` with `r0 = (e0/e1)²`, for the one root `s` of
/// `(r0·z0/(s + r0))² + (z1/(s + 1))² = 1` in `[z1 − 1, |(r0·z0, z1)| − 1]`
/// (`z = y/e`), found by bisection; the axes are their own cases.
fn nearest_in_quadrant(
  e0 : Double,
  e1 : Double,
  y0 : Double,
  y1 : Double,
) -> (Double, Double) {
  if y1 > 0.0 {
    if y0 > 0.0 {
      let z0 = y0 / e0
      let z1 = y1 / e1
      let g = z0 * z0 + z1 * z1 - 1.0
      if g == 0.0 {
        return (y0, y1)
      }
      let r0 = e0 / e1 * (e0 / e1)
      let s = quartic_root(r0, z0, z1, g)
      (r0 * y0 / (s + r0), y1 / (s + 1.0))
    } else {
      (0.0, e1)
    }
  } else {
    let numer = e0 * y0
    let denom = e0 * e0 - e1 * e1
    if numer < denom {
      let x = numer / denom
      (e0 * x, e1 * @det.sqrt((1.0 - x * x).fmax(0.0)))
    } else {
      (e0, 0.0)
    }
  }
}

///|
/// The bracketed root of Eberly's equation (see `nearest_in_quadrant`).
fn quartic_root(r0 : Double, z0 : Double, z1 : Double, g : Double) -> Double {
  let n0 = r0 * z0
  let mut s0 = z1 - 1.0
  let mut s1 = if g < 0.0 { 0.0 } else { @det.hypot(n0, z1) - 1.0 }
  let mut s = 0.0
  for _ in 0..<ROOT_STEPS {
    s = 0.5 * (s0 + s1)
    if s == s0 || s == s1 {
      break
    }
    let q0 = n0 / (s + r0)
    let q1 = z1 / (s + 1.0)
    let g = q0 * q0 + q1 * q1 - 1.0
    if g > 0.0 {
      s0 = s
    } else if g < 0.0 {
      s1 = s
    } else {
      break
    }
  }
  s
}

///|
/// The arc from `center + radius·start` running `angle` radians round `axis`,
/// `start` taken across `axis` (its part along it dropped) and to length 1. `None`
/// for a `start` along `axis`, a radius not finite or below 0, or an angle outside
/// `(0, 2π]`.
pub fn EllipseTarget::arc(
  center : @values.Vec3,
  axis : UnitVec3,
  start : @values.Vec3,
  radius : Double,
  angle : Double,
) -> EllipseTarget? {
  let n = axis.vec()
  guard (start - n.scale(start.dot(n))).normalized() is Some(start) else {
    return None
  }
  if center.is_finite() &&
    radius.is_finite() &&
    radius >= 0.0 &&
    angle > 0.0 &&
    angle <= @values.TAU {
    Some(Arc(center~, axis~, start~, radius~, angle~))
  } else {
    None
  }
}

///|
/// The point of the target nearest `p`, in closed form or by Eberly's method:
/// always the global nearest.
fn EllipseTarget::nearest(
  self : EllipseTarget,
  p : @values.Vec3,
) -> @values.Vec3 {
  match self {
    Point(q) => q
    Segment(a, b) => {
      let d = b - a
      let len2 = d.len2()
      if len2.is_nan() || len2 <= 0.0 {
        return a
      }
      a + d.scale(((p - a).dot(d) / len2).clamp(min=0.0, max=1.0))
    }
    Circle(center~, axis~, radius~) => {
      let w = p - center
      let radial = w - axis.vec().scale(w.dot(axis.vec()))
      // A point on the axis is as near every point of the circle: any one will do.
      let way = match radial.normalized() {
        Some(way) => way
        None => axis.any_perp()
      }
      center + way.scale(radius)
    }
    Arc(center~, axis~, start~, radius~, angle~) => {
      // The distance to the point of the circle at angle θ grows with how far θ is
      // round from the point's own angle φ (`h² + ρ² + r² − 2ρr·cos(θ − φ)`), so the
      // arc's nearest point is the circle's where φ is on the arc, and else the end
      // nearer round. A point on the axis is as near every point: the start will do.
      let n = axis.vec()
      let y = n.cross(start)
      let w = p - center
      let radial = w - n.scale(w.dot(n))
      let at = (a : Double) => {
        center + (start.scale(@det.cos(a)) + y.scale(@det.sin(a))).scale(radius)
      }
      if radial.normalized() is None {
        return at(0.0)
      }
      let mut phi = @det.atan2(radial.dot(y), radial.dot(start))
      if phi < 0.0 {
        phi += @values.TAU
      }
      if phi <= angle {
        at(phi)
      } else if phi - angle <= @values.TAU - phi {
        at(angle)
      } else {
        at(0.0)
      }
    }
    Plane(point~, normal~) =>
      p - normal.vec().scale((p - point).dot(normal.vec()))
    Ellipse(e) => e.nearest(p)
  }
}

///|
/// The closest points of the whole ellipse `e` and target `x`, certified where
/// `certified` says so. `None` for numbers that are not finite.
pub fn ellipse_closest(e : Ellipse, x : EllipseTarget) -> EllipseClosest? {
  ellipse_closest_over(e, 0.0, @values.TAU, x, () => false) catch {
    EllipseCancelled => None
  }
}

///|
/// The closest points of ellipse `e` over the range `lo` to `hi` of its parameter
/// (`lo ≤ hi`, at most one turn counted) and target `x`, certified where `certified`
/// says so. `cancelled` is asked every `ELLIPSE_CANCEL_POLL` splits of the search.
/// `None` for a range or numbers that are not finite.
///
/// Raises `EllipseCancelled` once `cancelled` says so.
pub fn ellipse_closest_over(
  e : Ellipse,
  lo : Double,
  hi : Double,
  x : EllipseTarget,
  cancelled : () -> Bool,
) -> EllipseClosest? raise EllipseCancelled {
  ellipse_closest_capped(e, lo, hi, x, ELLIPSE_SPLIT_CAP, cancelled)
}

///|
/// `t` as a parameter in `[lo, hi]` (by whole turns), if it is one: within rounding
/// of an end counts.
fn parameter_within(t : Double, lo : Double, hi : Double) -> Double? {
  let t = lo + rem_euclid(t - lo, @values.TAU)
  let slack = 1.0e-12 * (1.0 + lo.abs().fmax(hi.abs()))
  if t <= hi + slack {
    Some(t.fmin(hi))
  } else if t >= lo + @values.TAU - slack {
    Some(lo)
  } else {
    None
  }
}

///|
/// `ellipse_closest_over` with the branch-and-bound stopped after `cap` splits.
fn ellipse_closest_capped(
  e : Ellipse,
  lo : Double,
  hi : Double,
  x : EllipseTarget,
  cap : Int32,
  cancelled : () -> Bool,
) -> EllipseClosest? raise EllipseCancelled {
  if !(lo.is_finite() && hi.is_finite() && lo <= hi) {
    return None
  }
  let hi = hi.fmin(lo + @values.TAU)
  // A closed form where the range holds where it comes nearest; else the search.
  let quick : EllipseClosest? = match x {
    Point(p) => {
      let q = e.nearest(p)
      if e.param_of(q) is Some(t) && parameter_within(t, lo, hi) is Some(t) {
        Some({
          distance: q.dist(p),
          on_ellipse: q,
          on_target: p,
          parameter: t,
          certified: true,
          gap: 0.0,
        })
      } else {
        None
      }
    }
    Plane(point~, normal~) => {
      let c = ellipse_to_plane(e, point, normal, lo)
      match parameter_within(c.parameter, lo, hi) {
        Some(parameter) => Some({ ..c, parameter, })
        None => None
      }
    }
    _ => None
  }
  let found = match quick {
    Some(c) => c
    None => ellipse_search(e, lo, hi, x, cap, cancelled)
  }
  if found.distance.is_finite() &&
    found.on_ellipse.is_finite() &&
    found.on_target.is_finite() &&
    found.parameter.is_finite() &&
    found.gap.is_finite() {
    Some(found)
  } else {
    None
  }
}

///|
/// The closest points of ellipse `e` and an unbounded plane. The ellipse's signed
/// height over the plane is `h + (n·u)·cos t + (n·v)·sin t = h + R·cos(t − φ)`. It
/// crosses the plane where `|h| ≤ R`, at `cos(t − φ) = −h/R`, and otherwise comes
/// nearest at `t = φ` or `φ + π`, at `|h| − R`. An ellipse parallel to the plane
/// (`R = 0`) is as near everywhere: at `t = lo`.
fn ellipse_to_plane(
  e : Ellipse,
  point : @values.Vec3,
  normal : UnitVec3,
  lo : Double,
) -> EllipseClosest {
  let n = normal.vec()
  let h = (e.center - point).dot(n)
  let nu = e.u.dot(n)
  let nv = e.v.dot(n)
  let r = @det.hypot(nu, nv)
  let (cos_t, sin_t) = if r == 0.0 {
    (@det.cos(lo), @det.sin(lo))
  } else {
    let cp = nu / r
    let sp = nv / r
    if h.abs() >= r {
      // Nearest at the low point (h > 0) or the high point (h < 0): t = φ + π or φ.
      let sign = if h > 0.0 { -1.0 } else { 1.0 }
      (sign * cp, sign * sp)
    } else {
      // Crossing at t = φ + acos(−h/R): cos(t − φ) = κ, sin(t − φ) = √(1 − κ²).
      let k = -h / r
      let sk = @det.sqrt((1.0 - k * k).fmax(0.0))
      (cp * k - sp * sk, sp * k + cp * sk)
    }
  }
  let on_ellipse = e.center + e.u.scale(cos_t) + e.v.scale(sin_t)
  let on_target = on_ellipse - n.scale((on_ellipse - point).dot(n))
  {
    distance: on_ellipse.dist(on_target),
    on_ellipse,
    on_target,
    parameter: @det.atan2(sin_t, cos_t),
    certified: true,
    gap: 0.0,
  }
}

///|
/// An interval of `t` waiting to be split, with the lower bound of the distance over
/// it.
priv struct OpenSpan {
  lower : Double
  lo : Double
  hi : Double
}

///|
/// The spans waiting, the least lower bound first. It is Rust's `BinaryHeap` step
/// for step, so spans of equal bounds come out in the order the original splits them
/// in.
priv struct OpenSpans(Array[OpenSpan])

///|
fn OpenSpans::peek(self : OpenSpans) -> OpenSpan? {
  self.0.get(0)
}

///|
fn OpenSpans::push(self : OpenSpans, span : OpenSpan) -> Unit {
  self.0.push(span)
  self.sift_up(self.0.length() - 1)
}

///|
fn OpenSpans::pop(self : OpenSpans) -> Unit {
  let spans = self.0
  guard spans.pop() is Some(moved) && !spans.is_empty() else { return }
  spans[0] = moved
  // Down to the bottom along the lesser child, then up to its place.
  let end = spans.length()
  let mut at = 0
  let mut child = 1
  while child + 1 < end {
    if total_cmp(spans[child + 1].lower, spans[child].lower) <= 0 {
      child += 1
    }
    spans[at] = spans[child]
    at = child
    child = 2 * at + 1
  }
  if child < end {
    spans[at] = spans[child]
    at = child
  }
  spans[at] = moved
  self.sift_up(at)
}

///|
fn OpenSpans::sift_up(self : OpenSpans, from : Int32) -> Unit {
  let spans = self.0
  let span = spans[from]
  let mut at = from
  while at > 0 {
    let parent = (at - 1) / 2
    if total_cmp(spans[parent].lower, span.lower) <= 0 {
      break
    }
    spans[at] = spans[parent]
    at = parent
  }
  spans[at] = span
}

///|
/// The certified branch-and-bound over `t` in `[lo, hi]` (see the file's notes).
fn ellipse_search(
  e : Ellipse,
  lo : Double,
  hi : Double,
  x : EllipseTarget,
  cap : Int32,
  cancelled : () -> Bool,
) -> EllipseClosest raise EllipseCancelled {
  if cancelled() {
    raise EllipseCancelled
  }
  let f = (t : Double) => {
    let p = e.at(t)
    p.dist(x.nearest(p))
  }
  let tol = ELLIPSE_TOLERANCE * e.speed_bound(0.0, @values.TAU)
  let start = (ELLIPSE_START.to_double() * (hi - lo) / @values.TAU)
    .ceil()
    .to_int()
    .clamp(min=1, max=ELLIPSE_START)
  let step = (hi - lo) / start.to_double()
  // The best parameter, its distance and the width of the interval it was the middle
  // of. The range's ends are looked at too, where an end is nearest.
  let mut best_t = lo
  let mut best_d = f(lo)
  let mut best_width = step
  let at_hi = f(hi)
  if at_hi < best_d {
    best_t = hi
    best_d = at_hi
  }
  let open = OpenSpans([])
  fn visit(a : Double, b : Double) -> Unit {
    let mid = 0.5 * (a + b)
    let d = f(mid)
    if d < best_d {
      best_t = mid
      best_d = d
      best_width = b - a
    }
    let lower = (d - e.speed_bound(a, b) * 0.5 * (b - a)).fmax(0.0)
    if lower < best_d - tol {
      open.push({ lower, lo: a, hi: b, })
    }
  }

  for i in 0..<start {
    let a = lo + step * i.to_double()
    let b = if i + 1 == start { hi } else { lo + step * (i + 1).to_double() }
    visit(a, b)
  }
  let mut splits = 0
  let mut certified = true
  while open.peek() is Some(top) {
    if best_d - top.lower <= tol {
      break
    }
    if splits >= cap {
      certified = false
      break
    }
    if splits % ELLIPSE_CANCEL_POLL == ELLIPSE_CANCEL_POLL - 1 && cancelled() {
      raise EllipseCancelled
    }
    open.pop()
    let mid = 0.5 * (top.lo + top.hi)
    visit(top.lo, mid)
    visit(mid, top.hi)
    splits += 1
  }
  // The least lower bound still open: everything closed off lies above `best − tol`.
  let floor = match open.peek() {
    Some(span) => span.lower
    None => best_d
  }
  // Polish the best parameter within the interval it came from (kept in the range):
  // this only lowers the best distance, so the bound still holds and the gap only
  // shrinks.
  let t = polish(
    f,
    (best_t - best_width).fmax(lo),
    (best_t + best_width).fmin(hi),
    best_t,
    best_d,
  )
  let on_ellipse = e.at(t)
  let on_target = x.nearest(on_ellipse)
  let distance = on_ellipse.dist(on_target)
  {
    distance,
    on_ellipse,
    on_target,
    parameter: t,
    certified,
    gap: (distance - floor).fmax(0.0),
  }
}

///|
/// Golden-section search of `f` over `[lo, hi]`: where it is least, `start` (where
/// it is `at_start`) unless it finds lower.
fn polish(
  f : (Double) -> Double,
  lo : Double,
  hi : Double,
  start : Double,
  at_start : Double,
) -> Double {
  let g = 0.5 * (@det.sqrt(5.0) - 1.0)
  let mut lo = lo
  let mut hi = hi
  let mut x1 = hi - g * (hi - lo)
  let mut x2 = lo + g * (hi - lo)
  let mut f1 = f(x1)
  let mut f2 = f(x2)
  for _ in 0..<POLISH_STEPS {
    if f1 <= f2 {
      hi = x2
      x2 = x1
      f2 = f1
      x1 = hi - g * (hi - lo)
      f1 = f(x1)
    } else {
      lo = x1
      x1 = x2
      f1 = f2
      x2 = lo + g * (hi - lo)
      f2 = f(x2)
    }
  }
  let mut best = start
  let mut least = at_start
  if f1 < least {
    best = x1
    least = f1
  }
  if f2 < least {
    best = x2
  }
  best
}
