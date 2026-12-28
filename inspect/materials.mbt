// Ported from crates/doc/src/document.rs (`body_material`, `resolved_body_material`,
// `BodyCreators`) and crates/doc/embedded/assets/materials/library.rs: what each body is made of.

///|
/// Densities in g/cm³.
let library : ReadOnlyArray[(String, Double)] = [
  ("Default", 1.29),
  ("Steel", 7.85),
  ("Stainless Steel", 8.0),
  ("Aluminum", 2.70),
  ("Brass", 8.50),
  ("Copper", 8.96),
  ("Titanium", 4.43),
  ("Cast Iron", 7.20),
  ("ABS Plastic", 1.06),
  ("PLA", 1.24),
  ("Nylon", 1.14),
  ("Polycarbonate", 1.20),
  ("Oak", 0.75),
  ("Glass", 2.50),
]

///|
const MAX_DENSITY : Double = 1000.0

///|
/// The materials of a design's bodies.
struct Materials {
  assigned : Map[String, String]
  own : Array[(String, Double)]
  massless : Set[String]
  features : Array[Map[String, Json]]
  /// The last feature that made each body, and which of its bodies it is.
  makers : Map[String, (Int32, Int32)]
  occurrences : Bool
}

///|
fn list_at(fields : Map[String, Json], key : String) -> Array[Json] {
  match fields.get(key) {
    Some(Array(items)) => items
    _ => []
  }
}

///|
fn texts_at(fields : Map[String, Json], key : String) -> Array[String] {
  list_at(fields, key).filter_map(item => {
    match item {
      String(text) => Some(text)
      _ => None
    }
  })
}

///|
fn numbers_at(fields : Map[String, Json], key : String) -> Array[Double] {
  list_at(fields, key).filter_map(item => {
    match item {
      Number(n, ..) => Some(n)
      _ => None
    }
  })
}

///|
fn text_at(fields : Map[String, Json], key : String) -> String {
  match fields.get(key) {
    Some(String(text)) => text
    _ => ""
  }
}

///|
fn yes(fields : Map[String, Json], key : String) -> Bool {
  fields.get(key) is Some(True)
}

///|
fn alike(a : String, b : String) -> Bool {
  a.trim().to_owned().to_lower() == b.trim().to_owned().to_lower()
}

///|
/// A material as the library or the design spells it; `None` when neither has it.
pub fn Materials::spelled(self : Materials, name : String) -> String? {
  self.named(name).map(m => m.0)
}

///|
pub fn Materials::of(model : @build.Model) -> Materials raise Refused {
  let root = model.design.root() catch { e => raise Refused(e.to_string()) }
  let features = []
  let before = model.marker()
  for item in list_at(root, "features") {
    if features.length() < before && item is Object(fields) {
      features.push(fields)
    }
  }
  let makers = Map([])
  for i in 0..<features.length() {
    let place = features.length() - 1 - i
    if yes(features[place], "suppressed") {
      continue
    }
    for slot, name in texts_at(features[place], "body_names") {
      if !makers.contains(name) {
        makers[name] = (place, slot)
      }
    }
  }
  let assigned = Map([])
  if root.get("materials") is Some(Object(fields)) {
    for body, material in fields {
      if material is String(name) {
        assigned[body] = name
      }
    }
  }
  let own = list_at(root, "user_materials").filter_map(item => {
    match item {
      Object({ "name": String(name), "density": Number(density, ..), .. }) =>
        Some((name, density))
      _ => None
    }
  })
  {
    assigned,
    own,
    massless: Set::from_array(texts_at(root, "massless_bodies")),
    features,
    makers,
    occurrences: !list_at(root, "occurrences").is_empty(),
  }
}

///|
/// Whether the body counts in the mass (`body.mass`).
pub fn Materials::adds_mass(self : Materials, body : String) -> Bool {
  !self.massless.contains(body)
}

///|
/// A material as the library or the design spells it, with its density in g/cm³; none for a name
/// that is neither's, or without a density that can be.
fn Materials::named(self : Materials, name : String) -> (String, Double)? {
  if library.iter().find_first(m => alike(m.0, name)) is Some(found) {
    return Some(found)
  }
  guard self.own.iter().find_first(m => alike(m.0, name)) is Some(found) else {
    return None
  }
  if found.1 > 0.0 && found.1 <= MAX_DENSITY {
    Some(found)
  } else {
    None
  }
}

///|
/// What a body weighs as, by its own name (not its name at a place): its material and that one's
/// density in g/cm³. A copy is made of what it was copied from unless it was given its own.
pub fn Materials::body(self : Materials, body : String) -> (String, Double) {
  let name = match self.assigned.get(body) {
    Some(name) => Some(name)
    None => {
      let most = if self.features.length() > 8 {
        self.features.length() * 8
      } else {
        64
      }
      self.inherited(body, body, [], Ref(most))
    }
  }
  match name {
    Some(name) => self.named(name).unwrap_or(library[0])
    None => library[0]
  }
}

///|
fn Materials::inherited(
  self : Materials,
  current : String,
  root : String,
  visited : Array[String],
  budget : Ref[Int32],
) -> String? {
  if budget.val == 0 || visited.length() >= self.features.length() {
    return None
  }
  budget.val -= 1
  let mut found : String? = None
  for seed in self.sources(current) {
    guard self.seed(seed, root, visited, budget) is Some(material) else {
      return None
    }
    match found {
      None => found = Some(material)
      Some(first) => if !alike(first, material) { return None }
    }
  }
  found
}

