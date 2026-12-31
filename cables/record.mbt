// A design's saved cable routes: anchors in order on parts, each kept as its part sees it. Ported
// from `crates/doc/src/routes.rs`. An anchor keeps the exact occurrences it is under and the
// component it was made on, so a part that was deleted, moved elsewhere or replaced leaves it
// broken; a route is never shortened or put on another copy without a word.

///|
/// The most anchors a route has.
pub const MAX_ANCHORS : Int32 = 64

///|
/// One anchor, a point on a part. Its points and directions are in the part's own frame.
#derive(Eq, @debug.Debug)
pub(all) struct RouteAnchor {
  /// The occurrences down to the part; none for a point of the design itself.
  path : Array[UInt64]
  /// The component that the last one places.
  component : UInt64
  point : @values.Vec3
  /// The bend radius that this corner allows.
  radius : Double?
  /// Whether the cable goes round the corner at its radius instead of through it.
  round : Bool
  /// Which way the cable runs here, of length 1. Only a route with lengths uses it.
  direction : @values.Vec3?
  /// Whether the cable slides through instead of being tied. Only a route with lengths uses it.
  slides : Bool
  /// Where a flat cable's face looks, of length 1.
  normal : @values.Vec3?
  sources : Array[RouteSource]
}

///|
/// The file of a linked part as it was when an anchor was put on it.
#derive(Eq, @debug.Debug)
pub(all) struct RouteSource {
  /// The linked component.
  link : UInt64
  fingerprint : String?
  configuration : Json?
  configuration_identity : Json?
  /// The digits of the bodies that were read.
  records_sha256 : String?
  /// A STEP file is kept as it is: its fingerprint tells everything.
  payload_is_file : Bool
}

///|
/// Whether it can be told that nothing changed.
pub fn RouteSource::is_known(self : RouteSource) -> Bool {
  self.fingerprint is Some(f) &&
  f != "" &&
  (self.records_sha256 is Some(_) || self.payload_is_file)
}

///|
/// A flat cable's size: `width` across its face.
#derive(Eq, @debug.Debug)
pub(all) struct Ribbon {
  width : Double
  thickness : Double
}

