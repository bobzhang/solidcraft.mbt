// Ported from crates/engine/src/cmd/drawing_dimension.rs (drawing.dimension.edit) and the checks of a
// dimension's settings in crates/doc/src/drawing/dimension.rs.

///|
/// Changes of a dimension; what is `None` stays. `Some(None)` takes a setting of its own away, so
/// that the drawing's or the sheet's holds again.
pub(all) struct DimensionChanges {
  /// The dimension line's distance on paper, positive above or left on the view's own axes.
  offset_mm : Double?
  /// Its text's place from the view's centre on paper, or the middle of its line.
  text_at : Vec2??
  decimals : Int32?
  text_height_mm : Double??
  length_format : LengthFormat??
  /// Its text, in which `{value}` is the measured number; "" shows the number again.
  override_text : String?
  /// How its lines end at the first thing it measures from, and at the other end.
  first_end : EndStyle??
  second_end : EndStyle??
  /// In the drawing's unit, or in degrees for an angle.
  tolerance : @sketch.DimensionTolerance??
  role : Role?
  /// `aligned`, `horizontal` or `vertical`.
  direction : String?
  /// Whether a length or an angle is the model's own, not what the view shows of it.
  as_model : Bool?
  /// Of an angle: the other one between its lines.
  other_side : Bool?
  /// Of a circle: its diameter, or its radius.
  diameter : Bool?
  /// The numbers of a set's targets to take out, from 0.
  remove_targets : Array[Int32]
  /// Corners to put after a set's other targets.
  add_targets : Array[Picked]
}

///|
/// No changes, for `{ ..DimensionChanges::none(), decimals: … }`.
pub fn DimensionChanges::none() -> DimensionChanges {
  {
    offset_mm: None,
    text_at: None,
    decimals: None,
    text_height_mm: None,
    length_format: None,
    override_text: None,
    first_end: None,
    second_end: None,
    tolerance: None,
    role: None,
    direction: None,
    as_model: None,
    other_side: None,
    diameter: None,
    remove_targets: [],
    add_targets: [],
  }
}

///|
fn EndStyle::to_json(self : EndStyle) -> Json {
  match self {
    FilledArrow => "filled_arrow"
    ClosedArrow => "closed_arrow"
    OpenArrow => "open_arrow"
    Oblique => "oblique"
    Dot => "dot"
    OpenCircle => "open_circle"
    Nothing => "none"
  }
}

///|
fn LengthFormat::to_json(self : LengthFormat) -> Json {
  match self {
    Decimal => "decimal"
    FractionalInch(denominator) =>
      { "fractional_inch": { "denominator": number(denominator.to_double()) } }
  }
}

///|
/// The drawing with dimension `id` changed. What it measures stays, a set's targets aside. One that
/// can't be measured after the change is refused.
pub fn Drawing::change_dimension(
  self : Drawing,
  id : UInt64,
  changes : DimensionChanges,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  self.changed_dimension(id, record => {
    let d = Dimension::read(Json::object(record))
    let view = self.resolve(d.view)
    let bodies = self.source_bodies(view, () => Ok(bodies))
    let put = (key : String, value : Json?) => {
      match value {
        Some(value) => record[key] = value
        None => record.remove(key)
      }
    }
    if changes.length_format is Some(format) {
      put("length_format", format.map(f => f.to_json()))
    }
    if changes.offset_mm is Some(offset) {
      record["offset_mm"] = number(offset)
    }
    if changes.text_at is Some(at) {
      record["text"] = match at {
        Some(at) => { "at": [number(at.x), number(at.y)] }
        None => "centred"
      }
    }
    if changes.decimals is Some(decimals) {
      record["decimals"] = number(decimals.to_double())
    }
    if changes.override_text is Some(text) {
      put(
        "override_text",
        if text == "" {
          None
        } else {
          Some(Json::string(text))
        },
      )
    }
    if changes.text_height_mm is Some(height) {
      if height is Some(height) {
        check_own_text_height(height)
      }
      put("text_height", height.map(number))
    }
    if changes.tolerance is Some(tolerance) {
      let (_, mm) = self.length_unit(bodies.unit)
      put(
        "tolerance",
        match tolerance {
          Some(tolerance) => Some(d.kind.tolerance_json(tolerance, mm))
          None => None
        },
      )
    }
    if changes.role is Some(role) {
      put(
        "role",
        match role {
          Normal => None
          Auxiliary => Some("auxiliary")
          Exact => Some("exact")
        },
      )
    }
    if changes.first_end is Some(end) {
      put("first_end", end.map(e => e.to_json()))
    }
    if changes.second_end is Some(end) {
      put("second_end", end.map(e => e.to_json()))
    }
    let kind = d.kind.changed(changes)
    if kind is Some(kind) {
      record["kind"] = kind.to_json()
      // Read by its names, not by what it measured before.
      record.remove("last_good")
      let found = bodies.measured_as_named(
        Dimension::read(Json::object(record)),
        view,
      )
      record["last_good"] = number(found.value)
      bodies.check_anchors(id, kind, found, view)
    }
  })
}

