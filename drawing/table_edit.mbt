// Ported from crates/engine/src/cmd/drawing_table.rs, crates/engine/src/cmd/drawing_revision.rs,
// crates/doc/src/drawing/table.rs (what a new table is) and crates/geom/src/revision.rs: adding and
// changing the tables of a sheet and the drawing's revisions.

///|
/// How far a new table stays from the others on its sheet.
const TABLE_GAP_MM : Double = 5.0

///|
/// The side of a new revision tag.
const TAG_MM : Double = 8.3

///|
/// What a parts list lists and how. What isn't given stays as it is, or is as usual in a new list.
pub(all) struct ListLook {
  /// The component whose parts are listed; 0 is the design.
  component : UInt64?
  levels : @bom.View?
  group : @bom.Group?
  /// Whether what a numbered part holds is listed under it.
  fold : Bool?
  purchased_contents : Bool?
  /// `g`, `kg` or `lb`, and how many decimals.
  mass : (String, Int32)?
}

///|
/// Nothing said.
pub fn ListLook::usual() -> ListLook {
  {
    component: None,
    levels: None,
    group: None,
    fold: None,
    purchased_contents: None,
    mass: None,
  }
}

///|
fn ListLook::write(self : ListLook, list : Map[String, Json]) -> Unit {
  if self.component is Some(id) && list.get("of") is Some(Object(of)) {
    let of = of.copy()
    of["component"] = Json::number(id.to_double())
    list["of"] = Json::object(of)
  }
  if self.levels is Some(view) {
    list["levels"] = Json::string(view.word())
  }
  if self.group is Some(group) {
    list["group_by"] = Json::string(group.word())
  }
  for
    one in [
      ("group_children", self.fold),
      ("show_purchased_contents", self.purchased_contents),
    ] {
    match one.1 {
      Some(true) => list[one.0] = true
      Some(false) => list.remove(one.0)
      None => ()
    }
  }
  if self.mass is Some((unit, decimals)) {
    list["mass"] = {
      "unit": Json::string(unit),
      "decimals": number(decimals.to_double()),
    }
  }
}

///|
/// A new table of these columns: name, heading, alignment and width; the last isn't printed when
/// it counts balloons.
fn new_table_json(columns : Array[(String, String, String, Double?)]) -> Json {
  let columns = columns.map(c => {
    let (name, heading, align, width) = c
    let out : Map[String, Json] = Map([
      ("name", Json::string(name)),
      ("heading", Json::string(heading)),
      (
        "content",
        [
          {
            "field": {
              "source": "row",
              "key": Json::string(name),
              "format": { "unit": Json::null(), "decimals": Json::null() },
            },
          },
        ],
      ),
      (
        "width_mm",
        match width {
          Some(width) => number(width)
          None => Json::null()
        },
      ),
      ("align", Json::string(align)),
    ])
    if name == BALLOONED {
      out["printed"] = false
    }
    Json::object(out)
  })
  {
    "columns": Json::array(columns),
    "heading": "top",
    "row_height_mm": 7,
    "cap_mm": number(3.5),
    "outline_line_mm": number(0.7),
    "cell_line_mm": number(0.35),
    "filter": { "only": Json::null(), "text": [] },
    "overrides": [],
  }
}

///|
fn anchored(corner : String, by : Vec2) -> Json {
  {
    "anchor": {
      "corner": Json::string(corner),
      "offset_mm": [number(by.x), number(by.y)],
    },
  }
}

