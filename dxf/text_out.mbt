// Ported from crates/io/src/dxf_out/text_encode.rs: how a text is spelled in a DXF file.

///|
/// The groups that hold a text: one line of at most 256 characters is a TEXT, anything else an
/// MTEXT, in chunks of 250 bytes and a shorter end.
priv enum Encoded {
  One(String)
  Many(Array[(Int32, String)])
}

///|
/// A character beyond U+FFFF has no spelling and is refused with its place.
fn encode_text(source : String) -> Encoded raise DxfError {
  let mut lines = false
  let mut length = 0
  for c in source {
    length += 1
    if c.to_int() > 0xffff {
      let hex = c.to_int().to_string(radix=16).to_upper().pad_start(4, '0')
      raise Invalid(
        "character '\{c}' (U+\{hex}) at position \{length} cannot be written as DXF AC1015 text; only characters through U+FFFF are supported",
      )
    }
    if c is ('\n' | '\r') {
      lines = true
    }
  }
  if !lines && length <= 256 {
    return One(spelled(source, false))
  }
  let all = spelled(source, true)
  let groups = []
  let mut from = 0
  while all.length() - from >= 250 {
    groups.push((3, all[from:from + 250].to_owned()))
    from += 250
  }
  groups.push((1, all[from:].to_owned()))
  Many(groups)
}

///|
/// The text in ASCII, as TEXT or MTEXT has it.
fn spelled(source : String, mtext : Bool) -> String {
  let out = StringBuilder()
  let mut after_return = false
  for c in source {
    let second = after_return && c == '\n'
    after_return = c == '\r'
    if mtext && second {
      continue
    }
    match c {
      '\n' | '\r' if mtext => out.write_string("\\P")
      _ if c.is_control() => out.write_char(' ')
      '\\' | '{' | '}' if mtext => {
        out.write_char('\\')
        out.write_char(c)
      }
      '%' if !mtext => out.write_string("%%%")
      '°' if !mtext => out.write_string("%%d")
      _ if c is ('%' | '\\') || !c.is_ascii() => {
        out.write_string("\\U+")
        out.write_string(
          c.to_int().to_string(radix=16).to_upper().pad_start(4, '0'),
        )
      }
      _ => out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// The groups of a text centred on `at`, after what every entity has.
fn Out::text_groups(
  self : Out,
  encoded : Encoded,
  at : Vec2,
  height : Double,
  angle : Double,
) -> Unit raise DxfError {
  match encoded {
    One(value) => {
      self.code(100, "AcDbText")
      self.point(10, at.x, at.y)
      self.len(40, height)
      self.code(1, value)
      self.num(50, angle)
      // Centred on the baseline, at the second point.
      self.int(72, 1)
      self.point(11, at.x, at.y)
      self.code(100, "AcDbText")
      self.int(73, 0)
    }
    Many(groups) => {
      self.code(100, "AcDbMText")
      self.point(10, at.x, at.y)
      self.len(40, height)
      self.num(41, 0.0)
      self.int(71, 8)
      self.int(72, 1)
      for g in groups {
        self.code(g.0, g.1)
      }
      let direction = from_angle(angle * (PI / 180.0))
      self.num(11, direction.x)
      self.num(21, direction.y)
      self.num(31, 0.0)
    }
  }
}

///|
/// Points round a text: 0.8 heights for each character of its longest line, and 5/3 heights from
/// line to line. Where the letters really are depends on the reader's font.
fn sample_text(
  at : Vec2,
  height : Double,
  angle : Double,
  text : String,
  out : Array[Vec2],
) -> Unit {
  let along = from_angle(angle * (PI / 180.0))
  let up = along.perp()
  let lines = text.split("\n").map(l => l.iter().count()).to_array()
  if lines.length() > 1 && lines[lines.length() - 1] == 0 {
    lines.pop() |> ignore
  }
  let longest = lines.fold(init=0, Int32::max)
  let half = 0.4 * height * longest.to_double()
  let below = up.scale(-5.0 / 3.0 * height * (lines.length() - 1).to_double())
  for lift in [below, up.scale(height)] {
    out.push(at + along.scale(-half) + lift)
    out.push(at + along.scale(half) + lift)
  }
}
