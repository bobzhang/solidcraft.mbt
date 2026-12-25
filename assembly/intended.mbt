// Pairs of parts that touch or overlap by design, such as a plug in its socket, saved with the
// reason: `inspect` tells them from the clashes to fix. Ported from
// `crates/engine/src/cmd/intended_contacts.rs`.

///|
/// The most pairs a design saves.
const MOST_PAIRS = 10000

///|
/// The longest reason, in characters.
const LONGEST_REASON = 500

///|
/// A body by its name, or an occurrence with every body under it.
#derive(Eq, Debug)
pub(all) enum Side {
  Body(String)
  Occurrence(UInt64)
  /// A body that is gone, while another one has its name now: it is no body of the design.
  GoneBody(String)
}

///|
#derive(Eq, Debug)
pub(all) struct Intended {
  a : Side
  b : Side
  reason : String
}

///|
/// A side as the design shows it now.
#derive(Eq, Debug)
pub(all) struct Shown {
  side : Side
  name : String
  /// Whether the design still has it: a pair with a side that is gone matches nothing.
  found : Bool
}

///|
fn[T] refuse(why : String) -> T raise @timeline.Refused {
  raise @timeline.Refused::Refused(why)
}

///|
fn root_of(model : @build.Model) -> Map[String, Json] raise @timeline.Refused {
  model.design.root() catch {
    e => refuse(@timeline.said(e))
  }
}

///|
fn items(of : Map[String, Json], name : String) -> Array[Json] {
  if of.get(name) is Some(Array(items)) {
    items
  } else {
    []
  }
}

///|
fn whole(value : Json) -> UInt64? {
  match value {
    Number(x, ..) if x >= 0.0 && x < 9.0e15 && x.floor() == x =>
      Some(x.to_uint64())
    _ => None
  }
}

///|
fn Side::read(value : Json) -> Side? {
  match value {
    { "body": String(name), .. } => Some(Body(name))
    { "gone_body": String(name), .. } => Some(GoneBody(name))
    { "occurrence": id, .. } => whole(id).map(id => Occurrence(id))
    _ => None
  }
}

///|
fn Side::to_json(self : Side) -> Json {
  match self {
    Body(name) => { "body": Json::string(name) }
    GoneBody(name) => { "gone_body": Json::string(name) }
    Occurrence(id) =>
      { "occurrence": Json::number(id.to_double(), repr=id.to_string()) }
  }
}

///|
fn saved_in(root : Map[String, Json]) -> Array[Intended] {
  guard root.get("assembly") is Some(Object(assembly)) else { return [] }
  items(assembly, "intended_contacts").filter_map(pair => {
    guard pair is Object({ "a": a, "b": b, "reason": String(reason), .. }) &&
      Side::read(a) is Some(a) &&
      Side::read(b) is Some(b) else {
      return None
    }
    Some({ a, b, reason, })
  })
}

///|
fn write(
  model : @build.Model,
  root : Map[String, Json],
  pairs : Array[Intended],
) -> Unit raise {
  let assembly = match root.get("assembly") {
    Some(Object(assembly)) => assembly.copy()
    _ => Map([])
  }
  if pairs.is_empty() {
    assembly.remove("intended_contacts")
  } else {
    assembly["intended_contacts"] = Json::array(
      pairs.map(p => {
        Json::object({
          "a": p.a.to_json(),
          "b": p.b.to_json(),
          "reason": Json::string(p.reason),
        })
      }),
    )
  }
  if assembly.is_empty() {
    root.remove("assembly")
  } else {
    root["assembly"] = Json::object(assembly)
  }
  model.design.take_root(root)
}

///|
/// The pairs the design has, in the order they were saved.
pub fn intended_contacts(
  model : @build.Model,
) -> Array[Intended] raise @timeline.Refused {
  saved_in(root_of(model))
}

///|
/// A side as the design shows it now.
pub fn shown(
  model : @build.Model,
  side : Side,
) -> Shown raise @timeline.Refused {
  match side {
    Body(name) =>
      { side, name, found: model.bodies().any(b => b.title == name), }
    GoneBody(name) => { side, name, found: false, }
    Occurrence(id) => {
      let mut name = None
      for o in items(root_of(model), "occurrences") {
        if o is Object({ "id": n, "name": String(its), .. }) &&
          whole(n) == Some(id) {
          name = Some(its)
          break
        }
      }
      { side, name: name.unwrap_or(""), found: name is Some(_), }
    }
  }
}

///|
/// What names a body, or an occurrence by its id or name. A body's name comes first.
fn side_of(
  model : @build.Model,
  given : Json,
  key : String,
) -> Side raise @timeline.Refused {
  if given is String(name) && model.bodies().any(b => b.title == name) {
    return Body(name)
  }
  match occurrence_of(model, given) {
    Some(0) => refuse("the root is not an occurrence")
    Some(id) => Occurrence(id)
    None =>
      refuse(
        "`\{key}`: \{given.stringify()} is neither a body nor an occurrence",
      )
  }
}

