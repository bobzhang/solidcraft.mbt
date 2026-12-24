// `arc_fit.rs`: tangent circular arcs through given points and directions, as sweep path
// spans (`PathSpan`): the arc that leaves a point along a direction and passes through
// another (`arc_leaving`), and the biarc, two such arcs joined tangent, from a point and
// direction to another point and direction (`biarc`). A cable or hose laid through
// points it must pass, each with its direction there, is swept along these: they keep
// its tangent continuous, and a sweep along arcs and lines builds where it bends a few
// radii tight.
//
// A free curve in space (`SpaceBezier`, rational or not) is followed by such biarcs
// within a tolerance, proved and not sampled (`fit_arcs`). In the frame of an arc
// (origin at its start, `u` outward from its centre, `v` along it, `h` along its axis)
// the curve's homogeneous Bernstein coefficients `U, V, H, W` give polynomials whose
// coefficients bound them over a whole stretch:
// - `H / W`, how far it lies off the arc's plane;
// - `(U^2 + V^2 + 2 r U W) / W^2`, which is `rho^2 - r^2` for its distance `rho` from the
//   axis: how far it lies off the arc's cylinder;
// - `V` and the same for the arc's end, how far it strays past either end;
// - `P V' - V P'` with `P = U + r W`, the sign of its turn about the axis: never
//   negative, the curve runs along the arc from end to end without turning back.
//
// So each point of the curve lies near the arc, and, the curve's angle about the axis
// running from the arc's one end to its other, each point of the arc has a point of the
// curve near it.

///|
/// The least turn `arc_leaving` makes an arc of, radians: less is a line.
pub const MIN_ARC_TURN : Double = 1.0e-9

///|
/// The span from `a` leaving along `t` (unit) to `b`: the circular arc tangent to `t` at
/// `a` through `b`, turning by twice the angle between `t` and the chord, or the line
/// from `a` to `b` where `b` is straight ahead (the arc would turn by less than
/// `MIN_ARC_TURN`), where `b` is straight behind (no one circle), or where the points
/// coincide.
pub fn arc_leaving(
  a : @values.Vec3,
  t : @values.Vec3,
  b : @values.Vec3,
) -> PathSpan {
  let line = PathSpan::Line(a~, b~)
  let c = b - a
  let ahead = t.dot(c)
  let side = c - t.scale(ahead)
  let off = side.len()
  if off <= 1.0e-9 * c.len().fmax(1.0e-300) && ahead >= 0.0 {
    return line
  }
  guard side.normalized() is Some(normal) else { return line }
  let radius = c.dot(c) / (2.0 * c.dot(normal))
  let center = a + normal.scale(radius)
  let axis = match t.cross(normal).normalized() {
    Some(axis) => axis
    None => @values.vec3_z
  }
  // The tangent-chord angle, doubled.
  let angle = 2.0 * @det.atan2(off, ahead)
  if angle.is_nan() || angle < MIN_ARC_TURN {
    return line
  }
  Arc(a~, center~, axis~, angle~)
}

///|
/// The direction at `b` of the arc from `a` leaving along `t` (unit) through `b`: `t`
/// mirrored in the chord's normal plane (`t` itself where the points coincide).
fn arriving(
  a : @values.Vec3,
  t : @values.Vec3,
  b : @values.Vec3,
) -> @values.Vec3 {
  match (b - a).normalized() {
    Some(c) => c.scale(2.0 * t.dot(c)) - t
    None => t
  }
}

