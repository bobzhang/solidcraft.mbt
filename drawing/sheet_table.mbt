// Ported from crates/doc/src/drawing/table.rs, crates/geom/src/revision.rs,
// crates/engine/src/drawing_table_paper.rs and crates/engine/src/drawing_revision_paper.rs: a
// drawing's tables on its sheets, its revision record, and the triangles that show a revision.

///|
/// The most tables a drawing has.
const MAX_TABLES : Int32 = 1000

///|
const MAX_REVISIONS : Int32 = 1000

///|
/// The most entries of the issued history, and the most tags.
const MAX_ISSUED : Int32 = 10000

///|
/// What a table lists.
priv enum TableKind {
  PartsList(PartsList)
  Revisions
}

///|
/// How a parts list shows a mass.
priv struct MassFormat {
  grams : Double
  decimals : Int32
}

///|
/// The parts a parts list lists.
priv struct PartsList {
  source : UInt64
  /// 0 is the design itself.
  component : UInt64
  /// `flat`, `top` or `all`.
  levels : String
  by_definition : Bool
  /// Whether what a numbered part holds is listed under it.
  fold : Bool
  purchased_contents : Bool
  mass : MassFormat
  hardware : Bool
}

///|
/// Where a table stands: a corner of the sheet's drawing space with an offset, or its top left.
priv enum TablePlace {
  Corner(right~ : Bool, top~ : Bool, Vec2)
  At(Vec2)
}

///|
/// A table on a sheet.
priv struct SheetTable {
  id : UInt64
  sheet : UInt64
  kind : TableKind
  table : Table
  place : TablePlace
}

///|
/// A table that is drawn: the box round it and what it lists.
pub struct ShownTable {
  id : UInt64
  /// `parts_list` or `revision_table`.
  kind : String
  box : Aabb2
  /// The cells of its heading, and its rows.
  heading : Array[ShownCell]
  rows : Array[ShownRow]
}

///|
/// A row of a table that is drawn. Its key stays with it, whatever its place.
pub struct ShownRow {
  key : String
  box : Aabb2
  cells : Array[ShownCell]
}

///|
/// A cell of a table that is drawn.
pub struct ShownCell {
  column : String
  box : Aabb2
  /// The value a text typed over it stands for.
  replaced : String?
  /// Whether a word is wider than its column.
  too_wide : Bool
  /// Whether its lines are higher than its row.
  too_high : Bool
  /// What it says, line by line.
  text : String
}

///|
fn PartsList::read(json : Json) -> PartsList raise DrawingError {
  let f = fields_of(json, "a parts list", [
    "of", "levels", "group_by", "group_children", "show_purchased_contents", "mass",
    "press_in_hardware",
  ])
  let flag = (key : String) => {
    match given(f, key) {
      Some(json) => as_bool(json, "a parts list's `\{key}`")
      None => false
    }
  }
  let (source, component) = match given(f, "of") {
    Some(json) => {
      let of = fields_of(json, "what a parts list lists", [
        "source", "component",
      ])
      let component = as_number(needed(of, "component"), "a component")
      require(
        component >= 0.0 && component.floor() == component,
        "damaged drawing: a component is a whole number",
      )
      (as_id(needed(of, "source")), component.to_uint64())
    }
    None => (0UL, 0UL)
  }
  let mass = match given(f, "mass") {
    Some(json) => {
      let mass = fields_of(json, "a parts list's mass", ["unit", "decimals"])
      let decimals = as_number(needed(mass, "decimals"), "a mass's decimals")
      require(
        decimals >= 0.0 && decimals <= 6.0 && decimals.floor() == decimals,
        "a mass shows at most 6 decimals",
      )
      {
        grams: match needed(mass, "unit") {
          String("g") => 1.0
          String("kg") => 1000.0
          String("lb") => 453.59237
          _ => damaged("unknown unit of mass")
        },
        decimals: decimals.to_int(),
      }
    }
    None => { grams: 1000.0, decimals: 2, }
  }
  {
    source,
    component,
    levels: match given(f, "levels") {
      None => "flat"
      Some(String("flat" | "top" | "all" as levels)) => levels
      _ => damaged("a parts list's levels are `flat`, `top` or `all`")
    },
    by_definition: match given(f, "group_by") {
      None | Some(String("part_number")) => false
      Some(String("definition")) => true
      _ =>
        damaged("a parts list is grouped by `part_number` or by `definition`")
    },
    fold: flag("group_children"),
    purchased_contents: flag("show_purchased_contents"),
    mass,
    hardware: flag("press_in_hardware"),
  }
}

