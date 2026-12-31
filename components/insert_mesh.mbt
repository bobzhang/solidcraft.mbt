// Insert Mesh: the meshes of a file as bodies in a component of their own. Ported from `add_mesh`
// of `crates/engine/src/cmd/file.rs`, and `component_name` and `move_to_origin` of
// `crates/engine/src/cmd/file_import.rs`.

///|
/// The longest name of the component, in characters.
const MAX_NAME = 128

///|
/// What inserting a mesh file made.
pub struct InsertedMesh {
  component : UInt64
  occurrence : UInt64
  feature : UInt64
  /// The names of its bodies here.
  bodies : Array[String]
  /// How far it was moved to stand at the origin. None: it is where the file has it.
  moved : @values.Vec3?
  said : Array[String]
}

///|
/// Insert the meshes that `@trimesh.read` read into a new component of the active one, named
/// `name` or after the file. With `origin` it is placed with its middle over the origin and its
/// lowest point on Z = 0; the points stay as the file has them.
pub fn insert_mesh(
  model : @build.Model,
  active : Active,
  read : @trimesh.Read,
  name? : String,
  origin~ : Bool = false,
) -> InsertedMesh raise @timeline.Refused {
  if model.marker() < model.features().length() {
    refuse("move the timeline marker to the end before inserting a mesh")
  }
  let given = name.map(n => n.trim().to_owned()).filter(n => n != "")
  let title = given.unwrap_or(read.name)
  let named = shortened(
    given.unwrap_or_else(() => {
      let stem = @trimesh.stem(read.file).trim().to_owned()
      if stem == "" {
        "Import"
      } else {
        stem
      }
    }),
  )
  let shift = if origin { to_origin(read) } else { None }
  @timeline.changing(model, () => {
    let parent = active.component
    let (component, occurrence) = edit(model, tree => {
      tree.need_component(parent)
      tree.free_component(parent)
      tree.holds_nothing(parent)
      let (id, o) = tree.add_placed(Some(named), parent)
      if shift is Some(shift) {
        guard @joints.Mat::from_columns([
            [1, 0, 0, 0],
            [0, 1, 0, 0],
            [0, 0, 1, 0],
            [shift.x, shift.y, shift.z, 1],
          ])
          is Some(place) &&
          place.is_placement() else {
          refuse(
            "moving the import to the origin takes it out of a placement within 1e9 mm",
          )
        }
        o["transform"] = matrix_json(place)
      }
      (id, id_at(o, "id"))
    })
    let files = []
    let meshes = read.meshes.map(mesh => {
      let packed = mesh.pack()
      let file = @design.part_file(packed, "mesh")
      files.push((file, packed))
      let out : Map[String, Json] = {
        "name": Json::string(mesh.name),
        "positions": [],
        "triangles": [],
        "mesh_blob": Json::string(file),
      }
      if !mesh.diagonals.is_empty() {
        let ends = []
        for d in mesh.diagonals {
          ends.push(Json::number(d.0.to_double()))
          ends.push(Json::number(d.1.to_double()))
        }
        out["fan_diagonals"] = Json::array(ends)
      }
      if mesh.color is Some((r, g, b)) {
        out["color"] = Json::array(
          [r, g, b].map(c => Json::number(c.to_double())),
        )
      }
      Json::object(out)
    })
    model.design.keep_files(files)
    let feature = model.design.add_feature({
      kind: "mesh_import",
      title: named,
      fields: {
        "component": id_json(component),
        "file": Json::string(read.file),
        "meshes": Json::array(meshes),
        "body_names": Json::array(read.meshes.map(m => Json::string(m.name))),
      },
      inputs: 0,
      bodies: 0,
    })
    model.design.rename_feature(feature, title)
    model.update()
    model.set_marker(model.features().length())
    let bodies = made_by(model, feature)
    model.design.keep_body_names(Map([(feature, bodies)]))
    {
      component,
      occurrence,
      feature,
      bodies,
      moved: shift,
      said: read.said.copy(),
    }
  })
}

///|
/// The first characters of a name.
fn shortened(name : String) -> String {
  let out = StringBuilder()
  for i, c in name.iter() {
    if i == MAX_NAME {
      break
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
/// The way from where the file has its meshes to the origin.
fn to_origin(read : @trimesh.Read) -> @values.Vec3? raise @timeline.Refused {
  let mut all : (@values.Vec3, @values.Vec3)? = None
  for mesh in read.meshes {
    let body = mesh.body() catch { Refused(why) => refuse(why) }
    let (low, high) = body.bounds()
    all = match all {
      None => Some((low, high))
      Some((l, h)) =>
        Some(
          (
            @values.vec3(
              Double::min(l.x, low.x),
              Double::min(l.y, low.y),
              Double::min(l.z, low.z),
            ),
            @values.vec3(
              Double::max(h.x, high.x),
              Double::max(h.y, high.y),
              Double::max(h.z, high.z),
            ),
          ),
        )
    }
  }
  all.map(b => {
    let (low, high) = b
    @values.vec3(-(low.x + high.x) / 2, -(low.y + high.y) / 2, -low.z)
  })
}
