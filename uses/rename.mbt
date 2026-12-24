// What keeps a parameter from getting a new name. Ported from `rename_param_with` in
// `crates/doc/src/params.rs`.

///|
/// Why the parameter `old` can't be renamed to `new` on account of the places it is read
/// in, or nothing: a rule would read its own thickness instead, the curve of a motion study
/// its own `step` or `t`, and the size of a thread would be a thread itself.
///
/// It is not looked at here whether there is a parameter `old`, whether `new` is a name that
/// is free, nor whether an expression gets too long. In a damaged design, for which `places`
/// raises, nothing is said about the part that is damaged.
pub fn rename_problem(document : Json, old : String, new : String) -> String? {
  let new = trim(new).to_owned()
  if old == new {
    return None
  }
  let root = Node::root(document)
  if new == "Thickness" {
    let rules = []
    sheet_places(root, rules) catch {
      _ => ()
    }
    plastic_places(root, rules) catch {
      _ => ()
    }
    let users = rules
      .filter(place => {
        place.reads is RuleField(field) &&
        field != "thickness" &&
        refers(place.text, old)
      })
      .map(place => place.user)
    if !users.is_empty() {
      return Some(
        "`\{old}` can't be renamed to `Thickness`: \{users.join(", ")} would read the rule's thickness instead",
      )
    }
  }
  if (new == "step" || new == "t") && old != "step" && old != "t" {
    let curves = []
    try {
      if root.field("assembly") is Some(assembly) {
        curve_places(assembly, Map([]), curves)
      }
    } catch {
      _ => ()
    }
    if curves.any(place => refers(place.text, old)) {
      return Some(
        "`\{old}` can't be renamed to `\{new}`: motion study curve formulas reserve `\{new}` for local step/progress",
      )
    }
  }
  thread_size_problem(root, old, new) catch {
    _ => None
  }
}

///|
fn thread_size_problem(
  root : Node,
  old : String,
  new : String,
) -> String? raise UsesError {
  for feature in root.list("features") {
    guard thread_size(feature) is Some(size) &&
      @paramtext.references(size.text()).contains(old) else {
      continue
    }
    let renamed = @paramtext.rename_reference(size.text(), old, new)
    if is_literal_thread_size(renamed) {
      return Some(
        "renaming `\{old}` to `\{new}` would make \{feature.name()}'s size the literal \{renamed}; pick another name",
      )
    }
  }
  None
}
