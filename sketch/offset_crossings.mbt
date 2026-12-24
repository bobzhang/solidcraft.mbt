// Where a plain offset crosses itself, and which stretches of it between the crossings
// are kept: those no point of the source is nearer to than the distance. Ported from
// `crates/sketch/src/freeform_offset/trim.rs`.

///|
const MAX_CROSSINGS : Int32 = 256

///|
/// The most pairs compared while looking for crossings, and while proving the result
/// simple.
const MAX_PAIR_WORK : Int32 = 4000000

///|
/// Two parameters at which the plain offset is at one point.
priv struct Crossing {
  u : Double
  w : Double
  at : @values.Vec2
}

///|
/// Where two chords cross, along each.
fn segment_crossing(
  a0 : @values.Vec2,
  a1 : @values.Vec2,
  b0 : @values.Vec2,
  b1 : @values.Vec2,
) -> (Double, Double)? {
  let (r, s) = (a1 - a0, b1 - b0)
  let den = r.cross(s)
  if !(den.abs() > 1.0e-300) {
    return None
  }
  let q = b0 - a0
  let t = q.cross(s) / den
  let w = q.cross(r) / den
  if t >= 0.0 && t <= 1.0 && w >= 0.0 && w <= 1.0 {
    Some((t, w))
  } else {
    None
  }
}

///|
/// The crossing near `u` and `w`, by Newton's method. Where the offset only touches
/// itself there is none: a corner needs two branches that really cross.
fn PlainOffset::refine_crossing(
  self : PlainOffset,
  u : Double,
  w : Double,
) -> Crossing raise SketchError {
  let limit = x => if self.closed { x } else { clamp(x, 0.0, self.span()) }
  let mut u = u
  let mut w = w
  for _ in 0..<50 {
    let p = self.point(u)
    let f = p - self.point(w)
    let (du, dw) = (self.velocity(u), self.velocity(w))
    // [du, -dw] [x, y] = -f, by Cramer's rule.
    let back = dw.scale(-1.0)
    let det = du.cross(back)
    if !(det.abs() > 1.0e-9 * du.len() * dw.len()) || !@values.is_finite(det) {
      raise Invalid(
        "the offset touches itself tangentially; change the distance slightly",
      )
    }
    let x = f.scale(-1.0).cross(back) / det
    let y = du.cross(f.scale(-1.0)) / det
    u = limit(u + x)
    w = limit(w + y)
    if f.len() <= 1.0e-12 * (1.0 + p.len()) && fmax(x.abs(), y.abs()) < 1.0e-13 {
      break
    }
  }
  let (p, q) = (self.point(u), self.point(w))
  if p.dist(q) > 1.0e-9 * (1.0 + p.len()) || self.gap(u, w) < 1.0e-9 {
    raise Invalid("an offset crossing could not be located exactly")
  }
  { u, w, at: p.lerp(q, 0.5), }
}

///|
/// The same crossing, found twice (either way round).
fn PlainOffset::same_crossing(
  self : PlainOffset,
  a : Crossing,
  b : Crossing,
) -> Bool {
  (self.gap(a.u, b.u) < 1.0e-7 && self.gap(a.w, b.w) < 1.0e-7) ||
  (self.gap(a.u, b.w) < 1.0e-7 && self.gap(a.w, b.u) < 1.0e-7)
}

///|
/// A box by its least and greatest corner.
priv struct Corners {
  lo : @values.Vec2
  hi : @values.Vec2
}

///|
fn Corners::around(points : ArrayView[@values.Vec2]) -> Corners {
  let mut x0 = @double.infinity
  let mut y0 = @double.infinity
  let mut x1 = @double.neg_infinity
  let mut y1 = @double.neg_infinity
  for p in points {
    x0 = fmin(x0, p.x)
    y0 = fmin(y0, p.y)
    x1 = fmax(x1, p.x)
    y1 = fmax(y1, p.y)
  }
  { lo: { x: x0, y: y0, }, hi: { x: x1, y: y1, }, }
}

///|
/// Whether two boxes overlap (boxes that touch do).
fn Corners::overlaps(self : Corners, b : Corners) -> Bool {
  !(self.hi.x < b.lo.x ||
  b.hi.x < self.lo.x ||
  self.hi.y < b.lo.y ||
  b.hi.y < self.lo.y)
}

