///|
/// A design with the features `features`, and beside them the fields `more`.
fn design_of(features : Array[String], more : String) -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[],\"features\":[\{features.join(",")}]\{more}}",
      ),
    ),
  )
}

///|
/// The names of the bodies.
fn bodies(model : @build.Model) -> String {
  model.own_bodies().map(b => b.name).join(", ")
}

///|
fn stored(
  model : @build.Model,
  id : UInt64,
  fields : Array[String],
) -> String raise {
  let f = model.design.feature_fields(id)
  fields.map(name => f.get(name).unwrap_or(Json::null()).stringify()).join(" ")
}

///|
/// The design as it is saved and opened again has the same bodies.
fn assert_kept(model : @build.Model) -> Unit raise {
  assert_eq(bodies(@build.Model::open(model.design.save())), bodies(model))
}

///|
test "what_works_on_a_body_follows_its_name" {
  let model = joined()
  model.set_marker(3)
  let renamed = @timeline.rename_body(model, "Body2", " Rib ") catch {
    e => fail(@timeline.said(e))
  }
  assert_eq((renamed.body, renamed.name), ("Body2", "Rib"))
  inspect(
    stored(model, 2, ["body_names", "requested_body_names"]),
    content="[\"Rib\"] [\"Rib\"]",
  )
  inspect(stored(model, 7, ["body"]), content="\"Rib\"")
  inspect(stored(model, 8, ["target", "tools"]), content="\"Body1\" [\"Rib\"]")
  // The third box's was numbered after it.
  inspect(stored(model, 9, ["body_names"]), content="[\"Body3\"]")
  model.set_marker(5)
  inspect(
    line(model),
    content="Box1 Box2 Fillet7 Combine8 Box9; Body1 13, Body3 6",
  )
  assert_kept(model)
}

///|
test "a_name_that_can_not_be_given" {
  let model = joined()
  let before = model.design.save()
  let no = (body : String, name : String) => {
    refused(() => @timeline.rename_body(model, body, name) |> ignore)
  }
  inspect(no("Body7", "Rib"), content="no body `Body7`")
  inspect(no("Body1", "Body3"), content="another body is called `Body3`")
  inspect(no("Body1", " "), content="a body's name must be 1…128 characters")
  inspect(
    no("Body1", "x".repeat(129)),
    content="a body's name must be 1…128 characters",
  )
  inspect(
    no("Body1", "Lid\nTop"),
    content="a body's name must not contain line breaks or other control characters",
  )
  // The second box is gone by now, joined to the first, which can't take its name all the same.
  inspect(
    no("Body1", "Body2"),
    content="a body that Box2 makes or changes is called `Body2` in the timeline; choose a different body name",
  )
  assert_eq(model.design.save(), before)
  assert_eq(@timeline.rename_body(model, "Body1", "Body1").name, "Body1")
  assert_eq(model.design.save(), before)
}

///|
/// A plate cut in two by a slot, and the second half moved.
fn halves(more : String) -> @build.Model raise {
  design_of(
    [
      boxed(1, "\"0\",\"0\",\"0\"", sizes(40, 20, 10)),
      "{\"id\":2,\"name\":\"Slot\",\"type\":\"box\",\"corner\":[19,-1,-1],\"length\":\"2\",\"width\":\"22\",\"height\":\"12\",\"operation\":\"cut\"}",
      "{\"id\":3,\"name\":\"Move3\",\"type\":\"move\",\"bodies\":[\"Body1 (1)\"],\"translate\":[\"10\",\"0\",\"0\"]}",
    ],
    more,
  )
}

///|
test "pieces_keep_their_names_when_the_whole_gets_another" {
  let model = halves("")
  inspect(bodies(model), content="Body1, Body1 (1)")
  assert_eq(
    refused(() => @timeline.rename_body(model, "Body1", "Left") |> ignore),
    "",
  )
  inspect(bodies(model), content="Left, Body1 (1)")
  inspect(stored(model, 2, ["body_names"]), content="[\"Body1 (1)\"]")
  assert_eq(
    refused(() => @timeline.rename_body(model, "Body1 (1)", "Right") |> ignore),
    "",
  )
  inspect(bodies(model), content="Left, Right")
  inspect(stored(model, 3, ["bodies"]), content="[\"Right\"]")
  assert_kept(model)
}

///|
test "several_bodies_get_one_name_with_numbers" {
  let model = halves("")
  let made = @timeline.rename_bodies(model, ["Body1 (1)", "Body1"], "Half") catch {
    e => fail(@timeline.said(e))
  }
  assert_eq(made.map(r => r.name), ["Half", "Half (2)"])
  inspect(bodies(model), content="Half (2), Half")
  inspect(stored(model, 3, ["bodies"]), content="[\"Half\"]")
  assert_kept(model)
}

