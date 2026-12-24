// `bezier.rs`: rational Bézier curves in space on plain numbers: the homogeneous
// control point (`HPoint`), de Casteljau evaluation and splitting (`bezier_point`,
// `bezier_split`, `split` there), and the span a sweep path follows (`SpaceBezier`: its point,
// derivative, length by Gauss–Legendre, the point a share of the way along it by
// length, and its polyline within a tolerance).
//
// Reference: Piegl & Tiller, *The NURBS Book* (2nd ed.), §1.4 (de Casteljau).

///|
/// Rust's `f64::MIN_POSITIVE`, the least normal double.
const MIN_NORMAL : Double = 2.2250738585072014e-308

///|
/// A homogeneous control point `(x·w, y·w, z·w, w)`.
#derive(Eq, Debug)
pub(all) struct HPoint {
  /// x·w.
  x : Double
  /// y·w.
  y : Double
  /// z·w.
  z : Double
  /// The weight.
  w : Double
}

///|
/// All zero, weight included (no point).
pub let hpoint_zero : HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }

///|
pub impl Default for HPoint with fn default() {
  hpoint_zero
}

///|
/// The point `p` with weight `w`.
pub fn HPoint::weighted(p : @values.Vec3, w : Double) -> HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
/// The Cartesian point, if the weight is usable.
pub fn HPoint::project(self : HPoint) -> @values.Vec3? {
  let p = @values.vec3(self.x / self.w, self.y / self.w, self.z / self.w)
  if self.w.abs() > MIN_NORMAL && p.is_finite() {
    Some(p)
  } else {
    None
  }
}

///|
/// The weighted coordinates `(x·w, y·w, z·w)`.
pub fn HPoint::xyz(self : HPoint) -> @values.Vec3 {
  { x: self.x, y: self.y, z: self.z, }
}

///|
/// Whether every coordinate and the weight are finite.
pub fn HPoint::is_finite(self : HPoint) -> Bool {
  self.x.is_finite() &&
  self.y.is_finite() &&
  self.z.is_finite() &&
  self.w.is_finite()
}

///|
/// Every coordinate and the weight times `k` (Rust's `h * k`).
pub fn HPoint::scale(self : HPoint, k : Double) -> HPoint {
  { x: self.x * k, y: self.y * k, z: self.z * k, w: self.w * k, }
}

///|
pub impl Add for HPoint with fn add(self, o) {
  { x: self.x + o.x, y: self.y + o.y, z: self.z + o.z, w: self.w + o.w, }
}

///|
pub impl Sub for HPoint with fn sub(self, o) {
  { x: self.x - o.x, y: self.y - o.y, z: self.z - o.z, w: self.w - o.w, }
}

///|
/// A Bézier curve's point at `x` in `[0, 1]` (de Casteljau, NURBS Book §1.4);
/// `hpoint_zero` for no control points.
pub fn bezier_point(ctrl : ArrayView[HPoint], x : Double) -> HPoint {
  bezier_split(ctrl, x).0.last().unwrap_or(hpoint_zero)
}

///|
/// Split a Bézier curve at `x` (de Casteljau): control points of `[0, x]` and
/// `[x, 1]`.
pub fn bezier_split(
  ctrl : ArrayView[HPoint],
  x : Double,
) -> (Array[HPoint], Array[HPoint]) {
  let left : Array[HPoint] = []
  let right : Array[HPoint] = []
  let mut pts = ctrl.to_owned()
  while (pts.get(0), pts.last()) is (Some(f), Some(l)) {
    left.push(f)
    right.push(l)
    pts = Array::makei(pts.length() - 1, i => {
      pts[i].scale(1.0 - x) + pts[i + 1].scale(x)
    })
  }
  right.rev_in_place()
  (left, right)
}

///|
/// A rational Bézier span in space (a sweep path's free-form segment): degree
/// 1…`MAX_BEZIER_DEGREE`, homogeneous control points `(x·w, y·w, z·w, w)` with
/// positive weights, on 0…1. A drawn 3D spline's spans are cubics of weight one;
/// an edge's NURBS curve and an ellipse are spans of their degree, exactly.
#derive(Eq, Debug)
struct SpaceBezier {
  p : Array[HPoint]
}

///|
/// Pieces a span's length is integrated over (8-point Gauss–Legendre on each).
const LENGTH_PIECES : Int32 = 16

///|
/// Nodes and weights of the 8-point Gauss–Legendre rule on [-1, 1].
let gauss_8 : ReadOnlyArray[(Double, Double)] = [
  (-0.9602898564975362, 0.10122853629037626),
  (-0.7966664774136267, 0.22238103445337447),
  (-0.525532409916329, 0.3137066458778873),
  (-0.1834346424956498, 0.362683783378362),
  (0.1834346424956498, 0.362683783378362),
  (0.525532409916329, 0.3137066458778873),
  (0.7966664774136267, 0.22238103445337447),
  (0.9602898564975362, 0.10122853629037626),
]

