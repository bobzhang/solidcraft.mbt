// `crates/sketch/src/profiles.rs`: joining regions that touch along shared boundaries
// (`merge_regions`, `with_slivers_between`).

///|
/// Whether `a` and `b` represent the same shared boundary segment: their endpoints meet within
/// `end_tol`, while their carriers (line or circle) stay within `carrier_tol` so parallel walls
/// of a narrow gap or sliver (> `carrier_tol` apart) are never falsely cancelled against each
/// other.
fn same_seg(
  a : @values.Seg2,
  b : @values.Seg2,
  end_tol : Double,
  carrier_tol : Double,
) -> Bool {
  let on_line = (p : @values.Vec2, q : @values.Vec2, pt : @values.Vec2) => {
    let u = q - p
    let len = u.len()
    len <= 1.0e-12 || (pt - p).cross(u).abs() <= carrier_tol * len
  }
  match (a, b) {
    (Line(a=p, b=q), Line(a=r, b=s)) =>
      p.dist(r) <= end_tol &&
      q.dist(s) <= end_tol &&
      (
        end_tol <= carrier_tol ||
        (
          on_line(p, q, r) &&
          on_line(p, q, s) &&
          on_line(r, s, p) &&
          on_line(r, s, q)
        )
      )
    (Arc(center=c1, radius=r1, ..), Arc(center=c2, radius=r2, ..)) =>
      c1.dist(c2) <= carrier_tol &&
      (r1 - r2).abs() <= carrier_tol &&
      a.start().dist(b.start()) <= end_tol &&
      a.end().dist(b.end()) <= end_tol &&
      a.mid().dist(b.mid()) <= end_tol
    // Free-form segments (text outlines, ellipses, splines): the same curve when they run
    // through the same points.
    (Line(..) | Arc(..), _) | (_, Line(..) | Arc(..)) => false
    _ =>
      [0.0, 0.25, 0.5, 0.75, 1.0].all(t => {
        a.point_at(t).dist(b.point_at(t)) <= end_tol
      })
  }
}

///|
/// A closed loop's segments with each run that `joins` says continue one another made one line.
fn rejoined(
  segs : Array[@values.Seg2],
  joins : (@values.Seg2, @values.Seg2) -> Bool,
) -> Array[@values.Seg2] {
  let n = segs.length()
  let join = (i : Int32) => joins(segs[(i + n - 1) % n], segs[i])
  // Start where a run starts; a loop that is all one run (it can't close) stays as it is.
  let mut k = -1
  for i in 0..<n {
    if !join(i) {
      k = i
      break
    }
  }
  if k < 0 {
    return segs
  }
  let out : Array[@values.Seg2] = []
  for j in 0..<n {
    let i = (k + j) % n
    let s = segs[i]
    if j > 0 && join(i) && out is [.., Line(a~, ..)] {
      out[out.length() - 1] = Line(a~, b=s.end())
      continue
    }
    out.push(s)
  }
  out
}

///|
/// An area of a kept region, in the order of `f64::total_cmp`.
priv struct AreaKey {
  area : Double
  index : Int32
}

///|
impl Eq for AreaKey with fn equal(self, o) {
  total_cmp(self.area, o.area) == 0 && self.index == o.index
}

///|
impl Compare for AreaKey with fn compare(self, o) {
  let c = total_cmp(self.area, o.area)
  if c != 0 {
    c
  } else {
    self.index.compare(o.index)
  }
}

///|
/// Beyond this many regions, `without_repeats` keeps them as they are.
const MAX_COMPARED : Int32 = 5000

