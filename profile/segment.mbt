// `sketch.rs`: the check of an arc and an arc's box, which `profile.rs` calls and
// `geom` does not have. Private copies. The rest of that module is in `geom`.

///|
/// Check a circular arc's parameters and ends before using it as sketch
/// geometry.
fn check_arc(
  center : @values.Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
  max_abs : Double,
) -> Unit raise SegmentRefused {
  let bounded = (v : Double) => v.is_finite() && v.abs() <= max_abs
  if !(bounded(center.x) && bounded(center.y)) {
    raise SegmentRefused("non-finite or excessive coordinate")
  }
  if !radius.is_finite() || !(radius >= @geom.MIN_POSITIVE && radius <= max_abs) {
    raise SegmentRefused("arc radius")
  }
  if !start.is_finite() || start.abs() > 1.0e6 {
    raise SegmentRefused("arc start angle")
  }
  if !sweep.is_finite() ||
    !(sweep.abs() >= @geom.MIN_POSITIVE && sweep.abs() <= TAU + 1.0e-12) {
    raise SegmentRefused("arc sweep")
  }
  let arc : @values.Seg2 = Arc(center~, radius~, start~, sweep~)
  if !@geom.seg_start(arc).is_finite() || !@geom.seg_end(arc).is_finite() {
    raise SegmentRefused("non-finite curve endpoint")
  }
}

///|
/// The exact box of a circular arc, from its two ends and every quarter turn it
/// covers.
fn arc_bounds(
  center : @values.Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
) -> @geom.Aabb2 {
  let arc : @values.Seg2 = Arc(center~, radius~, start~, sweep~)
  let mut bounds = @geom.aabb2_empty
    .add(@geom.seg_start(arc))
    .add(@geom.seg_end(arc))
  let quarters = [
    (0.0, @values.vec2(1.0, 0.0)),
    (FRAC_PI_2, @values.vec2(0.0, 1.0)),
    (PI, @values.vec2(-1.0, 0.0)),
    (3.0 * FRAC_PI_2, @values.vec2(0.0, -1.0)),
  ]
  for quarter in quarters {
    let (at, way) = quarter
    let along = if sweep >= 0.0 { at - start } else { start - at }
    if rem_euclid(along, TAU) <= sweep.abs() {
      bounds = bounds.add(center + way.scale(radius))
    }
  }
  bounds
}
