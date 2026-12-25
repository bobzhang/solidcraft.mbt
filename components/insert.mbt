// A component linked to another design, made from that design. Ported from `insert_design`,
// `session_bodies` and `inherit_properties` of `crates/engine/src/cmd/component_link.rs` and
// `native_records_import_feature` of `crates/io/src/lib.rs`.
//
// Refused: a linked design with painted faces, canvases, cosmetic threads,
// bodies of triangles or bodies in several pieces.

///|
/// What a link reads of its design's file.
priv struct Taken {
  /// The design's name.
  name : String
  /// The names of the bodies in the linked design, in the order the feature has them.
  names : Array[String]
  bodies : Array[@build.SourceBody]
  materials : Array[Given]
  looks : Array[Json?]
  /// The names of the folders a body is in, the outermost first.
  folders : Array[Array[String]]
  metadata : Map[String, Json]
  source : Source
  said : Array[String]
}

///|
/// What a link made.
pub struct Inserted {
  component : UInt64
  occurrence : UInt64
  feature : UInt64
  /// The names of its bodies here.
  bodies : Array[String]
  /// The components of the linked design it keeps, and the joints a flexible occurrence of it has.
  components : Int32
  joints : Int32
  said : Array[String]
}

///|
/// The mark by which a link tells whether its design has changed.
fn content_mark(
  bytes : Bytes,
  shown : String,
) -> String raise @timeline.Refused {
  let digest = @design.content_digest(bytes) catch {
    e => refuse("\{shown}: \{@timeline.said(e)}")
  }
  "content-v1:\{digest}"
}

///|
/// Whether a link that noted `kept` read this design. Older links noted the file's own digest.
fn is_mark_of(
  kept : String,
  bytes : Bytes,
  shown : String,
) -> Bool raise @timeline.Refused {
  if kept.has_prefix("content-v1:") {
    kept == content_mark(bytes, shown)
  } else {
    kept == @design.file_digest(bytes)
  }
}

///|
/// A name that says nothing about its body.
fn is_generic(name : String) -> Bool {
  let n = name.trim().to_owned()
  let lower = n.to_lower()
  n == "" ||
  n.has_prefix("(") ||
  n.has_prefix("=>[") ||
  lower == "import" ||
  lower == "unnamed" ||
  lower.contains("step translator") ||
  lower.contains("step processor") ||
  ["body", "solid", "shell"].any(prefix => {
    lower.strip_prefix(prefix) is Some(rest) &&
    rest.iter().all(c => c is ('0'..<='9' | ' ' | '_' | '-' | '(' | ')'))
  })
}

///|
fn fields_of(root : Map[String, Json], name : String) -> Map[String, Json] {
  match root.get(name) {
    Some(Object(fields)) => fields
    _ => Map([])
  }
}

///|
/// Read a design for a link to it that keeps its components when `structure`, and its joints too
/// when `joints`.
fn take(
  bytes : Bytes,
  shown : String,
  structure~ : Bool,
  joints~ : Bool,
) -> Taken raise @timeline.Refused {
  let model = @build.Model::open(bytes) catch {
    e => refuse("\{shown}: \{@timeline.said(e)}")
  }
  let tree = read(model)
  let name = text_at(tree.root, "name")
  let source = if structure { Source::of(tree) } else { Source::none() }
  if !source.is_empty() && joints {
    source.with_joints(model)
  }
  if !objects(tree.root, "canvases").is_empty() {
    refuse("\{shown}: linking a design with canvases can't be done here yet")
  }
  if tree
    .features()
    .any(f => {
      f.get("suppressed") != Some(true) &&
      text_at(f, "type") == "thread" &&
      f.get("modeled") != Some(true)
    }) {
    refuse(
      "\{shown}: linking a design with threads that are only shown can't be done here yet",
    )
  }
  let said = []
  let bodies = model.source_bodies(shown, parts=!source.is_empty()) catch {
    CantLink(why) => refuse(why)
    NotLinkedYet(what) => refuse("\{shown}: \{what} can't be done here yet")
  }
  let looks = fields_of(tree.root, "appearances")
  if looks.get("faces") is Some(Array([_, ..])) {
    refuse(
      "\{shown}: linking a design with painted faces can't be done here yet",
    )
  }
  let (of_bodies, of_components) = (
    fields_of(looks, "bodies"),
    fields_of(looks, "components"),
  )
  let given = bodies.map(b => tree.material_of(b.own))
  for m in given {
    if m.own is Some(own) {
      written(own, "") |> ignore
    }
  }
  if !fields_of(tree.root, "visibility").is_empty() {
    said.push(
      "\{shown}: what is hidden in it is shown here: that can't be kept yet",
    )
  }
  for b in bodies {
    source.bodies.push((b.component, to_mat(b.back)))
  }
  {
    name,
    names: bodies.map(b => {
      // A placeholder says less than the design's name, for a body of the design itself.
      if b.component == 0 && is_generic(b.name) && !is_generic(name) {
        name
      } else {
        b.name
      }
    }),
    bodies,
    materials: given,
    looks: bodies.map(b => {
      match of_bodies.get(b.own) {
        Some(look) => Some(look)
        None => of_components.get(b.component.to_string())
      }
    }),
    folders: bodies.map(b => tree.folders_of(b.component, b.own)),
    metadata: tree.linked_metadata(),
    source,
    said,
  }
}

