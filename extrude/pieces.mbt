// Ported from crates/kernel-solidcore/src/smlib_sweeps.rs (`curves`, `unfolded`,
// `broken_at_seams`), solidcore-sweep/src/loft_sections/runs.rs (`joined_pieces`) and
// solidcore-kernel/src/primitive/primitive_creation/p3/sweeps.rs (`split`): the free-form
// segments of a profile as the B-splines that are swept.

///|
/// Control points with their weights, not multiplied by them.
type Poles = Array[(Vec3, Double)]

///|
/// The control points of a free-form segment on `plane`; none for a line or an arc.
fn poles(plane : Plane, seg : Seg2) -> Poles? {
  let of = (points : Array[Vec2]) => {
    Some(points.map(q => (plane.to_world(q), 1.0)))
  }
  match seg {
    Cubic(p0~, p1~, p2~, p3~) => of([p0, p1, p2, p3])
    Conic(a~, apex~, b~, w~) =>
      Some([
        (plane.to_world(a), 1.0),
        (plane.to_world(apex), w),
        (plane.to_world(b), 1.0),
      ])
    Bezier(p) => of(p)
    Line(..) | Arc(..) => None
  }
}

///|
/// The cosine of the sharpest turn (160 degrees) a segment's control polygon may take
/// before the segment is swept as its halves.
const UNFOLD_TURN : Double = -0.9396926207859084

///|
/// The cosine of the sharpest turn (169.9 degrees) a closed run may take at its start.
const SEAM_TURN : Double = -0.9845031799744367

///|
/// Whether the control polygon turns back between two steps; a step too short to have a
/// direction is passed over.
fn turns_back(points : Poles) -> Bool {
  let mut size = 1.0
  for q in points {
    size = fmax(size, @geom.vector_length(q.0))
  }
  let mut last : Vec3? = None
  for i in 1..<points.length() {
    let d = points[i].0 - points[i - 1].0
    guard @geom.vector_length(d) > size * 1.0e-12 &&
      @geom.vector_unit(d) is Some(step) else {
      continue
    }
    if last is Some(l) && l.dot(step) < UNFOLD_TURN {
      return true
    }
    last = Some(step)
  }
  false
}

///|
/// The control points of the two halves of a Bézier, split at the middle of its parameter.
fn halved(points : Array[HPoint]) -> (Array[HPoint], Array[HPoint]) {
  let mut row = points
  let (left, right) = ([], [])
  while row is [first, .., last] {
    left.push(first)
    right.push(last)
    row = Array::makei(row.length() - 1, i => {
      let (a, b) = (row[i], row[i + 1])
      {
        x: 0.5 * (a.x + b.x),
        y: 0.5 * (a.y + b.y),
        z: 0.5 * (a.z + b.z),
        w: 0.5 * (a.w + b.w),
      }
    })
  }
  if row is [only] {
    left.push(only)
    right.push(only)
  }
  right.rev_in_place()
  (left, right)
}

///|
/// A Bézier whose control polygon turns back as its halves, up to `depth` times over.
fn unfolded(points : Poles, depth : Int32) -> Array[Poles] {
  if depth == 0 || !turns_back(points) {
    return [points]
  }
  let plain = (h : HPoint) => (divided(h, h.w != 0.0), h.w)
  let (left, right) = halved(points.map(q => weighted(q.0, q.1)))
  let (left, right) = (left.map(plain), right.map(plain))
  let out = unfolded(left, depth - 1)
  out.append(unfolded(right, depth - 1))
  out
}

///|
/// Béziers of one degree, each starting where the last ends, as one B-spline: knots
/// repeated at each joint, each span as long as keeps the speed through the joint.
fn joined(pieces : Array[Poles]) -> Nurb? {
  guard pieces.get(0) is Some(head) && head.length() >= 2 else { return None }
  let degree = head.length() - 1
  let points = head.copy()
  let knots = Array::make(degree + 1, 0.0)
  let mut start = 0.0
  let mut span = 1.0
  for i in 1..<pieces.length() {
    guard pieces[i] is [first, second, ..] &&
      pieces[i].length() == degree + 1 &&
      points is [.., before, last] else {
      return None
    }
    let scale = last.1 / first.1
    guard scale > 0.0 && scale < @double.infinity else { return None }
    let ending = (last.0 - before.0).scale(before.1 / last.1).scale(1.0 / span)
    let starting = (second.0 - first.0).scale(second.1 / first.1)
    let next = @geom.vector_length(starting) / @geom.vector_length(ending)
    start += span
    span = if next > 0.0 && next < @double.infinity { next } else { 1.0 }
    for j in 1..<(degree + 1) {
      points.push((pieces[i][j].0, pieces[i][j].1 * scale))
    }
    for _ in 0..<degree {
      knots.push(start)
    }
  }
  for _ in 0..<(degree + 1) {
    knots.push(start + span)
  }
  let rational = points.iter().any(q => q.1 != 1.0)
  Some({ degree, knots, points: points.map(q => weighted(q.0, q.1)), rational, })
}

