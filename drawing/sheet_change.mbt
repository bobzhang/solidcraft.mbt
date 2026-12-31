// Ported from crates/engine/src/cmd/drawing_sheet.rs (drawing.sheet.set) and the checks of a sheet in
// crates/doc/src/drawing.rs.

///|
/// The title block a sheet is given.
pub(all) enum SheetBlock {
  /// The built-in block, 180 x 61 mm.
  BuiltIn
  /// The same without its upper row, 49 mm high.
  Compact
  NoBlock
}

///|
/// Changes of a sheet; what is `None` stays. `Some(None)` takes a setting of its own away, so that
/// the drawing's holds, or each view's own.
pub(all) struct SheetChanges {
  name : String?
  paper : Paper?
  title_block : SheetBlock?
  /// Texts typed over the block's cells, by the cells' names; without a text the cell's own value
  /// shows again.
  typed : Array[(String, String?)]
  /// The resolution of its pictures.
  dpi : Double?
  /// The scale of its views that have none of their own. Taken away, each view that followed it
  /// keeps it.
  scale : Scale??
  line_group : LineGroup??
  /// How its dimension lines and leaders end.
  terminator : EndStyle??
  /// It is left out of the count of sheets, or of printing. This port only saves the last.
  uncounted : Bool?
  unprinted : Bool?
  /// Its border's margins: left, right, top and bottom, in millimetres.
  margins : (Double?, Double?, Double?, Double?)
  /// A filing margin of 20 mm in place of the left one.
  filing_margin : Bool?
}

///|
/// No changes, for `{ ..SheetChanges::none(), name: … }`.
pub fn SheetChanges::none() -> SheetChanges {
  {
    name: None,
    paper: None,
    title_block: None,
    typed: [],
    dpi: None,
    scale: None,
    line_group: None,
    terminator: None,
    uncounted: None,
    unprinted: None,
    margins: (None, None, None, None),
    filing_margin: None,
  }
}

///|
fn Paper::to_json(self : Paper) -> Json {
  let size : Json = match self.size {
    Standard(name) => { "standard": Json::string(name) }
    Custom(a, b) => { "custom": { "sides_mm": [number(a), number(b)] } }
  }
  {
    "size": size,
    "orientation": if self.portrait {
      "portrait"
    } else {
      "landscape"
    },
  }
}

///|
/// The height of the compact block: the top of its twelve cells.
const COMPACT_HEIGHT_MM : Double = 49.0

///|
fn compact_block() -> Json {
  guard default_block() is Object(block) else { return default_block() }
  let block = block.copy()
  if block.get("cells") is Some(Array(cells)) {
    block["cells"] = Json::array(
      cells.filter(cell => {
        cell is Object({ "rect_mm": Array([_, Number(low, ..), ..]), .. }) &&
        low < COMPACT_HEIGHT_MM
      }),
    )
  }
  if block.get("size_mm") is Some(Array([width, ..])) {
    block["size_mm"] = [width, number(COMPACT_HEIGHT_MM)]
  }
  Json::object(block)
}

///|
/// Whether the block has a cell of this name whose text can be typed over.
fn TitleBlock::has_text(self : TitleBlock, name : String) -> Bool {
  self.cells.iter().any(cell => cell.name == name && cell.kind is Value(_))
}

