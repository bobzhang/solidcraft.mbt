// Where projected curves cross or touch on the screen, from `solidcore-hlr/src/hlr.rs`.

///|
/// A chord of a track between two samples.
priv struct Chord {
  track : Int32
  i : Int32
  a : Pair
  b : Pair
  lo : Pair
  hi : Pair
  sag : Double
  straight : Bool
  /// The grid cells it was put in: first and last column and row.
  mut cells : (Int32, Int32, Int32, Int32)
}

///|
/// A crossing of two tracks: the first track, its chord and the fraction along it, then the second's.
priv struct Crossing {
  ta : Int32
  ia : Int32
  u : Double
  tb : Int32
  ib : Int32
  v : Double
}

///|
/// Smallest distance between two screen segments that do not cross.
fn seg_gap(a : Pair, b : Pair, c : Pair, d : Pair) -> Double {
  point_segment(a, c, d)
  .fmin(point_segment(b, c, d))
  .fmin(point_segment(c, a, b))
  .fmin(point_segment(d, a, b))
}

///|
/// Intersections of two screen segments, touching included: fractions along each (at most 4).
fn seg_hits(
  a : Pair,
  b : Pair,
  c : Pair,
  d : Pair,
  tol : Double,
  overlaps : Bool,
) -> Array[Pair] {
  let r = (b.0 - a.0, b.1 - a.1)
  let s = (d.0 - c.0, d.1 - c.1)
  let den = r.0 * s.1 - r.1 * s.0
  let w = (c.0 - a.0, c.1 - a.1)
  let rl = (r.0 * r.0 + r.1 * r.1).sqrt()
  let sl = (s.0 * s.0 + s.1 * s.1).sqrt()
  if rl <= 0.0 || sl <= 0.0 {
    return []
  }
  if den.abs() > 1.0e-12 * rl * sl {
    let u = (w.0 * s.1 - w.1 * s.0) / den
    let v = (w.0 * r.1 - w.1 * r.0) / den
    let tu = tol / rl
    let tv = tol / sl
    return if u >= -tu && u <= 1.0 + tu && v >= -tv && v <= 1.0 + tv {
      [(clamp_to(u, 0.0, 1.0), clamp_to(v, 0.0, 1.0))]
    } else {
      []
    }
  }
  // Parallel: overlapping collinear lines split at each other's endpoints. Sampled curves that coincide
  // are skipped: their chords overlap everywhere and would split at every sample.
  let dist = (w.0 * r.1 - w.1 * r.0).abs() / rl
  if dist > tol || !overlaps {
    return []
  }
  let along = (p : Pair) => ((p.0 - a.0) * r.0 + (p.1 - a.1) * r.1) / (rl * rl)
  let back = (p : Pair) => ((p.0 - c.0) * s.0 + (p.1 - c.1) * s.1) / (sl * sl)
  let out = []
  let see = (u : Double, v : Double) => {
    if u >= 0.0 && u <= 1.0 && v >= 0.0 && v <= 1.0 {
      out.push((u, v))
    }
  }
  see(along(c), 0.0)
  see(along(d), if d == c { 0.0 } else { 1.0 })
  see(0.0, back(a))
  see(if b == a { 0.0 } else { 1.0 }, back(b))
  out
}

///|
/// The chords of every track and their grid.
priv struct Search {
  ctx : Ctx
  tracks : Array[Track]
  chords : Array[Chord]
  /// Where each track's chords start.
  first : Array[Int32]
  /// Per track, the first track of its group: curves that lie on each other from end to end.
  group : Array[Int32]
  tol : Double
  /// Finer pieces of chords' exact curves, as they were asked for.
  finer : Map[Int32, Array[Pair]]
  found : Array[Crossing]
}

///|
/// A cell holding more chords than this finds its pairs by sweeping over it.
const CROWDED : Int32 = 32

///|
/// Two chords that lie on each other end to end, to rounding.
fn Search::coincide(self : Search, s : Chord, t : Chord) -> Bool {
  point_segment(s.a, t.a, t.b) <= self.tol &&
  point_segment(s.b, t.a, t.b) <= self.tol &&
  point_segment(t.a, s.a, s.b) <= self.tol &&
  point_segment(t.b, s.a, s.b) <= self.tol
}

