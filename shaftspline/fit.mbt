// Smooth splines instead of the curves in points of an outline, each proved to stay within a
// tolerance of them. Ported from `crates/feature-shaft-spline/src/fit.rs`.

///|
const FIT_DEGREE : Int32 = 3

///|
const MAX_CONTROL_POINTS : Int32 = 200

///|
/// The share of the tolerance that the points themselves may be off.
pub const SOURCE_SHARE : Double = 0.025

///|
/// Pieces that meet at no more than this angle (rad) go on smoothly.
const SMOOTH_JOIN : Double = 0.02

///|
/// The most points a spline is fitted to; the proof takes all.
const WORKING_POINTS : Int32 = 3000

///|
/// How often the parameters of the points are moved to their feet.
const CORRECTIONS : Int32 = 2

///|
const FOOT_STEP : Double = 1.0e-13

///|
const MAX_CHORD_SPLIT : Int32 = 64

///|
const CERTIFICATE_WORK : Int32 = 2000000

///|
const LEAST_PIVOT : Double = 1.0e-14

///|
const HULL : Double = 2.0

///|
/// A curve through points as it is fitted: the spline from 0 to 1, a foot for each point, and how
/// far apart they are at the most.
priv struct Fitted {
  curve : Spline
  feet : Array[Double]
  bound : Double
}

///|
type Ends = (Point?, Point?)

///|
fn unit_direction(from : Point, to : Point) -> Point? {
  unit_of(pt(to.x - from.x, to.y - from.y))
}

///|
fn unit_of(v : Point) -> Point? {
  let l = radius_of(v)
  if is_finite(l) && l > 0.0 {
    Some(pt(v.x / l, v.y / l))
  } else {
    None
  }
}

///|
/// The angle between two directions, 0 to pi.
fn angle_between(a : Point, b : Point) -> Double {
  @det.atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y).abs()
}

///|
/// The outline with every curve in points replaced by a spline within `tolerance` of it.
pub fn Outline::fitted(
  self : Outline,
  tolerance : Double,
  degree~ : Int32 = FIT_DEGREE,
) -> Outline raise Failure {
  self.fitted_with_bounds(tolerance, degree).0
}

///|
fn Outline::fitted_with_bounds(
  self : Outline,
  tolerance : Double,
  degree : Int32,
) -> (Outline, Array[Double?]) raise Failure {
  let tolerance = in_range("tolerance", tolerance, 0.0, MAX_LENGTH)
  if degree < 2 || degree > MAX_DEGREE {
    raise OutOfRange(
      what="degree",
      value=degree.to_double(),
      above=1.0,
      up_to=MAX_DEGREE.to_double(),
    )
  }
  let tooth = self.tooth
  let has_curves = tooth.iter().any(piece => piece is Curve(..))
  if has_curves && !(self.tolerance <= tolerance * SOURCE_SHARE) {
    raise Invalid(SourceTooCoarse)
  }
  let mut size = 0.0
  for piece in tooth {
    for end in [piece.start(), piece.end()] {
      if end is Some(p) {
        size = if p.is_finite() {
          larger(size, larger(p.x.abs(), p.y.abs()))
        } else {
          @double.infinity
        }
      }
    }
  }
  if !(is_finite(size) && tolerance >= 1.0e-10 * (1.0 + size)) {
    raise Invalid(ToleranceTooFineForSize)
  }
  let source = if has_curves { self.tolerance } else { 0.0 }
  let allowance = (exact(tolerance) - exact(source)).lo
  let joins = join_directions(self)
  let starting = (i : Int32) => {
    if i == 0 {
      joins[joins.length() - 1].map(d => rotated(d, -self.pitch_angle()))
    } else {
      joins[i - 1]
    }
  }
  let same = 1.0e-12 * (1.0 + size)
  let pieces : Array[Piece] = []
  let within : Array[Double?] = []
  let feet : Array[Array[Double]?] = []
  for i, piece in tooth {
    guard piece is Curve(points~, role~) else {
      pieces.push(piece)
      within.push(None)
      feet.push(None)
      continue
    }
    let mut original : Int32? = None
    for k in 0..<i {
      if tooth[k] is Curve(points=theirs, ..) &&
        is_mirror_of(points, theirs, same) {
        original = Some(k)
        break
      }
    }
    if original is Some(k) {
      let reflected = (d : Point?) => d.map(d => mirror(pt(-d.x, -d.y)))
      if !(same_direction(starting(i), reflected(joins[k])) &&
        same_direction(joins[i], reflected(starting(k)))) {
        original = None
      }
    }
    let own = cleaned(points)
    let (curve, starts, proved) = match original {
      Some(k) if pieces[k] is Spline(degree~, knots~, control~, ..) &&
        feet[k] is Some(theirs) &&
        theirs.length() == own.length() => {
        let (knots, control) = mirrored_spline(degree, knots, control)
        let starts = theirs.rev().map(u => 1.0 - u)
        (checked_spline(degree, knots, control), starts, None)
      }
      _ => {
        let symmetric = is_own_mirror(
          points,
          2.0 * source + 1.0e-9 * (1.0 + size),
        )
        let fit = fit_curve(
          points,
          allowance,
          degree,
          (starting(i), joins[i]),
          symmetric,
        )
        (fit.curve, fit.feet, Some(fit.bound))
      }
    }
    let bound = match proved {
      Some(bound) => bound
      None => certificate(curve, own, starts, allowance).0
    }
    feet.push(Some(starts))
    if !(bound <= allowance) {
      raise Invalid(SplineNotWithin)
    }
    within.push(Some(smaller((exact(bound) + exact(source)).hi, tolerance)))
    pieces.push(
      Spline(degree~, knots=curve.knots, control=curve.control, role~),
    )
  }
  (Outline::new(self.teeth, pieces, tolerance), within)
}

