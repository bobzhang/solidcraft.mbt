// What a new drawing starts from: crates/doc/src/drawing/template.rs. A template is a drawing with no
// model: its sheets with their borders, title blocks and the texts typed over their cells, its
// properties and settings, and nothing that draws or documents a design.

///|
const PART_NOTE : String = "Unless stated: linear ±0.2 mm, angles ±0.5°. Break sharp edges 0.2 mm."

///|
const ASSEMBLY_NOTE : String = "Unless stated: positions ±0.5 mm, angles ±1°. Part tolerances: part drawings."

///|
let template_sizes : ReadOnlyArray[String] = ["a4", "a3", "a2", "a1", "a0"]

///|
/// A built-in template: its name, its title and whether it is an assembly's.
#derive(Eq, @debug.Debug)
pub(all) struct BuiltIn {
  name : String
  title : String
  assembly : Bool
}

///|
/// The built-in templates: each ISO size for a part and for an assembly.
pub fn built_in_templates() -> Array[BuiltIn] {
  let out = []
  for size in template_sizes {
    for assembly in [false, true] {
      let kind = if assembly { "assembly" } else { "part" }
      out.push({
        name: "iso-\{size}-\{kind}",
        title: "ISO \{size.to_upper()}",
        assembly,
      })
    }
  }
  out
}

///|
/// The template a new drawing starts from: ISO A3 for a part, ISO A2 for an assembly.
pub fn default_template(assembly : Bool) -> String {
  if assembly {
    "iso-a2-assembly"
  } else {
    "iso-a3-part"
  }
}

///|
/// The built-in template `name`; none for another name. A name without its kind is the part's.
pub fn built_in_template(name : String) -> Drawing? raise DrawingError {
  guard built_in_templates()
    .iter()
    .find_first(t => t.name == name || (!t.assembly && t.name == name + "-part"))
    is Some(found) else {
    return None
  }
  let size = found.title.to_lower()[4:].to_owned()
  let ids = IdSource::seeded(3875UL)
  let used = Set([])
  let next = () => {
    let id = ids.next(used)
    used.insert(id)
    id
  }
  let id = next()
  let sheet = sheet_json(
    next(),
    "Sheet 1",
    { size: Standard(size), portrait: false, },
    Some(BorderProfile::iso()),
    0UL,
    true,
  )
  guard sheet is Object(fields) else { return None }
  fields["documents"] = Json::null()
  fields["title_block_overrides"] = {
    "document_type": if found.assembly {
      "Assembly"
    } else {
      "Part drawing"
    },
    "general_tolerances": if found.assembly {
      ASSEMBLY_NOTE
    } else {
      PART_NOTE
    },
  }
  let made = Drawing::read({
    "format": "\{FORMAT_PREFIX}\{FORMAT}",
    "id": id_json(id),
    "name": Json::string(found.title),
    "sources": [],
    "units": "follow_model",
    "projection": "third",
    "language": "en",
    "line_group": "0.5",
    "text_height": number(3.5),
    "sheets": [Json::object(fields)],
  })
  made.check_template()
  Some(made)
}

///|
/// The rules of a template: nothing of a model. One with anything of one is refused, naming all it
/// has.
pub fn Drawing::check_template(self : Drawing) -> Unit raise DrawingError {
  let rows = match given(self.record, "revisions") {
    Some(Object(revisions)) =>
      ["rows", "issued", "tags"]
      .iter()
      .any(key => revisions.get(key) is Some(Array([_, ..])))
    _ => false
  }
  let list = (key : String) => !self.stored(key).is_empty()
  let has = [
      (!self.sources.is_empty(), "a source"),
      (!self.views.is_empty(), "views"),
      (list("dimensions"), "dimensions"),
      (list("balloons"), "balloons"),
      (list("centre_marks"), "centre marks"),
      (list("centre_lines"), "centre lines"),
      (list("centre_circles"), "centre circles"),
      (list("feature_frames"), "feature control frames"),
      (list("datum_features"), "datum features"),
      (rows, "revision rows"),
      (
        self.sheets.any(sheet => sheet.documents is Some(_)),
        "a sheet that documents a component",
      ),
      (list("sheet_images"), "images placed on its sheets"),
    ]
    .filter(one => one.0)
    .map(one => one.1)
  require(
    has.is_empty(),
    "a template draws no design, and this one has \{has.join(", ")}",
  )
}

