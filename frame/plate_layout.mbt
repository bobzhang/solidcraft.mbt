// Planar layout maths for a plate laid over members meeting at a joint, in the plate's plane with the
// joint point at the origin. Ported from `solidcore/crates/cad-geom/src/plate_layout.rs`, operation for
// operation, and `loop_crosses` from `solidcore/crates/solidcore-kernel/src/prism/profile/crossing.rs`
// (References: I. Kåsa, "A circle fitting procedure and its error analysis", IEEE Trans. Instrum. Meas.
// 25(1), 1976: the least-squares circle of `circle_fit`).
//
// A member's body is a `Strip`: a band of its width about a line, from its start out, both ways for a member
// running through the joint. Degenerate input gives an empty result or `None`.

///|
/// Distances (mm) this small are none.
const PLATE_EPS : Double = 1.0e-9

///|
/// Lines whose unit directions' cross product is under this are parallel.
const PLATE_PARALLEL : Double = 1.0e-9

///|
/// A member's body in the plate's plane: the band of `width` about the line `side` along the left normal of
/// the unit `dir`, starting `start` along `dir` (`None`: running both ways).
priv struct Strip {
  dir : @values.Vec2
  side : Double
  width : Double
  start : Double?
}

///|
/// A member end the outline covers: its strip and how far the plate reaches along it.
priv struct Arm {
  strip : Strip
  reach : Double
}

///|
/// How the corners of an outline are cut back: each cut runs between the points `cutback / cos(θ/2)` along
/// the outline either side of a corner of interior angle θ up to `max_angle`, limited to `share` of the
/// outline to the next cut corner either way.
priv struct CornerCut {
  cutback : Double
  max_angle : Double
  share : Double
}

///|
/// How a plate outline is drawn: covered gaps on one circle through the corners or straight, the set-back
/// of the outside edges, and the corner cut.
priv struct OutlineShape {
  arc : Bool
  setback : Double
  cut : CornerCut
}

///|
/// The limits an outline is drawn within: the farthest a corner may be from the joint, the farthest one may
/// sit off the arc edges' circle, the gap (radians) from which on it is open, and the closest two member ends
/// may point.
priv struct OutlineLimits {
  max_reach : Double
  arc_tolerance : Double
  open : Double
  min_gap : Double
}

///|
/// Why `plate_outline` draws no outline.
priv enum OutlineRefused {
  MembersTooClose
  NoPlate
}

///|
/// A plate's outline, counter-clockwise, and what was changed from what was asked.
priv struct PlateOutline {
  boundary : @values.Loop2
  arc_refused : Bool
  cutback_limited : Bool
}

///|
/// One member end around the joint: its angle in [0, 2π), its unit direction and its arm.
priv struct Ray {
  angle : Double
  dir : @values.Vec2
  arm : Arm
}

///|
/// Rust's `f64::signum`.
fn sign_of(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x.reinterpret_as_int64() < 0L {
    -1.0
  } else {
    1.0
  }
}

///|
/// Where the line through `p` along `u` meets the line through `q` along `v`; `None` when they are parallel
/// or not finite.
fn lines_meet(
  p : @values.Vec2,
  u : @values.Vec2,
  q : @values.Vec2,
  v : @values.Vec2,
) -> @values.Vec2? {
  let d = u.cross2(v)
  if d.abs() >= PLATE_PARALLEL {
    Some(p + u.scale((q - p).cross2(v) / d))
  } else {
    None
  }
}

///|
/// The angle of `p` about `c`.
fn angle_about(c : @values.Vec2, p : @values.Vec2) -> Double {
  @det.atan2(p.y - c.y, p.x - c.x)
}

///|
fn triple_product(
  a : (Double, Double, Double),
  b : (Double, Double, Double),
  c : (Double, Double, Double),
) -> Double {
  a.0 * (b.1 * c.2 - b.2 * c.1) +
  a.1 * (b.2 * c.0 - b.0 * c.2) +
  a.2 * (b.0 * c.1 - b.1 * c.0)
}

///|
/// Kåsa's least-squares circle through `points`: its centre, its radius and the farthest any point sits off
/// it. `None` when the normal equations are singular for their scale.
fn circle_fit(points : Array[@values.Vec2]) -> (@values.Vec2, Double, Double)? {
  // Fitted about the points' centroid, for conditioning.
  let n = points.length().to_double()
  let mean = points.fold(init=zero2, (s, p) => s + p).scale(1.0 / n)
  let mut sx = 0.0
  let mut sy = 0.0
  let mut sxx = 0.0
  let mut syy = 0.0
  let mut sxy = 0.0
  let mut sxz = 0.0
  let mut syz = 0.0
  let mut sz = 0.0
  for q in points {
    let p = q - mean
    let z = p.x * p.x + p.y * p.y
    sx += p.x
    sy += p.y
    sxx += p.x * p.x
    syy += p.y * p.y
    sxy += p.x * p.y
    sxz += p.x * z
    syz += p.y * z
    sz += z
  }
  // x² + y² + D x + E y + F = 0, solved for D, E, F by Cramer's rule.
  let det = triple_product((sxx, sxy, sx), (sxy, syy, sy), (sx, sy, n))
  let floor = 1.0e-12 * @det.powi(sxx + syy, 2) * n
  if !(det.abs() > floor) {
    return None
  }
  let (bx, by, bz) = (-sxz, -syz, -sz)
  let d = triple_product((bx, sxy, sx), (by, syy, sy), (bz, sy, n)) / det
  let e = triple_product((sxx, bx, sx), (sxy, by, sy), (sx, bz, n)) / det
  let f = triple_product((sxx, sxy, bx), (sxy, syy, by), (sx, sy, bz)) / det
  let r = fmax(0.25 * (d * d + e * e) - f, 0.0).sqrt()
  let c = mean + v2(-0.5 * d, -0.5 * e)
  let dev = points.fold(init=0.0, (m, p) => fmax(m, ((p - c).len2() - r).abs()))
  Some((c, r, dev))
}