///|
/// The drawing with sheet `id` changed, and the cells whose typed text a new title block drops.
/// No view moves: `Drawing::review` tells which lie outside after it.
pub fn Drawing::change_sheet(
  self : Drawing,
  id : UInt64,
  changes : SheetChanges,
) -> (Drawing, Array[String]) raise DrawingError {
  let sheets = self.stored("sheets")
  let mut at = -1
  for i, sheet in sheets {
    if stored_id(sheet) == Some(id) {
      at = i
    }
  }
  guard at >= 0 && sheets[at] is Object(fields) else {
    raise Invalid("no sheet \{encode_id(id)}")
  }
  let fields = fields.copy()
  let put = (key : String, value : Json?) => {
    match value {
      Some(value) => fields[key] = value
      None => fields.remove(key)
    }
  }
  if changes.name is Some(name) {
    put("name", Some(Json::string(name)))
  }
  if changes.paper is Some(paper) {
    put("sheet", Some(paper.to_json()))
  }
  let lost = []
  let typed : Map[String, Json] = match fields.get("title_block_overrides") {
    Some(Object(typed)) => typed.copy()
    _ => Map([])
  }
  if changes.title_block is Some(block) {
    let block = match block {
      BuiltIn => Some(default_block())
      Compact => Some(compact_block())
      NoBlock => None
    }
    put("title_block", block)
    let read = match block {
      Some(json) => Some(TitleBlock::read(json))
      None => None
    }
    for name in typed.keys().collect() {
      if !(read is Some(block) && block.has_text(name)) {
        typed.remove(name)
        lost.push(name)
      }
    }
  }
  for one in changes.typed {
    match one.1 {
      Some(text) => typed[one.0] = Json::string(text)
      None => typed.remove(one.0)
    }
  }
  put(
    "title_block_overrides",
    if typed.is_empty() {
      None
    } else {
      Some(Json::object(typed))
    },
  )
  if changes.dpi is Some(dpi) {
    check_dpi(dpi)
    put("dpi", Some(number(dpi)))
  }
  if changes.scale is Some(scale) {
    put("scale", scale.map(s => "\{s}"))
  }
  if changes.line_group is Some(group) {
    put("line_group", group.map(g => Json::string(g.name())))
  }
  if changes.terminator is Some(end) {
    put("terminator", end.map(e => e.to_json()))
  }
  if changes.uncounted is Some(_) || changes.unprinted is Some(_) {
    let excluded : Map[String, Json] = match fields.get("excluded") {
      Some(Object(excluded)) => excluded.copy()
      _ => { "count": false, "print": false }
    }
    if changes.uncounted is Some(out) {
      excluded["count"] = Json::boolean(out)
    }
    if changes.unprinted is Some(out) {
      excluded["print"] = Json::boolean(out)
    }
    put("excluded", Some(Json::object(excluded)))
  }
  let (left, right, top, bottom) = changes.margins
  let sides = [
    ("left_mm", left),
    ("right_mm", right),
    ("top_mm", top),
    ("bottom_mm", bottom),
  ]
  if changes.filing_margin is Some(_) || sides.iter().any(s => s.1 is Some(_)) {
    guard fields.get("border") is Some(Object(border)) else {
      raise Invalid("this sheet has no drawing border to change")
    }
    let border = border.copy()
    if border.get("margins") is Some(Object(margins)) {
      let margins = margins.copy()
      for side in sides {
        if side.1 is Some(mm) {
          margins[side.0] = number(mm)
        }
      }
      border["margins"] = Json::object(margins)
    }
    if changes.filing_margin is Some(filing) {
      border["filing_margin"] = Json::boolean(filing)
    }
    put("border", Some(Json::object(border)))
  }
  sheets[at] = Json::object(fields)
  let changed : Array[(String, Json)] = [("sheets", Json::array(sheets))]
  if changes.scale is Some(None) &&
    self.sheet(id) is Some({ scale: Some(scale), .. }) {
    changed.push(("views", self.views_keeping(id, scale)))
  }
  lost.sort_by((a, b) => a.lexical_compare(b))
  (self.with_fields(changed), lost)
}

///|
/// The views with the scale of sheet `id` for their own where they followed it.
fn Drawing::views_keeping(self : Drawing, id : UInt64, scale : Scale) -> Json {
  let followed = Set([])
  for view in self.views {
    if view.sheet == id && view.kind is (Base(_, _) | Flat(_, _)) {
      followed.insert(view.id)
    }
  }
  Json::array(
    self
    .stored("views")
    .map(view => {
      guard view is Object(fields) &&
        stored_id(view) is Some(own) &&
        followed.contains(own) else {
        return view
      }
      let settings : Map[String, Json] = match fields.get("settings") {
        Some(Object(settings)) => settings.copy()
        _ => Map([])
      }
      if given(settings, "scale") is Some(_) {
        return view
      }
      settings["scale"] = "\{scale}"
      let fields = fields.copy()
      fields["settings"] = Json::object(settings)
      Json::object(fields)
    }),
  )
}

///|
fn check_dpi(dpi : Double) -> Unit raise DrawingError {
  require(dpi >= 25.0 && dpi <= 2400.0, "its pictures are 25 to 2400 dpi")
}
