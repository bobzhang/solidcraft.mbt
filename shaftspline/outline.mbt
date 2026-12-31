// The outline of the teeth: one tooth in arcs, lines, curves given by points and splines, turned
// around the axis once for each tooth. An outline that is made is closed, runs counter-clockwise,
// does not cross itself, and keeps its tolerance by proof. Ported from
// `crates/feature-shaft-spline/src/outline.rs`.

///|
/// What a piece of a tooth is for.
#derive(Eq, Debug)
pub(all) enum Role {
  Flank
  Fillet
  Tip
  Root
}

///|
#derive(Eq, Debug)
pub(all) enum Piece {
  /// From the angle `start` on, by `sweep` (rad), counter-clockwise if positive.
  Arc(
    centre~ : @values.Vec2,
    radius~ : Double,
    start~ : Double,
    sweep~ : Double,
    role~ : Role,
  )
  Line(from~ : @values.Vec2, to~ : @values.Vec2, role~ : Role)
  Curve(points~ : Array[@values.Vec2], role~ : Role)
  Spline(
    degree~ : Int32,
    knots~ : Array[Double],
    control~ : Array[@values.Vec2],
    role~ : Role,
  )
}

///|
pub fn Piece::role(self : Piece) -> Role {
  match self {
    Arc(role~, ..) | Line(role~, ..) | Curve(role~, ..) | Spline(role~, ..) =>
      role
  }
}

///|
pub fn Piece::start(self : Piece) -> @values.Vec2? {
  match self {
    Arc(centre~, radius~, start~, ..) => Some(on_circle(centre, radius, start))
    Line(from~, ..) => Some(from)
    Curve(points~, ..) => points.get(0)
    Spline(degree~, knots~, control~, ..) =>
      Some(
        {
          let spline = Checked::new(degree, knots, control)
          spline.point(spline.from)
        },
      ) catch {
        _ => None
      }
  }
}

///|
pub fn Piece::end(self : Piece) -> @values.Vec2? {
  match self {
    Arc(centre~, radius~, start~, sweep~, ..) =>
      Some(on_circle(centre, radius, start + sweep))
    Line(to~, ..) => Some(to)
    Curve(points~, ..) => points.last()
    Spline(degree~, knots~, control~, ..) =>
      Some(
        {
          let spline = Checked::new(degree, knots, control)
          spline.point(spline.to)
        },
      ) catch {
        _ => None
      }
  }
}

///|
/// Points on the piece, all but its last, whose chords are within `tolerance` of it.
fn Piece::chain(self : Piece, tolerance : Double) -> Array[Point] raise Failure {
  match self {
    Arc(centre~, radius~, start~, sweep~, ..) => {
      let steps = arc_steps(centre, radius, start, sweep, tolerance)
      if steps > MAX_CURVE_POINTS {
        raise Invalid(CurveTooFine)
      }
      let allowed = arc_point_allowance(centre, radius)
      let out = []
      for i in 0..<steps {
        let angle = start + sweep * i.to_double() / steps.to_double()
        let p = on_circle(centre, radius, angle)
        let e = off(p, circle_point(centre, radius, angle))
        if !(e <= allowed) {
          raise not_proved(tolerance, e)
        }
        out.push(p)
      }
      out
    }
    Line(from~, ..) => [from]
    Curve(points~, ..) => points.iter().take(points.length() - 1).to_array()
    Spline(degree~, knots~, control~, ..) => {
      let spline = Checked::new(degree, knots, control)
      let at = (t : Double) => spline.point(t) catch { _ => nowhere }
      let out = []
      let breaks = spline_breaks(degree, knots, control)
      for i in 1..<breaks.length() {
        let (from, to) = (breaks[i - 1], breaks[i])
        let near = stretch_bends(degree, knots, control, from)
        let rounding = break_rounding(degree, knots, control, from, to)
        let points = sampled(at, (_, _) => rounding, near, from, to, tolerance)
        ignore(points.pop())
        out.append(points)
        if out.length() > MAX_CURVE_POINTS {
          raise Invalid(CurveTooFine)
        }
      }
      out
    }
  }
}

///|
fn radius_of(p : Point) -> Double {
  @det.hypot(p.x, p.y)
}

///|
/// The least and the largest distance from the axis.
fn Piece::radii(self : Piece, chain : Array[Point]) -> (Double, Double) {
  let mut low = @double.infinity
  let mut high = 0.0
  let count = (p : Point) => {
    let r = radius_of(p)
    low = smaller(low, r)
    high = larger(high, r)
  }
  if self is (Curve(..) | Spline(..)) {
    chain.each(count)
  }
  if self.start() is Some(p) {
    count(p)
  }
  if self.end() is Some(p) {
    count(p)
  }
  match self {
    Arc(centre~, radius~, start~, sweep~, ..) => {
      let away = @det.atan2(centre.y, centre.x)
      let off = @det.hypot(centre.x, centre.y)
      let sign = signum(sweep)
      let within = (angle : Double) => {
        wrapped((angle - start) * sign) <= sweep.abs()
      }
      if off > 0.0 && within(away) {
        high = larger(high, off + radius)
      }
      if off > 0.0 && within(away + PI) {
        low = smaller(low, (off - radius).abs())
      }
      (low, high)
    }
    Line(from~, to~, ..) => (off_chord(@values.vec2_zero, from, to), high)
    _ => (low, high)
  }
}