///|
/// For each box, the boxes from it on that overlap it, in order, from a sweep over x.
/// `None` where every pair must be looked at one by one instead: with boxes that are not
/// finite, and with more pairs than `MAX_PAIR_WORK`, so that the budget runs out at the
/// pair it always did. `tested` counts the pairs compared.
fn overlapping_boxes(
  boxes : Array[Corners],
  tested : Ref[Int32],
) -> Array[Array[Int32]]? {
  let n = boxes.length()
  if !boxes.all(b => b.lo.is_finite() && b.hi.is_finite()) ||
    n.to_int64() * (n.to_int64() + 1L) / 2L > MAX_PAIR_WORK.to_int64() {
    return None
  }
  let rows = Array::makei(n, _ => [])
  let order = Array::makei(n, i => i)
  order.sort_by((i, j) => {
    let c = total_cmp(boxes[i].lo.x, boxes[j].lo.x)
    if c != 0 {
      c
    } else {
      i.compare(j)
    }
  })
  for k, i in order {
    for m in k..<n {
      let j = order[m]
      if !(boxes[j].lo.x <= boxes[i].hi.x) {
        break
      }
      tested.val += 1
      if boxes[i].overlaps(boxes[j]) {
        if i < j {
          rows[i].push(j)
        } else {
          rows[j].push(i)
        }
      }
    }
  }
  for row in rows {
    row.sort()
  }
  Some(rows)
}

///|
/// Chords of the sampled offset in one box.
const CROSSING_CHUNK : Int32 = 8

///|
/// Every crossing of the plain offset with itself, from the polyline `pts` through its
/// points at `us`, each refined. `tested` counts the pairs of boxes compared.
fn PlainOffset::crossings(
  self : PlainOffset,
  us : Array[Double],
  pts : Array[@values.Vec2],
  tested~ : Ref[Int32] = Ref(0),
) -> Array[Crossing] raise SketchError {
  let segments = pts.length() - 1
  let chunks = if segments > 0 {
    (segments + CROSSING_CHUNK - 1) / CROSSING_CHUNK
  } else {
    0
  }
  let boxes = Array::makei(chunks, c => {
    let from = c * CROSSING_CHUNK
    let to = from + CROSSING_CHUNK + 1
    Corners::around(pts[from:if to < pts.length() { to } else { pts.length() }])
  })
  let found : Array[Crossing] = []
  match overlapping_boxes(boxes, tested) {
    // Every pair is within the budget: those that overlap, in the full scan's order.
    Some(rows) =>
      for a, partners in rows {
        for b in partners {
          self.search_chunks(us, pts, a, b, found)
        }
      }
    None => {
      // The full scan counts every pair it passes.
      let mut work = 0
      for a in 0..<chunks {
        for b in a..<chunks {
          work += 1
          if work > MAX_PAIR_WORK {
            raise Invalid("offset crossing search work limit exceeded")
          }
          tested.val += 1
          if boxes[a].overlaps(boxes[b]) {
            self.search_chunks(us, pts, a, b, found)
          }
        }
      }
    }
  }
  self.search_corners(found)
  found
}

///|
fn add_crossing(
  found : Array[Crossing],
  crossing : Crossing,
) -> Unit raise SketchError {
  if found.length() >= MAX_CROSSINGS {
    raise Invalid("the offset crosses itself too many times")
  }
  found.push(crossing)
}