///|
test "a_removed_body_gives_up_its_name" {
  let model = model([
    boxed(1, "\"0\",\"0\",\"0\"", sizes(10, 10, 10)),
    boxed(2, "\"20\",\"0\",\"0\"", sizes(5, 5, 5)),
    "{\"id\":3,\"name\":\"Remove3\",\"type\":\"remove\",\"bodies\":[\"Body1\"]}",
  ])
  inspect(bodies(model), content="Body2")
  assert_eq(
    refused(() => @timeline.rename_body(model, "Body2", "Body1") |> ignore),
    "",
  )
  inspect(bodies(model), content="Body1")
  inspect(stored(model, 1, ["body_names"]), content="[\"Body1 (2)\"]")
  inspect(stored(model, 3, ["bodies"]), content="[\"Body1 (2)\"]")
  assert_kept(model)
}

///|
test "what_is_on_record_for_a_body_goes_with_its_name" {
  let model = halves(
    (
      #|,"materials":{"Body1":"Steel","Body1 (1)":"Brass"},"massless_bodies":["Body1"],
      #|"appearances":{"bodies":{"Body1":{"color":[1,2,3],"opacity":1}},"faces":[{"body":"Body1","name":"F1:top"}]},
      #|"configs":{"columns":[{"material":"Body1"},{"param":"Body1"}],"rows":[]},
      #|"browser_groups":[{"id":50,"name":"g","folder":"bodies","items":["Body1"]},{"id":51,"name":"s","folder":"sketches","items":["Body1"]}],
      #|"browser_order":{"0/bodies":["Body1",50],"0/sketches":["Body1"]},
      #|"named_selections":[{"name":"a","items":[{"type":"body","name":"Body1"},{"type":"face","body":"Left","index":0}]}],
      #|"visibility":{"hidden_bodies":["Body1"],"opacity":{"bodies":{"Body1":40}}},
      #|"assembly":{"joints":[],"intended_contacts":[{"a":{"body":"Body1"},"b":{"body":"Left"}}]},
      #|"drawings":[{"id":"0000000000001","name":"Body1","balloons":[{"edge":{"body":"Body1","name":"F1:top|F1:-y"}}]}]
    ),
  )
  assert_eq(
    refused(() => @timeline.rename_body(model, "Body1", "Left") |> ignore),
    "",
  )
  let root = model.design.root()
  let show = (name : String) => {
    root.get(name).unwrap_or(Json::null()).stringify()
  }
  inspect(
    show("materials"),
    content="{\"Body1 (1)\":\"Brass\",\"Left\":\"Steel\"}",
  )
  inspect(show("massless_bodies"), content="[\"Left\"]")
  inspect(
    show("appearances"),
    content=(
      #|{"bodies":{"Left":{"color":[1,2,3],"opacity":1}},"faces":[{"body":"Left","name":"F1:top"}]}
    ),
  )
  inspect(
    show("configs"),
    content=(
      #|{"columns":[{"material":"Left"},{"param":"Body1"}],"rows":[]}
    ),
  )
  inspect(
    show("browser_groups"),
    content=(
      #|[{"id":50,"name":"g","folder":"bodies","items":["Left"]},{"id":51,"name":"s","folder":"sketches","items":["Body1"]}]
    ),
  )
  inspect(
    show("browser_order"),
    content=(
      #|{"0/bodies":["Left",50],"0/sketches":["Body1"]}
    ),
  )
  inspect(
    show("named_selections"),
    content=(
      #|[{"name":"a","items":[{"type":"body","name":"Left"},{"type":"face","body":"Left","index":0,"gone":true}]}]
    ),
  )
  inspect(
    show("visibility"),
    content=(
      #|{"hidden_bodies":["Left"],"opacity":{"bodies":{"Left":40}}}
    ),
  )
  inspect(
    show("assembly"),
    content=(
      #|{"joints":[],"intended_contacts":[{"a":{"body":"Left"},"b":{"gone_body":"Left"}}]}
    ),
  )
  inspect(
    show("drawings"),
    content=(
      #|[{"id":"0000000000001","name":"Body1","balloons":[{"edge":{"body":"Left","name":"F1:top|F1:-y"}}]}]
    ),
  )
  inspect(
    show("reserved_body_names"),
    content=(
      #|["Body1"]
    ),
  )
}

///|
/// Two copies of one component, whose body an edge of a sketch outside is taken from.
test "placed_copies_go_by_the_new_name" {
  let place = (id : Int32, x : Int32) => {
    "{\"id\":\{id},\"component\":10,\"name\":\"K:\{id}\",\"parent\":0,\"transform\":[[1,0,0,\{x}],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}"
  }
  let model = design_of(
    [
      "{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"component\":10,\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"KB\"]}",
    ],
    ",\"components\":[{\"id\":10,\"name\":\"K\",\"parent\":0}],\"occurrences\":[\{place(1, 0)},\{place(2, 30)}],\"visibility\":{\"hidden_bodies\":[\"KB (K:2)\"]}",
  )
  let titles = () => model.bodies().map(b => b.title).join(", ")
  inspect(titles(), content="KB, KB (K:2)")
  let renamed = @timeline.rename_body(model, "KB (K:2)", "Lid")
  assert_eq((renamed.body, renamed.name), ("KB", "Lid"))
  inspect(titles(), content="Lid, Lid (K:2)")
  inspect(
    model.design.root()["visibility"].stringify(),
    content="{\"hidden_bodies\":[\"Lid (K:2)\"]}",
  )
  inspect(
    refused(() => @timeline.rename_body(model, "Lid (K:9)", "Other") |> ignore),
    content="no body `Lid (K:9)`",
  )
}

