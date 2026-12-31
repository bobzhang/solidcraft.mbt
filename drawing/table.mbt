// Ported from crates/geom/src/table.rs: a sheet table as data in sheet millimetres. Its columns
// read each row's fields; a filter hides rows and an override shows its text in one cell. A
// column without a set width is as wide as its widest line, a cell breaks between words to fit
// its column, and its row grows to hold its lines.

///|
/// The most rows a table lists, and the most overrides it keeps.
const MAX_TABLE_ROWS : Int32 = 10000

///|
const MAX_TABLE_COLUMNS : Int32 = 64

///|
/// The most bytes of text a table and its rows hold in all.
const MAX_TABLE_BYTES : Int32 = 1 << 20

///|
/// The distance between baselines, in cap heights.
const LINE_PITCH : Double = 10.0 / 7.0

///|
const MAX_ROW_KEY_BYTES : Int32 = 2048

///|
/// The row field that says how many balloons point at a parts list's row, for its editor alone.
const BALLOONED : String = "ballooned"

///|
priv struct Column {
  /// Overrides and filters name it.
  name : String
  heading : String
  content : Array[CellPart]
  width : Double?
  align : TextAlign
  /// One that isn't is worked out for filters and overrides alone.
  printed : Bool
}

///|
/// One kind of row.
priv enum OnlyRows {
  Parts
  Assemblies
  Purchased
}

///|
/// Where a row's balloons are counted.
priv enum BalloonScope {
  OnSheet
  InDrawing
}

///|
/// Which rows are shown: those of a kind, ballooned, whose cells contain every text.
priv struct RowFilter {
  only : OnlyRows?
  ballooned : BalloonScope?
  /// Columns by name, and what their cells contain.
  text : Array[(String, String)]
}

///|
/// The text one cell shows in place of its value.
priv struct CellOverride {
  row : String
  column : String
  text : String
}

///|
/// A sheet table's definition.
priv struct Table {
  columns : Array[Column]
  /// Whether the heading is at the bottom, the rows running up from it.
  heading_below : Bool
  /// The least height of a row.
  row_height : Double
  cap : Double
  outline_line : Double
  cell_line : Double
  filter : RowFilter
  overrides : Array[CellOverride]
}

///|
/// One row as a table reads it: its key and its values by field, formatted.
priv struct TableRow {
  key : String
  assembly : Bool
  purchased : Bool
  fields : Map[String, String]
}

///|
/// One cell placed: its rectangle, and its lines of text by their anchors on their baselines.
priv struct TableCell {
  rect : Aabb2
  lines : Array[(Vec2, String)]
  align : TextAlign
  /// The value an override replaces.
  replaced : String?
  /// Whether a word is wider than its column.
  too_wide : Bool
  /// Whether its lines are higher than its row.
  too_high : Bool
}

///|
/// One row placed, by its key (none for the heading).
priv struct TableRowLayout {
  key : String?
  rect : Aabb2
  cells : Array[TableCell]
}

///|
/// A table placed on a sheet.
priv struct TableLayout {
  outline : Aabb2
  outline_line : Double
  cell_line : Double
  heading : TableRowLayout
  rows : Array[TableRowLayout]
}

///|
fn table_rule(holds : Bool, why : String) -> Unit raise DrawingError {
  require(holds, "table: \{why}")
}

///|
/// Text of at most 4096 bytes without a control character but a line break.
fn check_table_text(text : String) -> Unit raise DrawingError {
  table_rule(
    @utf8.encode(text).length() <= MAX_CELL_BYTES,
    "a cell's text is at most 4096 bytes",
  )
  table_rule(
    !text.iter().any(c => is_control(c) && c != '\n'),
    "a cell's text has no control character but a line break",
  )
}

///|
fn check_table_label(text : String) -> Unit raise DrawingError {
  table_rule(
    @utf8.encode(text).length() <= MAX_CELL_BYTES &&
    !text.iter().any(is_control),
    "a label is one line of at most 4096 bytes",
  )
}