///|
/// The fields that hold the id of an object of the drawing.
let id_fields : ReadOnlyArray[String] = [
  "id", "sheet", "sketch", "pattern", "symbol", "view", "parts_list", "image",
]

///|
/// A record with the ids it holds changed by `fresh`.
fn with_ids(json : Json, fresh : Map[String, Json]) -> Json {
  match json {
    Array(items) => Json::array(items.map(item => with_ids(item, fresh)))
    Object(fields) => {
      let out = Map([])
      for key, value in fields {
        out[key] = match value {
          String(text) if id_fields.contains(key) =>
            fresh.get(text).unwrap_or(value)
          _ => with_ids(value, fresh)
        }
      }
      Json::object(out)
    }
    _ => json
  }
}

///|
/// The lists of a drawing's record that are kept in the order of their ids.
let lists_by_id : ReadOnlyArray[String] = [
  "images", "tables", "notes", "symbols", "placed_symbols", "sketches", "fills",
  "patterns",
]

///|
/// A new drawing named `name` of the design it is in, made from `template` with ids of its own; none
/// of `taken`, the ids of the design's drawings. Its first sheet documents the design.
pub fn Drawing::from_template(
  template : Drawing,
  name : String,
  taken : Array[UInt64],
  ids : IdSource,
) -> Drawing raise DrawingError {
  template.check_template()
  let used = Set::from_array([..template.ids(), ..taken])
  let next = () => {
    let id = ids.next(used)
    used.insert(id)
    id
  }
  let fresh = Map([])
  for id in template.ids() {
    fresh[encode_id(id)] = id_json(next())
  }
  let source = next()
  guard with_ids(Json::object(template.record), fresh) is Object(record) else {
    damaged("a template")
  }
  record["name"] = Json::string(name)
  record["sources"] = [{ "id": id_json(source) }]
  let of : Json = { "source": id_json(source), "component": number(0.0) }
  if record.get("sheets") is Some(Array(sheets)) {
    record["sheets"] = Json::array(
      sheets.mapi((i, sheet) => {
        guard sheet is Object(fields) else { return sheet }
        let fields = fields.copy()
        // Nothing stands yet against the border an older template was saved with.
        fields.remove("saved_zones")
        if i == 0 {
          fields["documents"] = of
        }
        Json::object(fields)
      }),
    )
  }
  if record.get("tables") is Some(Array(tables)) {
    record["tables"] = Json::array(
      tables.map(table => listing(table, Some(of))),
    )
  }
  for key in lists_by_id {
    if record.get(key) is Some(Array(items)) {
      record[key] = sorted_records(items)
    }
  }
  read_changed(record, template)
}

///|
/// Reads a record this port made from `from`, whose files it names: what is wrong with it is said
/// without "damaged".
fn read_changed(
  record : Map[String, Json],
  from : Drawing,
) -> Drawing raise DrawingError {
  let files : (String) -> Bytes? raise DrawingError = part => from.file(part)
  read_record(Json::object(record), files, false) catch {
    Invalid(why) =>
      raise Invalid(
        why
        .strip_prefix("damaged drawing: ")
        .map(w => w.to_owned())
        .unwrap_or(why),
      )
    e => raise e
  }
}

///|
/// A table's record that lists `of`, when it is a parts list; without one it waits for a design.
fn listing(table : Json, of : Json?) -> Json {
  guard table
    is Object(
      { "kind": Object({ "parts_list": Object(list), .. }), .. } as fields,
    ) else {
    return table
  }
  let list = list.copy()
  match of {
    Some(of) => list["of"] = of
    None => list.remove("of")
  }
  let fields = fields.copy()
  fields["kind"] = { "parts_list": Json::object(list) }
  Json::object(fields)
}

