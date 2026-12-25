// Ported from crates/sketch/src/paper_text.rs, the layout rule of crates/sketch/src/text.rs and
// crates/geom/src/paper/text.rs: text on paper as runs of placed glyphs in the drawing fonts. Not
// here: scripts written right to left or shaped, and fonts other than the two built-in ones.

///|
/// The most characters of a text on paper.
const MAX_PAPER_TEXT_CHARS : Int32 = 4096

///|
/// The most glyphs, and the most bytes of text, in one run.
const MAX_RUN : Int32 = 4000

///|
/// The symbols set in the symbol font when the text's own font lacks them.
let drawing_symbols : ReadOnlyArray[Char] = ['↧', '⌴', '⌵']

///|
/// The fonts a sheet's texts are set in.
pub struct Lettering {
  own : @fonts.Font
  /// For the depth, counterbore and countersink symbols.
  symbols : @fonts.Font
}

///|
/// The drawing fonts from their files: Liberation Sans and the drawing symbols.
pub fn Lettering::parse(
  own : Bytes,
  symbols : Bytes,
) -> Lettering raise DrawingError {
  let font = (bytes : Bytes) => {
    @fonts.Font::parse(bytes) catch {
      BadFont(why) => raise Invalid("font: \{why}")
    }
  }
  { own: font(own), symbols: font(symbols), }
}

///|
/// How a line stands to its anchor.
#derive(Eq, @debug.Debug)
pub(all) enum TextAlign {
  Left
  Center
  Right
}

///|
/// Where a line of `width` starts from its anchor.
fn TextAlign::start(self : TextAlign, width : Double) -> Double {
  match self {
    Left => 0.0
    Center => -width / 2.0
    Right => -width
  }
}

///|
/// A glyph on its run's baseline, in millimetres, with its outline in font units.
#derive(Eq, @debug.Debug)
pub(all) struct PlacedGlyph {
  /// Its number in the run's font.
  id : Int32
  x : Double
  advance : Double
  outline : Array[Array[Seg2]]
}

///|
/// One run of text in one font, laid out from left to right.
#derive(Eq, @debug.Debug)
pub(all) struct TextRun {
  text : String
  /// Set in the font of the symbols, and not in the text's own.
  symbols : Bool
  units_per_em : Int32
  /// Millimetres to the font unit.
  scale : Double
  /// Where the baseline starts on the sheet.
  origin : Vec2
  /// The baseline's direction, in radians anticlockwise from +x.
  angle : Double
  glyphs : Array[PlacedGlyph]
}

///|
/// How far along its baseline its glyphs reach.
fn TextRun::reach(self : TextRun) -> Double {
  self.glyphs.iter().fold(init=0.0, (reach, g) => fmax(reach, g.x + g.advance))
}

///|
/// Where a point of a glyph's outline, in font units, lands on the sheet.
fn TextRun::placement(self : TextRun, g : PlacedGlyph) -> (Vec2) -> Vec2 {
  let turn = from_angle(self.angle)
  p => {
    let along = p.x * self.scale + g.x
    let up = p.y * self.scale
    self.origin +
    vec2(along * turn.x - up * turn.y, along * turn.y + up * turn.x)
  }
}

///|
/// The glyphs' outlines on the sheet, closed loops filled where they wind round at all.
pub fn TextRun::outlines(self : TextRun) -> Array[Array[Seg2]] {
  let out = []
  for g in self.glyphs {
    let place = self.placement(g)
    for l in g.outline {
      out.push(
        l.map(seg => {
          match seg {
            Line(a~, b~) => Seg2::Line(a=place(a), b=place(b))
            Conic(a~, apex~, b~, w~) =>
              Conic(a=place(a), apex=place(apex), b=place(b), w~)
            // A TrueType outline has no other pieces.
            other => other
          }
        }),
      )
    }
  }
  out
}

///|
/// A text measured for paper: its lines with their widths, and what they are set with.
pub struct PaperLines {
  lines : Array[(String, Double)]
  /// The distance between two baselines.
  pitch : Double
  /// Each run with its line's start, along and down from the first line's.
  priv runs : Array[(Double, Double, TextRun)]
}

