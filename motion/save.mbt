// Making and changing studies (`motion.study`, `motion.delete`).

///|
/// What a change of a study says.
pub(all) struct Saved {
  study : UInt64
  name : String
  steps : Int32
  keys : Int32
  /// Keys that ask for more than a joint's limits allow.
  warnings : Array[String]
}

///|
fn refuse(why : String) -> Unit raise @joints.JointError {
  raise Invalid(why)
}

///|
/// The place in `studies` of the one meant, by its id or its name (`study_index`).
fn find(
  studies : Array[Study],
  which : Json?,
) -> Int32 raise @joints.JointError {
  let (key, by_number) = match which {
    Some(Number(n, ..)) => (n.to_string(), true)
    Some(String(name)) => (name, false)
    _ => raise Invalid("`study` must be an id or a name")
  }
  let by_id = studies.search_by(s => s.id.to_string() == key)
  if by_number && by_id is Some(i) {
    return i
  }
  let named = studies.filter(s => s.name == key).map(s => s.id)
  if named.length() > 1 {
    named.sort()
    raise Invalid(
      "ambiguous motion study `\{key}`; matching IDs: \{named.map(id => id.to_string()).join(", ")}; use a numeric motion study ID",
    )
  }
  match (studies.search_by(s => s.name == key), by_id) {
    (Some(i), _) | (None, Some(i)) => i
    _ => raise Invalid("no motion study `\{key}`")
  }
}

///|
/// A list that is given, or `None`.
fn given_list(
  asked : Map[String, Json],
  name : String,
) -> Array[Json]? raise @joints.JointError {
  match asked.get(name) {
    None => None
    Some(Array(items)) => Some(items)
    Some(_) => raise Invalid("`\{name}` must be a list")
  }
}

///|
/// The joint a key is for, by its id or name.
fn joint_of(
  assembly : @joints.Assembly,
  which : Json?,
) -> @joints.Joint raise @joints.JointError {
  let key = match which {
    Some(Number(n, ..)) => {
      if assembly.joints.iter().find_first(j => j.id.to_double() == n)
        is Some(j) {
        return j
      }
      raise Invalid("no joint `\{n}`")
    }
    Some(String(name)) => name
    _ => raise Invalid("`joint` must be an id or a name")
  }
  match assembly.joints.filter(j => j.name == key || j.id.to_string() == key) {
    [j] => j
    [] => raise Invalid("no joint `\{key}`")
    several => {
      let ids = several.map(j => j.id)
      ids.sort()
      raise Invalid(
        "ambiguous joint `\{key}`; matching IDs: \{ids.map(id => id.to_string()).join(", ")}; use a numeric joint ID",
      )
    }
  }
}

///|
/// A step of the line that a configuration or parameter changes at.
fn whole_step(
  item : Map[String, Json],
  of_ : String,
) -> Int32 raise @joints.JointError {
  if item.get("step") is Some(Number(x, ..)) &&
    x >= 0.0 &&
    x <= 100000.0 &&
    (x - x.round()).abs() < 1.0e-6 {
    return x.round().to_int()
  }
  raise Invalid("`\{of_}` `step` must be a whole number from 0 to 100000")
}

///|
/// Text of at most `most` bytes, without the spaces around it.
fn short_text(value : Json?, most : Int32) -> String? {
  guard value is Some(String(text)) else { return None }
  let text = text.trim().to_owned()
  if text.is_empty() || @utf8.encode(text).length() > most {
    None
  } else {
    Some(text)
  }
}

///|
fn configs_from(
  items : Array[Json],
) -> Array[(Int32, String)] raise @joints.JointError {
  if items.length() > 256 {
    refuse("too many configuration keys")
  }
  let out = items.map(item => {
    guard item is Object(item) else {
      raise @joints.JointError::Invalid(
        "each entry in `configs` must be `{step, config}`",
      )
    }
    let step = whole_step(item, "configs")
    guard short_text(item.get("config"), 128) is Some(name) else {
      raise @joints.JointError::Invalid(
        "`configs` entry `config` must be a non-empty string up to 128 bytes",
      )
    }
    (step, name)
  })
  out.sort_by_key(c => c.0)
  out
}

///|
fn params_from(
  items : Array[Json],
) -> Array[(Int32, String, String)] raise @joints.JointError {
  if items.length() > 1024 {
    refuse("too many parameter keys")
  }
  let out = items.map(item => {
    guard item is Object(item) else {
      raise @joints.JointError::Invalid(
        "each entry in `params` must be `{step, name, value}`",
      )
    }
    let step = whole_step(item, "params")
    guard short_text(item.get("name"), 128) is Some(name) else {
      raise @joints.JointError::Invalid(
        "`params` entry `name` must be a non-empty string up to 128 bytes",
      )
    }
    let value = match (item.get("value"), short_text(item.get("value"), 4096)) {
      (_, Some(text)) => text
      (Some(Number(x, ..)), _) if !x.is_nan() && !x.is_inf() => x.to_string()
      _ =>
        raise @joints.JointError::Invalid(
          "`params` entry `value` must be a finite number or expression string",
        )
    }
    (step, name, value)
  })
  out.sort_by_key(p => p.0)
  out
}