///|
fn same_direction(a : Point?, b : Point?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(a), Some(b)) =>
      a.x * b.x + a.y * b.y > 0.0 && angle_between(a, b) < 1.0e-9
    _ => false
  }
}

///|
/// Which way an outline goes at one end of a piece.
priv struct PieceEnd {
  direction : Point
  /// Known, not read off from points.
  exact : Bool
  at : Point
  next : Point?
}

///|
fn PieceEnd::turned(self : PieceEnd, angle : Double) -> PieceEnd {
  {
    direction: rotated(self.direction, angle),
    exact: self.exact,
    at: rotated(self.at, angle),
    next: self.next.map(p => rotated(p, angle)),
  }
}

///|
/// `p` on the other side of the x axis.
fn mirror(p : Point) -> Point {
  pt(p.x, -p.y)
}

///|
/// The direction at `p0` of the parabola through three points.
fn leaving(p0 : Point, p1 : Point, p2 : Point?) -> Point? {
  let h1 = distance(p0, p1)
  guard p2 is Some(p2) else { return unit_direction(p0, p1) }
  let h2 = distance(p1, p2)
  if !(h1 > 0.0 && h2 > 0.0) {
    return unit_direction(p0, p1)
  }
  let a = -(2.0 * h1 + h2) / (h1 * (h1 + h2))
  let b = (h1 + h2) / (h1 * h2)
  let c = -h1 / (h2 * (h1 + h2))
  unit_of(pt(a * p0.x + b * p1.x + c * p2.x, a * p0.y + b * p1.y + c * p2.y))
}

///|
fn piece_end(piece : Piece, at_end : Bool) -> PieceEnd? {
  let known = (direction : Point, at : Point) => {
    Some(PieceEnd::{ direction, exact: true, at, next: None, })
  }
  match piece {
    Arc(radius~, start~, sweep~, ..) => {
      let angle = if at_end { start + sweep } else { start }
      let s = signum(sweep)
      let at = if at_end { piece.end() } else { piece.start() }
      guard at is Some(at) && radius > 0.0 && sweep != 0.0 else { return None }
      known(pt(-@det.sin(angle) * s, @det.cos(angle) * s), at)
    }
    Line(from~, to~, ..) => {
      guard unit_direction(from, to) is Some(d) else { return None }
      known(d, if at_end { to } else { from })
    }
    Spline(control~, ..) => {
      let run = if at_end { control.rev() } else { control }
      guard run.get(0) is Some(first) &&
        run.iter().find_first(p => p != first) is Some(other) &&
        unit_direction(first, other) is Some(away) else {
        return None
      }
      known(if at_end { pt(-away.x, -away.y) } else { away }, first)
    }
    Curve(points~, ..) => {
      let n = points.length()
      let run = (i : Int32) => points.get(if at_end { n - 1 - i } else { i })
      guard run(0) is Some(p0) &&
        run(1) is Some(p1) &&
        leaving(p0, p1, if n > 2 { run(2) } else { None }) is Some(away) else {
        return None
      }
      Some({
        direction: if at_end {
          pt(-away.x, -away.y)
        } else {
          away
        },
        exact: false,
        at: p0,
        next: Some(p1),
      })
    }
  }
}

///|
/// The direction at the end of each piece where the outline goes on smoothly.
fn join_directions(outline : Outline) -> Array[Point?] {
  let tooth = outline.tooth
  let count = tooth.length()
  Array::makei(count, i => {
    guard piece_end(tooth[i], true) is Some(before) else { return None }
    let after = if i + 1 < count {
      piece_end(tooth[i + 1], false)
    } else {
      piece_end(tooth[0], false).map(e => e.turned(outline.pitch_angle()))
    }
    guard after is Some(after) else { return None }
    if !(angle_between(before.direction, after.direction) < SMOOTH_JOIN) {
      return None
    }
    if before.exact {
      return Some(before.direction)
    }
    if after.exact {
      return Some(after.direction)
    }
    guard before.next is Some(p_before) && after.next is Some(p_after) else {
      return Some(before.direction)
    }
    let h0 = distance(p_before, before.at)
    let h1 = distance(before.at, p_after)
    if !(h0 > 0.0 && h1 > 0.0) {
      return Some(before.direction)
    }
    let w0 = h1 / (h0 + h1) / h0
    let w1 = h0 / (h0 + h1) / h1
    let d = pt(
      w0 * (before.at.x - p_before.x) + w1 * (p_after.x - before.at.x),
      w0 * (before.at.y - p_before.y) + w1 * (p_after.y - before.at.y),
    )
    Some(unit_of(d).unwrap_or(before.direction))
  })
}

