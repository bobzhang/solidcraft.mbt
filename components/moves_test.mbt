// Placements put into other components, and sketches and features given to them. What the
// original does with the same designs was compared through its commands.

///|
/// `Arm` stands where the design does; a sketch and what is made of it are in the design.
fn drawn() -> @build.Model raise {
  opened(
    "\"features\":[{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"p0\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[20,0],\"fixed\":false},{\"id\":\"p2\",\"pos\":[20,10],\"fixed\":false},{\"id\":\"p3\",\"pos\":[0,10],\"fixed\":false}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":0,\"b\":1,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"l3\",\"type\":\"line\",\"a\":2,\"b\":3,\"construction\":false},{\"id\":\"l4\",\"type\":\"line\",\"a\":3,\"b\":0,\"construction\":false}],\"constraints\":[]}},{\"id\":2,\"name\":\"Extrude1\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"5\"},\"operation\":\"new_body\",\"param_names\":[\"d1\",\"d2\"],\"body_names\":[\"Bar\"]}]," +
    "\"components\":[{\"id\":20,\"name\":\"Arm\",\"parent\":0,\"identification_color_index\":0}]," +
    "\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"Arm:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],\"grounded\":false}]," +
    "\"next_component_color_index\":1",
  )
}

///|
/// The component of each feature.
fn homes(model : @build.Model) -> String raise {
  guard model.design.root().get("features") is Some(Array(features)) else {
    return ""
  }
  features
  .map(f => {
    match f {
      { "name": String(name), "component": Number(c, ..), .. } => "\{name} \{c}"
      { "name": String(name), .. } => "\{name} 0"
      _ => "?"
    }
  })
  .join(", ")
}

///|
test "a placement put elsewhere stays in the world" {
  let design = @components.Active::design()
  let m = nested()
  let before = seen(m)
  debug_inspect(
    @components.reparent(m, design, 31, 0),
    content=(
      #|[31]
    ),
  )
  inspect(
    before,
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at 90,0,40
    ),
  )
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 0; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at 90,0,40
    ),
  )
  debug_inspect(
    @components.reparent(m, design, 31, 20),
    content=(
      #|[21, 31]
    ),
  )
  assert_eq(seen(m), before)
}

///|
test "a placement can't go into itself" {
  let design = @components.Active::design()
  let m = nested()
  let before = m.design.save()
  inspect(
    refused(() => @components.reparent(m, design, 21, 30) |> ignore),
    content=(
      #|Outer:1 can't go inside itself or a component within it
    ),
  )
  inspect(
    refused(() => @components.reparent(m, design, 21, 20) |> ignore),
    content=(
      #|Outer:1 can't go inside itself or a component within it
    ),
  )
  inspect(
    refused(() => @components.reparent(m, design, 31, 77) |> ignore),
    content=(
      #|no component `77`
    ),
  )
  inspect(
    refused(() => @components.reparent(m, design, 99, 0) |> ignore),
    content=(
      #|no occurrence `99`
    ),
  )
  assert_eq(m.design.save(), before)
}

///|
test "a component's contents are unlocked" {
  let m = opened(
    "\"features\":[\{boxed(1, "0,0,0", 30)}]," +
    "\"components\":[{\"id\":20,\"name\":\"Outer\",\"parent\":0},{\"id\":30,\"name\":\"Inner\",\"parent\":20}]," +
    "\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"Outer:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},{\"id\":31,\"component\":30,\"parent\":20,\"name\":\"Inner:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,40,1]]}]," +
    "\"assembly\":{\"rigid_groups\":[{\"id\":40,\"name\":\"Group1\",\"component\":20,\"members\":[31]}]}",
  )
  let design = @components.Active::design()
  inspect(
    refused(() => @components.reparent(m, design, 31, 0) |> ignore),
    content=(
      #|Inner:1 is held by a rigid group: Unlock Contents (component.unlock) first
    ),
  )
  inspect(
    refused(() => @components.unlock(m, 0)),
    content=(
      #|pick a component, not the design
    ),
  )
  inspect(
    refused(() => @components.unlock(m, 77)),
    content=(
      #|no component `77`
    ),
  )
  let loose = nested()
  inspect(
    refused(() => @components.unlock(loose, 20)),
    content=(
      #|nothing holds this component's contents together
    ),
  )
  inspect(refused(() => @components.unlock(m, 20)))
  json_inspect(m.design.root().get("assembly"), content=null)
  debug_inspect(
    @components.reparent(m, design, 31, 0),
    content=(
      #|[31]
    ),
  )
}