///|
/// What is written about the design: that and its first component's free properties go with it.
fn Tree::linked_metadata(self : Tree) -> Map[String, Json] {
  let out = fields_of(self.root, "metadata").copy()
  if !out.contains("step.properties") &&
    self.components().iter().find_first(c => id_at(c, "parent") == 0)
    is Some({ "properties": Object(own), .. }) &&
    !own.is_empty() {
    out["step.properties"] = Json::object(own)
  }
  out
}

///|
/// The feature that holds the bodies as SolidCraft's own records.
fn Taken::records(self : Taken, shown : String) -> Map[String, Json] {
  let product = if self.name.trim() == "" { "Part" } else { self.name }
  let places = Json::array(
    self.bodies.mapi((i, _) => Json::number(i.to_double())),
  )
  let node : Json = {
    "name": Json::string(product),
    "transform": matrix_json(@joints.Mat::identity()),
    "bodies": places,
    "items": places,
  }
  {
    "file": Json::string(shown),
    "step": Json::string(""),
    "components": [node],
    "records": {
      "bodies": Json::array(
        self.bodies.map(b => {
          let record : Map[String, Json] = {
            "name": Json::string(b.name),
            "path": [Json::string(product)],
            "brep": b.brep.to_json(),
            "face_origin": Json::array(
              b.brep.faces.mapi((i, _) => Json::number(i.to_double())),
            ),
          }
          if b.surface {
            record["sheet"] = true
          }
          Json::object(record)
        }),
      ),
      "tree": [node],
      "native": true,
    },
    "body_names": Json::array(self.names.map(n => Json::string(n))),
    "link_faces": Json::array(
      self.bodies.map(b => Json::array(b.faces.map(n => Json::string(n)))),
    ),
  }
}

