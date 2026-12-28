// Ported from crates/doc/src/drawing/balloon.rs, crates/engine/src/drawing_balloon_paper.rs and
// crates/engine/src/cmd/drawing_balloon.rs: balloons, each a circle with the number a parts list
// gives the part one of whose edges it points at.

///|
/// A balloon's radius, or more when its number needs it.
const BALLOON_MM : Double = 5.0

///|
/// The most balloons a drawing has.
const MAX_BALLOONS : Int32 = 10000

///|
/// A balloon of a drawing.
priv struct Balloon {
  view : UInt64
  /// The edge its arrow points at. Its path is the part the balloon numbers.
  edge : ModelEdge
  /// Its centre, from its view's centre.
  at : Vec2
  /// The parts list it names.
  list : UInt64?
  /// Where on its edge its arrow ends, as a part of the edge's length; none is its middle.
  along : Double?
  /// Where its arrow ends on paper, from its view's centre, instead of on its edge.
  tip : Vec2?
}

///|
/// A balloon that is drawn: its view, the box round it and its leader, and the item it shows,
/// empty when it has no row to read.
pub struct ShownBalloon {
  id : UInt64
  view : UInt64
  box : Aabb2
  item : String
}

///|
fn Balloon::read(json : Json) -> Balloon raise DrawingError {
  let f = fields_of(json, "a balloon", [
    "id", "view", "edge", "at", "parts_list", "along", "tip",
  ])
  let place = (json : Json, what : String) => {
    let p = as_numbers(json, 2, what)
    require(
      is_paper_coordinate(p[0]) && is_paper_coordinate(p[1]),
      "\{what} is at most 5000 mm on paper",
    )
    vec2(p[0], p[1])
  }
  ignore(as_id(needed(f, "id")))
  let edge = read_model_edge(needed(f, "edge"))
  check_note_name(edge.body)
  check_note_name(edge.name)
  require(
    !edge.path.is_empty(),
    "a balloon points at a part placed as a component of an assembly: an edge with no `path` is on the design's own body, so place the part as a component and give its occurrence in the edge's `path`",
  )
  let along = given(f, "along").map(t => as_number(t, "where an arrow ends"))
  require(
    !(along is Some(t) && !(t >= 0.0 && t <= 1.0)),
    "where its arrow ends along its edge is a part of it from 0 to 1",
  )
  {
    view: as_id(needed(f, "view")),
    edge,
    at: place(needed(f, "at"), "its place"),
    list: given(f, "parts_list").map(as_id),
    along,
    tip: given(f, "tip").map(json => place(json, "its arrow tip")),
  }
}

///|
fn Drawing::balloons(self : Drawing) -> Array[Balloon] raise DrawingError {
  self.stored("balloons").map(Balloon::read)
}

///|
/// The balloons' rules.
fn Drawing::check_balloons(self : Drawing) -> Unit raise DrawingError {
  let stored = self.stored("balloons")
  require(
    stored.length() <= MAX_BALLOONS,
    "a drawing has at most \{MAX_BALLOONS} balloons",
  )
  if stored.is_empty() {
    return
  }
  let lists = self.parts_lists()
  for json in stored {
    let id = stored_id(json).map(encode_id).unwrap_or("")
    try {
      let b = Balloon::read(json)
      require(
        self.view(b.view) is Some(_),
        "it is on view \{encode_id(b.view)}, which the drawing doesn't have",
      )
      if b.list is Some(list) {
        require(
          lists.iter().any(t => t.id == list),
          "it names table \{encode_id(list)}, which isn't one of the drawing's parts lists",
        )
      }
    } catch {
      Invalid(why) => {
        let why = match why.strip_prefix("damaged drawing: ") {
          Some(why) => why.to_owned()
          None => why
        }
        raise Invalid("balloon \{id}: \{why}")
      }
      // One of another kind is told where it would be drawn.
      NotYet(_) => ()
    }
  }
}

///|
/// The balloons on the views of sheet `id`, by view, or why one can't be read.
fn Drawing::balloons_on(
  self : Drawing,
  id : UInt64,
) -> Array[(UInt64, UInt64, Result[Balloon, DrawingError])] {
  let out = []
  for json in self.stored("balloons") {
    guard json is Object(fields) &&
      stored_id(json) is Some(own) &&
      (Some(as_id(needed(fields, "view"))) catch { _ => None }) is Some(view) &&
      self.view(view) is Some(on) &&
      on.sheet == id else {
      continue
    }
    let read : Result[Balloon, DrawingError] = Ok(Balloon::read(json)) catch {
      e => Err(e)
    }
    out.push((view, own, read))
  }
  out.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      by => by
    }
  })
  out
}

///|
/// The drawing's parts lists, by id.
fn Drawing::parts_lists(self : Drawing) -> Array[SheetTable] raise DrawingError {
  self
  .stored("tables")
  .map(SheetTable::read)
  .filter(t => t.kind is PartsList(_))
}

