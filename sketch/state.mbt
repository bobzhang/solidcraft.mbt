// The solver's view of a sketch: which numbers vary, and where everything is
// for given values of them. Ported from `crates/sketch/src/solver.rs`.

///|
/// Points and radii a solve must not move, besides the ones the sketch fixes.
#derive(Eq, Debug)
pub(all) struct Hold {
  points : Array[Int32]
  radii : Array[Int32]
}

///|
/// Nothing held besides what the sketch fixes.
pub fn Hold::none() -> Hold {
  { points: [], radii: [], }
}

///|
/// Where each unknown is in the solver's vector: two for each free point, all
/// before one for each free circle's radius. -1 for a constant.
priv struct Layout {
  pvar : Array[Int32]
  rvar : Array[Int32]
  n : Int32
  /// The unknowns below this are point coordinates.
  points : Int32
  /// Coordinates of points held on a curve, cheap to move.
  slide : Array[Bool]
  /// Coordinates of the ends of mirror axes, dear to move.
  heavy : Array[Bool]
}

///|
fn Layout::var_of(self : Layout, p : Int32) -> Int32 {
  self.pvar.get(p).unwrap_or(-1)
}

///|
fn Layout::radius_var(self : Layout, c : Int32) -> Int32 {
  self.rvar.get(c).unwrap_or(-1)
}

///|
fn Layout::is_point(self : Layout, v : Int32) -> Bool {
  v < self.points
}

///|
/// The first unknown of the point (or radius) `v` belongs to.
fn Layout::unit(self : Layout, v : Int32) -> Int32 {
  if self.is_point(v) {
    v - v % 2
  } else {
    v
  }
}

///|
fn Layout::width(self : Layout, first : Int32) -> Int32 {
  if self.is_point(first) {
    2
  } else {
    1
  }
}

///|
/// A layout in which nothing varies: no point or curve has an unknown.
fn Layout::constant() -> Layout {
  { pvar: [], rvar: [], n: 0, points: 0, slide: [], heavy: [], }
}

///|
fn layout(sk : Sketch, hold : Hold) -> Layout {
  let fixed = sk.locked_points()
  // While a group is open the radii outside it stay too.
  let open = sk.open_contents().map(o => o.1)
  for p in hold.points {
    if p >= 0 && p < fixed.length() {
      fixed[p] = true
    }
  }
  let mut n = 0
  let pvar = Array::make(sk.points.length(), -1)
  for i, f in fixed {
    if !f {
      pvar[i] = n
      n += 2
    }
  }
  let points = n
  let rvar = Array::make(sk.curves.length(), -1)
  for i, c in sk.curves {
    if c.kind is (Circle(..) | Ellipse(..)) &&
      !c.fixed &&
      c.link is None &&
      !hold.radii.contains(i) &&
      !sk.offset_circle_follows_source(i) &&
      (open is None || (open is Some(inside) && inside[i])) {
      rvar[i] = n
      n += 1
    }
  }
  let slide = Array::make(n, false)
  let heavy = Array::make(n, false)
  fn mark(flags : Array[Bool], p : Int32) {
    if pvar.get(p) is Some(v) && v >= 0 {
      flags[v] = true
      flags[v + 1] = true
    }
  }

  for c in sk.constraints {
    match c.kind {
      PointOnCurve(p~, ..) | PointAlong(p~, ..) | Midpoint(p~, ..) =>
        mark(slide, p)
      Symmetric(l~, ..) | SymmetricLines(l~, ..) =>
        if sk.curves.get(l) is Some({ kind: Line(a~, b~), .. }) {
          mark(heavy, a)
          mark(heavy, b)
        }
      _ => ()
    }
  }
  { pvar, rvar, n, points, slide, heavy, }
}

///|
/// A sketch with its unknowns at `x`.
priv struct State {
  sk : Sketch
  lay : Layout
  x : Array[Double]
}

///|
/// The sketch as it stands.
fn Sketch::at_rest(self : Sketch) -> State {
  { sk: self, lay: Layout::constant(), x: [], }
}

///|
/// The same sketch and unknowns at other values.
fn State::at(self : State, x : Array[Double]) -> State {
  { ..self, x, }
}

///|
fn State::p(self : State, i : Int32) -> @values.Vec2 {
  let v = self.lay.var_of(i)
  if v >= 0 {
    return @values.vec2(self.x[v], self.x[v + 1])
  }
  match self.sk.points.get(i) {
    Some(p) => p.pos
    None => @values.vec2_zero
  }
}

///|
fn State::set_point(self : State, v : Int32, at : @values.Vec2) -> Unit {
  if v >= 0 && v + 1 < self.x.length() {
    self.x[v] = at.x
    self.x[v + 1] = at.y
  }
}

///|
fn State::line(self : State, l : Int32) -> (@values.Vec2, @values.Vec2) {
  match self.sk.curves.get(l) {
    Some({ kind: Line(a~, b~), .. }) => (self.p(a), self.p(b))
    _ => (@values.vec2_zero, @values.vec2_x)
  }
}

///|
/// The centre and radius of a circle or arc.
fn State::round(self : State, c : Int32) -> (@values.Vec2, Double) {
  match self.sk.curves.get(c) {
    Some({ kind: Circle(c=centre, r~), .. }) => {
      let v = self.lay.radius_var(c)
      (self.p(centre), if v >= 0 { self.x[v] } else { r })
    }
    Some({ kind: Arc(c=centre, a~, ..), .. }) => {
      let cc = self.p(centre)
      (cc, cc.dist(self.p(a)))
    }
    _ => (@values.vec2_zero, 0.0)
  }
}

