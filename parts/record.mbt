// What a design keeps of a standard part besides its steps: its family and size, its material, and
// what a parts list says of it. Ported from `set_identity`, `set_part_properties` and
// `soft_washer_warnings` of crates/engine/src/cmd/parts.rs.

///|
/// A part as it was asked for.
priv struct Part {
  family : String
  size : String
  shape : Shape
  modeled : Bool
  material : String
  hardness : String?
  class : String?
  grade : String?
}

///|
fn whole_id(value : Json?) -> UInt64 {
  if value is Some(Number(n, ..)) && n >= 0.0 && n < 9.0e15 {
    n.to_uint64()
  } else {
    0
  }
}

///|
/// The table `key` of a design's file, to change.
fn table_of(fields : Map[String, Json], key : String) -> Map[String, Json] {
  match fields.get(key) {
    Some(Object(table)) => table.copy()
    _ => Map([])
  }
}

///|
/// The entry of the list `list` with the id `id`.
fn entry_of(
  root : Map[String, Json],
  list : String,
  id : UInt64,
) -> Map[String, Json]? {
  if root.get(list) is Some(Array(items)) {
    for item in items {
      if item is Object(item) && whole_id(item.get("id")) == id {
        return Some(item)
      }
    }
  }
  None
}

///|
/// After how many steps the design is now: all, unless its history is rolled back.
fn present(model : @build.Model) -> Int32 raise {
  model.design.rolled_to().unwrap_or(model.features().length())
}

///|
/// Make the steps of a part in its component. A thread that can't be noted is left off, as
/// SolidCraft leaves it off; one that can't be cut takes everything back. Gives why a thread was
/// left off.
fn build_part(
  model : @build.Model,
  component : UInt64,
  family : String,
  shape : Shape,
  modeled : Bool,
  body? : String,
) -> String? raise {
  let marker = present(model)
  let count = model.features().length()
  let maker : Maker = { design: model.design, component, walls: [], body, }
  let threading = maker.shape(family, shape, modeled)
  let before = model.design.copy()
  let mut noted = false
  let mut left_off = None
  if threading is Some(threading) {
    try {
      maker.thread(threading, modeled)
      noted = true
    } catch {
      e => if modeled { raise e } else { left_off = Some(@timeline.said(e)) }
    }
  }
  // The steps go in at the marker, which moves past them.
  let worked_out = () => {
    model.update()
    let end = marker + model.features().length() - count
    model.set_marker(end)
    end
  }
  let mut end = worked_out()
  let wrong = (first : Int32) => {
    let mut why = None
    for i in first..<end {
      if why is None {
        match model.features()[i].outcome {
          Failed(w) => why = Some(w)
          NotCovered(w) => why = Some("this port can't do that yet: \{w}")
          _ => ()
        }
      }
    }
    why
  }
  if noted && !modeled && wrong(end - 1) is Some(why) {
    left_off = Some(why)
    model.design.restore(before)
    end = worked_out()
  }
  if wrong(marker) is Some(why) {
    refuse(why)
  }
  left_off.map(why => "the part has no thread: \{why}")
}

///|
/// Write down what a new part is. Gives the name its component has.
fn finish(
  model : @build.Model,
  component : UInt64,
  part : Part,
) -> String raise {
  let root = model.design.root()
  let materials = table_of(root, "materials")
  for b in model.own_bodies() {
    if b.component == component {
      if part.material == "Default" {
        materials.remove(b.name)
      } else {
        materials[b.name] = Json::string(part.material)
      }
    }
  }
  keep_materials(root, materials)
  let entry = write_part(model, root, component, part, None)
  let metadata = table_of(entry, "metadata")
  let own : Map[String, Json] = Map([])
  for
    pair in [
      ("hardness_class", part.hardness),
      ("property_class", part.class),
      ("grade", part.grade),
    ] {
    if pair.1 is Some(text) {
      own[pair.0] = Json::string(text)
    }
  }
  if !own.is_empty() {
    metadata[PART_PROPERTIES] = Json::object(own)
  }
  entry["metadata"] = Json::object(metadata)
  model.design.take_root(root)
  model.update()
  name_of(entry)
}

///|
fn name_of(entry : Map[String, Json]) -> String {
  match entry.get("name") {
    Some(String(name)) => name
    _ => ""
  }
}

///|
fn keep_materials(
  root : Map[String, Json],
  materials : Map[String, Json],
) -> Unit {
  if materials.is_empty() {
    root.remove("materials")
  } else {
    root["materials"] = Json::object(materials)
  }
}

