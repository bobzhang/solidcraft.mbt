// Surface lofts: areas worked out by hand, and those of loft-rails-taper-0.69.0.sc
// (`a_loft_along_three_rails_saved_by_0_69_0_keeps_its_shape_until_it_is_edited`).

///|
fn sheet_loft(id : Int32, sections : Array[String], more : String) -> String {
  "{\"id\":\{id},\"name\":\"Loft\{id}\",\"type\":\"surface_loft\",\"faced\":true,\"measured_spacing\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"sections\":[\{sections.join(",")}]\{more}}"
}

///|
/// A 3D sketch of straight curves `w1`, `w2`, ….
fn space_lines(id : Int32, lines : Array[String]) -> String {
  let wires = lines.mapi((i, l) => {
    "{\"id\":\"w\{i + 1}\",\"space\":\"component\",\"pts\":\{l},\"fit\":\{l}}"
  })
  "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"points\":[],\"curves\":[],\"constraints\":[],\"wires\":[\{wires.join(",")}]}}"
}

///|
fn some_curves(sketch : Int32, curves : Array[String]) -> String {
  let ids = curves.map(c => "\"\{c}\"").join(",")
  "{\"sketch\":\{sketch},\"curves\":[\{ids}]}"
}

///|
fn sheet_area(model : @build.Model) -> Double raise {
  guard body(model, "Skin").shape.brep is Some(brep) else { fail("no record") }
  @tess.measure(brep).area
}

///|
test "a surface loft between squares is the frustum's four walls" {
  let model = @build.Model::open(
    design([
      level(1, 10.0, 0.0),
      level(2, 5.0, 12.0),
      sheet_loft(3, [section(1), section(2)], ""),
    ]),
  )
  made(model, 2)
  let walls = body(model, "Skin")
  assert_eq(counts(walls), (4, 12, 8))
  near(sheet_area(model), 780.0)
  assert_eq(sorted_faces(walls), [
    "F3:side:l1", "F3:side:l2", "F3:side:l3", "F3:side:l4",
  ])
}

///|
test "a surface loft between open sections, and one that is not one chain" {
  let open = [some_curves(1, ["l1", "l2"]), some_curves(2, ["l1", "l2"])]
  let model = @build.Model::open(
    design([level(1, 10.0, 0.0), level(2, 5.0, 12.0), sheet_loft(3, open, "")]),
  )
  made(model, 2)
  assert_eq(counts(body(model, "Skin")), (2, 7, 6))
  near(sheet_area(model), 390.0)
  let apart = [some_curves(1, ["l1", "l3"]), some_curves(2, ["l1", "l2"])]
  let model = @build.Model::open(
    design([level(1, 10.0, 0.0), level(2, 5.0, 12.0), sheet_loft(3, apart, "")]),
  )
  assert_eq(
    reason(model, 2),
    "loft section 1 (sketch `Sketch1`): its curves do not form one chain: pick one profile, or curves that meet end to end",
  )
}

///|
test "a surface loft between 3D curves along three rails" {
  let sections = space_lines(1, [
    "[[-20,0,0],[10,20,40]]", "[[10,20,40],[40,0,-10]]", "[[-12.5,0,25],[10,15,55]]",
    "[[10,15,55],[32.5,0,17.5]]", "[[-5,0,50],[10,10,70]]", "[[10,10,70],[25,0,45]]",
  ])
  let rails = space_lines(2, [
    "[[-20,0,0],[-5,0,50]]", "[[10,20,40],[10,10,70]]", "[[40,0,-10],[25,0,45]]",
  ])
  let area = (more : String) => {
    let model = @build.Model::open(
      design([
        sections,
        rails,
        sheet_loft(
          3,
          [
            some_curves(1, ["w1", "w2"]),
            some_curves(1, ["w3", "w4"]),
            some_curves(1, ["w5", "w6"]),
          ],
          ",\"rails\":[\{some_curves(2, ["w1"])},\{some_curves(2, ["w2"])},\{some_curves(2, ["w3"])}]\{more}",
        ),
      ]),
    )
    made(model, 2)
    assert_eq(counts(body(model, "Skin")), (2, 7, 6))
    sheet_area(model)
  }
  near(
    area(",\"rails_leaning\":false"),
    0.375 * (7600000.0.sqrt() + 8440000.0.sqrt()),
  )
  near(area(",\"rails_leaning\":true"), 2126.425269570262)
}