///|
/// The drawing with a parts list at the top right of sheet `sheet`, clear of the tables there, and
/// its id. It lists what the sheet documents, else the design, unless `look` says otherwise. Save
/// the numbers it shows with `Drawing::keep_numbers`.
pub fn Drawing::add_parts_list(
  self : Drawing,
  sheet : UInt64,
  look : ListLook,
  subject : () -> Result[Subject, DrawingError],
  lettering : Lettering?,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.sheet(sheet) is Some(on) else {
    raise Invalid("no sheet \{encode_id(sheet)}")
  }
  let (source, component) = match on.documents {
    Some((source, component)) => (source, component)
    None => {
      let own = self.sources.iter().find_first(s => s.path is None)
      match own {
        Some(own) => (own.id, 0.0)
        None =>
          match self.sources {
            [] => raise Invalid("the drawing draws no design to list")
            [first, ..] => (first.id, 0.0)
          }
      }
    }
  }
  if self.sources.iter().any(s => s.id == source && s.path is Some(_)) {
    raise NotYet("a parts list of another design's file")
  }
  let list : Map[String, Json] = Map([
    ("of", { "source": id_json(source), "component": Json::number(component) }),
    ("levels", "flat"),
    ("group_by", "part_number"),
    ("mass", { "unit": "kg", "decimals": 2 }),
    ("press_in_hardware", true),
  ])
  look.write(list)
  let table = new_table_json([
    ("item", "ITEM", "centre", None),
    ("quantity", "QTY", "centre", None),
    ("name", "NAME", "left", None),
    ("description", "DESCRIPTION", "left", None),
    ("material", "MATERIAL", "left", None),
    ("mass", "MASS", "right", None),
    (BALLOONED, "BALLOONED", "centre", None),
  ])
  self.with_table(
    sheet,
    { "parts_list": Json::object(list) },
    table,
    ("top_right", [vec2(0.0, -1.0), vec2(-1.0, 0.0)]),
    subject,
    lettering,
    ids,
  )
}

///|
/// The drawing with a table of its revisions at the bottom left of sheet `sheet`, clear of the
/// tables there, and its id.
pub fn Drawing::add_revision_table(
  self : Drawing,
  sheet : UInt64,
  subject : () -> Result[Subject, DrawingError],
  lettering : Lettering?,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let table = new_table_json([
    ("revision", "REV", "centre", Some(12.0)),
    ("description", "DESCRIPTION", "left", Some(100.0)),
    ("designer", "DRAWN", "centre", Some(28.0)),
    ("checker", "CHECKED", "centre", Some(28.0)),
    ("date", "DATE", "centre", Some(28.0)),
  ])
  self.with_table(
    sheet,
    "revision",
    table,
    ("bottom_left", [vec2(0.0, 1.0), vec2(1.0, 0.0)]),
    subject,
    lettering,
    ids,
  )
}

///|
fn Drawing::with_table(
  self : Drawing,
  sheet : UInt64,
  kind : Json,
  table : Json,
  place : (String, Array[Vec2]),
  subject : () -> Result[Subject, DrawingError],
  lettering : Lettering?,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.sheet(sheet) is Some(on) else {
    raise Invalid("no sheet \{encode_id(sheet)}")
  }
  let id = self.new_id(ids)
  let (corner, ways) = place
  let put = (by : Vec2) => {
    let record : Json = {
      "id": id_json(id),
      "sheet": id_json(sheet),
      "kind": kind,
      "table": table,
      "place": anchored(corner, by),
    }
    self.with_fields([
      ("tables", sorted_records([..self.stored("tables"), record])),
    ])
  }
  let next = put(vec2(0.0, 0.0))
  guard lettering is Some(lettering) else { return (next, id) }
  let room = self.room(on)
  let outline = (table : SheetTable) => {
    let (_, shown, _) = table.items(
      next.rows_of(table, subject),
      room.space,
      lettering,
    ) catch {
      _ => return None
    }
    Some(shown.box)
  }
  let mut ours = None
  let others = []
  for one in next.tables_on(sheet) {
    let box = outline(one)
    if one.id == id {
      ours = box
    } else if box is Some(box) {
      others.push(box)
    }
  }
  if ours is Some(ours) && !others.is_empty() {
    for way in ways {
      if room.clear_of(ours, others, way, gap=TABLE_GAP_MM) is Some(by) {
        if by != vec2(0.0, 0.0) {
          return (put(by), id)
        }
        break
      }
    }
  }
  (next, id)
}

///|
/// The drawing with table `id` as `change` leaves its record.
fn Drawing::changed_table(
  self : Drawing,
  id : UInt64,
  change : (Map[String, Json]) -> Unit raise DrawingError,
) -> Drawing raise DrawingError {
  let items = self.stored("tables")
  guard items.search_by(item => stored_id(item) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the drawing has no table \{encode_id(id)}")
  }
  let fields = fields.copy()
  change(fields)
  items[i] = Json::object(fields)
  self.with_fields([("tables", Json::array(items))])
}

