// Voronoi cells of a cell grid: irregular convex cells around the hexagonal grid's centres, each
// centre moved by a pseudo-random offset. Ported from
// `crates/feature-cell-grid/src/voronoi.rs`, whose comment explains the rules.

///|
/// Rings of lattice neighbours a cell is cut against.
const VORONOI_RINGS : Int32 = 3

///|
/// Sides shorter than this (mm) and corners turning less than this (radians) are left out.
const ROUND_TOL : Double = 1.0e-6

///|
/// Two lines that turn away from the field by less than this (radians) are lengthened until they
/// meet when the outline is moved in; a sharper corner gets an arc.
const MITER_MOST : Double = 0.05

///|
/// A trimmed cell may come this much (mm) nearer the outline as drawn than one web.
const RIM_TOL : Double = 1.0e-6

///|
/// The splitmix64 finaliser.
fn mix64(x : UInt64) -> UInt64 {
  let x = x ^ (x >> 30)
  let x = x * 0xbf58476d1ce4e5b9UL
  let x = x ^ (x >> 27)
  let x = x * 0x94d049bb133111ebUL
  x ^ (x >> 31)
}

///|
/// A hash's top bits as a fraction in `[0, 1)`.
fn hash_unit(h : UInt64) -> Double {
  (h >> 11).to_double() / 9007199254740992.0
}

///|
/// Site `(i, j)` in the lattice frame.
fn CellGridSpec::site(
  self : CellGridSpec,
  lat : Lattice,
  i : Int64,
  j : Int64,
) -> @values.Vec2 {
  let c = lat.center(i, j)
  if self.irregularity <= 0.0 {
    return c
  }
  let h = mix64(
    mix64(mix64(self.seed) ^ i.reinterpret_as_uint64()) ^
    j.reinterpret_as_uint64(),
  )
  let angle = @values.TAU * hash_unit(h)
  // The square root spreads the sites evenly over the disc they may move in.
  let reach = hash_unit(mix64(h)).sqrt() * self.irregularity * lat.p / 2.0
  c + unit2(angle).scale(reach)
}

///|
/// Cell `(i, j)` in the lattice frame, counter-clockwise; `None` when the web leaves nothing of
/// it.
fn CellGridSpec::cell_polygon(
  self : CellGridSpec,
  lat : Lattice,
  i : Int64,
  j : Int64,
) -> Array[@values.Vec2]? {
  let s = self.site(lat, i, j)
  let reach = 4.0 * lat.p
  let mut poly = [
    (-reach, -reach),
    (reach, -reach),
    (reach, reach),
    (-reach, reach),
  ].map(d => s + @values.vec2(d.0, d.1))
  let rings = VORONOI_RINGS
  for di in -rings..<=rings {
    for dj in -rings..<=rings {
      // The hexagonal distance of the neighbour: its ring.
      let ring = fmax_int(fmax_int(di.abs(), dj.abs()), (di + dj).abs())
      if ring == 0 || ring > rings {
        continue
      }
      let t = self.site(lat, i + di.to_int64(), j + dj.to_int64())
      guard (s - t).normalized() is Some(n) else { continue }
      // The side of the bisector towards `s`, half a web in from it.
      poly = clip_halfplane(poly, n, n.dot((s + t).over(2.0)) + lat.w / 2.0)
      if poly.length() < 3 {
        return None
      }
    }
  }
  Some(poly)
}

///|
/// The distance from the convex polygon's centroid to its nearest side.
fn centroid_clearance(poly : Array[@values.Vec2]) -> Double {
  let n = poly.length()
  let c = poly_centroid(poly)
  let mut out = @double.infinity
  for k, a in poly {
    if (poly[ring_next(k, n)] - a).normalized() is Some(d) {
      out = fmin(out, d.cross(c - a))
    }
  }
  out
}

