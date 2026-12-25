// Ported from crates/engine/src/cmd/drawing_symbol.rs and crates/doc/src/drawing/symbol.rs: a
// drawing's own symbols, and where they are placed, made and changed.

///|
/// The most symbols and the most placements of a drawing.
const MAX_SYMBOLS : Int32 = 1000

///|
/// A symbol of the drawing's own: a shape made once to be placed many times.
pub struct OwnSymbol {
  id : UInt64
  name : String
  pieces : Array[SymbolPiece]
  /// What each placement is asked for, by name.
  prompts : Array[String]
}

///|
/// A symbol in its place: from the corner of its sheet, or from the middle of its view.
pub struct SymbolPlace {
  id : UInt64
  symbol : UInt64
  sheet : UInt64
  view : UInt64?
  at : Vec2
  scale : Double
  /// In radians, counterclockwise.
  angle : Double
  answers : Map[String, String]
}

///|
fn Symbol::prompts(self : Symbol) -> Array[String] {
  let out = []
  for piece in self.pieces {
    if piece is Lettered(_, content, _, _) {
      for part in content {
        if part is Field(Prompt, key) && !out.contains(key) {
          out.push(key)
        }
      }
    }
  }
  out.sort_by((a, b) => a.lexical_compare(b))
  out
}

///|
/// The drawing's symbols, by id.
pub fn Drawing::symbols(self : Drawing) -> Array[OwnSymbol] raise DrawingError {
  let out = []
  for json in self.stored("symbols") {
    guard stored_id(json) is Some(id) else { damaged("a symbol") }
    let one = read_symbol(json)
    out.push({ id, name: one.name, pieces: one.pieces, prompts: one.prompts(), })
  }
  out.sort_by((a, b) => a.id.compare(b.id))
  out
}

///|
/// Where the drawing's symbols are, by id.
pub fn Drawing::symbol_places(
  self : Drawing,
) -> Array[SymbolPlace] raise DrawingError {
  let out = self
    .stored("placed_symbols")
    .map(json => {
      let one = read_placed_symbol(json)
      let (sheet, view) = match one.on {
        Sheet(sheet) => (sheet, None)
        View(view) =>
          match self.view(view) {
            Some(on) => (on.sheet, Some(view))
            None => raise Invalid("its view doesn't exist")
          }
      }
      {
        id: one.id,
        symbol: one.symbol,
        sheet,
        view,
        at: one.at,
        scale: one.scale,
        angle: one.angle,
        answers: one.answers,
      }
    })
  out.sort_by((a, b) => a.id.compare(b.id))
  out
}

///|
/// The drawing with a symbol of these pieces, and its id.
pub fn Drawing::define_symbol(
  self : Drawing,
  name : String,
  pieces : Array[SymbolPiece],
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let id = self.new_id(ids)
  let next = self.with_symbols(
    [..self.stored("symbols"), symbol_json(id, name, pieces)],
  )
  (next, id)
}

///|
/// The drawing with another name or all other pieces of symbol `id`. Every placement shows them.
pub fn Drawing::set_symbol(
  self : Drawing,
  id : UInt64,
  name? : String,
  pieces? : Array[SymbolPiece],
) -> Drawing raise DrawingError {
  let items = self.stored("symbols")
  guard items.search_by(s => stored_id(s) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the drawing has no symbol \{encode_id(id)}")
  }
  let fields = fields.copy()
  if name is Some(name) {
    fields["name"] = Json::string(name)
  }
  if pieces is Some(pieces) {
    fields["pieces"] = Json::array(pieces.map(p => p.to_json()))
  }
  items[i] = Json::object(fields)
  self.with_symbols(items)
}

