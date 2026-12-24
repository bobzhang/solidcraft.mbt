// What the constructive seed reads from a sketch and how it intersects it.
// Ported from `crates/sketch/src/loci.rs`, shared there too by the placement
// point by point (`construct`) and the cluster decomposition (`decompose`).
//
// The driving constraints become relations between two points (`Rel`), on which
// the decomposition builds its clusters, and ties between more points (`Tie`),
// read where a placement has the points they are anchored on. Signs no residual
// keeps come from a reference layout. Ellipses, splines, conics, sweeps, arc
// lengths and curvature are not read: the solver handles them.
//
// Tolerances are relative to the loci's own size plus the rounding of the
// coordinates, so a construction far from the origin behaves like one near it.

///|
/// Two intersections nearer than this, by the size of the loci, are one.
const TANGENT : Double = 1.0e-6

///|
/// A point this near the line that mirrors two candidates is on neither side.
const ON_MIRROR : Double = 1.0e-9

///|
/// A distance shorter than this (mm) joins two points into one.
const ZERO_LENGTH : Double = 1.0e-9

///|
/// Loci considered per point.
const MAX_LOCI : Int32 = 16

///|
/// Direction sources read per line.
const MAX_SOURCES : Int32 = 4

///|
/// How many lines deep a direction is derived through angles between lines.
const DIRECTION_DEPTH : Int32 = 3

///|
/// Lines whose ties one placed point wakes through directions.
const MAX_WOKEN_LINES : Int32 = 16

///|
/// The least share of a group's axis, squared, a member must lie from the axis
/// end it is read against for the two to give the axis.
const FRAME_REACH : Double = 1.0e-4

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
/// The rounding of a position computed from coordinates up to `m`.
fn rounding(m : Double) -> Double {
  8.0 * EPSILON * m
}

///|
/// `rel` of the loci's `size` (at least 1 mm), plus the rounding of coordinates
/// up to `coords`.
fn loci_tol(rel : Double, size : Double, coords : Double) -> Double {
  rel * fmax(size, 1.0) + rounding(coords)
}

///|
/// Is a point `miss` away from a locus of `size` on it?
fn on_locus(miss : Double, size : Double, coords : Double) -> Bool {
  miss <= loci_tol(TANGENT, size, coords)
}

///|
fn clear_of_zero(v : Double, size : Double, coords : Double) -> Bool {
  v.abs() > loci_tol(ON_MIRROR, size, coords)
}

///|
/// How a driving constraint relates two points, as seen from either.
priv enum Rel {
  Same
  SameX
  SameY
  Dist(Double)
  OffsetX(Double)
  OffsetY(Double)
}

///|
/// A sort key, so that nothing depends on the order of the constraints.
fn Rel::key(self : Rel) -> (Int32, UInt64) {
  match self {
    Same => (0, 0UL)
    SameX => (1, 0UL)
    SameY => (2, 0UL)
    Dist(d) => (3, d.reinterpret_as_uint64())
    OffsetX(d) => (4, d.reinterpret_as_uint64())
    OffsetY(d) => (5, d.reinterpret_as_uint64())
  }
}

///|
/// The two points are one.
fn Rel::joins(self : Rel) -> Bool {
  match self {
    Same => true
    Dist(d) => d < ZERO_LENGTH
    _ => false
  }
}

///|
/// Along an axis of the sketch: it holds only in a frame turned as the sketch.
fn Rel::along_axis(self : Rel) -> Bool {
  self is (SameX | SameY | OffsetX(_) | OffsetY(_))
}

///|
fn Rel::size(self : Rel) -> Double {
  match self {
    Same | SameX | SameY => 0.0
    Dist(d) | OffsetX(d) | OffsetY(d) => d
  }
}

///|
/// Does it hold between `p` and `q`, to the tolerance of a locus of `scale`?
fn Rel::holds(
  self : Rel,
  p : @values.Vec2,
  q : @values.Vec2,
  scale : Double,
) -> Bool {
  let d = q - p
  let miss = match self {
    Same => d.len()
    SameX => d.x.abs()
    SameY => d.y.abs()
    Dist(v) => (d.len() - v).abs()
    OffsetX(v) => (d.x.abs() - v).abs()
    OffsetY(v) => (d.y.abs() - v).abs()
  }
  on_locus(miss, fmax(self.size(), scale), fmax(mag(p), mag(q)))
}

///|
/// The locus of a point so related to one at `at`, on `side` of it (±1, 0 when
/// unknown). `None` for a coincidence or an offset whose side is unknown.
fn Rel::locus(self : Rel, at : @values.Vec2, side : Double) -> Locus? {
  match self {
    Same => None
    SameX => Some(Straight(o=at, d=@values.vec2_y))
    SameY => Some(Straight(o=at, d=@values.vec2_x))
    Dist(r) => Some(Ring(c=at, r~))
    OffsetX(d) if d == 0.0 || side != 0.0 =>
      Some(Straight(o=at + @values.vec2_x.scale(side * d), d=@values.vec2_y))
    OffsetY(d) if d == 0.0 || side != 0.0 =>
      Some(Straight(o=at + @values.vec2_y.scale(side * d), d=@values.vec2_x))
    OffsetX(_) | OffsetY(_) => None
  }
}

///|
/// Which side of the anchor `p` was on, along x or y; 0 when unknown or level.
fn Rel::offset_side(
  self : Rel,
  p : @values.Vec2?,
  anchor : @values.Vec2?,
) -> Double {
  guard (p, anchor) is (Some(p), Some(a)) else { return 0.0 }
  let (delta, d) = match self {
    OffsetX(d) => (p.x - a.x, d)
    OffsetY(d) => (p.y - a.y, d)
    _ => return 0.0
  }
  side(delta, d, fmax(mag(p), mag(a))).unwrap_or(0.0)
}

///|
/// A relation between two points, as kept at each of them.
priv struct Edge {
  p : Int32
  q : Int32
  rel : Rel
}

///|
fn Edge::other(self : Edge, i : Int32) -> Int32 {
  if self.p == i {
    self.q
  } else {
    self.p
  }
}

///|
/// Where a point can be.
priv enum Locus {
  /// The circle about `c`.
  Ring(c~ : @values.Vec2, r~ : Double)
  /// The line through `o` along the unit direction `d`.
  Straight(o~ : @values.Vec2, d~ : @values.Vec2)
}

///|
/// How far `x` is from the locus.
fn Locus::miss(self : Locus, x : @values.Vec2) -> Double {
  match self {
    Ring(c~, r~) => (x.dist(c) - r).abs()
    Straight(o~, d~) => d.cross(x - o).abs()
  }
}

///|
/// The locus's own size; a line has none.
fn Locus::extent(self : Locus) -> Double {
  match self {
    Ring(r~, ..) => r
    Straight(..) => 0.0
  }
}

///|
fn Locus::origin(self : Locus) -> @values.Vec2 {
  match self {
    Ring(c~, ..) => c
    Straight(o~, ..) => o
  }
}

///|
/// The locus when the arithmetic can use it.
fn Locus::checked(self : Locus) -> Locus? {
  let ok = match self {
    Ring(c~, r~) =>
      in_range(c) && @values.is_finite(r) && r >= 0.0 && r <= MAX_COORD
    Straight(o~, d~) =>
      in_range(o) && d.is_finite() && (d.len() - 1.0).abs() < 1.0e-9
  }
  if ok {
    Some(self)
  } else {
    None
  }
}

