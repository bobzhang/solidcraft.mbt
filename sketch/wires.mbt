// What a feature that follows a 3D curve reads of it. Ported from `Wire` of
// `crates/sketch/src/wire.rs` and `wire_piece` of `crates/doc/src/eval.rs`.

///|
/// A 3D curve as a path runs along it, in the frame it was saved in.
#derive(Eq, Debug)
pub(all) enum WirePath {
  /// A drawn arc, `sweep` against the clock about `normal`.
  Arc(
    start~ : @values.Vec3,
    center~ : @values.Vec3,
    normal~ : @values.Vec3,
    sweep~ : Double,
  )
  /// A drawn control point spline, over [0, 1].
  Control(knots~ : Array[Double], points~ : Array[@values.Vec3])
  /// A spline drawn through points: a cubic for each span, and the points it is shown by.
  Fit(
    spans~ : Array[(@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3)],
    points~ : Array[@values.Vec3],
  )
  /// A curve of the model: record curves, each with its interval.
  Exact(Array[(Json, (Double, Double))])
  /// A curve known only by its points: a line, or one projected onto a face.
  Points(Array[@values.Vec3])
}

///|
/// Whether the curve stands still in the world, and doesn't follow the sketch's component.
pub fn WireRecord::is_in_world(self : WireRecord) -> Bool raise SketchError {
  self.space_curve().in_world
}

///|
/// The points the curve is shown by, as they were saved.
pub fn WireRecord::shown_points(
  self : WireRecord,
) -> Array[@values.Vec3] raise SketchError {
  self.space_curve().pts
}

///|
/// The curve as a path runs along it (`wire_piece`).
pub fn WireRecord::path(self : WireRecord) -> WirePath raise SketchError {
  let c = self.space_curve()
  if c.arc is Some(arc) {
    if !(arc.radius > 0.0) {
      raise Invalid("a 3D arc of no radius")
    }
    return Arc(
      start=arc.start,
      center=arc.center,
      normal=arc.normal,
      sweep=arc.sweep(),
    )
  }
  if c.control is Some(degree) {
    guard control_knots(c.fit.length(), degree) is Some(knots) else {
      raise Invalid("3D control point spline `\{c.id}` has no curve")
    }
    return Control(knots~, points=c.fit)
  }
  if c.fit.length() >= 3 {
    guard catmull_rom_beziers(c.fit) is Some(spans) else {
      raise Invalid("the 3D sketch spline is not finite")
    }
    return Fit(spans~, points=catmull_rom_samples(c.fit))
  }
  let exact = exact_pieces(self.saved)
  if exact.is_empty() {
    Points(c.pts)
  } else {
    Exact(exact)
  }
}

///|
/// The knots of the clamped uniform spline over `n` control points on [0, 1].
fn control_knots(n : Int32, degree : Int32) -> Array[Double]? {
  if n < 2 || degree < 1 {
    return None
  }
  let k = if degree < n - 1 { degree } else { n - 1 }
  let spans = if n - k > 1 { n - k } else { 1 }
  let knots = Array::make(k + 1, 0.0)
  for i in 1..<spans {
    knots.push(i.to_double() / spans.to_double())
  }
  for _ in 0..<=k {
    knots.push(1.0)
  }
  Some(knots)
}

///|
fn exact_pieces(
  saved : Json,
) -> Array[(Json, (Double, Double))] raise SketchError {
  guard saved is { "exact": Array(items), .. } else { return [] }
  items.map(item => {
    guard item
      is { "curve": curve, "interval": [Number(a, ..), Number(b, ..)], .. } else {
      raise SketchError::Invalid("a 3D curve's exact piece has no interval")
    }
    (curve, (a, b))
  })
}
