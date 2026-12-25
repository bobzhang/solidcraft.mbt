// The materials that a link's bodies take from their design. Ported from `body_material` and
// `copy_material_sources` of `crates/doc/src/document.rs` and `inherit_material` of
// `crates/engine/src/cmd/component_link.rs`.

///|
/// The library of materials.
let library : ReadOnlyArray[String] = [
  "Default", "Steel", "Stainless Steel", "Aluminum", "Brass", "Copper", "Titanium",
  "Cast Iron", "ABS Plastic", "PLA", "Nylon", "Polycarbonate", "Oak", "Glass",
]

///|
/// The most materials of its own a design may have.
const MAX_OWN_MATERIALS : Int32 = 1000

///|
/// A body's material, with its definition where the design made it itself.
priv struct Given {
  name : String
  own : Map[String, Json]?
}

///|
fn alike(a : String, b : String) -> Bool {
  a.to_lower() == b.to_lower()
}

///|
fn from_library(name : String) -> String? {
  let name = name.trim().to_owned()
  library.iter().find_first(m => alike(m, name))
}

///|
fn Tree::own_material(self : Tree, name : String) -> Map[String, Json]? {
  let name = name.trim().to_owned()
  objects(self.root, "user_materials")
  .iter()
  .find_first(m => alike(text_at(m, "name"), name))
}

///|
/// The material a body's mass is worked out with: the one set on it, or the one of the body it
/// was copied from. One that isn't known, or has no density that can be used, is Default.
fn Tree::material_of(
  self : Tree,
  body : String,
) -> Given raise @timeline.Refused {
  let fallback : Given = { name: "Default", own: None, }
  guard self.set_material(body, body, []) is Some(set) else { return fallback }
  if from_library(set) is Some(name) {
    return { name, own: None, }
  }
  match self.own_material(set) {
    Some({ "density": Number(density, ..), .. } as own) if density > 0.0 &&
      density <= 1000.0 => { name: text_at(own, "name"), own: Some(own), }
    _ => fallback
  }
}

///|
fn Tree::set_material(
  self : Tree,
  body : String,
  root : String,
  visited : Array[String],
) -> String? raise @timeline.Refused {
  if fields_of(self.root, "materials").get(body) is Some(String(set)) {
    return Some(set)
  }
  if visited.length() > MAX_DEPTH {
    return None
  }
  let mut found : String? = None
  for seed in self.copied_from(body) {
    if seed == root || visited.contains(seed) {
      return None
    }
    guard self.set_material(seed, root, [..visited, body]) is Some(set) else {
      return None
    }
    match found {
      Some(first) if !alike(first, set) => return None
      None => found = Some(set)
      _ => ()
    }
  }
  found
}

///|
/// The bodies that a body copies: one, or all that a joined pattern or mirror made it of.
fn Tree::copied_from(
  self : Tree,
  body : String,
) -> Array[String] raise @timeline.Refused {
  let names = (f : Map[String, Json], key : String) => {
    match f.get(key) {
      Some(Array(all)) => all.map(n => if n is String(n) { n } else { "" })
      _ => []
    }
  }
  let features = self.features()
  let shown = match whole(self.root.get("marker")) {
    Some(n) if n < features.length().to_uint64() =>
      features[:n.to_int()].to_owned()
    _ => features
  }
  for f in shown.rev() {
    if f.get("suppressed") == Some(true) {
      continue
    }
    let made = names(f, "body_names")
    guard made.search(body) is Some(at) else { continue }
    let seeds = names(f, "bodies")
    let one = (i : Int32) => {
      match seeds.get(i) {
        Some(seed) if seed != body => [seed]
        _ => []
      }
    }
    let all = () => if seeds.contains(body) { [] } else { seeds }
    return match text_at(f, "type") {
      "pattern" if !seeds.is_empty() &&
        names(f, "components").is_empty() &&
        names(f, "occurrences").is_empty() =>
        if seeds.length() == 1 {
          one(0)
        } else if f.get("join") == Some(true) {
          all()
        } else if made.length() % seeds.length() == 0 {
          one(at / (made.length() / seeds.length()))
        } else {
          []
        }
      "mirror" if !seeds.is_empty() =>
        if f.get("combine") != Some(true) {
          one(at)
        } else if seeds.length() == 1 {
          one(0)
        } else {
          all()
        }
      "move" if f.get("copy") == Some(true) => {
        if !names(f, "body_features").is_empty() &&
          !fields_of(self.root, "materials").is_empty() {
          refuse(
            "the material of `\{body}`, a copy of the bodies of a step, can't be told here yet",
          )
        }
        one(at)
      }
      _ => []
    }
  }
  []
}

///|
/// A number as SolidCraft writes it.
fn written_number(x : Double) -> String raise @timeline.Refused {
  if x != 0.0 && (x.abs() < 1.0e-5 || x.abs() >= 1.0e16) {
    refuse("a material with the number \{x} can't be linked here yet")
  }
  let text = x.to_string()
  if text.contains(".") || text.contains("e") {
    text
  } else {
    "\{text}.0"
  }
}

///|
fn[T] cant_take(
  m : Map[String, Json],
  what : String,
) -> T raise @timeline.Refused {
  refuse(
    "the material `\{text_at(m, "name")}` has \{what}: linking a design with it can't be done here yet",
  )
}