///|
/// The biarc from `p0` leaving along `t0` to `p1` arriving along `t1` (both unit): two
/// arcs (`arc_leaving`, so a line where one is straight) meeting tangent at the joint,
/// their tangent lengths equal. Directions alike give a line or an S where they lead to
/// `p1` (or across the chord). `None` where the points coincide, where alike directions
/// lead back from `p1` (no biarc joins them), where the joint collapses onto an endpoint
/// (such as collinear opposing directions), or for numbers that are not finite.
pub fn biarc(
  p0 : @values.Vec3,
  t0 : @values.Vec3,
  p1 : @values.Vec3,
  t1 : @values.Vec3,
) -> (PathSpan, PathSpan)? {
  let v = p1 - p0
  let vv = v.dot(v)
  if !(vv > 0.0 && vv.is_finite()) {
    return None
  }
  let chord = @det.sqrt(vv)
  let denominator = 2.0 * (1.0 - t0.dot(t1))
  let d = if denominator.abs() < 1.0e-12 {
    // Alike directions: a straight line or an S where they lead to the next point (or
    // across it); none where they lead back from it.
    let along = v.dot(t1)
    if along.abs() < 1.0e-12 * chord {
      chord / 2.0
    } else if along > 0.0 {
      vv / (4.0 * along)
    } else {
      return None
    }
  } else {
    let b = v.dot(t0 + t1)
    (-b + @det.sqrt(b * b + denominator * vv)) / denominator
  }
  if !(d.is_finite() && d > 0.0) {
    return None
  }
  let joint = (p0 + t0.scale(d) + p1 - t1.scale(d)).scale(0.5)
  // Refuse when the joint collapses onto either endpoint (e.g. collinear opposing
  // tangents, or any chord aligned with `t0 - t1`), which would otherwise produce a
  // zero-length line and a reversed tangent.
  let min_span = MIN_ARC_TURN * chord
  let first_len = (joint - p0).len()
  let second_len = (p1 - joint).len()
  if !(first_len > min_span &&
    first_len.is_finite() &&
    second_len > min_span &&
    second_len.is_finite()) {
    return None
  }
  // The second arc leaves the joint as the first arrives there.
  Some(
    (
      arc_leaving(p0, t0, joint),
      arc_leaving(joint, arriving(p0, t0, joint), p1),
    ),
  )
}

///|
/// The largest radius (mm) of an arc `fit_arcs` gives: a wider one is its chord.
const MAX_ARC_RADIUS : Double = 1.0e7

///|
/// Deepest halving of a span while it is fitted.
const MAX_FIT_DEPTH : Int32 = 30

///|
/// Most stretches of a span tried before it is given up (2^16).
const MAX_FIT_STEPS : Int32 = 65536

///|
/// Deepest halving of a stretch while one piece is proved to follow it.
const MAX_CELL_DEPTH : Int32 = 12

///|
/// A stretch no larger than this (mm) is a point.
const FIT_POINT : Double = 1.0e-9

///|
/// The rounding allowed for, as a share of the size of the terms a bound is formed from
/// (2^-40).
const SLACK : Double = 1.0 / 1099511627776.0

///|
/// The projected points of homogeneous controls; `None` where one has none.
fn projected(ctrl : ArrayView[HPoint]) -> Array[@values.Vec3]? {
  let points = Array(capacity=ctrl.length())
  for q in ctrl {
    guard q.project() is Some(p) else { return None }
    points.push(p)
  }
  Some(points)
}

///|
/// The lines and circular arcs (each of at most half a turn), end to end, that follow
/// `span` within `tol`, both ways: every point of the span lies within `tol` of them, and
/// every point of theirs within `tol` of the span, proved over the whole of it (see the
/// file's notes). The first starts where the span does and the last ends where it does;
/// they join tangent, but where the span itself turns back (a cusp) or a wide arc is
/// taken as its chord. Stretches of the span no larger than a picometre are passed over.
/// `None` for a tolerance that is not finite and positive, a span of no length, or one no
/// pieces were proved to follow.
pub fn fit_arcs(span : SpaceBezier, tol : Double) -> Array[PathSpan]? {
  if !(tol.is_finite() && tol > 0.0) {
    return None
  }
  let out : Array[PathSpan] = []
  // Stretches still to fit, the next one last.
  let todo : Array[(Array[HPoint], Int32)] = [(span.ctrl().to_owned(), 0)]
  for _ in 0..<MAX_FIT_STEPS {
    guard todo.pop() is Some((ctrl, depth)) else {
      return if out.is_empty() { None } else { Some(out) }
    }
    guard projected(ctrl) is Some(points) &&
      points.get(0) is Some(p0) &&
      points.last() is Some(p1) else {
      return None
    }
    if points.all(p => p.dist(p0) <= FIT_POINT) {
      continue
    }
    match fitted(points, p0, p1) {
      Some(pieces) if followed(ctrl, pieces, tol) => out.append(pieces)
      _ => {
        if depth >= MAX_FIT_DEPTH {
          return None
        }
        let (left, right) = bezier_split(ctrl, 0.5)
        todo.push((right, depth + 1))
        todo.push((left, depth + 1))
      }
    }
  }
  None
}

