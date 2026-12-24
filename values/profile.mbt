///|
/// Highest degree of `Seg2::Bezier`.
pub const MAX_BEZIER_DEGREE : Int32 = 9

///|
/// Control points a `Seg2::Bezier` may have: its highest degree plus one.
pub const MAX_BEZIER_CTRL : Int32 = 10

///|
/// One boundary segment in sketch coordinates.
#derive(Eq, Debug)
pub(all) enum Seg2 {
  Line(a~ : Vec2, b~ : Vec2)
  /// Arc from `start` angle sweeping `sweep` radians (positive =
  /// counter-clockwise).
  Arc(center~ : Vec2, radius~ : Double, start~ : Double, sweep~ : Double)
  /// Cubic Bézier.
  Cubic(p0~ : Vec2, p1~ : Vec2, p2~ : Vec2, p3~ : Vec2)
  /// Rational quadratic Bézier from `a` to `b` with control `apex` of weight
  /// `w` (end weights 1): exact conic arcs.
  Conic(a~ : Vec2, apex~ : Vec2, b~ : Vec2, w~ : Double)
  /// Bézier of degree 4…`MAX_BEZIER_DEGREE`: its `degree + 1` control points.
  /// (The original keeps a fixed array and the degree beside it.)
  Bezier(Array[Vec2])
}

///|
/// A closed loop of segments, each starting where the previous one ends.
#derive(Eq, Debug)
pub(all) struct Loop2 {
  segs : Array[Seg2]
}

///|
/// A planar region: outer loop (counter-clockwise) minus holes (clockwise).
#derive(Eq, Debug)
pub(all) struct Region2 {
  outer : Loop2
  holes : Array[Loop2]
}

///|
/// `2π`.
pub const TAU : Double = 6.283185307179586

///|
/// Full circle as one arc starting (and ending) at angle `start`,
/// counter-clockwise: one closed curve, so a solid swept from it has one wall.
pub fn Loop2::circle(
  center : Vec2,
  radius : Double,
  start~ : Double = 0.0,
) -> Loop2 {
  { segs: [Arc(center~, radius~, start~, sweep=TAU)], }
}

///|
pub fn Loop2::polygon(pts : ArrayView[Vec2]) -> Loop2 {
  let n = pts.length()
  { segs: Array::makei(n, i => Seg2::Line(a=pts[i], b=pts[(i + 1) % n])), }
}

///|
/// The outer loop, then the holes.
pub fn Region2::loops(self : Region2) -> Array[Loop2] {
  [self.outer, ..self.holes]
}
