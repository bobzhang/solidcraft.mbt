// Ported from crates/engine/src/cmd/drawing.rs, drawing_view.rs and drawing_sheet.rs: making a
// drawing, and adding, placing and changing its views, by the rules of the app's own commands.

///|
/// The gap a view is placed past its parent at.
const DEFAULT_GAP_MM : Double = 20.0

///|
/// The room one row of dimensions takes beside what it measures, and two rows.
const ROW_MM : Double = 14.5

///|
const BAND_MM : Double = 21.5

///|
/// Of the standard views: the gap between them per gap to the border, the most of the sheet's
/// width the main view takes, how much smaller they may go to keep room round them, and the most
/// one gap may be of the other's.
const BETWEEN_PER_EDGE : Double = 2.0

///|
const MAX_VIEW_SHARE : Double = 1.0 / 3.0

///|
const ALLOWED_SHRINK : Double = 2.0 / 3.0

///|
const MAX_GAP_RATIO : Double = 2.0

///|
fn number(v : Double) -> Json {
  Json::number(v)
}

///|
fn id_json(id : UInt64) -> Json {
  Json::string(encode_id(id))
}

///|
/// The drawing with fields of its record changed, read and checked again. What is to be looked at
/// stays so while it is on the same edges and faces, unless the items are taken `as_given`.
fn Drawing::with_fields(
  self : Drawing,
  changes : Array[(String, Json)],
  new~ : ArrayView[ImageFile] = [],
  as_given~ : Bool = false,
) -> Drawing raise DrawingError {
  let record = self.record.copy()
  for change in changes {
    // What isn't there is saved as nothing.
    if change.1 is Null {
      record.remove(change.0)
    } else if change.1 is Array(items) &&
      !as_given &&
      on_model.iter().any(one => one.0 == change.0) {
      record[change.0] = still_to_check(self.stored(change.0), items)
    } else {
      record[change.0] = change.1
    }
  }
  drop_unused(record)
  // What is written in a standard keeps it when the first sheet's paper is another now.
  if given(record, "gdt_standard") is None &&
    ["dimensions", "feature_frames", "datum_features"]
    .iter()
    .any(key => record.get(key) is Some(Array([_, ..]))) &&
    record.get("sheets") is Some(Array([first, ..])) {
    let asme = self.is_asme()
    if read_sheet(first).paper.is_iso_a() == asme {
      record["gdt_standard"] = gdt_standard_word(asme)
    }
  }
  let files : (String) -> Bytes? raise DrawingError = part => {
    for file in new {
      if file.part == part && file.data is Some((bytes, _)) {
        return Some(bytes)
      }
    }
    self.file(part)
  }
  try read_record(Json::object(record), files, false) catch {
    Invalid(why) =>
      raise Invalid(
        why
        .strip_prefix("damaged drawing: ")
        .map(w => w.to_owned())
        .unwrap_or(why),
      )
    e => raise e
  } noraise {
    drawing => drawing
  }
}

///|
/// The stored records of a list, by their ids' text.
fn Drawing::stored(self : Drawing, key : String) -> Array[Json] {
  match self.record.get(key) {
    Some(Array(items)) => items.copy()
    _ => []
  }
}

///|
fn stored_id(item : Json) -> UInt64? {
  match item {
    Object({ "id": String(text), .. }) => decode_id(text)
    _ => None
  }
}

///|
/// The records in the order of their ids.
fn sorted_records(items : Array[Json]) -> Json {
  Json::array(by_id(items, item => stored_id(item).unwrap_or(0UL)))
}

///|
/// An id no object of the drawing has.
fn Drawing::new_id(self : Drawing, ids : IdSource) -> UInt64 raise DrawingError {
  ids.next(Set::from_array(self.ids()))
}

