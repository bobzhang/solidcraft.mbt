// New in this port, not ported: a profile swept along a path, turning with it. The original's
// is `sweep` of crates/kernel-solidcore/src/smlib_sweeps.rs over `sweep_placed` of
// solidcore-ops; its input rules, its choice of method and its messages are kept. A straight
// path square to the profile is an extrusion, one arc a revolution, any other smooth path the
// skinned wall of skin.mbt.

///|
/// One segment of a sweep's path: a sketch's segment on its plane.
pub(all) struct PathPiece {
  plane : @values.Plane
  seg : @values.Seg2
}

///|
fn PathPiece::start(self : PathPiece) -> @values.Vec3 {
  world(self.plane, seg_end(self.seg, false))
}

///|
fn PathPiece::end(self : PathPiece) -> @values.Vec3 {
  world(self.plane, seg_end(self.seg, true))
}

///|
fn seg_end(seg : @values.Seg2, last : Bool) -> @values.Vec2 {
  match seg {
    Line(a~, b~) => if last { b } else { a }
    Arc(center~, radius~, start~, sweep~) => {
      let t = if last { start + sweep } else { start }
      center + v2(radius * @det.cos(t), radius * @det.sin(t))
    }
    Cubic(p0~, p3~, ..) => if last { p3 } else { p0 }
    Conic(a~, b~, ..) => if last { b } else { a }
    Bezier(points) =>
      (if last { points.last() } else { points.get(0) }).unwrap_or(v2(0.0, 0.0))
  }
}

///|
fn seg_reversed(seg : @values.Seg2) -> @values.Seg2 {
  match seg {
    Line(a~, b~) => Line(a=b, b=a)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center~, radius~, start=start + sweep, sweep=-sweep)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=p3, p1=p2, p2=p1, p3=p0)
    Conic(a~, apex~, b~, w~) => Conic(a=b, apex~, b=a, w~)
    Bezier(points) => Bezier(points.rev())
  }
}

///|
/// Where two path curves meet.
const JOINT : Double = 1.0e-5

///|
/// The path of curves picked from sketches, each given as its exact segments: put end to end
/// whatever order they were picked in, each turned to run on from the one before, the first
/// starting at its end nearest `start` (the profile's centroid) unless the second tells.
/// `path_segments_at` of the original's crates/doc/src/eval.rs, without its closed paths begun
/// at the profile.
pub fn chain_path(
  curves : Array[(@values.Plane, Array[@values.Seg2])],
  start : @values.Vec3,
) -> Array[PathPiece] raise DressError {
  guard curves.length() >= 1 && curves.length() <= 1000 else {
    raise Refused("the path needs 1…1000 curves")
  }
  let list : Array[Array[PathPiece]] = curves
    .map(c => c.1.map(seg => ({ plane: c.0, seg, } : PathPiece)))
    .filter(c => !c.is_empty())
  let ends = (c : Array[PathPiece]) => {
    match (c.get(0), c.last()) {
      (Some(a), Some(b)) => (a.start(), b.end())
      _ => (@values.vec3_zero, @values.vec3_zero)
    }
  }
  let meets = (a : @values.Vec3, b : @values.Vec3) => (a - b).len() <= JOINT
  let list = path_order(list, list.map(ends), meets)
  let turned = (c : Array[PathPiece]) => {
    c.rev().map(p => ({ ..p, seg: seg_reversed(p.seg), } : PathPiece))
  }
  let out : Array[PathPiece] = []
  for i, c in list {
    let (a, b) = ends(c)
    let back = if out.last() is Some(p) {
      let e = p.end()
      (b - e).len() < (a - e).len()
    } else {
      let (na, nb) = match list.get(i + 1) {
        Some(next) => {
          let (na, nb) = ends(next)
          (meets(na, a) || meets(nb, a), meets(na, b) || meets(nb, b))
        }
        None => (false, false)
      }
      if na != nb {
        na
      } else {
        start.is_finite() && (b - start).len() < (a - start).len()
      }
    }
    out.append(if back { turned(c) } else { c })
  }
  for i in 1..<out.length() {
    guard meets(at(out, i - 1).end(), at(out, i).start()) else {
      raise Refused("the path curves are not connected end to end")
    }
  }
  out
}

///|
/// The curves in chain order, when as listed they are not.
fn[T] path_order(
  list : Array[T],
  ends : Array[(@values.Vec3, @values.Vec3)],
  meets : (@values.Vec3, @values.Vec3) -> Bool,
) -> Array[T] raise DressError {
  let n = list.length()
  let touch = (i : Int32, p : @values.Vec3) => {
    match ends.get(i) {
      Some((a, b)) => meets(a, p) || meets(b, p)
      None => false
    }
  }
  let mut connected = true
  for i in 1..<n {
    let (a, b) = at(ends, i - 1)
    if !touch(i, a) && !touch(i, b) {
      connected = false
    }
  }
  if n < 3 || connected {
    return list
  }
  let shared = (i : Int32, p : @values.Vec3) => {
    let mut found = false
    for j in 0..<n {
      if j != i && touch(j, p) {
        found = true
        break
      }
    }
    found
  }
  let mut head = 0
  let mut tail = at(ends, 0).0
  for i in 0..<n {
    let (a, b) = at(ends, i)
    if !shared(i, a) {
      head = i
      tail = b
      break
    }
    if !shared(i, b) {
      head = i
      tail = a
      break
    }
  }
  let used = Array::make(n, false)
  let order = [head]
  used[head] = true
  while true {
    let mut next = -1
    for j in 0..<n {
      if !used[j] && touch(j, tail) {
        next = j
        break
      }
    }
    if next < 0 {
      break
    }
    let (a, b) = at(ends, next)
    tail = if meets(a, tail) { b } else { a }
    used[next] = true
    order.push(next)
  }
  for j in 0..<n {
    if !used[j] {
      order.push(j)
    }
  }
  let out : Array[T] = []
  for i in order {
    out.push(at(list, i))
  }
  out
}

