// Pictures on planes, a design's canvases and decals: what the page shows of them, and SolidCraft's
// commands on them (`crates/engine/src/cmd/sketch_canvas.rs`, `crates/doc/src/canvas.rs`). The page
// draws the pictures.

///|
/// The largest picture of a canvas.
const MOST_PICTURE : Int32 = 16 << 20

///|
/// A canvas as the design has it, with what is left out in the file.
priv struct Pictured {
  fields : Map[String, Json]
  id : String
  name : String
  /// Its size in pixels as it shows.
  shown : (Double, Double)
  center : @values.Vec2
  width : Double
  height : Double?
  /// In radians.
  angle : Double
  flip : Bool
  locked : Bool
  component : UInt64
}

///|
fn Pictured::of(json : Json) -> Pictured? {
  guard json is Object(fields) && fields.get("id") is Some(Number(id, ..)) else {
    return None
  }
  let number = (name : String, usual : Double) => {
    match fields.get(name) {
      Some(Number(x, ..)) => x
      _ => usual
    }
  }
  let turned = number("orientation", 1)
  let shown = match fields.get("pixels") {
    Some(Array([Number(w, ..), Number(h, ..)])) =>
      if turned >= 5 && turned <= 8 {
        (h, w)
      } else {
        (w, h)
      }
    _ => (0.0, 0.0)
  }
  Some({
    fields,
    id: id.to_uint64().to_string(),
    name: match fields.get("name") {
      Some(String(name)) => name
      _ => ""
    },
    shown,
    center: match fields.get("center") {
      Some(Array([Number(x, ..), Number(y, ..)])) => { x, y, }
      _ => { x: 0, y: 0, }
    },
    width: number("width", 0),
    height: match fields.get("height") {
      Some(Number(h, ..)) => Some(h)
      _ => None
    },
    angle: number("angle", 0),
    flip: fields.get("flip") is Some(True),
    locked: fields.get("locked") is Some(True),
    component: number("component", 0).to_uint64(),
  })
}

///|
/// Height over width.
fn Pictured::aspect(self : Pictured) -> Double {
  let (w, h) = self.shown
  if w == 0 {
    1
  } else {
    h / w
  }
}

///|
fn Pictured::tall(self : Pictured) -> Double {
  self.height.unwrap_or(self.width * self.aspect())
}

///|
/// The corners of the picture on its plane: bottom left, bottom right, top right, top left.
fn Pictured::corners(self : Pictured) -> Array[@values.Vec2] {
  let (hw, hh) = (self.width / 2, self.tall() / 2)
  let (s, c) = (@math.sin(self.angle), @math.cos(self.angle))
  let turned = (x : Double, y : Double) => {
    (
      { x: self.center.x + x * c - y * s, y: self.center.y + x * s + y * c, } :
      @values.Vec2)
  }
  let f = if self.flip { -1.0 } else { 1.0 }
  [
    turned(-hw * f, -hh),
    turned(hw * f, -hh),
    turned(hw * f, hh),
    turned(-hw * f, hh),
  ]
}

///|
/// The sketch points its corners follow: the sketch's id, and bottom left, bottom right and, when
/// the picture may stretch, top left.
fn Pictured::anchor(self : Pictured) -> (UInt64, String, String, String?)? {
  guard self.fields.get("anchor") is Some(Object(anchor)) &&
    anchor
    is {
      "sketch": Number(sketch, ..),
      "bottom_left": String(left),
      "bottom_right": String(right),
      ..
    } else {
    return None
  }
  Some(
    (
      sketch.to_uint64(),
      left,
      right,
      match anchor.get("top_left") {
        Some(String(top)) => Some(top)
        _ => None
      },
    ),
  )
}

///|
fn spot_on(plane : @values.Plane, q : @values.Vec2) -> @values.Vec3 {
  plane.origin + plane.x.scale(q.x) + plane.y.scale(q.y)
}

