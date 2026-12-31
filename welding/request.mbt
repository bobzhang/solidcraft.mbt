// A request for a weld (`weld.create`) read as the settings it saves: its expressions evaluated,
// sizes it leaves out filled in. Ported from `settings_from` of `crates/engine/src/cmd/weld.rs`.

///|
/// Evaluates expressions with a design's parameters.
priv struct Reader {
  parameters : Map[String, @expr.Value]
  /// The unit of a bare length, where it isn't the millimetre.
  unit : String?
}

///|
fn Reader::new(design : @design.Design) -> Reader raise @timeline.Refused {
  let units = design.units() catch { e => refuse(@timeline.said(e)) }
  let units = units.trim().to_owned()
  let parameters : Map[String, @expr.Value] = Map([])
  let all = design.parameters() catch { e => refuse(@timeline.said(e)) }
  for p in all {
    guard p.value is Some(value) else { continue }
    parameters[p.name] = match @expr.Kind::from_unit(p.unit) {
      Unitless => @expr.Value::num(value)
      Angle => @expr.Value::angle(value)
      Length => @expr.Value::length(value)
      _ => continue
    }
  }
  { parameters, unit: if units == "mm" { None } else { Some(units) }, }
}

///|
/// The text of an expression a request gives as `key`.
fn expression(value : Json?, key : String) -> String raise @timeline.Refused {
  match value {
    Some(Number(x, ..)) if x.abs() <= 1.0e9 => @jsontext.number(x)
    Some(Number(_, ..)) =>
      refuse("`\{key}` must be a number between -1e9 and 1e9")
    Some(String(text)) if @utf8.encode(text).length() > 4096 =>
      refuse("`\{key}` must be an expression of at most 4096 characters")
    Some(String(text)) if !text.trim().is_empty() => text.trim().to_owned()
    _ => refuse("`\{key}` must be a number or an expression")
  }
}

///|
/// The value of an expression: a length in millimetres, a bare one in the design's unit unless
/// `mm`.
fn Reader::value(
  self : Reader,
  value : Json?,
  key : String,
  kind : @expr.Kind,
  mm~ : Bool = false,
) -> Double raise @timeline.Refused {
  let text = expression(value, key)
  let text = match self.unit {
    Some(unit) if !mm && kind is Length && @expr.is_bare_number(text) =>
      "\{text} \{unit}"
    _ => text
  }
  @expr.eval_with(text, name => {
    match self.parameters.get(name) {
      Some(value) => value
      None => raise @expr.ExprError("unknown parameter `\{name}`")
    }
  }).to_kind(kind) catch {
    e => refuse(e.message())
  }
}

///|
fn of_number(x : Double) -> Json {
  Json::number(x, repr=@jsontext.number(x))
}

///|
/// A point given as [x, y, z] or by name.
fn point(value : Json) -> Json raise @timeline.Refused {
  let of = (x : Json, y : Json, z : Json) => {
    let near = (v : Json) => {
      if v is Number(v, ..) && v.abs() < 1.0e9 {
        Some(v)
      } else {
        None
      }
    }
    match (near(x), near(y), near(z)) {
      (Some(x), Some(y), Some(z)) =>
        Json::array([of_number(x), of_number(y), of_number(z)])
      _ => refuse("invalid pick coordinates")
    }
  }
  match value {
    Array([x, y, z]) => of(x, y, z)
    { "x": x, "y": y, "z": z, .. } => of(x, y, z)
    _ => refuse("invalid pick coordinates")
  }
}

///|
/// A pick with its point as three numbers.
fn exact(pick : Json) -> Json raise @timeline.Refused {
  guard pick is Object(fields) else { return pick }
  let fields = fields.copy()
  for key in ["point", "edge", "face"] {
    match fields.get(key) {
      None | Some(Null) => ()
      Some(value) => fields[key] = point(value)
    }
  }
  Json::object(fields)
}