///|
/// `p` moved onto the circle about `c` of radius `r`: along the unit `dir`, to the crossing nearest `p`, when
/// given; radially otherwise. `None` when the line along `dir` misses it.
fn onto_circle(
  c : @values.Vec2,
  r : Double,
  p : @values.Vec2,
  dir : @values.Vec2?,
) -> @values.Vec2? {
  let w = p - c
  guard dir is Some(u) else {
    let t = angle_about(c, p)
    return Some(c + v2(@det.cos(t), @det.sin(t)).scale(r))
  }
  // |w + t u| = r: t² + 2 b t + q = 0.
  let b = w.dot2(u)
  let q = w.dot2(w) - r * r
  let disc = b * b - q
  if !(disc >= 0.0) {
    return None
  }
  let root = disc.sqrt()
  // The root nearest 0 is q over the other, which has no cancellation.
  let far = -b - (if b.reinterpret_as_int64() < 0L { -root } else { root })
  let t = if far.abs() > 0.0 { q / far } else { 0.0 }
  Some(p + u.scale(t))
}

///|
/// The length of a line or an arc; any other piece is taken as its chord.
fn seg_length(s : @values.Seg2) -> Double {
  match s {
    Arc(radius~, sweep~, ..) => (radius * sweep).abs()
    _ => s.start().dist2(s.end())
  }
}

///|
/// The unit tangent of a line or an arc at its parameter `t`; not finite on a point.
fn seg_tangent(s : @values.Seg2, t : Double) -> @values.Vec2 {
  let d = match s {
    Arc(start~, sweep~, ..) => {
      let a = start + sweep * t
      v2(-@det.sin(a), @det.cos(a)).scale(sweep)
    }
    _ => s.end() - s.start()
  }
  d.over(d.len2())
}

///|
/// The part of a line or an arc between its parameters `t0 < t1`; any other piece comes back whole.
fn seg_piece(s : @values.Seg2, t0 : Double, t1 : Double) -> @values.Seg2 {
  match s {
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center~, radius~, start=start + sweep * t0, sweep=sweep * (t1 - t0))
    Line(a~, b~) =>
      Line(
        a=if t0 > 0.0 { s.point_at(t0) } else { a },
        b=if t1 < 1.0 { s.point_at(t1) } else { b },
      )
    other => other
  }
}

///|
/// The parameters, ascending, where a line or an arc crosses the line through `origin` across the unit
/// `normal`, more than `PLATE_EPS` along it from both its ends.
fn line_crossings(
  s : @values.Seg2,
  origin : @values.Vec2,
  normal : @values.Vec2,
) -> Array[Double] {
  let side = (p : @values.Vec2) => (p - origin).dot2(normal)
  let ts = match s {
    Arc(center~, radius~, start~, sweep~) => {
      // The side of the arc's point at angle a is side(center) + radius cos(a - φ).
      let c = -side(center) / radius
      let phi = @det.atan2(normal.y, normal.x)
      let h = @det.acos(c)
      if c.abs() < 1.0 {
        [phi - h, phi + h].map(a => {
          rem_euclid((a - start) * sign_of(sweep), TAU) / sweep.abs()
        })
      } else {
        []
      }
    }
    _ => {
      let (fa, fb) = (side(s.start()), side(s.end()))
      if (fa < -PLATE_EPS && fb > PLATE_EPS) ||
        (fa > PLATE_EPS && fb < -PLATE_EPS) {
        [fa / (fa - fb)]
      } else {
        []
      }
    }
  }
  let len = seg_length(s)
  let kept = ts.filter(t => t * len > PLATE_EPS && (1.0 - t) * len > PLATE_EPS)
  stable_sort(kept, total_cmp)
}

///|
/// The parameter ranges of `s` cut at `ts`, dropping any piece `PLATE_EPS` long or shorter.
fn seg_cuts(s : @values.Seg2, ts : Array[Double]) -> Array[(Double, Double)] {
  let ts = stable_sort(ts, total_cmp)
  let len = seg_length(s)
  let out = []
  let mut from = 0.0
  for t in [..ts, 1.0] {
    if (t - from) * len > PLATE_EPS {
      out.push((from, t))
    }
    from = t
  }
  out
}

///|
/// The distance from `p` to a line or an arc; any other piece is taken as its chord.
fn seg_distance(s : @values.Seg2, p : @values.Vec2) -> Double {
  match s {
    Arc(center~, radius~, start~, sweep~) => {
      let t = rem_euclid((angle_about(center, p) - start) * sign_of(sweep), TAU)
      if t <= sweep.abs() {
        ((p - center).len2() - radius).abs()
      } else {
        fmin(p.dist2(s.start()), p.dist2(s.end()))
      }
    }
    _ => {
      let a = s.start()
      let ab = s.end() - s.start()
      let l2 = ab.dot2(ab)
      let t = if l2 > 0.0 {
        clamp((p - a).dot2(ab) / l2, 0.0, 1.0)
      } else {
        0.0
      }
      p.dist2(a + ab.scale(t))
    }
  }
}