///|
/// A list beside a key's points.
fn beside(
  key : Map[String, Json],
  name : String,
  what : String,
  between : Int32,
) -> Array[Json] raise @joints.JointError {
  match key.get(name) {
    None => []
    Some(Array(items)) => {
      if items.length() > between {
        raise Invalid(
          "`\{name}` has more entries (\{items.length()}) than segments (\{between})",
        )
      }
      items
    }
    Some(_) => raise Invalid("`\{name}` must be a list of segment \{what}")
  }
}

///|
/// One key as it is given: its values in degrees and mm, or as expressions.
fn key_from(
  setting : @joints.Setting,
  assembly : @joints.Assembly,
  key : Map[String, Json],
) -> Key raise @joints.JointError {
  let joint = joint_of(assembly, key.get("joint"))
  let index = match key.get("index") {
    None => 0
    Some(Number(x, ..)) if x >= 0.0 && x == x.floor() && x < 1.0e6 => x.to_int()
    _ => raise Invalid("a key's `index` must be a whole number of 0 or more")
  }
  if index >= joint.kind.count() {
    raise Invalid("joint \{joint.id} has no moving value \{index}")
  }
  guard key.get("points") is Some(Array(given)) else {
    raise Invalid("each key needs `points`: [[step, value], …]")
  }
  if given.is_empty() || given.length() > 10000 {
    raise Invalid("a key needs 1…10000 points")
  }
  let typed = match key.get("expressions") {
    None => []
    Some(Array(items)) => {
      if items.length() != given.length() {
        raise Invalid("a key's `expressions` must match `points` in length")
      }
      if !items.all(e => e is (Null | String(_))) {
        raise Invalid("each entry in `expressions` must be a string or null")
      }
      items
    }
    Some(_) => raise Invalid("a key's `expressions` must be a list")
  }
  let angle = joint.kind.is_angle(index)
  let points = []
  for i, point in given {
    guard point is Array([Number(step, ..), value, ..]) && step.abs() < 1.0e9 else {
      raise Invalid("points are [step, value]")
    }
    let source = match (value, typed.get(i)) {
      (String(_), _) | (_, None | Some(Null)) => value
      (_, Some(e)) => e
    }
    let (number, expr) = typed_value(setting, source, angle)
    points.push((step, number, expr))
  }
  let between = points.length() - 1
  let easings = beside(key, "easings", "easings", between).map(name => {
    guard Easing::named(name) is Some(easing) else {
      raise @joints.JointError::Invalid(
        "each easing must be `linear`, `ease_in`, `ease_out`, `ease_in_out`, or `step`",
      )
    }
    easing
  })
  let curves = beside(key, "curves", "formula expressions", between).map(item => {
    match item {
      Null => None
      String(text) => Some(text)
      _ =>
        raise @joints.JointError::Invalid(
          "each segment curve must be a formula string or null",
        )
    }
  })
  if !(easings.is_empty() && curves.is_empty()) {
    for i in 0..<between {
      if points[i + 1].0 <= points[i].0 {
        refuse(
          "a key with `easings` or `curves` must list `points` in strictly increasing step order",
        )
      }
    }
  }
  points.sort_by_key(p => p.0)
  {
    joint: joint.id,
    index,
    points: points.map(p => (p.0, p.1)),
    exprs: points.map(p => p.2),
    easings,
    curves,
  }.tidy()
}

///|
/// A joint value given as a number in degrees or mm or as an expression, in radians and mm, with
/// the expression where it names a parameter.
fn typed_value(
  setting : @joints.Setting,
  value : Json,
  angle : Bool,
) -> (Double, String?) raise @joints.JointError {
  let (text, expr) = match value {
    Number(x, ..) if x.abs() < 1.0e9 => (x.to_string(), None)
    String(e) =>
      (
        e,
        if @expr.references(e).is_empty() {
          None
        } else {
          Some(e.trim().to_owned())
        },
      )
    Number(_, ..) => raise Invalid("a joint value must be within ±1e9")
    _ => raise Invalid("a joint value must be a number or an expression")
  }
  (setting.entry(text, angle), expr)
}

///|
/// One line for each key that asks for more than a joint's limits allow (`study_limit_warnings`).
fn beyond_limits(
  assembly : @joints.Assembly,
  keys : Array[Key],
) -> Array[String] {
  let out = []
  for key in keys {
    guard assembly.joint(key.joint) is Some(joint) else { continue }
    let mut worst = None
    let mut count = 0
    for p in key.points {
      guard joint.past_limit(key.index, p.1) is Some((words, by)) else {
        continue
      }
      count += 1
      if worst is None || (worst is Some((_, most, _)) && by > most) {
        worst = Some((p.0, by, words))
      }
    }
    if worst is Some((step, _, words)) {
      let name = joint.kind.dofs().get(key.index).unwrap_or("value")
      out.push(
        "key on joint `\{joint.name}` (\{name}): \{count} of its \{key.points.length()} points ask for a value beyond the joint's limits, the furthest at step \{step}: \{words}; motion.play holds the value at the limit",
      )
    }
  }
  out
}

