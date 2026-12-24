// The proof that a cubic stays within a tolerance of the exact offset of a source piece
// over the whole span, not at samples only. Ported from the first half of
// `crates/sketch/src/freeform_offset.rs` (`I`, `V`, `H`, `certify`,
// `certify_hermite`).
//
// Intervals enclose the second derivatives of the exact offset and of the cubic. The
// error of linear interpolation between the ends then bounds how far apart the two are.

///|
/// The numbers from `lo` to `hi`.
priv struct Range {
  lo : Double
  hi : Double
}

///|
fn Range::value(v : Double) -> Range {
  { lo: v, hi: v, }
}

///|
/// `lo` and `hi` moved apart by more than the rounding of what gave them.
fn Range::padded(lo : Double, hi : Double) -> Range {
  let padding = 64.0 * EPSILON * (fmax(lo.abs(), hi.abs()) + 1.0)
  { lo: lo - padding, hi: hi + padding, }
}

///|
/// The span of `f` over `values`.
fn[T] Range::hull(values : Array[T], f : (T) -> Double) -> Range {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for v in values {
    let x = f(v)
    lo = fmin(lo, x)
    hi = fmax(hi, x)
  }
  Range::padded(lo, hi)
}

///|
fn Range::add(self : Range, b : Range) -> Range {
  { lo: self.lo + b.lo, hi: self.hi + b.hi, }
}

///|
fn Range::sub(self : Range, b : Range) -> Range {
  { lo: self.lo + -b.hi, hi: self.hi + -b.lo, }
}

///|
fn Range::mul(self : Range, b : Range) -> Range {
  let p = self.lo * b.lo
  let q = self.lo * b.hi
  let r = self.hi * b.lo
  let s = self.hi * b.hi
  let (inf, sup) = (@double.infinity, @double.neg_infinity)
  Range::padded(
    fmin(fmin(fmin(fmin(inf, p), q), r), s),
    fmax(fmax(fmax(fmax(sup, p), q), r), s),
  )
}

///|
fn Range::scale(self : Range, b : Double) -> Range {
  self.mul(Range::value(b))
}

///|
fn Range::div(self : Range, b : Range) -> Range raise SketchError {
  if b.lo <= 0.0 || !@values.is_finite(b.hi) {
    raise Invalid("uncertifiable rational offset denominator")
  }
  self.mul({ lo: 1.0 / b.hi, hi: 1.0 / b.lo, })
}

///|
fn Range::abs_max(self : Range) -> Double {
  fmax(self.lo.abs(), self.hi.abs())
}

///|
fn Range::abs_min(self : Range) -> Double {
  if self.lo <= 0.0 && self.hi >= 0.0 {
    0.0
  } else {
    fmin(self.lo.abs(), self.hi.abs())
  }
}

///|
/// Vectors in a box.
priv struct Span2 {
  x : Range
  y : Range
}

///|
fn Span2::hull(values : Array[@values.Vec2]) -> Span2 {
  { x: Range::hull(values, v => v.x), y: Range::hull(values, v => v.y), }
}

///|
fn Span2::sub(self : Span2, b : Span2) -> Span2 {
  { x: self.x.sub(b.x), y: self.y.sub(b.y), }
}

///|
fn Span2::mul(self : Span2, b : Range) -> Span2 {
  { x: self.x.mul(b), y: self.y.mul(b), }
}

///|
fn Span2::div(self : Span2, b : Range) -> Span2 raise SketchError {
  { x: self.x.div(b), y: self.y.div(b), }
}

///|
/// The longest of them.
fn Span2::upper(self : Span2) -> Double {
  @det.hypot(self.x.abs_max(), self.y.abs_max())
}

///|
/// The shortest of them.
fn Span2::lower(self : Span2) -> Double {
  @det.hypot(self.x.abs_min(), self.y.abs_min())
}

///|
fn Span2::dot(self : Span2, b : Span2) -> Range {
  self.x.mul(b.x).add(self.y.mul(b.y))
}

///|
fn Span2::cross(self : Span2, b : Span2) -> Range {
  self.x.mul(b.y).sub(self.y.mul(b.x))
}

///|
/// The control points of a cubic Bézier.
#derive(Eq)
priv struct Cubic {
  p0 : @values.Vec2
  p1 : @values.Vec2
  p2 : @values.Vec2
  p3 : @values.Vec2
}