///|
/// The polygon without the corners that end a side too short, or turn too little, to build.
fn without_slivers(poly : Array[@values.Vec2]) -> Array[@values.Vec2] {
  let pts : Array[@values.Vec2] = []
  for p in poly {
    if !(pts.last() is Some(q) && !(apart2(q, p) > ROUND_TOL)) {
      pts.push(p)
    }
  }
  while pts.length() > 1 && apart2(pts[0], pts[pts.length() - 1]) <= ROUND_TOL {
    ignore(pts.pop())
  }
  let n = pts.length()
  let out = []
  for k, at in pts {
    guard (at - pts[ring_prev(k, n)]).normalized() is Some(u) &&
      (pts[ring_next(k, n)] - at).normalized() is Some(v) else {
      continue
    }
    if @det.atan2(u.cross(v), u.dot(v)).abs() > ROUND_TOL {
      out.push(at)
    }
  }
  out
}

///|
/// A convex polygon with its corners rounded: the points within `r` of its core.
priv struct RoundedCell {
  core : GridConvex
  r : Double
  pieces : Array[GridPiece]
  area : Double
}

///|
/// The radius is at most nine tenths of the centroid's clearance. `None` when no core is left.
fn RoundedCell::new(poly : Array[@values.Vec2], r : Double) -> RoundedCell? {
  let r = fmin(r, centroid_clearance(poly) * 0.9)
  if !(r > ROUND_TOL) {
    return None
  }
  let n = poly.length()
  let mut core = poly
  for k, a in poly {
    guard (poly[ring_next(k, n)] - a).normalized() is Some(d) else {
      return None
    }
    let inward = @values.vec2(-d.y, d.x)
    core = clip_halfplane(core, inward, inward.dot(a) + r)
  }
  guard GridConvex::new(without_slivers(core)) is Some(core) else {
    return None
  }
  let m = core.pts.length()
  let outward = []
  for k, a in core.pts {
    guard (core.pts[ring_next(k, m)] - a).normalized() is Some(d) else {
      return None
    }
    outward.push(@values.vec2(d.y, -d.x))
  }
  let pieces = []
  let mut perimeter = 0.0
  for k, a in core.pts {
    let b = core.pts[ring_next(k, m)]
    let (n0, n1) = (outward[k], outward[ring_next(k, m)])
    perimeter += apart2(a, b)
    pieces.push(GridPiece::line(a + n0.scale(r), b + n0.scale(r)))
    // The corner at `b`, from this side's normal round to the next side's.
    let sweep = @det.atan2(n0.cross(n1), n0.dot(n1))
    pieces.push(GridPiece::arc(b, r, angle2(n0), sweep))
  }
  let area = poly_area(core.pts) + perimeter * r + @values.TAU / 2.0 * r * r
  Some({ core, r, pieces, area, })
}

///|
fn RoundedCell::cell(self : RoundedCell) -> FreeCell {
  Rounded(self.core, self.r, self.pieces)
}

///|
/// The piece moved `w` to its left (`None` for an arc whose radius the move uses up).
fn GridPiece::moved_left(self : GridPiece, w : Double) -> GridPiece? {
  match self {
    Line(a~, b~, ..) =>
      (b - a)
      .normalized()
      .map(d => {
        let n = @values.vec2(-d.y, d.x).scale(w)
        GridPiece::line(a + n, b + n)
      })
    Arc(c~, r~, a0~, sweep~, ..) => {
      // A counter-clockwise arc has its centre on the left.
      let r = if sweep >= 0.0 { r - w } else { r + w }
      if r > ROUND_TOL {
        Some(GridPiece::arc(c, r, a0, sweep))
      } else {
        None
      }
    }
  }
}