///|
/// The drawing as a template: its format, and nothing it draws or documents, nor its number.
pub fn Drawing::as_template(self : Drawing) -> Drawing raise DrawingError {
  let mut bare = self
  for view in self.views {
    // One may have gone with its parent.
    if bare.view(view.id) is Some(_) {
      bare = bare.remove_view(view.id)
    }
  }
  let record = bare.record.copy()
  record["sources"] = []
  let properties = bare.properties()
  properties.remove("part_number")
  if record.contains("properties") {
    record["properties"] = Json::object(properties)
  }
  if record.get("tables") is Some(Array(tables)) {
    record["tables"] = Json::array(
      tables.map(table => {
        guard listing(table, None) is Object(fields) else { return table }
        // Overrides name rows of this list or of these revisions.
        if fields.get("table") is Some(Object(inner)) {
          let inner = inner.copy()
          if inner.contains("overrides") {
            inner["overrides"] = []
          }
          let fields = fields.copy()
          fields["table"] = Json::object(inner)
          return Json::object(fields)
        }
        Json::object(fields)
      }),
    )
  }
  if given(record, "revisions") is Some(Object(revisions)) {
    let kept : Map[String, Json] = Map([])
    for key in ["numbering", "per_sheet"] {
      if revisions.get(key) is Some(value) {
        kept[key] = value
      }
    }
    // The usual numbering isn't written.
    let usual = kept
      .iter()
      .all(one => {
        match one {
          (_, False) => true
          (_, Object({ "start": Number(1.0, ..), .. } as numbering)) =>
            numbering.length() == 1
          _ => false
        }
      })
    if usual {
      record.remove("revisions")
    } else {
      record["revisions"] = Json::object(kept)
    }
  }
  record["sheets"] = Json::array(
    bare
    .stored("sheets")
    .mapi((i, sheet) => {
      guard sheet is Object(fields) else { return sheet }
      let fields = fields.copy()
      fields["documents"] = Json::null()
      // A text typed over a cell that shows a field goes with the design the field reads.
      if fields.get("title_block_overrides") is Some(Object(typed)) {
        let kept = Map([])
        for name, text in typed {
          let shows_a_field = match bare.sheets[i].title_block {
            Some(block) =>
              block.cells
              .iter()
              .any(cell => {
                cell.name == name &&
                cell.kind is Value(cell) &&
                cell.content.any(part => part is Field(_, _))
              })
            None => false
          }
          if !shows_a_field {
            kept[name] = text
          }
        }
        fields["title_block_overrides"] = Json::object(kept)
      }
      Json::object(fields)
    }),
  )
  record.remove("sheet_images")
  drop_unused(record)
  let made = read_changed(record, self)
  made.check_template()
  made
}

///|
/// What applying a template changed on one sheet.
#derive(Eq, @debug.Debug)
pub(all) struct Restyled {
  sheet : UInt64
  paper : Bool
  border : Bool
  title_block : Bool
  /// The sketches and notes of its format were replaced.
  format : Bool
  /// The cells whose typed text is dropped: the new block has no text cell of that name.
  lost : Array[String]
}

///|
/// A record as text, its fields in the order of their names.
fn ordered_text(json : Json) -> String {
  let ordered = (json : Json) => {
    letrec go = (json : Json) => {
      match json {
        Object(fields) => {
          let keys = fields.keys().collect()
          keys.sort()
          Json::object(Map::from_array(keys.map(k => (k, go(fields[k])))))
        }
        Array(items) => Json::array(items.map(go))
        // As its value is, however it was written.
        Number(value, ..) => number(value)
        _ => json
      }
    }
    go(json)
  }
  ordered(json).stringify()
}

///|
fn without(json : Json, keys : Array[String]) -> Map[String, Json] {
  guard json is Object(fields) else { return Map([]) }
  let out = Map([])
  for key, value in fields {
    if !keys.contains(key) {
      out[key] = value
    }
  }
  out
}

///|
fn is_format(item : Json) -> Bool {
  item is Object({ "format": True, .. })
}

///|
/// The sketches of a sheet's format.
fn Drawing::format_sketches(self : Drawing, sheet : UInt64) -> Array[Json] {
  let name = Json::string(encode_id(sheet))
  self
  .stored("sketches")
  .filter(s => {
    is_format(s) &&
    s is Object({ "owner": Object({ "sheet": on, .. }), .. }) &&
    on == name
  })
}

///|
/// The notes of a sheet's format.
fn Drawing::format_notes(self : Drawing, sheet : UInt64) -> Array[Json] {
  self
  .stored("notes")
  .filter(note => {
    is_format(note) &&
    note is Object({ "anchor": anchor, .. }) &&
    (read_note_place(anchor) catch { _ => View(0UL) }) is Sheet(on) &&
    on == sheet
  })
}

