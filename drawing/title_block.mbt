// Ported from crates/geom/src/title_block.rs and cell.rs: a sheet's title block, its cells and
// where their labels and values go. The cell text rule: a label's baseline starts a millimetre in
// from the cell's lines and its height below the top; the value's box is what is left below it.

///|
/// The space between the inner edge of a cell's lines and its text.
const PADDING_MM : Double = 1.0

///|
/// How far a line's descenders reach below its baseline, as a share of its capitals' height.
const DESCENDER_OF_CAP : Double = 0.3

///|
const MAX_CELL_BYTES : Int32 = 4096

///|
/// The sizes a projection symbol comes in.
let symbol_sizes : ReadOnlyArray[Double] = [
  2.5, 3.5, 5.0, 7.0, 10.0, 14.0, 20.0,
]

///|
/// Where a field's value comes from.
#derive(Eq, @debug.Debug)
pub(all) enum FieldSource {
  Component
  Drawing
  Sheet
  Revision
  Prompt
  Row
}

///|
/// Its name, as a drawing stores it.
fn FieldSource::name(self : FieldSource) -> String {
  match self {
    Component => "component"
    Drawing => "drawing"
    Sheet => "sheet"
    Revision => "revision"
    Prompt => "prompt"
    Row => "row"
  }
}

///|
/// One part of a cell's content.
#derive(Eq, @debug.Debug)
pub(all) enum CellPart {
  Words(String)
  Field(FieldSource, String)
}

///|
/// A cell that shows text.
#derive(Eq, @debug.Debug)
pub struct TextCell {
  content : Array[CellPart]
  cap : Double
  align : TextAlign
  wrap : Bool
  /// The picture it shows in place of its text.
  image : UInt64?
  mass_unit : String
}

///|
#derive(Eq, @debug.Debug)
pub enum CellKind {
  Value(TextCell)
  /// The projection symbol, drawn in the drawing's projection.
  Symbol
}

///|
/// One cell of a title block.
#derive(Eq, @debug.Debug)
pub struct Cell {
  name : String
  /// Left, bottom, right, top, from the block's lower-right corner.
  rect : (Double, Double, Double, Double)
  /// Its label and the height of its capitals.
  label : (String, Double)?
  kind : CellKind
}

///|
/// A sheet's title block.
#derive(Eq, @debug.Debug)
pub struct TitleBlock {
  size : Vec2
  outline_line : Double
  cell_line : Double
  cells : Array[Cell]
}

///|
/// One cell placed on a sheet.
priv struct CellLayout {
  rect : Aabb2
  /// Where the label's baseline starts.
  label_at : Vec2?
  value_box : Aabb2
  /// The projection symbol's size, when the cell holds it.
  symbol : Double?
}

///|
/// A block placed on a sheet.
priv struct BlockLayout {
  outline : Aabb2
  cells : Array[CellLayout]
}

///|
/// A text with fields. How a field is to be written is refused in a title block, and passed over
/// where `formats` are allowed, as no field reads it.
fn read_content(
  json : Json,
  formats~ : Bool = false,
) -> Array[CellPart] raise DrawingError {
  as_list(json, "a cell's content").map(part => {
    match variant_of(part, "a part of a cell") {
      ("text", words) => Words(as_text(words, "a cell's text"))
      ("field", inner) => {
        let inner = fields_of(inner, "a field", ["source", "key", "format"])
        let name = as_text(needed(inner, "source"), "a field's source")
        let source : FieldSource = match name {
          "component" => Component
          "drawing" => Drawing
          "sheet" => Sheet
          "revision" => Revision
          "prompt" => Prompt
          "row" => Row
          _ => damaged("unknown source of a field `\{name}`")
        }
        if given(inner, "format") is Some(format) {
          let format = fields_of(format, "a field's format", [
            "unit", "decimals",
          ])
          if !formats &&
            (
              given(format, "unit") is Some(_) ||
              given(format, "decimals") is Some(_)
            ) {
            damaged(
              "title block: a title block's field is shown as its source gives it",
            )
          }
        }
        Field(source, as_text(needed(inner, "key"), "a field's key"))
      }
      (name, _) => damaged("unknown part of a cell `\{name}`")
    }
  })
}

///|
fn read_align(json : Json?) -> TextAlign raise DrawingError {
  match json {
    None | Some(String("left")) => Left
    Some(String("centre")) => Center
    Some(String("right")) => Right
    _ => damaged("text is aligned `left`, `centre` or `right`")
  }
}