///|
/// The runs with the first line's baseline starting at `at`, upright.
fn PaperLines::set(self : PaperLines, at : Vec2) -> Array[TextRun] {
  self.runs.map(placed => {
    let (along, down, run) = placed
    { ..run, origin: at + vec2(along, -down), }
  })
}

///|
/// The widest line.
fn PaperLines::widest(self : PaperLines) -> Double {
  self.lines.iter().fold(init=0.0, (w, line) => fmax(w, line.1))
}

///|
/// Whether a character is set from right to left, or steers the direction of others.
fn is_right_to_left(c : Int32) -> Bool {
  (c >= 0x0590 && c <= 0x08FF) ||
  (c >= 0xFB1D && c <= 0xFDFF) ||
  (c >= 0xFE70 && c <= 0xFEFE) ||
  (c >= 0x10800 && c <= 0x10FFF) ||
  (c >= 0x1E800 && c <= 0x1EFFF) ||
  c == 0x200F ||
  (c >= 0x202A && c <= 0x202E) ||
  (c >= 0x2066 && c <= 0x2069)
}

///|
/// The scripts whose letters a font shapes by rules of its own (`complex_script_group`).
let complex_scripts : ReadOnlyArray[(Int32, Int32)] = [
  (0x0900, 0x109F),
  (0x1780, 0x17FF),
  (0x1900, 0x1C7F),
  (0x1CD0, 0x1CFF),
  (0xA880, 0xA8FF),
  (0xA980, 0xAAFF),
  (0xABC0, 0xABFF),
  (0x11000, 0x11FFF),
]

///|
/// A character as a message names it.
fn quoted(c : Char) -> String {
  "'\{c}'"
}

///|
/// Which font sets a character: 0 the text's own, 1 that of the symbols.
fn Lettering::font_of(self : Lettering, c : Char) -> Int32? {
  if self.own.glyph(c) is Some(_) {
    Some(0)
  } else if drawing_symbols.contains(c) && self.symbols.glyph(c) is Some(_) {
    Some(1)
  } else {
    None
  }
}

///|
fn Lettering::check_text(
  self : Lettering,
  text : String,
) -> Unit raise DrawingError {
  let mut count = 0
  let missing = []
  for c in text {
    count += 1
    let code = c.to_int()
    if is_right_to_left(code) {
      raise NotYet(
        "text with \{quoted(c)}: scripts written from right to left aren't set",
      )
    }
    if complex_scripts.iter().any(range => code >= range.0 && code <= range.1) {
      raise NotYet("text with \{quoted(c)}: its script isn't set")
    }
    if c != '\n' && self.font_of(c) is None && !missing.contains(c) {
      missing.push(c)
    }
  }
  require(
    count <= MAX_PAPER_TEXT_CHARS,
    "a text on paper is at most \{MAX_PAPER_TEXT_CHARS} characters",
  )
  if !missing.is_empty() {
    raise NotYet(
      "text with \{missing.map(quoted).join(", ")}, which the drawing fonts lack",
    )
  }
}

///|
/// One line laid out at `k` millimetres to the text font's unit: its runs from 0 and its width.
fn Lettering::lay(
  self : Lettering,
  line : String,
  k : Double,
) -> (Array[TextRun], Double) raise DrawingError {
  let runs : Array[TextRun] = []
  // The pen, and where it was when the font last changed.
  let mut pen = 0.0
  let mut start = 0.0
  let mut along = 0.0
  let mut in_font = -1
  let mut bytes = 0
  let mut text = StringBuilder()
  let mut glyphs : Array[PlacedGlyph] = []
  let fonts = [self.own, self.symbols]
  // Every font takes the same em size.
  let scale = (font : Int32) => {
    if font == 0 {
      k
    } else {
      k *
      self.own.units_per_em.to_double() /
      self.symbols.units_per_em.to_double()
    }
  }
  let finish = () => {
    if !glyphs.is_empty() {
      runs.push({
        text: text.to_string(),
        symbols: in_font == 1,
        units_per_em: fonts[in_font].units_per_em,
        scale: scale(in_font),
        origin: vec2(0.0, 0.0),
        angle: 0.0,
        glyphs,
      })
    }
    glyphs = []
    text = StringBuilder()
    bytes = 0
  }
  for c in line {
    guard self.font_of(c) is Some(own) else { continue }
    let size = @utf8.encode([c]).length()
    if own != in_font {
      finish()
      in_font = own
      start = pen
      along = 0.0
    } else if glyphs.length() >= MAX_RUN || bytes + size > MAX_RUN {
      finish()
    }
    let font = fonts[own]
    guard font.glyph(c) is Some(id) else { continue }
    let advance = font.advance(id).to_double() * scale(own)
    let outline = font.outline(id) catch {
      BadFont(why) => raise Invalid("font: \{why}")
    }
    glyphs.push({ id, x: start + along, advance, outline, })
    pen = start + along + advance
    along += advance
    text.write_char(c)
    bytes += size
  }
  finish()
  (runs, pen)
}

