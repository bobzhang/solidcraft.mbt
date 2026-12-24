// New in this port: the offset of one spline surface by itself, for the packages that move the
// walls of solids. The nets are those of spline_skin.mbt, ported from solidcore-kernel's
// offset/construction/sheets.rs.

///|
/// The spline surface over `domain` moved by `distance` along `dS/du × dS/dv`, with the same
/// parameters, to within `tolerance` of the true offset (sampled, not certified).
///
/// Covered: a surface whose clamped net ends where `domain` does, without creases, that comes to
/// no point and curves less than the distance everywhere. Whether the moved surface runs into
/// another part of itself is not looked at.
pub fn offset_net(
  surface : @brep.Surface,
  domain : ((Double, Double), (Double, Double)),
  distance : Double,
  tolerance~ : Double = FIT_TOLERANCE,
) -> @brep.Surface raise SurfacesError {
  guard surface is (Spline(..) | RationalSpline(..)) else {
    raise NotCovered("offsetting a face on \{kind_of(surface)}")
  }
  guard distance.is_finite() && distance.abs() < 1.0e6 else {
    raise Refused("the offset distance must be finite")
  }
  guard tolerance >= 1.0e-7 && tolerance <= 1.0 else {
    raise Refused("the offset tolerance must be 0.0000001…1 mm")
  }
  let skin : Skin = { surface, sign: 1.0, u: domain.0, v: domain.1, }
  if distance == 0.0 {
    ignore(skin.breaks())
    return surface
  }
  skin.moved(distance, tolerance)
}

///|
/// The curve along the side of a spline surface from the parameters `a` to `b`, two corners of
/// `domain` that share a side, over `interval`.
pub fn net_side(
  surface : @brep.Surface,
  domain : ((Double, Double), (Double, Double)),
  a : @values.Vec2,
  b : @values.Vec2,
  interval : (Double, Double),
) -> @brep.Curve raise SurfacesError {
  guard surface is (Spline(..) | RationalSpline(..)) else {
    raise NotCovered("the side of a face on \{kind_of(surface)}")
  }
  let ((u0, u1), (v0, v1)) = domain
  let ends = (x : Double, lo : Double, hi : Double) => x == lo || x == hi
  guard ends(a.x, u0, u1) &&
    ends(b.x, u0, u1) &&
    ends(a.y, v0, v1) &&
    ends(b.y, v0, v1) &&
    (a.x == b.x) != (a.y == b.y) &&
    interval.0 < interval.1 else {
    raise NotCovered("a curve that is no side of a spline surface")
  }
  side_row(surface, domain, a, b, interval).curve()
}
