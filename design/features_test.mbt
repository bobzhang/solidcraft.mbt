///|
fn a_box(length : String) -> @design.NewFeature {
  {
    kind: "box",
    title: "Box",
    fields: {
      "corner": [0, 0, 0],
      "length": length,
      "width": "20",
      "height": "10",
      "operation": "new_body",
    },
    inputs: 3,
    bodies: 1,
  }
}

///|
test "a feature gets the next id, name, parameters and body" {
  let design = opened(plate)
  assert_eq(design.add_feature(a_box("w / 2")), 3)
  assert_eq(design.add_feature(a_box("7")), 4)
  let again = @design.Design::open(design.save())
  assert_eq(again.sketches.map(s => s.name), ["Base", "Lid"])
  guard @json.parse(@utf8.decode(design.save()))
    is Object({ "features": Array(features), "next_id": Number(next, ..), .. }) else {
    fail("no design")
  }
  assert_eq(next, 5)
  assert_true(
    features[3]
    is Object(
      {
        "type": String("box"),
        "name": String("Box2"),
        "length": String("7"),
        "param_names": Array([String("d6"), String("d7"), String("d8")]),
        "body_names": Array([String("Body2")]),
        ..
      },
    ),
  )
  // What was there is as it was.
  assert_true(@utf8.decode(design.save()).contains("\"comment\": \"Width\""))
}

///|
test "many features at once are as one after another" {
  let sketch : @design.NewFeature = {
    kind: "sketch",
    title: "Sketch",
    fields: {
      "plane": {
        "type": "offset",
        "base": { "type": "origin", "name": "XY" },
        "distance": "3 mm",
      },
      "sketch": { "points": [], "curves": [], "constraints": [] },
    },
    inputs: 1,
    bodies: 0,
  }
  let one = opened(plate)
  let ids = []
  for name in [Some("Box2"), None, None, Some("Cover")] {
    let id = one.add_feature(a_box("7"))
    if name is Some(name) {
      one.rename_feature(id, name)
    }
    ids.push(id)
  }
  for name in ["Cut 1", "Cut 2"] {
    let id = one.add_feature(sketch)
    one.rename_feature(id, name)
    ids.push(id)
  }
  let all = opened(plate)
  let box = a_box("7")
  assert_eq(
    all.add_features([
      (box, Some("Box2")),
      (box, None),
      (box, None),
      (box, Some("Cover")),
      (sketch, Some("Cut 1")),
      (sketch, Some("Cut 2")),
    ]),
    ids,
  )
  assert_eq(@utf8.decode(all.save()), @utf8.decode(one.save()))
  assert_eq(all.add_features([]), [])
  let before = all.save()
  for name in ["Cover", "cut 1", "BASE", " "] {
    let refused = try
      all.add_features([(sketch, None), (sketch, Some(name))])
    catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
  }
  assert_eq(all.save(), before)
}

///|
test "the first feature of an empty design" {
  let design = opened(
    "{\"format\":\"solidcraft/99\",\"name\":\"New\",\"features\":[]}",
  )
  assert_eq(design.add_feature(a_box("30")), 1)
  assert_eq(design.add_feature(a_box("30")), 2)
}

///|
test "a copy does not see later changes" {
  let design = opened(plate)
  let before = design.copy()
  let _ = design.add_feature(a_box("30"))
  let _ = design.set_parameter("w", "50")
  assert_eq(before.save(), opened(plate).save())
  design.restore(before)
  assert_eq(design.save(), opened(plate).save())
  assert_eq(design.sketches.length(), 2)
}

///|
test "a design of a later version is left alone" {
  let design = opened(plate.replace(old="solidcraft/98", new="solidcraft/9999"))
  assert_true(
    (try design.add_feature(a_box("30")) catch {
      _ => None
    } noraise {
      id => Some(id)
    })
    is None,
  )
}

