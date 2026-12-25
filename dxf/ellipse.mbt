// Ported from solidcore-sweep/src/prism/recognition.rs: the ellipse a rational quadratic lies on,
// and the whole ellipse a closed path of them is. The decisions are made on the stored values
// with outward bounds of the rounding, never on samples.

///|
/// `centre + major cos t + perp(major) ratio sin t` for `t` from `start` to `end`; clockwise when
/// `end` is the smaller.
pub struct EllipseArc {
  centre : Vec2
  major : Vec2
  ratio : Double
  start : Double
  end : Double
}

///|
/// The path isn't one ellipse, or that can't be told.
priv suberror NoEllipse

///|
/// The value `hi + lo`, off by at most `radius`.
priv struct Wide {
  hi : Double
  lo : Double
  radius : Double
}

///|
/// A sum and what its rounding left out.
fn two_sum(a : Double, b : Double) -> (Double, Double) raise NoEllipse {
  let sum = a + b
  let virtual_b = sum - a
  let virtual_a = sum - virtual_b
  let error = a - virtual_a + (b - virtual_b)
  guard finite(sum) && finite(error) else { raise NoEllipse }
  (sum, error)
}

///|
/// Sums and products of bounds, rounded up.
fn upper_add(a : Double, b : Double) -> Double {
  if a == 0.0 {
    b
  } else if b == 0.0 {
    a
  } else {
    @numerics.next_up(a + b)
  }
}

///|
fn upper_mul(a : Double, b : Double) -> Double {
  if a == 0.0 || b == 0.0 {
    0.0
  } else {
    @numerics.next_up(a * b)
  }
}

///|
/// Half the step between a number and its neighbours.
fn rounding_radius(v : Double) -> Double {
  let spacing = fmax(@numerics.next_up(v) - v, v - @numerics.next_down(v))
  fmax(spacing * 0.5, 1UL.reinterpret_as_double())
}

///|
let wide_one : Wide = { hi: 1.0, lo: 0.0, radius: 0.0, }

///|
fn Wide::checked(
  hi : Double,
  lo : Double,
  radius : Double,
) -> Wide raise NoEllipse {
  guard finite(hi) && finite(lo) && finite(radius) && radius >= 0.0 else {
    raise NoEllipse
  }
  { hi, lo, radius, }
}

///|
fn Wide::exact(v : Double) -> Wide raise NoEllipse {
  Wide::checked(v, 0.0, 0.0)
}

///|
fn Wide::plus(self : Wide, other : Wide) -> Wide raise NoEllipse {
  let (s, e) = two_sum(self.hi, other.hi)
  let (t, f) = two_sum(self.lo, other.lo)
  let (u, g) = two_sum(e, t)
  let (v, k) = two_sum(s, u)
  let (l, r1) = two_sum(k, g)
  let (l, r2) = two_sum(l, f)
  let (hi, lo) = two_sum(v, l)
  let radius = upper_add(
    upper_add(self.radius, other.radius),
    upper_add(r1.abs(), r2.abs()),
  )
  Wide::checked(hi, lo, radius)
}

///|
fn Wide::negated(self : Wide) -> Wide {
  { hi: -self.hi, lo: -self.lo, radius: self.radius, }
}

///|
fn Wide::minus(self : Wide, other : Wide) -> Wide raise NoEllipse {
  self.plus(other.negated())
}

///|
fn Wide::times(self : Wide, other : Wide) -> Wide raise NoEllipse {
  let mut product : Wide = { hi: 0.0, lo: 0.0, radius: 0.0, }
  for
    pair in [
      (self.hi, other.hi),
      (self.hi, other.lo),
      (self.lo, other.hi),
      (self.lo, other.lo),
    ] {
    let (a, b) = pair
    let p = a * b
    let e = @det.fma(a, b, -p)
    let (hi, lo) = two_sum(p, e)
    // What the multiplication left can itself be rounded away.
    product = product.plus(Wide::checked(hi, lo, rounding_radius(e)))
  }
  let a_bound = upper_add(self.hi.abs(), self.lo.abs())
  let b_bound = upper_add(other.hi.abs(), other.lo.abs())
  let input_error = upper_add(
    upper_add(upper_mul(a_bound, other.radius), upper_mul(b_bound, self.radius)),
    upper_mul(self.radius, other.radius),
  )
  Wide::checked(product.hi, product.lo, upper_add(product.radius, input_error))
}

