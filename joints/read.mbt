// The JSON of a design's `assembly`, read and written.

///|
/// The fields of an object still to be read: what is left over is kept as it is.
priv struct Fields {
  what : String
  left : Map[String, Json]
}

///|
fn damaged(what : String) -> JointError {
  Invalid("damaged design: \{what}")
}

///|
fn Fields::of(json : Json, what : String) -> Fields raise JointError {
  guard json is Object(map) else { raise damaged("\{what} is not whole") }
  { what, left: map.copy(), }
}

///|
/// The field `name`, `None` when it is absent or null.
fn Fields::take(self : Fields, name : String) -> Json? {
  let value = self.left.get(name)
  self.left.remove(name)
  match value {
    Some(Null) => None
    _ => value
  }
}

///|
fn Fields::need(self : Fields, name : String) -> Json raise JointError {
  guard self.take(name) is Some(value) else {
    raise damaged("\{self.what} has no `\{name}`")
  }
  value
}

///|
fn number_in(json : Json, what : String) -> Double raise JointError {
  guard json is Number(x, ..) else { raise damaged("\{what} is not a number") }
  x
}

///|
fn whole_in(json : Json, what : String) -> UInt64 raise JointError {
  match json {
    Number(_, repr=Some(text)) =>
      @string.parse_uint64(text) catch {
        _ => raise damaged("\{what} is not a whole number")
      }
    Number(x, ..) if x >= 0.0 && x <= 9007199254740991.0 && x == x.floor() =>
      x.to_uint64()
    _ => raise damaged("\{what} is not a whole number")
  }
}

///|
fn text_in(json : Json, what : String) -> String raise JointError {
  guard json is String(s) else { raise damaged("\{what} is not text") }
  s
}

///|
fn list_in(json : Json, what : String) -> Array[Json] raise JointError {
  guard json is Array(items) else { raise damaged("\{what} is not a list") }
  items
}

///|
fn vector_in(json : Json, what : String) -> @values.Vec3 raise JointError {
  match json {
    [Number(x, ..), Number(y, ..), Number(z, ..)] => @values.vec3(x, y, z)
    _ => raise damaged("\{what} is not a point")
  }
}

///|
fn Fields::text(self : Fields, name : String) -> String? raise JointError {
  match self.take(name) {
    None => None
    Some(json) => Some(text_in(json, "\{self.what}'s `\{name}`"))
  }
}

///|
fn Fields::vector(
  self : Fields,
  name : String,
) -> @values.Vec3? raise JointError {
  match self.take(name) {
    None => None
    Some(json) => Some(vector_in(json, "\{self.what}'s `\{name}`"))
  }
}

///|
fn Fields::flag(self : Fields, name : String) -> Bool raise JointError {
  match self.take(name) {
    None | Some(False) => false
    Some(True) => true
    _ => raise damaged("\{self.what}'s `\{name}` is not true or false")
  }
}

///|
fn Fields::number(
  self : Fields,
  name : String,
  otherwise : Double,
) -> Double raise JointError {
  match self.take(name) {
    None => otherwise
    Some(json) => number_in(json, "\{self.what}'s `\{name}`")
  }
}

///|
fn Fields::items(self : Fields, name : String) -> Array[Json] raise JointError {
  match self.take(name) {
    None => []
    Some(json) => list_in(json, "\{self.what}'s `\{name}`")
  }
}

///|
fn xref_in(json : Json?) -> XRef? raise JointError {
  match json {
    None => None
    Some(Array(_) as v) => Some(Direction(vector_in(v, "an origin's `x`")))
    Some(json) => {
      let f = Fields::of(json, "an origin's `x`")
      if f.take("reference") is Some(reference) {
        guard reference is Object(reference) else {
          raise damaged("an origin's `x` is not whole")
        }
        return Some(Reference(reference, reverse=f.flag("reverse")))
      }
      if f.text("planar_face") is Some(face) {
        return Some(PlanarFace(face, reverse=f.flag("reverse")))
      }
      Some(Face(text_in(f.need("face"), "a face"), pick=f.vector("pick")))
    }
  }
}