///|
/// 1 or -1; the sign of a zero counts.
fn signum(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) {
    -1.0
  } else {
    1.0
  }
}

///|
/// An angle brought into `[0, 2 pi)`.
fn wrapped(angle : Double) -> Double {
  let r = angle % TAU
  if r < 0.0 {
    r + TAU
  } else {
    r
  }
}

///|
fn on_circle(centre : Point, radius : Double, angle : Double) -> Point {
  pt(centre.x + radius * @det.cos(angle), centre.y + radius * @det.sin(angle))
}

///|
/// The fewest chords proved to stay within `tolerance` of an arc.
fn arc_steps(
  centre : Point,
  radius : Double,
  start : Double,
  sweep : Double,
  tolerance : Double,
) -> Int32 raise Failure {
  let cap = MAX_CURVE_POINTS + 1
  if !(radius >= 0.0 &&
    is_finite(radius) &&
    is_finite(start) &&
    is_finite(sweep)) {
    raise not_proved(tolerance, @double.infinity)
  }
  if radius == 0.0 || sweep == 0.0 {
    return 1
  }
  let ratio = clamped(tolerance / radius, 1.0e-15, 1.0)
  let step = 4.0 * @det.asin((0.5 * ratio).sqrt())
  let steps = if step > 0.0 {
    (sweep.abs() / step).ceil()
  } else {
    @double.infinity
  }
  let mut n = if steps >= cap.to_double() {
    cap
  } else if steps >= 1.0 {
    steps.to_int()
  } else {
    1
  }
  let e = arc_point_allowance(centre, radius)
  if !(e < tolerance) {
    raise not_proved(tolerance, e)
  }
  let angles = exact(start.abs()) + exact(sweep.abs())
  let turn = (exact(@geom.gamma(3)) * angles).hi
  let mut proved = @double.infinity
  for _ in 0..<64 {
    let delta = exact(sweep.abs()) / exact(n.to_double()) + exact(2.0 * turn)
    let (sine, _) = sin_cos_over(delta * exact(0.25))
    let sag = exact(2.0 * radius) * squared(sine)
    proved = (sag + exact(e)).hi
    if proved <= tolerance {
      return n
    }
    if n >= cap {
      return cap
    }
    n = @cmp.minimum(n + 1 + n / 16, cap)
  }
  raise not_proved(tolerance, proved)
}

///|
fn clamped(x : Double, low : Double, high : Double) -> Double {
  if x < low {
    low
  } else if x > high {
    high
  } else {
    x
  }
}

///|
/// Half the distance of 1 from the next number.
const UNIT : Double = 1.1102230246251565e-16

///|
/// How far rounding can move a point worked out on an arc.
fn arc_point_allowance(centre : Point, radius : Double) -> Double {
  let size = exact(centre.x.abs()) + exact(centre.y.abs()) + exact(2.0 * radius)
  let placed = exact(256.0 * UNIT) * exact(radius) +
    exact(@geom.gamma(2)) * size
  let e = (exact(2.0) * placed).hi
  if e.is_nan() {
    @double.infinity
  } else {
    e
  }
}

///|
fn circle_point(centre : Point, radius : Double, angle : Double) -> (Ivl, Ivl) {
  let r = exact(radius)
  let (sine, cosine) = sin_cos_at(angle)
  (exact(centre.x) + r * cosine, exact(centre.y) + r * sine)
}

///|
fn not_proved(asked : Double, reached : Double) -> Failure {
  NotProved(
    what=CHORD,
    asked~,
    reached=if reached.is_nan() { @double.infinity } else { reached },
  )
}

///|
/// What is left of the tolerance where a piece ends `gap` from the next.
fn less_gap(tolerance : Double, gap : Double) -> Double raise Failure {
  if gap == 0.0 {
    return tolerance
  }
  let left = (exact(tolerance) - exact(gap)).lo
  guard gap > 0.0 && left > 0.0 else { raise not_proved(tolerance, gap) }
  left
}

///|
/// The tolerance a curve in points is made at, a little finer than the outline's.
fn curve_tolerance(tolerance : Double) -> Double {
  (exact(tolerance) * exact(63.0 / 64.0)).lo
}

