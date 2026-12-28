// The records inside a weld's settings.

///|
pub type Point = @values.Vec3

///|
/// The groups a weld's picks are in. `backing` is the face of a backing strip, `start` the face
/// at the end its lengths are counted from.
pub let pick_groups : ReadOnlyArray[String] = [
  "line", "groove", "point", "hole", "ring", "area", "backing", "start",
]

///|
/// Most picks of one weld, and its most corners set on their own.
pub const MOST_PICKS = 256

///|
/// The longest name of a face or edge, in bytes.
const LONGEST_NAME = 1048576

///|
/// The longest id or system name of a point from another program, in bytes.
const LONGEST_SOURCE = 256

///|
/// A fixed point, or an edge or face of a part by its place in the body, with a point on it.
#derive(Eq, Debug)
pub(all) struct Pick {
  point : Point?
  edge : Point?
  face : Point?
  body : String?
  index : UInt64?
  /// The lasting name of the face or edge, which finds it again after its part changes.
  name : String?
  /// Where a place sits on a flat face, by two of the face's edges.
  from_edges : FromEdges?
  /// What a spot is called in the system it came from.
  source : Source?
}

///|
/// Distances in from two straight edges of a flat face, each square to it.
#derive(Eq, Debug)
pub(all) struct FromEdges {
  edges : (String, String)
  inward : (Double, Double)
}

///|
/// A spot's id in the system it came from.
#derive(Eq, Compare, Debug)
pub(all) struct Source {
  /// `Some` after `None`, as the original sorts them: by the id first.
  id : String
  system : String?
}

///|
pub impl Hash for Source with fn hash_combine(self, hasher) {
  hasher.combine(self.id)
  hasher.combine(self.system)
}

///|
pub fn Source::shown(self : Source) -> String {
  match self.system {
    Some(system) => "`\{self.id}` of `\{system}`"
    None => "`\{self.id}`"
  }
}

///|
fn Source::read(value : Json) -> Source raise Refused {
  let f = Fields::of(value, ["id", "system"], "PickSource")
  { id: f.needed("id", text), system: f.maybe("system", text), }
}

///|
fn Source::to_json(self : Source) -> Json {
  let o : Map[String, Json] = { "id": Json::string(self.id) }
  put(o, "system", self.system, v => Json::string(v))
  Json::object(o)
}

///|
fn Source::check(self : Source) -> Unit raise Refused {
  let fits = (t : String) => {
    t != "" &&
    bytes(t) <= LONGEST_SOURCE &&
    trimmed(t) == t &&
    !t.iter().any(control)
  }
  if !fits(self.id) || (self.system is Some(system) && !fits(system)) {
    refuse(
      "a point's source id and system are 1 to \{LONGEST_SOURCE} bytes of text, with no control characters or spaces around them",
    )
  }
}

///|
fn FromEdges::read(value : Json) -> FromEdges raise Refused {
  let f = Fields::of(value, ["edges", "inward"], "FromEdges")
  let edges = f.needed("edges", v => row(v, 2, text))
  { edges: (edges[0], edges[1]), inward: f.needed("inward", pair), }
}

///|
fn FromEdges::to_json(self : FromEdges) -> Json {
  {
    "edges": [Json::string(self.edges.0), Json::string(self.edges.1)],
    "inward": of_pair(self.inward),
  }
}

///|
pub fn Pick::read(value : Json) -> Pick raise Refused {
  let f = Fields::of(
    value,
    ["point", "edge", "face", "body", "index", "name", "from_edges", "source"],
    "WeldPick",
  )
  {
    point: f.maybe("point", point),
    edge: f.maybe("edge", point),
    face: f.maybe("face", point),
    body: f.maybe("body", text),
    index: f.maybe("index", index),
    name: f.maybe("name", text),
    from_edges: f.maybe("from_edges", FromEdges::read),
    source: f.maybe("source", Source::read),
  }
}

///|
pub fn Pick::to_json(self : Pick) -> Json {
  let o : Map[String, Json] = Map([])
  put(o, "point", self.point, of_point)
  put(o, "edge", self.edge, of_point)
  put(o, "face", self.face, of_point)
  put(o, "body", self.body, v => Json::string(v))
  put(o, "index", self.index, of_id)
  put(o, "name", self.name, v => Json::string(v))
  put(o, "from_edges", self.from_edges, v => v.to_json())
  put(o, "source", self.source, v => v.to_json())
  Json::object(o)
}

