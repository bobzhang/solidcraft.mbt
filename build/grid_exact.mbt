// Whether a cell grid's field comes within a cell's reach, measured on the boundary's own curves
// and the cell's own outline. Ported from `crates/feature-cell-grid/src/exact.rs` and `gap.rs`,
// and from `flatten` and `flatten_conic` of its `lib.rs`.

///|
/// How near a curve its chords lie (mm).
const GRID_CHORD : Double = 1.0e-3

///|
/// How far inside its margin a cell may come and still be kept: a rounding, not room.
const GRID_GRAZE : Double = 1.0e-9

///|
/// The most buckets along each side of the grid that holds the edges near each cell.
const MAX_GRID_BUCKETS : Double = 256.0

///|
/// The most edge entries the buckets hold in all.
const MAX_GRID_ENTRIES : Double = 4_000_000.0

///|
/// The most pieces a curve is cut into.
const MAX_FLATTEN_PIECES : Int32 = 4096

///|
/// A curve that is neither a line nor an arc as a polyline within `tol` of it, both ways. `None`
/// when that takes too many pieces.
fn flatten_curve(seg : @values.Seg2, tol : Double) -> Array[@values.Vec2]? {
  let tol = fmax(tol, 1.0e-9)
  let bend = (a : @values.Vec2, b : @values.Vec2, c : @values.Vec2) => {
    length2(a - b.scale(2.0) + c)
  }
  let bow = match seg {
    Cubic(p0~, p1~, p2~, p3~) => fmax(bend(p0, p1, p2), bend(p1, p2, p3)) * 6.0
    Conic(a~, apex~, b~, w~) => return flatten_conic(a, apex, b, w, tol)
    Bezier(c) => {
      let n = (c.length() - 1).to_double()
      let mut most = 0.0
      for i in 0..<(c.length() - 2) {
        most = fmax(most, bend(c[i], c[i + 1], c[i + 2]))
      }
      most * n * (n - 1.0)
    }
    Line(a~, b~) => return Some([a, b])
    Arc(..) => return Some(points_along(seg, 8))
  }
  let n = (bow / (8.0 * tol)).sqrt().ceil()
  if @values.is_finite(n) && n <= MAX_FLATTEN_PIECES.to_double() {
    Some(points_along(seg, fmax_int(n.to_int(), 2)))
  } else {
    None
  }
}

///|
fn points_along(seg : @values.Seg2, n : Int32) -> Array[@values.Vec2] {
  Array::makei(n + 1, i => {
    @profile.Seg2Geom::point_at(seg, i.to_double() / n.to_double())
  })
}

///|
/// The weighted mean of points.
fn weighted(parts : Array[(Double, @values.Vec2)]) -> @values.Vec2 {
  let mut s = 0.0
  for part in parts {
    s += part.0
  }
  let mut out = @values.vec2_zero
  for part in parts {
    out = out + part.1.scale(part.0 / s)
  }
  out
}

