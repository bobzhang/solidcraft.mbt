///|
/// Is `s` shaped like a parameter name: a letter or `_`, then letters, digits
/// and `_`? The shape only; whether the name is free or reserved is for the
/// document to check.
pub fn is_name_shaped(s : StringView) -> Bool {
  let mut first = true
  for c in s {
    if !(c == '_' || is_alphabetic(c) || (!first && is_alphanumeric(c))) {
      return false
    }
    first = false
  }
  !first
}

///|
/// Whether `s` is spelled as a parameter path (`servo.width`). The two
/// coordinate suffixes always belong to sketch points, independent of the
/// contents of a design.
pub fn parameter_path(s : StringView) -> Bool {
  !s.has_suffix(".x") && !s.has_suffix(".y") && s.split(".").all(is_name_shaped)
}

///|
/// A value typed as a definition, `name = expression` (or `#name =
/// expression`): the name without the `#` and the text after the first `=`,
/// both trimmed (the text may be empty). None for anything else, including text
/// whose left side is not shaped like a name (`2 = 3`), which stays an ordinary
/// expression and fails to parse. Until the document stores the parameter, the
/// text evaluates as its expression.
pub fn definition(s : StringView) -> (String, String)? {
  guard s.split_once("=") is Some((name, rhs)) else { return None }
  let name = trim(name)
  let rhs = trim(rhs)
  let name = name.strip_prefix("#").unwrap_or(name)
  // `w == 3` is not a definition: a second `=` would read as a formula marker.
  if parameter_path(name) && !rhs.has_prefix("=") {
    Some((name.to_owned(), rhs.to_owned()))
  } else {
    None
  }
}

///|
/// A diameter typed as a definition and kept as a radius, `(name = expression)
/// / 2`: the definition's name and expression, as [`definition`] gives them.
/// Until the document stores the parameter, the text evaluates as
/// `(expression) / 2`, and is then kept as `(name) / 2`. None for anything
/// else.
pub fn halved_definition(s : StringView) -> (String, String)? {
  guard trim(s).strip_prefix("(") is Some(rest) &&
    rest.strip_suffix(") / 2") is Some(inner) else {
    return None
  }
  // The parenthesis the text starts with is the one `) / 2` closes. SolidCraft
  // writes that wrapper in ASCII; the typed text inside may use full-width
  // parentheses, which the lexer reads as ASCII ones, so they count here too.
  let mut depth = 0
  for c in inner {
    match ascii_form(c) {
      '(' => depth += 1
      ')' => {
        if depth == 0 {
          return None
        }
        depth -= 1
      }
      _ => ()
    }
  }
  if depth == 0 {
    definition(inner)
  } else {
    None
  }
}

///|
/// The expression without the `=` that may mark it as a formula: `=w / 2` is
/// `w / 2`. The marker is read only at the start, so text that puts an
/// expression inside a larger one (`-(…)`, `(…) / 2`) puts this in.
pub fn without_formula_marker(s : String) -> String {
  match trim_start(s).strip_prefix("=") {
    Some(rest) => rest.to_owned()
    None => s
  }
}
