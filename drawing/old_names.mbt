// What a drawing saved by version 21.2 of this port or an earlier one is on. Those versions named
// opposite walls of some cuts in sheet metal the other way round than SolidCraft does, so one name
// means two walls and a drawing holds no place to tell them apart: each thing on such a wall is to
// be looked at once. They also counted some faces and edges otherwise, and nothing tells which.
// Whether a thing still is to be looked at, its record says by where its `id` stands: first when all
// is well, second when it is to be looked at, last while its names are still the old ones. SolidCraft
// reads fields in any order and writes `id` first. Not in the original.

///|
/// What the lists of a drawing hold that can be on a model's edges and faces.
let on_model : ReadOnlyArray[(String, String)] = [
  ("views", "view"),
  ("dimensions", "dimension"),
  ("balloons", "balloon"),
  ("notes", "note"),
  ("centre_marks", "centre mark"),
  ("centre_lines", "centre line"),
  ("centre_circles", "circle of centre marks"),
  ("placed_symbols", "symbol"),
  ("feature_frames", "feature control frame"),
  ("datum_features", "datum"),
  ("sketches", "sketch"),
  ("fills", "fill"),
]

///|
priv enum Naming {
  Settled
  ToCheck
  OldNames
}

///|
fn naming(item : Json) -> Naming {
  guard item is Object(fields) && fields.length() > 2 else { return Settled }
  let mut at = 0
  for key in fields.keys() {
    if key == "id" {
      break
    }
    at += 1
  }
  if at == 0 || at >= fields.length() {
    Settled
  } else if at == fields.length() - 1 {
    OldNames
  } else {
    ToCheck
  }
}

///|
/// The record with its `id` where `how` has it.
fn Naming::put(how : Naming, item : Json) -> Json {
  guard item is Object(fields) && fields.get("id") is Some(id) else {
    return item
  }
  let out : Map[String, Json] = Map([])
  if how is Settled {
    out["id"] = id
  }
  for key, value in fields {
    if key != "id" {
      out[key] = value
      if how is ToCheck {
        out["id"] = id
      }
    }
  }
  out["id"] = id
  Json::object(out)
}