///|
/// The moved piece between the points `from` and `to` on it; `None` when nothing of it is left
/// that runs the way it did.
fn GridPiece::between(
  self : GridPiece,
  from : @values.Vec2,
  to : @values.Vec2,
) -> GridPiece? {
  match self {
    Line(a~, b~, ..) =>
      if (b - a).normalized() is Some(d) && (to - from).dot(d) > ROUND_TOL {
        Some(GridPiece::line(from, to))
      } else {
        None
      }
    Arc(c~, r~, a0~, sweep~, ..) => {
      let turn = if sweep.is_nan() {
        sweep
      } else if sweep.reinterpret_as_int64() < 0L {
        -1.0
      } else {
        1.0
      }
      // How far round the arc a point is, from just before its start to just past its end.
      let along = (x : @values.Vec2) => {
        let t = rem_euclid((direction2(c, x) - a0) * turn, @values.TAU)
        if t > (sweep.abs() + @values.TAU) / 2.0 {
          t - @values.TAU
        } else {
          t
        }
      }
      // A whole circle starts and ends at one point.
      let (t0, t1) = if apart2(from, to) <= ROUND_TOL &&
        sweep.abs() >= @values.TAU - ROUND_TOL {
        (0.0, sweep.abs())
      } else {
        (along(from), along(to))
      }
      if (t1 - t0) * r > ROUND_TOL {
        Some(
          GridPiece::arc(c, r, a0 + t0 * turn, (t1 - t0) * turn).with_start(
            from,
          ),
        )
      } else {
        None
      }
    }
  }
}

///|
/// The loop (the field on its left) moved in by `w`. `None` when a piece is used up or two moved
/// pieces that should cross do not (`inset_loop`).
fn GridLoop::inset(self : GridLoop, w : Double) -> GridLoop? {
  // A rounded corner no wider than the move leaves a sharp corner: its neighbours meet.
  let kept = self.pieces.filter(p => {
    !(p is Arc(r~, sweep~, ..) && sweep > 0.0 && r <= w + ROUND_TOL)
  })
  let n = kept.length()
  if n < 2 && n < self.pieces.length() {
    return None
  }
  let moved = []
  for p in kept {
    guard p.moved_left(w) is Some(m) else { return None }
    moved.push(m)
  }
  // The corner after each piece: where the piece now ends, a joining arc if there is one, and
  // where the next piece now starts.
  let joints : Array[(@values.Vec2, GridPiece?, @values.Vec2)] = []
  for k, p in kept {
    let q = kept[ring_next(k, n)]
    let (mp, mq) = (moved[k], moved[ring_next(k, n)])
    let corner = p.end()
    let joined = apart2(corner, q.start()) <= ROUND_TOL
    let (u, v) = (p.direction_at(corner), q.direction_at(q.start()))
    let turn = @det.atan2(u.cross(v), u.dot(v))
    let (e, s) = (mp.end(), mq.start())
    if apart2(e, s) <= ROUND_TOL {
      joints.push((e, None, e))
    } else if p is Line(..) && q is Line(..) && joined && turn > -MITER_MOST {
      // Both lines moved by `w`: they meet on the corner's bisector.
      let (nu, nv) = (@values.vec2(-u.y, u.x), @values.vec2(-v.y, v.x))
      // A corner that turns back on itself has no meeting point.
      if 1.0 + nu.dot(nv) <= 1.0e-9 {
        return None
      }
      let x = corner + (nu + nv).scale(w / (1.0 + nu.dot(nv)))
      joints.push((x, None, x))
    } else if turn > 0.0 || !joined {
      let mut best : (Double, @values.Vec2)? = None
      for x in cell_crossings(mp, mq) {
        let d = apart2(x, corner)
        if !(best is Some((least, _)) && least <= d) {
          best = Some((d, x))
        }
      }
      guard best is Some((_, x)) else { return None }
      joints.push((x, None, x))
    } else {
      let arc = GridPiece::arc(corner, w, angle2(e - corner), turn)
      joints.push((e, Some(arc.with_start(e)), s))
    }
  }
  let pieces = []
  for k, m in moved {
    let (before, after) = (joints[ring_prev(k, n)], joints[k])
    guard m.between(before.2, after.0) is Some(p) else { return None }
    pieces.push(p)
    if after.1 is Some(arc) {
      pieces.push(arc)
    }
  }
  GridLoop::new(pieces, self.flattened)
}

