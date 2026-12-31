// Ported from crates/doc/src/drawing/dimension.rs and crates/doc/src/model_ref.rs: a dimension as
// a drawing stores it. A kind this port doesn't measure is refused by name when it is drawn.

///|
/// An edge of a body by name: the body, the feature that made it, and the placements down to it.
priv struct ModelEdge {
  body : String
  feature : UInt64
  name : String
  path : Array[UInt64]
}

///|
/// Which end of a corner's first edge it is.
priv enum EdgeEnd {
  /// The start or the end in the direction the original runs the edge.
  Either
  Alone
  Midpoint
}

///|
/// A line by name: a straight edge, or the axis of a face that is a cylinder or a cone.
priv enum ModelLine {
  Edge(ModelEdge)
  Axis(ModelEdge)
}

///|
/// A point that no corner, centre or middle is.
priv enum FoundPoint {
  /// The outermost point of a circle along the dimension's direction, on the side `high` or the
  /// other of the direction it was picked along.
  Extreme(high~ : Bool, Vec3?)
  /// Where two lines meet.
  Sharp(ModelLine, ModelLine)
  /// Where an edge crosses the section's cut, nearest to a point.
  Crossing(ModelEdge, Vec3)
}

///|
/// A point of a body: where its named edges meet, or a centre or a middle of one edge, or one that
/// is found otherwise. The last two of those name no edge here.
priv struct ModelPoint {
  body : String
  feature : UInt64
  edges : Array[String]
  path : Array[UInt64]
  centre : Bool
  end : EdgeEnd?
  found : FoundPoint?
}

///|
/// Which way a length is measured on the view.
priv enum Way {
  Horizontal
  Vertical
  Aligned
  Along(Vec2)
}

///|
priv enum Measures {
  Linear(ModelPoint, ModelPoint, Way, as_model~ : Bool)
  Length(ModelEdge, Way, as_model~ : Bool)
  Angle(ModelLine, ModelLine, as_model~ : Bool, other_side~ : Bool)
  Radial(ModelEdge, diameter~ : Bool)
  Chain(Array[ModelPoint], Way)
  Baseline(ModelPoint, Array[ModelPoint], Way)
  /// A whole cylinder's diameter between its outlines, by a face of it.
  Cylinder(ModelEdge)
  Outlines(Outline, Outline, Way)
  Faces(ModelEdge, ModelEdge, Way)
  /// A ball's diameter or radius, by a face of it.
  Sphere(ModelEdge)
  /// The angle between a cone's two outlines.
  Cone(ModelEdge)
  /// The radius of a rounded edge of a round part.
  Torus(ModelEdge)
  /// Each target's distance from an origin, as a number at the end of a leader.
  Ordinate(ModelPoint, Array[ModelPoint], Way)
  /// On a view of a body's flat pattern: between two places of it.
  FlatDistance(String, FlatRef, FlatRef, Way)
  /// The length of a straight edge or a bend line of the flat.
  FlatLength(String, FlatRef, Way)
  /// The size of a round cut-out of the flat.
  FlatRadial(String, FlatRef, diameter~ : Bool)
}

///|
priv enum Tolerance {
  PlusMinus(Double, Double)
  Limits(Double, Double)
  Fit(String)
}

///|
/// A normal dimension, an auxiliary one in parentheses, or an exact one in a box. The last two take
/// no tolerance.
pub(all) enum Role {
  Normal
  Auxiliary
  Exact
}

///|
/// How a dimension line ends.
pub(all) enum EndStyle {
  FilledArrow
  ClosedArrow
  OpenArrow
  Oblique
  Dot
  OpenCircle
  Nothing
}

///|
priv struct Dimension {
  id : UInt64
  view : UInt64
  kind : Measures
  offset : Double
  /// Where its text is, from the view's centre; on the dimension line when it has no place.
  text : Vec2?
  decimals : Int32
  override_text : String?
  text_height : Double?
  /// The denominator of its inches, 0 for a decimal; None for the drawing's choice.
  fraction : Int32?
  tolerance : Tolerance?
  role : Role
  /// What it measured when it was saved.
  last_good : Double?
  ends : (EndStyle?, EndStyle?)
  extension_from_point : Bool
}

///|
/// The denominator a stored length format asks for, 0 for a decimal.
fn read_fraction(json : Json) -> Int32 raise DrawingError {
  match json {
    String("decimal") => 0
    Object(
      { "fractional_inch": Object({ "denominator": Number(d, ..), .. }), .. },
    ) =>
      match d.to_int() {
        2 | 4 | 8 | 16 | 32 | 64 as d => d
        _ =>
          damaged(
            "a fractional dimension rounds to 1/2, 1/4, 1/8, 1/16, 1/32 or 1/64",
          )
      }
    _ => damaged("unknown length format")
  }
}