///|
/// The biarc of a stretch with the projected controls `points`, from the first (`p0`) to
/// the last (`p1`), its wide arcs as their chords; one line where both are.
fn fitted(
  points : Array[@values.Vec3],
  p0 : @values.Vec3,
  p1 : @values.Vec3,
) -> Array[PathSpan]? {
  guard leaving(points.iter()) is Some(t0) &&
    leaving(points.rev_iter()) is Some(back) &&
    biarc(p0, t0, p1, back.scale(-1.0)) is Some((first, second)) else {
    return None
  }
  let joint = second.start()
  match (chord_if_wide(first, joint), chord_if_wide(second, p1)) {
    (Line(a~, ..), Line(b~, ..)) => Some([Line(a~, b~)])
    (first, second) => Some([first, second])
  }
}

///|
/// The direction a Bézier of these points leaves its first one in.
fn leaving(points : Iter[@values.Vec3]) -> @values.Vec3? {
  let mut from : @values.Vec3? = None
  for p in points {
    match from {
      None => from = Some(p)
      Some(from) => if (p - from).normalized() is Some(way) { return Some(way) }
    }
  }
  None
}

///|
/// `piece`, or its chord to `end` (where it ends) for an arc wider than
/// `MAX_ARC_RADIUS`.
fn chord_if_wide(piece : PathSpan, end : @values.Vec3) -> PathSpan {
  match piece {
    Arc(a~, center~, ..) if a.dist(center) > MAX_ARC_RADIUS => Line(a~, b=end)
    _ => piece
  }
}

///|
/// Whether `pieces` (one, or two joined tangent) are proved to follow the stretch of
/// homogeneous controls `ctrl` within `tol`, both ways. The stretch is cut where it
/// crosses the plane square to two pieces at their joint, and each part proved against
/// its own piece.
fn followed(
  ctrl : ArrayView[HPoint],
  pieces : ArrayView[PathSpan],
  tol : Double,
) -> Bool {
  match pieces {
    [only] => follows(ctrl, only, tol)
    [first, second] => {
      guard first.tangents() is Some((_, along)) &&
        crossing(ctrl, second.start(), along) is Some(t) else {
        return false
      }
      let (before, after) = bezier_split(ctrl, t)
      follows(before, first, tol) && follows(after, second, tol)
    }
    _ => false
  }
}

///|
/// Where the stretch `ctrl` crosses the plane through `joint` square to `along`, from
/// behind it to ahead of it; `None` where it does not start behind and end ahead.
fn crossing(
  ctrl : ArrayView[HPoint],
  joint : @values.Vec3,
  along : @values.Vec3,
) -> Double? {
  let ahead = ctrl.map(q => (q.xyz() - joint.scale(q.w)).dot(along))
  guard ahead.get(0) is Some(first) &&
    ahead.last() is Some(last) &&
    first < 0.0 &&
    last > 0.0 else {
    return None
  }
  let mut low = 0.0
  let mut high = 1.0
  for _ in 0..<50 {
    let t = 0.5 * (low + high)
    guard bernstein_cut(ahead, t).1.get(0) is Some(at) else { return None }
    if at < 0.0 {
      low = t
    } else {
      high = t
    }
  }
  Some(0.5 * (low + high))
}