///|
/// Insert another design as a component linked to it. `path` is how the link names its file, empty
/// for a design that has none. With `structure` its components are components inside the new one,
/// each one placed as the design places it; `flexible` gives the placement joints of its own from
/// the design. With `reuse` a design that is linked already, by the same `path`, gets one more
/// placement instead of a component of its own.
pub fn insert_design(
  model : @build.Model,
  active : Active,
  bytes : Bytes,
  path~ : String,
  name? : String,
  parent? : UInt64,
  place? : @joints.Mat,
  structure? : Bool,
  flexible~ : Bool = false,
  reuse~ : Bool = false,
) -> Inserted raise @timeline.Refused {
  if structure is Some(false) && flexible {
    refuse(
      "`flexible` needs the design's components, which `structure: false` puts in one",
    )
  }
  if place is Some(place) && !place.is_placement() {
    refuse("the placement must be a rigid motion within 1e9 mm")
  }
  if reuse && read(model).linked_to(path) is Some(component) {
    return place_again(
      model,
      component,
      parent.unwrap_or(active.component),
      place.unwrap_or(@joints.Mat::identity()),
      bytes,
      structure,
      flexible,
    )
  }
  let structure = structure.unwrap_or(flexible)
  if model.marker() < model.features().length() {
    refuse("move the timeline marker to the end before inserting a design")
  }
  let named = name.map(n => n.trim().to_owned()).filter(n => n != "")
  let shown = match last_name(path) {
    "" => named.unwrap_or("the design")
    file => file
  }
  let taken = take(bytes, shown, structure~, joints=flexible)
  let name = named.unwrap_or_else(() => {
    match stem(last_name(path)) {
      "" => taken.name
      stem => stem
    }
  })
  let digest = content_mark(bytes, shown)
  @timeline.changing(model, () => {
    let parent = parent.unwrap_or(active.component)
    let (component, occurrence) = edit(model, tree => {
      tree.need_component(parent)
      tree.free_component(parent)
      tree.holds_nothing(parent)
      let (id, o) = tree.add_placed(Some(name), parent)
      if place is Some(place) {
        o["transform"] = matrix_json(place)
      }
      if reuse {
        // One more of a design is free, the first one too.
        o.remove("grounded")
      }
      if tree.component(id) is Some(c) && !taken.metadata.is_empty() {
        c["metadata"] = Json::object(taken.metadata)
        if taken.metadata.get("step.properties") is Some(Object(own)) &&
          !own.is_empty() {
          c["properties"] = Json::object(own)
        }
      }
      (id, id_at(o, "id"))
    })
    let fields = taken.records(shown)
    fields["component"] = id_json(component)
    let feature = model.design.add_feature({
      kind: "import",
      title: name,
      fields,
      inputs: 0,
      bodies: 0,
    })
    model.design.rename_feature(feature, name)
    model.update()
    model.set_marker(model.features().length())
    let bodies = made_by(model, feature)
    model.design.keep_body_names(Map([(feature, bodies)]))
    let keep : Keep = {
      structure,
      flexible: if flexible {
        Some(true)
      } else {
        None
      },
      occurrence: None,
    }
    let said = taken.said.copy()
    if taken.numbered() is Some(why) {
      said.push(why)
    }
    let kept = edit(model, tree => {
      let link : Map[String, Json] = {
        "path": Json::string(path),
        "feature": id_json(feature),
        "source_names": Json::array(taken.names.map(n => Json::string(n))),
        "file_sha256": Json::string(digest),
        "canvases": Json::array([]),
      }
      if !taken.metadata.is_empty() {
        link["inherited_metadata"] = Json::object(taken.metadata)
      }
      made_in(tree.root, "links")[component.to_string()] = Json::object(link)
      let kept = if structure {
        tree.follow(component, bodies, taken.source, keep, said)
      } else {
        { components: 0, joints: 0, }
      }
      tree.inherit_looks(component, bodies, taken)
      kept
    })
    if flexible && kept.joints == 0 {
      said.push(
        "the linked design has no joints to carry: the occurrence is rigid",
      )
    }
    model.solve_joints() |> ignore
    {
      component,
      occurrence,
      feature,
      bodies,
      components: kept.components,
      joints: kept.joints,
      said,
    }
  })
}

///|
/// The component linked to the file `path` as it is saved, not to a configuration of it.
fn Tree::linked_to(self : Tree, path : String) -> UInt64? {
  guard path != "" && self.root.get("links") is Some(Object(links)) else {
    return None
  }
  let mut first : UInt64? = None
  for key, link in links {
    if link is Object(link) &&
      text_at(link, "path") == path &&
      !["configuration", "parameters", "importer"].any(k => link.contains(k)) &&
      number(key) is Some(id) &&
      self.component(id) is Some(_) &&
      (first is None || first.unwrap() > id) {
      first = Some(id)
    }
  }
  first
}

///|
/// One more placement of a linked component.
fn place_again(
  model : @build.Model,
  component : UInt64,
  parent : UInt64,
  place : @joints.Mat,
  bytes : Bytes,
  structure : Bool?,
  flexible : Bool,
) -> Inserted raise @timeline.Refused {
  let tree = read(model)
  let (link, _) = tree.need_link(component)
  let keeps = link.contains("tree")
  let said = []
  if structure is Some(asked) && asked != keeps {
    let (how, other) = if keeps {
      ("with its components kept", "in one component")
    } else {
      ("in one component", "with its components kept")
    }
    said.push(
      "the design is linked \{how} already, and this occurrence is one more of that link: `structure: \{asked}` (\{other}) is not applied (component.link_mode changes a link)",
    )
  }
  if flexible {
    if !keeps {
      refuse(
        "`flexible` needs the design's components, and the link to that design keeps it in one component (component.link_mode with `structure: true` changes that)",
      )
    }
    if link.get("file_sha256") is Some(String(kept)) &&
      !is_mark_of(kept, bytes, tree.name(component)) {
      refuse(
        "the linked design has changed since this design last read it: Update Links (component.update_links) first, then insert the flexible occurrence",
      )
    }
  }
  @timeline.changing(model, () => {
    let occurrence = edit(model, tree => {
      tree.need_component(parent)
      tree.free_component(parent)
      tree.holds_nothing(parent)
      id_at(tree.add_occurrence(component, parent, place), "id")
    })
    let mut kept = read(model).as_it_is(component)
    if flexible {
      kept = set_link_mode(
        model,
        component,
        _ => bytes,
        flexible=true,
        occurrence~,
      )
      said.append(kept.said)
    }
    let feature = id_at(link, "feature")
    {
      component,
      occurrence,
      feature,
      bodies: made_by(model, feature),
      components: kept.components,
      joints: if kept.flexible.contains(occurrence) {
        kept.joints
      } else {
        0
      },
      said,
    }
  })
}