///|
/// The distance from `p` to the strip: its width about its line, from its start out.
fn strip_distance(p : @values.Vec2, s : Strip) -> Double {
  let along = p.dot2(s.dir)
  let across = p.dot2(s.dir.perp()) - s.side
  let dt = match s.start {
    None => 0.0
    Some(start) => fmax(start - along, 0.0)
  }
  let dp = fmax(across.abs() - 0.5 * s.width, 0.0)
  @det.hypot(dt, dp)
}

///|
/// The strip as half-planes, each a point on its line and its outward unit normal: its two side edges, and
/// its start line when it has one.
fn strip_lines(s : Strip) -> Array[(@values.Vec2, @values.Vec2)] {
  let n = s.dir.perp()
  let lines = [
    (n.scale(s.side + 0.5 * s.width), n),
    (n.scale(s.side - 0.5 * s.width), -n),
  ]
  if s.start is Some(start) {
    lines.push((s.dir.scale(start), -s.dir))
  }
  lines
}

///|
/// The point `along` the strip's direction from the origin and `across` its line.
fn strip_point(s : Strip, along : Double, across : Double) -> @values.Vec2 {
  s.dir.scale(along) + s.dir.perp().scale(s.side + across)
}

///|
/// The part of a boundary of lines and arcs where `(p - origin)·normal <= 0`, cut exactly where it crosses
/// the line, each run of kept pieces joined to the next along the line. Empty when what is left bounds no
/// area; a zero or NaN `normal` keeps the whole boundary. A concave boundary whose kept side has two parts
/// comes back as one loop of two lobes joined along the line.
fn clip_half_plane(
  boundary : @values.Loop2,
  origin : @values.Vec2,
  normal : @values.Vec2,
) -> @values.Loop2 {
  let unit = normal.over(normal.len2())
  let kept : Array[@values.Seg2] = []
  for s in boundary.segs {
    let mut t0 = 0.0
    for t1 in [..line_crossings(s, origin, unit), 1.0] {
      // A piece is on one side, but an arc may touch the line at one point: three samples put at least two
      // off it.
      let mut side = @double.neg_infinity
      for f in [0.25, 0.5, 0.75] {
        side = fmax(side, (s.point_at(t0 + (t1 - t0) * f) - origin).dot2(unit))
      }
      if side <= PLATE_EPS {
        kept.push(seg_piece(s, t0, t1))
      }
      t0 = t1
    }
  }
  let segs : Array[@values.Seg2] = []
  for i, s in kept {
    let next = kept[(i + 1) % kept.length()]
    segs.push(s)
    if s.end().dist2(next.start()) > PLATE_EPS {
      segs.push(Line(a=s.end(), b=next.start()))
    }
  }
  let clipped : @values.Loop2 = { segs, }
  // Pieces left only along the line, or a sliver within PLATE_EPS of it, bound no area.
  let area = clipped.signed_area()
  let perimeter = segs.fold(init=0.0, (l, s) => l + seg_length(s))
  if !@values.is_finite(area) || area.abs() <= PLATE_EPS * perimeter {
    return { segs: [], }
  }
  clipped
}

///|
/// A counter-clockwise boundary of lines and arcs with its corners cut back, and whether a cut was limited.
fn cut_corners(
  boundary : @values.Loop2,
  cut : CornerCut,
) -> (@values.Loop2, Bool) {
  let segs = boundary.segs
  let n = segs.length()
  let lens = segs.map(seg_length)
  let per = lens.fold(init=0.0, (a, b) => a + b)
  // Where each segment starts along the outline.
  let pos = []
  let mut at = 0.0
  for l in lens {
    pos.push(at)
    at += l
  }
  let corners : Array[(Double, Double)] = []
  for i in 0..<n {
    let u = seg_tangent(segs[(i + n - 1) % n], 1.0)
    let v = seg_tangent(segs[i], 0.0)
    let theta = @det.acos(clamp((-u).dot2(v), -1.0, 1.0))
    if u.cross2(v) > PLATE_PARALLEL && theta <= cut.max_angle {
      corners.push((pos[i], theta))
    }
  }
  if corners.is_empty() {
    return (boundary, false)
  }
  let gap = (x : Double) => if x > 0.0 { x } else { per }
  let mut limited = false
  let m = corners.length()
  let cuts = []
  for i, c in corners {
    let (p, theta) = c
    let back = gap(rem_euclid(p - corners[(i + m - 1) % m].0, per))
    let fwd = gap(rem_euclid(corners[(i + 1) % m].0 - p, per))
    let lim = cut.share * fmin(back, fwd)
    let d = cut.cutback / @det.cos(0.5 * theta)
    if d > lim {
      limited = true
    }
    let d = fmin(d, lim)
    cuts.push((p - d, p + d))
  }
  let at = (s : Double) => {
    let s = rem_euclid(s, per)
    let mut found = segs[n - 1].end()
    for i in 0..<n {
      if s < pos[i] + lens[i] {
        found = segs[i].point_at((s - pos[i]) / lens[i])
        break
      }
    }
    found
  }
  let out : Array[@values.Seg2] = []
  for i, c in cuts {
    let (a, b) = c
    let next = cuts[(i + 1) % m].0
    out.push(Line(a=at(a), b=at(b)))
    // The outline from this cut to the next, in two passes for the wrap past its start.
    let s0 = rem_euclid(b, per)
    let s1 = s0 + rem_euclid(next - b, per)
    for offset in [0.0, per] {
      for k in 0..<n {
        let lo = pos[k] + offset
        let l = lens[k]
        let from = fmax(s0, lo)
        let to = fmin(s1, lo + l)
        if to - from > PLATE_EPS {
          out.push(seg_piece(segs[k], (from - lo) / l, (to - lo) / l))
        }
      }
    }
  }
  ({ segs: out, }, limited)
}