///|
/// The loops with the fields' outlines and the keep-outs' moved by `w` into the field, each as
/// asked, and the keep-outs that were left as drawn because they cannot be moved. `None` when an
/// outline cannot be moved, or the loops still cross (`inset_loops`).
fn inset_loops(
  loops : Array[GridLoop],
  fields : Bool,
  keepouts : Bool,
  w : Double,
) -> (Array[GridLoop], Array[GridLoop])? {
  let roles = keepout_loops(loops)
  let moved : Array[GridLoop?] = []
  for k, ring in loops {
    let keepout = roles[k]
    if !(if keepout { keepouts } else { fields }) {
      moved.push(None)
      continue
    }
    // The field is on the left of a counter-clockwise outline and of a clockwise keep-out.
    match ring.oriented(!keepout).inset(w) {
      // An outline that turns inside out has no field left.
      Some(m) if (m.signed_area() > 0.0) != keepout => moved.push(Some(m))
      _ if keepout => moved.push(None)
      _ => return None
    }
  }
  // Keep-outs left as drawn although asked to move.
  let stuck = roles.mapi((k, keepout) => keepout && keepouts && moved[k] is None)
  let now = loops.mapi((k, ring) => {
    if stuck[k] {
      ring
    } else {
      moved[k].unwrap_or(ring)
    }
  })
  let known : Map[(Int32, Int32), Bool] = Map([])
  let is_moved = (k : Int32) => moved[k] is Some(_) && !stuck[k]
  while true {
    // A moved keep-out that crosses another loop, or nests differently, would turn a keep-out
    // into field: it is left as drawn.
    let mut blame : Array[Int32] = []
    for pair in bounds_overlapping(now) {
      let (i, j) = pair
      let crossed = known.get_or_init(pair, () => loops_cross(now[i], now[j]))
      if crossed {
        let mine = [i, j].filter(k => roles[k] && is_moved(k))
        if mine.is_empty() {
          return None
        }
        blame.append(mine)
      }
    }
    if blame.is_empty() {
      let nested = keepout_loops(now)
      if nested == roles {
        let left = []
        for k, ring in loops {
          if stuck[k] {
            left.push(ring)
          }
        }
        return Some((now, left))
      }
      let all = Array::makei(loops.length(), k => k).filter(k => {
        roles[k] && is_moved(k)
      })
      let changed = all.filter(k => nested[k] != roles[k])
      blame = if changed.is_empty() { all } else { changed }
      if blame.is_empty() {
        return None
      }
    }
    for k in blame {
      stuck[k] = true
      now[k] = loops[k]
      known.retain((pair, _) => pair.0 != k && pair.1 != k)
    }
  }
  None
}

///|
/// The pairs `(i, j)`, `i < j`, in that order, of loops whose bounds overlap.
fn bounds_overlapping(loops : Array[GridLoop]) -> Array[(Int32, Int32)] {
  let order = loops.mapi((i, l) => (l.bounds, i))
  stable_sort(order, (a, b) => total_cmp(a.0.x0, b.0.x0))
  let pairs = []
  for n, item in order {
    let (bi, i) = item
    for m in (n + 1)..<order.length() {
      let (bj, j) = order[m]
      if bj.x0 > bi.x1 {
        break
      }
      if bi.overlaps(bj, 0.0) {
        pairs.push(if i < j { (i, j) } else { (j, i) })
      }
    }
  }
  stable_sort(pairs, (a, b) => if a.0 == b.0 { a.1 - b.1 } else { a.0 - b.0 })
  pairs
}

///|
/// Whether two loops cross or touch.
fn loops_cross(a : GridLoop, b : GridLoop) -> Bool {
  let boxes = b.pieces.map(q => q.bounds())
  a.bounds.overlaps(b.bounds, 0.0) &&
  a.pieces.any(p => {
    let box = p.bounds()
    for k, q in b.pieces {
      if box.overlaps(boxes[k], 0.0) && !cell_crossings(p, q).is_empty() {
        return true
      }
    }
    false
  })
}