///|
/// The drawing without symbol `id`, and without its placements where `placements` says so. A placed
/// one is refused otherwise.
pub fn Drawing::remove_symbol(
  self : Drawing,
  id : UInt64,
  placements~ : Bool = false,
) -> Drawing raise DrawingError {
  let items = self.stored("symbols")
  guard items.search_by(s => stored_id(s) == Some(id)) is Some(i) else {
    raise Invalid("the drawing has no symbol \{encode_id(id)}")
  }
  let placed = self.symbol_places().filter(p => p.symbol == id).map(p => p.id)
  if !placed.is_empty() && !placements {
    let named = placed.map(encode_id).join(", ")
    raise Invalid("it is placed as \{named}: delete them too, or first")
  }
  ignore(items.remove(i))
  self.with_fields([
    ("symbols", Json::array(items)),
    (
      "placed_symbols",
      Json::array(
        self
        .stored("placed_symbols")
        .filter(p => !(stored_id(p) is Some(id) && placed.contains(id))),
      ),
    ),
  ])
}

///|
fn Drawing::with_symbols(
  self : Drawing,
  items : Array[Json],
) -> Drawing raise DrawingError {
  require(items.length() <= MAX_SYMBOLS, "more than \{MAX_SYMBOLS} symbols")
  let names = []
  for json in items {
    let one = read_symbol(json)
    require(!names.contains(one.name), "two symbols have one name")
    names.push(one.name)
  }
  let next = self.with_fields([("symbols", sorted_records(items))])
  // A prompt that a placement answers can't go.
  next.check_symbol_places()
  next
}

///|
/// The drawing with symbol `symbol` on sheet or view `owner`, its insertion point at `at` on the
/// sheet, and the placement's id. `pick` is what it points at in the view. The angle is in radians.
pub fn Drawing::place_symbol(
  self : Drawing,
  symbol : UInt64,
  owner : UInt64,
  at : Vec2,
  ids : IdSource,
  scale~ : Double = 1.0,
  angle~ : Double = 0.0,
  answers~ : Map[String, String] = Map([]),
  pick? : (Picked, Bodies),
) -> (Drawing, UInt64) raise DrawingError {
  let (anchor, place) : (Json, Vec2) = if self.sheet(owner) is Some(_) {
    require(
      pick is None,
      "a symbol that points at a part is placed on its view",
    )
    ({ "sheet": id_json(owner) }, at)
  } else if self.view(owner) is Some(_) {
    let view = id_json(owner)
    let anchor : Json = match pick {
      None => { "view": view }
      Some((pick, _)) =>
        match pick.note_end() {
          ("corner", point) => { "corner": { "view": view, "point": point } }
          (_, edge) => { "edge": { "view": view, "edge": edge } }
        }
    }
    (anchor, at - self.view_centre(owner))
  } else {
    raise Invalid("the open drawing has no such sheet or view")
  }
  let id = self.new_id(ids)
  let record : Map[String, Json] = Map([
    ("id", id_json(id)),
    ("symbol", id_json(symbol)),
    ("anchor", anchor),
    ("at", [number(place.x), number(place.y)]),
    ("scale", number(scale)),
    ("angle", number(angle)),
  ])
  if !answers.is_empty() {
    record["answers"] = answers_json(answers)
  }
  let record = Json::object(record)
  if pick is Some((_, bodies)) && read_placed_symbol(record).end is Some(end) {
    let own = self.source_bodies(self.resolve(owner), () => Ok(bodies))
    ignore(own.settled(() => own.note_end(end), near_points))
  }
  let next = self.with_places([..self.stored("placed_symbols"), record])
  (next, id)
}

///|
/// The drawing with placement `id` changed: its insertion point on the sheet, its scale, its angle
/// in radians, or all its answers.
pub fn Drawing::set_symbol_place(
  self : Drawing,
  id : UInt64,
  at? : Vec2,
  scale? : Double,
  angle? : Double,
  answers? : Map[String, String],
) -> Drawing raise DrawingError {
  let items = self.stored("placed_symbols")
  guard items.search_by(p => stored_id(p) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the drawing has no placed symbol \{encode_id(id)}")
  }
  let one = read_placed_symbol(items[i])
  let fields = fields.copy()
  if at is Some(at) {
    let place = match one.on {
      Sheet(_) => at
      View(view) => at - self.view_centre(view)
    }
    fields["at"] = [number(place.x), number(place.y)]
  }
  if scale is Some(scale) {
    fields["scale"] = number(scale)
  }
  if angle is Some(angle) {
    fields["angle"] = number(angle)
  }
  if answers is Some(answers) {
    if answers.is_empty() {
      fields.remove("answers")
    } else {
      fields["answers"] = answers_json(answers)
    }
  }
  items[i] = Json::object(fields)
  self.with_places(items)
}

