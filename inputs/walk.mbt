// The walk over a feature's expressions. Ported from `crates/doc/src/walk.rs` (`Walk`,
// `ExprField`, `PlaneRef`, `GeoRef`) and `crates/doc/src/params.rs` (`ExprRole`,
// `FeatureKind::inputs`, `placement_exprs`, `walk_named_inputs`).
//
// It reads the feature's JSON as `serde` does for the original: `null` is a value left
// out only where the original has an option, and the fields it does not know pass, except
// in the objects that take no others.

///|
/// A step from a value to one inside it.
#derive(Eq, Debug)
pub(all) enum Step {
  Key(String)
  At(Int32)
}

///|
/// Whether an expression is one of the feature's inputs, which take the feature's
/// parameter names in order, or a coordinate that places it, which has no name and
/// whose bare numbers are millimetres whatever the design's units.
#derive(Eq, Debug)
pub(all) enum Role {
  Value
  Placement
}

///|
/// An expression of a feature.
#derive(Eq, Debug)
pub(all) struct Input {
  label : String
  /// From the feature's object to the text, or the number, of the expression.
  path : Array[Step]
  expr : String
  kind : @expr.Kind
  role : Role
  /// False when the feature leaves the expression out and `expr` is what it means
  /// then. It has its place among the inputs all the same.
  stored : Bool
}

///|
/// The types of feature whose inputs are known: all the original has.
pub fn known_types() -> Array[String] {
  features.iter().map(feature => feature.0).collect()
}

///|
let fields_of : Map[String, Array[Field]] = Map::from_iter(features.iter())

///|
/// Every expression of a feature, its inputs and what places it, in the original's order.
/// The feature is an object of a design's `features`. A type that is not known is
/// refused: a newer version's file may have one.
///
/// The feature is read as it is saved. Two things the original does as it opens an older
/// design change the text of an input, and are the caller's: before format 62 a
/// `sheet_hem`'s `gap` meant half of what it means now, and is read as `2 * (gap)`; and a
/// parameter whose name is now a unit (`g`, `kg`, ...) is renamed, in expressions too.
pub fn inputs(feature : Json) -> Array[Input] raise InputError {
  let object = object(feature, [])
  let name = match object.get("type") {
    Some(String(name)) => name
    Some(_) => refuse([Key("type")], "expected a string")
    None => refuse([], "missing field `type`")
  }
  guard fields_of.get(name) is Some(fields) else {
    refuse([], "unknown feature type `\{name}`")
  }
  let walker = { found: [], stored: true, }
  walker.fields(fields, object, [])
  walker.found
}

///|
/// The inputs that have a parameter name in the feature's `param_names`, with it.
pub fn named(feature : Json) -> Array[(String, Input)] raise InputError {
  let values = inputs(feature).filter(input => input.role is Value)
  let names = match feature {
    { "param_names": names, .. } => array(names, [Key("param_names")])
    _ => []
  }
  let out = []
  for i, name in names {
    guard name is String(name) else {
      refuse([Key("param_names"), At(i)], "expected a string")
    }
    if name != "" && values.get(i) is Some(input) {
      out.push((name, input))
    }
  }
  out
}

///|
priv struct Walker {
  found : Array[Input]
  /// Whether what is walked is in the feature's JSON.
  mut stored : Bool
}

///|
fn below(at : Array[Step], step : Step) -> Array[Step] {
  [..at, step]
}

///|
fn object(json : Json, at : Array[Step]) -> Map[String, Json] raise InputError {
  guard json is Object(fields) else { refuse(at, "expected an object") }
  fields
}

///|
fn array(json : Json, at : Array[Step]) -> Array[Json] raise InputError {
  guard json is Array(items) else { refuse(at, "expected a list") }
  items
}

///|
fn field(
  object : Map[String, Json],
  key : String,
  at : Array[Step],
) -> Json raise InputError {
  guard object.get(key) is Some(value) else {
    refuse(at, "missing field `\{key}`")
  }
  value
}

///|
fn Walker::add(
  self : Walker,
  label : String,
  json : Json,
  kind : @expr.Kind,
  at : Array[Step],
) -> Unit raise InputError {
  guard json is String(expr) else { refuse(at, "expected an expression") }
  self.found.push({
    label,
    path: at,
    expr,
    kind,
    role: Value,
    stored: self.stored,
  })
}

///|
/// Three coordinates, each a number or an expression.
fn Walker::coordinates(
  self : Walker,
  labels : Array[String],
  json : Json,
  kind : @expr.Kind,
  at : Array[Step],
) -> Unit raise InputError {
  for i, item in exactly(json, labels.length(), at) {
    let at = below(at, At(i))
    let expr = match item {
      String(expr) => expr
      Number(value, ..) =>
        if value.is_inf() || value.is_nan() {
          refuse(at, "number out of range")
        } else {
          plain(value)
        }
      _ => refuse(at, "expected a number or an expression")
    }
    self.found.push({
      label: labels[i],
      path: at,
      expr,
      kind,
      role: Placement,
      stored: self.stored,
    })
  }
}