///|
/// `text` measured with capitals `cap` millimetres high: broken at its line breaks, and with
/// `wrap` between words too, each line holding as many of its words as fit. A word is never cut.
pub fn Lettering::lines(
  self : Lettering,
  text : String,
  cap : Double,
  wrap : Double?,
  align : TextAlign,
) -> PaperLines raise DrawingError {
  require(
    finite(cap) && cap > 1.0e-6 && cap < 1.0e6,
    "text height must be positive",
  )
  self.check_text(text)
  let k = cap / self.own.cap_height
  let own = (self.own.ascender - self.own.descender + self.own.line_gap).to_double()
  let pitch = if own > 0.0 { own * k } else { cap * 1.5 }
  let laid : Array[(String, (Array[TextRun], Double))] = []
  for paragraph in text.split("\n") {
    guard wrap is Some(wrap) else {
      let line = paragraph.to_owned()
      laid.push((line, self.lay(line, k)))
      continue
    }
    let mut line : (String, (Array[TextRun], Double))? = None
    for word in paragraph.split(" ") {
      if word.is_empty() {
        continue
      }
      let word = word.to_owned()
      line = match line {
        None => Some((word, self.lay(word, k)))
        Some(before) => {
          let longer = "\{before.0} \{word}"
          let wider = self.lay(longer, k)
          if wider.1 <= wrap {
            Some((longer, wider))
          } else {
            laid.push(before)
            Some((word, self.lay(word, k)))
          }
        }
      }
    }
    laid.push(line.unwrap_or(("", ([], 0.0))))
  }
  let runs = []
  for row, line in laid {
    let (made, width) = line.1
    for run in made {
      runs.push((align.start(width), row.to_double() * pitch, run))
    }
  }
  { lines: laid.map(line => (line.0, line.1.1)), pitch, runs, }
}

///|
/// A text set once and measured, upright from the sheet's origin, for a layout to place.
priv struct SetText {
  runs : Array[TextRun]
  /// Half its size.
  half : Vec2
}

///|
/// `text` with its capitals `cap` high, in a box that starts at 0 along the baseline.
fn Lettering::text(
  self : Lettering,
  text : String,
  cap : Double,
  wrap? : Double,
  align~ : TextAlign = Left,
) -> SetText raise DrawingError {
  let runs = self.lines(text, cap, wrap, align).set(vec2(0.0, 0.0))
  if runs.is_empty() {
    return { runs, half: vec2(0.0, cap * 0.5), }
  }
  let start = runs.iter().fold(init=0.0, (v, run) => fmin(v, run.origin.x))
  let end = runs
    .iter()
    .fold(init=0.0, (v, run) => fmax(v, run.origin.x + run.reach()))
  let below = runs.iter().fold(init=0.0, (v, run) => fmax(v, -run.origin.y))
  {
    runs: runs.map(run => {
      ..run,
      origin: vec2(run.origin.x - start, run.origin.y),
    }),
    half: vec2(end - start, cap + below).scale(0.5),
  }
}

///|
/// The text centred on `centre` and running along `dir`.
fn SetText::placed(
  self : SetText,
  cap : Double,
  centre : Vec2,
  dir : Vec2,
) -> Array[Item] {
  let up = dir.perp()
  let start = centre - dir.scale(self.half.x) + up.scale(self.half.y - cap)
  self.runs.map(run => {
    Text({
      ..run,
      origin: start + dir.scale(run.origin.x) + up.scale(run.origin.y),
      angle: dir.angle(),
    })
  })
}
