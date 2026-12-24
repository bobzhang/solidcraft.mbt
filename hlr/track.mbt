// The curves of a drawing and the scene they are drawn in, from `solidcore-hlr/src/hlr.rs`: samples
// of a curve on the screen, its box and its depth, and the boxes of faces that are left out.

///|
/// An edge or a silhouette of one placement, or a part of it, on its way to the paper.
priv struct Track {
  placement : Int32
  curve : C3
  range : Pair
  source : Source
  acc : CurveAccuracy
  /// The faces it lies on.
  own : Array[Int32]
  /// How far the surface a silhouette was traced on may lie from its faces' definition; 0 for an
  /// edge, which is its own curve.
  bound : Double
  /// Hits on its own faces closer than this are the curve's own surface.
  own_eps : Double
  mut samples : Array[(Double, Pair)]
  /// Per chord between samples: how far the exact projected curve is from it.
  mut sags : Array[Double]
  splits : Array[Double]
}

///|
priv struct Ctx {
  defs : Array[Prepared]
  scene : Array[Placement]
  view : View
  eps_own : Double
  eps_other : Double
  scale : Double
  /// The placements' boxes on the screen, and the least depth.
  boxes : Array[(Pair, Pair, Double)]
  /// The boxes on a grid, for many placements.
  index : PlacementIndex?
  mut rays : Int32
  mut transitions : Int32
  max_rays : Int32
  freeform : Bool
}

///|
fn context(
  defs : Array[Prepared],
  scene : Array[Placement],
  view : View,
  opts : Options,
) -> Ctx raise HlrError {
  let boxes = []
  let mut wlo = vec3(MAX, MAX, MAX)
  let mut whi = vec3(-MAX, -MAX, -MAX)
  for p in scene {
    if !p.rigid() {
      raise Invalid("placement (not a rotation and translation)")
    }
    guard defs.get(p.body) is Some(def) else {
      raise Invalid("placement body index")
    }
    let on_screen = Box2::empty()
    let mut dmin = MAX
    for c in corners(def.lo, def.hi) {
      let w = p.apply(c)
      wlo = wlo.min(w)
      whi = whi.max(w)
      on_screen.add(view.screen(w))
      dmin = dmin.fmin(w.dot(view.d))
    }
    boxes.push((on_screen.lo, on_screen.hi, dmin))
  }
  let scale = if scene.is_empty() {
    1.0
  } else {
    (whi - wlo).len().fmax(1.0e-6)
  }
  let eps_other = 1.0e-12 * scale
  {
    defs,
    scene,
    view,
    eps_own: 1.0e-6 * scale,
    eps_other,
    scale,
    boxes,
    index: PlacementIndex::new(boxes, eps_other),
    rays: 0,
    transitions: 0,
    max_rays: opts.max_rays,
    freeform: opts.freeform,
  }
}

///|
/// The centre of the placed bodies' boxes, after checking the placements.
fn scene_centre(
  defs : Array[Prepared],
  scene : Array[Placement],
) -> Vec3 raise HlrError {
  let mut lo = vec3(MAX, MAX, MAX)
  let mut hi = vec3(-MAX, -MAX, -MAX)
  for p in scene {
    if !p.rigid() {
      raise Invalid("placement (not a rotation and translation)")
    }
    guard defs.get(p.body) is Some(def) else {
      raise Invalid("placement body index")
    }
    for c in corners(def.lo, def.hi) {
      let w = p.apply(c + def.offset)
      if !(w.x.abs() <= MAX_COORDINATE &&
        w.y.abs() <= MAX_COORDINATE &&
        w.z.abs() <= MAX_COORDINATE) {
        raise Invalid("scene extent")
      }
      lo = lo.min(w)
      hi = hi.max(w)
    }
  }
  let c = if scene.is_empty() { vec3_zero } else { (lo + hi).scale(0.5) }
  if !finite3(c) {
    raise Invalid("scene extent")
  }
  c
}