///|
/// The names of edges and faces that `json` holds with the body they are of, changed by `rename`.
fn renamed_picks(
  json : Json,
  rename : (Map[String, Json], String) -> String raise DrawingError,
) -> Json raise DrawingError {
  match json {
    Object(fields) => {
      let body = fields.get("body") is Some(String(_))
      let out : Map[String, Json] = Map([])
      for key, value in fields {
        out[key] = match (key, value) {
          ("name", String(name)) if body => Json::string(rename(fields, name))
          ("edges", Array(names)) if body =>
            Json::array(
              names.map(name => {
                match name {
                  String(name) => Json::string(rename(fields, name))
                  _ => name
                }
              }),
            )
          _ => renamed_picks(value, rename)
        }
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(item => renamed_picks(item, rename)))
    _ => json
  }
}

///|
/// The names in `json` with their bodies, in order.
fn picks_in(json : Json) -> Array[String] {
  let out = []
  ignore(
    renamed_picks(json, (fields, name) => {
      if fields.get("body") is Some(String(body)) {
        out.push("\{body}\n\{name}")
      }
      name
    }) catch {
      _ => json
    },
  )
  out
}

///|
/// Whether `name` has a number of the kernel: `F9:face:11`, `F5:side:c0#1`, `~2`.
fn has_a_number(name : String) -> Bool {
  let chars = name.to_array()
  for i in 1..<chars.length() {
    if chars[i] is ('0'..<='9') &&
      (
        chars[i - 1] is ('#' | '~') ||
        (
          chars[i - 1] == ':' &&
          String::from_array(chars[:i].to_owned()).has_suffix(":face:")
        )
      ) {
      return true
    }
  }
  false
}

///|
/// Whether `name` may have meant something else up to version 21.2: in sheet metal, which its body
/// tells.
fn may_be_old(name : String) -> Bool {
  names_a_side(name) || has_a_number(name)
}

///|
/// Whether `name` has a wall named by its side, `F5:+x`, which may have been the one across from it.
fn names_a_side(name : String) -> Bool {
  ["+x", "-x", "+y", "-y", "+z", "-z"]
  .iter()
  .any(side => name.contains(":\{side}"))
}

///|
/// The drawing as its file has it, with what may have old names marked. It is one that neither
/// SolidCraft nor a later version of this port was sure to write last: those have the drawing's `id`
/// before its `format` (`Design::drawings`).
fn with_old_names_marked(json : Json) -> Json {
  guard json is Object(record) &&
    record.keys().next() is Some(first) &&
    first != "id" else {
    return json
  }
  let record = record.copy()
  for one in on_model {
    if record.get(one.0) is Some(Array(items)) {
      record[one.0] = Json::array(
        items.map(item => {
          if picks_in(item).iter().any(may_be_old) {
            Naming::OldNames.put(item)
          } else {
            item
          }
        }),
      )
    }
  }
  Json::object(record)
}

///|
/// The items of a list as they come into the drawing in place of `before`: one that is to be looked at
/// stays so until nothing of it is on a wall it was on. Of one with old names no part alone can be put
/// on something else, as the rest would no longer be known for old.
fn still_to_check(
  before : ArrayView[Json],
  items : ArrayView[Json],
) -> Json raise DrawingError {
  let known : Map[UInt64, Json] = Map([])
  for item in before {
    if stored_id(item) is Some(id) && !(naming(item) is Settled) {
      known[id] = item
    }
  }
  if known.is_empty() {
    return Json::array(items.to_owned())
  }
  Json::array(
    items.map(item => {
      guard stored_id(item) is Some(id) && known.get(id) is Some(old) else {
        return item
      }
      let was = picks_in(old)
      let now = picks_in(item)
      if was == now {
        // What it measured when it was saved is told until it is confirmed.
        let item = match (item, given(fields_in(old), "last_good")) {
          (Object(fields), Some(saved)) if fields.contains("last_good") &&
            fields.get("kind") == given(fields_in(old), "kind") => {
            let fields = fields.copy()
            fields["last_good"] = saved
            Json::object(fields)
          }
          _ => item
        }
        naming(old).put(item)
      } else if !now.iter().any(name => may_be_old(name) && was.contains(name)) {
        Naming::Settled.put(item)
      } else if naming(old) is OldNames {
        raise Invalid(OLD_NAMES)
      } else {
        naming(old).put(item)
      }
    }),
  )
}

///|
const OLD_NAMES : String = "it was saved by an earlier version of this page and its body isn't in the model now: its walls can't be told, so it can't be put on something else in part"

///|
/// The drawing with the present names when thing `id` still has old ones, which are to be known before
/// a part of it is put on something else.
fn Drawing::to_be_picked_again(
  self : Drawing,
  id : UInt64,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  let old = (d : Drawing) => {
    on_model
    .iter()
    .any(one => {
      d
      .stored(one.0)
      .iter()
      .any(item => stored_id(item) == Some(id) && naming(item) is OldNames)
    })
  }
  if !old(self) {
    return self
  }
  let now = self.with_present_names(bodies)
  require(!old(now), OLD_NAMES)
  now
}

///|
fn Drawing::any_naming(self : Drawing, which : (Naming) -> Bool) -> Bool {
  on_model
  .iter()
  .any(one => self.stored(one.0).iter().any(item => which(naming(item))))
}

///|
/// The view an item is in.
fn item_view(key : String, item : Json) -> UInt64? {
  if key == "views" {
    return stored_id(item)
  }
  match item {
    Object({ "view": String(id), .. }) => decode_id(id)
    Object(fields) => {
      for field in fields.values() {
        if item_view("", field) is Some(id) {
          return Some(id)
        }
      }
      None
    }
    _ => None
  }
}

///|
/// The drawing with the names of version 21.2 and earlier replaced by those of the same walls now, so
/// that it shows what it showed there. A dimension whose saved value only the other wall has goes
/// to that one: SolidCraft made it. All of these are to be looked at (`to_confirm`). What isn't on
/// the model as it is now keeps its names, to be asked again.
///
/// Before the first change of a design this is done without being asked (`walls_told`); a page that
/// has built the model calls it to spare building it twice.
pub fn Drawing::with_present_names(
  self : Drawing,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  if !self.any_naming(s => s is OldNames) {
    return self
  }
  let changes = []
  for one in on_model {
    let items = self.stored(one.0)
    if !items.iter().any(item => naming(item) is OldNames) {
      continue
    }
    changes.push(
      (
        one.0,
        Json::array(
          items.map(item => {
            if naming(item) is OldNames {
              self.item_of_today(one.0, item, bodies) catch {
                _ => item
              }
            } else {
              item
            }
          }),
        ),
      ),
    )
  }
  self.with_fields(changes, as_given=true)
}

///|
fn Drawing::item_of_today(
  self : Drawing,
  key : String,
  item : Json,
  bodies : Bodies,
) -> Json raise DrawingError {
  if item_view(key, item) is Some(id) {
    let view = self.resolve(id)
    guard self.sources.iter().find_first(s => s.id == view.source)
      is Some({ path: None, .. }) else {
      return item
    }
  }
  // Only sheet metal has old names, and with such a step suppressed a body doesn't tell.
  require(
    !bodies.model
    .features()
    .iter()
    .any(f => f.outcome is Suppressed && f.kind.has_prefix("sheet_")),
    "a step of sheet metal is suppressed",
  )
  // Where an old name fits several, or has a number, it is taken as it is: to be looked at all the same.
  let mut several = false
  let mut numbers = false
  let now = renamed_picks(item, (fields, name) => {
    let body = as_text(needed(fields, "body"), "a body")
    let feature = read_number_id(needed(fields, "origin_feature"))
    // Every placement of a body has the same names.
    guard bodies.parts
      .iter()
      .find_first(p => p.name == body && p.feature == feature)
      is Some(part) else {
      raise Invalid("body `\{body}` no longer exists")
    }
    let named = bodies.named(part)
    let numbered = named.number_until_21(name)
    if numbered {
      numbers = true
    }
    match named.named_until_21(name) {
      [] => {
        // What isn't there now, as its step is suppressed, may be the other wall when it comes back.
        require(
          !(named.is_sheet() && may_be_old(name)) ||
          named.find(name) is (One(_, ..) | Pieces(_)) ||
          named.find_face(name) is (One(_, ..) | Pieces(_)),
          "`\{name}` isn't in the model now",
        )
        name
      }
      [only] => only
      _ => {
        several = true
        name
      }
    }
  })
  if picks_in(now) == picks_in(item) {
    return if several ||
      (numbers && !(key == "dimensions" && self.surely_measures(item, bodies))) {
      Naming::ToCheck.put(item)
    } else {
      Naming::Settled.put(item)
    }
  }
  if key == "dimensions" {
    let saved = given(fields_in(item), "last_good")
    let was = self.value_of(now, bodies)
    // Version 21.2 couldn't measure it either, or its value is SolidCraft's.
    if was is None ||
      (
        same_value(saved, self.value_of(item, bodies)) &&
        !same_value(saved, was)
      ) {
      return Naming::ToCheck.put(item)
    }
  }
  Naming::ToCheck.put(now)
}

///|
/// Whether a dimension of version 21.2 or earlier, with numbers in its names, is surely on what these
/// name now. The design is as it was saved, so what it is on measures what it did: that must be so here,
/// and all else that may have had the numbers and measures the same must be at the same place of the
/// view, before or behind it.
fn Drawing::surely_measures(
  self : Drawing,
  item : Json,
  bodies : Bodies,
) -> Bool {
  try {
    let d = Dimension::read(item)
    let view = self.resolve(d.view)
    let bodies = self.source_bodies(view, () => Ok(bodies))
    // Raises where it couldn't be shown either.
    let named = bodies.measured(d, view)
    guard same_value(given(fields_in(item), "last_good"), Some(named.value)) else {
      return false
    }
    let old = { ..bodies, until_21: true, }
    let (read, _) = old.readings(
      () => old.measured_as_named(d, view),
      Invalid("too many edges"),
    )
    let meant = read.filter(one => {
      same_value(Some(Json::number(one.value)), Some(named.value))
    })
    !meant.is_empty() && meant.iter().all(one => one.same_on(named, view.basis))
  } catch {
    _ => false
  }
}

///|
fn fields_in(item : Json) -> Map[String, Json] {
  match item {
    Object(fields) => fields
    _ => Map([])
  }
}

///|
/// What a dimension measures, by its names alone.
fn Drawing::value_of(self : Drawing, item : Json, bodies : Bodies) -> Double? {
  try {
    let d = Dimension::read(item)
    let view = self.resolve(d.view)
    let found = self
      .source_bodies(view, () => Ok(bodies))
      .measured_as_named(d, view)
    Some(found.value)
  } catch {
    _ => None
  }
}

///|
/// Whether a dimension saved with the value `saved` still measures it.
fn same_value(saved : Json?, now : Double?) -> Bool {
  if (saved, now) is (Some(Number(saved, ..)), Some(now)) {
    (now - saved).abs() <= 1.0e-6 * fmax(1.0, saved.abs())
  } else {
    false
  }
}

///|
/// Something on a drawing that is to be looked at.
#derive(Eq, @debug.Debug)
pub(all) struct ToConfirm {
  id : UInt64
  /// `dimension`, `note`, `balloon`, `centre mark` and so on.
  what : String
  view : UInt64?
  why : String
  /// Not while what it is on isn't in the model: then it can only be picked again.
  can_confirm : Bool
  /// What a dimension measured when it was saved and measures now, in millimetres or radians, where
  /// that isn't the same. `why` says it, too.
  changed : (Double, Double?)?
}

///|
/// What has to be looked at once, because this page up to version 21.2 and SolidCraft named the walls
/// it is on differently. It is gone from here when it is confirmed or put on something else.
pub fn Drawing::to_confirm(
  self : Drawing,
  bodies? : Bodies,
) -> Array[ToConfirm] {
  let first = []
  let out = []
  for one in on_model {
    for item in self.stored(one.0) {
      if stored_id(item) is Some(id) && !(naming(item) is Settled) {
        let changed = if one.0 == "dimensions" && naming(item) is ToCheck {
          bodies.bind(bodies => self.changed_value(item, bodies))
        } else {
          None
        }
        let list = if changed is None { out } else { first }
        let said = changed.map(c => c.1).unwrap_or("")
        list.push({
          id,
          what: one.1,
          view: item_view(one.0, item),
          why: if naming(item) is OldNames {
            "the \{one.1} \{encode_id(id)} was on a wall that SolidCraft and earlier versions of this page named differently, and the drawing was saved by an earlier version of this page or changed there: that wall isn't in the model now, so pick again"
          } else if picks_in(item).iter().any(has_a_number) {
            "the \{one.1} \{encode_id(id)} is on something that has only a number, or on a wall of a pocket, which earlier versions of this page counted or named differently, and the drawing was saved by an earlier version of this page or changed there: check that it is on what you mean, then confirm it or pick again\{said}"
          } else {
            "the \{one.1} \{encode_id(id)} is on a wall of a pocket that SolidCraft and earlier versions of this page named differently, and the drawing was saved by an earlier version of this page or changed there: check that it is on the wall you mean, then confirm it or pick again\{said}"
          },
          can_confirm: naming(item) is ToCheck,
          changed: changed.map(c => c.0),
        })
      }
    }
  }
  first.append(out)
  first
}

///|
/// What a dimension that is to be looked at measured when it was saved and what it does now, and that in
/// words, unless that is the same.
fn Drawing::changed_value(
  self : Drawing,
  item : Json,
  bodies : Bodies,
) -> ((Double, Double?), String)? {
  guard given(fields_in(item), "last_good") is Some(Number(was, ..) as saved) else {
    return None
  }
  let now = self.value_of(item, bodies)
  if same_value(Some(saved), now) {
    return None
  }
  let shown = (value : Double) => {
    try {
      let d = Dimension::read(item)
      let style = self.number_style(d, bodies.unit)
      if d.kind.is_angle() {
        style.angle(value)
      } else {
        d.kind.prefix() + style.length(value)
      }
    } catch {
      _ => "\{value}"
    }
  }
  let words = match now {
    Some(now) => {
      let (a, b) = (shown(was), shown(now))
      if a == b {
        " (it measured \{was}, here \{now})"
      } else {
        " (it was \{a}, here it is \{b})"
      }
    }
    None => " (it was \{shown(was)}, here it can't be measured)"
  }
  Some(((was, now), words))
}

///|
/// The drawing with the things of these ids confirmed: they are on the walls that were meant.
///
/// `bodies`: a dimension that measures something else than when it was saved keeps what it measures now.
pub fn Drawing::confirm(
  self : Drawing,
  ids : ArrayView[UInt64],
  bodies? : Bodies,
) -> Drawing raise DrawingError {
  let changes = []
  for one in on_model {
    let items = self.stored(one.0)
    let own = item => stored_id(item) is Some(id) && ids.contains(id)
    if items.iter().any(item => own(item) && naming(item) is ToCheck) {
      changes.push(
        (
          one.0,
          Json::array(
            items.map(item => {
              if own(item) && naming(item) is ToCheck {
                Naming::Settled.put(
                  match (one.0, bodies, item) {
                    ("dimensions", Some(bodies), Object(fields)) =>
                      match self.changed_value(item, bodies) {
                        Some(((_, Some(now)), _)) => {
                          let fields = fields.copy()
                          fields["last_good"] = number(now)
                          Json::object(fields)
                        }
                        _ => item
                      }
                    _ => item
                  },
                )
              } else {
                item
              }
            }),
          ),
        ),
      )
    }
  }
  if changes.is_empty() {
    raise Invalid(
      "nothing here can be confirmed: it isn't on this drawing's list, or its body isn't in the model now",
    )
  }
  self.with_fields(changes, as_given=true)
}

///|
/// How many things still have old names.
fn Drawing::old_names(self : Drawing) -> Int32 {
  on_model
  .iter()
  .map(one => {
    self.stored(one.0).iter().filter(item => naming(item) is OldNames).count()
  })
  .fold(init=0, (a, b) => a + b)
}

///|
/// No change of a design's model can come before its drawings' walls are told, whoever makes it.
fn init {
  @design.tell_walls_by(walls_told)
}

///|
/// The drawings of `design` with the present names of the walls they are on. None when no name is an
/// old one, which is known without the bodies, or when the model can't be built.
fn walls_told(design : @design.Design) -> @design.ToldWalls? {
  try {
    let stored = design.drawings()
    let read = stored.map(json => {
      Some(
        drawings_in(Json::array([json]), files=part => {
          design.blob(part) catch {
            e => raise Invalid(e.to_string())
          }
        })[0],
      ) catch {
        _ => None
      }
    })
    let old = (d : Drawing?) => d is Some(d) && d.any_naming(s => s is OldNames)
    if !read.any(old) {
      return None
    }
    let model = @build.Model::of(design)
    model.update()
    let bodies = Bodies::of(model)
    let files = []
    let mut incomplete = false
    let drawings = read.mapi((i, d) => {
      if old(d) && d is Some(d) {
        files.append(d.files())
        let d = d.with_present_names(bodies)
        if d.any_naming(s => s is OldNames) {
          incomplete = true
        }
        d.to_json()
      } else {
        stored[i]
      }
    })
    Some({ drawings, files, incomplete, })
  } catch {
    _ => None
  }
}
