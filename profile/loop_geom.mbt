// `profile.rs`: the geometry of a profile loop (`@values.Loop2`).

///|
/// The chord error of the polylines a point is tested against.
const CONTAINS_TOL : Double = 1.0e-3

///|
/// The geometry of a profile loop: area, orientation, containment and polylines.
pub trait Loop2Geom {
  /// The radius of the largest circle inside the loop, to about `tol`
  /// (`Region2Geom::inradius`).
  fn inradius(Self, Double) -> Double
  /// Signed area: positive when counter-clockwise.
  fn signed_area(Self) -> Double
  /// The same loop run the other way round.
  fn reversed(Self) -> @values.Loop2
  /// Whether the loop runs counter-clockwise (`ccw` keeps it as it is).
  fn is_ccw(Self) -> Bool
  /// Counter-clockwise copy.
  fn ccw(Self) -> @values.Loop2
  /// Each segment with the next and the last with the first: the loop's joints,
  /// where one segment should end on the start of the next.
  fn joints(Self) -> Iter[(@values.Seg2, @values.Seg2)]
  /// The loop as a polyline within `tol`: each segment's points but its last,
  /// which the next segment starts on.
  fn polyline(Self, Double) -> @geom.Ring[@values.Vec2]
  /// Even-odd point containment against the polyline approximation.
  fn contains(Self, @values.Vec2) -> Bool
  /// Area-weighted centroid (of the polyline approximation).
  fn centroid(Self) -> @values.Vec2
  /// Closed within `tol`?
  fn is_closed(Self, Double) -> Bool
}

///|
pub impl Loop2Geom for @values.Loop2 with fn inradius(self, tol) {
  max_clearance([self.polyline(tol)])
}

///|
pub impl Loop2Geom for @values.Loop2 with fn signed_area(self) {
  // Summed about the loop's first point, not the origin: far from the origin each
  // term about the origin is the distance squared, and its rounding swamps a small
  // loop's area.
  guard self.segs is [first, ..] else { return 0.0 }
  let o = first.start()
  let about = ArcMap::turn(0.0, false)
  // Rust's `sum` of floats starts from -0.0.
  let mut sum = -0.0
  for s in self.segs {
    sum += s.mapped(p => p - o, about).area_term()
  }
  sum
}

///|
pub impl Loop2Geom for @values.Loop2 with fn reversed(self) {
  let n = self.segs.length()
  { segs: Array::makei(n, i => self.segs[n - 1 - i].reversed()), }
}

///|
pub impl Loop2Geom for @values.Loop2 with fn is_ccw(self) {
  self.signed_area() >= 0.0
}

///|
pub impl Loop2Geom for @values.Loop2 with fn ccw(self) {
  if self.is_ccw() {
    { segs: self.segs.copy(), }
  } else {
    self.reversed()
  }
}

///|
pub impl Loop2Geom for @values.Loop2 with fn joints(self) {
  @geom.around(self.segs)
}

///|
pub impl Loop2Geom for @values.Loop2 with fn polyline(self, tol) {
  let points = []
  for s in self.segs {
    let p = s.polyline(tol)
    for i in 0..<(p.length() - 1) {
      points.push(p[i])
    }
  }
  @geom.Ring::new(points)
}

///|
pub impl Loop2Geom for @values.Loop2 with fn contains(self, p) {
  self.polyline(CONTAINS_TOL).contains(p)
}

///|
pub impl Loop2Geom for @values.Loop2 with fn centroid(self) {
  let poly = self.polyline(1.0e-3)
  // Measured from the first point, as the area is.
  let o = poly.items.get(0).unwrap_or(@values.vec2_zero)
  let mut a2 = 0.0
  let mut c = @values.vec2_zero
  for edge in poly.edges() {
    let (p, q) = (edge.0 - o, edge.1 - o)
    let k = p.cross(q)
    a2 += k
    c = c + (p + q).scale(k)
  }
  if a2.abs() < 1.0e-15 {
    o
  } else {
    o + c.over(3.0 * a2)
  }
}

///|
pub impl Loop2Geom for @values.Loop2 with fn is_closed(self, tol) {
  self.segs.length() > 0 &&
  @geom.around(self.segs).all(joint => {
    joint.0.end().dist(joint.1.start()) <= tol
  })
}
