// Making a link's curves again where its shape changed, with what the sketch holds on them: the new
// ones are made first, then what was on the old ones moves to those that match (the same corner, the
// same circle, the same side or what is left of it), and only then do the old ones go. Ported from
// `crates/sketch/src/link_rebuild.rs`.

///|
/// How near a right angle (radians) a line named by its face may turn and still say which way it runs.
const PERPENDICULAR : Double = 1.0e-6

///|
/// Centres of circles nearer than this, times one plus the smaller radius, are one centre.
const CONCENTRIC : Double = 1.0e-5

///|
/// The most pairs that are looked at to match points, or circles.
const MAX_MATCH_WORK : Int32 = 4000000

///|
/// What a point is to the curves that use it: a centre, an end, another point of a curve, or alone.
fn kind_of_point(roles : Array[Int32]) -> Int32 {
  let any = (of : Array[Int32]) => of.any(i => roles[i] > 0)
  if any([1, 2, 6]) {
    0
  } else if any([0, 3, 4, 8]) {
    1
  } else if any([5, 7, 9]) {
    2
  } else {
    3
  }
}

///|
/// How many loops the one of each old and each new curve lies in.
priv struct LoopDepths {
  old : Array[Int32]
  fresh : Array[Int32]
}

///|
/// The kinds of points, told apart by whether they are on the outer loop, on a hole or on both where
/// that is known.
fn point_kinds(
  curves : Array[LCurve],
  points : Int32,
  depths : Array[Int32]?,
) -> Array[Int32] {
  let kinds = point_roles(curves, points).map(kind_of_point)
  if depths is Some(depths) {
    for i, c in curves {
      for p in c.points() {
        kinds[p] = kinds[p] | (if depths[i] == 0 { 4 } else { 8 })
      }
    }
  }
  kinds
}

///|
/// The new point each `needed` old one becomes, -1 for none: the one of its kind where it was, else
/// the one that is clearly nearest to where it was within the whole link. No two become one.
fn match_points(
  old : Array[@values.Vec2],
  old_kind : Array[Int32],
  new : Array[@values.Vec2],
  new_kind : Array[Int32],
  needed : Array[Int32],
) -> Array[Int32] {
  let map = Array::make(old.length(), -1)
  if beyond_work(needed.length(), new.length()) {
    return map
  }
  let old_box = @geom.Aabb2::from_iter(old.iter())
  let new_box = @geom.Aabb2::from_iter(new.iter())
  let here = new.map(q => new_box.relative(q))
  // The old point, the new one, and whether that is where it was.
  let claims = []
  for k in needed {
    let p = old[k]
    let mut there = -1
    for i, q in new {
      if new_kind[i] == old_kind[k] && q.dist(p) <= SAME_TOL * (1.0 + p.len()) {
        there = i
        break
      }
    }
    if there >= 0 {
      claims.push((k, there, true))
      continue
    }
    let at = old_box.relative(p)
    let mut best = -1
    let mut least = @double.infinity
    let mut second = @double.infinity
    for i, q in here {
      if new_kind[i] != old_kind[k] {
        continue
      }
      let d = q.dist(at)
      if best >= 0 && d >= least {
        second = fmin(second, d)
      } else {
        if best >= 0 {
          second = least
        }
        best = i
        least = d
      }
    }
    if best >= 0 && least < 0.1 && least < second * 0.5 {
      claims.push((k, best, false))
    }
  }
  let exact = Array::make(new.length(), 0)
  let all = Array::make(new.length(), 0)
  for claim in claims {
    all[claim.1] += 1
    if claim.2 {
      exact[claim.1] += 1
    }
  }
  for claim in claims {
    let (k, i, where_it_was) = claim
    // One found where it was goes before one found by its place in the link.
    if (if where_it_was { exact[i] } else { all[i] }) == 1 {
      map[k] = i
    }
  }
  map
}

///|
fn beyond_work(a : Int32, b : Int32) -> Bool {
  a.to_int64() * b.to_int64() > MAX_MATCH_WORK.to_int64()
}

///|
/// How long the part of segment `u`–`w` along `p`–`q` is, where it lies on that line; else 0.
fn overlap_along(
  p : @values.Vec2,
  q : @values.Vec2,
  u : @values.Vec2,
  w : @values.Vec2,
) -> Double {
  guard (q - p).normalized() is Some(dir) else { return 0.0 }
  let tol = SAME_TOL * (1.0 + fmax(p.len(), q.len()))
  if (u - p).cross(dir).abs() > tol || (w - p).cross(dir).abs() > tol {
    return 0.0
  }
  let a = (u - p).dot(dir)
  let b = (w - p).dot(dir)
  let lo = fmax(fmin(a, b), 0.0)
  let hi = fmin(fmax(a, b), p.dist(q))
  if hi - lo > tol {
    hi - lo
  } else {
    0.0
  }
}