///|
fn is_mirror_of(
  points : Array[Point],
  theirs : Array[Point],
  same : Double,
) -> Bool {
  let n = points.length()
  n == theirs.length() &&
  (0).until(n).all(i => distance(points[i], mirror(theirs[n - 1 - i])) <= same)
}

///|
/// Whether a curve is its own mirror image, end for end.
fn is_own_mirror(points : Array[Point], within : Double) -> Bool {
  let n = points.length()
  if n < 3 || distance(mirror(points[0]), points[n - 1]) > within {
    return false
  }
  let mut j = 0
  for i = n - 1; i >= 0; i = i - 1 {
    let q = mirror(points[i])
    let mut best = @double.infinity
    let mut best_j = j
    for k in j..<@cmp.minimum(j + 8, n - 1) {
      let d = off_chord(q, points[k], points[k + 1])
      if d < best {
        best = d
        best_j = k
      }
    }
    if !(best <= within) {
      return false
    }
    j = best_j
  }
  true
}

///|
fn mirrored_spline(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
) -> (Array[Double], Array[Point]) {
  let (from, to) = spline_range(degree, knots, control) catch {
    _ => (0.0, 1.0)
  }
  (knots.rev().map(k => from + to - k), control.rev().map(mirror))
}

///|
fn checked_spline(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
) -> Spline raise Failure {
  ignore(spline_range(degree, knots, control))
  Spline::new(degree, knots, control)
}

///|
/// The span of `u`, one of those that have control points.
fn fit_span(
  knots : Array[Double],
  degree : Int32,
  count : Int32,
  u : Double,
) -> Int32 {
  @cmp.minimum(span_of(degree, knots, u), @cmp.maximum(count - 1, degree))
}

///|
fn Spline::point_and_slope(self : Spline, u : Double) -> (Point, Point) {
  self.at_with_slope(u, true) catch {
    Unusable => (nowhere, nowhere)
  }
}

///|
/// The nearest place of the curve to `q`, looked for from `u` on: its distance and parameter.
fn Spline::foot(self : Spline, q : Point, u : Double) -> (Double, Double) {
  let mut u = clamped(u, 0.0, 1.0)
  let (p, d) = self.point_and_slope(u)
  let mut p = p
  let mut d = d
  let mut best = distance(p, q)
  let mut best_u = u
  for _ in 0..<6 {
    let along = (p.x - q.x) * d.x + (p.y - q.y) * d.y
    let length2 = d.x * d.x + d.y * d.y
    if !(length2 > 0.0) {
      break
    }
    let next = clamped(u - along / length2, 0.0, 1.0)
    if (next - u).abs() < FOOT_STEP {
      break
    }
    let (p1, d1) = self.point_and_slope(next)
    p = p1
    d = d1
    let off = distance(p, q)
    if off < best {
      best = off
      best_u = next
    }
    u = next
  }
  (best, best_u)
}

///|
/// Tells `note` how far curve and points are apart, at the points and between them.
fn Spline::measure(
  self : Spline,
  points : Array[Point],
  u : Array[Double],
  note : (Double, Double) -> Unit,
) -> Unit {
  let feet = points.mapi((i, q) => self.foot(q, u[i]))
  for foot in feet {
    note(foot.0, foot.1)
  }
  let n = points.length()
  let knots = self.knots
  for k in 0..<(n - 1) {
    let (a, b) = (points[k], points[k + 1])
    let (fa, fb) = (feet[k].1, feet[k + 1].1)
    let middle = pt((a.x + b.x) / 2.0, (a.y + b.y) / 2.0)
    let between = 0.5 * (fa + fb)
    note(self.foot(middle, between).0, between)
    let to_chords = (t : Double) => {
      let s = self.at(t)
      let mut off = off_chord(s, a, b)
      if k >= 1 {
        off = smaller(off, off_chord(s, points[k - 1], a))
      }
      if k + 2 < n {
        off = smaller(off, off_chord(s, b, points[k + 2]))
      }
      off
    }
    note(to_chords(between), between)
    let low = smaller(fa, fb)
    let high = larger(fa, fb)
    let mut previous = low
    let stretch = (v : Double) => {
      if v > previous {
        let t = 0.5 * (previous + v)
        note(to_chords(t), t)
        if v < high {
          note(to_chords(v), v)
        }
        previous = v
      }
    }
    let mut i = partition(knots.length(), i => knots[i] <= low)
    while i < knots.length() && knots[i] < high {
      stretch(knots[i])
      i += 1
    }
    stretch(high)
  }
}

///|
/// How many of `n` things in order come before the first that does not hold.
fn partition(n : Int32, holds : (Int32) -> Bool) -> Int32 {
  let mut low = 0
  let mut high = n
  while low < high {
    let mid = low + (high - low) / 2
    if holds(mid) {
      low = mid + 1
    } else {
      high = mid
    }
  }
  low
}

