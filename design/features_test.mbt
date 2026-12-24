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