///|
/// How many corners of an opening's loop a bit of radius `r` cannot cut: sharp ones, and rounds
/// tighter than `r`, but for those that follow an edge as drawn (`tight_corners`).
fn tight_corners(
  pieces : Array[GridPiece],
  r : Double,
  drawn : (@values.Vec2) -> Bool,
) -> (Int32, Int32) {
  let n = pieces.length()
  let mut sharp = 0
  let mut small = 0
  for k, p in pieces {
    let q = pieces[ring_next(k, n)]
    let (u, v) = (p.direction_at(p.end()), q.direction_at(q.start()))
    if @det.atan2(u.cross(v), u.dot(v)) > MITER_MOST && !drawn(p.end()) {
      sharp += 1
    }
    if p is Arc(r=at, sweep~, ..) &&
      sweep > MITER_MOST &&
      at < r - ROUND_TOL &&
      !(drawn(p.start()) && drawn(p.end())) {
      small += 1
    }
  }
  (sharp, small)
}

///|
/// A trimmed cell's piece as a convex polygon, when it is one of straight sides.
fn convex_piece(pieces : Array[GridPiece]) -> Array[@values.Vec2]? {
  if !pieces.all(p => p is Line(..)) {
    return None
  }
  let pts = without_slivers(pieces.map(p => p.start()))
  let n = pts.length()
  if n < 3 {
    return None
  }
  for k, b in pts {
    let (a, c) = (pts[ring_prev(k, n)], pts[ring_next(k, n)])
    if !((b - a).cross(c - b) > 0.0) {
      return None
    }
  }
  Some(pts)
}

///|
/// The points of the piece among which lies its nearest point to `q` when the two do not cross
/// (`facing_points`).
fn GridPiece::facing_points(
  self : GridPiece,
  q : GridPiece,
) -> Array[@values.Vec2] {
  let out = [self.start(), self.end()]
  match (self, q) {
    (Line(a~, b~, ..), Arc(c~, ..)) => {
      let d = b - a
      let l = d.dot(d)
      let t = (c - a).dot(d) / l
      if l > 0.0 && t >= 0.0 && t <= 1.0 {
        out.push(a + d.scale(t))
      }
    }
    (Arc(c=pc, r~, ..), Arc(c~, ..)) if apart2(pc, c) > 0.0 => {
      let toward = direction2(pc, c)
      for angle in [toward, toward + @values.TAU / 2.0] {
        if self.contains_angle(angle, 0.0) {
          let (s, co) = @det.sin_cos(angle)
          out.push(pc + @values.vec2(co, s).scale(r))
        }
      }
    }
    _ => ()
  }
  out
}

///|
/// The closest approach of two pieces that do not cross.
fn closest_approach(p : GridPiece, q : GridPiece) -> Double {
  let mut m = @double.infinity
  for x in p.facing_points(q) {
    m = fmin(m, q.distance(x))
  }
  for x in q.facing_points(p) {
    m = fmin(m, p.distance(x))
  }
  m
}

///|
/// Whether every piece keeps `w` clear of the outline as drawn, for the fields' outlines and the
/// keep-outs' as asked (`keeps_rim`).
fn GridRegion::keeps_rim(
  self : GridRegion,
  fields : Bool,
  keepouts : Bool,
  loops : Array[Array[GridPiece]],
  w : Double,
) -> Bool {
  loops.all(pieces => {
    pieces.all(p => {
      self
      .near(p.bounds().grown(w))
      .all(i => {
        let o = self.pieces[i]
        !(if self.keepout[i] { keepouts } else { fields }) ||
        (
          cell_crossings(p, o).is_empty() &&
          closest_approach(p, o) >= w - RIM_TOL
        )
      })
    })
  })
}