///|
fn Drawing::fills_of(self : Drawing, sketch : Json) -> Array[Json] {
  let id = stored_id(sketch)
  self
  .stored("fills")
  .filter(fill => {
    fill is Object({ "sketch": String(on), .. }) && decode_id(on) == id
  })
}

///|
fn Drawing::pattern_of(self : Drawing, id : Json) -> Json? {
  self
  .stored("patterns")
  .iter()
  .find_first(p => p is Object({ "id": own, .. }) && own == id)
}

///|
/// A sheet's format without its records' ids and order: equal for equal formats.
fn Drawing::format_text(self : Drawing, sheet : UInt64) -> Array[String] {
  let out = []
  for sketch in self.format_sketches(sheet) {
    let fills = self
      .fills_of(sketch)
      .map(fill => {
        let kept = without(fill, ["id", "sketch", "last_region"])
        if kept.get("paint") is Some(Object({ "pattern": id, .. } as paint)) &&
          self.pattern_of(id) is Some(Object({ "pattern": pattern, .. })) {
          let paint = paint.copy()
          paint["pattern"] = pattern
          kept["paint"] = Json::object(paint)
        }
        ordered_text(Json::object(kept))
      })
    fills.sort()
    let kept = without(sketch, ["id", "owner"])
    kept["fills"] = Json::array(fills.map(f => Json::string(f)))
    out.push(ordered_text(Json::object(kept)))
  }
  for note in self.format_notes(sheet) {
    out.push(ordered_text(Json::object(without(note, ["id", "anchor"]))))
  }
  out.sort()
  out
}

///|
/// The drawing in `template`'s sheet formats, and what changed on each sheet that did: each takes the
/// paper, border and title block of the template's sheet in its place (its last for the sheets past
/// its own), and keeps a text typed over a cell while the new block has a text cell of that name.
/// The sketches and notes of its format give way to the template's; people's own stay, and nothing
/// moves.
pub fn Drawing::apply_template(
  self : Drawing,
  template : Drawing,
  ids : IdSource,
) -> (Drawing, Array[Restyled]) raise DrawingError {
  template.check_template()
  let used = Set::from_array(self.ids())
  let fresh = () => {
    let id = ids.next(used)
    used.insert(id)
    id_json(id)
  }
  // Each logo's file is brought once: the template's id for it, to the drawing's.
  let logos : Map[String, Json] = Map([])
  let brought = []
  for logo in template.logos() {
    if logos.contains(encode_id(logo)) {
      continue
    }
    guard template.image(logo) is Some({ data: Some((bytes, _)), .. }) else {
      raise NotYet("a template's logo whose file wasn't read")
    }
    guard fresh() is String(text) && decode_id(text) is Some(id) else {
      continue
    }
    let (own, new) = self.keep_file(bytes, id)
    logos[encode_id(logo)] = id_json(own)
    brought.append(new)
  }
  let sheets = self.stored("sheets")
  let mut d = self
  let properties = self.properties()
  let changed = []
  for i, own in self.sheets {
    let at = if i < template.sheets.length() {
      i
    } else {
      template.sheets.length() - 1
    }
    let from = template.sheets[at]
    // A property the template's notes read comes along when the drawing has none of that name.
    for note in template.format_notes(from.id) {
      guard note is Object({ "content": content, .. }) else { continue }
      for part in read_content(content, formats=true) {
        guard part is Field(Drawing, key) &&
          key.strip_prefix("properties.") is Some(name) else {
          continue
        }
        let name = name.to_owned()
        if !properties.contains(name) &&
          template.properties().get(name) is Some(value) {
          properties[name] = value
        }
      }
    }
    let paper = own.paper != from.paper
    let border = own.border != from.border
    let title_block = own.title_block !=
      from.title_block.map(block => block.with_logos(logos))
    let format = self.format_text(own.id) != template.format_text(from.id)
    if !(paper || border || title_block || format) {
      continue
    }
    if format {
      d = d.with_format(own.id, template, from.id, fresh)
    }
    guard sheets[i] is Object(fields) &&
      template.stored("sheets")[at] is Object(given) else {
      continue
    }
    let fields = fields.copy()
    for key in ["sheet", "border", "title_block"] {
      match given.get(key) {
        Some(value) =>
          fields[key] = if key == "title_block" {
            with_ids(value, logos)
          } else {
            value
          }
        None => fields.remove(key)
      }
    }
    let lost = []
    if fields.get("title_block_overrides") is Some(Object(typed)) {
      let kept = Map([])
      for name, text in typed {
        let there = match from.title_block {
          Some(block) =>
            block.cells
            .iter()
            .any(cell => cell.name == name && cell.kind is Value(_))
          None => false
        }
        if there {
          kept[name] = text
        } else {
          lost.push(name)
        }
      }
      fields["title_block_overrides"] = Json::object(kept)
    }
    lost.sort_by((a, b) => a.lexical_compare(b))
    sheets[i] = Json::object(fields)
    changed.push({ sheet: own.id, paper, border, title_block, format, lost, })
  }
  if changed.is_empty() && properties == self.properties() {
    return (self, changed)
  }
  let changes = [("sheets", Json::array(sheets))]
  if properties != self.properties() {
    changes.push(("properties", Json::object(properties)))
  }
  if !brought.is_empty() {
    changes.push(d.images_with(brought))
  }
  (d.with_fields(changes, new=brought), changed)
}

