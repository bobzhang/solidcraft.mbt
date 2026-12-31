// What a link draws, as points that curves share, and whether two readings of it are the same.
// Ported from `crates/sketch/src/link.rs`, with `ordered_nearby_points` of
// `solidcore/crates/solidcore-kernel/src/query/point_identity.rs` and `same_closed_arc_circle` of
// `solidcore/crates/cad-geom/src/sketch.rs`.

///|
/// Points of a link this near one another (mm) are one point.
const MERGE_TOL : Double = 1.0e-7

///|
/// The most curves and points one link draws.
pub const MAX_LINK_ENTITIES : Int32 = 20000

///|
/// How far (relative) a link that is read again may move and still be the same geometry.
const SAME_TOL : Double = 1.0e-6

///|
/// How far (relative) the points, knots and weights of a spline that is read again may lie from
/// those it had: such a spline is fitted anew each time.
const SPLINE_SAME_TOL : Double = 1.0e-9

///|
/// The most circles about one centre that are paired other than by rank.
const MAX_FAMILY : Int32 = 512

///|
/// What a link draws, in sketch coordinates.
#derive(Eq, Debug)
pub(all) enum LinkGeom {
  Point(@values.Vec2)
  Line(@values.Vec2, @values.Vec2)
  Circle(@values.Vec2, Double)
  /// Counter-clockwise about `c` from `a` to `b`.
  Arc(c~ : @values.Vec2, a~ : @values.Vec2, b~ : @values.Vec2)
  Conic(
    a~ : @values.Vec2,
    apex~ : @values.Vec2,
    b~ : @values.Vec2,
    rho~ : Double,
  )
  /// By its centre, the end of its major axis and its minor radius.
  Ellipse(c~ : @values.Vec2, major~ : @values.Vec2, minor~ : Double)
  Spline(
    pts~ : Array[@values.Vec2],
    control~ : Bool,
    degree~ : Int32,
    periodic~ : Bool,
    nurbs~ : Nurbs?,
  )
}

///|
/// A point that stands for the curve where it is matched by place.
pub fn LinkGeom::spot(self : LinkGeom) -> @values.Vec2 {
  match self {
    Point(p) => p
    Line(a, b) => (a + b).scale(0.5)
    Circle(c, r) => c + @values.vec2(r, 0.0)
    Arc(c~, a~, b~) => {
      let from = (a - c).angle()
      let sweep = rem_euclid((b - c).angle() - from, @values.TAU)
      let t = from + sweep * 0.5
      c + @values.vec2(@det.cos(t), @det.sin(t)).scale(c.dist(a))
    }
    Conic(a~, apex~, b~, ..) => (a + b).scale(0.25) + apex.scale(0.5)
    Ellipse(major~, ..) => major
    Spline(pts~, ..) =>
      pts.get(pts.length() / 2).unwrap_or(@values.vec2(0.0, 0.0))
  }
}

///|
fn position_in_range(p : @values.Vec2) -> Bool {
  p.is_finite() && p.x.abs() < MAX_COORD && p.y.abs() < MAX_COORD
}

///|
/// Whether a sketch can hold it: numbers in range, and neither points nor sides on one another.
fn LinkGeom::usable(self : LinkGeom) -> Bool {
  let ok = position_in_range
  match self {
    Point(p) => ok(p)
    Line(a, b) => ok(a) && ok(b) && a.dist(b) > MERGE_TOL
    Circle(c, r) => ok(c) && radius_in_range(r)
    Arc(c~, a~, b~) =>
      ok(c) && ok(a) && ok(b) && c.dist(a) > 1.0e-9 && a.dist(b) > MERGE_TOL
    Conic(a~, apex~, b~, rho~) =>
      ok(a) &&
      ok(apex) &&
      ok(b) &&
      a.dist(b) > MERGE_TOL &&
      rho > 1.0e-6 &&
      rho < 1.0 - 1.0e-6
    Ellipse(c~, major~, minor~) =>
      ok(c) && ok(major) && c.dist(major) > 1.0e-9 && radius_in_range(minor)
    Spline(pts~, control~, degree~, periodic~, nurbs~) =>
      pts.length() >= 2 &&
      pts.length() <= MAX_SPLINE_POINTS &&
      pts.all(ok) &&
      degree >= 1 &&
      degree <= @values.MAX_BEZIER_DEGREE &&
      (!periodic || (!control && degree == 3 && closes_smoothly(pts))) &&
      (match nurbs {
        Some(k) => control && !periodic && k.fits(pts.length(), degree)
        None => true
      })
  }
}

