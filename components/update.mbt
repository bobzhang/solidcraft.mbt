// A linked component takes its design again: as the file is now, or kept another way. Ported from
// `update_links`, `link_mode` and `take_design` of `crates/engine/src/cmd/component_link.rs`.

///|
/// What an update did.
pub struct LinkUpdate {
  /// The component is not as it was.
  changed : Bool
  /// The components of the linked design it keeps, and the joints a flexible occurrence of it has.
  components : Int32
  joints : Int32
  /// Its flexible occurrences.
  flexible : Array[UInt64]
  said : Array[String]
}

///|
/// The link of a component with the feature that holds its bodies.
fn Tree::need_link(
  self : Tree,
  component : UInt64,
) -> (Map[String, Json], Map[String, Json]) raise @timeline.Refused {
  self.need_component(component)
  guard self.link(component) is Some(link) else {
    if self.keeper("components", component) is Some(top) {
      let (name, top) = (self.name(component), self.name(top))
      refuse(
        "\{name} is a component of the linked subassembly \{top}: update \{top} instead",
      )
    }
    refuse("that component is not linked to a design")
  }
  if link.contains("step_names") || link.contains("importer") {
    refuse(
      "\{self.name(component)} is linked to an imported file: that can't be read again here yet",
    )
  }
  if link.contains("configuration") ||
    link.contains("configuration_identity") ||
    link.contains("parameters") {
    refuse(
      "\{self.name(component)} is linked to a configuration of its design, or with parameters of its own: that can't be read again here yet",
    )
  }
  if link.get("canvases") is Some(Array([_, ..])) {
    refuse(
      "\{self.name(component)} has images from its design: that can't be read again here yet",
    )
  }
  let id = id_at(link, "feature")
  guard self
    .features()
    .iter()
    .find_first(f => {
      id_at(f, "id") == id &&
      id_at(f, "component") == component &&
      text_at(f, "type") == "import"
    })
    is Some(feature) else {
    refuse(
      "\{self.name(component)}: its linked bodies (feature \{id}) are gone; break the link or insert the design again",
    )
  }
  (link, feature)
}

///|
/// The file a component is linked to, as its link names it; empty for a design that had none.
pub fn linked_file(
  model : @build.Model,
  component : UInt64,
) -> String raise @timeline.Refused {
  let (link, _) = read(model).need_link(component)
  text_at(link, "path")
}

///|
/// A linked component.
pub struct LinkInfo {
  component : UInt64
  name : String
  /// Its file as the link names it, empty for a design that had none.
  path : String
  /// The components of the design are components here too.
  structure : Bool
  /// Its flexible occurrences.
  flexible : Array[UInt64]
  /// Whether the design is another one than it was when the link last read it; none where the file
  /// isn't at hand or the link doesn't say what it read.
  changed : Bool?
}

///|
/// The linked components. `read_file` gives the bytes of a file that is at hand.
pub fn links(
  model : @build.Model,
  read_file : (String) -> Bytes?,
) -> Array[LinkInfo] raise @timeline.Refused {
  let tree = read(model)
  let out = []
  for key, link in fields_of(tree.root, "links") {
    guard link is Object(link) && number(key) is Some(component) else {
      continue
    }
    let path = text_at(link, "path")
    let changed = match (link.get("file_sha256"), path) {
      (_, "") => None
      (Some(String(kept)), _) =>
        read_file(path).map(bytes => {
          !(is_mark_of(kept, bytes, path) catch { _ => false })
        })
      _ => None
    }
    out.push({
      component,
      name: tree.name(component),
      path,
      structure: link.contains("tree"),
      flexible: sorted(Set::from_iter(flexible_of(tree.kept(component)).keys())),
      changed,
    })
  }
  out.sort_by_key(l => l.component)
  out
}

