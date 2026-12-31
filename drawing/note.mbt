// Ported from crates/doc/src/drawing/note.rs, crates/engine/src/drawing_note_paper.rs and
// crates/engine/src/cmd/drawing_note.rs: the notes of a drawing, text on a sheet or on a view with
// leaders to edges and corners of the model.

///|
/// The most notes a drawing has.
const MAX_NOTES : Int32 = 10000

///|
/// The most leaders a note has, that of what it is on included.
const MAX_LEADERS : Int32 = 16

///|
/// How long the level piece of a leader by its text is, in line widths.
const LANDING_WIDTHS : Double = 20.0

///|
/// What a leader ends on.
priv enum NoteEnd {
  /// An edge, at a part of its length from its start, else at its middle.
  Edge(ModelEdge, Double?)
  Corner(ModelPoint)
}

///|
priv enum NoteOn {
  Sheet(UInt64)
  View(UInt64)
}

///|
/// A note as stored.
priv struct Note {
  on : NoteOn
  /// Where its leaders end: first that of what it is on, then its branches.
  ends : Array[NoteEnd]
  /// How many of the ends are branches.
  branches : Int32
  /// From the sheet's lower left corner, or from its view's middle.
  at : Vec2
  content : Array[CellPart]
  cap : Double?
  wrap : Double?
  align : TextAlign?
  /// The hole whose press-in hardware it tells; its content is what it told last.
  hardware : HardwareRef?
}

///|
/// A note that is drawn: its sheet or view, the box round its text and leaders, and what it says.
pub struct ShownNote {
  id : UInt64
  view : UInt64?
  box : Aabb2
  /// The box round its text alone, when it says something.
  text_box : Aabb2?
  text : String
  /// Whether the text holds fields, which a new text would replace.
  fields : Bool
}

///|
fn check_note_name(name : String) -> Unit raise DrawingError {
  let bytes = @utf8.encode(name).length()
  require(
    bytes >= 1 && bytes <= 512 && !name.iter().any(is_control),
    "a name in a reference is 1 to 512 bytes, without control characters",
  )
}

///|
fn NoteEnd::read(
  kind : String,
  json : Json,
  along : Json?,
) -> NoteEnd raise DrawingError {
  match kind {
    "edge" => {
      let edge = read_model_edge(json)
      check_note_name(edge.body)
      check_note_name(edge.name)
      let along = along.map(t => as_number(t, "where a leader ends"))
      require(
        !(along is Some(t) && !(t >= 0.0 && t <= 1.0)),
        "where its leader ends along its edge is a part of it from 0 to 1",
      )
      Edge(edge, along)
    }
    "corner" => {
      let point = read_model_point(json)
      check_note_name(point.body)
      point.edges.each(check_note_name)
      Corner(point)
    }
    _ => damaged("unknown end of a leader `\{kind}`")
  }
}

///|
/// What a stored note is on, and the end of its own leader.
fn read_note_anchor(json : Json) -> (NoteOn, NoteEnd?) raise DrawingError {
  match variant_of(json, "a note's anchor") {
    ("sheet", id) => (Sheet(as_id(id)), None)
    ("view", id) => (View(as_id(id)), None)
    ("edge", inner) => {
      let f = fields_of(inner, "a note's anchor", ["view", "edge", "along"])
      let end = NoteEnd::read("edge", needed(f, "edge"), given(f, "along"))
      (View(as_id(needed(f, "view"))), Some(end))
    }
    ("corner", inner) => {
      let f = fields_of(inner, "a note's anchor", ["view", "point"])
      let end = NoteEnd::read("corner", needed(f, "point"), None)
      (View(as_id(needed(f, "view"))), Some(end))
    }
    (name, _) => damaged("unknown anchor of a note `\{name}`")
  }
}