///|
fn closes_smoothly(pts : Array[@values.Vec2]) -> Bool {
  try periodic_beziers(pts) |> ignore catch {
    _ => false
  } noraise {
    _ => true
  }
}

///|
/// A curve of a link over the points of its layout.
priv enum LCurve {
  Line(Int32, Int32)
  Circle(Int32, Double)
  /// Its centre, start and end.
  Arc(Int32, Int32, Int32)
  /// Its ends, its apex and its rho.
  Conic(Int32, Int32, Int32, Double)
  Ellipse(Int32, Int32, Double)
  /// Its ends, its first inner point and how many there are, one after another.
  Spline(Int32, Int32, Int32, Int32, SplineForm)
}

///|
/// What the points of a spline don't say.
priv struct SplineForm {
  control : Bool
  degree : Int32
  periodic : Bool
  nurbs : Nurbs?
}

///|
/// What a link draws, as its points and the curves over them.
priv struct LinkLayout {
  pts : Array[@values.Vec2]
  /// Points that belong to no curve.
  lone : Array[Int32]
  curves : Array[LCurve]
}

///|
/// Beyond this a coordinate has no cell of the grid of points.
const GRID_MAX_COORD : Double = 1.0e11

///|
/// One over the side of a cell, 2^23: a cell is wider than `MERGE_TOL`.
const GRID_INV_CELL : Double = 8388608.0

///|
fn grid_cell(p : @values.Vec2) -> (Int64, Int64)? {
  if !p.is_finite() ||
    p.x.abs() >= GRID_MAX_COORD ||
    p.y.abs() >= GRID_MAX_COORD {
    return None
  }
  Some(
    (
      (p.x * GRID_INV_CELL).floor().to_int64(),
      (p.y * GRID_INV_CELL).floor().to_int64(),
    ),
  )
}

///|
/// The points of a layout as they are put together, found by where they are.
priv struct PointIndex {
  pts : Array[@values.Vec2]
  cells : Map[(Int64, Int64), Array[Int32]]
  exact : Map[(UInt64, UInt64), Int32]
}

///|
fn PointIndex::push(self : PointIndex, p : @values.Vec2) -> Int32 {
  let i = self.pts.length()
  self.pts.push(p)
  if grid_cell(p) is Some(cell) {
    match self.cells.get(cell) {
      Some(there) => there.push(i)
      None => self.cells[cell] = [i]
    }
  }
  let key = exact_key(p)
  if !self.exact.contains(key) {
    self.exact[key] = i
  }
  i
}

///|
/// The same for `0` and `-0`.
fn exact_key(p : @values.Vec2) -> (UInt64, UInt64) {
  ((p.x + 0.0).reinterpret_as_uint64(), (p.y + 0.0).reinterpret_as_uint64())
}

///|
/// The first point within `MERGE_TOL` of `p`, else a new one.
fn PointIndex::at(self : PointIndex, p : @values.Vec2) -> Int32 {
  let mut best = -1
  match grid_cell(p) {
    Some((x, y)) =>
      for dx in -1L..<=1L {
        for dy in -1L..<=1L {
          for i in self.cells.get((x + dx, y + dy)).unwrap_or([]) {
            if (best < 0 || i < best) && self.pts[i].dist(p) <= MERGE_TOL {
              best = i
            }
          }
        }
      }
    None => best = self.pts.search_by(q => q.dist(p) <= MERGE_TOL).unwrap_or(-1)
  }
  if best >= 0 {
    best
  } else {
    self.push(p)
  }
}