///|
fn read_end_style(json : Json) -> EndStyle raise DrawingError {
  match json {
    String("filled_arrow") => FilledArrow
    String("closed_arrow") => ClosedArrow
    String("open_arrow") => OpenArrow
    String("oblique") => Oblique
    String("dot") => Dot
    String("open_circle") => OpenCircle
    String("none") => Nothing
    _ => damaged("unknown end style of a dimension line")
  }
}

///|
/// A whole number as its feature or placement id.
fn read_number_id(json : Json) -> UInt64 raise DrawingError {
  match json {
    Number(value, repr=Some(text)) =>
      @string.parse_uint64(text) catch {
        _ => value.to_uint64()
      }
    Number(value, ..) => value.to_uint64()
    _ => damaged("an id of the model is not a number")
  }
}

///|
fn read_path(fields : Map[String, Json]) -> Array[UInt64] raise DrawingError {
  match given(fields, "path") {
    Some(json) => as_list(json, "a path of parts").map(read_number_id)
    None => []
  }
}

///|
fn read_model_edge(json : Json) -> ModelEdge raise DrawingError {
  if json is Object({ "axis": _, .. }) {
    raise NotYet("dimensions measured from an axis")
  }
  let fields = fields_of(json, "an edge of a dimension", [
    "body", "origin_feature", "name", "path",
  ])
  {
    body: as_text(needed(fields, "body"), "a body's name"),
    feature: read_number_id(needed(fields, "origin_feature")),
    name: as_text(needed(fields, "name"), "an edge's name"),
    path: read_path(fields),
  }
}

///|
/// A face by name, held as an edge is.
fn read_model_face(json : Json) -> ModelEdge raise DrawingError {
  let fields = fields_of(json, "a face of a dimension", [
    "body", "origin_feature", "name", "path",
  ])
  {
    body: as_text(needed(fields, "body"), "a body's name"),
    feature: read_number_id(needed(fields, "origin_feature")),
    name: as_text(needed(fields, "name"), "a face's name"),
    path: read_path(fields),
  }
}

///|
fn read_outline(json : Json) -> Outline raise DrawingError {
  let fields = fields_of(json, "an outline of a dimension", ["face", "side"])
  {
    face: read_model_face(needed(fields, "face")),
    far: match needed(fields, "side") {
      String("near") => false
      String("far") => true
      _ => damaged("unknown side of an outline")
    },
  }
}

///|
fn read_model_point(json : Json) -> ModelPoint raise DrawingError {
  let only = (found : FoundPoint) => {
    body: "",
    feature: 0,
    edges: [],
    path: [],
    centre: false,
    end: None,
    found: Some(found),
  }
  if json is Object({ "intersection": inner, .. }) {
    ignore(fields_of(json, "a point of a dimension", ["intersection"]))
    let f = fields_of(inner, "where two lines meet", ["a", "b"])
    return only(
      Sharp(read_model_line(needed(f, "a")), read_model_line(needed(f, "b"))),
    )
  }
  if json is Object({ "crossing": inner, .. }) {
    ignore(fields_of(json, "a point of a dimension", ["crossing"]))
    let f = fields_of(inner, "where an edge crosses a cut", ["edge", "near"])
    return only(
      Crossing(
        read_model_edge(needed(f, "edge")),
        read_direction3(needed(f, "near")),
      ),
    )
  }
  let fields = fields_of(json, "a point of a dimension", [
    "body", "origin_feature", "edges", "centre", "end_of_first", "extreme", "extreme_along",
    "path",
  ])
  let extreme : FoundPoint? = match given(fields, "extreme") {
    None => None
    Some(side) => {
      let along = given(fields, "extreme_along")
      let along = match along {
        Some(json) => Some(read_direction3(json))
        None => None
      }
      match side {
        String("low") => Some(Extreme(high=false, along))
        String("high") => Some(Extreme(high=true, along))
        _ => damaged("unknown outermost point of a circle")
      }
    }
  }
  let edges = as_list(needed(fields, "edges"), "a corner's edges").map(e => {
    as_text(e, "an edge's name")
  })
  require(!edges.is_empty(), "a corner names no edge")
  {
    body: as_text(needed(fields, "body"), "a body's name"),
    feature: read_number_id(needed(fields, "origin_feature")),
    edges,
    path: read_path(fields),
    centre: match given(fields, "centre") {
      Some(json) => as_bool(json, "a dimension's `centre`")
      None => false
    },
    end: match given(fields, "end_of_first") {
      None | Some(False) => None
      Some(True) | Some(String("start")) | Some(String("end")) => Some(Either)
      Some(String("alone")) => Some(Alone)
      Some(String("midpoint")) => Some(Midpoint)
      _ => damaged("unknown end of an edge")
    },
    found: extreme,
  }
}