///|
/// The profile `region` on `plane` swept along `path`, turning with it: `segment` of a wall's
/// origin counts the segments of the outer loop, then of each hole; `piece` the path's
/// stretches. Along a spline the segments that run on smoothly make one wall, but where
/// `parted(s, t)` says that the wall over `s` ends before `t`. Without `folding` a profile that
/// reaches past the centre of a bend is `NotCovered`, though the original builds it.
pub fn sweep(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[PathPiece],
  parted~ : (@values.Seg2, @values.Seg2) -> Bool = (_, _) => false,
  folding~ : Bool = true,
) -> Dressed raise DressError {
  check_plane(plane)
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Refused("the path needs 1…1000 curves")
  }
  let spans = path_spans(path)
  let first = at(spans, 0)
  let last = at(spans, spans.length() - 1)
  let normal = plane.x.cross(plane.y)
  let (start, d0, _) = first.derivs(first.from)
  let (finish, _, _) = last.derivs(last.to)
  let t0 = unit_of(d0)
  // a path in the profile's own plane sweeps nothing
  let mut lies_in = true
  for s in spans {
    for i in 0..<=16 {
      let t = s.from + (s.to - s.from) * (i.to_double() / 16.0)
      let (_, d, _) = s.derivs(t)
      let l = d.len()
      guard l > 0.0 else { raise Refused("a path segment has no direction") }
      if (d.dot(normal) / l).abs() > 1.0e-6 {
        lies_in = false
      }
    }
  }
  guard !lies_in else {
    raise Refused(
      "the profile lies in the path's own plane, so carried along the path it would stay in that plane and sweep no volume: draw the profile across the path",
    )
  }
  guard normal.dot(t0).abs() >= 1.0e-6 else {
    raise Refused(
      "the profile lies along the path where the sweep starts (its plane holds the path's direction there), so carried along the path it would sweep no volume: draw the profile across the path",
    )
  }
  for i in 1..<spans.length() {
    let a = at(spans, i - 1)
    let b = at(spans, i)
    let (p, da, _) = a.derivs(a.to)
    let (q, db, _) = b.derivs(b.from)
    guard (p - q).len() <= JOINT else {
      raise Refused("the path curves are not connected end to end")
    }
    guard unit_of(da).dot(unit_of(db)) >= @det.cos(1.0e-3) else {
      raise NotCovered("a path with a corner")
    }
  }
  guard (start - finish).len() > 1.0e-4 else {
    raise NotCovered("a sweep round a closed path")
  }
  // a straight path
  let along = finish - start
  let length = along.len()
  let u = along.scale(1.0 / length)
  let mut straight = true
  for s in spans {
    for h in s.net {
      let r = point_of(h) - start
      if (r - u.scale(r.dot(u))).len() > 1.0e-7 {
        straight = false
      }
    }
  }
  // the original carries a profile drawn part way along the path back to its start
  let away = (start - plane.origin).dot(normal)
  let mut size = 0.0
  for i in 1..<spans.length() {
    size += (at(spans, i).derivs(at(spans, i).from).0 - start).len()
  }
  size += length
  if straight {
    if u.dot(normal).abs() < 1.0 - 1.0e-12 {
      guard away.abs() <= fmax(size * 1.0e-9, 1.0e-9) else {
        raise NotCovered("a profile drawn away from the path's start")
      }
      return sweep_aslant(plane, region, along)
    }
    return sweep_line(plane, region, away, u.dot(normal) * length)
  }
  guard away.abs() <= fmax(size * 1.0e-9, 1.0e-9) else {
    raise NotCovered("a profile drawn away from the path's start")
  }
  if path is [piece] && piece.seg is Arc(..) {
    return sweep_arc(plane, region, piece)
  }
  sweep_spline(plane, region, spans, parted, folding)
}

