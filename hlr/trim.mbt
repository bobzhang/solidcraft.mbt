// `solidcore-hlr/src/hlr/trim.rs`: the boundary of a face in its chart and in space, and whether a
// point of the surface lies inside it (the parity of boundary crossings to a point known inside).

///|
/// Polylines one after another in the chart: each point is joined to the next one of its run. A segment is
/// named by the place of its first point.
priv struct Runs {
  points : Array[Pair]
  /// One past the last point of each run, ascending.
  ends : Array[Int32]
}

///|
/// Ends the run begun after the previous one (an empty run is none).
fn Runs::close_run(self : Runs) -> Unit {
  if self.ends.last().unwrap_or(0) < self.points.length() {
    self.ends.push(self.points.length())
  }
}

///|
/// Each segment in order, with the place of its first point.
fn Runs::each(self : Runs, f : (Int32, Pair, Pair) -> Unit) -> Unit {
  let mut start = 0
  for end in self.ends {
    for j in start..<(end - 1) {
      f(j, self.points[j], self.points[j + 1])
    }
    start = end
  }
}

///|
/// The trim of a face.
priv struct Trim {
  /// The boundary in the chart.
  uv : Runs
  period : (Double?, Double?)
  /// A point inside the face; `None` when the face covers its whole chart.
  inside : Pair?
  /// 3D boundary chords of the edges not kept as themselves, for distance-to-boundary margins.
  chords : Array[(Vec3, Vec3)]
  /// The straight edges and circular arcs, kept as themselves.
  exact : Array[Exact]
  /// The arcs of `exact` in pieces, as the grid holds them after `chords`.
  arcs : Array[ArcPiece]
  /// Largest distance between a boundary curve and the chords its samples make, an edge kept as itself's
  /// too: the margin near the boundary is as wide as the samples make it.
  chord_error : Double
  lo : Vec3
  hi : Vec3
  /// Why classification is unavailable, if it is.
  unsupported : String?
  /// Index for the two-leg parity path q -> (r.u, q.v) -> r.
  index : Index?
  /// The boundary and its index with the chart's axes swapped, made when first asked for.
  across : Ref[(Runs, Index)?]
  /// `chords`, then `arcs`, on a grid, for boundaries with many of them.
  grid : ChordGrid?
}

///|
/// An edge of the boundary kept as its own curve, a straight line or a circular arc, not as chords: how near
/// a point is to it is measured on the curve.
priv struct Exact {
  /// How many chords of the other edges come before it in the boundary.
  at : Int32
  curve : C3
  breaks : Array[Double]
  per_break : Int32
  forward : Bool
  /// Its first and last samples.
  ends : (Vec3, Vec3)
  shape : Shape
}

///|
/// A stretch of a circular `Exact` edge, as the boundary's grid holds it: the edge's index, and the directions
/// (cosine and sine of the angle) its stretch starts and ends at.
priv struct ArcPiece {
  edge : Int32
  start : Pair
  end : Pair
}

///|
/// The stretches a `C3::breaks` piece of a circle is cut into for the grid.
const PIECE_SPLIT : Int32 = 8

///|
/// What an `Exact` edge is, for measuring distances to it.
priv enum Shape {
  /// The segment between its ends.
  Segment
  /// The circle about `o` of radius `r` in the plane of the unit vectors `x` and `y`, from angle `from`
  /// through `turn` (0 to a whole turn) towards `y`.
  Arc(
    o~ : Vec3,
    x~ : Vec3,
    y~ : Vec3,
    r~ : Double,
    from~ : Double,
    turn~ : Double,
  )
}

///|
/// The relative error `k` rounded operations can make.
fn gamma(k : Int32) -> Double {
  let ku = k.to_double() * 0.5 * EPSILON
  ku / (1.0 - ku)
}

///|
/// The parameters a boundary curve is sampled at, `per_break` per piece between `breaks`, in the boundary's
/// order.
fn boundary_params(
  breaks : Array[Double],
  per_break : Int32,
  forward : Bool,
) -> Array[Double] {
  let ts = []
  for k in 0..<(breaks.length() - 1) {
    let t0 = breaks[k]
    let t1 = breaks[k + 1]
    for i in 0..<per_break {
      ts.push(t0 + (t1 - t0) * i.to_double() / per_break.to_double())
    }
  }
  if breaks.last() is Some(t) {
    ts.push(t)
  }
  if !forward {
    ts.rev_in_place()
  }
  ts
}