///|
/// An occurrence by its id or name, the first of a component of that name, or a path of names and
/// ids with `/` between.
fn occurrence_of(
  model : @build.Model,
  given : Json,
) -> UInt64? raise @timeline.Refused {
  let key = match given {
    Number(n, repr~) =>
      match whole(given) {
        Some(id) => id.to_string()
        None => repr.unwrap_or(n.to_string())
      }
    String(key) => key
    _ => return None
  }
  if key == "0" || key.to_lower() == "root" {
    return Some(0)
  }
  let setting = model.joint_setting() catch { e => refuse(@timeline.said(e)) }
  let placed = setting.parts.filter(p => !setting.inactive.contains(p.id))
  let is_it = (p : @joints.Part, key : String) => {
    p.id.to_string() == key || p.name == key
  }
  if placed.iter().find_first(p => is_it(p, key)) is Some(p) {
    return Some(p.id)
  }
  let components = model.components()
  let component = match
    components.iter().find_first(c => c.id.to_string() == key) {
    Some(c) => Some(c.id)
    None =>
      match components.filter(c => c.name == key) {
        [c] => Some(c.id)
        _ => None
      }
  }
  if component is Some(component) {
    return placed
      .iter()
      .find_first(p => p.component == component)
      .map(p => p.id)
  }
  if !key.contains("/") {
    return None
  }
  let mut above = 0UL
  let mut found = None
  for step in key.split("/") {
    let step = step.to_owned()
    guard placed.iter().find_first(p => is_it(p, step) && p.parent == above)
      is Some(p) else {
      return None
    }
    above = p.component
    found = Some(p.id)
  }
  found
}

///|
fn Intended::is_pair(self : Intended, a : Side, b : Side) -> Bool {
  (self.a == a && self.b == b) || (self.a == b && self.b == a)
}

///|
/// Save that two parts are meant to meet, and why. A side is a body's name, or an occurrence's id
/// or name. A pair that is saved already takes the new reason: then true.
pub fn add_intended_contact(
  model : @build.Model,
  a : Json,
  b : Json,
  reason : String,
) -> (Intended, Bool) raise @timeline.Refused {
  let pair = (side_of(model, a, "a"), side_of(model, b, "b"))
  if pair.0 == pair.1 {
    refuse("`a` and `b` are the same part")
  }
  let reason = reason.trim().to_owned()
  if reason == "" {
    refuse("`reason` is required: why the two are meant to meet")
  }
  if reason.iter().count() > LONGEST_REASON {
    refuse("`reason` is longer than \{LONGEST_REASON} characters")
  }
  let root = root_of(model)
  let pairs = saved_in(root)
  let at = pairs.search_by(p => p.is_pair(pair.0, pair.1))
  let made : Intended = { a: pair.0, b: pair.1, reason, }
  match at {
    Some(i) => pairs[i] = { ..pairs[i], reason, }
    None => {
      if pairs.length() >= MOST_PAIRS {
        refuse("a design saves at most \{MOST_PAIRS} intended contacts")
      }
      pairs.push(made)
    }
  }
  @timeline.changing(model, () => {
    write(model, root, pairs)
    model.update()
  })
  (made, at is Some(_))
}

///|
/// Whether `given` names the saved side: a body by the name saved, an occurrence by the id saved
/// or by what names it now.
fn Side::is_named(
  self : Side,
  model : @build.Model,
  given : Json,
) -> Bool raise @timeline.Refused {
  match self {
    Body(name) | GoneBody(name) => given is String(text) && text == name
    Occurrence(id) =>
      whole(given) == Some(id) ||
      (given is String(text) && text == id.to_string()) ||
      occurrence_of(model, given) == Some(id)
  }
}

///|
/// Forget a pair, its sides in either order and named as `add_intended_contact` takes them; a side
/// the design no longer has by what was saved.
pub fn remove_intended_contact(
  model : @build.Model,
  a : Json,
  b : Json,
) -> Intended raise @timeline.Refused {
  let root = root_of(model)
  let pairs = saved_in(root)
  let live = (given : Json) => {
    Some(side_of(model, given, "")) catch {
      _ => None
    }
  }
  let live = (live(a), live(b))
  let named = (given : Json, live : Side?, side : Side) => {
    match live {
      Some(live) => live == side
      None => side.is_named(model, given)
    }
  }
  let mut at = None
  for i, p in pairs {
    if (named(a, live.0, p.a) && named(b, live.1, p.b)) ||
      (named(a, live.0, p.b) && named(b, live.1, p.a)) {
      at = Some(i)
      break
    }
  }
  if at is None {
    for i, p in pairs {
      if (p.a.is_named(model, a) && p.b.is_named(model, b)) ||
        (p.b.is_named(model, a) && p.a.is_named(model, b)) {
        at = Some(i)
        break
      }
    }
  }
  guard at is Some(at) else {
    refuse("that pair is not saved as an intended contact")
  }
  let gone = pairs.remove(at)
  @timeline.changing(model, () => {
    write(model, root, pairs)
    model.update()
  })
  gone
}