///|
/// The Bézier spans of the path, each piece over an interval of length one.
fn path_spans(path : Array[PathPiece]) -> Array[Span] raise DressError {
  let out : Array[Span] = []
  let mut top = 1
  let mut before : @values.Vec3? = None
  for i, piece in path {
    check_plane(piece.plane)
    let side = side_of(piece.plane, piece.seg)
    let degree = side.degree()
    if degree > top {
      top = degree
    }
    let count = (side.net.length() - 1) / degree
    for k in 0..<count {
      let net = Array::makei(degree + 1, j => side.net[k * degree + j])
      if k == 0 && before is Some(p) {
        guard (point_of(at(net, 0)) - p).len() <= JOINT else {
          raise Refused("the path curves are not connected end to end")
        }
        net[0] = weighted(p, 1.0)
      }
      before = Some(point_of(at(net, degree)))
      out.push({
        from: i.to_double() + k.to_double() / count.to_double(),
        to: if k + 1 == count {
          (i + 1).to_double()
        } else {
          i.to_double() + (k + 1).to_double() / count.to_double()
        },
        net,
      })
    }
  }
  out.map(s => ({ ..s, net: raised(s.net, top), } : Span))
}

///|
/// The same polynomial with the control points of a higher degree.
fn raised(net : Array[@geom.HPoint], degree : Int32) -> Array[@geom.HPoint] {
  let mut row = net
  while row.length() - 1 < degree && !row.is_empty() {
    let p = row.length().to_double()
    let old = row
    row = Array::makei(old.length() + 1, i => {
      if i == 0 {
        old[0]
      } else if i == old.length() {
        old[i - 1]
      } else {
        let a = i.to_double() / p
        mix(a, old[i - 1], 1.0 - a, old[i])
      }
    })
  }
  row
}

///|
/// The number of the first segment of each loop of a region, the outer loop first.
fn loop_starts(region : @values.Region2) -> Array[Int32] {
  let out = [0]
  let mut n = region.outer.segs.length()
  for h in region.holes {
    out.push(n)
    n += h.segs.length()
  }
  out
}

///|
fn segment_number(
  starts : Array[Int32],
  loop_ : Int32,
  segments : Array[Int32],
) -> Int32 {
  starts.get(loop_).unwrap_or(0) + segments.get(0).unwrap_or(0)
}

///|
/// The region's area and centroid on its plane, positive whichever way its loops run.
fn region_area(
  plane : @values.Plane,
  region : @values.Region2,
) -> (Double, @values.Vec3) raise DressError {
  let (a, c) = area_of(plane, sides_of(plane, region.outer))
  let mut area = a.abs()
  let mut moment = c.scale(area)
  for h in region.holes {
    let (b, d) = area_of(plane, sides_of(plane, h))
    area -= b.abs()
    moment = moment - d.scale(b.abs())
  }
  guard area > 1.0e-9 else { raise Refused("profile has no area") }
  (area, moment.scale(1.0 / area))
}

///|
fn sweep_line(
  plane : @values.Plane,
  region : @values.Region2,
  from : Double,
  length : Double,
) -> Dressed raise DressError {
  let made = @extrude.extrude_region(plane, region, from, from + length) catch {
    Invalid(m) => raise Refused(m)
    Failed(m) => raise NotCovered("a straight sweep: \{m}")
  }
  let starts = loop_starts(region)
  let normal = plane.x.cross(plane.y)
  let faces : Array[FaceFrom] = []
  for i, f in made.origins {
    faces.push(
      match f {
        Side(loop_~, segments~) =>
          Side(segment=segment_number(starts, loop_, segments), piece=0)
        _ => {
          guard at(made.brep.faces, i).surface is Plane(origin~, ..) else {
            raise Broken("a cap that is not flat")
          }
          let height = (origin - plane.origin).dot(normal) - from
          Cap(end=height.abs() > 0.5 * length.abs())
        }
      },
    )
  }
  let (area, _) = region_area(plane, region)
  proved(made.brep, faces, area * length.abs())
}

///|
/// A body a sibling package made, once its volume is what it must be.
fn proved(
  body : @brep.Brep,
  faces : Array[FaceFrom],
  expected : Double,
) -> Dressed raise DressError {
  guard faces.length() == body.faces.length() else {
    raise Broken("faces without an origin")
  }
  let (v, _) = Draft::of(body).measure()
  guard (v - expected).abs() <= 1.0e-9 * expected else {
    raise Broken("a volume of \{v} where \{expected} is due")
  }
  { body, faces, warning: "", }
}