///|
/// The corners between `left` and `right`, and up to `top`; without it as high as the picture's
/// shape makes it. `None` when they enclose nothing.
fn Pictured::framed(
  self : Pictured,
  left : @values.Vec2,
  right : @values.Vec2,
  top : @values.Vec2?,
) -> Array[@values.Vec2]? {
  let (x, y) = (right.x - left.x, right.y - left.y)
  let (u, v) = match top {
    Some(top) => (top.x - left.x, top.y - left.y)
    None => (-y * self.aspect(), x * self.aspect())
  }
  let (along, up) = (@math.hypot(x, y), @math.hypot(u, v))
  if !(along > 1.0e-9 && up > 1.0e-9) ||
    (x * v - y * u).abs() <= 1.0e-9 * along * up {
    return None
  }
  let far : @values.Vec2 = { x: right.x + u, y: right.y + v, }
  let top : @values.Vec2 = { x: left.x + u, y: left.y + v, }
  Some(
    if self.flip {
      [right, left, top, far]
    } else {
      [left, right, far, top]
    },
  )
}

///|
/// The plane of a canvas and its corners there, in the frame of its component, and a word when it
/// isn't where its face or its sketch has it.
fn Pictured::lies(
  self : Pictured,
  s : Session,
) -> Result[(@values.Plane, Array[@values.Vec2], String), String] {
  let mut word = ""
  if self.anchor() is Some((sketch, left, right, top)) {
    word = "The sketch its corners follow is gone, so it is shown where it was put."
    if s.model.features().iter().find_first(f => f.id == sketch)
      is Some({ outcome: Sketch(plane~, ..), name, .. }) &&
      s.model.sketch_now(sketch) is Some(drawn) {
      let point = (id : String) => {
        drawn.points.iter().find_first(p => p.id == id).map(p => p.pos)
      }
      let up = top.bind(point)
      if point(left) is Some(a) &&
        point(right) is Some(b) &&
        (top is None || up is Some(_)) &&
        self.framed(a, b, up) is Some(corners) {
        return Ok((plane, corners, ""))
      }
      word = "Its corners can't follow \{name} now, so it is shown where it was put."
    }
  }
  match
    s.model.plane_at(
      self.fields.get("plane").unwrap_or(Json::null()),
      component=self.component,
    ) {
    Err(why) => Err(why)
    Ok((plane, left)) => {
      if left && word == "" {
        word = "The face it lay on has changed, and it can't follow it yet: it is shown where it was saved."
      }
      Ok((plane, self.corners(), word))
    }
  }
}

///|
/// Whether it lies on a face itself, turned over or not: a decal.
fn lies_on_face(plane : Json?) -> Bool {
  match plane {
    Some(Object({ "type": String("flipped"), "base": base, .. })) =>
      lies_on_face(Some(base))
    Some(Object({ "type": String("face"), .. })) => true
    _ => false
  }
}

///|
/// Where the component `id` stands, once for each place it has.
fn stands(s : Session, id : UInt64) -> Array[@build.Placement] {
  if id == 0 {
    return [@build.Placement::identity()]
  }
  let mine = Map([])
  let root = s.model.design.root() catch { _ => return [] }
  if root.get("occurrences") is Some(Array(list)) {
    for item in list {
      if item
        is Object(
          { "id": Number(o, ..), "component": Number(component, ..), .. },
        ) &&
        component.to_uint64() == id {
        mine[o.to_uint64()] = ()
      }
    }
  }
  s.model
  .standings()
  .filter_map(standing => {
    if standing.0.last() is Some(last) && mine.contains(last) {
      Some(standing.1)
    } else {
      None
    }
  })
}