///|
/// The chord of the same track on the other side of a chord's end: its later end when `later`.
fn Search::across(self : Search, s : Chord, later : Bool) -> Chord? {
  let i = if later { s.i + 1 } else { s.i - 1 }
  if i < 0 {
    return None
  }
  match self.chords.get(self.first[s.track] + i) {
    Some(n) if n.track == s.track && n.i == i => Some(n)
    _ => None
  }
}

///|
/// The end of a chord that fraction `f` along it lies at, to rounding: whether the later one.
fn Search::end_at(self : Search, s : Chord, f : Double) -> Bool? {
  let len = @det.hypot(s.b.0 - s.a.0, s.b.1 - s.a.1)
  if f * len <= self.tol {
    Some(false)
  } else if (1.0 - f) * len <= self.tol {
    Some(true)
  } else {
    None
  }
}

///|
/// Two curves that coincide meet at every sample point they share, chord ends touching. Such a meeting is
/// no crossing when the curves also coincide on both sides of it.
fn Search::shared_point(self : Search, s : Chord, t : Chord, at : Pair) -> Bool {
  guard self.end_at(s, at.0) is Some(fu) && self.end_at(t, at.1) is Some(fv) else {
    return false
  }
  guard self.across(s, fu) is Some(s2) && self.across(t, fv) is Some(t2) else {
    return false
  }
  self.coincide(s, t2) && self.coincide(s2, t)
}

///|
/// Screen points of a chord's exact curve: 16 pieces, one for lines and polylines.
fn Search::finer_points(self : Search, k : Int32) -> Array[Pair] {
  if self.finer.get(k) is Some(points) {
    return points
  }
  let s = self.chords[k]
  let t = self.tracks[s.track]
  let a = t.samples[s.i]
  let b = t.samples[s.i + 1]
  let p = self.ctx.scene[t.placement]
  let n = if t.curve is (Line(..) | Polyline(_)) { 1 } else { 16 }
  let points = Array::makei(n + 1, j => {
    let x = a.0 + (b.0 - a.0) * j.to_double() / n.to_double()
    self.ctx.view.screen(p.apply(t.curve.at(x)))
  })
  self.finer[k] = points
  points
}

///|
/// Finds where chords `i` and `j`, both in cell (`x`, `y`), meet.
fn Search::test_pair(
  self : Search,
  i : Int32,
  j : Int32,
  x : Int32,
  y : Int32,
) -> Unit {
  let s = self.chords[i]
  let t = self.chords[j]
  // A pair sharing several cells is intersected in the first of them only.
  if @cmp.maximum(s.cells.0, t.cells.0) != x ||
    @cmp.maximum(s.cells.1, t.cells.1) != y {
    return
  }
  if s.track == t.track {
    if (s.i - t.i).abs() <= 1 {
      return
    }
  } else if self.group[s.track] == self.group[t.track] {
    return
  }
  let tol = self.tol
  let reach = s.sag + t.sag + tol
  let margin = reach + tol + 1.0e-12 * self.ctx.scale
  if s.hi.0 + margin < t.lo.0 ||
    t.hi.0 + margin < s.lo.0 ||
    s.hi.1 + margin < t.lo.1 ||
    t.hi.1 + margin < s.lo.1 {
    return
  }
  // Chords of two curves that lie on each other end to end cross only within that rounding, everywhere
  // and nowhere in particular.
  let curved = s.track != t.track && s.sag + t.sag > 0.0
  if curved && self.coincide(s, t) {
    return
  }
  let hits = seg_hits(s.a, s.b, t.a, t.b, tol, s.straight && t.straight)
  if hits.is_empty() &&
    s.sag + t.sag > 0.0 &&
    seg_gap(s.a, s.b, t.a, t.b) <= reach {
    // The chords miss but the curves may not: two crossings close together can lie within one chord's
    // sag. Finer pieces of the exact curves are intersected.
    let sub_margin = 2.0 * tol + 1.0e-12 * self.ctx.scale
    let ps = self.finer_points(i)
    let pt = self.finer_points(j)
    let ns = (ps.length() - 1).to_double()
    let nt = (pt.length() - 1).to_double()
    for sx in 0..<(ps.length() - 1) {
      let a = ps[sx]
      let b = ps[sx + 1]
      let alo = (a.0.fmin(b.0), a.1.fmin(b.1))
      let ahi = (a.0.fmax(b.0), a.1.fmax(b.1))
      for sy in 0..<(pt.length() - 1) {
        let c = pt[sy]
        let d = pt[sy + 1]
        if ahi.0 + sub_margin < c.0.fmin(d.0) ||
          c.0.fmax(d.0) + sub_margin < alo.0 ||
          ahi.1 + sub_margin < c.1.fmin(d.1) ||
          c.1.fmax(d.1) + sub_margin < alo.1 {
          continue
        }
        for h in seg_hits(a, b, c, d, tol, false) {
          self.found.push({
            ta: s.track,
            ia: s.i,
            u: (sx.to_double() + h.0) / ns,
            tb: t.track,
            ib: t.i,
            v: (sy.to_double() + h.1) / nt,
          })
        }
      }
    }
  } else {
    for h in hits {
      if !(curved && self.shared_point(s, t, h)) {
        self.found.push({
          ta: s.track,
          ia: s.i,
          u: h.0,
          tb: t.track,
          ib: t.i,
          v: h.1,
        })
      }
    }
  }
}