///|
/// The member ends around the joint, one per arm with a start and two per arm running through, sorted by
/// angle.
fn rays_of(arms : Array[Arm]) -> Array[Ray] {
  let ray = (dir : @values.Vec2, arm : Arm) => {
    let angle = rem_euclid(@det.atan2(dir.y, dir.x), TAU)
    ({ angle: if angle < TAU { angle } else { 0.0 }, dir, arm, } : Ray)
  }
  let rays = []
  for a in arms {
    rays.push(ray(a.strip.dir, a))
    if a.strip.start is None {
      rays.push(ray(-a.strip.dir, a))
    }
  }
  stable_sort(rays, (a, b) => total_cmp(a.angle, b.angle))
}

///|
/// A ray's corner: at its reach along the ray, moved by the strip's `side` along the strip's own left normal,
/// and out to the strip's edge on an open side.
fn ray_corner(r : Ray, open_before : Bool, open_after : Bool) -> @values.Vec2 {
  let s = r.arm.strip
  let base = r.dir.scale(r.arm.reach) + s.dir.perp().scale(s.side)
  let half = 0.5 * s.width
  if open_before {
    base - r.dir.perp().scale(half)
  } else if open_after {
    base + r.dir.perp().scale(half)
  } else {
    base
  }
}

///|
/// The circle arc edges follow: through two corners, centred where the members' lines through them meet;
/// through more, Kåsa's fit. `None` when a corner sits `tolerance` or more off it, or the corners don't go
/// once counter-clockwise round its centre.
fn arc_circle(
  rays : Array[Ray],
  corners : Array[@values.Vec2],
  tolerance : Double,
) -> (@values.Vec2, Double)? {
  let (c, r, dev) = match (rays, corners) {
    ([r0, r1], [a, b]) => {
      guard lines_meet(a, r0.dir, b, r1.dir) is Some(c) else { return None }
      let (ra, rb) = ((a - c).len2(), (b - c).len2())
      (c, ra, (ra - rb).abs())
    }
    _ => {
      guard circle_fit(corners) is Some(found) else { return None }
      found
    }
  }
  let mut turn = 0.0
  for i, a in corners {
    let b = corners[(i + 1) % corners.length()]
    turn += rem_euclid(angle_about(c, b) - angle_about(c, a), TAU)
  }
  if dev < tolerance && turn <= TAU + 1.0e-9 {
    Some((c, r))
  } else {
    None
  }
}

///|
/// The plate's outline round the arms at a joint: each arm's end is a ray from the joint, two for an arm
/// running through it. The gap from one ray to the next is covered when it's under `limits.open`: a straight
/// edge, or an arc of the one circle through the corners. An open gap follows both strips' outside edges to
/// where they meet, or runs straight when they are parallel or meet too far out. A set-back clips the outline
/// by each open gap's outside edges, and a positive cut-back then cuts the corners.
fn plate_outline(
  arms : Array[Arm],
  shape : OutlineShape,
  limits : OutlineLimits,
) -> Result[PlateOutline, OutlineRefused] {
  let widest = arms.fold(init=0.0, (w, a) => fmax(w, a.strip.width))
  let rays = rays_of(arms)
  let n = rays.length()
  let open = []
  for i, r in rays {
    let span = rem_euclid(rays[(i + 1) % n].angle - r.angle, TAU)
    if span < limits.min_gap {
      return Err(MembersTooClose)
    }
    open.push(span >= limits.open)
  }
  // Each ray's open sides: before it and after it.
  let before = (i : Int32) => open[(i + n - 1) % n]
  let mut corners = Array::makei(n, i => ray_corner(rays[i], before(i), open[i]))
  let mut arc_refused = false
  let mut circle : (@values.Vec2, Double)? = None
  if shape.arc {
    if arc_circle(rays, corners, limits.arc_tolerance) is Some((c, radius)) {
      let moved = []
      for i, p in corners {
        let dir = if before(i) || open[i] { Some(rays[i].dir) } else { None }
        if onto_circle(c, radius, p, dir) is Some(q) {
          moved.push(q)
        }
      }
      if moved.length() == n {
        corners = moved
        circle = Some((c, radius))
      }
    }
    arc_refused = circle is None
  }
  let segs : Array[@values.Seg2] = []
  // Each open gap's outside edges: a point on each and its outward normal.
  let outside = []
  for i in 0..<n {
    let (r, a) = (rays[i], corners[i])
    let (rn, b) = (rays[(i + 1) % n], corners[(i + 1) % n])
    if open[i] {
      outside.push((a, r.dir.perp()))
      outside.push((b, -rn.dir.perp()))
      // Nearly parallel edges meet far away: no spike, a straight edge as if parallel.
      match lines_meet(a, r.dir, b, rn.dir) {
        Some(x) if x.len2() <= limits.max_reach + widest => {
          segs.push(Line(a~, b=x))
          segs.push(Line(a=x, b~))
        }
        _ => segs.push(Line(a~, b~))
      }
    } else if circle is Some((center, radius)) {
      let start = angle_about(center, a)
      segs.push(
        Arc(
          center~,
          radius~,
          start~,
          sweep=rem_euclid(angle_about(center, b) - start, TAU),
        ),
      )
    } else {
      segs.push(Line(a~, b~))
    }
  }
  let mut boundary : @values.Loop2 = { segs, }
  let no_plate = (l : @values.Loop2) => !(l.signed_area() > 0.0)
  if no_plate(boundary) {
    return Err(NoPlate)
  }
  if shape.setback > 0.0 {
    for o in outside {
      let (p, m) = o
      boundary = clip_half_plane(boundary, p - m.scale(shape.setback), m)
    }
  }
  let mut cutback_limited = false
  if shape.cut.cutback > 0.0 {
    let (cut, limited) = cut_corners(boundary, shape.cut)
    boundary = cut
    cutback_limited = limited
  }
  if no_plate(boundary) {
    return Err(NoPlate)
  }
  Ok({ boundary, arc_refused, cutback_limited, })
}

