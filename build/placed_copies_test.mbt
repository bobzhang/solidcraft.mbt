// Patterns and mirrors of bodies picked where a placement shows them, as SolidCraft 0.70.0 places
// them.

///|
/// `Unit` holds `Pin`, a block of 10 x 20 x 30; `Unit` is placed at x 100, and turned a quarter
/// about z at (0, 300, 0). `Lid`, a block of 4 x 4 x 4, is placed once, at z 50.
/// `steps` follow, and `more` goes into the design.
fn placed_design(
  steps : String,
  more~ : String = "",
  occurrences~ : String = "",
) -> @build.Model raise {
  let block = (id : Int32, component : Int32, name : String, size : String) => {
    "{\"id\":\{id},\"name\":\"\{name}\",\"type\":\"box\",\"component\":\{component},\"corner\":[0,0,0],\{size},\"operation\":\"new_body\",\"body_names\":[\"\{name}\"]}"
  }
  let text = "{\"format\":\"solidcraft/99\",\"name\":\"placed\",\"units\":\"mm\",\"next_id\":300,\"params\":[{\"name\":\"gap\",\"expr\":\"40\",\"unit\":\"mm\"}],\"features\":[\{block(1, 2, "Pin", "\"length\":\"10\",\"width\":\"20\",\"height\":\"30\"")},\{block(2, 3, "Lid", "\"length\":\"4\",\"width\":\"4\",\"height\":\"4\"")},\{steps}],\"components\":[{\"id\":1,\"name\":\"Unit\"},{\"id\":2,\"name\":\"Pin\",\"parent\":1},{\"id\":3,\"name\":\"Lid\"}],\"occurrences\":[{\"id\":10,\"component\":1,\"parent\":0,\"name\":\"Unit:1\",\"grounded\":true,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[100,0,0,1]]},{\"id\":11,\"component\":1,\"parent\":0,\"name\":\"Unit:2\",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[0,300,0,1]]},{\"id\":20,\"component\":2,\"parent\":1,\"name\":\"Pin:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[1,2,3,1]]},{\"id\":30,\"component\":3,\"parent\":0,\"name\":\"Lid:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,50,1]]}\{occurrences}]\{more}}"
  @build.Model::open(@utf8.encode(text))
}

///|
/// Each body shown whose name begins with one of `names`: its name, the component it is in and
/// the middle of its box, in tenths.
fn stand(
  model : @build.Model,
  names : Array[String],
) -> Array[(String, UInt64, Array[Int32])] raise {
  let out = []
  for body in model.bodies() {
    guard names.any(name => body.name.has_prefix(name)) else { continue }
    guard body.brep is Some(brep) else { fail("\{body.name} is empty") }
    let mut lo = brep.vertices[0].point
    let mut hi = lo
    for v in brep.vertices {
      let p = v.point
      lo = @values.vec3(
        Double::min(lo.x, p.x),
        Double::min(lo.y, p.y),
        Double::min(lo.z, p.z),
      )
      hi = @values.vec3(
        Double::max(hi.x, p.x),
        Double::max(hi.y, p.y),
        Double::max(hi.z, p.z),
      )
    }
    let tenths = (a : Double, b : Double) => ((a + b) * 5.0).round().to_int()
    out.push(
      (
        body.name,
        body.component,
        [tenths(lo.x, hi.x), tenths(lo.y, hi.y), tenths(lo.z, hi.z)],
      ),
    )
  }
  out
}

///|
let spaced : String =
  #|"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"gap"}

///|
test "copies of a placed body go into the innermost component placed once" {
  let model = placed_design(
    "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Pin\",\"Lid\"],\"placements\":[[11,20],[30]],\{spaced},\"body_names\":[\"A\",\"B\"]}",
  )
  assert_eq(said(model), None)
  // The unit is placed twice: a copy in it would show twice.
  assert_eq(stand(model, ["A", "B"]), [
    ("A", 0, [280, 3060, 180]),
    ("B", 3, [420, 20, 520]),
  ])
}

///|
test "a mirror of a placed body, and one that joins it" {
  let mirror = (id : Int32, body : String, path : String, more : String) => {
    "{\"id\":\{id},\"name\":\"M\{id}\",\"type\":\"mirror\",\"features\":[],\"bodies\":[\"\{body}\"],\"placements\":[\{path}],\"plane\":{\"type\":\"origin\",\"name\":\"XZ\"}\{more}}"
  }
  let model = placed_design(
    [
      mirror(3, "Pin", "[10,20]", ",\"body_names\":[\"A\"]"),
      mirror(4, "Lid", "[30]", ",\"combine\":true"),
    ].join(","),
  )
  assert_eq(stand(model, ["A", "Lid"]), [
    ("Lid", 3, [20, 0, 520]),
    ("A", 0, [1060, -120, 180]),
  ])
}

///|
test "copies follow the placement they were picked at" {
  // From a copy that a pattern of components made.
  let model = placed_design(
    "{\"id\":3,\"name\":\"Lids\",\"type\":\"pattern\",\"features\":[],\"bodies\":[],\"components\":[3],\"seeds\":[30],\"occurrences\":[31],\{spaced}},{\"id\":4,\"name\":\"Up\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Lid\"],\"placements\":[[31]],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,0,1],\"count1\":\"2\",\"spacing1\":\"100\"},\"body_names\":[\"A\"]}",
    occurrences=",{\"id\":31,\"component\":3,\"parent\":0,\"name\":\"Lid:2\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[40,0,50,1]]}",
  )
  assert_eq(stand(model, ["A"]), [("A", 0, [420, 20, 1520])])
  model.set_parameter("gap", "70") |> ignore
  assert_eq(stand(model, ["A"]), [("A", 0, [720, 20, 1520])])
}

///|
test "a placement that is gone" {
  let step = (paths : String) => {
    "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Pin\",\"Lid\"],\"placements\":[\{paths}],\{spaced},\"body_names\":[\"A\",\"B\"]}"
  }
  // The others are copied all the same.
  let model = placed_design(step("[12,20],[30]"))
  assert_eq(
    said(model),
    Some(
      "1 of the bodies could not be copied and were left out: Pin (the placement `Pin` was copied from no longer shows it)",
    ),
  )
  assert_eq(stand(model, ["A", "B"]).map(b => b.0), ["B"])
  // One that shows another part now.
  let model = placed_design(step("[30],[30]"))
  assert_eq(
    said(model),
    Some("the placement `Pin` was copied from no longer shows it"),
  )
}

///|
/// What the third step says.
fn said(model : @build.Model) -> String? {
  let step = model.features()[2]
  match step.reason() {
    Some(why) => Some(why)
    None => step.notes.get(0)
  }
}