///|
/// A number it is certainly above.
fn Wide::lower(self : Wide) -> Double {
  @numerics.next_down(
    @numerics.next_down(self.hi - self.lo.abs()) - self.radius,
  )
}

///|
fn Wide::size(self : Wide) -> Double {
  upper_add(upper_add(self.hi.abs(), self.lo.abs()), self.radius)
}

///|
/// Its sign, where that is certain.
fn Wide::sign(self : Wide) -> Int32 raise NoEllipse {
  if self.hi == 0.0 && self.lo == 0.0 && self.radius == 0.0 {
    0
  } else if self.lower() > 0.0 {
    1
  } else if self.negated().lower() > 0.0 {
    -1
  } else {
    raise NoEllipse
  }
}

///|
fn Wide::over(self : Wide, other : Wide) -> Wide raise NoEllipse {
  let denominator = @numerics.next_down(
    @numerics.next_down(other.hi.abs() - other.lo.abs()) - other.radius,
  )
  guard denominator > 0.0 && finite(denominator) else { raise NoEllipse }
  let q0 = Wide::exact(self.hi / other.hi)
  let left = self.minus(q0.times(other))
  let (hi, lo) = two_sum(q0.hi, (left.hi + left.lo) / other.hi)
  let quotient = Wide::checked(hi, lo, 0.0)
  let left = self.minus(quotient.times(other))
  Wide::checked(hi, lo, @numerics.next_up(left.size() / denominator))
}

///|
fn Wide::root(self : Wide) -> Wide raise NoEllipse {
  guard self.lower() > 0.0 else { raise NoEllipse }
  let s0 = Wide::exact((self.hi + self.lo).sqrt())
  let denominator = 2.0 * s0.hi
  guard denominator > 0.0 && finite(denominator) else { raise NoEllipse }
  let left = self.minus(s0.times(s0))
  let (hi, lo) = two_sum(s0.hi, (left.hi + left.lo) / denominator)
  let root = Wide::checked(hi, lo, 0.0)
  let lower = root.lower()
  guard lower > 0.0 else { raise NoEllipse }
  let left = self.minus(root.times(root))
  Wide::checked(hi, lo, @numerics.next_up(left.size() / lower))
}

///|
fn Wide::half(self : Wide) -> Wide raise NoEllipse {
  let (hi, lo) = (self.hi * 0.5, self.lo * 0.5)
  guard self.radius == 0.0 && hi * 2.0 == self.hi && lo * 2.0 == self.lo else {
    raise NoEllipse
  }
  let (hi, lo) = two_sum(hi, lo)
  Wide::checked(hi, lo, 0.0)
}

///|
fn Wide::fits(self : Wide, radius : Double) -> Bool {
  finite(radius) && radius >= 0.0 && self.size() <= radius
}

///|
/// Whether it is certainly nearer to `value` than to that number's neighbours.
fn Wide::rounds_to(self : Wide, value : Double) -> Bool raise NoEllipse {
  let v = Wide::exact(value)
  let lower = v.plus(Wide::exact(@numerics.next_down(value))).half()
  let upper = v.plus(Wide::exact(@numerics.next_up(value))).half()
  let above = (w : Wide) => (w.sign() catch { _ => 0 }) == 1
  above(self.minus(lower)) && above(upper.minus(self))
}

///|
/// Half a rounding step of half the extent from `min` to `max`.
fn local_resolution(min : Double, max : Double) -> Double raise NoEllipse {
  let lower = Wide::exact(max).minus(Wide::exact(min)).half().lower()
  guard lower > 0.0 && finite(lower) else { raise NoEllipse }
  let gap = @numerics.next_up(lower) - lower
  let radius = gap * 0.5
  guard radius > 0.0 && finite(radius) && radius * 2.0 == gap else {
    raise NoEllipse
  }
  radius
}

///|
priv struct WidePoint {
  x : Wide
  y : Wide
}

