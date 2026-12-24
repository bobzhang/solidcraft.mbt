// The size a reduced round was saved with: tests of the original's
// crates/engine/src/tests/blend_fit.rs, on the designs of its fixtures, the texts of which are
// here as SolidCraft 0.69.0 wrote them, and of its caches what is read.

///|
/// A design as a file with a model cache: `text` is its document, `digest` that one's SHA-256;
/// fillet `id` got `radii`, on edges with these middles.
fn saved_with(
  text : String,
  digest : String,
  id : Int32,
  radii : String,
  middles : String,
) -> Bytes raise {
  let cache =
    $|{"app":"0.69.0","format":"solidcraft-model-cache/10","producer":"solidcraft-truck-adapter/4","kernel":"solidcore","document":"\{digest}","model":{"features":[{"id":\{id},"state":0}],"states":[{"fitted":{"\{id}":\{radii}},"blend_edges":{"\{id}":\{middles}}}]}}
  @zip.write([
    ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
    ("document.json", @utf8.encode(text)[:]),
    ("cache/model.json", @utf8.encode(cache)[:]),
  ])
}

///|
/// `reduced-strip-round-parameter-0.69.0.sc`.
fn parameter() -> Bytes raise {
  let text =
    #|{"features":[{"body_names":["A"],"corner":[0.0,0.0,0.0],"height":"20","id":1,"length":"20","name":"A","operation":"new_body","param_names":["d1","d2","d3"],"requested_body_names":["A"],"suppressed":false,"type":"box","width":"20"},{"distance":"c","edge_names":["F1:+y|F1:-x"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[0.0,20.0,10.0]],"id":2,"measure":"exact","name":"C1","param_names":["d4"],"suppressed":false,"type":"chamfer"},{"edge_names":["F1:+y|F2:blend(F1:+y|F1:-x)","F1:-x|F2:blend(F1:+y|F1:-x)"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[1.0,20.0,10.0],[0.0,19.0,10.0]],"fit":"reduce","id":3,"name":"R","overflow":"keep_edges","param_names":["d5"],"radius":"3","suppressed":false,"turn":"auto","type":"fillet"}],"format":"solidcraft/98","name":"parameter","next_component_color_index":0,"next_id":4,"params":[{"expr":"1","model":false,"name":"c","unit":"mm"}],"units":"mm"}
  saved_with(
    text, "ee56f712623e477e77bed1a327267a5fc260f96eb28ba5336c7bfff99d01d19d", 3,
    "[1.707, 1.707]", "[[0.9999999999999998, 20.0, 10.0], [0.0, 19.0, 10.0]]",
  )
}

///|
/// `reduced-two-strips-unequal-0.69.0.sc`.
fn strips() -> Bytes raise {
  let text =
    #|{"features":[{"body_names":["A"],"corner":[0.0,0.0,0.0],"height":"20","id":1,"length":"20","name":"A","operation":"new_body","param_names":["d1","d2","d3"],"requested_body_names":["A"],"suppressed":false,"type":"box","width":"20"},{"distance":"1","edge_names":["F1:+y|F1:-x"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[0.0,20.0,10.0]],"id":2,"measure":"exact","name":"C1","param_names":["d4"],"suppressed":false,"type":"chamfer"},{"distance":"2","edge_names":["F1:+x|F1:-y"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[20.0,0.0,10.0]],"id":3,"measure":"exact","name":"C2","param_names":["d5"],"suppressed":false,"type":"chamfer"},{"edge_names":["F1:+y|F2:blend(F1:+y|F1:-x)","F1:-x|F2:blend(F1:+y|F1:-x)","F1:-y|F3:blend(F1:+x|F1:-y)","F1:+x|F3:blend(F1:+x|F1:-y)"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[1.0,20.0,10.0],[0.0,19.0,10.0],[18.0,0.0,10.0],[20.0,2.0,10.0]],"fit":"reduce","id":4,"name":"R","overflow":"keep_edges","param_names":["d6"],"radius":"3","suppressed":false,"turn":"auto","type":"fillet"}],"format":"solidcraft/98","name":"one_body_two_groups","next_component_color_index":0,"next_id":5,"params":[],"units":"mm"}
  saved_with(
    text, "d8092842e98d07cbc710f82db4dd90898ea9a6e70b3d669dac7deae8b3225c15", 4,
    "[1.707, 1.707, 3.0, 3.0]", "[[0.9999999999999998, 20.0, 10.0], [0.0, 19.0, 10.0], [18.0, 2.220446049250313e-16, 10.0], [20.0, 1.9999999999999998, 10.0]]",
  )
}