///|
fn Column::read(json : Json) -> Column raise DrawingError {
  let f = fields_of(json, "a table's column", [
    "name", "heading", "content", "width_mm", "align", "printed",
  ])
  let content = needed(f, "content")
  for part in as_list(content, "a cell's content") {
    if part is Object({ "field": Object({ "format": Object(format), .. }), .. }) {
      table_rule(
        given(format, "unit") is None && given(format, "decimals") is None,
        "a row field is shown as the row gives it",
      )
    }
  }
  {
    name: as_text(needed(f, "name"), "a column's name"),
    heading: as_text(needed(f, "heading"), "a column's heading"),
    content: read_content(content),
    width: given(f, "width_mm").map(w => as_number(w, "a column's width")),
    align: read_align(given(f, "align")),
    printed: match given(f, "printed") {
      Some(json) => as_bool(json, "`printed`")
      None => true
    },
  }
}

///|
fn RowFilter::read(json : Json?) -> RowFilter raise DrawingError {
  guard json is Some(json) else {
    return { only: None, ballooned: None, text: [], }
  }
  let f = fields_of(json, "a table's filter", ["only", "ballooned", "text"])
  {
    only: match given(f, "only") {
      None => None
      Some(String("parts")) => Some(Parts)
      Some(String("assemblies")) => Some(Assemblies)
      Some(String("purchased")) => Some(Purchased)
      _ => damaged("a table shows only `parts`, `assemblies` or `purchased`")
    },
    ballooned: match given(f, "ballooned") {
      None => None
      Some(String("sheet")) => Some(OnSheet)
      Some(String("drawing")) => Some(InDrawing)
      _ => damaged("balloons are counted on the `sheet` or in the `drawing`")
    },
    text: match given(f, "text") {
      None => []
      Some(json) =>
        as_list(json, "a table's text filters").map(json => {
          let f = fields_of(json, "a text filter", ["column", "contains"])
          (
            as_text(needed(f, "column"), "a filter's column"),
            as_text(needed(f, "contains"), "a filter's text"),
          )
        })
    },
  }
}

///|
fn Table::read(json : Json) -> Table raise DrawingError {
  let f = fields_of(json, "a table's definition", [
    "columns", "heading", "row_height_mm", "cap_mm", "outline_line_mm", "cell_line_mm",
    "filter", "overrides",
  ])
  let size = (key : String) => as_number(needed(f, key), "a table's `\{key}`")
  {
    columns: as_list(needed(f, "columns"), "a table's columns").map(
      Column::read,
    ),
    heading_below: match given(f, "heading") {
      None | Some(String("top")) => false
      Some(String("bottom")) => true
      _ => damaged("a table's heading is at the `top` or the `bottom`")
    },
    row_height: match given(f, "row_height_mm") {
      Some(json) => as_number(json, "a table's `row_height_mm`")
      None => 7.0
    },
    cap: size("cap_mm"),
    outline_line: size("outline_line_mm"),
    cell_line: size("cell_line_mm"),
    filter: RowFilter::read(given(f, "filter")),
    overrides: match given(f, "overrides") {
      None => []
      Some(json) =>
        as_list(json, "a table's overrides").map(json => {
          let f = fields_of(json, "an override", ["row", "column", "text"])
          {
            row: as_text(needed(f, "row"), "an override's row"),
            column: as_text(needed(f, "column"), "an override's column"),
            text: as_text(needed(f, "text"), "an override's text"),
          }
        })
    },
  }
}

///|
/// Counts bytes of text against the most a table holds.
priv struct TextBudget {
  mut used : Int32
}

///|
fn TextBudget::add(self : TextBudget, text : String) -> Unit raise DrawingError {
  self.used += @utf8.encode(text).length()
  table_rule(
    self.used <= MAX_TABLE_BYTES,
    "a table holds at most 1 MiB of text",
  )
}