///|
pub fn Pick::check(self : Pick) -> Unit raise Refused {
  let far = (v : Double) => !finite(v) || v.abs() >= 1.0e9
  let points = [self.point, self.edge, self.face].filter_map(p => p)
  if points.length() > 1 || points.any(p => far(p.x) || far(p.y) || far(p.z)) {
    refuse("a pick accepts at most one finite point, edge or face coordinate")
  }
  let bad_name = (n : String) => n == "" || bytes(n) > LONGEST_NAME
  if self.name is Some(name) && bad_name(name) {
    refuse("a pick's name must be 1 byte to 1 MiB long")
  }
  if self.from_edges is Some(from) &&
    (
      bad_name(from.edges.0) ||
      bad_name(from.edges.1) ||
      far(from.inward.0) ||
      far(from.inward.1) ||
      self.face is None
    ) {
    refuse(
      "a place's edges need names 1 byte to 1 MiB long, finite distances and a face point",
    )
  }
  if self.source is Some(source) {
    source.check()
    if self.point is None {
      refuse("a source id belongs to a fixed point")
    }
  }
  if self.point is Some(_) {
    if self.body is Some(_) || self.index is Some(_) || self.name is Some(_) {
      refuse("a fixed point has no body, index or name")
    }
  } else if !(self.body is Some(body) &&
    trimmed(body) != "" &&
    bytes(body) <= 1024) ||
    !(self.index is Some(index) && index <= 1000000) {
    refuse("an edge or face pick needs body and index")
  }
}

///|
fn read_picks(value : Json) -> Map[String, Array[Pick]] raise Refused {
  table(value, group => list(group, Pick::read))
}

///|
fn of_picks(picks : Map[String, Array[Pick]]) -> Json {
  let o : Map[String, Json] = Map([])
  for group, items in picks {
    o[group] = Json::array(items.map(p => p.to_json()))
  }
  Json::object(o)
}

///|
fn sizes(value : Json) -> Map[String, Double] raise Refused {
  table(value, number)
}

///|
fn of_sizes(sizes : Map[String, Double]) -> Json {
  let o : Map[String, Json] = Map([])
  for name, v in sizes {
    o[name] = of_number(v)
  }
  Json::object(o)
}

///|
fn[T] of_list(
  read : (Json) -> T raise Refused,
) -> (Json) -> Array[T] raise Refused {
  value => list(value, read)
}

///|
fn[T] to_list(write : (T) -> Json) -> (Array[T]) -> Json {
  items => Json::array(items.map(write))
}

///|
fn colour(value : Json) -> (Byte, Byte, Byte) raise Refused {
  let c = row(value, 3, byte)
  (c[0], c[1], c[2])
}

///|
fn of_colour(c : (Byte, Byte, Byte)) -> Json {
  Json::array([c.0, c.1, c.2].map(b => of_count(b.to_uint())))
}

///|
fn places(value : Json) -> (UInt64, UInt64) raise Refused {
  let p = row(value, 2, index)
  (p[0], p[1])
}

///|
fn of_places(p : (UInt64, UInt64)) -> Json {
  Json::array([of_id(p.0), of_id(p.1)])
}

///|
/// How the corners of a path are turned: run on to a sharp mitre, bent round the inside, or
/// turned about the corner.
pub let corner_ways : ReadOnlyArray[String] = ["mitred", "rounded", "wrapped"]

///|
/// One corner turned another way than the rest.
#derive(Eq, Debug)
pub(all) struct CornerAt {
  at : Point
  corners : String
}

///|
fn CornerAt::read(value : Json) -> CornerAt raise Refused {
  // Fields it doesn't know are left aside here.
  guard value is Object(of) else { mismatch(value, "struct CornerAt") }
  let f : Fields = { of, }
  { at: f.needed("at", point), corners: f.needed("corners", text), }
}

///|
fn CornerAt::to_json(self : CornerAt) -> Json {
  { "at": of_point(self.at), "corners": Json::string(self.corners) }
}

///|
/// The lengths of an intermittent weld, their pitch from middle to middle.
#derive(Eq, Debug)
pub(all) struct Spans {
  count : UInt32
  length_mm : Double
  pitch_mm : Double
}

///|
fn Spans::read(value : Json) -> Spans raise Refused {
  let f = Fields::of(value, ["count", "length_mm", "pitch_mm"], "WeldSpans")
  {
    count: f.needed("count", count),
    length_mm: f.needed("length_mm", number),
    pitch_mm: f.needed("pitch_mm", number),
  }
}

///|
fn Spans::to_json(self : Spans) -> Json {
  {
    "count": of_count(self.count),
    "length_mm": of_number(self.length_mm),
    "pitch_mm": of_number(self.pitch_mm),
  }
}

///|
fn Spans::check(self : Spans) -> Unit raise Refused {
  let fits = (v : Double) => finite(v) && v > 0.0
  if !(self.count is (1..<=10000)) ||
    !fits(self.length_mm) ||
    !fits(self.pitch_mm) {
    refuse("spans need count 1..=10000 and positive finite length and pitch")
  }
}