///|
/// Fills in the sizes and the face of a weld, or of its other side, and evaluates the sizes.
fn Reader::sized(
  self : Reader,
  of : Map[String, Json],
  tack_mode : String?,
) -> Unit raise @timeline.Refused {
  let weld_type = if of.get("weld_type") is Some(String(name)) {
    name
  } else {
    ""
  }
  if !of.contains("size") {
    of["size"] = match weld_type {
      "butt" | "plug" => { "h": "1 mm" }
      "edge" => Json::object(Map([]))
      "seam" => { "w": "6 mm" }
      "spot" | "stud" => { "d": "5 mm" }
      "surfacing" => { "t": "2 mm" }
      "tack" =>
        match tack_mode {
          Some("count") => { "l": "5 mm", "n": 4 }
          Some("points") => { "l": "5 mm" }
          _ => { "l": "5 mm", "e": "40 mm" }
        }
      _ => { "a": "3 mm" }
    }
  }
  if !of.contains("face") && weld_type is ("butt" | "plug") {
    of["face"] = "flat"
  }
  guard of["size"] is Object(sizes) else { refuse("size must be an object") }
  if sizes.length() > 14 {
    refuse("too many size fields")
  }
  let names = sizes.keys().to_array()
  names.sort()
  let evaluated : Map[String, Json] = Map([])
  for name in names {
    let kind : @expr.Kind = if name == "n" { Unitless } else { Length }
    evaluated[name] = of_number(self.value(sizes.get(name), name, kind))
  }
  of["size"] = Json::object(evaluated)
}

///|
/// The settings a request describes, and the symbol it gives or its settings make.
pub fn asked_settings(
  model : @build.Model,
  asked : Map[String, Json],
) -> (@weld.Settings, @weld.Symbol?) raise @timeline.Refused {
  let reader = Reader::new(model.design)
  // A null means left out.
  let of : Map[String, Json] = Map([])
  for key, value in asked {
    if !(value is Null) && !(key is ("replace" | "symbol")) {
      of[key] = value
    }
  }
  let symbol = match asked.get("symbol") {
    None | Some(Null) => None
    Some(symbol) =>
      told(() => {
        let symbol = @weld.Symbol::read(symbol)
        symbol.check()
        Some(symbol)
      })
  }
  if of.get("picks") is Some(picks) {
    guard picks is Object(groups) else { refuse("picks must be grouped lists") }
    let exacted : Map[String, Json] = Map([])
    let mut total = 0
    for name, group in groups {
      guard group is Array(items) else { refuse("a pick group must be a list") }
      total += items.length()
      if total > @weld.MOST_PICKS {
        refuse("too many weld picks")
      }
      exacted[name] = Json::array(items.map(exact))
    }
    of["picks"] = Json::object(exacted)
  }
  let tack_mode = if of.get("tack_mode") is Some(String(mode)) {
    Some(mode)
  } else {
    None
  }
  reader.sized(of, tack_mode)
  if of.get("other_side") is Some(other) {
    guard other is Object(other) else { refuse("other_side must be an object") }
    let own : Map[String, Json] = Map([])
    for key, value in other {
      if !(value is Null) {
        own[key] = value
      }
    }
    reader.sized(own, tack_mode)
    of["other_side"] = Json::object(own)
  }
  if of.get("spans") is Some(Object(spans)) {
    let own = spans.copy()
    for key in ["length_mm", "pitch_mm"] {
      own[key] = of_number(reader.value(spans.get(key), key, Length, mm=true))
    }
    of["spans"] = Json::object(own)
  }
  if of.get("extent") is Some(extent) {
    guard extent is Array([start, length]) else {
      refuse("extent must be [start, length]")
    }
    of["extent"] = Json::array([
      of_number(reader.value(Some(start), "extent start", Length)),
      of_number(reader.value(Some(length), "extent length", Length)),
    ])
  }
  if of.get("sections") is Some(Array(sections)) {
    of["sections"] = Json::array(
      sections.map(section => {
        guard section is Object(fields) else { return section }
        let own = fields.copy()
        for key in ["start", "length"] {
          if fields.get(key) is Some(value) {
            own[key] = of_number(reader.value(Some(value), key, Length))
          }
        }
        Json::object(own)
      }),
    )
  }
  if of.contains("density") {
    of["density"] = of_number(
      reader.value(of.get("density"), "density", Unitless),
    )
  }
  for key in ["overlap", "root_gap", "root_face", "root_radius", "pass_height"] {
    if of.contains(key) {
      of[key] = of_number(reader.value(of.get(key), key, Length))
    }
  }
  if of.get("path") is Some(Object(path)) && path.contains("profiles") {
    refuse("This port can't do that yet: a weld along the profiles of a sketch")
  }
  let settings = told(() => {
    let settings = @weld.Settings::read(Json::object(of))
    settings.check()
    settings
  })
  let settings = {
    ..settings,
    symbol_look: match settings.symbol_look {
      Some(look) if look.is_default() => None
      look => look
    },
  }
  (settings, if symbol is None { symbol_of(settings) } else { symbol })
}