///|
/// Look for crossings between the chords of two chunks.
fn PlainOffset::search_chunks(
  self : PlainOffset,
  us : Array[Double],
  pts : Array[@values.Vec2],
  a : Int32,
  b : Int32,
  found : Array[Crossing],
) -> Unit raise SketchError {
  let segments = pts.length() - 1
  let end = c => {
    let e = (c + 1) * CROSSING_CHUNK
    if e < segments {
      e
    } else {
      segments
    }
  }
  for j in (a * CROSSING_CHUNK)..<end(a) {
    let from = b * CROSSING_CHUNK
    for k in (if from > j + 2 { from } else { j + 2 })..<end(b) {
      if self.closed && j == 0 && k + 1 == segments {
        continue
      }
      guard segment_crossing(pts[j], pts[j + 1], pts[k], pts[k + 1])
        is Some((s, t)) else {
        continue
      }
      // Chords either side of a fold's tip, or of a tiny corner arc, can touch without a
      // crossing there: the refinement then ends on one point, or fails. Passing over a
      // real one is safe, as the result is proven free of crossings before it is taken.
      let crossing = Some(
        self.refine_crossing(
          us[j] + (us[j + 1] - us[j]) * s,
          us[k] + (us[k + 1] - us[k]) * t,
        ),
      ) catch {
        _ => None
      }
      if crossing is Some(crossing) &&
        self.gap(crossing.u, crossing.w) >= 1.0e-4 &&
        !found.any(c => self.same_crossing(c, crossing)) {
        add_crossing(found, crossing)
      }
    }
  }
}

///|
/// At an inner corner the offsets either side always cross close to it. The overlap of
/// a small corner can be far finer than the samples, so it is looked for from the corner.
fn PlainOffset::search_corners(
  self : PlainOffset,
  found : Array[Crossing],
) -> Unit raise SketchError {
  let n = self.span()
  let count = self.pieces.length()
  for index, piece in self.pieces {
    guard piece is Corner(sweep~, ..) && self.d * sweep > 0.0 else { continue }
    if !self.closed && (index == 0 || index + 1 >= count) {
      continue
    }
    let before = index.to_double()
    let after = before + 1.0
    let near = (u, w) => self.gap(u, before) < 1.0 && self.gap(w, after) < 1.0
    if found.any(c => near(c.u, c.w) || near(c.w, c.u)) {
      continue
    }
    for eps in [1.0e-7, 1.0e-5, 1.0e-3, 1.0e-1] {
      let start = if self.closed {
        rem_euclid(before - eps, n)
      } else {
        fmax(before - eps, 0.0)
      }
      let crossing = self.refine_crossing(start, after + eps) catch {
        _ => continue
      }
      let u = rem_euclid(crossing.u, n)
      let w = rem_euclid(crossing.w, n)
      // It must lie on the pieces either side of the corner, not on its arc.
      if near(u, w) && self.gap(u, before) > 0.0 && self.gap(w, after) > 0.0 {
        let (pu, pw) = (self.locate(u).0, self.locate(w).0) catch {
          _ => continue
        }
        if found.any(c => self.same_crossing(c, crossing)) {
          break
        }
        if pu != index && pw != index {
          add_crossing(found, crossing)
          break
        }
      }
    }
  }
}

///|
/// The samples of the source in one box of `Nearness`.
const NEAR_CHUNK : Int32 = 32

///|
/// What telling whether a point is too near the source needs of its samples, whatever
/// the point.
priv struct Nearness {
  /// The distance and the longest step between samples: only samples nearer than this
  /// are refined.
  reach : Double
  /// Whether each sample lies on a source piece. A corner's samples all stand for its
  /// one point, which the scan measures exactly.
  on_piece : Array[Bool]
  /// The bounds of each run of samples, grown by the reach and a margin. Empty, and
  /// every sample measured, where a number is not finite or huge.
  boxes : Array[@geom.Aabb2]
}

///|
fn Nearness::of(
  raw : PlainOffset,
  us : Array[Double],
  src : Array[@values.Vec2],
) -> Nearness {
  let mut spacing = 0.0
  for i in 1..<src.length() {
    spacing = fmax(spacing, src[i - 1].dist(src[i]))
  }
  let reach = raw.d.abs() + spacing
  let on_piece = Array::makei(src.length(), i => {
    us.get(i) is Some(u) && (raw.is_seg(raw.locate(u).0) catch { _ => false })
  })
  let scale = src.fold(init=reach, (m, p) => fmax(m, fmax(p.x.abs(), p.y.abs())))
  let tame = @values.is_finite(reach) &&
    scale < 1.0e150 &&
    src.all(p => p.is_finite())
  // The margin outweighs the rounding of the grown sides, so past one of them a sample
  // of the run is no nearer than the reach also once its distance is rounded.
  let grow = reach + 1.0e-9 * scale
  let boxes = []
  if tame {
    for run in src.chunks(NEAR_CHUNK) {
      boxes.push(@geom.Aabb2::from_iter(run.iter()).inflated(grow))
    }
  }
  { reach, on_piece, boxes, }
}