///|
fn check_curve_gap(tolerance : Double, gap : Double) -> Unit raise Failure {
  if gap == 0.0 {
    return
  }
  let used = (exact(curve_tolerance(tolerance)) + exact(gap)).hi
  guard gap > 0.0 && used <= tolerance else {
    raise not_proved(tolerance, used)
  }
}

///|
/// How far each piece ends from the start of the next, where that is no more than rounding.
fn closing_gaps(teeth : Int32, tooth : Array[Piece]) -> Array[Double] {
  let mut reach = 0.0
  for piece in tooth {
    for end in [piece.start(), piece.end()] {
      if end is Some(p) {
        for v in [p.x, p.y] {
          if is_finite(v) {
            reach = larger(reach, v.abs())
          }
        }
      }
    }
  }
  let allowed = 1.0e-9 * (1.0 + reach)
  Array::makei(tooth.length(), i => {
    let next = if i + 1 < tooth.length() {
      tooth[i + 1].start()
    } else {
      tooth[0].start().map(p => rotated(p, TAU / teeth.to_double()))
    }
    let gap = match (tooth[i].end(), next) {
      (Some(end), Some(start)) => apart(end, start)
      _ => 0.0
    }
    if gap <= 2.0 * allowed {
      gap
    } else {
      0.0
    }
  })
}

///|
fn break_rounding(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
  from : Double,
  to : Double,
) -> Double {
  let first = span_rounding(degree, control, span_of(degree, knots, from))
  let end = span_rounding(degree, control, span_of(degree, knots, to))
  if first.is_nan() || end.is_nan() {
    @double.infinity
  } else {
    larger(first, end)
  }
}

///|
fn stretch_bends(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
  from : Double,
) -> (Double, Double) -> Bend {
  let span = span_of(degree, knots, from)
  (lo, hi) => stretch_bend(degree, knots, control, span, lo, hi)
}

///|
/// `p` turned about the axis.
pub fn rotated(p : @values.Vec2, angle : Double) -> @values.Vec2 {
  let (s, c) = @det.sin_cos(angle)
  pt(p.x * c - p.y * s, p.x * s + p.y * c)
}

///|
fn distance(a : Point, b : Point) -> Double {
  @det.hypot(a.x - b.x, a.y - b.y)
}

///|
/// The distance of `p` from the line from `a` to `b`, no longer than those.
fn off_chord(p : Point, a : Point, b : Point) -> Double {
  let (ex, ey) = (b.x - a.x, b.y - a.y)
  let length2 = ex * ex + ey * ey
  if length2 > 0.0 {
    let t = clamped(((p.x - a.x) * ex + (p.y - a.y) * ey) / length2, 0.0, 1.0)
    distance(p, pt(a.x + t * ex, a.y + t * ey))
  } else {
    distance(p, a)
  }
}

///|
/// Where a curve in points has been worked out: the parameter, the point and its error.
priv struct Placed {
  t : Double
  p : Point
  e : Double
}

///|
/// Points on a curve from `from` to `to`, both ends with them, whose chords are proved to stay
/// within `tolerance` of it.
fn sampled(
  at : (Double) -> Point,
  error : (Double, Point) -> Double,
  bend : (Double, Double) -> Bend,
  from : Double,
  to : Double,
  tolerance : Double,
) -> Array[Point] raise Failure {
  let start = 8
  let placed = (t : Double) => {
    let p = at(t)
    Placed::{ t, p, e: error(t, p), }
  }
  for one in [placed(from), placed(to)] {
    if !one.p.is_finite() {
      raise Invalid(OutlineNotFinite)
    }
    if !(one.e < tolerance) {
      raise not_proved(tolerance, one.e)
    }
  }
  let place = (i : Int32) => {
    if i >= start {
      to
    } else {
      from + (to - from) * i.to_double() / start.to_double()
    }
  }
  let out = [at(from)]
  let waiting : Array[(Placed, Placed)] = []
  for i = start - 1; i >= 0; i = i - 1 {
    waiting.push((placed(place(i)), placed(place(i + 1))))
  }
  while waiting.pop() is Some((a, b)) {
    let (t0, t1) = (a.t, b.t)
    let middle = 0.5 * (t0 + t1)
    let at_middle = placed(middle)
    let mut probe = 0.0
    for p in [at(0.75 * t0 + 0.25 * t1), at_middle.p, at(0.25 * t0 + 0.75 * t1)] {
      let d = off_chord(p, a.p, b.p)
      if d.is_nan() || d > probe {
        probe = d
      }
    }
    let halvable = middle > smaller(t0, t1) && middle < larger(t0, t1)
    if probe.is_nan() {
      raise Invalid(OutlineNotFinite)
    }
    let split = if probe > tolerance && halvable {
      true
    } else {
      let width = @numerics.next_up((t1 - t0).abs())
      let near = bend(smaller(t0, t1), larger(t0, t1))
      let e = if a.e.is_nan() || b.e.is_nan() {
        @double.infinity
      } else {
        larger(a.e, b.e)
      }
      let proved = chord_bound(width, a.p, b.p, e, near)
      if proved <= tolerance {
        out.push(b.p)
        false
      } else if halvable {
        true
      } else {
        raise not_proved(tolerance, proved)
      }
    }
    if split {
      if out.length() + waiting.length() >= MAX_CURVE_POINTS {
        raise Invalid(CurveTooFine)
      }
      waiting.push((at_middle, b))
      waiting.push((a, at_middle))
    }
  }
  out
}