///|
fn SheetTable::read(json : Json) -> SheetTable raise DrawingError {
  let f = fields_of(json, "a table", ["id", "sheet", "kind", "table", "place"])
  let point = (json : Json) => {
    let at = as_numbers(json, 2, "a table's place")
    require(
      is_paper_coordinate(at[0]) && is_paper_coordinate(at[1]),
      "its place is at most 5000 mm on paper",
    )
    vec2(at[0], at[1])
  }
  {
    id: as_id(needed(f, "id")),
    sheet: as_id(needed(f, "sheet")),
    kind: match needed(f, "kind") {
      String("revision") => Revisions
      json =>
        match variant_of(json, "a table's kind") {
          ("parts_list", inner) => PartsList(PartsList::read(inner))
          (name, _) => damaged("unknown kind of table `\{name}`")
        }
    },
    table: Table::read(needed(f, "table")),
    place: match variant_of(needed(f, "place"), "a table's place") {
      ("at", at) => At(point(at))
      ("anchor", inner) => {
        let f = fields_of(inner, "a table's place", ["corner", "offset_mm"])
        let offset = match given(f, "offset_mm") {
          Some(json) => point(json)
          None => vec2(0.0, 0.0)
        }
        match needed(f, "corner") {
          String("top_left") => Corner(right=false, top=true, offset)
          String("top_right") => Corner(right=true, top=true, offset)
          String("bottom_left") => Corner(right=false, top=false, offset)
          String("bottom_right") => Corner(right=true, top=false, offset)
          _ => damaged("unknown corner of a sheet")
        }
      }
      (name, _) => damaged("unknown place of a table `\{name}`")
    },
  }
}

///|
/// The rules of the stored tables.
fn Drawing::check_tables(self : Drawing) -> Unit raise DrawingError {
  let tables = self.stored("tables")
  require(
    tables.length() <= MAX_TABLES,
    "a drawing has at most \{MAX_TABLES} tables",
  )
  let mut before = 0UL
  for json in tables {
    let id = stored_id(json).unwrap_or(0UL)
    require(id >= before, "a drawing lists its tables by id")
    before = id
    try {
      let t = SheetTable::read(json)
      require(
        self.sheet(t.sheet) is Some(_),
        "it is on sheet \{encode_id(t.sheet)}, which the drawing doesn't have",
      )
      ignore(t.table.check())
      match t.kind {
        PartsList(list) =>
          require(
            (
              self.sources.is_empty() &&
              list.source == 0UL &&
              list.component == 0UL
            ) ||
            self.sources.iter().any(s => s.id == list.source),
            "it lists source \{encode_id(list.source)}, which the drawing doesn't have",
          )
        Revisions =>
          require(
            t.table.filter.ballooned is None,
            "only a parts list has rows a balloon reads",
          )
      }
    } catch {
      Invalid(why) => {
        let why = match why.strip_prefix("damaged drawing: ") {
          Some(why) => why.to_owned()
          None => why
        }
        raise Invalid("table \{encode_id(id)}: \{why}")
      }
      e => raise e
    }
  }
}

///|
/// One revision, as people typed it.
priv struct RevisionRow {
  id : UInt64
  hidden : Bool
  /// Its texts by their fields.
  fields : Map[String, String]
}

///|
/// A triangle on a sheet that shows a row's revision.
priv struct RevisionTag {
  id : UInt64
  sheet : UInt64
  at : Vec2
  /// The length of a side.
  size : Double
  shows : String
}

///|
/// A drawing's revisions.
priv struct Revisions {
  rows : Array[RevisionRow]
  tags : Array[RevisionTag]
}