///|
/// The intersection of two loci.
priv enum Meet {
  /// Parallel lines or concentric circles.
  Degenerate
  Empty
  One(at~ : @values.Vec2, transversal~ : Bool)
  /// Mirror images across the line of `mirror`: `pos` on its left.
  Two(pos~ : @values.Vec2, neg~ : @values.Vec2)
}

///|
/// The line, a point and a unit direction, across which the two intersections
/// mirror each other.
fn mirror_line(l1 : Locus, l2 : Locus) -> (@values.Vec2, @values.Vec2)? {
  match (l1, l2) {
    (Ring(c=c1, ..), Ring(c=c2, ..)) => (c2 - c1).normalized().map(u => (c1, u))
    (Ring(c~, ..), Straight(d~, ..)) | (Straight(d~, ..), Ring(c~, ..)) =>
      Some((c, @values.vec2(d.y, -d.x)))
    (Straight(..), Straight(..)) => None
  }
}

///|
fn meet(l1 : Locus, l2 : Locus) -> Meet {
  let noise = rounding(fmax(mag(l1.origin()), mag(l2.origin())))
  // The candidates are mid ± h·n, n to the left of the mirror line, and h² a
  // difference of squares of lengths up to `s`.
  fn chord(
    mid : @values.Vec2,
    h2 : Double,
    n : @values.Vec2,
    s : Double,
  ) -> Meet {
    let band = @det.powi(TANGENT * s, 2) + 2.0 * s * noise
    if !(h2 >= -band) {
      Empty
    } else if h2 <= band {
      One(at=mid, transversal=false)
    } else {
      let h = h2.sqrt()
      Two(pos=mid + n.scale(h), neg=mid - n.scale(h))
    }
  }

  match (l1, l2) {
    (Ring(c=c1, r=r1), Ring(c=c2, r=r2)) => {
      let d = c2 - c1
      let dd = d.len()
      if !(dd > loci_tol(TANGENT, fmax(r1, r2), fmax(mag(c1), mag(c2)))) {
        return Degenerate
      }
      let u = d.over(dd)
      let along = (r1 * r1 - r2 * r2 + dd * dd) / (2.0 * dd)
      chord(
        c1 + u.scale(along),
        r1 * r1 - along * along,
        u.perp(),
        fmax(fmax(fmax(r1, r2), dd), 1.0),
      )
    }
    (Ring(c~, r~), Straight(o~, d~)) | (Straight(o~, d~), Ring(c~, r~)) => {
      let foot = o + d.scale((c - o).dot(d))
      let off = (c - foot).dot(c - foot)
      // The mirror line runs along -perp(d), so d points to its left.
      chord(foot, r * r - off, d, fmax(fmax(r, off.sqrt()), 1.0))
    }
    (Straight(o=o1, d=d1), Straight(o=o2, d=d2)) => {
      let s = d1.cross(d2)
      if s.abs() < 1.0e-12 {
        return Degenerate
      }
      One(at=o1 + d1.scale((o2 - o1).cross(d2) / s), transversal=true)
    }
  }
}

///|
/// Which side of the mirror line of `l1` and `l2` the point `p` is on: positive
/// on its left; `None` when unknown or on the line.
fn branch(l1 : Locus?, l2 : Locus?, p : @values.Vec2?) -> Double? {
  guard (l1, l2, p) is (Some(l1), Some(l2), Some(p)) else { return None }
  guard mirror_line(l1, l2) is Some((o, u)) else { return None }
  let side = u.cross(p - o)
  if clear_of_zero(side, fmax(l1.extent(), l2.extent()), fmax(mag(p), mag(o))) {
    Some(side)
  } else {
    None
  }
}

///|
/// The crossing of the loci `now` that keeps the orientation `p` has to `then`,
/// the same loci in the reference layout. `None` when they do not cross or the
/// side is unknown.
fn crossing(
  now : (Locus, Locus),
  then : (Locus, Locus)?,
  p : @values.Vec2?,
) -> @values.Vec2? {
  match meet(now.0, now.1) {
    Two(pos~, neg~) => {
      let (t1, t2) = match then {
        Some((a, b)) => (Some(a), Some(b))
        None => (None, None)
      }
      branch(t1, t2, p).map(side => if side > 0.0 { pos } else { neg })
    }
    One(at~, transversal=true) => Some(at)
    One(..) | Empty | Degenerate => None
  }
}

///|
/// What one relation says about a point.
priv enum LocusShape {
  At(@values.Vec2)
  /// On `locus`; `then` is the same locus in the reference layout.
  On(locus~ : Locus, then~ : Locus?)
}

///|
/// One relation of a point to placed points, anchored on the lowest of them.
priv struct Item {
  anchor : Int32
  shape : LocusShape
}

///|
/// Where `place` puts a point, anchored on `a` ≤ `b`.
priv struct Fixed {
  at : @values.Vec2
  a : Int32
  b : Int32
  transversal : Bool
}

///|
/// Where the relations `items` put a point that was at `p_before`: every pair
/// of loci is intersected, and a candidate must lie on every other locus and
/// point too. A crossing is preferred to a touch, then the lowest anchors.
/// `None` when no pair pins the point down, or the relations conflict.
fn place(items : Array[Item], p_before : @values.Vec2?) -> Fixed? {
  let points : Array[(Int32, @values.Vec2)] = []
  let loci : Array[(Int32, Locus, Locus?)] = []
  for i in items {
    match i.shape {
      At(x) => points.push((i.anchor, x))
      On(locus~, then~) => loci.push((i.anchor, locus, then))
    }
  }
  // Is `x` on every point and locus but the ones it was built from?
  fn fits(
    x : @values.Vec2,
    from_point : Int32,
    from_i : Int32,
    from_j : Int32,
    scale : Double,
  ) -> Bool {
    let coords = mag(x)
    for k, p in points {
      if k != from_point && !on_locus(x.dist(p.1), fmax(0.0, scale), coords) {
        return false
      }
    }
    for k, l in loci {
      if k != from_i &&
        k != from_j &&
        !on_locus(l.1.miss(x), fmax(l.1.extent(), scale), coords) {
        return false
      }
    }
    true
  }

  let mut best : Fixed? = None
  fn offer(transversal : Bool, a : Int32, b : Int32, at : @values.Vec2) {
    let (a, b) = if a <= b { (a, b) } else { (b, a) }
    let better = match best {
      None => true
      Some(k) => (!transversal, (a, b)) < (!k.transversal, (k.a, k.b))
    }
    if in_range(at) && better {
      best = Some({ at, a, b, transversal, })
    }
  }

  for k, p in points {
    if fits(p.1, k, -1, -1, 0.0) {
      offer(true, p.0, p.0, p.1)
    }
  }
  for i in 0..<loci.length() {
    let (a1, l1, t1) = loci[i]
    for j in (i + 1)..<loci.length() {
      let (a2, l2, t2) = loci[j]
      let scale = fmax(l1.extent(), l2.extent())
      match meet(l1, l2) {
        Degenerate => ()
        // The constraints conflict here: the solver reports it.
        Empty => return None
        One(at~, transversal~) =>
          if fits(at, -1, i, j, scale) {
            offer(transversal, a1, a2, at)
          }
        Two(pos=left, neg=right) => {
          let at = match
            (fits(left, -1, i, j, scale), fits(right, -1, i, j, scale)) {
            (true, false) => Some(left)
            (false, true) => Some(right)
            (true, true) =>
              branch(t1, t2, p_before).map(side => {
                if side > 0.0 {
                  left
                } else {
                  right
                }
              })
            (false, false) => None
          }
          if at is Some(at) {
            offer(true, a1, a2, at)
          }
        }
      }
    }
  }
  best
}