///|
/// A conic as a polyline whose points lie on it, cut by halving; the original's comment proves
/// the bound.
fn flatten_conic(
  a : @values.Vec2,
  apex : @values.Vec2,
  b : @values.Vec2,
  w : Double,
  tol : Double,
) -> Array[@values.Vec2]? {
  if !(@values.is_finite(w) && w > 0.0) {
    return None
  }
  let epsilon = 2.220446049250313e-16
  let mut m = 0.0
  for p in [a, apex, b] {
    m = fmax(fmax(m, p.x.abs()), p.y.abs())
  }
  let slack = 288.0 * epsilon * m
  let limit = tol - 2.0 * slack
  if !(@values.is_finite(m) && limit > 0.5 * tol) {
    return None
  }
  let out = [a]
  let stack = [((a, apex, b), (1.0, w, 1.0), 0)]
  let mut visits = 0
  while stack.pop() is Some(((p0, p1, p2), (w0, w1, w2), level)) {
    visits += 1
    if visits > 4 * MAX_FLATTEN_PIECES {
      return None
    }
    let d = p2 - p0
    let h = if d.x * d.x + d.y * d.y < 2.2250738585072014e-308 / epsilon {
      // Too short a chord for `to_segment`: the nearer end's distance stands in.
      fmin(
        @det.hypot(p1.x - p0.x, p1.y - p0.y),
        @det.hypot(p1.x - p2.x, p1.y - p2.y),
      )
    } else {
      to_segment(p1, p0, p2)
    }
    if !@values.is_finite(h) {
      return None
    }
    if h <= limit {
      out.push(p2)
      if out.length() > MAX_FLATTEN_PIECES {
        return None
      }
      continue
    }
    if level >= 64 {
      return None
    }
    let q1 = weighted([(w0, p0), (w1, p1)])
    let q2 = weighted([(w0, p0), (2.0 * w1, p1), (w2, p2)])
    let r1 = weighted([(w1, p1), (w2, p2)])
    let left = (w0 + w1) / 2.0
    let mid = (w0 + 2.0 * w1 + w2) / 4.0
    stack.push(((q2, r1, p2), (mid, (w1 + w2) / 2.0, w2), level + 1))
    stack.push(((p0, q1, q2), (w0, left, mid), level + 1))
  }
  Some(out)
}

///|
/// The distance from `p` to the segment `ab`, worked out from the nearer end.
fn to_segment(p : @values.Vec2, a : @values.Vec2, b : @values.Vec2) -> Double {
  let (o, e) = if (a - p).dot(a - p) <= (b - p).dot(b - p) {
    (a, b)
  } else {
    (b, a)
  }
  let (f, d) = (o - p, e - o)
  let len2 = d.dot(d)
  if !(len2 > 0.0) {
    return length2(f)
  }
  let t = -f.dot(d) / len2
  if t <= 0.0 {
    length2(f)
  } else if t >= 1.0 {
    length2(f + d)
  } else {
    f.cross(d).abs() / len2.sqrt()
  }
}

///|
/// The distance between segments `ab` and `cd` (0 where they cross).
fn segments_apart(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Double {
  let side = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    (q - p).cross(r - p)
  }
  let split = (x : Double, y : Double) => {
    (x > 0.0 && y < 0.0) || (x < 0.0 && y > 0.0)
  }
  if split(side(c, d, a), side(c, d, b)) && split(side(a, b, c), side(a, b, d)) {
    return 0.0
  }
  fmin(
    fmin(fmin(to_segment(a, c, d), to_segment(b, c, d)), to_segment(c, a, b)),
    to_segment(d, a, b),
  )
}

///|
/// Whether an arc from the angle `start` sweeping `sweep` passes the direction at `angle`.
fn arc_sweeps(start : Double, sweep : Double, angle : Double) -> Bool {
  if sweep.abs() >= @values.TAU {
    return true
  }
  let (from, span) = if sweep >= 0.0 {
    (start, sweep)
  } else {
    (start + sweep, -sweep)
  }
  rem_euclid(angle - from, @values.TAU) <= span
}

///|
/// A piece of the field's boundary, measured on itself.
priv enum GridEdge {
  Line(@values.Vec2, @values.Vec2)
  Arc(
    center~ : @values.Vec2,
    radius~ : Double,
    start~ : Double,
    sweep~ : Double,
  )
  /// Any other curve: its ends and its chords, each within `GRID_CHORD` of it.
  Curve(@values.Seg2, Array[@values.Vec2])
}

///|
/// The edge of a segment; `None` for a curve too complex to measure.
fn GridEdge::of(seg : @values.Seg2) -> GridEdge? {
  match seg {
    Line(a~, b~) => Some(Line(a, b))
    Arc(center~, radius~, start~, sweep~) =>
      Some(Arc(center~, radius~, start~, sweep~))
    other =>
      flatten_curve(other, GRID_CHORD).map(c => GridEdge::Curve(other, c))
  }
}

///|
fn unit2(a : Double) -> @values.Vec2 {
  @values.vec2(@det.cos(a), @det.sin(a))
}