///|
/// The parts list a balloon reads: the one it names, else its sheet's only one, else the drawing's
/// only one; or why it has none.
fn Drawing::list_of(
  self : Drawing,
  b : Balloon,
) -> Result[SheetTable, String] raise DrawingError {
  let lists = self.parts_lists()
  if b.list is Some(named) &&
    lists.iter().find_first(t => t.id == named) is Some(found) {
    return Ok(found)
  }
  let sheet = self.view(b.view).map(v => v.sheet)
  match (lists.filter(t => Some(t.sheet) == sheet), lists) {
    ([only], _) | (_, [only]) => Ok(only)
    (_, []) => Err("it has no parts list to read")
    _ =>
      Err(
        "it names no parts list, and its sheet and drawing have more than one",
      )
  }
}

///|
/// What balloon `b` reads of its parts list: its row's item, or why it has none, in a word and in a
/// sentence.
fn Drawing::balloon_row(
  self : Drawing,
  b : Balloon,
  subject : () -> Result[Subject, DrawingError],
) -> Result[String, (String, String)] raise DrawingError {
  let unread = "its parts list can't be read for its part"
  let table = match self.list_of(b) {
    Ok(table) => table
    Err(why) => return Err(("no_list", why))
  }
  guard table.kind is PartsList(list) else {
    return Err(("no_list", "it has no parts list"))
  }
  let (listed, tree) = self.listed(list, false, subject) catch {
    Invalid(_) => return Err(("unread", unread))
    e => raise e
  }
  match listed.item_of(tree, b.edge.path) {
    Ok(item) => Ok(item)
    Err(NotFound) => Err(("not_found", unread))
    Err(Reference) =>
      Err(("reference", "it points at a reference, which no parts list counts"))
    Err(NoRow) => Err(("no_row", "its parts list has no row for its part"))
  }
}

///|
/// What balloon `b` shows: its row's item in the list it reads, or why it has none.
fn Drawing::balloon_item(
  self : Drawing,
  b : Balloon,
  subject : () -> Result[Subject, DrawingError],
) -> Result[String, String] raise DrawingError {
  self.balloon_row(b, subject).map_err(why => why.1)
}

///|
/// How many balloons point at each row `listed` has, by its item.
fn Drawing::ballooned(
  self : Drawing,
  table : SheetTable,
  listed : @bom.Bom,
  tree : @bom.Tree,
) -> Map[String, Int32] raise DrawingError {
  let counts : Map[String, Int32] = Map([])
  for b in self.balloons() {
    guard self.list_of(b) is Ok(list) && list.id == table.id else { continue }
    if table.table.filter.ballooned is Some(OnSheet) &&
      !(self.view(b.view) is Some(v) && v.sheet == table.sheet) {
      continue
    }
    if listed.item_of(tree, b.edge.path) is Ok(item) {
      counts[item] = counts.get(item).unwrap_or(0) + 1
    }
  }
  counts
}

///|
/// The balloon showing `item`, from its view's centre, its leader ending at `tip`; and why its
/// number or its leader is left out.
fn Balloon::items(
  self : Balloon,
  item : String,
  tip : Vec2?,
  width : Double,
  ends : EndStyle,
  lettering : Lettering,
) -> (Array[Item], String?) raise DrawingError {
  let text = lettering.text(item, TEXT_MM)
  // Round the number's corners, a gap clear of them.
  let radius = fmax(BALLOON_MM, text.half.len() + GAP_MM)
  let items = [
    Item::Stroke(
      path=[Arc(center=self.at, radius~, start=0.0, sweep=TAU)],
      closed=true,
      width~,
      pattern=None,
    ),
  ]
  let mut why = None
  if tip is Some(tip) {
    match balloon_leader(tip, self.at, radius, width, ends) {
      Some(leader) => items.append(leader)
      None => why = Some("its arrow ends too near its circle to draw")
    }
  }
  items.append(text.placed(TEXT_MM, self.at, vec2(1.0, 0.0)))
  (items, why)
}

///|
/// The leader from `tip` to the rim of the circle `radius` round `centre`, along the line to the
/// centre. None when `tip` is inside the circle or nearer its rim than an arrowhead.
fn balloon_leader(
  tip : Vec2,
  centre : Vec2,
  radius : Double,
  width : Double,
  ends : EndStyle,
) -> Array[Item]? {
  if tip.dist(centre) <= radius {
    return None
  }
  guard (tip - centre).normalized() is Some(dir) else { return None }
  let rim = centre + dir.scale(radius)
  guard ends.place(tip, rim, width) is Some((marks, stop)) else { return None }
  if !(tip.dist(stop) < tip.dist(rim)) {
    return None
  }
  Some(
    [
      Stroke(path=[Line(a=stop, b=rim)], closed=false, width~, pattern=None),
      ..marks,
    ],
  )
}

