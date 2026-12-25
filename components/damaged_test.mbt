// Linked designs whose saved bodies are damaged. App 0.70.0 was given the same ones: it keeps the
// same bodies under the same names and gives the same reasons.

///|
/// A design with a linked one of two rounded boxes in it, after `change` to its import step.
fn damaged(change : (Map[String, Json]) -> Unit raise) -> Bytes raise {
  let block = (id : Int32, at : Int32) => {
    "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{at},0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"param_names\":[\"a\{id}\",\"b\{id}\",\"c\{id}\"],\"component\":0,\"body_names\":[\"Block\{id}\"]},{\"id\":\{id + 1},\"name\":\"Fillet\{id}\",\"type\":\"fillet\",\"body\":\"Block\{id}\",\"edges\":[[\{at + 5},0,10]],\"radius\":\"2\",\"component\":0}"
  }
  let source = opened("\"features\":[\{block(1, 0)},\{block(3, 30)}]")
  let files = Files(Map([]))
  files.0["two.sc"] = source.save()
  let model = empty()
  files.insert(model, "two.sc") |> ignore
  let text = @utf8.decode(model.save())
  guard! @json.parse(text)
    is Object({ "features": Array([Object(f), ..]), .. } as root)
  change(f)
  @utf8.encode(Json::object(root).stringify())
}

///|
/// The bodies a design has, and what its import step says.
fn come_in(bytes : Bytes) -> (Array[String], String) raise {
  let model = @build.Model::open(bytes)
  let f = model.features()[0]
  (
    model.own_bodies().map(b => b.name),
    match f.reason() {
      Some(why) => why
      None => f.notes.join("; ")
    },
  )
}

///|
/// The first of the import's saved bodies.
fn first_record(f : Map[String, Json]) -> Map[String, Json] {
  guard! f.get("records")
    is Some(Object({ "bodies": Array([Object(b), ..]), .. }))
  guard! b.get("brep") is Some(Object(brep))
  brep
}

///|
fn first_of(o : Map[String, Json], key : String) -> Map[String, Json] {
  guard! o.get(key) is Some(Array([Object(first), ..]))
  first
}

///|
test "a damaged body is left out and the others keep their names" {
  let refused = (change : (Map[String, Json]) -> Unit raise, why : String) => {
    assert_eq(
      come_in(damaged(f => change(first_record(f)))),
      (["Block3"], "Block1: not imported: the record is invalid: \{why}"),
    )
  }
  assert_eq(come_in(damaged(_ => ())), (["Block1", "Block3"], ""))
  refused(
    b => first_of(b, "edges")["vertices"] = [9999, 0],
    "portable B-rep: edge vertices",
  )
  refused(b => b["vertices"] = Json::array([]), "portable B-rep: edge vertices")
  refused(b => b["regions"] = Json::array([]), "portable B-rep: region count")
  refused(b => b["shells"] = Json::array([]), "portable B-rep: shell count")
  refused(b => b["tolerance"] = -1, "portable B-rep: tolerance")
  refused(b => b["version"] = 999, "portable B-rep: unsupported version")
  refused(
    b => {
      guard! first_of(b, "shells").get("faces")
        is Some(Array([Object(use_), ..]))
      use_["face"] = 777
    },
    "portable B-rep: oriented face reference",
  )
  // The app refuses to open these: the port leaves the body out.
  refused(
    b => first_of(b, "vertices")["point"] = [Json::null(), 0, 0],
    "invalid type: null, expected f64",
  )
  refused(
    b => first_of(b, "vertices")["point"] = [0, 0],
    "invalid length 2, expected an array of length 3",
  )
}

///|
test "a weight that is not positive is refused" {
  for weight in [0, -1] {
    let mut found = false
    let bytes = damaged(f => {
      guard! first_record(f).get("faces") is Some(Array(faces))
      for face in faces {
        guard face is Object({ "nurbs": Object(n), .. }) &&
          n.get("homogeneous") is Some(Array([Array([Array(point), ..]), ..])) else {
          continue
        }
        point[3] = Json::number(weight.to_double())
        found = true
        break
      }
    })
    assert_true(found)
    assert_eq(
      come_in(bytes),
      (
        ["Block3"],
        "Block1: not imported: the record is invalid: portable B-rep: non-positive rational weight",
      ),
    )
  }
}

///|
test "lists of names that are too short or too long" {
  let both = ["Block1", "Block3"]
  let faces = (change : (Array[Json]) -> Array[Json]) => {
    damaged(f => {
      guard! f.get("link_faces") is Some(Array(all))
      f["link_faces"] = Json::array(change(all))
    })
  }
  assert_eq(come_in(faces(_ => [])).0, both)
  assert_eq(come_in(faces(all => [all[0]])).0, both)
  assert_eq(come_in(faces(all => [..all, ["x", "y"]])).0, both)
  assert_eq(come_in(faces(all => [["x"], all[1]])).0, both)
  // The faces of the body that is left keep the names of that body.
  let whole = @build.Model::open(damaged(_ => ()))
  let left = @build.Model::open(
    damaged(f => first_record(f)["regions"] = Json::array([])),
  )
  assert_eq(
    left.own_bodies()[0].shape.faces.map(f => f.name),
    whole.own_bodies()[1].shape.faces.map(f => f.name),
  )
  assert_eq(come_in(damaged(f => f["body_names"] = ["One"])).0, [
    "One", "Block3",
  ])
  assert_eq(
    come_in(
      damaged(f => {
        guard! f.get("records") is Some(Object(r))
        r["bodies"] = Json::array([])
      }),
    ),
    ([], "invalid input: product `t` names a body the import does not have"),
  )
}

///|
test "a design whose body has a damaged place of its own is not opened" {
  let with_offsets = (offsets : Json) => {
    guard! @json.parse(@utf8.decode(damaged(_ => ()))) is Object(root)
    root["body_offsets"] = offsets
    @utf8.encode(Json::object(root).stringify())
  }
  let row : Json = [0, 0, 1, 0]
  let place : Json = [[1, 0, 0, 0], [0, 1, 0, 0], row, [3, 4, 5, 1]]
  assert_eq(come_in(with_offsets({ "Block1": place })).0, ["Block1", "Block3"])
  for
    offsets in (
      [
        { "Block1": [row, row, row] },
        { "Block1": Json::null() },
        { "Nobody": "x" },
        Json::array([]),
      ] : Array[Json]) {
    let words = try {
      come_in(with_offsets(offsets)) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
    assert_true(words.contains("a body's own placement is not whole"))
  }
}
