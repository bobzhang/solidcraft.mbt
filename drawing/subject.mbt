// Ported from crates/doc/src/drawing/fields.rs, crates/doc/src/bom.rs (what one component weighs
// and is made of) and crates/engine/src/title_block_text.rs: what a design says of itself on the
// sheets of its drawings.

///|
/// The library of materials and their densities, in g/cm³.
let materials : ReadOnlyArray[(String, Double)] = [
  ("Default", 1.29),
  ("Steel", 7.85),
  ("Stainless Steel", 8.0),
  ("Aluminum", 2.70),
  ("Brass", 8.50),
  ("Copper", 8.96),
  ("Titanium", 4.43),
  ("Cast Iron", 7.20),
  ("ABS Plastic", 1.06),
  ("PLA", 1.24),
  ("Nylon", 1.14),
  ("Polycarbonate", 1.20),
  ("Oak", 0.75),
  ("Glass", 2.50),
]

///|
/// The design a drawing is in, as its sheets tell of it.
struct Subject {
  root : Map[String, Json]
  bodies : Array[@build.Shown]
  /// What it weighs in grams and is made of, once worked out.
  mut weighed : Result[(Double?, String?), DrawingError]?
}

///|
pub fn Subject::of(model : @build.Model) -> Subject raise DrawingError {
  { root: design_root(model.design), bodies: model.bodies(), weighed: None, }
}

///|
/// A text of a design's or a component's properties; none when it is empty.
fn text_in(from : Json?, key : String) -> String? {
  match from {
    Some(Object(fields)) =>
      match fields.get(key) {
        Some(String(text)) if !text.is_empty() => Some(text)
        _ => None
      }
    _ => None
  }
}

///|
/// The items of a list of the design; none when it hasn't it.
fn Subject::list(self : Subject, key : String) -> Array[Json] {
  match self.root.get(key) {
    Some(Array(items)) => items
    _ => []
  }
}

///|
/// Component `id`, the design itself being 0; none when the design has no such component.
fn Subject::component(self : Subject, id : Double) -> Map[String, Json]? {
  if id == 0.0 {
    return Some(self.root)
  }
  for item in self.list("components") {
    if item is Object({ "id": Number(own, ..), .. } as fields) && own == id {
      return Some(fields)
    }
  }
  None
}

///|
/// A material as the library or the design spells it, with its density.
fn Subject::material(self : Subject, name : String) -> (String, Double)? {
  let same = (other : String) => {
    other.to_lower() == name.trim().to_owned().to_lower()
  }
  if materials.iter().find_first(m => same(m.0)) is Some(found) {
    return Some(found)
  }
  for item in self.list("user_materials") {
    if item
      is Object({ "name": String(own), "density": Number(density, ..), .. }) &&
      same(own) {
      return if finite(density) && density > 0.0 {
        Some((own, density))
      } else {
        None
      }
    }
  }
  None
}

///|
/// What the whole design weighs, in grams, and what it is made of, as its title block shows it.
fn Subject::weigh(self : Subject) -> (Double?, String?) raise DrawingError {
  match self.weighed {
    Some(known) => known.unwrap_or_error()
    None => {
      let found : Result[(Double?, String?), DrawingError] = Ok(
        self.weigh_now(),
      ) catch {
        e => Err(e)
      }
      self.weighed = Some(found)
      found.unwrap_or_error()
    }
  }
}

