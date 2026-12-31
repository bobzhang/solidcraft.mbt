// A design's structure as bills of materials read it, and what each of its definitions weighs
// and is made of. Ported from `Tree` of `crates/doc/src/bom.rs`.

///|
const MAX_PLACEMENT_DEPTH : Int32 = 64

///|
const MAX_PLACEMENTS : Int32 = 100_000

///|
/// How closely volumes agree however a solid was modelled.
const MEASURE_ACCURACY : Double = 1.0e-4

///|
/// One placement: its occurrence, and the component it places as it counts there.
priv struct Placed {
  occurrence : UInt64
  what : Member
}

///|
/// A body of a component, in the component's own frame.
priv struct Part {
  name : String
  /// The component of the step that made it.
  maker : UInt64
  /// None where it can't be measured.
  volume : () -> Double? raise BomError
  /// The volume of a sheet's perforation; the inner none where it can't be worked out.
  holes : Double??
  /// Whether the model has only the name of it, as its step can't be done yet.
  missing : Bool
}

///|
/// What one of a component weighs: grams, and how many bodies that is. None when a body in it
/// can't be measured.
type Weighed = (Double, Int32)?

///|
/// A design's structure, looked up once for all the lists made of it: make another after a
/// change.
struct Tree {
  root : Map[String, Json]
  features : Array[Map[String, Json]]
  materials : Map[String, Json]
  makers : Map[String, (Map[String, Json], Int32)]
  known : Map[String, (String, Double)]
  children : Map[UInt64, Array[Placed]]
  components : Map[UInt64, Map[String, Json]]
  bodies : Map[UInt64, Array[Part]]
  /// How many more of each part every placement of it stands for.
  copies : Map[UInt64, Int32]
  /// The components with a suppressed step of their own.
  suppressing : Set[UInt64]
  assemblies_off : Set[UInt64]
  weighed : Map[(UInt64, Holds), Weighed]
  made_of : Map[(UInt64, Holds), Array[String]]
  /// What one placement of each definition with a quantity counts.
  amounts : Map[UInt64, Amount?]
}

///|
fn whole(value : Json?) -> UInt64? {
  if value is Some(Number(n, ..)) && n >= 0 && n < 9007199254740992 {
    let id = n.to_uint64()
    if id.to_double() == n {
      return Some(id)
    }
  }
  None
}

///|
fn items_at(fields : Map[String, Json], name : String) -> Array[Json] {
  match fields.get(name) {
    Some(Array(items)) => items
    _ => []
  }
}

///|
fn objects(
  fields : Map[String, Json],
  name : String,
) -> Array[Map[String, Json]] {
  items_at(fields, name).filter_map(item => {
    if item is Object(item) {
      Some(item)
    } else {
      None
    }
  })
}

///|
fn fields_at(fields : Map[String, Json], name : String) -> Map[String, Json] {
  match fields.get(name) {
    Some(Object(inner)) => inner
    _ => Map([])
  }
}

///|
fn id_at(fields : Map[String, Json], name : String) -> UInt64 {
  whole(fields.get(name)).unwrap_or(0)
}

///|
fn text_at(fields : Map[String, Json], name : String) -> String {
  match fields.get(name) {
    Some(String(text)) => text
    _ => ""
  }
}

///|
/// A part property of a component or of the design; none when it is empty.
fn property(of : Map[String, Json], key : String) -> String? {
  match text_at(fields_at(of, "metadata"), key) {
    "" => None
    text => Some(text)
  }
}

///|
/// The steps before the marker.
fn steps_of(root : Map[String, Json]) -> Array[Map[String, Json]] {
  let all = objects(root, "features")
  match whole(root.get("marker")) {
    Some(n) if n < all.length().to_uint64() => all[:n.to_int()].to_owned()
    _ => all
  }
}

///|
/// The placements that place nothing: the copies of patterns that are off, and those the active
/// configuration leaves out.
fn inactive(root : Map[String, Json]) -> Set[UInt64] {
  let out = Set([])
  let marker = steps_of(root).length()
  for i, f in objects(root, "features") {
    if text_at(f, "type") == "pattern" &&
      (i >= marker || f.get("suppressed") == Some(true)) {
      for id in items_at(f, "occurrences") {
        out.insert(whole(Some(id)).unwrap_or(0))
      }
    }
  }
  let configs = fields_at(root, "configs")
  let left = items_at(configs, "suppressed_occurrences").map(id => {
    whole(Some(id)).unwrap_or(0)
  })
  for column in objects(configs, "columns") {
    let id = id_at(column, "suppress_occurrence")
    if left.contains(id) {
      out.insert(id)
    }
  }
  out
}