///|
/// The point at exactly `p`, else a new one: another end near a spline's would change its shape.
fn PointIndex::exactly(self : PointIndex, p : @values.Vec2) -> Int32 {
  match self.exact.get(exact_key(p)) {
    Some(i) => i
    None => self.push(p)
  }
}

///|
/// `geom` as points and the curves over them.
fn link_layout(
  geom : ArrayView[LinkGeom],
  kind : LinkKind,
) -> LinkLayout raise SketchError {
  if geom.length() > MAX_LINK_ENTITIES {
    raise TooLarge
  }
  let points : PointIndex = { pts: [], cells: Map([]), exact: Map([]), }
  let lone = []
  let seen_lone = Set([])
  let curves : Array[LCurve] = []
  // A face seen edge-on puts its edges onto one another; one line stands for them.
  let seen_lines = Set([])
  for g in geom {
    if !g.usable() {
      continue
    }
    match g {
      Point(p) => {
        let i = points.at(p)
        if seen_lone.insert_and_check(i) {
          lone.push(i)
        }
      }
      Line(a, b) => {
        let a = points.at(a)
        let b = points.at(b)
        if a != b && seen_lines.insert_and_check(@cmp.minmax(a, b)) {
          curves.push(Line(a, b))
        }
      }
      Circle(c, r) => curves.push(Circle(points.at(c), r))
      Arc(c~, a~, b~) => {
        let r = c.dist(a)
        let b = c +
          (b - c).normalized().unwrap_or(@values.vec2(1.0, 0.0)).scale(r)
        let c = points.at(c)
        let a = points.at(a)
        let b = points.at(b)
        if a != b && c != a {
          curves.push(Arc(c, a, b))
        }
      }
      Conic(a~, apex~, b~, rho~) => {
        let a = points.at(a)
        let b = points.at(b)
        let x = points.at(apex)
        if a != b && x != a && x != b {
          curves.push(Conic(a, b, x, rho))
        }
      }
      Ellipse(c~, major~, minor~) => {
        let c = points.at(c)
        let m = points.at(major)
        if c != m {
          curves.push(Ellipse(c, m, minor))
        }
      }
      Spline(pts~, control~, degree~, periodic~, nurbs~) => {
        let last = pts.length() - 1
        let a = points.exactly(pts[0])
        let first = points.pts.length()
        for k in 1..<last {
          points.push(pts[k]) |> ignore
        }
        let b = points.exactly(pts[last])
        curves.push(
          Spline(a, b, first, last - 1, { control, degree, periodic, nurbs, }),
        )
      }
    }
  }
  if !lone.is_empty() {
    let used = Set([])
    for c in curves {
      for p in c.points() {
        used.insert(p)
      }
    }
    lone.retain(i => !used.contains(i))
  }
  // A face seen edge-on: one line end to end stands for all of its edges. A section isn't seen so:
  // pieces on one line with a gap between them stay apart.
  if kind != Intersect &&
    lone.is_empty() &&
    curves.length() > 1 &&
    on_one_line(curves, points.pts) {
    let (a, b) = farthest_apart(points.pts)
    return { pts: [a, b], lone: [], curves: [Line(0, 1)], }
  }
  { pts: points.pts, lone, curves, }
}

///|
/// The two points that are farthest apart, as seen from the first one.
fn farthest_apart(pts : Array[@values.Vec2]) -> (@values.Vec2, @values.Vec2) {
  let farthest = (from : @values.Vec2) => {
    let mut best = from
    let mut far = @double.neg_infinity
    for p in pts {
      let d = p.dist(from)
      if d >= far {
        best = p
        far = d
      }
    }
    best
  }
  let a = farthest(pts.get(0).unwrap_or(@values.vec2(0.0, 0.0)))
  (a, farthest(a))
}