///|
/// A tolerance given in units of `mm` millimetres, or in degrees, as it is stored.
fn Measures::tolerance_json(
  self : Measures,
  tolerance : @sketch.DimensionTolerance,
  mm : Double,
) -> Json raise DrawingError {
  match self {
    Chain(_, _) =>
      raise Invalid("a chain shows its members' numbers, never a tolerance")
    Baseline(_, _, _) | Ordinate(_, _, _) =>
      raise Invalid("a set shows each target's number, never a tolerance")
    _ => ()
  }
  let is_angle = self.is_angle()
  let own = (v : Double) => {
    if is_angle {
      v * (PI / 180.0)
    } else {
      v / (1.0 / mm)
    }
  }
  let tolerance : @sketch.DimensionTolerance = match tolerance {
    PlusMinus(plus~, minus~) => PlusMinus(plus=own(plus), minus=own(minus))
    Limits(upper~, lower~) => Limits(upper=own(upper), lower=own(lower))
    Fit(fit) => Fit(fit)
  }
  tolerance.validate(is_angle) catch {
    Invalid(why) => raise Invalid(why)
    _ => raise Invalid("it is no tolerance")
  }
  match tolerance {
    PlusMinus(plus~, minus~) => { "plus": number(plus), "minus": number(minus) }
    Limits(upper~, lower~) => { "upper": number(upper), "lower": number(lower) }
    Fit(fit) => { "fit": Json::string(fit) }
  }
}

///|
/// Whether it ends at the outermost point of a circle or an arc, found along its direction.
fn Measures::at_an_outermost_point(self : Measures) -> Bool {
  let points = match self {
    Linear(a, b, _, ..) => [a, b]
    Chain(points, _) => points
    Baseline(origin, targets, _) | Ordinate(origin, targets, _) =>
      [origin, ..targets]
    _ => []
  }
  points.iter().any(p => p.found is Some(Extreme(_, ..)))
}