///|
/// A stored note, by its own rules.
fn Note::read(json : Json) -> Note raise DrawingError {
  let f = fields_of(json, "a note", [
    "id", "anchor", "at", "content", "cap_mm", "wrap_mm", "align", "branches", "hardware",
    "format",
  ])
  ignore(as_id(needed(f, "id")))
  let content = read_content(needed(f, "content"), formats=true)
  let (on, own) = read_note_anchor(needed(f, "anchor"))
  let branches = match given(f, "branches") {
    Some(json) =>
      as_list(json, "a note's branches").map(json => {
        let (kind, inner) = variant_of(json, "a note's branch")
        NoteEnd::read(kind, inner, None)
      })
    None => []
  }
  require(
    branches.is_empty() || on is View(_),
    "a note on a sheet has no branches: it points at no model",
  )
  let ends = match own {
    Some(end) => [end, ..branches]
    None => branches
  }
  require(
    ends.length() <= MAX_LEADERS,
    "a note has at most \{MAX_LEADERS} leaders, its anchor's included",
  )
  let format = match given(f, "format") {
    Some(json) => as_bool(json, "a note's `format`")
    None => false
  }
  require(!content.is_empty(), "it has some text")
  require(!format || on is Sheet(_), "a note of a sheet's format is on a sheet")
  require(content.length() <= 64, "a cell has at most 64 parts")
  let texts = []
  for part in content {
    match part {
      Words(words) => texts.push(words)
      Field(source, key) => {
        texts.push(key)
        require(
          !(source is (Prompt | Row)),
          "its fields read the drawing, its sheet, its component or its newest revision",
        )
      }
    }
  }
  check_cell_text(texts)
  let at = as_numbers(needed(f, "at"), 2, "a note's place")
  require(
    is_paper_coordinate(at[0]) && is_paper_coordinate(at[1]),
    "its place is at most 5000 mm on paper",
  )
  let size = (key : String, low : Double, high : Double, why : String) => {
    match given(f, key) {
      Some(json) => {
        let v = as_number(json, "a note's `\{key}`")
        require(v >= low && v <= high, why)
        Some(v)
      }
      None => None
    }
  }
  let cap = size("cap_mm", 0.5, 100.0, "its text height is 0.5 to 100 mm")
  let wrap = size(
    "wrap_mm", 1.0, 5000.0, "the width it wraps to is 1 to 5000 mm",
  )
  let align = match given(f, "align") {
    Some(json) => Some(read_align(Some(json)))
    None => None
  }
  let hardware = given(f, "hardware").map(HardwareRef::read)
  require(hardware is None || on is View(_), "a hardware callout is on a view")
  {
    on,
    ends,
    branches: branches.length(),
    at: vec2(at[0], at[1]),
    content,
    cap,
    wrap,
    align,
    hardware,
  }
}

///|
/// The rules of the stored notes.
fn Drawing::check_notes(self : Drawing) -> Unit raise DrawingError {
  let notes = self.stored("notes")
  require(
    notes.length() <= MAX_NOTES,
    "a drawing has at most \{MAX_NOTES} notes",
  )
  for json in notes {
    let id = stored_id(json).map(encode_id).unwrap_or("")
    try {
      let note = Note::read(json)
      match note.on {
        Sheet(sheet) =>
          require(
            self.sheet(sheet) is Some(_),
            "it is on sheet \{encode_id(sheet)}, which the drawing doesn't have",
          )
        View(view) =>
          require(
            self.view(view) is Some(_),
            "it is on view \{encode_id(view)}, which the drawing doesn't have",
          )
      }
    } catch {
      Invalid(why) => {
        let why = match why.strip_prefix("damaged drawing: ") {
          Some(why) => why.to_owned()
          None => why
        }
        raise Invalid("note \{id}: \{why}")
      }
      // One of another kind is told where it would be drawn.
      NotYet(_) => ()
    }
  }
}