///|
/// Tests the pairs of the chords of one cell, in the order of its list.
fn Search::cell_pairs(
  self : Search,
  cell : Array[Int32],
  x : Int32,
  y : Int32,
) -> Unit {
  let n = cell.length()
  if n <= CROWDED {
    for k in 0..<n {
      for l in (k + 1)..<n {
        self.test_pair(cell[k], cell[l], x, y)
      }
    }
    return
  }
  // A crowded cell: only chords whose boxes, grown by their sags and the tolerance, share a stretch across
  // are tested; the others are farther apart than any meeting reaches.
  let grow = (c : Chord) => c.sag + 2.0 * self.tol
  let order = cell.mapi((k, i) => {
    (k, self.chords[i].lo.0 - grow(self.chords[i]))
  })
  stable_sort(order, (a, b) => total_cmp(a.1, b.1))
  let partners : Array[Array[Int32]] = Array::makei(n, _ => [])
  for a in 0..<n {
    let k = order[a].0
    let ck = self.chords[cell[k]]
    let end = ck.hi.0 + grow(ck)
    for b = a + 1; b < n && order[b].1 <= end; b = b + 1 {
      let l = order[b].0
      let cl = self.chords[cell[l]]
      let g = grow(ck) + grow(cl)
      if ck.hi.1 + g < cl.lo.1 || cl.hi.1 + g < ck.lo.1 {
        continue
      }
      partners[@cmp.minimum(k, l)].push(@cmp.maximum(k, l))
    }
  }
  for k, list in partners {
    list.sort()
    for l in list {
      self.test_pair(cell[k], cell[l], x, y)
    }
  }
}