///|
/// A track's samples on the screen and, per chord between them, how far the exact projected curve is
/// from it.
fn screen_samples(
  t : Track,
  ctx : Ctx,
) -> (Array[(Double, Pair)], Array[Double]) {
  let view = ctx.view
  guard ctx.scene.get(t.placement) is Some(p) else { return ([], []) }
  let c = t.curve
  let ts = c.breaks().filter(x => x > t.range.0 && x < t.range.1)
  ts.push(t.range.0)
  ts.push(t.range.1)
  ts.sort_by(total_cmp)
  let straight = c is (Line(..) | Polyline(_))
  let per = if straight { 1 } else { 32 }
  let screen = (x : Double) => view.screen(p.apply(c.at(x)))
  let mut samples : Array[(Double, Pair)] = []
  for w in 1..<ts.length() {
    let a = ts[w - 1]
    let b = ts[w]
    for i in 0..<per {
      let x = a + (b - a) * i.to_double() / per.to_double()
      samples.push((x, screen(x)))
    }
  }
  samples.push((t.range.1, screen(t.range.1)))
  // A spline's piece is held by its control points' hull: a parameterisation racing between samples
  // cannot hide a swerve from the chord.
  let gap = (a : (Double, Pair), b : (Double, Pair), middle : Pair) => {
    let mut hull = 0.0
    if c.hull((a.0, b.0)) is Some(h) {
      for x in h {
        hull = hull.fmax(point_segment(view.screen(p.apply(x)), a.1, b.1))
      }
    }
    point_segment(middle, a.1, b.1).fmax(hull)
  }
  // Chords of exact curves are halved until their sag on screen is within the target, so chords stand
  // for the curve closely enough for coincidence and crossing tests.
  if !straight {
    let target = 1.0e-7 * ctx.scale.fmax(1.0)
    for _ in 0..<12 {
      let next = []
      let mut split = false
      for i in 1..<samples.length() {
        let a = samples[i - 1]
        let b = samples[i]
        next.push(a)
        let m = 0.5 * (a.0 + b.0)
        let q = screen(m)
        if gap(a, b, q) > target && next.length() < 65536 {
          next.push((m, q))
          split = true
        }
      }
      if samples.last() is Some(last) {
        next.push(last)
      }
      samples = next
      if !split {
        break
      }
    }
  }
  // A fitted source record stands for the true curve to within its bound, a sampled silhouette's
  // chords to within their measured deviation.
  let fitted = if t.acc is Bounded(tol) { tol } else { 0.0 }
  let sags = []
  for i in 1..<samples.length() {
    let a = samples[i - 1]
    let b = samples[i]
    let own = match c {
      Line(..) => 0.0
      Polyline(_) => if t.acc is Sampled(dev) { dev } else { 0.0 }
      _ => gap(a, b, screen(0.5 * (a.0 + b.0)))
    }
    sags.push(fitted + own)
  }
  (samples, sags)
}

///|
/// The control points of a spline the part `r` depends on, projected: they hold it.
fn C3::holding(self : C3, r : Pair) -> Array[Vec3] {
  if self.hull(r) is Some(h) {
    return h
  }
  guard self is Spline(degree~, knots~, points~, ..) else { return [] }
  let out = []
  for i, h in points {
    if h.w > 0.0 &&
      i + degree + 1 < knots.length() &&
      knots[i] < r.1 &&
      knots[i + degree + 1] > r.0 {
      out.push(vec3(h.x / h.w, h.y / h.w, h.z / h.w))
    }
  }
  out
}

///|
/// The screen box of the curve's part `r` placed by `p`: a line's ends, an arc's ends and its extremes
/// along each screen axis, a spline's control points, a polyline's vertices.
fn screen_box(c : C3, r : Pair, p : Placement, view : View) -> Box2 {
  let s = (q : Vec3) => view.screen(p.apply(q))
  let out = Box2::empty()
  out.add(s(c.at(r.0)))
  out.add(s(c.at(r.1)))
  match c {
    Line(..) => ()
    Arc(x~, y~, r=rad, ..) => {
      // On screen: centre + U cos t + V sin t; each axis peaks where tan t = V_k / U_k.
      let lin = (w : Vec3) => view.screen(p.apply(w) - p.translation)
      let u = lin(x.scale(rad.0))
      let v = lin(y.scale(rad.1))
      for k in 0..<2 {
        let base = @det.atan2(pick(v, k), pick(u, k))
        let first = ((r.0 - base) / PI).ceil()
        for k in 0..<8 {
          let t = base + (first + k.to_double()) * PI
          if t >= r.1 {
            break
          }
          if t > r.0 {
            out.add(s(c.at(t)))
          }
        }
      }
    }
    Spline(..) =>
      for q in c.holding(r) {
        out.add(s(q))
      }
    Polyline(v) =>
      for i, q in v {
        let at = i.to_double()
        if at > r.0 && at < r.1 {
          out.add(s(q))
        }
      }
  }
  out
}

