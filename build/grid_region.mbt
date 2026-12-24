// Plane geometry of the cell grid planner: straight pieces and circular arcs, loops welded at
// their joints, fields minus keep-outs, and convex polygons. Ported from
// `crates/feature-cell-grid/src/region.rs`.

///|
/// Geometry closer than this (mm) to a boundary counts as on it.
const GRID_EPS : Double = 1.0e-6

///|
/// Joints closer than this (mm) are welded to one exact point.
const GRID_JOINT_TOL : Double = 1.0e-6

///|
/// Most boundary pieces a field holds.
const MAX_GRID_PIECES : Int32 = 100_000

///|
/// Most loops a field holds.
const MAX_GRID_LOOPS : Int32 = 2_000

///|
priv struct GridBox {
  x0 : Double
  y0 : Double
  x1 : Double
  y1 : Double
}

///|
fn GridBox::of_points(points : Array[@values.Vec2]) -> GridBox? {
  guard points.get(0) is Some(first) else { return None }
  let mut b : GridBox = { x0: first.x, y0: first.y, x1: first.x, y1: first.y, }
  for p in points[1:] {
    b = b.union({ x0: p.x, y0: p.y, x1: p.x, y1: p.y, })
  }
  Some(b)
}

///|
fn GridBox::union(self : GridBox, o : GridBox) -> GridBox {
  {
    x0: fmin(self.x0, o.x0),
    y0: fmin(self.y0, o.y0),
    x1: fmax(self.x1, o.x1),
    y1: fmax(self.y1, o.y1),
  }
}

///|
fn GridBox::overlaps(self : GridBox, o : GridBox, tol : Double) -> Bool {
  self.x0 <= o.x1 + tol &&
  o.x0 <= self.x1 + tol &&
  self.y0 <= o.y1 + tol &&
  o.y0 <= self.y1 + tol
}

///|
fn GridBox::grown(self : GridBox, by : Double) -> GridBox {
  { x0: self.x0 - by, y0: self.y0 - by, x1: self.x1 + by, y1: self.y1 + by, }
}

///|
/// The index after `k` in a ring of `n`.
fn ring_next(k : Int32, n : Int32) -> Int32 {
  if k + 1 >= n {
    0
  } else {
    k + 1
  }
}

///|
/// The index before `k` in a ring of `n`.
fn ring_prev(k : Int32, n : Int32) -> Int32 {
  if k == 0 {
    fmax_int(n - 1, 0)
  } else {
    k - 1
  }
}