///|
/// The join has the two halves become one body and parts them again, under the names they had.
test "a_piece_that_a_join_parted_again" {
  let model = model([
    boxed(1, "0,0,0", sizes(40, 30, 30)),
    "{\"id\":2,\"name\":\"S2\",\"type\":\"box\",\"corner\":[18,-1,-1],\"length\":\"5\",\"width\":\"40\",\"height\":\"40\",\"operation\":\"cut\"}",
    "{\"id\":3,\"name\":\"S3\",\"type\":\"cylinder\",\"base\":[21,23,27],\"axis\":[0,1,0],\"radius\":\"3\",\"height\":\"9\",\"operation\":\"join\"}",
  ])
  inspect(
    bodies(model),
    content=(
      #|Body1, Body1 (1)
    ),
  )
  let why = refused(() => {
    @timeline.rename_body(model, "Body1 (1)", "Right") |> ignore
  })
  assert_eq(why, "")
  inspect(
    bodies(model),
    content=(
      #|Body1, Right
    ),
  )
  inspect(
    stored(model, 2, ["body_names"]),
    content=(
      #|null
    ),
  )
  inspect(
    stored(model, 3, ["body_names", "split_names"]),
    content=(
      #|null ["Right"]
    ),
  )
  assert_kept(model)
}

///|
/// The next copy would get the number that the name leaves.
test "copies_keep_their_numbers" {
  let model = model([
    boxed(1, "0,0,0", sizes(10, 10, 10)),
    "{\"id\":2,\"name\":\"Mirror2\",\"type\":\"mirror\",\"bodies\":[\"Body1\"],\"features\":[],\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"body_names\":[\"Body1 (2)\"]}",
    "{\"id\":3,\"name\":\"Pattern3\",\"type\":\"pattern\",\"bodies\":[\"Body1\"],\"features\":[],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"26\"}}",
  ])
  inspect(
    bodies(model),
    content=(
      #|Body1, Body1 (2), Body1 (3)
    ),
  )
  let why = refused(() => {
    @timeline.rename_body(model, "Body1 (2)", "Under") |> ignore
  })
  assert_eq(why, "")
  inspect(
    bodies(model),
    content=(
      #|Body1, Under, Body1 (3)
    ),
  )
  assert_kept(model)
}

///|
/// An end cap keeps the name it got from its member.
test "an_end_cap_keeps_its_name" {
  let model = model([
    "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":5,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0,0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0,120]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[360,120]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[360,0]}]},\"name\":\"S1\",\"id\":1}",
    "{\"type\":\"frame_member\",\"path_sketch\":1,\"profile\":{\"source\":\"library\",\"profile\":{\"kind\":\"bar\",\"width\":\"37.8\",\"height\":\"17.1\"}},\"corner\":\"butt\",\"coped\":true,\"fit_ends\":true,\"up\":\"-X\",\"lines\":[\"c1\",\"c3\"],\"section_face_order\":true,\"name\":\"S2\",\"id\":2}",
    "{\"type\":\"frame_end_cap\",\"ends\":[{\"plane\":{\"type\":\"face\",\"name\":\"F2:c1:face:4\",\"at\":[-8.25,0,0],\"plane\":{\"origin\":[-8.25,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]},\"anchor\":{\"author_path\":[],\"component\":0,\"coordinates\":[0,0],\"path\":[],\"x_axis\":[1,0],\"target\":{\"body\":\"Bar 37.8x17.1\",\"certificate\":{\"kind\":\"lineage\"},\"name\":\"F2:c1:face:4\",\"origin_feature\":2,\"point\":[-8.25,0,0]}}},\"member\":{\"feature\":2,\"line\":\"c1\"}}],\"thickness\":\"4\",\"chamfer\":\"0 mm\",\"id\":3,\"name\":\"S3\"}",
  ])
  inspect(
    bodies(model),
    content=(
      #|Bar 37.8x17.1, Bar 37.8x17.1 (2), Bar 37.8x17.1 End Cap
    ),
  )
  assert_eq(
    refused(() => {
      @timeline.rename_body(model, "Bar 37.8x17.1", "Post") |> ignore
    }),
    "",
  )
  inspect(
    bodies(model),
    content=(
      #|Post, Bar 37.8x17.1 (2), Bar 37.8x17.1 End Cap
    ),
  )
  inspect(
    stored(model, 2, ["names"]) + stored(model, 3, ["body_names"]),
    content=(
      #|{"c1":"Post","c3":"Bar 37.8x17.1 (2)"}["Bar 37.8x17.1 End Cap"]
    ),
  )
  assert_kept(model)
}
