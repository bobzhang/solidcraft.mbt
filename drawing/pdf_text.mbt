// Ported from crates/io/src/paper/pdf/text.rs: a sheet PDF's text as real text, so that a viewer
// selects and searches it. Each run is set in a Type 3 font made of the glyph outlines the scene
// holds, 1000 units to the em, one matrix to the glyph. Not here: what the drawing fonts don't need,
// that is clusters of several glyphs, text from right to left, and fonts a PDF may not carry.

///|
/// The most codes a simple font has: 1 to 255.
const MAX_PDF_CODES : Int32 = 255

///|
/// Glyph space is 1000 units to the em.
const PDF_EM : Double = 1000.0

///|
/// The most `bfchar` entries one block of a CMap holds.
const BFCHAR_BLOCK : Int32 = 100

///|
/// One code of a font: a glyph and the character it stands for.
priv struct PdfCode {
  advance : Double
  char : Char
  /// The glyph's procedure, filled.
  proc : String
}

///|
/// One PDF font: up to 255 codes of one of the drawing fonts.
priv struct PdfFont {
  codes : Array[PdfCode]
}

///|
/// The fonts of one document, filled as its runs are set.
priv struct TextBook {
  fonts : Array[PdfFont]
  /// A glyph of the symbol font or the other and its character: its PDF font and code.
  codes : Map[(Bool, Int32, Char), (Int32, Int32)]
  /// The PDF font that the drawing fonts are filling, the symbols' second.
  open : FixedArray[Int32?]
}

///|
fn TextBook::new() -> TextBook {
  { fonts: [], codes: Map([]), open: [None, None], }
}

///|
/// Numbers with up to six decimals, a blank between them. One halfway between two goes to the even
/// one, as Rust writes it.
fn pdf_numbers(numbers : Array[Double]) -> String raise DrawingError {
  let out = StringBuilder()
  for i, x in numbers {
    if i > 0 {
      out.write_char(' ')
    }
    let n = steps(1.0e6, x)
    let half = (x * 1.0e6).abs()
    let n = if half - half.floor() == 0.5 && n % 2L != 0L {
      if n < 0L {
        n + 1L
      } else {
        n - 1L
      }
    } else {
      n
    }
    put_number(out, n)
  }
  out.to_string()
}

///|
/// The operators that set a run; the fonts they use are added to `used`.
fn TextBook::set(
  self : TextBook,
  run : TextRun,
  used : Array[Int32],
) -> String raise DrawingError {
  let out = StringBuilder()
  out.write_string("BT\n")
  let em = run.units_per_em.to_double()
  let mut current = -1
  let chars = run.text.iter().to_array()
  require(
    chars.length() == run.glyphs.length(),
    "the sheet PDF: a run has not one glyph to the character",
  )
  for i, g in run.glyphs {
    let key = (run.symbols, g.id, chars[i])
    let (font, code) = match self.codes.get(key) {
      Some(found) => found
      None => {
        let k = PDF_EM / em
        let advance = g.advance / run.scale * k
        let made = self.add(run.symbols, {
          advance,
          char: chars[i],
          proc: glyph_proc(g.outline, advance, k),
        })
        self.codes[key] = made
        made
      }
    }
    if font != current {
      out.write_string("/TF\{font} 1 Tf\n")
      if !used.contains(font) {
        used.push(font)
      }
      current = font
    }
    // The glyph's matrix, read off the run's own placement of its points.
    let place = run.placement(g)
    let at = place(vec2(0.0, 0.0))
    let right = place(vec2(em, 0.0)) - at
    let up = place(vec2(0.0, em)) - at
    out.write_string(
      "\{pdf_numbers([right.x, right.y, up.x, up.y, at.x, at.y])} Tm <\{hex_byte(code)}> Tj\n",
    )
  }
  out.write_string("ET\n")
  out.to_string()
}

///|
/// A code in the PDF font being filled, or a new one when that is full.
fn TextBook::add(
  self : TextBook,
  symbols : Bool,
  code : PdfCode,
) -> (Int32, Int32) {
  let which = if symbols { 1 } else { 0 }
  let at = match self.open[which] {
    Some(at) if self.fonts[at].codes.length() < MAX_PDF_CODES => at
    _ => {
      self.fonts.push({ codes: [], })
      let at = self.fonts.length() - 1
      self.open[which] = Some(at)
      at
    }
  }
  self.fonts[at].codes.push(code)
  (at, self.fonts[at].codes.length())
}

///|
/// Which number of the book's own objects, from 0, each font's dictionary has; the objects of a font
/// follow it: its `ToUnicode`, then its glyphs.
fn TextBook::places(self : TextBook) -> Array[Int32] {
  let mut next = 0
  self.fonts.map(font => {
    let at = next
    next += 2 + font.codes.length()
    at
  })
}