///|
test "a sketch drawn here is one SolidCraft would have saved" {
  let design = @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"Untitled\",\"units\":\"mm\",\"next_id\":1,\"params\":[{\"expr\":\"30 mm\",\"model\":false,\"name\":\"width\",\"unit\":\"mm\"}],\"features\":[]}",
    ),
  )
  let id = design.add_sketch({ "type": "origin", "name": "XZ" })
  inspect(id, content="1")
  let sketch = @sketch.Sketch::new()
  let line = sketch.add_line(
    @values.vec2(0.0, 0.0),
    @values.vec2(20.0, 1.0),
    a=0,
  )
  sketch.add_constraint(Horizontal(l=line)) |> ignore
  let k = sketch.add_constraint(Length(l=line, value=20.0))
  assert_true(sketch.solve().ok())
  design.write_sketch(0, sketch, Map([(k, "2 * width")])) |> ignore
  let made = @design.Design::open(design.save()).sketch(0).sketch
  inspect(made.points[1].pos.x, content="60")
  assert_true(made.constraints[1].param is Some("d1"))
  // The dimension follows its formula, and can be given a number again.
  design.set_parameter("width", "10") |> ignore
  inspect(design.sketch(0).sketch.points[1].pos.x, content="20")
  let sketch = design.sketch(0).sketch
  sketch.constraints[1].set_value(33.0)
  assert_true(sketch.solve().ok())
  design.write_sketch(0, sketch, Map([(k, "33")])) |> ignore
  inspect(design.sketch(0).sketch.points[1].pos.x, content="33")
}

///|
/// The occurrences `take_steps` gives such components are not in the file, and what is added
/// takes no id that SolidCraft could give them.
test "a design with components that aren't placed is saved without occurrences" {
  let text =
    #|{"format": "solidcraft/99", "name": "D", "units": "mm", "next_id": 3, "params": [],
    #|  "features": [{"id": 1, "name": "Box1", "type": "box", "suppressed": false, "corner": ["0", "0", "0"],
    #|    "length": "3", "width": "4", "height": "5", "operation": "new_body", "body_names": ["Body1"], "component": 7}],
    #|  "components": [{"id": 7, "name": "A", "parent": 0}]}
  let design = @design.Design::open(@utf8.encode(text))
  let read = () => {
    guard @json.parse(@utf8.decode(design.save())) is Object(root) else {
      fail("no object")
    }
    root
  }
  let root = read()
  design.take_steps(root)
  guard root.get("occurrences")
    is Some(Array([Object({ "id": Number(8, ..), .. })])) else {
    fail("no occurrence")
  }
  // past the component's id, which the count in the file is not
  assert_eq(design.add_feature(a_box("30")), 8)
  let root = read()
  assert_true(root.get("occurrences") is None)
  design.take_steps(root)
  guard root.get("occurrences")
    is Some(Array([Object({ "id": Number(9, ..), .. })])) else {
    fail("an id used twice")
  }
}

///|
test "the missing occurrences are written with the ids they are read with" {
  let read = (design : @design.Design) => {
    guard @json.parse(@utf8.decode(design.save())) is Object(root) else {
      fail("no object")
    }
    root
  }
  // One has a place; the second design has no list, and a name that takes an id of its own.
  for
    text in [
      (
        #|{"format": "solidcraft/99", "name": "D", "units": "mm", "next_id": 12, "params": [], "features": [],
        #|  "components": [{"id": 7, "name": "A", "parent": 0}, {"id": 8, "name": "B", "parent": 7}],
        #|  "occurrences": [{"id": 9, "component": 7, "parent": 0, "name": "A:1",
        #|    "transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [5, 0, 0, 1]]}]}
      ),
      (
        #|{"format": "solidcraft/84", "name": "D", "units": "mm", "next_id": 12, "params": [],
        #|  "features": [{"id": 1, "name": "Turn", "type": "revolve", "axis": {"type": "construction", "name": "Gone"}}],
        #|  "components": [{"id": 7, "name": "A", "parent": 0}, {"id": 8, "name": "B", "parent": 7}]}
      ),
    ] {
    let design = @design.Design::open(@utf8.encode(text))
    let shown = read(design)
    design.take_steps(shown)
    design.write_missing_occurrences()
    let saved = read(design)
    assert_eq(saved.get("occurrences"), shown.get("occurrences"))
    assert_eq(saved.get("next_id"), shown.get("next_id"))
    // and they are the same when it is read again, and written once
    let again = read(@design.Design::open(design.save()))
    design.take_steps(again)
    assert_eq(again.get("occurrences"), shown.get("occurrences"))
    let before = design.save()
    design.write_missing_occurrences()
    assert_eq(design.save(), before)
  }
}