///|
/// The link as it was and as it is read now, and where each old point goes (-1 for nowhere).
priv struct Rematch {
  cur : Array[LCurve]
  old : Array[@values.Vec2]
  lay : LinkLayout
  /// Nothing on the outer loop of a face goes to a hole, or the other way round.
  depths : LoopDepths?
}

///|
fn Rematch::same_loop(self : Rematch, k : Int32, j : Int32) -> Bool {
  match self.depths {
    Some(d) => d.old[k] == d.fresh[j]
    None => true
  }
}

///|
/// The one new curve that `fits`, if there is exactly one.
fn Rematch::only(self : Rematch, fits : (Int32, LCurve) -> Bool) -> Int32? {
  let mut found = None
  for j, c in self.lay.curves {
    if fits(j, c) {
      if found is Some(_) {
        return None
      }
      found = Some(j)
    }
  }
  found
}

///|
/// The new whole circle that old arc `k` lies on: a circular edge was once read as two halves.
fn Rematch::circle_of_arc(
  self : Rematch,
  k : Int32,
  map : Array[Int32],
) -> Int32? {
  guard self.cur[k] is Arc(centre, a, _) && map[centre] >= 0 else {
    return None
  }
  let radius = self.old[centre].dist(self.old[a])
  self.only((_, n) => {
    n is Circle(c, r) &&
    c == map[centre] &&
    (r - radius).abs() <= SAME_TOL * (1.0 + radius)
  })
}

///|
/// The new arc that old arc `k` is where its centre became another point: the one between the points
/// its ends became, about where its centre was or where that went. Arcs saved about one centre can be
/// read again about two that lie a little apart.
fn Rematch::arc_about_same_centre(
  self : Rematch,
  k : Int32,
  map : Array[Int32],
) -> Int32? {
  guard self.cur[k] is Arc(centre, a, b) && map[a] >= 0 && map[b] >= 0 else {
    return None
  }
  let pts = self.lay.pts
  self.only((_, n) => {
    n is Arc(c, x, y) &&
    x == map[a] &&
    y == map[b] &&
    (
      near_point(pts[c], self.old[centre]) ||
      (map[centre] >= 0 && near_point(pts[c], pts[map[centre]]))
    )
  })
}

///|
/// The new curve that old curve `k` becomes, and whether it is only a piece of what it was: the circle
/// `circles` gives a circle; else the curve of its kind on the points its points became; for an arc
/// without one the arc about the same centre, or the whole circle it lies on; for a line without one
/// the longest new line along it.
fn Rematch::curve(
  self : Rematch,
  k : Int32,
  circles : Array[Int32],
  map : Array[Int32],
) -> (Int32, Bool)? {
  let c = self.cur[k]
  if c is Circle(_, _) {
    let j = circles[k]
    return if j >= 0 && self.same_loop(k, j) { Some((j, false)) } else { None }
  }
  let on_loop = (j : Int32?) => {
    match j {
      Some(j) if self.same_loop(k, j) => Some(j)
      _ => None
    }
  }
  let whole = c.points().all(p => map[p] >= 0)
  if whole &&
    self.only((j, n) => {
      self.same_loop(k, j) && c.shape() == n.shape() && c.fits_on(map, n)
    })
    is Some(j) {
    return Some((j, false))
  }
  if on_loop(self.arc_about_same_centre(k, map)) is Some(j) {
    return Some((j, false))
  }
  if on_loop(self.circle_of_arc(k, map)) is Some(j) {
    return Some((j, true))
  }
  guard c is Line(a, b) else { return None }
  let (p, q) = (self.old[a], self.old[b])
  let pts = self.lay.pts
  let mut best = None
  let mut longest = 0.0
  for j, n in self.lay.curves {
    guard n is Line(x, y) && self.same_loop(k, j) else { continue }
    let mut along = overlap_along(p, q, pts[x], pts[y])
    if whole {
      along = fmax(
        along,
        overlap_along(pts[map[a]], pts[map[b]], pts[x], pts[y]),
      )
    }
    if along > longest {
      longest = along
      best = Some((j, true))
    }
  }
  best
}

///|
/// `lies_on` for curves that may differ in how many points they have.
fn LCurve::fits_on(self : LCurve, to : Array[Int32], other : LCurve) -> Bool {
  self.points().length() == other.points().length() && self.lies_on(to, other)
}