///|
/// `regions` with each region that repeats an earlier one (the same boundary within a small
/// tolerance) left out.
fn without_repeats(regions : Array[@values.Region2]) -> Array[@values.Region2] {
  if regions.length() < 2 || regions.length() > MAX_COMPARED {
    return regions.copy()
  }
  let keys = regions.map(r => {
    (r.outer.signed_area().abs(), r.outer.centroid(), perimeter(r.outer.segs))
  })
  let kept = []
  let by_area : @sorted_set.SortedSet[AreaKey] = @sorted_set.SortedSet([])
  let non_finite = []
  for i, r in regions {
    let (area, centroid, size) = keys[i]
    let tol = 1.0e-7 * (1.0 + size)
    let area_tol = tol * (1.0 + size)
    let matches = (k : Int32) => {
      let (a, c, _) = keys[k]
      (a - area).abs() <= area_tol &&
      c.dist(centroid) <= tol &&
      same_region(r, regions[k], tol)
    }
    let pad = area_tol + 4.0 * 2.220446049250313e-16 * (area + area_tol)
    let lo = area - pad
    let hi = area + pad
    let repeat = if [area, tol, area_tol, lo, hi].all(is_finite) && lo <= hi {
      by_area
      .range(low={ area: lo, index: 0, }, high={
        area: hi,
        index: regions.length(),
      })
      .any(k => matches(k.index)) ||
      non_finite.any(matches)
    } else {
      kept.any(matches)
    }
    if !repeat {
      kept.push(i)
      if is_finite(area) {
        by_area.insert({ area, index: i, })
      } else {
        non_finite.push(i)
      }
    }
  }
  kept.map(i => regions[i])
}

///|
/// `s` starting at `p`, a point within a corner's tolerance of its start, its end kept: a line
/// from `p`, an arc from `p`'s angle about its centre, a free-form segment from `p` as its first
/// control point.
fn started_at(s : @values.Seg2, p : @values.Vec2) -> @values.Seg2 {
  match s {
    Line(b~, ..) => Line(a=p, b~)
    Arc(center~, radius~, start~, sweep~) => {
      let turn = rem_euclid((p - center).angle() - start + PI, TAU) - PI
      Arc(center~, radius~, start=start + turn, sweep=sweep - turn)
    }
    Cubic(p1~, p2~, p3~, ..) => Cubic(p0=p, p1~, p2~, p3~)
    Conic(apex~, b~, w~, ..) => Conic(a=p, apex~, b~, w~)
    Bezier([_, .. rest]) => Bezier([p, ..rest])
    Bezier(_) => s
  }
}

///|
/// A boundary segment of the regions being merged, with its region on its left.
priv struct Side {
  seg : @values.Seg2
  /// Its source loop, so opposite sides of a single narrow loop (e.g. a sliver no wider than
  /// `ENDPOINT_JOIN_TOL`) never cancel against each other.
  source : Int32
  mut alive : Bool
}

///|
/// Cancel exact opposite segment pairs in place, returning whether any pair was cancelled.
/// Pass 1 matches exact opposite segments within `MERGE_TOL` first (including zero-width slits
/// within a single loop, e.g. a ring cut by a radial seam, while leaving slivers wider than
/// `MERGE_TOL` intact); Pass 2 catches tangent-touch splits between distinct loops up to `tol`
/// on the same carrier (#12612).
fn cancel_opposite_pairs(sides : Array[Side], tol : Double) -> Bool {
  let mut shared = false
  for pass in [(MERGE_TOL, false), (tol, true)] {
    let (end_tol, distinct_loops_only) = pass
    let end_grid = PointGrid::new(end_tol)
    for j, s in sides {
      if s.alive {
        end_grid.insert(s.seg.end(), j)
      }
    }
    for i, a in sides {
      if !a.alive {
        continue
      }
      let mut best = -1
      end_grid.for_each_near(a.seg.start(), j => {
        if j <= i || (best >= 0 && j >= best) {
          return
        }
        let b = sides[j]
        if b.alive &&
          (!distinct_loops_only || a.source != b.source) &&
          same_seg(a.seg, b.seg.reversed(), end_tol, MERGE_TOL) {
          best = j
        }
      })
      if best >= 0 {
        a.alive = false
        sides[best].alive = false
        shared = true
      }
    }
  }
  shared
}