///|
fn revision_rule(holds : Bool, why : String) -> Unit raise DrawingError {
  require(holds, "revision record: \{why}")
}

///|
fn is_label(text : String) -> Bool {
  @utf8.encode(text).length() <= MAX_CELL_BYTES && !text.iter().any(is_control)
}

///|
let revision_fields : ReadOnlyArray[String] = [
  "revision", "description", "designer", "checker", "date",
]

///|
fn RevisionRow::read(json : Json) -> RevisionRow raise DrawingError {
  let f = fields_of(json, "a revision", [
    "id", "sheet", "revision", "description", "designer", "checker", "date", "hidden",
    "model_version",
  ])
  let fields : Map[String, String] = Map([])
  let mut bytes = 0
  for key in revision_fields {
    let text = match given(f, key) {
      Some(json) => as_text(json, "a revision's `\{key}`")
      None =>
        if key == "revision" {
          damaged("a revision has no `revision`")
        } else {
          ""
        }
    }
    if key == "revision" {
      revision_rule(is_label(text), "a label is one line of at most 4096 bytes")
    } else {
      bytes += @utf8.encode(text).length()
      revision_rule(
        bytes <= MAX_CELL_BYTES,
        "a cell's text is at most 4096 bytes",
      )
      revision_rule(
        !text.iter().any(c => is_control(c) && c != '\n'),
        "a cell's text has no control character but a line break",
      )
    }
    fields[key] = text
  }
  if given(f, "model_version") is Some(json) {
    let version = fields_of(json, "a model version", ["path", "change"])
    for key in ["path", "change"] {
      revision_rule(
        is_label(as_text(needed(version, key), "a model version")),
        "a label is one line of at most 4096 bytes",
      )
    }
  }
  {
    id: as_id(needed(f, "id")),
    hidden: match given(f, "hidden") {
      Some(json) => as_bool(json, "`hidden`")
      None => false
    },
    fields,
  }
}

///|
/// The drawing's revisions, by the record's own rules.
fn Drawing::revisions(self : Drawing) -> Revisions raise DrawingError {
  guard given(self.record, "revisions") is Some(json) else {
    return { rows: [], tags: [], }
  }
  let f = fields_of(json, "a revision record", [
    "numbering", "per_sheet", "rows", "issued", "tags",
  ])
  let per_sheet = match given(f, "per_sheet") {
    Some(json) => as_bool(json, "`per_sheet`")
    None => false
  }
  require(!per_sheet, "a drawing keeps one revision record for all its sheets")
  let list = (key : String) => {
    match given(f, key) {
      Some(json) => as_list(json, "a revision record's `\{key}`")
      None => []
    }
  }
  let (stored_rows, issued, tags) = (list("rows"), list("issued"), list("tags"))
  revision_rule(
    stored_rows.length() <= MAX_REVISIONS,
    "a record has at most 1000 rows",
  )
  revision_rule(
    issued.length() <= MAX_ISSUED,
    "a record's issued history holds at most 10,000 entries",
  )
  revision_rule(tags.length() <= MAX_ISSUED, "a record has at most 10,000 tags")
  if given(f, "numbering") is Some(json) {
    let numbering = fields_of(json, "a record's numbering", ["start"])
    let start = as_number(needed(numbering, "start"), "where numbers start")
    revision_rule(start == 0.0 || start == 1.0, "numbers start at 0 or 1")
  }
  let ids : Set[UInt64] = Set([])
  let own = (id : UInt64) => {
    revision_rule(!ids.contains(id), "each row and tag has its own id")
    ids.insert(id)
  }
  let rows = stored_rows.map(json => {
    let row = RevisionRow::read(json)
    own(row.id)
    revision_rule(
      !(json is Object(f) && given(f, "sheet") is Some(_)),
      "a row has a sheet when the record is kept per sheet, and only then",
    )
    row
  })
  let copies : Set[UInt64] = Set([])
  for json in issued {
    let row = RevisionRow::read(json)
    revision_rule(!copies.contains(row.id), "a row is issued once")
    copies.insert(row.id)
  }
  // An issued copy keeps its row's id: only a tag can't have it.
  copies.each(id => ids.insert(id))
  let tags = tags.map(json => {
    let f = fields_of(json, "a revision tag", [
      "id", "row", "sheet", "at", "size_mm", "text", "lost",
    ])
    let id = as_id(needed(f, "id"))
    own(id)
    let row = as_id(needed(f, "row"))
    let text = given(f, "text").map(t => as_text(t, "a tag's text"))
    let lost = given(f, "lost").map(t => as_text(t, "a tag's revision"))
    let bound = rows.iter().find_first(r => r.id == row)
    revision_rule(
      lost is Some(_) || bound is Some(_),
      "a tag is bound to a row",
    )
    let at = as_numbers(needed(f, "at"), 2, "a tag's place")
    revision_rule(
      is_paper_coordinate(at[0]) && is_paper_coordinate(at[1]),
      "a tag is on paper",
    )
    let size = as_number(needed(f, "size_mm"), "a tag's side")
    revision_rule(size >= 1.0 && size <= 50.0, "a tag's side is 1 to 50 mm")
    for text in [text, lost] {
      if text is Some(text) {
        revision_rule(
          is_label(text),
          "a label is one line of at most 4096 bytes",
        )
      }
    }
    let sheet = as_id(needed(f, "sheet"))
    require(
      self.sheet(sheet) is Some(_),
      "a revision tag is on one of the drawing's sheets",
    )
    let shows = match (lost, text, bound) {
      (Some(lost), _, _) => lost
      (_, Some(text), _) => text
      (_, _, Some(row)) => row.fields.get("revision").unwrap_or("")
      _ => ""
    }
    { id, sheet, at: vec2(at[0], at[1]), size, shows, }
  })
  { rows, tags, }
}