///|
fn read_direction3(json : Json) -> Vec3 raise DrawingError {
  match json {
    [Number(x, ..), Number(y, ..), Number(z, ..)] => vec3(x, y, z)
    _ => damaged("three numbers are missing")
  }
}

///|
/// A line of a virtual sharp.
fn read_model_line(json : Json) -> ModelLine raise DrawingError {
  let (kind, inner) = variant_of(json, "a line of a dimension")
  match kind {
    "edge" => Edge(read_model_edge(inner))
    "axis" => Axis(read_model_face(inner))
    _ => damaged("unknown line `\{kind}` of a dimension")
  }
}

///|
/// A line of an angle: an edge as it is, or an axis.
fn read_arm(json : Json) -> ModelLine raise DrawingError {
  match json {
    Object({ "axis": face, .. }) => {
      ignore(fields_of(json, "a line of an angle", ["axis"]))
      Axis(read_model_face(face))
    }
    _ => Edge(read_model_edge(json))
  }
}

///|
fn read_way(json : Json) -> Way raise DrawingError {
  match json {
    String("horizontal") => Horizontal
    String("vertical") => Vertical
    String("aligned") => Aligned
    Object({ "along": Array([Number(x, ..), Number(y, ..)]), .. }) =>
      Along(vec2(x, y))
    _ => damaged("unknown direction of a dimension")
  }
}

///|
/// Whether a reading is the model's own length or angle, not what the view shows of it.
fn read_as_model(json : Json) -> Bool raise DrawingError {
  match json {
    String("projected") => false
    String("true") => true
    _ => damaged("unknown reading of a dimension")
  }
}