///|
/// What it measures with the direction, reading, side, size and targets of `changes`; None when
/// that is the same.
fn Measures::changed(
  self : Measures,
  changes : DimensionChanges,
) -> Measures? raise DrawingError {
  let { direction, as_model, other_side, diameter, .. } = changes
  let targets = !(changes.remove_targets.is_empty() &&
    changes.add_targets.is_empty())
  if targets && !(self is (Baseline(_, _, _) | Ordinate(_, _, _))) {
    raise Invalid("`targets` is a set's")
  }
  if diameter is Some(_) && !(self is (Radial(_, ..) | FlatRadial(_, _, ..))) {
    raise Invalid("`diameter` is a radial dimension's")
  }
  if direction is None &&
    as_model is None &&
    other_side is None &&
    diameter is None &&
    !targets {
    return None
  }
  let way = (now : Way) => {
    match direction {
      None => now
      Some("aligned") => Aligned
      Some("horizontal") => Horizontal
      Some("vertical") => Vertical
      Some(other) => raise Invalid("a dimension has no direction `\{other}`")
    }
  }
  let refuse = (why : String, also : Bool) => {
    if also || as_model is Some(_) || other_side is Some(_) {
      raise Invalid(why)
    }
  }
  let directed = direction is Some(_)
  let points = (now : Array[ModelPoint], least : Int32, named : String) => {
    let most = MAX_SET
    let gone = Set([])
    for at in changes.remove_targets {
      if at < 0 || at >= now.length() {
        raise Invalid(
          "`targets.remove` numbers this set's targets, 0 to \{now.length() - 1}",
        )
      }
      if gone.contains(at) {
        raise Invalid("`targets.remove` names each target once")
      }
      gone.insert(at)
    }
    let count = now.length() - gone.length() + changes.add_targets.length()
    require(
      count >= least && count <= most,
      "\{named} has \{least} to \{most} targets",
    )
    let kept = []
    for i, p in now {
      if !gone.contains(i) {
        kept.push(p)
      }
    }
    for p in changes.add_targets {
      kept.push(p.corner())
    }
    kept
  }
  let next : Measures = match self {
    Linear(a, b, now, as_model=own) => {
      require(other_side is None, "`other_side` is an angle's")
      Linear(a, b, way(now), as_model=as_model.unwrap_or(own))
    }
    Length(edge, now, as_model=own) => {
      require(other_side is None, "`other_side` is an angle's")
      Length(edge, way(now), as_model=as_model.unwrap_or(own))
    }
    Angle(a, b, as_model=own, other_side=side) => {
      require(
        !directed,
        "an angle has no `direction`: it measures between its lines",
      )
      Angle(
        a,
        b,
        as_model=as_model.unwrap_or(own),
        other_side=other_side.unwrap_or(side),
      )
    }
    Radial(edge, diameter=own) => {
      refuse(
        "a radial dimension has only `diameter`: it reads its circle as the view sees it face on",
        directed,
      )
      Radial(edge, diameter=diameter.unwrap_or(own))
    }
    Chain(points, now) => {
      refuse(
        "a chain has only `direction`: it reads as the view shows it", false,
      )
      Chain(points, way(now))
    }
    Baseline(origin, now, along) => {
      refuse(
        "a set has only `direction` and `targets`: it reads as the view shows it",
        false,
      )
      Baseline(origin, points(now, 2, "a baseline set"), way(along))
    }
    Ordinate(origin, now, along) => {
      refuse(
        "a set has only `direction` and `targets`: it reads as the view shows it",
        false,
      )
      Ordinate(origin, points(now, 1, "an ordinate set"), way(along))
    }
    Outlines(a, b, now) => {
      refuse(
        "a dimension between silhouettes has only `direction`: it reads as the view shows them",
        false,
      )
      Outlines(a, b, way(now))
    }
    Faces(a, b, now) => {
      refuse(
        "a dimension between faces has only `direction`: it reads as the view shows them",
        false,
      )
      Faces(a, b, way(now))
    }
    FlatDistance(body, a, b, now) => {
      refuse(
        "a flat pattern dimension has only `direction`: a flat is read as it lies",
        false,
      )
      FlatDistance(body, a, b, way(now))
    }
    FlatLength(body, line, now) => {
      refuse(
        "a flat pattern dimension has only `direction`: a flat is read as it lies",
        false,
      )
      FlatLength(body, line, way(now))
    }
    FlatRadial(body, hole, diameter=own) => {
      refuse("a cut-out's radius or diameter has only `diameter`", directed)
      FlatRadial(body, hole, diameter=diameter.unwrap_or(own))
    }
    Cylinder(_) => {
      refuse(
        "a cylinder's diameter has no direction, reading or side: it reads between its silhouettes",
        directed,
      )
      self
    }
    Sphere(_) => {
      refuse(
        "a sphere's size has no direction, reading or side: it reads on its outline in the view",
        directed,
      )
      self
    }
    Torus(_) => {
      refuse(
        "a rounded edge's radius has no direction, reading or side: it reads on its outline in the view",
        directed,
      )
      self
    }
    Cone(_) => {
      refuse(
        "a cone's angle has no direction, reading or side: it reads between its silhouettes",
        directed,
      )
      self
    }
  }
  if next.to_json() == self.to_json() {
    return None
  }
  if directed &&
    (self.at_an_outermost_point() || next.at_an_outermost_point()) &&
    self.way_json() != next.way_json() {
    raise Invalid(
      "a dimension to the outermost point of a circle or an arc measures along the direction it was added with: add a new dimension for another",
    )
  }
  next.check_way()
  Some(next)
}