///|
fn Subject::weigh_now(self : Subject) -> (Double?, String?) raise DrawingError {
  let holds = (key : String) => {
    match self.root.get(key) {
      Some(Object(fields)) => !fields.is_empty()
      Some(Array(items)) => !items.is_empty()
      _ => false
    }
  }
  if holds("body_offsets") {
    raise NotYet("the mass of a design with bodies moved between components")
  }
  for item in self.list("components") {
    if item is Object(fields) {
      for key in ["material", "bom_type", "bom_quantity"] {
        if text_in(fields.get("metadata"), key) is Some(_) {
          raise NotYet(
            "the mass and material of a design whose components have a `\{key}` of their own",
          )
        }
      }
    }
  }
  for item in self.list("occurrences") {
    if item is Object(fields) && given(fields, "bom_type") is Some(_) {
      raise NotYet("the mass of a design with reference parts")
    }
  }
  let assigned = match self.root.get("materials") {
    Some(Object(fields)) => fields
    _ => Map([])
  }
  let copies = self
    .list("features")
    .iter()
    .any(item => {
      item is Object({ "type": String(kind), .. }) &&
      ["pattern", "mirror", "move"].iter().any(word => kind.contains(word))
    })
  let massless = self.list("massless_bodies")
  let own_material = text_in(self.root.get("metadata"), "material")
  let names : Array[String] = []
  let mut grams = 0.0
  let mut known = true
  let mut placed = false
  for body in self.bodies {
    if body.not_final is Some(why) {
      raise NotYet(
        "the mass of the body \"\{body.name}\", which isn't built as the design says: \{why}",
      )
    }
    let default = materials[0]
    let (material, density) = match assigned.get(body.name) {
      Some(String(name)) => self.material(name).unwrap_or(default)
      _ => {
        if !assigned.is_empty() && copies {
          raise NotYet(
            "the material of the body \"\{body.name}\", which may take it from the body it copies",
          )
        }
        default
      }
    }
    let own = body.path.is_empty()
    placed = placed || !own
    let name = if own { own_material.unwrap_or(material) } else { material }
    if !names.contains(name) {
      names.push(name)
    }
    if massless.iter().any(item => item is String(name) && name == body.name) {
      continue
    }
    guard body.brep is Some(brep) else {
      raise NotYet(
        "the mass of the body \"\{body.name}\", which has no exact faces (a mesh)",
      )
    }
    let volume = @tess.measure(brep).volume catch {
        e =>
          raise NotYet("the mass of the body \"\{body.name}\": \{e.message()}")
      }
    let volume = match body.holes {
      None => volume
      Some({ unknown: Some(_), .. }) => @double.not_a_number
      Some(holes) => volume - holes.volume
    }
    if volume >= 0.0 {
      grams += volume * density / 1000.0
    } else {
      known = false
    }
  }
  if placed && names.length() > 1 {
    raise NotYet("the material of an assembly of several")
  }
  (
    if known && finite(grams) && !self.bodies.is_empty() {
      Some(grams)
    } else {
      None
    },
    if names.is_empty() {
      None
    } else {
      Some(names.join("; "))
    },
  )
}

///|
/// A mass as a cell shows it in `unit`.
fn mass_text(grams : Double, unit : String) -> String {
  let grams = if finite(grams) && grams > 0.0 { grams } else { 0.0 }
  match unit {
    "g" => "\{fixed(grams, 1)} g"
    "auto" if grams < 999.95 => "\{fixed(grams, 1)} g"
    "both" => "\{fixed(grams, 1)} g (\{fixed(grams / 1000.0, 4)} kg)"
    _ => "\{fixed(grams / 1000.0, 2)} kg"
  }
}

///|
/// A finite number with `decimals` decimals, as Rust's `{:.*}` writes it: rounded from its exact
/// value, a tie to the even digit.
fn fixed(x : Double, decimals : Int32) -> String {
  let bits = x.abs().reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  let fraction = bits & 0xFFFFFFFFFFFFFUL
  // `x` is `mantissa` × 2^`power`, exactly.
  let (mantissa, power) = if exponent == 0 {
    (fraction, -1074)
  } else {
    (fraction | 0x10000000000000UL, exponent - 1075)
  }
  let scaled = @bigint.BigInt::from_uint64(mantissa) *
    10N.pow(@bigint.BigInt::from_int(decimals))
  let whole = if power >= 0 {
    scaled << power
  } else {
    let down = scaled >> -power
    let rest = scaled - (down << -power)
    let order = rest.compare(1N << (-power - 1))
    if order > 0 || (order == 0 && !(down % 2N).is_zero()) {
      down + 1N
    } else {
      down
    }
  }
  let sign = if x < 0.0 { "-" } else { "" }
  let digits = whole.to_string()
  if decimals == 0 {
    return sign + digits
  }
  let digits = digits.pad_start(decimals + 1, '0')
  let point = digits.length() - decimals
  "\{sign}\{digits[:point]}.\{digits[point:]}"
}