///|
/// A circle that takes part in matching.
priv struct CentredRing {
  id : Int32
  centre : Int32
  at : @values.Vec2
  r : Double
}

///|
/// Whether two circles are about one centre.
fn concentric(
  p : @values.Vec2,
  r : Double,
  q : @values.Vec2,
  s : Double,
) -> Bool {
  p.dist(q) <= CONCENTRIC * (1.0 + fmin(r.abs(), s.abs()))
}

///|
/// Circles found by how large they are and where: a class holds the radii up to twice as large, and
/// its cells are no smaller than the way `concentric` allows between centres.
priv struct RingGrid {
  cells : Map[(Int32, Int64, Int64), Array[CentredRing]]
  classes : Array[Int32]
}

///|
fn ring_class(r : Double) -> Int32 {
  clamp(@det.log2(1.0 + r.abs()).floor(), 0.0, 1000.0).to_int()
}

///|
fn ring_cell(p : @values.Vec2, class : Int32) -> (Int64, Int64) {
  let side = CONCENTRIC * @det.powi(2.0, class + 1)
  ((p.x / side).floor().to_int64(), (p.y / side).floor().to_int64())
}

///|
fn RingGrid::of(
  curves : Array[LCurve],
  pts : Array[@values.Vec2],
  keep : (Int32) -> Bool,
) -> RingGrid {
  let cells : Map[(Int32, Int64, Int64), Array[CentredRing]] = Map([])
  let classes = []
  for id, c in curves {
    if c is Circle(centre, r) && keep(id) {
      let at = pts[centre]
      let class = ring_class(r)
      let (x, y) = ring_cell(at, class)
      if !classes.contains(class) {
        classes.push(class)
      }
      let ring = { id, centre, at, r, }
      match cells.get((class, x, y)) {
        Some(there) => there.push(ring)
        None => cells[(class, x, y)] = [ring]
      }
    }
  }
  { cells, classes, }
}

///|
/// The circles in the cells about `p`: every one that is concentric with a circle there.
fn RingGrid::around(self : RingGrid, p : @values.Vec2) -> Array[CentredRing] {
  let out = []
  for class in self.classes {
    let (x, y) = ring_cell(p, class)
    for dx in -1L..<=1L {
      for dy in -1L..<=1L {
        if self.cells.get((class, x + dx, y + dy)) is Some(there) {
          out.append(there)
        }
      }
    }
  }
  out
}

///|
/// The new circle each old one that `pick` names becomes, -1 for none, among the new ones not `taken`:
/// circles about one centre are matched together, by radius. Those of `context` are among them but
/// aren't matched, and neither is one whose radius isn't told from one of theirs. Where some are
/// `held`, only those are matched, and from their centres.
fn Rematch::circles(
  self : Rematch,
  map : Array[Int32],
  pick : (Int32) -> Bool,
  held : Array[Bool]?,
  context : Array[Bool],
  taken : Array[Bool],
) -> Array[Int32] {
  let lay = self.lay
  let olds = RingGrid::of(self.cur, self.old, k => pick(k) || context[k])
  let news = RingGrid::of(lay.curves, lay.pts, j => !taken[j])
  let wanted = (k : Int32) => {
    match held {
      Some(held) => held[k]
      None => true
    }
  }
  let grouped = Array::make(self.cur.length(), false)
  let used = Array::make(lay.curves.length(), false)
  let out = Array::make(self.cur.length(), -1)
  let mut work = 0
  for k, c in self.cur {
    guard c is Circle(centre, r) && pick(k) && !grouped[k] && wanted(k) else {
      continue
    }
    if work > MAX_MATCH_WORK {
      break
    }
    let at = self.old[centre]
    let near = olds.around(at)
    work += 9 * olds.classes.length() + near.length()
    let family = near.filter(o => !grouped[o.id] && concentric(o.at, o.r, at, r))
    family.sort_by((a, b) => a.id.compare(b.id))
    for o in family {
      grouped[o.id] = true
    }
    let shaped = family.filter(o => context[o.id])
    family.retain(o => !context[o.id] && shaped.all(s => radii_apart(o.r, s.r)))
    // The points their centres became; where none did, the centre is where it was.
    let on = family.map(o => map[o.centre]).filter(i => i >= 0)
    let to = if on.is_empty() { at } else { lay.pts[on[0]] }
    on.sort()
    on.dedup()
    let starts = if on.is_empty() { [to] } else { on.map(i => lay.pts[i]) }
    let fresh : Map[Int32, Double] = Map([])
    for p in starts {
      let near = news.around(p)
      work += 9 * news.classes.length() + near.length()
      if work > MAX_MATCH_WORK {
        return out
      }
      for n in near {
        if !used[n.id] &&
          (on.contains(n.centre) || concentric(n.at, n.r, to, r)) {
          fresh[n.id] = n.r
        }
      }
    }
    let rings = []
    for id, r in fresh {
      rings.push({ id, r, held: false, })
    }
    rings.sort_by((a, b) => a.id.compare(b.id))
    let family = family.map(o => {
      id: o.id,
      r: o.r,
      held: held is Some(held) && held[o.id],
    })
    if pair_by_radius(family, rings) is Some(pairs) {
      for pair in pairs {
        let (i, j) = pair
        if wanted(i) {
          used[j] = true
          out[i] = j
        }
      }
    }
  }
  out
}

