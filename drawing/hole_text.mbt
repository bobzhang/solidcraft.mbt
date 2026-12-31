// Ported from `text`, `length` and `degrees` of crates/doc/src/drawing/hole_callout.rs and
// `length_number` of crates/doc/src/display_units.rs: the words of a hole's callout.

///|
/// How a callout is written.
pub(all) struct CalloutStyle {
  /// A unit of length, `mm` or `in`.
  units : String
  decimals : Int32
  /// A language tag, `en` or `de-DE`.
  language : String
  /// `Ø6 THRU (x2)` rather than `2× Ø6 THRU`.
  count_after : Bool
}

///|
const MAX_CALLOUT_DECIMALS : Int32 = 6

///|
fn is_language_tag(tag : String) -> Bool {
  let parts = tag.split("-").to_array()
  let first = parts[0]
  tag.length() >= 2 &&
  tag.length() <= 35 &&
  first.length() >= 2 &&
  first.length() <= 8 &&
  first.iter().all(c => c.is_ascii_alphabetic()) &&
  parts[1:]
  .iter()
  .all(s => {
    s.length() >= 1 &&
    s.length() <= 8 &&
    s.iter().all(c => c.is_ascii_alphabetic() || c.is_ascii_digit())
  })
}

///|
/// The unit's size in millimetres, once the style is known to be usable.
fn CalloutStyle::checked(self : CalloutStyle) -> Double raise DrawingError {
  guard @expr.unit_info(@expr.canonical_unit(self.units)) is Some((Length, mm)) else {
    raise Invalid("unknown length unit `\{self.units}` (such as mm or in)")
  }
  require(
    self.decimals >= 0 && self.decimals <= MAX_CALLOUT_DECIMALS,
    "decimals are 0 to \{MAX_CALLOUT_DECIMALS}",
  )
  require(
    is_language_tag(self.language),
    "the language is not a BCP 47 tag (such as `en` or `de-DE`)",
  )
  mm
}

///|
fn CalloutStyle::primary_language(self : CalloutStyle) -> String {
  self.language.split("-").to_array()[0].to_owned().to_lower()
}

///|
/// A length as a number in a unit: inches with three decimals or a meaningful fourth.
fn length_number(value : Double, units : String, decimals : Int32) -> String {
  let places = if @expr.canonical_unit(units) == "in" {
    let fourth = ((value * 10000.0).round() - (value * 1000.0).round() * 10.0).abs() >=
      0.5
    imax(decimals, if fourth { 4 } else { 3 })
  } else {
    decimals
  }
  fixed(value, places)
}

///|
/// The callout's lines: a thread shorter than its hole first, then the drill, then what the hole
/// begins with.
pub fn HoleCallout::lines(
  self : HoleCallout,
  style : CalloutStyle,
) -> Array[String] raise DrawingError {
  let mm = style.checked()
  let len = (x : Double) => {
    callout_length(x, 1.0 / mm, style.units, style.decimals)
  }
  let (before, after) = if self.count <= 1 {
    ("", "")
  } else if style.count_after {
    ("", " (x\{self.count})")
  } else {
    ("\{self.count}× ", "")
  }
  let word = style.primary_language()
  let extent = match self.depth {
    None => if word == "de" { " DURCH" } else { " THRU" }
    Some(depth) => " ↧ \{len(depth)}"
  }
  let thread = self.thread.map(size => {
    let class = match self.thread_class {
      Some(class) => "-\{class}"
      None => ""
    }
    size + class + (if self.left_hand { "-LH" } else { "" })
  })
  let lines = match (thread, self.thread_depth) {
    (Some(t), Some(depth)) =>
      ["\{before}\{t} ↧ \{len(depth)}", "Ø\{len(self.diameter)}\{extent}"]
    (Some(t), None) => ["\{before}\{t}\{extent}"]
    (None, _) => ["\{before}Ø\{len(self.diameter)}\{extent}"]
  }
  match self.form {
    Straight => ()
    Counterbored(diameter~, depth~) =>
      lines.push("⌴ Ø\{len(diameter)} ↧ \{len(depth)}")
    Countersunk(diameter~, angle~) =>
      lines.push("⌵ Ø\{len(diameter)} × \{callout_degrees(angle)}°")
  }
  lines[0] = lines[0] + after
  lines
}

///|
/// A length as a callout has it: inches with three decimals or a meaningful fourth, and never a 0
/// for a size that is there.
fn callout_length(
  mm : Double,
  scale : Double,
  units : String,
  decimals : Int32,
) -> String raise DrawingError {
  let value = mm * scale
  let shown = (decimals : Int32) => length_number(value, units, decimals)
  let tells = (s : String) => s.iter().any(c => c >= '1' && c <= '9')
  let text = shown(decimals)
  if !(mm > 0.0) || tells(text) {
    return text
  }
  let first = (-@det.log10(value)).ceil()
  if finite(first) && first <= MAX_CALLOUT_DECIMALS.to_double() {
    let first = imax(fmax(first, 0.0).to_int(), decimals)
    for places in [first, imin(first + 1, MAX_CALLOUT_DECIMALS)] {
      let text = shown(places)
      if tells(text) {
        return text
      }
    }
  }
  raise Invalid(
    "a length of the hole is too small to show in \{units} with up to \{MAX_CALLOUT_DECIMALS} decimals",
  )
}

///|
fn callout_degrees(radians : Double) -> String {
  let text = rounded_as_asked(radians * (180.0 / PI), 1.0, 2, {
    ..plain_numbers,
    trailing_zeros: false,
  })
  text.trim_end(chars=".").to_owned()
}