///|
/// `boundary` cut where it crosses any strip's side edges or start line, each piece with the first strip
/// whose region holds its midpoint, in boundary order.
#warnings("-unused_value")
fn boundary_runs(
  strips : Array[Strip],
  boundary : @values.Loop2,
) -> Array[(@values.Seg2, Int32?)] {
  let lines = []
  for s in strips {
    lines.append(strip_lines(s))
  }
  let pieces = []
  for s in boundary.segs {
    let ts = []
    for l in lines {
      ts.append(line_crossings(s, l.0, l.1))
    }
    for cut in seg_cuts(s, ts) {
      let (t0, t1) = cut
      let mid = s.point_at(0.5 * (t0 + t1))
      let on = strips.search_by(q => strip_distance(mid, q) <= PLATE_EPS)
      pieces.push((seg_piece(s, t0, t1), on))
    }
  }
  pieces
}

///|
/// Each strip's side edges inside `boundary`, outside the other strips, and more than `clear` from the
/// boundary: per strip, its member index, each run and the run's length.
#warnings("-unused_value")
fn overhang_pieces(
  strips : Array[Strip],
  reaches : Array[Double],
  boundary : @values.Loop2,
  clear : Double,
) -> Array[(Int32, @values.Seg2, Double)] {
  let out = []
  for mi, m in strips {
    guard reaches.get(mi) is Some(reach) else { break }
    let n = m.dir.perp()
    let t1 = 1.5 * (reach + m.width)
    let t0 = m.start.unwrap_or(-t1)
    if t1 <= t0 {
      continue
    }
    let others = []
    for qi, q in strips {
      if qi != mi {
        others.push(q)
      }
    }
    let lines = []
    for q in others {
      lines.append(strip_lines(q))
    }
    for edge in [0.5, -0.5] {
      let off = n.scale(m.side + edge * m.width)
      let line : @values.Seg2 = Line(
        a=m.dir.scale(t0) + off,
        b=m.dir.scale(t1) + off,
      )
      let along = (p : @values.Vec2) => (p.dot2(m.dir) - t0) / (t1 - t0)
      let ts = []
      for l in lines {
        ts.append(line_crossings(line, l.0, l.1))
      }
      for s in boundary.segs {
        for t in line_crossings(s, off, n) {
          ts.push(along(s.point_at(t)))
        }
        // Corners on the line, which crossings leave out.
        for p in [s.start(), s.end()] {
          if (p - off).dot2(n).abs() <= PLATE_EPS {
            ts.push(along(p))
          }
        }
      }
      let runs = []
      let mut cur : (Double, Double)? = None
      for cut in seg_cuts(line, ts.filter(t => t > 0.0 && t < 1.0)) {
        let (a, b) = cut
        let mid = line.point_at(0.5 * (a + b))
        let keep = @profile.Loop2Geom::contains(boundary, mid) &&
          boundary.segs.all(s => seg_distance(s, mid) > clear) &&
          others.all(q => strip_distance(mid, q) > PLATE_EPS)
        if keep {
          cur = Some((if cur is Some((a0, _)) { a0 } else { a }, b))
        } else if cur is Some(run) {
          runs.push(run)
          cur = None
        }
      }
      if cur is Some(run) {
        runs.push(run)
      }
      for run in runs {
        let s = seg_piece(line, run.0, run.1)
        out.push((mi, s, seg_length(s)))
      }
    }
  }
  out
}

///|
/// Whether a hole centre is inside `boundary`, at least `edge` from it and at least `clear` from each of
/// `others`, each with `PLATE_EPS` slack. `within` is `boundary` ready to test many points (`tested`).
fn hole_point_valid(
  p : @values.Vec2,
  boundary : @values.Loop2,
  within : @profile.PreparedRegion2,
  edge : Double,
  others : Array[Strip],
  clear : Double,
) -> Bool {
  others.all(q => strip_distance(p, q) >= clear - PLATE_EPS) &&
  boundary.segs.all(s => seg_distance(s, p) >= edge - PLATE_EPS) &&
  within.contains(p)
}

///|
/// Kept back (mm) of how far a hole centre is from being the other: more than the tolerance outlines are tested
/// at and all rounding.
const MARGIN_KEPT : Double = 0.01

