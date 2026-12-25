// Motion studies: joints follow keys along a line of steps. Ported from the studies of
// `crates/doc/src/motion.rs` and `crates/engine/src/cmd/motion.rs`.

///|
/// How a value goes from one point of a key to the next.
#derive(Eq, Debug)
pub(all) enum Easing {
  Linear
  EaseIn
  EaseOut
  EaseInOut
  /// The first point's value up to the second.
  Step
}

///|
/// The name it is saved by.
pub fn Easing::name(self : Easing) -> String {
  match self {
    Linear => "linear"
    EaseIn => "ease_in"
    EaseOut => "ease_out"
    EaseInOut => "ease_in_out"
    Step => "step"
  }
}

///|
fn Easing::named(name : Json) -> Easing? {
  match name {
    "linear" => Some(Linear)
    "ease_in" => Some(EaseIn)
    "ease_out" => Some(EaseOut)
    "ease_in_out" => Some(EaseInOut)
    "step" => Some(Step)
    _ => None
  }
}

///|
/// How far along the values are at `t` of the way between two points.
fn Easing::at(self : Easing, t : Double) -> Double {
  let t = t.clamp(min=0.0, max=1.0)
  match self {
    Linear => t
    EaseIn => t * t
    EaseOut => 1.0 - (1.0 - t) * (1.0 - t)
    EaseInOut => t * t * (3.0 - 2.0 * t)
    Step => if t >= 1.0 { 1.0 } else { 0.0 }
  }
}

///|
/// One value of a joint along a study.
#derive(Eq, Debug)
pub(all) struct Key {
  joint : UInt64
  index : Int32
  /// Steps with the values there, in radians and mm. The first and last hold beyond them.
  points : Array[(Double, Double)]
  /// The expressions the values follow, point by point.
  exprs : Array[String?]
  /// Between each point and the next.
  easings : Array[Easing]
  /// Formulas over `step` and `t`, 0 to 1 of the way, in place of an easing.
  curves : Array[String?]
}

///|
/// A study.
#derive(Eq, Debug)
pub(all) struct Study {
  id : UInt64
  name : String
  steps : Int32
  keys : Array[Key]
  /// Rows of the configuration table switched to at steps.
  configs : Array[(Int32, String)]
  /// Parameters given another expression at steps.
  params : Array[(Int32, String, String)]
}

///|
fn list_of(fields : Map[String, Json], name : String) -> Array[Json] {
  if fields.get(name) is Some(Array(items)) {
    items
  } else {
    []
  }
}

///|
fn text_of(fields : Map[String, Json], name : String) -> String {
  if fields.get(name) is Some(String(text)) {
    text
  } else {
    ""
  }
}

///|
fn number_of(fields : Map[String, Json], name : String) -> Double {
  if fields.get(name) is Some(Number(n, ..)) {
    n
  } else {
    0.0
  }
}

///|
fn texts_or_none(items : Array[Json]) -> Array[String?] {
  items.map(item => if item is String(text) { Some(text) } else { None })
}

///|
fn Key::read(fields : Map[String, Json]) -> Key {
  {
    joint: number_of(fields, "joint").to_uint64(),
    index: number_of(fields, "index").to_int(),
    points: list_of(fields, "points").filter_map(point => {
      if point is Array([Number(step, ..), Number(value, ..)]) {
        Some((step, value))
      } else {
        None
      }
    }),
    exprs: texts_or_none(list_of(fields, "exprs")),
    easings: list_of(fields, "easings").map(name => {
      Easing::named(name).unwrap_or(Linear)
    }),
    curves: texts_or_none(list_of(fields, "curves")),
  }
}

///|
/// Without what says nothing at the end of its lists.
fn Key::tidy(self : Key) -> Key {
  let between = (self.points.length() - 1).max(0)
  let easings = self.easings.iter().take(between).to_array()
  while easings.last() is Some(Linear) {
    ignore(easings.pop())
  }
  let trimmed = (texts : Array[String?], n : Int32) => {
    let out = texts.iter().take(n).to_array()
    while out.last() is Some(None) {
      ignore(out.pop())
    }
    out
  }
  {
    ..self,
    exprs: trimmed(self.exprs, self.points.length()),
    easings,
    curves: trimmed(self.curves, between),
  }
}

///|
fn Key::to_json(self : Key) -> Json {
  let texts = (list : Array[String?]) => {
    Json::array(
      list.map(text => {
        match text {
          Some(text) => Json::string(text)
          None => Json::null()
        }
      }),
    )
  }
  let out : Map[String, Json] = {
    "joint": Json::number(self.joint.to_double()),
    "index": Json::number(self.index.to_double()),
    "points": Json::array(
      self.points.map(p => Json::array([Json::number(p.0), Json::number(p.1)])),
    ),
  }
  if !self.exprs.is_empty() {
    out["exprs"] = texts(self.exprs)
  }
  if !self.easings.is_empty() {
    out["easings"] = Json::array(self.easings.map(e => Json::string(e.name())))
  }
  if !self.curves.is_empty() {
    out["curves"] = texts(self.curves)
  }
  Json::object(out)
}