///|
fn face_pick_in(json : Json) -> FacePick raise JointError {
  let f = Fields::of(json, "a picked face")
  {
    pick: vector_in(f.need("pick"), "a pick"),
    face: text_in(f.need("face"), "a face"),
  }
}

///|
pub fn Snap::read(json : Json) -> Snap raise JointError {
  let f = Fields::of(json, "a joint origin's snap")
  let pick = () => vector_in(f.need("pick"), "a pick")
  match text_in(f.need("type"), "a snap's type") {
    "frame" =>
      Frame(
        origin=vector_in(f.need("origin"), "an origin"),
        z=vector_in(f.need("z"), "an axis"),
        x=f.vector("x"),
      )
    "face_center" =>
      FaceCenter(pick=pick(), face=f.text("face"), x=xref_in(f.take("x")))
    "circle_center" =>
      CircleCenter(
        pick=pick(),
        face=f.text("face"),
        end=f.text("end"),
        x=xref_in(f.take("x")),
      )
    "edge" => {
      let axis = match f.take("axis") {
        None => None
        Some({ "along": v, .. }) =>
          Some(EdgeAxis::Along(vector_in(v, "an axis")))
        Some({ "fixed": v, .. }) =>
          Some(EdgeAxis::Fixed(vector_in(v, "an axis")))
        _ => raise damaged("an edge origin's `axis` is not whole")
      }
      Edge(
        pick=pick(),
        edge=f.text("edge"),
        face=f.text("face"),
        corner=f.text("corner"),
        axis~,
      )
    }
    "point" =>
      Point(
        point=vector_in(f.need("point"), "a point"),
        z=f.vector("z"),
        x=f.vector("x"),
      )
    "plane" =>
      Plane(
        plane=f.need("plane"),
        pick=f.vector("pick"),
        x=xref_in(f.take("x")),
      )
    "between_faces" =>
      BetweenFaces(
        a=face_pick_in(f.need("a")),
        b=face_pick_in(f.need("b")),
        snap=match f.take("snap") {
          None => None
          Some(inner) => Some(Snap::read(inner))
        },
      )
    "axis" =>
      Axis(axis=f.need("axis"), pick=f.vector("pick"), x=xref_in(f.take("x")))
    "sketch_point" =>
      SketchPoint(
        sketch=whole_in(f.need("sketch"), "a sketch"),
        point=text_in(f.need("point"), "a sketch point"),
        x=xref_in(f.take("x")),
      )
    other =>
      raise NotCovered(
        "This port can't read a joint origin of type `\{other}` yet",
      )
  }
}

///|
pub fn Origin::read(json : Json) -> Origin raise JointError {
  let f = Fields::of(json, "a joint origin")
  {
    occurrence: whole_in(f.need("occurrence"), "an occurrence"),
    inside: f.items("inside").map(id => whole_in(id, "an occurrence")),
    snap: Snap::read(f.need("snap")),
  }
}

///|
fn expression_in(json : Json) -> String? raise JointError {
  match json {
    Null => None
    json => Some(text_in(json, "a joint's expression"))
  }
}

///|
fn exprs_in(json : Json?) -> Exprs raise JointError {
  guard json is Some(json) else { return Exprs::none() }
  let f = Fields::of(json, "a joint's `exprs`")
  {
    offset_x: f.text("offset_x"),
    offset_y: f.text("offset_y"),
    offset: f.text("offset"),
    angle: f.text("angle"),
    values: f.items("values").map(expression_in),
    limits: f
    .items("limits")
    .map(ends => {
      match ends {
        [lo, hi] => (expression_in(lo), expression_in(hi))
        _ => raise damaged("a joint's limits are not whole")
      }
    }),
  }
}

