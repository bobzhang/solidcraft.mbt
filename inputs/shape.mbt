// What a field of a feature is, for the walk over its expressions. Ported from the
// roles of `#[walk(...)]` in `crates/derive/src/lib.rs`.

///|
/// What the JSON of a field holds.
priv enum Shape {
  /// An expression, with its label.
  One(String, @expr.Kind)
  /// A list of expressions: the label of each, and the label of the last.
  Many(String, String, @expr.Kind)
  /// As many expressions as labels.
  Each(Array[String], @expr.Kind)
  /// A fillet's radius, whose label its style gives.
  Radius
  /// A variable fillet's radii in between: pairs of a position and an expression.
  Mid
  /// A point's coordinates, expressions or numbers. They place the feature.
  Point
  /// A direction's components, as a point's coordinates.
  Direction
  /// An object with these fields. Fields that hold no expression are not in the table.
  Object(Array[Field])
  /// An object that may have no other fields than these and the ones named.
  Closed(Array[String], Array[Field])
  /// An object whose field, the first here, says which of the variants it is.
  Tagged(String, Array[(String, Shape)])
  /// The name of a variant, or an object with that name as its one key (`Some`).
  Named(Array[(String, Shape?)])
  List(Shape)
  /// Something without expressions.
  Nothing
  Plane
  Geometry
  /// Where a joint's origin snaps to.
  Snap
  /// A built-in profile's dimensions.
  Profile
  /// An edge of a flange, a bare point or an object.
  FlangeEdge
  /// How two flanges meet at a corner.
  CornerJoin
}

///|
priv struct Field {
  key : String
  need : Need
  shape : Shape
}

///|
/// What a field that is not there means.
priv enum Need {
  /// The feature can't be read.
  Must
  /// None, as `null` does.
  May
  /// Nothing to walk, but `null` can't be read.
  Empty
  /// This.
  Default(Json)
  /// The shape's fields are among the object's own.
  Flat
}

///|
fn must(key : String, shape : Shape) -> Field {
  { key, need: Must, shape, }
}

///|
fn may(key : String, shape : Shape) -> Field {
  { key, need: May, shape, }
}

///|
fn empty(key : String, shape : Shape) -> Field {
  { key, need: Empty, shape, }
}

///|
fn list(key : String, shape : Shape) -> Field {
  empty(key, List(shape))
}

///|
fn or(key : String, shape : Shape, default : Json) -> Field {
  { key, need: Default(default), shape, }
}

///|
fn length(key : String, label : String) -> Field {
  must(key, One(label, Length))
}

///|
fn angle(key : String, label : String) -> Field {
  must(key, One(label, Angle))
}

///|
fn number(key : String, label : String) -> Field {
  must(key, One(label, Unitless))
}

///|
fn may_length(key : String, label : String) -> Field {
  may(key, One(label, Length))
}

///|
fn may_angle(key : String, label : String) -> Field {
  may(key, One(label, Angle))
}

///|
fn may_number(key : String, label : String) -> Field {
  may(key, One(label, Unitless))
}
