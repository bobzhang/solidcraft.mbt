// The words expressions of text parameters: quoted texts and parameters joined by `+`.
// Ported from `crates/doc/src/text_params.rs`.
//
// The words can show a number parameter's value too: `'Width: ' + Width` reads
// `Width: 85 mm`, a length in the design's units, an angle in degrees (`30°`), or a
// mass in kilograms, up to three decimals without trailing zeros. `number(Width)` is
// the number alone (`85`) and `number(Width, 2)` gives it two decimals (`85.00`).

///|
/// A term of a words expression.
priv enum Term {
  Text(String)
  Name(String)
  /// `number(name)` or `number(name, decimals)`, and where the name is.
  Number(name~ : String, at~ : (Int32, Int32), decimals~ : Int32?)
  /// `number(expression, decimals)`, a number expression (`max(a, 2 mm) / (1 mm)`),
  /// and where the expression is.
  NumberExpr(expr~ : String, at~ : (Int32, Int32), decimals~ : Int32?)
}

///|
/// A text by character, with the UTF-16 offset of each.
priv struct Source {
  text : String
  chars : Array[Char]
  offsets : Array[Int32]
}

///|
fn Source::new(text : String) -> Source {
  let chars = []
  let offsets = []
  let mut offset = 0
  for c in text {
    chars.push(c)
    offsets.push(offset)
    offset += c.utf16_len()
  }
  { text, chars, offsets, }
}

///|
/// The offset of character `i`, or the text's end.
fn Source::at(self : Source, i : Int32) -> Int32 {
  self.offsets.get(i).unwrap_or(self.text.length())
}

///|
/// The text from character `a` to character `b`.
fn Source::slice(self : Source, a : Int32, b : Int32) -> String {
  self.text[self.at(a):self.at(b)].to_owned()
}

///|
fn Source::has(self : Source, i : Int32, c : Char) -> Bool {
  self.chars.get(i) is Some(x) && x == c
}

///|
fn Source::word_end(self : Source, i : Int32) -> Int32 {
  let mut i = i
  while self.chars.get(i) is Some(c) && continues_name(c) {
    i += 1
  }
  i
}

///|
fn Source::skip_blanks(self : Source, i : Int32) -> Int32 {
  let mut i = i
  while self.chars.get(i) is Some(c) && c.is_whitespace() {
    i += 1
  }
  i
}

///|
/// The function that shows a number parameter's value without its unit.
const NUMBER : String = "number"

///|
/// Most decimals `number(name, decimals)` takes.
const MAX_DECIMALS : Int32 = 8

///|
/// The terms of a words expression with where each is: quoted texts (single or
/// double quotes, a quote doubled inside stands for one) and parameter names, joined
/// by `+`.
fn terms(s : String) -> Array[(Term, Int32, Int32)] raise TextError {
  if longer_than_utf8(s, MAX_LEN) {
    raise Expression("text expression too long")
  }
  let src = Source::new(s)
  let out = []
  let mut i = 0
  let mut want_term = true
  while src.chars.get(i) is Some(c) {
    if c.is_whitespace() {
      i += 1
    } else if !want_term {
      if c != '+' {
        raise unexpected(c)
      }
      want_term = true
      i += 1
    } else if c is ('\'' | '"') {
      let start = i
      let text = StringBuilder()
      i += 1
      for ;; {
        guard src.chars.get(i) is Some(d) else {
          raise Expression("a text in quotes (\{c}) is not closed")
        }
        if d != c {
          text.write_char(d)
          i += 1
        } else if src.has(i + 1, c) {
          text.write_char(c)
          i += 2
        } else {
          i += 1
          break
        }
      }
      out.push((Text(text.to_string()), src.at(start), src.at(i)))
      want_term = false
    } else if starts_name(c) {
      let start = i
      i = src.word_end(i)
      let word = src.slice(start, i)
      if !@expr.parameter_path(word) {
        raise Expression("invalid text parameter path `\{word}`")
      }
      let open = src.skip_blanks(i)
      if word == NUMBER && src.has(open, '(') {
        let (term, end) = number_call(src, open + 1)
        i = end
        out.push((term, src.at(start), src.at(i)))
      } else {
        out.push((Name(word), src.at(start), src.at(i)))
      }
      want_term = false
    } else {
      raise unexpected(c)
    }
  }
  if want_term {
    raise Expression(
      if out.is_empty() {
        "the text expression is empty"
      } else {
        "the text expression ends with +"
      },
    )
  }
  out
}