///|
/// The structure of a design with the bodies it has now.
pub fn Tree::of(model : @build.Model) -> Tree raise BomError {
  let design = model.design.copy() catch { e => raise Invalid("\{e}") }
  let root = design.root() catch { e => raise Invalid("\{e}") }
  let bodies = []
  let maker = Map([])
  for f in objects(root, "features") {
    maker[id_at(f, "id")] = id_at(f, "component")
  }
  // Holes made as a list are known where the body is shown.
  let holes = Map([])
  for body in model.bodies() {
    if body.holes is Some(h) && !holes.contains(body.name) {
      holes[body.name] = if h.unknown is Some(_) {
        None
      } else {
        Some(h.volume)
      }
    }
  }
  for body in model.own_bodies() {
    let volume = () => {
      if !body.not_final.is_empty() {
        raise BomError::NotYet(
          "the mass of the body \"\{body.name}\", which isn't built as the design says: \{body.not_final.join(" ")}",
        )
      }
      if body.shape.mesh is Some(mesh) {
        guard mesh.body().volume() is Some(volume) else {
          raise NotYet(
            "the mass of the body \"\{body.name}\", a mesh that isn't closed",
          )
        }
        return Some(volume.abs())
      }
      guard body.shape.brep is Some(brep) else {
        raise NotYet(
          "the mass of the body \"\{body.name}\", which couldn't be built",
        )
      }
      let found = @tess.measure(brep) catch {
        e =>
          raise NotYet("the mass of the body \"\{body.name}\": \{e.message()}")
      }
      if !body.is_surface() && !encloses(found) {
        raise NotYet(
          "the mass of the body \"\{body.name}\": its volume can't be worked out; its shape is probably faulty",
        )
      }
      Some(found.volume)
    }
    bodies.push(
      (
        body.component,
        Part::{
          name: body.name,
          maker: maker.get(body.feature).unwrap_or(0),
          volume,
          holes: holes.get(body.name),
          missing: body.not_final.any(why => why.has_prefix("It is not there")),
        },
      ),
    )
  }
  Tree::new(root, bodies, text => {
    design.quantity(text) catch {
      _ => raise Invalid("")
    }
  })
}

///|
fn Tree::new(
  root : Map[String, Json],
  own : Array[(UInt64, Part)],
  quantity : (String) -> (Double, Bool) raise BomError,
) -> Tree raise BomError {
  let off = inactive(root)
  let components = Map([])
  for c in objects(root, "components") {
    let id = id_at(c, "id")
    if !components.contains(id) {
      components[id] = c
    }
  }
  let children : Map[UInt64, Array[Placed]] = Map([])
  for o in objects(root, "occurrences") {
    if off.contains(id_at(o, "id")) {
      continue
    }
    let component = id_at(o, "component")
    let bom_type = match BomType::parse(text_at(o, "bom_type")) {
      Some(own) => own
      None =>
        components
        .get(component)
        .bind(c => property(c, "bom_type"))
        .bind(word => BomType::parse(word))
        .unwrap_or(Normal)
    }
    let placed = { occurrence: id_at(o, "id"), what: { component, bom_type, }, }
    let parent = id_at(o, "parent")
    match children.get(parent) {
      Some(all) => all.push(placed)
      None => children[parent] = [placed]
    }
  }
  let amounts = Map([])
  for id, c in components {
    if property(c, "bom_quantity") is Some(text) {
      amounts[id] = Some(
        match quantity(text) {
          (v, true) => Amount::Length(v)
          (v, false) => Pieces(v)
        },
      ) catch {
        _ => None
      }
    }
  }
  let tree = {
    root,
    features: steps_of(root),
    materials: fields_at(root, "materials"),
    makers: Map([]),
    known: Map([]),
    children,
    components,
    bodies: Map([]),
    copies: Map([]),
    suppressing: Set([]),
    assemblies_off: Set([]),
    weighed: Map([]),
    made_of: Map([]),
    amounts,
  }
  for body in tree.with_missing_copies(own) {
    match tree.bodies.get(body.0) {
      Some(all) => all.push(body.1)
      None => tree.bodies[body.0] = [body.1]
    }
  }
  tree.count_copies()
  tree.find_switched_off()
  tree
}