///|
/// The largest second derivative on each span of a spline.
priv struct Bends {
  spans : Array[(Double, Double, Double)]
  mut next : Int32
}

///|
fn Bends::of(spline : Spline) -> Bends {
  let { degree, knots, control, .. } = spline
  let spans = []
  for s in degree..<control.length() {
    let (lo, hi) = (knots[s], knots[s + 1])
    if hi > lo {
      let second = magnitude(span_bend(degree, knots, control, s).second)
      spans.push((lo, hi, second))
    }
  }
  { spans, next: 0, }
}

///|
/// The largest between `a` and `b`; `a` may not go back from one call to the next.
fn Bends::most(self : Bends, a : Double, b : Double) -> Double {
  let spans = self.spans
  while self.next + 1 < spans.length() && spans[self.next].1 < a {
    self.next += 1
  }
  let mut most = 0.0
  let mut met = false
  for i in self.next..<spans.length() {
    let (lo, hi, second) = spans[i]
    if lo > b {
      break
    }
    if hi >= a {
      met = true
      if !(second <= most) {
        most = second
      }
    }
  }
  if met {
    most
  } else {
    @double.infinity
  }
}

///|
fn gap_up(a : Double, b : Double) -> Double {
  if b > a {
    @numerics.next_up(b - a)
  } else {
    0.0
  }
}

///|
/// How far a curve bent by no more than `m` can be from its chord over a range `h` long.
fn sag(h : Double, m : Double) -> Double {
  if !(h > 0.0) {
    return 0.0
  }
  nan_up((exact(h) * exact(h) * exact(0.125) * exact(m)).hi)
}

///|
fn nan_up(x : Double) -> Double {
  if x.is_nan() {
    @double.infinity
  } else {
    x
  }
}

///|
/// How far the spline is from the chords through `points` at the most, proved, and by its spans.
fn certificate(
  spline : Spline,
  points : Array[Point],
  starts : Array[Double],
  allowance : Double,
) -> (Double, Array[Double]) raise Failure {
  let not_proved = NotProved(
    what=FIT_DISTANCE,
    asked=allowance,
    reached=@double.infinity,
  )
  let count = spline.control.length()
  let degree = spline.degree
  let last = points.length() - 1
  if last <= 0 {
    raise Invalid(CurvePointCount)
  }
  let mut previous = 0.0
  let u = points.mapi((i, q) => {
    let foot = if i == 0 {
      0.0
    } else if i == last {
      1.0
    } else {
      spline.foot(q, starts.get(i).unwrap_or(previous)).1
    }
    if foot > previous {
      previous = smaller(foot, 1.0)
    }
    previous
  })
  let bends = Bends::of(spline)
  let by_span = Array::make(count, 0.0)
  let vertices = [points[0]]
  let params = [u[0]]
  let mut added = 0.0
  let mut work = 0
  for i in 0..<last {
    let (a, b) = (points[i], points[i + 1])
    let (ui, ui1) = (u[i], u[i + 1])
    let du = gap_up(ui, ui1)
    let most = bends.most(ui, ui1)
    let pieces = if HULL * sag(du, most) <= 0.25 * allowance {
      1
    } else {
      let wanted = (du * (HULL * most / (2.0 * allowance)).sqrt()).ceil()
      if is_finite(wanted) && wanted >= 1.0 {
        smaller(wanted, MAX_CHORD_SPLIT.to_double()).to_int()
      } else {
        1
      }
    }
    let m = larger(larger(larger(a.x.abs(), a.y.abs()), b.x.abs()), b.y.abs())
    let e_point = nan_up((exact(6.0) * exact(@geom.gamma(4)) * exact(m)).hi)
    let k = pieces.to_double()
    let mut v_before = ui
    let mut e_before = distance(a, spline.at(ui))
    let mut guide = 0.0
    for j in 1..<=pieces {
      let (w, v) = if j == pieces {
        (b, ui1)
      } else {
        let jf = j.to_double()
        let w = pt(a.x + (b.x - a.x) * jf / k, a.y + (b.y - a.y) * jf / k)
        let guess = ui + (ui1 - ui) * jf / k
        if !(e_point <= added) {
          added = e_point
        }
        let v = larger(
          smaller(larger(spline.foot(w, guess).1, ui), ui1),
          v_before,
        )
        (w, v)
      }
      work += 1
      if work > CERTIFICATE_WORK {
        raise not_proved
      }
      let e = distance(w, spline.at(v))
      let d = larger(e_before, e) +
        HULL * sag(gap_up(v_before, v), bends.most(v_before, v))
      if !(d <= guide) {
        guide = d
      }
      vertices.push(w)
      params.push(v)
      v_before = v
      e_before = e
    }
    let span = fit_span(spline.knots, degree, count, 0.5 * (ui + ui1))
    if span < count && !(guide <= by_span[span]) {
      by_span[span] = guide
    }
  }
  guard spread(params) is Some(params) else { raise not_proved }
  let source = Spline::new(
    1,
    [params[0], ..params, params[params.length() - 1]],
    vertices,
  )
  let between = distance_bound(spline, source) catch {
    Unusable => raise not_proved
  }
  let bound = nan_up((exact(between) + exact(added)).hi)
  let mut worst = 0
  for i, e in by_span {
    if e >= by_span[worst] {
      worst = i
    }
  }
  if !(bound <= by_span[worst]) {
    by_span[worst] = bound
  }
  (bound, by_span)
}