///|
/// The notes on sheet `id`, on it or on one of its views, or why one can't be read: first those on
/// views, by view.
fn Drawing::notes_on(
  self : Drawing,
  id : UInt64,
) -> Array[(UInt64?, UInt64, Result[Note, DrawingError])] {
  let on_views = []
  let on_sheet = []
  for json in self.stored("notes") {
    guard json is Object(fields) && stored_id(json) is Some(own) else {
      continue
    }
    let on = Some(read_note_place(needed(fields, "anchor"))) catch { _ => None }
    let read : Result[Note, DrawingError] = Ok(Note::read(json)) catch {
      e => Err(e)
    }
    match on {
      Some(Sheet(sheet)) if sheet == id => on_sheet.push((None, own, read))
      Some(View(view)) if self.view(view) is Some(v) && v.sheet == id =>
        on_views.push((Some(view), own, read))
      _ => ()
    }
  }
  on_views.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      by => by
    }
  })
  [..on_views, ..on_sheet]
}

///|
/// The sheet or the view a stored anchor names.
fn read_note_place(json : Json) -> NoteOn raise DrawingError {
  match variant_of(json, "a note's anchor") {
    ("sheet", id) => Sheet(as_id(id))
    ("view", id) => View(as_id(id))
    (_, Object(inner)) => View(as_id(needed(inner, "view")))
    _ => damaged("unknown anchor of a note")
  }
}

///|
/// Where a leader ends on the bodies as they are now.
fn Bodies::note_end(self : Bodies, end : NoteEnd) -> Vec3 raise DrawingError {
  match end {
    Edge(edge, along) => {
      let found = self.edges(edge)
      if !found.whole {
        raise several(edge.name)
      }
      if along is Some(along) &&
        (along - 0.5).abs() > 1.0e-9 &&
        self.may_be_turned(edge) {
        raise NotYet(
          "telling from which end of an edge of a rounding, changed by a later one, it is measured",
        )
      }
      let line = found.part.shape
        .edge_lines(found.part.name)
        .get(found.pieces[0])
        .unwrap_or([])
        .map(p => found.part.place.point(p))
      guard @geom.polyline_point_at(line, along.unwrap_or(0.5)) is Some(p) else {
        raise Invalid("edge `\{edge.name}` has no length")
      }
      p
    }
    Corner(point) => self.point(point)
  }
}

///|
/// The middle of the box a text of half size `half` takes: it starts at the note's place, is
/// centred on it or ends at it.
fn Note::box_centre(self : Note, half : Vec2) -> Vec2 {
  let reach = match self.align {
    Some(Left) => half.x
    Some(Center) | None => 0.0
    Some(Right) => -half.x
  }
  vec2(self.at.x + reach, self.at.y)
}

///|
/// A leader from `tip` to the text of half size `half` round `centre`: from beside the text with a
/// level piece on the side it comes from, unless one is there (`landed`, left then right); from
/// over or under it straight to the nearer side. None when it is too short for its arrowhead.
fn note_leader(
  tip : Vec2,
  centre : Vec2,
  half : Vec2,
  width : Double,
  ends : EndStyle,
  landed : FixedArray[Bool],
) -> Array[Item]? {
  let landing = LANDING_WIDTHS * width
  let beside = half.x + GAP_MM
  let left = centre.x - beside
  let right = centre.x + beside
  let (end, lands) = if tip.x < left - landing {
    (left - landing, true)
  } else if tip.x > right + landing {
    (right + landing, true)
  } else {
    (if tip.x < centre.x { left } else { right }, false)
  }
  let side = if tip.x > centre.x { 1 } else { 0 }
  let lands = lands && !landed[side]
  let knee = vec2(end, centre.y)
  guard ends.place(tip, knee, width) is Some((marks, stop)) else { return None }
  if !(tip.dist(stop) < tip.dist(knee)) {
    return None
  }
  let path = [Seg2::Line(a=stop, b=knee)]
  if lands {
    let way = if knee.x < tip.x { -landing } else { landing }
    path.push(Line(a=knee, b=knee + vec2(way, 0.0)))
    landed[side] = true
  }
  Some([Stroke(path~, closed=false, width~, pattern=None), ..marks])
}

