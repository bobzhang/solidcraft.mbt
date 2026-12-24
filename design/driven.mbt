// Driven dimensions with a name: read-only parameters with what they measure. Ported
// from `crates/doc/src/params.rs` (`driven_params`, `driven_timeline_violations`) and
// `crates/doc/src/driven_own.rs`.

///|
/// A named driven dimension of a sketch.
priv struct DrivenParameter {
  name : String
  /// The place of its sketch in the timeline, and its name.
  feature : Int32
  sketch : String
  value : @expr.Value?
  angle : Bool
  /// The sketch is neither suppressed nor rolled back.
  active : Bool
}

///|
/// The named driven dimensions of a sketch: names, what they measure, and whether that
/// is an angle. 3D dimensions are kept without being read, so what theirs is, is not
/// known here.
fn driven_of(sketch : @sketch.Sketch) -> Array[(String, @expr.Value?, Bool)] {
  let out = []
  for c in sketch.constraints {
    if c.driven && c.driven_param is Some(name) {
      let angle = c.kind.is_angle()
      let value = match c.kind.value() {
        Some(v) if !(v.is_nan() || v.is_inf()) =>
          Some(
            if angle {
              @expr.Value::angle(v)
            } else {
              @expr.Value::length(v)
            },
          )
        _ => None
      }
      out.push((name, value, angle))
    }
  }
  out
}

///|
/// The names that driven 3D dimensions have in the JSON of a sketch.
fn driven_in_space(sketch : Map[String, Json]) -> Array[String] {
  let out = []
  if sketch.get("wire_constraints") is Some(Array(constraints)) {
    for c in constraints {
      if c is Object({ "driven": True, "driven_param": String(name), .. }) {
        out.push(name)
      }
    }
  }
  out
}

///|
/// Does the text of a sketch have a named driven dimension.
fn has_driven(sketch : Json) -> Bool {
  guard sketch is Object(fields) else { return false }
  for list in ["constraints", "wire_constraints"] {
    if fields.get(list) is Some(Array(constraints)) &&
      constraints.any(c => {
        c is Object({ "driven": True, "driven_param": String(_), .. })
      }) {
      return true
    }
  }
  false
}

///|
/// Every named driven dimension, in the order of the timeline.
fn Design::driven_parameters(
  self : Design,
  document : Map[String, Json],
  features : Array[Holder],
) -> Array[DrivenParameter] raise DesignError {
  let marker = match document.get("marker") {
    Some(Number(_) as marker) =>
      whole(Some(marker)).unwrap_or(0).reinterpret_as_int64()
    _ => 0x7fff_ffffL
  }
  let out = []
  for index, saved in self.sketches {
    let feature = saved.feature
    guard features.get(feature) is Some(holder) &&
      holder.saved.get("sketch") is Some(sketch) &&
      has_driven(sketch) else {
      continue
    }
    let active = feature.to_int64() < marker && !saved.suppressed
    let push = (name, value, angle) => {
      out.push({ name, feature, sketch: saved.name, value, angle, active, })
    }
    for d in driven_of(self.sketch(index).sketch) {
      push(d.0, d.1, d.2)
    }
    if sketch is Object(sketch) {
      for name in driven_in_space(sketch) {
        push(name, None, false)
      }
    }
  }
  out
}

///|
/// What reads a driven dimension before the sketch that has it: the errors of the
/// parameters that do, and the first one of all.
priv struct Timeline {
  errors : Map[String, String]
  first : String?
}

///|
/// Every parameter's name and the names its expression reads.
fn Table::reads(self : Table) -> Map[String, Array[String]] {
  let out = Map([])
  for p in self.params {
    out[p.name] = @expr.references(p.expr)
  }
  for named in self.named {
    out[named.name] = @expr.references(named.input.expr)
  }
  out
}