///|
fn read_measures(json : Json) -> Measures raise DrawingError {
  let (kind, inner) = variant_of(json, "a dimension's kind")
  let points = (json : Json) => {
    as_list(json, "a dimension's points").map(read_model_point)
  }
  let flag = (fields : Map[String, Json], key : String) => {
    match given(fields, key) {
      Some(json) => as_bool(json, "a dimension's `\{key}`")
      None => false
    }
  }
  match kind {
    "linear" => {
      let f = fields_of(inner, "a linear dimension", [
        "a", "b", "direction", "reading",
      ])
      Linear(
        read_model_point(needed(f, "a")),
        read_model_point(needed(f, "b")),
        read_way(needed(f, "direction")),
        as_model=read_as_model(needed(f, "reading")),
      )
    }
    "length" => {
      let f = fields_of(inner, "a length", ["edge", "direction", "reading"])
      Length(
        read_model_edge(needed(f, "edge")),
        read_way(needed(f, "direction")),
        as_model=read_as_model(needed(f, "reading")),
      )
    }
    "angle" => {
      let f = fields_of(inner, "an angle", ["a", "b", "reading", "other_side"])
      Angle(
        read_arm(needed(f, "a")),
        read_arm(needed(f, "b")),
        as_model=read_as_model(needed(f, "reading")),
        other_side=flag(f, "other_side"),
      )
    }
    "radial" => {
      let f = fields_of(inner, "a radius", ["edge", "diameter"])
      Radial(read_model_edge(needed(f, "edge")), diameter=flag(f, "diameter"))
    }
    "chain" => {
      let f = fields_of(inner, "a chain", ["points", "direction"])
      Chain(points(needed(f, "points")), read_way(needed(f, "direction")))
    }
    "baseline" => {
      let f = fields_of(inner, "a baseline set", [
        "origin", "targets", "direction",
      ])
      Baseline(
        read_model_point(needed(f, "origin")),
        points(needed(f, "targets")),
        read_way(needed(f, "direction")),
      )
    }
    "ordinate" => {
      let f = fields_of(inner, "an ordinate set", [
        "origin", "targets", "direction",
      ])
      Ordinate(
        read_model_point(needed(f, "origin")),
        points(needed(f, "targets")),
        read_way(needed(f, "direction")),
      )
    }
    "cylinder" => {
      let f = fields_of(inner, "a cylinder's diameter", ["face"])
      Cylinder(read_model_face(needed(f, "face")))
    }
    "sphere" => {
      let f = fields_of(inner, "a sphere's size", ["face"])
      Sphere(read_model_face(needed(f, "face")))
    }
    "cone" => {
      let f = fields_of(inner, "a cone's angle", ["face"])
      Cone(read_model_face(needed(f, "face")))
    }
    "torus" => {
      let f = fields_of(inner, "a rounded edge's radius", ["face"])
      Torus(read_model_face(needed(f, "face")))
    }
    "silhouettes" => {
      let f = fields_of(inner, "a dimension between outlines", [
        "a", "b", "direction",
      ])
      Outlines(
        read_outline(needed(f, "a")),
        read_outline(needed(f, "b")),
        read_way(needed(f, "direction")),
      )
    }
    "faces" => {
      let f = fields_of(inner, "a dimension between faces", [
        "a", "b", "direction",
      ])
      Faces(
        read_model_face(needed(f, "a")),
        read_model_face(needed(f, "b")),
        read_way(needed(f, "direction")),
      )
    }
    "flat_distance" => {
      let f = fields_of(inner, "a distance on a flat pattern", [
        "body", "a", "b", "direction",
      ])
      FlatDistance(
        as_text(needed(f, "body"), "a flat pattern's body"),
        read_flat_ref(needed(f, "a")),
        read_flat_ref(needed(f, "b")),
        read_way(needed(f, "direction")),
      )
    }
    "flat_length" => {
      let f = fields_of(inner, "a length on a flat pattern", [
        "body", "line", "direction",
      ])
      let line = read_flat_ref(needed(f, "line"))
      require(
        line is (FlatEdge(_, _) | FlatBendLine(_, _, ..)),
        "a flat pattern length is a straight edge's or a bend line's",
      )
      FlatLength(
        as_text(needed(f, "body"), "a flat pattern's body"),
        line,
        read_way(needed(f, "direction")),
      )
    }
    "flat_radial" => {
      let f = fields_of(inner, "a size on a flat pattern", [
        "body", "hole", "diameter",
      ])
      let hole = read_flat_ref(needed(f, "hole"))
      require(
        hole is FlatHole(_, ..),
        "a flat pattern radius or diameter is a round cut-out's",
      )
      FlatRadial(
        as_text(needed(f, "body"), "a flat pattern's body"),
        hole,
        diameter=flag(f, "diameter"),
      )
    }
    _ => damaged("unknown kind of dimension `\{kind}`")
  }
}

///|
/// The dimension a record holds.
fn Dimension::read(json : Json) -> Dimension raise DrawingError {
  let f = fields_of(json, "a dimension", [
    "id", "view", "kind", "offset_mm", "text", "decimals", "override_text", "text_height",
    "length_format", "tolerance", "role", "last_good", "from_model", "first_end",
    "second_end", "extension_from_point",
  ])
  let end = (key : String) => {
    match given(f, key) {
      Some(json) => Some(read_end_style(json))
      None => None
    }
  }
  let offset = as_number(needed(f, "offset_mm"), "a dimension's offset")
  require(is_paper_coordinate(offset), "a dimension's offset is on paper")
  let decimals = as_number(needed(f, "decimals"), "a dimension's decimals")
  require(
    decimals >= 0.0 && decimals <= 6.0 && decimals.floor() == decimals,
    "a dimension shows at most 6 decimals",
  )
  let d : Dimension = {
    id: as_id(needed(f, "id")),
    view: as_id(needed(f, "view")),
    kind: read_measures(needed(f, "kind")),
    offset,
    text: match needed(f, "text") {
      String("centred") => None
      Object({ "at": Array([Number(x, ..), Number(y, ..)]), .. }) => {
        require(
          is_paper_coordinate(x) && is_paper_coordinate(y),
          "a dimension's text is on paper",
        )
        Some(vec2(x, y))
      }
      _ => damaged("a dimension's text has no place")
    },
    decimals: decimals.to_int(),
    override_text: match given(f, "override_text") {
      Some(json) => Some(as_text(json, "a dimension's text"))
      None => None
    },
    text_height: match given(f, "text_height") {
      Some(json) => Some(as_number(json, "a text's height"))
      None => None
    },
    fraction: match given(f, "length_format") {
      Some(json) => Some(read_fraction(json))
      None => None
    },
    tolerance: match given(f, "tolerance") {
      None => None
      Some(Object({ "fit": String(fit), .. })) => Some(Fit(fit))
      Some(Object({ "plus": Number(plus, ..), "minus": Number(minus, ..), .. })) =>
        Some(PlusMinus(plus, minus))
      Some(
        Object({ "upper": Number(upper, ..), "lower": Number(lower, ..), .. }),
      ) => Some(Limits(upper, lower))
      _ => damaged("unknown tolerance of a dimension")
    },
    role: match given(f, "role") {
      None | Some(String("normal")) => Normal
      Some(String("auxiliary")) => Auxiliary
      Some(String("exact")) => Exact
      _ => damaged("unknown role of a dimension")
    },
    last_good: match given(f, "last_good") {
      Some(json) => Some(as_number(json, "a dimension's last value"))
      None => None
    },
    ends: (end("first_end"), end("second_end")),
    extension_from_point: match given(f, "extension_from_point") {
      Some(json) => as_bool(json, "a dimension's `extension_from_point`")
      None => false
    },
  }
  d.check_settings()
  d
}