///|
/// The box round the note's text, reading `text`; none when it says nothing.
fn Note::text_box(
  self : Note,
  text : String,
  lettering : Lettering,
) -> Aabb2? raise DrawingError {
  if text.is_empty() {
    return None
  }
  let cap = self.cap.unwrap_or(TEXT_MM)
  let align = self.align.unwrap_or(Left)
  let { half, .. } = lettering.text(text, cap, wrap?=self.wrap, align~)
  let centre = self.box_centre(half)
  Some({ min: centre - half, max: centre + half, })
}

///|
/// What to say when the text of the note, on the sheet at `box`, runs off the paper.
fn Note::off_paper(self : Note, box : Aabb2, size : Vec2) -> String? {
  let near = 1.0e-6
  if box.min.x >= -near &&
    box.min.y >= -near &&
    box.max.x <= size.x + near &&
    box.max.y <= size.y + near {
    return None
  }
  let stands = match self.align {
    Some(Left) => "starting at"
    Some(Center) | None => "centred on"
    Some(Right) => "ending at"
  }
  Some(
    "its text runs off the paper: it spans \{fixed(box.min.x, 1)} to \{fixed(box.max.x, 1)} mm across and \{fixed(box.min.y, 1)} to \{fixed(box.max.y, 1)} mm up a \{fixed(size.x, 0)} x \{fixed(size.y, 0)} mm sheet, \{stands} its place (move it with drawing.note.edit)",
  )
}

///|
/// A note reading `text`, at its place, with a leader to each of `tips`; and why one of these isn't
/// drawn.
fn Note::items(
  self : Note,
  text : String,
  tips : Array[Vec2],
  width : Double,
  ends : EndStyle,
  lettering : Lettering,
) -> (Array[Item], String?) raise DrawingError {
  let cap = self.cap.unwrap_or(TEXT_MM)
  let align = self.align.unwrap_or(Left)
  let set = lettering.text(text, cap, wrap?=self.wrap, align~)
  let centre = self.box_centre(set.half)
  let landed = FixedArray::make(2, false)
  let items = []
  let mut why = None
  for tip in tips {
    match note_leader(tip, centre, set.half, width, ends, landed) {
      Some(drawn) => items.append(drawn)
      None => why = Some("its leader ends too near its text to draw")
    }
  }
  items.append(set.placed(cap, centre, vec2(1.0, 0.0)))
  (items, why)
}

///|
/// How the lines on a sheet's notes end unless they say otherwise.
fn Drawing::sheet_ends(
  self : Drawing,
  sheet : UInt64,
) -> EndStyle raise DrawingError {
  for json in self.stored("sheets") {
    if json is Object(fields) && as_id(needed(fields, "id")) == sheet {
      return match given(fields, "terminator") {
        Some(style) => read_end_style(style)
        None => FilledArrow
      }
    }
  }
  FilledArrow
}

///|
/// The note on its view or sheet: its items from there, why a leader is left out, and which of its
/// ends aren't found, by their places in `note.ends`, and why: a hole whose hardware it tells counts
/// as the end before its branches.
fn Drawing::note_items(
  self : Drawing,
  note : Note,
  text : String,
  on : (ResolvedView, Bodies)?,
  sheet : Sheet,
  lettering : Lettering,
) -> (Array[Item], String?, Array[(Int32, String)]) raise DrawingError {
  let tips = []
  let lost = []
  let group = match on {
    Some((view, bodies)) => {
      let told = note.hardware.map(hole => {
        Ok(bodies.hardware_now(hole)) catch {
          Invalid(why) => Err(why)
          e => raise e
        }
      })
      let own_ends = note.ends.length() - note.branches
      if told is Some(Err(why)) {
        lost.push((own_ends - 1, why))
      }
      if !note.ends.is_empty() || told is Some(_) {
        let frame = bodies.view_frame(view, vec2(0.0, 0.0))
        if told is Some(Ok(now)) && view.flat_hole(now) is Some(p) {
          tips.push(frame.map.apply(p))
        }
        for i, end in note.ends {
          if i < own_ends && told is Some(Err(_)) {
            continue
          }
          let p = bodies.settled(() => bodies.note_end(end), near_points) catch {
            // What it pointed at is gone: the text stays.
            Invalid(why) => {
              lost.push((i, why))
              continue
            }
            e => raise e
          }
          tips.push(frame.to_paper(p))
        }
      }
      view.line_group
    }
    None => sheet.line_group.unwrap_or(self.line_group)
  }
  let ends = self.sheet_ends(sheet.id)
  let (items, why) = note.items(text, tips, group.narrow(), ends, lettering)
  let why = match lost.last() {
    Some((_, gone)) => Some(gone)
    None => why
  }
  (items, why, lost)
}