///|
/// Checks the definition on its own, and gives the bytes of text it holds.
fn Table::check(self : Table) -> TextBudget raise DrawingError {
  table_rule(
    !self.columns.is_empty() && self.columns.length() <= MAX_TABLE_COLUMNS,
    "a table has 1 to 64 columns",
  )
  table_rule(
    self.columns.iter().any(c => c.printed),
    "a table prints at least one column",
  )
  table_rule(
    self.overrides.length() <= MAX_TABLE_ROWS,
    "a table keeps at most 10,000 overrides",
  )
  table_rule(
    self.filter.text.length() <= MAX_TABLE_COLUMNS,
    "a table has at most 64 text filters",
  )
  let height = self.row_height
  table_rule(
    height > 0.0 && height <= 1000.0,
    "a row's height is above 0 and at most 1000 mm",
  )
  table_rule(
    self.cap > 0.0 && self.cap <= height,
    "the text's cap height is above 0 and at most a row's height",
  )
  table_rule(
    [self.outline_line, self.cell_line]
    .iter()
    .all(line => line > 0.0 && line <= MAX_LINE_MM),
    "a table's lines are above 0 and at most 10 mm wide",
  )
  let budget : TextBudget = { used: 0, }
  let names : Set[String] = Set([])
  for column in self.columns {
    table_rule(
      is_snake_case(column.name),
      "a column's name is snake case and at most 64 characters",
    )
    table_rule(
      !names.contains(column.name),
      "no two columns have the same name",
    )
    names.insert(column.name)
    check_table_label(column.heading)
    table_rule(column.content.length() <= 64, "a cell has at most 64 parts")
    let words = column.content.map(part => {
      match part {
        Words(words) => words
        Field(_, key) => key
      }
    })
    check_table_text(words.join(""))
    for part in column.content {
      match part {
        Words(words) => budget.add(words)
        Field(source, key) => {
          table_rule(source is Row, "a table's cells read their row")
          table_rule(
            !(column.printed && key == BALLOONED),
            "the ballooned column is for the editor only: it isn't printed",
          )
          budget.add(key)
        }
      }
    }
    budget.add(column.heading)
    if column.width is Some(width) {
      let room = width >
        2.0 * PADDING_MM + fmax(self.outline_line, self.cell_line)
      table_rule(
        room && width <= MAX_SIDE_MM,
        "a column's width leaves room for its text and is at most 5000 mm",
      )
    }
  }
  for one in self.filter.text {
    table_rule(names.contains(one.0), "a text filter names a column")
    check_table_label(one.1)
    budget.add(one.1)
  }
  let cells : Set[(String, String)] = Set([])
  for o in self.overrides {
    table_rule(
      @utf8.encode(o.row).length() <= MAX_ROW_KEY_BYTES,
      "a row's key is at most 2048 bytes",
    )
    table_rule(names.contains(o.column), "an override names a column")
    table_rule(
      !cells.contains((o.row, o.column)),
      "no two overrides are for one cell",
    )
    cells.insert((o.row, o.column))
    check_table_text(o.text)
    budget.add(o.row)
    budget.add(o.text)
  }
  budget
}

///|
/// The rows the filter lets through, in order, each with its printed cells' text and the value an
/// override replaces. The filters read every column.
fn Table::shown(
  self : Table,
  rows : Array[TableRow],
  budget : TextBudget,
) -> Array[(TableRow, Array[(String, String?)])] raise DrawingError {
  let overrides : Map[(String, String), String] = Map([])
  for o in self.overrides {
    overrides[(o.row, o.column)] = o.text
  }
  let filters = self.filter.text.map(one => {
    (self.columns.search_by(c => c.name == one.0), lowered(one.1))
  })
  let shown = []
  for row in rows {
    let kind = match self.filter.only {
      None => true
      Some(Parts) => !row.assembly
      Some(Assemblies) => row.assembly
      Some(Purchased) => row.purchased
    }
    // A row's count is worked out in the filter's scope, so over 0 is ballooned there.
    let ballooned = self.filter.ballooned is None ||
      (
        row.fields.get(BALLOONED) is Some(n) &&
        !n.is_empty() &&
        n.iter().all(c => c is ('0'..<='9')) &&
        n.iter().any(c => c != '0')
      )
    if !kind || !ballooned {
      continue
    }
    let cells = []
    for column in self.columns {
      let value = StringBuilder()
      for part in column.content {
        value.write_string(
          match part {
            Words(words) => words
            Field(_, key) => row.fields.get(key).unwrap_or("")
          },
        )
      }
      let value = value.to_string()
      budget.add(value)
      cells.push(
        match overrides.get((row.key, column.name)) {
          Some(text) => (text, Some(value))
          None => (value, None)
        },
      )
    }
    let passes = filters
      .iter()
      .all(one => one.0 is Some(i) && lowered(cells[i].0).contains(one.1))
    if passes {
      let printed = []
      for i, cell in cells {
        if self.columns[i].printed {
          printed.push(cell)
        }
      }
      shown.push((row, printed))
    }
  }
  shown
}