///|
/// Read the design a component is linked to again: `bytes` is its file as it is now. Its bodies,
/// components, placements and joints follow; what was set on them here stays.
pub fn update_link(
  model : @build.Model,
  component : UInt64,
  bytes : Bytes,
) -> LinkUpdate raise @timeline.Refused {
  let tree = read(model)
  let (link, _) = tree.need_link(component)
  let kept = tree.kept(component)
  let keep : Keep = {
    structure: link.contains("tree"),
    flexible: None,
    occurrence: None,
  }
  let digest = content_mark(bytes, tree.name(component))
  let known = link.get("inherited") is Some(Array([_, ..] as all)) &&
    all.iter().all(p => p is Object({ "faces": Array(_), .. }))
  if is_mark_of(text_at(link, "file_sha256"), bytes, tree.name(component)) &&
    known &&
    (
      !keep.structure ||
      pairs(kept, "components").is_empty() ||
      kept.contains("suppressing")
    ) {
    return tree.as_it_is(component)
  }
  take_again(model, component, bytes, digest, keep, update=true)
}

///|
/// Change how a link keeps its design: with `structure` its components are components inside the
/// linked one, and `flexible` gives its occurrences, or `occurrence` alone, joints of their own.
/// The design is read again for it, by `read` from the file the link names, except to make an
/// occurrence rigid.
pub fn set_link_mode(
  model : @build.Model,
  component : UInt64,
  read_file : (String) -> Bytes raise,
  structure? : Bool,
  flexible? : Bool,
  occurrence? : UInt64,
) -> LinkUpdate raise @timeline.Refused {
  let tree = read(model)
  let (link, _) = tree.need_link(component)
  let was = link.contains("tree")
  let structure = structure.unwrap_or(was)
  if occurrence is Some(o) &&
    !tree
    .occurrences()
    .any(x => id_at(x, "id") == o && id_at(x, "component") == component) {
    refuse("no occurrence `\{o}` of that component")
  }
  if !structure && flexible == Some(true) {
    refuse("`flexible` needs the design's components (`structure: true`)")
  }
  if occurrence is Some(_) && !structure {
    refuse(
      "`occurrence` is for a link that keeps its design's components (`structure`): this one keeps the design in one component",
    )
  }
  if occurrence is Some(_) && flexible is None {
    refuse("`occurrence` needs `flexible`: true or false for that occurrence")
  }
  if flexible == Some(false) && structure == was {
    return @timeline.changing(model, () => {
      edit(model, tree => {
        for
          o in sorted(Set::from_iter(flexible_of(tree.kept(component)).keys())) {
          if occurrence is None || occurrence == Some(o) {
            tree.forget_placement(component, o)
          }
        }
      })
      model.solve_joints() |> ignore
      { ..read(model).as_it_is(component), changed: true, }
    })
  }
  let bytes = read_file(text_at(link, "path")) catch {
    e => refuse("\{tree.name(component)}: \{@timeline.said(e)}")
  }
  let keep : Keep = {
    structure,
    flexible: if structure {
      flexible
    } else {
      None
    },
    occurrence,
  }
  let out = take_again(
    model,
    component,
    bytes,
    content_mark(bytes, tree.name(component)),
    keep,
    update=false,
  )
  if structure && !was && out.components == 0 {
    out.said.push(
      "the linked design has no components of its own to keep: it stays one component until it has some",
    )
  }
  if flexible == Some(true) && out.flexible.is_empty() {
    out.said.push(
      "the linked design has no joints to carry: every occurrence is rigid",
    )
  }
  out
}