///|
/// The cells of a voronoi grid over a field given as closed loops (`voronoi::plan`).
fn CellGridSpec::plan_voronoi(
  self : CellGridSpec,
  field : Array[@values.Loop2],
) -> CellGridPlan raise Failure {
  let lat = self.lattice()
  if self.snap_inset > 0 {
    raise grid_refused(
      "a snap inset is not for voronoi cells: they have no lattice lines to move the field's edges in along",
    )
  }
  let warnings : Array[String] = []
  let out : CellGridPlan = { cells: [], warnings, }
  let (loops, edges, flattened) = self.lattice_loops(field, warnings)
  let mut field_clip = self.clip
  let mut keepout_clip = self.keepout_clip.unwrap_or(self.clip)
  // `Snap` fills the field up to a rim of one web.
  let (fill_field, fill_keepout) = (field_clip == Snap, keepout_clip == Snap)
  let mut rim : GridRegion? = None
  // The keep-outs left as drawn: no cell comes within a web of them.
  let mut stuck : GridRegion? = None
  let mut used = loops
  // Whether each loop is a keep-out, when the field's curves stay as drawn while the keep-outs
  // move.
  let mut roles : Array[Bool]? = None
  if (fill_field || fill_keepout) && lat.w > 0.0 {
    match inset_loops(loops, fill_field, fill_keepout, lat.w) {
      Some((moved, left)) => {
        if !fill_field && flattened {
          roles = Some(keepout_loops(loops))
        }
        rim = Some(GridRegion::from_loops(loops, lat.p))
        used = moved
        if !left.is_empty() {
          warnings.push(
            "a keep-out could not be moved out by the web, so the cells near it were left solid",
          )
          stuck = Some(GridRegion::from_loops(left, lat.p))
        }
        if self.margin > 0.0 {
          warnings.push(
            "the margin is not used where the field is filled up to a rim of one web",
          )
        }
      }
      None => {
        warnings.push(
          "the field's outline could not be moved in by the web, so only whole cells were kept",
        )
        if field_clip == Snap {
          field_clip = Whole
        }
        if keepout_clip == Snap {
          keepout_clip = Whole
        }
      }
    }
  }
  let (field_clip, keepout_clip, rim, stuck) = (
    field_clip, keepout_clip, rim, stuck,
  )
  let region = GridRegion::from_loops(used, lat.p)
  // Curves other than lines and arcs and a margin are decided on the exact edges, but for the
  // loops that moved.
  let field_only = roles is Some(_)
  let exact = match roles {
    Some(roles) => {
      let on_field = []
      for k, ring in field {
        for _ in ring.segs {
          on_field.push(!roles[k])
        }
      }
      let own = []
      for k, edge in edges {
        if on_field[k] {
          own.push(edge)
        }
      }
      Some((ExactField::new(own, lat.p), 0.0))
    }
    None =>
      if (flattened || self.margin > 0.0) && rim is None {
        Some((ExactField::new(edges, lat.p), self.margin))
      } else {
        None
      }
  }
  guard region.bounds() is Some(bounds) else { return out }
  let mut sharp = 0
  let mut small = 0
  // Whether `x` lies on an edge that is trimmed freely, as it was drawn.
  let drawn = (x : @values.Vec2) => {
    for k, p in region.pieces {
      if (if region.keepout[k] { keepout_clip } else { field_clip }) == Free &&
        p.distance(x) <= RIM_TOL {
        return true
      }
    }
    false
  }
  let count = (loops : Array[Array[GridPiece]]) => {
    if self.corner_radius > 0.0 {
      for pieces in loops {
        let (a, b) = tight_corners(pieces, self.corner_radius, drawn)
        sharp += a
        small += b
      }
    }
  }
  let thin = (at : (Int64, Int64)) => {
    warnings.push(
      "cell (\{at.0}, \{at.1}) would leave a rim thinner than the web and was left solid",
    )
  }
  // Keeps a web clear of every keep-out left as drawn.
  let clear = (loops : Array[Array[GridPiece]]) => {
    stuck is None || (stuck is Some(s) && s.keeps_rim(true, true, loops, lat.w))
  }
  let keeps = (loops : Array[Array[GridPiece]]) => {
    rim is None ||
    (rim is Some(o) && o.keeps_rim(fill_field, fill_keepout, loops, lat.w))
  }
  // A cell reaches up to a pitch past its lattice cell.
  for at in lat.cells_in(bounds.grown(lat.p)) {
    let (i, j) = at
    guard self.cell_polygon(lat, i, j) is Some(poly) &&
      GridConvex::new(poly) is Some(convex) else {
      continue
    }
    let round = if self.corner_radius > 0.0 {
      RoundedCell::new(convex.pts, self.corner_radius)
    } else {
      None
    }
    // The straight polygon holds the rounded one: what misses it misses the rounded cell.
    let mut hits = region.hits(convex)
    if exact is Some((exact, margin)) {
      let decided = (h : Int32) => {
        !field_only || !region.keepout.get(h).unwrap_or(false)
      }
      if !exact.meets(Polygon(convex), margin) {
        hits = hits.filter(h => !decided(h))
      } else if !hits.any(decided) {
        hits.push(region.pieces.length())
      }
    }
    // When the outline meets only what the rounding leaves out, the cell is still whole.
    if round is Some(round) &&
      exact is None &&
      !hits.is_empty() &&
      region.clip_cell(round.cell()) is Some([(_, a)]) &&
      (a - round.area).abs() <= 1.0e-9 * fmax(round.area, 1.0) {
      hits = []
    }
    if hits.is_empty() {
      if region.contains(poly_centroid(convex.pts)) {
        let (loops, area) = match round {
          Some(round) => ([round.pieces], round.area)
          None => ([ring_pieces(convex.pts)], poly_area(convex.pts))
        }
        if !clear(loops) {
          continue
        }
        if !keeps(loops) {
          thin(at)
          continue
        }
        count(loops)
        out.push(self, at, true, loops, area)
      }
      continue
    }
    let clip = region.clip_at(hits, field_clip, keepout_clip, (f, k) => {
      // Trimmed by both; the rim is checked when either has one.
      if f == Snap {
        f
      } else {
        k
      }
    })
    if clip == Whole {
      continue
    }
    let cell = match round {
      Some(round) => round.cell()
      None => Polygon(convex)
    }
    guard region.clip_cell(cell) is Some(trimmed) else {
      let rounded = if clip == Snap && rim is Some(_) && round is Some(_) {
        self.rounded_piece(region, convex)
      } else {
        None
      }
      match rounded {
        Some(pieces) if !clear([pieces.0]) => ()
        Some(pieces) if !keeps([pieces.0]) => thin(at)
        Some(pieces) =>
          if pieces.1 > 1.0e-9 {
            count([pieces.0])
            out.push(self, at, false, [pieces.0], pieces.1)
          }
        None =>
          warnings.push(
            "cell (\{i}, \{j}) could not be trimmed to the field and was left solid",
          )
      }
      continue
    }
    let mut pieces = trimmed
    if !clear(pieces.map(p => p.0)) {
      continue
    }
    if clip == Snap && rim is Some(_) {
      // A corner the rim cut is rounded like the others when the piece allows it.
      if round is Some(_) && self.rounded_piece(region, convex) is Some(rounded) {
        pieces = [rounded]
      }
      let loops = pieces.map(p => p.0)
      if !clear(loops) {
        continue
      }
      if !keeps(loops) {
        thin(at)
        continue
      }
    }
    let area = sum_areas(pieces)
    if area > 1.0e-9 {
      let loops = pieces.map(p => p.0)
      count(loops)
      out.push(self, at, false, loops, area)
    }
  }
  if sharp + small > 0 {
    warnings.push(
      "\{sharp} corners are sharp and \{small} are rounded under the corner radius of \{shown(self.corner_radius)} mm: a bit of that radius cannot cut them (clip `whole` leaves out the cells at the edge)",
    )
  }
  out
}

///|
/// What the straight cell leaves of the region, with its corners rounded, where that is one
/// convex piece of straight sides.
fn CellGridSpec::rounded_piece(
  self : CellGridSpec,
  region : GridRegion,
  convex : GridConvex,
) -> (Array[GridPiece], Double)? {
  guard region.clip_cell(Polygon(convex)) is Some([(pieces, _)]) &&
    convex_piece(pieces) is Some(pts) &&
    RoundedCell::new(pts, self.corner_radius) is Some(round) else {
    return None
  }
  Some((round.pieces, round.area))
}
