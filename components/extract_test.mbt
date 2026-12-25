// Ported from the tests of `crates/engine/src/cmd/component_extract.rs`, on designs in the form the
// app saves.

///|
fn block(
  id : Int32,
  corner : String,
  size : (String, String, String),
  component : Int32,
  body : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{corner}],\"length\":\"\{size.0}\",\"width\":\"\{size.1}\",\"height\":\"\{size.2}\",\"operation\":\"new_body\",\"param_names\":[\"a\{id}\",\"b\{id}\",\"c\{id}\"],\"component\":\{component},\"body_names\":[\"\{body}\"]}"
}

///|
fn place(
  id : Int32,
  component : Int32,
  parent : Int32,
  name : String,
  at : String,
  grounded~ : Bool = false,
) -> String {
  "{\"id\":\{id},\"component\":\{component},\"parent\":\{parent},\"name\":\"\{name}\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{at},1]],\"grounded\":\{grounded}}"
}

///|
/// Plate (10) at x = 100 with Pin (11) in it, a parameter for its height, and Other (12). `more` are
/// further features, `rest` further fields.
fn host(
  more~ : Array[String] = [],
  components~ : Array[String] = [],
  places~ : Array[String] = [],
  rest~ : String = "",
) -> @build.Model raise {
  let features = [
    block(1, "0,0,0", ("40", "30", "plate_h"), 10, "PlateBody"),
    block(2, "0,0,0", ("4", "4", "20"), 11, "PinBody"),
    block(3, "0,0,0", ("10", "10", "10"), 12, "OtherBody"),
    ..more,
  ]
  let components = [
    "{\"id\":10,\"name\":\"Plate\",\"parent\":0}", "{\"id\":11,\"name\":\"Pin\",\"parent\":10}",
    "{\"id\":12,\"name\":\"Other\",\"parent\":0}", ..components,
  ]
  let places = [
    place(20, 10, 0, "Plate:1", "100,0,0"),
    place(21, 11, 10, "Pin:1", "5,5,0"),
    place(22, 12, 0, "Other:1", "0,0,0", grounded=true),
    ..places,
  ]
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"assembly\",\"units\":\"mm\",\"next_id\":100,\"params\":[{\"name\":\"plate_h\",\"expr\":\"12 mm\",\"unit\":\"mm\",\"model\":false},{\"name\":\"unused\",\"expr\":\"3 mm\",\"unit\":\"mm\",\"model\":false}],\"features\":[\{features.join(",")}],\"components\":[\{components.join(",")}],\"occurrences\":[\{places.join(",")}]\{rest}}",
      ),
    ),
  )
}

///|
fn at_point(occurrence : UInt64, at : Array[Double]) -> @joints.Origin raise {
  let origin : Json = {
    "occurrence": @json.to_json(occurrence.to_double()),
    "snap": {
      "type": "frame",
      "origin": @json.to_json(at),
      "z": [0, 0, 1],
      "x": [1, 0, 0],
    },
  }
  @joints.Origin::read(origin)
}

///|
fn hold(
  model : @build.Model,
  name : String,
  a : (UInt64, Array[Double]),
  b : (UInt64, Array[Double]),
) -> Unit raise {
  model.create_joint({
    ..@joints.NewJoint::new(Rigid, at_point(a.0, a.1), at_point(b.0, b.1)),
    name: Some(name),
  })
  |> ignore
}

///|
fn body_names(model : @build.Model) -> Array[String] {
  let out = model.own_bodies().iter().map(b => b.name).to_array()
  out.sort_by((a, b) => a[:].lexical_compare(b[:]))
  out
}

///|
fn step_names(model : @build.Model) -> Array[String] {
  model.features().iter().map(f => f.name).to_array()
}

///|
/// Refused with nothing changed.
fn stays(
  model : @build.Model,
  component : UInt64,
  path~ : String = "part.sc",
) -> String raise {
  let before = model.save()
  let why = refused(() => @components.extract(model, component, path) |> ignore)
  assert_true(model.save() == before)
  why
}

