// The bend's rule, ported from crates/feature-sheet-metal/src/flat/sheet.rs (neutral line,
// allowance, setback, mitre cuts) and crates/doc/src/sheet.rs (the rule's checks, a flange's
// height, K from a deduction or an allowance). A flat pattern needs nothing else.

///|
/// What is cut where two bends on one panel meet at a corner of it.
#derive(Eq, @debug.Debug)
pub(all) enum CornerRelief {
  Notch
  Tear
  Round
  Rectangular
}

///|
/// What is cut where a bend ends beside more of its panel.
#derive(Eq, @debug.Debug)
pub(all) enum BendRelief {
  Rectangular
  Obround
  Tear
}

///|
/// A sheet metal rule, its expressions worked out, in mm.
#derive(Eq, @debug.Debug)
pub(all) struct Rule {
  thickness : Double
  k_factor : Double
  /// A bend's inside radius where a feature gives none.
  bend_radius : Double
  /// What a mitre leaves between two flanges.
  gap : Double
  corner_relief : CornerRelief
  corner_relief_size : Double
  bend_relief : BendRelief
  relief_width : Double
  relief_depth : Double
  /// What a hem leaves between its leg and the sheet.
  hem_gap : Double
}

///|
pub const KNIFE_EDGE : String = "the bend radius must be more than 0: use your tooling's real inside radius, or a tiny one like 0.001 mm for a sharp look"

///|
/// The rule of the app's own `Steel` for a sheet `thickness` thick: every length follows it.
pub fn Rule::of_thickness(thickness : Double) -> Rule {
  {
    thickness,
    k_factor: 0.44,
    bend_radius: thickness,
    gap: thickness,
    corner_relief: Notch,
    corner_relief_size: thickness * 4.0,
    bend_relief: Rectangular,
    relief_width: thickness,
    relief_depth: thickness * 0.5,
    hem_gap: 0.01,
  }
}

///|
/// Refuses a rule no sheet can be made by, in the original's words.
pub fn Rule::check(self : Rule) -> Unit raise SheetError {
  guard self.thickness > 0.0 && self.thickness < 10000.0 else {
    raise Refused(
      "the sheet thickness must be more than 0 and less than 10000 mm",
    )
  }
  guard self.k_factor >= 0.0 && self.k_factor <= 1.0 else {
    raise Refused("the K-factor must be between 0 and 1")
  }
  guard self.bend_radius >= 0.0 else {
    raise Refused("the bend radius must not be negative")
  }
  guard self.bend_radius > 0.0 else { raise Refused(KNIFE_EDGE) }
  guard self.gap >= 0.01 else {
    raise Refused(
      "the gap must be at least 0.01 mm: flanges closed at a corner with no gap would touch",
    )
  }
  guard self.bend_radius.is_finite() &&
    self.gap.is_finite() &&
    self.relief_width >= 0.0 &&
    self.relief_width.is_finite() &&
    self.relief_depth >= 0.0 &&
    self.relief_depth.is_finite() &&
    self.corner_relief_size.is_finite() &&
    self.hem_gap.is_finite() else {
    raise Broken("a rule's length that is no number")
  }
}

///|
/// How far from its inside surface a bend's neutral line lies from its axis: `R + K T`.
pub fn neutral_radius(
  radius~ : Double,
  thickness~ : Double,
  k_factor~ : Double,
) -> Double {
  radius + k_factor * thickness
}

///|
/// The length a bend turning by `angle` (radians) takes in the flat.
pub fn bend_allowance(
  angle~ : Double,
  radius~ : Double,
  thickness~ : Double,
  k_factor~ : Double,
) -> Double {
  angle * neutral_radius(radius~, thickness~, k_factor~)
}

///|
/// How far a bend's outside corner (where its two outside faces would meet) lies from each of
/// its tangent lines.
pub fn outside_setback(
  angle~ : Double,
  radius~ : Double,
  thickness~ : Double,
) -> Double {
  (radius + thickness) * @det.tan(angle / 2.0)
}

///|
/// What a bend takes off its two outside lengths in the flat.
pub fn bend_deduction(
  angle~ : Double,
  radius~ : Double,
  thickness~ : Double,
  k_factor~ : Double,
) -> Double {
  2.0 * outside_setback(angle~, radius~, thickness~) -
  bend_allowance(angle~, radius~, thickness~, k_factor~)
}

