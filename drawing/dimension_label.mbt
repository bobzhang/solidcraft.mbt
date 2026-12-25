// Ported from crates/doc/src/display_units.rs, crates/doc/src/drawing/length_format.rs and the
// texts of crates/doc/src/drawing/dimension.rs: what a dimension says.

///|
/// How a drawing writes its numbers.
priv struct NumberFormat {
  comma : Bool
  groups : Bool
  leading_zero : Bool
  trailing_zeros : Bool
  /// A tie goes to the even digit, else away from zero.
  half_even : Bool
}

///|
let plain_numbers : NumberFormat = {
  comma: false,
  groups: false,
  leading_zero: true,
  trailing_zeros: true,
  half_even: true,
}

///|
fn NumberFormat::is_plain(self : NumberFormat) -> Bool {
  !self.comma &&
  !self.groups &&
  self.leading_zero &&
  self.trailing_zeros &&
  self.half_even
}

///|
/// Whether the drawing goes by ASME: as it says, else by its first sheet's size.
fn Drawing::is_asme(self : Drawing) -> Bool {
  match given(self.record, "gdt_standard") {
    Some(String(standard)) => standard == "asme_y14_5_2018"
    _ => !self.sheets[0].paper.is_iso_a()
  }
}

///|
/// The unit the drawing shows its lengths in, and its size in millimetres; `design` is the
/// design's.
fn Drawing::length_unit(self : Drawing, design : String) -> (String, Double) {
  let unit = match given(self.record, "units") {
    Some(Object({ "fixed": Object({ "unit": String(unit), .. }), .. })) => unit
    _ => design
  }
  let unit = @expr.canonical_unit(unit)
  match @expr.unit_info(unit) {
    Some((Length, mm)) => (unit, mm)
    _ => ("mm", 1.0)
  }
}

///|
/// How the drawing writes numbers whose unit is `mm` millimetres.
fn Drawing::number_format(
  self : Drawing,
  mm : Double,
) -> NumberFormat raise DrawingError {
  let (number, outside) = match given(self.record, "drafting_profile") {
    Some(Object(profile)) => {
      let number = match profile.get("number") {
        Some(json) =>
          fields_of(json, "the drafting profile's numbers", [
            "marker", "groups", "leading_zero", "trailing_zeros", "ties",
          ])
        None => Map([])
      }
      let flag = (key : String, usual : Bool) => {
        match number.get(key) {
          Some(json) => as_bool(json, "a number format's `\{key}`")
          None => usual
        }
      }
      (
        {
          comma: number.get("marker") is Some(String("comma")),
          groups: flag("groups", false),
          leading_zero: flag("leading_zero", true),
          trailing_zeros: flag("trailing_zeros", true),
          half_even: !(number.get("ties") is Some(String("half_away_from_zero"))),
        },
        profile.get("trailing_zeros_outside_mm") is Some(True),
      )
    }
    _ =>
      if self.is_asme() {
        ({ ..plain_numbers, trailing_zeros: false, }, true)
      } else {
        (plain_numbers, false)
      }
  }
  if outside && mm != 1.0 {
    { ..number, trailing_zeros: true, }
  } else {
    number
  }
}

