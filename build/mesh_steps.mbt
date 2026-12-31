// The steps that make and change mesh bodies. Ported from the `MeshImport`, `MeshConvert` and
// `MeshReduce` arms of `eval_feature_kind`, `build_import_mesh` and `repair_closes` of
// `crates/doc/src/eval.rs`, and `mesh_faces_named` of `crates/doc/src/lineage.rs`.

///|
/// The meshes of a file as bodies.
fn Run::mesh_import_step(self : Run, f : Feature) -> Unit raise Failure {
  let own = []
  let made = []
  for k, item in list_in(f.fields, "meshes") {
    guard item is Object(item) else {
      raise Failure::Invalid("damaged design: mesh \{k + 1} is not whole")
    }
    let name = match item.get("name") {
      Some(String(name)) => name
      _ => raise Failure::Invalid("damaged design: mesh \{k + 1} has no name")
    }
    let shape = self.imported_mesh(f, k, name, item)
    own.push(name)
    made.push((shape, mesh_look(item)))
  }
  let names = import_names(self.names(), f.body_names, own, Set([]))
  for k, name in names {
    guard name is Some(name) else { continue }
    let (shape, file_look) = made[k]
    self.add(f, name, shape, file_look~)
  }
}

///|
/// The body of the mesh `item`, from its file in the package or from the design's own text.
fn Run::imported_mesh(
  self : Run,
  f : Feature,
  k : Int32,
  name : String,
  item : Map[String, Json],
) -> Shape raise Failure {
  let build = (source : @trimesh.Source) => {
    let body = source.body() catch {
      Refused(why) => raise mesh_file_failure(name, why)
    }
    Shape::new(None, [], mesh=Mesh::new(body))
  }
  let inline = !list_in(item, "positions").is_empty() ||
    !list_in(item, "triangles").is_empty()
  if inline || !(item.get("mesh_blob") is Some(String(_))) {
    return self.one("mesh|\{f.id}|\{k}", () => {
      let source = @design.mesh_in(item) catch {
        e => raise Failure::Invalid(e.to_string())
      }
      guard source is Some(source) else {
        raise Failure::Invalid("mesh `\{name}`: mesh has no triangles")
      }
      build(source)
    })
  }
  let file = match item.get("mesh_blob") {
    Some(String(file)) => file
    _ => ""
  }
  self.one("mesh|\{f.id}|\{k}|\{file}", () => {
    let (bytes, diagonals) = (
      self.design.blob(file),
      @design.mesh_diagonals(item),
    ) catch {
      e => raise Failure::Invalid(e.to_string())
    }
    guard bytes is Some(bytes) else {
      raise Failure::Invalid(
        "mesh `\{name}`: the design has lost its file `\{file}`",
      )
    }
    let source = @trimesh.unpack(bytes, name, diagonals~) catch {
      Refused(why) => raise mesh_file_failure(name, why)
    }
    build(source)
  })
}

///|
/// Why a mesh of a file is no body. What the mesh package says of one starts with its name.
fn mesh_file_failure(name : String, why : String) -> Failure {
  let head = "mesh `\{name}`: "
  let why = match why.strip_prefix(head) {
    Some(rest) => rest.to_owned()
    None => why
  }
  Invalid("\{head}invalid input: \{why}")
}

///|
/// The colour a mesh has from its file, from 0 to 1.
fn mesh_look(item : Map[String, Json]) -> FileLook? {
  guard item.get("color")
    is Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) else {
    return None
  }
  let level = (x : Double) => {
    if x > 0 {
      (Double::min(x, 1) * 255).round().to_int()
    } else {
      0
    }
  }
  Some({
    body: Some({
      color: (level(r), level(g), level(b)),
      opacity: 1,
      name: None,
    }),
    faces: Map([]),
  })
}

///|
/// The mesh body a step works on, which has to be of the step's component.
fn Run::mesh_named(
  self : Run,
  f : Feature,
  doing : String,
) -> (Int32, @trimesh.Body) raise Failure {
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else {
    raise Failure::Unknown("body `\{name}`")
  }
  let body = self.bodies[i]
  if body.component != f.component {
    raise Failure::Invalid(
      "activate the mesh body's component before \{doing} it",
    )
  }
  if body.shape.mesh is Some(mesh) {
    return (i, mesh.body())
  }
  if body.shape.brep is None {
    raise Failure::NotCovered("`\{name}`, which this step works on,")
  }
  raise Failure::Invalid("select a mesh body")
}