///|
/// The sweep of an arc, negative for one drawn clockwise.
fn State::arc_sweep(self : State, c : Int32) -> Double {
  match self.sk.curves.get(c) {
    Some({ kind: Arc(c=centre, a~, b~), reversed, .. }) => {
      let cc = self.p(centre)
      let sweep = rem_euclid(
        (self.p(b) - cc).angle() - (self.p(a) - cc).angle(),
        @values.TAU,
      )
      if reversed {
        -sweep
      } else {
        sweep
      }
    }
    _ => 0.0
  }
}

///|
fn State::arc_length(self : State, c : Int32) -> Double {
  match self.sk.curves.get(c) {
    Some({ kind: Arc(c=centre, a~, b~), .. }) => {
      let cc = self.p(centre)
      let (pa, pb) = (self.p(a), self.p(b))
      let mut sweep = (pb - cc).angle() - (pa - cc).angle()
      while sweep <= 1.0e-12 {
        sweep += @values.TAU
      }
      cc.dist(pa) * sweep
    }
    _ => 0.0
  }
}

///|
/// The point at the share `at` of the curve's length from its start.
fn State::along(self : State, c : Int32, at : Double) -> @values.Vec2 {
  point_along(self.segs(c), at).unwrap_or(@values.vec2_zero)
}

///|
fn State::line_circle_gap(
  self : State,
  l : Int32,
  c : Int32,
  inside : Bool,
  far : Bool,
) -> Double {
  let (a, b) = self.line(l)
  let (cc, r) = self.round(c)
  let d = line_dist(cc, a, b).abs()
  if far {
    d + r
  } else if inside {
    r - d
  } else {
    d - r
  }
}

///|
fn State::point_circle_gap(
  self : State,
  p : Int32,
  c : Int32,
  inside : Bool,
  far : Bool,
  axis : LinearAxis,
) -> Double {
  let (cc, r) = self.round(c)
  circle_edge_gap(apart_along(cc, self.p(p), axis.dir()), r, inside, far)
}

///|
fn State::slot_length(self : State, a : Int32, b : Int32) -> Double {
  let (ca, ra) = self.round(a)
  let (cb, rb) = self.round(b)
  ca.dist(cb) + ra + rb
}

///|
/// What a dimension measures; `None` for a constraint that is none.
fn State::measure(self : State, k : ConstraintKind) -> Double? {
  let value = match k {
    Distance(p~, q~, ..) => self.p(p).dist(self.p(q))
    DistanceX(p~, q~, ..) => (self.p(q).x - self.p(p).x).abs()
    DistanceY(p~, q~, ..) => (self.p(q).y - self.p(p).y).abs()
    PointLineDistance(p~, l~, ..) => {
      let (a, b) = self.line(l)
      line_dist(self.p(p), a, b).abs()
    }
    LineCircleDistance(l~, c~, inside~, far~, ..) =>
      self.line_circle_gap(l, c, inside, far)
    PointCircleDistance(p~, c~, inside~, far~, axis~, ..) =>
      self.point_circle_gap(p, c, inside, far, axis).abs()
    CircleCircleDistance(a~, b~, circles~, axis~, ..) => {
      let (ca, ra) = self.round(a)
      let (cb, rb) = self.round(b)
      circles.measured(apart_along(ca, cb, axis.dir()), ra, rb)
    }
    Length(l~, ..) => {
      let (a, b) = self.line(l)
      a.dist(b)
    }
    LineAngle(l~, value~) => {
      let (a, b) = self.line(l)
      value + wrap_angle((b - a).angle() - value)
    }
    ArcSweep(c~, ..) => self.arc_sweep(c)
    SlotOverallLength(a~, b~, ..) => self.slot_length(a, b)
    Radius(c~, ..) => self.radius_of(c)
    Diameter(c~, ..) => 2.0 * self.round(c).1
    Angle(a~, b~, flip~, ..) => {
      let (a0, a1) = self.line(a)
      let (b0, b1) = self.line(b)
      let (da, db) = (a1 - a0, b1 - b0)
      let angle = @det.atan2(da.cross(db), da.dot(db)) -
        (if flip { PI } else { 0.0 })
      rem_euclid(angle, @values.TAU)
    }
    ArcLength(c~, ..) => self.arc_length(c)
    LinearDiameter(p~, l~, ..) => {
      let (a, b) = self.line(l)
      2.0 * line_dist(self.p(p), a, b).abs()
    }
    PatternSpacing(pattern~, second~, ..) =>
      return self.measured_spacing(pattern, second)
    OffsetDistance(output~, reverse~, ..) =>
      match self.offset_distance(output) {
        Some(d) => if reverse { -d } else { d }
        None => return None
      }
    _ => return None
  }
  Some(value)
}

///|
/// What a dimension measures on the sketch as it stands (mm, radians); `None`
/// for a constraint that is not a dimension.
pub fn Sketch::measure(self : Sketch, k : ConstraintKind) -> Double? {
  match self.at_rest().measure(k) {
    Some(v) if @values.is_finite(v) => Some(v)
    _ => None
  }
}

///|
/// Give each reference dimension the value it measures.
fn Sketch::refresh_driven_dimensions(self : Sketch) -> Unit {
  for c in self.constraints {
    if c.driven && self.measure(c.kind) is Some(v) {
      c.set_value(v)
    }
  }
  self.keep_driven_distances()
  self.keep_driven_spacings()
}