///|
/// Digits in groups of three, from the point outwards, when there are five or more.
fn grouped(digits : String, whole : Bool, groups : Bool) -> String {
  let n = digits.length()
  if !groups || n < 5 {
    return digits
  }
  let out = StringBuilder()
  for i, c in digits {
    if i > 0 && (if whole { (n - i) % 3 } else { i % 3 }) == 0 {
      out.write_char('\u{202f}')
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
/// A rounded number, `rounded` its digits without a sign, as `f` writes it (`decimal_text`).
fn written(rounded : String, negative : Bool, f : NumberFormat) -> String {
  let (whole, part) = match rounded.find(".") {
    Some(at) => (rounded[:at].to_owned(), rounded[at + 1:].to_owned())
    None => (rounded, "")
  }
  let part = if f.trailing_zeros {
    part
  } else {
    part.trim_end(chars="0").to_owned()
  }
  let whole = if !f.leading_zero && whole == "0" && part != "" {
    ""
  } else {
    whole
  }
  let sign = if negative { "\u{2212}" } else { "" }
  let mark = if f.comma { "," } else { "." }
  sign +
  grouped(whole, true, f.groups) +
  (if part == "" { "" } else { mark + grouped(part, false, f.groups) })
}

///|
/// `value` in a unit of size `scale`, to `decimals` (`format_value`): the text and the number it
/// shows; None for a number too large to write so.
fn shown_value(
  value : Double,
  scale : Double,
  decimals : Int32,
  f : NumberFormat,
) -> (String, Double)? {
  let x = value / scale
  if !(x.abs() <= 1.0e12) {
    return None
  }
  // What lies below a billionth of the model's unit is noise, not a digit to round by.
  let resolution = imax(
    fmax((@det.log10(scale) + 9.0).ceil(), 0.0).to_int(),
    decimals + 3,
  )
  let prepared = fixed(x.abs(), resolution)
  let point = prepared.find(".").unwrap_or(prepared.length())
  let digits = []
  for i, c in prepared {
    if i < point || (i > point && i <= point + decimals) {
      digits.push(c.to_int() - 48)
    }
  }
  let rest = prepared[point + 1 + decimals:].to_owned()
  let up = match rest.get_char(0) {
    Some('6'..<='9') => true
    Some('5') =>
      rest[1:].iter().any(c => c != '0') ||
      !f.half_even ||
      digits[digits.length() - 1] % 2 != 0
    _ => false
  }
  if up {
    let mut i = digits.length() - 1
    while i >= 0 && digits[i] == 9 {
      digits[i] = 0
      i -= 1
    }
    if i >= 0 {
      digits[i] += 1
    } else {
      digits.insert(0, 1)
    }
  }
  let text = StringBuilder()
  for i, d in digits {
    if decimals > 0 && i == digits.length() - decimals {
      text.write_char('.')
    }
    text.write_char((d + 48).unsafe_to_char())
  }
  let text = text.to_string()
  let size = @string.parse_double(text) catch { _ => return None }
  let negative = size != 0.0 && x < 0.0
  Some((written(text, negative, f), if negative { -size } else { size }))
}

///|
/// A value with the minus sign of a keyboard where the drawing's numbers are plain.
fn rounded_as_asked(
  value : Double,
  scale : Double,
  decimals : Int32,
  f : NumberFormat,
) -> String {
  match shown_value(value, scale, decimals, f) {
    Some((text, _)) =>
      if f.is_plain() {
        text.replace_all(old="\u{2212}", new="-")
      } else {
        text
      }
    None => {
      let x = value / scale
      if f.is_plain() || !finite(x) {
        fixed(x, decimals)
      } else {
        written(fixed(x.abs(), decimals), x < 0.0, f)
      }
    }
  }
}

///|
const MAX_INCHES : Double = 1.0e9

///|
/// Inches in whole parts of 1/`denominator`, a tie away from zero.
fn fraction_units(inches : Double, denominator : Int32) -> Int64? {
  if !(inches.abs() <= MAX_INCHES) {
    return None
  }
  let x = inches.abs() * denominator.to_double()
  let down = x.floor()
  Some((if x - down >= 0.5 { down + 1.0 } else { down }).to_int64())
}

///|
/// `3 15/16`.
fn fractional_inches(inches : Double, denominator : Int32) -> String? {
  guard fraction_units(inches, denominator) is Some(units) else { return None }
  let d = denominator.to_int64()
  let (whole, part) = (units / d, units % d)
  let sign = if units > 0L && inches < 0.0 { "-" } else { "" }
  if part == 0L {
    return Some("\{sign}\{whole}")
  }
  let mut common = d
  let mut rest = part
  while rest != 0L {
    let next = common % rest
    common = rest
    rest = next
  }
  let fraction = "\{part / common}/\{d / common}"
  Some(
    if whole == 0L {
      sign + fraction
    } else {
      "\{sign}\{whole} \{fraction}"
    },
  )
}

///|
/// How a dimension's number is written: its drawing's unit and rules, its own decimals.
priv struct NumberStyle {
  /// The unit's size in millimetres.
  mm : Double
  decimals : Int32
  /// The denominator of its inches, 0 for a decimal.
  fraction : Int32
  format : NumberFormat
}

///|
fn NumberStyle::length(self : NumberStyle, value : Double) -> String {
  let write = (value : Double) => {
    if self.fraction > 0 && self.mm == 25.4 {
      // The original multiplies by the inches in a millimetre.
      if fractional_inches(value * (1.0 / self.mm), self.fraction) is Some(text) {
        return text
      }
    }
    rounded_as_asked(value, self.mm, self.decimals, self.format)
  }
  // One that rounds to nothing is `0`, never `-0`.
  if value <= 0.0 {
    let zero = write(0.0)
    if write(-value) == zero {
      return zero
    }
  }
  write(value)
}

///|
fn NumberStyle::angle(self : NumberStyle, value : Double) -> String {
  rounded_as_asked(value, PI / 180.0, self.decimals, {
    ..self.format,
    trailing_zeros: true,
  }) +
  "°"
}

///|
/// Whether it reads an angle, not a length.
fn Measures::is_angle(self : Measures) -> Bool {
  self is (Angle(_, _, ..) | Cone(_))
}

///|
/// The sign before a kind's number.
fn Measures::prefix(self : Measures) -> String {
  match self {
    Radial(_, diameter=true) | FlatRadial(_, _, diameter=true) | Cylinder(_) =>
      "Ø"
    Radial(_, diameter=false) | FlatRadial(_, _, diameter=false) | Torus(_) =>
      "R"
    _ => ""
  }
}

///|
/// The pieces of a typed text: its words, and None where the measured number goes; the whole text
/// as one piece where it isn't such a pattern.
fn text_pieces(text : String) -> Array[String?] {
  let pieces : Array[String?] = []
  let words = StringBuilder()
  let chars = text.to_array()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c != '{' && c != '}' {
      words.write_char(c)
      i += 1
    } else if chars.get(i + 1) == Some(c) {
      words.write_char(c)
      i += 2
    } else if c == '{' &&
      chars[i:].to_owned() is [_, 'v', 'a', 'l', 'u', 'e', '}', ..] {
      if !words.is_empty() {
        pieces.push(Some(words.to_string()))
        words.reset()
      }
      pieces.push(None)
      i += 7
    } else {
      return [Some(text)]
    }
  }
  if !words.is_empty() {
    pieces.push(Some(words.to_string()))
  }
  pieces
}

///|
/// What a dimension shows: one line, or its number with a tolerance's two lines stacked after it.
priv enum Shown {
  Plain(String)
  /// Before, upper, lower, after, and whether the two lines end together.
  Stacked(String, String, String, String, together~ : Bool)
}

///|
/// The decimals a tolerance needs so that none is lost, 6 at most.
fn needed_decimals(shown : Double) -> Int32 {
  if !finite(shown) {
    return 0
  }
  let size = shown.abs()
  let tol = 1.0e-9 * fmax(size, 1.0)
  let mut factor = 1.0
  for p in 0..<=6 {
    let x = size * factor
    let down = x.floor()
    let rounded = (if x - down >= 0.5 { down + 1.0 } else { down }) / factor
    if (size - rounded).abs() <= tol {
      return p
    }
    factor *= 10.0
  }
  6
}

///|
/// Two numbers of a tolerance written with as many decimals as each other.
fn tolerance_pair(
  scale : Double,
  upper : Double,
  lower : Double,
  decimals : Int32,
) -> ((String, Double), (String, Double))? {
  guard shown_value(upper, scale, decimals, plain_numbers) is Some(upper) &&
    shown_value(lower, scale, decimals, plain_numbers) is Some(lower) else {
    return None
  }
  Some((upper, lower))
}

///|
fn signed(shown : (String, Double)) -> String {
  if shown.1 == 0.0 {
    "0"
  } else if shown.1 > 0.0 {
    "+" + shown.0
  } else {
    shown.0
  }
}

///|
/// What `d` says when it measures `value` (`resolve_display`).
fn Dimension::shown(
  self : Dimension,
  value : Double,
  style : NumberStyle,
  sign? : String,
) -> Shown {
  let is_angle = self.kind.is_angle()
  let sign = sign.unwrap_or(self.kind.prefix())
  let number = if is_angle {
    style.angle(value)
  } else {
    sign + style.length(value)
  }
  let pieces = self.override_text.map(text_pieces)
  // The pattern with `core` for its number.
  let wrapped = (core : String) => {
    match pieces {
      Some(pieces) => pieces.map(p => p.unwrap_or(core)).join("")
      None => core
    }
  }
  let plain = (core : String) => {
    let text = wrapped(core)
    Plain(if self.role is Auxiliary { "(" + text + ")" } else { text })
  }
  guard self.tolerance is Some(tolerance) &&
    !(pieces is Some(pieces) && !pieces.contains(None)) else {
    return plain(number)
  }
  let scale = if is_angle { PI / 180.0 } else { style.mm }
  let to_shown = if is_angle { 180.0 / PI } else { 1.0 / style.mm }
  let suffix = if is_angle { "°" } else { "" }
  let decimals = (a : Double, b : Double) => {
    let most = imax(
      needed_decimals(a * to_shown),
      needed_decimals(b * to_shown),
    )
    imax(self.decimals, most)
  }
  // The words before and after the one number; None where the pattern has several.
  let around = match pieces {
    None => Some(("", ""))
    Some(pieces) => {
      let at = pieces.search_by(p => p is None).unwrap_or(0)
      if pieces[at + 1:].iter().any(p => p is None) {
        None
      } else {
        let words = (part : ArrayView[String?]) => {
          part.map(p => p.unwrap_or("")).join("")
        }
        Some((words(pieces[:at]), words(pieces[at + 1:])))
      }
    }
  }
  match tolerance {
    Fit(fit) => plain("\{number} \{fit}")
    PlusMinus(plus, minus) => {
      let places = decimals(plus, minus)
      if plus > 0.0 && (plus - minus).abs() <= 1.0e-12 * fmax(plus.abs(), 1.0) {
        guard shown_value(plus, scale, places, plain_numbers)
          is Some((text, size)) else {
          return plain(number)
        }
        return plain(
          "\{number} ±\{if size == 0.0 { "0" } else { text }}\{suffix}",
        )
      }
      guard tolerance_pair(scale, plus, -minus, places) is Some((upper, lower)) else {
        return plain(number)
      }
      let end = (text : String) => {
        if text == "0" {
          text
        } else {
          text + suffix
        }
      }
      let (upper, lower) = (end(signed(upper)), end(signed(lower)))
      match around {
        Some((before, after)) =>
          Stacked(before + number, upper, lower, after, together=false)
        None => plain("\{number} \{upper}/\{lower}")
      }
    }
    Limits(upper, lower) => {
      guard tolerance_pair(scale, upper, lower, decimals(upper, lower))
        is Some((upper, lower)) else {
        return plain(number)
      }
      let (upper, lower) = (upper.0 + suffix, lower.0 + suffix)
      match around {
        Some((before, after)) =>
          Stacked(before + sign, upper, lower, after, together=true)
        None => plain("\{sign}\{upper}/\{sign}\{lower}")
      }
    }
  }
}