///|
fn unexpected(c : Char) -> TextError {
  Expression(
    "unexpected `\{c}`: a text expression joins quoted texts and text parameters with +",
  )
}

///|
/// `number(` has been read up to `i`: a number parameter or number expression and, if
/// wanted, its decimals, then `)`; the term and where it ends.
fn number_call(src : Source, i : Int32) -> (Term, Int32) raise TextError {
  let usage = Expression(
    "number() takes a number parameter or expression and, if wanted, its decimals: number(Width, 2)",
  )
  // The argument runs to the first comma or closing bracket outside any brackets.
  let mut depth = 0
  let mut end = i
  while src.chars.get(end) is Some(c) {
    match c {
      '(' => depth += 1
      ')' => {
        if depth == 0 {
          break
        }
        depth -= 1
      }
      ',' if depth == 0 => break
      '\'' | '"' =>
        // An inch or foot mark is a unit only straight after a number (`1"`,
        // `2.5'`), as in the numeric lexer; any other quote starts a text, which
        // number() does not take.
        if !(end > i && src.chars[end - 1] is ('0'..<='9' | '.')) {
          raise usage
        }
      _ => ()
    }
    end += 1
  }
  let first = src.skip_blanks(i)
  let mut last = end
  while last > first && src.chars[last - 1].is_whitespace() {
    last -= 1
  }
  if first >= last {
    raise usage
  }
  let arg = src.slice(first, last)
  let mut i = end
  let mut decimals = None
  if src.has(i, ',') {
    let from = src.skip_blanks(i + 1)
    let mut to = from
    let mut n = 0
    while src.chars.get(to) is Some('0'..<='9' as c) {
      n = n * 10 + (c.to_int() - '0'.to_int())
      // The original reads a byte.
      if n > 255 {
        raise usage
      }
      to += 1
    }
    if to == from {
      raise usage
    }
    if n > MAX_DECIMALS {
      raise Expression("number() shows at most \{MAX_DECIMALS} decimals")
    }
    decimals = Some(n)
    i = src.skip_blanks(to)
  }
  if !src.has(i, ')') {
    raise usage
  }
  let at = (src.at(first), src.at(last))
  let term = if !@expr.constants.contains(arg) && @expr.parameter_path(arg) {
    Term::Number(name=arg, at~, decimals~)
  } else {
    NumberExpr(expr=arg, at~, decimals~)
  }
  (term, i + 1)
}

///|
/// Whether a text parameter's input is a words expression built from parameters
/// rather than a text as typed: it reads a parameter, and it quotes a text or shows a
/// number with `number()` (`'STRIP-' + k`, `'STRIP-' + number(k, 0)`, `Label + '-L'`,
/// `number(k)`). A bare name (`Label`), one quoted text and anything that is not a
/// words expression (`STRIP-4`) stay texts as typed.
///
/// The original also asks, of an input with dotted names, whether the design has
/// their groups (`Document::builds_text`): that is for the caller.
pub fn is_built(s : String) -> Bool {
  let terms = terms(trim(s).to_owned()) catch { _ => return false }
  let reads = terms.any(t => !(t.0 is Text(_)))
  let marked = terms.any(t => !(t.0 is Name(_)))
  reads && marked
}

///|
/// The parameters a words expression names (none when it does not parse).
pub fn references(s : String) -> Array[String] {
  let terms = terms(s) catch { _ => return [] }
  let seen : Map[String, Unit] = Map([])
  for term in terms {
    match term.0 {
      Name(name) | Number(name~, ..) => seen[name] = ()
      NumberExpr(expr~, ..) =>
        for name in @expr.references(expr) {
          seen[name] = ()
        }
      Text(_) => ()
    }
  }
  seen.keys().to_array()
}

///|
/// The words expression with every reference to `old` renamed to `new` (quoted texts
/// kept).
pub fn rename_reference(s : String, old : String, new : String) -> String {
  rename_references(s, name => if name == old { Some(new) } else { None })
}