///|
/// The curve of a run of free-form pieces on `plane`.
fn free_run(plane : Plane, run : Array[Piece]) -> Nurb raise ExtrudeError {
  let parts = []
  for p in run {
    guard poles(plane, p.seg) is Some(q) else {
      raise Invalid("the pieces of one curve are not Béziers of one degree")
    }
    if q.length() < 2 || q.length() > @values.MAX_BEZIER_DEGREE + 1 {
      raise Invalid("Bézier degree")
    }
    parts.append(unfolded(q, 4))
  }
  guard joined(parts) is Some(curve) else {
    raise Invalid("the pieces of one curve are not Béziers of one degree")
  }
  if curve.points.iter().any(q => !(q.w >= 1.0e-12 && q.w <= 1.0e12)) {
    raise Failed("SMLib extrude: a weight is out of range")
  }
  curve
}

///|
/// The pieces, each closed run that turns back at its own start broken half-way round.
fn broken_at_seams(plane : Plane, pieces : Array[Piece]) -> Array[Piece] {
  // the directions a piece leaves its start and reaches its end in
  let legs = (p : Piece) => {
    guard poles(plane, p.seg) is Some([(first, _), .., (last, _)] as all) else {
      return None
    }
    let tiny = 1.0e-12 *
      fmax(fmax(@geom.vector_length(first), @geom.vector_length(last)), 1.0)
    let mut leaves : Vec3? = None
    let mut reaches : Vec3? = None
    for q in all {
      if leaves is None && distance(q.0, first) > tiny {
        leaves = @geom.vector_unit(q.0 - first)
      }
      if distance(q.0, last) > tiny {
        reaches = @geom.vector_unit(last - q.0)
      }
    }
    match (leaves, reaches) {
      (Some(a), Some(b)) => Some((a, b))
      _ => None
    }
  }
  let out = pieces.copy()
  let mut i = 0
  while i < out.length() {
    let mut j = i + 1
    while j < out.length() && out[j].joins {
      j += 1
    }
    if j - i > 1 {
      let (last, first) = (out[j - 1], out[i])
      let start = first.seg.start()
      if last.seg.end().dist(start) <= 1.0e-9 * (1.0 + start.len()) &&
        legs(last) is Some((_, end)) &&
        legs(first) is Some((leave, _)) &&
        end.dot(leave) < SEAM_TURN {
        let half = i + (j - i) / 2
        out[half] = { ..out[half], joins: false, }
      }
    }
    i = j
  }
  out
}

///|
/// Whether two directions are parallel within a degree.
fn near_parallel(a : Vec3, b : Vec3) -> Bool {
  let cross = @geom.vector_length(a.cross(b))
  cross <=
  @det.sin(PI / 180.0) * @geom.vector_length(a) * @geom.vector_length(b)
}

///|
/// Whether the curve runs straight at an even speed (`is_line`).
fn Nurb::is_line(self : Nurb, samples : Int32, tol : Double) -> Bool {
  let n = self.points.length()
  let points = self.points.map(q => divided(q, self.rational))
  guard points is [start, .., end] else { return false }
  let base = end - start
  if base.dot(base) < tol * tol {
    return false
  }
  if !self.rational {
    if n == 2 {
      return true
    }
    if self.degree == n - 1 {
      let step = base.over((n - 1).to_double())
      let even = (i : Int32) => {
        let e = points[i + 1] - points[i] - step
        e.dot(e) <= tol * tol
      }
      if Array::makei(n - 1, even).all(x => x) {
        return true
      }
    }
  }
  let span = self.span()
  let step = base.over((samples - 1).to_double())
  let mut last = start
  for i in 1..<samples {
    let t = if i == samples - 1 {
      span.hi
    } else {
      span.at(i.to_double() / (samples - 1).to_double())
    }
    let d = self.derivs(t, 1)
    let e = d[0] - last - step
    last = d[0]
    if !(e.dot(e) <= tol * tol) || !near_parallel(d[1], base) {
      return false
    }
  }
  true
}

