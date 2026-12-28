///|
/// Why no teeth can be made.
#derive(Eq, Debug)
pub(all) suberror Failure {
  /// A number outside `(above, up_to]`.
  OutOfRange(what~ : String, value~ : Double, above~ : Double, up_to~ : Double)
  Invalid(Why)
  Refused(Refusal)
  /// A distance that could not be shown to be small enough.
  NotProved(what~ : String, asked~ : Double, reached~ : Double)
}

///|
/// The unit named where a number is missing.
#derive(Eq, Debug)
pub(all) enum Measure {
  Mm
  MmBothSidesOnPitch
  MmEachSideSquareToFlanks
  MmDownTheFlank
  MmRoundRadius
}

///|
pub fn Measure::words(self : Measure) -> String {
  match self {
    Mm => "mm"
    MmBothSidesOnPitch => "mm, both sides together on the pitch circle"
    MmEachSideSquareToFlanks => "mm on each side, square to the flanks"
    MmDownTheFlank => "mm, the chamfer's length down the flank"
    MmRoundRadius => "mm, the round's radius"
  }
}

///|
/// Why a request makes no spline.
#derive(Eq, Debug)
pub(all) enum Refusal {
  Number(
    quantity~ : Quantity?,
    what~ : String,
    value~ : Double,
    above~ : Double,
    up_to~ : Double,
  )
  Reason(quantity~ : Quantity?, why~ : Why)
  Unproved(
    quantity~ : Quantity?,
    what~ : String,
    asked~ : Double,
    reached~ : Double,
  )
  MasterToothOut
  MasterWideTooth
  NotANumber(Quantity)
  Required(Quantity, Measure)
  LengthRange(least~ : Double, most~ : Double, value~ : Double)
  HubDiameterWithoutHub
  HubDiameterRequired
  MasterAngleWithoutMaster
  MasterAngleOutOfRange(Double)
  ChamferRange(quantity~ : Quantity, most~ : Double, value~ : Double)
  CutterNotANumber(most~ : Double)
  CutterTooSmall(at_least~ : Double)
  HubDiameterTooLarge(most~ : Double, value~ : Double)
  NoRim(at_least~ : Double)
  ChamferShapeWithout(quantity~ : Quantity, chamfer~ : Quantity)
  ChamferBothShapes(
    distance2~ : Quantity,
    angle~ : Quantity,
    chamfer~ : Quantity,
  )
  ChamferDistanceRange(quantity~ : Quantity, most~ : Double, value~ : Double)
  ChamferAngleRange(quantity~ : Quantity, value~ : Double)
  /// The outline can't be a profile.
  NotAProfile(Why)
  NotFitted
}

///|
pub const FILLET_SEPARATION : String = "the separation of the root fillets"

///|
const CHORD : String = "the chord error of a curve"

///|
const FIT_DISTANCE : String = "the distance of a fitted spline from its source"

///|
/// The words where the teeth are made from a request.
fn Why::planner_words(self : Why) -> String {
  match self {
    RootAboveTipRound =>
      "the root must lie below the pitch circle by more than the root fillet"
    TipRoundsOverlap =>
      "the root fillet is too large: its two rounds would overlap"
    _ => self.words()
  }
}

///|
/// The number to blame, where there is one.
pub fn Refusal::quantity(self : Refusal) -> Quantity? {
  match self {
    Number(quantity~, ..) | Reason(quantity~, ..) | Unproved(quantity~, ..) =>
      quantity
    MasterToothOut | MasterWideTooth => Some(MasterSpline)
    NotANumber(quantity)
    | Required(quantity, _)
    | ChamferRange(quantity~, ..)
    | ChamferShapeWithout(quantity~, ..)
    | ChamferDistanceRange(quantity~, ..)
    | ChamferAngleRange(quantity~, ..) => Some(quantity)
    ChamferBothShapes(distance2~, ..) => Some(distance2)
    LengthRange(..) => Some(Length)
    HubDiameterWithoutHub
    | HubDiameterRequired
    | HubDiameterTooLarge(..)
    | NoRim(..) => Some(HubDiameter)
    MasterAngleWithoutMaster | MasterAngleOutOfRange(_) => Some(MasterAngle)
    CutterNotANumber(..) | CutterTooSmall(..) => Some(CutterDiameter)
    NotAProfile(_) | NotFitted => None
  }
}

