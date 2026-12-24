///|
/// Evaluate an expression. `lookup` resolves parameter names; `members`, where
/// given, resolves a name with dots (`p1.x`), a point's name and the coordinate
/// (`x` or `y`), to its value. Bare numbers next to lengths, angles and so on
/// are read in `defaults` (mm, degrees, kilograms… unless given).
pub fn eval_with(
  s : String,
  lookup : (String) -> Value raise ExprError,
  members? : (String, String) -> Value raise ExprError,
  defaults~ : Defaults = Defaults::default(),
) -> Value raise ExprError {
  let tokens = lex(s)
  if tokens.is_empty() {
    if definition(s) is Some((name, _)) {
      raise ExprError("`\{name} =` needs a value after the `=`")
    }
    raise ExprError("empty expression")
  }
  let parser = { tokens, pos: 0, lookup, members, depth: 0, defaults, }
  let value = parser.expr()
  if parser.pos < tokens.length() {
    raise ExprError("unexpected input in `\{s}`")
  }
  guard is_finite(value.v) else {
    raise ExprError("`\{s}` is not a finite number")
  }
  value
}

///|
/// Evaluate an expression with extra local bindings (such as `step` or `t`)
/// resolved before falling back to `lookup`.
pub fn eval_with_vars(
  s : String,
  vars : ArrayView[(String, Value)],
  lookup : (String) -> Value raise ExprError,
) -> Value raise ExprError {
  eval_with(s, name => {
    for binding in vars {
      if binding.0 == name {
        return binding.1
      }
    }
    lookup(name)
  })
}

///|
/// The value of `name` in `values`, for an expression that may read only those.
fn known_parameter(
  values : Map[String, Value],
  name : String,
) -> Value raise ExprError {
  guard values.get(name) is Some(value) else {
    raise ExprError("unknown parameter `\{name}`")
  }
  value
}

///|
/// Evaluate a count: a unit-less whole number. A value with a unit says how to
/// fix it, and a fraction is refused rather than rounded to a different number
/// of copies.
pub fn eval_count(
  s : String,
  values : Map[String, Value],
) -> Double raise ExprError {
  let e = trim(s).to_owned()
  let value = eval_with(e, name => known_parameter(values, name))
  if value.kind() is Some(kind) && !(kind is Unitless) {
    let (subject, remedy) = if values.contains(e) {
      ("`\{e}`", "set its Unit to none to use it as a count")
    } else {
      ("this expression", "use a unit-less expression as a count")
    }
    raise ExprError(
      "\{subject} is \{value.describe()} (\{kind.default_unit()}); \{remedy}",
    )
  }
  let n = value.to_kind(Unitless)
  let whole = @values.round_half_away(n)
  // Allow float noise such as `10 / 3 * 3`, never a real fraction.
  if (n - whole).abs() > 1.0e-9 {
    raise ExprError(
      "a count must be a whole number; `\{e}` is \{display_number(n)}",
    )
  }
  whole
}

///|
/// Whether `s` reads a bare number as a length (`w - 0.15`, not `0.5 *
/// Thickness`): its value changes with the unit such numbers are read in. One
/// that doesn't evaluate (an empty one) reads none.
pub fn reads_bare_length(
  s : String,
  lookup : (String) -> Value raise ExprError,
) -> Bool {
  if is_literal(s) {
    return false
  }
  let one = Defaults::default()
  let a = eval_with(s, lookup, defaults={ ..one, len: 1.0, }) catch {
    _ => return false
  }
  let b = eval_with(s, lookup, defaults={ ..one, len: 2.0, }) catch {
    _ => return false
  }
  a.v != b.v
}

///|
/// The millimetres a bare length is in each unit a design can be in.
let design_unit_scales : ReadOnlyArray[Double] = [
  1.0,
  10.0,
  1000.0,
  INCH_MM,
  FOOT_MM,
]

///|
/// `s` with `unit` written after each bare number that is added to or taken
/// from something (`w + 1` as `w + 1 mm`), so that it keeps the length it has
/// when a design's units read a bare number as another unit. A number that
/// scales (`2 * w`, `w * -2`) is left alone. None when a bare number would stay
/// that neither scales nor got the unit (`max(w, 1)`), and unless the result
/// reads the same in every unit a design can be in, as `s` does with a bare
/// number read as `scale` millimetres.
pub fn with_unit_on_added_numbers(
  s : String,
  unit : String,
  scale : Double,
  lookup : (String) -> Value raise ExprError,
) -> String? {
  let tokens = lex(s) catch { _ => return None }
  let tok = (i : Int32) => tokens.get(i).map(token => token.tok)
  let additive = (t : Tok?) => t is Some(Op('+' | '-'))
  let scaling = (t : Tok?) => t is Some(Op('*' | '/' | '^'))
  let out = StringBuilder()
  let mut last = 0
  for i, token in tokens {
    guard token.tok is Num(_) else { continue }
    let next = tok(i + 1)
    // A number with its unit (`1 mm`) keeps it.
    if next is Some(Id(id)) && unit_info(id) is Some(_) {
      continue
    }
    // The token before the number, past a sign of its own (`w * -2`).
    let mut k = i - 1
    while additive(tok(k)) && scaling(tok(k - 1)) {
      k -= 1
    }
    let prev = tok(k)
    if (additive(prev) || additive(next)) &&
      prev is (None | Some(Op('+' | '-' | '('))) &&
      next is (None | Some(Op('+' | '-' | ')'))) {
      out.write_view(s[last:token.end])
      out.write_char(' ')
      out.write_string(unit)
      last = token.end
    } else if !(scaling(prev) || scaling(next)) {
      return None
    }
  }
  if last == 0 {
    return None
  }
  out.write_view(s[last:])
  let out = out.to_string()
  guard read_as_length(s, scale, lookup) is Some(was) else { return None }
  let tolerance = 1.0e-9 * was.abs().max(1.0)
  let same = (len : Double) => {
    read_as_length(out, len, lookup) is Some(x) && (x - was).abs() <= tolerance
  }
  if design_unit_scales.all(same) {
    Some(out)
  } else {
    None
  }
}

///|
/// The length `s` is with a bare number read as `len` millimetres, if it is
/// one.
fn read_as_length(
  s : String,
  len : Double,
  lookup : (String) -> Value raise ExprError,
) -> Double? {
  let defaults = { ..Defaults::default(), len, }
  let x = eval_with(s, lookup, defaults~).to_kind(Length, defaults~) catch {
    _ => return None
  }
  Some(x)
}