///|
fn Table::timeline(self : Table) -> Timeline {
  let errors = Map([])
  if self.driven.is_empty() {
    return { errors, first: None, }
  }
  let owners : Map[String, DrivenParameter] = Map([])
  for d in self.driven {
    if !owners.contains(d.name) {
      owners[d.name] = d
    }
  }
  let readers : Map[String, Array[String]] = Map([])
  for name, reads in self.reads() {
    for read in reads {
      match readers.get(read) {
        Some(names) => names.push(name)
        None => readers[read] = [name]
      }
    }
  }
  // For each name, the latest driven dimension it reaches, found from the latest sketch
  // back.
  let latest = owners.values().to_array()
  latest.sort_by((a, b) => {
    if a.feature != b.feature {
      b.feature.compare(a.feature)
    } else {
      a.name.lexical_compare(b.name)
    }
  })
  let reaches : Map[String, DrivenParameter] = Map([])
  for d in latest {
    let pending = [d.name]
    while pending.pop() is Some(name) {
      if reaches.contains(name) {
        continue
      }
      reaches[name] = d
      if readers.get(name) is Some(names) {
        pending.append(names)
      }
    }
  }
  // `own`: a driven dimension of the feature itself is allowed. `own_loop` refuses the
  // loops.
  let first_bad = (names : Array[String], feature : Int32, own : Bool) => {
    for i in 0..<names.length() {
      let name = names[names.length() - 1 - i]
      guard reaches.get(name) is Some(d) else { continue }
      if d.feature < feature || (own && d.feature == feature) {
        continue
      }
      return Some(
        if d.feature == feature {
          "circular reference: driven dimension `\{d.name}` cannot be used in the sketch `\{d.sketch}` that defines it"
        } else {
          "forward reference: driven dimension `\{d.name}` (from `\{d.sketch}`) cannot be used before `\{d.sketch}` in the timeline"
        },
      )
    }
    None
  }
  let mut first = None
  for at, feature in self.features {
    let mut slot = 0
    for input in feature.inputs {
      let why = first_bad(@expr.references(input.expr), at, false)
      if input.role is Value {
        if why is Some(why) &&
          feature.names.get(slot) is Some(name) &&
          name != "" &&
          !errors.contains(name) {
          errors[name] = why
        }
        slot += 1
      }
      if first is None {
        first = why
      }
    }
    if feature.saved.get("sketch") is Some(Object(sketch)) {
      let mut own = true
      for list in ["constraints", "wire_constraints"] {
        if sketch.get(list) is Some(Array(constraints)) {
          for c in constraints {
            if c is Object({ "param": String(name), .. }) &&
              first_bad([name], at, own) is Some(why) {
              if !errors.contains(name) {
                errors[name] = why
              }
              if first is None {
                first = Some(why)
              }
            }
          }
        }
        own = false
      }
    }
    for text in feature.other_expressions() {
      if first is None {
        first = first_bad(@expr.references(text), at, false)
      }
    }
  }
  { errors, first, }
}

///|
/// The expressions of a feature besides its inputs and dimensions: those of a sketch's
/// points, patterns, equations and 3D points, the numbers of its texts, and the joints
/// of a captured position.
fn Holder::other_expressions(self : Holder) -> Array[String] {
  let out = []
  if self.saved.get("sketch") is Some(Object(sketch)) {
    for list in ["points", "patterns", "links", "wire_constraints"] {
      if sketch.get(list) is Some(value) {
        expressions_in(value, out)
      }
    }
    if sketch.get("equations") is Some(Array(equations)) {
      for equation in equations {
        if equation is Object(fields) {
          for name, value in fields {
            if name != "curve" {
              strings_in(value, out)
            }
          }
        }
      }
    }
  }
  if self.saved.get("type") is Some(String("capture_position")) &&
    self.saved.get("joints") is Some(joints) {
    expressions_in(joints, out)
  }
  out
}

///|
/// The strings of the fields that hold expressions, wherever they are in `value`.
fn expressions_in(value : Json, out : Array[String]) -> Unit {
  match value {
    Array(items) =>
      for item in items {
        expressions_in(item, out)
      }
    Object(fields) =>
      for name, item in fields {
        if name
          is ("exprs"
          | "expressions"
          | "count_expression"
          | "extent"
          | "spacing_list") {
          strings_in(item, out)
        } else {
          expressions_in(item, out)
        }
      }
    _ => ()
  }
}