///|
/// The design's pictures on planes as JSON: what each is, `width` and `height` as they come out,
/// `quads`, its corners at every place of its component, `plane`, as it is at the first of them, and
/// `trouble` in words.
#export_name("canvases")
pub fn canvases() -> String {
  guard session.val is Some(s) else { return "[]" }
  let list = s.model.design.canvases() catch {
    e => {
      let fault : Json = { "error": Json::string(reason(e)) }
      return fault.stringify()
    }
  }
  let out = []
  for json in list {
    guard Pictured::of(json) is Some(c) else { continue }
    let told : Map[String, Json] = {
      "id": Json::string(c.id),
      "name": Json::string(c.name),
      "decal": Json::boolean(lies_on_face(c.fields.get("plane"))),
      "center": [c.center.x, c.center.y],
      "width": c.width,
      "height": c.tall(),
      "stretched": Json::boolean(c.height is Some(_)),
      "angle": c.angle * 180 / @math.PI,
      "opacity": c.fields.get("opacity").unwrap_or(0.5),
      "flip": Json::boolean(c.flip),
      "visible": Json::boolean(!(c.fields.get("visible") is Some(False))),
      "locked": Json::boolean(c.locked),
      "component": Json::string(c.component.to_string()),
      "orientation": c.fields.get("orientation").unwrap_or(1),
      "picture": c.fields.get("image_blob").unwrap_or(""),
      "sketch": match c.anchor() {
        Some((sketch, _, _, _)) => Json::string(sketch.to_string())
        None => Json::null()
      },
    }
    match c.lies(s) {
      Ok((plane, corners, word)) => {
        let places = stands(s, c.component)
        if places is [first, ..] {
          told["plane"] = {
            "origin": point(first.point(plane.origin)),
            "x": point(first.vector(plane.x)),
            "y": point(first.vector(plane.y)),
          }
        }
        told["quads"] = Json::array(
          places.map(at => {
            Json::array(corners.map(q => point(at.point(spot_on(plane, q)))))
          }),
        )
        told["trouble"] = Json::string(word)
      }
      Err(why) => {
        told["quads"] = []
        told["trouble"] = Json::string("It can't be shown: \{why}")
      }
    }
    out.push(Json::object(told))
  }
  Json::array(out).stringify()
}

///|
/// Put the file of a canvas's picture in the memory: `exported` then has its length. What went
/// wrong, or "".
#export_name("canvas_picture")
pub fn canvas_picture(id : String) -> String {
  exported_size.val = 0
  guard session.val is Some(s) else { return "No design is open." }
  try {
    for json in s.model.design.canvases() {
      if Pictured::of(json) is Some(c) && c.id == id {
        guard s.model.design.canvas_picture(json) is Some(bytes) else {
          raise Unfit("The design has lost the picture of \{c.name}.")
        }
        put(bytes)
        return ""
      }
    }
    raise Unfit("That picture is not there any more.")
  } catch {
    e => reason(e)
  }
}

///|
/// Change the canvases: `do` is `insert`, with the picture's file of `length` bytes in the memory,
/// `edit`, `calibrate`, `straighten` or `delete`. "" or why not.
#export_name("canvas_do")
pub fn canvas_do(length : Int32, text : String) -> String {
  let file = received(length)
  changed(s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    if what == "insert" {
      insert_canvas(s, asked, file)
      return
    }
    let list = s.model.design.canvases()
    guard list.search_by(json => {
        Pictured::of(json) is Some(c) &&
        asked.get("canvas") is Some(String(id)) &&
        c.id == id
      })
      is Some(at) &&
      Pictured::of(list[at]) is Some(c) else {
      raise Unfit("That picture is not there any more.")
    }
    let list = list.copy()
    if what == "delete" {
      c.keep_place(free=false)
      list.remove(at) |> ignore
    } else {
      let fields = c.fields.copy()
      match what {
        "edit" => c.edited(asked, fields)
        "calibrate" => c.calibrated(asked, fields)
        "straighten" => c.straightened(asked, fields)
        _ => raise Unfit("There is no such change of a picture.")
      }
      list[at] = Json::object(fields)
    }
    s.model.design.set_canvases(list)
  })
}

///|
/// Raises when a change of its place isn't for it to make: a lock keeps it, or a sketch gives it.
fn Pictured::keep_place(
  self : Pictured,
  free~ : Bool = true,
) -> Unit raise Unfit {
  if self.locked {
    raise Unfit("\{self.name} is locked; unlock it first.")
  }
  if free && self.anchor() is Some(_) {
    raise Unfit(
      "\{self.name} follows points of a sketch: change that sketch, or let it go first.",
    )
  }
}

///|
fn asked_size(
  asked : Map[String, Json],
  name : String,
  label : String,
) -> Double? raise Unfit {
  match asked.get(name) {
    None | Some(Null) => None
    Some(Number(x, ..)) if x > 1.0e-6 && x < 1.0e7 => Some(x)
    _ => raise Unfit("The \{label} of a picture is a length above 0.")
  }
}