///|
pub fn Joint::read(json : Json) -> Joint raise JointError {
  let f = Fields::of(json, "a joint")
  let id = whole_in(f.need("id"), "a joint's id")
  let name = text_in(f.need("name"), "a joint's name")
  let kind = text_in(f.need("kind"), "a joint's kind")
  guard Kind::saved(kind) is Some(kind) else {
    raise NotCovered("This port can't read a joint of kind `\{kind}` yet")
  }
  let (offset_x, offset_y) = match f.take("offset_xy") {
    None => (0.0, 0.0)
    Some([Number(x, ..), Number(y, ..)]) => (x, y)
    _ => raise damaged("a joint's `offset_xy` is not whole")
  }
  let constraint = match f.text("constraint") {
    None => None
    Some(name) =>
      match Constraint::parse(name) {
        Some(c) if c.name() == name => Some(c)
        _ => raise NotCovered("This port can't read a constraint `\{name}` yet")
      }
  }
  {
    id,
    name,
    kind,
    a: Origin::read(f.need("a")),
    b: Origin::read(f.need("b")),
    values: f.items("values").map(v => number_in(v, "a joint's value")),
    limits: f
    .items("limits")
    .map(l => {
      match l {
        Null => None
        [Number(lo, ..), Number(hi, ..)] => Some((lo, hi))
        _ => raise damaged("a joint's limits are not whole")
      }
    }),
    flip: f.flag("flip"),
    offset: f.number("offset", 0.0),
    angle: f.number("angle", 0.0),
    offset_x,
    offset_y,
    suppressed: f.flag("suppressed"),
    exprs: exprs_in(f.take("exprs")),
    constraint,
    center_faces: f.flag("center_faces"),
    rest: f.left,
  }
}

///|
fn size_in(json : Json) -> Size raise JointError {
  match json {
    Number(x, ..) => Length(x)
    String(e) => Expression(e)
    json => Circle(Origin::read(json))
  }
}

///|
fn CamProfile::read(json : Json) -> CamProfile raise JointError {
  let f = Fields::of(json, "a cam's profile")
  let texts = (name : String) => {
    f.items(name).map(v => text_in(v, "a cam's `\{name}`"))
  }
  match text_in(f.need("type"), "a cam's profile's type") {
    "sketch" =>
      Sketch(
        sketch=whole_in(f.need("sketch"), "a cam's sketch"),
        curves=texts("curves"),
      )
    "edges" =>
      Edges(
        occurrence=whole_in(f.need("occurrence"), "an occurrence"),
        picks=f.items("picks").map(v => vector_in(v, "a cam's edge")),
        names=texts("names"),
      )
    other =>
      raise NotCovered(
        "This port can't read a cam's profile of type `\{other}` yet",
      )
  }
}

///|
fn CamProfile::to_json(self : CamProfile) -> Json {
  let out : Map[String, Json] = Map([])
  let texts = (name : String, list : Array[String]) => {
    if !list.is_empty() {
      out[name] = Json::array(list.map(v => Json::string(v)))
    }
  }
  match self {
    Sketch(sketch~, curves~) => {
      out["type"] = "sketch"
      out["sketch"] = id_json(sketch)
      texts("curves", curves)
    }
    Edges(occurrence~, picks~, names~) => {
      out["type"] = "edges"
      out["occurrence"] = id_json(occurrence)
      out["picks"] = Json::array(picks.map(vector_json))
      texts("names", names)
    }
  }
  Json::object(out)
}

///|
fn coupling_in(json : Json?) -> Coupling? raise JointError {
  guard json is Some(json) else { return None }
  let f = Fields::of(json, "a coupling")
  match text_in(f.need("type"), "a coupling's type") {
    "gear" =>
      Some(
        Gear(
          ra=size_in(f.need("ra")),
          rb=size_in(f.need("rb")),
          internal=f.flag("internal"),
          reverse=f.flag("reverse"),
        ),
      )
    "rack_pinion" =>
      Some(
        RackPinion(radius=size_in(f.need("radius")), reverse=f.flag("reverse")),
      )
    "screw" =>
      Some(Screw(pitch=size_in(f.need("pitch")), reverse=f.flag("reverse")))
    "cam" =>
      Some(
        Cam({
          profile: CamProfile::read(f.need("profile")),
          follower: match f.take("follower") {
            None => Knife
            Some(json) => {
              let f = Fields::of(json, "a cam's follower")
              match text_in(f.need("type"), "a cam's follower's type") {
                "knife" => Knife
                "roller" => Roller(size_in(f.need("radius")))
                "flat" => Flat
                other =>
                  raise NotCovered(
                    "This port can't read a cam's follower of type `\{other}` yet",
                  )
              }
            }
          },
          tip: f.take("tip").map(Origin::read),
          reverse: f.flag("reverse"),
        }),
      )
    other =>
      raise NotCovered("This port can't read a coupling of type `\{other}` yet")
  }
}