///|
/// Link a component to another design, `bytes` in the file `path`, for all its placements. They
/// stay where they are, and its bodies keep their names where the new design has as many.
pub fn relink(
  model : @build.Model,
  component : UInt64,
  path : String,
  bytes : Bytes,
) -> LinkUpdate raise @timeline.Refused {
  let tree = read(model)
  let (link, _) = tree.need_link(component)
  if path.trim().is_empty() || path.length() >= 4096 {
    refuse("`path` is required")
  }
  let lower = path.to_lower()
  if ![".sc", ".solidcraft", ".json"].any(end => lower.has_suffix(end)) {
    refuse("choose a saved design (.sc or .json)")
  }
  let before = tree.world_places()
  let out = take_again(
    model,
    component,
    bytes,
    content_mark(bytes, last_name(path)),
    { structure: link.contains("tree"), flexible: None, occurrence: None, },
    update=false,
    path~,
  )
  let now = read(model)
  for id, was in before {
    guard now.occurrence(id) is Some(o) &&
      now.along([..now.first_path(id_at(o, "parent")), id]) is Some((_, place)) else {
      continue
    }
    let (moved, turned) = apart(was, place)
    let what = match (moved > 1.0e-3, turned > 0.1) {
      (true, true) =>
        "moved by \{decimals(moved, 2)} mm and rotated by \{decimals(turned, 1)}°"
      (true, false) => "moved by \{decimals(moved, 2)} mm"
      (false, true) => "rotated by \{decimals(turned, 1)}°"
      (false, false) => continue
    }
    out.said.push("occurrence \{text_at(o, "name")} \{what} after relink")
  }
  out
}

///|
/// Where each occurrence stands, by the first way to it.
fn Tree::world_places(
  self : Tree,
) -> Map[UInt64, @joints.Mat] raise @timeline.Refused {
  let out = Map([])
  for o in self.occurrences() {
    let path = [..self.first_path(id_at(o, "parent")), id_at(o, "id")]
    if self.along(path) is Some((_, place)) {
      out[id_at(o, "id")] = place
    }
  }
  out
}

///|
/// How far two placements are from each other, in millimetres and degrees.
fn apart(a : @joints.Mat, b : @joints.Mat) -> (Double, Double) {
  let (a, b) = (a.columns(), b.columns())
  let far = (i : Int32) => {
    let mut sum = 0.0
    for k in 0..<3 {
      let d = a[i][k] - b[i][k]
      sum += d * d
    }
    sum
  }
  let turn = (far(0) + far(1) + far(2)).sqrt() / (2.0 * 2.0.sqrt())
  (
    far(3).sqrt(),
    2.0 * @det.asin(Double::min(turn, 1.0)) * 180.0 / 3.141592653589793,
  )
}

///|
fn decimals(x : Double, places : Int32) -> String {
  let scale = if places == 1 { 10L } else { 100L }
  let n = (x * scale.to_double()).round().to_int64()
  "\{n / scale}.\{(n % scale).to_string().pad_start(places, '0')}"
}

///|
fn Tree::as_it_is(self : Tree, component : UInt64) -> LinkUpdate {
  let kept = self.kept(component)
  let flexible = flexible_of(kept)
  let mut joints = 0
  for _, of in flexible {
    joints = Int32::max(joints, of.length())
  }
  {
    changed: false,
    components: pairs(kept, "components").length(),
    joints,
    flexible: sorted(Set::from_iter(flexible.keys())),
    said: [],
  }
}

///|
/// The names of the bodies an import feature holds, their own ones and those of their faces.
fn version(link : Map[String, Json], f : Map[String, Json]) -> Version {
  let texts = (value : Json?) => {
    if value is Some(Array(items)) {
      items.map(v => if v is String(v) { v } else { "" })
    } else {
      []
    }
  }
  {
    names: texts(link.get("source_names")),
    own: if f.get("records") is Some(Object({ "bodies": Array(bodies), .. })) {
      bodies.map(b => if b is Object(b) { text_at(b, "name") } else { "" })
    } else {
      []
    },
    faces: if f.get("link_faces") is Some(Array(all)) {
      all.map(of => texts(Some(of)))
    } else {
      []
    },
  }
}

