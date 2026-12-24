// Ported from crates/kernel-solidcore/src/bridge.rs (`chain`, `chain_closes`), surfaces.rs
// (`edge_near`), crates/doc/src/eval.rs (`edge_path_segments`,
// `from_profile_on_closed_edge_path`, `closest_on_curve`, `from_profile_on_closed_path`) and
// solidcore-sweep/src/sweep/loft_rails/centerline.rs (`rail_through_middles`): the edges of a
// body as a path, and where a closed path begins.

///|
/// The point of a record curve at its parameter `t`; `None` where the record doesn't hold it.
fn record_point(c : @brep.Curve, t : Double) -> @values.Vec3? {
  let p = match c {
    Line(start~, end~) => start + (end - start).scale(t)
    Circle(frame~, radius~) =>
      frame.origin +
      frame.x_axis.scale(radius * @det.cos(t)) +
      frame.y_axis.scale(radius * @det.sin(t))
    Ellipse(frame~, radii~) =>
      frame.origin +
      frame.x_axis.scale(radii.0 * @det.cos(t)) +
      frame.y_axis.scale(radii.1 * @det.sin(t))
    Polyline(points~) => {
      let last = points.length() - 1
      if last < 1 {
        return None
      }
      let i = fmin(fmax(t.floor(), 0.0), (last - 1).to_double()).to_int()
      points[i] + (points[i + 1] - points[i]).scale(t - i.to_double())
    }
    Spline(knots~, points~) => {
      let points = points.map(p => h_at(p, 1.0))
      return spline_point(knots, points, t)
    }
    RationalSpline(knots~, homogeneous~) =>
      return spline_point(knots, homogeneous, t)
    SurfaceIntersection(..) => return None
  }
  if p.is_finite() {
    Some(p)
  } else {
    None
  }
}

///|
fn spline_point(
  knots : Array[Double],
  points : Array[@geom.HPoint],
  t : Double,
) -> @values.Vec3? {
  let degree = knots.length() - points.length() - 1
  if degree < 1 || points.length() <= degree {
    return None
  }
  let c : SectionCurve = { degree, knots, points, }
  let p = c.eval(t) catch { _ => return None }
  if p.is_finite() {
    Some(p)
  } else {
    None
  }
}

///|
/// A picked edge nearer another one than this is either's.
const PICK_TIE : Double = 1.0e-9

