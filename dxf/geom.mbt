// Ported from crates/io/src/sketch2d.rs: what a drawing holds for a sketch.

///|
/// One thing of a drawing, in millimetres with y up.
#derive(Eq, @debug.Debug)
pub(all) enum Geom {
  Point(Vec2)
  Line(Vec2, Vec2)
  Circle(Vec2, Double)
  /// Counter-clockwise from `a` to `b`.
  Arc(c~ : Vec2, a~ : Vec2, b~ : Vec2)
  /// Whole: its centre, the end of its major axis and its minor radius.
  Ellipse(c~ : Vec2, major~ : Vec2, minor~ : Double)
  /// Through the points, or over them as controls.
  Spline(points~ : Array[Vec2], control~ : Bool, degree~ : Int32)
  /// Over the controls with clamped knots of its own; no weights when all are 1.
  Nurbs(
    points~ : Array[Vec2],
    degree~ : Int32,
    knots~ : Array[Double],
    weights~ : Array[Double],
  )
  Conic(a~ : Vec2, apex~ : Vec2, b~ : Vec2, rho~ : Double)
  Text(text~ : String, at~ : Vec2, height~ : Double, angle~ : Double)
}

///|
/// The most things a drawing may hold. A traced logo can have hundreds of thousands of short
/// lines, which become a few thousand curves when they are simplified.
pub const MAX_ENTITIES : Int32 = 1_000_000

///|
/// The size of the largest file that is read.
pub const MAX_BYTES : Int32 = 67_108_864

///|
/// The arc from `a` to `b` with a polyline's bulge: the tangent of a quarter of its angle,
/// negative when it is clockwise.
fn bulged(a : Vec2, b : Vec2, bulge : Double) -> Geom? {
  if bulge.abs() < 1.0e-12 || !finite(bulge) {
    return Some(Line(a, b))
  }
  let chord = b - a
  let l = chord.len()
  if l < 1.0e-12 {
    return None
  }
  let theta = 4.0 * @det.atan(bulge)
  let r = l / (2.0 * @det.sin(theta / 2.0)).abs()
  // The centre is on the chord's bisector, to the left of a counter-clockwise arc's chord.
  let middle = (a + b).scale(0.5)
  let h = r * @det.cos(theta / 2.0).abs()
  let turned = chord.perp()
  let left = vec2(turned.x / l, turned.y / l)
  let sign = if theta.abs() > PI { -1.0 } else { 1.0 }
  Some(
    if bulge > 0.0 {
      Arc(c=middle + left.scale(h * sign), a~, b~)
    } else {
      Arc(c=middle - left.scale(h * sign), a=b, b=a)
    },
  )
}