///|
/// The drawing with the top left corner of table `id` at `at` on the sheet.
pub fn Drawing::move_table(
  self : Drawing,
  id : UInt64,
  at : Vec2,
) -> Drawing raise DrawingError {
  self.changed_table(id, record => {
    record["place"] = { "at": [number(at.x), number(at.y)] }
  })
}

///|
/// The drawing with parts list `id` listing as `look` says where it says so.
pub fn Drawing::set_parts_list(
  self : Drawing,
  id : UInt64,
  look : ListLook,
) -> Drawing raise DrawingError {
  self.changed_table(id, record => {
    guard record.get("kind") is Some(Object({ "parts_list": Object(list), .. })) else {
      raise Invalid("table \{encode_id(id)} is no parts list")
    }
    let list = list.copy()
    look.write(list)
    record["kind"] = { "parts_list": Json::object(list) }
  })
}

///|
/// The drawing with `text` in column `column` of row `row` of table `id`, or, without a text, the
/// row's own value there again.
pub fn Drawing::set_cell(
  self : Drawing,
  id : UInt64,
  row : String,
  column : String,
  text : String?,
) -> Drawing raise DrawingError {
  self.changed_table(id, record => {
    guard record.get("table") is Some(Object(table)) else {
      damaged("a table without its columns")
    }
    let table = table.copy()
    let kept = match table.get("overrides") {
      Some(Array(items)) =>
        items.filter(item => {
          !(item is Object({ "row": String(r), "column": String(c), .. }) &&
          r == row &&
          c == column)
        })
      _ => []
    }
    if text is Some(text) {
      kept.push({
        "row": Json::string(row),
        "column": Json::string(column),
        "text": Json::string(text),
      })
    }
    table["overrides"] = Json::array(kept)
    record["table"] = Json::object(table)
  })
}

///|
/// The drawing without table `id`. A balloon that named it names no list then.
pub fn Drawing::remove_table(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let items = self.stored("tables")
  let kept = items.filter(item => stored_id(item) != Some(id))
  require(
    kept.length() < items.length(),
    "the drawing has no table \{encode_id(id)}",
  )
  let changes = [("tables", Json::array(kept))]
  let balloons = self.stored("balloons")
  if !balloons.is_empty() {
    let balloons = balloons.map(json => {
      if json is Object({ "parts_list": String(list), .. } as fields) &&
        decode_id(list) == Some(id) {
        let fields = fields.copy()
        fields.remove("parts_list")
        Json::object(fields)
      } else {
        json
      }
    })
    changes.push(("balloons", Json::array(balloons)))
  }
  self.with_fields(changes)
}

///|
/// The drawing's parts lists.
pub fn Drawing::parts_list_ids(
  self : Drawing,
) -> Array[UInt64] raise DrawingError {
  self.parts_lists().map(table => table.id)
}

///|
/// What parts list `id` asks of the design's bill of materials: for `@bom.number`, whose numbers
/// every parts list and balloon that lists the same shows.
pub fn Drawing::parts_request(
  self : Drawing,
  id : UInt64,
) -> @bom.Request raise DrawingError {
  for table in self.parts_lists() {
    if table.id == id && table.kind is PartsList(list) {
      if self.sources.iter().any(s => s.id == list.source && s.path is Some(_)) {
        raise NotYet("a parts list of another design's file")
      }
      return list.request(false)
    }
  }
  raise Invalid("table \{encode_id(id)} is no parts list of the drawing")
}

///|
/// Saves in the design the item numbers parts list `id` shows, if it has none saved, so that what
/// is printed doesn't move when parts are added. To be called once the drawing with a new parts
/// list, or one that lists something else, is in the design.
pub fn Drawing::keep_numbers(
  self : Drawing,
  id : UInt64,
  model : @build.Model,
) -> Unit raise DrawingError {
  let request = self.parts_request(id)
  @bom.keep_shown_numbers(model, request) catch {
    Invalid(why) => raise Invalid(why)
    NotYet(what) => raise NotYet(what)
  }
}