///|
/// Lines that all lie along one line: a face seen edge-on.
fn on_one_line(curves : Array[LCurve], pts : Array[@values.Vec2]) -> Bool {
  if !curves.all(c => c is Line(_, _)) {
    return false
  }
  let (a, b) = farthest_apart(pts)
  guard (b - a).normalized() is Some(dir) else { return true }
  let tol = fmax(MERGE_TOL, 1.0e-9 * a.dist(b))
  pts.all(p => (p - a).cross(dir).abs() <= tol)
}

///|
/// The points the curve uses, in order.
fn LCurve::points(self : LCurve) -> Array[Int32] {
  match self {
    Line(a, b) => [a, b]
    Circle(c, _) => [c]
    Arc(c, a, b) => [c, a, b]
    Conic(a, b, x, _) => [a, b, x]
    Ellipse(c, m, _) => [c, m]
    Spline(a, b, first, n, _) => [a, ..Array::makei(n, i => first + i), b]
  }
}

///|
/// The ends of a curve that has two, also where they are one point.
fn LCurve::chain_ends(self : LCurve) -> (Int32, Int32)? {
  match self {
    Line(a, b) | Arc(_, a, b) | Conic(a, b, _, _) | Spline(a, b, _, _, _) =>
      Some((a, b))
    Circle(_, _) | Ellipse(_, _, _) => None
  }
}

///|
/// The ends of an open curve.
fn LCurve::open_ends(self : LCurve) -> (Int32, Int32)? {
  if self is Spline(_, _, _, _, { periodic: true, .. }) {
    None
  } else {
    self.chain_ends()
  }
}

///|
/// The curve over the points `f` gives for its own. The inner points of a spline stay one after
/// another.
fn LCurve::renumbered(self : LCurve, f : (Int32) -> Int32) -> LCurve {
  match self {
    Line(a, b) => Line(f(a), f(b))
    Circle(c, r) => Circle(f(c), r)
    Arc(c, a, b) => Arc(f(c), f(a), f(b))
    Conic(a, b, x, rho) => Conic(f(a), f(b), f(x), rho)
    Ellipse(c, m, r) => Ellipse(f(c), f(m), r)
    Spline(a, b, first, n, form) =>
      Spline(f(a), f(b), if n > 0 { f(first) } else { 0 }, n, form)
  }
}

///|
/// Which kind of curve it is.
fn LCurve::shape(self : LCurve) -> Int32 {
  match self {
    Line(_, _) => 0
    Circle(_, _) => 1
    Arc(_, _, _) => 2
    Conic(_, _, _, _) => 3
    Ellipse(_, _, _) => 4
    Spline(_, _, _, _, _) => 5
  }
}

///|
/// The same kind of curve over the same points, whatever its radius or rho is.
fn LCurve::same_points(self : LCurve, other : LCurve) -> Bool {
  match (self, other) {
    (Line(a, b), Line(c, d)) => a == c && b == d
    (Circle(a, _), Circle(b, _)) => a == b
    (Arc(a, b, c), Arc(d, e, f)) => a == d && b == e && c == f
    (Conic(a, b, c, _), Conic(d, e, f, _)) => a == d && b == e && c == f
    (Ellipse(a, b, _), Ellipse(c, d, _)) => a == c && b == d
    (Spline(a, b, c, n, f), Spline(d, e, g, m, h)) =>
      a == d &&
      b == e &&
      (c == g || n == 0) &&
      n == m &&
      f.control == h.control &&
      f.degree == h.degree &&
      f.periodic == h.periodic &&
      (f.nurbs is Some(_)) == (h.nurbs is Some(_))
    _ => false
  }
}

///|
/// A curve of a reading, with where its points are.
priv struct Placed {
  curve : LCurve
  at : Array[@values.Vec2]
}

///|
fn placed(curves : Array[LCurve], pts : Array[@values.Vec2]) -> Array[Placed] {
  curves.map(curve => { curve, at: curve.points().map(i => pts[i]), })
}

///|
/// Whether two readings of a point are the same point.
fn near_point(p : @values.Vec2, q : @values.Vec2) -> Bool {
  p.dist(q) <= SAME_TOL * (1.0 + fmax(p.len(), q.len()))
}

