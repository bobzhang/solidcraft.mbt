// Why a root has no bead.

///|
/// Thinner than this (mm) no bead is laid: the weld tolerance (0.1 mm, half the tightest fillet
/// size limit of ISO 5817:2023 Table 1, No. 1.20 level C, 0.2 mm).
const THIN = 0.1

///|
/// A stretch of bead shorter than this along its root (mm) is not built: the weld tolerance.
const SHORT = 0.1

///|
/// A root this near its seat's surface lies on it (mm).
const OFF_SEAT = 0.05

///|
#derive(Eq, Debug)
pub(all) suberror Refusal {
  /// A leg is not a size.
  Size
  /// The root edge has no curve.
  Edge
  /// The root is this short (mm): under the weld tolerance.
  Short(Double)
  /// The named face ("wall" or "seat") is not a plane or a cylinder.
  Face(String)
  /// No stretch of the root carries a bead: why the first one does not.
  Nowhere(String)
  /// The sections could not be followed along the root near `at`: `why` says what was met.
  Unsteady(at~ : @values.Vec3, why~ : String)
  /// A curve would not stay on its part's cylinder: how far off it was (mm).
  Fit(Double)
  /// The faces do not close.
  Sew(String)
  /// The faces could not be laid out (a fault in this builder).
  Layout(String)
  /// None of a joint's roots has a bead: why.
  Nothing(String)
  /// The original may build it; this port doesn't.
  NotCovered(String)
}

///|
/// `x` with so many digits after the point.
fn fixed(x : Double, digits : Int32) -> String {
  @dxf.fixed(x, digits)
}

///|
fn spot(p : Vec3) -> String {
  "[\{fixed(p.x, 2)}, \{fixed(p.y, 2)}, \{fixed(p.z, 2)}]"
}

///|
pub fn Refusal::message(self : Refusal) -> String {
  match self {
    Size => "each leg must be more than \{THIN} mm"
    Edge => "the root edge has no curve"
    Short(length) =>
      "the root is \{fixed(length, 3)} mm long, too short for a bead (under \{SHORT} mm)"
    Face(which) => "the \{which} face is not a plane or a cylinder"
    Nowhere(why) => "no stretch of the root can carry the bead: \{why}"
    Unsteady(at~, why~) =>
      "the sections could not be followed near \{spot(at)}: \{why}"
    Fit(off) =>
      "a curve of the bead stays \{scientific(off)} mm off its part's surface"
    Sew(why) => "the kernel did not sew the bead: \{why}"
    Layout(what) => "the bead's faces could not be laid out (\{what})"
    Nothing(why) => "no curved bead was built: \{why}"
    NotCovered(why) => "This port can't do that yet: \{why}"
  }
}

///|
/// Why a section carries no bead.
#derive(Eq)
priv enum Flaw {
  /// The root has no point or direction here.
  NoPoint
  /// The named face is no plane or cylinder.
  Surface(String)
  /// The root lies this far (mm) off its seat.
  OffSeat(Double)
  /// The two faces run into each other: their opening angle (degrees).
  Flat(Double)
  /// The named leg cannot be laid.
  NoLeg(String)
  /// A sharp edge of its part cuts the named leg to this length (mm).
  Cut(String, Double)
  /// The bead is this thin (mm).
  Thin(Double)
  /// The bead's face would cut into a part.
  FaceInStock
  /// The bead steps: where the faces under the legs change, its wall toe, its seat toe and its
  /// face each move this far (mm) at once. The bead is whole either side of the step.
  Step(Double, Double, Double)
}

///|
fn Flaw::message(self : Flaw) -> String {
  match self {
    NoPoint => "the root has no direction there"
    Surface(which) => "the \{which} face is not a plane or a cylinder"
    OffSeat(gap) =>
      "the root lies \{fixed(gap, 3)} mm off its seat (more than \{OFF_SEAT} mm)"
    Flat(open) =>
      "the two faces open to \{fixed(open, 1)} degrees, too flat on each other for a fillet's two sides"
    NoLeg(which) => "the \{which} leg finds no face to lie on"
    Cut(which, long) =>
      "a sharp edge of its part cuts the \{which} leg to \{fixed(long, 3)} mm (under \{THIN} mm)"
    Thin(size) =>
      "the bead would be \{fixed(size, 3)} mm thin (under \{THIN} mm)"
    FaceInStock => "the bead's face would cut into a part"
    Step(wall, seat, face) =>
      "the bead steps where the faces under the legs change: its wall toe moves \{fixed(wall, 3)} mm, its seat toe \{fixed(seat, 3)} mm, its face \{fixed(face, 3)} mm"
  }
}

///|
/// `x` as Rust writes it with `{:.2e}` (or `digits` places).
fn scientific(x : Double, digits~ : Int32 = 2) -> String {
  if !(x.abs() > 0.0) {
    return "\{fixed(0.0, digits)}e0"
  }
  let mut power = 0
  let mut left = x.abs()
  while left >= 10.0 {
    left /= 10.0
    power += 1
  }
  while left < 1.0 {
    left *= 10.0
    power -= 1
  }
  let mut text = fixed(left, digits)
  if text.has_prefix("10") {
    text = fixed(1.0, digits)
    power += 1
  }
  "\{if x < 0.0 { "-" } else { "" }}\{text}e\{power}"
}

///|
/// Runs `f`; what the modeller can't do is not covered here.
fn[T] made(f : () -> T raise) -> T raise Refusal {
  f() catch {
    @boolean.BooleanError::NotCovered(why) =>
      raise NotCovered("a weld beside \{why}")
    @boolean.BooleanError::BadOperand(why)
    | @boolean.BooleanError::Ambiguous(why)
    | @boolean.BooleanError::Failed(why) =>
      raise NotCovered("a weld here (\{why})")
    e => raise NotCovered("a weld here (\{e})")
  }
}