///|
fn take_again(
  model : @build.Model,
  component : UInt64,
  bytes : Bytes,
  digest : String,
  keep : Keep,
  update~ : Bool,
  path? : String,
) -> LinkUpdate raise @timeline.Refused {
  if model.marker() < model.features().length() {
    refuse("move the timeline marker to the end before reading a link again")
  }
  let tree = read(model)
  let (link, feature) = tree.need_link(component)
  let top = tree.name(component)
  let shown = match last_name(path.unwrap_or(text_at(link, "path"))) {
    "" => top
    file => file
  }
  let joints = !keep.flexible_in(tree, component).is_empty()
  let taken = take(bytes, shown, structure=keep.structure, joints~)
  if keep.structure || link.contains("tree") {
    tree.fits(component, taken.source, keep)
  }
  let was_failing = failing(model)
  @timeline.changing(model, () => {
    let id = id_at(link, "feature")
    let here = made_by(model, id)
    let others = Set::from_iter(
      model.own_bodies().iter().filter(b => b.feature != id).map(b => b.name),
    )
    let held = with_records(model, feature)
    let old = version(link, held)
    if old.names.length() != here.length() {
      refuse(
        "\{top}: it doesn't say which body of its design each of its bodies was: it can't be read again here yet",
      )
    }
    let new : Version = {
      names: taken.names,
      own: taken.bodies.map(b => b.name),
      faces: taken.bodies.map(b => b.faces),
    }
    let said = taken.said.copy()
    let fields = taken.records(shown)
    let same = same_bodies(held, fields)
    let aligned : Realigned = if same {
      {
        names: here,
        slots: here.mapi((j, _) => Some(j)),
        removed: [],
        matched: here.length(),
      }
    } else {
      match realign(old, new, here, others) {
        // Kept another way, with as many bodies and none by a name it had: the names stay.
        { matched: 0, .. } if !update && new.names.length() == here.length() =>
          {
            names: here,
            slots: here.mapi((j, _) => Some(j)),
            removed: [],
            matched: 0,
          }
        aligned => aligned
      }
    }
    if !same && tree.is_joined(component) {
      said.push(
        "the linked geometry changed; check this component's joints, even when the solver reports no error",
      )
    }
    if !same || old.faces != new.faces {
      said.append(
        tree.on_numbered(
          id,
          numbered_faces(model, id, old),
          tree.theirs(component),
          top,
        ),
      )
    }
    edit(model, tree => {
      let (link, feature) = tree.need_link(component)
      let before = match link.get("inherited") {
        Some(Array(all)) => all
        _ => []
      }
      said.append(tree.drop_bodies(id, aligned.removed, others, here, before))
      if !same {
        for name in ["file", "step", "components", "records"] {
          feature[name] = fields[name]
        }
        feature["body_names"] = Json::array(
          aligned.names.map(n => Json::string(n)),
        )
        link["inherited"] = Json::array(
          aligned.slots.map(slot => {
            match slot {
              Some(k) => before.get(k).unwrap_or(Json::object(Map([])))
              None => Json::object(Map([]))
            }
          }),
        )
      }
      feature["link_faces"] = fields["link_faces"]
      link["file_sha256"] = Json::string(digest)
      if path is Some(path) {
        link["path"] = Json::string(path)
      }
      link["source_names"] = Json::array(taken.names.map(n => Json::string(n)))
    })
    let bodies = made_by(model, id)
    model.design.keep_body_names(Map([(id, bodies)]))
    let kept = edit(model, tree => {
      let had = tree.link(component) is Some({ "tree": _, .. })
      let kept = if keep.structure || had {
        tree.follow(component, bodies, taken.source, keep, said)
      } else {
        { components: 0, joints: 0, }
      }
      tree.inherit_looks(component, bodies, taken)
      said.append(tree.inherit_metadata(component, taken.metadata))
      kept
    })
    match model.solve_joints() {
      Some(placed) =>
        for r in [..placed.solution.errors, ..placed.solution.conflicts] {
          said.push("joint \{r.name}: \{r.why}")
        }
      None => ()
    }
    for id, why in failing(model) {
      if was_failing.get(id) != Some(why) {
        said.push(why)
      }
    }
    {
      ..read(model).as_it_is(component),
      changed: true,
      components: kept.components,
      said,
    }
  })
}

///|
/// What each feature that fails says.
fn failing(model : @build.Model) -> Map[UInt64, String] {
  let out = Map([])
  for f in model.features() {
    if f.outcome is Failed(why) {
      out[f.id] = "\{f.name}: \{why}"
    }
  }
  out
}