///|
/// A material as SolidCraft writes it, under `name`. Data that comes with one from a library isn't
/// covered.
fn written(
  m : Map[String, Json],
  name : String,
) -> String raise @timeline.Refused {
  let density = match m.get("density") {
    Some(Number(x, ..)) => x
    _ => cant_take(m, "no density")
  }
  let out = StringBuilder()
  out.write_string(
    "{\"name\":\{Json::string(name).stringify()},\"density\":\{written_number(density)}",
  )
  for key in m.keys() {
    if !["name", "density", "appearance"].contains(key) &&
      !(m.get(key) is Some(Null)) {
      cant_take(m, "a `\{key}`")
    }
  }
  if m.get("appearance") is Some(Object(look)) {
    for key in look.keys() {
      if !["name", "color", "opacity"].contains(key) &&
        !(look.get(key) is Some(Null)) {
        cant_take(m, "an appearance with a `\{key}`")
      }
    }
    guard look.get("color")
      is Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) else {
      cant_take(m, "a damaged colour")
    }
    let opacity = match look.get("opacity") {
      Some(Number(x, ..)) => x
      _ => 1.0
    }
    out.write_string(
      ",\"appearance\":{\"name\":\{Json::string(text_at(look, "name")).stringify()},\"color\":[\{r.to_int()},\{g.to_int()},\{b.to_int()}],\"opacity\":\{written_number(opacity)}}",
    )
  }
  out.write_string("}")
  out.to_string()
}

///|
/// What a link remembers a material of the design's own by; none for one of the library.
fn Tree::fingerprint(
  self : Tree,
  material : String,
) -> String? raise @timeline.Refused {
  if from_library(material) is Some(_) {
    return None
  }
  guard self.own_material(material) is Some(own) else { return None }
  Some(@design.file_digest(@utf8.encode(written(own, text_at(own, "name")))))
}

///|
/// A material's name without what a link added to tell it from another one.
fn linked_stem(name : String) -> String {
  let mut stem = name
  while stem.has_suffix(")") && stem.rev_find(" (linked ") is Some(i) {
    let digits = stem[i + 9:stem.length() - 1]
    guard !digits.is_empty() && digits.iter().all(c => c is ('0'..<='9')) else {
      break
    }
    stem = stem[:i].to_owned()
  }
  stem
}

///|
fn first_letters(name : String, most : Int32) -> String {
  String::from_array(name.iter().take(most).to_array())
}

///|
/// The name here of a material a linked body has: one of this design with the same name and
/// properties, else a copy of it, under a name of its own where this one has another by that name.
fn Tree::take_material(
  self : Tree,
  given : Given,
  previous : String?,
) -> String raise @timeline.Refused {
  guard given.own is Some(own) else { return given.name }
  let own_name = text_at(own, "name")
  let stem = linked_stem(own_name)
  let short = first_letters(stem, 64)
  let looks_like = written(own, "")
  let held = objects(self.root, "user_materials")
  for
    fits in (
      [
        name => alike(name, own_name),
        name => {
          alike(linked_stem(name), stem) ||
          (linked_stem(name) != name && alike(linked_stem(name), short))
        },
        name => previous is Some(p) && alike(name, p),
      ] : Array[(String) -> Bool]) {
    for m in held {
      if fits(text_at(m, "name")) && written(m, "") == looks_like {
        return text_at(m, "name")
      }
    }
  }
  if held.length() >= MAX_OWN_MATERIALS {
    refuse(
      "cannot inherit linked material: this design already has \{MAX_OWN_MATERIALS} custom materials",
    )
  }
  let taken = (name : String) => {
    from_library(name) is Some(_) || self.own_material(name) is Some(_)
  }
  let mut name = own_name
  let mut i = 1
  while taken(name) {
    name = "\{first_letters(own_name, 64)} (linked \{i})"
    i += 1
  }
  let copy = own.copy()
  copy["name"] = Json::string(name)
  self.root["user_materials"] = Json::array(
    [..held.map(m => Json::object(m)), Json::object(copy)],
  )
  name
}

///|
/// The copies of materials that links made and hold.
fn Tree::linked_materials(self : Tree) -> Set[String] {
  let out = Set([])
  for _, link in fields_of(self.root, "links") {
    guard link is Object(link) else { continue }
    for took in objects(link, "inherited") {
      let name = text_at(took, "material")
      if linked_stem(name) != name {
        out.insert(name.to_lower())
      }
    }
  }
  out
}

///|
/// Without the copies among `held` that nothing uses any more.
fn Tree::drop_materials(self : Tree, held : Set[String]) -> Unit {
  if held.is_empty() {
    return
  }
  let used : Set[String] = Set([])
  for _, name in fields_of(self.root, "materials") {
    if name is String(name) {
      used.insert(name.to_lower())
    }
  }
  for name in self.linked_materials() {
    used.insert(name)
  }
  // A table of configurations may name it too.
  let configs = Json::object(fields_of(self.root, "configs"))
    .stringify()
    .to_lower()
  let all = objects(self.root, "user_materials")
  let left = all.filter(m => {
    let name = text_at(m, "name").to_lower()
    linked_stem(name) == name ||
    !held.contains(name) ||
    used.contains(name) ||
    configs.contains(name)
  })
  if left.is_empty() {
    self.root.remove("user_materials")
  } else if left.length() < all.length() {
    self.root["user_materials"] = Json::array(left.map(m => Json::object(m)))
  }
}