///|
fn asked_pair(asked : Map[String, Json], name : String) -> @values.Vec2? {
  match asked.get(name) {
    Some(Array([Number(x, ..), Number(y, ..)])) if !x.is_inf() &&
      !x.is_nan() &&
      !y.is_inf() &&
      !y.is_nan() => Some({ x, y, })
    _ => None
  }
}

///|
/// Without the minus of a zero, which JSON would keep.
fn pair(v : @values.Vec2) -> Json {
  [v.x + 0.0, v.y + 0.0]
}

///|
fn insert_canvas(
  s : Session,
  asked : Map[String, Json],
  file : Bytes,
) -> Unit raise {
  if file.length() > MOST_PICTURE {
    raise Unfit("The picture is too large: at most 16 MB.")
  }
  guard @pixels.header(file) is Some(header) else {
    raise Unfit("Only PNG and JPEG pictures can be put on a plane.")
  }
  let among = new_in_active(s)
  let component = among.get("component")
  let decal = asked.get("decal") is Some(True)
  let (plane, kept) : (@values.Plane, Json) = match asked {
    { "plane": String(name), .. } => {
      guard @values.Plane::named(name) is Some(plane) else {
        raise Unfit("There is no plane \{name}.")
      }
      (plane, { "type": "origin", "name": Json::string(name) })
    }
    { "construct": id, .. } => {
      guard constructed(s, Some(Json::object(asked))) is Some((_, Plane(plane))) else {
        raise Unfit("A picture needs a plane.")
      }
      (plane, { "type": "construction", "feature": id })
    }
    { "face": Object(_), .. } => {
      if component is Some(Number(id, ..)) && id != 0 {
        raise Unfit(
          "This port can't do that yet: a picture on a face while a component is worked on.",
        )
      }
      face_plane(s, asked)
    }
    _ => raise Unfit("Pick a plane or a flat face.")
  }
  let kept : Json = match asked.get("offset") {
    Some(String(offset)) if !no_length(s, offset) && !decal =>
      {
        "type": "offset",
        "base": kept,
        "distance": Json::string(in_units(s, offset.trim().to_owned())),
      }
    _ => kept
  }
  // The front plane looks down and away from the front view: a canvas stands upright on it.
  let kept : Json = if asked.get("plane") is Some(String("XZ")) {
    { "type": "flipped", "base": kept, "about_y": false }
  } else {
    kept
  }
  let center = match asked_pair(asked, "center") {
    Some(center) => center
    None =>
      match asked.get("face") {
        Some(Object({ "point": at, .. })) if vec(Some(at)) is Some(at) => {
          let d = at - plane.origin
          { x: dot(d, plane.x), y: dot(d, plane.y), }
        }
        _ => { x: 0, y: 0, }
      }
  }
  let names = Set([])
  for json in s.model.design.canvases() {
    if Pictured::of(json) is Some(c) {
      names.insert(c.name)
    }
  }
  let base = if decal { "Decal" } else { "Canvas" }
  let mut number = 1
  while names.contains("\{base}\{number}") {
    number += 1
  }
  let fields : Map[String, Json] = {
    "name": Json::string("\{base}\{number}"),
    "format": Json::string(header.format),
    "pixels": [
      Json::number(header.width.to_double()),
      Json::number(header.height.to_double()),
    ],
    "plane": kept,
    "center": pair(center),
    "width": asked_size(asked, "width", "width").unwrap_or(100),
    "angle": 0,
    "opacity": if decal {
      1
    } else {
      0.5
    },
    "visible": true,
  }
  if header.orientation != 1 {
    fields["orientation"] = Json::number(header.orientation.to_double())
  }
  if component is Some(Number(id, ..) as component) && id != 0 {
    fields["component"] = component
  }
  s.model.design.add_canvas(fields, file) |> ignore
}