///|
/// Whether the constraint asks where line `c` ends, not only where it runs.
fn ConstraintKind::needs_whole_line(self : ConstraintKind, c : Int32) -> Bool {
  match self {
    Midpoint(l~, ..) | Length(l~, ..) => l == c
    Equal(a~, b~) | Smooth(a~, b~) | SlotOverallLength(a~, b~, ..) =>
      a == c || b == c
    _ => false
  }
}

///|
/// Whether the constraint asks where arc `c` ends, not only which circle it is on.
fn ConstraintKind::needs_arc_ends(self : ConstraintKind, c : Int32) -> Bool {
  match self {
    Midpoint(l~, ..) => l == c
    ArcSweep(c=x, ..) | ArcLength(c=x, ..) | PointAlong(c=x, ..) => x == c
    Smooth(a~, b~) | SlotOverallLength(a~, b~, ..) => a == c || b == c
    _ => false
  }
}

///|
/// Which new curve an old one is by its name, and whether it runs the other way, where that is known.
priv struct NamedCurve {
  curve : Int32
  mut turned : Bool?
}

///|
/// The curves that names say are the same whole edge.
fn Rematch::named(
  self : Rematch,
  names : Array[(Int32, Int32)],
  by_face : Bool,
) -> Array[NamedCurve?] {
  let out : Array[NamedCurve?] = Array::make(self.cur.length(), None)
  let pts = self.lay.pts
  for pair in names {
    let (i, j) = pair
    let a = self.cur[i]
    let b = self.lay.curves[j]
    out[i] = match (a, b) {
      (Arc(_, _, _), Arc(_, _, _))
      | (Circle(_, _), Circle(_, _))
      | (Ellipse(_, _, _), Ellipse(_, _, _)) =>
        Some({ curve: j, turned: Some(false), })
      _ if by_face =>
        match (a, b) {
          (Line(a0, a1), Line(b0, b1)) =>
            Some({
              curve: j,
              turned: line_turned(
                self.old[a1] - self.old[a0],
                pts[b1] - pts[b0],
              ),
            })
          (Conic(_, _, _, _), Conic(_, _, _, _)) =>
            Some({ curve: j, turned: Some(false), })
          _ => None
        }
      _ => {
        let same = a.shape() == b.shape()
        let known = (turned : Bool?) => {
          if same || turned is Some(_) {
            Some({ curve: j, turned, })
          } else {
            None
          }
        }
        match (a.chain_ends(), b.chain_ends()) {
          (Some((a0, a1)), Some((b0, b1))) => {
            let was = [self.old[a0], self.old[a1]]
            let now = [pts[b0], pts[b1]]
            if near_point(was[0], was[1]) && near_point(now[0], now[1]) {
              // A closed spline is the whole edge wherever its ends lie.
              let turn = a.turn(self.old) * b.turn(pts)
              if turn != 0.0 {
                known(Some(turn < 0.0))
              } else {
                known(None)
              }
            } else {
              let on = ordered_nearby_points(was, now, SAME_TOL, 16)
              let back = ordered_nearby_points(
                was,
                [now[1], now[0]],
                SAME_TOL,
                16,
              )
              known(if on == back { None } else { Some(back) })
            }
          }
          _ => known(None)
        }
      }
    }
  }
  out
}

///|
/// Whether a line runs the other way: past a right angle. `None` near one, or for no length.
fn line_turned(was : @values.Vec2, now : @values.Vec2) -> Bool? {
  let zero = SAME_TOL * SAME_TOL
  if was.len2() <= zero || now.len2() <= zero {
    return None
  }
  let angle = @geom.Vec2Geom::angle_between(was, now)
  if (angle - PI / 2.0).abs() >= PERPENDICULAR {
    Some(angle > PI / 2.0)
  } else {
    None
  }
}