///|
pub fn MotionLink::read(json : Json) -> MotionLink raise JointError {
  let f = Fields::of(json, "a motion link")
  let index = (name : String) => {
    match f.take(name) {
      None => 0
      Some(json) => {
        let i = whole_in(json, "a motion link's `\{name}`")
        // Past every joint's values, however large.
        if i > 1000UL {
          1000
        } else {
          i.to_int()
        }
      }
    }
  }
  {
    a: whole_in(f.need("a"), "a motion link's `a`"),
    ia: index("ia"),
    b: whole_in(f.need("b"), "a motion link's `b`"),
    ib: index("ib"),
    ratio: number_in(f.need("ratio"), "a motion link's ratio"),
    offset: f.number("offset", 0.0),
    offset_expr: f.text("offset_expr"),
    coupling: coupling_in(f.take("coupling")),
    lift: f.items("lift").map(v => number_in(v, "a cam's lift")),
    carried_cam: f.flag("carried_cam"),
  }
}

///|
/// The `assembly` of a design, `None` for a design without one.
pub fn Assembly::read(json : Json?) -> Assembly raise JointError {
  guard json is Some(json) else { return Assembly::empty() }
  let f = Fields::of(json, "the design's `assembly`")
  {
    joints: f.items("joints").map(Joint::read),
    links: f.items("links").map(MotionLink::read),
    rigid_groups: f
    .items("rigid_groups")
    .map(json => {
      let g = Fields::of(json, "a rigid group")
      {
        id: whole_in(g.need("id"), "a rigid group's id"),
        name: text_in(g.need("name"), "a rigid group's name"),
        component: whole_in(g.need("component"), "a component"),
        members: g.items("members").map(id => whole_in(id, "an occurrence")),
      }
    }),
    rest: f.left,
  }
}

///|
fn id_json(id : UInt64) -> Json {
  if id <= 9007199254740991UL {
    Json::number(id.to_double())
  } else {
    Json::number(id.to_double(), repr=id.to_string())
  }
}

///|
fn vector_json(v : @values.Vec3) -> Json {
  [v.x, v.y, v.z]
}

///|
/// Adds the field when there is a value.
fn[T] put(
  out : Map[String, Json],
  name : String,
  value : T?,
  json : (T) -> Json,
) -> Unit {
  if value is Some(value) {
    out[name] = json(value)
  }
}

///|
fn put_flag(out : Map[String, Json], name : String, on : Bool) -> Unit {
  if on {
    out[name] = true
  }
}

///|
fn xref_json(x : XRef) -> Json {
  let out : Map[String, Json] = Map([])
  match x {
    Direction(v) => return vector_json(v)
    Reference(reference, reverse~) => {
      out["reference"] = Json::object(reference)
      put_flag(out, "reverse", reverse)
    }
    PlanarFace(face, reverse~) => {
      out["planar_face"] = Json::string(face)
      put_flag(out, "reverse", reverse)
    }
    Face(face, pick~) => {
      out["face"] = Json::string(face)
      put(out, "pick", pick, vector_json)
    }
  }
  Json::object(out)
}