///|
fn Cubic::seg(self : Cubic) -> @values.Seg2 {
  Cubic(p0=self.p0, p1=self.p1, p2=self.p2, p3=self.p3)
}

///|
fn Cubic::of(seg : @values.Seg2) -> Cubic raise SketchError {
  guard seg is Cubic(p0~, p1~, p2~, p3~) else {
    raise Invalid("invalid cubic certificate")
  }
  { p0, p1, p2, p3, }
}

///|
fn Cubic::points(self : Cubic) -> Array[@values.Vec2] {
  [self.p0, self.p1, self.p2, self.p3]
}

///|
/// The cubic pieces of the spline through `p`.
fn fit_cubics(
  p : Array[@values.Vec2],
  periodic : Bool,
) -> Array[Cubic] raise SketchError {
  fit_beziers_mode(p, periodic).map(Cubic::of)
}

///|
/// A source piece by its homogeneous controls, which keep the parameter when the piece
/// is cut: making a conic's end weights 1 again would change it, and the proof with it.
priv struct Homogeneous {
  n : Array[@values.Vec2]
  d : Array[Double]
}

///|
fn Homogeneous::of(seg : @values.Seg2) -> Homogeneous raise SketchError {
  let (points, weights) = match seg {
    Line(a~, b~) => ([a, b], [1.0, 1.0])
    Cubic(p0~, p1~, p2~, p3~) => ([p0, p1, p2, p3], [1.0, 1.0, 1.0, 1.0])
    Bezier(p) if p.length() >= 2 && p.length() <= @values.MAX_BEZIER_CTRL =>
      (p, Array::make(p.length(), 1.0))
    Conic(a~, apex~, b~, w~) if @values.is_finite(w) && w > 0.0 =>
      ([a, apex, b], [1.0, w, 1.0])
    _ => raise Invalid("unsupported exact free-form offset piece")
  }
  if points.any(p => !p.is_finite()) {
    raise Invalid("nonfinite offset source")
  }
  let scale = weights.fold(init=1.0, fmax)
  let d = weights.map(w => w / scale)
  { n: points.mapi((i, p) => p.scale(d[i])), d, }
}

///|
/// The point of the exact offset at one end of the piece.
fn Homogeneous::normal_end(
  self : Homogeneous,
  at_end : Bool,
  distance : Double,
) -> @values.Vec2 raise SketchError {
  let last = self.n.length() - 1
  let (i, j, sign) = if at_end { (last, last - 1, -1.0) } else { (0, 1, 1.0) }
  let position = self.n[i].over(self.d[i])
  let by = last.to_double() * sign
  let dn = (self.n[j] - self.n[i]).scale(by)
  let dd = (self.d[j] - self.d[i]) * by
  guard (dn - position.scale(dd)).over(self.d[i]).normalized() is Some(tangent) else {
    raise Invalid("offset source has a stationary tangent")
  }
  position + tangent.perp().scale(distance)
}

///|
/// The piece before `t` and the one after it.
fn Homogeneous::split(
  self : Homogeneous,
  t : Double,
) -> (Homogeneous, Homogeneous) {
  let n = self.n.copy()
  let d = self.d.copy()
  let last = n.length() - 1
  let (ln, ld) = ([n[0]], [d[0]])
  let (rn, rd) = ([n[last]], [d[last]])
  for width = last; width >= 1; width = width - 1 {
    for i in 0..<width {
      n[i] = n[i].lerp(n[i + 1], t)
      d[i] = d[i] * (1.0 - t) + d[i + 1] * t
    }
    ln.push(n[0])
    ld.push(d[0])
    rn.push(n[width - 1])
    rd.push(d[width - 1])
  }
  ({ n: ln, d: ld, }, { n: rn.rev(), d: rd.rev(), })
}

///|
fn Homogeneous::range(
  self : Homogeneous,
  a : Double,
  b : Double,
) -> Homogeneous {
  let left = if b < 1.0 { self.split(b).0 } else { self }
  if a > 0.0 {
    left.split(a / b).1
  } else {
    left
  }
}

///|
/// Enclosures of a curve's place (from its start) and first three derivatives.
priv struct Jets {
  v : Span2
  a : Span2
  j : Span2
}