///|
/// Makes a study, or changes the one that `study` names, by `motion.study`'s own parameters:
/// `name`, `steps`, `keys` (`{joint, index, points, expressions, easings, curves}`), `configs`
/// (`{step, config}`) and `params` (`{step, name, value}`); each that is given takes the place of
/// what the study has.
pub fn save(
  model : @build.Model,
  asked : Map[String, Json],
) -> Saved raise @joints.JointError {
  model.change_joints((setting, assembly, id) => {
    let studies = studies_of(assembly)
    let at = match asked.get("study") {
      None => None
      which => Some(find(studies, which))
    }
    let old = at.map(i => studies[i])
    let name = match asked.get("name") {
      Some(String(name)) => name.trim().to_owned()
      _ => ""
    }
    if name.iter().count() > 128 {
      raise @joints.JointError::Invalid("`name` must be 1…128 characters")
    }
    let steps = match asked.get("steps") {
      None => old.map_or(100, s => s.steps)
      Some(Number(n, ..)) if n >= 1.0 && n <= 100000.0 => n.round().to_int()
      _ => raise @joints.JointError::Invalid("`steps` must be 1…100000")
    }
    let keys = []
    let given = given_list(asked, "keys")
    if given is Some(items) {
      if items.length() > 1000 {
        raise @joints.JointError::Invalid("too many keys")
      }
      for item in items {
        let fields = if item is Object(fields) { fields } else { Map([]) }
        let key = key_from(setting, assembly, fields)
        if keys.search_by((k : Key) => {
            k.joint == key.joint && k.index == key.index
          })
          is Some(first) {
          let title = match asked.get("name") {
            Some(String(name)) => name
            _ => old.map_or("a new study", s => s.name)
          }
          let joint = assembly.joint(key.joint).map_or("", j => j.name)
          raise @joints.JointError::Invalid(
            "motion study `\{title}`: keys \{first + 1} and \{keys.length() + 1} both drive value \{key.index} of joint `\{joint}`; give each joint value one key",
          )
        }
        keys.push(key)
      }
    }
    let warnings = beyond_limits(assembly, keys)
    let configs = match given_list(asked, "configs") {
      Some(items) => configs_from(items)
      None => old.map_or([], s => s.configs)
    }
    let params = match given_list(asked, "params") {
      Some(items) => params_from(items)
      None => old.map_or([], s => s.params)
    }
    for c in configs {
      if c.0 > steps {
        raise @joints.JointError::Invalid(
          "configuration key step \{c.0} exceeds study steps (\{steps})",
        )
      }
    }
    for p in params {
      if p.0 > steps {
        raise @joints.JointError::Invalid(
          "parameter key step \{p.0} exceeds study steps (\{steps})",
        )
      }
    }
    let study = {
      id: old.map_or(id, s => s.id),
      name: if name != "" {
        name
      } else {
        match old {
          Some(old) => old.name
          None => {
            let mut n = 1
            while studies.any(s => s.name == "Motion Study\{n}") {
              n += 1
            }
            "Motion Study\{n}"
          }
        }
      },
      steps,
      keys: if given is Some(_) {
        keys
      } else {
        old.map_or([], s => s.keys)
      },
      configs,
      params,
    }
    if asked.contains("configs") || asked.contains("params") {
      study.check_model_keys(model)
    }
    let called = if name == "" && old is None {
      { ..study, name: "study", }
    } else {
      study
    }
    if called.curve_errors(model, setting, assembly) is [why, ..] {
      raise @joints.JointError::Invalid(why)
    }
    match at {
      Some(i) => studies[i] = study
      None => {
        if studies.length() >= 10000 {
          raise @joints.JointError::Invalid("too many motion studies")
        }
        studies.push(study)
      }
    }
    let placed = setting.as_it_is(with_studies(assembly, studies))
    (
      {
        study: study.id,
        name: study.name,
        steps,
        keys: study.keys.length(),
        warnings,
      },
      placed,
      true,
      [],
    )
  })
}

///|
/// Deletes a study, by its id or its name, and tells its name.
pub fn delete(
  model : @build.Model,
  which : Json,
) -> String raise @joints.JointError {
  model.change_joints((setting, assembly, _) => {
    let studies = studies_of(assembly)
    let gone = studies.remove(find(studies, Some(which)))
    let placed = setting.as_it_is(with_studies(assembly, studies))
    (gone.name, placed, true, [])
  })
}