///|
/// Curves that lie on each other from end to end, chord for chord (one part placed behind itself, a plate's
/// top and bottom outlines seen from above): they cross nowhere in particular. Per track the first track of
/// its group.
fn lying_together(
  tracks : Array[Track],
  chords : Array[Chord],
  first : Array[Int32],
  scale : Double,
) -> Array[Int32] {
  let near = 0.5e-9 * scale
  let quantum = 1.0e-6 * scale.fmax(1.0e-300)
  let cell_of = (p : Pair) => {
    "\{(p.0 / quantum).round().to_int64()},\{(p.1 / quantum).round().to_int64()}"
  }
  let group = Array::makei(tracks.length(), i => i)
  let firsts : Map[String, Array[Int32]] = Map([])
  let count = (ti : Int32) => {
    (if ti + 1 < first.length() { first[ti + 1] } else { chords.length() }) -
    first[ti]
  }
  for ti, t in tracks {
    let n = count(ti)
    if n == 0 {
      continue
    }
    let own = chords[first[ti]:first[ti] + n]
    let line = n == 1 && t.curve is Line(..)
    if !(line || own.all(c => c.sag > 0.0)) {
      continue
    }
    let key = "\{n} \{cell_of(own[0].a)} \{cell_of(own[n / 2].a)} \{cell_of(own[n - 1].b)}"
    let list = firsts.get_or_init(key, () => [])
    let same = list
      .iter()
      .find_first(r => {
        let other = chords[first[r]:first[r] + n]
        for i in 0..<n {
          let s = other[i]
          let c = own[i]
          if !(@det.hypot(s.a.0 - c.a.0, s.a.1 - c.a.1) <= near &&
            @det.hypot(s.b.0 - c.b.0, s.b.1 - c.b.1) <= near) {
            return false
          }
        }
        true
      })
    match same {
      Some(r) => group[ti] = r
      None => list.push(ti)
    }
  }
  group
}

///|
/// Finds where projected tracks cross or touch and records the split parameters on both. Says how many
/// crossings it found.
fn crossings(tracks : Array[Track], ctx : Ctx) -> Int32 raise HlrError {
  let chords : Array[Chord] = []
  let first = []
  let all = Box2::empty()
  for ti, t in tracks {
    first.push(chords.length())
    let straight = t.curve is Line(..)
    for i in 0..<(t.samples.length() - 1) {
      let a = t.samples[i].1
      let b = t.samples[i + 1].1
      let lo = (a.0.fmin(b.0), a.1.fmin(b.1))
      let hi = (a.0.fmax(b.0), a.1.fmax(b.1))
      all.add(lo)
      all.add(hi)
      chords.push({
        track: ti,
        i,
        a,
        b,
        lo,
        hi,
        sag: t.sags[i],
        straight,
        cells: (0, 0, 0, 0),
      })
    }
  }
  if chords.is_empty() {
    return 0
  }
  let n = grid_side(chords.length(), 512)
  let grid = Grid2::new(all, n, 1.0e-12)
  let mut entries = 0L
  for si, s in chords {
    let g = s.sag + 1.0e-9 * ctx.scale
    let a = grid.cell_of((s.lo.0 - g, s.lo.1 - g))
    let b = grid.cell_of((s.hi.0 + g, s.hi.1 + g))
    entries += (b.0 - a.0 + 1).to_int64() * (b.1 - a.1 + 1).to_int64()
    if entries > 50_000_000L {
      raise Budget("crossing grid")
    }
    s.cells = (a.0, a.1, b.0, b.1)
    for y in a.1..<=b.1 {
      for x in a.0..<=b.0 {
        grid.buckets[y * n + x].push(si)
      }
    }
  }
  let search : Search = {
    ctx,
    tracks,
    chords,
    first,
    group: lying_together(tracks, chords, first, ctx.scale),
    tol: 1.0e-9 * ctx.scale,
    finer: Map([]),
    found: [],
  }
  for y in 0..<n {
    for x in 0..<n {
      let cell = grid.buckets[y * n + x]
      if cell.length() > 1 {
        search.cell_pairs(cell, x, y)
      }
      if search.found.length() > 50_000_000 {
        raise Budget("crossing")
      }
    }
  }
  let kept = search.outermost()
  for c in kept {
    let (pa, pb) = refine(
      tracks[c.ta],
      sample_param(tracks[c.ta], c.ia, c.u),
      tracks[c.tb],
      sample_param(tracks[c.tb], c.ib, c.v),
      ctx,
    )
    tracks[c.ta].splits.push(pa)
    tracks[c.tb].splits.push(pb)
  }
  kept.length()
}