///|
fn read_cell_kind(json : Json) -> CellKind raise DrawingError {
  match variant_of(json, "a cell's kind") {
    ("projection_symbol", _) => Symbol
    ("text", inner) => {
      let inner = fields_of(inner, "a cell", [
        "content", "cap_mm", "align", "fit", "image", "mass_unit",
      ])
      let fit = match given(inner, "fit") {
        Some(fit) =>
          fields_of(fit, "a cell's fit", ["max_chars", "wide_max_chars", "wrap"])
        None => Map([])
      }
      Value({
        content: read_content(needed(inner, "content")),
        cap: as_number(needed(inner, "cap_mm"), "a value's height"),
        align: read_align(given(inner, "align")),
        wrap: match given(fit, "wrap") {
          Some(json) => as_bool(json, "wrap")
          None => false
        },
        image: given(inner, "image").map(as_id),
        mass_unit: match given(inner, "mass_unit") {
          Some(String("kg" | "g" | "auto" | "both" as unit)) => unit
          None => "kg"
          _ => damaged("unknown unit of mass")
        },
      })
    }
    (name, _) => damaged("unknown kind of cell `\{name}`")
  }
}

///|
fn TitleBlock::read(json : Json) -> TitleBlock raise DrawingError {
  let fields = fields_of(json, "a title block", [
    "size_mm", "outline_line_mm", "cell_line_mm", "cells",
  ])
  let size = as_numbers(needed(fields, "size_mm"), 2, "a title block's size")
  let cells = as_list(needed(fields, "cells"), "a title block's cells").map(cell => {
    let cell = fields_of(cell, "a title block's cell", [
      "name", "rect_mm", "label", "kind",
    ])
    let rect = as_numbers(needed(cell, "rect_mm"), 4, "a cell's rectangle")
    (
      {
        name: as_text(needed(cell, "name"), "a cell's name"),
        rect: (rect[0], rect[1], rect[2], rect[3]),
        label: match given(cell, "label") {
          Some(label) => {
            let label = fields_of(label, "a cell's label", ["text", "cap_mm"])
            Some(
              (
                as_text(needed(label, "text"), "a label"),
                as_number(needed(label, "cap_mm"), "a label's height"),
              ),
            )
          }
          None => None
        },
        kind: read_cell_kind(needed(cell, "kind")),
      } : Cell)
  })
  {
    size: vec2(size[0], size[1]),
    outline_line: as_number(needed(fields, "outline_line_mm"), "a line's width"),
    cell_line: as_number(needed(fields, "cell_line_mm"), "a line's width"),
    cells,
  }
}