///|
fn strings_in(value : Json, out : Array[String]) -> Unit {
  match value {
    String(s) => out.push(s)
    Array(items) =>
      for item in items {
        strings_in(item, out)
      }
    Object(fields) =>
      for name, item in fields {
        // What a text says, `text` of its `exprs`, reads texts, not numbers.
        if name != "text" {
          strings_in(item, out)
        }
      }
    _ => ()
  }
}

///|
/// Solves of one sketch, the first one included, before a driven value that dimensions
/// of the same sketch use must have settled.
const MAX_PASSES : Int32 = 8

///|
/// Names followed through parameter expressions at most: a bound on a design's chains.
const MAX_REACH : Int32 = 65536

///|
/// The names `start` reaches through parameter expressions, `start` included.
fn reached(
  reads : Map[String, Array[String]],
  start : ArrayView[String],
) -> Array[String] {
  let stack = start.to_owned()
  let seen = Map([])
  while stack.pop() is Some(name) {
    if seen.length() >= MAX_REACH || seen.contains(name) {
      continue
    }
    seen[name] = ()
    if reads.get(name) is Some(next) {
      stack.append(next)
    }
  }
  let names = seen.keys().to_array()
  names.sort_by((a, b) => a.lexical_compare(b))
  names
}

///|
/// A driving dimension that uses a driven dimension of its own sketch: its place among
/// the constraints, its parameter, and the driven dimension's name.
priv struct OwnUser {
  constraint : Int32
  param : String
  driven : String
}

///|
/// The driving dimensions of a sketch that use one of its own named driven dimensions.
/// Its other inputs may not.
fn own_users(
  sketch : @sketch.Sketch,
  other : ArrayView[String],
  reads : Map[String, Array[String]],
) -> Array[OwnUser] raise DesignError {
  let own = driven_of(sketch).map(d => d.0)
  let users = []
  if own.is_empty() {
    return users
  }
  for i, c in sketch.constraints {
    if !c.driven && c.param is Some(param) {
      for name in reached(reads, [param]) {
        if own.contains(name) {
          users.push({ constraint: i, param, driven: name, })
        }
      }
    }
  }
  for expr in other {
    for name in reached(reads, @expr.references(expr)) {
      if own.contains(name) {
        raise Invalid(
          "circular reference: `\{expr}` in this sketch cannot use driven dimension `\{name}` of the same sketch (only its dimensions can)",
        )
      }
    }
  }
  users
}

///|
fn measured(sketch : @sketch.Sketch) -> Map[String, @expr.Value] {
  let out = Map([])
  for d in driven_of(sketch) {
    if d.1 is Some(value) {
      out[d.0] = value
    }
  }
  out
}

///|
/// The driven dimensions of the solved `sketch` that each dimension in `users` moves:
/// nudged, it changes what they measure. By the constraint's place.
fn moved_by(
  sketch : @sketch.Sketch,
  users : ArrayView[OwnUser],
) -> Map[Int32, Array[String]] {
  let before = measured(sketch)
  let moves = Map([])
  for user in users {
    let at = user.constraint
    if moves.contains(at) {
      continue
    }
    let moved = []
    if sketch.constraints.get(at) is Some(c) &&
      c.kind.value() is Some(v) &&
      !(v.is_nan() || v.is_inf()) {
      let step = 1.0e-3 * (if v.abs() > 1.0 { v.abs() } else { 1.0 })
      let nudged = sketch.copy()
      let c = nudged.constraints[at]
      c.set_value(v + step)
      // A nudge the sketch can't take tells nothing.
      let valid = try nudged.validate(c.kind) catch {
        _ => false
      } noraise {
        _ => true
      }
      if valid && nudged.solve_with(analysis=StatusOnly).ok() {
        let after = measured(nudged)
        for name, was in before {
          if after.get(name) is Some(now) &&
            (now.v - was.v).abs() > 1.0e-4 * step {
            moved.push(name)
          }
        }
      }
    }
    moves[at] = moved
  }
  moves
}