///|
/// The crossings found, but for pairs of curves that nearly coincide on the screen (two fitted copies of
/// one intersection, say): they cross each other again and again within their tolerance, and visibility
/// changes only where the coincidence starts or ends, so such a pair keeps only its outermost crossings.
fn Search::outermost(self : Search) -> Array[Crossing] {
  let pairs : Map[(Int32, Int32), Array[Crossing]] = Map([])
  for c in self.found {
    let key = if c.ta <= c.tb { (c.ta, c.tb) } else { (c.tb, c.ta) }
    pairs.get_or_init(key, () => []).push(c)
  }
  let most = self.tracks.map(t => t.sags.fold(init=0.0, (m, v) => m.fmax(v)))
  let kept = []
  for _, list in pairs {
    if list.length() > 8 {
      stable_sort(list, (a, b) => {
        total_cmp(a.ia.to_double() + a.u, b.ia.to_double() + b.u)
      })
      if self.together(
          list,
          4.0 * (most[list[0].ta] + most[list[0].tb]) + self.tol,
        ) {
        kept.push(list[0])
        kept.push(list[list.length() - 1])
        continue
      }
    }
    kept.append(list)
  }
  kept
}

///|
/// Whether two curves stay within `reach` of each other between every pair of consecutive crossings: one
/// curve seen twice, not one that weaves across another.
fn Search::together(
  self : Search,
  list : Array[Crossing],
  reach : Double,
) -> Bool {
  for i in 1..<list.length() {
    let x = list[i - 1]
    let y = list[i]
    let ta = self.tracks[x.ta]
    let tb = self.tracks[x.tb]
    let mid = 0.5 *
      (sample_param(ta, x.ia, x.u) + sample_param(self.tracks[y.ta], y.ia, y.u))
    let q = self.ctx.view.screen(
      self.ctx.scene[ta.placement].apply(ta.curve.at(mid)),
    )
    // Only the other curve's chords between its two crossings, and one either side.
    let j0 = @cmp.maximum(@cmp.minimum(x.ib, y.ib) - 1, 0)
    let j1 = @cmp.minimum(@cmp.maximum(x.ib, y.ib) + 2, tb.samples.length())
    let mut near = false
    for j in (j0 + 1)..<j1 {
      if point_segment(q, tb.samples[j - 1].1, tb.samples[j].1) <= reach {
        near = true
        break
      }
    }
    if !near {
      return false
    }
  }
  true
}

///|
/// The parameter a fraction `f` along chord `i` of a track.
fn sample_param(t : Track, i : Int32, f : Double) -> Double {
  match (t.samples.get(i), t.samples.get(i + 1)) {
    (Some(a), Some(b)) => a.0 + (b.0 - a.0) * f
    _ => t.range.0
  }
}

///|
/// Newton refinement of a crossing on the exact projected curves; keeps the linear estimate when the curves
/// are tangent or the iteration leaves the curves' ranges.
fn refine(a : Track, sa : Double, b : Track, sb : Double, ctx : Ctx) -> Pair {
  if a.curve is Polyline(_) || b.curve is Polyline(_) {
    return (sa, sb)
  }
  let pa = ctx.scene[a.placement]
  let pb = ctx.scene[b.placement]
  let screen = (t : Track, p : Placement, s : Double) => {
    ctx.view.screen(p.apply(t.curve.at(s)))
  }
  let slope = (t : Track, p : Placement, s : Double) => {
    ctx.view.screen(p.apply(t.curve.d1(s)) - p.translation)
  }
  let mut s = sa
  let mut t = sb
  for _ in 0..<30 {
    let p = screen(a, pa, s)
    let q = screen(b, pb, t)
    let f = (p.0 - q.0, p.1 - q.1)
    let ja = slope(a, pa, s)
    let jb = slope(b, pb, t)
    // [ja, -jb] [ds, dt]ᵀ = -f
    let det = ja.0 * -jb.1 - -jb.0 * ja.1
    if det.abs() <=
      1.0e-14 *
      (1.0 + ja.0.abs() + ja.1.abs()) *
      (1.0 + jb.0.abs() + jb.1.abs()) {
      return (sa, sb)
    }
    let ds = (-f.0 * -jb.1 - -jb.0 * -f.1) / det
    let dt = (ja.0 * -f.1 - -f.0 * ja.1) / det
    s += ds
    t += dt
    if ds.abs() + dt.abs() <= 1.0e-15 * (1.0 + s.abs() + t.abs()) {
      break
    }
  }
  let ok = (x : Double, r : Pair) => {
    let slack = 1.0e-12 * (r.1 - r.0)
    finite(x) && x >= r.0 - slack && x <= r.1 + slack
  }
  let close = (s - sa).abs() <= 0.5 * (a.range.1 - a.range.0) &&
    (t - sb).abs() <= 0.5 * (b.range.1 - b.range.0)
  if ok(s, a.range) && ok(t, b.range) && close {
    (clamp_to(s, a.range.0, a.range.1), clamp_to(t, b.range.0, b.range.1))
  } else {
    (sa, sb)
  }
}

