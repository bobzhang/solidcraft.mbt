// Imports and meshes in the files of a package. `write_container` and `read_known_document` of
// `crates/io/src/design.rs` say how they are kept.

///|
const MESH = "{\"name\":\"T\",\"positions\":[0,0,0,1,0,0,0,1,0,0,0,1],\"triangles\":[0,2,1,0,1,3,0,3,2,1,2,3],\"fan_diagonals\":[]}"

///|
fn held(features : String) -> String {
  "{\"format\":\"solidcraft/1\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"features\":[\{features}]}"
}

///|
/// The same design as a package that has everything in its text, as this port wrote them once.
fn packed(text : String) -> @design.Design raise {
  @design.Design::open(
    @zip.write([
      ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
      ("document.json", @utf8.encode(text)[:]),
    ]),
  )
}

///|
/// The features of a saved package, and the names of its files.
fn saved(bytes : Bytes) -> (Array[Json], Array[String]) raise {
  let archive = @zip.Archive::open(bytes)
  let names = archive.entries.map(e => e.name)
  guard! names.search("document.json") is Some(i)
  let text = @utf8.decode(archive.read(archive.entries[i], 1 << 20))
  guard! @json.parse(text) is Object({ "features": Array(features), .. })
  (features, names.filter(n => n.has_prefix("blobs/")))
}

///|
test "a package has imports and meshes in files of their own" {
  let text = held(
    "{\"id\":1,\"name\":\"I\",\"type\":\"import\",\"file\":\"a.step\",\"step\":\"STEP\"}," +
    "{\"id\":2,\"name\":\"L\",\"type\":\"import\",\"file\":\"b.sc\",\"step\":\"\",\"records\":{\"bodies\":[],\"native\":true}}," +
    "{\"id\":3,\"name\":\"M\",\"type\":\"mesh_import\",\"file\":\"c.stl\",\"meshes\":[\{MESH}]}",
  )
  let design = packed(text)
  design.rename_feature(1, "J")
  let bytes = design.save()
  let (features, files) = saved(bytes)
  assert_eq(files.length(), 4)
  guard! features
    is [
      Object({ "step": String(""), "step_blob": String(step), .. } as first),
      Object(
        {
          "step": String(""),
          "records": Null,
          "step_blob": String(empty),
          "records_blob": String(records),
          ..
        } as second,
      ),
      Object(
        {
          "meshes": [
            Object(
              {
                "name": String("T"),
                "positions": [],
                "triangles": [],
                "corner_normals": [],
                "mesh_blob": String(mesh),
                ..
              },
            ),
          ],
          ..
        },
      ),
    ]
  assert_false(first.contains("records_blob"))
  assert_true(
    step.has_suffix(".step") &&
    empty.has_suffix(".step") &&
    records.has_suffix(".records") &&
    mesh.has_suffix(".mesh"),
  )
  // Opened again it holds the same, and saves the same files.
  let again = @design.Design::open(bytes)
  assert_eq(again.blob(step), Some(b"STEP"))
  assert_eq(again.blob(empty), Some(b""))
  guard! again.import_records(second) is Some(records)
  assert_eq(records.get("native"), Some(true))
  assert_true(again.import_records(first) is None)
  guard! again.blob(mesh) is Some(file)
  let source = @trimesh.unpack(file, "T")
  assert_eq(source.points.length(), 4)
  assert_eq(source.triangles[1], (0, 1, 3))
  again.rename_feature(1, "K")
  assert_eq(saved(again.save()).1, files)
}