///|
/// The direction it is stored with; null for a kind without one.
fn Measures::way_json(self : Measures) -> Json {
  match self {
    Linear(_, _, way, ..)
    | Length(_, way, ..)
    | Chain(_, way)
    | Baseline(_, _, way)
    | Ordinate(_, _, way)
    | Outlines(_, _, way)
    | Faces(_, _, way)
    | FlatDistance(_, _, _, way)
    | FlatLength(_, _, way) => way.to_json()
    _ => null
  }
}

///|
fn Measures::check_way(self : Measures) -> Unit raise DrawingError {
  if self is (Linear(_, _, way, as_model=true) | Length(_, way, as_model=true)) {
    require(way is Aligned, "a true length is measured aligned")
  }
}

///|
fn check_own_text_height(mm : Double) -> Unit raise DrawingError {
  require(mm >= 1.0 && mm <= 50.0, "its text height is 1 to 50 mm")
}

///|
/// The longest text shown instead of a number, in bytes.
const MAX_OVERRIDE_BYTES : Int32 = 4096

///|
/// Whether every brace of a dimension's text is `{value}`, `{{` or `}}`, or why not.
fn check_text_pattern(text : String) -> Unit raise DrawingError {
  let chars = text.to_array()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c != '{' && c != '}' {
      i += 1
    } else if chars.get(i + 1) == Some(c) {
      i += 2
    } else if c == '}' {
      raise Invalid("its text: a `}` on its own: write `}}` for a brace")
    } else {
      let name = StringBuilder()
      i += 1
      while chars.get(i) is Some(c) && c != '}' {
        name.write_char(c)
        i += 1
      }
      if i >= chars.length() {
        raise Invalid(
          "its text: a `{` on its own: write `{{` for a brace, or `{value}` for the measured number",
        )
      }
      if name.to_string() != "value" {
        raise Invalid(
          "its text: `{\{name.to_string()}}` is not something a dimension's text can show: `{value}` is its measured number",
        )
      }
      i += 1
    }
  }
}

///|
/// What a stored dimension's own settings must keep.
fn Dimension::check_settings(self : Dimension) -> Unit raise DrawingError {
  if self.kind is (Chain(_, _) | Baseline(_, _, _) | Ordinate(_, _, _)) {
    let (whose, what) = if self.kind is Chain(_, _) {
      ("a chain", "its members' numbers")
    } else {
      ("a set", "each target's number")
    }
    require(
      self.override_text is None,
      "\{whose} shows \{what}, never a text instead",
    )
    require(self.tolerance is None, "\{whose} shows \{what}, never a tolerance")
    require(
      self.role is Normal,
      if self.kind is Chain(_, _) {
        "a chain's members are normal dimensions, never auxiliary or exact"
      } else {
        "a set's numbers are normal dimensions, never auxiliary or exact"
      },
    )
  }
  self.kind.check_way()
  if self.text_height is Some(mm) {
    check_own_text_height(mm)
  }
  if self.tolerance is Some(tolerance) {
    require(
      self.role is Normal,
      "an auxiliary or exact dimension takes no tolerance",
    )
    let tolerance : @sketch.DimensionTolerance = match tolerance {
      PlusMinus(plus, minus) => PlusMinus(plus~, minus~)
      Limits(upper, lower) => Limits(upper~, lower~)
      Fit(fit) => Fit(fit)
    }
    tolerance.validate(self.kind.is_angle()) catch {
      Invalid(why) => raise Invalid(why)
      _ => raise Invalid("it is no tolerance")
    }
  }
  if self.override_text is Some(text) {
    let bytes = @utf8.encode(text).length()
    require(
      bytes >= 1 && bytes <= MAX_OVERRIDE_BYTES,
      "the text shown instead of its number is 1 to \{MAX_OVERRIDE_BYTES} bytes",
    )
    check_text_pattern(text)
  }
}