///|
fn near_number(x : Double, y : Double) -> Bool {
  (x - y).abs() <= SAME_TOL * (1.0 + fmax(x.abs(), y.abs()))
}

///|
/// Whether two radii are told apart.
fn radii_apart(r : Double, s : Double) -> Bool {
  (r - s).abs() > MERGE_TOL * (1.0 + fmax(r.abs(), s.abs()))
}

///|
/// The same knots and weights, up to rounding.
fn same_nurbs(a : Nurbs?, b : Nurbs?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(a), Some(b)) => {
      let mut span = 0.0
      for l in [a.knots, b.knots] {
        for k in l {
          span = fmax(span, k.abs())
        }
      }
      let mut same = a.knots.length() == b.knots.length() &&
        a.weights.length() == b.weights.length()
      if same {
        for i, k in a.knots {
          same = same &&
            (k - b.knots[i]).abs() <= SPLINE_SAME_TOL * (1.0 + span)
        }
        for i, w in a.weights {
          let v = b.weights[i]
          same = same &&
            (w - v).abs() <= SPLINE_SAME_TOL * fmax(w.abs(), v.abs())
        }
      }
      same
    }
    _ => false
  }
}

///|
fn SplineForm::same(self : SplineForm, other : SplineForm) -> Bool {
  self.control == other.control &&
  self.degree == other.degree &&
  self.periodic == other.periodic &&
  same_nurbs(self.nurbs, other.nurbs)
}

///|
/// Whether two curves are the same one: points by `near`, a spline's by `spline_near`, radii and rho
/// by `close`. A line may run either way.
fn Placed::is_same(
  self : Placed,
  other : Placed,
  near : (@values.Vec2, @values.Vec2) -> Bool,
  spline_near : (@values.Vec2, @values.Vec2) -> Bool,
  close : (Double, Double) -> Bool,
) -> Bool {
  let (a, b) = (self.at, other.at)
  if a.length() != b.length() {
    return false
  }
  let all = (near : (@values.Vec2, @values.Vec2) -> Bool) => {
    for i, p in a {
      if !near(p, b[i]) {
        return false
      }
    }
    true
  }
  match (self.curve, other.curve) {
    (Line(_, _), Line(_, _)) =>
      all(near) || (near(a[0], b[1]) && near(a[1], b[0]))
    (Circle(_, r), Circle(_, s))
    | (Conic(_, _, _, r), Conic(_, _, _, s))
    | (Ellipse(_, _, r), Ellipse(_, _, s)) => all(near) && close(r, s)
    (Arc(_, _, _), Arc(_, _, _)) => all(near)
    (Spline(_, _, _, _, f), Spline(_, _, _, _, g)) =>
      f.same(g) && all(spline_near)
    _ => false
  }
}

///|
/// The same curve, read again.
fn same_curve(a : Placed, b : Placed) -> Bool {
  a.is_same(
    b,
    near_point,
    (p, q) => p.dist(q) <= SPLINE_SAME_TOL * (1.0 + fmax(p.len(), q.len())),
    near_number,
  )
}

///|
/// The same curve in the same place, wherever that is.
fn exact_curve(a : Placed, b : Placed) -> Bool {
  let near = (p : @values.Vec2, q : @values.Vec2) => p.dist(q) <= 1.0e-9
  a.is_same(b, near, near, (x, y) => (x - y).abs() <= 1.0e-9)
}

///|
/// Which curve of `b` each curve of `a` is, where the two are the same geometry in any order.
fn same_geometry(a : Array[Placed], b : Array[Placed]) -> Array[Int32]? {
  if a.length() != b.length() {
    return None
  }
  let mut in_order = true
  for i, x in a {
    if !same_curve(x, b[i]) {
      in_order = false
      break
    }
  }
  if in_order {
    return Some(Array::makei(a.length(), i => i))
  }
  if a.length() > 512 {
    return None
  }
  let used = Array::make(b.length(), false)
  let map = []
  for x in a {
    let mut found = -1
    for j, y in b {
      if !used[j] && same_curve(x, y) {
        found = j
        break
      }
    }
    if found < 0 {
      return None
    }
    used[found] = true
    map.push(found)
  }
  Some(map)
}