///|
/// The block a new drawing starts with, 180 x 61 mm, as a design stores it.
fn default_block() -> Json {
  let field = (source : String, key : String) => {
    (
      {
        "field": {
          "source": Json::string(source),
          "key": Json::string(key),
          "format": { "unit": Json::null(), "decimals": Json::null() },
        },
      } : Json)
  }
  let fit = (most : Json, wide : Json, wrap : Bool) => {
    ({ "max_chars": most, "wide_max_chars": wide, "wrap": wrap } : Json)
  }
  let most = (n : Int32) => fit(number(n.to_double()), Json::null(), false)
  let whole = fit(Json::null(), Json::null(), false)
  let wrap = fit(Json::null(), Json::null(), true)
  let text = (cap : Double, align : String, fit : Json, content : Array[Json]) => {
    (
      {
        "text": {
          "content": Json::array(content),
          "cap_mm": number(cap),
          "align": Json::string(align),
          "fit": fit,
        },
      } : Json)
  }
  let cells : Array[(String, Array[Double], String, Json)] = [
    (
      "title",
      [-180.0, 0.0, -68.0, 14.0],
      "Title",
      text(5.0, "left", fit(number(25.0), number(30.0), false), [
        field("component", "name"),
      ]),
    ),
    (
      "identification_number",
      [-68.0, 0.0, 0.0, 14.0],
      "Identification number",
      text(5.0, "left", most(16), [field("drawing", "number")]),
    ),
    (
      "created_by",
      [-180.0, 14.0, -121.0, 24.0],
      "Created by",
      text(3.5, "left", most(20), [field("revision", "designer")]),
    ),
    (
      "approved_by",
      [-121.0, 14.0, -62.0, 24.0],
      "Approved by",
      text(3.5, "left", most(20), [field("revision", "checker")]),
    ),
    (
      "date_of_issue",
      [-62.0, 14.0, -30.0, 24.0],
      "Date of issue",
      text(3.5, "left", most(10), [field("revision", "date")]),
    ),
    (
      "sheet",
      [-30.0, 14.0, 0.0, 24.0],
      "Sheet",
      text(3.5, "centre", most(9), [
        field("sheet", "number"),
        { "text": "/" },
        field("sheet", "count"),
      ]),
    ),
    (
      "material",
      [-180.0, 24.0, -100.0, 34.0],
      "Material",
      text(3.5, "left", whole, [field("component", "material")]),
    ),
    (
      "finish",
      [-100.0, 24.0, -30.0, 34.0],
      "Finish",
      text(3.5, "left", whole, [field("component", "finish")]),
    ),
    (
      "mass",
      [-30.0, 24.0, 0.0, 34.0],
      "Mass",
      text(3.5, "centre", whole, [field("component", "mass")]),
    ),
    (
      "legal_owner",
      [-180.0, 34.0, -100.0, 49.0],
      "Legal owner",
      text(3.5, "left", wrap, [field("drawing", "organization")]),
    ),
    (
      "general_tolerances",
      [-100.0, 34.0, -30.0, 49.0],
      "General tolerances",
      text(2.5, "left", wrap, []),
    ),
    ("projection", [-30.0, 34.0, 0.0, 49.0], "Projection", "projection_symbol"),
    (
      "scale",
      [-180.0, 49.0, -158.0, 61.0],
      "Scale",
      text(3.5, "centre", most(9), [field("sheet", "scale")]),
    ),
    (
      "document_type",
      [-158.0, 49.0, -116.0, 61.0],
      "Document type",
      text(3.5, "left", most(24), []),
    ),
    (
      "document_status",
      [-116.0, 49.0, -86.0, 61.0],
      "Document status",
      text(3.5, "left", most(16), []),
    ),
    (
      "language",
      [-86.0, 49.0, -68.0, 61.0],
      "Lang.",
      text(3.5, "centre", most(5), [field("drawing", "language")]),
    ),
    (
      "revision",
      [-68.0, 49.0, -48.0, 61.0],
      "Revision",
      text(3.5, "centre", most(6), [field("revision", "revision")]),
    ),
    (
      "units",
      [-48.0, 49.0, -22.0, 61.0],
      "Dimensions in",
      text(3.5, "centre", most(8), [field("drawing", "units")]),
    ),
    (
      "department",
      [-22.0, 49.0, 0.0, 61.0],
      "Department",
      text(3.5, "left", most(11), []),
    ),
  ]
  {
    "size_mm": [number(180.0), number(61.0)],
    "outline_line_mm": number(0.7),
    "cell_line_mm": number(0.35),
    "cells": Json::array(
      cells.map(cell => {
        (
          {
            "name": Json::string(cell.0),
            "rect_mm": Json::array(cell.1.map(number)),
            "label": { "text": Json::string(cell.2), "cap_mm": number(2.5) },
            "kind": cell.3,
          } : Json)
      }),
    ),
  }
}

///|
fn block_rule(holds : Bool, why : String) -> Unit raise DrawingError {
  require(holds, "title block: \{why}")
}

///|
fn is_snake_case(name : String) -> Bool {
  name.length() <= 64 &&
  name.get_char(0) is Some('a'..<='z') &&
  name.iter().all(c => c is ('a'..<='z' | '0'..<='9' | '_'))
}

///|
/// The box a cell's value goes in, under a label `cap` high when it has one. `inside` is the cell
/// inside its lines.
fn value_box(inside : Aabb2, cap : Double?) -> Aabb2 {
  let inset : Aabb2 = {
    min: inside.min + vec2(PADDING_MM, PADDING_MM),
    max: inside.max - vec2(PADDING_MM, PADDING_MM),
  }
  match cap {
    Some(cap) =>
      { ..inset, max: vec2(inset.max.x, label_at(inside, cap).y - PADDING_MM), }
    None => inset
  }
}

///|
/// Where a label `cap` high starts in a cell inside its lines.
fn label_at(inside : Aabb2, cap : Double) -> Vec2 {
  vec2(inside.min.x + PADDING_MM, inside.max.y - PADDING_MM - cap)
}

///|
/// Where `lines` lines `cap` high go in `box`, `pitch` apart: the first line's anchor, and whether
/// the last is below the box.
fn place_lines(
  value_box : Aabb2,
  lines : Int32,
  cap : Double,
  pitch : Double,
  align : TextAlign,
  wrap : Bool,
) -> (Vec2, Bool) raise DrawingError {
  let { min, max, } = value_box
  let on_paper = [min.x, min.y, max.x, max.y]
    .iter()
    .all(v => v.abs() <= MAX_COORDINATE_MM)
  require(
    on_paper && min.x <= max.x && min.y <= max.y,
    "cell: a value box is not inside out and lies within the paper's coordinates",
  )
  require(
    [cap, pitch].iter().all(v => finite(v) && v > 0.0),
    "cell: a cap height and a line pitch are finite and above 0",
  )
  let middle = value_box.center()
  let x = match align {
    Left => min.x
    Center => middle.x
    Right => max.x
  }
  let y = if lines == 1 && !wrap { middle.y - cap / 2.0 } else { max.y - cap }
  let last = y - Int32::max(lines - 1, 0).to_double() * pitch
  // How far above the box's bottom the last baseline must be for its tails to stay in the padding.
  let reach = fmax(cap * DESCENDER_OF_CAP - PADDING_MM, 0.0)
  (vec2(x, y), lines > 0 && last - reach < min.y - EPS)
}