///|
/// `d` turned by `by` radians.
fn turned(d : @values.Vec2, by : Double) -> @values.Vec2 {
  let (s, c) = @det.sin_cos(by)
  @values.vec2(d.x * c - d.y * s, d.x * s + d.y * c)
}

///|
/// `x` mirrored across the line through `o` along the unit direction `d`.
fn reflected(
  x : @values.Vec2,
  o : @values.Vec2,
  d : @values.Vec2,
) -> @values.Vec2 {
  let w = x - o
  o + d.scale(2.0 * w.dot(d)) - w
}

///|
/// The other one of `x` and `y` when `t` is one of them.
fn partner(t : Int32, x : Int32, y : Int32) -> Int32? {
  if t == x {
    Some(y)
  } else if t == y {
    Some(x)
  } else {
    None
  }
}

///|
/// The group axis `d` with `q = a·d + b·perp(d)`: `q` runs from an axis end to a
/// member at (a, b) from it. `None` when the member is too close to tell.
fn frame_axis(q : @values.Vec2, a : Double, b : Double) -> @values.Vec2? {
  let s = a * a + b * b
  if !(s >= FRAME_REACH && @values.is_finite(s)) {
    return None
  }
  let d = (q.scale(a) - q.perp().scale(b)).over(s)
  if in_range(d) {
    Some(d)
  } else {
    None
  }
}

///|
/// The lowest and highest reading of one value.
priv struct Span {
  lo : Double
  hi : Double
}

///|
fn Span::including(span : Span?, v : Double) -> Span {
  match span {
    Some(s) => { lo: fmin(s.lo, v), hi: fmax(s.hi, v), }
    None => { lo: v, hi: v, }
  }
}

///|
/// The value the readings agree on.
fn Span::agreed(self : Span) -> Double? {
  if self.hi - self.lo <= loci_tol(TANGENT, self.hi.abs(), 0.0) {
    Some(self.lo)
  } else {
    None
  }
}

///|
/// Where a line's direction comes from, besides its two placed ends.
#derive(Eq)
priv enum Src {
  /// Fixed in the sketch's frame.
  Along(@values.Vec2)
  /// The direction of the line `from` turned by `by`.
  Turned(from~ : Int32, by~ : Double)
}

///|
fn Src::key(self : Src) -> (Int32, Int32, UInt64, UInt64) {
  match self {
    Along(d) => (0, 0, d.x.reinterpret_as_uint64(), d.y.reinterpret_as_uint64())
    Turned(from~, by~) => (1, from, by.reinterpret_as_uint64(), 0UL)
  }
}

///|
/// A length: a value, or the distance between two points once both are placed.
#derive(Eq)
priv enum Len {
  Known(Double)
  Between(Int32, Int32)
}

///|
fn Len::value(self : Len, pos : (Int32) -> @values.Vec2?) -> Double? {
  let v = match self {
    Known(v) => v
    Between(a, b) => {
      guard pos(a) is Some(pa) && pos(b) is Some(pb) else { return None }
      pa.dist(pb)
    }
  }
  if @values.is_finite(v) && v <= MAX_COORD {
    Some(v)
  } else {
    None
  }
}

///|
/// A relation between more than two points; lines `l` by curve index.
#derive(Eq)
priv enum Tie {
  /// `p` lies on line `l`, or, for an end of `l`, `l` runs along its direction.
  Lies(p~ : Int32, l~ : Int32)
  /// `p` is `len` from line `l`, on its side in the reference.
  Apart(p~ : Int32, l~ : Int32, len~ : Len)
  /// `p − e` is normal to line `l`.
  Normal(p~ : Int32, e~ : Int32, l~ : Int32)
  /// `p` is halfway between `a` and `b`.
  Middle(p~ : Int32, a~ : Int32, b~ : Int32)
  /// `q` mirrors `p` across line `l`.
  Mirrored(p~ : Int32, q~ : Int32, l~ : Int32)
  /// |q1 − p1| = |q2 − p2|.
  SameLength(p1~ : Int32, q1~ : Int32, p2~ : Int32, q2~ : Int32)
  /// |b − c| = |a − c|.
  Equidistant(c~ : Int32, a~ : Int32, b~ : Int32)
  /// `p = o + u·d + v·perp(d)`, `d = x − o`: a member in its group's frame.
  Framed(p~ : Int32, o~ : Int32, x~ : Int32, u~ : Double, v~ : Double)
}

///|
fn Tie::key(self : Tie) -> FixedArray[UInt64] {
  fn u(i : Int32) {
    i.to_int64().reinterpret_as_uint64()
  }

  match self {
    Lies(p~, l~) => [0UL, u(p), u(l), 0UL, 0UL, 0UL]
    Apart(p~, l~, len=Known(v)) =>
      [1UL, u(p), u(l), 0UL, v.reinterpret_as_uint64(), 0UL]
    Apart(p~, l~, len=Between(a, b)) => [1UL, u(p), u(l), 1UL, u(a), u(b)]
    Normal(p~, e~, l~) => [2UL, u(p), u(e), u(l), 0UL, 0UL]
    Middle(p~, a~, b~) => [3UL, u(p), u(a), u(b), 0UL, 0UL]
    Mirrored(p~, q~, l~) => [4UL, u(p), u(q), u(l), 0UL, 0UL]
    SameLength(p1~, q1~, p2~, q2~) => [5UL, u(p1), u(q1), u(p2), u(q2), 0UL]
    Equidistant(c~, a~, b~) => [6UL, u(c), u(a), u(b), 0UL, 0UL]
    Framed(p~, o~, x~, u=a, v=b) =>
      [
        7UL,
        u(p),
        u(o),
        u(x),
        a.reinterpret_as_uint64(),
        b.reinterpret_as_uint64(),
      ]
  }
}

///|
/// The line whose direction it reads, or -1.
fn Tie::line(self : Tie) -> Int32 {
  match self {
    Lies(l~, ..) | Apart(l~, ..) | Normal(l~, ..) | Mirrored(l~, ..) => l
    _ => -1
  }
}

///|
/// The points it relates, line ends included, in order.
fn Tie::points(self : Tie, ends : (Int32) -> (Int32, Int32)?) -> Array[Int32] {
  let v = match self {
    Lies(p~, ..) => [p]
    Apart(p~, len=Known(_), ..) => [p]
    Apart(p~, len=Between(a, b), ..) => [p, a, b]
    Normal(p~, e=q, ..) | Mirrored(p~, q~, ..) => [p, q]
    Middle(p~, a~, b~) | Equidistant(c=p, a~, b~) | Framed(p~, o=a, x=b, ..) =>
      [p, a, b]
    SameLength(p1~, q1~, p2~, q2~) => [p1, q1, p2, q2]
  }
  if self.line() >= 0 && ends(self.line()) is Some((a, b)) {
    v.push(a)
    v.push(b)
  }
  v.sort()
  v.dedup()
  v
}

///|
/// A circle or arc: its centre, and an arc's ends.
priv struct RoundPoints {
  c : Int32
  ends : (Int32, Int32)?
}

