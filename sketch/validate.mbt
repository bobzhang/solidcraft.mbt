// What a constraint must be to join a sketch. Ported from `Sketch::validate` in
// `crates/sketch/src/model.rs`.

///|
fn Sketch::need_line(self : Sketch, i : Int32) -> Unit raise SketchError {
  if !self.is_line(i) {
    raise WrongKind(self.name(i), "needs a line")
  }
}

///|
fn Sketch::need_round(self : Sketch, i : Int32) -> Unit raise SketchError {
  if !self.is_round(i) {
    raise WrongKind(self.name(i), "needs a circle or arc")
  }
}

///|
/// The radius the overall length of a slot is measured against: the one a
/// driving dimension gives the cap `cap`, or gives the other cap when the two
/// are equal, else the arc's own.
fn Sketch::slot_radius(
  self : Sketch,
  a : Int32,
  b : Int32,
  cap : Int32,
) -> Double {
  let equal = self.constraints.any(e => {
    e.kind is Equal(a=x, b=y) && ((x == a && y == b) || (x == b && y == a))
  })
  for dimension in self.constraints {
    if dimension.driven {
      continue
    }
    let (c, r) = match dimension.kind {
      Radius(c~, value~) => (c, value)
      Diameter(c~, value~) => (c, value / 2.0)
      _ => continue
    }
    if c == cap || ((c == a || c == b) && equal) {
      return r
    }
  }
  self.radius(cap).unwrap_or(0.0)
}