///|
/// Each number by its parameter's name.
pub fn Refusal::words(self : Refusal) -> String {
  match self {
    Number(quantity~, what~, value~, above~, up_to~) => {
      let name = match quantity {
        Some(quantity) => quantity.named()
        None => "the \{what}"
      }
      let above = if above > 0.0 && above < 1.0e-4 { 0.0 } else { above }
      if !is_finite(value) {
        "\{name} must be a number"
      } else if value > up_to {
        "\{name} must be at most \{plain(up_to)}, not \{plain(value)}"
      } else if value == up_to {
        "\{name} must be less than \{plain(up_to)}"
      } else if value < 0.0 && above == 0.0 {
        "\{name} cannot be negative, not \{plain(value)}"
      } else {
        "\{name} must be more than \{plain(above)}, not \{plain(value)}"
      }
    }
    NotAProfile(why) =>
      "the spline's outline cannot be made into a profile: \{why.words()}"
    NotFitted =>
      "the spline's outline cannot be made into a profile: a curve of the outline was not fitted"
    Reason(quantity=Some(quantity), why~) =>
      "\{quantity.named()}: \{why.planner_words()}"
    Reason(quantity=None, why~) => why.words()
    Unproved(quantity~, what~, asked~, reached~) => {
      let inner = NotProved(what~, asked~, reached~).words()
      match quantity {
        Some(quantity) => "\{quantity.named()}: \{inner}"
        None => inner
      }
    }
    MasterToothOut =>
      "`master_spline`: a tooth cannot be left out of these teeth: \{NoCornerOnSmallest.words()}; make a wide tooth instead (wide_tooth), or make the shaft's root rounds and the hub's tip rounds smaller"
    MasterWideTooth =>
      "`master_spline`: a wide tooth cannot be made on these teeth: \{NoCornerOnLargest.words()}; leave a tooth out instead (tooth_out), or use plain or chamfered tip corners and smaller root rounds in the hub"
    NotANumber(quantity) => "\{quantity.named()} must be a number"
    Required(quantity, unit) =>
      "\{quantity.named()} is required (\{unit.words()})"
    LengthRange(least~, most~, value~) =>
      "`length` must be from \{plain(least)} to \{plain(most)} mm, not \{plain(value)}"
    HubDiameterWithoutHub =>
      "`hub_diameter` is the hub's outside diameter: give it only when `make` is hub or both"
    HubDiameterRequired =>
      "`hub_diameter` is required to make the hub (mm, its outside diameter)"
    MasterAngleWithoutMaster =>
      "`master_angle` is where the master spline sits: give it only with `master_spline` tooth_out or wide_tooth"
    MasterAngleOutOfRange(value) =>
      "`master_angle` must be from -360 to 360 (degrees), not \{plain(value)}"
    ChamferRange(quantity~, most~, value~) =>
      "\{quantity.named()} must be from 0 to \{plain(most)} mm, not \{plain(value)}"
    CutterNotANumber(most~) =>
      "`cutter_diameter` must be a number of at most \{plain(most)} mm"
    CutterTooSmall(at_least~) =>
      "`cutter_diameter` must be more than \{plain(at_least)} mm: the cutter's radius must reach past the depth of the teeth"
    HubDiameterTooLarge(most~, value~) =>
      "`hub_diameter` must be at most \{plain(most)} mm, not \{plain(value)}"
    NoRim(at_least~) =>
      "`hub_diameter` leaves no rim around the hub's teeth: it must be more than \{plain(at_least)} mm"
    ChamferShapeWithout(quantity~, chamfer~) =>
      "\{quantity.named()} shapes the chamfer \{chamfer.named()} sets: give it only with \{chamfer.named()}"
    ChamferBothShapes(distance2~, angle~, chamfer~) =>
      "\{distance2.named()} and \{angle.named()} both set how far the chamfer \{chamfer.named()} reaches across the end: give one of them, not both"
    ChamferDistanceRange(quantity~, most~, value~) =>
      if is_finite(value) {
        "\{quantity.named()} must be more than 0 and at most \{plain(most)} mm, not \{plain(value)}"
      } else {
        "\{quantity.named()} must be a number of more than 0 and at most \{plain(most)} mm"
      }
    ChamferAngleRange(quantity~, value~) =>
      if is_finite(value) {
        "\{quantity.named()} must be more than 0 and less than 90 (degrees), not \{plain(value)}"
      } else {
        "\{quantity.named()} must be a number of more than 0 and less than 90 (degrees)"
      }
  }
}