///|
/// Everything the seed reads from a sketch, with the reference layout that
/// picks branches and signs.
priv struct Reading {
  rels : Array[(Int32, Int32, Rel)]
  /// Per point: its relations, by the other point.
  adj : Array[Array[Edge]]
  ties : Array[Tie]
  /// Per tie: the points it relates.
  tie_points : Array[Array[Int32]]
  /// Per point: the ties it takes part in.
  ties_of : Array[Array[Int32]]
  /// Per curve: a line's ends.
  lines : Array[(Int32, Int32)?]
  /// Per curve: a line's direction sources.
  sources : Array[Array[Src]]
  /// Per curve: the lines whose direction derives from it.
  dependents : Array[Array[Int32]]
  /// Per curve: the ties that read its direction.
  reading_dir : Array[Array[Int32]]
  /// Per point: the lines it ends.
  lines_of : Array[Array[Int32]]
  /// Per point: its place in the reference layout.
  before : Array[@values.Vec2?]
}

///|
/// The value each group of `m` items agrees on: `direct` values per item, groups
/// joined by `equal`.
fn agreed_values(
  m : Int32,
  direct : Array[(Int32, Double)],
  equal : Array[(Int32, Int32)],
) -> Array[Double?] {
  let parent = Array::makei(m, i => i)
  for e in equal {
    if e.0 >= 0 && e.1 >= 0 && e.0 < m && e.1 < m {
      @union_find.union(parent, e.0, e.1)
    }
  }
  let span : Array[Span?] = Array::make(m, None)
  for d in direct {
    let root = @union_find.find(parent, d.0)
    if root >= 0 && root < m {
      span[root] = Some(Span::including(span[root], d.1))
    }
  }
  Array::makei(m, i => {
    match span[@union_find.find(parent, i)] {
      Some(s) => s.agreed()
      None => None
    }
  })
}

///|
/// Horizontal (true) or vertical (false) when `angle` is a multiple of a quarter
/// turn.
fn level_at(angle : Double) -> Bool? {
  if @det.sin(angle).abs() < 1.0e-12 {
    Some(true)
  } else if @det.cos(angle).abs() < 1.0e-12 {
    Some(false)
  } else {
    None
  }
}

///|
/// Per line: horizontal (true) or vertical (false), from the constraints that
/// say so carried through parallel, collinear, perpendicular lines and quarter
/// turns. Lines whose readings contradict each other have only their own; a line
/// with a line angle has none, as the angle gives it a direction with a sign.
fn levels(
  lines : Array[(Int32, Int32)?],
  cons : Array[ConstraintKind],
) -> Array[Bool?] {
  let m = lines.length()
  fn is_line(l : Int32) {
    lines.get(l) is Some(Some(_))
  }

  let adj : Array[Array[(Int32, Bool)]] = Array::makei(m, _ => [])
  let seeds : Array[Array[Bool]] = Array::makei(m, _ => [])
  let angled = Array::make(m, false)
  fn link(a : Int32, b : Int32, swap : Bool) {
    if a != b && is_line(a) && is_line(b) {
      adj[a].push((b, swap))
      adj[b].push((a, swap))
    }
  }

  fn seed(l : Int32, row : Bool) {
    if is_line(l) {
      seeds[l].push(row)
    }
  }

  for k in cons {
    match k {
      Parallel(a~, b~) | Collinear(a~, b~) => link(a, b, false)
      Perpendicular(a~, b~) => link(a, b, true)
      Angle(a~, b~, value~, ..) =>
        if @values.is_finite(value) && level_at(value) is Some(same) {
          link(a, b, !same)
        }
      Horizontal(l~) => seed(l, true)
      Vertical(l~) => seed(l, false)
      LineAngle(l~, value~) => {
        if l >= 0 && l < m {
          angled[l] = true
        }
        if @values.is_finite(value) && level_at(value) is Some(row) {
          seed(l, row)
        }
      }
      _ => ()
    }
  }
  // Per component, breadth first from its lowest line: each line's parity to the
  // root, and the root's level all agree on.
  let parity : Array[Bool?] = Array::make(m, None)
  let out : Array[Bool?] = Array::make(m, None)
  for root in 0..<m {
    if parity[root] is Some(_) || !is_line(root) {
      continue
    }
    let comp = [root]
    parity[root] = Some(false)
    let mut consistent = true
    let mut read = false
    let mut level : Bool? = None
    let mut k = 0
    while k < comp.length() {
      let x = comp[k]
      k += 1
      let px = parity[x].unwrap_or(false)
      for s in seeds[x] {
        let at_root = s != px
        if !read {
          read = true
          level = Some(at_root)
        } else if level != Some(at_root) {
          level = None
        }
      }
      for entry in adj[x] {
        let (y, swap) = entry
        match parity[y] {
          Some(py) => consistent = consistent && py == (px != swap)
          None => {
            parity[y] = Some(px != swap)
            comp.push(y)
          }
        }
      }
    }
    for x in comp {
      if angled[x] {
        continue
      }
      let px = parity[x].unwrap_or(false)
      out[x] = match level {
        Some(at_root) if consistent => Some(at_root != px)
        // A contradiction: the line's own readings, when they agree.
        _ =>
          match seeds[x] {
            [first, ..] as own if own.all(v => v == first) => Some(first)
            _ => None
          }
      }
    }
  }
  out
}

///|
fn Sketch::round_points(self : Sketch, k : Int32) -> RoundPoints? {
  let n = self.points.length()
  fn ok(p : Int32) {
    p >= 0 && p < n
  }

  match self.curves.get(k) {
    Some({ kind: Circle(c~, ..), .. }) if ok(c) => Some({ c, ends: None, })
    Some({ kind: Arc(c~, a~, b~), .. }) if ok(c) &&
      ok(a) &&
      ok(b) &&
      c != a &&
      c != b => Some({ c, ends: Some((a, b)), })
    _ => None
  }
}

///|
/// Per curve: a circle's or arc's radius as the driving dimensions set it, also
/// through equal ones, or a fixed or linked circle's own; a rigid group's member's.
fn seed_radii(sk : Sketch) -> Array[Double?] {
  let radii = []
  let equal = []
  for k, c in sk.curves {
    if c.kind is Circle(r~, ..) &&
      (c.fixed || c.link is Some(_)) &&
      radius_in_range(r) {
      radii.push((k, r))
    }
  }
  for f in sk.frame_rows() {
    if f.scale is Fixed {
      for entry in f.radii {
        let r = entry.1 * f.length
        if radius_in_range(r) {
          radii.push((entry.0, r))
        }
      }
    }
  }
  fn round(k : Int32) {
    sk.round_points(k) is Some(_)
  }

  let held = sk.held_mask()
  for i, c in sk.constraints {
    if c.driven || (held is Some(h) && h[i]) {
      continue
    }
    match c.kind {
      Radius(c~, value~) =>
        if round(c) && radius_in_range(value) {
          radii.push((c, value))
        }
      Diameter(c~, value~) =>
        if round(c) && radius_in_range(value / 2.0) {
          radii.push((c, value / 2.0))
        }
      Equal(a~, b~) => if round(a) && round(b) { equal.push((a, b)) }
      _ => ()
    }
  }
  agreed_values(sk.curves.length(), radii, equal)
}

///|
/// The unit direction of the line `ends` at the positions `pos`.
fn direction_of(
  ends : (Int32, Int32)?,
  pos : (Int32) -> @values.Vec2?,
) -> @values.Vec2? {
  guard ends is Some((a, b)) && pos(b) is Some(pb) && pos(a) is Some(pa) else {
    return None
  }
  (pb - pa).normalized()
}

