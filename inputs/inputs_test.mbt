// Tests of the walk. Ported from `crates/doc/src/feature_walk_tests.rs` and, where a test
// says so, from the tests beside the original's features.

///|
fn read(text : String) -> Json raise {
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true)
}

///|
fn kind_name(kind : @expr.Kind) -> String {
  match kind {
    Length => "Length"
    Angle => "Angle"
    Unitless => "Unitless"
    _ => "other"
  }
}

///|
/// The fixtures, as names and features.
fn all_fixtures() -> Array[(String, Json)] raise {
  let out = []
  for line in fixtures.split("\n") {
    guard! line.split_once(" ") is Some((name, text))
    out.push((name.to_owned(), read(text.to_owned())))
  }
  out
}

///|
test "every feature's expressions are the ones the original recorded" {
  let got = []
  for fixture in all_fixtures() {
    let (name, feature) = fixture
    got.push(name)
    let all = @inputs.inputs(feature)
    let values = all.filter(input => input.role is Value)
    if !values.is_empty() {
      got.push("  inputs:")
    }
    for input in values {
      got.push("    \{input.label} = \{input.expr} (\{kind_name(input.kind)})")
    }
    if !all.is_empty() {
      let places = all.filter(input => input.role is Placement)
      let texts = [..values, ..places].map(input => input.expr)
      got.push("  expressions: \{texts.join(", ")}")
    }
  }
  let want = golden.split("\n").map(line => line.to_owned()).collect()
  for i, line in want {
    assert_eq(got.get(i), Some(line))
  }
  assert_eq(got.length(), want.length())
}

///|
test "the record has every type" {
  let recorded = all_fixtures().map(fixture => {
    guard! fixture.1 is { "type": String(name), .. }
    name
  })
  for name in @inputs.known_types() {
    assert_true(recorded.contains(name))
  }
  for name in recorded {
    assert_true(@inputs.known_types().contains(name))
  }
}

///|
/// The value that a path leads to.
fn follow(json : Json, path : Array[@inputs.Step]) -> Json? {
  let mut json = json
  for step in path {
    json = match (step, json) {
      (Key(key), Object(fields)) =>
        match fields.get(key) {
          Some(value) => value
          None => return None
        }
      (At(i), Array(items)) =>
        match items.get(i) {
          Some(value) => value
          None => return None
        }
      _ => return None
    }
  }
  Some(json)
}

///|
/// Every path leads to the text it says, or to nothing for what is not stored.
fn check_paths(feature : Json) -> Unit raise {
  for input in @inputs.inputs(feature) {
    match follow(feature, input.path) {
      Some(String(text)) => {
        assert_true(input.stored)
        assert_eq(text, input.expr)
      }
      Some(Number(value, ..)) => {
        assert_true(input.stored)
        assert_eq(@string.parse_double(input.expr), value)
      }
      None => assert_false(input.stored)
      _ => fail("no expression at \{input.label}")
    }
  }
}

///|
test "every path leads to its expression" {
  for fixture in all_fixtures() {
    check_paths(fixture.1)
  }
}

///|
test "saved features have a name for every input" {
  let mut names = 0
  for line in saved.split("\n") {
    let feature = read(line.to_owned())
    guard! feature is { "param_names": Array(given), .. }
    let named = @inputs.named(feature)
    let values = @inputs.inputs(feature).filter(input => input.role is Value)
    assert_eq(values.length(), given.length())
    assert_eq(named.map(pair => Json::string(pair.0)), given)
    assert_eq(named.map(pair => pair.1), values)
    check_paths(feature)
    names += given.length()
  }
  assert_eq(names, 119)
}

///|
fn labels(text : String) -> Array[String] raise {
  @inputs.inputs(read(text))
  .filter(input => input.role is Value)
  .map(input => input.label)
}

///|
fn texts(text : String) -> Array[String] raise {
  @inputs.inputs(read(text)).map(input => input.expr)
}

///|
fn why(text : String) -> String raise {
  let feature = read(text)
  try @inputs.inputs(feature) catch {
    error => error.message()
  } noraise {
    _ => fail("this was read: \{text}")
  }
}