///|
pub fn Failure::words(self : Failure) -> String {
  match self {
    OutOfRange(what~, value~, above~, up_to~) =>
      "\{what} is \{value}; it must be above \{above} and at most \{up_to}"
    Invalid(why) => why.words()
    Refused(refusal) => refusal.words()
    NotProved(what~, asked~, reached~) =>
      "\{what} cannot be proved within the work allowed: asked \{exponent_form(asked)}, reached \{exponent_form(reached)}"
  }
}

///|
/// `x` with up to six decimals.
pub fn plain(x : Double) -> String {
  if !is_finite(x) {
    return exponent_form(x)
  }
  let s = @dxf.fixed(x, 6)
  let s = s.trim_end(chars="0").trim_end(chars=".").to_owned()
  if s != "0" && s != "-0" {
    s
  } else if x != 0.0 && is_finite(x) {
    exponent_form(x)
  } else {
    "0"
  }
}

///|
/// As Rust's `{:e}`: the shortest digits with a power of ten.
fn exponent_form(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  if x.is_inf() {
    return if x > 0.0 { "inf" } else { "-inf" }
  }
  let text = x.to_string()
  let (sign, text) = if text.has_prefix("-") {
    ("-", text.clamped_view(start=1).to_owned())
  } else {
    ("", text)
  }
  let mut exponent = 0
  let digits = StringBuilder()
  let mut seen_point = false
  let mut in_exponent = false
  let mut negative = false
  let mut power = 0
  let mut started = false
  for c in text {
    match c {
      'e' | 'E' => in_exponent = true
      '-' => negative = true
      '+' => ()
      '.' => seen_point = true
      _ =>
        if in_exponent {
          power = power * 10 + (c.to_int() - '0'.to_int())
        } else {
          if c != '0' {
            started = true
          }
          if started {
            digits.write_char(c)
            if !seen_point {
              exponent += 1
            }
          } else if seen_point {
            exponent -= 1
          }
        }
    }
  }
  if !started {
    return "\{sign}0e0"
  }
  let digits = digits.to_string().trim_end(chars="0").to_owned()
  let exponent = exponent - 1 + (if negative { -power } else { power })
  let first = digits.clamped_view(end=1)
  let rest = digits.clamped_view(start=1)
  if rest.is_empty() {
    "\{sign}\{first}e\{exponent}"
  } else {
    "\{sign}\{first}.\{rest}e\{exponent}"
  }
}

///|
fn is_finite(x : Double) -> Bool {
  @values.is_finite(x)
}

///|
/// `value` if it lies in `(above, up_to]`.
fn in_range(
  what : String,
  value : Double,
  above : Double,
  up_to : Double,
) -> Double raise Failure {
  guard is_finite(value) && value > above && value <= up_to else {
    raise OutOfRange(what~, value~, above~, up_to~)
  }
  value
}

///|
/// `value` if it lies in `[0, up_to]`.
fn zero_up_to(
  what : String,
  value : Double,
  up_to : Double,
) -> Double raise Failure {
  guard is_finite(value) && value >= 0.0 && value <= up_to else {
    raise OutOfRange(what~, value~, above=0.0, up_to~)
  }
  value
}

///|
/// The most points of one curve of an outline.
const MAX_CURVE_POINTS : Int32 = 50000

///|
/// The most points of a whole outline.
const MAX_OUTLINE_POINTS : Int32 = 8000000

///|
pub const MAX_TEETH : Int32 = 2000

///|
/// The largest length (mm).
pub const MAX_LENGTH : Double = 100000.0