///|
test "a component's history moves to a design of its own, linked here" {
  let model = host(
    rest=",\"param_comments\":{\"plate_h\":\"how high\",\"unused\":\"nothing\"}",
  )
  hold(model, "PinHold", (20, [0.0, 0.0, 0.0]), (21, [-5.0, -5.0, 0.0]))
  let was = boxes(model)
  let out = @components.extract(model, 10, "parts/plate.sc")
  assert_eq(out.bodies, ["PinBody", "PlateBody"])
  assert_eq(out.notices, [])
  assert_eq(out.warnings, [])
  assert_eq(out.copies, [])
  // One import in Plate; its subcomponent and the joint are gone, and nothing looks different.
  assert_eq(step_names(model), ["plate", "Box3"])
  assert_eq(names(model), ["Plate", "Other"])
  assert_eq(joint_ids(model), [])
  assert_eq(boxes(model), was)
  // The new design has the history at its origin, with the joint and the parameter it uses.
  let part = @build.Model::open(out.bytes)
  assert_eq(step_names(part), ["Box1", "Box2"])
  assert_eq(names(part), ["Pin"])
  assert_eq(joint_ids(part).map(j => j.1), ["PinHold"])
  assert_eq(
    part.design.parameters().filter(p => p.source is User).map(p => p.name),
    ["plate_h"],
  )
  assert_eq(part.design.root().get("name"), Some("plate"))
  assert_eq(
    part.design.root().get("param_comments"),
    Some({ "plate_h": "how high" }),
  )
  assert_eq(shifted(boxes(part), [100.0, 0.0, 0.0]), was[1:].to_owned())
  // A change of it comes in by the link.
  part.set_parameter("plate_h", "24 mm") |> ignore
  part.update()
  @components.update_link(model, 10, part.save()) |> ignore
  assert_eq(
    shifted(boxes(part), [100.0, 0.0, 0.0]),
    boxes(model)[1:].to_owned(),
  )
  assert_eq(boxes(model)[1], [100.0, 0.0, 0.0, 140.0, 30.0, 24.0])
}

///|
test "what a component can't leave behind is refused and nothing changes" {
  let model = host()
  inspect(stays(model, 0), content="pick a component, not the design")
  inspect(stays(model, 77), content="no component `77`")
  inspect(stays(model, 10, path=" "), content="`path` is required")
  inspect(
    stays(model, 10, path="plate.step"),
    content="the new design must be a design file: .sc, .scprt or .scasm",
  )
  hold(model, "PinToOther", (22, [0.0, 0.0, 0.0]), (21, [0.0, 0.0, 0.0]))
  inspect(
    stays(model, 10),
    content="joint PinToOther connects a part of Plate to the rest of the design",
  )
  inspect(
    @components.extract_refusal(model, 10).unwrap(),
    content="Joint PinToOther connects a part of Plate to the rest of the design",
  )
  assert_eq(@components.extract_refusal(model, 11), None)
  let model = host(places=[place(23, 12, 10, "Other:2", "0,0,50")])
  inspect(
    stays(model, 10),
    content="Other is placed inside Plate and elsewhere in the design, so it can't go with Plate: extract Other to a file of its own first, and it goes with Plate as a link",
  )
  let model = host(places=[place(23, 11, 0, "Pin:2", "0,0,50")])
  inspect(
    stays(model, 10),
    content="Pin:2 is placed outside Plate too: extract Pin to a file of its own first, and it goes with Plate as a link",
  )
  // A step outside that cuts with a body of it, before the body changes again.
  let cut = "{\"id\":4,\"name\":\"Cut\",\"type\":\"combine\",\"target\":\"OtherBody\",\"tools\":[\"PinBody\"],\"operation\":\"cut\",\"keep_tools\":true}"
  let drill = "{\"id\":5,\"name\":\"Drill\",\"type\":\"cylinder\",\"base\":[\"2\",\"2\",\"0\"],\"axis\":[0,0,1],\"radius\":\"1\",\"height\":\"20\",\"operation\":\"cut\",\"participants\":[\"PinBody\"],\"component\":11}"
  let apart = host(more=[cut, drill])
  apart.set_marker(5)
  inspect(stays(apart, 10), content="Cut depends on the history of Plate")
}

///|
let moved_in : String = "{\"id\":6,\"name\":\"Send\",\"type\":\"body_transfer\",\"component\":10,\"from\":0,\"to\":10,\"bodies\":[\"Block\"],\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}"

///|
test "a body built outside and moved in goes with its history" {
  let model = host(more=[
    block(4, "30,0,0", ("20", "8", "4"), 0, "Block"),
    block(5, "-30,0,0", ("5", "5", "5"), 0, "Stays"),
    moved_in,
  ])
  let was = boxes(model)
  let out = @components.extract(model, 10, "plate.sc")
  assert_eq(out.bodies, ["Block", "PinBody", "PlateBody"])
  assert_eq(boxes(model), was)
  assert_eq(step_names(model), ["Box3", "Box5", "plate"])
  let part = @build.Model::open(out.bytes)
  assert_eq(body_names(part), ["Block", "PinBody", "PlateBody"])
  assert_eq(step_names(part), ["Box1", "Box2", "Box4"])
}