///|
test "with the history rolled back a feature goes to the marker" {
  let design = @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"marker\":1,\"params\":[],\"features\":[" +
      "{\"id\":1,\"name\":\"Remove1\",\"type\":\"remove\",\"bodies\":[]},{\"id\":2,\"name\":\"Remove2\",\"type\":\"remove\",\"bodies\":[]}]," +
      "\"timeline_groups\":[{\"id\":5,\"name\":\"Group1\",\"features\":[1,2]}]}",
    ),
  )
  let stands = () => {
    let history = design.history()
    "\{history.order.map(id => id.to_string()).join(" ")} at \{design.rolled_to().map(n => n.to_string()).unwrap_or("the end")}"
  }
  let add = () => {
    design.add_feature({
      kind: "remove",
      title: "Remove",
      fields: Map([]),
      inputs: 0,
      bodies: 0,
    })
    |> ignore
  }
  add()
  inspect(
    stands(),
    content=(
      #|1 9 2 at 2
    ),
  )
  assert_true(
    @utf8.decode(design.save()).contains("\"features\": [1, 9, 2]") ||
    @utf8.decode(design.save()).contains("\"features\":[1,9,2]"),
  )
  design.roll_to(3)
  inspect(
    stands(),
    content=(
      #|1 9 2 at the end
    ),
  )
  add()
  inspect(
    stands(),
    content=(
      #|1 9 2 10 at the end
    ),
  )
  design.roll_to(0)
  add()
  inspect(
    stands(),
    content=(
      #|11 1 9 2 10 at 1
    ),
  )
}

///|
/// A dimension that measured under a name of its own is a parameter of that name, once it gives
/// the size: what reads it stays as it is. SolidCraft's `sketch.toggle_driven` does so.
test "a named driven dimension keeps its name when it drives" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","next_id":1,"params":[{"expr":"30 mm","model":false,"name":"width","unit":"mm"}],"features":[]}
  let design = @design.Design::open(@utf8.encode(text))
  design.add_sketch({ "type": "origin", "name": "XZ" }) |> ignore
  let sketch = @sketch.Sketch::new()
  let line = sketch.add_line(
    @values.vec2(0.0, 0.0),
    @values.vec2(20.0, 0.0),
    a=0,
  )
  sketch.add_constraint(Length(l=line, value=20.0)) |> ignore
  sketch.constraints[0].driven = true
  sketch.constraints[0].driven_param = Some("span")
  design.write_sketch(0, sketch, Map([])) |> ignore
  design.set_parameter("width", "span * 2") |> ignore
  let sketch = design.sketch(0).sketch.copy()
  sketch.constraints[0].driven = false
  design.write_sketch(0, sketch, Map([])) |> ignore
  let design = @design.Design::open(design.save())
  let one = design.sketch(0).sketch.constraints[0]
  assert_true(
    one is { param: Some("span"), driven_param: None, driven: false, .. },
  )
  design.set_parameter("span", "25") |> ignore
  let width = design.parameters().iter().find_first(p => p.name == "width")
  assert_true(width is Some({ display_value: Some(50.0), .. }))
}

///|
/// Two dimensions of one name, or a name that a parameter has, are from a damaged file: the size
/// then gets a new name and nothing has two values.
test "a driven dimension with a name that is taken gets another" {
  for own in ["width", "sin", "2 x", ""] {
    let text =
      #|{"format":"solidcraft/99","name":"Untitled","units":"mm","next_id":1,"params":[{"expr":"30 mm","model":false,"name":"width","unit":"mm"}],"features":[]}
    let design = @design.Design::open(@utf8.encode(text))
    design.add_sketch({ "type": "origin", "name": "XZ" }) |> ignore
    let sketch = @sketch.Sketch::new()
    let line = sketch.add_line(
      @values.vec2(0.0, 0.0),
      @values.vec2(20.0, 0.0),
      a=0,
    )
    sketch.add_constraint(Length(l=line, value=20.0)) |> ignore
    sketch.constraints[0].driven_param = Some(own)
    design.write_sketch(0, sketch, Map([])) |> ignore
    let one = design.sketch(0).sketch.constraints[0]
    assert_true(one is { param: Some("d1"), driven_param: None, .. })
    assert_eq(design.parameters().filter(p => p.name == "width").length(), 1)
  }
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"Untitled\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
  )
  design.add_sketch({ "type": "origin", "name": "XZ" }) |> ignore
  let sketch = @sketch.Sketch::new()
  for y in [0.0, 5.0] {
    let line = sketch.add_line(@values.vec2(0.0, y), @values.vec2(20.0, y))
    sketch.add_constraint(Length(l=line, value=20.0)) |> ignore
  }
  for c in sketch.constraints {
    c.driven_param = Some("d1")
  }
  design.write_sketch(0, sketch, Map([])) |> ignore
  assert_eq(design.parameters().map(p => p.name), ["d1", "d2"])
}
