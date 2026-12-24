// Ported from solidcore-sweep/src/prism/extrude.rs (`extrude_region`) with
// solidcore-kernel/src/prism/profile.rs (`curve_on_frame`, `arc_build`): the kernel's own
// prism, made in place on its frame.

///|
/// The solid of `region` from level `lo` to level `hi` above `frame`, made where it stands and
/// with one wall to each segment. The far cap is placed by its own level where that is the
/// nearer one to the frame. This is the prism SolidCraft's planar tools use; a drawn extrusion
/// is `extrude_region`'s.
pub fn extrude_on_frame(
  frame : Plane,
  region : Region2,
  lo : Double,
  hi : Double,
) -> Extruded raise ExtrudeError {
  let real = (x : Double) => !(x.is_nan() || x.is_inf())
  if !(real(lo) && real(hi) && lo < hi) {
    raise Invalid("levels not finite and increasing")
  }
  let { origin, x, y, } = frame
  if !(origin.is_finite() &&
    x.is_finite() &&
    y.is_finite() &&
    (@geom.vector_length(x) - 1.0).abs() <= 1.0e-12 &&
    (@geom.vector_length(y) - 1.0).abs() <= 1.0e-12 &&
    x.dot(y).abs() <= 1.0e-12) {
    raise Invalid("a frame that is not orthonormal")
  }
  region_fits(region)
  let at_level = (level : Double) => {
    let out = []
    for l, drawn in region.loops() {
      let row = []
      for i, seg in drawn.segs {
        for part in curve_on_frame(frame, level, seg).wall_parts() {
          row.push((part, Side(loop_=l, segments=[i])))
        }
      }
      out.push(row)
    }
    out
  }
  let n = x.cross(y)
  guard @geom.vector_unit(n) is Some(dir) else {
    raise Invalid("a frame that is not orthonormal")
  }
  let profile = at_level(lo)
  let top = if hi.abs() < lo.abs() {
    at_level(hi).map(row => row.map(c => c.0))
  } else {
    let up = dir.scale(hi - lo)
    profile.map(row => row.map(c => c.0.moved(up)))
  }
  prism(profile, top, dir, hi - lo)
}

///|
/// What a turn in degrees is told from a whole one by, past the kernel's own window.
const ARC_MARGIN : Double = 1.0e-11

///|
/// A segment as a curve on `frame` at `level`, in the direction it runs.
fn curve_on_frame(
  frame : Plane,
  level : Double,
  seg : Seg2,
) -> EdgeCurve raise ExtrudeError {
  let { origin, x, y, } = frame
  let n = x.cross(y)
  let place = (q : Vec2) => {
    origin + x.scale(q.x) + y.scale(q.y) + n.scale(level)
  }
  if !seg_ok(seg) {
    raise Invalid("a malformed segment")
  }
  match seg {
    Line(a~, b~) =>
      match LineCurve::segment(place(a), place(b)) {
        Some(line) => Straight(line)
        None => raise Invalid("a malformed segment")
      }
    Arc(center~, radius~, start~, sweep~) => {
      let degrees = arc_degrees(radius, sweep.abs())
      let (y, s0) = if sweep >= 0.0 { (y, start) } else { (-y, -start) }
      let (c, s) = (@det.cos(s0), @det.sin(s0))
      let at = Place::new(
        place(center),
        x.scale(c) + y.scale(s),
        y.scale(c) - x.scale(s),
      )
      let nurb = round_nurb(at, radius, degrees, 0.01)
      Circular({ at, radius, sweep: degrees, nurb, })
    }
    _ => {
      guard poles(frame, seg) is Some(q) else {
        raise Invalid("a malformed segment")
      }
      let curve = joined([q.mapi((i, w) => (place(control(seg, i)), w.1))])
      guard curve is Some(curve) else { raise Invalid("a malformed segment") }
      Free(curve)
    }
  }
}

///|
/// The `i`th control point of a free-form segment.
fn control(seg : Seg2, i : Int32) -> Vec2 {
  let points = match seg {
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    Conic(a~, apex~, b~, ..) => [a, apex, b]
    Bezier(p) => p
    Line(..) | Arc(..) => []
  }
  points.get(i).unwrap_or(@values.vec2_zero)
}

///|
/// The degrees an arc of `radius` turning `a` radians is built with, 360 for a turn.
fn arc_degrees(radius : Double, a : Double) -> Double raise ExtrudeError {
  let turn = 2.0 * PI
  if radius * turn <= BODY_TOL {
    raise Invalid(
      "an arc on a circle whose whole length is within the zone tolerance",
    )
  }
  if a > turn + BODY_TOL / radius {
    raise Invalid(
      "an arc past a whole turn by more than the zone tolerance at its end: the largest " +
      "that builds sweeps largest_arc_sweep(radius, zone_tol_3d) = TAU + zone_tol_3d / radius",
    )
  }
  let smallest = (1.0e-6 + ARC_MARGIN) * (PI / 180.0)
  if a <= fmax(BODY_TOL / radius, smallest) {
    raise Invalid(
      "an arc too short to build: its |sweep| must exceed smallest_arc_sweep(radius, " +
      "zone_tol_3d), the larger of zone_tol_3d / radius and 1e-6 degrees",
    )
  }
  let degrees = a * (180.0 / PI)
  if degrees < 360.0 - 0.01 - ARC_MARGIN {
    return degrees
  }
  if radius * (a - turn).abs() <= BODY_TOL {
    360.0
  } else {
    raise Invalid(
      "an arc ending short of a whole turn by less than 0.01 degrees but by more than " +
      "the zone tolerance at its end: the kernel builds it as the closed circle",
    )
  }
}