///|
/// Each cell with the block's lower-right corner at `corner`, inside its lines and inside `clear`
/// too when given, with room for what it shows.
fn TitleBlock::place_cells(
  self : TitleBlock,
  corner : Vec2,
  clear : Aabb2?,
) -> Array[CellLayout] raise DrawingError {
  self.cells.map(cell => {
    let (x0, y0, x1, y1) = cell.rect
    let rect : Aabb2 = {
      min: corner + vec2(x0, y0),
      max: corner + vec2(x1, y1),
    }
    // Each side moved in by half the line drawn on it.
    let half = (on_outline : Bool) => {
      (if on_outline { self.outline_line } else { self.cell_line }) / 2.0
    }
    let lower = vec2(half(x0 == -self.size.x), half(y0 == 0.0))
    let upper = vec2(half(x1 == 0.0), half(y1 == self.size.y))
    let inside : Aabb2 = { min: rect.min + lower, max: rect.max - upper, }
    let inside = match clear {
      Some(clear) =>
        Aabb2::{
          min: vec2(
            fmax(inside.min.x, clear.min.x),
            fmax(inside.min.y, clear.min.y),
          ),
          max: vec2(
            fmin(inside.max.x, clear.max.x),
            fmin(inside.max.y, clear.max.y),
          ),
        }
      None => inside
    }
    let value_box = value_box(inside, cell.label.map(label => label.1))
    let room = value_box.max - value_box.min
    block_rule(
      room.x > 0.0 && room.y > 0.0,
      "a cell has room for its value below its label",
    )
    let symbol = match cell.kind {
      Value(text) => {
        let fits = try
          place_lines(value_box, 1, text.cap, text.cap, text.align, false)
        catch {
          _ => false
        } noraise {
          (_, over) => !over
        }
        block_rule(
          fits, "a value's cap height is above 0 and one line of it fits its value box",
        )
        None
      }
      Symbol => {
        // The symbol to its centre lines' ends.
        let size = symbol_sizes
          .rev_iter()
          .find_first(h => 5.5 * h <= room.x && 2.5 * h <= room.y)
        block_rule(
          size is Some(_),
          "a projection symbol's cell has room for its smallest size, 13.75 x 6.25 mm",
        )
        size
      }
    }
    {
      rect,
      label_at: cell.label.map(label => label_at(inside, label.1)),
      value_box,
      symbol,
    }
  })
}

///|
fn check_cell_text(texts : Array[String]) -> Unit raise DrawingError {
  let bytes = texts.iter().fold(init=0, (n, t) => n + @utf8.encode(t).length())
  block_rule(bytes <= MAX_CELL_BYTES, "a cell's text is at most 4096 bytes")
  block_rule(
    !texts.iter().any(t => t.iter().any(c => is_control(c) && c != '\n')),
    "a cell's text has no control character but a line break",
  )
}