///|
/// `curve` kept as itself when it is a straight line in one piece or a circular arc; `None` for any other
/// curve, whose chords stay.
fn Exact::of(
  at : Int32,
  curve : C3,
  breaks : Array[Double],
  per_break : Int32,
  forward : Bool,
) -> Exact? {
  let shape = match curve {
    Line(..) if breaks.length() == 2 => Shape::Segment
    Arc(o~, x~, y~, r~, range~) => {
      // Measured on its circle, an arc must be that circle: both radii the same number, and its frame unit and
      // square to within the rounding of normalising it.
      let frame = gamma(8)
      let unit = (v : Vec3) => (v.len() - 1.0).abs() <= frame
      let turn = range.1 - range.0
      if !(r.0 == r.1 && unit(x) && unit(y) && x.dot(y).abs() <= frame) ||
        !(r.0 > 0.0 && r.0.is_finite()) ||
        !(turn >= 0.0 && turn <= TAU * (1.0 + 1.0e-12)) {
        return None
      }
      Shape::Arc(o~, x~, y~, r=r.0, from=range.0, turn~)
    }
    _ => return None
  }
  guard breaks is [t0, .., t1] else { return None }
  let (first, last) = if forward { (t0, t1) } else { (t1, t0) }
  Some({
    at,
    curve,
    breaks,
    per_break,
    forward,
    ends: (curve.at(first), curve.at(last)),
    shape,
  })
}

///|
/// How far `p` is from the stretch from direction `start` to direction `end` (cosine and sine of their angles,
/// less than half a turn apart); for a segment, from the whole of it.
fn Exact::dist_piece(
  self : Exact,
  p : Vec3,
  start : Pair,
  end : Pair,
) -> Double {
  guard self.shape is Arc(o~, x~, y~, r~, ..) else {
    return p.dist_to_segment(self.ends.0, self.ends.1)
  }
  let d = p - o
  let u = x.dot(d)
  let v = y.dot(d)
  let h = x.cross(y).dot(d)
  let radial = @det.hypot(u, v)
  // On the axis, every point of the circle is as far.
  if radial <= 1.0e-300 {
    return @det.hypot(h, r)
  }
  // Between the two directions: past the start turning towards `y`, and not past the end.
  let (c0, s0) = start
  let (c1, s1) = end
  if c0 * v - s0 * u >= 0.0 && u * s1 - v * c1 >= 0.0 {
    return @det.hypot(h, radial - r)
  }
  let at = (c : Double, s : Double) => o + x.scale(r * c) + y.scale(r * s)
  at(c0, s0).dist(p).fmin(at(c1, s1).dist(p))
}

///|
/// How far `p` is from the edge.
fn Exact::dist(self : Exact, p : Vec3) -> Double {
  guard self.shape is Arc(o~, x~, y~, r~, from~, turn~) else {
    return p.dist_to_segment(self.ends.0, self.ends.1)
  }
  let d = p - o
  let u = x.dot(d)
  let v = y.dot(d)
  let h = x.cross(y).dot(d)
  let radial = @det.hypot(u, v)
  if radial <= 1.0e-300 {
    return @det.hypot(h, r)
  }
  let angle = @det.atan2(v, u) - from
  if angle - (angle / TAU).floor() * TAU <= turn {
    return @det.hypot(h, radial - r)
  }
  let at = (a : Double) => {
    let (sin, cos) = @det.sin_cos(a)
    o + x.scale(r * cos) + y.scale(r * sin)
  }
  at(from).dist(p).fmin(at(from + turn).dist(p))
}

///|
/// The stretches the boundary's grid holds, each as a piece of edge `edge` and a box holding it. A segment is
/// none: it is checked on its own.
fn Exact::arc_pieces(
  self : Exact,
  edge : Int32,
) -> Array[(ArcPiece, Vec3, Vec3)] {
  guard self.shape is Arc(o~, x~, y~, r~, ..) else { return [] }
  let out = []
  let size = o.x.abs().fmax(o.y.abs()).fmax(o.z.abs())
  for i in 0..<(self.breaks.length() - 1) {
    let a0 = self.breaks[i]
    let a1 = self.breaks[i + 1]
    let step = (a1 - a0) / PIECE_SPLIT.to_double()
    // The arc lies within its sagitta of the chord between its true ends, so that chord's box grown by it
    // holds the arc; and grown by what rounding can move the computed ends, the sagitta and the corners.
    let sag = r * (1.0 - @det.cos(0.5 * step))
    let grow = sag + gamma(8) * (size + 3.0 * r) + 16.0 * EPSILON * r
    let g = vec3(grow, grow, grow)
    let end = (k : Int32) => {
      let (s, c) = @det.sin_cos(
        if k == PIECE_SPLIT {
          a1
        } else {
          a0 + step * k.to_double()
        },
      )
      ((c, s), o + x.scale(r * c) + y.scale(r * s))
    }
    let mut from = end(0)
    for k in 1..<(PIECE_SPLIT + 1) {
      let to = end(k)
      let piece = { edge, start: from.0, end: to.0, }
      out.push((piece, from.1.min(to.1) - g, from.1.max(to.1) + g))
      from = to
    }
  }
  out
}

