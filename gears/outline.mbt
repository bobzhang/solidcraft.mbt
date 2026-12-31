// The outline of an involute spur gear, as a closed row of points in the gear's own plane: the
// involute equations with the proportions of ISO 53 (addendum `m (1 + x)`, dedendum `m (1.25 - x)`,
// profile shift `x`). The middle of one tooth is on +x. Ported from
// `crates/engine/src/cmd/gear_profile.rs`.

///|
const PI : Double = 3.141592653589793

///|
/// What defines the teeth of a spur gear.
#derive(Eq, Debug)
pub(all) struct Teeth {
  /// Pitch diameter divided by the number of teeth (mm).
  modul : Double
  count : Int32
  /// In radians.
  pressure_angle : Double
  /// The coefficient `x`, 0 for a standard gear.
  shift : Double
  /// Taken from the thickness of a tooth on the pitch circle (mm).
  backlash : Double
  /// Points along each flank, from where the involute starts to the tip.
  flank_points : Int32
  /// A ring with its teeth pointing inward.
  internal : Bool
  /// The root lies `m (1 + clearance - x)` inside the pitch circle.
  clearance : Double
  /// The backlash makes the teeth thicker, for a mate that carries the clearance.
  thicker : Bool
}

///|
/// A standard gear. The pressure angle is in degrees.
pub fn Teeth::new(
  modul : Double,
  count : Int32,
  pressure_angle : Double,
) -> Teeth {
  {
    modul,
    count,
    pressure_angle: radians(pressure_angle),
    shift: 0.0,
    backlash: 0.0,
    flank_points: 8,
    internal: false,
    clearance: 0.25,
    thicker: false,
  }
}

///|
/// As Rust's `f64::to_radians`.
fn radians(degrees : Double) -> Double {
  degrees * (PI / 180.0)
}

///|
/// As Rust's `f64::to_degrees`.
fn degrees(radians : Double) -> Double {
  radians * 57.29577951308232
}

///|
pub fn Teeth::pitch_radius(self : Teeth) -> Double {
  self.modul * self.count.to_double() / 2.0
}

///|
pub fn Teeth::base_radius(self : Teeth) -> Double {
  self.pitch_radius() * @det.cos(self.pressure_angle)
}

///|
/// The tips: outside an external gear, inside an internal one.
pub fn Teeth::tip_radius(self : Teeth) -> Double {
  if self.internal {
    return self.pitch_radius() - self.modul
  }
  self.pitch_radius() + self.modul * (1.0 + self.shift)
}

///|
/// The roots: inside an external gear, outside an internal one.
pub fn Teeth::root_radius(self : Teeth) -> Double {
  if self.internal {
    return self.pitch_radius() + self.modul * (1.0 + self.clearance)
  }
  self.pitch_radius() - self.modul * (1.0 + self.clearance - self.shift)
}

///|
fn involute(angle : Double) -> Double {
  @det.tan(angle) - angle
}

///|
/// Half the angle one tooth takes at the radius `r` (radians); None below the base circle.
fn Teeth::half_angle(self : Teeth, r : Double) -> Double? {
  let base = self.base_radius()
  if r < base {
    return None
  }
  let backlash = if self.thicker { -self.backlash } else { self.backlash }
  let thickness = self.modul *
    (PI / 2.0 + 2.0 * self.shift * @det.tan(self.pressure_angle)) -
    backlash
  let at_base = thickness / (2.0 * self.pitch_radius()) +
    involute(self.pressure_angle)
  let ratio = base / r
  let ratio = if ratio > 1.0 { 1.0 } else { ratio }
  Some(at_base - involute(@det.acos(ratio)))
}

///|
/// The outline counter-clockwise, its first point not repeated. For an internal gear it is the
/// edge of the hole in the ring: the space between its teeth has the shape of an external tooth.
pub fn Teeth::outline(
  self : Teeth,
) -> Array[@values.Vec2] raise @timeline.Refused {
  if !@values.is_finite(self.backlash) ||
    self.backlash < 0.0 ||
    self.backlash >= self.modul * PI / 2.0 {
    refuse(
      "the backlash must be at least 0 and less than half of the circular pitch",
    )
  }
  if !(self.clearance >= 0.0 && self.clearance <= 0.6) {
    refuse("the clearance must be from 0 to 0.6 of the module")
  }
  if !self.internal {
    return self.between(self.tip_radius(), self.root_radius())
  }
  if self.shift != 0.0 {
    refuse("profile shift is for external gears")
  }
  let space = { ..self, internal: false, backlash: -self.backlash, }
  space.between(self.root_radius(), self.tip_radius())
}

///|
/// The outline with its tips at `tip` and its roots at `root`.
fn Teeth::between(
  self : Teeth,
  tip : Double,
  root : Double,
) -> Array[@values.Vec2] raise @timeline.Refused {
  if !(@values.is_finite(self.modul) &&
    @values.is_finite(self.pressure_angle) &&
    @values.is_finite(self.shift) &&
    @values.is_finite(self.backlash)) ||
    self.modul <= 0.0 {
    refuse("the module must be a positive number")
  }
  if self.count < 6 || self.count > 1000 {
    refuse("the tooth count must be between 6 and 1000")
  }
  if !(self.pressure_angle > 0.0 && self.pressure_angle <= radians(35.0)) {
    refuse("the pressure angle must be above 0 and at most 35 degrees")
  }
  if self.flank_points < 2 || self.flank_points > 64 {
    refuse("a flank needs between 2 and 64 points")
  }
  let base = self.base_radius()
  if !(root > 0.0) {
    refuse(
      "the root circle is inside the axis: use more teeth or a smaller profile shift",
    )
  }
  guard self.half_angle(tip) is Some(at_tip) else {
    refuse("the tip circle is inside the base circle")
  }
  if at_tip <= 0.0 {
    refuse(
      "the teeth come to a point before the tip: use more teeth, a smaller pressure angle or less profile shift",
    )
  }
  // The involute starts on the base circle, or on the root circle when that is larger.
  let start = if base > root { base } else { root }
  let step = (tip - start) / (self.flank_points - 1).to_double()
  let flank : Array[(Double, Double)] = []
  // Below the base circle the flank runs straight along the radius to the root circle.
  if root < base {
    guard self.half_angle(base) is Some(half) else {
      refuse("the base circle is inconsistent")
    }
    flank.push((root, half))
  }
  for i in 0..<self.flank_points {
    let r = if i + 1 == self.flank_points {
      tip
    } else {
      start + step * i.to_double()
    }
    guard self.half_angle(r) is Some(half) else {
      refuse("a flank point is inside the base circle")
    }
    flank.push((r, half))
  }
  let pitch = 2.0 * PI / self.count.to_double()
  // A thicker tooth must still leave room for its neighbour at the root.
  if flank.any(p => p.1 >= pitch / 2.0) {
    refuse(
      "the teeth would run into each other: use less backlash or profile shift",
    )
  }
  let out = []
  for t in 0..<self.count {
    let middle = pitch * t.to_double()
    let at = (r : Double, a : Double) => {
      out.push(@values.vec2(r * @det.cos(middle + a), r * @det.sin(middle + a)))
    }
    // Up the right flank, then down the left; the chord between two teeth is the root.
    for p in flank {
      at(p.0, -p.1)
    }
    for p in flank.rev_iter() {
      at(p.0, p.1)
    }
  }
  if out.any(p => !(@values.is_finite(p.x) && @values.is_finite(p.y))) {
    refuse("the gear outline is not finite")
  }
  out
}