///|
/// A list of `count` items.
fn exactly(
  json : Json,
  count : Int32,
  at : Array[Step],
) -> Array[Json] raise InputError {
  let items = array(json, at)
  if items.length() != count {
    refuse(at, "expected a list of \{count}, not of \{items.length()}")
  }
  items
}

///|
fn Walker::fields(
  self : Walker,
  fields : Array[Field],
  object : Map[String, Json],
  at : Array[Step],
) -> Unit raise InputError {
  for field in fields {
    let { key, need, shape, } = field
    if need is Flat {
      self.shape(shape, Json::object(object), at)
      continue
    }
    let below = below(at, Key(key))
    match (object.get(key), need) {
      (None | Some(Null), May) | (None, Empty) => ()
      (None, Default(value)) => {
        self.stored = false
        self.shape(shape, value, below)
        self.stored = true
      }
      (None, _) => refuse(at, "missing field `\{key}`")
      (Some(value), _) =>
        if shape is Radius {
          self.add(radius_label(object), value, Length, below)
        } else {
          self.shape(shape, value, below)
        }
    }
  }
}

///|
/// The label of a fillet's radius, by the style beside it (`FilletStyle::radius_label`).
/// A style that is not one is refused where the walk comes to it.
fn radius_label(fillet : Map[String, Json]) -> String {
  match fillet.get("style") {
    Some({ "type": "curvature", .. }) => "Equivalent radius"
    Some({ "type": "chord", .. }) => "Chord length"
    Some({ "type": "two_distance", .. }) => "Distance 1"
    Some({ "type": "variable" | "spline", .. }) => "Start radius"
    _ => "Radius"
  }
}

///|
fn Walker::shape(
  self : Walker,
  shape : Shape,
  json : Json,
  at : Array[Step],
) -> Unit raise InputError {
  match shape {
    One(label, kind) => self.add(label, json, kind, at)
    Many(each, last, kind) => {
      let items = array(json, at)
      for i, item in items {
        let label = if i + 1 == items.length() { last } else { each }
        self.add(label, item, kind, below(at, At(i)))
      }
    }
    Each(labels, kind) =>
      for i, item in exactly(json, labels.length(), at) {
        self.add(labels[i], item, kind, below(at, At(i)))
      }
    Radius => self.add("Radius", json, Length, at)
    Mid =>
      for i, pair in array(json, at) {
        let at = below(at, At(i))
        self.add(
          "Mid radius",
          exactly(pair, 2, at)[1],
          Length,
          below(at, At(1)),
        )
      }
    Point => self.coordinates(["X", "Y", "Z"], json, Length, at)
    Direction =>
      self.coordinates(["Axis X", "Axis Y", "Axis Z"], json, Unitless, at)
    Object(fields) => self.fields(fields, object(json, at), at)
    Closed(others, fields) => {
      let object = object(json, at)
      for key in object.keys() {
        if !others.contains(key) && !fields.any(field => field.key == key) {
          refuse(at, "unknown field `\{key}`")
        }
      }
      self.fields(fields, object, at)
    }
    Tagged(tag, variants) =>
      self.shape(variants_shape(tag, variants, object(json, at), at), json, at)
    Named(variants) => self.named(variants, json, at)
    List(shape) =>
      for i, item in array(json, at) {
        self.shape(shape, item, below(at, At(i)))
      }
    Nothing => ()
    Plane => self.plane(json, at)
    Geometry => self.geometry(json, at)
    Snap => self.snap(json, at)
    Profile => self.profile(json, at)
    FlangeEdge =>
      // An edge without values of its own is only a point.
      if json is Array(_) {
        exactly(json, 3, at) |> ignore
      } else {
        self.shape(flange_edge, json, at)
      }
    CornerJoin => self.corner_join(json, at)
  }
}

///|
/// The name of the variant that an object's `tag` says it is.
fn variant(
  object : Map[String, Json],
  tag : String,
  at : Array[Step],
) -> String raise InputError {
  guard field(object, tag, at) is String(name) else {
    refuse(below(at, Key(tag)), "expected a string")
  }
  name
}

///|
fn variants_shape(
  tag : String,
  variants : Array[(String, Shape)],
  object : Map[String, Json],
  at : Array[Step],
) -> Shape raise InputError {
  let name = variant(object, tag, at)
  for variant in variants {
    if variant.0 == name {
      return variant.1
    }
  }
  unknown(name, at)
}

///|
fn[T] unknown(name : String, at : Array[Step]) -> T raise InputError {
  refuse(at, "unknown variant `\{name}`")
}