///|
/// The span over `ctrl` (2…`MAX_BEZIER_CTRL` finite homogeneous points, positive
/// weights).
pub fn SpaceBezier::new(ctrl : ArrayView[HPoint]) -> SpaceBezier? {
  let count = ctrl.length()
  if count < 2 || count > @values.MAX_BEZIER_CTRL {
    return None
  }
  if ctrl.any(q => !q.is_finite() || q.w.is_nan() || q.w <= 0.0) {
    return None
  }
  Some({ p: ctrl.to_owned(), })
}

///|
/// The cubic over four points (weights one).
pub fn SpaceBezier::cubic(
  p0 : @values.Vec3,
  p1 : @values.Vec3,
  p2 : @values.Vec3,
  p3 : @values.Vec3,
) -> SpaceBezier? {
  SpaceBezier::new([p0, p1, p2, p3].map(q => HPoint::weighted(q, 1.0)))
}

///|
/// Its degree (1…`MAX_BEZIER_DEGREE`).
pub fn SpaceBezier::degree(self : SpaceBezier) -> Int32 {
  self.p.length() - 1
}

///|
/// The homogeneous control points.
pub fn SpaceBezier::ctrl(self : SpaceBezier) -> ArrayView[HPoint] {
  self.p
}

///|
/// The point at `x` (0…1).
pub fn SpaceBezier::point(self : SpaceBezier, x : Double) -> @values.Vec3? {
  bezier_point(self.p, x).project()
}

///|
/// Its first control point (the origin if that has no point).
pub fn SpaceBezier::start(self : SpaceBezier) -> @values.Vec3 {
  match self.p.get(0) {
    Some(q) => q.project().unwrap_or(@values.vec3_zero)
    None => @values.vec3_zero
  }
}

///|
/// Its last control point (the origin if that has no point).
pub fn SpaceBezier::end(self : SpaceBezier) -> @values.Vec3 {
  match self.p.last() {
    Some(q) => q.project().unwrap_or(@values.vec3_zero)
    None => @values.vec3_zero
  }
}

///|
/// The ends of piece `i` of the `LENGTH_PIECES`.
fn length_piece(i : Int32) -> (Double, Double) {
  (
    i.to_double() / LENGTH_PIECES.to_double(),
    (i + 1).to_double() / LENGTH_PIECES.to_double(),
  )
}

///|
/// Its vector area ½∫ (r − `about`) × r′, by 8-point Gauss–Legendre on each of the
/// 16 pieces: exact to rounding for a polynomial span of degree up to 8 (the
/// integrand's degree is at most twice the span's less one), and for a span in a
/// plane square to that plane however it is weighted, since every sample is. The
/// vector areas of a closed chain of spans, about one point, add up to the area it
/// encloses along its normal.
pub fn SpaceBezier::vector_area(
  self : SpaceBezier,
  about : @values.Vec3,
) -> @values.Vec3? {
  let mut sum = @values.vec3_zero
  for i in 0..<LENGTH_PIECES {
    let (a, b) = length_piece(i)
    let mid = 0.5 * (a + b)
    let half = 0.5 * (b - a)
    for node in gauss_8 {
      let (x, w) = node
      let t = mid + half * x
      guard self.point(t) is Some(p) && self.derivative(t) is Some(d) else {
        return None
      }
      let r = p - about
      let k = 0.5 * w * half
      sum = {
        x: sum.x + k * (r.y * d.z - r.z * d.y),
        y: sum.y + k * (r.z * d.x - r.x * d.z),
        z: sum.z + k * (r.x * d.y - r.y * d.x),
      }
    }
  }
  Some(sum)
}

///|
/// The derivative at `x`: the quotient rule on the homogeneous curve and its
/// hodograph.
pub fn SpaceBezier::derivative(self : SpaceBezier, x : Double) -> @values.Vec3? {
  let c = self.p
  let n = self.degree().to_double()
  let hodograph = Array::makei(self.degree(), i => (c[i + 1] - c[i]).scale(n))
  let h = bezier_point(c, x)
  let d = bezier_point(hodograph, x)
  if h.w.abs() > MIN_NORMAL {
    let v = (d.xyz().scale(h.w) - h.xyz().scale(d.w)).scale(1.0 / (h.w * h.w))
    if v.is_finite() {
      return Some(v)
    }
  }
  None
}