///|
fn fmax_int(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// The length of `v` as the root of its square (`length`), which `len` is not to the last bit.
fn length2(v : @values.Vec2) -> Double {
  @geom.Vec2Geom::length(v)
}

///|
/// The distance of two points (`distance`).
fn apart2(a : @values.Vec2, b : @values.Vec2) -> Double {
  @geom.Vec2Geom::distance(a, b)
}

///|
/// The part of the convex polygon `poly` with `normal . x >= c` (`clip_halfplane`).
fn clip_halfplane(
  poly : Array[@values.Vec2],
  normal : @values.Vec2,
  c : Double,
) -> Array[@values.Vec2] {
  let out = []
  let n = poly.length()
  for k, p in poly {
    let q = poly[ring_next(k, n)]
    let (fp, fq) = (normal.dot(p) - c, normal.dot(q) - c)
    if fp >= 0.0 {
      out.push(p)
    }
    if (fp >= 0.0) != (fq >= 0.0) {
      let t = fp / (fp - fq)
      out.push(@values.vec2(p.x + t * (q.x - p.x), p.y + t * (q.y - p.y)))
    }
  }
  without_repeats(out)
}

///|
/// The points without those at their neighbour's place (`dedupe`).
fn without_repeats(poly : Array[@values.Vec2]) -> Array[@values.Vec2] {
  let tol = 1.0e-12
  let out : Array[@values.Vec2] = []
  for p in poly {
    if out.last() is Some(q) && !(apart2(p, q) > tol) {
      continue
    }
    out.push(p)
  }
  if out.length() > 1 && apart2(out[0], out[out.length() - 1]) <= tol {
    ignore(out.pop())
  }
  out
}

///|
/// Area of the counter-clockwise polygon, summed about its first corner.
fn poly_area(poly : Array[@values.Vec2]) -> Double {
  let n = poly.length()
  let o = poly.get(0).unwrap_or(@values.vec2_zero)
  let mut a = 0.0
  for k, p in poly {
    a += (p - o).cross(poly[ring_next(k, n)] - o)
  }
  0.5 * a
}

///|
/// Centroid of the polygon (the mean of the corners when it has no area).
fn poly_centroid(poly : Array[@values.Vec2]) -> @values.Vec2 {
  let n = poly.length()
  let o = poly.get(0).unwrap_or(@values.vec2_zero)
  let mut a = 0.0
  let mut cx = 0.0
  let mut cy = 0.0
  for k, p in poly {
    let (p, q) = (p - o, poly[ring_next(k, n)] - o)
    let w = p.cross(q)
    a += w
    cx += (p.x + q.x) * w
    cy += (p.y + q.y) * w
  }
  if a.abs() < 1.0e-300 {
    let m = fmax_int(n, 1).to_double()
    let mut x = 0.0
    let mut y = 0.0
    for p in poly {
      x += p.x
      y += p.y
    }
    return @values.vec2(x / m, y / m)
  }
  o + @values.vec2(cx / (3.0 * a), cy / (3.0 * a))
}

///|
/// Where the lines `n1 . x = c1` and `n2 . x = c2` meet (`None` when parallel).
fn lines_meet(
  n1 : @values.Vec2,
  c1 : Double,
  n2 : @values.Vec2,
  c2 : Double,
) -> @values.Vec2? {
  let det = n1.x * n2.y - n1.y * n2.x
  if det.abs() < 1.0e-12 {
    None
  } else {
    Some(
      @values.vec2((c1 * n2.y - c2 * n1.y) / det, (n1.x * c2 - n2.x * c1) / det),
    )
  }
}

///|
/// A convex polygon (counter-clockwise) with its inward half-planes `n . x >= c`.
priv struct GridConvex {
  pts : Array[@values.Vec2]
  sides : Array[(@values.Vec2, Double)]
  bounds : GridBox
}

///|
/// `None` for fewer than three corners, a repeated corner or one that is not finite.
fn GridConvex::new(pts : Array[@values.Vec2]) -> GridConvex? {
  let n = pts.length()
  if n < 3 {
    return None
  }
  let sides = []
  for k, a in pts {
    let d = pts[ring_next(k, n)] - a
    let ln = length2(d)
    if !(ln > 0.0 && @values.is_finite(ln)) {
      return None
    }
    let normal = @values.vec2(-d.y / ln, d.x / ln)
    sides.push((normal, normal.dot(a)))
  }
  match GridBox::of_points(pts) {
    Some(bounds) => Some({ pts, sides, bounds, })
    None => None
  }
}

///|
/// The polygon moved inwards by `eps` on every side (itself when that is not possible).
fn GridConvex::shrunk(self : GridConvex, eps : Double) -> GridConvex {
  let n = self.sides.length()
  let pts = []
  for k, side in self.sides {
    let (n1, c1) = self.sides[ring_prev(k, n)]
    let (n2, c2) = side
    match lines_meet(n1, c1 + eps, n2, c2 + eps) {
      Some(q) if q.is_finite() => pts.push(q)
      _ => return self
    }
  }
  GridConvex::new(pts).unwrap_or(self)
}

///|
fn GridConvex::contains(
  self : GridConvex,
  p : @values.Vec2,
  eps : Double,
) -> Bool {
  self.sides.all(s => s.0.dot(p) >= s.1 - eps)
}

///|
/// Whether the segment `ab` meets the closed polygon (Cyrus-Beck).
fn GridConvex::meets_segment(
  self : GridConvex,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Bool {
  let mut t0 = 0.0
  let mut t1 = 1.0
  for side in self.sides {
    let (normal, c) = side
    let (fa, fb) = (normal.dot(a) - c, normal.dot(b) - c)
    if fa < 0.0 && fb < 0.0 {
      return false
    }
    if fa >= 0.0 && fb >= 0.0 {
      continue
    }
    let t = fa / (fa - fb)
    if fa < 0.0 {
      t0 = fmax(t0, t)
    } else {
      t1 = fmin(t1, t)
    }
    if t0 > t1 {
      return false
    }
  }
  true
}

///|
/// Where the circle (`c`, `r`) meets the closed segment `ab`, in order from `a`
/// (`circle_segment_points`).
fn circle_segment_points(
  c : @values.Vec2,
  r : Double,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Array[@values.Vec2] {
  let out = []
  let len = apart2(a, b)
  guard (b - a).normalized() is Some(u) else { return out }
  let normal = @values.vec2(-u.y, u.x)
  let off = normal.dot(a - c)
  let (rim, far) = (r - off.abs(), r + off.abs())
  if !(rim >= 0.0) {
    return out
  }
  let half = (rim * far).sqrt()
  let foot = c + normal.scale(off)
  let slack = 1.0e-12 * len
  for along in [-half, half] {
    let p = foot + u.scale(along)
    let at = (p - a).dot(u)
    if at >= -slack && at <= len + slack {
      out.push(p)
    }
  }
  out
}

///|
/// One piece of a boundary: a straight segment, or a circular arc from angle `a0` sweeping
/// `sweep` radians (signed) about `c`, whose end points are kept as given.
priv enum GridPiece {
  /// `lattice` marks a segment that lies on a lattice line.
  Line(a~ : @values.Vec2, b~ : @values.Vec2, lattice~ : Bool)
  Arc(
    c~ : @values.Vec2,
    r~ : Double,
    a0~ : Double,
    sweep~ : Double,
    p0~ : @values.Vec2,
    p1~ : @values.Vec2,
  )
}

///|
fn arc_place(c : @values.Vec2, r : Double, a : Double) -> @values.Vec2 {
  @values.vec2(c.x + r * @det.cos(a), c.y + r * @det.sin(a))
}

///|
/// Angles `base + k * pi/2` strictly inside `lo..hi`, up to 8 of them.
fn quarter_angles(lo : Double, hi : Double, base : Double) -> Array[Double] {
  let out = []
  if !(@values.is_finite(lo) && @values.is_finite(hi)) {
    return out
  }
  let quarter = @values.TAU / 4.0
  let k0 = ((lo - base) / quarter).ceil()
  for step in 0..<9 {
    let a = base + (k0 + step.to_double()) * quarter
    if a >= hi {
      break
    }
    if a > lo && out.length() < 8 {
      out.push(a)
    }
  }
  out
}

///|
fn GridPiece::line(a : @values.Vec2, b : @values.Vec2) -> GridPiece {
  Line(a~, b~, lattice=false)
}

///|
/// An arc with its end points worked out from the angles.
fn GridPiece::arc(
  c : @values.Vec2,
  r : Double,
  a0 : Double,
  sweep : Double,
) -> GridPiece {
  Arc(
    c~,
    r~,
    a0~,
    sweep~,
    p0=arc_place(c, r, a0),
    p1=arc_place(c, r, a0 + sweep),
  )
}

///|
fn GridPiece::start(self : GridPiece) -> @values.Vec2 {
  match self {
    Line(a~, ..) => a
    Arc(p0~, ..) => p0
  }
}

///|
fn GridPiece::end(self : GridPiece) -> @values.Vec2 {
  match self {
    Line(b~, ..) => b
    Arc(p1~, ..) => p1
  }
}

///|
fn GridPiece::with_start(self : GridPiece, p : @values.Vec2) -> GridPiece {
  match self {
    Line(b~, lattice~, ..) => Line(a=p, b~, lattice~)
    Arc(c~, r~, a0~, sweep~, p1~, ..) => Arc(c~, r~, a0~, sweep~, p0=p, p1~)
  }
}

///|
fn GridPiece::reversed(self : GridPiece) -> GridPiece {
  match self {
    Line(a~, b~, lattice~) => Line(a=b, b=a, lattice~)
    Arc(c~, r~, a0~, sweep~, p0~, p1~) =>
      Arc(c~, r~, a0=a0 + sweep, sweep=-sweep, p0=p1, p1=p0)
  }
}

///|
/// The piece turned by `angle` radians about the origin and then moved by `shift`.
fn GridPiece::moved(
  self : GridPiece,
  angle : Double,
  shift : @values.Vec2,
) -> GridPiece {
  let (s, c) = @det.sin_cos(angle)
  let f = (p : @values.Vec2) => {
    @values.vec2(c * p.x - s * p.y, s * p.x + c * p.y) + shift
  }
  match self {
    Line(a~, b~, lattice~) => Line(a=f(a), b=f(b), lattice~)
    Arc(c=center, r~, a0~, sweep~, p0~, p1~) =>
      Arc(c=f(center), r~, a0=a0 + angle, sweep~, p0=f(p0), p1=f(p1))
  }
}

///|
fn GridPiece::length(self : GridPiece) -> Double {
  match self {
    Line(a~, b~, ..) => apart2(a, b)
    Arc(r~, sweep~, ..) => r * sweep.abs()
  }
}

///|
fn swept_range(a0 : Double, sweep : Double) -> (Double, Double) {
  if sweep >= 0.0 {
    (a0, a0 + sweep)
  } else {
    (a0 + sweep, a0)
  }
}

///|
fn GridPiece::bounds(self : GridPiece) -> GridBox {
  let of = (a : @values.Vec2, b : @values.Vec2) => {
    (
      {
        x0: fmin(a.x, b.x),
        y0: fmin(a.y, b.y),
        x1: fmax(a.x, b.x),
        y1: fmax(a.y, b.y),
      } : GridBox)
  }
  match self {
    Line(a~, b~, ..) => of(a, b)
    Arc(c~, r~, a0~, sweep~, p0~, p1~) => {
      let mut b = of(p0, p1)
      let (lo, hi) = swept_range(a0, sweep)
      for a in quarter_angles(lo, hi, 0.0) {
        let q = arc_place(c, r, a)
        b = b.union(of(q, q))
      }
      b
    }
  }
}

///|
/// This piece's term of the loop's signed area, taken about `o`.
fn GridPiece::area_term(self : GridPiece, o : @values.Vec2) -> Double {
  match self {
    Line(a~, b~, ..) => 0.5 * (a - o).cross(b - o)
    Arc(r~, sweep~, p0~, p1~, ..) =>
      0.5 * (p0 - o).cross(p1 - o) + 0.5 * r * r * (sweep - @det.sin(sweep))
  }
}

///|
/// Whether direction `a` (radians) lies on the arc (always false for a segment).
fn GridPiece::contains_angle(
  self : GridPiece,
  a : Double,
  tol : Double,
) -> Bool {
  match self {
    Line(..) => false
    Arc(a0~, sweep~, ..) =>
      if sweep >= 0.0 {
        let d = rem_euclid(a - a0, @values.TAU)
        d <= sweep + tol || d >= @values.TAU - tol
      } else {
        let d = rem_euclid(a0 - a, @values.TAU)
        d <= -sweep + tol || d >= @values.TAU - tol
      }
  }
}

///|
/// The arc in pieces that only rise or only fall, as `(angle a, angle b, y at a, y at b)`. The
/// outer ends take their y from the stored end points, so they agree with the next pieces.
fn GridPiece::monotone_pieces(
  self : GridPiece,
) -> Array[(Double, Double, Double, Double)] {
  guard self is Arc(c~, r~, a0~, sweep~, p0~, p1~) else { return [] }
  let (lo, hi) = swept_range(a0, sweep)
  let cuts = quarter_angles(lo, hi, @values.TAU / 4.0).filter(a => {
    @det.sin(a).abs() > 0.5
  })
  if sweep < 0.0 {
    cuts.rev_in_place()
  }
  let angles = [a0]
  let ys = [p0.y]
  for a in cuts {
    if angles.length() < 7 {
      angles.push(a)
      ys.push(c.y + (if @det.sin(a) > 0.0 { r } else { -r }))
    }
  }
  if angles.length() < 7 {
    angles.push(a0 + sweep)
    ys.push(p1.y)
  }
  let out = []
  for k in 0..<(angles.length() - 1) {
    if out.length() < 5 {
      out.push((angles[k], angles[k + 1], ys[k], ys[k + 1]))
    }
  }
  out
}

///|
/// Crossings of the ray from `p` towards +x (half-open in y).
fn GridPiece::crossings(self : GridPiece, p : @values.Vec2) -> Int32 {
  match self {
    Line(a~, b~, ..) => {
      if (a.y > p.y) != (b.y > p.y) {
        let x = a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)
        if x > p.x {
          return 1
        }
      }
      0
    }
    Arc(c~, r~, ..) => {
      let mut count = 0
      for piece in self.monotone_pieces() {
        let (a, b, ya, yb) = piece
        if (ya > p.y) != (yb > p.y) {
          let dy = p.y - c.y
          let dx = fmax(r * r - dy * dy, 0.0).sqrt()
          let x = c.x + (if @det.cos(0.5 * (a + b)) > 0.0 { dx } else { -dx })
          if x > p.x {
            count += 1
          }
        }
      }
      count
    }
  }
}

///|
/// Whether this piece meets the closed convex polygon.
fn GridPiece::meets_convex(self : GridPiece, poly : GridConvex) -> Bool {
  match self {
    Line(a~, b~, ..) => poly.meets_segment(a, b)
    Arc(c~, r~, p0~, p1~, ..) => {
      if poly.contains(p0, 0.0) || poly.contains(p1, 0.0) {
        return true
      }
      let n = poly.pts.length()
      for k, a in poly.pts {
        for q in circle_segment_points(c, r, a, poly.pts[ring_next(k, n)]) {
          if self.contains_angle(@det.atan2(q.y - c.y, q.x - c.x), 1.0e-9) {
            return true
          }
        }
      }
      false
    }
  }
}

///|
/// The midpoint along the piece.
fn GridPiece::mid(self : GridPiece) -> @values.Vec2 {
  match self {
    Line(a~, b~, ..) => (a + b).scale(0.5)
    Arc(c~, r~, a0~, sweep~, ..) => arc_place(c, r, a0 + sweep * 0.5)
  }
}

///|
/// The unit direction of travel at the point `p` of the piece (zero when degenerate).
fn GridPiece::direction_at(self : GridPiece, p : @values.Vec2) -> @values.Vec2 {
  match self {
    Line(a~, b~, ..) => (b - a).normalized().unwrap_or(@values.vec2_zero)
    Arc(c~, sweep~, ..) => {
      let s = if sweep >= 0.0 { 1.0 } else { -1.0 }
      let v = p - c
      @values.vec2(-v.y * s, v.x * s).normalized().unwrap_or(@values.vec2_zero)
    }
  }
}

///|
/// The distance from `p` to the piece.
fn GridPiece::distance(self : GridPiece, p : @values.Vec2) -> Double {
  match self {
    Line(a~, b~, ..) => {
      let d = b - a
      let l = d.dot(d)
      let t = if l > 0.0 {
        ((p - a).dot(d) / l).clamp(min=0.0, max=1.0)
      } else {
        0.0
      }
      apart2(p, a + d.scale(t))
    }
    Arc(c~, r~, p0~, p1~, ..) => {
      let v = p - c
      if length2(v) > 0.0 && self.contains_angle(@det.atan2(v.y, v.x), 0.0) {
        (length2(v) - r).abs()
      } else {
        fmin(apart2(p, p0), apart2(p, p1))
      }
    }
  }
}

///|
/// A closed loop of pieces, chained end to start, with its joints welded. `flattened` marks one
/// with a curve that was cut into short straight pieces: it is followed, never snapped.
priv struct GridLoop {
  pieces : Array[GridPiece]
  flattened : Bool
  bounds : GridBox
}

///|
/// `None` for no pieces or one with a coordinate that is not finite.
fn GridLoop::new(pieces : Array[GridPiece], flattened : Bool) -> GridLoop? {
  let pieces = pieces.copy()
  let n = pieces.length()
  if n == 0 {
    return None
  }
  for k in 0..<n {
    let end = pieces[ring_prev(k, n)].end()
    let start = pieces[k].start()
    if start != end && apart2(start, end) <= GRID_JOINT_TOL {
      pieces[k] = pieces[k].with_start(end)
    }
  }
  let mut bounds = pieces[0].bounds()
  for p in pieces[1:] {
    bounds = bounds.union(p.bounds())
  }
  if ![bounds.x0, bounds.y0, bounds.x1, bounds.y1].all(v => @values.is_finite(v)) {
    return None
  }
  Some({ pieces, flattened, bounds, })
}

///|
fn GridLoop::signed_area(self : GridLoop) -> Double {
  let o = self.pieces.get(0).map_or(@values.vec2_zero, p => p.start())
  let mut sum = 0.0
  for p in self.pieces {
    sum += p.area_term(o)
  }
  sum
}

///|
fn GridLoop::reversed(self : GridLoop) -> GridLoop {
  { ..self, pieces: self.pieces.rev().map(p => p.reversed()), }
}

///|
fn GridLoop::oriented(self : GridLoop, ccw : Bool) -> GridLoop {
  if (self.signed_area() > 0.0) == ccw {
    self
  } else {
    self.reversed()
  }
}

///|
fn GridLoop::contains(self : GridLoop, p : @values.Vec2) -> Bool {
  let b = self.bounds
  if p.x < b.x0 || p.x > b.x1 || p.y < b.y0 || p.y > b.y1 {
    return false
  }
  let mut count = 0
  for q in self.pieces {
    count += q.crossings(p)
  }
  count % 2 == 1
}

///|
/// A point just inside the loop, to test its nesting against other loops.
fn GridLoop::interior_probe(self : GridLoop) -> @values.Vec2 {
  let ccw = if self.signed_area() > 0.0 { self } else { self.reversed() }
  guard ccw.pieces.get(0) is Some(p) else { return @values.vec2_zero }
  let (m, d) = match p {
    Line(a~, b~, ..) => ((a + b).scale(0.5), b - a)
    Arc(c~, r~, a0~, sweep~, ..) => {
      let a = a0 + sweep * 0.5
      let s = if sweep > 0.0 { 1.0 } else { -1.0 }
      (arc_place(c, r, a), @values.vec2(-@det.sin(a) * s, @det.cos(a) * s))
    }
  }
  let ln = length2(d)
  if !(ln > 0.0) {
    return m
  }
  let off = 1.0e-4
  @values.vec2(m.x - d.y / ln * off, m.y + d.x / ln * off)
}

///|
/// Fields (outer loops, counter-clockwise) each minus their keep-outs (holes, clockwise).
priv struct GridRegion {
  parts : Array[(GridLoop, Array[GridLoop])]
  pieces : Array[GridPiece]
  /// For each piece whether it belongs to a keep-out.
  keepout : Array[Bool]
  boxes : Array[GridBox]
  /// Pieces by horizontal band, so a cell only meets the pieces near it.
  rows : Array[Array[Int32]]
  row_y0 : Double
  row_h : Double
}

///|
/// For each loop, the larger loops that contain it (`container_lists`).
fn container_lists(
  loops : Array[GridLoop],
  areas : Array[Double],
) -> Array[Array[Int32]] {
  let boxes = loops.mapi((j, l) => (l.bounds, j))
  stable_sort(boxes, (a, b) => total_cmp(a.0.x0, b.0.x0))
  let reach : Array[Double] = []
  let mut most = -@double.infinity
  for b in boxes {
    most = fmax(most, b.0.x1)
    reach.push(most)
  }
  loops.mapi((i, l) => {
    let q = l.interior_probe()
    let holds = (j : Int32) => {
      j != i && areas[j] > areas[i] && loops[j].contains(q)
    }
    let found : Array[Int32] = []
    if q.is_finite() {
      let mut end = 0
      while end < boxes.length() && boxes[end].0.x0 <= q.x {
        end += 1
      }
      for k in end>..0 {
        if reach[k] < q.x {
          break
        }
        let (b, j) = boxes[k]
        if b.x1 >= q.x && b.y0 <= q.y && q.y <= b.y1 && holds(j) {
          found.push(j)
        }
      }
      found.sort()
    } else {
      for j in 0..<loops.length() {
        if holds(j) {
          found.push(j)
        }
      }
    }
    found
  })
}

///|
/// For each loop, whether it is a keep-out rather than a field.
fn keepout_loops(loops : Array[GridLoop]) -> Array[Bool] {
  let areas = loops.map(l => l.signed_area().abs())
  container_lists(loops, areas).map(c => c.length() % 2 == 1)
}

///|
/// Built from loops in any orientation by nesting depth: an even depth is a field, an odd depth
/// a keep-out of the loop that immediately contains it.
fn GridRegion::from_loops(
  loops : Array[GridLoop],
  bucket : Double,
) -> GridRegion {
  let loops = loops.filter(l => l.signed_area().abs() > GRID_EPS * GRID_EPS)
  let areas = loops.map(l => l.signed_area().abs())
  let containers = container_lists(loops, areas)
  let parts : Array[(GridLoop, Array[GridLoop])?] = loops.mapi((i, l) => {
    if containers[i].length() % 2 == 0 {
      Some((l.oriented(true), []))
    } else {
      None
    }
  })
  for i, l in loops {
    if containers[i].length() % 2 == 1 {
      let mut smallest : Int32? = None
      for j in containers[i] {
        if parts[j] is Some(_) &&
          !(smallest is Some(s) && total_cmp(areas[s], areas[j]) <= 0) {
          smallest = Some(j)
        }
      }
      if smallest is Some(s) && parts[s] is Some((_, holes)) {
        holes.push(l.oriented(false))
      }
    }
  }
  GridRegion::new(parts.filter_map(p => p), bucket)
}

///|
fn grid_band(y : Double, y0 : Double, h : Double, n : Int32) -> Int32 {
  let r = ((y - y0) / h).floor()
  if r > 0.0 {
    fmin(r, fmax_int(n - 1, 0).to_double()).to_int()
  } else {
    0
  }
}

///|
fn GridRegion::new(
  parts : Array[(GridLoop, Array[GridLoop])],
  bucket : Double,
) -> GridRegion {
  let pieces = []
  let keepout = []
  for part in parts {
    let (outer, holes) = part
    for p in outer.pieces {
      pieces.push(p)
      keepout.push(false)
    }
    for hole in holes {
      for p in hole.pieces {
        pieces.push(p)
        keepout.push(true)
      }
    }
  }
  let boxes = pieces.map(p => p.bounds())
  guard boxes.get(0) is Some(first) else {
    return {
      parts,
      pieces,
      keepout,
      boxes,
      rows: [[]],
      row_y0: 0.0,
      row_h: 1.0,
    }
  }
  let mut all = first
  for b in boxes {
    all = all.union(b)
  }
  let span = fmax(all.y1 - all.y0, 0.0)
  let by_size = (span / fmax(bucket, 1.0e-9)).ceil().clamp(min=1.0, max=4096.0)
  let by_budget = fmax(
    (4_000_000.0 / fmax_int(pieces.length(), 1).to_double()).floor(),
    1.0,
  )
  let n = fmin(by_size, by_budget).to_int()
  let row_y0 = all.y0
  let row_h = if span > 0.0 { span / n.to_double() } else { 1.0 }
  let rows : Array[Array[Int32]] = Array::makei(n, _ => [])
  for i, b in boxes {
    let r1 = grid_band(b.y1, row_y0, row_h, n)
    for r in grid_band(b.y0, row_y0, row_h, n)..<=r1 {
      rows[r].push(i)
    }
  }
  { parts, pieces, keepout, boxes, rows, row_y0, row_h, }
}

///|
fn GridRegion::contains(self : GridRegion, p : @values.Vec2) -> Bool {
  self.parts.any(part => part.0.contains(p) && !part.1.any(h => h.contains(p)))
}

///|
fn GridRegion::bounds(self : GridRegion) -> GridBox? {
  let mut out : GridBox? = None
  for part in self.parts {
    let b = part.0.bounds
    out = Some(out.map_or(b, o => o.union(b)))
  }
  out
}

///|
/// Indices of the pieces whose box meets `b`.
fn GridRegion::near(self : GridRegion, b : GridBox) -> Array[Int32] {
  let n = self.rows.length()
  let r1 = grid_band(b.y1, self.row_y0, self.row_h, n)
  let found : Array[Int32] = []
  for r in grid_band(b.y0, self.row_y0, self.row_h, n)..<=r1 {
    found.append(self.rows[r])
  }
  found.sort()
  found.dedup()
  found.filter(i => self.boxes[i].overlaps(b, 0.0))
}

///|
/// The pieces that meet the interior of the convex polygon (shrunk by `GRID_EPS`).
fn GridRegion::hits(self : GridRegion, poly : GridConvex) -> Array[Int32] {
  let inner = poly.shrunk(GRID_EPS)
  self.near(inner.bounds).filter(i => self.pieces[i].meets_convex(inner))
}

///|
/// Whether the convex polygon (counter-clockwise) lies inside the region.
fn GridRegion::holds(self : GridRegion, poly : Array[@values.Vec2]) -> Bool {
  guard GridConvex::new(poly) is Some(convex) else { return false }
  self.hits(convex).is_empty() && self.contains(poly_centroid(convex.pts))
}

///|
/// The outline loops of a union of counter-clockwise convex tiles that share edges: outer loops
/// counter-clockwise, holes clockwise, collinear points removed (`union_tiles`).
fn union_tiles(
  tiles : Array[Array[@values.Vec2]],
) -> Array[Array[@values.Vec2]] {
  let tol = 1.0e-9
  let key = (p : @values.Vec2) => {
    ((p.x / tol).round().to_int64(), (p.y / tol).round().to_int64())
  }
  let pts = tiles.flatten()
  // Directed edges still unpaired: an edge and its reverse (a shared side) cancel.
  let order : Array[((Int64, Int64), (Int64, Int64))] = []
  let edges : Map[((Int64, Int64), (Int64, Int64)), @values.Vec2] = Map([])
  for t in tiles {
    let n = t.length()
    for k, a in t {
      let b = t[ring_next(k, n)]
      let d = b - a
      let l2 = d.dot(d)
      if !(l2 > 0.0) {
        continue
      }
      let inner = []
      for q in pts {
        let s = (q - a).dot(d) / l2
        if 1.0e-9 < s &&
          s < 1.0 - 1.0e-9 &&
          d.cross(q - a).abs() / l2.sqrt() < tol * 10.0 {
          inner.push((s, q))
        }
      }
      stable_sort(inner, (x, y) => total_cmp(x.0, y.0))
      let chain = [a, ..inner.map(x => x.1), b]
      for i in 0..<(chain.length() - 1) {
        let (ku, kv) = (key(chain[i]), key(chain[i + 1]))
        if ku == kv {
          continue
        }
        if edges.contains((kv, ku)) {
          edges.remove((kv, ku))
        } else {
          edges[(ku, kv)] = chain[i]
          order.push((ku, kv))
        }
      }
    }
  }
  let next : Map[(Int64, Int64), Array[((Int64, Int64), @values.Vec2)]] = Map([])
  for e in order {
    if edges.get(e) is Some(u) {
      next.get_or_init(e.0, () => []).push((e.1, u))
    }
  }
  // The least key first, as an ordered map gives them.
  let starts = next.keys().collect()
  stable_sort(starts, (a, b) => {
    let c = a.0.compare(b.0)
    if c == 0 {
      a.1.compare(b.1)
    } else {
      c
    }
  })
  let loops = []
  for start in starts {
    while next.contains(start) {
      let around : Array[@values.Vec2] = []
      let mut k = start
      while next.get(k) is Some(outs) {
        guard outs.pop() is Some((kv, u)) else {
          next.remove(k)
          break
        }
        if outs.is_empty() {
          next.remove(k)
        }
        around.push(u)
        k = kv
        if k == start {
          break
        }
      }
      if around.length() >= 3 {
        let ring = drop_collinear(around)
        if ring.length() >= 3 {
          loops.push(ring)
        }
      }
    }
  }
  loops
}

///|
fn drop_collinear(ring : Array[@values.Vec2]) -> Array[@values.Vec2] {
  let n = ring.length()
  let out = []
  for k, b in ring {
    let (a, c) = (ring[ring_prev(k, n)], ring[ring_next(k, n)])
    if (b - a).cross(c - b).abs() >
      1.0e-12 * @det.powi(apart2(a, b) + apart2(b, c), 2) {
      out.push(b)
    }
  }
  out
}

///|
/// `v` turned by `angle`.
fn turned2(v : @values.Vec2, angle : Double) -> @values.Vec2 {
  let (s, c) = @det.sin_cos(angle)
  @values.vec2(c * v.x - s * v.y, s * v.x + c * v.y)
}