///|
/// What a note says on its sheet, its fields read; "" when it can't be read now.
fn Note::says(self : Note, values : FieldValues) -> String raise DrawingError {
  values.text({
    content: self.content,
    cap: TEXT_MM,
    align: Left,
    wrap: false,
    image: None,
    mass_unit: "",
  })
}

///|
/// A new note's look: how high its capitals are, how wide its lines are at most and how they stand
/// to its place, all as usual when not given.
pub(all) struct NoteLook {
  cap_mm : Double?
  wrap_mm : Double?
  align : TextAlign?
}

///|
pub fn NoteLook::usual() -> NoteLook {
  { cap_mm: None, wrap_mm: None, align: None, }
}

///|
fn NoteLook::write(self : NoteLook, record : Map[String, Json]) -> Unit {
  if self.cap_mm is Some(cap) {
    record["cap_mm"] = number(cap)
  }
  if self.wrap_mm is Some(wrap) {
    record["wrap_mm"] = number(wrap)
  }
  if self.align is Some(align) {
    record["align"] = match align {
      Left => "left"
      Center => "centre"
      Right => "right"
    }
  }
}

///|
/// What a leader is put on by a pick: the corner or centre, or the edge.
fn Picked::note_end(self : Picked) -> (String, Json) raise DrawingError {
  match self.what {
    Point(point) => ("corner", point.to_json())
    Straight(edge, _) | Round(edge, ..) | Curved(edge) =>
      ("edge", edge.to_json())
    Side(_) | ByFace(_) =>
      raise Invalid(
        "a leader goes to an edge, a corner or a centre, not to the outline of a round face",
      )
    OnFlat(_, _) => raise Invalid(NO_MODEL_EDGES)
  }
}

///|
/// The drawing with one more record of notes, once it is seen to be drawn.
fn Drawing::with_note(
  self : Drawing,
  id : UInt64,
  record : Map[String, Json],
) -> (Drawing, UInt64) raise DrawingError {
  let json = Json::object(record)
  let next = self.with_fields([
    ("notes", sorted_records([..self.stored("notes"), json])),
  ])
  (next, id)
}

///|
/// The drawing with a note on sheet `sheet`, starting at `at` on it, and the note's id.
pub fn Drawing::add_sheet_note(
  self : Drawing,
  sheet : UInt64,
  at : Vec2,
  text : String,
  look : NoteLook,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let id = self.new_id(ids)
  let record : Map[String, Json] = Map([
    ("id", id_json(id)),
    ("anchor", { "sheet": id_json(sheet) }),
    ("at", [number(at.x), number(at.y)]),
    ("content", [{ "text": Json::string(text) }]),
    ("align", "left"),
  ])
  look.write(record)
  self.with_note(id, record)
}