///|
pub fn Snap::to_json(self : Snap) -> Json {
  let out : Map[String, Json] = Map([])
  let text = (s : String) => Json::string(s)
  let face_pick = (p : FacePick) => {
    ({ "pick": vector_json(p.pick), "face": Json::string(p.face) } : Json)
  }
  match self {
    Frame(origin~, z~, x~) => {
      out["type"] = "frame"
      out["origin"] = vector_json(origin)
      out["z"] = vector_json(z)
      put(out, "x", x, vector_json)
    }
    FaceCenter(pick~, face~, x~) => {
      out["type"] = "face_center"
      out["pick"] = vector_json(pick)
      put(out, "face", face, text)
      put(out, "x", x, xref_json)
    }
    CircleCenter(pick~, face~, end~, x~) => {
      out["type"] = "circle_center"
      out["pick"] = vector_json(pick)
      put(out, "face", face, text)
      put(out, "end", end, text)
      put(out, "x", x, xref_json)
    }
    Edge(pick~, edge~, face~, corner~, axis~) => {
      out["type"] = "edge"
      out["pick"] = vector_json(pick)
      put(out, "edge", edge, text)
      put(out, "face", face, text)
      put(out, "corner", corner, text)
      put(out, "axis", axis, axis => {
        match axis {
          Along(v) => { "along": vector_json(v) }
          Fixed(v) => { "fixed": vector_json(v) }
        }
      })
    }
    Point(point~, z~, x~) => {
      out["type"] = "point"
      out["point"] = vector_json(point)
      put(out, "z", z, vector_json)
      put(out, "x", x, vector_json)
    }
    Plane(plane~, pick~, x~) => {
      out["type"] = "plane"
      out["plane"] = plane
      put(out, "pick", pick, vector_json)
      put(out, "x", x, xref_json)
    }
    BetweenFaces(a~, b~, snap~) => {
      out["type"] = "between_faces"
      out["a"] = face_pick(a)
      out["b"] = face_pick(b)
      put(out, "snap", snap, inner => inner.to_json())
    }
    Axis(axis~, pick~, x~) => {
      out["type"] = "axis"
      out["axis"] = axis
      put(out, "pick", pick, vector_json)
      put(out, "x", x, xref_json)
    }
    SketchPoint(sketch~, point~, x~) => {
      out["type"] = "sketch_point"
      out["sketch"] = id_json(sketch)
      out["point"] = text(point)
      put(out, "x", x, xref_json)
    }
  }
  Json::object(out)
}

///|
pub fn Origin::to_json(self : Origin) -> Json {
  let out : Map[String, Json] = Map([])
  out["occurrence"] = id_json(self.occurrence)
  if !self.inside.is_empty() {
    out["inside"] = Json::array(self.inside.map(id_json))
  }
  out["snap"] = self.snap.to_json()
  Json::object(out)
}

///|
fn exprs_json(exprs : Exprs) -> Json {
  let out : Map[String, Json] = Map([])
  let text = (s : String) => Json::string(s)
  let maybe = (s : String?) => {
    match s {
      None => Json::null()
      Some(s) => Json::string(s)
    }
  }
  put(out, "offset_x", exprs.offset_x, text)
  put(out, "offset_y", exprs.offset_y, text)
  put(out, "offset", exprs.offset, text)
  put(out, "angle", exprs.angle, text)
  if !exprs.values.is_empty() {
    out["values"] = Json::array(exprs.values.map(maybe))
  }
  if !exprs.limits.is_empty() {
    out["limits"] = Json::array(
      exprs.limits.map(l => Json::array([maybe(l.0), maybe(l.1)])),
    )
  }
  Json::object(out)
}