///|
/// The parameters with those that are the same drawn apart, so that each is after the last.
fn spread(params : Array[Double]) -> Array[Double]? {
  let out = params.copy()
  let n = params.length()
  let mut i = 0
  while i < n {
    let v = params[i]
    let mut j = i
    while j + 1 < n && params[j + 1] == v {
      j += 1
    }
    if j > i {
      let share = 2.0 * (j - i + 1).to_double()
      if j + 1 < n {
        let next = params[j + 1]
        for k in i..<=j {
          out[k] = v + (next - v) * (k - i).to_double() / share
        }
      } else {
        if i == 0 {
          return None
        }
        let before = params[i - 1]
        for k in i..<=j {
          out[k] = v - (v - before) * (j - k).to_double() / share
        }
      }
    }
    i = j + 1
  }
  for i in 1..<n {
    if !(out[i - 1] < out[i]) {
      return None
    }
  }
  if out[0] == 0.0 && out[n - 1] == 1.0 {
    Some(out)
  } else {
    None
  }
}

///|
/// The points without those that repeat the one before.
fn cleaned(points : Array[Point]) -> Array[Point] {
  let out : Array[Point] = []
  for p in points {
    if !(out.last() is Some(last) && last == p) {
      out.push(p)
    }
  }
  out
}

///|
/// How far along the chords each point lies, 0 to 1.
fn parameters(points : Array[Point]) -> Array[Double] raise Failure {
  let along = [0.0]
  let mut total = 0.0
  for i in 1..<points.length() {
    total = total + distance(points[i - 1], points[i])
    along.push(total)
  }
  if !(total > 0.0 && is_finite(total)) {
    raise Invalid(CurveHasNoLength)
  }
  let u = along.map(s => s / total)
  u[u.length() - 1] = 1.0
  u
}

///|
/// A point for the least squares.
priv struct Datum {
  u : Double
  q : Point
  weight : Double
  /// How far along the chords it lies.
  chord : Double
}

///|
/// What is known of a control point.
priv enum Slot {
  Fixed(Point)
  /// On a line from a point: how far is unknown `at`.
  Along(from~ : Point, along~ : Point, at~ : Int32)
  Free(Int32, Int32)
}

///|
/// Control points, and how far the second and the last but one lie along their directions.
priv struct Solved {
  control : Array[Point]
  first_along : Double
  last_along : Double
}

///|
/// The control points that bring a spline on `knots` nearest to the data.
fn solve(
  degree : Int32,
  knots : Array[Double],
  data : Array[Datum],
  ends : (Point, Point),
  directions : Ends,
) -> Solved raise Failure {
  let count = knots.length() - degree - 1
  let mut unknowns = 0
  let slots = Array::makei(count, i => {
    if i == 0 {
      return Fixed(ends.0)
    }
    if i + 1 == count {
      return Fixed(ends.1)
    }
    if i == 1 && directions.0 is Some(d) {
      unknowns += 1
      return Along(from=ends.0, along=d, at=unknowns - 1)
    }
    if i + 2 == count && directions.1 is Some(d) {
      unknowns += 1
      return Along(from=ends.1, along=pt(-d.x, -d.y), at=unknowns - 1)
    }
    unknowns += 2
    Free(unknowns - 2, unknowns - 1)
  })
  let size = unknowns
  let matrix = FixedArray::make(size * size, 0.0)
  let right = Array::make(size, 0.0)
  let row : Array[(Int32, Double)] = []
  for datum in data {
    guard basis_functions(degree, knots, datum.u) is Some((span, n)) else {
      raise Invalid(FitNotSolvable)
    }
    for axis in 0..<2 {
      let of = (p : Point) => if axis == 0 { p.x } else { p.y }
      row.clear()
      let mut known = 0.0
      for r, weight in n {
        match slots[span + r - degree] {
          Fixed(p) => known = known + weight * of(p)
          Along(from~, along~, at~) => {
            known = known + weight * of(from)
            row.push((at, weight * of(along)))
          }
          Free(x, y) => row.push((if axis == 0 { x } else { y }, weight))
        }
      }
      let target = of(datum.q) - known
      for one in row {
        let (a, ca) = one
        right[a] = right[a] + datum.weight * ca * target
        for other in row {
          let (b, cb) = other
          let cell = a * size + b
          matrix[cell] = matrix[cell] + datum.weight * ca * cb
        }
      }
    }
  }
  guard solve_normal(size, matrix, right) is Some(solution) else {
    raise Invalid(FitNotSolvable)
  }
  let mut first_along = @double.infinity
  let mut last_along = @double.infinity
  let control = slots.mapi((i, slot) => {
    match slot {
      Fixed(p) => p
      Along(from~, along~, at~) => {
        let t = solution[at]
        if i == 1 {
          first_along = t
        } else {
          last_along = t
        }
        pt(from.x + t * along.x, from.y + t * along.y)
      }
      Free(x, y) => pt(solution[x], solution[y])
    }
  })
  if !control.iter().all(p => p.is_finite()) {
    raise Invalid(FittedNotFinite)
  }
  { control, first_along, last_along, }
}