///|
/// `hole_point_valid`, and a distance within which it is the same for every point: each of its limits is a
/// distance, which changes by no more than the point moves.
fn hole_point_margin(
  p : @values.Vec2,
  boundary : @values.Loop2,
  within : @profile.PreparedRegion2,
  edge : Double,
  others : Array[Strip],
  clear : Double,
) -> (Bool, Double) {
  let mut spare = @double.infinity
  for q in others {
    let d = strip_distance(p, q)
    if !(d >= clear - PLATE_EPS) {
      return (false, clear - PLATE_EPS - d)
    }
    spare = fmin(spare, d - (clear - PLATE_EPS))
  }
  let mut near = @double.infinity
  for s in boundary.segs {
    let d = seg_distance(s, p)
    if d.is_nan() {
      return (false, 0.0)
    }
    near = fmin(near, d)
  }
  if !(near >= edge - PLATE_EPS) {
    return (false, edge - PLATE_EPS - near)
  }
  if !within.contains(p) {
    return (false, near)
  }
  (true, fmin(spare, near - (edge - PLATE_EPS)))
}

///|
/// The outline ready to test many points: `Loop2Geom::contains` makes its polyline again for each, thousands
/// of times for one line of holes.
fn tested(boundary : @values.Loop2) -> @profile.PreparedRegion2 {
  let region : @values.Region2 = { outer: boundary, holes: [], }
  @profile.Region2Geom::prepared(region)
}

///|
/// The runs along the strip of hole centres `across` its line that pass `hole_point_valid`, sampled at
/// `lo + i * step`.
fn hole_runs(
  s : Strip,
  across : Double,
  lo : Double,
  step : Double,
  samples : Int32,
  boundary : @values.Loop2,
  edge : Double,
  others : Array[Strip],
  clear : Double,
) -> Array[(Double, Double)] {
  let runs = []
  let mut cur : (Double, Double)? = None
  let within = tested(boundary)
  let mut i = 0
  while i < samples {
    let along = lo + i.to_double() * step
    let (valid, far) = hole_point_margin(
      strip_point(s, along, across),
      boundary,
      within,
      edge,
      others,
      clear,
    )
    // The samples so near this one that they can only be the same.
    let same = if far > step + MARGIN_KEPT {
      let k = ((far - MARGIN_KEPT) / step).floor()
      if k < (samples - 1 - i).to_double() {
        k.to_int()
      } else {
        samples - 1 - i
      }
    } else {
      0
    }
    if valid {
      let last = lo + (i + same).to_double() * step
      cur = Some((if cur is Some((a, _)) { a } else { along }, last))
    } else if cur is Some(run) {
      runs.push(run)
      cur = None
    }
    i = i + same + 1
  }
  if cur is Some(run) {
    runs.push(run)
  }
  runs
}

///|
/// The part of `boundary` lying on the strip: clipped by its side edges and its start line.
fn strip_contact(boundary : @values.Loop2, s : Strip) -> @values.Loop2 {
  clip_by(boundary, strip_lines(s))
}

///|
fn clip_by(
  boundary : @values.Loop2,
  lines : Array[(@values.Vec2, @values.Vec2)],
) -> @values.Loop2 {
  lines.fold(init=boundary, (l, o) => clip_half_plane(l, o.0, o.1))
}

///|
/// The part of `boundary` on the strip `own`, less every strip of `nearer`, as disjoint non-empty pieces: for
/// each of `nearer`, every piece is replaced by its clips past that strip's left side edge, past its right
/// one, and its band behind its start line.
fn packer_pieces(
  boundary : @values.Loop2,
  own : Strip,
  nearer : Array[Strip],
) -> Array[@values.Loop2] {
  let mut pieces = [strip_contact(boundary, own)].filter(p => !p.segs.is_empty())
  for q in nearer {
    let n = q.dir.perp()
    let half = 0.5 * q.width
    let outside = [
      [(n.scale(q.side + half), -n)],
      [(n.scale(q.side - half), n)],
    ]
    if q.start is Some(start) {
      let sides = strip_lines(q)
      outside.push([sides[0], sides[1], (q.dir.scale(start), q.dir)])
    }
    let next = []
    for p in pieces {
      for lines in outside {
        let c = clip_by(p, lines)
        if !c.segs.is_empty() {
          next.push(c)
        }
      }
    }
    pieces = next
  }
  pieces
}

///|
/// How far a plane's axes may be from unit length and square to each other.
const PLATE_ORTHONORMAL : Double = 1.0e-12

///|
/// The point at `q` in `p`, `level` along its normal.
fn plane_point(
  p : @values.Plane,
  q : @values.Vec2,
  level : Double,
) -> @values.Vec3 {
  p.to_world(q) + p.x.cross(p.y).scale(level)
}

///|
/// Whether a plane's origin and axes are finite and its axes of unit length and square to each other.
fn plane_is_orthonormal(p : @values.Plane) -> Bool {
  [p.origin, p.x, p.y].all(v => {
    @values.is_finite(v.x) && @values.is_finite(v.y) && @values.is_finite(v.z)
  }) &&
  (p.x.len() - 1.0).abs() <= PLATE_ORTHONORMAL &&
  (p.y.len() - 1.0).abs() <= PLATE_ORTHONORMAL &&
  p.x.dot(p.y).abs() <= PLATE_ORTHONORMAL
}

///|
/// Why a line has no place in a plane.
priv enum LineInPlane {
  NoLength
  NotParallel
}