///|
/// `strip-round-reduce-patterned-0.69.0.sc`.
fn patterned() -> Bytes raise {
  let text =
    #|{"features":[{"body_names":["Block"],"corner":[0.0,0.0,0.0],"height":"20","id":1,"length":"20","name":"Box1","operation":"new_body","param_names":["d1","d2","d3"],"requested_body_names":["Block"],"suppressed":false,"type":"box","width":"20"},{"distance":"0.2","edge_names":["F1:+y|F1:-x"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[0.0,20.0,10.0]],"id":2,"measure":"exact","name":"Cut","param_names":["d4"],"suppressed":false,"type":"chamfer"},{"edge_names":["F1:+y|F2:blend(F1:+y|F1:-x)","F1:-x|F2:blend(F1:+y|F1:-x)"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[0.2,20.0,10.0],[0.0,19.8,10.0]],"fit":"reduce","id":3,"name":"Strip round","overflow":"keep_edges","param_names":["d5"],"radius":"0.4","suppressed":false,"turn":"auto","type":"fillet"},{"blend_copies_together":true,"features":[2,3],"id":4,"name":"Around","param_names":["d6","d7"],"pattern":{"angle":"360 deg","axis":[0.0,0.0,1.0],"count":"4","origin":[10.0,10.0,0.0],"type":"circular"},"suppressed":false,"type":"pattern"}],"format":"solidcraft/98","name":"pattern","next_component_color_index":0,"next_id":5,"params":[],"units":"mm"}
  saved_with(
    text, "0a70e9442a0947ee9e5e28e549af69f591005b31a1c0451d387d922a5d8b39c2", 3,
    "[0.34140000000000004, 0.34140000000000004]", "[[0.2, 20.0, 10.0], [0.0, 19.8, 10.0]]",
  )
}

///|
/// `strip-round-reduce-mirrored-0.69.0.sc`.
fn mirrored() -> Bytes raise {
  let text =
    #|{"features":[{"body_names":["Block"],"corner":[0.0,0.0,0.0],"height":"20","id":1,"length":"20","name":"Box1","operation":"new_body","param_names":["d1","d2","d3"],"requested_body_names":["Block"],"suppressed":false,"type":"box","width":"20"},{"distance":"0.2","edge_names":["F1:+y|F1:-x","F1:+x|F1:+y"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[0.0,20.0,10.0],[20.0,20.0,10.0]],"id":2,"measure":"exact","name":"Cut","param_names":["d4"],"suppressed":false,"type":"chamfer"},{"edge_names":["F1:+y|F2:blend(F1:+y|F1:-x)","F1:-x|F2:blend(F1:+y|F1:-x)"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[0.2,20.0,10.0],[0.0,19.8,10.0]],"fit":"reduce","id":3,"name":"Strip round","overflow":"keep_edges","param_names":["d5"],"radius":"0.4","suppressed":false,"turn":"auto","type":"fillet"},{"features":[3],"id":4,"name":"Mirrored","plane":{"plane":{"origin":[10.0,0.0,0.0],"x_dir":[0.0,1.0,0.0],"y_dir":[0.0,0.0,1.0]},"type":"custom"},"suppressed":false,"type":"mirror"}],"format":"solidcraft/98","name":"mirror","next_component_color_index":0,"next_id":5,"params":[],"units":"mm"}
  saved_with(
    text, "f4d0c85386e50a6b898edfee659be3212cf957c754a6f68c6562dc72fa4e1a1d", 3,
    "[0.34140000000000004, 0.34140000000000004]", "[[0.2, 20.0, 10.0], [0.0, 19.8, 10.0]]",
  )
}