///|
/// How a border is stored.
fn BorderProfile::to_json(self : BorderProfile) -> Json {
  let (left, right, top, bottom) = self.margins
  let grid : Json = match self.grid {
    NoGrid => "none"
    FromCentre(field) => { "from_centre": { "field_mm": number(field) } }
    Equal(columns, rows) =>
      {
        "equal": {
          "columns": number(columns.to_double()),
          "rows": number(rows.to_double()),
        },
      }
  }
  let sides : Json = match self.label_sides {
    None => "iso"
    Some(s) =>
      {
        "fixed": {
          "top": s.top,
          "bottom": s.bottom,
          "left": s.left,
          "right": s.right,
        },
      }
  }
  let out : Map[String, Json] = {
    "margins": {
      "left_mm": number(left),
      "right_mm": number(right),
      "top_mm": number(top),
      "bottom_mm": number(bottom),
    },
    "filing_margin": self.filing_margin,
    "drawing_border_line_mm": number(self.line),
    "grid": grid,
    "skip_i_and_o": self.skip_i_and_o,
    "label_sides": sides,
    "zone_labels": self.zone_labels,
    "grid_border_mm": number(self.grid_border),
  }
  if self.zone_cap != 3.5 {
    out["zone_label_cap_mm"] = number(self.zone_cap)
  }
  if self.zone_min_cap != 2.0 {
    out["zone_label_min_cap_mm"] = number(self.zone_min_cap)
  }
  out["centring_mark_mm"] = match self.centring_mark {
    Some(reach) => number(reach)
    None => Json::null()
  }
  out["centring_mark_start"] = if self.centring_from_grid {
    "grid_border"
  } else {
    "sheet_edge"
  }
  out["trimming_mark_mm"] = match self.trimming_mark {
    Some((length, width)) => [number(length), number(width)]
    None => Json::null()
  }
  Json::object(out)
}

///|
fn sheet_json(
  id : UInt64,
  name : String,
  paper : Paper,
  border : BorderProfile?,
  source : UInt64,
  title_block : Bool,
) -> Json {
  let size : Json = match paper.size {
    Standard(name) => { "standard": Json::string(name) }
    Custom(a, b) => { "custom": { "sides_mm": [number(a), number(b)] } }
  }
  let out : Map[String, Json] = {
    "id": id_json(id),
    "name": Json::string(name),
    "sheet": {
      "size": size,
      "orientation": if paper.portrait {
        "portrait"
      } else {
        "landscape"
      },
    },
    "border": match border {
      Some(border) => border.to_json()
      None => Json::null()
    },
    "dpi": number(300.0),
    "documents": { "source": id_json(source), "component": number(0.0) },
    "excluded": { "count": false, "print": false },
  }
  if title_block {
    out["title_block"] = default_block()
    out["title_block_overrides"] = {
      "document_type": "Part drawing",
      "general_tolerances": "Unless stated: linear ±0.2 mm, angles ±0.5°. Break sharp edges 0.2 mm.",
    }
  }
  Json::object(out)
}

