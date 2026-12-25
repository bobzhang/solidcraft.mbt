// Ported from `crates/engine/src/cmd/component_relink_tests.rs`: what goes with a component that
// links or imported files are in.

///|
/// Make a component, link `path` in it, and leave it.
fn Files::route(
  self : Files,
  model : @build.Model,
  name : String,
  path : String,
  x : Double,
  parent~ : UInt64 = 0,
  flexible~ : Bool = false,
) -> (UInt64, @components.Inserted) raise {
  let (route, _) = @components.create(
    model,
    @components.Active::design(),
    name~,
    parent~,
    grounded=false,
  )
  let made = @components.insert_design(
    model,
    @components.activate(model, route),
    self.read(path),
    path~,
    place=@joints.Mat::from_columns([
      [1.0, 0.0, 0.0, 0.0],
      [0.0, 1.0, 0.0, 0.0],
      [0.0, 0.0, 1.0, 0.0],
      [x, 0.0, 0.0, 1.0],
    ]).unwrap(),
    structure=flexible,
    flexible~,
    reuse=true,
  )
  (route, made)
}

///|
fn links_of(model : @build.Model) -> Json raise {
  match model.design.root().get("links") {
    Some(Object(links)) =>
      Json::array(links.keys().map(k => Json::string(k)).to_array())
    _ => Json::null()
  }
}

///|
test "a linked part that another component places stays until its last placement goes" {
  let files = Files(Map([]))
  files.part("part.sc", (10, 20, 30), "Elbow", "E-1")
  let model = empty()
  let (route1, first) = files.route(model, "Route 1", "part.sc", 500.0)
  let (route2, second) = files.route(model, "Route 2", "part.sc", 1000.0)
  assert_eq(first.component, second.component)
  assert_eq(@components.delete(model, route1).components, [route1])
  assert_eq(boxes(model), [[1000, 0, 0, 1010, 20, 30]])
  assert_eq(placed(model, first.component).length(), 1)
  let gone = @components.delete(model, route2)
  assert_eq(gone.components.length(), 2)
  assert_true(gone.components.contains(first.component))
  assert_eq(links_of(model), Json::null())
  assert_eq(boxes(model), [])
  assert_false(model.design.root().contains("body_components"))
  boxes(@build.Model::open(model.save())) |> ignore
}

///|
test "a linked part that stays moves up to where the deleted component sat" {
  let files = Files(Map([]))
  files.part("part.sc", (10, 20, 30), "Elbow", "E-1")
  let model = empty()
  let (outer, _) = @components.create(
    model,
    @components.Active::design(),
    name="Outer",
    grounded=false,
  )
  let (inner, made) = files.route(
    model,
    "Inner",
    "part.sc",
    500.0,
    parent=outer,
  )
  files.route(model, "Other", "part.sc", 1000.0) |> ignore
  @components.delete(model, inner) |> ignore
  let elbow = model
    .components()
    .iter()
    .find_first(c => c.id == made.component)
    .unwrap()
  assert_eq(elbow.parent, outer)
}

///|
test "a flexible placement goes with its joints" {
  let files = Files(Map([]))
  files.hinge() |> ignore
  let model = empty()
  let (route1, first) = files.route(
    model,
    "Route 1",
    "hinge.sc",
    0.0,
    flexible=true,
  )
  let (_, second) = files.route(model, "Route 2", "hinge.sc", 500.0)
  let read = (path : String) => files.read(path)
  let mode = @components.set_link_mode(
    model,
    first.component,
    read,
    occurrence=second.occurrence,
    flexible=true,
  )
  assert_eq(mode.flexible, [first.occurrence, second.occurrence])
  let joints = joint_ids(model)
  assert_eq(joints.length(), 2)
  drive(model, joints[0].0, "30")
  @components.ground(model, second.occurrence, true)
  drive(model, joints[1].0, "90")
  let stands = boxes(model).filter(b => b[0] > 400.0)
  @components.delete(model, route1) |> ignore
  assert_eq(joint_ids(model), [joints[1]])
  assert_eq(boxes(model), stands)
  guard model.design.root().get("links") is Some(Object(links)) &&
    links.get(first.component.to_string())
    is Some({ "tree": { "flexible": Object(flexible), .. }, .. }) else {
    fail("the link keeps no tree")
  }
  assert_eq(flexible.keys().to_array(), [second.occurrence.to_string()])
  // Its joint still moves it, and the design's change still comes in.
  drive(model, joints[1].0, "0")
  assert_true(boxes(model) != stands)
  @components.set_link_mode(model, first.component, read, flexible=false)
  |> ignore
  assert_true(joint_ids(model).is_empty())
}

///|
test "an imported file leaves out the bodies of a deleted component" {
  let files = Files(Map([]))
  let source = opened(
    "\"features\":[\{boxed(1, "0,0,0", 0)},\{boxed(2, "200,0,0", 0)}]",
  )
  files.0["two.sc"] = source.save()
  let model = empty()
  let made = files.insert(model, "two.sc")
  let was = boxes(model)
  assert_eq(was.length(), 2)
  let (child, _) = @components.create(
    model,
    @components.Active::design(),
    parent=made.component,
    grounded=false,
  )
  let first = model.bodies()[0].name
  let second = model.bodies()[1].name
  let root = model.design.root()
  root["body_components"] = Json::object(
    Map([(first, Json::number(child.to_double()))]),
  )
  root["materials"] = { "t": "Steel", "t (2)": "Brass" }
  model.design.take_root(root)
  model.update()
  assert_eq(boxes(model), was)
  @components.delete(model, child) |> ignore
  assert_eq(model.bodies().map(b => b.name), [second])
  assert_eq(boxes(model), [was[1]])
  let root = model.design.root()
  json_inspect(root.get("materials"), content=[{ "t (2)": "Brass" }])
  guard root.get("features") is Some([Object(f)]) else { fail("features") }
  json_inspect(f.get("skip"), content=[[0]])
  // A name kept now stays with its body.
  @timeline.keep_names(model)
  model.update()
  assert_eq(model.bodies().map(b => b.name), [second])
  @components.delete(model, made.component) |> ignore
  assert_eq(boxes(model), [])
}