///|
/// The sweep along one arc: a revolution about the arc's axis, which must lie in the profile's
/// plane.
fn sweep_arc(
  plane : @values.Plane,
  region : @values.Region2,
  piece : PathPiece,
) -> Dressed raise DressError {
  guard piece.seg is Arc(center~, radius~, sweep~, ..) else {
    raise Broken("a path that is no arc")
  }
  let normal = plane.x.cross(plane.y)
  let c = world(piece.plane, center) - plane.origin
  let up = piece.plane.x.cross(piece.plane.y)
  let k = if sweep >= 0.0 { up } else { -up }
  guard k.dot(normal).abs() <= 1.0e-9 &&
    c.dot(normal).abs() <= 1.0e-9 * (1.0 + radius) else {
    raise NotCovered("an arc path aslant to the profile")
  }
  let about = v2(c.dot(plane.x), c.dot(plane.y))
  let way = v2(k.dot(plane.x), k.dot(plane.y))
  // every point on the path's side of the axis
  let arm = piece.start() - world(piece.plane, center)
  for l in region.loops() {
    for s in sides_of(plane, l) {
      for i in 0..<=32 {
        let knots = at(s.knots, s.knots.length() - 1)
        let (p, _) = curve_at(s.curve(), knots * (i.to_double() / 32.0))
        guard (p - world(piece.plane, center)).dot(arm) >= 0.0 else {
          raise Refused(
            "the profile reaches past the centre of a bend in the path: it must stay inside the radius of every bend it turns towards (the tightest bend here is \{trimmed_mm(radius)} mm)",
          )
        }
      }
    }
  }
  let made = @primitives.revolve_region(
    plane,
    region,
    about,
    v2(-way.x, -way.y),
    // `revolve_region` turns the way the profile's normal points, whichever way the axis runs
    if normal.dot(k.cross(arm)) > 0.0 {
      sweep.abs()
    } else {
      -sweep.abs()
    },
  ) catch {
    e => raise NotCovered("a sweep round an arc: \{e}")
  }
  let starts = loop_starts(region)
  let faces : Array[FaceFrom] = []
  for f in made.origins {
    faces.push(
      match f {
        Segment(loop_~, segments~) =>
          Side(segment=segment_number(starts, loop_, segments), piece=0)
        StartCap => Cap(end=false)
        EndCap => Cap(end=true)
        Named(_) => raise Broken("a face without an origin")
      },
    )
  }
  let (area, centroid) = region_area(plane, region)
  let reach = (centroid - world(piece.plane, center)).dot(
    arm.scale(1.0 / radius),
  )
  let done = proved(made.brep, faces, area * reach * sweep.abs())
  // the original's order: the caps, then the walls
  let draft = Draft::of(done.body)
  let ends = []
  let walls = []
  for i, from in done.faces {
    draft.faces[i] = { ..at(draft.faces, i), from, }
    match from {
      Cap(end=false) => ends.insert(0, i)
      Cap(end=true) => ends.push(i)
      _ => walls.push(i)
    }
  }
  draft.reordered([..ends, ..walls]).finish()
}

///|
/// A length in a message: at most three decimals, no zeros after the last digit.
fn trimmed_mm(x : Double) -> String {
  let mut s = decimals(x, 3)
  while s.has_suffix("0") {
    s = s[:s.length() - 1].to_owned()
  }
  if s.has_suffix(".") {
    s[:s.length() - 1].to_owned()
  } else {
    s
  }
}

///|
/// One loop of the profile, ready to be carried along the path.
priv struct Ring {
  section : Section
  /// Whether it runs counter-clockwise about the way the path starts.
  ahead : Bool
  /// The first segment's number in the region, and the segments of each wall: from, to.
  first : Int32
  walls : Array[(Int32, Int32)]
  /// Bézier spans before each segment, and in all.
  before : Array[Int32]
  hole : Bool
}

///|
/// A loop's segments as one curve, in the coordinates of the start frame.
fn ring_of(
  plane : @values.Plane,
  outline : @values.Loop2,
  place : Station,
  first : Int32,
  hole : Bool,
  parted : (@values.Seg2, @values.Seg2) -> Bool,
) -> Ring raise DressError {
  let sides = sides_of(plane, outline)
  let mut top = 1
  for s in sides {
    let d = s.degree()
    if d > top {
      top = d
    }
  }
  let net : Array[@geom.HPoint] = []
  let knots = [0.0]
  let before = [0]
  for i, s in sides {
    let d = s.degree()
    let count = (s.net.length() - 1) / d
    for k in 0..<count {
      let span = raised(Array::makei(d + 1, j => s.net[k * d + j]), top)
      for j, h in span {
        if j > 0 || (i == 0 && k == 0) {
          let r = point_of(h) - place.o
          net.push(
            weighted(v3(r.dot(place.x), r.dot(place.y), r.dot(place.z)), h.w),
          )
        }
      }
      let from = if k == 0 {
        i.to_double()
      } else {
        i.to_double() + k.to_double() / count.to_double()
      }
      for _ in 0..<top {
        knots.push(from)
      }
    }
    before.push(before[i] + count)
  }
  for _ in 0..<=top {
    knots.push(sides.length().to_double())
  }
  // a wall ends where the outline turns
  let walls : Array[(Int32, Int32)] = []
  let mut from = 0
  let n = sides.length()
  for i in 1..<n {
    let a = at(sides, i - 1)
    let b = at(sides, i)
    let out = point_of(at(a.net, a.net.length() - 1)) -
      point_of(at(a.net, a.net.length() - 2))
    let into = point_of(at(b.net, 1)) - point_of(at(b.net, 0))
    if unit_of(out).cross(unit_of(into)).len() > 1.0e-3 ||
      out.dot(into) < 0.0 ||
      parted(at(outline.segs, i - 1), at(outline.segs, i)) {
      walls.push((from, i))
      from = i
    }
  }
  walls.push((from, n))
  let (area, _) = area_of(plane, sides)
  let ahead = (area > 0.0) == (plane.x.cross(plane.y).dot(place.x) > 0.0)
  { section: { degree: top, knots, net, }, ahead, first, walls, before, hole, }
}

