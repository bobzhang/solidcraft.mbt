// Files of the bodies for slicers and other programs: meshes, and STEP with the exact surfaces.

///|
/// Put a file with some bodies in the memory: `kind` is "stl", "3mf", "obj", or "step"
/// and the time to write in the file, and `bodies` the JSON list of their indices. What
/// went wrong, or ""; `exported` then has the length of the file.
#export_name("export")
pub fn export_file(kind : String, bodies : String) -> String {
  exported_size.val = 0
  guard session.val is Some(s) else { return "No design is open." }
  try {
    guard @json.parse(bodies) is Array(asked) && asked.length() > 0 else {
      raise Unfit("There is no body to export.")
    }
    if kind.has_prefix("step") {
      put(@utf8.encode(step_of(s, asked, kind[4:].trim().to_owned())))
      return ""
    }
    let meshes : Array[(@build.Shown, @mesh.Mesh)] = []
    for index in asked {
      guard index is Number(i, ..) && s.shown.get(i.to_int()) is Some(b) else {
        raise Unfit("A body is not there any more.")
      }
      guard b.brep is Some(brep) else {
        raise Unfit("\{b.title} could not be built, so it can't be exported.")
      }
      let mesh = @tess.tessellate(brep, Export(Standard)) catch {
        e => raise Unfit("\{b.title} could not be meshed: \{e.message()}")
      }
      let corner = (i : Int32) => i.reinterpret_as_uint()
      meshes.push(
        (
          b,
          @mesh.Mesh::new(
            positions=mesh.positions,
            triangles=mesh.triangles.map(t => {
              (corner(t.0), corner(t.1), corner(t.2))
            }),
            tri_face=mesh.face_of_triangle.map(corner),
          ),
        ),
      )
    }
    let triangles = meshes.fold(init=0, (n, m) => n + m.1.triangle_count())
    if triangles > (if kind == "stl" { 8_000_000 } else { 2_500_000 }) {
      raise Unfit(
        "That makes \{triangles} triangles, too many for one such file here. Hide some bodies first, or export STL.",
      )
    }
    let bytes = match kind {
      "stl" => @meshio.stl_binary(meshes.map(m => m.1), "")
      "obj" => @utf8.encode(@meshio.obj(meshes.map(m => (m.0.title, m.1))))
      "3mf" =>
        @meshio.write_3mf(
          meshes.map(m => {
            let (r, g, b) = m.0.color.unwrap_or((160, 160, 160))
            let part = (x : Int32) => Float::from_int(x) / 255
            @meshio.MeshObject::new(
              name=m.0.title,
              positions=m.1.positions,
              triangles=m.1.triangles,
              color=(part(r), part(g), part(b)),
              transparency=Float::from_double(1.0 - m.0.opacity),
            )
          }),
        ) catch {
          e => raise Unfit(e.to_string())
        }
      _ => raise Unfit("There is no such kind of file.")
    }
    put(bytes)
    ""
  } catch {
    e => reason(e)
  }
}

///|
let exported_size : Ref[Int32] = Ref(0)

///|
#export_name("exported")
pub fn exported() -> Int32 {
  exported_size.val
}

///|
fn put(bytes : Bytes) -> Unit raise Unfit {
  guard reserve(bytes.length()) else {
    raise Unfit("The file is too large for the browser.")
  }
  for i, byte in bytes {
    store_byte(i, byte)
  }
  exported_size.val = bytes.length()
}

///|
/// A STEP file with the exact surfaces of the bodies, each with its name and colour.
fn step_of(
  s : Session,
  asked : Array[Json],
  time : String,
) -> String raise Unfit {
  let parts = asked.map(index => {
    guard index is Number(i, ..) && s.shown.get(i.to_int()) is Some(b) else {
      raise Unfit("A body is not there any more.")
    }
    guard b.brep is Some(brep) else {
      raise Unfit("\{b.title} could not be built, so it can't be exported.")
    }
    let part = (x : Int32) => Float::from_int(x) / 255
    @step.Part::new(
      b.title,
      brep,
      color?=b.color.map(c => {
        let (r, g, b) = c
        @step.Color::rgb(part(r), part(g), part(b))
      }),
    )
  })
  @step.write(
    parts,
    header=@step.Header::new(file_name="\{s.name}.step", time~),
  ) catch {
    e => raise Unfit(e.message())
  }
}