///|
fn Homogeneous::derivatives(self : Homogeneous) -> Jets raise SketchError {
  let origin = self.n[0].over(self.d[0])
  let mut n = self.n.mapi((i, p) => p - origin.scale(self.d[i]))
  let mut d = self.d
  let nh = []
  let dh = []
  for _ in 0..<4 {
    nh.push(Span2::hull(n))
    dh.push(Range::hull(d, x => x))
    let degree = (n.length() - 1).to_double()
    let (from_n, from_d) = (n, d)
    if n.length() > 1 {
      n = Array::makei(from_n.length() - 1, i => {
        (from_n[i + 1] - from_n[i]).scale(degree)
      })
      d = Array::makei(from_d.length() - 1, i => {
        (from_d[i + 1] - from_d[i]) * degree
      })
    } else {
      n = [@values.vec2_zero]
      d = [0.0]
    }
  }
  let r = nh[0].div(dh[0])
  let v = nh[1].sub(r.mul(dh[1])).div(dh[0])
  let a = nh[2].sub(v.mul(dh[1].scale(2.0))).sub(r.mul(dh[2])).div(dh[0])
  let j = nh[3]
    .sub(a.mul(dh[1].scale(3.0)))
    .sub(v.mul(dh[2].scale(3.0)))
    .sub(r.mul(dh[3]))
    .div(dh[0])
  { v, a, j, }
}

///|
/// A bound of the second derivative of the exact offset over the whole piece.
fn Homogeneous::offset_second_bound(
  self : Homogeneous,
  distance : Double,
) -> Double raise SketchError {
  let { v, a, j, } = self.derivatives()
  let speed = v.lower()
  if speed <= 1.0e-12 {
    raise Invalid("offset source has an unresolved stationary tangent")
  }
  let curvature = v
    .cross(a)
    .div({ lo: @det.powi(speed, 3), hi: @det.powi(v.upper(), 3), })
  if curvature.scale(distance).hi >= 1.0 - 1.0e-8 {
    raise Invalid("offset crosses a curvature cusp")
  }
  let bound = a.upper() +
    distance.abs() *
    (2.0 * j.upper() / speed + 5.0 * @det.powi(a.upper() / speed, 2))
  if !@values.is_finite(bound) {
    raise Invalid("offset derivative bound overflow")
  }
  bound
}

///|
/// How a cubic is compared with the exact offset.
priv struct Certificate {
  tolerance : Double
  /// Cut the cubic where it is nearest the middle of the offset, not at 0.5.
  align_midpoints : Bool
}

///|
/// Take one unit of `work`.
fn spend(work : Ref[Int32]) -> Unit raise SketchError {
  if work.val == 0 {
    raise Invalid("offset certificate work limit exceeded")
  }
  work.val -= 1
}

///|
/// How far the ends of `cubic` are from those of the exact offset of `h`; refused
/// beyond `tolerance`.
fn end_error(
  h : Homogeneous,
  cubic : Cubic,
  distance : Double,
  tolerance : Double,
) -> Double raise SketchError {
  let error = fmax(
    cubic.p0.dist(h.normal_end(false, distance)),
    cubic.p3.dist(h.normal_end(true, distance)),
  )
  if error + 1.0e-10 > tolerance {
    raise Invalid("offset spline exceeds its endpoint error certificate")
  }
  error
}

///|
/// Prove that `cubic` stays within the tolerance of the exact offset of `h`. Cutting
/// both tightens the proof, not the curve.
///
/// A fit by chord length need not run at the source's speed. With `align_midpoints` the
/// middle of the exact offset is paired with a point of the cubic near it instead of the
/// one at 0.5. Each cut gives an increasing correspondence, so the bound holds for the
/// whole curves both ways. How well the nearest point was found matters to the proof's
/// success only.
fn certify(
  h : Homogeneous,
  cubic : Cubic,
  distance : Double,
  proof : Certificate,
  work : Ref[Int32],
  depth~ : Int32 = 0,
) -> Unit raise SketchError {
  let tolerance = proof.tolerance
  spend(work)
  let error = end_error(h, cubic, distance, tolerance)
  let bend = (a : @values.Vec2, b : @values.Vec2, c : @values.Vec2) => {
    (a - b.scale(2.0) + c).scale(6.0).len()
  }
  let cubic_second = fmax(
    bend(cubic.p2, cubic.p1, cubic.p0),
    bend(cubic.p3, cubic.p2, cubic.p1),
  )
  let second = Some(h.offset_second_bound(distance)) catch { _ => None }
  if second is Some(second) &&
    error + (second + cubic_second) / 8.0 * (1.0 + 1.0e-10) + 1.0e-10 <=
    tolerance {
    return
  }
  if depth >= 8 {
    raise Invalid(
      "offset spline exceeds its whole-span error or regularity certificate",
    )
  }
  let (left, right) = h.split(0.5)
  let curve = cubic.seg()
  let split = if proof.align_midpoints {
    curve.closest_param(left.normal_end(true, distance))
  } else {
    0.5
  }
  if !(split >= 1.0e-9 && split <= 1.0 - 1.0e-9) {
    raise Invalid("offset spline has no interior certificate correspondence")
  }
  let (a, b) = curve.split_at(split)
  certify(left, Cubic::of(a), distance, proof, work, depth=depth + 1)
  certify(right, Cubic::of(b), distance, proof, work, depth=depth + 1)
}