///|
fn Pictured::edited(
  self : Pictured,
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let given = name => asked.get(name) is Some(value) && !(value is Null)
  let places = given("center") ||
    given("width") ||
    given("angle") ||
    asked.contains("height")
  let lets_go = asked.get("anchor") is Some(Null)
  if (places || given("flip") || lets_go) &&
    !(asked.get("locked") is Some(False)) &&
    self.locked {
    raise Unfit("\{self.name} is locked; unlock it first.")
  }
  if places && !lets_go && self.anchor() is Some(_) {
    raise Unfit(
      "\{self.name} follows points of a sketch: change that sketch, or let it go first.",
    )
  }
  let flag = (name : String, usual : Bool) => {
    match asked.get(name) {
      Some(True | False as on) =>
        if (on is True) == usual && !usual {
          fields.remove(name)
        } else {
          fields[name] = on
        }
      _ => ()
    }
  }
  flag("locked", false)
  flag("flip", false)
  flag("visible", true)
  if lets_go {
    fields.remove("anchor")
  }
  if asked_pair(asked, "center") is Some(center) {
    fields["center"] = pair(center)
  }
  if asked_size(asked, "width", "width") is Some(width) {
    fields["width"] = Json::number(width)
  }
  if asked.contains("height") {
    match asked_size(asked, "height", "height") {
      Some(height) => fields["height"] = Json::number(height)
      None => fields.remove("height")
    }
  }
  if asked.get("angle") is Some(Number(angle, ..)) {
    fields["angle"] = Json::number(angle * @math.PI / 180)
  }
  if asked.get("opacity") is Some(Number(opacity, ..)) {
    fields["opacity"] = Json::number(opacity.clamp(min=0, max=1))
  }
  if asked.get("name") is Some(String(name)) && name.trim() != "" {
    fields["name"] = Json::string(name)
  }
}

///|
/// The two different points `a` and `b` of the plane.
fn picture_line(
  asked : Map[String, Json],
) -> (@values.Vec2, @values.Vec2, Double) raise Unfit {
  guard asked_pair(asked, "a") is Some(a) && asked_pair(asked, "b") is Some(b) else {
    raise Unfit("Click two points of the picture.")
  }
  let far = @math.hypot(b.x - a.x, b.y - a.y)
  if !(far >= 1.0e-9) {
    raise Unfit("The two points must differ.")
  }
  (a, b, far)
}

///|
/// Scaled about the first point, so that the two are as far apart as was asked.
fn Pictured::calibrated(
  self : Pictured,
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let (a, _, far) = picture_line(asked)
  guard asked.get("distance") is Some(Number(distance, ..)) &&
    distance > 1.0e-9 &&
    !distance.is_inf() else {
    raise Unfit("The distance between the points is a length above 0.")
  }
  self.keep_place()
  let k = distance / far
  let fits = (x : Double) => x > 1.0e-6 && x < 1.0e7
  let width = self.width * k
  let height = self.height.map(h => h * k)
  if !fits(width) || (height is Some(h) && !fits(h)) {
    raise Unfit("The picture would be too small or too large.")
  }
  fields["width"] = Json::number(width)
  if height is Some(height) {
    fields["height"] = Json::number(height)
  }
  fields["center"] = pair({
    x: a.x + (self.center.x - a.x) * k,
    y: a.y + (self.center.y - a.y) * k,
  })
}

///|
/// Turned about the first point, the shorter way, so that the line through both runs as asked.
fn Pictured::straightened(
  self : Pictured,
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  self.keep_place()
  let target = match asked.get("angle") {
    None | Some(Null) => 0.0
    Some(Number(angle, ..)) => angle * @math.PI / 180
    _ => raise Unfit("The direction is a number of degrees.")
  }
  let (a, b, _) = picture_line(asked)
  let rem = (x : Double, by : Double) => x - by * (x / by).floor()
  let turn = rem(target - @math.atan2(b.y - a.y, b.x - a.x), @math.PI)
  let turn = if turn > @math.PI / 2 { turn - @math.PI } else { turn }
  let (s, c) = (@math.sin(turn), @math.cos(turn))
  let (x, y) = (self.center.x - a.x, self.center.y - a.y)
  fields["center"] = pair({ x: a.x + x * c - y * s, y: a.y + x * s + y * c, })
  let angle = rem(self.angle + turn, 2 * @math.PI)
  fields["angle"] = Json::number(
    if angle > @math.PI {
      angle - 2 * @math.PI
    } else {
      angle
    },
  )
}
