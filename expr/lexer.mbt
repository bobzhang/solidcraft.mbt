///|
/// The longest expression that is read, in UTF-8 bytes.
const MAX_LEN : Int32 = 4096

///|
priv enum Tok {
  Num(Double)
  Id(String)
  Op(Char)
}

///|
/// A token and where it is in the source: UTF-16 offsets, the end excluded.
priv struct Token {
  tok : Tok
  start : Int32
  end : Int32
}

///|
/// A text by character, each as the grammar reads it ([`ascii_form`]), with its
/// offset in the text: the tokens' ranges still point into the text as typed.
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
    offsets.push(offset)
    // A surrogate on its own is no character; Rust's strings can't hold one.
    let lone = c.to_int() is (0xD800..<=0xDFFF)
    chars.push(if lone { '\u{FFFD}' } else { ascii_form(c) })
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
/// The text as typed from character `a` to character `b`.
fn Source::slice(self : Source, a : Int32, b : Int32) -> String {
  self.text[self.at(a):self.at(b)].to_owned()
}

///|
/// Whether character `i` is there and is `c`.
fn Source::has(self : Source, i : Int32, c : Char) -> Bool {
  self.chars.get(i) is Some(x) && x == c
}

///|
fn Source::digit(self : Source, i : Int32) -> Bool {
  self.chars.get(i) is Some('0'..<='9')
}

///|
/// Whether character `i` starts a name.
fn Source::name_start(self : Source, i : Int32) -> Bool {
  self.chars.get(i) is Some(c) && (is_alphabetic(c) || c == '_')
}

///|
/// The end of the run of name characters from `i`.
fn Source::name_end(self : Source, i : Int32) -> Int32 {
  let mut i = i
  while self.chars.get(i) is Some(c) && (is_alphanumeric(c) || c == '_') {
    i += 1
  }
  i
}

///|
/// The end of the run of digits from `i`.
fn Source::digits_end(self : Source, i : Int32) -> Int32 {
  let mut i = i
  while self.digit(i) {
    i += 1
  }
  i
}

///|
/// The tokens of an expression.
fn lex(s : String) -> Array[Token] raise ExprError {
  if longer_than_utf8(s, MAX_LEN) {
    raise ExprError("expression too long")
  }
  let src = Source::new(s)
  let chars = src.chars
  let out : Array[Token] = []
  let push = (tok : Tok, from : Int32, to : Int32) => {
    out.push({ tok, start: src.at(from), end: src.at(to), })
  }
  // Parentheses open at this point, innermost last, true for a function call's:
  // a comma directly in a call separates its arguments, and anywhere else can
  // only be a decimal comma.
  let parens : Array[Bool] = []
  let mut i = 0
  // A single leading `=` marks the text as a formula (`=d3`) and is not part of
  // it.
  if chars.search_by(c => !c.is_whitespace()) is Some(k) && chars[k] == '=' {
    i = k + 1
  }
  // A value typed as a definition, `name = expression`, is worth its
  // expression: the name is what it defines, not part of it.
  if i == 0 && definition(s) is Some(_) && s.find("=") is Some(eq) {
    i = src.offsets.search_by(offset => offset > eq).unwrap_or(chars.length())
  }
  // So is one kept halved, `(name = expression) / 2` (a diameter kept as a
  // radius): what is from the name to its `=` is left out.
  let mut named_from = 0
  let mut named_to = 0
  if halved_definition(s) is Some(_) {
    let name = s.length() - trim_start(s).length() + 1
    if s[name:].find("=") is Some(eq) {
      named_from = name
      named_to = name + eq + 1
    }
  }
  while chars.get(i) is Some(c) {
    let offset = src.at(i)
    if c.is_whitespace() || (offset >= named_from && offset < named_to) {
      i += 1
      continue
    }
    if c is ('0'..<='9' | '.') ||
      leading_decimal_comma(src, i, in_call(parens), out.last()) {
      let (value, end) = lex_number(src, i, in_call(parens))
      push(Num(value), i, end)
      i = end
      continue
    }
    if src.name_start(i) {
      i = lex_name(src, i, push)
      continue
    }
    let tok : Tok = match c {
      '°' => Id("deg")
      // Inch and foot marks (`1"`, `2'`), straight or as primes.
      '"' | '″' => Id("in")
      '\'' | '′' => Id("ft")
      '×' | '·' => Op('*')
      '÷' => Op('/')
      '−' => Op('-')
      // Some CAD tools separate function arguments with `;` in some locales.
      ';' => Op(',')
      '(' => {
        parens.push(out.last() is Some({ tok: Id(_), .. }))
        Op(c)
      }
      ')' => {
        ignore(parens.pop())
        Op(c)
      }
      '+' | '-' | '*' | '/' | '^' | ',' | '%' => Op(c)
      _ => raise ExprError("unexpected `\{c}`")
    }
    push(tok, i, i + 1)
    i += 1
  }
  out
}