///|
fn Materials::seed(
  self : Materials,
  seed : String,
  root : String,
  visited : Array[String],
  budget : Ref[Int32],
) -> String? {
  if seed == root || visited.contains(seed) {
    return None
  }
  if self.assigned.get(seed) is Some(name) {
    return Some(name)
  }
  visited.push(seed)
  let found = self.inherited(seed, root, visited, budget)
  visited.pop() |> ignore
  found
}

///|
/// The same bodies with other materials given to them.
pub fn Materials::with_assigned(
  self : Materials,
  assigned : Map[String, String],
) -> Materials {
  { ..self, assigned, }
}

///|
/// The bodies a body has its material from while it has none of its own: those it is a copy of.
pub fn Materials::copied_from(self : Materials, body : String) -> Array[String] {
  self.sources(body)
}

///|
/// The bodies a body is a copy of; more than one where copies of several were joined.
fn Materials::sources(self : Materials, body : String) -> Array[String] {
  guard !body.is_empty() && self.makers.get(body) is Some((place, slot)) else {
    return []
  }
  let fields = self.features[place]
  let bodies = texts_at(fields, "bodies")
  let one = (at : Int32) => {
    match bodies.get(at) {
      Some(name) if name != body => [name]
      _ => []
    }
  }
  let all = () => if bodies.contains(body) { [] } else { bodies }
  match text_at(fields, "type") {
    "pattern" if !bodies.is_empty() &&
      list_at(fields, "components").is_empty() &&
      list_at(fields, "occurrences").is_empty() => {
      let made = texts_at(fields, "body_names").length()
      if bodies.length() == 1 {
        one(0)
      } else if yes(fields, "join") {
        all()
      } else if made % bodies.length() == 0 {
        one(slot / (made / bodies.length()))
      } else {
        []
      }
    }
    "mirror" if !bodies.is_empty() =>
      if !yes(fields, "combine") {
        one(slot)
      } else if bodies.length() == 1 {
        one(0)
      } else {
        all()
      }
    "move" if yes(fields, "copy") => {
      let of = numbers_at(fields, "body_features")
      if of.is_empty() {
        return one(slot)
      }
      let made = texts_at(fields, "body_names").length()
      match self.moved(place, bodies, of) {
        Some(seeds) if seeds.length() <= made =>
          match seeds.get(slot) {
            Some(name) if name != body => [name]
            _ => []
          }
        _ => []
      }
    }
    _ => []
  }
}

///|
/// The bodies a moved copy of features' bodies is of, in the order it takes them
/// (`move_copy_seeds`). None when one named may be another component's.
fn Materials::moved(
  self : Materials,
  before : Int32,
  bodies : Array[String],
  of : Array[Double],
) -> Array[String]? {
  let live : Array[String] = []
  let seen : Set[String] = Set([])
  let made : Map[Double, Array[String]] = Map([])
  let resolve = (names : Array[String], features : Array[Double]) => {
    let out = []
    for name in names {
      if live.contains(name) && !out.contains(name) {
        out.push(name)
      }
    }
    for id in features {
      if made.get(id) is Some(owned) {
        for name in live {
          if owned.contains(name) && !out.contains(name) {
            out.push(name)
          }
        }
      }
    }
    out
  }
  for i in 0..<before {
    let fields = self.features[i]
    let names = [
      ..texts_at(fields, "body_names"),
      ..texts_at(fields, "kept_names"),
    ].filter(name => !name.is_empty())
    for name in names {
      seen.insert(name)
    }
    if yes(fields, "suppressed") {
      continue
    }
    let kind = text_at(fields, "type")
    let target = text_at(fields, "target")
    let gone = match kind {
      "remove" =>
        resolve(texts_at(fields, "bodies"), numbers_at(fields, "body_features"))
      "combine" if !yes(fields, "keep_tools") =>
        resolve(texts_at(fields, "tools"), numbers_at(fields, "tool_features"))
      "boundary_fill" if yes(fields, "remove_tools") =>
        resolve(texts_at(fields, "tools"), numbers_at(fields, "tool_features"))
      _ => []
    }
    live.retain(name => {
      !gone.contains(name) || (kind == "combine" && name == target)
    })
    let owned = []
    for name in names {
      if !live.contains(name) {
        live.push(name)
      }
      if !owned.contains(name) {
        owned.push(name)
      }
    }
    let body = text_at(fields, "body")
    let changed = match kind {
      "combine" => [target]
      "split" => [body]
      "move" | "scale" | "align" if owned.is_empty() &&
        !(kind == "move" && yes(fields, "copy")) =>
        resolve(texts_at(fields, "bodies"), numbers_at(fields, "body_features"))
      "fillet"
      | "chamfer"
      | "shell"
      | "draft"
      | "offset_face"
      | "sheet_perforate" if owned.is_empty() => [body]
      _ => []
    }
    for name in changed {
      if live.contains(name) && !owned.contains(name) {
        owned.push(name)
      }
    }
    if !owned.is_empty() && fields.get("id") is Some(Number(id, ..)) {
      made[id] = owned
    }
  }
  if self.occurrences && bodies.iter().any(name => !seen.contains(name)) {
    return None
  }
  Some(resolve(bodies, of))
}