///|
let sheet_metal_fields : ReadOnlyArray[String] = [
  "bend_radius", "flat_length", "flat_width", "k_factor", "sheet_rule", "thickness",
]

///|
/// Whether `source` has the field `key`.
fn has_field(source : FieldSource, key : String) -> Bool {
  let property = key.has_prefix("properties.") && key.length() > 11
  match source {
    Component =>
      [
        "name", "part_number", "description", "revision", "finish", "material", "mass",
      ].contains(key) ||
      sheet_metal_fields.contains(key) ||
      property
    Drawing =>
      [
        "name", "number", "organization", "author", "project", "language", "units",
      ].contains(key) ||
      property
    Sheet => ["name", "number", "count", "scale"].contains(key)
    Revision =>
      ["revision", "description", "designer", "checker", "date"].contains(key)
    Prompt => !key.is_empty()
    Row => false
  }
}

///|
/// What the fields of a sheet's texts read.
priv struct FieldValues {
  drawing : Drawing
  sheet : Sheet
  subject : () -> Result[Subject, DrawingError]
}

///|
/// The component the sheet documents, with its design; none when it documents none, or one the
/// design no longer has.
fn FieldValues::documented(
  self : FieldValues,
) -> (Subject, Map[String, Json], Double)? raise DrawingError {
  guard self.sheet.documents is Some((source, id)) else { return None }
  if self.drawing.sources.iter().any(s => s.id == source && s.path is Some(_)) {
    raise NotYet("the title block of a drawing of another design's file")
  }
  let subject = (self.subject)().unwrap_or_error()
  subject.component(id).map(fields => (subject, fields, id))
}

///|
/// The newest row of the drawing's revisions, or of the sheet's when each has its own.
fn FieldValues::newest(self : FieldValues) -> Map[String, Json]? {
  guard self.drawing.record.get("revisions") is Some(Object(record)) &&
    record.get("rows") is Some(Array(rows)) else {
    return None
  }
  let own = record.get("per_sheet") is Some(True)
  for row in rows.rev_iter() {
    guard row is Object(fields) else { continue }
    let on = match given(fields, "sheet") {
      Some(String(text)) => decode_id(text)
      _ => None
    }
    if on == (if own { Some(self.sheet.id) } else { None }) {
      return Some(fields)
    }
  }
  None
}

///|
/// The field `key` of `source`; empty when it has no value.
fn FieldValues::field(
  self : FieldValues,
  source : FieldSource,
  key : String,
  mass_unit : String,
) -> String raise DrawingError {
  let d = self.drawing
  let property = key.strip_prefix("properties.").map(name => name.to_owned())
  let found : String? = match source {
    Drawing => {
      let own = d.record.get("properties")
      match key {
        "name" => Some(d.name)
        "number" =>
          match text_in(own, "part_number") {
            Some(number) => Some(number)
            None =>
              match self.documented() {
                Some((_, fields, _)) =>
                  match text_in(fields.get("metadata"), "part_number") {
                    Some(number) => Some(number)
                    None => text_in(Some(Json::object(fields)), "name")
                  }
                None => None
              }
          }
        "organization" | "author" | "project" =>
          match text_in(own, key) {
            Some(text) => Some(text)
            None =>
              match self.documented() {
                Some((_, fields, _)) => text_in(fields.get("metadata"), key)
                None => None
              }
          }
        "language" =>
          match d.record.get("language") {
            Some(String(language)) => Some(language.to_upper())
            _ => None
          }
        "units" =>
          match given(d.record, "units") {
            Some(Object({ "fixed": Object({ "unit": String(unit), .. }), .. })) =>
              Some(unit)
            _ =>
              match (self.subject)().unwrap_or_error().root.get("units") {
                Some(String(unit)) => Some(unit)
                _ => Some("mm")
              }
          }
        _ => property.bind(name => text_in(own, name))
      }
    }
    Sheet => {
      let counted = d.sheets.filter(s => !s.uncounted)
      match key {
        "scale" => d.sheet_scale(self.sheet.id).map(s => "\{s}")
        "name" => Some(self.sheet.name)
        _ if self.sheet.uncounted => None
        "number" =>
          counted
          .search_by(s => s.id == self.sheet.id)
          .map(at => (at + 1).to_string())
        "count" => Some(counted.length().to_string())
        _ => None
      }
    }
    Revision => self.newest().bind(row => text_in(Some(Json::object(row)), key))
    Component => {
      guard self.documented() is Some((subject, fields, id)) else { return "" }
      let metadata = fields.get("metadata")
      let properties = if id == 0.0 { None } else { fields.get("properties") }
      let whole = () => {
        if id != 0.0 {
          raise NotYet("the mass and material of one component")
        }
        subject.weigh()
      }
      match key {
        "name" => text_in(Some(Json::object(fields)), "name")
        "material" => either([whole().1, text_in(metadata, "material")])
        "mass" => whole().0.map(grams => mass_text(grams, mass_unit))
        "part_number" | "description" | "revision" => text_in(metadata, key)
        "finish" => either([text_in(metadata, key), text_in(properties, key)])
        _ =>
          match property {
            Some(name) =>
              either([
                text_in(properties, name),
                split_name(fields, name),
                text_in(metadata, name),
              ])
            None => {
              if subject.bodies.iter().any(body => body.sheet) {
                raise NotYet("the sheet metal fields of a title block")
              }
              None
            }
          }
      }
    }
    Prompt | Row => None
  }
  found.unwrap_or("")
}