///|
/// The bodies with their components, where those a pattern or mirror copied through a placement
/// are known though the model couldn't make them: a copy joins the innermost component on the way
/// to where it was picked that, like all around it, is placed once, and is as large as its seed.
fn Tree::with_missing_copies(
  self : Tree,
  own : Array[(UInt64, Part)],
) -> Array[(UInt64, Part)] raise BomError {
  if !own.any(b => b.1.missing) {
    return own
  }
  let occurrences = objects(self.root, "occurrences")
  let known : Map[String, (UInt64, Part)] = Map([])
  let out = []
  for body in own {
    let (_, part) = body
    let mut body = body
    if part.missing && self.placed_copy(part.name) is Some((f, seed, path)) {
      let unclear = NotYet(
        "counting the body \"\{part.name}\", a copy that can't be made yet",
      )
      guard known.get(seed) is Some((seed_in, seed)) else { raise unclear }
      let mut at = 0UL
      let mut joins = 0UL
      let mut once = true
      for id in path {
        guard occurrences
          .iter()
          .find_first(o => id_at(o, "id") == id && id_at(o, "parent") == at)
          is Some(o) else {
          raise unclear
        }
        at = id_at(o, "component")
        once = once &&
          occurrences.filter(o => id_at(o, "component") == at).length() == 1
        if once {
          joins = at
        }
      }
      if at != seed_in {
        raise unclear
      }
      let volume = if self.unchanged_after(f) {
        seed.volume
      } else {
        part.volume
      }
      body = (joins, { ..part, volume, holes: seed.holes, })
    }
    known[part.name] = body
    out.push(body)
  }
  out
}

///|
/// Whether every step after `f` leaves the bodies there are as they are: it makes new ones or
/// copies some.
fn Tree::unchanged_after(self : Tree, f : Map[String, Json]) -> Bool {
  let id = id_at(f, "id")
  guard self.features.search_by(g => id_at(g, "id") == id) is Some(at) else {
    return false
  }
  self.features[at + 1:].all(g => {
    if g.get("suppressed") == Some(true) {
      return true
    }
    match text_at(g, "type") {
      "sketch" => true
      "pattern" =>
        !items_at(g, "bodies").is_empty() && g.get("join") != Some(true)
      "mirror" =>
        !items_at(g, "bodies").is_empty() && g.get("combine") != Some(true)
      "extrude"
      | "revolve"
      | "box"
      | "cylinder"
      | "cone"
      | "sphere"
      | "torus" => text_at(g, "operation") == "new_body"
      _ => false
    }
  })
}

///|
/// What a component places.
fn Tree::contents(self : Tree, id : UInt64) -> Array[Placed] {
  self.children.get(id).unwrap_or([])
}

///|
fn Tree::own_bodies(self : Tree, id : UInt64) -> Array[Part] {
  self.bodies.get(id).unwrap_or([])
}

///|
/// How many parts one placement of a component stands for.
fn Tree::per_placement(self : Tree, id : UInt64) -> Int32 {
  self.copies.get(id).unwrap_or(0) + 1
}

///|
/// The volume a body's offset makes of one: offsets that were written for a body before it was
/// moved into another component are in its geometry already.
fn Tree::scale(self : Tree, body : Part) -> Double {
  guard fields_at(self.root, "body_offsets").get(body.name)
    is Some(Array([Array(x), Array(y), Array(z), ..])) else {
    return 1.0
  }
  let n = (axis : Array[Json], i : Int32) => {
    if axis.get(i) is Some(Number(v, ..)) {
      v
    } else {
      0.0
    }
  }
  let cross = (i : Int32, j : Int32) => n(y, i) * n(z, j) - n(y, j) * n(z, i)
  (n(x, 0) * cross(1, 2) + n(x, 1) * cross(2, 0) + n(x, 2) * cross(0, 1)).abs()
}