///|
/// Read the driving constraints of `sk`. `before(i)` is point `i`'s place in the
/// reference layout (`None`: unknown, and what it would decide is not read),
/// `radius` the radii (`seed_radii`). The frame ties of the group members in
/// `left_out` are not read: the solve places them from their group's axis.
///
/// Every constraint on a line is read as a tie; a tie on a horizontal or
/// vertical line is then lowered to the relations between two points it amounts
/// to, which the decomposition builds clusters on.
fn read_loci(
  sk : Sketch,
  before : (Int32) -> @values.Vec2?,
  on_curve : Array[(Int32, Int32)],
  radius : Array[Double?],
  left_out : Array[Bool],
) -> Reading {
  let n = sk.points.length()
  let m = sk.curves.length()
  let before = Array::makei(n, i => {
    match before(i) {
      Some(p) if in_range(p) => Some(p)
      _ => None
    }
  })
  fn known(p : Int32) -> Bool {
    p >= 0 && p < n
  }

  fn rf(i : Int32) -> @values.Vec2? {
    match before.get(i) {
      Some(p) => p
      None => None
    }
  }

  let lines = sk.curves.map(c => {
    match c.kind {
      Line(a~, b~) if known(a) && known(b) && a != b => Some((a, b))
      _ => None
    }
  })
  let rounds = Array::makei(m, k => sk.round_points(k))
  fn line(l : Int32) -> (Int32, Int32)? {
    match lines.get(l) {
      Some(e) => e
      None => None
    }
  }

  fn round(k : Int32) -> RoundPoints? {
    match rounds.get(k) {
      Some(r) => r
      None => None
    }
  }

  let cons = []
  let held = sk.held_mask()
  for i, c in sk.constraints {
    if !c.driven && !(held is Some(h) && h[i]) && !sk.follows_its_source(c.kind) {
      cons.push(c.kind)
    }
  }
  fn dim(v : Double) -> Double? {
    if @values.is_finite(v) && v >= 0.0 && v <= MAX_COORD {
      Some(v)
    } else {
      None
    }
  }

  // Radii and lengths the dimensions set, also through equal curves.
  let lengths = []
  let equal_lines = []
  for k in cons {
    match k {
      Length(l~, value~) =>
        if line(l) is Some(_) && dim(value) is Some(v) {
          lengths.push((l, v))
        }
      Equal(a~, b~) =>
        if line(a) is Some(_) && line(b) is Some(_) {
          equal_lines.push((a, b))
        }
      _ => ()
    }
  }
  let length = agreed_values(m, lengths, equal_lines)
  let level = levels(lines, cons)
  fn r_of(k : Int32) -> Double? {
    match radius.get(k) {
      Some(r) => r
      None => None
    }
  }

  fn level_of(l : Int32) -> Bool? {
    match level.get(l) {
      Some(v) => v
      None => None
    }
  }

  fn ref_dir(l : Int32) -> @values.Vec2? {
    direction_of(line(l), rf)
  }

  let rels : Array[(Int32, Int32, Rel)] = []
  let ties : Array[Tie] = []
  let touch = Ref(None)
  fn rel(p : Int32, q : Int32, r : Rel) {
    if p != q && known(p) && known(q) {
      rels.push((p, q, r))
    }
  }

  // Two points `d` apart, along `axis` when it is not aligned.
  fn along(axis : LinearAxis, d : Double) -> Rel {
    match axis {
      Aligned => Dist(d)
      Horizontal => OffsetX(d)
      Vertical => OffsetY(d)
    }
  }

  for k in cons {
    match k {
      Coincident(p~, q~) => rel(p, q, Same)
      HorizontalPoints(p~, q~) => rel(p, q, SameY)
      VerticalPoints(p~, q~) => rel(p, q, SameX)
      Distance(p~, q~, value~) =>
        if dim(value) is Some(d) {
          rel(p, q, Dist(d))
        }
      DistanceX(p~, q~, value~) =>
        if dim(value) is Some(d) {
          rel(p, q, OffsetX(d))
        }
      DistanceY(p~, q~, value~) =>
        if dim(value) is Some(d) {
          rel(p, q, OffsetY(d))
        }
      PointOnCurve(p~, c~) if known(p) =>
        if line(c) is Some(_) {
          ties.push(Lies(p~, l=c))
        } else if round(c) is Some(rd) {
          match (r_of(c), rd.ends) {
            (Some(r), _) => rel(rd.c, p, Dist(r))
            (None, Some((a, b))) if p != a && p != b =>
              ties.push(Equidistant(c=rd.c, a~, b=p))
            _ => ()
          }
        }
      PointLineDistance(p~, l~, value~) if known(p) && line(l) is Some(_) =>
        if dim(value) is Some(d) {
          ties.push(Apart(p~, l~, len=Known(d)))
        }
      LinearDiameter(p~, l~, value~) if known(p) && line(l) is Some(_) =>
        if dim(value / 2.0) is Some(d) {
          ties.push(Apart(p~, l~, len=Known(d)))
        }
      // The centre lies the radius ± the gap from the line.
      LineCircleDistance(l~, c~, value~, inside~, far~) if line(l) is Some(_) =>
        if round(c) is Some(rd) && r_of(c) is Some(r) {
          let d = if far {
            value - r
          } else if inside {
            r - value
          } else {
            r + value
          }
          if dim(d) is Some(d) {
            ties.push(Apart(p=rd.c, l~, len=Known(d)))
          }
        }
      PointCircleDistance(p~, c~, value~, inside~, far~, axis~) =>
        if round(c) is Some(rd) &&
          r_of(c) is Some(r) &&
          dim(apart_for_circle_edge_gap(value, r, inside, far)) is Some(d) {
          rel(rd.c, p, along(axis, d))
        }
      CircleCircleDistance(a~, b~, value~, circles~, axis~) =>
        if round(a) is Some(ra) &&
          round(b) is Some(rb) &&
          r_of(a) is Some(r_a) &&
          r_of(b) is Some(r_b) &&
          dim(circles.centres_apart(value, r_a, r_b)) is Some(d) {
          rel(ra.c, rb.c, along(axis, d))
        }
      Tangent(a~, b~) => {
        let (l, curve) = if line(a) is Some(_) { (a, b) } else { (b, a) }
        if line(l) is Some(_) && round(curve) is Some(rd) {
          let len = match (r_of(curve), rd.ends) {
            (Some(r), _) => Some(Known(r))
            (None, Some((s, _))) => Some(Between(rd.c, s))
            (None, None) => None
          }
          if len is Some(len) {
            ties.push(Apart(p=rd.c, l~, len~))
          }
          // The radius to the touch point is normal to the line.
          if touch_point(sk, k, on_curve, touch) is Some(e) &&
            known(e) &&
            e != rd.c {
            ties.push(Normal(p=rd.c, e~, l~))
          }
        } else if r_of(a) is Some(r1) &&
          r_of(b) is Some(r2) &&
          round(a) is Some(k1) &&
          round(b) is Some(k2) {
          // External or internal, as the residual picks it on the reference.
          fn ref_r(k : Int32, rd : RoundPoints) -> Double? {
            match (sk.curves.get(k), rd.ends) {
              (Some({ kind: Circle(r~, ..), .. }), _) => Some(r)
              (_, Some((s, _))) =>
                match (rf(rd.c), rf(s)) {
                  (Some(c), Some(s)) => Some(c.dist(s))
                  _ => None
                }
              _ => None
            }
          }

          if rf(k1.c) is Some(c1) &&
            rf(k2.c) is Some(c2) &&
            ref_r(a, k1) is Some(q1) &&
            ref_r(b, k2) is Some(q2) {
            let d = c1.dist(c2)
            let external = (d - (q1 + q2)).abs() <= (d - (q1 - q2).abs()).abs()
            rel(
              k1.c,
              k2.c,
              Dist(if external { r1 + r2 } else { (r1 - r2).abs() }),
            )
          }
        }
      }
      Concentric(a~, b~) =>
        if round(a) is Some(k1) && round(b) is Some(k2) {
          rel(k1.c, k2.c, Same)
        }
      SlotOverallLength(a~, b~, value~) =>
        if round(a) is Some(k1) &&
          round(b) is Some(k2) &&
          r_of(a) is Some(r1) &&
          r_of(b) is Some(r2) &&
          dim(value - r1 - r2) is Some(d) {
          rel(k1.c, k2.c, Dist(d))
        }
      Midpoint(p~, l~) if known(p) =>
        if line(l) is Some((a, b)) && p != a && p != b {
          ties.push(Lies(p~, l~))
          ties.push(Middle(p~, a~, b~))
        }
      Symmetric(p~, q~, l~) if known(p) &&
        known(q) &&
        p != q &&
        line(l) is Some(_) => {
        ties.push(Normal(p~, e=q, l~))
        ties.push(Mirrored(p~, q~, l~))
      }
      Collinear(a~, b~) =>
        if line(a) is Some((a0, a1)) && line(b) is Some((b0, b1)) {
          ties.push(Lies(p=b0, l=a))
          ties.push(Lies(p=b1, l=a))
          ties.push(Lies(p=a0, l=b))
          ties.push(Lies(p=a1, l=b))
        }
      Equal(a~, b~) =>
        if line(a) is Some((a0, a1)) && line(b) is Some((b0, b1)) {
          if length[a] is None {
            ties.push(SameLength(p1=a0, q1=a1, p2=b0, q2=b1))
          }
        } else if round(a) is Some({ c: c1, ends: Some((s1, _)), }) &&
          round(b) is Some({ c: c2, ends: Some((s2, _)), }) &&
          r_of(a) is None {
          ties.push(SameLength(p1=c1, q1=s1, p2=c2, q2=s2))
        }
      _ => ()
    }
  }
  // A group holds each member at its place in the frame of its axis, and a rigid
  // group's axis keeps its length.
  for f in sk.frame_rows() {
    let (o, x) = (f.o, f.x)
    if !known(o) || !known(x) || o == x {
      continue
    }
    if f.scale is Fixed && dim(f.length) is Some(l0) {
      rel(o, x, Dist(l0))
    }
    for entry in f.points {
      let (p, { x: u, y: v, }) = entry
      if known(p) && !left_out.get(p).unwrap_or(false) {
        ties.push(Framed(p~, o~, x~, u~, v~))
      }
    }
  }
  for l, ends in lines {
    if ends is Some((a, b)) && length[l] is Some(d) {
      rel(a, b, Dist(d))
    }
  }
  for k, rd in rounds {
    guard rd is Some({ c, ends: Some((a, b)), }) else { continue }
    if sk.offset_arc_follows_source(k) {
      continue
    }
    match r_of(k) {
      Some(r) => {
        rel(c, a, Dist(r))
        rel(c, b, Dist(r))
      }
      None => if a != b { ties.push(Equidistant(c~, a~, b~)) }
    }
  }

  // Line directions: fixed ones, and turns from other lines.
  let sources : Array[Array[Src]] = Array::makei(m, _ => [])
  // The turn from `from` to `l` among `base` and `base + π` the reference has.
  fn turn_between(from : Int32, l : Int32, base : Double) -> Double {
    match (ref_dir(from), ref_dir(l)) {
      (Some(f), Some(d)) if turned(f, base).dot(d) < 0.0 => base + PI
      _ => base
    }
  }

  fn parallel(a : Int32, b : Int32, base : Double) {
    if a != b && line(a) is Some(_) && line(b) is Some(_) {
      sources[b].push(Turned(from=a, by=turn_between(a, b, base)))
      sources[a].push(Turned(from=b, by=turn_between(b, a, base)))
    }
  }

  for k in cons {
    match k {
      LineAngle(l~, value~) =>
        if line(l) is Some(_) && @values.is_finite(value) {
          sources[l].push(Along(@geom.from_angle(value)))
        }
      Angle(a~, b~, value~, flip~) =>
        if a != b &&
          line(a) is Some(_) &&
          line(b) is Some(_) &&
          @values.is_finite(value) &&
          value.abs() <= MAX_COORD {
          let by = value + (if flip { PI } else { 0.0 })
          sources[b].push(Turned(from=a, by~))
          sources[a].push(Turned(from=b, by=-by))
        }
      Parallel(a~, b~) | Collinear(a~, b~) => parallel(a, b, 0.0)
      Perpendicular(a~, b~) => parallel(a, b, FRAC_PI_2)
      _ => ()
    }
  }
  // A row or column gives no sign: the reference's.
  for l in 0..<m {
    if level[l] is Some(row) {
      let axis = if row { @values.vec2_x } else { @values.vec2_y }
      let back = ref_dir(l) is Some(d) && d.dot(axis) < 0.0
      sources[l].push(Along(if back { -axis } else { axis }))
    }
  }
  let dependents : Array[Array[Int32]] = Array::makei(m, _ => [])
  for l, list in sources {
    list.sort_by((a, b) => a.key().compare(b.key()))
    list.dedup()
    list.truncate(MAX_SOURCES)
    // A line with a direction runs along it from either end.
    if line(l) is Some((_, b)) && !list.is_empty() {
      ties.push(Lies(p=b, l~))
    }
    for s in list {
      if s is Turned(from~, ..) {
        dependents[from].push(l)
      }
    }
  }
  for d in dependents {
    d.sort()
    d.dedup()
  }

  // Ties on a horizontal or vertical line as relations between two points.
  fn lowered(row : Bool, d : Double?) -> Rel {
    match (row, d) {
      (true, None) => SameY
      (false, None) => SameX
      (true, Some(d)) => OffsetY(d)
      (false, Some(d)) => OffsetX(d)
    }
  }

  ties.retain(t => {
    guard line(t.line()) is Some((a, b)) && level_of(t.line()) is Some(row) else {
      return true
    }
    match t {
      Lies(p~, ..) => {
        rel(a, p, lowered(row, None))
        rel(b, p, lowered(row, None))
      }
      Apart(p~, len=Known(d), ..) => {
        rel(a, p, lowered(row, Some(d)))
        rel(b, p, lowered(row, Some(d)))
      }
      Normal(p~, e~, ..) => rel(e, p, lowered(!row, None))
      _ => return true
    }
    false
  })
  let keyed = ties.map(t => (t.key(), t))
  keyed.sort_by((a, b) => {
    for i in 0..<a.0.length() {
      let c = a.0[i].compare(b.0[i])
      if c != 0 {
        return c
      }
    }
    0
  })
  let ties = keyed.map(t => t.1)
  ties.dedup()
  let tie_points = ties.map(t => t.points(line).filter(known))
  let ties_of : Array[Array[Int32]] = Array::makei(n, _ => [])
  let reading_dir : Array[Array[Int32]] = Array::makei(m, _ => [])
  for i, t in ties {
    for p in tie_points[i] {
      ties_of[p].push(i)
    }
    if t.line() >= 0 && t.line() < m {
      reading_dir[t.line()].push(i)
    }
  }
  let lines_of : Array[Array[Int32]] = Array::makei(n, _ => [])
  for l, ends in lines {
    if ends is Some((a, b)) {
      lines_of[a].push(l)
      lines_of[b].push(l)
    }
  }
  let adj : Array[Array[Edge]] = Array::makei(n, _ => [])
  for r in rels {
    let e : Edge = { p: r.0, q: r.1, rel: r.2, }
    adj[e.p].push(e)
    adj[e.q].push(e)
  }
  for i, list in adj {
    list.sort_by((a, b) => {
      (a.other(i), a.rel.key()).compare((b.other(i), b.rel.key()))
    })
  }
  {
    rels,
    adj,
    ties,
    tie_points,
    ties_of,
    lines,
    sources,
    dependents,
    reading_dir,
    lines_of,
    before,
  }
}