///|
/// A mesh body as a solid, in its place and by its name.
fn Run::mesh_convert_step(self : Run, f : Feature) -> Unit raise Failure {
  let tolerance = self.length_of(f, "tolerance")
  let (i, mesh) = self.mesh_named(f, "converting")
  let body = self.bodies[i]
  let repair = is_on(f.fields, "repair")
  let method_ = f.text("method", "standard")
  let name = match f.body_names.get(0) {
    Some(stored) if stored.trim() != "" && stored.trim() != body.name =>
      self.unique_name(stored.trim().to_owned())
    _ => body.name
  }
  let key = "mesh convert|\{f.id}|\{body.shape.revision}|\{bits(tolerance)}|\{method_}|\{repair}\{self.naming_key(name)}"
  let shape = self.one(key, () => {
    let (points, triangles) = if repair {
      let mended = @meshfix.repair(mesh.points, mesh.triangles) catch {
        Refused(why) => raise Failure::Invalid(why)
      }
      (mended.points, mended.triangles)
    } else {
      (mesh.points, mesh.triangles)
    }
    let refused = (why : String) => {
      // Said only where the repair closes the mesh.
      let hint = !repair && !mesh.closed && closes(points, triangles)
      Failure::Invalid(if hint { why + REPAIR_HINT } else { why })
    }
    let (brep, digest, face, said) = match method_ {
      "standard" => {
        let made = @facets.solid(points, triangles, tolerance) catch {
          Refused(why) => raise refused(why)
        }
        (
          made.body,
          mesh_digest(
            STANDARD,
            if made.parts {
              0
            } else {
              1
            },
            1,
            tolerance,
            points,
            triangles,
          ),
          // A number that may be another face's in SolidCraft isn't given as its name.
          if made.in_order {
            "face"
          } else {
            "own"
          },
          "",
        )
      }
      "reconstruct" => {
        let made = @untessellate.reconstruct(points, triangles, tolerance) catch {
          Refused(why) => raise refused(why)
        }
        let said = if made.facets > 0 {
          "\{made.fitted} faces on planes, cylinders, cones, spheres or tori; \{made.facets} faces left as the mesh's facets, which no primitive holds within \{made.tolerance} mm"
        } else {
          ""
        }
        (
          made.body,
          mesh_digest(RECONSTRUCT, 0, 1, tolerance, points, triangles),
          // SolidCraft may have united such faces, and then its numbers are others.
          if flush_neighbours(made.body) {
            "own"
          } else {
            "face"
          },
          said,
        )
      }
      other =>
        raise Failure::Invalid(
          "damaged design: no method `\{other}` to convert",
        )
    }
    let roles = Array::makei(brep.faces.length(), k => {
      ["mesh:\{digest}:\{face}:\{k}"]
    })
    Shape::new(Some(brep), self.names_in(name, made_names(roles, f.id)), said~)
  })
  if shape.said != "" {
    self.notes.push(shape.said)
  }
  self.bodies[i] = {
    ..body,
    name,
    feature: f.id,
    changed: [self.at],
    shape,
    prism: None,
    depth: self.depth,
    threads: [],
    threads_doubt: None,
  }
  self.touch(name)
}

///|
/// Whether two flat faces on either side of an edge lie in one plane, as facets of one side do.
fn flush_neighbours(brep : @brep.Brep) -> Bool {
  let planes = brep.faces.map(f => {
    let (at, way) = match f.surface {
      Plane(origin~, u_axis~, v_axis~) => (origin, u_axis.cross(v_axis))
      PlaneThrough(origin~, u_point~, v_point~) =>
        (origin, (u_point - origin).cross(v_point - origin))
      _ => return None
    }
    Some((at, way.scale(1.0 / way.len())))
  })
  for e in brep.edges {
    guard e.uses is [a, b, ..] && a.face != b.face else { continue }
    guard (planes[a.face], planes[b.face]) is (Some(p), Some(q)) else {
      continue
    }
    if p.1.cross(q.1).len() < 1.0e-4 {
      return true
    }
  }
  false
}

///|
/// Whether the repair closes this mesh.
fn closes(
  points : Array[@values.Vec3],
  triangles : Array[(Int32, Int32, Int32)],
) -> Bool {
  ignore(@meshfix.repair(points, triangles)) catch {
    _ => return false
  }
  true
}

///|
const REPAIR_HINT : String = "; Repair mesh first (under Options) closes this mesh, filling its holes and dropping repeated facets: turn it on and convert again"