///|
/// Whether a copy of a body is the same part as the one it was copied from: its material and
/// looks, the scale of its offset and its perforation are the same.
fn Tree::same_as_seed(
  self : Tree,
  copy : Part,
  seed : Part,
) -> Bool raise BomError {
  if self.material(copy.name).0 != self.material(seed.name).0 {
    return false
  }
  let looks = fields_at(self.root, "appearances")
  let whole_looks = fields_at(looks, "bodies")
  if whole_looks.get(copy.name) != whole_looks.get(seed.name) {
    return false
  }
  if !same_mass(self.scale(copy), self.scale(seed)) {
    return false
  }
  let on_faces = objects(looks, "faces")
  let painted = (body : Part) => {
    on_faces.any(f => text_at(f, "body") == body.name)
  }
  if painted(copy) || painted(seed) {
    raise NotYet(
      "counting copies of a part whose faces have colours of their own",
    )
  }
  let same_holes = match (copy.holes, seed.holes) {
    (None, None) => true
    (Some(Some(a)), Some(Some(b))) => same_mass(a, b)
    _ => false
  }
  if !same_holes {
    return false
  }
  if self.has_hardware() && (copy.holes is Some(_) || seed.holes is Some(_)) {
    raise NotYet("counting copies of sheet metal parts with press-in hardware")
  }
  true
}

///|
/// Whether a step of the design presses in hardware.
fn Tree::has_hardware(self : Tree) -> Bool {
  self.features.any(f => {
    !(f.get("hardware") is (None | Some(Null))) ||
    ({
      let hole = fields_at(f, "hole")
      !(hole.get("hardware") is (None | Some(Null)))
    })
  })
}

///|
/// The parts that body patterns and mirrors in an assembly around them copied through a
/// placement, each copy joining the part: each whole copy counts as one more of the part, and its
/// bodies come off the part's own.
fn Tree::count_copies(self : Tree) -> Unit raise BomError {
  let leads_to = (path : Array[UInt64]) => {
    let mut at = 0UL
    for id in path {
      match self.contents(at).iter().find_first(p => p.occurrence == id) {
        Some(placed) => at = placed.what.component
        None => return None
      }
    }
    Some(at)
  }
  for part, own in self.bodies {
    if part == 0 || self.children.contains(part) {
      continue
    }
    // Each copy, with the body it was copied from and whether a mirror made it.
    let seeds : Map[String, (String, Bool)] = Map([])
    for body in own {
      if body.maker == part {
        continue
      }
      if self.placed_copy(body.name) is Some((f, seed, path)) &&
        id_at(f, "component") != part &&
        leads_to(path) == Some(part) {
        seeds[body.name] = (seed, text_at(f, "type") == "mirror")
      }
    }
    if seeds.is_empty() {
      continue
    }
    let by_name = Map([])
    let per_body : Map[String, Int32] = Map([])
    for body in own {
      by_name[body.name] = body
      if !seeds.contains(body.name) {
        per_body[body.name] = 0
      }
    }
    let mut whole = true
    // An odd number of mirrors makes a copy the part's other hand.
    let mut other_hand = false
    for copy, _ in seeds {
      let mut from = copy
      let mut odd = false
      for _ in 0..<seeds.length() {
        guard seeds.get(from) is Some((seed, mirrored)) else { break }
        from = seed
        odd = odd != mirrored
      }
      other_hand = other_hand || odd
      guard per_body.get(from) is Some(n) &&
        by_name.get(copy) is Some(copied) &&
        by_name.get(from) is Some(seed) &&
        self.same_as_seed(copied, seed) else {
        whole = false
        break
      }
      per_body[from] = n + 1
    }
    let counts = per_body.values().to_array()
    guard whole && counts.get(0) is Some(n) && n > 0 && counts.all(m => m == n) else {
      continue
    }
    if other_hand {
      let name = self.components.get(part).map_or("", c => text_at(c, "name"))
      raise NotYet(
        "counting the mirror image of the bodies of \"\{name}\", which is one more of it only when it is symmetric",
      )
    }
    own.retain(b => !seeds.contains(b.name))
    self.copies[part] = n
  }
}