///|
fn lowered(text : String) -> String {
  text.to_lower()
}

///|
/// A text's lines as written: none for an empty text.
fn lines_of(text : String) -> Array[String] {
  if text.is_empty() {
    []
  } else {
    text.split("\n").map(line => line.to_owned()).to_array()
  }
}

///|
/// `text`'s lines in a box `room` wide, and whether a word is wider than the box. A line that fits
/// is kept as written; one that doesn't is broken between words.
fn wrap_words(
  text : String,
  room : Double,
  width : (String) -> Double raise DrawingError,
) -> (Array[String], Bool) raise DrawingError {
  let lines = []
  let mut too_wide = false
  for paragraph in lines_of(text) {
    if width(paragraph) <= room {
      lines.push(paragraph)
      continue
    }
    let words = []
    let word = StringBuilder()
    for c in paragraph {
      if c.is_whitespace() {
        words.push(word.to_string())
        word.reset()
      } else {
        word.write_char(c)
      }
    }
    words.push(word.to_string())
    let mut line = ""
    for word in words {
      if word.is_empty() {
        continue
      }
      let tried = if line.is_empty() { word } else { "\{line} \{word}" }
      if line.is_empty() || width(tried) <= room {
        line = tried
      } else {
        lines.push(line)
        line = word
      }
      if line == word {
        too_wide = too_wide || width(word) > room
      }
    }
    lines.push(line)
  }
  (lines, too_wide)
}

