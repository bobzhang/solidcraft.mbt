// The commands on the mesh bodies of a design: Convert Mesh and Reduce Mesh. Ported from
// `crates/engine/src/cmd/mesh.rs`.

///|
using @timeline {type Refused}

///|
fn[T] refuse(why : String) -> T raise Refused {
  raise Refused(why)
}

///|
/// The body a name means: one of the design's own as it is named, else the one that a place shows.
fn body_named(
  model : @build.Model,
  given : String,
) -> @build.Body raise Refused {
  let own = model.own_bodies()
  if own.iter().find_first(b => b.name == given) is Some(b) {
    return b
  }
  for shown in model.bodies() {
    if shown.title == given || shown.key == given {
      if own.iter().find_first(b => b.name == shown.name) is Some(b) {
        return b
      }
    }
  }
  refuse("no body `\{given}`")
}

///|
/// What a body that is not a mesh is.
fn kind_of(b : @build.Body) -> String {
  if b.sheet {
    "a surface body"
  } else {
    "a solid body"
  }
}

///|
/// The name of a component, and of the design for its top level.
fn component_name(model : @build.Model, id : UInt64) -> String {
  if model.components().iter().find_first(c => c.id == id) is Some(c) {
    c.name
  } else if (model.design.root() catch { _ => Map([]) }).get("name")
    is Some(String(name)) {
    name
  } else {
    "the design"
  }
}

///|
/// Whether a component is `outer` or in it.
fn within(model : @build.Model, inner : UInt64, outer : UInt64) -> Bool {
  let mut at = inner
  for _ in 0..<1000 {
    if at == outer {
      return true
    }
    guard model.components().iter().find_first(c => c.id == at) is Some(c) else {
      return false
    }
    at = c.parent
  }
  false
}

///|
fn check_active(
  model : @build.Model,
  active : @components.Active,
  b : @build.Body,
) -> Unit raise Refused {
  if !within(model, b.component, active.component) {
    refuse("activate component '\{component_name(model, b.component)}' first")
  }
}

///|
/// How a mesh becomes a solid.
pub(all) enum Method {
  /// Its flat parts as faces, every other triangle as one.
  Standard
  /// Planes, cylinders, cones, spheres and tori where its triangles lie on them.
  Reconstruct
}

///|
/// What a step on a mesh body made.
pub struct MeshStep {
  feature : UInt64
  /// The body it made, or made of the mesh.
  body : String
  said : Array[String]
}

///|
/// Make a solid of a mesh body, in the body's own component and under the same name unless
/// another is given. `tolerance` is a length as it is typed.
pub fn convert_mesh(
  model : @build.Model,
  active : @components.Active,
  body : String,
  tolerance~ : String = "0.05 mm",
  how~ : Method = Standard,
  repair~ : Bool = false,
  name? : String,
) -> MeshStep raise Refused {
  let b = body_named(model, body)
  if b.shape.mesh is None {
    refuse("`\{body}` is already \{kind_of(b)}: there is nothing to convert")
  }
  check_active(model, active, b)
  length(model, "tolerance", tolerance) |> ignore
  let fields : Map[String, Json] = {
    "body": Json::string(b.name),
    "tolerance": Json::string(tolerance),
  }
  if how is Reconstruct {
    fields["method"] = "reconstruct"
  }
  if repair {
    fields["repair"] = true
  }
  add_step(
    model,
    b.component,
    "mesh_convert",
    "ConvertMesh",
    fields,
    1,
    name.unwrap_or(b.name),
    asked=name is Some(_),
  )
}

///|
/// How far a mesh is reduced.
pub(all) enum Amount {
  /// To this many triangles.
  Triangles(Int32)
  /// To this share of its triangles, in percent.
  Percent(Double)
}

///|
/// A reduced copy of a mesh body.
pub struct Reduced {
  step : MeshStep
  original : Int32
  target : Int32
  achieved : Int32
}