///|
/// `reduced-round-two-bodies-both-0.69.0.sc`.
fn both() -> Bytes raise {
  let text =
    #|{"features":[{"body_names":["A"],"corner":[0.0,0.0,0.0],"height":"20","id":1,"length":"20","name":"A","operation":"new_body","param_names":["d1","d2","d3"],"requested_body_names":["A"],"suppressed":false,"type":"box","width":"20"},{"distance":"c","edge_names":["F1:+y|F1:-x"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]}],"edges":[[0.0,20.0,10.0]],"id":2,"measure":"exact","name":"C1","param_names":["d4"],"suppressed":false,"type":"chamfer"},{"body_names":["B"],"corner":[50.0,0.0,0.0],"height":"20","id":3,"length":"20","name":"B","operation":"new_body","param_names":["d5","d6","d7"],"requested_body_names":["B"],"suppressed":false,"type":"box","width":"20"},{"body":"B","distance":"k","edge_names":["F3:+y|F3:-x"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[70.0,20.0,20.0],"min":[50.0,0.0,0.0]}],"edges":[[50.0,20.0,10.0]],"id":4,"measure":"exact","name":"C2","param_names":["d8"],"suppressed":false,"type":"chamfer"},{"edge_names":["F1:+y|F2:blend(F1:+y|F1:-x)","F1:-x|F2:blend(F1:+y|F1:-x)","F3:+y|F4:blend(F3:+y|F3:-x)","F3:-x|F4:blend(F3:+y|F3:-x)"],"edge_refs":[{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[20.0,20.0,20.0],"min":[0.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[70.0,20.000000000000004,20.0],"min":[50.0,0.0,0.0]},{"dir":[0.0,0.0,1.0],"max":[70.0,20.000000000000004,20.0],"min":[50.0,0.0,0.0]}],"edges":[[1.0,20.0,10.0],[0.0,19.0,10.0],[52.0,20.0,10.0],[50.0,18.0,10.0]],"fit":"reduce","id":5,"name":"R","overflow":"keep_edges","param_names":["d9"],"radius":"3","suppressed":false,"turn":"auto","type":"fillet"}],"format":"solidcraft/98","name":"reduced-round-two-bodies-both-0.69.0","next_component_color_index":0,"next_id":6,"params":[{"expr":"1","model":false,"name":"c","unit":"mm"},{"expr":"1.2","model":false,"name":"k","unit":"mm"}],"units":"mm"}
  saved_with(
    text, "641ec0ded4a59cdede93d56899d3c72a1f193a8230d8e823d17924800af068f3", 5,
    "[1.707, 1.707, 2.048, 2.048]", "[[0.9999999999999998, 20.0, 10.0], [0.0, 19.0, 10.0], [51.2, 20.0, 10.0], [50.0, 18.8, 10.0]]",
  )
}

///|
/// `boss-foot-round-reduce-radius-parameter-0.69.0.sc`.
fn foot() -> Bytes raise {
  let text =
    #|{"features":[{"body_names":["Block"],"corner":[-40.0,-40.0,0.0],"height":"20","id":1,"length":"80","name":"Box1","operation":"new_body","param_names":["d1","d2","d3"],"requested_body_names":["Block"],"suppressed":false,"type":"box","width":"80"},{"axis":[0.0,0.0,1.0],"base":[0.0,0.0,20.0],"height":"10","id":2,"name":"Cylinder1","operation":"join","param_names":["d4","d5"],"radius":"10","suppressed":false,"type":"cylinder"},{"axis":[0.0,0.0,1.0],"base":[-7.0,0.0,20.0],"height":"10","id":3,"name":"Cylinder2","operation":"join","param_names":["d6","d7"],"radius":"4","suppressed":false,"type":"cylinder"},{"edge_names":["F1:+z|F2:side#1"],"edge_refs":[{"dir":[0.0,0.0,0.0],"max":[40.0,40.0,30.0],"min":[-40.0,-40.0,0.0]}],"edges":[[10.0,0.0,20.0]],"fit":"reduce","id":4,"name":"Foot round","overflow":"keep_edges","param_names":["d8"],"radius":"rr","suppressed":false,"turn":"auto","type":"fillet"}],"format":"solidcraft/98","name":"bossrr","next_component_color_index":0,"next_id":5,"params":[{"expr":"1.5","model":false,"name":"rr","unit":"mm"}],"units":"mm"}
  saved_with(
    text, "9fede02979454e9e713f8bf66598745a414a66a802e828f6f8d13dec5c13291e", 4,
    "[0.999, 0.999]", "[[4.5194730071716815, -8.920446386669584, 20.0], [-1.6513567255463646, 9.86270860184933, 20.0]]",
  )
}