///|
fn WidePoint::between(p : Vec2, origin : Vec2) -> WidePoint raise NoEllipse {
  {
    x: Wide::exact(p.x).minus(Wide::exact(origin.x)),
    y: Wide::exact(p.y).minus(Wide::exact(origin.y)),
  }
}

///|
fn WidePoint::plus(
  self : WidePoint,
  other : WidePoint,
) -> WidePoint raise NoEllipse {
  { x: self.x.plus(other.x), y: self.y.plus(other.y), }
}

///|
fn WidePoint::minus(
  self : WidePoint,
  other : WidePoint,
) -> WidePoint raise NoEllipse {
  { x: self.x.minus(other.x), y: self.y.minus(other.y), }
}

///|
fn WidePoint::over(self : WidePoint, by : Wide) -> WidePoint raise NoEllipse {
  { x: self.x.over(by), y: self.y.over(by), }
}

///|
fn WidePoint::cross(
  self : WidePoint,
  other : WidePoint,
) -> Wide raise NoEllipse {
  self.x.times(other.y).minus(self.y.times(other.x))
}

///|
fn WidePoint::fits(self : WidePoint, radius : Vec2) -> Bool {
  self.x.fits(radius.x) && self.y.fits(radius.y)
}

///|
fn WidePoint::rounded(self : WidePoint) -> Vec2 {
  vec2(self.x.hi + self.x.lo, self.y.hi + self.y.lo)
}

///|
/// The inner product in which an ellipse round the origin is the unit circle.
priv struct EllipseMeasure {
  xx : Wide
  xy : Wide
  yy : Wide
  determinant : Wide
}

///|
fn EllipseMeasure::new(
  major : Vec2,
  ratio : Double,
) -> EllipseMeasure raise NoEllipse {
  let x = Wide::exact(major.x)
  let y = Wide::exact(major.y)
  let r = Wide::exact(ratio)
  let (x2, y2, r2) = (x.times(x), y.times(y), r.times(r))
  let xx = x2.plus(r2.times(y2))
  let yy = y2.plus(r2.times(x2))
  let xy = x.times(y).times(wide_one.minus(r2))
  let determinant = xx.times(yy).minus(xy.times(xy))
  guard xx.sign() == 1 && yy.sign() == 1 && determinant.sign() == 1 else {
    raise NoEllipse
  }
  { xx, xy, yy, determinant, }
}

///|
fn EllipseMeasure::inner(
  self : EllipseMeasure,
  a : WidePoint,
  b : WidePoint,
) -> Wide raise NoEllipse {
  let diagonal = self.yy
    .times(a.x)
    .times(b.x)
    .plus(self.xx.times(a.y).times(b.y))
  let off = self.xy.times(a.x.times(b.y).plus(a.y.times(b.x)))
  diagonal.minus(off).over(self.determinant)
}

///|
/// The point of the ellipse on the way to `p`, which has to be within `radius` of it.
fn EllipseMeasure::witness(
  self : EllipseMeasure,
  p : WidePoint,
  radius : Vec2,
) -> WidePoint raise NoEllipse {
  let witness = p.over(self.inner(p, p).root())
  guard witness.minus(p).fits(radius) else { raise NoEllipse }
  witness
}

///|
/// The axes of `u cos t + v sin t`, their ratio, and the parameter of `u`.
fn axes_of(u : Vec2, v : Vec2) -> (Vec2, Vec2, Double, Double) raise NoEllipse {
  let (uu, uv, vv) = (dot2(u, u), dot2(u, v), dot2(v, v))
  let across = cross2(u, v)
  guard u.is_finite() &&
    v.is_finite() &&
    finite(uu) &&
    finite(uv) &&
    finite(vv) &&
    finite(across) &&
    across != 0.0 &&
    finite(2.0 * uv) &&
    finite(uu - vv) else {
    raise NoEllipse
  }
  let t = 0.5 * @det.atan2(2.0 * uv, uu - vv)
  let major = u.scale(@det.cos(t)) + v.scale(@det.sin(t))
  let minor = v.scale(@det.cos(t)) - u.scale(@det.sin(t))
  let ratio = @det.hypot(minor.x, minor.y) / @det.hypot(major.x, major.y)
  guard major.is_finite() &&
    minor.is_finite() &&
    finite(ratio) &&
    ratio > 0.0 &&
    ratio <= 1.0 else {
    raise NoEllipse
  }
  (major, minor, ratio, t)
}