///|
/// A point of a loop in the chart, and whether it was sampled on a seam.
priv struct Mark {
  uv : Pair
  seam : Bool
}

///|
/// `pts[from:]` with the points dropped that lie on the chart line between the points kept either side of
/// them, within rounding: a run straight in the chart (a line on a plane or along a cylinder, a parallel of a
/// surface of revolution) becomes one segment, and the polygon stays the same. A run whose points pass every
/// three-point test but stray from its one segment, as a very flat curve could, keeps all its points.
fn straighten(pts : Array[Mark], from : Int32) -> Unit {
  let tail = pts[from:].to_owned()
  pts.truncate(from)
  // Whether `m` lies on the segment `a`..`b`, within rounding.
  let on = (a : Pair, m : Pair, b : Pair) => {
    point_segment(m, a, b) <=
    1.0e-12 * (1.0 + a.0.abs() + a.1.abs() + b.0.abs() + b.1.abs())
  }
  let n = tail.length()
  let mut i = 0
  while i < n {
    let start = tail[i]
    pts.push(start)
    let mut j = i + 1
    while j + 1 < n && on(tail[j - 1].uv, tail[j].uv, tail[j + 1].uv) {
      j += 1
    }
    if j >= n {
      break
    }
    let run = tail[i + 1:j]
    if !run.all(m => on(start.uv, m.uv, tail[j].uv)) {
      pts.append(run)
    }
    i = j
  }
}

///|
/// Boundary items (chords, and pieces of circular arcs) bucketed on a uniform grid over the boundary's box by
/// boxes holding them, so a point is checked against the items around it, not all of them. Cells are at least
/// as long as the longest box, so an item lies in at most two per axis.
priv struct ChordGrid {
  lo : Vec3
  cell : Double
  n : (Int32, Int32, Int32)
  cells : Map[Int32, Array[Int32]]
}

///|
/// The grid of the items whose boxes (least and greatest corners) are `boxes`, in the box `lo`..`hi`.
fn ChordGrid::new(
  boxes : Array[(Vec3, Vec3)],
  lo : Vec3,
  hi : Vec3,
) -> ChordGrid? {
  // A few items are checked faster one by one than through a grid.
  if boxes.length() < 64 {
    return None
  }
  let ext = hi - lo
  let longest = boxes.fold(init=0.0, (m, b) => m.fmax(b.0.dist(b.1)))
  let cell = longest
    .fmax(ext.len() / 256.0)
    .fmax(ext.x.fmax(ext.y).fmax(ext.z) / 512.0)
  if !(cell > 0.0 && cell.is_finite()) {
    return None
  }
  let count = (e : Double) => ((e / cell).floor().to_int() + 1).min(513)
  let grid = {
    lo,
    cell,
    n: (count(ext.x), count(ext.y), count(ext.z)),
    cells: Map([]),
  }
  for i, b in boxes {
    let (x0, y0, z0) = grid.cell_of(b.0)
    let (x1, y1, z1) = grid.cell_of(b.1)
    for x in x0..<(x1 + 1) {
      for y in y0..<(y1 + 1) {
        for z in z0..<(z1 + 1) {
          let k = grid.key(x, y, z)
          match grid.cells.get(k) {
            Some(list) => list.push(i)
            None => grid.cells[k] = [i]
          }
        }
      }
    }
  }
  Some(grid)
}

///|
fn ChordGrid::cell_of(self : ChordGrid, p : Vec3) -> (Int32, Int32, Int32) {
  let at = (v : Double, l : Double, n : Int32) => {
    ((v - l) / self.cell).floor().fmax(0.0).fmin((n - 1).to_double()).to_int()
  }
  (
    at(p.x, self.lo.x, self.n.0),
    at(p.y, self.lo.y, self.n.1),
    at(p.z, self.lo.z, self.n.2),
  )
}