///|
/// Its size among the design's standard parts, its number and description, and the look of a
/// bearing. A number or description that isn't as it was, `was`, is somebody's own and stays.
/// Gives the component's entry in `root`.
fn write_part(
  model : @build.Model,
  root : Map[String, Json],
  component : UInt64,
  part : Part,
  was : (String, String)?,
) -> Map[String, Json] raise {
  if part.shape is Bearing(..) &&
    model.own_bodies().iter().find_first(b => b.component == component)
    is Some(body) {
    shade_recess(root, body, part.shape)
  }
  let kept : Map[String, Json] = {
    "family": Json::string(part.family),
    "size": Json::string(part.size),
  }
  if part.shape.length() is Some(length) {
    kept["length"] = Json::number(length)
  }
  if part.modeled {
    kept["thread"] = "modeled"
  }
  let parts = table_of(root, "parts")
  parts["\{component}"] = Json::object(kept)
  root["parts"] = Json::object(parts)
  guard entry_of(root, "components", component) is Some(entry) else {
    refuse("no component `\{component}`")
  }
  let metadata = table_of(entry, "metadata")
  let (number, description) = identity(
    part.family,
    part.size,
    part.shape,
    part.modeled,
  )
  for
    row in [
      ("part_number", number, was.map(w => w.0)),
      ("description", description, was.map(w => w.1)),
    ] {
    let (key, text, old) = row
    match metadata.get(key) {
      Some(String(now)) if was is Some(_) && Some(now) != old => ()
      _ => metadata[key] = Json::string(text)
    }
  }
  entry["metadata"] = Json::object(metadata)
  entry
}

///|
/// The recess between the rings of a bearing is lighter than they are.
fn shade_recess(
  root : Map[String, Json],
  body : @build.Body,
  shape : Shape,
) -> Unit {
  guard shape is Bearing(bore~, outer~, width~, land~, ..) else { return }
  let looks = table_of(root, "appearances")
  let faces = match looks.get("faces") {
    Some(Array(faces)) => faces.copy()
    _ => []
  }
  let z = least(BEARING_RECESS, width / 2.0) / 2.0
  // The second and the fourth line of the outline.
  for wall in [(bore / 2.0 + land, 2), (outer / 2.0 - land, 4)] {
    let (r, line) = wall
    faces.push({
      "body": Json::string(body.name),
      "point": [Json::number(r), 0, Json::number(z)],
      "look": { "name": "Custom", "color": [196, 199, 204], "opacity": 1 },
      "name": Json::string("F\{body.feature}:side:l\{line}"),
    })
  }
  looks["faces"] = Json::array(faces)
  root["appearances"] = Json::object(looks)
}

///|
/// Put places of parts where they were asked for.
fn place(
  model : @build.Model,
  poses : Array[(UInt64, Array[Array[Double]])],
) -> Unit raise {
  let root = model.design.root()
  for pose in poses {
    guard entry_of(root, "occurrences", pose.0) is Some(entry) else {
      refuse("no occurrence `\{pose.0}`")
    }
    entry["transform"] = Json::array(
      pose.1.map(c => Json::array(c.map(v => Json::number(v)))),
    )
  }
  model.design.take_root(root)
  model.update()
}

///|
/// Warnings for a washer of the softest class under a screw of property class 10.9 or 12.9, which
/// can sink into it; of the pairs with `component` in them.
fn soft_washers(
  model : @build.Model,
  setting : @joints.Setting,
  component : UInt64,
) -> Array[String] raise {
  let root = model.design.root()
  let parts = table_of(root, "parts")
  let soft = hardness_classes[0]
  let part = (of : UInt64) => {
    guard parts.get("\{of}")
      is Some(
        Object({ "family": String(family), "size": String(size), .. } as p),
      ) &&
      entry_of(root, "components", of) is Some(entry) else {
      return None
    }
    let own = table_of(table_of(entry, "metadata"), PART_PROPERTIES)
    let length = match p.get("length") {
      Some(Number(l, ..)) => Some(l)
      _ => None
    }
    let name = match entry.get("name") {
      Some(String(name)) => name
      _ => ""
    }
    Some((family, size, length, own, name))
  }
  // The bore of a soft washer, and the class and length of a strong screw.
  let washers : Map[UInt64, (Double, String)] = Map([])
  let screws : Map[UInt64, (String, Double, String)] = Map([])
  let occurrences = []
  if root.get("occurrences") is Some(Array(items)) {
    for item in items {
      guard item is Object(item) else { continue }
      let (id, of) = (whole_id(item.get("id")), whole_id(item.get("component")))
      occurrences.push((id, of))
      guard !washers.contains(of) &&
        !screws.contains(of) &&
        part(of) is Some((family, size, length, own, name)) else {
        continue
      }
      if has_hardness(family) &&
        own.get("hardness_class") == Some(Json::string(soft)) {
        if shape(family, size, None) is Ring(d_in~, ..) {
          washers[of] = (d_in, name)
        }
      } else if own.get("property_class") is Some(String(class)) &&
        high_property_classes.contains(class) {
        if shape(family, size, length) is Screw(len~, ..) {
          screws[of] = (class, len, name)
        }
      }
    }
  }
  let out = []
  for w in occurrences {
    guard washers.get(w.1) is Some((bore, washer)) else { continue }
    let at = setting.world(w.0).point(@values.vec3(0, 0, 0))
    for s in occurrences {
      guard (w.1 == component || s.1 == component) &&
        screws.get(s.1) is Some((class, len, screw)) &&
        setting.world(s.0).inverse() is Some(back) else {
        continue
      }
      let p = back.point(at)
      if (p.x * p.x + p.y * p.y).sqrt() <= bore / 2.0 &&
        p.z <= 1.0e-6 &&
        p.z >= -len - 1.0e-6 {
        let text = "\{washer} is \{soft}, softer than 300 HV, under a property class \{class} screw (\{screw}): it can embed under the clamp load; use 300 HV or harder"
        if !out.contains(text) {
          out.push(text)
        }
      }
    }
  }
  out
}