///|
fn made_in(root : Map[String, Json], name : String) -> Map[String, Json] {
  match root.get(name) {
    Some(Object(fields)) => fields
    _ => {
      let fields = Map([])
      root[name] = Json::object(fields)
      fields
    }
  }
}

///|
fn to_mat(place : @build.Placement) -> @joints.Mat {
  @joints.Mat::from_columns(place.columns).unwrap_or(@joints.Mat::identity())
}

///|
/// The bodies a feature made, by name.
fn made_by(
  model : @build.Model,
  feature : UInt64,
) -> Array[String] raise @timeline.Refused {
  for f in model.features() {
    if f.id == feature {
      match f.outcome {
        Failed(why) => refuse(why)
        NotCovered(what) => refuse("\{what} can't be done here yet")
        _ => ()
      }
    }
  }
  model
  .own_bodies()
  .iter()
  .filter(b => b.feature == feature)
  .map(b => b.name)
  .to_array()
}

///|
const MAX_FOLDER_DEPTH : Int32 = 8

///|
/// The names of the folders of bodies that hold a body of a component, the outermost first.
fn Tree::folders_of(
  self : Tree,
  component : UInt64,
  body : String,
) -> Array[String] {
  let groups = objects(self.root, "browser_groups")
  let out = []
  let mut at = groups
    .iter()
    .find_first(g => {
      text_at(g, "folder") == "bodies" &&
      id_at(g, "component") == component &&
      g.get("items") is Some(Array(items)) &&
      items.contains(Json::string(body))
    })
  while at is Some(g) && out.length() <= groups.length() {
    out.push(text_at(g, "name"))
    let parent = whole(g.get("parent"))
    at = if parent is None {
      None
    } else {
      groups.iter().find_first(g => whole(g.get("id")) == parent)
    }
  }
  out.rev_in_place()
  out
  .iter()
  .map(name => name.trim().to_owned())
  .filter(name => name != "")
  .take(MAX_FOLDER_DEPTH)
  .map(name => String::from_iter(name.iter().take(128)))
  .to_array()
}

///|
/// Put each body of a link that is in no folder here into folders like those its design has it
/// in, unless it was in some before and was taken out.
fn Tree::take_folders(
  self : Tree,
  component : UInt64,
  names : Array[String],
  taken : Taken,
) -> Unit raise @timeline.Refused {
  guard self.link(component) is Some(link) else { return }
  let inherited = objects(link, "inherited")
  let owners = fields_of(self.root, "body_components")
  for i, name in names {
    guard name != "" && inherited.get(i) is Some(took) else { continue }
    let folder = taken.folders[i]
    let owner = whole(owners.get(name)).unwrap_or(component)
    let here = !self.folders_of(owner, name).is_empty()
    if folder.is_empty() {
      if !here {
        took.remove("group_path")
      }
      continue
    }
    if here || took.get("group_path") is Some(Array([_, ..])) {
      continue
    }
    let mut parent : UInt64? = None
    let mut last = None
    for part in folder {
      let found = objects(self.root, "browser_groups")
        .iter()
        .find_first(g => {
          id_at(g, "component") == owner &&
          text_at(g, "folder") == "bodies" &&
          whole(g.get("parent")) == parent &&
          text_at(g, "name") == part
        })
      let group = match found {
        Some(group) => group
        None => {
          let group : Map[String, Json] = {
            "id": id_json(self.take_id()),
            "name": Json::string(part),
            "component": id_json(owner),
            "folder": "bodies",
            "items": [],
          }
          if parent is Some(parent) {
            group["parent"] = id_json(parent)
          }
          list_of(self.root, "browser_groups").push(Json::object(group))
          group
        }
      }
      parent = Some(id_at(group, "id"))
      last = Some(group)
    }
    if last is Some(group) {
      list_of(group, "items").push(Json::string(name))
      took["group_path"] = Json::array(folder.map(f => Json::string(f)))
    }
  }
}

///|
/// The last part of a file's path.
fn last_name(path : String) -> String {
  path
  .split("/")
  .fold(init="", (_, part) => {
    part.split("\\").fold(init="", (_, part) => part.to_owned())
  })
}

///|
/// A file's name without its ending.
fn stem(name : String) -> String {
  match name.rev_find(".") {
    Some(i) if i > 0 => name[:i].to_owned()
    _ => name
  }
}