///|
/// Checks a definition on its own.
fn TitleBlock::validate(self : TitleBlock) -> Unit raise DrawingError {
  block_rule(self.cells.length() <= 64, "a title block has at most 64 cells")
  let (width, height) = (self.size.x, self.size.y)
  block_rule(
    width >= 1.0 && width <= 1000.0 && height >= 1.0 && height <= 1000.0,
    "each side of a title block is 1 to 1000 mm",
  )
  for line in [self.outline_line, self.cell_line] {
    block_rule(
      line > 0.0 && line <= MAX_LINE_MM,
      "a title block's lines are above 0 and at most 10 mm wide",
    )
  }
  for i, cell in self.cells {
    block_rule(
      is_snake_case(cell.name),
      "a cell's name is snake case and at most 64 characters",
    )
    let earlier = self.cells[:i]
    block_rule(
      earlier.iter().all(other => other.name != cell.name),
      "no two cells have the same name",
    )
    let (x0, y0, x1, y1) = cell.rect
    block_rule(
      -width <= x0 &&
      x0 < x1 &&
      x1 <= 0.0 &&
      0.0 <= y0 &&
      y0 < y1 &&
      y1 <= height,
      "a cell lies inside its block",
    )
    block_rule(
      earlier
      .iter()
      .all(other => {
        let (a0, b0, a1, b1) = other.rect
        !(a0 < x1 && x0 < a1 && b0 < y1 && y0 < b1)
      }),
      "no two cells overlap",
    )
    if cell.label is Some((text, cap)) {
      block_rule(
        finite(cap) && cap > 0.0,
        "a label's cap height is finite and above 0",
      )
      block_rule(
        @utf8.encode(text).length() <= MAX_CELL_BYTES &&
        !text.iter().any(is_control),
        "a label is one line of at most 4096 bytes",
      )
    }
    if cell.kind is Value(text) {
      block_rule(text.content.length() <= 64, "a cell has at most 64 parts")
      check_cell_text(
        text.content.map(part => {
          match part {
            Words(words) => words
            Field(_, key) => key
          }
        }),
      )
      for part in text.content {
        if part is Field(source, key) {
          block_rule(
            !(source is Row),
            "a title block's cells have no row to read",
          )
          require(
            has_field(source, key),
            "cell `\{cell.name}`: the \{source.name()} has no field `\{key}`",
          )
        }
      }
    }
  }
  ignore(self.place_cells(vec2(0.0, 0.0), None))
}

///|
/// The block on the drawing border's lower-right corner.
fn TitleBlock::layout(
  self : TitleBlock,
  sheet : SheetLayout,
) -> BlockLayout raise DrawingError {
  self.validate()
  let border = sheet.drawing_border
  let room = border.max - border.min
  block_rule(
    self.size.x <= room.x && self.size.y <= room.y,
    "a title block fits inside the drawing border",
  )
  let corner = vec2(border.max.x, border.min.y)
  // The border's line runs along the block's right and bottom edges.
  let half = vec2(sheet.line / 2.0, sheet.line / 2.0)
  let cells = self.place_cells(
    corner,
    Some({ min: border.min + half, max: border.max - half, }),
  )
  {
    outline: {
      min: corner - vec2(self.size.x, 0.0),
      max: corner + vec2(0.0, self.size.y),
    },
    cells,
  }
}

///|
/// The block's outline on the drawing border's lower-right corner.
fn TitleBlock::outline(
  self : TitleBlock,
  sheet : SheetLayout,
) -> Aabb2 raise DrawingError {
  self.layout(sheet).outline
}

///|
/// The block's lines: its outline, then the edges of its cells, across from the top down and then
/// up and down from the left, each line once.
fn TitleBlock::lines(self : TitleBlock, layout : BlockLayout) -> Array[Item] {
  let { min, max, } = layout.outline
  let items : Array[Item] = [
    Stroke(
      path=rectangle(layout.outline),
      closed=true,
      width=self.outline_line,
      pattern=None,
    ),
  ]
  let across : Array[(Double, Double, Double)] = []
  let down : Array[(Double, Double, Double)] = []
  for cell in layout.cells {
    let { min: a, max: b, } = cell.rect
    for y in [a.y, b.y] {
      if y != min.y && y != max.y {
        across.push((y, a.x, b.x))
      }
    }
    for x in [a.x, b.x] {
      if x != min.x && x != max.x {
        down.push((x, a.y, b.y))
      }
    }
  }
  across.sort_by((p, q) => {
    match q.0.compare(p.0) {
      0 => p.1.compare(q.1)
      c => c
    }
  })
  down.sort_by((p, q) => {
    match p.0.compare(q.0) {
      0 => p.1.compare(q.1)
      c => c
    }
  })
  let line = (a : Vec2, b : Vec2) => {
    items.push(
      Stroke(
        path=[Line(a~, b~)],
        closed=false,
        width=self.cell_line,
        pattern=None,
      ),
    )
  }
  for piece in joined_pieces(across) {
    line(vec2(piece.1, piece.0), vec2(piece.2, piece.0))
  }
  for piece in joined_pieces(down) {
    line(vec2(piece.0, piece.1), vec2(piece.0, piece.2))
  }
  items
}

///|
/// `pieces`, sorted by the line they are on and then where they start, with those on one line that
/// meet or overlap joined into one.
fn joined_pieces(
  pieces : Array[(Double, Double, Double)],
) -> Array[(Double, Double, Double)] {
  let out : Array[(Double, Double, Double)] = []
  for piece in pieces {
    match out.last() {
      Some(last) if last.0 == piece.0 && piece.1 <= last.2 =>
        out[out.length() - 1] = (last.0, last.1, fmax(last.2, piece.2))
      _ => out.push(piece)
    }
  }
  out
}
