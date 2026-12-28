// Insert Mesh. The sizes in other units are those of
// `stl_cube_of_one_unit_comes_in_as_that_many_millimetres` of `crates/engine/src/tests.rs`, and
// what a mesh body refuses is as in its `threemf_export_open_insert`.

///|
/// A box from `at`, as the text of an STL file.
fn stl_box(
  a : Double,
  b : Double,
  c : Double,
  at~ : (Double, Double, Double) = (0, 0, 0),
) -> Bytes {
  let corner = (i : Int32) => {
    let x = if i == 1 || i == 2 || i == 5 || i == 6 { a } else { 0.0 }
    let y = if i == 2 || i == 3 || i == 6 || i == 7 { b } else { 0.0 }
    let z = if i >= 4 { c } else { 0.0 }
    "vertex \{x + at.0} \{y + at.1} \{z + at.2}\n"
  }
  let out = StringBuilder()
  out.write_string("solid box\n")
  for
    t in [
      (0, 2, 1),
      (0, 3, 2),
      (4, 5, 6),
      (4, 6, 7),
      (0, 1, 5),
      (0, 5, 4),
      (1, 2, 6),
      (1, 6, 5),
      (2, 3, 7),
      (2, 7, 6),
      (3, 0, 4),
      (3, 4, 7),
    ] {
    let (i, j, k) = t
    out.write_string("facet normal 0 0 0\nouter loop\n")
    out.write_string(corner(i) + corner(j) + corner(k))
    out.write_string("endloop\nendfacet\n")
  }
  out.write_string("endsolid box\n")
  @utf8.encode(out.to_string())
}

///|
fn no_steps() -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
    ),
  )
}

///|
fn put(
  m : @build.Model,
  bytes : Bytes,
  file : String,
  unit? : String,
  name? : String,
  origin~ : Bool = false,
) -> @components.InsertedMesh raise {
  @components.insert_mesh(
    m,
    @components.Active::design(),
    @trimesh.read(bytes, file, unit?),
    name?,
    origin~,
  )
}

///|
/// The bodies: meshes with their triangles, volume and box.
fn meshes(m : @build.Model) -> String {
  m
  .bodies()
  .map(b => {
    guard b.mesh is Some(mesh) else { return "\{b.title}: no mesh" }
    let (lo, hi) = mesh.body().bounds()
    let near = (x : Double) => (x * 1000).round() / 1000
    let volume = mesh.body().volume().map(near)
    "\{b.title} in \{b.component}: \{mesh.count()}, \{volume.unwrap_or(0)}, \{near(lo.x)},\{near(lo.y)},\{near(lo.z)} to \{near(hi.x)},\{near(hi.y)},\{near(hi.z)}"
  })
  .join("\n")
}

///|
test "a cube of one unit comes in as that many millimetres" {
  for
    of in [
      ("mm", 1.0),
      ("cm", 10.0),
      ("m", 1000.0),
      ("in", 25.4),
      ("ft", 304.8),
    ] {
    let (unit, edge) = of
    let m = no_steps()
    ignore(put(m, stl_box(1, 1, 1), "one.stl", unit~))
    guard! m.bodies() is [{ mesh: Some(mesh), .. }]
    let (lo, hi) = mesh.body().bounds()
    for d in [hi.x - lo.x, hi.y - lo.y, hi.z - lo.z] {
      assert_true((d - edge).abs() <= edge * 1.0e-12)
    }
    guard! mesh.body().volume() is Some(volume)
    assert_true((volume / (edge * edge * edge) - 1.0).abs() < 1.0e-9)
  }
}

///|
test "files come in as components of their own, and stay so in the file" {
  let m = no_steps()
  let first = put(m, stl_box(10, 20, 30, at=(100, 0, 5)), "folder/Part.stl")
  inspect(
    "\{first.component} \{first.occurrence} \{first.feature} \{first.bodies.join(",")}",
    content=(
      #|1 2 3 Part
    ),
  )
  let second = put(
    m,
    stl_box(2, 2, 2, at=(50, 50, 50)),
    "Part.stl",
    origin=true,
  )
  guard! second.moved is Some(by)
  inspect(
    "\{by.x} \{by.y} \{by.z}",
    content=(
      #|-51 -51 -50
    ),
  )
  ignore(put(m, stl_box(1, 1, 1), "Part.stl", name="  Bolt  "))
  let all = meshes(m)
  inspect(
    all,
    content=(
      #|Part in 1: 12, 6000, 100,0,5 to 110,20,35
      #|Part (2) in 4: 12, 8, -1,-1,0 to 1,1,2
      #|Part (3) in 7: 12, 1, 0,0,0 to 1,1,1
    ),
  )
  // Saved, the meshes are files of the package.
  let bytes = m.design.save()
  let again = @build.Model::of(@design.Design::open(bytes))
  assert_eq(meshes(again), all)
  // Cut off anywhere, the file is refused, not read in part.
  for part in [bytes.length() - 1, bytes.length() / 2, 100, 5] {
    assert_true(
      try @design.Design::open(bytes[:part].to_owned()) catch {
        _ => true
      } noraise {
        _ => false
      },
    )
  }
}

///|
test "a mesh isn't inserted before the end, and a damaged file not at all" {
  let m = no_steps()
  ignore(put(m, stl_box(1, 1, 1), "a.stl"))
  m.set_marker(0)
  let before = m.design.json_text()
  let why = try put(m, stl_box(1, 1, 1), "b.stl") catch {
    @timeline.Refused(why) => why
    _ => "another error"
  } noraise {
    _ => "inserted"
  }
  inspect(
    why,
    content=(
      #|move the timeline marker to the end before inserting a mesh
    ),
  )
  m.set_marker(1)
  for file in ["junk.3mf", "junk.stl", "junk.obj", "junk.ply", "junk.step"] {
    let taken = try put(m, b"PK\x03\x04 not really", file) catch {
      _ => false
    } noraise {
      _ => true
    }
    assert_true(!taken)
  }
  assert_eq(m.design.json_text(), before)
}