///|
/// The line from `a` to `b` in the plane `p`: its two ends' coordinates in it and its unit direction there,
/// when its unit direction rises out of the plane by at most `flat`.
fn line_in_plane(
  p : @values.Plane,
  a : @values.Vec3,
  b : @values.Vec3,
  flat : Double,
) -> Result[(@values.Vec2, @values.Vec2, @values.Vec2), LineInPlane] {
  let d = b - a
  let l = d.len()
  if !(@values.is_finite(l) && l > 0.0) {
    return Err(NoLength)
  }
  let u = d.scale(1.0 / l)
  if u.dot(p.x.cross(p.y)).abs() > flat {
    return Err(NotParallel)
  }
  // Nearly unit already: u lies in the plane to within `flat`.
  let u2 = v2(u.dot(p.x), u.dot(p.y))
  Ok((p.local_of(a), p.local_of(b), u2.over(u2.len2())))
}

///|
/// How the line from `a` to `b`, of unit direction `u`, sits at the origin, to within `tol`: its direction
/// away from the origin and whether it runs through it.
fn line_at_origin(
  a : @values.Vec2,
  b : @values.Vec2,
  u : @values.Vec2,
  tol : Double,
) -> (@values.Vec2, Bool)? {
  if ![a.x, a.y, b.x, b.y, u.x, u.y, tol].all(@values.is_finite) {
    return None
  }
  if a.cross2(u).abs() <= tol && a.dot2(u) < -tol && b.dot2(u) > tol {
    Some((u, true))
  } else if a.len2() <= tol {
    Some((u, false))
  } else if b.len2() <= tol {
    Some((-u, false))
  } else {
    None
  }
}

///|
/// The frame at `p`'s origin with x along the in-plane unit `dir`, y its left normal in the plane and z the
/// plane's normal (`member_frame`, which gives the map into it).
fn member_frame(p : @values.Plane, dir : @values.Vec2) -> @values.Plane {
  let z = p.x.cross(p.y)
  let x = p.x.scale(dir.x) + p.y.scale(dir.y)
  { origin: p.origin, x, y: z.cross(x), }
}

///|
/// `p` moved `by` along its normal, its axes kept.
fn lifted_plane(p : @values.Plane, by : Double) -> @values.Plane {
  { ..p, origin: plane_point(p, zero2, by), }
}

///|
/// The mean of the pairwise meets of `lines` (each its two ends and its unit direction), parallel pairs
/// skipped; `None` when no pair meets.
fn meets_mean(
  lines : Array[(@values.Vec2, @values.Vec2, @values.Vec2)],
) -> @values.Vec2? {
  let mut sum = zero2
  let mut count = 0.0
  for i, l in lines {
    for j in (i + 1)..<lines.length() {
      if lines_meet(l.0, l.2, lines[j].0, lines[j].2) is Some(x) {
        sum = sum + x
        count += 1.0
      }
    }
  }
  if count > 0.0 {
    Some(sum.scale(1.0 / count))
  } else {
    None
  }
}

///|
/// Whether every one of `lines` passes within `tol` of `q`, as an infinite line.
fn lines_pass_near(
  lines : Array[(@values.Vec2, @values.Vec2, @values.Vec2)],
  q : @values.Vec2,
  tol : Double,
) -> Bool {
  lines.all(l => (q - l.0).cross2(l.2).abs() <= tol)
}

///|
/// Whether any two of `points` are no more than `d` apart.
fn any_pair_within(points : Array[@values.Vec2], d : Double) -> Bool {
  for i, a in points {
    for j in (i + 1)..<points.length() {
      if a.dist2(points[j]) <= d {
        return true
      }
    }
  }
  false
}

///|
/// A circle of `radius` about each of `centres`, clockwise: one full arc from angle 0. None for a radius that
/// is not positive and finite.
fn circle_loops(
  centres : Array[@values.Vec2],
  radius : Double,
) -> Array[@values.Loop2] {
  if !(radius > 0.0 && @values.is_finite(radius)) {
    return []
  }
  centres.map(center => {
    ({ segs: [Arc(center~, radius~, start=0.0, sweep=-TAU)], } : @values.Loop2)
  })
}

///|
/// Whether a closed loop of lines and arcs crosses or touches itself anywhere but where neighbours join
/// (`loop_crosses`): two sides within `tol` of each other meet.
fn loop_crosses(segs : Array[@values.Seg2], tol : Double) -> Bool {
  let n = segs.length()
  for i in 0..<n {
    for j in (i + 1)..<n {
      let joins = []
      if j == i + 1 {
        joins.push(segs[i].end())
      }
      if i == 0 && j + 1 == n {
        joins.push(segs[i].start())
      }
      for p in sides_meet(segs[i], segs[j], joins, tol) {
        if joins.all(v => p.dist2(v) > tol) {
          return true
        }
      }
    }
  }
  false
}