///|
/// Whether `fresh` is the outline `old` was, with only stations along its straight lines gone.
fn only_stations_gone(old : Array[Placed], fresh : Array[Placed]) -> Bool {
  let tol = 1.0e-6
  let line = (c : Placed) => c.curve is Line(_, _)
  let old_lines = old.filter(line)
  let fresh_lines = fresh.filter(line)
  if fresh_lines.length() >= old_lines.length() || old_lines.length() > 512 {
    return false
  }
  if same_geometry(old.filter(c => !line(c)), fresh.filter(c => !line(c)))
    is None {
    return false
  }
  let covered = Array::make(fresh_lines.length(), 0.0)
  let size = (at : Array[@values.Vec2]) => {
    tol * (1.0 + fmax(at[0].len(), at[1].len()))
  }
  let on = (x : @values.Vec2, at : Array[@values.Vec2]) => {
    let ab = at[1] - at[0]
    let t = clamp(
      (x - at[0]).dot(ab) / fmax(ab.dot(ab), @double.min_positive),
      0.0,
      1.0,
    )
    x.dist(at[0] + ab.scale(t)) <= size(at)
  }
  for c in old_lines {
    guard fresh_lines.search_by(l => on(c.at[0], l.at) && on(c.at[1], l.at))
      is Some(k) else {
      return false
    }
    covered[k] += c.at[0].dist(c.at[1])
  }
  for k, l in fresh_lines {
    if (l.at[0].dist(l.at[1]) - covered[k]).abs() > size(l.at) {
      return false
    }
  }
  true
}

///|
/// Whether each point of `new` is near the one of `old` in its place, and clearly nearer than any
/// other of `new`. False where it isn't clear, or takes more than `work` looks.
fn ordered_nearby_points(
  old : ArrayView[@values.Vec2],
  new : ArrayView[@values.Vec2],
  within : Double,
  work : Int32,
) -> Bool {
  if old.length() != new.length() ||
    old.length() > 20000 ||
    !old.all(p => p.is_finite()) ||
    !new.all(p => p.is_finite()) {
    return false
  }
  let mut work = work
  let sorted = (key : (@values.Vec2) -> Double) => {
    let l = Array::makei(new.length(), i => i)
    l.sort_by((a, b) => {
      let c = total_cmp(key(new[a]), key(new[b]))
      if c == 0 {
        a.compare(b)
      } else {
        c
      }
    })
    l
  }
  let xs = sorted(p => p.x)
  let ys = sorted(p => p.y)
  // How many of `l` come before the first that `past` holds for.
  let before = (l : Array[Int32], past : (@values.Vec2) -> Bool) => {
    let mut lo = 0
    let mut hi = l.length()
    while lo < hi {
      let mid = (lo + hi) / 2
      if past(new[l[mid]]) {
        hi = mid
      } else {
        lo = mid + 1
      }
    }
    lo
  }
  for i, p in old {
    let q = new[i]
    let distance = p.dist(q)
    let allowance = within * (1.0 + fmax(p.len(), q.len()))
    let radius = 2.0 * distance
    if !(radius.is_finite() && allowance.is_finite() && distance <= allowance) {
      return false
    }
    let x = (
      before(xs, q => q.x >= p.x - radius),
      before(xs, q => q.x > p.x + radius),
    )
    let y = (
      before(ys, q => q.y >= p.y - radius),
      before(ys, q => q.y > p.y + radius),
    )
    let near = if x.1 - x.0 <= y.1 - y.0 { xs[x.0:x.1] } else { ys[y.0:y.1] }
    for j in near {
      if work <= 0 {
        return false
      }
      work -= 1
      if i != j && !(distance < p.dist(new[j]) * 0.75) {
        return false
      }
    }
  }
  true
}