///|
/// The volume of a body.
fn kept_volume(model : @build.Model, name : String) -> Double raise {
  for f in model.features() {
    if f.reason() is Some(why) {
      fail("\{f.name}: \{why}")
    }
  }
  guard! model.own_bodies().iter().find_first(b => b.name == name) is Some(body)
  guard! body.shape.brep is Some(brep)
  @tess.measure(brep).volume
}

///|
/// What the fillet says.
fn round_says(model : @build.Model) -> String {
  guard! model.features().iter().find_first(f => f.kind == "fillet")
    is Some(round)
  round.notes.join("; ")
}

///|
fn has_volume(model : @build.Model, name : String, want : Double) -> Unit raise {
  let got = kept_volume(model, name)
  guard (got - want).abs() < 1.0e-9 * want else {
    fail("\{got} where \{want} is due")
  }
}

///|
/// tan(pi/8) - pi/8: what a round of 1 takes off an edge of 135 degrees is as much.
let blunt : Double = 0.41421356237309503 - 0.39269908169872414

///|
/// The volume of a 20 mm cube with its upright chamfered `cut` and both edges of that rounded `r`.
fn cut_cube(cut : Double, r : Double) -> Double {
  8000.0 - 20.0 * (cut * cut / 2.0 + 2.0 * r * r * blunt)
}

///|
/// `a_reduced_round_saved_by_0_69_0_follows_a_parameter_and_comes_back`, but for the hole.
test "a reduced round follows a parameter and comes back" {
  let model = @build.Model::open(parameter())
  let (small, large) = (cut_cube(1.0, 1.707), cut_cube(2.0, 3.0))
  has_volume(model, "A", small)
  assert_eq(
    round_says(model),
    "the radius is reduced to 1.707 mm, as it was saved; change its radius or its fit to get the largest that fits now",
  )
  for _ in 0..<2 {
    model.set_parameter("c", "2") |> ignore
    has_volume(model, "A", large)
    assert_eq(
      round_says(model),
      "the design was saved with this round reduced from 3 mm to 1.707 mm; its radius, its edges or the faces near them have changed since, so its size is worked out again, now 3 mm",
    )
    model.set_parameter("c", "1") |> ignore
    has_volume(model, "A", small)
    assert_true(round_says(model).contains("as it was saved"))
  }
  // the file saved after an edit has the size in the design itself, whose caches are gone
  let again = @build.Model::open(model.save())
  has_volume(again, "A", small)
  assert_eq(round_says(again), round_says(model))
  // also when it is saved while the round is another, and through more edits and files
  again.set_parameter("c", "2") |> ignore
  let third = @build.Model::open(again.save())
  has_volume(third, "A", large)
  assert_true(round_says(third).contains("from 3 mm to 1.707 mm"))
  third.set_parameter("c", "1") |> ignore
  has_volume(third, "A", small)
  let fourth = @build.Model::open(third.save())
  has_volume(fourth, "A", small)
  assert_true(round_says(fourth).contains("as it was saved"))
  // a file nobody changed is the same, byte for byte
  assert_eq(@build.Model::open(parameter()).save(), parameter())
}

///|
/// `the_unequal_radii_of_a_reduced_fillet_saved_by_0_69_0_stay_with_their_edges`, as opened.
test "unequal radii stay with their edges" {
  let model = @build.Model::open(strips())
  has_volume(model, "A", cut_cube(1.0, 1.707) + cut_cube(2.0, 3.0) - 8000.0)
  assert_eq(
    round_says(model),
    "the radius is reduced to 1.707 mm on 2 of 4 edges, as it was saved; change its radius or its fit to get the largest that fits now",
  )
}

///|
/// `the_patterned_copies_of_a_reduced_round_saved_by_0_69_0_keep_its_size` and the mirrored one.
test "copies of a reduced round keep its size" {
  has_volume(
    @build.Model::open(patterned()),
    "Block",
    4.0 * cut_cube(0.2, 0.3414) - 24000.0,
  )
  has_volume(
    @build.Model::open(mirrored()),
    "Block",
    2.0 * cut_cube(0.2, 0.3414) - 8000.0,
  )
}