///|
/// The span the other way round.
pub fn SpaceBezier::reversed(self : SpaceBezier) -> SpaceBezier {
  { p: self.p.rev(), }
}

///|
/// The span carried by the affine map `f` of points (weights kept: an affine image
/// of a rational Bézier is the Bézier of the images of its control points).
pub fn SpaceBezier::mapped(
  self : SpaceBezier,
  f : (@values.Vec3) -> @values.Vec3,
) -> SpaceBezier? {
  let ctrl : Array[HPoint] = []
  for q in self.p {
    guard q.project() is Some(p) else { return None }
    ctrl.push(HPoint::weighted(f(p), q.w))
  }
  SpaceBezier::new(ctrl)
}

///|
/// The control points as Cartesian points, each with its weight.
pub fn SpaceBezier::weighted_points(
  self : SpaceBezier,
) -> Array[(@values.Vec3, Double)]? {
  let out : Array[(@values.Vec3, Double)] = []
  for q in self.p {
    guard q.project() is Some(p) else { return None }
    out.push((p, q.w))
  }
  Some(out)
}

///|
/// The length from `a` to `b` (8-point Gauss–Legendre).
fn SpaceBezier::length_between(
  self : SpaceBezier,
  a : Double,
  b : Double,
) -> Double? {
  let mid = 0.5 * (a + b)
  let half = 0.5 * (b - a)
  let mut sum = 0.0
  for node in gauss_8 {
    let (x, w) = node
    guard self.derivative(mid + half * x) is Some(d) else { return None }
    sum += w * half * d.len()
  }
  Some(sum)
}

///|
/// The length before each of the pieces, and the whole length last.
fn SpaceBezier::lengths(self : SpaceBezier) -> Array[Double]? {
  let out = [0.0]
  let mut total = 0.0
  for i in 0..<LENGTH_PIECES {
    let (a, b) = length_piece(i)
    guard self.length_between(a, b) is Some(l) else { return None }
    total += l
    out.push(total)
  }
  if total.is_finite() {
    Some(out)
  } else {
    None
  }
}

///|
/// Its length (`None` for a span that does not evaluate).
pub fn SpaceBezier::length(self : SpaceBezier) -> Double? {
  match self.lengths() {
    Some(table) => table.last()
    None => None
  }
}

///|
/// The point `f` (0…1) of the way along the span by length, and the unit direction
/// there.
pub fn SpaceBezier::along(
  self : SpaceBezier,
  f : Double,
) -> (@values.Vec3, @values.Vec3)? {
  guard self.lengths() is Some(table) && table.last() is Some(total) else {
    return None
  }
  let want = total * f.clamp(min=0.0, max=1.0)
  // The lengths rise, so those at or below `want` come first; none is, for a `want`
  // that is not a number.
  let below = table.iter().take_while(l => l <= want).count()
  let k = (below - 1).clamp(min=0, max=LENGTH_PIECES - 1)
  guard table.get(k) is Some(before) else { return None }
  let (a, end) = length_piece(k)
  let mut lo = a
  let mut hi = end
  for _ in 0..<60 {
    let x = 0.5 * (lo + hi)
    guard self.length_between(a, x) is Some(l) else { return None }
    if before + l < want {
      lo = x
    } else {
      hi = x
    }
  }
  let x = 0.5 * (lo + hi)
  guard self.point(x) is Some(p) &&
    self.derivative(x) is Some(d) &&
    d.normalized() is Some(way) else {
    return None
  }
  Some((p, way))
}

///|
/// Points along the span, without its start, every chord within `tol` of it (by
/// the bound on the homogeneous second differences, as for a polynomial span of
/// weight one; a rational span's homogeneous bound over its smallest weight).
pub fn SpaceBezier::polyline(
  self : SpaceBezier,
  tol : Double,
) -> Array[@values.Vec3] {
  let c = self.p
  let n = self.degree().to_double()
  let mut wmin = @double.infinity
  for q in c {
    wmin = wmin.fmin(q.w)
  }
  wmin = wmin.fmax(1.0e-12)
  let mut widest = 0.0
  for i in 2..<c.length() {
    let bend = (c[i - 2] - c[i - 1].scale(2.0) + c[i]).xyz().len()
    widest = widest.fmax(bend)
  }
  let bend = widest * n * (n - 1.0).fmax(1.0) / wmin
  let k = @det.sqrt(bend / (8.0 * tol.fmax(1.0e-9)))
    .ceil()
    .to_int()
    .clamp(min=1, max=512)
  let out : Array[@values.Vec3] = []
  for i in 1..<=k {
    if self.point(i.to_double() / k.to_double()) is Some(p) {
      out.push(p)
    }
  }
  out
}
