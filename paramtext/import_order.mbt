// The order in which imported rows are evaluated. Ported from
// `crates/doc/src/params_import_order.rs`, and the part of `import_params` in
// `crates/doc/src/params.rs` that tells texts from numbers.

///|
/// The order to change and evaluate `rows` in, each after the rows it reads: indices
/// into `rows`, all of them. `is_text` says whether the design already has a text
/// parameter of a name, which stays a text when no row gives it a unit. Raises when
/// numbers read each other in a circle; texts are not looked into.
pub fn import_order(
  rows : ArrayView[Row],
  is_text : (String) -> Bool,
) -> Array[Int32] raise TextError {
  // What the last row of each name so far is.
  let last_is_text = Map([])
  let graph = []
  for row in rows {
    if longer_than_utf8(row.expression, MAX_LEN) {
      raise Expression("expression too long")
    }
    let text = match row.unit {
      Some(unit) => is_text_unit(unit)
      None =>
        match last_is_text.get(row.name) {
          Some(text) => text
          None => is_text(row.name)
        }
    }
    last_is_text[row.name] = text
    graph.push((row.name, row.expression, text))
  }
  guard order(graph, @expr.references) is Some(ordered) else {
    raise Expression("circular parameter references in import")
  }
  ordered
}

///|
/// Dependency order of rows of a name, an expression and whether it is a text. Only
/// the final definition of a name contributes the dependencies of its expression.
/// Duplicate definitions still apply in input order, so that the last write and
/// inherited metadata win. None for a circle.
fn order(
  rows : ArrayView[(String, String, Bool)],
  references : (String) -> Array[String],
) -> Array[Int32]? {
  let n = rows.length()
  let last : Map[String, Int32] = Map([])
  let previous : Array[Int32?] = []
  for index, row in rows {
    previous.push(last.get(row.0))
    last[row.0] = index
  }
  let dependents : Array[Array[Int32]] = Array::makei(n, _ => [])
  let counts = Array::make(n, 0)
  for index, row in rows {
    let (name, expression, is_text) = row
    let dependencies : Map[Int32, Unit] = Map([])
    if last.get(name) == Some(index) && !is_text {
      for reference in references(expression) {
        if last.get(reference) is Some(dependency) {
          dependencies[dependency] = ()
        }
      }
    }
    if previous[index] is Some(before) {
      dependencies[before] = ()
    }
    counts[index] = dependencies.length()
    for dependency in dependencies.keys() {
      dependents[dependency].push(index)
    }
  }
  // The rows that are ready, in the order they became so; those from `next` on are
  // still to be followed.
  let ordered = []
  for index in 0..<n {
    if counts[index] == 0 {
      ordered.push(index)
    }
  }
  let mut next = 0
  while next < ordered.length() {
    for dependent in dependents[ordered[next]] {
      counts[dependent] -= 1
      if counts[dependent] == 0 {
        ordered.push(dependent)
      }
    }
    next += 1
  }
  if ordered.length() == n {
    Some(ordered)
  } else {
    None
  }
}