///|
/// As the app writes it: every field in its order, what it doesn't need left out.
pub fn Joint::to_json(self : Joint) -> Json {
  let out : Map[String, Json] = Map([])
  let rest = self.rest.copy()
  let keep = (name : String) => {
    if rest.get(name) is Some(value) {
      out[name] = value
      rest.remove(name)
    }
  }
  out["id"] = id_json(self.id)
  out["name"] = Json::string(self.name)
  out["kind"] = Json::string(self.kind.name())
  out["a"] = self.a.to_json()
  out["b"] = self.b.to_json()
  out["values"] = Json::array(self.values.map(x => Json::number(x)))
  out["limits"] = Json::array(
    self.limits.map(l => {
      match l {
        None => Json::null()
        Some((lo, hi)) => [lo, hi]
      }
    }),
  )
  put_flag(out, "flip", self.flip)
  out["offset"] = Json::number(self.offset)
  out["offset_xy"] = [self.offset_x, self.offset_y]
  out["angle"] = Json::number(self.angle)
  put_flag(out, "suppressed", self.suppressed)
  if !self.exprs.is_empty() {
    out["exprs"] = exprs_json(self.exprs)
  }
  for name in ["captured", "base_values", "base_exprs", "starts_at"] {
    keep(name)
  }
  put(out, "constraint", self.constraint, c => Json::string(c.name()))
  put_flag(out, "center_faces", self.center_faces)
  keep("dynamics")
  for name, value in rest {
    out[name] = value
  }
  Json::object(out)
}

///|
fn size_json(size : Size) -> Json {
  match size {
    Length(x) => Json::number(x)
    Expression(e) => Json::string(e)
    Circle(o) => o.to_json()
  }
}

///|
fn coupling_json(coupling : Coupling) -> Json {
  let out : Map[String, Json] = Map([])
  match coupling {
    Gear(ra~, rb~, internal~, reverse~) => {
      out["type"] = "gear"
      out["ra"] = size_json(ra)
      out["rb"] = size_json(rb)
      put_flag(out, "internal", internal)
      put_flag(out, "reverse", reverse)
    }
    RackPinion(radius~, reverse~) => {
      out["type"] = "rack_pinion"
      out["radius"] = size_json(radius)
      put_flag(out, "reverse", reverse)
    }
    Screw(pitch~, reverse~) => {
      out["type"] = "screw"
      out["pitch"] = size_json(pitch)
      put_flag(out, "reverse", reverse)
    }
    Cam(cam) => {
      out["type"] = "cam"
      out["profile"] = cam.profile.to_json()
      out["follower"] = match cam.follower {
        Knife => { "type": "knife" }
        Roller(radius) => { "type": "roller", "radius": size_json(radius) }
        Flat => { "type": "flat" }
      }
      put(out, "tip", cam.tip, o => o.to_json())
      put_flag(out, "reverse", cam.reverse)
    }
  }
  Json::object(out)
}

///|
pub fn MotionLink::to_json(self : MotionLink) -> Json {
  let out : Map[String, Json] = Map([])
  out["a"] = id_json(self.a)
  out["ia"] = Json::number(self.ia.to_double())
  out["b"] = id_json(self.b)
  out["ib"] = Json::number(self.ib.to_double())
  out["ratio"] = Json::number(self.ratio)
  out["offset"] = Json::number(self.offset)
  put(out, "offset_expr", self.offset_expr, e => Json::string(e))
  put(out, "coupling", self.coupling, coupling_json)
  if !self.lift.is_empty() {
    out["lift"] = Json::array(self.lift.map(x => Json::number(x)))
  }
  put_flag(out, "carried_cam", self.carried_cam)
  Json::object(out)
}

///|
/// A placement as designs keep it: four columns.
fn placement_in(json : Json) -> Mat? {
  guard json is Array(columns) && columns.length() == 4 else { return None }
  let out = []
  for column in columns {
    guard column is Array(cells) && cells.length() == 4 else { return None }
    let numbers = []
    for cell in cells {
      guard cell is Number(x, ..) else { return None }
      numbers.push(x)
    }
    out.push(numbers)
  }
  Mat::from_columns(out)
}