///|
test "the file of a deleted mesh goes with it, and a plain design with a mesh's file is a package" {
  let source = @trimesh.Source::new(
    "T",
    [
      @values.vec3(0, 0, 0),
      @values.vec3(1, 0, 0),
      @values.vec3(0, 1, 0),
      @values.vec3(0, 0, 1),
    ],
    [(0, 2, 1), (0, 1, 3), (0, 3, 2), (1, 2, 3)],
  ).pack()
  let file = @design.part_file(source, "mesh")
  let mesh = "{\"id\":3,\"name\":\"M\",\"type\":\"mesh_import\",\"file\":\"c.stl\",\"meshes\":[{\"name\":\"T\",\"positions\":[],\"triangles\":[],\"mesh_blob\":\"\{file}\"}]}"
  let step = "{\"id\":4,\"name\":\"I\",\"type\":\"import\",\"file\":\"a.step\",\"step\":\"STEP\"}"
  let design = @design.Design::open(@utf8.encode(held("\{mesh},\{step}")))
  design.keep_files([(file, source)])
  design.rename_feature(3, "N")
  let bytes = design.save()
  let files = saved(bytes).1
  assert_eq(files.length(), 2)
  assert_true(files.contains(file))
  let again = @design.Design::open(bytes)
  assert_eq(again.blob(file), Some(source))
  ignore(again.delete_feature(3, with_component=true))
  let left = saved(again.save()).1
  assert_eq(left.length(), 1)
  assert_false(left.contains(file))
  // One with everything in its text stays plain.
  let plain = @design.Design::open(@utf8.encode(held(step)))
  plain.rename_feature(4, "N")
  assert_eq(plain.save()[0], b'{')
}

///|
test "damaged imports and meshes are refused in words" {
  let why = (feature : String) => {
    let design = packed(held(feature))
    design.rename_feature(1, "N")
    let _ = design.save() catch { e => return e.to_string() }
    "saved"
  }
  let mesh = (fields : String) => {
    why(
      "{\"id\":1,\"name\":\"M\",\"type\":\"mesh_import\",\"file\":\"c.stl\",\"meshes\":[{\"name\":\"T\",\{fields}}]}",
    )
  }
  inspect(
    [
      mesh("\"positions\":[0,0],\"triangles\":[0,0,0]"),
      mesh("\"positions\":[0,0,0],\"triangles\":[0,0,1]"),
      mesh("\"positions\":[0,0,0],\"triangles\":[0,0,-1]"),
      mesh("\"positions\":[0,0,0],\"triangles\":[0,0,0.5]"),
      mesh("\"positions\":[0,0,\"a\"],\"triangles\":[0,0,0]"),
      mesh("\"positions\":{},\"triangles\":[0,0,0]"),
      mesh(
        "\"positions\":[0,0,0],\"triangles\":[0,0,0],\"corner_normals\":[0,0,1]",
      ),
    ].join("\n"),
    content=(
      #|damaged design: `positions` of a mesh is no list of threes
      #|damaged design: a triangle of a mesh has no such point
      #|damaged design: a triangle of a mesh has no such point
      #|damaged design: a triangle of a mesh has no such point
      #|damaged design: `positions` of a mesh is no list of numbers
      #|damaged design: `positions` of a mesh is no list of numbers
      #|damaged design: `corner_normals` of a mesh do not fit its triangles
    ),
  )
  let design = packed(held(""))
  let why = (fields : Map[String, Json]) => {
    let _ = design.import_records(fields) catch { e => return e.to_string() }
    "read"
  }
  let lost = "blobs/\{"0".repeat(64)}.records"
  inspect(
    [
      why({ "records": [1] }),
      why({ "records_blob": 3 }),
      why({ "records_blob": Json::string(lost) }),
    ].join("\n"),
    content=(
      #|damaged design: `records` is no object
      #|missing `records_blob` reference
      #|the design has lost the file `blobs/0000000000000000000000000000000000000000000000000000000000000000.records` of an import
    ),
  )
  let bad = Bytes::from_array([255, 254])
  design.keep_files([(lost, bad)])
  let gone = why({ "records_blob": Json::string(lost) })
  design.keep_files([(lost, b"[]")])
  inspect(
    [gone, why({ "records_blob": Json::string(lost) })].join("\n"),
    content=(
      #|damaged import records
      #|damaged import records
    ),
  )
}
