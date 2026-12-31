// Ported from crates/engine/src/cmd/drawing_table.rs (drawing.table.edit): how a table looks and
// which rows it shows.

///|
/// A part of what a column's cells say.
#derive(Eq, @debug.Debug)
pub(all) enum ColumnPart {
  Say(String)
  /// A row's value by its name: `item`, `part_number`, `name`, `description`, `revision`,
  /// `material`, `finish`, `quantity`, `count` or `mass` in a parts list; `revision`, `description`,
  /// `designer`, `checker` or `date` in a revision table. A name no row has says nothing.
  Value(String)
}

///|
/// A column of a table.
#derive(Eq, @debug.Debug)
pub(all) struct TableColumn {
  /// What filters and typed cells name it by.
  name : String
  heading : String
  shows : Array[ColumnPart]
  /// None: as wide as its widest line.
  width_mm : Double?
  align : TextAlign
  printed : Bool
}

///|
/// Which rows are shown.
pub(all) enum RowsShown {
  AllRows
  OnlyParts
  OnlyAssemblies
  OnlyPurchased
}

///|
/// Rows with a balloon on the table's sheet, or anywhere in the drawing.
pub(all) enum RowsBallooned {
  AnyRow
  BalloonOnSheet
  BalloonInDrawing
}

///|
pub(all) enum TableCorner {
  TopLeft
  TopRight
  BottomLeft
  BottomRight
}

///|
/// Changes of a table; what is `None` stays.
pub(all) struct TableChanges {
  /// The sheet it is on.
  sheet : UInt64?
  columns : Array[TableColumn]?
  /// Whether the heading is at the bottom, the rows running up from it.
  heading_below : Bool?
  /// The least height of a row, and of its capitals, in millimetres.
  row_height_mm : Double?
  cap_mm : Double?
  rows : RowsShown?
  ballooned : RowsBallooned?
  /// Columns by name, and the text a shown row's cell has there.
  contains : Array[(String, String)]?
  /// A corner of the sheet's drawing space it keeps to, moved by this much.
  corner : (TableCorner, Vec2)?
}

///|
/// No changes, for `{ ..TableChanges::none(), heading_below: … }`.
pub fn TableChanges::none() -> TableChanges {
  {
    sheet: None,
    columns: None,
    heading_below: None,
    row_height_mm: None,
    cap_mm: None,
    rows: None,
    ballooned: None,
    contains: None,
    corner: None,
  }
}

///|
/// The columns of table `id`, as `change_table` takes them.
pub fn Drawing::table_columns(
  self : Drawing,
  id : UInt64,
) -> Array[TableColumn] raise DrawingError {
  for item in self.stored("tables") {
    guard stored_id(item) == Some(id) &&
      item is Object({ "table": Object(table), .. }) else {
      continue
    }
    return as_list(needed(table, "columns"), "a table's columns").map(json => {
      let column = Column::read(json)
      {
        name: column.name,
        heading: column.heading,
        shows: column.content.map(part => {
          match part {
            Words(words) => Say(words)
            Field(_, key) => Value(key)
          }
        }),
        width_mm: column.width,
        align: column.align,
        printed: column.printed,
      }
    })
  }
  raise Invalid("the drawing has no table \{encode_id(id)}")
}

///|
fn TableColumn::to_json(self : TableColumn) -> Json raise DrawingError {
  if self.width_mm is Some(width) {
    table_rule(
      finite(width),
      "a column's width leaves room for its text and is at most 5000 mm",
    )
  }
  let content : Array[Json] = self.shows.map(part => {
    match part {
      Say(words) => { "text": Json::string(words) }
      Value(key) =>
        {
          "field": {
            "source": "row",
            "key": Json::string(key),
            "format": { "unit": Json::null(), "decimals": Json::null() },
          },
        }
    }
  })
  let out : Map[String, Json] = Map([
    ("name", Json::string(self.name)),
    ("heading", Json::string(self.heading)),
    ("content", Json::array(content)),
    ("width_mm", self.width_mm.map(number).unwrap_or(Json::null())),
    (
      "align",
      match self.align {
        Left => "left"
        Center => "centre"
        Right => "right"
      },
    ),
  ])
  if !self.printed {
    out["printed"] = false
  }
  Json::object(out)
}

///|
fn TableCorner::name(self : TableCorner) -> String {
  match self {
    TopLeft => "top_left"
    TopRight => "top_right"
    BottomLeft => "bottom_left"
    BottomRight => "bottom_right"
  }
}

///|
/// The drawing with table `id` changed. A typed cell or a text filter whose column goes away must
/// go first.
pub fn Drawing::change_table(
  self : Drawing,
  id : UInt64,
  changes : TableChanges,
) -> Drawing raise DrawingError {
  self.changed_table(id, record => {
    if changes.sheet is Some(sheet) {
      record["sheet"] = id_json(sheet)
    }
    if changes.corner is Some((corner, by)) {
      table_rule(by.is_finite(), "its place is at most 5000 mm on paper")
      record["place"] = anchored(corner.name(), by)
    }
    guard record.get("table") is Some(Object(table)) else {
      damaged("a table without its columns")
    }
    let table = table.copy()
    if changes.columns is Some(columns) {
      table["columns"] = Json::array(columns.map(c => c.to_json()))
    }
    if changes.heading_below is Some(below) {
      table["heading"] = if below { "bottom" } else { "top" }
    }
    if changes.row_height_mm is Some(height) {
      table_rule(
        finite(height),
        "a row's height is above 0 and at most 1000 mm",
      )
      table["row_height_mm"] = number(height)
    }
    if changes.cap_mm is Some(cap) {
      table_rule(
        finite(cap),
        "the text's cap height is above 0 and at most a row's height",
      )
      table["cap_mm"] = number(cap)
    }
    let filter : Map[String, Json] = match table.get("filter") {
      Some(Object(filter)) => filter.copy()
      _ => { "only": Json::null(), "text": [] }
    }
    if changes.rows is Some(rows) {
      filter["only"] = match rows {
        AllRows => Json::null()
        OnlyParts => "parts"
        OnlyAssemblies => "assemblies"
        OnlyPurchased => "purchased"
      }
    }
    match changes.ballooned {
      None => ()
      Some(AnyRow) => filter.remove("ballooned")
      Some(BalloonOnSheet) => filter["ballooned"] = "sheet"
      Some(BalloonInDrawing) => filter["ballooned"] = "drawing"
    }
    if changes.contains is Some(texts) {
      filter["text"] = Json::array(
        texts.map(one => {
          "column": Json::string(one.0),
          "contains": Json::string(one.1),
        }),
      )
    }
    table["filter"] = Json::object(filter)
    record["table"] = Json::object(table)
  })
}