///|
/// The poses of a design's `assembly` that are placements.
fn read_poses(json : Json?) -> Array[PlacedPose] {
  guard json is Some(Array(items)) else { return [] }
  let out = []
  for item in items {
    guard item
      is Object({ "occurrence": o, "inner": inner, "transform": m, .. } as f) else {
      continue
    }
    let pose = try {
      let through = match f.get("through") {
        Some(Array(ids)) => ids.map(id => whole_in(id, "an occurrence"))
        _ => []
      }
      Some(
        (
          whole_in(o, "an occurrence"),
          through,
          whole_in(inner, "an occurrence"),
        ),
      )
    } catch {
      _ => None
    }
    if pose is Some((occurrence, through, inner)) &&
      placement_in(m) is Some(transform) &&
      transform.is_placement() {
      out.push({ occurrence, through, inner, transform, })
    }
  }
  out
}

///|
pub fn PlacedPose::to_json(self : PlacedPose) -> Json {
  let out : Map[String, Json] = Map([])
  out["occurrence"] = id_json(self.occurrence)
  if !self.through.is_empty() {
    out["through"] = Json::array(self.through.map(id_json))
  }
  out["inner"] = id_json(self.inner)
  out["transform"] = Json::array(
    self.transform.columns().map(c => Json::array(c.map(x => Json::number(x)))),
  )
  Json::object(out)
}

///|
/// The whole numbers a design keeps by number, in order (`BTreeMap<u64, u64>`).
fn ids_by_id(json : Json?) -> Array[(UInt64, UInt64)] raise JointError {
  guard json is Some(Object(of)) else { return [] }
  let out = []
  for key, v in of {
    out.push((id_of_key(key), whole_in(v, "a linked id")))
  }
  out.sort_by_key(e => e.0)
  out
}

///|
fn id_of_key(key : String) -> UInt64 raise JointError {
  @string.parse_uint64(key) catch {
    _ => raise Invalid("the design's `links`")
  }
}

///|
fn id_list(json : Json?) -> Array[UInt64] raise JointError {
  guard json is Some(Array(list)) else { return [] }
  list.map(v => whole_in(v, "a linked id"))
}