///|
/// Which parts and subassemblies a configuration switches off.
fn Tree::find_switched_off(self : Tree) -> Unit {
  let links = Map([])
  for key, link in fields_at(self.root, "links") {
    if link is Object(link) {
      links[key] = link
    }
  }
  let inside = (link : Map[String, Json]) => {
    fields_at(fields_at(link, "tree"), "components")
  }
  let off = self.assemblies_off
  for f in self.features {
    if f.get("suppressed") == Some(true) {
      let top = id_at(f, "component")
      self.suppressing.insert(top)
      // The link whose own step is off: nothing of its design is in the model.
      if links.get(top.to_string()) is Some(link) &&
        id_at(link, "feature") == id_at(f, "id") {
        off.insert(top)
        for _, id in inside(link) {
          let id = whole(Some(id)).unwrap_or(0)
          self.suppressing.insert(id)
          off.insert(id)
        }
      }
    }
  }
  for _, link in links {
    let ids = inside(link)
    for id in items_at(fields_at(link, "tree"), "suppressing") {
      if whole(Some(id)) is Some(id) &&
        whole(ids.get(id.to_string())) is Some(here) {
        self.suppressing.insert(here)
      }
    }
  }
  for id in off.to_array() {
    if !self.children.contains(id) || self.bodies.contains(id) {
      off.remove(id)
    }
  }
  // What counts makes each subassembly around it count.
  let parents : Map[UInt64, Array[UInt64]] = Map([])
  let counted = []
  for id in off {
    for placed in self.contents(id) {
      let part = placed.what.component
      match parents.get(part) {
        Some(all) => all.push(id)
        None => parents[part] = [id]
      }
      let part_off = !self.children.contains(part) &&
        !self.bodies.contains(part) &&
        self.suppressing.contains(part)
      if !part_off && !off.contains(part) {
        counted.push(part)
      }
    }
  }
  while counted.pop() is Some(id) {
    for parent in parents.get(id).unwrap_or([]) {
      if off.contains(parent) {
        off.remove(parent)
        counted.push(parent)
      }
    }
  }
}

///|
/// Whether a component is a part or a subassembly that is switched off: lists leave it out
/// unless they ask for it.
fn Tree::switched_off(self : Tree, id : UInt64) -> Bool {
  self.assemblies_off.contains(id) ||
  (
    !self.children.contains(id) &&
    !self.bodies.contains(id) &&
    self.suppressing.contains(id)
  )
}

///|
/// What of `path`, from the top of the design, runs below the first placement of `source` on it.
fn Tree::below(
  self : Tree,
  source : UInt64,
  path : Array[UInt64],
) -> Array[UInt64]? {
  if source == 0 {
    return Some(path)
  }
  let mut at = 0UL
  for i, id in path {
    guard self.contents(at).iter().find_first(p => p.occurrence == id)
      is Some(placed) else {
      return None
    }
    at = placed.what.component
    if at == source {
      return Some(path[i + 1:].to_owned())
    }
  }
  None
}

///|
/// Whether what is placed inside a part is part of what the part stands for.
fn Tree::adds_to(self : Tree, holds : Holds, what : Member) -> Bool {
  adds(holds, what.bom_type) && !self.switched_off(what.component)
}

///|
fn Tree::adding(self : Tree, id : UInt64, holds : Holds) -> Array[Member] {
  self.contents(id).map(p => p.what).filter(m => self.adds_to(holds, m))
}

///|
/// The material typed in for a component; 0 is the design.
fn Tree::static_material(self : Tree, id : UInt64) -> String? {
  if id == 0 {
    property(self.root, "material")
  } else {
    self.components.get(id).bind(c => property(c, "material"))
  }
}

///|
fn too_big() -> BomError {
  Invalid(
    "the assembly is deeper than \{MAX_PLACEMENT_DEPTH} levels or has more than \{MAX_PLACEMENTS} placements",
  )
}

///|
fn push_once(names : Array[String], name : String) -> Unit {
  if !names.contains(name) {
    names.push(name)
  }
}