///|
/// Can the sketch take this constraint: what it refers to exists and is of the
/// right kind, and its value is one it can have.
pub fn Sketch::validate(
  self : Sketch,
  k : ConstraintKind,
) -> Unit raise SketchError {
  let (ps, cs) = k.indices()
  for p in ps {
    if p < 0 || p >= self.points.length() {
      raise Unknown("point #\{p}")
    }
  }
  for c in cs {
    if c < 0 || c >= self.curves.length() {
      raise Unknown("curve #\{c}")
    }
  }
  match k {
    PatternPoint(p~, q~, angle~, offset~, directions~, ..) => {
      fn far(v : @values.Vec2) {
        !v.is_finite() || v.x.abs() > MAX_COORD || v.y.abs() > MAX_COORD
      }

      for d in directions {
        guard d is Some(d) else { continue }
        self.need_line(d.0)
        if far(d.1) {
          raise Invalid("invalid pattern direction displacement")
        }
      }
      if directions.length() > 2 {
        raise Invalid("invalid pattern direction displacement")
      }
      if p == q ||
        !@values.is_finite(angle) ||
        angle.abs() > @values.TAU ||
        far(offset) {
        raise Invalid("invalid pattern transform")
      }
    }
    PatternRadius(a~, b~) => {
      fn own_radius(c : Int32) {
        self.curves[c].kind is (Circle(..) | Ellipse(..))
      }

      if a == b || !own_radius(a) || !own_radius(b) {
        raise Invalid("pattern radius needs two circles or ellipses")
      }
    }
    Horizontal(l~)
    | Vertical(l~)
    | Length(l~, ..)
    | LineAngle(l~, ..)
    | Symmetric(l~, ..)
    | PointLineDistance(l~, ..)
    | LinearDiameter(l~, ..) => self.need_line(l)
    Midpoint(l~, ..) =>
      if !(self.is_line(l) || self.is_arc(l)) {
        raise WrongKind(self.name(l), "needs a line or an arc")
      }
    SymmetricLines(a~, b~, l~) => {
      if a == b || a == l || b == l {
        raise Invalid("line symmetry needs three distinct lines")
      }
      for i in [a, b, l] {
        self.need_line(i)
        let (p, q) = self.at_rest().line(i)
        if (q - p).normalized() is None {
          raise Invalid(
            "line symmetry needs a nonzero length for `\{self.name(i)}`",
          )
        }
      }
    }
    ArcLength(c~, ..) | ArcSweep(c~, ..) =>
      if !self.is_arc(c) {
        raise WrongKind(self.name(c), "arc length needs an arc")
      }
    Perpendicular(a~, b~) =>
      if !((self.is_line(a) && self.is_round(b)) ||
        (self.is_round(a) && self.is_line(b))) {
        self.need_line(a)
        self.need_line(b)
      }
    Parallel(a~, b~) | Collinear(a~, b~) | Angle(a~, b~, ..) => {
      self.need_line(a)
      self.need_line(b)
    }
    PointAlong(p~, c~, at~) => {
      if !(at >= 0.0 && at <= 1.0) {
        raise Invalid(
          "a point along a curve needs a share of its length from 0 to 1",
        )
      }
      if self.curves[c].kind.uses(p) {
        raise Invalid("a curve's own point cannot be placed along it")
      }
    }
    // The minor radius of an ellipse.
    Radius(c~, ..) if self.curves[c].kind is Ellipse(..) => ()
    Radius(c~, ..) | Diameter(c~, ..) | PointCircleDistance(c~, ..) =>
      self.need_round(c)
    Concentric(a~, b~) => {
      self.need_round(a)
      self.need_round(b)
    }
    SlotOverallLength(a~, b~, value~) => {
      if a == b || !(self.is_arc(a) && self.is_arc(b)) {
        raise Invalid("overall slot length needs two different arc caps")
      }
      if value <= self.slot_radius(a, b, a) + self.slot_radius(a, b, b) + 1.0e-9 {
        raise Invalid("overall slot length must exceed its width")
      }
    }
    LineCircleDistance(l~, c~, ..) => {
      self.need_line(l)
      self.need_round(c)
    }
    CircleCircleDistance(a~, b~, ..) => {
      if a == b {
        raise Invalid(
          "a distance between circles needs two different circles or arcs",
        )
      }
      self.need_round(a)
      self.need_round(b)
    }
    Tangent(a~, b~) =>
      if !(self.is_round(a) ||
        self.is_round(b) ||
        self.is_freeform(a) ||
        self.is_freeform(b)) {
        raise WrongKind(self.name(a), "tangent needs a circle or arc")
      }
    Smooth(a~, b~) =>
      if self.smooth_ends(a, b) is None {
        raise Invalid(
          "curvature continuity needs two curves sharing an end point",
        )
      }
    Equal(a~, b~) =>
      if self.is_line(a) != self.is_line(b) {
        raise WrongKind(
          self.name(b),
          "equal needs two lines or two circles/arcs",
        )
      }
    Coincident(p~, q~) =>
      if p == q {
        raise Invalid("a point is always coincident with itself")
      }
    PointOnCurve(..)
    | HorizontalPoints(..)
    | VerticalPoints(..)
    | Fix(..)
    | OffsetDistance(..)
    | Pierce(..)
    | PatternSpacing(..)
    | Distance(..)
    | DistanceX(..)
    | DistanceY(..) => ()
  }
  if k.value() is Some(v) &&
    (
      !@values.is_finite(v) ||
      v.abs() > MAX_COORD ||
      (
        v < 0.0 &&
        !k.is_angle() &&
        !(k is (PatternSpacing(..) | OffsetDistance(..)))
      )
    ) {
    raise Invalid("dimension value \{v}")
  }
  if k is Pierce(plane~, world~, ..) && pierce_point_world(plane, world) is None {
    raise Invalid("the pierced curve does not cross this sketch's plane")
  }
  if k is PatternSpacing(pattern~, ..) &&
    !self.patterns.any(p => p.id == pattern && p.kind is Rectangular(_)) {
    raise Invalid("a pattern spacing dimension needs its rectangular pattern")
  }
  if k is OffsetDistance(output~, value~, ..) &&
    (
      value.abs() <= 1.0e-9 ||
      byte_length(output) > 512 ||
      self.offset_distance(output) is None
    ) {
    raise Invalid(
      "offset dimension needs a nonzero distance and an existing association",
    )
  }
  if k is ArcSweep(value~, ..) &&
    !(value.abs() > 1.0e-9 && value.abs() < @values.TAU - 1.0e-9) {
    raise Invalid("arc sweep must be nonzero and less than a full turn")
  }
}