///|
/// What the links of a design keep of their designs, and the poses of the parts in flexible
/// occurrences; without what is not sound (`settle_links`).
pub fn read_linked(
  root : Map[String, Json],
) -> (Array[LinkTree], Array[PlacedPose]) raise JointError {
  guard root.get("links") is Some(Object(links)) else { return ([], []) }
  let tops = []
  for key, link in links {
    if link is Object({ "tree": Object(tree), .. }) {
      tops.push((id_of_key(key), tree))
    }
  }
  if tops.is_empty() {
    return ([], [])
  }
  tops.sort_by_key(t => t.0)
  let linked = Set([])
  for key, _ in links {
    linked.insert(id_of_key(key))
  }
  let items = (json : Json?) => {
    match json {
      Some(Array(list)) =>
        list.filter_map(v => if v is Object(o) { Some(o) } else { None })
      _ => []
    }
  }
  let parents : Map[UInt64, UInt64] = Map([])
  for c in items(root.get("components")) {
    if c.get("id") is Some(id) {
      parents[whole_in(id, "a component")] = match c.get("parent") {
        Some(p) => whole_in(p, "a component")
        None => 0
      }
    }
  }
  let placed : Map[UInt64, (UInt64, UInt64)] = Map([])
  for o in items(root.get("occurrences")) {
    if o is { "id": id, "component": component, .. } {
      placed[whole_in(id, "an occurrence")] = (
        whole_in(component, "a component"),
        match o.get("parent") {
          Some(p) => whole_in(p, "a component")
          None => 0
        },
      )
    }
  }
  let assembly = match root.get("assembly") {
    Some(Object(assembly)) => assembly
    _ => Map([])
  }
  let sides : Map[UInt64, (UInt64, UInt64)] = Map([])
  for j in items(assembly.get("joints")) {
    if j is { "id": id, "a": Object(a), "b": Object(b), .. } {
      let on = (side : Map[String, Json]) => {
        match side.get("occurrence") {
          Some(o) => whole_in(o, "an occurrence")
          None => 0UL
        }
      }
      sides[whole_in(id, "a joint")] = (on(a), on(b))
    }
  }
  let within = (component : UInt64, top : UInt64) => {
    let mut at = component
    for _ in 0..<=MAX_PLACEMENT_DEPTH {
      match parents.get(at) {
        Some(parent) if parent == top => return true
        Some(parent) if parent != 0 && parent != at => at = parent
        _ => return false
      }
    } nobreak {
      false
    }
  }
  // Each kept occurrence with the linked component that keeps it, and the flexible ones.
  let keeper : Map[UInt64, UInt64] = Map([])
  let flexible : Set[UInt64] = Set([])
  let components : Set[UInt64] = Set([])
  let joints : Set[UInt64] = Set([])
  let trees = []
  for t in tops {
    let (top, tree) = t
    let mine = Set([])
    for e in ids_by_id(tree.get("components")) {
      let c = e.1
      if c != top &&
        !linked.contains(c) &&
        within(c, top) &&
        !components.contains(c) {
        components.insert(c)
        mine.insert(c)
      }
    }
    let occurrences = []
    for e in ids_by_id(tree.get("occurrences")) {
      if placed.get(e.1) is Some((component, parent)) &&
        mine.contains(component) &&
        (parent == top || mine.contains(parent)) &&
        !keeper.contains(e.1) {
        keeper[e.1] = top
        occurrences.push(e.1)
      }
    }
    let kept = (ids : Array[UInt64]) => {
      ids.filter(o => keeper.get(o) == Some(top))
    }
    let moving = []
    if tree.get("flexible") is Some(Object(of)) {
      for occurrence, own in of {
        let id = id_of_key(occurrence)
        if placed.get(id) is Some((component, _)) && component == top {
          moving.push((id, own))
        }
      }
    }
    moving.sort_by_key(e => e.0)
    let by = Map([])
    for e in moving {
      let own = []
      for joint in ids_by_id(Some(e.1)) {
        if sides.get(joint.1) == Some((e.0, e.0)) && !joints.contains(joint.1) {
          joints.insert(joint.1)
          own.push(joint.1)
        }
      }
      by[e.0] = own
      flexible.insert(e.0)
    }
    trees.push({
      component: top,
      occurrences,
      flexible: by,
      fixed: kept(id_list(tree.get("fixed"))),
      nested: kept(id_list(tree.get("nested"))),
    })
  }
  let poses = read_poses(assembly.get("poses")).filter(p => {
    let kept = keeper.get(p.inner)
    kept is Some(_) &&
    p.through.length() <= MAX_PLACEMENT_DEPTH &&
    p.through.iter().all(under => keeper.get(under) == kept) &&
    (
      (
        flexible.contains(p.occurrence) &&
        placed.get(p.occurrence).map(o => o.0) == kept
      ) ||
      keeper.get(p.occurrence) == kept
    )
  })
  (trees, poses_in_order(poses))
}

///|
/// `None` when there is nothing to save: a design without joints has no `assembly`.
pub fn Assembly::to_json(self : Assembly) -> Json? {
  let out : Map[String, Json] = Map([])
  let rest = self.rest.copy()
  let keep = (name : String) => {
    if rest.get(name) is Some(value) {
      out[name] = value
      rest.remove(name)
    }
  }
  if !self.joints.is_empty() {
    out["joints"] = Json::array(self.joints.map(j => j.to_json()))
  }
  keep("origins")
  if !self.links.is_empty() {
    out["links"] = Json::array(self.links.map(l => l.to_json()))
  }
  for
    name in [
      "contact_sets", "intended_contacts", "contact_enabled", "contact_all", "studies",
      "traces", "exploded",
    ] {
    keep(name)
  }
  if !self.rigid_groups.is_empty() {
    out["rigid_groups"] = Json::array(
      self.rigid_groups.map(g => {
        (
          {
            "id": id_json(g.id),
            "name": Json::string(g.name),
            "component": id_json(g.component),
            "members": Json::array(g.members.map(id_json)),
          } : Json)
      }),
    )
  }
  for name, value in rest {
    out[name] = value
  }
  if out.is_empty() {
    None
  } else {
    Some(Json::object(out))
  }
}