///|
/// Cuts each edge at the ends of the silhouettes of its own faces that lie on it: there the face turns from
/// facing the eye to facing away along the edge, and the edge's visibility can change where nothing crosses
/// it.
fn contact_splits(tracks : Array[Track], ctx : Ctx) -> Unit {
  let tol = 1.0e-7 + 1.0e-9 * ctx.scale
  let edges_of : Map[Int32, Array[Int32]] = Map([])
  for ei, edge in tracks {
    if edge.source is Edge(..) {
      edges_of.get_or_init(edge.placement, () => []).push(ei)
    }
  }
  for sil in tracks {
    guard sil.source is Silhouette(..) else { continue }
    guard edges_of.get(sil.placement) is Some(edges) else { continue }
    let place = ctx.scene[sil.placement]
    let ends = [sil.curve.at(sil.range.0), sil.curve.at(sil.range.1)]
    for ei in edges {
      let edge = tracks[ei]
      if !edge.own.any(f => sil.own.contains(f)) {
        continue
      }
      // An end outside the edge's screen box, grown by its chords' sag, is not on the edge.
      let sag = edge.sags.fold(init=0.0, (m, v) => m.fmax(v)) + tol
      let own = Box2::empty()
      for s in edge.samples {
        own.add(s.1)
      }
      for p in ends {
        let (x, y) = ctx.view.screen(place.apply(p))
        if !(x >= own.lo.0 - sag &&
          x <= own.hi.0 + sag &&
          y >= own.lo.1 - sag &&
          y <= own.hi.1 + sag) {
          continue
        }
        if nearest_param(edge.curve, edge.range, p, tol) is Some(t) {
          // A cut at the edge's own end changes nothing.
          let span = edge.range.1 - edge.range.0
          if t > edge.range.0 + 1.0e-12 * span &&
            t < edge.range.1 - 1.0e-12 * span {
            edge.splits.push(t)
          }
        }
      }
    }
  }
}

///|
/// The parameter in `range` of `c`'s point nearest `p`, where that point is within `tol` of it: the best of
/// 64 samples, then golden-section search on the distance between its neighbours.
fn nearest_param(c : C3, range : Pair, p : Vec3, tol : Double) -> Double? {
  let (a, b) = range
  if !(finite(a) && finite(b) && b > a) {
    return None
  }
  let at = (i : Int32) => a + (b - a) * i.to_double() / 64.0
  let dist = (t : Double) => c.at(t).dist(p)
  let mut best = 0
  let mut least = dist(at(0))
  for i in 1..<=64 {
    let d = dist(at(i))
    if total_cmp(d, least) < 0 {
      best = i
      least = d
    }
  }
  let mut lo = at(@cmp.maximum(best - 1, 0))
  let mut hi = at(@cmp.minimum(best + 1, 64))
  let g = 0.5 * ((5.0 : Double).sqrt() - 1.0)
  for _ in 0..<80 {
    let m1 = hi - g * (hi - lo)
    let m2 = lo + g * (hi - lo)
    if dist(m1) <= dist(m2) {
      hi = m2
    } else {
      lo = m1
    }
  }
  let t = 0.5 * (lo + hi)
  if dist(t) <= tol {
    Some(t)
  } else {
    None
  }
}