///|
fn solve_normal(
  size : Int32,
  matrix : FixedArray[Double],
  right : Array[Double],
) -> Array[Double]? {
  if size == 0 {
    return Some([])
  }
  let mut band = 0
  for i in 0..<size {
    for j in 0..<i {
      if matrix[i * size + j] != 0.0 || matrix[j * size + i] != 0.0 {
        band = @cmp.maximum(band, i - j)
        break
      }
    }
  }
  let width = 2 * band + 1
  let rows = FixedArray::make(size * width, 0.0)
  for i in 0..<size {
    for j in @cmp.maximum(i - band, 0)..<=@cmp.minimum(i + band, size - 1) {
      rows[i * width + j + band - i] = matrix[i * size + j]
    }
  }
  solve_banded(size, band, rows, right, LEAST_PIVOT)
}

///|
/// Whether every control point that is not an end has a datum of its own.
fn interlaced(
  degree : Int32,
  knots : Array[Double],
  data : Array[Datum],
) -> Bool {
  let count = knots.length() - degree - 1
  let mut next = 0
  let mut used = @double.neg_infinity
  for j in 1..<=(count - 2) {
    while true {
      guard next < data.length() else { return false }
      let d = data[next]
      next += 1
      if !(d.weight > 0.0 && d.u > used) {
        continue
      }
      guard basis_functions(degree, knots, d.u) is Some((span, n)) else {
        return false
      }
      let first = @cmp.maximum(span - degree, 0)
      if first > j {
        return false
      }
      if span >= j && j - first < n.length() && n[j - first] > 0.0 {
        used = d.u
        break
      }
    }
  }
  true
}

///|
fn same_data(a : Array[Datum], b : Array[Datum]) -> Bool {
  a.length() == b.length() &&
  (0).until(a.length()).all(i => a[i].u == b[i].u && a[i].q == b[i].q)
}

///|
/// The spline solved again with each datum at its foot. Also gives the data as they are then.
fn corrected(
  degree : Int32,
  knots : Array[Double],
  chords : Array[Datum],
  working : Array[Datum],
  solved : Solved,
  ends : (Point, Point),
  directions : Ends,
) -> (Solved, Array[Datum]) raise Failure {
  let mut working = working
  let mut solved = solved
  for _ in 0..<CORRECTIONS {
    let spline = checked_spline(degree, knots, solved.control)
    let moved = working.map(d => {
      if d.u > 0.0 && d.u < 1.0 {
        { ..d, u: clamped(spline.foot(d.q, d.u).1, 0.0, 1.0), }
      } else {
        d
      }
    })
    let in_order = (1)
      .until(moved.length())
      .all(i => !(moved[i].u < moved[i - 1].u))
    if in_order && interlaced(degree, knots, moved) {
      solved = solve(degree, knots, moved, ends, directions)
      working = moved
    } else if same_data(working, chords) {
      break
    } else if interlaced(degree, knots, chords) {
      solved = solve(degree, knots, chords, ends, directions)
      working = chords
    } else {
      raise Invalid(FitNotSolvable)
    }
  }
  (solved, working)
}

///|
/// Every so many of the data, no more than `most` and the last.
fn thinned(all : Array[Datum], most : Int32) -> Array[Datum] {
  let step = (all.length() + most - 1) / most
  if step <= 1 {
    return all.copy()
  }
  let out = []
  for i = 0; i < all.length(); i = i + step {
    out.push({ ..all[i], weight: all[i].weight * step.to_double(), })
  }
  let last = all[all.length() - 1]
  if out[out.length() - 1].u != last.u {
    out.push(last)
  }
  out
}

///|
/// Parameters moved as those of `from` were moved to `to`.
fn carried(
  u : Array[Double],
  from : Array[Double],
  to : Array[Double],
) -> Array[Double] {
  let cell = (values : Array[Double], i : Int32) => values.get(i).unwrap_or(0.0)
  let mut j = 0
  u.map(v => {
    while j + 2 < from.length() && from[j + 1] <= v {
      j += 1
    }
    let (f0, f1) = (cell(from, j), cell(from, j + 1))
    let (t0, t1) = (cell(to, j), cell(to, j + 1))
    if f1 > f0 {
      clamped(t0 + (v - f0) / (f1 - f0) * (t1 - t0), 0.0, 1.0)
    } else {
      v
    }
  })
}

