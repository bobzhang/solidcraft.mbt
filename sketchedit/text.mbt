// The outlines of a text, from `lay_text_with_missing_in` of `crates/sketch/src/text.rs`, for
// a font of lines and parabolas and for scripts whose letters stand one after the other.

///|
/// Where the lines of a text sit against its place.
pub(all) enum Align {
  Left
  Center
  Right
}

///|
/// Most characters in one text.
const MOST_LETTERS : Int32 = 1000

///|
/// The words as a sketch keeps them: every kind of line break is `\n`, and the characters that
/// print nothing and that no font has are left out.
pub fn clean_text(text : String) -> String {
  let out = StringBuilder()
  let mut after_return = false
  for ch in text {
    match ch {
      '\n' if after_return => ()
      '\r' | '\n' | '\u{85}' | '\u{0b}' | '\u{0c}' | '\u{2028}' | '\u{2029}' =>
        out.write_char('\n')
      '\u{feff}' | '\u{2060}' | '\u{fe00}'..<='\u{fe0f}' => ()
      _ => out.write_char(ch)
    }
    after_return = ch == '\r'
  }
  out.to_string()
}

///|
/// Whether letters of this kind join, turn or run from right to left.
fn needs_shaping(ch : Char) -> Bool {
  match ch.to_int() {
    0x0590..<=0x10ff
    | 0x1700..<=0x18af
    | 0x1900..<=0x1cff
    | 0xa800..<=0xabff
    | 0xfb1d..<=0xfdff
    | 0xfe70..<=0xfeff => true
    n => n > 0xffff
  }
}

///|
/// What `text` leaves on the sketch in letters whose capitals are `height` high, its first
/// line on `at` and turned by `angle`, and the characters the font lacks, drawn as `?`.
pub fn text_traces(
  font : @fonts.Font,
  text : String,
  at : @values.Vec2,
  height : Double,
  angle : Double,
  align : Align,
) -> (Array[Trace], Array[Char]) raise {
  guard height > 1.0e-6 && height < 1.0e6 else {
    raise Refused("The letters need a height.")
  }
  let letters = text.iter().collect()
  if letters.length() > MOST_LETTERS {
    raise Refused("That is more than \{MOST_LETTERS} characters.")
  }
  if letters.any(needs_shaping) {
    raise Refused("This port can't set that script yet.")
  }
  let k = height / font.cap_height
  let own = (font.ascender - font.descender + font.line_gap).to_double() * k
  let pitch = if own > 0.0 { own } else { height * 1.5 }
  let (sin, cos) = (@det.sin(angle), @det.cos(angle))
  let dir = @values.vec2(cos, sin)
  let up = @values.vec2(-sin, cos)
  let traces = []
  let missing = []
  let instead = font.glyph('?')
  for row, line in text.split("\n").collect() {
    let glyphs = []
    let mut pen = 0.0
    let mut width = 0.0
    for ch in line {
      let glyph = match font.glyph(ch) {
        Some(g) if g != 0 => Some(g)
        found => {
          if !missing.contains(ch) {
            missing.push(ch)
          }
          if found is Some(_) {
            found
          } else {
            instead
          }
        }
      }
      guard glyph is Some(glyph) else { continue }
      let advance = font.advance(glyph).to_double() * k
      glyphs.push((glyph, pen))
      width = pen + advance
      pen += advance
    }
    let start = match align {
      Left => 0.0
      Center => -width / 2.0
      Right => -width
    }
    let below = -(row.to_double() * pitch)
    for one in glyphs {
      let (glyph, x) = one
      let origin = at + dir.scale(start + x) + up.scale(below)
      let map = (p : @values.Vec2) => {
        origin + dir.scale(p.x * k) + up.scale(p.y * k)
      }
      let straight = (a : @values.Vec2, b : @values.Vec2) => {
        if (a - b).len() > 1.0e-9 {
          traces.push(Trace::Straight(a, b))
        }
      }
      for piece in font.outline(glyph).flatten() {
        match piece {
          Line(a~, b~) => straight(map(a), map(b))
          Conic(a~, apex~, b~, ..) => {
            let (a, apex, b) = (map(a), map(apex), map(b))
            let chord = b - a
            let off = chord.cross(apex - a).abs() / chord.len()
            if chord.len() < 1.0e-9 || off < 1.0e-6 {
              straight(a, b)
            } else {
              traces.push(Trace::Parabola(a, apex, b))
            }
          }
          _ =>
            raise Refused("This port can't draw the letters of that font yet.")
        }
      }
    }
  }
  (traces, missing)
}