///|
test "sketches and features are given to a component" {
  let m = drawn()
  inspect(
    seen(m),
    content=(
      #|20 Arm in 0; Bar of 0 at 0,0,0
    ),
  )
  debug_inspect(
    @components.move_features(m, [1, 2], 20),
    content=(
      #|["Bar"]
    ),
  )
  inspect(
    homes(m),
    content=(
      #|Sketch1 20, Extrude1 20
    ),
  )
  inspect(
    seen(m),
    content=(
      #|20 Arm in 0; Bar of 20 at 0,0,0
    ),
  )
  debug_inspect(
    @components.move_features(m, [1, 2], 0),
    content=(
      #|["Bar"]
    ),
  )
  inspect(
    homes(m),
    content=(
      #|Sketch1 0, Extrude1 0
    ),
  )
  let m = drawn()
  @components.move_sketches(m, [1], 20)
  inspect(
    homes(m),
    content=(
      #|Sketch1 20, Extrude1 0
    ),
  )
  inspect(
    seen(m),
    content=(
      #|20 Arm in 0; Bar of 0 at 0,0,0
    ),
  )
}

///|
test "what can't be given to a component" {
  let m = drawn()
  let before = m.design.save()
  inspect(
    refused(() => @components.move_sketches(m, [], 20)),
    content=(
      #|`sketches` must list sketches
    ),
  )
  inspect(
    refused(() => @components.move_sketches(m, [2], 20)),
    content=(
      #|no sketch `2`
    ),
  )
  inspect(
    refused(() => @components.move_sketches(m, [1], 77)),
    content=(
      #|no component `77`
    ),
  )
  inspect(
    refused(() => @components.move_features(m, [], 20) |> ignore),
    content=(
      #|`features` must list 1…1000 features
    ),
  )
  inspect(
    refused(() => @components.move_features(m, [99], 20) |> ignore),
    content=(
      #|no feature `99`
    ),
  )
  assert_eq(m.design.save(), before)
  // `Outer` stands elsewhere.
  let m = nested()
  inspect(
    refused(() => @components.move_features(m, [1], 20) |> ignore),
    content=(
      #|Box1 would go to a component that stands elsewhere than its own: this port can't move a feature there yet, but it can move its bodies
    ),
  )
}

///|
test "sketches go to the parts they are drawn on" {
  let m = drawn()
  let root = m.design.root()
  guard root.get("features") is Some(Array([Object(sketch), Object(pad)])) else {
    fail("no features")
  }
  // The pad is made in `Arm`, and the sketch says it lies on it.
  pad["component"] = 20
  sketch["plane"] = {
    "type": "offset",
    "distance": "0",
    "base": {
      "type": "face",
      "at": [1, 1, 0],
      "plane": { "origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0] },
      "anchor": {
        "author_path": [],
        "component": 20,
        "path": [21],
        "target": { "body": "Bar" },
      },
    },
  }
  m.design.take_root(root)
  debug_inspect(
    @components.sketches_to_parts(m, None),
    content=(
      #|([1], [])
    ),
  )
  inspect(
    homes(m),
    content=(
      #|Sketch1 20, Extrude1 20
    ),
  )
  debug_inspect(
    @components.sketches_to_parts(m, Some([1])),
    content=(
      #|([], [(1, "already in its part")])
    ),
  )
  inspect(
    refused(() => @components.sketches_to_parts(m, Some([2])) |> ignore),
    content=(
      #|no sketch `2`
    ),
  )
  debug_inspect(
    @components.sketches_to_parts(drawn(), None),
    content=(
      #|([], [(1, "not on a face")])
    ),
  )
}
