// The material a body's mass is worked out with, and its density. Ported from
// `resolved_body_material`, `body_material` and `BodyCreators` of `crates/doc/src/document.rs`.

///|
/// The library of materials and their densities, in g/cm³.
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
/// The largest density a material may have.
const MAX_DENSITY : Double = 1000.0

///|
fn alike(a : String, b : String) -> Bool {
  a.length() == b.length() &&
  a
  .iter()
  .zip(b.iter())
  .all(p => p.0.to_ascii_lowercase() == p.1.to_ascii_lowercase())
}

///|
/// A material as the library or the design spells it, with its density; the default one when
/// it isn't known or has no density that can be used.
fn Tree::known_material(self : Tree, set : String?) -> (String, Double) {
  guard set is Some(set) else { return library[0] }
  let name = set.trim().to_owned()
  if library.iter().find_first(m => alike(m.0, name)) is Some(found) {
    return found
  }
  match
    objects(self.root, "user_materials")
    .iter()
    .find_first(m => alike(text_at(m, "name"), name)) {
    Some({ "density": Number(density, ..), .. } as own) if density > 0.0 &&
      density <= MAX_DENSITY => (text_at(own, "name"), density)
    _ => library[0]
  }
}

///|
fn Tree::material(
  self : Tree,
  body : String,
) -> (String, Double) raise BomError {
  if self.known.get(body) is Some(found) {
    return found
  }
  let budget = Ref(Int32::max(self.features.length() * 8, 64))
  let found = self.known_material(self.set_material(body, body, [], budget))
  self.known[body] = found
  found
}

///|
/// The material set on a body, or on the one it was copied from; none when several seeds differ.
fn Tree::set_material(
  self : Tree,
  body : String,
  root : String,
  visited : Array[String],
  budget : Ref[Int32],
) -> String? raise BomError {
  if self.materials.get(body) is Some(String(set)) {
    return Some(set)
  }
  if budget.val == 0 || visited.length() >= self.features.length() {
    return None
  }
  budget.val -= 1
  let mut found : String? = None
  for seed in self.copied_from(body) {
    if seed == root || visited.contains(seed) {
      return None
    }
    guard self.set_material(seed, root, [..visited, seed], budget) is Some(set) else {
      return None
    }
    match found {
      Some(first) if !alike(first, set) => return None
      Some(_) => ()
      None => found = Some(set)
    }
  }
  found
}

///|
/// The texts of a list; what isn't a text reads as an empty one.
fn names_in(fields : Map[String, Json], key : String) -> Array[String] {
  match fields.get(key) {
    Some(Array(all)) => all.map(n => if n is String(n) { n } else { "" })
    _ => []
  }
}

///|
/// The last step that is on and made `body`, and which of its bodies that is.
fn Tree::made_by(self : Tree, body : String) -> (Map[String, Json], Int32)? {
  if self.makers.is_empty() {
    for f in self.features.rev() {
      if f.get("suppressed") == Some(true) {
        continue
      }
      for slot, name in names_in(f, "body_names") {
        if !self.makers.contains(name) {
          self.makers[name] = (f, slot)
        }
      }
    }
  }
  self.makers.get(body)
}

///|
/// The bodies that a body copies: one, or all that a joined pattern or mirror made it of.
fn Tree::copied_from(
  self : Tree,
  body : String,
) -> Array[String] raise BomError {
  guard !body.is_empty() && self.made_by(body) is Some((f, at)) else {
    return []
  }
  let made = names_in(f, "body_names")
  let seeds = names_in(f, "bodies")
  let one = (i : Int32) => {
    match seeds.get(i) {
      Some(seed) if seed != body => [seed]
      _ => []
    }
  }
  let all = () => if seeds.contains(body) { [] } else { seeds }
  match text_at(f, "type") {
    "pattern" if !seeds.is_empty() &&
      items_at(f, "components").is_empty() &&
      items_at(f, "occurrences").is_empty() =>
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
      if !items_at(f, "body_features").is_empty() && !self.materials.is_empty() {
        raise NotYet(
          "the material of the body \"\{body}\", a copy of the bodies of a step",
        )
      }
      one(at)
    }
    _ => []
  }
}

///|
/// The step that made `body` as a copy of a body picked at a placement, that body and the
/// placement's path; none for any other body and for copies that were joined.
fn Tree::placed_copy(
  self : Tree,
  body : String,
) -> (Map[String, Json], String, Array[UInt64])? {
  guard self.made_by(body) is Some((f, at)) else { return None }
  let seeds = names_in(f, "bodies")
  let i = match text_at(f, "type") {
    "pattern" if !seeds.is_empty() &&
      f.get("join") != Some(true) &&
      items_at(f, "components").is_empty() &&
      items_at(f, "occurrences").is_empty() => {
      let made = names_in(f, "body_names").length()
      let per = made / seeds.length()
      if per == 0 || made % seeds.length() != 0 {
        return None
      }
      at / per
    }
    "mirror" if f.get("combine") != Some(true) => at
    _ => return None
  }
  guard seeds.get(i) is Some(seed) && seed != body else { return None }
  guard items_at(f, "placements").get(i) is Some(Array(path)) &&
    !path.is_empty() else {
    return None
  }
  Some((f, seed, path.map(id => whole(Some(id)).unwrap_or(0))))
}
