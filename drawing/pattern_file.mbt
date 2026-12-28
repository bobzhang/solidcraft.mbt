// Ported from crates/io/src/pat.rs and crates/doc/src/drawing/hatch.rs: reading the patterns of a
// PAT file, whose lengths have no unit and whose angles are in degrees.

///|
const MAX_PAT_BYTES : Int32 = 1048576

///|
const MAX_PAT_PATTERNS : Int32 = 1000

///|
const MAX_PAT_LINE_CHARS : Int32 = 80

///|
const MAX_FAMILIES : Int32 = 64

///|
const MAX_CYCLE : Int32 = 6

///|
/// A pattern with its name.
priv struct NamedPattern {
  name : String
  description : String
  families : Array[LineFamily]
}

///|
fn NamedPattern::to_json(self : NamedPattern) -> Json {
  {
    "name": Json::string(self.name),
    "description": Json::string(self.description),
    "families": Json::array(
      self.families.map(f => {
        (
          {
            "angle": number(f.angle),
            "origin": [number(f.origin.x), number(f.origin.y)],
            "delta_x": number(f.delta_x),
            "delta_y": number(f.delta_y),
            "dashes": Json::array(f.dashes.map(d => number(d))),
          } : Json)
      }),
    ),
  }
}

///|
fn pat_bad(line : Int32, why : String) -> DrawingError {
  Invalid("PAT line \{line}: \{why}")
}

///|
fn trim_blank(text : String) -> String {
  text.trim(chars=" \t").to_owned()
}

///|
/// The patterns of a file in their order, their lengths times `scale` in millimetres of paper.
fn read_pat(
  text : String,
  units : PatternUnits,
  scale : Double,
) -> Array[NamedPattern] raise DrawingError {
  if @utf8.encode(text).length() > MAX_PAT_BYTES {
    raise Invalid("PAT import: input exceeds 1 MiB")
  }
  if !(scale > 0.0 && scale < @double.infinity) {
    raise Invalid("PAT import: scale must be positive and finite")
  }
  let unit = match units {
    Millimetres => 1.0
    Inches => 25.4
  }
  let factor = unit * scale
  if !(factor > 0.0 && factor < @double.infinity) {
    raise Invalid(
      "PAT import: units and scale produce an invalid length factor",
    )
  }
  let text = match text.strip_prefix("\u{feff}") {
    Some(rest) => rest.to_owned()
    None => text
  }
  let lines = text.split("\n").map(l => l.to_owned()).to_array()
  // The end of the last line doesn't start another.
  if lines.last() is Some("") {
    ignore(lines.pop())
  }
  let whole = text.has_suffix("\n")
  let patterns = []
  let mut current : (NamedPattern, Int32)? = None
  let mut final_blank = false
  let finish = () => {
    if current is Some((pattern, line)) {
      pattern.check() catch {
        e => raise pat_bad(line, "hatch pattern: \{e.message()}")
      }
      patterns.push(pattern)
      current = None
    }
  }
  for i, raw in lines {
    let at = i + 1
    let ended = whole || i + 1 < lines.length()
    let line = match raw.strip_suffix("\r") {
      Some(rest) if ended => rest.to_owned()
      _ => raw
    }
    let chars = line.to_array()
    if chars.length() > MAX_PAT_LINE_CHARS {
      raise pat_bad(at, "physical line exceeds 80 characters")
    }
    if chars.contains('\u{feff}') {
      raise pat_bad(at, "a BOM is only allowed once at the start of the file")
    }
    if chars.iter().any(c => c.is_control() && c != '\t') {
      raise pat_bad(at, "control character or bare CR in physical line")
    }
    if trim_blank(line) == "" {
      final_blank = true
      continue
    }
    let content = match line.find(";") {
      Some(k) => trim_blank(line[:k].to_owned())
      None => trim_blank(line)
    }
    if content == "" {
      continue
    }
    final_blank = false
    if content.strip_prefix("*") is Some(header) {
      finish()
      if patterns.length() >= MAX_PAT_PATTERNS {
        raise pat_bad(at, "more than 1000 patterns")
      }
      let header = header.to_owned()
      let (name, description) = match header.find(",") {
        Some(k) => (header[:k].to_owned(), header[k + 1:].to_owned())
        None => (header, "")
      }
      current = Some(
        (
          {
            name: trim_blank(name),
            description: trim_blank(description),
            families: [],
          },
          at,
        ),
      )
      continue
    }
    guard current is Some((pattern, _)) else {
      raise pat_bad(at, "family appears before a pattern header")
    }
    if pattern.families.length() >= MAX_FAMILIES {
      raise pat_bad(at, "more than 64 families in one pattern")
    }
    pattern.families.push(read_pat_family(content, at, factor))
  }
  finish()
  if patterns.is_empty() {
    raise pat_bad(1, "no pattern definitions")
  }
  if !final_blank {
    raise pat_bad(
      lines.length() + 1,
      "missing final blank line after the last family",
    )
  }
  patterns
}

