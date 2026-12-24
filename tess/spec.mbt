// How closely a mesh follows the body: `solidcore-tess/src/tolerance.rs` (the rules),
// `crates/doc/src/display_quality.rs` (the viewport's levels) and `crates/io/src/lib.rs`
// (`MeshQuality`, the levels of an export).

///|
/// How finely the viewport draws curved faces and edges.
#derive(Eq, @debug.Debug)
pub(all) enum DisplayQuality {
  Coarse
  /// The application's own: 1/1000 of the body, 20 degrees.
  Normal
  Fine
  Ultra
}

///|
/// How finely a body is written to a mesh file.
#derive(Eq, @debug.Debug)
pub(all) enum ExportQuality {
  /// 1/5000 of the body.
  Standard
  /// 1/20000 of the body.
  Fine
  /// 1/100000 of the body.
  Finest
  /// The chord tolerance itself (mm).
  Chord(Double)
}

///|
/// What a mesh is for, and so how close it follows the body.
#derive(Eq, @debug.Debug)
pub(all) enum Spec {
  Display(DisplayQuality)
  Export(ExportQuality)
  /// These tolerances, whatever the body's size.
  Tolerance(@mesh.MeshTolerance)
}

///|
/// Chord tolerance as a fraction of the body's size, and the least of it (mm).
fn DisplayQuality::chord_fraction(self : DisplayQuality) -> Double {
  match self {
    Coarse => 3.0e-3
    Normal => 1.0e-3
    Fine => 3.0e-4
    Ultra => 1.0e-4
  }
}

///|
/// The most a facet of a curved face or edge may turn (radians).
pub fn DisplayQuality::angle(self : DisplayQuality) -> Double {
  let degrees = match self {
    Coarse => 30.0
    Normal => 20.0
    Fine => 12.0
    Ultra => 7.0
  }
  degrees * (PI / 180.0)
}

///|
/// The chord tolerance (mm) for a body of this size.
pub fn DisplayQuality::chord(self : DisplayQuality, size : Double) -> Double {
  let size = if size.is_finite() && size > 0.0 { size } else { 0.0 }
  (size * self.chord_fraction()).fmax(self.chord_fraction())
}

///|
/// The finest chord an export takes (mm), one micron.
const MIN_CHORD : Double = 1.0e-3

///|
/// The coarsest chord an export takes when given one (mm).
const MAX_CHORD : Double = 1.0e3

///|
/// The chord tolerance (mm) for a body of this size, never finer than 1 µm.
pub fn ExportQuality::chord(self : ExportQuality, size : Double) -> Double {
  let chord = match self {
    Standard => size * 2.0e-4
    Fine => size * 5.0e-5
    Finest => size * 1.0e-5
    Chord(mm) => if mm.is_finite() { mm.fmin(MAX_CHORD) } else { size * 2.0e-4 }
  }
  chord.fmax(MIN_CHORD)
}

///|
/// The tolerances for a body of size `size` (`body_size`).
pub fn Spec::tolerance(self : Spec, size : Double) -> @mesh.MeshTolerance {
  match self {
    Display(q) => { chord: q.chord(size), angle: Some(q.angle()), }
    Export(q) => { chord: q.chord(size), angle: None, }
    Tolerance(t) => t
  }
}

///|
/// The sag, as a fraction of the chord tolerance, below which the angle no
/// longer divides a facet.
const DISPLAY_ANGLE_FLOOR : Double = 1.0e-3

///|
/// The finest angle a display mesh is divided by (one degree).
const MIN_DISPLAY_ANGLE : Double = PI / 180.0

///|
/// The planner's chord tolerance and facet angle for a body of size `size`.
fn tolerance_rules(t : @mesh.MeshTolerance, size : Double) -> (Double, Turn?) {
  let tol = if t.chord.is_finite() && t.chord > 0.0 { t.chord } else { 0.05 }
  let tol = tol.fmax(size * 1.0e-6)
  let turn = match t.angle {
    Some(a) if a.is_finite() && a > 0.0 =>
      Some({
        angle: a.fmax(MIN_DISPLAY_ANGLE),
        floor: tol * DISPLAY_ANGLE_FLOOR,
      })
    _ => None
  }
  (tol, turn)
}

///|
/// A body's size, which its tolerances are fractions of, as the application takes
/// it: the diagonal of the box of its vertices and of three points along each
/// edge (`span_of` in `crates/kernel-solidcore/src/body.rs`). 0 for no extent.
pub fn body_size(b : @brep.Brep) -> Double {
  let bounds = Bounds::new()
  for v in b.vertices {
    bounds.add(v.point)
  }
  for e in b.edges {
    guard CurveEval::of(e.parameters()) is Ok(c) else { continue }
    let (t0, t1) = e.interval
    for i in 1..<4 {
      if c.point(t0 + (t1 - t0) * i.to_double() / 4.0) is Some(p) {
        bounds.add(p)
      }
    }
  }
  let d = bounds.diagonal()
  if d.is_finite() && d > 0.0 {
    d
  } else {
    0.0
  }
}