///|
/// The samples to refine for `q`: on a source piece, nearer than the reach and no
/// farther than either neighbour, nearest first, 64 at most. `None` when a sample is
/// nearer than `limit`. `measured` counts the distances taken.
fn Nearness::candidates(
  self : Nearness,
  src : Array[@values.Vec2],
  q : @values.Vec2,
  limit : Double,
  measured~ : Ref[Int32] = Ref(0),
) -> Array[Int32]? {
  let n = src.length()
  let at = i => {
    measured.val += 1
    if i >= 0 && i < n {
      src[i].dist(q)
    } else {
      @double.infinity
    }
  }
  let prune = q.is_finite() && !self.boxes.is_empty()
  let candidates = []
  for from = 0; from < n; from = from + NEAR_CHUNK {
    if prune &&
      self.boxes.get(from / NEAR_CHUNK) is Some(box) &&
      !box.contains(q) {
      continue
    }
    let to = from + NEAR_CHUNK
    for i in from..<(if to < n { to } else { n }) {
      let here = at(i)
      if here < limit {
        return None
      }
      if self.on_piece[i] && here < self.reach {
        let before = if i == 0 { @double.infinity } else { at(i - 1) }
        if here <= before && here <= at(i + 1) {
          candidates.push((i, here))
        }
      }
    }
  }
  // Equal distances keep the order of their samples.
  candidates.sort_by((a, b) => {
    let c = total_cmp(a.1, b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  candidates.truncate(64)
  Some(candidates.map(c => c.0))
}

///|
/// How near a point may be to the source before it is too near. A kept point's nearest
/// source point is exactly the distance away, up to rounding; one inside a small inner
/// corner is nearer by far more than this slack.
fn PlainOffset::near_limit(self : PlainOffset) -> Double {
  self.d.abs() * (1.0 - 1.0e-9) - 1.0e-12
}

///|
/// Whether a point of the source is nearer to `q` than the distance. The samples give
/// the places to look; Newton's method on each gives the exact distance.
fn PlainOffset::too_near(
  self : PlainOffset,
  us : Array[Double],
  src : Array[@values.Vec2],
  near : Nearness,
  q : @values.Vec2,
) -> Bool raise SketchError {
  let limit = self.near_limit()
  guard near.candidates(src, q, limit) is Some(candidates) else { return true }
  for i in candidates {
    guard us.get(i) is Some(u) else { continue }
    let (piece, t) = self.locate(u)
    let starts = [(piece, t)]
    // A sample between two pieces is also the end of the one before.
    if t == 0.0 {
      if piece > 0 {
        starts.push((piece - 1, 1.0))
      } else if self.closed {
        starts.push((self.pieces.length() - 1, 1.0))
      }
    }
    for start in starts {
      // A corner's source is its one point, already measured.
      guard self.pieces.get(start.0) is Some(Seg(seg)) else { continue }
      if seg.point_at(foot_on(seg, start.1, q)).dist(q) < limit {
        return true
      }
    }
  }
  false
}

///|
/// The parameter near `t` where the piece is nearest to `q`.
fn foot_on(
  seg : @values.Seg2,
  t : Double,
  q : @values.Vec2,
) -> Double raise SketchError {
  let mut t = t
  for _ in 0..<40 {
    let (v, a) = velocity_and_acceleration(seg, t)
    let h = seg.point_at(t) - q
    let df = v.dot(v) + h.dot(a)
    if !(df.abs() > 1.0e-300) {
      break
    }
    let next = clamp(t - h.dot(v) / df, 0.0, 1.0)
    let step = (next - t).abs()
    t = next
    if step < 1.0e-15 {
      break
    }
  }
  t
}

///|
/// Where to test whether the stretch from `a` to `b` is kept: the middle of its longest
/// part on a moved piece (a corner's arc can be a sliver at an inner corner).
fn PlainOffset::test_parameter(
  self : PlainOffset,
  a : Double,
  b : Double,
) -> Double {
  let mut best = (a + b) / 2.0
  let mut longest = @double.neg_infinity
  let mut u = a
  for _ in 0..<(self.pieces.length() + 2) {
    if !(u < b) {
      break
    }
    let next = fmin(u.floor() + 1.0, b)
    let on_piece = self.is_seg(self.locate((u + next) / 2.0).0) catch {
      _ => false
    }
    if on_piece && next - u > longest {
      best = (u + next) / 2.0
      longest = next - u
    }
    u = next
  }
  best
}

///|
#derive(Eq)
priv enum ArcEnd {
  /// An end of an open chain's offset.
  Free
  /// Where a closed offset without crossings starts and ends.
  Seam
  Crossing(Int32)
}

///|
/// A stretch of the plain offset that is kept: the parameters it runs between, and what
/// is at its ends.
priv struct KeptArc {
  a : Double
  b : Double
  start : ArcEnd
  end : ArcEnd
}

///|
fn ambiguous_crossing() -> SketchError {
  Invalid(
    "the offset crosses itself at an ambiguous point; change the distance slightly",
  )
}

///|
/// The kept stretches between consecutive crossings. `ends` are where an open offset
/// starts and ends; a closed one ignores them.
fn PlainOffset::kept_arcs(
  self : PlainOffset,
  crossings : Array[Crossing],
  us : Array[Double],
  src : Array[@values.Vec2],
  ends : (Double, Double),
) -> Array[KeptArc] raise SketchError {
  let n = self.span()
  let norm = u => if self.closed { rem_euclid(u, n) } else { u }
  let cuts = []
  for i, c in crossings {
    cuts.push((norm(c.u), ArcEnd::Crossing(i)))
    cuts.push((norm(c.w), ArcEnd::Crossing(i)))
  }
  // Equal parameters keep the order of their crossings.
  let order = Array::makei(cuts.length(), i => i)
  order.sort_by((i, j) => {
    let c = total_cmp(cuts[i].0, cuts[j].0)
    if c != 0 {
      c
    } else {
      i.compare(j)
    }
  })
  let cuts = order.map(i => cuts[i])
  let stops = if self.closed {
    match cuts {
      [] => [(0.0, ArcEnd::Seam), (n, Seam)]
      [first, ..] => [..cuts, (first.0 + n, first.1)]
    }
  } else {
    [
      (ends.0, ArcEnd::Free),
      ..cuts.filter(c => c.0 > ends.0 && c.0 < ends.1),
      (ends.1, Free),
    ]
  }
  let near = Nearness::of(self, us, src)
  let arcs : Array[KeptArc] = []
  for i in 1..<stops.length() {
    let (a, start) = stops[i - 1]
    let (b, end) = stops[i]
    if b - a < 1.0e-9 {
      raise ambiguous_crossing()
    }
    let q = self.point(self.test_parameter(a, b))
    if !self.too_near(us, src, near, q) {
      arcs.push({ a, b, start, end, })
    }
  }
  if arcs.is_empty() {
    raise Invalid(
      "the offset distance leaves nothing on this side of the curve",
    )
  }
  let uses = Array::make(crossings.length(), 0)
  for arc in arcs {
    for end in [arc.start, arc.end] {
      if end is Crossing(i) {
        uses[i] += 1
        if uses[i] > 2 {
          raise ambiguous_crossing()
        }
      }
    }
  }
  arcs
}

///|
/// Where an open plain offset that never crosses itself is cut back at its free ends,
/// when it comes nearer to the source than the distance there: past a fold over a bend
/// tighter than the distance right at the end, its tail runs back over the source
/// without crossing the rest. `None` when neither end is cut, when the offset is closed
/// or crosses itself, or when nothing would be left.
fn PlainOffset::free_ends(
  self : PlainOffset,
  us : Array[Double],
  src : Array[@values.Vec2],
  crossings : Array[Crossing],
) -> (Double, Double)? {
  if self.closed || !crossings.is_empty() {
    return None
  }
  let near = Nearness::of(self, us, src)
  @geom.cut_back_free_ends(self.span(), us, u => {
    Some(self.too_near(us, src, near, self.point(u))) catch {
      _ => None
    }
  })
}