///|
/// Make a copy of a mesh body with fewer triangles, in the body's own component.
pub fn reduce_mesh(
  model : @build.Model,
  active : @components.Active,
  body : String,
  to : Amount,
  name? : String,
) -> Reduced raise Refused {
  let b = body_named(model, body)
  guard b.shape.mesh is Some(mesh) else {
    refuse("`\{body}` is \{kind_of(b)}, not a mesh body")
  }
  check_active(model, active, b)
  let original = mesh.count()
  let fields : Map[String, Json] = { "body": Json::string(b.name) }
  let target = match to {
    Triangles(n) => {
      if n <= 0 {
        refuse("triangle_count must be a positive integer")
      }
      fields["triangle_count"] = Json::number(n.to_double())
      n
    }
    Percent(p) => {
      if !(p > 0.0 && p < 100.0) {
        refuse("percentage must be finite and strictly between 0 and 100")
      }
      fields["percentage"] = Json::number(p)
      Int32::max((original.to_double() * p / 100.0).floor().to_int(), 1)
    }
  }
  if target >= original {
    refuse(
      "target \{target} must be less than the original \{original} triangles",
    )
  }
  let step = add_step(
    model,
    b.component,
    "mesh_reduce",
    "ReduceMesh",
    fields,
    0,
    name.unwrap_or(free_name(model, "\{b.name} Reduced")),
    asked=name is Some(_),
  )
  let achieved = match body_named(model, step.body).shape.mesh {
    Some(mesh) => mesh.count()
    None => refuse("reduction did not create a mesh")
  }
  { step, original, target, achieved, }
}

///|
/// `name`, or `name (2)`, `name (3)`… when a body has it.
fn free_name(model : @build.Model, name : String) -> String {
  let taken = Set::from_iter(model.own_bodies().iter().map(b => b.name))
  let mut out = name
  for i = 2; taken.contains(out); i = i + 1 {
    out = "\{name} (\{i})"
  }
  out
}

///|
/// Add a step that makes one body. Nothing is changed where it fails.
fn add_step(
  model : @build.Model,
  component : UInt64,
  kind : String,
  title : String,
  fields : Map[String, Json],
  inputs : Int32,
  name : String,
  asked~ : Bool,
) -> MeshStep raise Refused {
  let name = name.trim().to_owned()
  if component != 0 {
    fields["component"] = Json::number(component.to_double())
  }
  fields["body_names"] = [Json::string(name)]
  if asked {
    fields["requested_body_names"] = [Json::string(name)]
  }
  @timeline.changing(model, () => {
    let feature = model.design.add_feature({
      kind,
      title,
      fields,
      inputs,
      bodies: 0,
    })
    rebuild(model)
    if trouble(model, feature) is Some(why) {
      refuse(why)
    }
    guard model.own_bodies().iter().find_first(b => b.feature == feature)
      is Some(made) else {
      refuse("it made no body")
    }
    let said = match model.features().iter().find_first(f => f.id == feature) {
      Some(f) => f.notes.copy()
      None => []
    }
    { feature, body: made.name, said, }
  })
}

///|
/// Build the design again after steps were added, up to where it is rolled back to.
fn rebuild(model : @build.Model) -> Unit raise {
  model.update()
  model.set_marker(
    model.design.rolled_to().unwrap_or(model.features().length()),
  )
}

///|
/// Why a step made nothing.
fn trouble(model : @build.Model, feature : UInt64) -> String? {
  guard model.features().iter().find_first(f => f.id == feature) is Some(f) else {
    return None
  }
  match f.outcome {
    Failed(why) => Some(why)
    NotCovered(what) => Some("\{what} can't be done here yet")
    _ => None
  }
}

///|
/// A length as it was typed, in mm; `what` names it in a refusal.
fn length(
  model : @build.Model,
  what : String,
  text : String,
) -> Double raise Refused {
  let v = model.design.length(text) catch {
    Invalid(why) => refuse("\{what}: \{why}")
  }
  if !v.is_finite() {
    refuse("`\{what}` must be a finite length")
  }
  v
}