///|
/// The block with each logo by its id in another drawing.
fn TitleBlock::with_logos(
  self : TitleBlock,
  logos : Map[String, Json],
) -> TitleBlock {
  let cells = self.cells.map(cell => {
    guard cell.kind is Value({ image: Some(logo), .. } as text) else {
      return cell
    }
    let image = match logos.get(encode_id(logo)) {
      Some(String(own)) => decode_id(own)
      _ => None
    }
    { ..cell, kind: Value({ ..text, image, }), }
  })
  { ..self, cells, }
}

///|
/// The drawing with the format of sheet `from` of `template` on its sheet `on`, in place of the one
/// it has.
fn Drawing::with_format(
  self : Drawing,
  on : UInt64,
  template : Drawing,
  from : UInt64,
  fresh : () -> Json raise DrawingError,
) -> Drawing raise DrawingError {
  let old = self.format_sketches(on)
  let gone = old.map(s => stored_id(s))
  let old_notes = self.format_notes(on).map(n => stored_id(n))
  let sketches = self
    .stored("sketches")
    .filter(s => !gone.contains(stored_id(s)))
  let fills = self
    .stored("fills")
    .filter(fill => {
      !(fill is Object({ "sketch": String(of), .. }) &&
      gone.contains(decode_id(of)))
    })
  let notes = self
    .stored("notes")
    .filter(n => !old_notes.contains(stored_id(n)))
  let patterns = self.stored("patterns")
  let owner : Json = { "sheet": id_json(on) }
  for sketch in template.format_sketches(from) {
    let id = fresh()
    let copy = without(sketch, [])
    copy["id"] = id
    copy["owner"] = owner
    sketches.push(Json::object(copy))
    for fill in template.fills_of(sketch) {
      let copy = without(fill, [])
      copy["id"] = fresh()
      copy["sketch"] = id
      if copy.get("paint") is Some(Object({ "pattern": of, .. } as paint)) {
        guard template.pattern_of(of)
          is Some(Object({ "pattern": pattern, .. })) else {
          raise Invalid("the template has no pattern")
        }
        // One just like it is used again.
        let same = patterns
          .iter()
          .find_first(p => {
            p is Object({ "pattern": own, .. }) &&
            ordered_text(own) == ordered_text(pattern)
          })
        let used = match same {
          Some(Object({ "id": own, .. })) => own
          _ => {
            let own = fresh()
            patterns.push({ "id": own, "pattern": pattern })
            own
          }
        }
        let paint = paint.copy()
        paint["pattern"] = used
        copy["paint"] = Json::object(paint)
      }
      fills.push(Json::object(copy))
    }
  }
  for note in template.format_notes(from) {
    let copy = without(note, [])
    copy["id"] = fresh()
    copy["anchor"] = owner
    notes.push(Json::object(copy))
  }
  let changes = []
  for
    one in [
      ("sketches", Json::array(sketches)),
      ("fills", Json::array(fills)),
      ("patterns", Json::array(patterns)),
      ("notes", sorted_records(notes)),
    ] {
    if self.record.contains(one.0) || one.1 is Array([_, ..]) {
      changes.push(one)
    }
  }
  self.with_fields(changes)
}
