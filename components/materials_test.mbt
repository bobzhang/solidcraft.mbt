// The materials that linked bodies take. Ported from `crates/engine/src/cmd/component_relink_tests.rs`
// and `component_link.rs`; the names of the copies are those app 0.70.0 gives too.

///|
/// A design of boxes, by name and corner, with more of what a design says.
fn made_of(boxes : Array[(String, Int32)], more : String) -> Bytes raise {
  let features = boxes.mapi((i, b) => {
    "{\"id\":\{i + 1},\"name\":\"Box\{i + 1}\",\"type\":\"box\",\"corner\":[\{b.1},0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"param_names\":[\"a\{i}\",\"b\{i}\",\"c\{i}\"],\"component\":0,\"body_names\":[\"\{b.0}\"]}"
  })
  opened("\"features\":[\{features.join(",")}]\{more}").save()
}

///|
/// The materials set on bodies, and those the design has of its own.
fn materials_of(
  model : @build.Model,
) -> (Array[(String, String)], Array[(String, Double)]) raise {
  guard! @json.parse(@utf8.decode(model.save())) is Object(root)
  let set = []
  if root.get("materials") is Some(Object(all)) {
    for body, name in all {
      guard! name is String(name)
      set.push((body, name))
    }
  }
  let own = []
  if root.get("user_materials") is Some(Array(all)) {
    for m in all {
      guard! m
        is Object({ "name": String(name), "density": Number(density, ..), .. })
      own.push((name, density))
    }
  }
  (set, own)
}

///|
fn alloy(density : String) -> Bytes raise {
  made_of(
    [("Block", 0)],
    ",\"user_materials\":[{\"name\":\"Custom alloy\",\"density\":\{density},\"appearance\":{\"name\":\"Custom\",\"color\":[12,34,56],\"opacity\":1}}],\"materials\":{\"Block\":\"Custom alloy\"}",
  )
}

///|
test "linked bodies share the copy of a material this design has another of" {
  let model = opened(
    "\"features\":[],\"user_materials\":[{\"name\":\"Custom alloy\",\"density\":9}]",
  )
  let files = Files(Map([]))
  files.0["part.sc"] = alloy("4.2")
  let first = files.insert(model, "part.sc").component
  let second = files.insert(model, "part.sc", at=(20.0, 0.0, 0.0)).component
  let copy = "Custom alloy (linked 1)"
  assert_eq(
    materials_of(model),
    (
      [("Block", copy), ("Block (2)", copy)],
      [("Custom alloy", 9.0), (copy, 4.2)],
    ),
  )
  // A changed one follows; the copy that nothing uses any more goes.
  let changed = alloy("5.5")
  @components.update_link(model, first, changed) |> ignore
  let next = "Custom alloy (linked 2)"
  assert_eq(
    materials_of(model),
    (
      [("Block", next), ("Block (2)", copy)],
      [("Custom alloy", 9.0), (copy, 4.2), (next, 5.5)],
    ),
  )
  @components.update_link(model, second, changed) |> ignore
  assert_eq(
    materials_of(model),
    (
      [("Block", next), ("Block (2)", next)],
      [("Custom alloy", 9.0), (next, 5.5)],
    ),
  )
  assert_false(@components.update_link(model, second, changed).changed)
}

///|
test "a linked body follows a new material of its design" {
  let model = empty()
  let files = Files(Map([]))
  files.0["part.sc"] = made_of([("Block", 0)], "")
  let part = files.insert(model, "part.sc").component
  assert_eq(materials_of(model), ([("Block", "Default")], []))
  let custom = ",\"user_materials\":[{\"name\":\"CustomMat\",\"density\":3.4}],\"materials\":{\"Block\":\"CustomMat\"}"
  assert_true(
    @components.update_link(model, part, made_of([("Block", 0)], custom)).changed,
  )
  assert_eq(
    materials_of(model),
    ([("Block", "CustomMat")], [("CustomMat", 3.4)]),
  )
}

///|
test "a copied body has the material of the one it copies" {
  let model = empty()
  let source = opened(
    "\"features\":[{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"param_names\":[\"a\",\"b\",\"c\"],\"component\":0,\"body_names\":[\"A\"]},{\"id\":2,\"name\":\"Mirror1\",\"type\":\"mirror\",\"component\":0,\"features\":[],\"bodies\":[\"A\"],\"plane\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"YZ\"},\"distance\":\"-5\"},\"combine\":false,\"body_names\":[\"A2\"]},{\"id\":3,\"name\":\"Pattern1\",\"type\":\"pattern\",\"component\":0,\"features\":[],\"bodies\":[\"A2\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"3\",\"spacing1\":\"15\"},\"body_names\":[\"A3\",\"A4\"]}],\"materials\":{\"A\":\"oak\",\"A4\":\"Default\"}",
  )
  let files = Files(Map([]))
  files.0["part.sc"] = source.save()
  files.insert(model, "part.sc") |> ignore
  assert_eq(materials_of(model).0, [
    ("A", "Oak"),
    ("A2", "Oak"),
    ("A3", "Oak"),
    ("A4", "Default"),
  ])
}