///|
fn Walker::named(
  self : Walker,
  variants : Array[(String, Shape?)],
  json : Json,
  at : Array[Step],
) -> Unit raise InputError {
  let (name, value) = match json {
    String(name) => (name, None)
    Object(object) if object.length() == 1 => {
      let mut found = ("", None)
      for name, value in object {
        found = (name, Some(value))
      }
      found
    }
    _ => refuse(at, "expected a name, or an object with one field")
  }
  for variant in variants {
    if variant.0 == name {
      match (variant.1, value) {
        (Some(shape), Some(value)) =>
          self.shape(shape, value, below(at, Key(name)))
        (None, None | Some(Null)) => ()
        (Some(_), None) => refuse(at, "`\{name}` has a value")
        (None, Some(_)) => refuse(at, "`\{name}` has no value")
      }
      return
    }
  }
  unknown(name, at)
}

///|
/// How many planes, each on the next, a walk goes through.
const MAX_PLANES : Int32 = 64

///|
/// The offsets and angles of a plane, the outermost first, and the coordinates of a
/// placed one. What else a plane is made from (edges, points, other planes) is walked for
/// its expressions only where a plane lies on it.
fn Walker::plane(
  self : Walker,
  json : Json,
  at : Array[Step],
) -> Unit raise InputError {
  let mut json = json
  let mut at = at
  for _ in 0..<MAX_PLANES {
    let plane = object(json, at)
    let one = (key, label, kind) => {
      self.add(label, field(plane, key, at), kind, below(at, Key(key)))
    }
    match variant(plane, "type", at) {
      "offset" => one("distance", "Offset", Length)
      "at_angle" => {
        one("angle", "Angle", Angle)
        self.coordinates(
          ["Axis X", "Axis Y", "Axis Z"],
          field(plane, "axis_origin", at),
          Length,
          below(at, Key("axis_origin")),
        )
      }
      "flipped" | "through_point" => ()
      "along_path" => {
        one("t", "Distance (0 to 1)", Unitless)
        return
      }
      "tangent" => {
        if !(plane.get("angle") is (None | Some(Null))) {
          one("angle", "Angle", Angle)
        }
        return
      }
      "placed" => {
        self.shape(Point, field(plane, "origin", at), below(at, Key("origin")))
        return
      }
      "origin"
      | "custom"
      | "datum"
      | "construction"
      | "midplane"
      | "two_edges"
      | "axis_point"
      | "three_points"
      | "perpendicular"
      | "square_to_line"
      | "face"
      | "sketch" => return
      name => unknown(name, at)
    }
    json = field(plane, "base", at)
    at = below(at, Key("base"))
  }
}

///|
/// A reference to geometry has the expressions of the plane it is, and no others: those of
/// a plane inside what it snaps to are none.
fn Walker::geometry(
  self : Walker,
  json : Json,
  at : Array[Step],
) -> Unit raise InputError {
  let geometry = object(json, at)
  match variant(geometry, "type", at) {
    "plane" => self.plane(field(geometry, "plane", at), below(at, Key("plane")))
    "point"
    | "datum"
    | "origin"
    | "vertex"
    | "edge"
    | "placed_edge"
    | "face"
    | "world"
    | "axis"
    | "construct_point"
    | "sketch_point"
    | "sketch_curve"
    | "sketch_plane"
    | "snap" => ()
    name => unknown(name, at)
  }
}

///|
/// The expressions of the plane a joint's origin is on.
fn Walker::snap(
  self : Walker,
  json : Json,
  at : Array[Step],
) -> Unit raise InputError {
  let mut json = json
  let mut at = at
  while true {
    let snap = object(json, at)
    match variant(snap, "type", at) {
      "plane" => {
        self.plane(field(snap, "plane", at), below(at, Key("plane")))
        return
      }
      "between_faces" => {
        guard snap.get("snap") is Some(inner) && !(inner is Null) else {
          return
        }
        json = inner
        at = below(at, Key("snap"))
      }
      "frame"
      | "face_center"
      | "circle_center"
      | "edge"
      | "point"
      | "axis"
      | "sketch_point" => return
      name => unknown(name, at)
    }
  }
}

///|
/// How a corner join's panels meet, and its gap (`CornerJoinParams`). The overlap only
/// counts, and only has a name, for a partial overlap.
fn Walker::corner_join(
  self : Walker,
  json : Json,
  at : Array[Step],
) -> Unit raise InputError {
  let join = object(json, at)
  let partial = match join.get("kind") {
    None | Some(Null) | Some("butt") | Some("full_overlap") => false
    Some("partial_overlap") => true
    // What builds between two releases saved for `butt`, and an upgrade step puts right
    // (`format/v99/corner-join-rip.rs`).
    Some("miter") => false
    Some(String(name)) => unknown(name, below(at, Key("kind")))
    Some(_) => refuse(below(at, Key("kind")), "expected a string")
  }
  let optional = (key, label) => {
    if join.get(key) is Some(value) && !(value is Null) {
      self.add(label, value, Length, below(at, Key(key)))
    }
  }
  if partial {
    optional("overlap", "Overlap")
  }
  optional("gap", "Corner Gap")
}