///|
/// The path's own plane, when it lies in one to 1e-5: its normal.
fn plane_of_path(spans : Array[Span]) -> @values.Vec3? raise DressError {
  let points : Array[@values.Vec3] = []
  for s in spans {
    for h in s.net {
      points.push(point_of(h))
    }
  }
  let a = at(points, 0)
  let mut b = a
  for p in points {
    if (p - a).len() > (b - a).len() {
      b = p
    }
  }
  let u = unit_of(b - a)
  let mut c = @values.vec3_zero
  for p in points {
    let r = p - a
    let off = r - u.scale(r.dot(u))
    if off.len() > c.len() {
      c = off
    }
  }
  guard c.len() > 1.0e-7 else { return None }
  let n = unit_of(u.cross(c))
  if points.iter().all(p => (p - a).dot(n).abs() <= 1.0e-5) {
    Some(n)
  } else {
    None
  }
}

///|
/// The two axes the original gives the plane of a cap whose edges run counter-clockwise about
/// `n`: the world's y laid flat, and the one square to it.
fn cap_axes(n : @values.Vec3) -> (@values.Vec3, @values.Vec3) raise DressError {
  let mut z = n.cross(v3(0.0, 1.0, 0.0))
  if z.len() < 1.0e-12 {
    z = n.cross(v3(0.0, 0.0, 1.0))
  }
  let z = unit_of(z)
  (unit_of(z.cross(n)), z)
}

///|
fn sweep_spline(
  plane : @values.Plane,
  region : @values.Region2,
  spans : Array[Span],
  parted : (@values.Seg2, @values.Seg2) -> Bool,
  folding : Bool,
) -> Dressed raise DressError {
  let degree = at(spans, 0).net.length() - 1
  guard degree >= 3 else {
    raise NotCovered("a path of arcs or conics without a spline")
  }
  guard spans.length() <= 2000 else {
    raise NotCovered("a path of too many spans")
  }
  let first = at(spans, 0)
  // all from the path's start, as the original moves it there
  let (origin, d0, _) = first.derivs(first.from)
  let spans = spans.map(s => {
    let net = s.net.map(h => weighted(point_of(h) - origin, h.w))
    ({ ..s, net, } : Span)
  })
  let plane = { ..plane, origin: plane.origin - origin, }
  let x0 = unit_of(d0)
  let z0 = match plane_of_path(spans) {
    Some(n) if n.dot(x0).abs() < 1.0e-6 => unit_of(n - x0.scale(n.dot(x0)))
    _ => cap_axes(x0).1
  }
  let start : Station = {
    t: 0.0,
    o: @values.vec3_zero,
    x: x0,
    y: z0.cross(x0),
    z: z0,
  }
  let starts = loop_starts(region)
  let rings : Array[Ring] = []
  for i, l in region.loops() {
    rings.push(ring_of(plane, l, start, at(starts, i), i > 0, parted))
  }
  let runs = stretches(spans)
  let (tt, chain) = frame_chain(spans, runs, z0)
  // the stations, and at each stretch's ends the rate the frame turns at
  let stations : Array[Array[Station]] = []
  let rates = []
  let mut k = 0
  for run in runs {
    let list : Array[Station] = []
    let np = run.params.length() - 1
    for j, t in run.params {
      while at(tt, k) < t {
        k += 1
      }
      let span = span_of(run.spans, t)
      let (o, d, _) = span.derivs(t)
      let x = unit_of(d)
      let z = at(chain, k)
      let s : Station = { t, o, x, y: z.cross(x), z, }
      list.push(s)
      if j == 0 || j == np {
        let (from, to) = (run.from(), run.to())
        let near = (i : Int32) => {
          match (tt.get(i), chain.get(i)) {
            (Some(u), Some(v)) => Some((u, v))
            _ => None
          }
        }
        let prev = if k > 0 { near(k - 1) } else { None }
        let next = near(k + 1)
        let outside = (n : (Double, @values.Vec3)?) => {
          match n {
            Some((u, _)) => u < from || u > to
            None => false
          }
        }
        let dz = if outside(prev) || outside(next) {
          None
        } else {
          let (f1, du1) = match prev {
            Some((u, v)) => (v, u - t)
            None => (z, 0.0)
          }
          let (f2, du2) = match next {
            Some((u, v)) => (v, u - t)
            None => (z, 0.0)
          }
          Some((f1 - f2).scale(1.0 / (du1 - du2)))
        }
        rates.push(frame_rate(span, s, dz))
      }
    }
    stations.push(list)
  }
  let folds = check_bends(rings, plane, spans, tt, chain, start)
  let expected = swept_volume(plane, region, spans, tt, chain, start)
  let draft = sweep_draft(rings, stations, rates, origin)
  if folds {
    // The original makes this body all the same, the wall crossing itself inside the bend (two
    // of the rover's hoses are so), unless its net doubles back.
    for f in draft.faces {
      guard folding && !doubles_back(f.surface) else {
        raise NotCovered(
          "a profile that reaches past the centre of a bend in its path",
        )
      }
    }
  }
  draft.checked(v => (v - expected).abs() <= 1.0e-4 * expected, coarse=true)
}