///|
/// Whether the curve lies on one line, at whatever speed (`is_linear`).
fn Nurb::is_linear(self : Nurb, tol : Double) -> Bool {
  let span = self.span()
  let start = self.first()
  let mut base = self.last() - start
  for f in [0.38, 0.62] {
    if base.dot(base) < tol * tol {
      base = self.eval(span.at(f)) - start
    }
  }
  guard base.dot(base) >= tol * tol && @geom.vector_unit(base) is Some(base) else {
    return false
  }
  for i in 1..<10 {
    let d = self.derivs(span.at(i.to_double() / 9.0), 1)
    let off = d[0] - start
    let foot = along(start, off.dot(base) / base.dot(base), base)
    if !(distance(foot, d[0]) <= tol) {
      return false
    }
    if d[1].dot(d[1]) > 1.0e-24 && !near_parallel(d[1], base) {
      return false
    }
  }
  true
}

///|
/// How smoothly one curve goes on as another.
priv enum Joint {
  Broken
  Tangent
  Curved
}

///|
/// Whether the joint from `a` to `b` keeps the direction (within half a degree), and
/// whether it keeps the first derivative and the curvature too
/// (`evaluate_curve_continuity`).
fn joint(a : Nurb, b : Nurb) -> Joint {
  let d = a.derivs(a.span().hi, 2)
  let e = b.derivs(b.span().lo, 2)
  let size = (x : Vec3, y : Vec3) => {
    1.0 + fmax(max_dimension(x), max_dimension(y))
  }
  let (la, lb) = (@geom.vector_length(d[1]), @geom.vector_length(e[1]))
  if distance(d[0], e[0]) > EFF_ZERO * size(d[0], e[0]) ||
    la < EFF_ZERO * (1.0 + max_dimension(d[1])) ||
    lb < EFF_ZERO * (1.0 + max_dimension(e[1])) {
    return Broken
  }
  let between = (x : Vec3, y : Vec3) => {
    @det.atan2(@geom.vector_length(x.cross(y)), x.dot(y)) * 180.0 / PI
  }
  if !(between(d[1], e[1]) <= 0.5) {
    return Broken
  }
  if !(distance(d[1], e[1]) < BODY_TOL / 10.0 * size(d[1], e[1])) {
    return Tangent
  }
  let bend = (v : Array[Vec3], len : Double) => {
    let b = v[1].cross(v[2]).cross(v[1])
    b.over(len * len * len * len)
  }
  let (k, l) = (bend(d, la), bend(e, lb))
  let (ka, kb) = (@geom.vector_length(k), @geom.vector_length(l))
  let gap = 1.0e-7 * (1.0 + fmax(ka, kb))
  let same = if ka > gap && kb > gap {
    (ka - kb).abs() <= gap && between(k, l) <= 0.5
  } else {
    distance(k, l) <= gap
  }
  if same {
    Curved
  } else {
    Tangent
  }
}

///|
/// The curve in the parts that get a wall each: cut where its direction jumps, and beside a
/// rational or straight piece also where only its curvature does.
fn Nurb::wall_parts(self : Nurb) -> Array[Nurb] {
  let p = self.degree
  let count = (self.points.length() - 1) / p
  if count < 2 {
    return [self]
  }
  // the control points `from` to `to` pieces along, on the curve's own knots
  let part = (from : Int32, to : Int32) => {
    let knot = i => at(self.knots, i * p + 1)
    let knots = [knot(from)]
    for i in from..<(to + 1) {
      for _ in 0..<p {
        knots.push(knot(i))
      }
    }
    knots.push(knot(to))
    (
      {
        ..self,
        knots,
        points: Array::makei((to - from) * p + 1, i => self.point(from * p + i)),
      } : Nurb)
  }
  let single = Array::makei(count, i => part(i, i + 1))
  // the stretches between joints that keep the curvature
  let joints = Array::makei(count - 1, i => joint(single[i], single[i + 1]))
  let starts = [0]
  for i, j in joints {
    if !(j is Curved) {
      starts.push(i + 1)
    }
  }
  starts.push(count)
  let analytic = Array::makei(starts.length() - 1, i => {
    let c = part(starts[i], starts[i + 1])
    let mut size = 1.0
    for q in c.points {
      size = fmax(size, max_dimension(divided(q, c.rational)))
    }
    self.rational ||
    c.is_line(16, fmin(128.0 * 2.220446049250313e-16 * size, BODY_TOL * 1.0e-3))
  })
  let cuts = [0]
  for i in 1..<(starts.length() - 1) {
    if analytic[i - 1] || analytic[i] || joints[starts[i] - 1] is Broken {
      cuts.push(starts[i])
    }
  }
  cuts.push(count)
  if cuts.length() == 2 {
    return [self]
  }
  Array::makei(cuts.length() - 1, i => part(cuts[i], cuts[i + 1]))
}