///|
/// One length of an intermittent weld set on its own, by its number from the weld's start.
#derive(Eq, Debug)
pub(all) struct Section {
  number : UInt32
  other_side : Bool
  start : Double?
  length : Double?
  ends : String?
  last_end : String?
  /// Left out.
  skip : Bool
}

///|
fn Section::read(value : Json) -> Section raise Refused {
  let f = Fields::of(
    value,
    ["number", "other_side", "start", "length", "ends", "last_end", "skip"],
    "WeldSection",
  )
  {
    number: f.value("number", count, 0),
    other_side: f.value("other_side", flag, false),
    start: f.maybe("start", number),
    length: f.maybe("length", number),
    ends: f.maybe("ends", text),
    last_end: f.maybe("last_end", text),
    skip: f.value("skip", flag, false),
  }
}

///|
fn Section::to_json(self : Section) -> Json {
  let o : Map[String, Json] = { "number": of_count(self.number) }
  if self.other_side {
    o["other_side"] = true
  }
  put(o, "start", self.start, of_number)
  put(o, "length", self.length, of_number)
  put(o, "ends", self.ends, v => Json::string(v))
  put(o, "last_end", self.last_end, v => Json::string(v))
  if self.skip {
    o["skip"] = true
  }
  Json::object(o)
}

///|
/// Curves of one sketch a weld runs along, end to end, and closed contours it runs round.
#derive(Eq, Debug)
pub(all) struct Path {
  sketch : UInt64
  curves : Array[String]
  /// Each contour by the curves around it.
  contours : Array[Array[String]]
}

///|
/// Most curves of a path.
const MOST_CURVES = 1000

///|
fn Path::read(value : Json) -> Path raise Refused {
  let f = Fields::of(value, ["sketch", "curves", "contours"], "WeldPath")
  {
    sketch: f.needed("sketch", id),
    curves: f.value("curves", v => list(v, text), []),
    contours: f.value("contours", v => list(v, c => list(c, text)), []),
  }
}

///|
fn Path::to_json(self : Path) -> Json {
  let o : Map[String, Json] = { "sketch": of_id(self.sketch) }
  let names = (ids : Array[String]) => {
    Json::array(ids.map(v => Json::string(v)))
  }
  if !self.curves.is_empty() {
    o["curves"] = names(self.curves)
  }
  if !self.contours.is_empty() {
    o["contours"] = Json::array(self.contours.map(names))
  }
  Json::object(o)
}

///|
fn Path::check(self : Path) -> Unit raise Refused {
  let ids = [..self.curves, ..self.contours.flatten()]
  if ids.is_empty() ||
    ids.length() > MOST_CURVES ||
    self.contours.any(c => c.is_empty()) {
    refuse("a weld's path needs 1 to \{MOST_CURVES} sketch curves")
  }
  if ids.any(id => id == "" || bytes(id) > 256 || id.iter().any(control)) {
    refuse(
      "a weld's path names a curve by an id that is empty, too long or has control characters",
    )
  }
}

///|
/// Heat treatment, in the words of the procedure.
#derive(Eq, Debug)
pub(all) struct Treatment {
  preheat : String?
  /// Heat treatment after welding.
  pwht : String?
  low_hydrogen : Bool
}

///|
fn Treatment::read(value : Json) -> Treatment raise Refused {
  let f = Fields::of(
    value,
    ["preheat", "pwht", "low_hydrogen"],
    "WeldTreatment",
  )
  {
    preheat: f.maybe("preheat", text),
    pwht: f.maybe("pwht", text),
    low_hydrogen: f.value("low_hydrogen", flag, false),
  }
}

///|
fn Treatment::to_json(self : Treatment) -> Json {
  let o : Map[String, Json] = Map([])
  put(o, "preheat", self.preheat, v => Json::string(v))
  put(o, "pwht", self.pwht, v => Json::string(v))
  if self.low_hydrogen {
    o["low_hydrogen"] = true
  }
  Json::object(o)
}

///|
/// Testing without damage: how much of the weld each method covers, in per cent, and a note.
#derive(Eq, Debug)
pub(all) struct Ndt {
  methods : Map[String, Double]
  note : String?
}

///|
fn Ndt::read(value : Json) -> Ndt raise Refused {
  let f = Fields::of(value, ["methods", "note"], "WeldNdt")
  { methods: f.value("methods", sizes, Map([])), note: f.maybe("note", text), }
}

///|
fn Ndt::to_json(self : Ndt) -> Json {
  let o : Map[String, Json] = { "methods": of_sizes(self.methods) }
  put(o, "note", self.note, v => Json::string(v))
  Json::object(o)
}

///|
/// The other side's own weld, where the two sides differ. All else is the arrow side's.
#derive(Eq, Debug)
pub(all) struct OtherSide {
  weld_type : String
  groove : String
  penetration : String
  face : String
  size_by_leg : Bool
  size : Map[String, Double]
}