///|
/// The dimensions of sheet `id` with why one can't be read, in the order they are drawn.
fn Drawing::dimensions_on(
  self : Drawing,
  id : UInt64,
) -> Array[(UInt64, Result[Dimension, DrawingError], UInt64)] {
  let out = []
  for json in self.stored("dimensions") {
    guard json is Object(fields) &&
      (Some(as_id(needed(fields, "view"))) catch { _ => None }) is Some(view) &&
      self.view(view) is Some(on) &&
      on.sheet == id else {
      continue
    }
    let read : Result[Dimension, DrawingError] = Ok(Dimension::read(json)) catch {
      e => Err(e)
    }
    out.push((view, read, stored_id(json).unwrap_or(0UL)))
  }
  let order = Array::makei(out.length(), i => i)
  let key = (i : Int32) => {
    let (view, read, _) = out[i]
    (view, if read is Ok(d) { d.id } else { 0UL })
  }
  order.sort_by((i, j) => {
    let by = key(i).compare(key(j))
    if by != 0 {
      by
    } else {
      i.compare(j)
    }
  })
  order.map(i => out[i])
}

///|
/// How the lines of a view's dimensions end unless they say otherwise.
fn Drawing::view_ends(
  self : Drawing,
  view : UInt64,
) -> EndStyle raise DrawingError {
  match self.view(view) {
    Some(view) => self.sheet_ends(view.sheet)
    None => FilledArrow
  }
}

///|
/// How dimension `d` writes its numbers, on a design in `unit`.
fn Drawing::number_style(
  self : Drawing,
  d : Dimension,
  unit : String,
) -> NumberStyle raise DrawingError {
  let (_, mm) = self.length_unit(unit)
  {
    mm,
    decimals: d.decimals,
    fraction: match (d.fraction, given(self.record, "length_format")) {
      (Some(fraction), _) => fraction
      (None, Some(json)) => read_fraction(json)
      (None, None) => 0
    },
    format: self.number_format(mm),
  }
}

///|
/// The dimension `d` as its view, whose lines are `items`, shows it, from the view's middle.
fn Drawing::dimension_items(
  self : Drawing,
  d : Dimension,
  view : ResolvedView,
  bodies : Bodies,
  items : Array[Item],
  marks : Array[(Vec2, Vec2)],
  lettering : Lettering,
  neighbours : Array[Aabb2],
) -> Laid raise DrawingError {
  let found = bodies.measured(d, view)
  let style = self.number_style(d, bodies.unit)
  let cap = match (d.text_height, given(self.record, "text_height")) {
    (Some(cap), _) => cap
    (None, Some(json)) => as_number(json, "the drawing's text height")
    (None, None) => TEXT_MM
  }
  let usual = self.view_ends(d.view)
  let on : OnView = {
    frame: bodies.view_frame(view, vec2(0.0, 0.0)),
    view,
    items,
    rotation: view.rotation,
    group: view.line_group,
    marks,
    neighbours,
  }
  let drawn = on.dimension(
    d,
    found,
    (d.ends.0.unwrap_or(usual), d.ends.1.unwrap_or(usual)),
    self.is_asme(),
    cap,
    () => {
      lettering.dimension_text(
        d.shown(found.value, style, sign?=found.sign),
        d.role is Exact,
        cap,
      )
    },
    i => {
      // The origin of an ordinate set comes before its members.
      let text = if i < 0 { "0" } else { style.length(found.members[i]) }
      lettering.text(text, cap)
    },
  )
  guard drawn is Some(laid) else {
    raise Invalid("its lines have no place on the view")
  }
  laid
}
