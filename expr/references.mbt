///|
/// Is the token at `i` this operator?
fn is_op(tokens : ArrayView[Token], i : Int32, op : Char) -> Bool {
  tokens.get(i) is Some({ tok: Op(c), .. }) && c == op
}

///|
/// Is the identifier token at `i` a function's name, called (followed by `(`)?
fn is_call(tokens : ArrayView[Token], i : Int32) -> Bool {
  is_op(tokens, i + 1, '(')
}

///|
/// Is the identifier token at `i` a reference to a parameter (not a call, unit
/// or constant)?
fn is_reference(tokens : ArrayView[Token], i : Int32, id : String) -> Bool {
  !is_call(tokens, i) &&
  !is_unit(id) &&
  !is_constant(id) &&
  !is_member_part(tokens, i)
}

///|
/// Is the identifier token at `i` part of a name with dots (a point's
/// coordinate, `p1.x`)? Such a name is never a parameter's.
fn is_member_part(tokens : ArrayView[Token], i : Int32) -> Bool {
  is_op(tokens, i + 1, '.') || is_op(tokens, i - 1, '.')
}

///|
/// Identifiers an expression refers to (excluding units, constants and
/// functions), each once, in order; none when it can't be read.
pub fn references(s : String) -> Array[String] {
  let tokens = lex(s) catch { _ => return [] }
  let out : Array[String] = []
  for i, token in tokens {
    if token.tok is Id(id) && is_reference(tokens, i, id) && !out.contains(id) {
      out.push(id)
    }
  }
  out
}

///|
/// The points an expression reads the coordinate of: the point's name and the
/// coordinate (`x` or `y`), each once. A coordinate is never a parameter
/// reference.
pub fn point_members(s : String) -> Array[(String, String)] {
  let tokens = lex(s) catch { _ => return [] }
  let out : Array[(String, String)] = []
  let mut i = 0
  while tokens.get(i) is Some(token) {
    i += 1
    guard token.tok is Id(first) else { continue }
    let segments = [first]
    while is_op(tokens, i, '.') &&
          tokens.get(i + 1) is Some({ tok: Id(next), .. }) {
      segments.push(next)
      i += 2
    }
    let last = segments.length() - 1
    let pair = (segments[:last].join("."), segments[last])
    if last > 0 && !out.contains(pair) {
      out.push(pair)
    }
  }
  out
}

///|
/// The expression with every reference to `old` renamed to `new` (text
/// otherwise kept).
pub fn rename_reference(s : String, old : String, new : String) -> String {
  rename_references(s, name => if name == old { Some(new) } else { None })
}

///|
/// Substitute original references simultaneously, retaining token boundaries.
pub fn rename_references(s : String, lookup : (String) -> String?) -> String {
  rename_where(s, lookup, is_reference)
}

///|
/// [`rename_reference`] as a build in which `old` was not a unit read the
/// expression: every `old` that isn't called is renamed (`2 g` was 2 × the
/// parameter `g`). It renames an older design's parameter named after what is
/// now a unit.
pub fn rename_word(s : String, old : String, new : String) -> String {
  let lookup = name => if name == old { Some(new) } else { None }
  rename_where(s, lookup, (tokens, i, _) => !is_call(tokens, i))
}

///|
/// `s` with each identifier that `lookup` has a new name for and `rename`
/// (tokens, its index, its name) picks replaced.
fn rename_where(
  s : String,
  lookup : (String) -> String?,
  rename : (ArrayView[Token], Int32, String) -> Bool,
) -> String {
  let tokens = lex(s) catch { _ => return s }
  let out = StringBuilder()
  let mut last = 0
  for i, token in tokens {
    guard token.tok is Id(id) &&
      lookup(id) is Some(new) &&
      rename(tokens, i, id) else {
      continue
    }
    out.write_view(s[last:token.start])
    // Written straight after a number, a name that starts like an exponent
    // would join it: `2x` with `x` renamed to `e3` would read as 2000. A space
    // keeps the product.
    if tokens.get(i - 1) is Some({ tok: Num(_), end, .. }) &&
      end == token.start &&
      joins_number(new, s[token.start:token.end], s[token.end:]) {
      out.write_char(' ')
    }
    out.write_string(new)
    last = token.end
  }
  out.write_view(s[last:])
  out.to_string()
}

///|
/// Whether the name `new`, written where `old` was straight after a number and
/// before `rest`, would change how that number reads, so that a space has to
/// keep them apart. `e` or `E` and then a digit, or a sign and a digit, is the
/// number's exponent (`2e3`, `2e+1`). `e` or `E` and then a sign alone is no
/// exponent, but a mixed number (`2 1/8`) stops being one there
/// ([`mixed_fraction`]); where `old` stood so already, a space would make it
/// one.
fn joins_number(new : StringView, old : StringView, rest : StringView) -> Bool {
  // Whether `name` and the text after it start as an exponent, and as what
  // stops a mixed number.
  let starts = (name : StringView) => {
    let next = name
      .iter()
      .concat(rest.iter())
      .map(ascii_form)
      .take(3)
      .to_array()
    let e = next.get(0) is Some('e' | 'E')
    let digit = next.get(1) is Some('0'..<='9')
    let sign = next.get(1) is Some('+' | '-')
    (
      e && (digit || (sign && next.get(2) is Some('0'..<='9'))),
      e && (digit || sign),
    )
  }
  let (exponent, stops_mixed) = starts(new)
  exponent || (stops_mixed && !starts(old).1)
}

///|
/// Render a diagnostic formula with its parameter names replaced. None for a
/// definition or a point member, which has additional user text, and for an
/// unknown function name, which is not safe to share.
pub fn share_formula(s : String, replace : (String) -> String) -> String? {
  if definition(s) is Some(_) || halved_definition(s) is Some(_) {
    return None
  }
  let tokens = lex(s) catch { _ => return None }
  let out = StringBuilder()
  let mut last = 0
  for i, token in tokens {
    guard token.tok is Id(name) else { continue }
    if is_member_part(tokens, i) ||
      (is_call(tokens, i) && !(reserved_kind(name) is Some("function"))) {
      return None
    }
    if is_reference(tokens, i, name) {
      out.write_view(s[last:token.start])
      out.write_string(replace(name))
      last = token.end
    }
  }
  out.write_view(s[last:])
  Some(out.to_string())
}

///|
/// Is the expression just a number (with an optional unit), like `20`, `20 mm`
/// or `-1.5 in`? A definition names its value, so it is not, whatever it
/// defines.
pub fn is_literal(s : String) -> Bool {
  match literal_tokens(s) {
    [{ tok: Num(_), .. }] => true
    [{ tok: Num(_), .. }, { tok: Id(unit), .. }] => is_unit(unit)
    _ => false
  }
}

///|
/// Is the expression a bare number without a unit, like `20`, `-1.5` or `2,5`?
/// It is one number as the lexer reads it, so a decimal comma and a mixed number
/// (`2 1/8`) count. A leading `=` only marks a formula, so `=20` is the same
/// bare number.
pub fn is_bare_number(s : String) -> Bool {
  literal_tokens(s) is [{ tok: Num(_), .. }]
}

///|
/// The tokens of `s` without the sign they may start with; none for a
/// definition or a text that can't be read.
fn literal_tokens(s : String) -> ArrayView[Token] {
  if definition(s) is Some(_) {
    return []
  }
  let tokens = lex(s) catch { _ => [] }
  match tokens[:] {
    [{ tok: Op('-' | '+'), .. }, .. rest] => rest
    all => all
  }
}