///|
/// Prove the same of a cubic that has the exact offset's points and derivatives at its
/// ends, and so runs on the parameter of `h`: the two are compared point for point. With
/// `e` their difference, `|e(u)| <= max(|e(0)|, |e(1)|) + max |e''| / 8`, and `e''` is
/// enclosed on equal parts of the span. The offset's own is
/// `o'' = p'' (1 - d k) - p' d k'` with `k = p' x p'' / |p'|^3` and
/// `k' = p' x p''' / |p'|^3 - 3 (p' x p'') (p' . p'') / |p'|^5`. `certify` bounds how far
/// each curve is from the chord on its own; this bound shrinks with the fit's error, so a
/// span can be as long as the fit is close.
fn certify_hermite(
  h : Homogeneous,
  cubic : Cubic,
  distance : Double,
  tolerance : Double,
  work : Ref[Int32],
) -> Unit raise SketchError {
  let error = end_error(h, cubic, distance, tolerance)
  let second = (u : Double) => {
    let from = cubic.p0 - cubic.p1.scale(2.0) + cubic.p2
    let to = cubic.p1 - cubic.p2.scale(2.0) + cubic.p3
    (from.scale(1.0 - u) + to.scale(u)).scale(6.0)
  }
  let d = Range::value(distance)
  let one = Range::value(1.0)
  for parts = 1; parts <= 64; parts = parts * 2 {
    let mut worst = 0.0
    for k in 0..<parts {
      spend(work)
      let u0 = k.to_double() / parts.to_double()
      let u1 = (k + 1).to_double() / parts.to_double()
      let { v, a, j, } = h.range(u0, u1).derivatives()
      let length = Range::value(u1 - u0)
      let squared = length.mul(length)
      let speed2 = v.dot(v)
      if !(speed2.lo > 1.0e-24) {
        raise Invalid("offset source has an unresolved stationary tangent")
      }
      let (slo, shi) = (speed2.lo.sqrt(), speed2.hi.sqrt())
      let cube : Range = { lo: @det.powi(slo, 3), hi: @det.powi(shi, 3), }
      let fifth : Range = { lo: @det.powi(slo, 5), hi: @det.powi(shi, 5), }
      let turn = v.cross(a)
      let curvature = turn.div(cube)
      if curvature.mul(d).hi >= 1.0 - 1.0e-8 {
        raise Invalid("offset crosses a curvature cusp")
      }
      let turning = v
        .cross(j)
        .div(cube)
        .sub(turn.mul(v.dot(a)).scale(3.0).div(fifth))
      let here = a.mul(one.sub(d.mul(curvature))).sub(v.mul(d.mul(turning)))
      // For a unit of the span's parameter.
      let offset_second = here.div(squared)
      let cubic_second = Span2::hull([second(u0), second(u1)])
      worst = fmax(worst, cubic_second.sub(offset_second).upper())
    }
    if !@values.is_finite(worst) {
      raise Invalid("offset derivative bound overflow")
    }
    if error + worst / 8.0 * (1.0 + 1.0e-10) + 1.0e-10 <= tolerance {
      return
    }
  }
  raise Invalid("offset spline exceeds its whole-span error certificate")
}

///|
/// The point of the offset of `seg` at `t`.
fn normal_point(
  seg : @values.Seg2,
  t : Double,
  d : Double,
) -> @values.Vec2 raise SketchError {
  guard seg.derivative(t).normalized() is Some(tangent) else {
    raise Invalid("offset source has a stationary tangent")
  }
  let p = seg.point_at(t) + tangent.perp().scale(d)
  if !p.is_finite() {
    raise Invalid("nonfinite offset point")
  }
  p
}
