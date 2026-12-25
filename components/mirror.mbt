// Mirror Components (`component.mirror`, crates/engine/src/cmd/component_mirror.rs): parts placed
// again as their mirror image across a plane.

///|
/// A part placed as a mirror image.
pub struct Mirrored {
  source : UInt64
  occurrence : UInt64
  name : String
  component : UInt64
  /// The part's own axis it was turned over along: 0 for X, 1 for Y, 2 for Z.
  axis : Int32
  /// SolidCraft may refuse this one: it may not see that the part is symmetric.
  doubtful : Bool
  /// The Mirror step in the timeline that makes the bodies of an opposite-hand part.
  feature : UInt64?
}

///|
/// The most mirror images a design keeps.
const MAX_MIRRORS : Int32 = 10000

///|
/// Place the occurrences `sources` again as their mirror images in `plane`, a plane as designs save
/// it in the frame of the component `frame`. The same part is placed turned over along an axis it is
/// symmetric about (`along` for one of its own choice); with `opposite` a new part, "Bracket
/// (mirror)", has the bodies mirrored. The images follow their sources and the plane from then on
/// unless `follow` is false.
pub fn mirror(
  model : @build.Model,
  sources : Array[UInt64],
  plane : Json,
  frame~ : UInt64 = 0,
  opposite~ : Bool = false,
  along? : Int32,
  follow~ : Bool = true,
) -> Array[Mirrored] raise @timeline.Refused {
  if sources.is_empty() || sources.length() > 1000 {
    refuse("`components` must list 1…1000 component or occurrence names")
  }
  @timeline.changing(model, () => {
    model.design.write_missing_occurrences()
    let first = read(model)
    let frame = match plane {
      Object({ "type": String("construction"), "feature": id, .. } as plane) if !plane.contains(
          "placement",
        ) =>
        objects(first.root, "features")
        .iter()
        .find_first(f => whole(f.get("id")) == whole(Some(id)))
        .map_or(0UL, f => id_at(f, "component"))
      _ => frame
    }
    model.check_mirrored(sources) catch {
      e => refuse(e.message())
    }
    let made = []
    let seen : Set[UInt64] = Set([])
    // The components that have got a part since the model was built.
    let grown : Set[UInt64] = Set([])
    for source in sources {
      if seen.contains(source) {
        continue
      }
      seen.insert(source)
      let tree = { root: model.design.root(), }
      let o = tree.need_occurrence(source)
      let component = id_at(o, "component")
      let parent = id_at(o, "parent")
      tree.free_component(parent)
      // The images before this one belong to what it shows.
      if grown.iter().any(id => tree.inside(id, component)) {
        model.update()
        grown.clear()
      }
      let image = model.part_image(source, plane, frame, opposite~, along?) catch {
        NotCovered(why) =>
          refuse("This port can't do that yet: \{why.trim_end(chars=",")}.")
        e => refuse(e.message())
      }
      grown.insert(parent)
      guard @joints.Mat::from_columns(image.place) is Some(place) else {
        refuse("the mirrored placement is not a rigid move")
      }
      let o = if opposite {
        let (_, o) = tree.add_placed(
          Some(tree.mirror_name(tree.name(component))),
          parent,
        )
        put(o, place)
        o["grounded"] = false
        o
      } else {
        tree.add_occurrence(component, parent, place)
      }
      let occurrence = id_at(o, "id")
      if follow {
        let assembly = match tree.root.get("assembly") {
          Some(Object(assembly)) => assembly
          _ => {
            let assembly = Map([])
            tree.root["assembly"] = Json::object(assembly)
            assembly
          }
        }
        let mirrors = list_of(assembly, "mirrors")
        if mirrors.length() >= MAX_MIRRORS {
          refuse("the design has too many mirrored occurrences")
        }
        mirrors.push(
          Json::object({
            "occurrence": id_json(occurrence),
            "source": id_json(source),
            "plane": plane,
            "frame": id_json(frame),
            "local": columns_json(image.own),
          }),
        )
      }
      model.design.take_root(tree.root)
      let component = id_at(o, "component")
      let feature = if opposite {
        let point = (v : @values.Vec3) => {
          Json::array([v.x, v.y, v.z].map(v => Json::number(v)))
        }
        let step : @design.NewFeature = {
          kind: "mirror",
          title: "Mirror",
          fields: {
            "component": id_json(component),
            "features": [],
            "plane": {
              "type": "custom",
              "plane": {
                "origin": point(image.middle.origin),
                "x_dir": point(image.middle.x),
                "y_dir": point(image.middle.y),
              },
            },
            "bodies": Json::array(image.bodies.map(name => Json::string(name))),
          },
          inputs: 0,
          bodies: 0,
        }
        Some(model.design.add_feature(step))
      } else {
        None
      }
      made.push({
        source,
        occurrence,
        name: text_at(o, "name"),
        component,
        axis: image.axis,
        doubtful: image.doubtful,
        feature,
      })
    }
    model.update()
    let names : Map[UInt64, Array[String]] = Map([])
    let steps = model.features()
    for image in made {
      guard image.feature is Some(id) &&
        steps.iter().find_first(f => f.id == id) is Some(step) else {
        continue
      }
      // An opposite-hand part whose bodies can't be made is none.
      if step.reason() is Some(why) {
        refuse(why)
      }
      model.set_marker(Int32::max(model.marker(), step.index + 1))
      names[id] = step.after.filter(b => b.feature == id).map(b => b.name)
    }
    if !names.is_empty() {
      model.design.keep_body_names(names)
      model.update()
    }
    made
  })
}

///|
/// `Bracket (mirror)`, or with a number when there is one.
fn Tree::mirror_name(self : Tree, part : String) -> String {
  let taken = Set::from_iter(
    self.components().iter().map(c => text_at(c, "name")),
  )
  let mut name = "\{part} (mirror)"
  for k in 2..<10000 {
    if !taken.contains(name) {
      break
    }
    name = "\{part} (mirror \{k})"
  }
  name
}

///|
fn columns_json(columns : Array[Array[Double]]) -> Json {
  Json::array(columns.map(c => Json::array(c.map(v => Json::number(v)))))
}

///|
/// A part that is placed as a mirror image moves with what it mirrors only (`placed_by_mirror`).
fn Tree::free_of_mirror(
  self : Tree,
  id : UInt64,
) -> Unit raise @timeline.Refused {
  guard self.root.get("assembly") is Some(Object(assembly)) &&
    objects(assembly, "mirrors")
    .iter()
    .find_first(m => id_at(m, "occurrence") == id)
    is Some(mirror) else {
    return
  }
  let name = id => self.occurrence(id).map_or("", o => text_at(o, "name"))
  let source = name(id_at(mirror, "source"))
  refuse(
    "\{name(id)} is placed as the mirror image of \{source}: move \{source} instead",
  )
}