///|
/// The words expression with every reference that `lookup` has a new name for renamed;
/// as it is when it does not parse.
pub fn rename_references(s : String, lookup : (String) -> String?) -> String {
  let terms = terms(s) catch { _ => return s }
  let out = StringBuilder()
  let mut last = 0
  for term in terms {
    let (term, start, end) = term
    let (at, renamed) = match term {
      Name(name) => ((start, end), lookup(name))
      Number(name~, at~, ..) => (at, lookup(name))
      NumberExpr(expr~, at~, ..) =>
        (at, Some(@expr.rename_references(expr, lookup)))
      Text(_) => continue
    }
    guard renamed is Some(renamed) else { continue }
    out.write_view(s[last:at.0])
    out.write_string(renamed)
    last = at.1
  }
  out.write_view(s[last:])
  out.to_string()
}

///|
/// How the words show a number parameter.
#derive(Eq, Debug)
pub(all) enum Shown {
  /// As named: its value and unit, up to three decimals.
  Named
  /// In `number(...)`: the number alone, with these decimals or up to three.
  Number(Int32?)
}

///|
/// Units per millimetre and the unit's name, for a length unit; others use
/// millimetres. `unit_scale` in `crates/doc/src/display_units.rs`.
fn unit_scale(units : String) -> (Double, String) {
  let units = @expr.canonical_unit(units)
  for unit in @expr.units {
    if unit.0 == units && unit.1 is Length {
      return (1.0 / unit.2, unit.0)
    }
  }
  (1.0, "mm")
}

///|
/// A number parameter's value as the words show it: lengths in the design's units,
/// angles in degrees, masses in kilograms, and plain numbers without a unit. More
/// than 8 decimals, which the words can't ask for, are shown as 8.
pub fn show_number(
  v : @expr.Value,
  units : String,
  show : Shown,
) -> String raise TextError {
  let (value, unit) = match v.kind() {
    Some(Unitless) => (v.v, "")
    Some(Length) => {
      let (scale, name) = unit_scale(units)
      (v.v * scale, name)
    }
    Some(Angle) => (@expr.reported_value(v), "°")
    Some(Mass) => {
      let unit = @expr.Kind::Mass.default_unit()
      (@expr.value_in_unit(v, unit), unit)
    }
    _ =>
      raise Expression(
        "a text shows lengths, angles, masses and plain numbers only",
      )
  }
  if value.is_nan() || value.abs() > 1.0e12 {
    raise Expression("the number is out of range for a text")
  }
  let digits = match show {
    Number(Some(decimals)) => fixed(value, decimals.max(0).min(MAX_DECIMALS))
    Named | Number(None) => {
      let text = fixed(value, 3)
      let mut end = text.length()
      while text[end - 1] == '0' {
        end -= 1
      }
      if text[end - 1] == '.' {
        end -= 1
      }
      text[:end].to_owned()
    }
  }
  match (show, unit) {
    (Number(_), _) | (_, "") => digits
    (Named, "°") => "\{digits}°"
    (Named, unit) => "\{digits} \{unit}"
  }
}

///|
/// The words an expression comes to, each parameter's text from `lookup`.
pub fn eval(
  s : String,
  lookup : (String, Shown) -> String raise TextError,
) -> String raise TextError {
  eval_with_numbers(s, lookup, (_, _) => {
    raise Expression("number() takes a number parameter here")
  })
}

///|
/// `eval`, where `number(expression, decimals)` shows what `numbers` makes of the
/// expression.
pub fn eval_with_numbers(
  s : String,
  lookup : (String, Shown) -> String raise TextError,
  numbers : (String, Shown) -> String raise TextError,
) -> String raise TextError {
  let out = StringBuilder()
  let mut bytes = 0
  for term in terms(s) {
    let text = match term.0 {
      Text(text) => text
      Name(name) => lookup(name, Named)
      Number(name~, decimals~, ..) => lookup(name, Number(decimals))
      NumberExpr(expr~, decimals~, ..) => numbers(expr, Number(decimals))
    }
    for c in text {
      bytes += utf8_len(c)
      if bytes > MAX_LEN {
        raise Expression("the text is too long")
      }
    }
    out.write_string(text)
  }
  out.to_string()
}
