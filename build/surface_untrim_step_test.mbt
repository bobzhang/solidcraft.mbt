// Untrim: the tests of crates/engine/src/cmd/surface.rs, the designs its commands would make. Left out: undo and
// redo, what the command itself refuses, and the imported STEP face.

///|
/// A 40 × 20 × 2 plate with three holes of radius 2 at x = 10, 20, 30 on y = 10.
fn holed_plate() -> String {
  let points = [
    "[0,0]", "[40,0]", "[40,20]", "[0,20]", "[10,10]", "[20,10]", "[30,10]",
  ].mapi((i, p) => "{\"id\":\"p\{i}\",\"pos\":\{p}}")
  let curves = Array::makei(4, i => {
    "{\"id\":\"l\{i + 1}\",\"type\":\"line\",\"a\":\{i},\"b\":\{(i + 1) % 4}}"
  })
  for i in 0..<3 {
    curves.push(
      "{\"id\":\"c\{i + 1}\",\"type\":\"circle\",\"c\":\{i + 4},\"r\":2}",
    )
  }
  "{\"id\":1,\"name\":\"S1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}]}},{\"id\":2,\"name\":\"E2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"curves\",\"loops\":[[\"l1\",\"l2\",\"l3\",\"l4\"]]},\"operation\":\"new_body\",\"body_names\":[\"Plate\"],\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"2\"}}"
}

///|
fn untrim_step(id : Int32, body : String, at : String, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Untrim\{id}\",\"type\":\"surface_untrim\",\"face\":{\"body\":\"\{body}\",\"point\":[\{at}]}\{more}}"
}

///|
fn skin_area(model : @build.Model, name : String) -> Double raise {
  guard body(model, name).shape.brep is Some(brep) else { fail("no record") }
  @tess.measure(brep).area
}

///|
fn first_name(model : @build.Model, name : String) -> String raise {
  body(model, name).shape.faces[0].name
}

///|
test "untrim_a_plate_with_three_holes" {
  let model = @build.Model::open(
    design([
      holed_plate(),
      untrim_step(3, "Plate", "5,5,2", ",\"body_names\":[\"Top\"]"),
      untrim_step(
        4, "Plate", "5,5,2", ",\"holes\":[[22,10,2]],\"body_names\":[\"Two\"]",
      ),
      untrim_step(5, "Plate", "5,5,2", ",\"holes\":[[5,5,2]]"),
      untrim_step(6, "Plate", "20,0,1", ""),
      untrim_step(7, "Nope", "5,5,2", ""),
    ]),
  )
  assert_eq(counts(body(model, "Top")).1, 4)
  about(skin_area(model, "Top"), 800.0, 1.0e-9)
  assert_eq(first_name(model, "Top"), "F2:top")
  assert_true(body(model, "Top").is_surface())
  about(skin_area(model, "Two"), 800.0 - 8.0 * PI, 1.0e-9)
  let why = model
    .features()
    .filter_map(s => {
      match s.outcome {
        Failed(why) => Some(why)
        _ => None
      }
    })
  assert_eq(why, [
    "invalid input: no hole of the face at a picked point", "invalid input: the face has no holes to remove (restore its outer boundary instead)",
    "unknown body `Nope`",
  ])
}

///|
test "untrim_restores_a_trimmed_cylinder_face_in_place" {
  let steps = [
    drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [], arcs=[
      (0.0, 0.0, 10.0, 0.0, -10.0, 0.0),
    ]),
    sheet_wall(2, 1, "a1", "20"),
    "{\"id\":3,\"name\":\"Trim3\",\"type\":\"surface_trim\",\"body\":\"Sheet\",\"keep\":[0,10,1],\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,15],\"x_dir\":[1,0,0],\"y_dir\":[0,0.8944271909999159,-0.4472135954999579]}}}",
  ]
  let before = @build.Model::open(design(steps))
  about(skin_area(before, "Sheet"), 150.0 * PI - 100.0, 1.0e-6)
  let on = "-8.011436155469337,5.984721441039564,5"
  let model = @build.Model::open(
    design(
      [
        ..steps,
        untrim_step(4, "Sheet", on, ",\"outer\":true,\"in_place\":true"),
      ],
    ),
  )
  assert_eq(model.own_bodies().length(), 1)
  about(skin_area(model, "Sheet"), 150.0 * PI, 1.0e-9)
  assert_eq(first_name(model, "Sheet"), first_name(before, "Sheet"))
}

///|
test "untrim_full_restores_a_quarter_cylinder_to_the_whole_cylinder" {
  let model = @build.Model::open(
    design([
      drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [], arcs=[
        (0.0, 0.0, 10.0, 0.0, 0.0, 10.0),
      ]),
      sheet_wall(2, 1, "a1", "20"),
      untrim_step(
        3, "Sheet", "7.0710678,7.0710678,10", ",\"outer\":true,\"full\":true,\"in_place\":true",
      ),
    ]),
  )
  about(skin_area(model, "Sheet"), 400.0 * PI, 1.0e-9)
  assert_eq(first_name(model, "Sheet"), "F2:side:a1")
  assert_true(model.features().all(s => s.notes.is_empty()))
}

///|
test "untrim_full_on_a_plane_restores_its_span_and_says_so" {
  let model = @build.Model::open(
    design([
      holed_plate(),
      untrim_step(
        3, "Plate", "5,5,2", ",\"outer\":true,\"full\":true,\"body_names\":[\"Top\"]",
      ),
    ]),
  )
  about(skin_area(model, "Top"), 800.0, 1.0e-9)
  assert_true(
    model
    .features()
    .any(s => s.notes.any(n => n.contains("restored to the face's span"))),
  )
}