///|
/// Every object of the fonts in order, `first` being the number of the first.
fn TextBook::objects(
  self : TextBook,
  first : Int32,
) -> Array[String] raise DrawingError {
  let stream = (body : String) => {
    "<<\n  /Length \{@utf8.encode(body).length()}\n>>\nstream\n\{body}\nendstream"
  }
  let out = []
  for font in self.fonts {
    let own = first + out.length()
    let count = font.codes.length()
    let procs = Array::makei(count, i => "/g\{i + 1} \{own + 2 + i} 0 R").join(
      " ",
    )
    let names = Array::makei(count, i => "/g\{i + 1}").join(" ")
    let widths = StringBuilder()
    for i, code in font.codes {
      if i > 0 {
        widths.write_char(' ')
      }
      put_number(widths, steps(100.0, code.advance) * 10_000L)
    }
    out.push(
      "<<\n  /Type /Font\n  /Subtype /Type3\n  /FontBBox [-1000 -1000 2000 2000]\n  /FontMatrix [0.001 0 0 0.001 0 0]\n  /CharProcs << \{procs} >>\n  /Encoding << /Type /Encoding /Differences [1 \{names}] >>\n  /FirstChar 1\n  /LastChar \{count}\n  /Widths [\{widths.to_string()}]\n  /ToUnicode \{own + 1} 0 R\n>>",
    )
    out.push(stream(to_unicode(font)))
    for code in font.codes {
      out.push(stream(code.proc))
    }
  }
  out
}

///|
fn hex_byte(n : Int32) -> String {
  let digits = "0123456789ABCDEF"
  "\{digits[(n >> 4) & 15].unsafe_to_char()}\{digits[n & 15].unsafe_to_char()}"
}

///|
/// The font's `ToUnicode` CMap: each code to its character.
fn to_unicode(font : PdfFont) -> String {
  let out = StringBuilder()
  out.write_string(
    "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n1 begincodespacerange\n<00> <FF>\nendcodespacerange\n",
  )
  for from = 0; from < font.codes.length(); from = from + BFCHAR_BLOCK {
    let to = (from + BFCHAR_BLOCK).min(font.codes.length())
    out.write_string("\{to - from} beginbfchar\n")
    for i in from..<to {
      let text = pdf_text(font.codes[i].char.to_string()).replace(
        old="<FEFF",
        new="<",
      )
      out.write_string("<\{hex_byte(i + 1)}> \{text}\n")
    }
    out.write_string("endbfchar\n")
  }
  out.write_string(
    "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n",
  )
  out.to_string()
}

///|
/// A glyph's procedure: its advance and box, then its outline filled where it winds round at all, in
/// 1000 units to the em (`k` to the font's unit).
fn glyph_proc(
  outline : Array[Array[Seg2]],
  advance : Double,
  k : Double,
) -> String raise DrawingError {
  let body = StringBuilder()
  let mut lo = vec2(@double.infinity, @double.infinity)
  let mut hi = vec2(@double.neg_infinity, @double.neg_infinity)
  let put = (points : Array[Vec2], how : String) => {
    let numbers = []
    for p in points {
      let p = p.scale(k)
      lo = vec2(fmin(lo.x, p.x), fmin(lo.y, p.y))
      hi = vec2(fmax(hi.x, p.x), fmax(hi.y, p.y))
      numbers.push(p.x)
      numbers.push(p.y)
    }
    body.write_string("\{pdf_numbers(numbers)} \{how}\n")
  }
  for l in outline {
    guard l.get(0) is Some(first) else { continue }
    put([@geom.seg_start(first)], "m")
    for seg in l {
      match seg {
        // A parabola is the cubic with its control points two thirds of the way to its own.
        Conic(a~, apex~, b~, ..) =>
          put(
            [
              a + (apex - a).scale(2.0 / 3.0),
              b + (apex - b).scale(2.0 / 3.0),
              b,
            ],
            "c",
          )
        // A TrueType outline has no other pieces than lines besides.
        _ => put([@geom.seg_end(seg)], "l")
      }
    }
    body.write_string("h\n")
  }
  let bounds = if lo.x <= hi.x {
    [lo.x.floor(), lo.y.floor(), hi.x.ceil(), hi.y.ceil()]
  } else {
    [0.0, 0.0, 0.0, 0.0]
  }
  let head = "\{pdf_numbers([advance, 0.0, ..bounds])} d1\n"
  let body = body.to_string()
  if body.is_empty() {
    head
  } else {
    "\{head}\{body}f\n"
  }
}
