// Files of the bodies for slicers and other programs: meshes, and STEP with the exact surfaces.

///|
/// Put a file with some bodies in the memory: `kind` is "stl", "3mf", "obj", or "step"
/// and the time to write in the file; " laid" after a kind puts the bodies on their print faces.
/// `bodies` is the JSON list of their indices. What
/// went wrong, or ""; `exported` then has the length of the file.
#export_name("export")
pub fn export_file(kind : String, bodies : String) -> String {
  let (kind, laid) = match kind.strip_suffix(" laid") {
    Some(kind) => (kind.to_owned(), true)
    None => (kind, false)
  }
  exported_size.val = 0
  export_lacks.val = ""
  guard session.val is Some(s) else { return "No design is open." }
  try {
    guard @json.parse(bodies) is Array(asked) && asked.length() > 0 else {
      raise Unfit("There is no body to export.")
    }
    let given = asked.filter_map(index => {
      if index is Number(i, ..) {
        s.shown.get(i.to_int())
      } else {
        None
      }
    })
    match perforated(given) {
      [] => ()
      names =>
        export_lacks.val = "\{holes_out(given)} of the perforation of \{names_listed(names)} are not in the file."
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
      let (positions, why) = if laid {
        laid_down(s, b, mesh.positions)
      } else {
        (mesh.positions, None)
      }
      if why is Some(why) {
        export_lacks.val = "\{export_lacks.val} \{why}".trim().to_owned()
      }
      let corner = (i : Int32) => i.reinterpret_as_uint()
      meshes.push(
        (
          b,
          @mesh.Mesh::new(
            positions~,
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
            let (color, opacity) = shown_look(s, m.0)
            let (r, g, b) = color.unwrap_or((160, 160, 160))
            let part = (x : Int32) => Float::from_int(x) / 255
            @meshio.MeshObject::new(
              name=m.0.title,
              positions=m.1.positions,
              triangles=m.1.triangles,
              color=(part(r), part(g), part(b)),
              transparency=Float::from_double(1.0 - opacity),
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
/// The names of the bodies with a perforation: their records lack its holes, and so does what is
/// made of them.
fn perforated(bodies : Array[@build.Shown]) -> Array[String] {
  let names = []
  for b in bodies {
    if b.holes is Some(_) && !names.contains(b.name) {
      names.push(b.name)
    }
  }
  names
}

///|
/// The holes that `perforated` bodies lack: all, or how many where the others are in the solid.
fn holes_out(bodies : Array[@build.Shown]) -> String {
  let mut left = 0
  let mut cut = false
  for b in bodies {
    if b.holes is Some(h) {
      left += h.count
      cut = cut || b.faces.any(f => f.name.contains(":perforation"))
    }
  }
  if cut && left > 0 {
    "\{left} holes"
  } else {
    "The holes"
  }
}

///|
/// Names as a sentence lists them: the first five, and how many more there are.
fn names_listed(names : Array[String]) -> String {
  match names {
    [] => ""
    [name] => name
    [.. all, last] if names.length() <= 5 => "\{all.join(", ")} and \{last}"
    _ => "\{names[:5].join(", ")} and \{names.length() - 5} more"
  }
}

///|
let export_lacks : Ref[String] = Ref("")

///|
/// What the file `export` made last lacks of its bodies, in a sentence, or "".
#export_name("export_lacks")
pub fn lacks_of_export() -> String {
  export_lacks.val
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
/// A STEP file with the exact surfaces of the bodies, each with its name, and the colours and
/// opacities of it and its faces.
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
    let color = (c : (Int32, Int32, Int32), opacity : Double, name : String?) => {
      let part = (x : Int32) => Float::from_int(x) / 255
      {
        ..@step.Color::rgb(part(c.0), part(c.1), part(c.2)),
        opacity: Float::from_double(opacity),
        name: name.unwrap_or(""),
      }
    }
    let names = Map::from_array(b.face_color_names)
    let faces : Map[Int32, @step.Color] = Map([])
    for look in b.face_looks {
      faces[look.0] = color(look.1, look.2, names.get(look.0))
    }
    let (own, opacity) = shown_look(s, b)
    @step.Part::new(
      b.title,
      brep,
      color?=own.map(c => color(c, opacity, b.color_name)),
      // The last look given to a face is the one it shows.
      faces=[..faces.iter()],
    )
  })
  @step.write(
    parts,
    header=@step.Header::new(file_name="\{s.name}.step", time~),
  ) catch {
    e => raise Unfit(e.message())
  }
}