///|
/// The spline with the fewest control points found that is within `allowance` of the chords
/// through `points`, with these directions at its ends.
fn fit_curve(
  points : Array[Point],
  allowance : Double,
  degree : Int32,
  directions : Ends,
  symmetric : Bool,
) -> Fitted raise Failure {
  let points = cleaned(points)
  let n = points.length()
  if n < 2 || n > MAX_CURVE_POINTS {
    raise Invalid(CurvePointCount)
  }
  let u = parameters(points)
  let (first, last) = (points[0], points[n - 1])
  let mut data = points.mapi((k, q) => {
    let before = if k > 0 { u[k] - u[k - 1] } else { 0.0 }
    let after = if k + 1 < n { u[k + 1] - u[k] } else { 0.0 }
    Datum::{ u: u[k], q, weight: 0.5 * (before + after), chord: u[k], }
  })
  if symmetric {
    let mirrored = data
      .rev()
      .map(d => Datum::{
        u: 1.0 - d.u,
        q: mirror(d.q),
        weight: d.weight,
        chord: 1.0 - d.chord,
      })
    data = merged(data, mirrored)
  }
  let by_chords = thinned(data, WORKING_POINTS)
  let mut working = by_chords.copy()
  let need = degree + 2
  let checking = thinned(
    points.mapi((k, q) => Datum::{ u: u[k], q, weight: 1.0, chord: u[k], }),
    WORKING_POINTS,
  )
  let check_points = checking.map(d => d.q)
  let check_chords = checking.map(d => d.u)
  let check_u = check_chords.copy()
  let both = directions.0 is Some(_) && directions.1 is Some(_)
  let start_count = if both { @cmp.maximum(degree + 1, 4) } else { degree + 1 }
  let inner = start_count - (degree + 1)
  let mut knots = Array::make(degree + 1, 0.0)
  for i in 1..<=inner {
    knots.push(i.to_double() / (inner + 1).to_double())
  }
  knots.append(Array::make(degree + 1, 1.0))
  working = filled(working, data, degree, knots, need)
  for _ in 0..<=MAX_CONTROL_POINTS {
    let count = knots.length() - degree - 1
    let chords = filled(by_chords, data, degree, knots, need)
    if !interlaced(degree, knots, working) {
      working = chords
      if !interlaced(degree, knots, working) {
        raise Invalid(FitNotSolvable)
      }
    }
    let solved = solve(degree, knots, working, (first, last), directions)
    let (solved, moved) = corrected(
      degree,
      knots,
      chords,
      working,
      solved,
      (first, last),
      directions,
    )
    working = moved
    let { control, first_along, last_along, } = solved
    let mut first_along = first_along
    let mut last_along = last_along
    if symmetric {
      let partners = control.rev().map(mirror)
      for i in 1..<(count - 1) {
        let (c, p) = (control[i], partners[i])
        control[i] = pt(0.5 * (c.x + p.x), 0.5 * (c.y + p.y))
      }
      if directions.0 is Some(d0) && directions.1 is Some(d1) {
        let along = 0.5 * (first_along + last_along)
        first_along = along
        last_along = along
        control[1] = pt(first.x + along * d0.x, first.y + along * d0.y)
        control[count - 2] = pt(last.x - along * d1.x, last.y - along * d1.y)
      }
    }
    let spline = checked_spline(degree, knots, control)
    let by_span = Array::make(count, 0.0)
    let record = (d : Double, at : Double) => {
      let s = fit_span(knots, degree, count, at)
      if s < count {
        by_span[s] = larger(by_span[s], nan_up(d))
      }
    }
    if !(first_along > 0.0) {
      record(@double.infinity, 0.0)
    } else if !(last_along > 0.0) {
      record(@double.infinity, 1.0)
    } else {
      let mut error = 0.0
      for i, q in check_points {
        if check_u[i] > 0.0 && check_u[i] < 1.0 {
          check_u[i] = spline.foot(q, check_u[i]).1
        }
      }
      spline.measure(check_points, check_u, (d, at) => {
        if !(d <= error) {
          error = d
        }
        record(d, at)
      })
      if error <= allowance {
        let feet = carried(u, check_chords, check_u)
        let (bound, by) = certificate(spline, points, feet, allowance)
        if bound <= allowance {
          return { curve: spline, feet, bound, }
        }
        for i, b in by {
          if !(b <= by_span[i]) {
            by_span[i] = b
          }
        }
      }
    }
    if count + (if symmetric { 2 } else { 1 }) > MAX_CONTROL_POINTS {
      raise Invalid(TooManyControlPoints)
    }
    let mut worst : (Int32, Double)? = None
    for s in degree..<count {
      let width = knots[s + 1] - knots[s]
      if by_span[s] > allowance && width > 0.0 {
        let score = by_span[s] * width.sqrt()
        if !(worst is Some((_, most)) && score < most) {
          worst = Some((s, score))
        }
      }
    }
    guard worst is Some((span, _)) else { raise Invalid(TooManyControlPoints) }
    let middle = 0.5 * (knots[span] + knots[span + 1])
    let new = [middle]
    if symmetric && (middle - 0.5).abs() > 1.0e-12 {
      new.push(1.0 - middle)
    }
    knots = knots.copy()
    for value in new {
      if !(value > 0.0 && value < 1.0) || knots.contains(value) {
        raise Invalid(TooManyControlPoints)
      }
      let at = knots.search_by(k => k > value).unwrap_or(knots.length())
      knots.insert(at, value)
    }
    working = filled(working, data, degree, knots, need)
  }
  raise Invalid(TooManyControlPoints)
}