///|
/// The number that starts at character `start`, and where it ends.
fn lex_number(
  src : Source,
  start : Int32,
  in_call : Bool,
) -> (Double, Int32) raise ExprError {
  let mut i = start
  // A leading decimal comma (`,5` for 0,5) starts the number as `.5` would.
  let leading_comma = src.has(i, ',')
  if leading_comma {
    i += 1
  }
  let mut has_point = false
  while src.digit(i) || src.has(i, '.') {
    has_point = has_point || src.has(i, '.')
    i += 1
  }
  // A decimal comma (`2,5 mm`, as typed with a numeric keypad in many locales):
  // a comma between digits, in a number with no point, not directly in a
  // function call (there a comma separates arguments: `max(1,2)`).
  if !in_call &&
    !leading_comma &&
    !has_point &&
    src.has(i, ',') &&
    src.digit(i + 1) {
    i = src.digits_end(i + 1)
  }
  // Exponent: 1e-3 (but not `2em`).
  if src.has(i, 'e') || src.has(i, 'E') {
    let sign = src.has(i + 1, '-') || src.has(i + 1, '+')
    let digit_at = if sign { i + 2 } else { i + 1 }
    if src.digit(digit_at) {
      i = src.digits_end(digit_at)
    }
  }
  let digits = src.chars[start:i]
  let text = String::from_array(digits)
  guard parse_number(text.replace_all(old=",", new=".")) is Some(value) else {
    raise ExprError("bad number `\{text}`")
  }
  // A mixed number, as imperial sizes are written (`2 1/8"` is 2.125 in): a
  // whole number, then a proper fraction of whole numbers, is one value, not
  // `2 × 1/8`.
  if digits.all(c => c.is_ascii_digit()) &&
    mixed_fraction(src, i, in_call) is Some((fraction, end)) {
    return (value + fraction, end)
  }
  (value, i)
}

///|
/// The name that starts at character `start`, given to `push` (token, first
/// character, end); returns where it ends.
///
/// Only `.x` and `.y` select sketch coordinates. Those are kept as member
/// tokens even outside sketches. A qualified parameter (`servo.width`) is one
/// identifier and one source range for lookup, dependency scans and reference
/// rewrites.
fn lex_name(
  src : Source,
  start : Int32,
  push : (Tok, Int32, Int32) -> Unit,
) -> Int32 {
  let first_end = src.name_end(start)
  let mut i = first_end
  let mut leaf = start
  while src.has(i, '.') && src.name_start(i + 1) {
    leaf = i + 1
    i = src.name_end(leaf)
  }
  let push_name = (a, b) => push(Id(src.slice(a, b)), a, b)
  if leaf == start || !(src.slice(leaf, i) is ("x" | "y")) {
    push_name(start, i)
    return i
  }
  push_name(start, first_end)
  let mut dot = first_end
  while dot < i {
    push(Op('.'), dot, dot + 1)
    let segment = dot + 1
    dot = src.name_end(segment)
    push_name(segment, dot)
  }
  i
}

///|
/// The ASCII character a full-width form stands for, as Japanese, Chinese and
/// Korean input methods type them: the digits, `.` and `,`, the operators
/// `+ - * / ^ %`, the parentheses, and the ideographic space. Any other
/// character, letters included, stays as it is, so names and units keep their
/// rules (`５ ｍｍ` is no unit).
fn ascii_form(c : Char) -> Char {
  match c {
    // The full-width block mirrors ASCII 0xFEE0 higher.
    '\u{FF05}' | '\u{FF08}'..<='\u{FF19}' | '\u{FF3E}' =>
      (c.to_int() - 0xFEE0).unsafe_to_char()
    '\u{3000}' => ' '
    _ => c
  }
}

///|
/// Whether the innermost open parenthesis is a function call's.
fn in_call(parens : Array[Bool]) -> Bool {
  parens.last() is Some(true)
}

///|
/// Whether the comma at `i` starts a number, as a leading decimal comma (`,5`
/// for 0,5). It must not be directly in a function call (`in_call`: there a
/// comma separates arguments), be followed by a digit, and stand where an
/// operand is expected: at the start or right after `( + - * / ^`. A comma
/// after a number, name, `)` or `%` keeps its meaning (`2 ,5` and `1,5,3` stay
/// errors).
fn leading_decimal_comma(
  src : Source,
  i : Int32,
  in_call : Bool,
  prev : Token?,
) -> Bool {
  !in_call &&
  src.has(i, ',') &&
  src.digit(i + 1) &&
  prev is (None | Some({ tok: Op('(' | '+' | '-' | '*' | '/' | '^'), .. }))
}

///|
/// The proper fraction of a mixed number whose whole part ends at `i`: spaces,
/// digits, `/`, digits, with nothing after them that would continue the number
/// (`2 1/8.5`, `2 1/8e3`, a decimal comma: `2 1/8,5`). Its value and where it
/// ends. `in_call`: directly in a function call there (a comma separates
/// arguments: `max(2 1/8,1)`).
fn mixed_fraction(src : Source, i : Int32, in_call : Bool) -> (Double, Int32)? {
  let mut numerator = i
  while src.has(numerator, ' ') || src.has(numerator, '\t') {
    numerator += 1
  }
  let slash = src.digits_end(numerator)
  if numerator == i || slash == numerator || !src.has(slash, '/') {
    return None
  }
  let end = src.digits_end(slash + 1)
  let continues = src.has(end, '.') ||
    (!in_call && src.has(end, ',') && src.digit(end + 1)) ||
    (
      (src.has(end, 'e') || src.has(end, 'E')) &&
      (src.digit(end + 1) || src.has(end + 1, '-') || src.has(end + 1, '+'))
    )
  if end == slash + 1 || continues {
    return None
  }
  // Compared as digits, not as floats: long ones round to the same float. The
  // shorter of two numbers without leading zeros is the smaller.
  let digits_of = (from : Int32, to : Int32) => {
    String::from_array(src.chars[from:to]).trim_start(chars="0").to_owned()
  }
  let n = digits_of(numerator, slash)
  let d = digits_of(slash + 1, end)
  let proper = d != "" &&
    (
      n.length() < d.length() ||
      (n.length() == d.length() && n.lexical_compare(d) < 0)
    )
  if !proper {
    return None
  }
  let top = if n == "" { 0.0 } else { parse_number(n).unwrap_or(0.0) }
  Some((top / parse_number(d).unwrap_or(1.0), end))
}