///|
/// Where two lines or arcs meet, and their ends within `tol` of the other (`meets`). Where both end at one of
/// `joins`, that join is one meeting and the other comes from it.
fn sides_meet(
  a : @values.Seg2,
  b : @values.Seg2,
  joins : Array[@values.Vec2],
  tol : Double,
) -> Array[@values.Vec2] {
  let ends = [a.start(), a.end(), b.start(), b.end()]
  let ends_at = (s : @values.Seg2, j : @values.Vec2) => {
    s.start().dist2(j) <= tol || s.end().dist2(j) <= tol
  }
  let join = joins.iter().find_first(j => ends_at(a, j) && ends_at(b, j))
  let candidates = match (a, b) {
    (Line(a=p, b=q), Line(a=r, b=s)) => line_line(p, q, r, s, tol)
    (Line(a=p, b=q), Arc(center~, radius~, ..))
    | (Arc(center~, radius~, ..), Line(a=p, b=q)) =>
      match join {
        Some(j) => line_circle_from(p, q, center, j, tol)
        None => line_circle(p, q, center, radius)
      }
    (Arc(center=c1, radius=r1, ..), Arc(center=c2, radius=r2, ..)) =>
      if c1.dist2(c2) <= tol && (r1 - r2).abs() <= tol {
        // one circle: the arcs meet where an end of one lies on the other
        ends
      } else if join is Some(j) {
        circle_circle_from(c1, c2, j)
      } else {
        circle_circle(c1, r1, c2, r2)
      }
    _ => []
  }
  // and an end of one within `tol` of the other
  [..candidates, ..ends].filter(p => on_side(a, p, tol) && on_side(b, p, tol))
}

///|
/// Whether `p` lies on a line or an arc, within `tol` (`on_seg`, `on_arc`).
fn on_side(s : @values.Seg2, p : @values.Vec2, tol : Double) -> Bool {
  match s {
    Line(a~, b~) => {
      let d = b - a
      let len2 = d.dot2(d)
      if len2 == 0.0 {
        return p.dist2(a) <= tol
      }
      let t = (p - a).dot2(d) / len2
      p.dist2(a + d.scale(clamp(t, 0.0, 1.0))) <= tol
    }
    Arc(center~, radius~, start~, sweep~) => {
      if !((p.dist2(center) - radius).abs() <= tol) {
        return false
      }
      let d = p - center
      let ang = @det.atan2(d.y, d.x)
      let t = if sweep >= 0.0 {
        rem_euclid(ang - start, TAU)
      } else {
        rem_euclid(start - ang, TAU)
      }
      let slack = tol / radius
      t <= sweep.abs() + slack || t >= TAU - slack
    }
    _ => false
  }
}

///|
fn line_line(
  p : @values.Vec2,
  q : @values.Vec2,
  r : @values.Vec2,
  s : @values.Vec2,
  tol : Double,
) -> Array[@values.Vec2] {
  let (d1, d2) = (q - p, s - r)
  let den = d1.x * d2.y - d1.y * d2.x
  let scale = d1.len2() * d2.len2()
  if den.abs() <= 1.0e-14 * scale {
    // parallel: they meet only if they lie on one line, at the ends of the overlap
    let off = (r - p).x * d1.y - (r - p).y * d1.x
    if off.abs() <= tol * d1.len2() {
      return [p, q, r, s]
    }
    return []
  }
  let w = r - p
  let t = (w.x * d2.y - w.y * d2.x) / den
  [p + d1.scale(t)]
}

///|
fn line_circle(
  p : @values.Vec2,
  q : @values.Vec2,
  c : @values.Vec2,
  r : Double,
) -> Array[@values.Vec2] {
  let d = q - p
  let f = p - c
  let a = d.dot2(d)
  if a == 0.0 {
    return []
  }
  let b = 2.0 * f.dot2(d)
  let cc = f.dot2(f) - r * r
  let disc = b * b - 4.0 * a * cc
  if disc < 0.0 {
    // a near miss within rounding counts as touching at the foot of the centre
    return [p + d.scale(-b / (2.0 * a))]
  }
  let root = disc.sqrt()
  [p + d.scale((-b - root) / (2.0 * a)), p + d.scale((-b + root) / (2.0 * a))]
}

///|
/// Where the line meets the circle about `c` through `join`, an end of the line: the join, and the other root
/// from the roots' sum.
fn line_circle_from(
  p : @values.Vec2,
  q : @values.Vec2,
  c : @values.Vec2,
  join : @values.Vec2,
  tol : Double,
) -> Array[@values.Vec2] {
  let d = q - p
  let a = d.dot2(d)
  if a == 0.0 {
    return []
  }
  let t1 = if p.dist2(join) <= tol { 0.0 } else { 1.0 }
  let t2 = -2.0 * (p - c).dot2(d) / a - t1
  [p + d.scale(t1), p + d.scale(t2)]
}

///|
fn circle_circle(
  c1 : @values.Vec2,
  r1 : Double,
  c2 : @values.Vec2,
  r2 : Double,
) -> Array[@values.Vec2] {
  let d = c2 - c1
  let dist = d.len2()
  if dist == 0.0 {
    return []
  }
  let a = (dist * dist + r1 * r1 - r2 * r2) / (2.0 * dist)
  let h2 = r1 * r1 - a * a
  let u = d.scale(1.0 / dist)
  let mid = c1 + u.scale(a)
  if h2 < 0.0 {
    // a near miss within rounding counts as touching on the line of centres
    return [mid]
  }
  let h = h2.sqrt()
  let n = v2(-u.y, u.x)
  [mid + n.scale(h), mid - n.scale(h)]
}

///|
/// Where the circles about `c1` and `c2` that both pass through `join` meet: the join, and its mirror image
/// across the line of their centres.
fn circle_circle_from(
  c1 : @values.Vec2,
  c2 : @values.Vec2,
  join : @values.Vec2,
) -> Array[@values.Vec2] {
  let d = c2 - c1
  let len2 = d.dot2(d)
  if len2 == 0.0 {
    return []
  }
  let w = join - c1
  let foot = c1 + d.scale(w.dot2(d) / len2)
  [join, foot.scale(2.0) - join]
}