///|
/// Put into `map` the ends and centres of the curves that faces name, where all of them that run
/// through a point agree and no other point goes there. What the match by place found for others
/// stands, unless it is another point's by its faces.
fn Rematch::points_by_face(
  self : Rematch,
  map : Array[Int32],
  named : Array[NamedCurve?],
) -> Unit {
  let to : Array[Array[Int32]] = Array::makei(map.length(), _ => [])
  let see = (old : Int32, new : Int32) => {
    if !to[old].contains(new) {
      to[old].push(new)
    }
  }
  for k, name in named {
    guard name is Some({ curve, turned, }) else { continue }
    match (self.cur[k], self.lay.curves[curve]) {
      (Line(a0, a1), Line(b0, b1)) =>
        if turned is Some(back) {
          see(a0, if back { b1 } else { b0 })
          see(a1, if back { b0 } else { b1 })
        }
      (Circle(a, _), Circle(b, _)) => see(a, b)
      (Arc(a0, a1, a2), Arc(b0, b1, b2)) => {
        see(a0, b0)
        see(a1, b1)
        see(a2, b2)
      }
      _ => ()
    }
  }
  let claims = Array::make(self.lay.pts.length(), 0)
  for news in to {
    if news is [new] {
      claims[new] += 1
    }
  }
  let taken = Array::make(claims.length(), false)
  let by_face = to.map(news => {
    if news is [new] && claims[new] == 1 {
      taken[new] = true
      new
    } else {
      -1
    }
  })
  for old, new in by_face {
    if new >= 0 {
      map[old] = new
    } else if map[old] >= 0 && taken[map[old]] {
      map[old] = -1
    }
  }
}

///|
/// Which way each named curve runs that didn't say, by its ends: where they are ends of a named curve
/// that did, or by the points they became.
fn Rematch::settle_turns(
  self : Rematch,
  named : Array[NamedCurve?],
  points : Array[Int32],
) -> Unit {
  let ends = (c : LCurve) => {
    match c.chain_ends() {
      Some((a, b)) if a != b => Some((a, b))
      _ => None
    }
  }
  let known : Map[Int32, Int32] = Map([])
  for k, name in named {
    if name is Some({ curve, turned: Some(back), }) &&
      ends(self.cur[k]) is Some((a0, a1)) &&
      ends(self.lay.curves[curve]) is Some((b0, b1)) {
      let (t0, t1) = if back { (b1, b0) } else { (b0, b1) }
      if !known.contains(a0) {
        known[a0] = t0
      }
      if !known.contains(a1) {
        known[a1] = t1
      }
    }
  }
  for k, name in named {
    if name is Some({ curve, turned: None, } as name) &&
      ends(self.cur[k]) is Some((a0, a1)) &&
      ends(self.lay.curves[curve]) is Some((b0, b1)) {
      let x = known.get(a0).unwrap_or(points[a0])
      let y = known.get(a1).unwrap_or(points[a1])
      let goes = (p : Int32, q : Int32) => {
        (x < 0 || x == p) && (y < 0 || y == q) && (x >= 0 || y >= 0)
      }
      if goes(b0, b1) {
        name.turned = Some(false)
      } else if goes(b1, b0) {
        name.turned = Some(true)
      }
    }
  }
}

///|
/// Where what the sketch holds on a link goes: old points to new ones, old curves to new ones (and
/// whether to only a piece), and the ids of those that nothing holds. -1 is nowhere.
priv struct Moves {
  points : Array[Int32]
  curves : Array[(Int32, Bool)?]
  id_points : Array[Int32]
  id_curves : Array[Int32]
}