///|
fn GridEdge::start(self : GridEdge) -> @values.Vec2 {
  match self {
    Line(a, _) => a
    Arc(center~, radius~, start~, ..) => center + unit2(start).scale(radius)
    Curve(seg, _) => @profile.Seg2Geom::start(seg)
  }
}

///|
fn GridEdge::end(self : GridEdge) -> @values.Vec2 {
  match self {
    Line(_, b) => b
    Arc(center~, radius~, start~, sweep~) =>
      center + unit2(start + sweep).scale(radius)
    Curve(seg, _) => @profile.Seg2Geom::end(seg)
  }
}

///|
fn GridEdge::bounds(self : GridEdge) -> GridBox {
  let points = [self.start(), self.end()]
  let mut grow = 0.0
  match self {
    Arc(center~, radius~, start~, sweep~) =>
      for k in 0..<4 {
        let a = k.to_double() * (@values.TAU / 4.0)
        if arc_sweeps(start, sweep, a) {
          points.push(center + unit2(a).scale(radius))
        }
      }
    Curve(_, chords) => {
      points.append(chords)
      grow = 2.0 * GRID_CHORD
    }
    Line(_, _) => ()
  }
  let inf = @double.infinity
  let mut b : GridBox = { x0: inf, y0: inf, x1: -inf, y1: -inf, }
  for p in points {
    b = b.union({ x0: p.x, y0: p.y, x1: p.x, y1: p.y, })
  }
  b.grown(grow)
}

///|
/// Whether a curve whose polyline is `chords` comes within `limit` of what `dist` measures a
/// chord's distance to. A distance that is not a number counts as within.
fn chords_within(
  chords : Array[@values.Vec2],
  limit : Double,
  dist : (@values.Vec2, @values.Vec2) -> Double,
) -> Bool {
  let mut nearest = @double.infinity
  for i in 0..<(chords.length() - 1) {
    let d = dist(chords[i], chords[i + 1])
    if d < nearest || d.is_nan() {
      nearest = d
    }
  }
  !(nearest - GRID_CHORD > limit)
}

///|
/// The distance from `p` to an arc.
fn GridEdge::arc_to_point(self : GridEdge, p : @values.Vec2) -> Double {
  guard self is Arc(center~, radius~, start~, sweep~) else {
    return @double.not_a_number
  }
  let v = p - center
  if arc_sweeps(start, sweep, @det.atan2(v.y, v.x)) {
    (length2(v) - radius).abs()
  } else {
    fmin(apart2(p, self.start()), apart2(p, self.end()))
  }
}

///|
/// Whether the edge comes within `limit` of the point `p`.
fn GridEdge::within_point(
  self : GridEdge,
  p : @values.Vec2,
  limit : Double,
) -> Bool {
  match self {
    Line(a, b) => !(to_segment(p, a, b) > limit)
    Arc(..) => !(self.arc_to_point(p) > limit)
    Curve(_, chords) =>
      chords_within(chords, limit, (a, b) => to_segment(p, a, b))
  }
}

///|
/// Whether the edge comes within `limit` of the segment `ab`.
fn GridEdge::within_segment(
  self : GridEdge,
  a : @values.Vec2,
  b : @values.Vec2,
  limit : Double,
) -> Bool {
  match self {
    Line(p, q) => !(segments_apart(a, b, p, q) > limit)
    Curve(_, chords) =>
      chords_within(chords, limit, (p, q) => segments_apart(a, b, p, q))
    Arc(..) => !(self.arc_to_segment(a, b) > limit)
  }
}