///|
fn dot2(a : Vec2, b : Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn cross2(a : Vec2, b : Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
/// A coordinate of a conic's centre from its apex, and of the two half diagonals its axes come
/// from, each checked against the stored numbers.
fn conic_axis(
  a : Double,
  apex : Double,
  b : Double,
  factor : Double,
) -> (Double, Double, Double) raise NoEllipse {
  let da = a - apex
  let db = b - apex
  let sum = da + db
  let middle = sum * 0.5
  let product = -middle * factor
  let centre = middle - product
  let left = middle - centre
  let right = db - middle
  for v in [da, db, sum, middle, product, centre, left, right] {
    guard finite(v) else { raise NoEllipse }
  }
  let middle_error = upper_add(
    upper_mul(
      upper_add(
        upper_add(rounding_radius(da), rounding_radius(db)),
        rounding_radius(sum),
      ),
      0.5,
    ),
    rounding_radius(middle),
  )
  let product_error = upper_add(
    upper_mul(middle_error, factor.abs()),
    rounding_radius(product),
  )
  let centre_error = upper_add(
    upper_add(middle_error, product_error),
    rounding_radius(centre),
  )
  let left_budget = upper_add(
    upper_add(middle_error, centre_error),
    rounding_radius(left),
  )
  let right_budget = upper_add(
    upper_add(rounding_radius(db), middle_error),
    rounding_radius(right),
  )
  let a = Wide::exact(a)
  let b = Wide::exact(b)
  let half_chord = b.minus(a).half()
  let offset = Wide::exact(apex).minus(a.plus(b).half())
  let expected = offset.times(Wide::exact(factor))
  guard expected.minus(Wide::exact(left)).fits(left_budget) &&
    half_chord.minus(Wide::exact(right)).fits(right_budget) else {
    raise NoEllipse
  }
  (centre, left, right)
}

///|
/// The ellipse of the rational quadratic from `a` to `b` with the control `apex` of weight `w`.
fn conic_ellipse(
  a : Vec2,
  apex : Vec2,
  b : Vec2,
  w : Double,
) -> EllipseArc raise NoEllipse {
  guard a.is_finite() &&
    apex.is_finite() &&
    b.is_finite() &&
    w > 1.0e-9 &&
    w < 1.0 - 1.0e-6 else {
    raise NoEllipse
  }
  let factor = w * w / (1.0 - w * w)
  let alpha = @det.acos(w)
  let (cx, lx, rx) = conic_axis(a.x, apex.x, b.x, factor)
  let (cy, ly, ry) = conic_axis(a.y, apex.y, b.y, factor)
  let centre = apex + vec2(cx, cy)
  let sin_alpha = @det.sin(alpha)
  let u = vec2(lx / w, ly / w)
  let v = vec2(rx / sin_alpha, ry / sin_alpha)
  guard centre.is_finite() && !(cross2(u, v).abs() < 1.0e-18) else {
    raise NoEllipse
  }
  let (major, minor, ratio, t) = axes_of(u, v)
  guard !(@det.hypot(major.x, major.y) <= 1.0e-12) else { raise NoEllipse }
  let (start, end) = if cross2(major, minor) > 0.0 {
    (-alpha - t, alpha - t)
  } else {
    (t + alpha, t - alpha)
  }
  { centre, major, ratio, start, end, }
}

///|
/// A piece an ellipse is proposed from, its ends in a fixed order.
priv struct EllipseCandidate {
  a : Vec2
  apex : Vec2
  b : Vec2
  w : Double
  chord2 : Double
}

///|
fn EllipseCandidate::new(
  a : Vec2,
  apex : Vec2,
  b : Vec2,
  w : Double,
) -> EllipseCandidate raise NoEllipse {
  guard a.is_finite() &&
    apex.is_finite() &&
    b.is_finite() &&
    w > 1.0e-9 &&
    w < 1.0 - 1.0e-6 else {
    raise NoEllipse
  }
  let plain = (v : Double) => if v == 0.0 { 0.0 } else { v }
  let plain = (p : Vec2) => vec2(plain(p.x), plain(p.y))
  let (a, b, apex) = (plain(a), plain(b), plain(apex))
  let (a, b) = if b.x < a.x || (b.x == a.x && b.y < a.y) {
    (b, a)
  } else {
    (a, b)
  }
  let d = WidePoint::between(b, a).rounded()
  let chord2 = dot2(d, d)
  guard finite(chord2) && chord2 > 0.0 else { raise NoEllipse }
  { a, apex, b, w, chord2, }
}

///|
/// Whether it goes before `other` as the piece to propose from: the longer chord, then the
/// smaller numbers.
fn EllipseCandidate::before(
  self : EllipseCandidate,
  other : EllipseCandidate,
) -> Bool {
  if self.chord2 != other.chord2 {
    return self.chord2 > other.chord2
  }
  let key = (c : EllipseCandidate) => {
    [c.a.x, c.a.y, c.b.x, c.b.y, c.apex.x, c.apex.y, c.w]
  }
  let (mine, its) = (key(self), key(other))
  for i in 0..<mine.length() {
    if mine[i] != its[i] {
      return mine[i] < its[i]
    }
  }
  false
}

///|
/// The centre, the major half axis and the ratio of its ellipse.
fn EllipseCandidate::ellipse(
  self : EllipseCandidate,
  radius : Vec2,
) -> (Vec2, Vec2, Double) raise NoEllipse {
  let d = WidePoint::between(self.b, self.a).rounded()
  let p = WidePoint::between(self.apex, self.a).rounded()
  let m = d.scale(0.5)
  let h = p - m
  let q = 1.0 - self.w * self.w
  let k = self.w * self.w / q
  let local_centre = m - h.scale(k)
  let (cx, error_x) = two_sum(self.a.x, local_centre.x)
  let (cy, error_y) = two_sum(self.a.y, local_centre.y)
  guard !(error_x.abs() > radius.x || error_y.abs() > radius.y) else {
    raise NoEllipse
  }
  let (along, chord) = (k / q, 0.25 / q)
  let xx = h.x * h.x * along + d.x * d.x * chord
  let xy = h.x * h.y * along + d.x * d.y * chord
  let yy = h.y * h.y * along + d.y * d.y * chord
  for v in [q, k, along, chord, xx, xy, yy] {
    guard finite(v) else { raise NoEllipse }
  }
  guard q > 0.0 && xx > 0.0 && yy > 0.0 else { raise NoEllipse }
  let (major, ratio) = if xy == 0.0 {
    if xx >= yy {
      (vec2(xx.sqrt(), 0.0), (yy / xx).sqrt())
    } else {
      (vec2(0.0, yy.sqrt()), (xx / yy).sqrt())
    }
  } else {
    let difference = xx - yy
    let discriminant = (difference * difference + 4.0 * xy * xy).sqrt()
    let large = (xx + yy + discriminant) * 0.5
    let small = (xx * yy - xy * xy) / large
    guard finite(discriminant) &&
      finite(large) &&
      finite(small) &&
      small > 0.0 &&
      large > 0.0 else {
      raise NoEllipse
    }
    let axis = if xx >= yy {
      vec2(large - yy, xy)
    } else {
      vec2(xy, large - xx)
    }
    let length = @det.hypot(axis.x, axis.y)
    guard finite(length) && length > 0.0 else { raise NoEllipse }
    (axis.scale(large.sqrt() / length), (small / large).sqrt())
  }
  guard major.is_finite() && finite(ratio) && ratio > 0.0 && ratio <= 1.0 else {
    raise NoEllipse
  }
  (vec2(cx, cy), upright(major), ratio)
}

///|
/// The one of an axis' two directions that points right, or up.
fn upright(major : Vec2) -> Vec2 {
  if major.x < 0.0 || (major.x == 0.0 && major.y < 0.0) {
    -major
  } else {
    major
  }
}

///|
/// The whole ellipse of a closed path of conics, reconstructed from one of them.
fn general_ellipse(segs : Array[Seg2]) -> (Vec2, Vec2, Double) raise NoEllipse {
  guard segs.get(0) is Some(Conic(a=first, apex~, b~, w~)) else {
    raise NoEllipse
  }
  let mut candidate = EllipseCandidate::new(first, apex, b, w)
  let mut min = first
  let mut max = first
  let n = segs.length()
  for i in 0..<n {
    guard segs[i] is Conic(a~, apex~, b~, w~) &&
      segs[(i + 1) % n] is Conic(a=next, ..) else {
      raise NoEllipse
    }
    let proposed = EllipseCandidate::new(a, apex, b, w)
    guard b == next else { raise NoEllipse }
    if proposed.before(candidate) {
      candidate = proposed
    }
    min = vec2(fmin(min.x, a.x), fmin(min.y, a.y))
    max = vec2(fmax(max.x, a.x), fmax(max.y, a.y))
  }
  let radius = vec2(
    local_resolution(min.x, max.x),
    local_resolution(min.y, max.y),
  )
  let (centre, major, ratio) = candidate.ellipse(radius)
  let measure = EllipseMeasure::new(major, ratio)
  let origin = candidate.a
  let local_centre = WidePoint::between(centre, origin)
  let from_centre = (p : Vec2) => {
    WidePoint::between(p, origin).minus(local_centre)
  }
  let first_y = from_centre(first)
  let first_x = measure.witness(first_y, radius)
  let mut from_y = first_y
  let mut from_x = first_x
  let mut direction = 0
  let mut winding = 0
  for i, seg in segs {
    guard seg is Conic(apex~, b~, w~, ..) else { raise NoEllipse }
    let (to_y, to_x) = if i == n - 1 {
      (first_y, first_x)
    } else {
      let y = from_centre(b)
      (y, measure.witness(y, radius))
    }
    let apex_y = from_centre(apex)
    let sign = from_y.cross(to_y).sign()
    guard sign != 0 &&
      from_y.cross(apex_y).sign() == sign &&
      apex_y.cross(to_y).sign() == sign &&
      (direction == 0 || direction == sign) else {
      raise NoEllipse
    }
    direction = sign
    let h = measure.inner(from_x, to_x)
    let denominator = wide_one.plus(h)
    guard denominator.sign() == 1 && wide_one.minus(h).sign() == 1 else {
      raise NoEllipse
    }
    // The apex and the weight this ellipse asks for between those two points.
    let apex_x = from_x.plus(to_x).over(denominator)
    let weight = denominator.times(Wide::exact(0.5)).root()
    guard apex_x.minus(apex_y).fits(radius) && weight.rounds_to(w) else {
      raise NoEllipse
    }
    let (from_sign, to_sign) = (from_y.y.sign(), to_y.y.sign())
    if (from_sign <= 0 && to_sign > 0 && sign > 0) ||
      (to_sign <= 0 && from_sign > 0 && sign < 0) {
      winding += sign
    }
    from_y = to_y
    from_x = to_x
  }
  guard winding == 1 || winding == -1 else { raise NoEllipse }
  (centre, major, ratio)
}

///|
/// The sum of `k` times each point.
fn combination(terms : Array[(Double, Vec2)]) -> WidePoint raise NoEllipse {
  let none : Wide = { hi: 0.0, lo: 0.0, radius: 0.0, }
  let mut sum : WidePoint = { x: none, y: none, }
  for term in terms {
    let k = Wide::exact(term.0)
    sum = sum.plus({
      x: Wide::exact(term.1.x).times(k),
      y: Wide::exact(term.1.y).times(k),
    })
  }
  sum
}

///|
const HALF_ROOT_2 : Double = 0.7071067811865476

///|
/// The square root of the step above 1.
const HALF_DIGITS : Double = 1.4901161193847656e-8

///|
/// The whole ellipse of four quarters, each corner and control in the rounding of its place on
/// the parallelogram the corners fix.
fn quarter_ellipse(segs : Array[Seg2]) -> (Vec2, Vec2, Double) raise NoEllipse {
  let corners = []
  let controls = []
  for i in 0..<4 {
    guard segs[i] is Conic(a~, apex~, b~, ..) &&
      segs[(i + 1) % 4] is Conic(a=next, ..) &&
      a.is_finite() &&
      apex.is_finite() &&
      b.is_finite() &&
      b == next else {
      raise NoEllipse
    }
    corners.push(a)
    controls.push(apex)
  }
  let centre = combination(corners.map(p => (0.25, p))).rounded()
  let u = combination([(0.5, corners[0]), (-0.5, corners[2])]).rounded()
  let v = combination([(0.5, corners[1]), (-0.5, corners[3])]).rounded()
  let exact = (p : Vec2) => WidePoint::between(p, vec2(0.0, 0.0))
  guard centre.is_finite() && exact(u).cross(exact(v)).sign() != 0 else {
    raise NoEllipse
  }
  let (major, _, ratio, _) = axes_of(u, v)
  let least = (f : (Vec2) -> Double) => {
    corners.fold(init=f(corners[0]), (m, p) => fmin(m, f(p)))
  }
  let most = (f : (Vec2) -> Double) => {
    corners.fold(init=f(corners[0]), (m, p) => fmax(m, f(p)))
  }
  let near = vec2(
    local_resolution(least(p => p.x), most(p => p.x)),
    local_resolution(least(p => p.y), most(p => p.y)),
  )
  let add = (a : Vec2, b : Vec2) => {
    vec2(upper_add(a.x, b.x), upper_add(a.y, b.y))
  }
  let larger = (a : Vec2, b : Vec2) => vec2(fmax(a.x, b.x), fmax(a.y, b.y))
  let rounding = (p : Vec2) => vec2(rounding_radius(p.x), rounding_radius(p.y))
  let largest = (points : Array[Vec2]) => {
    points.fold(init=vec2(0.0, 0.0), (cell, p) => larger(cell, rounding(p)))
  }
  let sums = Array::makei(4, i => {
    let (a, b) = (corners[i], corners[(i + 1) % 4])
    vec2(a.x.abs() + b.x.abs(), a.y.abs() + b.y.abs())
  })
  let offsets = larger(rounding(u), rounding(v))
  let corner_local = add(near, offsets)
  let control_local = add(near, add(offsets, offsets))
  let corner_rounding = add(largest(corners), rounding(centre))
  let control_rounding = add(
    add(corner_rounding, largest(controls)),
    largest(sums),
  )
  let corner_cell = add(corner_local, corner_rounding)
  let control_cell = add(control_local, control_rounding)
  let offsets = [u, v, -u, -v]
  let mut farthest = vec2(0.0, 0.0)
  for i in 0..<4 {
    let from = exact(offsets[i])
    let to = exact(offsets[(i + 1) % 4])
    let corner = WidePoint::between(corners[i], centre).minus(from)
    let control = WidePoint::between(controls[i], centre).minus(from).minus(to)
    guard corner.fits(corner_cell) && control.fits(control_cell) else {
      raise NoEllipse
    }
    for p in [corner, control] {
      farthest = larger(farthest, vec2(p.x.size(), p.y.size()))
    }
  }
  // Along the thinnest direction too, the points are where half the digits put them.
  let semi_major = @det.hypot(major.x, major.y)
  let semi_minor = cross2(u, v).abs() / semi_major
  let along = (axis : Vec2) => {
    (farthest.x * axis.x.abs() + farthest.y * axis.y.abs()) / semi_major
  }
  guard along(major) <= semi_major * HALF_DIGITS &&
    along(major.perp()) <= semi_minor * HALF_DIGITS &&
    finite(ratio) else {
    raise NoEllipse
  }
  (centre, upright(major), ratio)
}

///|
/// The centre, the major half axis and the ratio of the one ellipse a closed path of conics goes
/// round once.
fn path_ellipse(segs : Array[Seg2]) -> (Vec2, Vec2, Double) raise NoEllipse {
  if segs.length() == 4 &&
    segs.iter().all(seg => seg is Conic(w~, ..) && w == HALF_ROOT_2) {
    quarter_ellipse(segs)
  } else {
    general_ellipse(segs)
  }
}

///|
/// The arc of an ellipse a rational quadratic is, or `None` where that can't be told.
pub fn ellipse_arc(a : Vec2, apex : Vec2, b : Vec2, w : Double) -> EllipseArc? {
  Some(conic_ellipse(a, apex, b, w)) catch {
    _ => None
  }
}