///|
/// The drawing with a note that moves with view `view`, starting at `at` on the sheet, and its id:
/// a leader goes to each of `picks`.
pub fn Drawing::add_view_note(
  self : Drawing,
  view : UInt64,
  at : Vec2,
  text : String,
  picks : Array[Picked],
  look : NoteLook,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.view(view) is Some(_) else {
    raise Invalid("the drawing has no view \{encode_id(view)}")
  }
  let id = self.new_id(ids)
  let place = at - self.view_centre(view)
  let anchor : Json = match picks {
    [] => { "view": id_json(view) }
    [first, ..] =>
      match first.note_end() {
        ("corner", point) =>
          { "corner": { "view": id_json(view), "point": point } }
        (_, edge) => { "edge": { "view": id_json(view), "edge": edge } }
      }
  }
  let record : Map[String, Json] = Map([
    ("id", id_json(id)),
    ("anchor", anchor),
    ("at", [number(place.x), number(place.y)]),
    ("content", [{ "text": Json::string(text) }]),
    ("align", "left"),
  ])
  if picks.length() > 1 {
    let branches = []
    for i in 1..<picks.length() {
      let (kind, end) = picks[i].note_end()
      branches.push(Json::object(Map([(kind, end)])))
    }
    record["branches"] = Json::array(branches)
  }
  look.write(record)
  let note = Note::read(Json::object(record))
  if !note.ends.is_empty() {
    let resolved = self.resolve(view)
    let own = self.source_bodies(resolved, () => Ok(bodies))
    for end in note.ends {
      ignore(own.settled(() => own.note_end(end), near_points))
    }
  }
  self.with_note(id, record)
}

///|
/// The drawing with note `id`'s record as `change` leaves it.
fn Drawing::changed_note(
  self : Drawing,
  id : UInt64,
  change : (Map[String, Json]) -> Unit raise DrawingError,
) -> Drawing raise DrawingError {
  let items = self.stored("notes")
  guard items.search_by(item => stored_id(item) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the drawing has no note \{encode_id(id)}")
  }
  refuse_format(fields, id)
  let fields = fields.copy()
  change(fields)
  items[i] = Json::object(fields)
  self.with_fields([("notes", Json::array(items))])
}

///|
fn refuse_format(
  fields : Map[String, Json],
  id : UInt64,
) -> Unit raise DrawingError {
  require(
    !(fields.get("format") is Some(True)),
    "note \{encode_id(id)} is part of its sheet's format, so it can't be changed or deleted: apply another template to change it",
  )
}

///|
/// The drawing with note `id` put at `at` on the sheet.
pub fn Drawing::move_note(
  self : Drawing,
  id : UInt64,
  at : Vec2,
) -> Drawing raise DrawingError {
  self.changed_note(id, record => {
    let place = match read_note_place(needed(record, "anchor")) {
      Sheet(_) => at
      View(view) => at - self.view_centre(view)
    }
    record["at"] = [number(place.x), number(place.y)]
  })
}

///|
/// Where note `id` stands on the sheet: the start, middle or end of its text, by its alignment.
pub fn Drawing::note_place(
  self : Drawing,
  id : UInt64,
) -> Vec2 raise DrawingError {
  for item in self.stored("notes") {
    if stored_id(item) == Some(id) && item is Object(fields) {
      let at = as_numbers(needed(fields, "at"), 2, "a note's place")
      let at = vec2(at[0], at[1])
      return match read_note_place(needed(fields, "anchor")) {
        Sheet(_) => at
        View(view) => at + self.view_centre(view)
      }
    }
  }
  raise Invalid("the drawing has no note \{encode_id(id)}")
}

///|
/// The drawing with note `id` reading `text`, and looking as `look` says where it says so.
pub fn Drawing::set_note(
  self : Drawing,
  id : UInt64,
  text? : String,
  look~ : NoteLook = NoteLook::usual(),
) -> Drawing raise DrawingError {
  self.changed_note(id, record => {
    if text is Some(text) {
      record["content"] = [{ "text": Json::string(text) }]
    }
    look.write(record)
  })
}

///|
/// The drawing without note `id`.
pub fn Drawing::remove_note(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let items = self.stored("notes")
  guard items.iter().find_first(item => stored_id(item) == Some(id))
    is Some(Object(fields)) else {
    raise Invalid("the drawing has no note \{encode_id(id)}")
  }
  refuse_format(fields, id)
  let kept = items.filter(item => stored_id(item) != Some(id))
  self.with_fields([("notes", Json::array(kept))])
}
