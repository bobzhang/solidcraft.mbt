// Bodies made of triangles, from mesh files. Ported from `Body::require_brep` and
// `mesh_transformed` of `crates/kernel-solidcore/src`, and `mesh_refusal` and `mesh_left_alone` of
// `crates/doc/src/eval.rs`.
//
// They have no exact record: `brep` is none, and `mesh` tells them from bodies that this package
// can't make.

///|
/// The triangles of a body and where they are.
pub struct Mesh {
  /// The triangles as the step that made them left them, and where the body has been taken since:
  /// bodies that differ in place only have the same ones.
  own : @trimesh.Body
  by : Placement
  priv mut there : @trimesh.Body?
}

///|
fn Mesh::new(own : @trimesh.Body) -> Mesh {
  { own, by: Placement::identity(), there: Some(own), }
}

///|
/// The triangles where the body is.
pub fn Mesh::body(self : Mesh) -> @trimesh.Body {
  match self.there {
    Some(there) => there
    None => {
      let there = self.own.moved(
        self.by.axis(0),
        self.by.axis(1),
        self.by.axis(2),
        self.by.point(@values.vec3_zero),
      )
      self.there = Some(there)
      there
    }
  }
}

///|
/// How many triangles it has.
pub fn Mesh::count(self : Mesh) -> Int32 {
  self.own.triangles.length()
}

///|
fn Mesh::box(self : Mesh) -> Box {
  let (lo, hi) = self.body().bounds()
  { lo, hi, }
}

///|
fn Mesh::moved(self : Mesh, by : Placement) -> Mesh raise Failure {
  if by.columns.any(column => column.any(x => !@values.is_finite(x))) {
    raise Kernel("non-finite transform")
  }
  let all = self.by.then(by)
  if by.map_kind() is Some(Rigid) &&
    (self.by.is_identity() || self.by.map_kind() is Some(Rigid)) {
    { own: self.own, by: all, there: None, }
  } else {
    { own: self.body(), by, there: None, }
  }
}

///|
/// What a step of this kind is called where it needs a solid.
fn step_words(kind : String) -> String {
  match kind {
    "combine" => "a boolean"
    "delete_face" => "Delete Face"
    "surface_extend" => "extend"
    "surface_offset" => "offset"
    "offset_face" => "offset faces"
    "transform_face" | "replace_face" => "moving faces"
    "surface_match" => "match"
    "surface_boundary" => "boundary surface"
    "surface_trim" => "a trim tool"
    "surface_fair" => "fair"
    "surface_ruled" => "ruled surface"
    "split" => "split"
    "solid_sweep" => "swept volume"
    "vertex_chamfer" => "a vertex chamfer"
    kind => kind.replace_all(old="_", new=" ")
  }
}

///|
/// What a cut or an intersect says of the mesh body `name`.
fn mesh_refusal(name : String, intersect~ : Bool) -> String {
  let verb = if intersect { "an intersect" } else { "a cut" }
  "\{name} is a mesh body, and \{verb} needs a solid: use Convert Mesh to make it a solid first"
}

///|
const NEEDS_SOLID : String = "needs a solid body; mesh bodies can only be moved, measured and exported"

///|
/// Why step `f` failed, where what it works on is a mesh: then SolidCraft doesn't do it either.
fn Run::mesh_failure(self : Run, f : Feature, why : Failure) -> Failure {
  guard why is NotCovered(what) &&
    what.has_suffix(", which this step works on,") &&
    self.bodies.iter().any(b => b.is_mesh() && what.contains("`\{b.name}`")) else {
    return why
  }
  match f.kind {
    "fillet" | "chamfer" => Invalid("none of the selected edges exist any more")
    "thread" => Invalid("no cylindrical face there to thread")
    _ => {
      let joins = f.text("operation", "") is ("join" | "cut" | "intersect")
      let what = if joins { "a boolean" } else { step_words(f.kind) }
      Invalid("invalid input: \{what} \{NEEDS_SOLID}")
    }
  }
}

///|
/// The bodies a cut or an intersection changes: a mesh is no solid to cut. A cut that names no
/// body leaves the meshes alone when it has a solid to cut.
fn Run::without_meshes(
  self : Run,
  targets : Array[Int32],
  kind : BooleanKind,
  named : Array[String],
) -> Array[Int32] raise Failure {
  if kind is Join {
    return targets
  }
  guard targets.iter().find_first(i => self.bodies[i].is_mesh()) is Some(first) else {
    return targets
  }
  let solids = targets.filter(i => {
    !self.bodies[i].is_mesh() && !self.bodies[i].is_surface()
  })
  if kind is Cut && named is ([] | ["*"]) && !solids.is_empty() {
    return targets.filter(i => !self.bodies[i].is_mesh())
  }
  raise Invalid(
    mesh_refusal(self.bodies[first].name, intersect=kind is Intersect),
  )
}

///|
/// Says of a cut that took nothing away which mesh its tools come near, and leave alone: only
/// their boxes are compared (`mesh_left_alone`).
fn Run::note_mesh(
  self : Run,
  f : Feature,
  named : Array[String],
  tools : Array[Operand],
) -> Unit raise Failure {
  if !(named is ([] | ["*"])) || !self.bodies.any(b => b.is_mesh()) {
    return
  }
  let frame = self.document.component_transform(f.component)
  let reach = tools.map(t => outer_box(t.brep))
  for i in self.targets(f, named) {
    let body = self.bodies[i]
    guard body.shape.mesh is Some(mesh) else { continue }
    let world = self.world(body)
    let box = if world == frame {
      mesh.box()
    } else {
      guard frame.inverse() is Some(back) else { continue }
      mesh.moved(back.times(world)).box()
    }
    if reach.any(tool => !tool.apart(box)) {
      self.notes.push(
        "it comes near a mesh, which it leaves alone: \{mesh_refusal(body.name, intersect=false)}",
      )
      return
    }
  }
}

///|
/// Whether it is made of triangles from a file, not of faces.
fn Body::is_mesh(self : Body) -> Bool {
  self.shape.mesh is Some(_)
}

///|
/// How many bodies aren't meshes.
fn Run::solids(self : Run) -> Int32 {
  let mut n = 0
  for b in self.bodies {
    if !b.is_mesh() {
      n += 1
    }
  }
  n
}

///|
/// The one body that isn't a mesh.
fn Run::only_solid(self : Run) -> Int32? {
  let mut only = None
  for i, b in self.bodies {
    if !b.is_mesh() {
      if only is Some(_) {
        return None
      }
      only = Some(i)
    }
  }
  only
}