///|
/// Whether the one `piece` is proved to follow the stretch `ctrl` within `tol`, both
/// ways. The stretch must start and end at the piece's ends, within a thousandth of `tol`
/// along it; what of the piece is past the curve's own ends is that short, and the room
/// left for it is ten times that.
fn follows(ctrl : ArrayView[HPoint], piece : PathSpan, tol : Double) -> Bool {
  guard Track::of_piece(piece) is Some(track) &&
    projected(ctrl) is Some(points) &&
    points.get(0) is Some(first) &&
    points.last() is Some(last) else {
    return false
  }
  let mut size = 0.0
  for p in points {
    size = size.fmax(p.len())
  }
  size = size.fmax(track.a.len())
  let room = 0.99 * tol - SLACK * size
  let cell = track.cell(ctrl)
  let ends = (at : (Double, Double, Double)?, past : @values.Vec3) => {
    match at {
      Some((u, v, _)) =>
        (past.x * u + past.y * v + past.z).abs() <= 1.0e-3 * tol
      None => false
    }
  }
  first.dist(piece.start()) <= room &&
  last.dist(piece.end()) <= room &&
  ends(cell.start(), @values.vec3_y) &&
  ends(cell.end(), track.past) &&
  track.holds(cell, room, 0)
}

///|
/// The frame a piece is compared in: origin at its start, `y` along its direction there,
/// `x` away from its centre (any direction square to a line), `k` square to both.
priv struct Track {
  a : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  k : @values.Vec3
  /// An arc's radius; none for a line.
  radius : Double?
  /// `past.x u + past.y v + past.z` is how far the point `(u, v)` lies short of the
  /// piece's end: off the line from an arc's centre through its end, or along a line.
  past : @values.Vec3
}

///|
/// Of a line, or an arc of at most half a turn (what lies between its two end rays is
/// then what lies on the right side of both).
fn Track::of_piece(piece : PathSpan) -> Track? {
  match piece {
    Line(a~, b~) => {
      guard (b - a).normalized() is Some(y) else { return None }
      let x = y.any_perp()
      Some({
        a,
        x,
        y,
        k: x.cross(y),
        radius: None,
        past: @values.vec3(0.0, -1.0, (b - a).len()),
      })
    }
    Arc(a~, center~, axis~, angle~) if angle > 0.0 && angle <= PI => {
      guard (a - center).normalized() is Some(x) && axis.normalized() is Some(k) else {
        return None
      }
      let radius = (a - center).len()
      let (sin, cos) = @det.sin_cos(angle)
      Some({
        a,
        x,
        y: k.cross(x),
        k,
        radius: Some(radius),
        past: @values.vec3(sin, -cos, radius * sin),
      })
    }
    _ => None
  }
}

///|
/// The stretch `ctrl` in this frame.
fn Track::cell(self : Track, ctrl : ArrayView[HPoint]) -> Cell {
  let along = (d : @values.Vec3) => {
    ctrl.map(q => (q.xyz() - self.a.scale(q.w)).dot(d))
  }
  {
    u: along(self.x),
    v: along(self.y),
    h: along(self.k),
    w: ctrl.map(q => q.w),
  }
}

///|
/// Whether `cell` is proved to lie within `room` of the piece and to run along it without
/// turning back, halved as often as it takes; not once a point of it lies further off.
fn Track::holds(
  self : Track,
  cell : Cell,
  room : Double,
  depth : Int32,
) -> Bool {
  if self.bound(cell) <= room && self.advances(cell) {
    return true
  }
  if depth >= MAX_CELL_DEPTH {
    return false
  }
  let (left, right) = cell.halves()
  left.end() is Some(p) &&
  self.off(p) <= room &&
  self.holds(left, room, depth + 1) &&
  self.holds(right, room, depth + 1)
}

///|
/// How far the point `(u, v, h)` lies off the piece's whole circle or line.
fn Track::off(self : Track, p : (Double, Double, Double)) -> Double {
  let (u, v, h) = p
  let across = match self.radius {
    Some(r) => {
      let f = u * u + v * v + 2.0 * r * u
      f.abs() / (r + @det.sqrt((r * r + f).fmax(0.0)))
    }
    None => u.abs()
  }
  @det.hypot(across, h)
}