///|
/// The points as one frame has them: `at(i)` the place of point `i`, `None`
/// while it has none; `oriented` when the frame is turned as the sketch is.
priv struct View {
  at : (Int32) -> @values.Vec2?
  oriented : Bool
}

///|
/// How many points the sketch has.
fn Reading::points(self : Reading) -> Int32 {
  self.adj.length()
}

///|
fn Reading::adj(self : Reading, i : Int32) -> Array[Edge] {
  self.adj.get(i).unwrap_or([])
}

///|
fn Reading::ties_of(self : Reading, i : Int32) -> Array[Int32] {
  self.ties_of.get(i).unwrap_or([])
}

///|
fn Reading::before(self : Reading, i : Int32) -> @values.Vec2? {
  match self.before.get(i) {
    Some(p) => p
    None => None
  }
}

///|
/// The points related to `i` by a relation or a tie.
fn Reading::neighbours(self : Reading, i : Int32) -> Array[Int32] {
  let out = self.adj(i).map(e => e.other(i))
  for t in self.ties_of(i) {
    out.append(self.tie_points[t])
  }
  out.retain(o => o != i)
  out
}

///|
/// The points a tie may now place once `p` is placed, each once: those of its
/// ties, and of the ties reading the direction of a line it ends or of a line
/// whose direction derives from one.
fn Reading::woken(self : Reading, p : Int32) -> Array[Int32] {
  let lines = self.lines_of.get(p).unwrap_or([]).copy()
  let mut start = 0
  deeper~: for _ in 0..<DIRECTION_DEPTH {
    let end = lines.length()
    for k in start..<end {
      for d in self.dependents[lines[k]] {
        if lines.length() >= MAX_WOKEN_LINES {
          break deeper~
        }
        if !lines.contains(d) {
          lines.push(d)
        }
      }
    }
    start = end
  }
  let out = []
  for t in self.ties_of(p) {
    out.append(self.tie_points[t])
  }
  for l in lines {
    for t in self.reading_dir[l] {
      out.append(self.tie_points[t])
    }
  }
  out.retain(o => o != p)
  out.sort()
  out.dedup()
  out
}