///|
/// The drawing without placement `id`. Its symbol stays.
pub fn Drawing::remove_symbol_place(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let items = self.stored("placed_symbols")
  guard items.search_by(p => stored_id(p) == Some(id)) is Some(i) else {
    raise Invalid("the drawing has no placed symbol \{encode_id(id)}")
  }
  ignore(items.remove(i))
  self.with_fields([("placed_symbols", Json::array(items))])
}

///|
fn Drawing::with_places(
  self : Drawing,
  items : Array[Json],
) -> Drawing raise DrawingError {
  require(
    items.length() <= MAX_SYMBOLS,
    "more than \{MAX_SYMBOLS} placed symbols",
  )
  let next = self.with_fields([("placed_symbols", sorted_records(items))])
  next.check_symbol_places()
  next
}

///|
/// The rules of the placements beyond each one's own numbers.
fn Drawing::check_symbol_places(self : Drawing) -> Unit raise DrawingError {
  let symbols = self.symbols()
  for json in self.stored("placed_symbols") {
    let one = read_placed_symbol(json)
    guard symbols.iter().find_first(s => s.id == one.symbol) is Some(symbol) else {
      raise Invalid("the drawing has no symbol \{encode_id(one.symbol)}")
    }
    require(
      one.angle.abs() <= 1.0e9,
      "its angle is at most 1000000000 radians each way",
    )
    for key, answer in one.answers {
      require(
        symbol.prompts.contains(key),
        "it answers `\{key}`, which symbol `\{symbol.name}` doesn't prompt for",
      )
      require(
        @utf8.encode(answer).length() <= MAX_CELL_BYTES &&
        !answer.iter().any(c => is_control(c)),
        "its answer to `\{key}`: a label is one line of at most 4096 bytes",
      )
    }
  }
}

///|
fn answers_json(answers : Map[String, String]) -> Json {
  let keys = answers.keys().to_array()
  keys.sort_by((a, b) => a.lexical_compare(b))
  Json::object(Map(keys.map(key => (key, Json::string(answers[key])))))
}

///|
fn symbol_json(id : UInt64, name : String, pieces : Array[SymbolPiece]) -> Json {
  {
    "id": id_json(id),
    "name": Json::string(name),
    "pieces": Json::array(pieces.map(p => p.to_json())),
  }
}

///|
fn SymbolPiece::to_json(self : SymbolPiece) -> Json {
  let path = (path : Array[Seg2]) => Json::array(path.map(piece_json))
  match self {
    Drawn(segs, closed, line) => {
      let line = match line {
        Wide => "visible"
        Dashed => "hidden"
        Centre => "centre"
        Thin => "thin"
      }
      let stroke : Map[String, Json] = Map([
        ("path", path(segs)),
        ("line", Json::string(line)),
      ])
      stroke["closed"] = Json::boolean(closed)
      { "stroke": Json::object(stroke) }
    }
    Painted(segs) => { "fill": { "path": path(segs) } }
    Lettered(at, content, cap, align) => {
      let text : Map[String, Json] = Map([
        ("at", [number(at.x), number(at.y)]),
        ("content", Json::array(content.map(part => part.to_json()))),
      ])
      if cap != TEXT_MM {
        text["cap_mm"] = number(cap)
      }
      match align {
        Left => text["align"] = "left"
        Center => text["align"] = "centre"
        Right => text["align"] = "right"
      }
      { "text": Json::object(text) }
    }
  }
}

///|
fn CellPart::to_json(self : CellPart) -> Json {
  match self {
    Words(words) => { "text": Json::string(words) }
    Field(source, key) => {
      let source = match source {
        Component => "component"
        Drawing => "drawing"
        Sheet => "sheet"
        Revision => "revision"
        Prompt => "prompt"
        Row => "row"
      }
      {
        "field": {
          "source": Json::string(source),
          "key": Json::string(key),
          "format": { "unit": Json::null(), "decimals": Json::null() },
        },
      }
    }
  }
}