///|
/// Whether a line of a wall's net turns back by more than 170°, which the original's check of a
/// surface refuses.
fn doubles_back(surface : @brep.Surface) -> Bool raise DressError {
  let net = match surface {
    RationalSpline(homogeneous~, ..) => homogeneous.map(r => r.map(point_of))
    Spline(points~, ..) => points
    _ => return false
  }
  let turns = (line : Array[@values.Vec3]) => {
    let mut before : @values.Vec3? = None
    let mut found = false
    for i in 1..<line.length() {
      let d = line[i] - line[i - 1]
      let l = d.len()
      if l <= 1.0e-14 * (line[i].len() + line[i - 1].len()) {
        continue
      }
      if before is Some(b) && b.dot(d) < -0.984807753012208 * b.len() * l {
        found = true
      }
      before = Some(d)
    }
    found
  }
  if net.iter().any(turns) {
    return true
  }
  for j in 0..<at(net, 0).length() {
    let line : Array[@values.Vec3] = []
    for r in net {
      line.push(at(r, j))
    }
    if turns(line) {
      return true
    }
  }
  false
}

///|
/// Whether some point of the profile moves backwards on the way, inside a bend tighter than it
/// reaches. Refuses a path that comes back to an end of the sweep.
fn check_bends(
  rings : Array[Ring],
  plane : @values.Plane,
  spans : Array[Span],
  tt : Array[Double],
  chain : Array[@values.Vec3],
  start : Station,
) -> Bool raise DressError {
  let mut folds = false
  let n = plane.x.cross(plane.y)
  let in_frame = v3(n.dot(start.x), n.dot(start.y), n.dot(start.z))
  let in_frame = if in_frame.x < 0.0 { -in_frame } else { in_frame }
  let outline : Array[@values.Vec3] = []
  let mut reach = 0.0
  for r in rings {
    let p = r.section.degree
    let count = (r.section.net.length() - 1) / p
    for k in 0..<count {
      let net = Array::makei(p + 1, i => r.section.net[k * p + i])
      for i in 0..<8 {
        let c = point_of(bezier_point(net, i.to_double() / 8.0))
        outline.push(c)
        reach = fmax(reach, c.len())
      }
    }
  }
  let places : Array[(@values.Vec3, @values.Vec3, Double)] = []
  let mut run = 0.0
  for i, t in tt {
    let span = span_of(spans, t)
    let (o, d, _) = span.derivs(t)
    let x = unit_of(d)
    let z = at(chain, i)
    let s : Station = { t, o, x, y: z.cross(x), z, }
    let rate = frame_rate(span, s, None)
    let normal = s.x.scale(in_frame.x) +
      s.y.scale(in_frame.y) +
      s.z.scale(in_frame.z)
    for c in outline {
      let v = rate.0 + rate.1.scale(c.x) + rate.2.scale(c.y) + rate.3.scale(c.z)
      if v.dot(normal) <= 1.0e-6 * rate.0.len() {
        folds = true
      }
    }
    if places.last() is Some((p, _, _)) {
      run += (o - p).len()
    }
    places.push((o, x, run))
  }
  // The original refuses a sweep whose end section lies in a part of the wall that comes back
  // past it, and only that: a wall that meets itself elsewhere it makes as it is.
  for end in 0..<2 {
    let k = if end == 0 { 0 } else { tt.length() - 1 }
    let (o, x, from) = at(places, k)
    let z = at(chain, k)
    let s : Station = { t: 0.0, o, x, y: z.cross(x), z, }
    for c in outline {
      let q = s.carry(c)
      for p in places {
        guard (p.2 - from).abs() <= 3.3 * reach || (p.0 - q).len() >= reach else {
          raise Refused(
            "the sweep runs into itself: its walls cross where the path comes back past them",
          )
        }
      }
    }
  }
  folds
}

///|
/// The volume the profile sweeps: its area times the way its centroid goes forward.
fn swept_volume(
  plane : @values.Plane,
  region : @values.Region2,
  spans : Array[Span],
  tt : Array[Double],
  chain : Array[@values.Vec3],
  start : Station,
) -> Double raise DressError {
  let (area, centroid) = region_area(plane, region)
  let n = plane.x.cross(plane.y)
  let in_frame = (v : @values.Vec3) => {
    v3(v.dot(start.x), v.dot(start.y), v.dot(start.z))
  }
  let n = in_frame(n)
  let n = if n.x < 0.0 { -n } else { n }
  let c = in_frame(centroid)
  let mut volume = 0.0
  // the frames are hundreds of short steps, or the few of an all but straight path
  let rule = if tt.length() > 200 { gauss_2 } else { gauss_16 }
  for i in 1..<tt.length() {
    let a = at(tt, i - 1)
    let b = at(tt, i)
    let span = span_of(spans, b)
    gauss(
      a,
      b,
      (t, w) => {
        let (o, d, _) = span.derivs(t)
        let x = unit_of(d)
        let za = at(chain, i - 1)
        let z = unit_of(za - x.scale(za.dot(x)))
        let s : Station = { t, o, x, y: z.cross(x), z, }
        let rate = frame_rate(span, s, None)
        let v = rate.0 +
          rate.1.scale(c.x) +
          rate.2.scale(c.y) +
          rate.3.scale(c.z)
        volume += w * area * v.dot(x.scale(n.x) + s.y.scale(n.y) + z.scale(n.z))
      },
      rule~,
    )
  }
  volume
}