///|
/// An import feature with its bodies, which a package has in a file of its own.
fn with_records(
  model : @build.Model,
  feature : Map[String, Json],
) -> Map[String, Json] raise @timeline.Refused {
  let records = model.design.import_records(feature) catch {
    e => refuse(e.to_string())
  }
  guard records is Some(records) else { return feature }
  let out = feature.copy()
  out["records"] = Json::object(records)
  out
}

///|
/// Whether two import features hold the same bodies.
fn same_bodies(a : Map[String, Json], b : Map[String, Json]) -> Bool {
  a.get("records") == b.get("records") && a.get("step") == b.get("step")
}

///|
/// Whether a joint made here is on the linked component or on what it keeps.
fn Tree::is_joined(self : Tree, component : UInt64) -> Bool {
  let kept = self.kept(component)
  let theirs = Set([])
  for _, of in flexible_of(kept) {
    for _, id in of {
      theirs.insert(id)
    }
  }
  let on = Set::from_iter(pairs(kept, "occurrences").values())
  for o in self.occurrences() {
    if id_at(o, "component") == component {
      on.insert(id_at(o, "id"))
    }
  }
  self
  .joint_list()
  .any(j => {
    !theirs.contains(id_at(j, "id")) &&
    ["a", "b"]
    .iter()
    .any(side => {
      j.get(side) is Some(Object(side)) &&
      (
        on.contains(id_at(side, "occurrence")) ||
        ids(side.get("inside")).any(id => on.contains(id))
      )
    })
  })
}

///|
/// What was set here on bodies the design no longer has goes with them. Answers what of it was
/// not the design's own.
fn Tree::drop_bodies(
  self : Tree,
  feature : UInt64,
  removed : Array[String],
  others : Set[String],
  here : Array[String],
  inherited : Array[Json],
) -> Array[String] {
  let used = others.copy()
  for f in self.features() {
    if id_at(f, "id") != feature && f.get("body_names") is Some(Array(names)) {
      for name in names {
        if name is String(name) {
          used.insert(name)
        }
      }
    }
  }
  let said = []
  for name in removed {
    if used.contains(name) {
      continue
    }
    let took = match here.search(name) {
      Some(k) =>
        match inherited.get(k) {
          Some(Object(took)) => took
          _ => Map([])
        }
      None => Map([])
    }
    let looks = fields_of(self.root, "appearances")
    let what = []
    if fields_of(self.root, "materials").get(name) is Some(set) &&
      took.get("material") != Some(set) {
      what.push("material")
    }
    if fields_of(looks, "bodies").get(name) is Some(set) &&
      took.get("appearance") != Some(set) {
      what.push("appearance")
    }
    if objects(looks, "faces").any(f => text_at(f, "body") == name) {
      what.push("face colours")
    }
    if !what.is_empty() {
      let verb = if what.length() > 1 || what == ["face colours"] {
        "were"
      } else {
        "was"
      }
      said.push(
        "the linked design has no body called `\{name}` now: the \{what.join(" and ")} set on it here \{verb} removed",
      )
    }
    for
      map in [
        "materials", "collision_shapes", "print_faces", "body_components", "body_offsets",
      ] {
      if self.root.get(map) is Some(Object(of)) {
        of.remove(name)
        if of.is_empty() {
          self.root.remove(map)
        }
      }
    }
    if looks.get("bodies") is Some(Object(of)) {
      of.remove(name)
    }
    if looks.contains("faces") {
      keep_items(looks, "faces", f => {
        !(f is Object(f) && text_at(f, "body") == name)
      })
    }
    if self.root.contains("massless_bodies") {
      keep_items(self.root, "massless_bodies", n => n != Json::string(name))
    }
  }
  said
}