///|
test "a body a step outside uses up stays in the new design" {
  let remove = "{\"id\":4,\"name\":\"RemovePin\",\"type\":\"remove\",\"bodies\":[\"PinBody\"]}"
  // Another body takes the name afterwards, with a material and a colour of its own.
  let model = host(
    more=[remove, block(5, "0,60,0", ("2", "2", "2"), 0, "PinBody")],
    rest=",\"materials\":{\"PinBody\":\"Steel\"},\"appearances\":{\"components\":{\"11\":{\"name\":\"Red\",\"color\":[200,30,30]}},\"bodies\":{\"PinBody\":{\"name\":\"Blue\",\"color\":[20,30,200]}}}",
  )
  let was = boxes(model)
  let out = @components.extract(model, 10, "plate.sc")
  assert_eq(out.bodies, ["PlateBody"])
  assert_eq(out.warnings, [])
  assert_eq(boxes(model), was)
  // The link comes before the step that takes the pin from it.
  assert_eq(step_names(model), ["plate", "Box3", "RemovePin", "Box5"])
  let root = model.design.root()
  assert_true(root.get("materials") is Some({ "PinBody": "Steel", .. }))
  let part = @build.Model::open(out.bytes)
  assert_eq(body_names(part), ["PinBody", "PlateBody"])
  let root = part.design.root()
  assert_true(!(root.get("materials") is Some({ "PinBody": _, .. })))
}

///|
test "a linked part placed inside and outside goes along and stays" {
  let model = host(places=[place(23, 12, 10, "Other:2", "0,0,50")])
  let was = boxes(model)
  @components.extract(model, 12, "/work/other.sc") |> ignore
  let out = @components.extract(model, 10, "/work/plate.sc")
  assert_eq(out.notices, [
    "linked parts placed inside Plate and elsewhere go into plate as links of their own and stay here: Other",
  ])
  assert_eq(out.bodies, ["OtherBody (2)", "PinBody", "PlateBody"])
  assert_eq(boxes(model), was)
  let part = @build.Model::open(out.bytes)
  assert_eq(names(part), ["Pin", "Other"])
  // Its path is told from the new design's own folder.
  assert_eq(@components.linked_file(part, 12), "other.sc")
}

///|
test "equal components are found and become placements of the link" {
  let model = host(
    more=[
      block(4, "0,0,0", ("10", "10", "10"), 13, "TwinBody"),
      block(5, "0,0,0", ("10", "10", "11"), 14, "TallBody"),
    ],
    components=[
      "{\"id\":13,\"name\":\"Twin\",\"parent\":0}", "{\"id\":14,\"name\":\"Tall\",\"parent\":0}",
    ],
    places=[
      place(23, 13, 0, "Twin:1", "0,40,0"),
      place(24, 13, 0, "Twin:2", "0,60,0"),
      place(25, 14, 0, "Tall:1", "0,80,0"),
    ],
  )
  hold(model, "OnTwin", (22, [5.0, 5.0, 10.0]), (23, [5.0, -35.0, 10.0]))
  let was = boxes(model)
  let out = @components.extract(model, 12, "other.sc")
  assert_eq(out.copies, [13])
  assert_eq(@components.copies(model, 12), [13])
  inspect(
    refused(() => @components.replace_with_link(model, [14], 12) |> ignore),
    content="Tall is not the same as Other",
  )
  inspect(
    refused(() => @components.replace_with_link(model, [12], 12) |> ignore),
    content="Other can't replace itself",
  )
  let done = @components.replace_with_link(model, [13], 12)
  assert_eq(done.replaced, ["Twin"])
  assert_eq(done.warnings, [])
  assert_eq(names(model), ["Plate", "Pin", "Other", "Tall"])
  assert_eq(boxes(model), was)
  assert_eq(placed(model, 12).map(o => o.get("name")), [
    Some("Other:1"),
    Some("Other:2"),
    Some("Other:3"),
  ])
  assert_eq(joint_ids(model).map(j => j.1), ["OnTwin"])
}

///|
test "a body whose faces have numbers for names, and a design of an older format, stay" {
  let sheet = "{\"id\":4,\"name\":\"Middle\",\"type\":\"surface_midsurface\",\"component\":12,\"body\":\"OtherBody\",\"faces\":[[5,5,0],[5,5,10]],\"max_thickness\":\"20\",\"body_names\":[\"Mid\"],\"stitch\":false}"
  let model = host(more=[sheet])
  inspect(
    stays(model, 12),
    content=(
      #|extracting body Mid, whose faces are told apart by numbers only (F4:face:0) can't be done here yet
    ),
  )
  let text = @utf8.decode(host().save())
  let old = @build.Model::of(
    @design.Design::open(
      @utf8.encode(text.replace(old="solidcraft/99", new="solidcraft/98")),
    ),
  )
  inspect(
    stays(old, 10),
    content=(
      #|extracting from a design saved by an older version (open it in SolidCraft and save it there first) can't be done here yet
    ),
  )
}