///|
/// The teeth of a shaft or the spaces of a hub.
#derive(Eq, Debug)
pub struct Outline {
  teeth : Int32
  /// The first tooth; the others are it turned by the pitch.
  tooth : Array[Piece]
  /// How far `points` can be from the pieces.
  tolerance : Double
  priv chain : Array[@values.Vec2]
  /// The least and the largest distance from the axis.
  radii : (Double, Double)
}

///|
pub fn Outline::new(
  teeth : Int32,
  tooth : Array[Piece],
  tolerance : Double,
) -> Outline raise Failure {
  let tolerance = in_range("tolerance", tolerance, 0.0, MAX_LENGTH)
  if teeth <= 0 || teeth > MAX_TEETH {
    raise OutOfRange(
      what="teeth",
      value=teeth.to_double(),
      above=0.0,
      up_to=MAX_TEETH.to_double(),
    )
  }
  let mut size = 0.0
  let chain : Array[Point] = []
  let mut low = @double.infinity
  let mut high = 0.0
  let gaps = closing_gaps(teeth, tooth)
  for i, piece in tooth {
    for end in [piece.start(), piece.end()] {
      guard end is Some(p) else { raise Invalid(PiecesDoNotJoin) }
      if !(p.is_finite() && p.x.abs() <= MAX_LENGTH && p.y.abs() <= MAX_LENGTH) {
        raise Invalid(OutlineNotFinite)
      }
      size = larger(size, larger(p.x.abs(), p.y.abs()))
    }
    match piece {
      Curve(points~, ..) =>
        if points.length() < 2 ||
          points.length() > MAX_CURVE_POINTS ||
          !points.iter().all(p => p.is_finite()) {
          raise Invalid(OutlineNotFinite)
        }
      Arc(centre~, radius~, start~, sweep~, ..) =>
        if !(centre.is_finite() &&
          is_finite(radius) &&
          is_finite(start) &&
          is_finite(sweep) &&
          radius >= 0.0 &&
          sweep.abs() <= TAU) {
          raise Invalid(OutlineNotFinite)
        }
      _ => ()
    }
    let within = less_gap(tolerance, gaps[i])
    if piece is Curve(..) {
      check_curve_gap(tolerance, gaps[i])
    }
    let of_piece = piece.chain(within)
    let (l, h) = piece.radii(of_piece)
    low = smaller(low, l)
    high = larger(high, h)
    chain.append(of_piece)
    if chain.length() * teeth > MAX_OUTLINE_POINTS {
      raise Invalid(OutlineTooFine)
    }
  }
  if !chain.iter().all(p => p.is_finite()) {
    raise Invalid(OutlineNotFinite)
  }
  let join = 1.0e-9 * (1.0 + size)
  for i in 1..<tooth.length() {
    guard tooth[i - 1].end() is Some(a) &&
      tooth[i].start() is Some(b) &&
      !(distance(a, b) > join) else {
      raise Invalid(PiecesDoNotJoin)
    }
  }
  guard tooth.get(0).bind(p => p.start()) is Some(first) &&
    tooth.last().bind(p => p.end()) is Some(last) &&
    !(distance(last, rotated(first, TAU / teeth.to_double())) > join) else {
    raise Invalid(PiecesDoNotJoin)
  }
  if chain.length() * teeth < 3 {
    raise Invalid(TooCoarse)
  }
  let ring = Ring::{ chain, teeth, }
  if !(ring.doubled_area() > 0.0) {
    raise Invalid(NotCounterClockwise)
  }
  if ring.crosses_itself(1.0e-9 * (1.0 + larger(size, high))) {
    raise Invalid(CrossesItself)
  }
  { teeth, tooth, tolerance, chain, radii: (low, high), }
}

///|
/// The angle from one tooth to the next (rad).
pub fn Outline::pitch_angle(self : Outline) -> Double {
  TAU / self.teeth.to_double()
}

///|
/// The whole outline in points, counter-clockwise.
pub fn Outline::points(self : Outline) -> Array[@values.Vec2] {
  let out = []
  for k in 0..<self.teeth {
    let angle = self.pitch_angle() * k.to_double()
    for p in self.chain {
      out.push(rotated(p, angle))
    }
  }
  out
}