///|
/// The materials of what one of a component stands for, each once, in body order.
fn Tree::materials_of(
  self : Tree,
  id : UInt64,
  holds : Holds,
  depth : Int32,
) -> Array[String] raise BomError {
  if self.made_of.get((id, holds)) is Some(names) {
    return names
  }
  if depth > MAX_PLACEMENT_DEPTH {
    raise too_big()
  }
  let names = []
  match self.static_material(id) {
    Some(material) =>
      if !self.own_bodies(id).is_empty() {
        push_once(names, material)
      }
    None =>
      for body in self.own_bodies(id) {
        push_once(names, self.material(body.name).0)
      }
  }
  if holds != Own {
    for child in self.adding(id, holds) {
      match self.static_material(child.component) {
        Some(material) if child.bom_type != Phantom =>
          push_once(names, material)
        _ =>
          for name in self.materials_of(child.component, holds, depth + 1) {
            push_once(names, name)
          }
      }
    }
  }
  self.made_of[(id, holds)] = names
  names
}

///|
fn plus(total : Weighed, more : Weighed) -> Weighed {
  match (total, more) {
    (Some((grams, bodies)), Some((g, n))) => {
      let all = bodies.to_int64() + n.to_int64()
      Some((grams + g, Int64::min(all, 0x7fffffff).to_int()))
    }
    _ => None
  }
}

///|
/// One of a component as `holds` says: its own bodies, and everything placed inside it that
/// adds to it.
fn Tree::weigh(
  self : Tree,
  id : UInt64,
  holds : Holds,
  depth : Int32,
) -> Weighed raise BomError {
  if self.weighed.get((id, holds)) is Some(known) {
    return known
  }
  if depth > MAX_PLACEMENT_DEPTH {
    raise too_big()
  }
  let mut total : Weighed = Some((0.0, 0))
  if holds == Own {
    for body in self.own_bodies(id) {
      total = plus(total, self.measure(body))
    }
  } else {
    total = plus(total, self.weigh(id, Own, depth))
    for child in self.adding(id, holds) {
      let one = self.weigh(child.component, holds, depth + 1)
      for _ in 0..<self.per_placement(child.component) {
        total = plus(total, one)
      }
    }
  }
  if total is Some((grams, _)) && !(grams.abs() < @double.infinity) {
    total = None
  }
  self.weighed[(id, holds)] = total
  total
}

///|
/// What one body weighs, in grams.
fn Tree::measure(self : Tree, body : Part) -> Weighed raise BomError {
  if items_at(self.root, "massless_bodies").any(name => {
      name is String(name) && name == body.name
    }) {
    return Some((0.0, 1))
  }
  let scale = self.scale(body)
  if scale != 1.0 && body.holes is Some(_) && !same_mass(scale, 1.0) {
    raise NotYet("the mass of a perforated sheet that is scaled")
  }
  let holes = match body.holes {
    None => 0.0
    Some(Some(volume)) => volume
    Some(None) => return None
  }
  guard (body.volume)() is Some(volume) else { return None }
  let volume = (volume - holes) * scale
  if volume >= 0.0 {
    Some((volume * self.material(body.name).1 / 1000.0, 1))
  } else {
    None
  }
}

///|
/// Component `id` (0: the design) as a title block shows it: what one of it weighs with all it
/// holds but references, and what that is made of.
pub fn Tree::component(
  self : Tree,
  id : UInt64,
) -> (Mass, Array[String]) raise BomError {
  if id != 0 && !self.components.contains(id) {
    raise Invalid("unknown component \{id}")
  }
  (agree([self.weigh(id, All, 0)]), self.materials_of(id, All, 0))
}

///|
/// One of a row's parts, from what each of its definitions weighs: known when every one can be
/// measured, has something to weigh, and they agree.
fn agree(weighed : Array[Weighed]) -> Mass {
  let known = []
  for one in weighed {
    match one {
      Some(one) => known.push(one)
      None => return Unknown(Unmeasurable)
    }
  }
  if known.all(k => k.1 == 0) {
    return Unknown(NothingToWeigh)
  }
  let first = known[0].0
  if known.any(k => k.1 == 0 || !same_mass(k.0, first)) {
    Unknown(Differs)
  } else {
    Grams(first)
  }
}

///|
fn same_mass(a : Double, b : Double) -> Bool {
  (a - b).abs() <= MEASURE_ACCURACY * Double::max(a.abs(), b.abs())
}

///|
/// Whether what was measured of a closed body can be its volume: one that is nothing, less or no
/// number comes of a faulty shape.
fn encloses(found : @tess.Measures) -> Bool {
  let least = 1.0e-12 * found.area * found.area.sqrt()
  found.volume > least && found.volume < @double.infinity
}