///|
/// Whether two free-form overlap sub-segments stay within `carrier_tol` across their interior.
/// Identical-control-point cubics pass directly via the Bézier convex-hull bound; general pairs
/// (including higher-degree Béziers or reparametrised conics) are checked along both
/// chord-bounded polylines so a gap between fixed sample parameters cannot slip through.
fn freeform_on_carrier(
  sub_a : @values.Seg2,
  sub_b : @values.Seg2,
  end_tol : Double,
  carrier_tol : Double,
) -> Bool {
  if (sub_a, sub_b)
    is (Cubic(p0=a0, p1=a1, p2=a2, p3=a3), Cubic(p0=b0, p1=b1, p2=b2, p3=b3)) &&
    a0.dist(b0) <= carrier_tol &&
    a1.dist(b1) <= carrier_tol &&
    a2.dist(b2) <= carrier_tol &&
    a3.dist(b3) <= carrier_tol {
    return true
  }
  let covers = (src : @values.Seg2, dst : @values.Seg2) => {
    let mut pts = src.polyline(carrier_tol * 0.25)
    if pts.length() < 17 {
      pts = Array::makei(17, i => src.point_at(i.to_double() / 16.0))
    }
    let s0 = src.start()
    let s1 = src.end()
    pts.all(p => {
      let d = dst.point_at(dst.closest_param(p)).dist(p)
      if p.dist(s0) <= end_tol || p.dist(s1) <= end_tol {
        d <= end_tol
      } else {
        d <= carrier_tol
      }
    })
  }
  covers(sub_a, sub_b) && covers(sub_b, sub_a)
}

///|
/// Where one end of an overlap of `a` and `br` lies: its parameters on both, and which of the
/// two it splits. `at_end` for the end of both, else their start.
fn overlap_end(
  a : @values.Seg2,
  br : @values.Seg2,
  at_end : Bool,
  end_tol : Double,
) -> (Double, Double, Bool, Bool)? {
  let (pa, pb, own) = if at_end {
    (a.end(), br.end(), 1.0)
  } else {
    (a.start(), br.start(), 0.0)
  }
  let within = (t : Double) => t > 1.0e-9 && t < 1.0 - 1.0e-9
  let ta = a.closest_param(pb)
  let tb = br.closest_param(pa)
  if pb.dist(pa) <= end_tol {
    Some((own, own, false, false))
  } else if within(ta) && a.point_at(ta).dist(pb) <= end_tol {
    Some((ta, own, true, false))
  } else if within(tb) && br.point_at(tb).dist(pa) <= end_tol {
    Some((own, tb, false, true))
  } else {
    None
  }
}

///|
/// Interior split parameters on `a` and `b` where `a` and `b.reversed()` partially overlap along
/// the same carrier (#25609: e.g. one region spans an unbroken spline segment while an adjacent
/// region stops at a crossing inside that segment).
fn partial_overlap(
  a : @values.Seg2,
  b : @values.Seg2,
  end_tol : Double,
  carrier_tol : Double,
) -> (Array[Double], Array[Double])? {
  let same_family = match (a, b) {
    (Line(..), Line(..)) | (Arc(..), Arc(..)) => true
    (Line(..) | Arc(..), _) | (_, Line(..) | Arc(..)) => false
    _ => true
  }
  if !same_family {
    return None
  }
  let br = b.reversed()
  guard overlap_end(a, br, false, end_tol)
    is Some((a_lo, b_lo, split_a_lo, split_b_lo)) &&
    overlap_end(a, br, true, end_tol)
    is Some((a_hi, b_hi, split_a_hi, split_b_hi)) else {
    return None
  }
  if !(split_a_lo || split_a_hi || split_b_lo || split_b_hi) ||
    a_hi <= a_lo + 1.0e-9 ||
    b_hi <= b_lo + 1.0e-9 {
    return None
  }
  let sub_a = exact_part(a, a_lo, a_hi)
  let sub_b = exact_part(br, b_lo, b_hi)
  if sub_a.length() <= end_tol || sub_b.length() <= end_tol {
    return None
  }
  if !same_seg(sub_a, sub_b, end_tol, carrier_tol) {
    return None
  }
  // For free-form curves, verify the full interior stays within `carrier_tol` so parallel walls
  // or a gap between fixed sample parameters (> MERGE_TOL apart) never falsely split and cancel.
  if !(a is (Line(..) | Arc(..))) &&
    !freeform_on_carrier(sub_a, sub_b, end_tol, carrier_tol) {
    return None
  }
  let sa = []
  if split_a_lo {
    sa.push(a_lo)
  }
  if split_a_hi {
    sa.push(a_hi)
  }
  let sb = []
  let split_b = (p : @values.Vec2) => {
    let t = b.closest_param(p)
    if t > 1.0e-9 && t < 1.0 - 1.0e-9 {
      sb.push(t)
    }
  }
  if split_b_lo {
    split_b(a.start())
  }
  if split_b_hi {
    split_b(a.end())
  }
  if sa.is_empty() && sb.is_empty() {
    None
  } else {
    Some((sa, sb))
  }
}