///|
fn OtherSide::read(value : Json) -> OtherSide raise Refused {
  let f = Fields::of(
    value,
    ["weld_type", "groove", "penetration", "face", "size_by_leg", "size"],
    "WeldOtherSide",
  )
  let usual = Settings::default()
  {
    weld_type: f.value("weld_type", text, usual.weld_type),
    groove: f.value("groove", text, usual.groove),
    penetration: f.value("penetration", text, usual.penetration),
    face: f.value("face", text, usual.face),
    size_by_leg: f.value("size_by_leg", flag, usual.size_by_leg),
    size: f.value("size", sizes, usual.size),
  }
}

///|
fn OtherSide::to_json(self : OtherSide) -> Json {
  {
    "weld_type": Json::string(self.weld_type),
    "groove": Json::string(self.groove),
    "penetration": Json::string(self.penetration),
    "face": Json::string(self.face),
    "size_by_leg": Json::boolean(self.size_by_leg),
    "size": of_sizes(self.size),
  }
}

///|
/// The lettering of a symbol in the 3D view.
#derive(Eq, Debug)
pub(all) enum Font {
  Proportional
  Monospace
  /// An installed font by its family's name.
  Named(String)
}

///|
/// How a weld's symbol looks in the 3D view. What is left out is as the design's default.
#derive(Eq, Debug)
pub(all) struct Look {
  colour : (Byte, Byte, Byte)?
  /// In screen points, as is the height of the letters.
  line_width : Double?
  font : Font?
  font_size : Double?
}

///|
fn Font::read(value : Json) -> Font raise Refused {
  match value {
    String("proportional") => Proportional
    String("monospace") => Monospace
    { "named": String(name), .. } => Named(name)
    String(other) =>
      refuse(
        "unknown variant `\{other}`, expected one of `proportional`, `monospace`, `named`",
      )
    _ => mismatch(value, "enum Font")
  }
}

///|
pub fn Look::read(value : Json) -> Look raise Refused {
  let f = Fields::of(
    value,
    ["colour", "line_width", "font", "font_size"],
    "Look",
  )
  {
    colour: f.maybe("colour", colour),
    line_width: f.maybe("line_width", number),
    font: f.maybe("font", Font::read),
    font_size: f.maybe("font_size", number),
  }
}

///|
pub fn Look::to_json(self : Look) -> Json {
  let o : Map[String, Json] = Map([])
  put(o, "colour", self.colour, of_colour)
  put(o, "line_width", self.line_width, of_number)
  put(o, "font", self.font, font => {
    match font {
      Proportional => "proportional"
      Monospace => "monospace"
      Named(name) => { "named": Json::string(name) }
    }
  })
  put(o, "font_size", self.font_size, of_number)
  Json::object(o)
}

///|
pub fn Look::is_default(self : Look) -> Bool {
  self is { colour: None, line_width: None, font: None, font_size: None, }
}

///|
pub fn Look::check(self : Look) -> Unit raise Refused {
  if self.font_size is Some(h) && !(h >= 4.0 && h <= 72.0) {
    refuse("a symbol's font size is 4 to 72 points")
  }
  if self.line_width is Some(d) && !(d >= 0.1 && d <= 10.0) {
    refuse("a symbol's line width is 0.1 to 10 points")
  }
  if self.font is Some(Named(name)) &&
    (trimmed(name) == "" || bytes(name) > 200 || name.iter().any(control)) {
    refuse("a symbol's font is an installed font's name, at most 200 bytes")
  }
}

///|
/// Where the user moved a symbol: the elbow from the arrow, in the joint's own frame (along it,
/// toward the leader's side, across both), and where along the joint the arrow lands, from 0 to 1.
#derive(Eq, Debug)
pub(all) struct Placement {
  offset : Point?
  along : Double?
}

///|
pub fn Placement::read(value : Json) -> Placement raise Refused {
  let f = Fields::of(value, ["offset", "along"], "Placement")
  { offset: f.maybe("offset", point), along: f.maybe("along", number), }
}

///|
pub fn Placement::to_json(self : Placement) -> Json {
  let o : Map[String, Json] = Map([])
  put(o, "offset", self.offset, of_point)
  put(o, "along", self.along, of_number)
  Json::object(o)
}

///|
pub fn Placement::is_default(self : Placement) -> Bool {
  self is { offset: None, along: None, }
}

///|
pub fn Placement::check(self : Placement) -> Unit raise Refused {
  if self.offset is Some(o) &&
    (!o.is_finite() || (o.x * o.x + o.y * o.y + o.z * o.z).sqrt() > 1.0e6) {
    refuse("a symbol's offset must be finite and at most 1000000 mm")
  }
  if self.along is Some(t) && !(t >= 0.0 && t <= 1.0) {
    refuse("a symbol's `along` is a part of the joint's length, from 0 to 1")
  }
}