///|
/// The relations of `t` to points placed in `view`, at most `MAX_LOCI`, the ones
/// between two points first.
fn Reading::items(self : Reading, t : Int32, view : View) -> Array[Item] {
  let out = []
  let t_before = self.before(t)
  for e in self.adj(t) {
    if out.length() >= MAX_LOCI {
      return out
    }
    if !view.oriented && e.rel.along_axis() {
      continue
    }
    let anchor = e.other(t)
    guard (view.at)(anchor) is Some(at) else { continue }
    if e.rel is Same {
      out.push({ anchor, shape: At(at), })
      continue
    }
    let anchor_before = self.before(anchor)
    let side = e.rel.offset_side(t_before, anchor_before)
    guard e.rel.locus(at, side) is Some(locus) else { continue }
    let then = match anchor_before {
      Some(b) => e.rel.locus(b, side)
      None => None
    }
    out.push({ anchor, shape: On(locus~, then~), })
  }
  for ti in self.ties_of(t) {
    if out.length() >= MAX_LOCI {
      break
    }
    if self.tie_item(self.ties[ti], t, view) is Some(item) {
      out.push(item)
    }
  }
  out
}

///|
/// Does `t` at `x` hold every relation and tie to the points placed in `view`?
fn Reading::holds(
  self : Reading,
  t : Int32,
  x : @values.Vec2,
  view : View,
) -> Bool {
  fn pos(i : Int32) {
    if i == t {
      Some(x)
    } else {
      (view.at)(i)
    }
  }

  self
  .adj(t)
  .all(e => {
    match (view.at)(e.other(t)) {
      Some(q) => e.rel.holds(x, q, 0.0)
      None => true
    }
  }) &&
  self.ties_of(t).all(ti => self.tie_holds(self.ties[ti], pos))
}

///|
fn Reading::ends(self : Reading, l : Int32) -> (Int32, Int32)? {
  match self.lines.get(l) {
    Some(e) => e
    None => None
  }
}

///|
/// Line `l`'s unit direction in the reference layout.
fn Reading::ref_dir(self : Reading, l : Int32) -> @values.Vec2? {
  direction_of(self.ends(l), i => self.before(i))
}

///|
/// Line `l`'s unit direction in `view`: from its placed ends, or derived from
/// its sources at most `depth` lines deep.
fn Reading::dir(
  self : Reading,
  l : Int32,
  view : View,
  depth : Int32,
) -> @values.Vec2? {
  if direction_of(self.ends(l), view.at) is Some(d) {
    return Some(d)
  }
  if depth == 0 {
    return None
  }
  for s in self.sources.get(l).unwrap_or([]) {
    match s {
      Along(d) => if view.oriented { return Some(d) }
      Turned(from~, by~) =>
        if self.dir(from, view, depth - 1) is Some(d) {
          return Some(turned(d, by))
        }
    }
  }
  None
}

///|
/// A placed point of line `l` other than `t`, its first end first.
fn Reading::line_point(
  self : Reading,
  l : Int32,
  t : Int32,
  view : View,
) -> (Int32, @values.Vec2)? {
  guard self.ends(l) is Some((a, b)) else { return None }
  if a != t && (view.at)(a) is Some(at) {
    return Some((a, at))
  }
  if b != t && (view.at)(b) is Some(at) {
    return Some((b, at))
  }
  None
}

///|
fn straight(o : @values.Vec2, d : @values.Vec2) -> Locus? {
  Locus::Straight(o~, d~).checked()
}

///|
fn ring(c : @values.Vec2, r : Double) -> Locus? {
  Locus::Ring(c~, r~).checked()
}

///|
fn item_on(anchor : Int32, locus : Locus?, then : Locus?) -> Item? {
  match locus {
    Some(locus) => Some({ anchor, shape: On(locus~, then~), })
    None => None
  }
}

///|
fn item_at(anchor : Int32, x : @values.Vec2) -> Item? {
  if in_range(x) {
    Some({ anchor, shape: At(x), })
  } else {
    None
  }
}