///|
/// The edge of `brep` nearest `p` by samples along each, within 5 % of the body's size.
fn edge_near(brep : @brep.Brep, p : @values.Vec3) -> Int32 raise LoftError {
  let mut best = (@double.infinity, -1)
  let mut second = @double.infinity
  let inf = @double.infinity
  // the box of the vertices, and that of the edges too
  let mut lo = v3(inf, inf, inf)
  let mut hi = v3(-inf, -inf, -inf)
  let add = (p : @values.Vec3) => {
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  for v in brep.vertices {
    add(v.point)
  }
  let size = distance(lo, hi)
  let size = if size.is_finite() && size > 0.0 { size } else { 1.0 }
  for i, e in brep.edges {
    let c = e.parameters()
    let (t0, t1) = e.interval
    let mut near = @double.infinity
    for k in 0..<=32 {
      guard record_point(c, t0 + (t1 - t0) * k.to_double() / 32.0) is Some(q) else {
        raise Unsupported("a path picked on a body with intersection edges")
      }
      add(q)
      near = fmin(near, distance(q, p))
    }
    if near < best.0 {
      second = best.0
      best = (near, i)
    } else {
      second = fmin(second, near)
    }
  }
  // The original's size is measured as the body is made: between these two.
  let most = distance(lo, hi) * 1.1
  if best.1 < 0 || !(best.0 <= fmax(most, size) * 0.05 + 1.0e-6) {
    raise Invalid("no edge near a picked point")
  }
  if best.0 > size * 0.05 + 1.0e-6 {
    raise Unsupported("a path picked just about too far from its edge")
  }
  if second - best.0 <= PICK_TIE {
    raise Unsupported("a path picked where two edges are as near")
  }
  best.1
}

///|
/// The edges of `brep` picked by points on them, end to end: each one's number and whether the
/// chain runs along it; and whether it closes.
fn picked_chain(
  brep : @brep.Brep,
  picks : Array[@values.Vec3],
) -> (Array[(Int32, Bool)], Bool) raise LoftError {
  if picks.is_empty() ||
    picks.length() > 10000 ||
    picks.iter().any(p => !p.is_finite()) {
    raise Invalid("pick 1 to 10000 points on the edges of a chain")
  }
  let pool : Array[Int32] = []
  for p in picks {
    let e = edge_near(brep, p)
    if !pool.contains(e) {
      pool.push(e)
    }
  }
  let ends = (e : Int32) => brep.edges[e].vertices
  let first = pool.remove(0)
  let chain = [(first, true)]
  let mut end = ends(first).1
  while pool.search_by(e => ends(e).0 == end || ends(e).1 == end) is Some(k) {
    let e = pool.remove(k)
    let (a, z) = ends(e)
    let forward = a == end
    end = if forward { z } else { a }
    chain.push((e, forward))
  }
  let mut start = ends(first).0
  while pool.search_by(e => ends(e).0 == start || ends(e).1 == start)
    is Some(k) {
    let e = pool.remove(k)
    let (a, z) = ends(e)
    let forward = z == start
    start = if forward { a } else { z }
    chain.insert(0, (e, forward))
  }
  if !pool.is_empty() {
    raise Invalid("the picked edges do not run on from one another")
  }
  (chain, start == end)
}

///|
/// The path along the edges of `brep` picked by the points `picks`, each edge as the curve it
/// is. An open one runs from its end nearest `start`, as the first picked edge does when `start`
/// isn't finite. A closed one begins where the plane `profile` crosses it nearest `start`, the
/// edge there split in two; without a profile at its point nearest `start`.
pub fn edge_path(
  brep : @brep.Brep,
  picks : Array[@values.Vec3],
  start : @values.Vec3,
  profile? : @values.Plane,
) -> Array[@geom.PathSpan] raise LoftError {
  let (chain, closed) = picked_chain(brep, picks)
  let groups : Array[Array[@geom.PathSpan]] = []
  for step in chain {
    let e = brep.edges[step.0]
    let s = curve_path(e.parameters(), e.interval)
    groups.push(if step.1 { s } else { turned_path(s) })
  }
  if groups.iter().all(g => g.is_empty()) {
    raise Invalid("the path's edges have no curve to follow")
  }
  if closed {
    return begun_on_edges(brep, chain, groups, profile, start)
  }
  let out = groups.flatten()
  if distance(at(out, 0).start(), start) >
    distance(at(out, out.length() - 1).end(), start) {
    turned_path(out)
  } else {
    out
  }
}

///|
fn turned_path(path : Array[@geom.PathSpan]) -> Array[@geom.PathSpan] {
  path.rev().map(s => s.reversed())
}

///|
/// The edges begun at the one numbered `k`.
fn begun_with(
  groups : Array[Array[@geom.PathSpan]],
  k : Int32,
) -> Array[@geom.PathSpan] {
  let n = groups.length()
  let out = []
  for i in 0..<n {
    out.append(groups[(k + i) % n])
  }
  out
}

///|
fn begun_on_edges(
  brep : @brep.Brep,
  chain : Array[(Int32, Bool)],
  groups : Array[Array[@geom.PathSpan]],
  profile : @values.Plane?,
  start : @values.Vec3,
) -> Array[@geom.PathSpan] raise LoftError {
  let mut size = 0.0
  for g in groups {
    for s in g {
      size = size + s.length().unwrap_or(0.0)
    }
  }
  if !start.is_finite() || !(size > 0.0 && size.is_finite()) {
    return groups.flatten()
  }
  let mut best : (Int32, Double, @values.Vec3)? = None
  for k, step in chain {
    let e = brep.edges[step.0]
    guard closest_on(e.parameters(), e.interval, start) is Some((t, q)) else {
      continue
    }
    if best is Some((_, _, b)) && !(distance(q, start) < distance(b, start)) {
      continue
    }
    best = Some((k, t, q))
  }
  guard best is Some((k, t, q)) else { return groups.flatten() }
  let near = fmax(size * 1.0e-6, 1.0e-6)
  if profile is Some(p) && (q - p.origin).dot(p.normal()).abs() > near {
    return groups.flatten()
  }
  let g = groups[k]
  // at a joint, of edges or of the pieces of one
  let mut joint : (Int32, Double)? = None
  for i in 0..<=g.length() {
    let p = if i < g.length() { g[i].start() } else { at(g, i - 1).end() }
    let d = distance(q, p)
    if d <= near && !(joint is Some((_, least)) && least <= d) {
      joint = Some((i, d))
    }
  }
  match joint {
    Some((0, _)) => return begun_with(groups, k)
    Some((i, _)) if i == g.length() => return begun_with(groups, k + 1)
    Some((i, _)) => {
      let rest = begun_with(groups, k + 1)
      let others = rest[:rest.length() - g.length()].to_owned()
      return [..g[i:], ..others, ..g[:i]]
    }
    None => ()
  }
  let rest = begun_with(groups, k + 1)
  let others = rest[:rest.length() - g.length()].to_owned()
  let e = brep.edges[chain[k].0]
  let (t0, t1) = e.interval
  let c = e.parameters()
  let low = curve_path(c, (t0, t))
  let high = curve_path(c, (t, t1))
  if chain[k].1 {
    [..high, ..others, ..low]
  } else {
    [..turned_path(low), ..others, ..turned_path(high)]
  }
}

///|
/// The point of `c` over `interval` nearest `p`, and its parameter.
fn closest_on(
  c : @brep.Curve,
  interval : (Double, Double),
  p : @values.Vec3,
) -> (Double, @values.Vec3)? {
  let samples = 64
  let (t0, t1) = interval
  let step = (t1 - t0) / samples.to_double()
  let far = (t : Double) => {
    match record_point(c, t) {
      Some(q) => distance(q, p)
      None => @double.infinity
    }
  }
  let mut best = (0, @double.infinity)
  for i in 0..<=samples {
    let d = far(t0 + step * i.to_double())
    if d < best.1 {
      best = (i, d)
    }
  }
  let mut lo = t0 + step * fmax(best.0.to_double() - 1.0, 0.0)
  let mut hi = t0 +
    step * fmin(best.0.to_double() + 1.0, samples.to_double())
  for _ in 0..<60 {
    let (a, b) = (lo + (hi - lo) / 3.0, hi - (hi - lo) / 3.0)
    if far(a) < far(b) {
      hi = b
    } else {
      lo = a
    }
  }
  let t = 0.5 * (lo + hi)
  record_point(c, t).map(q => (t, q))
}

///|
/// The closed `path`, all in one plane, begun where the plane `profile` crosses it nearest
/// `start`, the piece there split in two. As it is when it is open, begins on that plane
/// already, or its point nearest `start` is off it.
pub fn begun_at_profile(
  path : Array[@dress.PathPiece],
  profile : @values.Plane,
  start : @values.Vec3,
) -> Array[@dress.PathPiece] {
  guard path.get(0) is Some(first) && path.last() is Some(last) else {
    return path
  }
  let plane = first.plane
  if path.iter().any(p => p.plane != plane) {
    return path
  }
  let size = sum_of(path.map(p => seg_length(p.seg)))
  let height = (p : @values.Vec3) => (p - profile.origin).dot(profile.normal())
  let from = plane.to_world(seg_start(first.seg))
  if !start.is_finite() ||
    !(size > 0.0 && size.is_finite()) ||
    distance(plane.to_world(seg_end(last.seg)), from) > 1.0e-5 ||
    height(from).abs() <= fmax(size * 1.0e-9, 1.0e-9) {
    return path
  }
  let d = start - plane.origin
  let there = v2(d.dot(plane.x), d.dot(plane.y))
  let mut best : (Int32, Double, @values.Vec3)? = None
  for k, p in path {
    let (t, _) = nearest_closely(p.seg, there)
    let q = plane.to_world(seg_point(p.seg, t))
    if best is Some((_, _, b)) &&
      total_cmp(distance(b, start), distance(q, start)) <= 0 {
      continue
    }
    best = Some((k, t, q))
  }
  guard best is Some((k, t, q)) else { return path }
  if height(q).abs() > fmax(size * 1.0e-6, 1.0e-6) {
    return path
  }
  let n = path.length()
  let begun = (k : Int32) => Array::makei(n, i => path[(k + i) % n])
  let seg = path[k].seg
  if distance(plane.to_world(seg_start(seg)), q) <= 1.0e-6 {
    return begun(k)
  }
  if distance(plane.to_world(seg_end(seg)), q) <= 1.0e-6 {
    return begun(k + 1)
  }
  guard seg_split(seg, clamp(t, 1.0e-9, 1.0 - 1.0e-9)) is Some((before, after)) else {
    return path
  }
  let others = begun(k + 1)[:n - 1].to_owned()
  [{ plane, seg: after, }, ..others, { plane, seg: before, }]
}

///|
/// Whether the polyline `rail` runs through the middle of every one of `sections`, in their
/// order from one of its ends, inside their outlines and away from them: it can't guide a loft,
/// and is its centreline.
pub fn rail_through_middles(
  sections : Array[Profile],
  rail : Array[@values.Vec3],
) -> Bool {
  if sections.length() < 2 ||
    rail.length() < 2 ||
    !rail.iter().all(p => p.is_finite()) {
    return false
  }
  let mut lo = rail[0]
  let mut hi = rail[0]
  for p in rail {
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  let tol = fmax(distance(lo, hi) * 1.0e-4, 1.0e-6)
  let through = (points : Array[@values.Vec3]) => {
    let mut cursor = (0, 0.0)
    for s in sections {
      let { plane, region, .. } = s
      guard unit3(plane.normal()) is Some(n) else { return false }
      let side = (q : @values.Vec3) => (q - plane.origin).dot(n)
      let mut hit : (Int32, Double, @values.Vec3)? = None
      for i in cursor.0..<(points.length() - 1) {
        let (a, b) = (points[i], points[i + 1])
        let (fa, fb) = (side(a), side(b))
        let from = if i == cursor.0 { cursor.1 } else { 0.0 }
        let t = if i == 0 && from == 0.0 && fa.abs() <= tol {
          0.0
        } else if fb.abs() <= tol {
          1.0
        } else if fa * fb < 0.0 {
          fa / (fa - fb)
        } else {
          continue
        }
        if t > from || (i == 0 && t == 0.0 && cursor == (0, 0.0)) {
          hit = Some((i, t, a + (b - a).scale(t)))
          break
        }
      }
      guard hit is Some((i, t, on)) else { return false }
      cursor = (i, t)
      let d = on - plane.origin
      if !well_inside(
          region.outer.segs,
          v2(d.dot(plane.x), d.dot(plane.y)),
          tol,
        ) {
        return false
      }
    }
    true
  }
  through(rail) || through(rail.rev())
}

///|
/// Whether `p` is inside the loop of lines and arcs `segs`, more than `tol` from it; not when
/// some of it is free-form.
fn well_inside(
  segs : Array[@values.Seg2],
  p : @values.Vec2,
  tol : Double,
) -> Bool {
  let mut turn = 0.0
  for s in segs {
    let (_, d) = nearest_closely(s, p)
    if !(d > tol) {
      return false
    }
    let steps = match s {
      Line(..) => 1
      // chords that p can't lie between them and their arc
      Arc(radius~, sweep~, ..) => {
        let step = fmin((4.0 * d / radius).sqrt(), 1.0)
        let n = (sweep.abs() / step).ceil()
        if !(n < 1.0e6) {
          return false
        }
        fmax(n, 1.0).to_int()
      }
      _ => return false
    }
    let mut a = seg_point(s, 0.0) - p
    for i in 1..<=steps {
      let b = seg_point(s, i.to_double() / steps.to_double()) - p
      turn = turn + @det.atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y)
      a = b
    }
  }
  turn.abs() > PI
}