///|
// `bulk_input_repair_gives_the_names_of_the_repair_that_restarted_its_search`, in
// `format.rs`, counts these.
test "how many inputs simple features have" {
  let at =
    #|"center":[0,0,0]
  assert_eq(
    [
      "{\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{}}",
      "{\"type\":\"sphere\",\{at},\"radius\":\"5\"}",
      "{\"type\":\"torus\",\{at},\"major\":\"10\",\"minor\":\"2\"}",
      "{\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\"}",
    ].map(text => labels(text).length()),
    [0, 1, 2, 3],
  )
}

///|
// `corner_join_feature_walk_remaps_sources_once_and_keeps_external_names`, in
// `sheet_surface_features.rs`.
test "a corner join's inputs" {
  let join =
    #|{"type":"sheet_corner_join","covering":"F7:a","covered":"F8:b","body":"B","kind":"partial_overlap","overlap":"overlap_length","gap":"corner_gap"}
  assert_eq(labels(join), ["Overlap", "Corner Gap"])
  assert_eq(@inputs.inputs(read(join)).map(input => input.path), [
    [Key("overlap")],
    [Key("gap")],
  ])
}

///|
// `flange_corner_join_feature_walk_remaps_sources_once_and_visits_only_active_expressions`,
// in the same file. `null`, no kind and the `miter` of older files are a butt.
test "a flange's corner has an overlap only when it is partial" {
  let kinds =
    #|"butt" "partial_overlap" "full_overlap" null "miter"
  for kind in kinds.split(" ") {
    let text = "{\"type\":\"sheet_flange\",\"edges\":[],\"height\":\"h\",\"angle\":\"a\",\"offset\":\"o\",\"corners\":[{\"covering\":\"F12:a\",\"covered\":\"F8:b\",\"kind\":\{kind},\"overlap\":\"v\",\"gap\":\"g\"}]}"
    let partial = kind == "\"partial_overlap\""
    assert_eq(
      texts(text),
      if partial {
        ["h", "a", "v", "g", "o"]
      } else {
        ["h", "a", "g", "o"]
      },
    )
  }
}

///|
// `a_hole_saves_its_press_in_hardware_only_when_set`, in `tests.rs`.
test "a stud's length is an input of its hole" {
  let hole =
    #|{"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"4.25 mm","hole":{"type":"simple"},"hardware":{"kind":"stud","thread":"M3","length":"pin_len","part":"stud.m3"}}
  let inputs = @inputs.inputs(read(hole))
  assert_true(
    inputs.any(input => {
      input.label == "Hardware length" && input.expr == "pin_len"
    }),
  )
  let nut =
    #|{"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"4.25 mm","hole":{"type":"simple"},"hardware":{"kind":"flush_nut","thread":"M4","part":"flush-nut.m4"}}
  assert_eq(labels(nut), ["Diameter"])
}

///|
// The labels `crates/engine/tests/unit/hole_reference_tests.rs` looks for.
test "a hole's references" {
  let hole =
    #|{"type":"hole","position":[0,0,0],"direction":[0,0,1],"diameter":"10","references":[{"edge":[0,20,10],"distance":"10"},{"edge":[25,0,10],"distance":"12"},{"edge":[0,0,0],"distance":"0","circle":{"x":"2","y":"-1 mm"}}]}
  assert_eq(labels(hole), [
    "Diameter", "Reference distance", "Reference distance", "Reference distance",
    "Offset X", "Offset Y",
  ])
}

///|
// `adding_the_voronoi_parameters_keeps_the_margin_and_depth_names`, in
// `crates/engine/tests/unit/cmd/cell_grid_tests.rs`: where the inputs in between go.
test "a cell grid's voronoi inputs come before its margin and depth" {
  let grid = (more : String) => {
    "{\"type\":\"cell_grid\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"size\":\"10\",\"web\":\"2\",\"anchor\":[6,6,0],\"depth\":\"1.5\",\"margin\":\"1\"\{more}}"
  }
  assert_eq(labels(grid("")), ["Cell size", "Web", "Margin", "Depth"])
  assert_eq(
    labels(
      grid(
        ",\"seed\":\"7\",\"irregularity\":\"0.4\",\"corner_radius\":\"0.5 mm\"",
      ),
    ),
    [
      "Cell size", "Web", "Seed", "Irregularity", "Corner radius", "Margin", "Depth",
    ],
  )
}

