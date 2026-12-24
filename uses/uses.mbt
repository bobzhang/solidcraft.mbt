// Where a design holds expressions that read parameters, outside its features' inputs and
// its sketches. Ported from `crates/doc/src/params.rs` (`param_users`,
// `ParamUser::describe`, `rename_param_with`, `apply_parameter_rename`), which walks the
// records of `config.rs`, `joints.rs`, `motion.rs`, `assembly.rs`, `sheet.rs`,
// `plastic.rs`, `canvas.rs` and `metadata.rs` there.
//
// Not here: the inputs and placements of features, what a sketch holds, and the lists
// `params`, `text_params`, `param_comments`, `favorites` and `param_names`.

///|
/// Raised for a design that is damaged where a place would be. It shows as its message.
#derive(Eq, Debug)
pub(all) suberror UsesError {
  Invalid(String)
}

///|
pub impl Show for UsesError with fn output(self, logger) {
  let Invalid(why) = self
  logger.write_string(why)
}

///|
pub extend UsesError with Show::{to_string}

///|
/// A step of a path in a JSON document: into the field of an object, or the item of a
/// list.
#derive(Eq, Hash, Debug)
pub(all) enum Step {
  Key(String)
  At(Int32)
}

///|
/// How a place names parameters. The original reads some places one way to say who uses a
/// parameter (`param_users`) and another to rename it, so each kind says both.
#derive(Eq, Debug)
pub(all) enum Reads {
  /// An expression.
  Numeric
  /// The value a configuration or a motion study gives a parameter: an expression. A
  /// renamed text parameter is left as it is in it.
  NumericOverride
  /// The formula of a motion study's curve: an expression in which `step` and `t` are its
  /// own variables, whatever parameters are called.
  Curve
  /// Words built from parameters (`'M' + number(size)`).
  Text
  /// The name of a parameter, and nothing else.
  Name
  /// The field of a sheet metal or plastic rule: an expression in which `Thickness` is the
  /// rule's own, but in the field `thickness`.
  RuleField(String)
  /// Words a motion study gives a text parameter. They are renamed as `Text`, but the
  /// original looks for users in them as in an expression.
  TextOverride
  /// A text as typed that a motion study gives a text parameter. Renaming leaves it, but
  /// the original looks for users in it as in an expression.
  TypedOverride
  /// An expression that is renamed as `Numeric`, but that the original does not look in
  /// for users.
  UnlistedNumeric
  /// Words that are renamed as `Text`, but that the original does not look in for users.
  UnlistedText
}

///|
/// A place in a design that holds a text which may read parameters.
#derive(Eq, Debug)
pub(all) struct Place {
  /// From the root of the document.
  path : Array[Step]
  /// The text there.
  text : String
  reads : Reads
  /// Who reads it, as `ParamUser::describe` says it: `joint Hinge (angle)`.
  user : String
}

///|
/// Whether the original lists this place as a user of the parameter `name`. For `Text` the
/// answer is always no: the caller has to look at its words, with `references` of the
/// package `paramtext`.
pub fn Place::reads_parameter(self : Place, name : String) -> Bool {
  match self.reads {
    Numeric | NumericOverride | TextOverride | TypedOverride =>
      refers(self.text, name)
    Curve => name != "step" && name != "t" && refers(self.text, name)
    Name => self.text == name
    RuleField(field) => rule_refers(field, self.text, name)
    Text | UnlistedNumeric | UnlistedText => false
  }
}

///|
fn refers(text : String, name : String) -> Bool {
  @expr.references(text).contains(name)
}

///|
/// In a rule `Thickness` is the rule's own, but where that itself is given.
fn rule_refers(field : String, text : String, name : String) -> Bool {
  (field == "thickness" || name != "Thickness") && refers(text, name)
}

///|
/// Every place of a design that may read parameters, in the order `param_users` looks at
/// them. `texts` are the names of the design's text parameters.
///
/// A place is there whatever its text reads, except where a text is only sometimes an
/// expression: the size of a thread is a place when its words name a parameter and it is
/// not itself a thread (`M8`), and the cell of a text parameter when it is built from
/// parameters.
///
/// Raises where a value that is needed is of the wrong kind. What is missing is passed
/// over, as older designs lack fields that newer ones have.
pub fn places(
  document : Json,
  texts : @set.Set[String],
) -> Array[Place] raise UsesError {
  let root = Node::root(document)
  let out = []
  let joints = joints_by_id(root)
  let namespaces = namespaces(root)
  configuration_places(root, texts, namespaces, out)
  for feature in root.list("features") {
    thread_size_place(feature, out)
    capture_places(feature, joints, out)
  }
  if root.field("assembly") is Some(assembly) {
    joint_places(assembly, out)
    link_places(assembly, joints, out)
    trace_places(assembly, joints, out)
    study_step_places(assembly, joints, out)
    curve_places(assembly, joints, out)
    study_parameter_places(assembly, texts, out)
  }
  metadata_places(root, out)
  move_places(root, out)
  sheet_places(root, out)
  plastic_places(root, out)
  plane_places(root, out)
  out
}

///|
/// The users among `places` for which `reads` holds, as the original lists them: a
/// configuration rule and the parameter of a motion study once each, and the moves of an
/// occurrence once each and in alphabetical order; every other place by itself.
pub fn users(
  places : ArrayView[Place],
  reads : (Place) -> Bool,
) -> Array[String] {
  let out = []
  let mut group : ArrayView[Step] = []
  let mut first = 0
  for place in places {
    guard reads(place) else { continue }
    let its = group_of(place.path)
    if its.is_empty() || its != group {
      group = its
      first = out.length()
      out.push(place.user)
      continue
    }
    if out[first:].contains(place.user) {
      continue
    }
    let mut at = out.length()
    while at > first && place.user.lexical_compare(out[at - 1]) < 0 {
      at -= 1
    }
    out.insert(at, place.user)
  }
  out
}

///|
/// The part of a path that places listed together have in common, or nothing.
fn group_of(path : Array[Step]) -> ArrayView[Step] {
  match path {
    [Key("configs"), Key("rules"), At(_), ..] => path[:3]
    [Key("occurrences"), At(_), ..] => path[:2]
    [Key("assembly"), Key("studies"), At(_), Key("params"), At(_), ..] =>
      path[:5]
    _ => []
  }
}