///|
/// Balloon `b` on its view, from the view's centre, with the item it shows; and what it is
/// without, and why.
fn Drawing::balloon_items(
  self : Drawing,
  b : Balloon,
  view : ResolvedView,
  bodies : Bodies,
  subject : () -> Result[Subject, DrawingError],
  sheet : Sheet,
  lettering : Lettering,
) -> (Array[Item], String, String?, String?) raise DrawingError {
  let read = self.balloon_item(b, subject)
  let mut lost = None
  let found = try
    bodies.settled(() => bodies.note_end(Edge(b.edge, b.along)), near_points)
  catch {
    // Its edge is gone: the circle stays with its number.
    Invalid(why) => {
      lost = Some(why)
      None
    }
    e => raise e
  } noraise {
    p => Some(bodies.view_frame(view, vec2(0.0, 0.0)).to_paper(p))
  }
  let item = match read {
    Ok(item) => item
    Err(_) => ""
  }
  let (items, why) = b.items(
    item,
    if b.tip is Some(tip) {
      Some(tip)
    } else {
      found
    },
    view.line_group.narrow(),
    self.sheet_ends(sheet.id),
    lettering,
  )
  let why = match read {
    Err(why) => Some(why)
    Ok(_) if lost is Some(_) => lost
    Ok(_) => why
  }
  (items, item, why, lost)
}

///|
/// The drawing with a balloon at `at` on the sheet that moves with view `view` and points at the
/// picked edge of a placed part, and its id. It reads the parts list `list`, else its sheet's only
/// one, else the drawing's.
pub fn Drawing::add_balloon(
  self : Drawing,
  view : UInt64,
  pick : Picked,
  at : Vec2,
  ids : IdSource,
  list? : UInt64,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.view(view) is Some(_) else {
    raise Invalid("the drawing has no view \{encode_id(view)}")
  }
  guard pick.note_end() is ("edge", edge) else {
    raise Invalid("a balloon points at an edge of a part")
  }
  let id = self.new_id(ids)
  let place = at - self.view_centre(view)
  let record : Map[String, Json] = Map([
    ("id", id_json(id)),
    ("view", id_json(view)),
    ("edge", edge),
    ("at", [number(place.x), number(place.y)]),
  ])
  if list is Some(list) {
    record["parts_list"] = id_json(list)
  }
  let next = self.with_fields([
    (
      "balloons",
      sorted_records([..self.stored("balloons"), Json::object(record)]),
    ),
  ])
  (next, id)
}

///|
/// The drawing with balloon `id` at `at` on the sheet.
pub fn Drawing::move_balloon(
  self : Drawing,
  id : UInt64,
  at : Vec2,
) -> Drawing raise DrawingError {
  let items = self.stored("balloons")
  guard items.search_by(item => stored_id(item) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the drawing has no balloon \{encode_id(id)}")
  }
  let fields = fields.copy()
  let place = at - self.view_centre(as_id(needed(fields, "view")))
  fields["at"] = [number(place.x), number(place.y)]
  items[i] = Json::object(fields)
  self.with_fields([("balloons", Json::array(items))])
}

///|
/// The drawing with other settings of balloon `id`; what isn't given stays.
/// `list`: the parts list it reads, `Some(None)` for its sheet's only one, else the drawing's.
/// `along`: where its arrow ends along its edge, 0 to 1, `Some(None)` for the middle.
/// `tip`: where its arrow ends on the sheet instead, `Some(None)` for its edge again.
pub fn Drawing::change_balloon(
  self : Drawing,
  id : UInt64,
  list? : UInt64?,
  along? : Double?,
  tip? : Vec2?,
) -> Drawing raise DrawingError {
  let items = self.stored("balloons")
  guard items.search_by(item => stored_id(item) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the drawing has no balloon \{encode_id(id)}")
  }
  let fields = fields.copy()
  if list is Some(list) {
    put(fields, "parts_list", list.map(id_json))
  }
  if along is Some(along) {
    require(
      along is None || (along is Some(t) && finite(t)),
      "a balloon's arrow ends 0 to 1 along its edge",
    )
    put(fields, "along", along.map(number))
  }
  if tip is Some(tip) {
    let centre = self.view_centre(as_id(needed(fields, "view")))
    require(
      tip is None || (tip is Some(p) && p.is_finite()),
      "a balloon's arrow ends at a place on the sheet",
    )
    put(
      fields,
      "tip",
      tip.map(tip => {
        let place = tip - centre
        Json::array([number(place.x), number(place.y)])
      }),
    )
  }
  items[i] = Json::object(fields)
  self.with_fields([("balloons", Json::array(items))])
}

///|
/// The drawing without balloon `id`.
pub fn Drawing::remove_balloon(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let items = self.stored("balloons")
  let kept = items.filter(item => stored_id(item) != Some(id))
  require(
    kept.length() < items.length(),
    "the drawing has no balloon \{encode_id(id)}",
  )
  self.with_fields([("balloons", Json::array(kept))])
}