///|
/// Splits alive segments from distinct loops wherever one partially overlaps the reverse of
/// another along the same curve, so a follow-up `cancel_opposite_pairs` cancels the shared
/// stretch and leaves the non-overlapping remainder intact (#25609). `None` when nothing was
/// split.
fn split_partial_overlaps(sides : Array[Side], tol : Double) -> Array[Side]? {
  let alive = sides.filter(s => s.alive)
  guard alive is [first, ..] && alive.any(s => s.source != first.source) else {
    return None
  }
  // Every partially overlapping pair has at least one endpoint of one segment inside the
  // bounding box of the other. Sweep sorted endpoints by x to avoid O(S^2) scans.
  let endpoints : Array[(@values.Vec2, Int32)] = []
  for i, s in sides {
    if s.alive {
      for p in [s.seg.start(), s.seg.end()] {
        if p.is_finite() {
          endpoints.push((p, i))
        }
      }
    }
  }
  stable_sort(endpoints, (a, b) => total_cmp(a.0.x, b.0.x))
  let checked : @hashset.HashSet[(Int32, Int32)] = @hashset.HashSet([])
  let splits : Map[Int32, Array[Double]] = Map([])
  for i, s in sides {
    if !s.alive {
      continue
    }
    let bbox = s.seg.bounds().inflated(tol)
    if !is_finite(bbox.min.x) || !is_finite(bbox.max.x) {
      continue
    }
    for
      at in partition_point(endpoints, e => e.0.x < bbox.min.x)..<endpoints.length() {
      let (e, j) = endpoints[at]
      if e.x > bbox.max.x {
        break
      }
      let other = sides[j]
      if e.y < bbox.min.y || e.y > bbox.max.y || other.source == s.source {
        continue
      }
      let pair = ordered(i, j)
      if checked.contains(pair) {
        continue
      }
      checked.insert(pair)
      if partial_overlap(s.seg, other.seg, tol, MERGE_TOL) is Some((sa, sb)) {
        for t in sa {
          splits.add_to(i, t)
        }
        for t in sb {
          splits.add_to(j, t)
        }
      }
    }
  }
  if splits.is_empty() {
    return None
  }
  let mut did_split = false
  let mut projected = sides.length()
  let out : Array[Side] = []
  for i, s in sides {
    guard s.alive && splits.get(i) is Some(ts) else {
      out.push(s)
      continue
    }
    let seg = s.seg
    let cuts = split_params(seg, ts)
    if cuts.length() <= 2 {
      out.push(s)
      continue
    }
    if projected + cuts.length() - 2 > MAX_PROFILE_EDGES {
      return None
    }
    projected += cuts.length() - 2
    did_split = true
    for k in 1..<cuts.length() {
      out.push({
        seg: exact_part(seg, cuts[k - 1], cuts[k]),
        source: s.source,
        alive: true,
      })
    }
  }
  if did_split {
    Some(out)
  } else {
    None
  }
}

///|
/// The parameters `ts` in order between 0 and 1, without those that would leave a piece no
/// longer than `MERGE_TOL`.
fn split_params(seg : @values.Seg2, ts : Array[Double]) -> Array[Double] {
  stable_sort(ts, total_cmp)
  let cuts = [0.0]
  let mut prev = 0.0
  for t in ts {
    if t > prev + 1.0e-9 &&
      t < 1.0 - 1.0e-9 &&
      seg.point_at(t).dist(seg.point_at(prev)) > MERGE_TOL {
      cuts.push(t)
      prev = t
    }
  }
  if prev < 1.0 - 1.0e-9 &&
    seg.point_at(1.0).dist(seg.point_at(prev)) > MERGE_TOL {
    cuts.push(1.0)
  } else {
    cuts[cuts.length() - 1] = 1.0
  }
  cuts
}