///|
/// `a_reduced_fillet_over_two_bodies_saved_by_0_69_0_speaks_of_the_reduced_one`, the second file.
test "each body of a fillet keeps its own size" {
  let model = @build.Model::open(both())
  has_volume(model, "A", cut_cube(1.0, 1.707))
  has_volume(model, "B", cut_cube(1.2, 2.048))
  model.set_parameter("k", "2") |> ignore
  has_volume(model, "A", cut_cube(1.0, 1.707))
  has_volume(model, "B", cut_cube(2.0, 3.0))
  assert_true(round_says(model).contains("from 3 mm to 2.048 mm"))
}

///|
/// `a_reduced_round_saved_by_0_69_0_whose_radius_parameter_changes_says_so`, as opened and with
/// the radius changed back. The volume is the app's of an exact radius of 0.999.
test "a reduced foot round keeps its size" {
  let model = @build.Model::open(foot())
  has_volume(model, "Block", 131198.45503758753)
  model.set_parameter("rr", "1.6") |> ignore
  model.set_parameter("rr", "1.5") |> ignore
  has_volume(model, "Block", 131198.45503758753)
}

///|
/// A cache whose radii can't be this fillet's is as none.
test "radii that are not the fillet's" {
  let sound = parameter()
  let archive = @zip.Archive::open(sound)
  let part = name => {
    guard! archive.entries.iter().find_first(e => e.name == name) is Some(e)
    archive.read(e, 100000)
  }
  let cache = @utf8.decode(part("cache/model.json"))
  let with_cache = (cache : String) => {
    @build.Model::open(
      @zip.write([
        ("container.json", part("container.json")[:]),
        ("document.json", part("document.json")[:]),
        ("cache/model.json", @utf8.encode(cache)[:]),
      ]),
    )
  }
  has_volume(with_cache(cache), "A", cut_cube(1.0, 1.707))
  let says_none = (old : String, new : String) => {
    assert_true(cache.contains(old))
    let model = with_cache(cache.replace(old~, new~))
    assert_false(round_says(model).contains("saved"))
  }
  // larger than the one asked for, none smaller, next to nothing
  says_none("[1.707, 1.707]", "[1.707, 3.5]")
  says_none("[1.707, 1.707]", "[3.0, 3.0]")
  says_none("[1.707, 1.707]", "[1e-9, 1.707]")
  // on no edge, twice on one
  says_none("[0.0, 19.0, 10.0]", "[0.0, 18.0, 10.0]")
  says_none("[0.0, 19.0, 10.0]", "[0.0, 1e300, 10.0]")
  says_none("[0.0, 19.0, 10.0]", "[1.0, 20.0, 10.0]")
  // of fewer edges than are picked
  assert_false(
    round_says(
      with_cache(
        cache
        .replace(old="[1.707, 1.707]", new="[1.707]")
        .replace(old=", [0.0, 19.0, 10.0]", new=""),
      ),
    ).contains("as it was saved"),
  )
}

///|
/// What a file's design says of the sizes isn't trusted, nor is a list that can't be read ignored.
test "sizes in the design that are damaged" {
  let model = @build.Model::open(parameter())
  model.set_parameter("c", "1.0") |> ignore
  let archive = @zip.Archive::open(model.save())
  guard! archive.entries.iter().find_first(e => e.name == "document.json")
    is Some(e)
  let text = @utf8.decode(archive.read(e, 1000000))
  let with_ = (old : String, new : String) => {
    assert_true(text.contains(old))
    @build.Model::open(@utf8.encode(text.replace_all(old~, new~)))
  }
  has_volume(with_("1.707", "1.707"), "A", cut_cube(1.0, 1.707))
  for radius in ["3.5", "-1", "0"] {
    assert_false(round_says(with_("1.707", radius)).contains("as it was saved"))
  }
  let unread = with_("\"turn\":", "\"tern\":")
  guard! unread.features().iter().find_first(f => f.kind == "fillet")
    is Some(round)
  assert_true(round.reason() is Some(_))
}