///|
test "a flange's edges come after its radius" {
  let flange =
    #|{"type":"sheet_flange","edges":[[0,0,0],{"point":[1,0,0],"height":"e2","angle":"e1","segments":[{"from":0,"to":0.5,"height":"s2","angle":"s1","relief":{"shape":"tear","depth":"r2","width":"r1"}}]}],"height":"h","angle":"a","radius":"r","k_factor":"k"}
  assert_eq(texts(flange), [
    "h", "a", "r", "e1", "e2", "s1", "s2", "r1", "r2", "k",
  ])
  let inputs = @inputs.inputs(read(flange))
  assert_eq(inputs[7].path, [
    Key("edges"),
    At(1),
    Key("segments"),
    At(0),
    Key("relief"),
    Key("width"),
  ])
}

///|
test "what is left out has its place, with what it means" {
  let sweep =
    #|{"type":"solid_sweep","tool":"B","angle":"90"}
  let inputs = @inputs.inputs(read(sweep))
  assert_eq(inputs.map(input => input.expr), [
    "0", "0", "1", "0", "0", "0", "90",
  ])
  assert_eq(inputs.map(input => input.stored), [
    false, false, false, false, false, false, true,
  ])
  assert_eq(inputs[2], {
    label: "Axis Z",
    path: [Key("axis"), At(2)],
    expr: "1",
    kind: Unitless,
    role: Placement,
    stored: false,
  })
  let solid =
    #|{"type":"bounding_solid","bodies":["B"],"margins":["1","2","3","4","5","6"],"param_names":["d1","","d3"]}
  let named = @inputs.named(read(solid))
  assert_eq(named.map(pair => (pair.0, pair.1.label, pair.1.stored)), [
    ("d1", "Margin", false),
    ("d3", "+X margin", true),
  ])
}

///|
test "names beyond the inputs name nothing" {
  let sphere = (names : String) => {
    @inputs.named(
      read(
        "{\"type\":\"sphere\",\"center\":[\"x\",0,0],\"radius\":\"5\"\{names}}",
      ),
    ).map(pair => (pair.0, pair.1.label))
  }
  assert_eq(sphere(",\"param_names\":[\"d1\",\"d2\"]"), [("d1", "Radius")])
  assert_eq(sphere(",\"param_names\":[\"\",\"d2\"]"), [])
  assert_eq(sphere(""), [])
}

///|
test "null is a value left out only where there is an option" {
  let chamfer =
    #|{"type":"chamfer","edges":[],"distance":"1","distance2":null,"angle":"45"}
  assert_eq(labels(chamfer), ["Distance", "Angle"])
  assert_eq(
    why(
      (
        #|{"type":"chamfer","edges":[],"distance":null}
      ),
    ),
    "distance: expected an expression",
  )
  assert_eq(
    why(
      (
        #|{"type":"stitch","bodies":[],"tolerance":null}
      ),
    ),
    "tolerance: expected an expression",
  )
  assert_eq(
    why(
      (
        #|{"type":"boundary_fill","tools":[],"cells":[],"planes":null}
      ),
    ),
    "planes: expected a list",
  )
}

///|
test "numbers in a point read as Rust writes them" {
  let sphere =
    #|{"type":"sphere","center":[1e-7,-0,1E22],"radius":"5"}
  assert_eq(texts(sphere), ["0.0000001", "-0", "10000000000000000000000", "5"])
  let sphere =
    #|{"type":"sphere","center":[2.50,-1.25e-9,123456789012345680000],"radius":"5"}
  assert_eq(texts(sphere), [
    "2.5", "-0.00000000125", "123456789012345680000", "5",
  ])
  assert_eq(
    why(
      (
        #|{"type":"sphere","center":[0,0,1e999],"radius":"5"}
      ),
    ),
    "center[2]: number out of range",
  )
  // Anywhere else an expression is a text.
  assert_eq(
    why(
      (
        #|{"type":"sphere","center":[0,0,0],"radius":5}
      ),
    ),
    "radius: expected an expression",
  )
}

///|
fn beam(profile : String) -> String {
  "{\"type\":\"frame_member\",\"path_sketch\":1,\"lines\":[\"l1\"],\"profile\":{\"source\":\"library\",\"profile\":\{profile}},\"angle\":\"a\"}"
}