///|
/// How the user took the cable to be installed: its shape where the parts were then.
#derive(Eq, @debug.Debug)
pub(all) struct Accepted {
  /// Each span's length and points.
  spans : Array[(Double, Array[@values.Vec3])]
  anchors : Array[@values.Vec3]
  directions : Array[@values.Vec3?]
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct CableRoute {
  id : UInt64
  name : String
  anchors : Array[RouteAnchor]
  /// The cable's outside diameter.
  od : Double?
  /// The cable's length from each anchor to the next. Without them the route is only a way.
  lengths : Array[Double]?
  /// The size of a flat cable; a round one has none.
  ribbon : Ribbon?
  accepted : Accepted?
}

///|
/// The accepted shape for a solve to start from, `None` when its points make no line.
pub fn Accepted::seed(self : Accepted) -> Shape? {
  let spans = []
  for s in self.spans {
    guard SpanShape::through(s.0, s.1) is Some(span) else { return None }
    spans.push(span)
  }
  Some(Shape::of_spans(spans))
}

///|
/// The length of the cable that was accepted.
pub fn Accepted::length(self : Accepted) -> Double {
  self.spans.fold(init=0.0, (sum, s) => sum + s.0)
}

///|
fn[T] refuse(why : String) -> T raise @design.DesignError {
  raise @design.DesignError::Invalid(why)
}

///|
fn[T] damaged(what : String) -> T raise @design.DesignError {
  refuse("damaged design: \{what} of a cable route")
}

///|
fn point_json(p : @values.Vec3) -> Json {
  [p.x, p.y, p.z]
}

///|
fn id_json(id : UInt64) -> Json {
  Json::number(id.to_double())
}

///|
/// A whole number that a file holds exactly.
fn whole(json : Json?) -> UInt64? {
  if json is Some(Number(v, ..)) &&
    v >= 0.0 &&
    v <= 9007199254740991.0 &&
    v.trunc() == v {
    Some(v.to_uint64())
  } else {
    None
  }
}

///|
/// The fields of a stored object, each read as what it has to be.
priv struct Reading {
  fields : Map[String, Json]
}

///|
fn Reading::of(json : Json, what : String) -> Reading raise @design.DesignError {
  match json {
    Object(fields) => { fields, }
    _ => damaged(what)
  }
}

///|
fn Reading::at(self : Reading, key : String) -> Json? {
  match self.fields.get(key) {
    None | Some(Null) => None
    found => found
  }
}

///|
fn Reading::number(
  self : Reading,
  key : String,
) -> Double? raise @design.DesignError {
  match self.at(key) {
    None => None
    Some(Number(v, ..)) => Some(v)
    Some(_) => damaged("`\{key}`")
  }
}

///|
fn Reading::flag(
  self : Reading,
  key : String,
) -> Bool raise @design.DesignError {
  match self.at(key) {
    None | Some(False) => false
    Some(True) => true
    Some(_) => damaged("`\{key}`")
  }
}

///|
fn Reading::text(
  self : Reading,
  key : String,
) -> String? raise @design.DesignError {
  match self.at(key) {
    None => None
    Some(String(s)) => Some(s)
    Some(_) => damaged("`\{key}`")
  }
}

///|
fn Reading::list(
  self : Reading,
  key : String,
) -> Array[Json] raise @design.DesignError {
  match self.at(key) {
    None => []
    Some(Array(list)) => list
    Some(_) => damaged("`\{key}`")
  }
}

///|
fn Reading::id(
  self : Reading,
  key : String,
) -> UInt64 raise @design.DesignError {
  match whole(self.at(key)) {
    Some(id) => id
    None => damaged("`\{key}`")
  }
}

///|
fn vector(json : Json, what : String) -> @values.Vec3 raise @design.DesignError {
  match json {
    [Number(x, ..), Number(y, ..), Number(z, ..)] => @values.vec3(x, y, z)
    _ => damaged(what)
  }
}

///|
fn Reading::vector(
  self : Reading,
  key : String,
) -> @values.Vec3? raise @design.DesignError {
  match self.at(key) {
    None => None
    Some(json) => Some(vector(json, "`\{key}`"))
  }
}

///|
fn RouteSource::of(json : Json) -> RouteSource raise @design.DesignError {
  let r = Reading::of(json, "a source")
  {
    link: r.id("link"),
    fingerprint: r.text("fingerprint"),
    configuration: r.at("configuration"),
    configuration_identity: r.at("configuration_identity"),
    records_sha256: r.text("records_sha256"),
    payload_is_file: r.flag("payload_is_file"),
  }
}

///|
fn RouteSource::json(self : RouteSource) -> Json {
  let out : Map[String, Json] = Map([
    ("link", id_json(self.link)),
    ("fingerprint", self.fingerprint.map_or(Json::null(), Json::string)),
  ])
  if self.configuration is Some(v) {
    out["configuration"] = v
  }
  if self.configuration_identity is Some(v) {
    out["configuration_identity"] = v
  }
  if self.records_sha256 is Some(v) {
    out["records_sha256"] = Json::string(v)
  }
  if self.payload_is_file {
    out["payload_is_file"] = Json::boolean(true)
  }
  Json::object(out)
}

///|
fn RouteAnchor::of(json : Json) -> RouteAnchor raise @design.DesignError {
  let r = Reading::of(json, "an anchor")
  {
    path: r
    .list("occurrence")
    .map(id => {
      match whole(Some(id)) {
        Some(id) => id
        None => damaged("`occurrence`")
      }
    }),
    component: r.id("component"),
    point: vector(r.at("point").unwrap_or(Json::null()), "`point`"),
    radius: r.number("radius"),
    round: r.flag("round"),
    direction: r.vector("direction"),
    slides: r.flag("slides"),
    normal: r.vector("normal"),
    sources: r.list("sources").map(RouteSource::of),
  }
}

///|
fn RouteAnchor::json(self : RouteAnchor) -> Json {
  let out : Map[String, Json] = Map([
    ("occurrence", Json::array(self.path.map(id_json))),
    ("component", id_json(self.component)),
    ("point", point_json(self.point)),
  ])
  if self.radius is Some(r) {
    out["radius"] = Json::number(r)
  }
  if self.round {
    out["round"] = Json::boolean(true)
  }
  if self.direction is Some(d) {
    out["direction"] = point_json(d)
  }
  if self.slides {
    out["slides"] = Json::boolean(true)
  }
  if self.normal is Some(n) {
    out["normal"] = point_json(n)
  }
  if !self.sources.is_empty() {
    out["sources"] = Json::array(self.sources.map(s => s.json()))
  }
  Json::object(out)
}

///|
fn numbers(
  list : Array[Json],
  what : String,
) -> Array[Double] raise @design.DesignError {
  list.map(v => {
    guard v is Number(v, ..) else { damaged(what) }
    v
  })
}

///|
/// The most points of a span of an accepted shape.
const MOST_POINTS : Int32 = 100000

///|
fn Accepted::of(json : Json) -> Accepted raise @design.DesignError {
  let r = Reading::of(json, "`accepted`")
  {
    spans: r
    .list("spans")
    .map(s => {
      let s = Reading::of(s, "`accepted`")
      let points = s.list("points")
      guard s.number("length_mm") is Some(length) &&
        points.length() <= MOST_POINTS else {
        damaged("`accepted`")
      }
      (length, points.map(p => vector(p, "`accepted`")))
    }),
    anchors: r.list("anchors").map(p => vector(p, "`accepted`")),
    directions: r
    .list("directions")
    .map(d => if d is Null { None } else { Some(vector(d, "`accepted`")) }),
  }
}

///|
fn Accepted::json(self : Accepted) -> Json {
  let out : Map[String, Json] = Map([
    (
      "spans",
      Json::array(
        self.spans.map(s => {
          Json::object(
            Map([
              ("length_mm", Json::number(s.0)),
              ("points", Json::array(s.1.map(point_json))),
            ]),
          )
        }),
      ),
    ),
    ("anchors", Json::array(self.anchors.map(point_json))),
  ])
  if !self.directions.is_empty() {
    out["directions"] = Json::array(
      self.directions.map(d => d.map_or(Json::null(), point_json)),
    )
  }
  Json::object(out)
}

///|
/// Read a route as the design stores it.
pub fn CableRoute::of(json : Json) -> CableRoute raise @design.DesignError {
  let r = Reading::of(json, "the record")
  let ribbon = match r.at("section") {
    None => None
    Some(section) => {
      let s = Reading::of(section, "`section`")
      guard s.text("kind") is Some("ribbon") &&
        s.number("width") is Some(width) &&
        s.number("thickness") is Some(thickness) else {
        damaged("`section`")
      }
      Some(Ribbon::{ width, thickness, })
    }
  }
  {
    id: r.id("id"),
    name: r.text("name").unwrap_or(""),
    anchors: r.list("anchors").map(RouteAnchor::of),
    od: r.number("od"),
    lengths: match r.at("lengths") {
      None => None
      Some(_) => Some(numbers(r.list("lengths"), "`lengths`"))
    },
    ribbon,
    accepted: match r.at("accepted") {
      None => None
      Some(json) => Some(Accepted::of(json))
    },
  }
}

///|
/// The fields as the design stores them; those of `old` that this port doesn't know stay.
pub fn CableRoute::json(
  self : CableRoute,
  old~ : Map[String, Json] = Map([]),
) -> Map[String, Json] {
  let out : Map[String, Json] = Map([
    ("id", id_json(self.id)),
    ("name", Json::string(self.name)),
    ("anchors", Json::array(self.anchors.map(a => a.json()))),
  ])
  if self.od is Some(od) {
    out["od"] = Json::number(od)
  }
  if self.lengths is Some(lengths) {
    out["lengths"] = Json::array(lengths.map(l => Json::number(l)))
  }
  if self.ribbon is Some(r) {
    out["section"] = Json::object(
      Map([
        ("kind", Json::string("ribbon")),
        ("width", Json::number(r.width)),
        ("thickness", Json::number(r.thickness)),
      ]),
    )
  }
  if self.accepted is Some(a) {
    out["accepted"] = a.json()
  }
  let known = ["id", "name", "anchors", "od", "lengths", "section", "accepted"]
  for key, value in old {
    if !known.contains(key) {
      out[key] = value
    }
  }
  out
}

///|
/// The design's cable routes.
pub fn cable_routes(
  design : @design.Design,
) -> Array[CableRoute] raise @design.DesignError {
  design.cable_routes().map(CableRoute::of)
}