///|
/// A bound on how far any point of `cell` lies from the piece: its distance off the
/// circle (or line) in the piece's plane, how far it strays past an end (and that stray
/// squared over the radius left, what the circle falls away over it), and its height off
/// the plane.
fn Track::bound(self : Track, cell : Cell) -> Double {
  let w_min = least_coefficient(cell.w)
  if !(w_min.is_finite() && w_min > 0.0) {
    return @double.infinity
  }
  let mu = most_coefficient(cell.u)
  let mv = most_coefficient(cell.v)
  let mw = most_coefficient(cell.w)
  let past = self.past
  let short = zipped(
    zipped(cell.u, cell.v, (u, v) => past.x * u + past.y * v),
    cell.w,
    (uv, w) => uv + past.z * w,
  )
  let terms = past.x.abs() * mu + past.y.abs() * mv + past.z.abs() * mw + mv
  let stray = (
      (-least_coefficient(cell.v)).fmax(-least_coefficient(short)).fmax(0.0) +
      SLACK * terms
    ) /
    w_min
  let across = match self.radius {
    Some(r) => {
      let uu = bernstein_product(cell.u, cell.u)
      let vv = bernstein_product(cell.v, cell.v)
      let uw = bernstein_product(cell.u, cell.w)
      let f = zipped(zipped(uu, vv, (uu, vv) => uu + vv), uw, (s, uw) => {
        s + 2.0 * r * uw
      })
      // |rho^2 - r^2| <= gap, so rho is at least the root of r^2 - gap, and |rho - r| =
      // |rho^2 - r^2| / (rho + r) at most this.
      let gap = (
          most_coefficient(f) + SLACK * (mu * mu + mv * mv + 2.0 * r * mu * mw)
        ) /
        (w_min * w_min)
      let radial = gap / (r + @det.sqrt((r * r - gap).fmax(0.0)))
      radial + stray + stray * stray / (r - radial).fmax(0.5 * r)
    }
    None => mu / w_min + stray
  }
  @det.hypot(across, most_coefficient(cell.h) / w_min)
}

///|
/// Whether `cell` never turns back along the piece: the numerator of its turn about the
/// arc's axis (of its speed along a line) has no coefficient below zero but for rounding.
fn Track::advances(self : Track, cell : Cell) -> Bool {
  let p = match self.radius {
    Some(r) => zipped(cell.u, cell.w, (u, w) => u + r * w)
    None => cell.w
  }
  let dp = coefficient_steps(p)
  let dv = coefficient_steps(cell.v)
  let ahead = bernstein_product(p, dv)
  let back = bernstein_product(cell.v, dp)
  let turn = zipped(ahead, back, (a, b) => a - b)
  least_coefficient(turn) >=
  -SLACK *
  (
    most_coefficient(p) * most_coefficient(dv) +
    most_coefficient(cell.v) * most_coefficient(dp)
  )
}

///|
/// A stretch of a curve in a `Track`'s frame: the Bernstein coefficients of its
/// homogeneous coordinates and its weight.
priv struct Cell {
  u : Array[Double]
  v : Array[Double]
  h : Array[Double]
  w : Array[Double]
}

///|
fn Cell::start(self : Cell) -> (Double, Double, Double)? {
  match (self.u.get(0), self.v.get(0), self.h.get(0), self.w.get(0)) {
    (Some(u), Some(v), Some(h), Some(w)) => Some((u / w, v / w, h / w))
    _ => None
  }
}

///|
fn Cell::end(self : Cell) -> (Double, Double, Double)? {
  match (self.u.last(), self.v.last(), self.h.last(), self.w.last()) {
    (Some(u), Some(v), Some(h), Some(w)) => Some((u / w, v / w, h / w))
    _ => None
  }
}

///|
fn Cell::halves(self : Cell) -> (Cell, Cell) {
  let (u0, u1) = bernstein_cut(self.u, 0.5)
  let (v0, v1) = bernstein_cut(self.v, 0.5)
  let (h0, h1) = bernstein_cut(self.h, 0.5)
  let (w0, w1) = bernstein_cut(self.w, 0.5)
  ({ u: u0, v: v0, h: h0, w: w0, }, { u: u1, v: v1, h: h1, w: w1, })
}