///|
/// A revision as the page shows it: its id, its texts by `revision`, `description`, `designer`,
/// `checker` and `date`, and whether tables leave it out.
pub struct ShownRevision {
  id : UInt64
  texts : Map[String, String]
  hidden : Bool
}

///|
/// The drawing's revisions, the oldest first.
pub fn Drawing::revision_rows(
  self : Drawing,
) -> Array[ShownRevision] raise DrawingError {
  self.revisions().rows.map(row => {
    id: row.id,
    texts: row.fields.copy(),
    hidden: row.hidden,
  })
}

///|
/// The drawing's revision record, or the empty one that a drawing doesn't save.
fn Drawing::revision_record(self : Drawing) -> Map[String, Json] {
  match self.record.get("revisions") {
    Some(Object(record)) => record.copy()
    _ =>
      Map([
        ("numbering", { "start": 1 }),
        ("per_sheet", false),
        ("rows", []),
        ("issued", []),
        ("tags", []),
      ])
  }
}

///|
/// The drawing with this revision record; one that says nothing isn't saved.
fn Drawing::with_revision_record(
  self : Drawing,
  record : Map[String, Json],
) -> Drawing raise DrawingError {
  let empty = ["rows", "issued", "tags"]
    .iter()
    .all(key => record.get(key) is (None | Some(Array([])))) &&
    record.get("numbering")
    is (None | Some(Object({ "start": Number(1, ..), .. })))
  let next = self.with_fields([
    ("revisions", if empty { null } else { Json::object(record) }),
  ])
  ignore(next.revisions())
  next
}

///|
/// The drawing with new revisions counted from `start`, 0 or 1; those it has stay as typed.
fn Drawing::count_revisions_from(
  self : Drawing,
  start : Int32,
) -> Drawing raise DrawingError {
  let record = self.revision_record()
  record["numbering"] = { "start": number(start.to_double()) }
  self.with_revision_record(record)
}

///|
/// The drawing with its revision record as `change` leaves the lists of its rows and tags.
fn Drawing::changed_revisions(
  self : Drawing,
  change : (Array[Json], Array[Json]) -> Unit raise DrawingError,
) -> Drawing raise DrawingError {
  ignore(self.revisions())
  let record = self.revision_record()
  let items = (key : String) => {
    match record.get(key) {
      Some(Array(items)) => items.copy()
      _ => []
    }
  }
  let (rows, tags) = (items("rows"), items("tags"))
  change(rows, tags)
  record["rows"] = Json::array(rows)
  record["tags"] = Json::array(tags)
  self.with_revision_record(record)
}

///|
/// A text of digits alone, but for a plus sign in front, as a number.
fn whole_number(text : String) -> UInt64? {
  let digits = text.strip_prefix("+").unwrap_or(text)
  if digits.is_empty() || !digits.iter().all(c => c is ('0'..<='9')) {
    return None
  }
  Some(@string.parse_uint64(digits, radix=10)) catch {
    _ => None
  }
}

///|
/// The revision after the highest the drawing has given, its issued ones included.
pub fn Drawing::next_revision(self : Drawing) -> String raise DrawingError {
  let mut highest : UInt64? = None
  let mut start = 1UL
  ignore(self.revisions())
  if given(self.record, "revisions") is Some(Object(record)) {
    if record.get("numbering") is Some(Object({ "start": Number(n, ..), .. })) {
      start = n.to_uint64()
    }
    for key in ["rows", "issued"] {
      guard record.get(key) is Some(Array(items)) else { continue }
      for item in items {
        if item is Object({ "revision": String(text), .. }) &&
          whole_number(text) is Some(n) &&
          (highest is None || (highest is Some(h) && n > h)) {
          highest = Some(n)
        }
      }
    }
  }
  match highest {
    None => start.to_string()
    Some(n) => {
      require(
        n < 0xFFFFFFFFFFFFFFFFUL,
        "revision record: no revision follows the highest one",
      )
      (n + 1UL).to_string()
    }
  }
}

///|
fn write_texts(
  row : Map[String, Json],
  texts : Map[String, String],
) -> Unit raise DrawingError {
  for key, text in texts {
    require(
      revision_fields.contains(key),
      "a revision has no `\{key}`: its texts are \{revision_fields.join(", ")}",
    )
    row[key] = Json::string(text)
  }
}