///|
/// The table with the right end of its heading's outer edge at `corner`, showing the rows the
/// filter lets through. `measure` is the width of one line of text.
fn Table::layout(
  self : Table,
  rows : Array[TableRow],
  corner : Vec2,
  measure : (String, Double) -> Double,
) -> TableLayout raise DrawingError {
  let budget = self.check()
  table_rule(
    rows.length() <= MAX_TABLE_ROWS,
    "a table lists at most 10,000 rows",
  )
  let on_paper = (p : Vec2) => {
    p.x.abs() <= MAX_COORDINATE_MM && p.y.abs() <= MAX_COORDINATE_MM
  }
  table_rule(on_paper(corner), "a table lies within the paper's coordinates")
  let keys : Set[String] = Set([])
  for row in rows {
    table_rule(
      @utf8.encode(row.key).length() <= MAX_ROW_KEY_BYTES,
      "a row's key is at most 2048 bytes",
    )
    table_rule(!keys.contains(row.key), "no two rows have the same key")
    keys.insert(row.key)
    budget.add(row.key)
    for key, value in row.fields {
      table_rule(
        @utf8.encode(key).length() <= 256,
        "a row field's key is at most 256 bytes",
      )
      check_table_text(value)
    }
  }
  let shown = self.shown(rows, budget)
  let columns = self.columns.filter(c => c.printed)
  let width = (text : String) => {
    let w = measure(text, self.cap)
    table_rule(
      finite(w) && w >= 0.0,
      "a measured text is finite and at least 0 mm wide",
    )
    w
  }
  let half = (outline : Bool) => {
    (if outline { self.outline_line } else { self.cell_line }) / 2.0
  }
  // Each column's edges from the left, and how far its lines reach into it.
  let insets = Array::makei(columns.length(), i => {
    (half(i == 0), half(i + 1 == columns.length()))
  })
  let edges = []
  let mut x = 0.0
  for i, column in columns {
    let (left, right) = insets[i]
    let w = match column.width {
      Some(w) => w
      None => {
        let mut widest = 0.0
        let texts = [column.heading, ..shown.map(row => row.1[i].0)]
        for text in texts {
          for line in text.split("\n") {
            widest = fmax(widest, width(line.to_owned()))
          }
        }
        widest + 2.0 * PADDING_MM + left + right
      }
    }
    edges.push((x, x + w))
    x += w
  }
  let table_width = x
  // Each row's lines, from the heading, wrapped to its column.
  let pitch = self.cap * LINE_PITCH
  let wrapped = []
  for
    texts in [
      columns.map(c => c.heading),
      ..shown.map(row => row.1.map(cell => cell.0)),
    ] {
    let cells = []
    for i, text in texts {
      let (x0, x1) = edges[i]
      let (left, right) = insets[i]
      let room = x1 - x0 - left - right - 2.0 * PADDING_MM
      cells.push(
        if columns[i].width is None {
          (lines_of(text), false)
        } else {
          wrap_words(text, room, width)
        },
      )
    }
    wrapped.push(cells)
  }
  // Heights from the top: the heading first or last.
  let order = Array::makei(wrapped.length(), i => i)
  if self.heading_below {
    order.rev_in_place()
  }
  let last = order.length() - 1
  let heights = Array::make(wrapped.length(), 0.0)
  for place, r in order {
    let lines = wrapped[r]
      .iter()
      .fold(init=1, (n, cell) => Int32::max(n, cell.0.length()))
    let need = self.cap +
      (lines - 1).to_double() * pitch +
      2.0 * PADDING_MM +
      half(place == 0) +
      half(place == last)
    heights[r] = fmax(self.row_height, need)
  }
  let total = sum(heights)
  let top = if self.heading_below { corner.y + total } else { corner.y }
  let outline : Aabb2 = {
    min: vec2(corner.x - table_width, top - total),
    max: vec2(corner.x, top),
  }
  table_rule(
    on_paper(outline.min) && on_paper(outline.max),
    "a table lies within the paper's coordinates",
  )
  let placed : Array[TableRowLayout?] = Array::make(wrapped.length(), None)
  let mut y = top
  for place, r in order {
    let h = heights[r]
    let rect : Aabb2 = {
      min: vec2(outline.min.x, y - h),
      max: vec2(outline.max.x, y),
    }
    let (above, below) = (half(place == 0), half(place == last))
    let cells = []
    for i, column in columns {
      let (x0, x1) = edges[i]
      let (left, right) = insets[i]
      let cell : Aabb2 = {
        min: vec2(outline.min.x + x0, rect.min.y),
        max: vec2(outline.min.x + x1, rect.max.y),
      }
      let inside : Aabb2 = {
        min: cell.min + vec2(left, below),
        max: cell.max - vec2(right, above),
      }
      let (texts, too_wide) = wrapped[r][i]
      let (at, too_high) = place_lines(
        value_box(inside, None),
        texts.length(),
        self.cap,
        pitch,
        column.align,
        false,
      )
      cells.push({
        rect: cell,
        lines: texts.mapi((k, text) => {
          (at - vec2(0.0, k.to_double() * pitch), text)
        }),
        align: column.align,
        replaced: if r == 0 {
          None
        } else {
          shown[r - 1].1[i].1
        },
        too_wide,
        too_high,
      })
    }
    placed[r] = Some({
      key: if r == 0 {
        None
      } else {
        Some(shown[r - 1].0.key)
      },
      rect,
      cells,
    })
    y -= h
  }
  let placed = placed.filter_map(row => row)
  {
    outline,
    outline_line: self.outline_line,
    cell_line: self.cell_line,
    heading: placed[0],
    rows: placed[1:].to_owned(),
  }
}

///|
/// The table's lines on paper: its outline, then each line between rows from the top and between
/// columns from the left, each once.
fn TableLayout::strokes(self : TableLayout) -> Array[Item] {
  let { min, max, } = self.outline
  let line = (a : Vec2, b : Vec2) => {
    Item::Stroke(
      path=[Line(a~, b~)],
      closed=false,
      width=self.cell_line,
      pattern=None,
    )
  }
  let corners = [min, vec2(max.x, min.y), max, vec2(min.x, max.y)]
  let items = [
    Item::Stroke(
      path=Array::makei(4, i => Seg2::Line(a=corners[i], b=corners[(i + 1) % 4])),
      closed=true,
      width=self.outline_line,
      pattern=None,
    ),
  ]
  let rows = [self.heading, ..self.rows]
  if rows.length() > 1 && rows[1].rect.max.y > rows[0].rect.max.y {
    rows.rev_in_place()
  }
  for row in rows[:rows.length() - 1] {
    items.push(line(vec2(min.x, row.rect.min.y), vec2(max.x, row.rect.min.y)))
  }
  let cells = self.heading.cells
  for cell in cells[:cells.length() - 1] {
    items.push(line(vec2(cell.rect.max.x, min.y), vec2(cell.rect.max.x, max.y)))
  }
  items
}