///|
fn NamedPattern::check(self : NamedPattern) -> Unit raise DrawingError {
  require(
    !self.families.is_empty() && self.families.length() <= MAX_FAMILIES,
    "a pattern needs 1 to 64 families",
  )
  let name = self.name.to_array()
  require(
    !name.is_empty() && name.length() <= 31,
    "name must have 1 to 31 ASCII characters",
  )
  let plain = (c : Char) => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9')
  require(
    plain(name[0]) && name.all(c => plain(c) || c is ('_' | '-' | '$')),
    "name must start with an ASCII letter or digit and contain only ASCII letters, digits, _, - or $",
  )
  let words = self.description.to_array()
  require(words.length() <= 80, "description exceeds 80 characters")
  require(
    !words.iter().any(c => c.is_control()),
    "description contains a control character",
  )
}

///|
fn read_pat_family(
  line : String,
  at : Int32,
  factor : Double,
) -> LineFamily raise DrawingError {
  let fields = line.split(",").map(f => f.to_owned()).to_array()
  let next = (i : Int32, name : String) => {
    guard fields.get(i) is Some(field) else {
      raise pat_bad(at, "missing \{name} field")
    }
    pat_number(field, at, name)
  }
  let long = (i : Int32, name : String) => {
    let value = next(i, name)
    let made = value * factor
    if made.is_inf() || made.is_nan() {
      raise pat_bad(at, "\{name} is not finite after unit/scale conversion")
    }
    if value != 0.0 && made == 0.0 {
      raise pat_bad(
        at,
        "\{name} underflows to zero after unit/scale conversion",
      )
    }
    made
  }
  let degrees = next(0, "angle")
  let angle = degrees * (PI / 180.0)
  if degrees != 0.0 && angle == 0.0 {
    raise pat_bad(at, "angle underflows to zero radians")
  }
  let x = long(1, "origin x")
  let y = long(2, "origin y")
  let delta_x = long(3, "delta x")
  let delta_y = long(4, "delta y")
  let dashes = []
  for i in 5..<fields.length() {
    if dashes.length() >= MAX_CYCLE {
      raise pat_bad(at, "more than 6 dash entries")
    }
    dashes.push(long(i, "dash"))
  }
  let family = { angle, origin: vec2(x, y), delta_x, delta_y, dashes, }
  family.check() catch {
    e => raise pat_bad(at, "hatch pattern: \{e.message()}")
  }
  family
}

///|
/// What a family of lines must be to be drawn (`LineFamily::validate` of
/// solidcore/crates/cad-values/src/profile/line_family.rs).
fn LineFamily::check(self : LineFamily) -> Unit raise DrawingError {
  let length = (v : Double) => v.abs() <= 1.0e5
  require(self.dashes.length() <= MAX_CYCLE, "more than 6 dash entries")
  require(
    self.angle.abs() <= 1.0e6,
    "angle must be finite and within +/-1000000 radians",
  )
  require(
    length(self.origin.x) && length(self.origin.y),
    "origin must be finite and within +/-100000 mm",
  )
  require(
    length(self.delta_x) && length(self.delta_y),
    "deltas must be finite and within +/-100000 mm",
  )
  require(self.delta_y != 0.0, "perpendicular spacing must be nonzero")
  require(
    self.dashes.all(length),
    "dash lengths must be finite and within +/-100000 mm",
  )
  require(
    self.dashes.is_empty() || self.dashes.any(d => d != 0.0),
    "a nonempty dash sequence must have a positive finite period",
  )
}

///|
fn pat_number(
  field : String,
  at : Int32,
  name : String,
) -> Double raise DrawingError {
  let token = trim_blank(field)
  let chars = token.to_array()
  if chars.is_empty() || chars.iter().any(c => c > '\u{7f}') {
    raise pat_bad(at, "\{name} needs an ASCII number")
  }
  // Digits, a sign, a point and an exponent alone.
  let plain = chars
    .iter()
    .all(c => c is ('0'..<='9' | '+' | '-' | '.' | 'e' | 'E'))
  let unsigned = token.strip_prefix("+").unwrap_or(token[:]).to_owned()
  let value : Double? = if plain && !unsigned.has_prefix("+") {
    Some(@string.parse_double(unsigned)) catch {
      e => {
        // A number too large is no wrong one.
        if e.to_string().contains("range") {
          raise pat_bad(at, "\{name} must be finite")
        }
        None
      }
    }
  } else {
    None
  }
  guard value is Some(value) else {
    raise pat_bad(at, "invalid \{name} number")
  }
  if value.is_inf() || value.is_nan() {
    raise pat_bad(at, "\{name} must be finite")
  }
  if value == 0.0 {
    for c in chars {
      if c is ('e' | 'E') {
        break
      }
      if c is ('1'..<='9') {
        raise pat_bad(at, "\{name} number underflows to zero")
      }
    }
  }
  value
}