///|
fn Study::read(fields : Map[String, Json]) -> Study {
  let objects = (name : String) => {
    list_of(fields, name).filter_map(item => {
      if item is Object(item) {
        Some(item)
      } else {
        None
      }
    })
  }
  let step = (item : Map[String, Json]) => number_of(item, "step").to_int()
  {
    id: number_of(fields, "id").to_uint64(),
    name: text_of(fields, "name"),
    steps: number_of(fields, "steps").to_int(),
    keys: objects("keys").map(Key::read),
    configs: objects("configs").map(c => (step(c), text_of(c, "config"))),
    params: objects("params").map(p => {
      (step(p), text_of(p, "name"), text_of(p, "value"))
    }),
  }
}

///|
fn Study::to_json(self : Study) -> Json {
  let out : Map[String, Json] = {
    "id": Json::number(self.id.to_double()),
    "name": Json::string(self.name),
    "steps": Json::number(self.steps.to_double()),
    "keys": Json::array(self.keys.map(Key::to_json)),
  }
  if !self.configs.is_empty() {
    out["configs"] = Json::array(
      self.configs.map(c => {
        "step": Json::number(c.0.to_double()),
        "config": Json::string(c.1),
      }),
    )
  }
  if !self.params.is_empty() {
    out["params"] = Json::array(
      self.params.map(p => {
        "step": Json::number(p.0.to_double()),
        "name": Json::string(p.1),
        "value": Json::string(p.2),
      }),
    )
  }
  Json::object(out)
}

///|
/// The studies of an assembly, as saved.
fn studies_of(assembly : @joints.Assembly) -> Array[Study] {
  list_of(assembly.rest, "studies").filter_map(item => {
    if item is Object(fields) {
      Some(Study::read(fields))
    } else {
      None
    }
  })
}

///|
fn with_studies(
  assembly : @joints.Assembly,
  studies : Array[Study],
) -> @joints.Assembly {
  let rest = assembly.rest.copy()
  if studies.is_empty() {
    rest.remove("studies")
  } else {
    rest["studies"] = Json::array(studies.map(Study::to_json))
  }
  { ..assembly, rest, }
}

///|
/// Whether the study changes the model itself, not only where joints are.
pub fn Study::changes_model(self : Study) -> Bool {
  !self.configs.is_empty() || !self.params.is_empty()
}

///|
/// The configuration at `step`, if the study has switched to one.
fn Study::config_at(self : Study, step : Double) -> String? {
  let mut out = None
  for c in self.configs {
    if c.0.to_double() <= step + 1.0e-9 {
      out = Some(c.1)
    }
  }
  out
}

///|
/// The parameters given at `step`, by name.
fn Study::params_at(self : Study, step : Double) -> Array[(String, String)] {
  let found : Map[String, String] = Map([])
  for p in self.params {
    if p.0.to_double() <= step + 1.0e-9 {
      found[p.1] = p.2
    }
  }
  let out = found.to_array()
  out.sort_by((a, b) => a.0.lexical_compare(b.0))
  out
}

///|
/// The key's value at `step`, by its easings.
fn Key::value_at(self : Key, step : Double) -> Double? {
  guard self.points is [first, ..] && self.points.last() is Some(last) else {
    return None
  }
  if step <= first.0 {
    return Some(first.1)
  }
  if step >= last.0 {
    return Some(last.1)
  }
  for i in 0..<(self.points.length() - 1) {
    let (a, b) = (self.points[i], self.points[i + 1])
    if step >= a.0 && step <= b.0 {
      return Some(self.between(i, step, a, b))
    }
  }
  None
}

///|
fn Key::between(
  self : Key,
  i : Int32,
  step : Double,
  a : (Double, Double),
  b : (Double, Double),
) -> Double {
  if b.0 - a.0 < 1.0e-12 {
    return b.1
  }
  let u = (step - a.0) / (b.0 - a.0)
  a.1 + (b.1 - a.1) * self.easings.get(i).unwrap_or(Linear).at(u)
}

///|
fn Key::has_curves(self : Key) -> Bool {
  self.curves.any(c => c is Some(_))
}

///|
/// The same, with the formulas (`value_at_with`).
fn Key::value_with(
  self : Key,
  step : Double,
  setting : @joints.Setting,
  study : String,
  joint : @joints.Joint?,
) -> Double? raise @joints.JointError {
  if !self.has_curves() {
    return self.value_at(step)
  }
  guard self.points is [first, ..] && self.points.last() is Some(last) else {
    return None
  }
  let between = self.points.length() - 1
  if step < first.0 || between < 1 {
    return Some(first.1)
  }
  if step > last.0 {
    return Some(last.1)
  }
  let mut at = between - 1
  for i in 0..<between {
    let (a, b) = (self.points[i], self.points[i + 1])
    if step >= a.0 && (step < b.0 || (i + 1 == between && step <= b.0)) {
      at = i
      break
    }
  }
  let (a, b) = (self.points[at], self.points[at + 1])
  if self.curves.get(at) is Some(Some(formula)) {
    let t = if b.0 - a.0 < 1.0e-12 {
      1.0
    } else {
      ((step - a.0) / (b.0 - a.0)).clamp(min=0.0, max=1.0)
    }
    return Some(
      curve_value(setting, study, joint, self.index, step, t, formula),
    )
  }
  Some(self.between(at, step, a, b))
}