///|
/// The distance from an arc to the segment `ab` (0 where they meet); the original's comment
/// has the error of each step.
fn GridEdge::arc_to_segment(
  self : GridEdge,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Double {
  guard self is Arc(center~, radius~, start~, sweep~) else {
    return @double.not_a_number
  }
  let (o, e) = if (a - center).dot(a - center) <= (b - center).dot(b - center) {
    (a, b)
  } else {
    (b, a)
  }
  let (f, d) = (o - center, e - o)
  let len = length2(d)
  let m = fmin(
    fmin(
      fmin(self.arc_to_point(a), self.arc_to_point(b)),
      to_segment(self.start(), a, b),
    ),
    to_segment(self.end(), a, b),
  )
  if !(len > 0.0) {
    return m
  }
  let epsilon = 2.220446049250313e-16
  let u = d.over(len)
  let n = @values.vec2(-u.y, u.x)
  let side = u.cross(f)
  let h = side.abs()
  // Where along the segment, from `o`, the line comes nearest the centre.
  let foot_at = -f.dot(u)
  let foot = n.scale(side)
  let tol_h = 4.0 * epsilon * length2(f)
  let tol_t = 16.0 * epsilon * (length2(f) + len)
  if h <= radius + tol_h {
    let half = if h < radius {
      ((radius - h) * (radius + h)).sqrt()
    } else {
      0.0
    }
    for place in [foot_at - half, foot_at + half] {
      if place >= -tol_t && place <= len + tol_t {
        let q = foot + u.scale(place - foot_at)
        if arc_sweeps(start, sweep, @det.atan2(q.y, q.x)) {
          return 0.0
        }
      }
    }
  }
  // Nearest where the segment comes nearest the circle's centre.
  if h > 1.0e-300 &&
    foot_at > 0.0 &&
    foot_at < len &&
    arc_sweeps(start, sweep, @det.atan2(foot.y, foot.x)) {
    fmin(m, (h - radius).abs())
  } else {
    m
  }
}

///|
/// A cell's outline for a nearness test.
priv enum CellOutline {
  Circle(@values.Vec2, Double)
  Polygon(GridConvex)
}

///|
/// The field's boundary edges, bucketed over the field so a cell looks only at the edges near it.
priv struct ExactField {
  edges : Array[GridEdge]
  boxes : Array[GridBox]
  lo : @values.Vec2
  size : Double
  nx : Int32
  ny : Int32
  buckets : Array[Array[Int32]]
}

///|
fn grid_bucket(v : Double, n : Int32) -> Int32 {
  fmin(fmax(v.floor(), 0.0), fmax_int(n - 1, 0).to_double()).to_int()
}

///|
fn ExactField::new(edges : Array[GridEdge], pitch : Double) -> ExactField {
  let boxes = edges.map(e => e.bounds())
  let mut all : GridBox = {
    x0: @double.infinity,
    y0: @double.infinity,
    x1: -@double.infinity,
    y1: -@double.infinity,
  }
  for b in boxes {
    all = all.union(b)
  }
  let all = all
  let lo = @values.vec2(all.x0, all.y0)
  if !(lo.is_finite() && @values.vec2(all.x1, all.y1).is_finite()) {
    return {
      edges: [],
      boxes: [],
      lo: @values.vec2_zero,
      size: 1.0,
      nx: 1,
      ny: 1,
      buckets: [[]],
    }
  }
  let (wide, high) = (all.x1 - all.x0, all.y1 - all.y0)
  let made = (size : Double) => {
    (
      {
        edges,
        boxes,
        lo,
        size,
        nx: (wide / size).to_int() + 1,
        ny: (high / size).to_int() + 1,
        buckets: [],
      } : ExactField)
  }
  let entries = (field : ExactField) => {
    let mut sum = 0.0
    for b in boxes {
      let (i0, j0, i1, j1) = field.covered(b, 0.0)
      sum += (i1 - i0 + 1).to_double() * (j1 - j0 + 1).to_double()
    }
    sum
  }
  let mut size = fmax(
    fmax(fmax(2.0 * pitch, wide / MAX_GRID_BUCKETS), high / MAX_GRID_BUCKETS),
    1.0e-6,
  )
  let mut field = made(size)
  // The buckets widen until the entries fit; the answers stay the same.
  while (field.nx > 1 || field.ny > 1) && entries(field) > MAX_GRID_ENTRIES {
    size *= 2.0
    field = made(size)
  }
  for _ in 0..<(field.nx * field.ny) {
    field.buckets.push([])
  }
  for k, b in boxes {
    let (i0, j0, i1, j1) = field.covered(b, 0.0)
    for j in j0..<=j1 {
      for i in i0..<=i1 {
        field.buckets[j * field.nx + i].push(k)
      }
    }
  }
  field
}

///|
/// The first and the last bucket each way that `b` grown by `reach` covers.
fn ExactField::covered(
  self : ExactField,
  b : GridBox,
  reach : Double,
) -> (Int32, Int32, Int32, Int32) {
  (
    grid_bucket((b.x0 - reach - self.lo.x) / self.size, self.nx),
    grid_bucket((b.y0 - reach - self.lo.y) / self.size, self.ny),
    grid_bucket((b.x1 + reach - self.lo.x) / self.size, self.nx),
    grid_bucket((b.y1 + reach - self.lo.y) / self.size, self.ny),
  )
}

///|
/// Whether an edge whose box comes within `reach` of `b` passes `test`.
fn ExactField::any_near(
  self : ExactField,
  b : GridBox,
  reach : Double,
  test_ : (GridEdge) -> Bool,
) -> Bool {
  if self.edges.is_empty() {
    return false
  }
  let (i0, j0, i1, j1) = self.covered(b, reach)
  let near : Array[Int32] = []
  for j in j0..<=j1 {
    for i in i0..<=i1 {
      near.append(self.buckets[j * self.nx + i])
    }
  }
  near.sort()
  near.dedup()
  near.any(k => {
    let bx = self.boxes[k]
    !(bx.x0 > b.x1 + reach ||
    bx.x1 < b.x0 - reach ||
    bx.y0 > b.y1 + reach ||
    bx.y1 < b.y0 - reach) &&
    test_(self.edges[k])
  })
}

///|
/// Whether an edge comes within `limit` of any piece of `pieces`. With `curves_only`, only the
/// curves count.
fn ExactField::within_pieces(
  self : ExactField,
  pieces : Array[GridPiece],
  bounds : GridBox,
  limit : Double,
  curves_only : Bool,
) -> Bool {
  let reach = fmax(limit, 0.0) + 4.0 * GRID_CHORD
  self.any_near(bounds, reach, edge => {
    !(curves_only && !(edge is Curve(_, _))) &&
    pieces.any(p => edge.within_piece(p, limit))
  })
}

///|
/// Whether any edge meets the outline shrunk by `GRID_EPS`, or lies nearer than `margin` to it.
fn ExactField::meets(
  self : ExactField,
  outline : CellOutline,
  margin : Double,
) -> Bool {
  let reach = fmax(margin, 0.0) + 4.0 * GRID_CHORD
  match outline {
    Circle(c, r) => {
      let shrunk = fmax(r - GRID_EPS, 0.0)
      let limit = if margin > 0.0 {
        fmax(shrunk, r + margin - GRID_GRAZE)
      } else {
        shrunk
      }
      self.any_near(
        { x0: c.x - r, y0: c.y - r, x1: c.x + r, y1: c.y + r, },
        reach,
        edge => edge.within_point(c, limit),
      )
    }
    Polygon(p) => {
      let inner = p.shrunk(GRID_EPS)
      self.any_near(p.bounds, reach, edge => {
        polygon_within(inner, edge, 0.0) ||
        (margin > 0.0 && polygon_within(p, edge, margin - GRID_GRAZE))
      })
    }
  }
}

///|
/// Whether the edge comes within `limit` of the piece `p`.
fn GridEdge::within_piece(
  self : GridEdge,
  p : GridPiece,
  limit : Double,
) -> Bool {
  match p {
    Line(a~, b~, ..) => self.within_segment(a, b, limit)
    Arc(c~, r~, a0~, sweep~, ..) => {
      let arc : GridEdge = Arc(center=c, radius=r, start=a0, sweep~)
      match self {
        Line(s, e) => arc.within_segment(s, e, limit)
        Arc(center~, radius~, start~, sweep=swept) =>
          !(pieces_apart(p, GridPiece::arc(center, radius, start, swept)) >
          limit)
        Curve(_, chords) =>
          chords_within(chords, limit, (s, e) => arc.arc_to_segment(s, e))
      }
    }
  }
}

///|
/// Whether `edge` comes within `limit` of the convex polygon: it lies inside it, crosses it, or
/// comes that near a side.
fn polygon_within(poly : GridConvex, edge : GridEdge, limit : Double) -> Bool {
  if poly.contains(edge.start(), 0.0) {
    return true
  }
  let n = poly.pts.length()
  for k, a in poly.pts {
    if edge.within_segment(a, poly.pts[ring_next(k, n)], limit) {
      return true
    }
  }
  false
}

///|
fn angle2(v : @values.Vec2) -> Double {
  @det.atan2(v.y, v.x)
}

///|
/// The least distance of a segment and an arc with both interior (`line_arc`).
fn line_arc_apart(
  a : @values.Vec2,
  b : @values.Vec2,
  arc : GridPiece,
) -> Double {
  let mut m = @double.infinity
  guard arc is Arc(c~, r~, ..) && (b - a).normalized() is Some(d) else {
    return m
  }
  let line = GridPiece::line(a, b)
  for s in [1.0, -1.0] {
    let n = @values.vec2(-d.y * s, d.x * s)
    if arc.contains_angle(angle2(n), 0.0) {
      m = fmin(m, line.distance(c + n.scale(r)))
    }
  }
  m
}

///|
/// The least distance of two arcs with both interior (`arc_arc`).
fn arcs_apart(p : GridPiece, q : GridPiece) -> Double {
  let mut m = @double.infinity
  guard p is Arc(c=c1, r=r1, p0=a0, p1=a1, ..) &&
    q is Arc(c=c2, r=r2, p0=b0, p1=b1, ..) else {
    return m
  }
  let d = c2 - c1
  let len = length2(d)
  if len > 1.0e-12 {
    let u = d.over(len)
    for s in [1.0, -1.0] {
      for t in [1.0, -1.0] {
        if p.contains_angle(angle2(u.scale(s)), 0.0) &&
          q.contains_angle(angle2(u.scale(t)), 0.0) {
          m = fmin(m, apart2(c1 + u.scale(s * r1), c2 + u.scale(t * r2)))
        }
      }
    }
  } else if [a0, a1].any(x => q.contains_angle(angle2(x - c2), 0.0)) ||
    [b0, b1].any(x => p.contains_angle(angle2(x - c1), 0.0)) {
    m = (r1 - r2).abs()
  }
  m
}

///|
/// The distance between two pieces (0 where they meet).
fn pieces_apart(a : GridPiece, b : GridPiece) -> Double {
  if !cell_crossings(a, b).is_empty() {
    return 0.0
  }
  let ends = fmin(
    fmin(
      fmin(a.distance(b.start()), a.distance(b.end())),
      b.distance(a.start()),
    ),
    b.distance(a.end()),
  )
  match (a, b) {
    (Line(a=p, b=q, ..), Arc(..)) => fmin(ends, line_arc_apart(p, q, b))
    (Arc(..), Line(a=p, b=q, ..)) => fmin(ends, line_arc_apart(p, q, a))
    (Arc(..), Arc(..)) => fmin(ends, arcs_apart(a, b))
    (Line(..), Line(..)) => ends
  }
}

///|
/// The least distance between the boundaries of two loops of pieces (0 where they meet).
fn boundaries_apart(a : Array[GridPiece], b : Array[GridPiece]) -> Double {
  let mut m = @double.infinity
  let boxes = b.map(q => q.bounds())
  for p in a {
    let pb = p.bounds()
    for k, q in b {
      if !pb.overlaps(boxes[k], m) {
        continue
      }
      m = fmin(m, pieces_apart(p, q))
      if m == 0.0 {
        return 0.0
      }
    }
  }
  m
}