///|
/// The K-factor a square bend's `allowance` stands for.
pub fn k_of_allowance(
  allowance~ : Double,
  radius~ : Double,
  thickness~ : Double,
) -> Double {
  (allowance / (PI / 2.0) - radius) / thickness
}

///|
/// The K-factor a square bend's `deduction` stands for.
pub fn k_of_deduction(
  deduction~ : Double,
  radius~ : Double,
  thickness~ : Double,
) -> Double {
  k_of_allowance(
    allowance=2.0 * (radius + thickness) - deduction,
    radius~,
    thickness~,
  )
}

///|
/// Where a flange's bend starts, from the edge picked.
#derive(Eq, @debug.Debug)
pub(all) enum Position {
  /// The flange's outside face stands on the edge.
  Inside
  /// The bend starts at the edge.
  Outside
  Middle
  /// The flange's inside face stands on the edge.
  MaterialOutside
  Tangent
}

///|
/// The position a design writes; none is `inside`.
pub fn Position::parse(name : String) -> Position raise SheetError {
  match name {
    "inside" | "" => Inside
    "outside" => Outside
    "middle" | "mid" => Middle
    "material_outside" => MaterialOutside
    "tangent" => Tangent
    other =>
      raise Refused(
        "unknown bend position `\{other}` (inside, outside, middle, material_outside or tangent)",
      )
  }
}

///|
/// How far inside the edge a bend starts.
pub fn Position::start(
  self : Position,
  angle~ : Double,
  radius~ : Double,
  thickness~ : Double,
) -> Double {
  let half = @det.tan(angle / 2.0)
  match self {
    Inside => (radius + thickness) * half
    Outside => 0.0
    Middle => (radius + thickness) * half / 2.0
    MaterialOutside => radius * half
    Tangent if angle < PI / 2.0 => (radius + thickness) * @det.sin(angle)
    Tangent => radius + thickness
  }
}

///|
/// What a flange's height is measured from.
#derive(Eq, @debug.Debug)
pub(all) enum HeightFrom {
  Outer
  Inner
  Tangent
}

///|
/// The datum a design writes.
pub fn HeightFrom::parse(name : String) -> HeightFrom raise SheetError {
  match name {
    "outer" => Outer
    "inner" => Inner
    "tangent" => Tangent
    _ =>
      raise Refused(
        "unknown flange height datum `\{name}` (outer, inner or tangent)",
      )
  }
}

///|
/// How much of a flange's height its bend takes.
pub fn HeightFrom::before_leg(
  self : HeightFrom,
  angle~ : Double,
  radius~ : Double,
  thickness~ : Double,
) -> Double {
  let half = @det.tan(angle / 2.0)
  match self {
    Outer => (radius + thickness) * half
    Inner => radius * half
    Tangent if angle <= PI / 2.0 => (radius + thickness) * half
    Tangent => radius + thickness
  }
}

///|
/// How far a mitre cuts back each of two panels that meet along an edge, the sheet turning by
/// `turn` across it, to leave `gap` between them: along the first panel, then the second.
pub fn mitre_cuts(
  turn~ : Double,
  thickness~ : Double,
  gap~ : Double,
) -> (Double, Double) {
  let (sin, cos) = @det.sin_cos(turn)
  // across the edge: x toward the material of the first panel, y away from it
  let into_a = v2(0.0, -1.0)
  let into_b = v2(sin, cos)
  let up_b = v2(cos, -sin)
  let half = into_a + into_b
  let m = match v2(-half.y, half.x).unit2() {
    Some(m) => if m.dot2(into_a) >= 0.0 { m } else { -m }
    None => into_a
  }
  let cut = (into : @values.Vec2, up : @values.Vec2, m : @values.Vec2) => {
    let along = into.dot2(m)
    if along > 1.0e-9 {
      fmax((gap / 2.0 - fmin(thickness * up.dot2(m), 0.0)) / along, 0.0)
    } else {
      0.0
    }
  }
  (cut(into_a, v2(1.0, 0.0), m), cut(into_b, up_b, -m))
}