///|
/// Match the link's old points and curves with the new ones: first those `needed`, then the others to
/// what these left.
fn Rematch::moves(
  self : Rematch,
  needed : Array[Bool],
  needed_curves : Array[Bool],
  named : Array[NamedCurve?],
  by_face : Bool,
) -> Moves {
  let lay = self.lay
  let old_kind = point_kinds(
    self.cur,
    self.old.length(),
    self.depths.map(d => d.old),
  )
  let new_kind = point_kinds(
    lay.curves,
    lay.pts.length(),
    self.depths.map(d => d.fresh),
  )
  let where_ = (l : Array[Bool], wanted : Bool) => {
    Array::makei(l.length(), i => i).filter(i => l[i] == wanted)
  }
  let held = where_(needed, true)
  let points = match_points(self.old, old_kind, lay.pts, new_kind, held)
  if by_face {
    self.points_by_face(points, named)
  }
  let n = self.cur.length()
  let named_old = named.map(name => name is Some(_))
  let taken = Array::make(lay.curves.length(), false)
  for name in named {
    if name is Some(name) {
      taken[name.curve] = true
    }
  }
  let nothing = Array::make(n, -1)
  let wanted = Array::makei(n, k => needed_curves[k] && !named_old[k])
  let is_circle = (k : Int32) => wanted[k] && self.cur[k] is Circle(_, _)
  let circles = if !beyond_work(held.length(), lay.pts.length()) &&
    Array::makei(n, is_circle).contains(true) {
    self.circles(points, _ => true, Some(wanted), named_old, taken)
  } else {
    nothing
  }
  let curves = Array::makei(n, k => {
    if wanted[k] &&
      self.curve(k, circles, points) is Some((j, piece)) &&
      !taken[j] {
      Some((j, piece))
    } else {
      None
    }
  })
  for move_ in curves {
    if move_ is Some((j, _)) {
      taken[j] = true
    }
  }
  // A new point that a held one became is no candidate any more.
  for i in points {
    if i >= 0 {
      new_kind[i] = -1
    }
  }
  let rest = where_(needed, false)
  let id_points = match_points(self.old, old_kind, lay.pts, new_kind, rest)
  for k, i in points {
    if i >= 0 {
      id_points[k] = i
    }
  }
  let id_curves = Array::make(n, -1)
  if !beyond_work(rest.length(), lay.pts.length()) {
    let gone = Array::makei(n, k => needed_curves[k] || named_old[k])
    let circles = self.circles(id_points, k => !gone[k], None, gone, taken)
    let found = []
    for k in 0..<n {
      if !gone[k] && self.curve(k, circles, id_points) is Some((j, piece)) {
        found.push((k, j, piece))
      }
    }
    // Whole matches take their curve first.
    for pieces in [false, true] {
      for move_ in found {
        let (k, j, piece) = move_
        if piece == pieces && !taken[j] {
          taken[j] = true
          id_curves[k] = j
        }
      }
    }
  }
  { points, curves, id_points, id_curves, }
}

///|
/// The points and curves of link `id` for `lay`, and the point that each of the layout became.
fn Sketch::build_link(
  self : Sketch,
  id : String,
  lay : LinkLayout,
) -> Array[Int32] raise SketchError {
  if self.curves.length() + lay.curves.length() > max_curves() {
    raise TooLarge
  }
  let made = Array::make(lay.pts.length(), -1)
  let batch = self.batch()
  let point = (i : Int32) => {
    if made[i] < 0 {
      made[i] = batch.add_point(lay.pts[i])
      let p = self.points[made[i]]
      p.fixed = true
      p.link = Some(id)
    }
    made[i]
  }
  for c in lay.curves {
    let (kind, prefix) : (CurveKind, String) = match c {
      Line(a, b) => {
        let a = point(a)
        (Line(a~, b=point(b)), "l")
      }
      Circle(c, r) => (Circle(c=point(c), r~), "c")
      Arc(c, a, b) => {
        let c = point(c)
        let a = point(a)
        (Arc(c~, a~, b=point(b)), "a")
      }
      Conic(a, b, x, rho) => {
        let a = point(a)
        let b = point(b)
        (Conic(a~, b~, apex=point(x), rho~), "n")
      }
      Ellipse(c, m, r) => {
        let c = point(c)
        (Ellipse(c~, m=point(m), r~), "e")
      }
      Spline(_, _, _, _, form) => {
        let pts = []
        for i in c.points() {
          pts.push(point(i))
        }
        (
          Spline(
            pts~,
            control=form.control,
            degree=form.degree,
            periodic=form.periodic,
            nurbs=form.nurbs,
            handles=[],
          ),
          "s",
        )
      }
    }
    let i = self.push_curve(batch.fresh(prefix), kind)
    self.curves[i].link = Some(id)
  }
  for i in lay.lone {
    point(i) |> ignore
  }
  made
}

///|
/// Make link `id` again for its new shape `lay`. Its points and curves were `points` and `curves`, laid
/// out as `cur` where they can be matched. What the sketch has on an old point or curve moves to the
/// new one that matches; its own curves keep a free point where none does, and a constraint goes
/// where one of its things has no match. A new point or curve that matches an old one takes its id.
/// `names` are pairs of an old and a new curve that are the same edge. On an error the sketch is as it
/// was.
fn Sketch::rebuild_link(
  self : Sketch,
  id : String,
  lay : LinkLayout,
  points : Array[Int32],
  curves : Array[Int32],
  cur : Array[LCurve]?,
  names : Array[(Int32, Int32)],
  by_face : Bool,
  depths : LoopDepths?,
) -> Unit raise SketchError {
  let saved = self.copy()
  errdefer self.become(saved)
  self.rebuild_link_in_place(
    id, lay, points, curves, cur, names, by_face, depths,
  )
}