///|
/// `f` of the two lists' items pair by pair, as many as the shorter has.
fn zipped(
  a : Array[Double],
  b : Array[Double],
  f : (Double, Double) -> Double,
) -> Array[Double] {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  Array::makei(n, i => f(a[i], b[i]))
}

///|
/// De Casteljau on Bernstein coefficients: those of the parts before and after `t`
/// (`cut` in the original).
fn bernstein_cut(
  c : Array[Double],
  t : Double,
) -> (Array[Double], Array[Double]) {
  let left = Array(capacity=c.length())
  let right = Array(capacity=c.length())
  let mut rest = c
  while rest.get(0) is Some(first) && rest.last() is Some(last) {
    left.push(first)
    right.push(last)
    rest = zipped(rest, coefficient_steps(rest), (a, step) => a + step * t)
  }
  right.rev_in_place()
  (left, right)
}

///|
/// The Bernstein coefficients of the product of two Bernstein polynomials (Farouki and
/// Rajan, "Algorithms for polynomials in Bernstein form", CAGD 5, 1988).
fn bernstein_product(a : Array[Double], b : Array[Double]) -> Array[Double] {
  let m = if a.is_empty() { 0 } else { a.length() - 1 }
  let n = if b.is_empty() { 0 } else { b.length() - 1 }
  Array::makei(m + n + 1, l => {
    let mut sum = 0.0
    for i, p in a {
      if l >= i && b.get(l - i) is Some(q) {
        sum += binom(m, i) * binom(n, l - i) * p * q
      }
    }
    sum / binom(m + n, l)
  })
}

///|
/// The derivative's Bernstein coefficients, over the degree.
fn coefficient_steps(c : Array[Double]) -> Array[Double] {
  if c.length() < 2 {
    return []
  }
  Array::makei(c.length() - 1, i => c[i + 1] - c[i])
}

///|
/// The largest coefficient size (a bound on the polynomial's).
fn most_coefficient(c : Array[Double]) -> Double {
  c.fold(init=0.0, (m, v) => m.fmax(v.abs()))
}

///|
/// The least coefficient (the polynomial is never below it).
fn least_coefficient(c : Array[Double]) -> Double {
  c.fold(init=@double.infinity, (m, v) => m.fmin(v))
}

///|
/// Binomial coefficient `C(n, k)` for the small orders needed here (0 when `k > n`):
/// `binom` of `profile.rs`.
fn binom(n : Int32, k : Int32) -> Double {
  if k > n {
    return 0.0
  }
  let last = if k < n - k { k } else { n - k }
  let mut v = 1.0
  for i in 0..<last {
    v = v * (n - i).to_double() / (i + 1).to_double()
  }
  v
}

///|
/// How far a circular arc rounding the corner at `at`, between the straights from `prev`
/// and to `next`, sets back from the corner along each straight, per unit of its radius:
/// tan(θ/2) of the turn θ, in a form that keeps its precision on both sides of a right
/// angle. `None` where the path runs straight on (a turn of no more than `MIN_ARC_TURN`)
/// or `at` sits on a neighbour; infinite at a fold-back, which no arc rounds.
pub fn corner_setback(
  prev : @values.Vec3,
  at : @values.Vec3,
  next : @values.Vec3,
) -> Double? {
  let a = at - prev
  let b = next - at
  guard vector_angle_between(a, b, EFF_ZERO_SQ) is Some(turn) else {
    return None
  }
  if turn <= MIN_ARC_TURN {
    return None
  }
  let over = (v : @values.Vec3) => {
    let l = v.len()
    @values.vec3(v.x / l, v.y / l, v.z / l)
  }
  let (u, v) = (over(a), over(b))
  let (sin, cos) = (u.cross(v).len(), u.dot(v))
  Some(
    if sin == 0.0 {
      @double.infinity
    } else if cos >= 0.0 {
      sin / (1.0 + cos)
    } else {
      (1.0 - cos) / sin
    },
  )
}