///|
/// Union of regions that touch along shared boundary segments (one extrude of several adjacent
/// profiles makes one body). Disjoint regions stay separate.
pub fn merge_regions(
  regions : Array[@values.Region2],
) -> Array[@values.Region2] {
  // A region drawn again on top of another is one region (#5543): a circle drawn twice at one
  // place is two profiles, and extruded as two coincident tools a cut through a grid of holes
  // with four such circles retried with the tool nudged and took fifty times as long.
  let regions = without_repeats(regions)
  // Curve ends this close are one corner of a profile, so two regions' copies of a boundary
  // whose corners are that close are one shared boundary: a tangent touch splits into two
  // corners a few hundredths of a micron apart, each region taking its own (#12612).
  let tol = ENDPOINT_JOIN_TOL
  let mut sides : Array[Side] = []
  let mut source = 0
  let add = (l : @values.Loop2) => {
    for seg in l.segs {
      sides.push({ seg, source, alive: true, })
    }
    source += 1
  }
  for r in regions {
    add(r.outer.ccw())
    for h in r.holes {
      add(h.ccw().reversed())
    }
  }
  if sides.length() > MAX_PROFILE_EDGES {
    return regions
  }
  // Drop pairs that run against each other (shared boundaries and exact slits), splitting any
  // partially overlapping opposite segments between distinct loops first when needed (#25609).
  let mut shared = cancel_opposite_pairs(sides, tol)
  if split_partial_overlaps(sides, tol) is Some(parts) {
    sides = parts
    shared = cancel_opposite_pairs(sides, tol) || shared
  }
  if !shared {
    return regions
  }
  let loops = chained_loops(sides, tol)
  let out : Array[@values.Region2] = []
  let outers : Array[(Double, @geom.Ring[@values.Vec2], @geom.Aabb2)] = []
  let holes = []
  for l in loops {
    let area = l.signed_area()
    if area > 0.0 {
      out.push({ outer: l, holes: [], })
      let poly = l.polyline(CONTAINS_TOL)
      outers.push((area, poly, hull(poly.items)))
    } else if area < 0.0 {
      holes.push(l)
    }
  }
  for h in holes {
    guard h.segs is [first, ..] else { continue }
    let probe = first.mid()
    // Innermost containing outer loop.
    let mut best = -1
    for k, o in outers {
      if o.2.contains(probe) &&
        (best < 0 || total_cmp(o.0, outers[best].0) < 0) &&
        o.1.contains(probe) {
        best = k
      }
    }
    if best >= 0 {
      out[best].holes.push(h)
    }
  }
  if out.is_empty() {
    regions
  } else {
    out
  }
}