///|
fn least(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// The item `tie` gives point `t` from the points placed in `view`.
fn Reading::tie_item(
  self : Reading,
  tie : Tie,
  t : Int32,
  view : View,
) -> Item? {
  let at = view.at
  match tie {
    Lies(p~, l~) => {
      guard self.ends(l) is Some((a, b)) else { return None }
      // `p` along the line from a placed end, or an end along it from `p`.
      let from = if t == p {
        self.line_point(l, t, view)
      } else if t == a || t == b {
        at(p).map(o => (p, o))
      } else {
        None
      }
      guard from is Some((anchor, o)) else { return None }
      guard self.dir(l, view, DIRECTION_DEPTH) is Some(d) else { return None }
      let then = match (self.before(anchor), self.ref_dir(l)) {
        (Some(o), Some(d)) => straight(o, d)
        _ => None
      }
      item_on(anchor, straight(o, d), then)
    }
    Apart(p~, l~, len~) => {
      guard self.ends(l) is Some((a, b)) else { return None }
      // `p` is at `s·v` along the line's left normal from it.
      let (from, sign) = if t == p {
        (self.line_point(l, t, view), 1.0)
      } else if t == a || t == b {
        (at(p).map(o => (p, o)), -1.0)
      } else {
        return None
      }
      guard from is Some((anchor, o)) &&
        len.value(at) is Some(v) &&
        self.ref_dir(l) is Some(rd) &&
        self.before(p) is Some(pb) &&
        self.before(a) is Some(ab) else {
        return None
      }
      let s = if v == 0.0 {
        1.0
      } else {
        guard side(rd.cross(pb - ab), v, fmax(mag(pb), mag(ab))) is Some(s) else {
          return None
        }
        s
      }
      guard self.dir(l, view, DIRECTION_DEPTH) is Some(d) &&
        self.before(anchor) is Some(anchor_before) else {
        return None
      }
      let shift = sign * s * v
      item_on(
        anchor,
        straight(o + d.perp().scale(shift), d),
        straight(anchor_before + rd.perp().scale(shift), rd),
      )
    }
    Normal(p~, e~, l~) => {
      guard partner(t, p, e) is Some(anchor) &&
        at(anchor) is Some(o) &&
        self.dir(l, view, DIRECTION_DEPTH) is Some(d) else {
        return None
      }
      let then = match (self.before(anchor), self.ref_dir(l)) {
        (Some(o), Some(d)) => straight(o, d.perp())
        _ => None
      }
      item_on(anchor, straight(o, d.perp()), then)
    }
    Middle(p~, a~, b~) =>
      if t == p {
        guard at(a) is Some(pa) && at(b) is Some(pb) else { return None }
        item_at(least(a, b), (pa + pb).scale(0.5))
      } else {
        guard partner(t, a, b) is Some(other) &&
          at(p) is Some(pp) &&
          at(other) is Some(po) else {
          return None
        }
        item_at(least(p, other), pp.scale(2.0) - po)
      }
    Mirrored(p~, q~, l~) => {
      guard partner(t, p, q) is Some(from) &&
        at(from) is Some(x) &&
        self.line_point(l, t, view) is Some((_, o)) &&
        self.dir(l, view, DIRECTION_DEPTH) is Some(d) else {
        return None
      }
      item_at(from, reflected(x, o, d))
    }
    SameLength(p1~, q1~, p2~, q2~) => {
      let (centre, x, y) = match (partner(t, p2, q2), partner(t, p1, q1)) {
        (Some(c), None) => (c, p1, q1)
        (None, Some(c)) => (c, p2, q2)
        _ => return None
      }
      guard at(x) is Some(px) && at(y) is Some(py) && at(centre) is Some(pc) else {
        return None
      }
      let r = px.dist(py)
      let then = match self.before(centre) {
        Some(c) => ring(c, r)
        None => None
      }
      item_on(centre, ring(pc, r), then)
    }
    Equidistant(c~, a~, b~) =>
      if t == c {
        guard at(a) is Some(pa) &&
          at(b) is Some(pb) &&
          (pb - pa).normalized() is Some(u) else {
          return None
        }
        let then = match (self.before(a), self.before(b)) {
          (Some(ra), Some(rb)) =>
            match (rb - ra).normalized() {
              Some(u) => straight((ra + rb).scale(0.5), u.perp())
              None => None
            }
          _ => None
        }
        item_on(least(a, b), straight((pa + pb).scale(0.5), u.perp()), then)
      } else {
        guard partner(t, a, b) is Some(other) &&
          at(other) is Some(po) &&
          at(c) is Some(pc) else {
          return None
        }
        let r = po.dist(pc)
        let then = match self.before(c) {
          Some(x) => ring(x, r)
          None => None
        }
        item_on(c, ring(pc, r), then)
      }
    Framed(p~, o~, x~, u~, v~) =>
      if t == p {
        guard at(o) is Some(po) && at(x) is Some(px) else { return None }
        let d = px - po
        item_at(least(o, x), po + d.scale(u) + d.perp().scale(v))
      } else if t == o {
        guard at(p) is Some(pp) &&
          at(x) is Some(px) &&
          frame_axis(pp - px, u - 1.0, v) is Some(d) else {
          return None
        }
        item_at(least(p, x), px - d)
      } else if t == x {
        guard at(p) is Some(pp) &&
          at(o) is Some(po) &&
          frame_axis(pp - po, u, v) is Some(d) else {
          return None
        }
        item_at(least(p, o), po + d)
      } else {
        None
      }
  }
}

///|
/// Does `tie` hold at the positions `pos`; true when one it needs is unknown.
fn Reading::tie_holds(
  self : Reading,
  tie : Tie,
  pos : (Int32) -> @values.Vec2?,
) -> Bool {
  fn check(miss : Double, size : Double, pts : FixedArray[@values.Vec2]) {
    let mut coords = 0.0
    for p in pts {
      coords = fmax(coords, mag(p))
    }
    on_locus(miss, size, coords)
  }

  // A point of the line, and its direction.
  fn base(l : Int32) -> (@values.Vec2, @values.Vec2)? {
    guard self.ends(l) is Some((a, b)) &&
      pos(a) is Some(pa) &&
      direction_of(Some((a, b)), pos) is Some(d) else {
      return None
    }
    Some((pa, d))
  }

  match tie {
    Lies(p~, l~) =>
      match (pos(p), base(l)) {
        (Some(x), Some((a, d))) => check(d.cross(x - a).abs(), 0.0, [x, a])
        _ => true
      }
    Apart(p~, l~, len~) =>
      match (pos(p), base(l), len.value(pos)) {
        (Some(x), Some((a, d)), Some(v)) =>
          check((d.cross(x - a).abs() - v).abs(), v, [x, a])
        _ => true
      }
    Normal(p~, e~, l~) =>
      match (pos(p), pos(e), base(l)) {
        (Some(x), Some(y), Some((_, d))) =>
          check((x - y).dot(d).abs(), x.dist(y), [x, y])
        _ => true
      }
    Middle(p~, a~, b~) =>
      match (pos(p), pos(a), pos(b)) {
        (Some(x), Some(a), Some(b)) =>
          check(x.dist((a + b).scale(0.5)), a.dist(b), [x, a, b])
        _ => true
      }
    Mirrored(p~, q~, l~) =>
      match (pos(p), pos(q), base(l)) {
        (Some(x), Some(y), Some((o, d))) =>
          check(y.dist(reflected(x, o, d)), x.dist(o), [x, y, o])
        _ => true
      }
    SameLength(p1~, q1~, p2~, q2~) =>
      match (pos(p1), pos(q1), pos(p2), pos(q2)) {
        (Some(a), Some(b), Some(c), Some(d)) =>
          check((a.dist(b) - c.dist(d)).abs(), a.dist(b), [a, b, c, d])
        _ => true
      }
    Equidistant(c~, a~, b~) =>
      match (pos(c), pos(a), pos(b)) {
        (Some(c), Some(a), Some(b)) =>
          check((a.dist(c) - b.dist(c)).abs(), a.dist(c), [c, a, b])
        _ => true
      }
    Framed(p~, o~, x~, u~, v~) =>
      match (pos(p), pos(o), pos(x)) {
        (Some(q), Some(a), Some(b)) => {
          let d = b - a
          check(
            q.dist(a + d.scale(u) + d.perp().scale(v)),
            d.len() * (1.0 + u.abs() + v.abs()),
            [q, a, b],
          )
        }
        _ => true
      }
  }
}
