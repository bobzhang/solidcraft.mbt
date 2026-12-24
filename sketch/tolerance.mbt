// What a dimension says beside its value: its tolerance, its role and how many
// features it counts. Ported from `crates/sketch/src/tolerance.rs`.
//
// Deviations and limits are in internal units: millimetres for a length, radians
// for an angle.

///|
/// The largest deviation a tolerance may give.
pub const MAX_DEVIATION : Double = 1.0e6

///|
/// The largest limit a tolerance may give: the largest number a design saves.
pub const MAX_LIMIT : Double = 1.0e9

///|
/// The most features one dimension may count (`4×`).
pub const MAX_COUNT : UInt32 = 10000

///|
/// A tolerance or ISO 286 fit code on a single dimension (#26390).
#derive(Eq, Debug)
pub(all) enum DimensionTolerance {
  /// From the nominal: `+plus` above and `-minus` below.
  PlusMinus(plus~ : Double, minus~ : Double)
  /// Absolute limits, e.g. `20.1` over `19.9`.
  Limits(upper~ : Double, lower~ : Double)
  /// An ISO 286 fit code, e.g. `H7`.
  Fit(String)
}

///|
/// A normal dimension, an auxiliary (reference) one shown in parentheses, or an
/// exact (basic) one shown in a box. The last two take no tolerance.
#derive(Eq, Debug)
pub(all) enum DimensionRole {
  Normal
  Auxiliary
  Exact
}

///|
/// Raise when the numbers or the fit code are no tolerance of a dimension, which
/// measures an angle when `is_angle`.
pub fn DimensionTolerance::validate(
  self : DimensionTolerance,
  is_angle : Bool,
) -> Unit raise SketchError {
  match self {
    PlusMinus(plus~, minus~) => {
      if !@values.is_finite(plus) || !@values.is_finite(minus) {
        raise Invalid("tolerance deviations must be finite")
      }
      if plus <= -minus {
        raise Invalid(
          "upper deviation (+plus) must be greater than lower deviation (-minus); for symmetric ±d use {plus: d, minus: d}",
        )
      }
      for side in [(plus, "upper"), (-minus, "lower")] {
        if side.0.abs() > MAX_DEVIATION {
          raise Invalid("\{side.1} deviation magnitude must be at most 1e6")
        }
      }
    }
    Limits(upper~, lower~) => {
      if !@values.is_finite(upper) || !@values.is_finite(lower) {
        raise Invalid("tolerance limits must be finite")
      }
      if upper.abs() > MAX_LIMIT || lower.abs() > MAX_LIMIT {
        raise Invalid(
          "tolerance limits must be at most 1000000000 in magnitude",
        )
      }
      if upper <= lower {
        raise Invalid("upper limit must be greater than lower limit")
      }
    }
    Fit(code) => {
      if is_angle {
        raise Invalid("an angle dimension cannot have an ISO fit code")
      }
      if !valid_fit(code) {
        raise Invalid(
          "fit class must have a permitted all-upper-case or all-lower-case letter code and grade 01, 0 or 1–18",
        )
      }
    }
  }
}

///|
/// What follows a dimension's value on screen: ` ±0.05`, ` +0.1/-0.05`, ` H7`, or
/// limits as ` (20.1/19.9)`. `shown` turns an internal value into the shown unit.
/// Numbers keep at most four decimals.
pub fn DimensionTolerance::suffix(
  self : DimensionTolerance,
  shown : (Double) -> Double,
) -> String {
  let n = (v : Double) => {
    let r = @values.round_half_away(shown(v) * 1.0e4) / 1.0e4
    if r == 0.0 {
      "0"
    } else {
      r.to_string()
    }
  }
  let signed = (v : Double) => {
    match n(v.abs()) {
      "0" => "0"
      m => if v < 0.0 { "-\{m}" } else { "+\{m}" }
    }
  }
  match self {
    PlusMinus(plus~, minus~) =>
      if plus == minus {
        " ±\{n(plus)}"
      } else {
        " \{signed(plus)}/\{signed(-minus)}"
      }
    Limits(upper~, lower~) => " (\{n(upper)}/\{n(lower)})"
    Fit(code) => " \{code}"
  }
}

///|
/// Raise when a dimension in `role` may not carry the tolerance, or count so many
/// features.
pub fn check_annotation(
  role : DimensionRole,
  tolerance : DimensionTolerance?,
  count : UInt32?,
  is_angle : Bool,
) -> Unit raise SketchError {
  if tolerance is Some(t) {
    if role != Normal {
      raise Invalid("an auxiliary or exact dimension takes no tolerance")
    }
    t.validate(is_angle)
  }
  if count is Some(n) && (n < 2 || n > MAX_COUNT) {
    raise Invalid("a dimension counts 2 to \{MAX_COUNT} features")
  }
}

///|
/// Is it an ISO 286 fit code: a permitted letter code in one case, and a grade 01,
/// 0 or 1 to 18.
pub fn valid_fit(text : String) -> Bool {
  if text.length() > 4 {
    return false
  }
  let mut end = text.length()
  while end > 0 && text[end - 1] is ('0'..<='9') {
    end -= 1
  }
  let code = text[:end].to_owned()
  let upper = code.to_upper()
  (code == upper || code == code.to_lower()) &&
  upper
  is ("A"
  | "B"
  | "C"
  | "CD"
  | "D"
  | "E"
  | "EF"
  | "F"
  | "FG"
  | "G"
  | "H"
  | "J"
  | "JS"
  | "K"
  | "M"
  | "N"
  | "P"
  | "R"
  | "S"
  | "T"
  | "U"
  | "V"
  | "X"
  | "Y"
  | "Z"
  | "ZA"
  | "ZB"
  | "ZC") &&
  text[end:]
  is ("01"
  | "0"
  | "1"
  | "2"
  | "3"
  | "4"
  | "5"
  | "6"
  | "7"
  | "8"
  | "9"
  | "10"
  | "11"
  | "12"
  | "13"
  | "14"
  | "15"
  | "16"
  | "17"
  | "18")
}