///|
/// A formula's value `t` of the way between two points (`eval_curve`).
fn curve_value(
  setting : @joints.Setting,
  study : String,
  joint : @joints.Joint?,
  index : Int32,
  step : Double,
  t : Double,
  formula : String,
) -> Double raise @joints.JointError {
  let angle = joint is Some(j) && j.kind.is_angle(index)
  let where_ = "motion study \{study}: joint \{joint.map_or("?", j => j.name)} step \{step} `\{formula}`"
  let value = @expr.eval_with_vars(
    formula,
    [("step", @expr.Value::num(step)), ("t", @expr.Value::num(t))],
    setting.parameter,
  ).to_kind(if angle { Angle } else { Length }) catch {
    ExprError(why) => raise Invalid("\{where_}: expression: \{why}")
  }
  usable(value, where_)
}

///|
fn usable(value : Double, where_ : String) -> Double raise @joints.JointError {
  // No number compares as smaller.
  if value.abs() < 1.0e9 {
    value
  } else {
    raise Invalid("\{where_} gives \{value}")
  }
}

///|
/// The key's points with their expressions worked out anew; `failed` is given each that can't be,
/// which then keeps its number.
fn Key::expressed(
  self : Key,
  setting : @joints.Setting,
  study : String,
  joint : @joints.Joint?,
  failed : (@joints.JointError) -> Unit raise @joints.JointError,
) -> Array[(Double, Double)] raise @joints.JointError {
  guard joint is Some(j) && self.index < j.kind.count() else {
    return self.points
  }
  let kind : @expr.Kind = if j.kind.is_angle(self.index) {
    Angle
  } else {
    Length
  }
  let out = []
  for i, p in self.points {
    guard self.exprs.get(i) is Some(Some(e)) else {
      out.push(p)
      continue
    }
    let where_ = "motion study \{study}: joint \{j.name} step \{p.0} `\{e}`"
    let value = try
      usable(
        (setting.eval)(e, kind) catch {
          why =>
            raise @joints.JointError::Invalid("\{where_}: \{why.message()}")
        },
        where_,
      )
    catch {
      why => {
        failed(why)
        p.1
      }
    } noraise {
      value => value
    }
    out.push((p.0, value))
  }
  out
}

///|
/// Which configuration and parameters it has at `step`, as a key.
fn Study::state_at(self : Study, step : Double) -> String {
  let params = self
    .params_at(step)
    .map(p => Json::array([Json::string(p.0), Json::string(p.1)]))
  Json::array([
    self.config_at(step).map_or(Json::null(), name => Json::string(name)),
    Json::array(params),
  ]).stringify()
}

///|
/// What is wrong with the study's formulas, tried halfway between their points
/// (`study_curve_errors_keyed`).
fn Study::curve_errors(
  self : Study,
  model : @build.Model,
  setting : @joints.Setting,
  assembly : @joints.Assembly,
) -> Array[String] {
  let out = []
  // By the configuration and the parameters a study that changes the model has there.
  let states : Map[String, Result[@joints.Setting, String]] = Map([])
  for key in self.keys {
    guard assembly.joint(key.joint) is Some(j) && key.index < j.kind.count() else {
      continue
    }
    for i in 0..<(key.points.length() - 1) {
      if key.curves.get(i) is Some(Some(formula)) {
        let middle = 0.5 * (key.points[i].0 + key.points[i + 1].0)
        let state = self.state_at(middle)
        let setting = match states.get(state) {
          Some(Ok(setting)) => setting
          Some(Err(_)) => continue
          None =>
            if !self.changes_model() {
              states[state] = Ok(setting)
              setting
            } else {
              try {
                let trial = model.design.copy() catch {
                  e => raise in_joint_words(e)
                }
                self.apply_model_keys(trial, middle)
                let parameter = @build.parameters_of(trial) catch {
                  e => raise in_joint_words(e)
                }
                { ..setting, parameter, }
              } catch {
                e => {
                  states[state] = Err(e.message())
                  out.push(
                    "motion study \{self.name}: step \{middle}: \{e.message()}",
                  )
                  continue
                }
              } noraise {
                setting => {
                  states[state] = Ok(setting)
                  setting
                }
              }
            }
        }
        ignore(
          curve_value(
            setting,
            self.name,
            Some(j),
            key.index,
            middle,
            0.5,
            formula,
          ),
        ) catch {
          e => out.push(e.message())
        }
      }
    }
  }
  out
}