///|
fn ChordGrid::key(self : ChordGrid, x : Int32, y : Int32, z : Int32) -> Int32 {
  // At most 513 cells per axis: the key fits in 28 bits.
  (x * self.n.1 + y) * self.n.2 + z
}

///|
/// Whether an item touching a cell of the box `p` +- `tol` is one `close` takes (an item within `tol` of `p`);
/// `None` when that box covers too many cells to be worth it.
fn ChordGrid::near(
  self : ChordGrid,
  p : Vec3,
  tol : Double,
  close : (Int32) -> Bool,
) -> Bool? {
  // A little wider than `tol`, so rounding in the distance cannot pick an item whose nearest point lies in a
  // cell left out.
  let w = tol * (1.0 + 1.0e-6)
  let t = vec3(w, w, w)
  let (x0, y0, z0) = self.cell_of(p - t)
  let (x1, y1, z1) = self.cell_of(p + t)
  if (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > 64 {
    return None
  }
  for x in x0..<(x1 + 1) {
    for y in y0..<(y1 + 1) {
      for z in z0..<(z1 + 1) {
        if self.cells.get(self.key(x, y, z)) is Some(list) && list.any(close) {
          return Some(true)
        }
      }
    }
  }
  Some(false)
}

///|
/// The sorted crossings of the vertical line u = r.u, and v-buckets of the non-horizontal segments shifted
/// across periods near the inside point.
priv struct Index {
  /// The shifts `(du, dv)` across periods, u's outer.
  shifts : Array[Pair]
  vcross : Array[Double]
  /// Per bucket, the segments under their shifts: `(first point, shift)`.
  buckets : Array[Array[(Int32, Int32)]]
  v0 : Double
  v1 : Double
  dv : Double
}

///|
fn spans(x : Double, a : Double, b : Double) -> Bool {
  (a <= x && x < b) || (b <= x && x < a)
}

///|
fn Index::new(segs : Runs, period : (Double?, Double?), r : Pair) -> Index {
  let shifts_of = (k : Int32) => {
    guard pick(period, k) is Some(p) else { return [0.0] }
    let mut lo = MAX
    let mut hi = -MAX
    segs.each((_, a, b) => {
      lo = lo.fmin(pick(a, k)).fmin(pick(b, k))
      hi = hi.fmax(pick(a, k)).fmax(pick(b, k))
    })
    let x = pick(r, k)
    let k0 = ((x - p - hi) / p).floor().fmax(-8.0).to_int()
    let k1 = ((x + p - lo) / p).ceil().fmin(8.0).to_int()
    Array::makei((k1 - k0 + 1).max(0), i => (k0 + i).to_double() * p)
  }
  let v_shifts = shifts_of(1)
  let shifts = []
  for dx in shifts_of(0) {
    for dy in v_shifts {
      shifts.push((dx, dy))
    }
  }
  // Every segment under every shift.
  let shifted = (f : (Int32, Int32, Pair, Pair) -> Unit) => {
    for s, d in shifts {
      segs.each((j, a, b) => {
        f(j, s, (a.0 + d.0, a.1 + d.1), (b.0 + d.0, b.1 + d.1))
      })
    }
  }
  let vcross = []
  let mut v0 = MAX
  let mut v1 = -MAX
  let mut span_sum = 0.0
  let mut non_horiz = 0
  shifted((_, _, a, b) => {
    if spans(r.0, a.0, b.0) {
      vcross.push(a.1 + (b.1 - a.1) * (r.0 - a.0) / (b.0 - a.0))
    }
    // Horizontal rims still cross the vertical leg. Keep only their crossings, since they cannot cross the
    // horizontal leg or appear in a v-bucket.
    if a.1 != b.1 {
      v0 = v0.fmin(a.1).fmin(b.1)
      v1 = v1.fmax(a.1).fmax(b.1)
      span_sum += (b.1 - a.1).abs()
      non_horiz += 1
    }
  })
  vcross.sort_by(total_cmp)
  if non_horiz == 0 || !(v0 < v1) {
    return { shifts, vcross, buckets: [], v0: 0.0, v1: 0.0, dv: 1.0, }
  }
  // Bucket width near the mean vertical segment span, so total entries stay in proportion to the segments
  // while per-bucket scans stay small on dense circular boundaries.
  let count = non_horiz.to_double()
  let avg = span_sum / count
  let by_span = if avg > 0.0 {
    ((v1 - v0) / avg).ceil().fmin(1.0e9)
  } else {
    1.0
  }
  let n = by_span
    .fmax(count.sqrt().ceil())
    .fmin(count)
    .fmax(1.0)
    .fmin(4096.0)
    .to_int()
  let dv = ((v1 - v0) / n.to_double()).fmax(1.0e-300)
  let (low, high) = (v0, v1)
  let buckets : Array[Array[(Int32, Int32)]] = Array::makei(n, _ => [])
  let bucket = (v : Double) => {
    ((v - low) / dv).floor().fmax(0.0).fmin((n - 1).to_double()).to_int()
  }
  shifted((j, s, a, b) => {
    if a.1 != b.1 {
      for k in bucket(a.1.fmin(b.1))..<(bucket(a.1.fmax(b.1)) + 1) {
        buckets[k].push((j, s))
      }
    }
  })
  { shifts, vcross, buckets, v0: low, v1: high, dv, }
}

///|
/// Every use of an edge in a face's loops: its index and whether the loop runs along it.
fn uses(face : HlrFace) -> Array[(Int32, Bool)] {
  let out = []
  for l in face.loops {
    if l is Edges(edges~) {
      for u in edges {
        out.push((u.edge, u.forward))
      }
    }
  }
  out
}

///|
/// +1 where the chart's normal is the natural normal of the face's parameters, which its loops are stored
/// against, and -1 where it is the other side: the side the face is on, walking its loops in the chart.
fn loops_left(face : HlrFace, surface : S3) -> Double {
  let (du, dv) = face.domain
  let uv = (0.5 * (du.0 + du.1), 0.5 * (dv.0 + dv.1))
  let natural = match (face.nurbs, face.surface) {
    (None, Plane(..) | PlaneThrough(..)) =>
      // The chart is made from the same axes.
      return 1.0
    (Some(s), _) | (None, s) => {
      let patch = natural_patch(s, face.domain)
      match patch {
        Some(p) => {
          let (su, sv) = p.partials(uv)
          Some((p.point(uv), su.cross(sv)))
        }
        None => None
      }
    }
  }
  guard natural is Some((p, n)) &&
    surface.inverse(p, None) is Some(at) &&
    surface.normal(at) is Some(chart) else {
    return 1.0
  }
  if n.dot(chart) < 0.0 {
    -1.0
  } else {
    1.0
  }
}

///|
/// A record's spline surface over `dom`, only to be evaluated; `None` for another surface.
fn natural_patch(s : @brep.Surface, dom : (Pair, Pair)) -> Patch? {
  let net = match s {
    Spline(u_knots~, v_knots~, points~) =>
      Net::new(
        u_knots,
        v_knots,
        points.map(r => r.map(p => HPoint::weighted(p, 1.0))),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      Net::new(u_knots, v_knots, homogeneous)
    _ => None
  }
  match net {
    Some(s) => Some({ s, dom, g: 1, grid: [], })
    None => None
  }
}

///|
fn lift(x : Double, near : Double, p : Double?) -> Double {
  match p {
    Some(p) if p > 0.0 => x + p * @values.round_half_away((near - x) / p)
    _ => x
  }
}

///|
/// The trim of `face` on `surface`, its edges sampled `per_break` times between their breaks. `edges` holds
/// every edge of the body.
fn Trim::new(
  face : HlrFace,
  edges : Array[C3],
  surface : S3,
  per_break : Int32,
) -> Trim {
  let period = surface.periods()
  let segs : Runs = { points: [], ends: [], }
  // Per chart point: whether it was sampled on a seam (the segment it ends inherits it).
  let seam = []
  let chords = []
  let exact : Array[Exact] = []
  let mut chord_error = 0.0
  let mut lo = vec3(MAX, MAX, MAX)
  let mut hi = vec3(-MAX, -MAX, -MAX)
  let counts : Map[Int32, Int32] = Map([])
  for u in uses(face) {
    counts[u.0] = counts.get(u.0).unwrap_or(0) + 1
  }
  let mut area_u = 0.0 // -loop integral of v du
  let mut area_v = 0.0 // loop integral of u dv
  let mut wraps = (false, false)
  let mut unsupported : String? = None
  for lp in face.loops {
    // A vertex loop (a pole) bounds nothing in the chart.
    guard lp is Edges(edges=lp) else { continue }
    let pts : Array[Mark] = []
    let mut hint : Pair? = None
    for u in lp {
      guard edges.get(u.edge) is Some(c) else {
        unsupported = Some("edge reference")
        continue
      }
      let is_seam = counts.get(u.edge).unwrap_or(0) > 1
      let breaks = c.breaks()
      // A line or a circular arc is kept as itself; another curve keeps every chord.
      let kept = Exact::of(chords.length(), c, breaks, per_break, u.forward)
      if kept is Some(e) {
        exact.push(e)
      }
      let from = pts.length()
      let mut prev : (Double, Vec3)? = None
      for t in boundary_params(breaks, per_break, u.forward) {
        let p = c.at(t)
        lo = lo.min(p)
        hi = hi.max(p)
        if prev is Some((tp, q)) {
          // An edge kept as itself keeps no chords, but the margin near the boundary stays what its samples
          // make it, as callers count on it.
          if kept is None {
            chords.push((q, p))
          }
          chord_error = chord_error.fmax(
            c.at(0.5 * (t + tp)).dist_to_segment(q, p),
          )
        }
        prev = Some((t, p))
        guard surface.inverse(p, hint) is Some(uv) else {
          unsupported = Some("boundary point off its surface")
          continue
        }
        let uv = match hint {
          Some(h) => (lift(uv.0, h.0, period.0), lift(uv.1, h.1, period.1))
          None => uv
        }
        hint = Some(uv)
        pts.push({ uv, seam: is_seam, })
      }
      straighten(pts, from)
    }
    guard pts is [first, .., last] else { continue }
    // Close the loop at the lifted copy of its start (a wrapping loop ends a period away).
    let close = (
      lift(first.uv.0, last.uv.0, period.0),
      lift(first.uv.1, last.uv.1, period.1),
    )
    wraps = (
      wraps.0 || (close.0 - first.uv.0).abs() > 1.0e-9,
      wraps.1 || (close.1 - first.uv.1).abs() > 1.0e-9,
    )
    pts.push({ uv: close, seam: last.seam, })
    for i in 0..<(pts.length() - 1) {
      let a = pts[i].uv
      let b = pts[i + 1].uv
      area_u -= 0.5 * (a.1 + b.1) * (b.0 - a.0)
      area_v += 0.5 * (a.0 + b.0) * (b.1 - a.1)
    }
    for m in pts {
      segs.points.push(m.uv)
      seam.push(m.seam)
    }
    segs.close_run()
  }
  let because = (why : String) => {
    if unsupported is None {
      unsupported = Some(why)
    }
  }
  let area = match wraps {
    (true, true) => {
      because("loops wrap in both chart directions")
      0.0
    }
    (false, true) => area_v
    _ => area_u
  }
  let mut net = (0.0, 0.0)
  segs.each((_, a, b) => net = (net.0 + b.0 - a.0, net.1 + b.1 - a.1))
  let is_open = (n : Double, p : Double?) => {
    match p {
      Some(p) => n.abs() > 0.5 * p
      None => false
    }
  }
  let open = is_open(net.0, period.0) || is_open(net.1, period.1)
  // Loops are stored relative to the surface's natural normal, where the face is on the loops' left. The sign
  // of the area would not do: for a face on a closed surface with only inner loops (a sphere with a hole), the
  // loop is clockwise, so the chart area is negative.
  let sigma = loops_left(face, surface)
  let dom = surface.domain()
  // Inside point: beside the longest non-seam segment, on the face's side. A segment is on a seam when the
  // point it ends at was sampled on one.
  let mut inside : Pair? = None
  let length = (a : Pair, b : Pair) => square_gap(b, a).sqrt()
  let mut best : (Int32, Double)? = None
  segs.each((j, a, b) => {
    if !seam[j + 1] {
      let l = length(a, b)
      match best {
        Some((_, m)) if total_cmp(l, m) < 0 => ()
        _ => best = Some((j, l))
      }
    }
  })
  if best is Some((j0, l)) && (open || area != 0.0) {
    let a = segs.points[j0]
    let b = segs.points[j0 + 1]
    let m = (0.5 * (a.0 + b.0), 0.5 * (a.1 + b.1))
    let n = (-(b.1 - a.1) / l * sigma, (b.0 - a.0) / l * sigma)
    // Stay well inside: a quarter of the distance to any other boundary piece.
    let mut room = l
    let around = period_shifts(period)
    segs.each((j, c, e) => {
      if j != j0 {
        for d in around {
          room = room.fmin(
            point_segment(m, (c.0 + d.0, c.1 + d.1), (e.0 + d.0, e.1 + d.1)),
          )
        }
      }
    })
    // At most half way to the chart's domain edge, so a face hugging that edge (a cone's tip) keeps its point;
    // a loop on the edge itself has no room on the outer side.
    let step = (dir : Pair) => {
      let mut s = 0.25 * room
      for k in 0..<2 {
        if pick(period, k) is None {
          let d = pick(dom, k)
          let c = pick(dir, k)
          if c < 0.0 {
            s = s.fmin(0.5 * (pick(m, k) - d.0) / -c)
          } else if c > 0.0 {
            s = s.fmin(0.5 * (d.1 - pick(m, k)) / c)
          }
        }
      }
      s
    }
    for dir in [n, (-n.0, -n.1)] {
      let s = step(dir)
      if s > 0.0 && s.is_finite() {
        inside = Some((m.0 + dir.0 * s, m.1 + dir.1 * s))
        break
      }
    }
    if inside is None {
      because("no room for an inside reference point")
    }
  }
  let index = match inside {
    Some(r) => Some(Index::new(segs, period, r))
    None => None
  }
  let arcs = []
  let boxes = chords.map(c => (c.0.min(c.1), c.0.max(c.1)))
  for i, e in exact {
    for part in e.arc_pieces(i) {
      arcs.push(part.0)
      boxes.push((part.1, part.2))
    }
  }
  {
    uv: segs,
    period,
    inside,
    chords,
    exact,
    arcs,
    chord_error,
    lo,
    hi,
    unsupported,
    index,
    across: Ref(None),
    grid: ChordGrid::new(boxes, lo, hi),
  }
}

///|
fn period_shifts(period : (Double?, Double?)) -> Array[Pair] {
  let ks = (p : Double?) => {
    match p {
      Some(p) => [-p, 0.0, p]
      None => [0.0]
    }
  }
  let out = []
  for dx in ks(period.0) {
    for dy in ks(period.1) {
      out.push((dx, dy))
    }
  }
  out
}

///|
fn point_segment(p : Pair, a : Pair, b : Pair) -> Double {
  let ex = b.0 - a.0
  let ey = b.1 - a.1
  let l2 = ex * ex + ey * ey
  let t = if l2 > 0.0 {
    clamp_to(((p.0 - a.0) * ex + (p.1 - a.1) * ey) / l2, 0.0, 1.0)
  } else {
    0.0
  }
  square_gap((a.0 + t * ex, a.1 + t * ey), p).sqrt()
}

///|
/// The boundary in space, coarsely: the chords of the edges not kept as themselves, then each edge kept as
/// itself as the chord between its ends.
fn Trim::boundary_chords(self : Trim) -> Array[(Vec3, Vec3)] {
  let out = self.chords.copy()
  for e in self.exact {
    out.push(e.ends)
  }
  out
}

///|
/// The start of every chord of the boundary in its order, an edge kept as itself's as if it were sampled as a
/// curved one is: the points a search for where a curve meets the boundary starts from.
fn Trim::chord_starts(self : Trim) -> Array[Vec3] {
  let out = []
  let mut k = 0
  for i in 0..<(self.chords.length() + 1) {
    while k < self.exact.length() && self.exact[k].at == i {
      let e = self.exact[k]
      let ts = boundary_params(e.breaks, e.per_break, e.forward)
      for t in ts[:ts.length() - 1] {
        out.push(e.curve.at(t))
      }
      k += 1
    }
    if i < self.chords.length() {
      out.push(self.chords[i].0)
    }
  }
  out
}

///|
/// Whether chart point `uv` lies inside the face; `None` when the trim is unsupported. Parity of boundary
/// crossings on the path q -> (r.u, q.v) -> r to the inside point r.
fn Trim::contains(self : Trim, uv : Pair) -> Bool? {
  if self.unsupported is Some(_) {
    return None
  }
  guard self.inside is Some(r) && self.index is Some(ix) else {
    return Some(true)
  }
  let q = (lift(uv.0, r.0, self.period.0), lift(uv.1, r.1, self.period.1))
  // On the line of a boundary segment that crosses the vertical leg, within rounding, the segment may
  // count on both legs or on neither: the other way round then, by (q.u, r.v). (Not in the original.)
  let near = 1.0e-12 * (q.1.abs() + (q.1 - r.1).abs())
  if partition_point(ix.vcross, v => v < q.1 - near) <
    partition_point(ix.vcross, v => v <= q.1 + near) {
    let swap = (p : Pair) => (p.1, p.0)
    let (uv, ix) = match self.across.val {
      Some(made) => made
      None => {
        let uv : Runs = {
          points: self.uv.points.map(swap),
          ends: self.uv.ends,
        }
        let ix = Index::new(uv, (self.period.1, self.period.0), swap(r))
        self.across.val = Some((uv, ix))
        (uv, ix)
      }
    }
    return Some(ix.crossings(uv, swap(q), swap(r)) % 2 == 0)
  }
  Some(ix.crossings(self.uv, q, r) % 2 == 0)
}

///|
/// How often the boundary crosses the path q -> (r.u, q.v) -> r, `r` being the index's own point.
fn Index::crossings(self : Index, uv : Runs, q : Pair, r : Pair) -> Int32 {
  let mut crossings = 0
  // Horizontal leg at v = q.v between q.u and r.u. Outside [v0, v1) no non-horizontal segment can span q.v.
  let n = self.buckets.length()
  if n > 0 && q.1 >= self.v0 && q.1 < self.v1 {
    let ulo = q.0.fmin(r.0)
    let uhi = q.0.fmax(r.0)
    let k = ((q.1 - self.v0) / self.dv)
      .floor()
      .fmax(0.0)
      .fmin((n - 1).to_double())
      .to_int()
    for e in self.buckets[k] {
      let (j, s) = e
      let (dx, dy) = self.shifts[s]
      let a = uv.points[j]
      let b = uv.points[j + 1]
      let a1 = a.1 + dy
      let b1 = b.1 + dy
      if spans(q.1, a1, b1) {
        let a0 = a.0 + dx
        let u = a0 + (b.0 + dx - a0) * (q.1 - a1) / (b1 - a1)
        if u > ulo && u <= uhi {
          crossings += 1
        }
      }
    }
  }
  // Vertical leg at u = r.u between q.v and r.v.
  let first = partition_point(self.vcross, v => v <= q.1.fmin(r.1))
  let last = partition_point(self.vcross, v => v <= q.1.fmax(r.1))
  crossings + (last - first).max(0)
}

///|
/// The chart box of the unwrapped boundary: its least and greatest corners.
fn Trim::uv_bounds(self : Trim) -> (Pair, Pair)? {
  guard self.uv.points.get(0) is Some(first) else { return None }
  let mut lo = first
  let mut hi = first
  for p in self.uv.points {
    lo = (lo.0.fmin(p.0), lo.1.fmin(p.1))
    hi = (hi.0.fmax(p.0), hi.1.fmax(p.1))
  }
  Some((lo, hi))
}

///|
/// Whether a 3D point is within `tol` of the sampled boundary: the boundary's box first, then the chords
/// around the point (all of them for a short boundary or a wide `tol`).
fn Trim::near(self : Trim, p : Vec3, tol : Double) -> Bool {
  let out = (self.lo - p).max(p - self.hi).max(vec3_zero)
  if !(out.len() <= tol) {
    return false
  }
  // A little wider than `tol`, as the grid's cells are, for the boxes' test.
  let w = tol * (1.0 + 1.0e-6)
  let within = (x : Double, a : Double, b : Double) => {
    x >= a.fmin(b) - w && x <= a.fmax(b) + w
  }
  let n = self.chords.length()
  let close = (i : Int32) => {
    if i < n {
      let (a, b) = self.chords[i]
      within(p.x, a.x, b.x) &&
      within(p.y, a.y, b.y) &&
      within(p.z, a.z, b.z) &&
      p.dist_to_segment(a, b) <= tol
    } else {
      let piece = self.arcs[i - n]
      self.exact[piece.edge].dist_piece(p, piece.start, piece.end) <= tol
    }
  }
  let gridded = match self.grid {
    Some(g) => g.near(p, tol, close)
    None => None
  }
  let gridded = match gridded {
    Some(found) => found
    None => {
      let mut found = false
      for i in 0..<(n + self.arcs.length()) {
        if close(i) {
          found = true
          break
        }
      }
      found
    }
  }
  // Segments are not in the grid: a face has few, and one can be as long as the face.
  gridded || self.exact.any(e => e.shape is Segment && e.dist(p) <= tol)
}
