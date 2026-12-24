// What the texts of a sketch come to with the design's parameters. Ported from
// `apply_text_values` in `crates/doc/src/document.rs` and `clean_text` in
// `crates/sketch/src/text.rs`.
//
// Not ported: making the outlines of a text, which needs its font. The original writes the
// new numbers and words in the sketch and then makes the outlines again from them. Here
// they are only given back: written beside outlines that were made from the old ones, they
// would hide that the outlines are out of date.

///|
/// Most characters in one text.
const MAX_TEXT_CHARS : Int32 = 1000

///|
/// What a text of a sketch comes to: what its outlines are to be made from.
#derive(Eq, Debug)
pub struct TextValues {
  /// The id of the link that made it.
  id : String
  words : String
  /// The start of its baseline, in the sketch.
  at : @values.Vec2
  /// The height of a capital.
  height : Double
  /// In radians.
  angle : Double
  /// More space between letters (mm).
  letter_spacing : Double
  /// The distance between lines, as a multiple of the font's own.
  line_spacing : Double
  /// Some of it is not what was saved: the curves the sketch has for this text are out of
  /// date.
  changed : Bool
}

///|
/// What every text of the sketch comes to, in the order of their links: its place, height,
/// angle and spacing where they were typed as expressions, and its words where they are
/// built from parameters. The rest is as it was saved.
///
/// `values` is as for `Sketch::apply_values`. `words` works out an expression of words,
/// as `@paramtext.TextLookup::eval_words` does with the text parameters of the design.
///
/// The sketch keeps the numbers and the words its curves were made from. Give the result to
/// `Sketch::unfollowed`, which then only names the texts whose curves are out of date.
pub fn Sketch::text_values(
  self : Sketch,
  values : Map[String, @expr.Value],
  words : (String) -> String raise @paramtext.TextError,
) -> Array[TextValues] raise SketchError {
  let scale = design_scale(values)
  let out = []
  for link in self.links {
    guard link.saved is { "source": { "type": "text", .. } as source, .. } else {
      continue
    }
    let place : Place = { path: "text \{link.id}", unknown: [], strict: false, }
    let o = place.object(source)
    let style = o.read_some("style", (at, v) => at.object(v))
    let exprs = o.read_some("exprs", (at, v) => at.object(v))
    let expression = (key : String) => {
      match exprs {
        Some(exprs) => exprs.some_text(key)
        None => None
      }
    }
    let spacing = (key : String, usual : Double) => {
      match style {
        Some(style) => style.read_or(key, usual, (at, v) => at.real(v))
        None => usual
      }
    }
    let number = (
      key : String,
      kind : @expr.Kind,
      what : String,
      saved : Double,
    ) => {
      guard expression(key) is Some(e) else { return saved }
      worked_out(values, e, kind, scale) catch {
        why => raise Invalid("expression: \{what}: \{why.to_string()}")
      }
    }
    let was : TextValues = {
      id: link.id,
      words: o.text("text"),
      at: o.read("at", (at, v) => {
        guard v is Array([x, y]) else { return at.fail("expected a list of 2") }
        @values.vec2(at.item(0).real(x), at.item(1).real(y))
      }),
      height: o.real("height"),
      angle: o.read_or("angle", 0.0, (at, v) => at.real(v)),
      letter_spacing: spacing("letter_spacing", 0.0),
      line_spacing: spacing("line_spacing", 1.0),
      changed: false,
    }
    let x = number("x", Length, "text X", was.at.x)
    let y = number("y", Length, "text Y", was.at.y)
    let height = number("height", Length, "text height", was.height)
    let angle = number("angle", Angle, "text angle", was.angle)
    if expression("height") is Some(_) && !(height > 1.0e-6 && height < 1.0e5) {
      raise Invalid(
        if height >= 1.0e5 {
          "a text's height must be less than 100000 mm"
        } else {
          "a text's height must be positive"
        },
      )
    }
    let letter_spacing = number(
      "letter_spacing",
      Length,
      "text letter spacing",
      was.letter_spacing,
    )
    let line_spacing = number(
      "line_spacing",
      Unitless,
      "text line spacing",
      was.line_spacing,
    )
    if expression("letter_spacing") is Some(_) &&
      !@values.is_finite(letter_spacing) {
      raise Invalid("a text's letter spacing must be a finite length")
    }
    if expression("line_spacing") is Some(_) &&
      !(@values.is_finite(line_spacing) && line_spacing > 0.0) {
      raise Invalid("a text's line spacing must be a positive factor")
    }
    let now_words = match expression("text") {
      Some(e) => {
        let now = clean_text(
          words(e) catch {
            why => raise Invalid("expression: text: \{why.to_string()}")
          },
        )
        if now.iter().all(c => c.is_whitespace()) ||
          now.iter().count() > MAX_TEXT_CHARS {
          raise Invalid("text: `\{e}` gives no words, or too many")
        }
        now
      }
      None => was.words
    }
    let now = {
      ..was,
      words: now_words,
      at: @values.vec2(x, y),
      height,
      angle,
      letter_spacing,
      line_spacing,
    }
    out.push({ ..now, changed: now != was, })
  }
  out
}

///|
/// The words of a text as a sketch keeps them: every way to write a line break is one
/// `\n`, and characters that print nothing and that no font has are left out.
fn clean_text(text : String) -> String {
  let out = StringBuilder()
  let mut after_return = false
  for c in text {
    let follows = after_return
    after_return = c == '\r'
    match c {
      '\r' => out.write_char('\n')
      '\n' => if !follows { out.write_char('\n') }
      '\u{85}' | '\u{b}' | '\u{c}' | '\u{2028}' | '\u{2029}' =>
        out.write_char('\n')
      '\u{feff}' | '\u{2060}' | '\u{fe00}'..<='\u{fe0f}' => ()
      _ => out.write_char(c)
    }
  }
  out.to_string()
}