///|
/// The body of the walls through the stations, and its caps.
fn sweep_draft(
  rings : Array[Ring],
  stations : Array[Array[Station]],
  rates : Array[(@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3)],
  origin : @values.Vec3,
) -> Draft raise DressError {
  let tolerance = 2.0e-5
  let out = Draft::new(tolerance)
  let walls : Array[DFace] = []
  let start_loops : Array[Array[(Int32, Bool)]] = []
  let end_loops : Array[Array[(Int32, Bool)]] = []
  let moved = (h : @geom.HPoint) => {
    ..h,
    x: h.x + origin.x * h.w,
    y: h.y + origin.y * h.w,
    z: h.z + origin.z * h.w,
  }
  let mut outer_ahead = true
  let mut through = (origin, origin)
  for ring in rings {
    if !ring.hole {
      outer_ahead = ring.ahead
    }
    let s = ring.section
    let rational = s.net.iter().any(h => h.w != 1.0)
    let columns = ring.walls.map(w => at(ring.before, w.0) * s.degree)
    // the walls of each stretch
    let skins : Array[Skin] = []
    for i, list in stations {
      let rows = list.map(st => {
        s.net.map(h => weighted(st.carry(point_of(h)), h.w))
      })
      let ends = [at(rates, 2 * i), at(rates, 2 * i + 1)]
      let slopes : Array[Array[@geom.HPoint]] = []
      for rate in ends {
        let t = cross_slopes(s, rate)
        let d : Array[@geom.HPoint] = []
        for j, h in s.net {
          let q = at(t, j)
          d.push({ x: q.x * h.w, y: q.y * h.w, z: q.z * h.w, w: 0.0, })
        }
        slopes.push(rescaled(rows, d))
      }
      skins.push(skin(rows, at(slopes, 0), at(slopes, 1)))
    }
    // corners and the sections' edges at each joint of stretches
    let count = ring.walls.length()
    let corners : Array[Array[Int32]] = []
    let sections : Array[Array[Int32]] = []
    for i in 0..<=skins.length() {
      let row = if i < skins.length() {
        at(at(skins, i).net, 0)
      } else {
        let net = at(skins, i - 1).net
        at(net, net.length() - 1)
      }
      let row = row.map(moved)
      let vs : Array[Int32] = []
      for c in columns {
        vs.push(out.vertex(point_of(at(row, c)), tolerance))
      }
      let es : Array[Int32] = []
      for w, wall in ring.walls {
        let from = at(ring.before, wall.0) * s.degree
        let to = at(ring.before, wall.1) * s.degree
        es.push(
          out.edge({
            curve: strand(
              Array::makei(to - from + 1, j => row[from + j]),
              piece_knots(s, from, to),
              rational,
            ),
            nurbs: None,
            interval: (wall.0.to_double(), wall.1.to_double()),
            ends: (at(vs, w), at(vs, (w + 1) % count)),
            tolerance,
          }),
        )
      }
      if i == 0 && !ring.hole {
        through = (point_of(at(row, 0)), through.1)
      }
      if i == skins.length() && !ring.hole {
        through = (through.0, point_of(at(row, 0)))
      }
      corners.push(vs)
      sections.push(es)
    }
    for i, wall in skins {
      let paths : Array[Int32] = []
      for w, c in columns {
        paths.push(
          out.edge({
            curve: strand(wall.net.map(r => moved(r[c])), wall.knots, rational),
            nurbs: None,
            interval: (0.0, 1.0),
            ends: (at(at(corners, i), w), at(at(corners, i + 1), w)),
            tolerance,
          }),
        )
      }
      // facing out as made: the outline runs clockwise about the way ahead
      let as_made = ring.ahead == ring.hole
      for w, part in ring.walls {
        let from = at(ring.before, part.0) * s.degree
        let to = at(ring.before, part.1) * s.degree
        let (v0, v1) = (part.0.to_double(), part.1.to_double())
        let net = wall.net.map(r => {
          Array::makei(to - from + 1, j => moved(r[from + j]))
        })
        let v_knots = piece_knots(s, from, to)
        let across = (e : Int32, u : Double) => {
          (e, straight2((v0, v1), v2(u, v0), v2(u, v1)))
        }
        let along = (e : Int32, v : Double) => {
          (e, straight2((0.0, 1.0), v2(0.0, v), v2(1.0, v)))
        }
        let a = across(at(at(sections, i), w), 0.0)
        let b = along(at(paths, w), v0)
        let c = across(at(at(sections, i + 1), w), 1.0)
        let d = along(at(paths, (w + 1) % count), v1)
        let use_ = (q : (Int32, @brep.Curve2), forward : Bool) => {
          let u : DUse = {
            edge: q.0,
            forward,
            pcurve: if as_made {
              q.1
            } else {
              flipped(q.1)
            },
          }
          u
        }
        let segment = ring.first + part.0
        walls.push({
          surface: if as_made {
            sheet(wall.knots, v_knots, net, rational)
          } else {
            let across : Array[Array[@geom.HPoint]] = []
            for j in 0..<(to - from + 1) {
              across.push(net.map(r => r[j]))
            }
            sheet(v_knots, wall.knots, across, rational)
          },
          nurbs: None,
          domain: if as_made {
            ((0.0, 1.0), (v0, v1))
          } else {
            ((v0, v1), (0.0, 1.0))
          },
          loops: [
            if as_made {
              [use_(a, false), use_(b, true), use_(c, true), use_(d, false)]
            } else {
              [use_(a, true), use_(d, true), use_(c, false), use_(b, false)]
            },
          ],
          forward: true,
          from: Side(segment~, piece=i),
        })
      }
    }
    let as_made = ring.ahead == ring.hole
    let ring_uses = (es : Array[Int32], forward : Bool) => {
      if forward {
        es.map(e => (e, true))
      } else {
        es.rev().map(e => (e, false))
      }
    }
    start_loops.push(ring_uses(at(sections, 0), as_made))
    end_loops.push(ring_uses(at(sections, sections.length() - 1), !as_made))
  }
  let head = at(at(stations, 0), 0)
  let tail_run = at(stations, stations.length() - 1)
  let tail = at(tail_run, tail_run.length() - 1)
  let ring = at(rings, 0)
  // the profile's normal, carried with the frame, the way ahead
  let normal_at = (s : Station) => {
    let net = ring.section.net
    let mut n = @values.vec3_zero
    for j in 1..<net.length() {
      n = n + point_of(net[j - 1]).cross(point_of(net[j]))
    }
    let n = unit_of(n)
    let n = if n.x < 0.0 { -n } else { n }
    s.x.scale(n.x) + s.y.scale(n.y) + s.z.scale(n.z)
  }
  let start_out = -normal_at(head)
  let end_out = normal_at(tail)
  let axes = (out : @values.Vec3, along : Bool) => {
    if along {
      cap_axes(out)
    } else {
      let (u, v) = cap_axes(-out)
      (v, u)
    }
  }
  let start_cap = cap_on(
    out.edges,
    start_loops,
    through.0,
    axes(start_out, !outer_ahead),
    Cap(end=false),
  )
  let end_cap = cap_on(
    out.edges,
    end_loops,
    through.1,
    axes(end_out, outer_ahead),
    Cap(end=true),
  )
  out.faces.append(walls)
  if outer_ahead {
    out.faces.push(start_cap)
    out.faces.push(end_cap)
  } else {
    out.faces.push(end_cap)
    out.faces.push(start_cap)
  }
  out
}