///|
/// A new drawing of the design it is in, with one sheet, with the built-in title block of a part
/// when asked for (it stands on the border). `taken` are the ids of the design's drawings.
pub fn Drawing::new(
  name : String,
  paper : Paper,
  border : BorderProfile?,
  projection : Projection,
  taken : Array[UInt64],
  ids : IdSource,
  title_block~ : Bool = false,
) -> Drawing raise DrawingError {
  let used = Set::from_array(taken)
  let next = () => {
    let id = ids.next(used)
    used.insert(id)
    id
  }
  let id = next()
  let sheet = next()
  let source = next()
  Drawing::read({
    "format": "\{FORMAT_PREFIX}\{FORMAT}",
    "id": id_json(id),
    "name": Json::string(name),
    "sources": [{ "id": id_json(source) }],
    "units": "follow_model",
    "projection": Json::string(projection.name()),
    "language": "en",
    "line_group": "0.5",
    "text_height": number(3.5),
    "sheets": [sheet_json(sheet, "Sheet 1", paper, border, source, title_block)],
  }) catch {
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
/// The drawing with one more sheet after the others, and the sheet's id.
pub fn Drawing::add_sheet(
  self : Drawing,
  name : String,
  paper : Paper,
  border : BorderProfile?,
  ids : IdSource,
  title_block~ : Bool = false,
) -> (Drawing, UInt64) raise DrawingError {
  let id = self.new_id(ids)
  let source = match self.own_source() {
    Some(source) => source
    None => raise Invalid("the drawing draws no design")
  }
  let sheets = self.stored("sheets")
  sheets.push(sheet_json(id, name, paper, border, source, title_block))
  (self.with_fields([("sheets", Json::array(sheets))]), id)
}

///|
/// The source that is the design the drawing is in, else the first.
fn Drawing::own_source(self : Drawing) -> UInt64? {
  match self.sources.iter().find_first(s => s.path is None) {
    Some(source) => Some(source.id)
    None => self.sources.get(0).map(s => s.id)
  }
}

///|
/// What a new or changed view is given; what isn't is left to its parent, sheet and drawing.
pub(all) struct ViewSettings {
  scale : Scale?
  /// Its hidden lines. A view that is shaded stays so; `Drawing::set_style` has every style.
  hidden : Bool?
  tangent_edges : Bool?
}

///|
pub fn ViewSettings::none() -> ViewSettings {
  { scale: None, hidden: None, tangent_edges: None, }
}

///|
/// Writes the settings given over those stored.
fn ViewSettings::write(self : ViewSettings, over : Map[String, Json]) -> Json {
  let out = over.copy()
  if self.scale is Some(scale) {
    out["scale"] = "\{scale}"
  }
  if self.hidden is Some(hidden) {
    out["visual_style"] = if hidden { "visible_hidden" } else { "visible" }
  }
  if self.tangent_edges is Some(on) {
    out["tangent_edges"] = if on { "show" } else { "hide" }
  }
  Json::object(out)
}

///|
/// Where a new view goes beside its parent.
#derive(Eq, @debug.Debug)
pub(all) enum Beside {
  Side(ProjectedSide)
  /// To the right (1) or left (-1), above (1) or below (-1).
  Diagonal(Double, Double)
}

///|
/// The side or diagonal a stored name says.
pub fn Beside::of_name(name : String) -> Beside? {
  match ProjectedSide::of_name(name) {
    Some(side) => Some(Side(side))
    None => diagonal_signs(name).map(signs => Diagonal(signs.0, signs.1))
  }
}

///|
/// The place `offset` from the parent's centre lies on: a side within an eighth of a turn round
/// each axis, else a diagonal.
pub fn Beside::of_offset(offset : Vec2) -> Beside? {
  let (dx, dy) = (offset.x, offset.y)
  if !(finite(dx) && finite(dy)) || (dx == 0.0 && dy == 0.0) {
    return None
  }
  // The square root of 2, less 1.
  let eighth = 1.4142135623730951 - 1.0
  let (right, up) = (dx > 0.0, dy > 0.0)
  Some(
    if dy.abs() <= eighth * dx.abs() {
      Side(if right { Right } else { Left })
    } else if dx.abs() <= eighth * dy.abs() {
      Side(if up { Above } else { Below })
    } else {
      Diagonal(if right { 1.0 } else { -1.0 }, if up { 1.0 } else { -1.0 })
    },
  )
}

///|
fn view_json(
  id : UInt64,
  sheet : UInt64,
  kind : Json,
  place : ViewPlace,
  settings : Json,
) -> Json {
  let place : Json = match place {
    At(p) => { "at": [number(p.x), number(p.y)] }
    Aligned(along) => { "aligned": number(along) }
  }
  let out : Map[String, Json] = {
    "id": id_json(id),
    "sheet": id_json(sheet),
    "kind": kind,
    "place": place,
  }
  if settings is Object(fields) && !fields.is_empty() {
    out["settings"] = settings
  }
  Json::object(out)
}

///|
fn Drawing::with_views(
  self : Drawing,
  more : Array[Json],
) -> Drawing raise DrawingError {
  self.with_fields([("views", sorted_records(self.stored("views") + more))])
}

///|
/// The drawing with a base view of the design along a named direction, and the view's id. With
/// no scale it takes its sheet's, or the largest preset one it fits at; with no place it goes to
/// the middle of the sheet, or of the room beside the title block where it fits larger.
pub fn Drawing::add_base(
  self : Drawing,
  sheet : UInt64,
  direction : NamedView,
  position : Vec2?,
  settings : ViewSettings,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.sheet(sheet) is Some(on) else {
    raise Invalid("no sheet \{encode_id(sheet)}")
  }
  guard self.own_source() is Some(source) else {
    raise Invalid("the drawing draws no design")
  }
  let middle = on.paper.size_mm().scale(0.5)
  let id = self.new_id(ids)
  let kind : Json = {
    "base": {
      "source": id_json(source),
      "view": Json::string(direction.name()),
    },
  }
  let make = (settings : ViewSettings, at : Vec2) => {
    self.with_views([
      view_json(id, sheet, kind, At(at), settings.write(Map([]))),
    ])
  }
  let at = position.unwrap_or(middle)
  if settings.scale is Some(_) || on.scale is Some(_) {
    let made = make(settings, at)
    ignore(self.source_bodies(made.resolve(id), () => Ok(bodies)))
    return (made, id)
  }
  let staged = make({ ..settings, scale: Some(Scale::new(1.0, 1.0)), }, at)
  let resolved = staged.resolve(id)
  ignore(self.source_bodies(resolved, () => Ok(bodies)))
  let model = bodies.measure(resolved.drawn())
  let room = self.room(on)
  let (scale, at) = match position {
    Some(p) => (fit(model, p, room), p)
    None => fit_unplaced(model, middle, room)
  }
  (make({ ..settings, scale: Some(scale), }, at), id)
}

///|
/// The stored kind of a view beside view `parent`.
fn Beside::kind_json(
  self : Beside,
  parent : UInt64,
  axonometry : Axonometry,
) -> Json raise DrawingError {
  match self {
    Side(side) => {
      require(
        axonometry is Isometric,
        "only a pictorial view has an axonometry",
      )
      {
        "projected": {
          "parent": id_json(parent),
          "side": Json::string(side.name()),
        },
      }
    }
    Diagonal(right, up) => {
      let up = if up > 0.0 { "above" } else { "below" }
      let right = if right > 0.0 { "right" } else { "left" }
      let inner : Map[String, Json] = Map([
        ("parent", id_json(parent)),
        ("diagonal", Json::string("\{up}_\{right}")),
      ])
      if !(axonometry is Isometric) {
        inner["axonometry"] = axonometry.to_json()
      }
      { "pictorial": Json::object(inner) }
    }
  }
}

///|
/// The drawing with a view made from view `parent`, on a side of it or a diagonal, and the new
/// view's id. With no place it goes 20 mm past its parent. `axonometry` is for a diagonal's
/// pictorial view.
pub fn Drawing::add_projected(
  self : Drawing,
  parent : UInt64,
  beside : Beside,
  position : Vec2?,
  bodies : Bodies,
  ids : IdSource,
  axonometry~ : Axonometry = Isometric,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.view(parent) is Some(from) else {
    raise Invalid("no view \{encode_id(parent)}")
  }
  let id = self.new_id(ids)
  let parent_centre = self.view_centre(parent)
  let kind = beside.kind_json(parent, axonometry)
  let make = (at : Vec2) => {
    let place : ViewPlace = match beside {
      Side(side) => Aligned(side.along(at))
      Diagonal(_, _) => At(at)
    }
    self.with_views([
      view_json(id, from.sheet, kind, place, Json::object(Map([]))),
    ])
  }
  let centre = match position {
    Some(at) => at
    None => {
      let staged = make(parent_centre)
      let theirs = staged.boundary(parent, bodies)
      let ours = staged.boundary(id, bodies)
      beside_centre(beside, theirs, ours, parent_centre)
    }
  }
  (make(centre).give_letter(id), id)
}

///|
/// The box view `id` takes on its sheet.
pub fn Drawing::boundary(
  self : Drawing,
  id : UInt64,
  bodies : Bodies,
) -> Aabb2 raise DrawingError {
  let resolved = self.resolve(id)
  let bodies = self.source_bodies(resolved, () => Ok(bodies))
  bodies.boundary_at(resolved, self.view_centre(id))
}

///|
/// Where a view with the box `ours` goes beside a parent with the box `theirs`.
fn beside_centre(
  beside : Beside,
  theirs : Aabb2,
  ours : Aabb2,
  parent_centre : Vec2,
) -> Vec2 {
  let half = (ours.max - ours.min).scale(0.5)
  let past = (sign : Double, min : Double, max : Double, half : Double) => {
    if sign > 0.0 {
      max + DEFAULT_GAP_MM + half
    } else {
      min - DEFAULT_GAP_MM - half
    }
  }
  match beside {
    Side(side) => {
      let sign = if side is (Right | Above) { 1.0 } else { -1.0 }
      side.on_free_axis(
        parent_centre,
        past(
          sign,
          side.along(theirs.min),
          side.along(theirs.max),
          side.along(half),
        ),
      )
    }
    Diagonal(right, up) =>
      vec2(
        past(right, theirs.min.x, theirs.max.x, half.x),
        past(up, theirs.min.y, theirs.max.y, half.y),
      )
  }
}

///|
/// View `id` with a letter, when it stands apart and has none.
fn Drawing::give_letter(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  guard self.view(id) is Some(view) && view.needs_letter() && view.label is None else {
    return self
  }
  let used = self.views.filter_map(v => v.label.map(label => label.letter))
  let start = if self.letters_again { 0 } else { self.letters_given }
  let mut found = None
  for k in 0..<=used.length() {
    let letter = view_letter(start + k)
    if !used.contains(letter) {
      found = Some((start + k, letter))
      break
    }
  }
  guard found is Some((at, letter)) && letter.length() <= 3 else {
    raise Invalid("every view letter up to ZZZ has been given")
  }
  let given = imax(self.letters_given, at + 1)
  self.with_fields([
    (
      "view_letters",
      { "reuse": self.letters_again, "given": number(given.to_double()) },
    ),
    (
      "views",
      self.changed_view(id, fields => {
        fields["label"] = {
          "letter": Json::string(letter),
          "words": "VIEW",
          "scale_words": "SCALE",
        }
      }),
    ),
  ])
}

///|
/// The stored views with the fields of one changed.
fn Drawing::changed_view(
  self : Drawing,
  id : UInt64,
  change : (Map[String, Json]) -> Unit,
) -> Json {
  Json::array(
    self
    .stored("views")
    .map(item => {
      match item {
        Object(fields) if stored_id(item) == Some(id) => {
          let fields = fields.copy()
          change(fields)
          Json::object(fields)
        }
        _ => item
      }
    }),
  )
}

///|
/// View `id` moved to `to`. One lined up with its parent moves along its free axis only, unless
/// `apart` places it at the point itself.
pub fn Drawing::move_view(
  self : Drawing,
  id : UInt64,
  to : Vec2,
  apart~ : Bool = false,
) -> Drawing raise DrawingError {
  guard self.view(id) is Some(view) else {
    raise Invalid("no view \{encode_id(id)}")
  }
  let place : Json = match (view.place, view.kind) {
    (Aligned(_), Projected(_, side)) if !apart =>
      { "aligned": number(side.along(to)) }
    _ => { "at": [number(to.x), number(to.y)] }
  }
  self
  .with_fields([
    ("views", self.changed_view(id, fields => fields["place"] = place)),
  ])
  .give_letter(id)
}

///|
/// View `id` with the settings given; the others stay.
pub fn Drawing::set_view(
  self : Drawing,
  id : UInt64,
  settings : ViewSettings,
) -> Drawing raise DrawingError {
  guard self.view(id) is Some(_) else {
    raise Invalid("no view \{encode_id(id)}")
  }
  let style = self.style_of(id)
  self.with_fields([
    (
      "views",
      self.changed_view(id, fields => {
        let own = match fields.get("settings") {
          Some(Object(own)) => own
          _ => Map([])
        }
        let now = settings.write(own)
        if (settings.hidden, now) is (Some(hidden), Object(now)) {
          now["visual_style"] = Json::string(style.with_hidden(hidden).name())
        }
        fields["settings"] = now
      }),
    ),
  ])
}

///|
/// How view `id` draws the model; `None` for the same as its parent.
pub fn Drawing::set_style(
  self : Drawing,
  id : UInt64,
  style : VisualStyle?,
) -> Drawing raise DrawingError {
  guard self.view(id) is Some(_) else {
    raise Invalid("no view \{encode_id(id)}")
  }
  self.with_fields([
    (
      "views",
      self.changed_view(id, fields => {
        let own = match fields.get("settings") {
          Some(Object(own)) => own.copy()
          _ => Map([])
        }
        match style {
          Some(style) => own["visual_style"] = Json::string(style.name())
          None => own.remove("visual_style")
        }
        fields["settings"] = Json::object(own)
      }),
    ),
  ])
}

///|
/// The drawing without view `id`, the views made from it and what is on them.
/// Refused while something this port can't take away with them is on one of them.
pub fn Drawing::remove_view(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  guard self.view(id) is Some(_) else {
    raise Invalid("no view \{encode_id(id)}")
  }
  let gone = Set::from_array([id])
  let mut before = 0
  while gone.length() != before {
    before = gone.length()
    for view in self.views {
      if view.kind.parent() is Some(parent) && gone.contains(parent) {
        gone.insert(view.id)
      }
    }
  }
  let names = [..gone.iter()].map(encode_id)
  // The lists whose records go with their view.
  let with_view = [
    "dimensions", "balloons", "centre_marks", "centre_lines", "centre_circles", "feature_frames",
    "datum_features",
  ]
  for key, value in self.record {
    if key != "views" &&
      !with_view.contains(key) &&
      !lists_on.contains(key) &&
      value is Array(items) {
      if items.iter().any(item => mentions(item, names)) {
        raise NotYet(
          "deleting a view with something on it (\{key.replace_all(old="_", new=" ")})",
        )
      }
    }
  }
  let kept = self
    .stored("views")
    .filter(item => !(stored_id(item) is Some(id) && gone.contains(id)))
  let changes = [("views", Json::array(kept))]
  for key in with_view {
    if self.record.contains(key) {
      let items = self
        .stored(key)
        .filter(item => {
          !(item is Object({ "view": String(view), .. }) &&
          decode_id(view) is Some(view) &&
          gone.contains(view))
        })
      changes.push((key, Json::array(items)))
    }
  }
  self.without_what_is_on(changes, on => on is View(view) && gone.contains(view))
  self.with_fields(changes)
}

///|
/// The lists whose records stand on a sheet or in a view, and the fills of its sketches.
let lists_on : ReadOnlyArray[String] = [
  "notes", "sketches", "fills", "placed_symbols",
]

///|
/// Adds to `changes` the notes, sketches with their fills and placed symbols that are left when
/// those on a sheet or in a view that is `gone` are taken away.
fn Drawing::without_what_is_on(
  self : Drawing,
  changes : Array[(String, Json)],
  gone : (NoteOn) -> Bool,
) -> Unit raise DrawingError {
  let sketches = Set([])
  for
    one in [
      ("sketches", "owner"),
      ("notes", "anchor"),
      ("placed_symbols", "anchor"),
    ] {
    let (list, field) = one
    if !self.record.contains(list) {
      continue
    }
    let kept = []
    for item in self.stored(list) {
      if item is Object(fields) && gone(read_note_place(needed(fields, field))) {
        if list == "sketches" && stored_id(item) is Some(id) {
          sketches.insert(id)
        }
      } else {
        kept.push(item)
      }
    }
    changes.push((list, Json::array(kept)))
  }
  if !sketches.is_empty() {
    let fills = self
      .stored("fills")
      .filter(fill => {
        !(fill is Object({ "sketch": String(on), .. }) &&
        decode_id(on) is Some(on) &&
        sketches.contains(on))
      })
    changes.push(("fills", Json::array(fills)))
  }
}

///|
fn mentions(json : Json, texts : Array[String]) -> Bool {
  match json {
    String(text) => texts.contains(text)
    Array(items) => items.iter().any(item => mentions(item, texts))
    Object(fields) => fields.values().any(item => mentions(item, texts))
    _ => false
  }
}

///|
fn Room::inset(self : Room, by : Double) -> Room {
  {
    space: self.space.inflated(-by),
    block: self.block.map(block => block.inflated(by)),
  }
}

///|
/// Whether a box is off the title block; it may touch it.
fn Room::clear_of_block(self : Room, b : Aabb2) -> Bool {
  match self.block {
    Some(block) => !block.inflated(-EPS).overlaps(b)
    None => true
  }
}

///|
/// Whether a view with this box is where it belongs.
pub fn Room::holds(self : Room, b : Aabb2) -> Bool {
  let space = self.space.inflated(EPS)
  space.contains(b.min) && space.contains(b.max) && self.clear_of_block(b)
}

///|
/// The largest preset scale at which a view of the box `model` round `position` keeps two rows of
/// dimensions' room to the border and the title block.
fn fit(model : Aabb2, position : Vec2, room : Room) -> Scale raise DrawingError {
  let has_block = room.block is Some(_)
  let room = room.inset(BAND_MM)
  let border = room.space
  let size = model.size()
  let within = vec2(
    2.0 * fmin(position.x - border.min.x, border.max.x - position.x),
    2.0 * fmin(position.y - border.min.y, border.max.y - position.y),
  )
  if Scale::fit(size, within) is Some(largest) {
    for scale in preset_scales {
      if scale.factor() <= largest.factor() {
        let half = size.scale(scale.factor()).scale(1.0 / 2.0)
        if room.clear_of_block({ min: position - half, max: position + half, }) {
          return scale
        }
      }
    }
  }
  let off_block = if has_block { " and title block" } else { "" }
  raise Invalid(
    "the view fits the sheet's drawing area, \{BAND_MM} mm from its border\{off_block}, at no preset scale from \{preset_scales[0]} to \{preset_scales[preset_scales.length() - 1]} here: give a scale, a position or a larger sheet",
  )
}

///|
/// The scale and place of a view given neither: the sheet's middle, unless the room above or
/// beside the title block holds it larger.
fn fit_unplaced(
  model : Aabb2,
  middle : Vec2,
  room : Room,
) -> (Scale, Vec2) raise DrawingError {
  let try_at = (at : Vec2) => {
    try Some(fit(model, at, room)) catch {
      _ => None
    } noraise {
      found => found
    }
  }
  let mut best = try_at(middle).map(scale => (scale, middle))
  for place in room.beside_block() {
    if try_at(place) is Some(scale) &&
      (match best {
        Some((most, _)) => scale.factor() > most.factor()
        None => true
      }) {
      best = Some((scale, place))
    }
  }
  match best {
    Some(found) => found
    None => (fit(model, middle, room), middle)
  }
}

///|
/// The room above or below the title block, and the room beside it.
fn Room::off_block(self : Room) -> Array[Aabb2] {
  guard self.block is Some(block) else { return [] }
  let space = self.space
  let low = block.center().y < space.center().y
  let left = block.center().x < space.center().x
  let off_y : Aabb2 = if low {
    { min: vec2(space.min.x, block.max.y), max: space.max, }
  } else {
    { min: space.min, max: vec2(space.max.x, block.min.y), }
  }
  let off_x : Aabb2 = if left {
    { min: vec2(block.max.x, space.min.y), max: space.max, }
  } else {
    { min: space.min, max: vec2(block.min.x, space.max.y), }
  }
  [off_y, off_x]
}

///|
fn Room::beside_block(self : Room) -> Array[Vec2] {
  self
  .off_block()
  .filter(r => r.size().x > 0.0 && r.size().y > 0.0)
  .map(r => r.center())
}

///|
/// The drawing without sheet `id` and what is on it. Refused for the only sheet, while a view on
/// another sheet is made from one of its views, and while something this port can't take away
/// with it is on it.
pub fn Drawing::remove_sheet(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  guard self.sheet(id) is Some(sheet) else {
    raise Invalid("no sheet \{encode_id(id)}")
  }
  require(self.sheets.length() > 1, "a drawing keeps at least one sheet")
  let own = self.views.filter(v => v.sheet == id).map(v => v.id)
  let elsewhere = self.views.filter(v => {
    v.sheet != id && v.kind.parent() is Some(parent) && own.contains(parent)
  })
  require(
    elsewhere.is_empty(),
    "sheet `\{sheet.name}`'s views have views projected or cut from them on other sheets: move or delete those first",
  )
  let mut next = self
  for view in own {
    // One may have gone with its parent.
    if next.view(view) is Some(_) {
      next = next.remove_view(view)
    }
  }
  let name = encode_id(id)
  for table in next.stored("tables") {
    if table is Object({ "sheet": String(on), .. }) &&
      on == name &&
      stored_id(table) is Some(table) {
      next = next.remove_table(table)
    }
  }
  if given(next.record, "revisions") is Some(_) {
    next = next.changed_revisions((_, tags) => {
      tags.retain(tag => {
        !(tag is Object({ "sheet": String(on), .. }) && on == name)
      })
    })
  }
  for key, value in next.record {
    if key != "sheets" &&
      key != "sheet_images" &&
      !lists_on.contains(key) &&
      value is Array(items) {
      if items.any(item => mentions(item, [name])) {
        raise NotYet(
          "deleting a sheet with something on it (\{key.replace_all(old="_", new=" ")})",
        )
      }
    }
  }
  let changes = [
    (
      "sheets",
      Json::array(next.stored("sheets").filter(s => stored_id(s) != Some(id))),
    ),
  ]
  if next.sheet_images.any(place => place.sheet == id) {
    let kept = next.sheet_images
      .filter(place => place.sheet != id)
      .map(place => place.id)
    changes.push(
      (
        "sheet_images",
        Json::array(
          next
          .stored("sheet_images")
          .filter(place => {
            stored_id(place) is Some(place) && kept.contains(place)
          }),
        ),
      ),
    )
  }
  next.without_what_is_on(changes, on => on is Sheet(on) && on == id)
  next.with_fields(changes)
}

///|
/// The drawing with sheet `id` named `name`.
pub fn Drawing::rename_sheet(
  self : Drawing,
  id : UInt64,
  name : String,
) -> Drawing raise DrawingError {
  require(self.sheet(id) is Some(_), "no sheet \{encode_id(id)}")
  let sheets = self
    .stored("sheets")
    .map(sheet => {
      match sheet {
        Object(fields) if stored_id(sheet) == Some(id) => {
          let fields = fields.copy()
          fields["name"] = Json::string(name)
          Json::object(fields)
        }
        _ => sheet
      }
    })
  self.with_fields([("sheets", Json::array(sheets))])
}

///|
/// The drawing with its sheets in the order of `order`, which names every one once.
pub fn Drawing::order_sheets(
  self : Drawing,
  order : Array[UInt64],
) -> Drawing raise DrawingError {
  let sheets = self.stored("sheets")
  let ordered = order.filter_map(id => {
    sheets.iter().find_first(sheet => stored_id(sheet) == Some(id))
  })
  require(
    ordered.length() == order.length() &&
    order.length() == sheets.length() &&
    Set::from_array(order).length() == order.length(),
    "`sheets` must list every sheet's id once",
  )
  self.with_fields([("sheets", Json::array(ordered))])
}