///|
/// Both in one row by their parameter; where that is the same, those of `a` first.
fn merged(a : Array[Datum], b : Array[Datum]) -> Array[Datum] {
  let out = []
  let mut i = 0
  for d in b {
    while i < a.length() && a[i].u <= d.u {
      out.push(a[i])
      i += 1
    }
    out.push(d)
  }
  for k in i..<a.length() {
    out.push(a[k])
  }
  out
}

///|
/// The place along the chords of the parameter `u`, or the parameter of a place if `back`.
fn between_paces(working : Array[Datum], u : Double, back : Bool) -> Double {
  let from = (d : Datum) => if back { d.chord } else { d.u }
  let to = (d : Datum) => if back { d.u } else { d.chord }
  let k = partition(working.length(), i => from(working[i]) < u)
  let a = if k > 0 { working.get(k - 1) } else { None }
  match (a, working.get(k)) {
    (Some(a), Some(b)) if from(b) > from(a) =>
      to(a) + (u - from(a)) / (from(b) - from(a)) * (to(b) - to(a))
    (_, Some(b)) => to(b)
    (Some(a), None) => to(a)
    (None, None) => u
  }
}

///|
/// The point `c` along the chords.
fn on_chords(source : Array[Datum], c : Double) -> Point {
  let k = partition(source.length(), i => source[i].chord < c)
  let a = if k > 0 { source.get(k - 1) } else { None }
  match (a, source.get(k)) {
    (Some(a), Some(b)) if b.chord > a.chord => {
      let t = (c - a.chord) / (b.chord - a.chord)
      pt(a.q.x + t * (b.q.x - a.q.x), a.q.y + t * (b.q.y - a.q.y))
    }
    (_, Some(b)) => b.q
    (Some(a), None) => a.q
    (None, None) => nowhere
  }
}

///|
/// The data with more on the chords wherever a span holds fewer than `need`.
fn filled(
  working : Array[Datum],
  source : Array[Datum],
  degree : Int32,
  knots : Array[Double],
  need : Int32,
) -> Array[Datum] {
  let count = knots.length() - degree - 1
  let held = Array::make(count, 0)
  for d in working {
    let s = fit_span(knots, degree, count, d.u)
    if s < count {
      held[s] += 1
    }
  }
  let added = []
  for s in degree..<count {
    let (a, b) = (knots[s], knots[s + 1])
    if !(b > a) || held[s] >= need {
      continue
    }
    let ca = between_paces(working, a, false)
    let cb = between_paces(working, b, false)
    for j in 1..<=need {
      let c = ca + (cb - ca) * j.to_double() / (need + 1).to_double()
      let u = between_paces(working, c, true)
      if u > a && u < b {
        added.push(Datum::{ u, q: on_chords(source, c), weight: 0.0, chord: c, })
      }
    }
  }
  if added.is_empty() {
    return working
  }
  let all = [..working, ..added]
  let order = Array::makei(all.length(), i => i)
  order.sort_by((i, j) => {
    let by_u = all[i].u.compare(all[j].u)
    if by_u != 0 {
      return by_u
    }
    let by_chord = all[i].chord.compare(all[j].chord)
    if by_chord != 0 {
      by_chord
    } else {
      i.compare(j)
    }
  })
  let out = order.map(i => all[i])
  let places = out.map(d => d.chord)
  out.mapi((k, d) => {
    let before = if k > 0 { places[k - 1] } else { d.chord }
    let after = places.get(k + 1).unwrap_or(d.chord)
    { ..d, weight: 0.5 * larger(after - before, 0.0), }
  })
}

///|
/// The Bézier pieces a spline of a profile is drawn in, each starting exactly where the last
/// ended.
pub fn spline_pieces(
  degree : Int32,
  knots : Array[Double],
  control : Array[@values.Vec2],
) -> Array[Array[@values.Vec2]] raise Failure {
  ignore(spline_range(degree, knots, control))
  let pieces = Spline::new(degree, knots, control).clamped().bezier_pieces() catch {
      Unusable => raise Invalid(NotASpline)
    }
  let close = (x : Double, y : Double) => {
    (x - y).abs() <= 1.0e-12 * (1.0 + larger(x.abs(), y.abs()))
  }
  let out : Array[Array[Point]] = []
  for piece in pieces {
    let segment = piece.control.copy()
    if !segment.iter().all(p => p.is_finite()) {
      raise Invalid(NotASpline)
    }
    if out.last() is Some(before) {
      let end = before[before.length() - 1]
      if close(segment[0].x, end.x) && close(segment[0].y, end.y) {
        segment[0] = end
      }
    }
    out.push(segment)
  }
  out
}