///|
/// The loops the alive sides make, preferring exact-corner continuations before bridging up to
/// `tol` and taking the sharpest left turn where several continue at the same corner.
fn chained_loops(sides : Array[Side], tol : Double) -> Array[@values.Loop2] {
  // Where the shared boundaries ended, the outline is left split in two: the lines on either
  // side are one edge again (else they make split faces and vertices that booleans trip on).
  let ends = []
  let rest = []
  for s in sides {
    if s.alive {
      rest.push(s.seg)
    } else {
      ends.push(s.seg.start())
      ends.push(s.seg.end())
    }
  }
  let ends_grid = PointGrid::new(tol)
  for k, e in ends {
    ends_grid.insert(e, k)
  }
  let rejoin = (s : @values.Seg2, t : @values.Seg2) => {
    guard (s, t) is (Line(a~, b~), Line(a=b2, b=c)) else { return false }
    b.dist(b2) <= MERGE_TOL &&
    ends_grid.any_near(b, k => ends[k].dist(b) <= tol) &&
    (b - a).normalized() is Some(u) &&
    (c - b).normalized() is Some(v) &&
    u.dot(v) > 1.0 - 1.0e-12
  }
  let start_grid = PointGrid::new(tol)
  for k, s in rest {
    start_grid.insert(s.start(), k)
  }
  let used = Array::make(rest.length(), false)
  let loops = []
  for start in 0..<rest.length() {
    if used[start] {
      continue
    }
    let lp : Array[@values.Seg2] = []
    let mut cur = start
    // Where the segment taken last ends: the next starts there, so each corner closes exactly
    // where two regions' corners were apart.
    let mut corner : @values.Vec2? = None
    while true {
      used[cur] = true
      let seg = match corner {
        Some(p) => started_at(rest[cur], p)
        None => rest[cur]
      }
      lp.push(seg)
      let end = seg.end()
      let close_dist = end.dist(rest[start].start())
      let nearby = []
      let mut best_next_dist = @double.infinity
      start_grid.for_each_near(end, k => {
        if !used[k] {
          let dist = rest[k].start().dist(end)
          if dist <= tol {
            best_next_dist = best_next_dist.fmin(dist)
            nearby.push((k, dist))
          }
        }
      })
      if close_dist <= tol &&
        lp.length() > 1 &&
        (close_dist <= MERGE_TOL || close_dist <= best_next_dist + MERGE_TOL) {
        lp[0] = started_at(lp[0], end)
        break
      }
      corner = Some(end)
      // The turn the profiles take (`first_turn`): where a piece leaves tangent to the way back
      // (a side touching a circle, solidcore#3448), its bend decides, not the round-off of the
      // tangents, which went round two regions touching there as one.
      let next_tol = (best_next_dist + MERGE_TOL).fmin(tol)
      nearby.sort_by((a, b) => a.0.compare(b.0))
      let leaving = nearby.filter_map(n => {
        if n.1 <= next_tol {
          Some((rest[n.0], n.0))
        } else {
          None
        }
      })
      guard first_turn(
          (-seg.end_tangent()).angle(),
          curvature(seg.reversed()),
          chord(seg),
          leaving,
        )
        is Some(next) else {
        break
      }
      cur = next
    }
    // A loop that encloses nothing (pieces running back over themselves, or a lone straight line
    // shorter than `tol`) is no boundary.
    if lp is [Line(..)] {
      continue
    }
    if lp is [f, ..] && lp is [.., l] && l.end().dist(f.start()) <= tol {
      let segs = rejoined(lp, rejoin)
      if area_about_start(segs).abs() > 1.0e-9 {
        loops.push(@values.Loop2::{ segs, })
      }
    }
  }
  loops
}

///|
/// How thin a region is a hairline sliver to `with_slivers_between`: 5 µm (sketch units are mm),
/// far below what a part can hold as a wall, far above the gaps profiles close by themselves.
const HAIRLINE_WIDTH : Double = 0.005

///|
/// The length of the regions' boundaries.
fn boundary(regions : Array[@values.Region2]) -> Double {
  let mut sum = 0.0
  for r in regions {
    let mut holes = 0.0
    for h in r.holes {
      holes += perimeter(h.segs)
    }
    sum += perimeter(r.outer.segs) + holes
  }
  sum
}

///|
/// `picked` with each region of `all` that is a hairline sliver lying along them added: one
/// thinner than `HAIRLINE_WIDTH` (twice its area over its boundary's length) that runs along the
/// picked regions for at least 40 % of its boundary. A circle and an arc drawn almost on it cut
/// the profiles beside them into halves with slivers a micron wide between; picked without the
/// slivers, an extrude leaves walls that thin, which the kernel cannot build (#11924). Regions
/// already picked are not added again.
pub fn with_slivers_between(
  all : Array[@values.Region2],
  picked : Array[@values.Region2],
) -> Array[@values.Region2] {
  let same = (a : @values.Region2, b : @values.Region2) => {
    let size = 1.0 + a.area().abs()
    (a.area() - b.area()).abs() <= 1.0e-9 * size &&
    a.centroid().dist(b.centroid()) <= 1.0e-9 * size
  }
  let base = boundary(merge_regions(picked))
  let out = picked.copy()
  for r in all {
    let own = boundary([r])
    if !(own > 0.0 && 2.0 * r.area() / own < HAIRLINE_WIDTH) ||
      picked.any(q => same(q, r)) {
      continue
    }
    // Merged in, the boundary loses twice what the sliver shares with the picked regions and
    // gains the rest of its own: shared >= 40 % of its own is a loss of at least -20 %.
    if base - boundary(merge_regions([..picked, r])) >= -0.2 * own {
      out.push(r)
    }
  }
  out
}