///|
/// The derivative across a wall's end, its length brought to the wall's own: left alone where
/// it is within 8% of the path the outline's first point takes.
fn rescaled(
  rows : Array[Array[@geom.HPoint]],
  slope : Array[@geom.HPoint],
) -> Array[@geom.HPoint] raise DressError {
  let far = (j : Int32) => {
    let mut l = 0.0
    for i in 1..<rows.length() {
      l += (point_of(at(at(rows, i), j)) - point_of(at(at(rows, i - 1), j))).len()
    }
    l
  }
  let size = (h : @geom.HPoint) => v3(h.x, h.y, h.z).len()
  let n = slope.length() - 1
  let (la, lb) = (far(0), far(n))
  let (m0, mn) = (size(at(slope, 0)), size(at(slope, n)))
  guard la > 1.0e-7 && lb > 1.0e-7 && m0 > 1.0e-12 && mn > 1.0e-12 else {
    raise NotCovered("a profile whose first point stands still on the path")
  }
  let near = (a : Double, b : Double) => if a < b { a / b } else { b / a }
  if near(m0, la) >= 0.92 && near(mn, lb) >= 0.92 {
    return slope
  }
  guard near(la, lb) >= 0.88 else {
    raise Broken("a profile that is not closed")
  }
  let f = 0.5 * (la / m0 + lb / mn)
  slope.map(h => { ..h, x: h.x * f, y: h.y * f, z: h.z * f, })
}

///|
/// The knots of the section's control points `from ..= to`, both ends of Bézier spans.
fn piece_knots(
  s : Section,
  from : Int32,
  to : Int32,
) -> Array[Double] raise DressError {
  let inner = Array::makei(to - from + s.degree, i => s.knots[from + 1 + i])
  let a = at(inner, 0)
  let b = at(inner, inner.length() - 1)
  [a, ..inner, b]
}

///|
fn strand(
  net : Array[@geom.HPoint],
  knots : Array[Double],
  rational : Bool,
) -> @brep.Curve {
  if rational {
    RationalSpline(knots~, homogeneous=net)
  } else {
    Spline(knots~, points=net.map(point_of))
  }
}

///|
fn sheet(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[@geom.HPoint]],
  rational : Bool,
) -> @brep.Surface {
  if rational {
    RationalSpline(u_knots~, v_knots~, homogeneous=net)
  } else {
    Spline(u_knots~, v_knots~, points=net.map(r => r.map(point_of)))
  }
}