///|
/// The first there is.
fn either(texts : Array[String?]) -> String? {
  texts.iter().filter_map(text => text).head()
}

///|
/// A property read from the two halves of a component's name.
fn split_name(component : Map[String, Json], key : String) -> String? {
  guard component
    is {
      "name": String(name),
      "name_split": Object(
        {
          "separator": String(separator),
          "left_property": String(left),
          "right_property": String(right),
          ..
        },
      ),
      ..
    } &&
    !separator.is_empty() &&
    left != right &&
    name.find(separator) is Some(at) else {
    return None
  }
  let before = name[:at].trim().to_owned()
  let after = name[at + separator.length():].trim().to_owned()
  if before.is_empty() || after.is_empty() {
    None
  } else if key == left {
    Some(before)
  } else if key == right {
    Some(after)
  } else {
    None
  }
}

///|
/// A cell's content as the sheet shows it.
fn FieldValues::text(
  self : FieldValues,
  cell : TextCell,
) -> String raise DrawingError {
  let out = StringBuilder()
  for part in cell.content {
    out.write_string(
      match part {
        Words(words) => words
        Field(source, key) => self.field(source, key, cell.mass_unit)
      },
    )
  }
  out.to_string()
}

///|
/// The scale a sheet's views draw at: its own, else the one more of its base views have than any
/// other, else that of its other views, else that of its details.
fn Drawing::sheet_scale(self : Drawing, id : UInt64) -> Scale? {
  if self.sheet(id) is Some({ scale: Some(scale), .. }) {
    return Some(scale)
  }
  let on = self.views.filter(view => view.sheet == id)
  let drawn = (view : View) => {
    let scale : Scale? = Some(self.scale_of(view.id)) catch { _ => None }
    scale
  }
  let base = on.filter(view => view.kind is Base(_, _))
  if !base.is_empty() {
    return most(base.map(view => view.scale))
  }
  let other = on.filter(view => !(view.kind is Detail(_, _, _)))
  most((if other.is_empty() { on } else { other }).map(drawn))
}

///|
/// The scale more of `scales` are than any other; none when one is unknown or two are as many.
fn most(scales : Array[Scale?]) -> Scale? {
  let counts : Array[(Scale, Int32)] = []
  for scale in scales {
    guard scale is Some(scale) else { return None }
    match counts.search_by(seen => seen.0 == scale) {
      Some(at) => counts[at] = (scale, counts[at].1 + 1)
      None => counts.push((scale, 1))
    }
  }
  let top = counts.iter().fold(init=0, (n, seen) => Int32::max(n, seen.1))
  match counts.filter(seen => seen.1 == top) {
    [only] => Some(only.0)
    _ => None
  }
}