///|
/// An upper bound of the depth along `d` of the curve's part `r` placed by `p`.
fn depth_bound(c : C3, r : Pair, p : Placement, d : Vec3) -> Double {
  let depth = (q : Vec3) => p.apply(q).dot(d)
  let ends = depth(c.at(r.0)).fmax(depth(c.at(r.1)))
  match c {
    Line(..) => ends
    Arc(o~, x~, y~, r=rad, ..) => {
      let dl = p.local_dir(d)
      depth(o) + @det.hypot(rad.0 * x.dot(dl), rad.1 * y.dot(dl))
    }
    Spline(..) => c.holding(r).fold(init=ends, (m, q) => m.fmax(depth(q)))
    Polyline(v) => {
      let mut most = ends
      for i, q in v {
        let at = i.to_double()
        if at > r.0 && at < r.1 {
          most = most.fmax(depth(q))
        }
      }
      most
    }
  }
}

///|
/// A left-out face's box on the screen and the depth of its nearest corner.
priv struct Shadow {
  lo : Pair
  hi : Pair
  near : Double
}

///|
fn shadow_boxes(ctx : Ctx, left_out : Array[Unsupported]) -> Array[Shadow] {
  let out = []
  for u in left_out {
    let p = ctx.scene[u.placement]
    let f = ctx.defs[p.body].faces[u.face]
    let on_screen = Box2::empty()
    let mut near = MAX
    for c in corners(f.lo, f.hi) {
      let w = p.apply(c)
      on_screen.add(ctx.view.screen(w))
      near = near.fmin(w.dot(ctx.view.d))
    }
    out.push({ lo: on_screen.lo, hi: on_screen.hi, near, })
  }
  out
}

///|
/// Whether the box `lo hi` and a shadow's box share some area.
fn Shadow::overlaps(self : Shadow, b : Box2) -> Bool {
  b.lo.0 < self.hi.0 &&
  b.hi.0 > self.lo.0 &&
  b.lo.1 < self.hi.1 &&
  b.hi.1 > self.lo.1
}

///|
/// Boxes on a uniform screen grid, so a curve meets only those near it.
priv struct ShadowIndex {
  list : Array[Shadow]
  grid : Grid2
}

///|
/// A uniform grid of `n` by `n` cells over the screen box `lo hi`, holding numbers.
priv struct Grid2 {
  lo : Pair
  hi : Pair
  cell : Pair
  n : Int32
  buckets : Array[Array[Int32]]
}

///|
fn Grid2::new(b : Box2, n : Int32, least : Double) -> Grid2 {
  let count = n.to_double()
  {
    lo: b.lo,
    hi: b.hi,
    cell: (
      ((b.hi.0 - b.lo.0) / count).fmax(least),
      ((b.hi.1 - b.lo.1) / count).fmax(least),
    ),
    n,
    buckets: Array::makei(n * n, _ => []),
  }
}

///|
fn Grid2::cell_of(self : Grid2, p : Pair) -> (Int32, Int32) {
  let last = (self.n - 1).to_double()
  (
    clamp_to(((p.0 - self.lo.0) / self.cell.0).floor(), 0.0, last).to_int(),
    clamp_to(((p.1 - self.lo.1) / self.cell.1).floor(), 0.0, last).to_int(),
  )
}

///|
/// How many cells per side for `count` things.
fn grid_side(count : Int32, most : Int32) -> Int32 {
  let n = count.to_double().sqrt().ceil().to_int()
  if n < 1 {
    1
  } else if n > most {
    most
  } else {
    n
  }
}

///|
fn ShadowIndex::new(list : Array[Shadow]) -> ShadowIndex raise HlrError {
  let all = Box2::empty()
  for sh in list {
    all.add(sh.lo)
    all.add(sh.hi)
  }
  let n = if list.is_empty() { 1 } else { grid_side(list.length(), 1024) }
  let grid = Grid2::new(all, n, 1.0e-12)
  let mut entries = 0L
  for k, sh in list {
    let a = grid.cell_of(sh.lo)
    let b = grid.cell_of(sh.hi)
    entries += (b.0 - a.0 + 1).to_int64() * (b.1 - a.1 + 1).to_int64()
    if entries > 50_000_000L {
      raise Budget("shadow grid")
    }
    for y in a.1..<=b.1 {
      for x in a.0..<=b.0 {
        grid.buckets[y * n + x].push(k)
      }
    }
  }
  { list, grid, }
}

///|
/// The boxes in the cells the box `b` touches, each once.
fn ShadowIndex::query(self : ShadowIndex, b : Box2) -> Array[Shadow] {
  let g = self.grid
  if self.list.is_empty() ||
    b.hi.0 < g.lo.0 ||
    b.hi.1 < g.lo.1 ||
    b.lo.0 > g.hi.0 ||
    b.lo.1 > g.hi.1 {
    return []
  }
  let from = g.cell_of(b.lo)
  let to = g.cell_of(b.hi)
  let found = []
  for y in from.1..<=to.1 {
    for x in from.0..<=to.0 {
      found.append(g.buckets[y * g.n + x])
    }
  }
  found.sort()
  found.dedup()
  found.map(k => self.list[k])
}