///|
/// The rows a revision table reads: those that aren't hidden, by their ids as a design writes them.
fn Revisions::table_rows(self : Revisions) -> Array[TableRow] {
  self.rows
  .filter(row => !row.hidden)
  .map(row => {
    key: encode_id(row.id),
    assembly: false,
    purchased: false,
    fields: row.fields,
  })
}

///|
/// The right end of the heading's outer edge of a table of `size` at `place`, in the drawing space.
fn TablePlace::corner_of(
  self : TablePlace,
  below : Bool,
  size : Vec2,
  space : Aabb2,
) -> Vec2 {
  let top_left = match self {
    At(at) => at
    Corner(right~, top~, by) =>
      vec2(
        (if right { space.max.x - size.x } else { space.min.x }) + by.x,
        (if top { space.max.y } else { space.min.y + size.y }) + by.y,
      )
  }
  vec2(
    top_left.x + size.x,
    if below {
      top_left.y - size.y
    } else {
      top_left.y
    },
  )
}

///|
/// The table with `rows` on paper in the drawing space, where it stands, and why a word of it is
/// left off.
fn SheetTable::items(
  self : SheetTable,
  rows : Array[TableRow],
  space : Aabb2,
  lettering : Lettering,
) -> (Array[Item], ShownTable, String?) raise DrawingError {
  let cap = self.table.cap
  // Each word is measured once for both layouts and for its place.
  let words : Map[String, Result[PaperLines, DrawingError]] = Map([])
  let word = (text : String) => {
    match words.get(text) {
      Some(set) => set
      None => {
        let set : Result[PaperLines, DrawingError] = Ok(
          lettering.lines(text, cap, None, Left),
        ) catch {
          e => Err(e)
        }
        words[text] = set
        set
      }
    }
  }
  let measure = (text : String, _) => {
    match word(text) {
      Ok(lines) => lines.widest()
      Err(_) => 0.0
    }
  }
  let sized = self.table.layout(rows, vec2(0.0, 0.0), measure).outline
  let corner = self.place.corner_of(
    self.table.heading_below,
    sized.max - sized.min,
    space,
  )
  let layout = self.table.layout(rows, corner, measure)
  let items = layout.strokes()
  let unset = []
  for row in [layout.heading, ..layout.rows] {
    for cell in row.cells {
      let along = match cell.align {
        Left => 0.0
        Center => 0.5
        Right => 1.0
      }
      for line in cell.lines {
        let (at, text) = line
        match word(text) {
          Ok(lines) =>
            for run in lines.set(at - vec2(lines.widest() * along, 0.0)) {
              items.push(Item::Text(run))
            }
          Err(e) => unset.push("`\{text}`: \{e.message()}")
        }
      }
    }
  }
  let why = match unset {
    [] => None
    [one] => Some("the drawing's fonts can't set \{one}")
    [one, ..] =>
      Some(
        "the drawing's fonts can't set \{one} (and \{unset.length() - 1} more)",
      )
  }
  let columns = self.table.columns.filter(c => c.printed)
  let cells_of = (row : TableRowLayout) => {
    row.cells.mapi((i, cell) => {
      let cell : ShownCell = {
        column: columns[i].name,
        box: cell.rect,
        replaced: cell.replaced,
        too_wide: cell.too_wide,
        too_high: cell.too_high,
        text: cell.lines.map(line => line.1).join("\n"),
      }
      cell
    })
  }
  let shown = layout.rows.filter_map(row => {
    guard row.key is Some(key) else { return None }
    Some({ key, box: row.rect, cells: cells_of(row), })
  })
  let shown = {
    id: self.id,
    kind: match self.kind {
      PartsList(_) => "parts_list"
      Revisions => "revision_table"
    },
    box: layout.outline,
    heading: cells_of(layout.heading),
    rows: shown,
  }
  (items, shown, why)
}