///|
/// The bodies' materials and colours follow the design where they still are what it last gave.
/// `names` are the link's bodies here by their place in the design, empty for one used up here.
fn Tree::inherit_looks(
  self : Tree,
  component : UInt64,
  names : Array[String],
  taken : Taken,
) -> Unit raise @timeline.Refused {
  guard self.link(component) is Some(link) else { return }
  let held = self.linked_materials()
  let before = match link.get("inherited") {
    Some(Array(all)) => all
    _ => []
  }
  let materials = made_in(self.root, "materials")
  link["inherited"] = Json::array(
    names.mapi((i, name) => {
      let took = match before.get(i) {
        Some(Object(took)) => took.copy()
        _ => Map([])
      }
      if name == "" {
        if !took.contains("material") {
          took["material"] = Json::string("")
        }
        return Json::object(took)
      }
      let had = text_at(took, "material")
      let now = match materials.get(name) {
        Some(String(now)) => Some(now)
        _ => None
      }
      let follows = if had == "" {
        now is None
      } else {
        now.unwrap_or("Default") == had &&
        self.fingerprint(had) ==
        (match took.get("material_fingerprint") {
          Some(String(known)) => Some(known)
          _ => None
        })
      }
      if follows {
        let material = self.take_material(
          taken.materials[i],
          if had == "" {
            None
          } else {
            Some(had)
          },
        )
        materials[name] = Json::string(material)
        took["material"] = Json::string(material)
        match self.fingerprint(material) {
          Some(known) => took["material_fingerprint"] = Json::string(known)
          None => took.remove("material_fingerprint")
        }
      } else if had == "" {
        took["material"] = Json::string("")
      }
      let looks = fields_of(fields_of(self.root, "appearances"), "bodies")
      if looks.get(name) == took.get("appearance") {
        match taken.looks[i] {
          Some(look) => {
            made_in(made_in(self.root, "appearances"), "bodies")[name] = look
            took["appearance"] = look
          }
          None => {
            looks.remove(name)
            took.remove("appearance")
          }
        }
      }
      if !took.contains("faces") {
        took["faces"] = Json::array([])
      }
      Json::object(took)
    }),
  )
  self.take_folders(component, names, taken)
  self.drop_materials(held)
}

///|
/// The component's part properties follow the design where they still are what it last gave.
/// Answers those that were set here and now differ from the design's.
fn Tree::inherit_metadata(
  self : Tree,
  component : UInt64,
  source : Map[String, Json],
) -> Array[String] {
  guard self.link(component) is Some(link) &&
    self.component(component) is Some(c) else {
    return []
  }
  let taken = fields_of(link, "inherited_metadata")
  let after = fields_of(c, "metadata").copy()
  let said = []
  let expression = "part_number_expression"
  let built = taken.contains(expression) &&
    after.get(expression) == taken.get(expression)
  let keys = Set::from_iter(source.keys())
  for key in taken.keys() {
    keys.insert(key)
  }
  let keys = keys.to_array()
  keys.sort_by((a, b) => a.lexical_compare(b))
  for key in keys {
    if key == "step.properties" {
      continue
    }
    let (theirs, was, here) = (source.get(key), taken.get(key), after.get(key))
    if here == was || (built && key == "part_number") {
      match theirs {
        Some(value) => after[key] = value
        None => after.remove(key)
      }
    } else if here != theirs && was != theirs {
      let shown = (v : Json?) => v.map_or("none", v => v.stringify())
      said.push(
        "\{self.name(component)} keeps its part property `\{key}` (\{shown(here)}), set in this design; the linked design now has \{shown(theirs)}",
      )
    }
  }
  // Free properties are only added.
  if source.get("step.properties") is Some(Object(theirs)) && !theirs.is_empty() {
    let mirror = made_in(after, "step.properties")
    let own = made_in(c, "properties")
    for key, value in theirs {
      if !mirror.contains(key) {
        mirror[key] = value
      }
      if !own.contains(key) {
        own[key] = value
      }
    }
  }
  if after.is_empty() {
    c.remove("metadata")
  } else {
    c["metadata"] = Json::object(after)
  }
  if source.is_empty() {
    link.remove("inherited_metadata")
  } else {
    link["inherited_metadata"] = Json::object(source)
  }
  said
}