///|
/// Where a track's curve crosses the sides of left-out faces' screen boxes, and the ends of the chords
/// whose curve enters a box that the chord misses.
fn shadow_cuts(t : Track, ctx : Ctx, shadows : ShadowIndex) -> Array[Double] {
  let pl = ctx.scene[t.placement]
  let cuts = []
  for i in 1..<t.samples.length() {
    let a = t.samples[i - 1]
    let b = t.samples[i]
    // The curve's own screen box between the two samples: it can reach past the chord.
    let own = screen_box(t.curve, (a.0, b.0), pl, ctx.view)
    for sh in shadows.query(own) {
      for side in [(0, sh.lo.0), (0, sh.hi.0), (1, sh.lo.1), (1, sh.hi.1)] {
        let (k, edge) = side
        let u = pick(a.1, k)
        if (u - edge) * (pick(b.1, k) - edge) < 0.0 {
          // Where the curve itself crosses the side, not its chord.
          let mut lo = a.0
          let mut hi = b.0
          for _ in 0..<60 {
            let mid = 0.5 * (lo + hi)
            let s = pick(ctx.view.screen(pl.apply(t.curve.at(mid))), k) - edge
            if (s < 0.0) == (u - edge < 0.0) {
              lo = mid
            } else {
              hi = mid
            }
          }
          cuts.push(0.5 * (lo + hi))
        }
      }
      // A curve that enters the box where its chord does not: its stretch becomes a piece of its own.
      if sh.overlaps(own) && box_gap(a.1, b.1, sh.lo, sh.hi) > 0.0 {
        cuts.push(a.0)
        cuts.push(b.0)
      }
    }
  }
  cuts
}

///|
/// Distance between the segment `a b` and the box `lo hi` (zero when they meet).
fn box_gap(a : Pair, b : Pair, lo : Pair, hi : Pair) -> Double {
  let inside = (p : Pair) => {
    p.0 >= lo.0 && p.0 <= hi.0 && p.1 >= lo.1 && p.1 <= hi.1
  }
  if inside(a) || inside(b) {
    return 0.0
  }
  let ring = [(lo.0, lo.1), (hi.0, lo.1), (hi.0, hi.1), (lo.0, hi.1)]
  let side = (p : Pair, q : Pair, r : Pair) => {
    (q.0 - p.0) * (r.1 - p.1) - (q.1 - p.1) * (r.0 - p.0)
  }
  for k in 0..<4 {
    let c = ring[k]
    let d = ring[(k + 1) % 4]
    if side(a, b, c) * side(a, b, d) <= 0.0 &&
      side(c, d, a) * side(c, d, b) <= 0.0 {
      return 0.0
    }
  }
  let to_box = (p : Pair) => {
    let dx = (lo.0 - p.0).fmax(p.0 - hi.0).fmax(0.0)
    let dy = (lo.1 - p.1).fmax(p.1 - hi.1).fmax(0.0)
    @det.hypot(dx, dy)
  }
  let corner = ring.fold(init=MAX, (m, q) => m.fmin(point_segment(q, a, b)))
  to_box(a).fmin(to_box(b)).fmin(corner)
}

///|
/// Whether the piece `r` of a track may lie behind a left-out face, its own faces included: its box
/// overlaps the face's, its middle or a sample lies in it, and its depth can pass the face's nearest
/// point.
fn in_shadow(t : Track, r : Pair, ctx : Ctx, shadows : ShadowIndex) -> Bool {
  if shadows.list.is_empty() {
    return false
  }
  let p = ctx.scene[t.placement]
  let own = screen_box(t.curve, r, p, ctx.view)
  let near = shadows.query(own)
  if near.is_empty() {
    return false
  }
  let inner = t.samples.filter(q => q.0 > r.0 && q.0 < r.1).map(q => q.1)
  let mid = ctx.view.screen(p.apply(t.curve.at(0.5 * (r.0 + r.1))))
  let deepest = depth_bound(t.curve, r, p, ctx.view.d)
  near.any(sh => {
    let within = (s : Pair) => {
      s.0 >= sh.lo.0 && s.0 <= sh.hi.0 && s.1 >= sh.lo.1 && s.1 <= sh.hi.1
    }
    deepest > sh.near &&
    sh.overlaps(own) &&
    (inner.is_empty() || within(mid) || inner.any(within))
  })
}