///|
/// The tag in lines `width` wide: a triangle standing on its base round its place, and what it
/// shows as large as fits it; and why that is left off.
fn RevisionTag::items(
  self : RevisionTag,
  width : Double,
  lettering : Lettering,
) -> (Array[Item], String?) raise DrawingError {
  let root3 = 3.0.sqrt()
  let height = self.size * root3 * 0.5
  let base = self.at.y - self.size / (2.0 * root3)
  let corners = [
    vec2(self.at.x, base + height),
    vec2(self.at.x - self.size * 0.5, base),
    vec2(self.at.x + self.size * 0.5, base),
  ]
  let path = Array::makei(3, i => {
    Seg2::Line(a=corners[i], b=corners[(i + 1) % 3])
  })
  let items = [Item::Stroke(path~, closed=true, width~, pattern=None)]
  let measured = lettering.text(self.shows, TEXT_MM) catch {
    e => return (items, Some(e.message()))
  }
  if measured.runs.is_empty() {
    return (items, None)
  }
  // A text `wide` caps across stays a gap from the sloping edges while
  // cap (1 + √3 wide / 2) + 3 gaps <= the height.
  let wide = measured.half.x / measured.half.y
  let slope = 1.0 + root3 * wide * 0.5
  let fit = (height - 3.0 * GAP_MM) / slope
  let least = 0.5
  let cap = fmin(fit, TEXT_MM)
  if fit.is_nan() || cap < least {
    let holds = ((least * slope + 3.0 * GAP_MM) * 2.0 / root3 * 10.0).ceil() /
      10.0
    return (
      items,
      Some(
        "its side is too short for its text: it needs a side of at least \{holds} mm",
      ),
    )
  }
  let text = lettering.text(self.shows, cap)
  let lowest = base + GAP_MM + text.half.y
  let highest = base + height - 2.0 * GAP_MM - root3 * text.half.x - text.half.y
  let centre = vec2(self.at.x, fmin(fmax(self.at.y, lowest), highest))
  items.append(text.placed(cap, centre, vec2(1.0, 0.0)))
  (items, None)
}

///|
/// The tables on sheet `id`, by id.
fn Drawing::tables_on(
  self : Drawing,
  id : UInt64,
) -> Array[SheetTable] raise DrawingError {
  self.stored("tables").map(SheetTable::read).filter(t => t.sheet == id)
}

///|
/// The rows of `table`.
fn Drawing::rows_of(
  self : Drawing,
  table : SheetTable,
  subject : () -> Result[Subject, DrawingError],
) -> Array[TableRow] raise DrawingError {
  match table.kind {
    Revisions => self.revisions().table_rows()
    PartsList(list) => self.parts_rows(table, list, subject)
  }
}