///|
/// The drawing with one more revision of these texts, by `description`, `designer`, `checker`,
/// `date` and `revision` (the next number unless given), and its id.
pub fn Drawing::add_revision(
  self : Drawing,
  texts : Map[String, String],
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let id = self.new_id(ids)
  let next = self.next_revision()
  let made = self.changed_revisions((rows, _) => {
    let row : Map[String, Json] = Map([
      ("id", id_json(id)),
      ("sheet", Json::null()),
      ("revision", Json::string(next)),
      ("description", ""),
      ("designer", ""),
      ("checker", ""),
      ("date", ""),
      ("hidden", false),
      ("model_version", Json::null()),
    ])
    write_texts(row, texts)
    rows.push(Json::object(row))
  })
  (made, id)
}

///|
/// The drawing with these texts in revision `id`, and whether tables leave it out.
pub fn Drawing::set_revision(
  self : Drawing,
  id : UInt64,
  texts : Map[String, String],
  hidden? : Bool,
) -> Drawing raise DrawingError {
  self.changed_revisions((rows, _) => {
    guard rows.search_by(row => stored_id(row) == Some(id)) is Some(i) &&
      rows[i] is Object(row) else {
      raise Invalid("no revision row \{encode_id(id)}")
    }
    let row = row.copy()
    write_texts(row, texts)
    if hidden is Some(hidden) {
      row["hidden"] = Json::boolean(hidden)
    }
    rows[i] = Json::object(row)
  })
}

///|
/// The drawing without revision `id`. Its tags keep the revision they showed.
pub fn Drawing::remove_revision(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  self.changed_revisions((rows, tags) => {
    guard rows.search_by(row => stored_id(row) == Some(id)) is Some(i) &&
      rows[i] is Object(row) else {
      raise Invalid("no revision row \{encode_id(id)}")
    }
    for k, tag in tags {
      if tag is Object({ "row": String(on), .. } as tag) &&
        decode_id(on) == Some(id) {
        let tag = tag.copy()
        tag["lost"] = match tag.get("text") {
          Some(String(_) as text) => text
          _ => row.get("revision").unwrap_or("")
        }
        tags[k] = Json::object(tag)
      }
    }
    ignore(rows.remove(i))
  })
}

///|
/// The drawing with a tag of revision `row` round `at` on sheet `sheet`, and its id: a triangle with
/// the revision in it, or with `text`, its side `size` long.
pub fn Drawing::add_revision_tag(
  self : Drawing,
  row : UInt64,
  sheet : UInt64,
  at : Vec2,
  ids : IdSource,
  size~ : Double = TAG_MM,
  text? : String,
) -> (Drawing, UInt64) raise DrawingError {
  let id = self.new_id(ids)
  let made = self.changed_revisions((_, tags) => {
    tags.push({
      "id": id_json(id),
      "row": id_json(row),
      "sheet": id_json(sheet),
      "at": [number(at.x), number(at.y)],
      "size_mm": number(size),
      "text": match text {
        Some(text) => Json::string(text)
        None => Json::null()
      },
      "lost": Json::null(),
    })
  })
  (made, id)
}

///|
/// The drawing with revision tag `id` round `at` on its sheet.
pub fn Drawing::move_revision_tag(
  self : Drawing,
  id : UInt64,
  at : Vec2,
) -> Drawing raise DrawingError {
  self.changed_revisions((_, tags) => {
    guard tags.search_by(tag => stored_id(tag) == Some(id)) is Some(i) &&
      tags[i] is Object(tag) else {
      raise Invalid("no revision tag \{encode_id(id)}")
    }
    let tag = tag.copy()
    tag["at"] = [number(at.x), number(at.y)]
    tags[i] = Json::object(tag)
  })
}

///|
/// The drawing without revision tag `id`.
pub fn Drawing::remove_revision_tag(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  self.changed_revisions((_, tags) => {
    guard tags.search_by(tag => stored_id(tag) == Some(id)) is Some(i) else {
      raise Invalid("no revision tag \{encode_id(id)}")
    }
    ignore(tags.remove(i))
  })
}