///|
const STANDARD : Bytes = b"solidcraft-mesh-reconstruction-v6"

///|
const RECONSTRUCT : Bytes = b"solidcraft-mesh-untessellate-v1"

///|
/// The digits that name the faces of a solid made of this mesh: of the method (`prefix`, its
/// `kind` and the `order` it has faces in), the tolerance and the mesh.
fn mesh_digest(
  prefix : Bytes,
  kind : Int32,
  order : Int32,
  tolerance : Double,
  points : Array[@values.Vec3],
  triangles : Array[(Int32, Int32, Int32)],
) -> String {
  let out = Buffer(capacity=80 + points.length() * 24 + triangles.length() * 12)
  out.write_bytesview(prefix)
  out.write_byte(kind.to_byte())
  out.write_int_le(order)
  out.write_double_le(tolerance)
  out.write_uint64_le(points.length().to_uint64())
  for p in points {
    out.write_double_le(p.x)
    out.write_double_le(p.y)
    out.write_double_le(p.z)
  }
  out.write_uint64_le(triangles.length().to_uint64())
  for t in triangles {
    out.write_int_le(t.0)
    out.write_int_le(t.1)
    out.write_int_le(t.2)
  }
  @design.sha256(out.to_bytes())
}

///|
/// A copy of a mesh body with fewer triangles.
fn Run::mesh_reduce_step(self : Run, f : Feature) -> Unit raise Failure {
  let (i, mesh) = self.mesh_named(f, "reducing")
  let source = self.bodies[i]
  let original = mesh.triangles.length()
  let given = (name : String) => {
    match field(f.fields, name) {
      Some(Number(n, ..)) => Some(n)
      _ => None
    }
  }
  let target = match (given("triangle_count"), given("percentage")) {
    (Some(n), None) if n >= 1 && n == n.floor() =>
      Double::min(n, 2147483647).to_int()
    (None, Some(p)) if p > 0 && p < 100 =>
      Int32::max((original.to_double() * p / 100).floor().to_int(), 1)
    _ =>
      raise Failure::Invalid(
        "specify exactly one positive triangle_count or percentage between 0 and 100",
      )
  }
  if target >= original {
    raise Failure::Invalid(
      "target \{target} must be less than the original \{original} triangles",
    )
  }
  let base = match f.body_names.get(0) {
    Some(n) if n.trim() != "" => n
    _ => "\{source.name} Reduced"
  }
  let name = self.unique_name(base)
  // The place a body has of its own goes into its copy, which may have one too.
  let offsets = object_in(self.document.root.get("body_offsets"))
  let offset = if offsets.contains(name) {
    None
  } else {
    self.document.offset(source.name)
  }
  let to = match offset {
    Some(by) => by.key()
    None => ""
  }
  let key = "mesh reduce|\{f.id}|\{source.shape.revision}|\{target}|\{to}"
  let shape = self.one(key, () => {
    let normals = mesh.shades.map(s => FixedArray::from_array([s.0, s.1, s.2]))
    let made = try {
      if normals.is_empty() {
        @reduce.reduce(mesh.points, mesh.triangles, target)
      } else {
        @reduce.reduce(mesh.points, mesh.triangles, target, normals~)
      }
    } catch {
      Refused(why) => raise Failure::Invalid("mesh reduction failed: \{why}")
    }
    let achieved = made.triangles.length()
    if achieved >= original {
      raise Failure::Invalid(
        "mesh reduction could not remove any triangles under its geometric and topology constraints",
      )
    }
    let said = []
    if made.flat > 0 {
      said.push(
        "mesh reduction removed \{made.flat} zero-area triangle(s) from the copy",
      )
    }
    if achieved > target {
      said.push(
        "reduction stopped at \{achieved} triangles; requested \{target}; geometric or topology constraints prevented further reduction",
      )
    }
    let body = mesh.remade(
      made.points,
      made.triangles,
      shades=match made.normals {
        Some(list) => list.map(n => (n[0], n[1], n[2]))
        None => []
      },
      closed=if made.twice > 0 || made.flat > 0 {
        made.closed
      } else {
        mesh.closed
      },
    )
    let reduced = match offset {
      Some(by) => Mesh::new(body).moved(by)
      None => Mesh::new(body)
    }
    Shape::new(None, [], mesh=reduced, said=said.join("; "))
  })
  if shape.said != "" {
    self.notes.push(shape.said)
  }
  self.add(f, name, shape, file_look=source.file_look)
}