///|
/// Dimensions of the solved `sketch` that depend on themselves through its own driven
/// dimensions: one that moves what the driven dimension it uses measures, or several
/// that each move what the next one uses.
fn self_dependence(
  sketch : @sketch.Sketch,
  users : ArrayView[OwnUser],
) -> String? {
  let moves = moved_by(sketch, users)
  for user in users {
    if moves.get(user.constraint) is Some(moved) && moved.contains(user.driven) {
      return Some(
        "circular reference: `\{user.param}` would depend on itself through driven dimension `\{user.driven}`, which measures geometry `\{user.param}` moves",
      )
    }
  }
  // From driven dimension `d` to `e`, by a dimension that uses `d` and moves `e`.
  let edges : Map[String, Array[(String, String)]] = Map([])
  for user in users {
    for moved in moves.get(user.constraint).unwrap_or([]) {
      match edges.get(user.driven) {
        Some(list) => list.push((moved, user.param))
        None => edges[user.driven] = [(moved, user.param)]
      }
    }
  }
  guard find_loop(edges) is Some(found) else { return None }
  let links = found.map(link => {
    "`\{link.0}` uses `\{link.1}` and moves `\{link.2}`"
  })
  Some(
    "circular reference: dimensions of this sketch depend on each other through its driven dimensions: \{links.join(", ")}",
  )
}

///|
/// A loop among the edges: its edges in order, as the dimension, what it uses and what
/// it moves.
fn find_loop(
  edges : Map[String, Array[(String, String)]],
) -> Array[(String, String, String)]? {
  let done = Map([])
  let starts = edges.keys().to_array()
  starts.sort_by((a, b) => a.lexical_compare(b))
  for start in starts {
    if done.contains(start) {
      continue
    }
    // Depth first: the nodes on the way with the next edge to follow, and the edges
    // taken between them.
    let frames : Array[(String, Int32)] = [(start, 0)]
    let taken : Array[(String, String, String)] = []
    while frames.pop() is Some((node, i)) {
      guard edges.get(node).unwrap_or([]).get(i) is Some((next, param)) else {
        done[node] = ()
        taken.pop() |> ignore
        continue
      }
      frames.push((node, i + 1))
      if frames.any(frame => frame.0 == next) {
        taken.push((param, node, next))
        let from = taken.search_by(edge => edge.1 == next).unwrap_or(0)
        return Some(taken[from:].to_owned())
      }
      if !done.contains(next) {
        taken.push((param, node, next))
        frames.push((next, 0))
      }
    }
  }
  None
}

///|
/// The first refusal of a dimension that depends on itself through driven dimensions of
/// the same sketch. Checked on the sketches as they are stored.
fn Design::own_loop(self : Design, table : Table) -> Unit raise DesignError {
  if table.driven.is_empty() {
    return
  }
  let reads = table.reads()
  for index, saved in self.sketches {
    guard table.driven.any(d => d.feature == saved.feature) else { continue }
    let sketch = self.sketch(index).sketch
    let other = table.features[saved.feature].other_expressions()
    if self_dependence(sketch, own_users(sketch, other, reads)) is Some(why) {
      raise Invalid(why)
    }
  }
}

///|
/// The values with the driven dimensions in `now` at those values, and the parameters
/// that use them worked out again. A parameter that had a value and fails with these
/// keeps it for now, and the failure comes back.
fn Table::with_driven(
  self : Table,
  values : Map[String, @expr.Value],
  now : Map[String, @expr.Value],
) -> (Map[String, @expr.Value], String?) {
  let driven = Map([])
  let unavailable = self.unknown.copy()
  for d in self.driven {
    match (now.get(d.name), values.get(d.name)) {
      (Some(value), _) | (None, Some(value)) => driven[d.name] = value
      _ =>
        unavailable[d.name] = "driven dimension `\{d.name}` (from `\{d.sketch}`) is unavailable"
    }
  }
  let (out, errors) = @expr.eval_params(
    self.defs(),
    doc_len(self.units),
    driven~,
    unavailable~,
  )
  let mut failed = None
  for name, error in errors {
    if failed is None && values.contains(name) {
      failed = Some(
        "`\{name}` with what the sketch's driven dimensions measure now: \{error}",
      )
    }
  }
  for name, value in values {
    if !out.contains(name) {
      out[name] = value
    }
  }
  (out, failed)
}
