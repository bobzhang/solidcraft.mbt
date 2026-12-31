// Ported from crates/doc/src/drawing/hardware_callout.rs, `HardwareKind` of
// crates/doc/src/hardware_catalog.rs and `hardware_row` of crates/doc/src/drawing/table.rs:
// what a drawing says of press-in hardware, in a note and in a parts list.

///|
/// A kind of press-in hardware.
#derive(Eq, Compare, Debug)
pub(all) enum HardwareKind {
  Nut
  FlushNut
  Stud
  Standoff
}

///|
/// The kind a design names so.
pub fn HardwareKind::parse(name : String) -> HardwareKind? {
  match name {
    "nut" => Some(Nut)
    "flush_nut" => Some(FlushNut)
    "stud" => Some(Stud)
    "standoff" => Some(Standoff)
    _ => None
  }
}

///|
/// Whether it comes in lengths.
fn HardwareKind::has_length(self : HardwareKind) -> Bool {
  self is (Stud | Standoff)
}

///|
/// Hardware pressed into a sheet, or bought for a list: how many alike.
#derive(Eq, Debug)
pub(all) struct Hardware {
  kind : HardwareKind
  /// The thread as written, `M5`.
  thread : String
  /// A stud's or standoff's length in millimetres.
  length : Double?
  /// The id of the part, `nut.m5`.
  part : String
  count : Int64
}

///|
/// The callout's one line: `4× FLUSH NUT M5`, `2× STUD M4 × 10`. A length in whole millimetres has
/// no decimals.
pub fn Hardware::text(
  self : Hardware,
  style : CalloutStyle,
) -> String raise DrawingError {
  let scale = 1.0 / style.checked()
  let (before, after) = if self.count <= 1L {
    ("", "")
  } else if style.count_after {
    ("", " (x\{self.count})")
  } else {
    ("\{self.count}× ", "")
  }
  let length = match self.length {
    Some(mm) if self.kind.has_length() => {
      let whole = style.units == "mm" && (mm - mm.round()).abs() < 1.0e-9
      let decimals = if whole { 0 } else { style.decimals }
      " × \{length_number(mm * scale, style.units, decimals)}"
    }
    _ => ""
  }
  let name = match (style.primary_language(), self.kind) {
    ("de", Nut) => "EINPRESSMUTTER"
    ("de", FlushNut) => "BÜNDIGE EINPRESSMUTTER"
    ("de", Stud) => "EINPRESSBOLZEN"
    ("de", Standoff) => "EINPRESS-DISTANZBOLZEN"
    (_, Nut) => "NUT"
    (_, FlushNut) => "FLUSH NUT"
    (_, Stud) => "STUD"
    (_, Standoff) => "STANDOFF"
  }
  "\{before}\{name} \{self.thread}\{length}\{after}"
}

///|
/// Its row in a parts list. The key stays the same while the part and its length do, so a row's own
/// texts stay with it.
fn Hardware::row(self : Hardware) -> TableRow {
  let name = match self.kind {
    Nut => "Self-clinching nut"
    FlushNut => "Flush nut"
    Stud => "Stud"
    Standoff => "Standoff"
  }
  let (description, key) = match self.length {
    Some(mm) if self.kind.has_length() => {
      let mm = plain((mm * 1000.0).round() / 1000.0)
      ("\{self.thread} × \{mm} mm", "hardware:\{self.part}:\{mm}")
    }
    _ => (self.thread, "hardware:\{self.part}")
  }
  let count = self.count.to_string()
  {
    key,
    assembly: false,
    purchased: true,
    fields: {
      "name": "\{name} \{self.thread}",
      "description": description,
      "part_number": self.part,
      "quantity": count,
      "count": count,
      "ballooned": "0",
    },
  }
}

///|
/// What a list counts.
fn Hardware::counted(h : @bom.HardwareCount) -> Hardware raise DrawingError {
  guard HardwareKind::parse(h.kind) is Some(kind) else {
    raise Invalid("`\{h.kind}` is no press-in hardware")
  }
  { kind, thread: h.thread, length: h.length, part: h.part, count: h.count, }
}