///|
test "a profile's dimensions go by their names" {
  let channel =
    #|{"kind":"channel","width":50,"web":"w","height":100.0,"flange":8.5,"flange_slope":"5 deg","size":"RSC 1x1"}
  assert_eq(labels(beam(channel)), [
    "Flange thickness", "Flange slope", "Height", "Web thickness", "Width", "Rotation",
  ])
  assert_eq(texts(beam(channel)), ["8.5", "5 deg", "100.0", "w", "50", "a"])
  let slope = @inputs.inputs(read(beam(channel)))[1]
  assert_true(slope.kind is Angle)
  assert_eq(slope.path, [Key("profile"), Key("profile"), Key("flange_slope")])
}

///|
test "a profile the original refuses" {
  let kinds = "(bar, round_bar, rect_tube, round_tube, angle, channel or i_beam)"
  let refused = (profile : String) => {
    why(beam(profile)).replace(old="profile.profile: ", new="")
  }
  assert_eq(
    refused("{\"width\":1}"),
    "a profile needs `kind` \{kinds} or `size`",
  )
  assert_eq(
    refused("{\"kind\":\"zed\"}"),
    "unknown profile kind `zed` \{kinds}",
  )
  assert_eq(
    refused("{\"kind\":\"round_bar\",\"diameter\":1,\"wall\":1}"),
    "a round_bar profile has no dimension `wall`",
  )
  assert_eq(
    refused("{\"kind\":\"round_tube\",\"diameter\":1}"),
    "a round_tube profile needs `wall`",
  )
  assert_eq(
    refused("{\"kind\":\"round_bar\",\"diameter\":\" \"}"),
    "profile `diameter` must be a number or an expression",
  )
  assert_eq(
    refused("{\"kind\":\"round_bar\",\"diameter\":1,\"size\":7}"),
    "`size` must be a standard size's name, such as `RSC 203x89` (at most 64 characters)",
  )
  assert_eq(
    refused("{\"size\":\"RSC 203x89\"}"),
    "size `RSC 203x89` without its dimensions: the standard sizes are not known here",
  )
}

///|
test "a type that is not known is refused by name" {
  assert_eq(
    why("{\"type\":\"gyroid_lattice\",\"cell\":2}"),
    "unknown feature type `gyroid_lattice`",
  )
  assert_eq(why("{\"name\":\"Box\"}"), "missing field `type`")
  assert_eq(why("[]"), "expected an object")
  assert_eq(@inputs.known_types().length(), 114)
}

///|
test "what is not known on the way to an input is refused" {
  assert_eq(
    why(
      (
        #|{"type":"mirror","features":[],"plane":{"type":"offset","distance":"1","base":{"type":"bent"}}}
      ),
    ),
    "plane.base: unknown variant `bent`",
  )
  assert_eq(
    why(
      (
        #|{"type":"thread","face":[0,0,0],"ease_out":"slow"}
      ),
    ),
    "ease_out: unknown variant `slow`",
  )
  assert_eq(
    why(
      (
        #|{"type":"extrude","sketch":1,"profiles":{"type":"all"},"extent":{}}
      ),
    ),
    "extent: missing field `distance`",
  )
  // The original takes no other fields here, and a newer version's may be an input.
  assert_eq(
    why(
      (
        #|{"type":"sheet_flange","edges":[{"point":[0,0,0],"twist":"5"}],"height":"1","angle":"90"}
      ),
    ),
    "edges[0]: unknown field `twist`",
  )
}

///|
test "planes are walked 64 deep" {
  let mut plane = Json::object({ "type": "origin", "name": "XY" })
  for i in 0..<100 {
    plane = Json::object({
      "type": "offset",
      "distance": Json::string("e\{99 - i}"),
      "base": plane,
    })
  }
  let mirror = Json::object({ "type": "mirror", "plane": plane })
  let inputs = @inputs.inputs(mirror)
  assert_eq(inputs.length(), 64)
  assert_eq(inputs[63].expr, "e63")
}

///|
test "a joint origin between faces is walked however deep" {
  let mut snap = Json::object({
    "type": "plane",
    "plane": { "type": "offset", "distance": "far", "base": { "type": "xy" } },
  })
  for _ in 0..<1000 {
    snap = Json::object({ "type": "between_faces", "snap": snap })
  }
  let align = Json::object({
    "type": "align",
    "from_frame": { "type": "origin", "origin": { "snap": snap } },
  })
  let error = try @inputs.inputs(align) catch {
    error => error.message()
  } noraise {
    _ => fail("the plane is not one")
  }
  assert_true(error.has_suffix("plane.base: unknown variant `xy`"))
}