///|
/// The place of each of `l` in it.
fn places(l : Array[Int32]) -> Map[Int32, Int32] {
  let out = Map([])
  for k, i in l {
    out[i] = k
  }
  out
}

///|
fn Sketch::rebuild_link_in_place(
  self : Sketch,
  id : String,
  lay : LinkLayout,
  points : Array[Int32],
  curves : Array[Int32],
  cur : Array[LCurve]?,
  names : Array[(Int32, Int32)],
  by_face : Bool,
  depths : LoopDepths?,
) -> Unit raise SketchError {
  let keep = self.links.copy()
  let old_point = places(points)
  let old_curve = places(curves)
  let old_ids = Set::from_iter(points.iter().map(p => self.points[p].id))
  let known = cur is Some(_)
  let link : Rematch = {
    cur: cur.unwrap_or([]),
    old: points.map(p => self.points[p].pos),
    lay,
    depths,
  }
  let named = link.named(if known { names } else { [] }, by_face)
  // What the sketch's own curves and constraints hold.
  let needed = Array::make(points.length(), false)
  let needed_curves = Array::make(curves.length(), false)
  let own = self.curves.filter(c => c.link != Some(id))
  for c in own {
    for p in c.kind.point_ids() {
      if old_point.get(p) is Some(k) {
        needed[k] = true
      }
    }
  }
  for constraint in self.constraints {
    let (ps, cs) = constraint.kind.indices()
    for p in ps {
      if old_point.get(p) is Some(k) {
        needed[k] = true
      }
    }
    for c in cs {
      if old_curve.get(c) is Some(k) {
        needed_curves[k] = true
      }
    }
  }
  for k, c in link.cur {
    if needed_curves[k] {
      for p in c.points() {
        needed[p] = true
      }
    }
    // An arc's centre finds the whole circle that the arc may be now.
    if c is Arc(centre, _, _) {
      needed[centre] = true
    }
  }
  let first_curve = self.curves.length()
  let made = self.build_link(id, lay)
  let moves = if known {
    link.moves(needed, needed_curves, named, by_face)
  } else {
    let no_points = Array::make(points.length(), -1)
    { points: no_points, curves: [], id_points: no_points, id_curves: [], }
  }
  // Arcs that are one whole circle now, and the circle that their ends are on: no new point stands for
  // those, and what the sketch held there stays on the circle.
  let on_circle = Array::makei(link.cur.length(), k => {
    match link.circle_of_arc(k, moves.points) {
      Some(j) if link.same_loop(k, j) => j
      _ => -1
    }
  })
  let end_on_circle : Map[Int32, Int32] = Map([])
  for k, j in on_circle {
    if j >= 0 && link.cur[k] is Arc(_, a, b) {
      for e in [a, b] {
        if moves.points[e] < 0 && !end_on_circle.contains(points[e]) {
          end_on_circle[points[e]] = first_curve + j
        }
      }
    }
  }
  let new_point = (p : Int32) => {
    match old_point.get(p) {
      Some(k) if moves.points[k] >= 0 => Some(made[moves.points[k]])
      _ => None
    }
  }
  // A point of the sketch's own curves without a match stays where it was, as a free one.
  let loose = []
  for c in own {
    for p in c.kind.point_ids() {
      if old_point.contains(p) && new_point(p) is None && !loose.contains(p) {
        loose.push(p)
      }
    }
  }
  loose.sort()
  let free : Map[Int32, Int32] = Map([])
  let held_on = []
  for p in loose {
    let point = self.add_point(self.points[p].pos)
    free[p] = point
    if end_on_circle.get(p) is Some(c) {
      held_on.push((point, c))
    }
  }
  let to_point = (p : Int32) => {
    if !old_point.contains(p) {
      Some(p)
    } else {
      match new_point(p) {
        None => free.get(p)
        to => to
      }
    }
  }
  if known {
    link.settle_turns(named, moves.id_points)
  }
  let to_curve = (c : Int32) => {
    match old_curve.get(c) {
      None => Some(c)
      Some(_) if !known => None
      Some(k) =>
        match (named[k], moves.curves[k]) {
          (Some({ curve, .. }), _) => Some(first_curve + curve)
          (None, Some((j, _))) => Some(first_curve + j)
          _ => None
        }
    }
  }
  for c in own {
    c.kind = c.kind.map_points(p => to_point(p).unwrap_or(p))
  }
  let pieces = []
  let arcs = []
  for k, j in on_circle {
    if j >= 0 {
      arcs.push(curves[k])
    } else if moves.curves[k] is Some((_, true)) {
      pieces.push(curves[k])
    }
  }
  self.constraints = self.constraints.filter(constraint => {
    if constraint.kind is Coincident(p~, q~) {
      // A point of the sketch's own on the end of such an arc lies on the circle.
      if end_on_circle.get(q) is Some(c) && !old_point.contains(p) {
        constraint.kind = PointOnCurve(p~, c~)
      } else if end_on_circle.get(p) is Some(c) && !old_point.contains(q) {
        constraint.kind = PointOnCurve(p=q, c~)
      }
    }
    let kind = constraint.kind
    if pieces.any(c => kind.needs_whole_line(c)) ||
      arcs.any(c => kind.needs_arc_ends(c)) {
      return false
    }
    match kind.remap(to_point, to_curve) {
      Some(kind) => {
        constraint.kind = kind
        true
      }
      None => false
    }
  })
  for held in held_on {
    self.add_constraint(PointOnCurve(p=held.0, c=held.1)) |> ignore
  }
  // A new point or curve that matches an old one is that one, moved: it takes its id.
  let point_ids : Map[String, String] = Map([])
  for k, i in moves.id_points {
    if i >= 0 {
      point_ids[self.points[made[i]].id] = self.points[points[k]].id
    }
  }
  // Old curve by new curve, by their ids.
  let curve_ids : Map[String, String] = Map([])
  let stable = Set([])
  let turned = Set([])
  let unsure = Set([])
  let take = (k : Int32, j : Int32) => {
    let new = self.curves[first_curve + j]
    let old = self.curves[curves[k]]
    if curve_ids.contains(new.id) || stable.contains(old.id) {
      return
    }
    stable.insert(old.id)
    curve_ids[new.id] = old.id
    // It keeps how the sketch used it.
    new.construction = old.construction
    new.centerline = old.centerline
  }
  for k, name in named {
    if name is Some(name) {
      take(k, name.curve)
      let old = self.curves[curves[k]].id
      match name.turned {
        Some(true) => turned.insert(old)
        Some(false) => ()
        None => unsure.insert(old)
      }
    }
  }
  // The first half of a circle that is one curve now names the circle.
  for k, j in on_circle {
    if j >= 0 {
      take(k, j)
    }
  }
  for k, move_ in moves.curves {
    if move_ is Some((j, _)) {
      take(k, j)
    }
  }
  for k, j in moves.id_curves {
    if j >= 0 {
      take(k, j)
    }
  }
  // The ids change hands before the old curves go: what names one that stays must not lose it.
  let retired : Map[String, String] = Map([])
  for new, old in curve_ids {
    retired[old] = new
  }
  for i, c in self.curves {
    let now = if old_curve.contains(i) {
      retired.get(c.id)
    } else {
      curve_ids.get(c.id)
    }
    if now is Some(id) {
      self.curves[i] = { ..c, id, }
    }
  }
  // An offset of a curve that runs the other way now is on its other side; one that isn't known to is
  // left without its source.
  let follow = (source : String, forward : Bool) => {
    if unsure.contains(source) {
      (retired.get(source).unwrap_or(source), forward)
    } else {
      (source, forward != turned.contains(source))
    }
  }
  for offset in self.offsets {
    offset.sources = offset.sources.map(s => follow(s.0, s.1))
  }
  self.freeform_offsets = self.freeform_offsets.map(offset => {
    let (source, forward) = follow(offset.source, offset.forward)
    { ..offset, source, forward, }
  })
  let chains = self.freeform_chain_offsets.map(offset => {
    ..offset,
    sources: offset.sources.map(s => follow(s.0, s.1)),
  })
  self.freeform_chain_offsets = chains.copy()
  self.remove_curves(curves)
  // This isn't a deletion: an offset whose source is gone says so instead of coming apart.
  let remaining = Set::from_iter(self.curves.iter().map(c => c.id))
  self.freeform_chain_offsets = chains.filter(o => {
    o.outputs.all(id => remaining.contains(id))
  })
  self.remove_points(
    Array::makei(self.points.length(), i => i).filter(i => {
      old_ids.contains(self.points[i].id)
    }),
  )
  for i, p in self.points {
    if point_ids.get(p.id) is Some(id) {
      self.points[i] = { ..p, id, }
    }
  }
  self.links = keep
}
