// Bevelled seams through whole designs: the "Surface Chamfer" tests of the original's
// crates/engine/src/cmd/surface.rs, the designs its commands would make.

///|
/// A flat sheet between two corners, on the plane of these axes, as body `name`.
fn flat_sheet(
  id : Int32,
  name : String,
  x : String,
  y : String,
  lo : (Double, Double),
  hi : (Double, Double),
) -> Array[String] {
  [
    drawn_on(id, "0,0,0", x, y, [
      (lo.0, lo.1, hi.0, lo.1),
      (hi.0, lo.1, hi.0, hi.1),
      (hi.0, hi.1, lo.0, hi.1),
      (lo.0, hi.1, lo.0, lo.1),
    ]),
    "{\"id\":\{id + 1},\"name\":\"Patch\{id + 1}\",\"type\":\"patch\",\"sketch\":\{id},\"profiles\":{\"type\":\"all\"},\"body_names\":[\"\{name}\"]}",
  ]
}

///|
/// Curves of a sketch run out, over their middle where `both_ways`, as body `name`.
fn run_out(
  id : Int32,
  name : String,
  sketch : Int32,
  curves : Array[String],
  height : String,
  both_ways~ : Bool = false,
) -> String {
  let direction = if both_ways { "symmetric" } else { "positive" }
  let curves = curves.map(c => "\"\{c}\"").join(",")
  "{\"id\":\{id},\"name\":\"Wall\{id}\",\"type\":\"surface_extrude\",\"sketch\":\{sketch},\"curves\":[\{curves}],\"extent\":{\"distance\":\"\{height}\",\"direction\":\"\{direction}\",\"convention\":\"total_distance\"},\"whole_curves\":true,\"body_names\":[\"\{name}\"]}"
}

///|
fn seam_bevel(
  id : Int32,
  a : (String, String),
  b : (String, String),
  more : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Bevel\{id}\",\"type\":\"surface_chamfer\",\"a\":{\"body\":\"\{a.0}\",\"point\":[\{a.1}]},\"b\":{\"body\":\"\{b.0}\",\"point\":[\{b.1}]},\{more}}"
}

///|
fn surface_of(model : @build.Model, name : String) -> (Int32, Double) raise {
  guard body(model, name).shape.brep is Some(brep) else { fail("no record") }
  assert_eq(brep.shells.length(), 1)
  (brep.faces.length(), @tess.measure(brep).area)
}

///|
fn one_surface(
  model : @build.Model,
  name : String,
  faces : Int32,
  want : Double,
) -> Unit raise {
  let (n, area) = surface_of(model, name)
  assert_eq(n, faces)
  about(area, want, 1.0e-9)
}

///|
fn body_names(model : @build.Model) -> Array[String] {
  model.bodies().map(b => b.name)
}

///|
fn why_not(model : @build.Model, i : Int32) -> String {
  model.features()[i].reason().unwrap_or("")
}

///|
/// An L of two walls, 10 high, on a floor that ends where its legs end.
fn l_on_a_floor() -> Array[String] {
  [
    drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [(0, 0, 20, 0), (20, 0, 20, 20)]),
    run_out(2, "L", 1, ["l1", "l2"], "10"),
    ..flat_sheet(3, "Floor", "1,0,0", "0,1,0", (0, -5), (30, 20)),
  ]
}

///|
/// `surface_chamfer_bevels_an_l_on_a_floor`.
test "an l on a floor is bevelled along both legs" {
  let cases : Array[(String, Double)] = [
    ("\"distance\":\"2\"", 644.0 + 76.0 * 2.0.sqrt()),
    (
      "\"distance\":\"2\",\"distance2\":\"1\"",
      320.0 + 361.0 + 39.0 * 5.0.sqrt(),
    ),
  ]
  for c in cases {
    let model = @build.Model::open(
      design(
        [
          ..l_on_a_floor(),
          seam_bevel(5, ("L", "10,0,5"), ("Floor", "10,10,0"), c.0),
        ],
      ),
    )
    made(model, 4)
    one_surface(model, "L", 5, c.1)
    assert_eq(body_names(model), ["L"])
  }
}

///|
/// `surface_chamfer_refuses_a_reference_that_changes_along_a_seam`.
test "two distances that would swap at a fold are refused" {
  let fold = [
    drawn_on(1, "0,0,0", "0,1,0", "0,0,1", [(0, 0, 10, 10), (10, 10, 0, 20)]),
    run_out(2, "A", 1, ["l1", "l2"], "20", both_ways=true),
    ..flat_sheet(3, "B", "0,1,0", "0,0,1", (-10, 0), (15, 20)),
  ]
  let bevel = (more : String) => {
    @build.Model::open(
      design(
        [
          ..fold,
          seam_bevel(
            5,
            ("A", "5,5,5"),
            ("B", "0,-5,10"),
            "\"distance\":\"1\"\{more}",
          ),
        ],
      ),
    )
  }
  for more in [",\"distance2\":\"2\"", ",\"angle\":\"30 deg\""] {
    for flip in ["", ",\"flip\":true"] {
      let model = bevel(more + flip)
      let why = why_not(model, 4)
      assert_true(
        why.contains("the seam through [0, 5, 5] mm") ||
        why.contains("the seam through [0, 5, 15] mm"),
        msg=why,
      )
      assert_true(why.contains("give `distance` alone"), msg=why)
      assert_eq(body_names(model), ["A", "B"])
    }
  }
  let model = bevel("")
  made(model, 4)
  assert_eq(surface_of(model, "A").0, 5)
}

///|
/// `surface_chamfer_of_a_closed_seam_between_one_face_each_keeps_its_result`.
test "a disc across a tube is bevelled all round" {
  let pi = @values.TAU / 2.0
  let root = 5.0.sqrt()
  for
    c in [
      ("", 79.0 * pi + 8.0 * pi * root),
      (",\"flip\":true", 76.0 * pi + 9.0 * pi * root),
    ] {
    let model = @build.Model::open(
      design([
        "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"points\":[{\"id\":\"p0\",\"pos\":[0,0]}],\"curves\":[{\"c\":0,\"r\":5,\"id\":\"c1\",\"type\":\"circle\"}],\"constraints\":[]}}",
        run_out(2, "Tube", 1, ["c1"], "16", both_ways=true),
        drawn_on(3, "0,0,0", "0,1,0", "0,0,1", [], arcs=[
          (0, 0, 5, 0, -5, 0),
          (0, 0, -5, 0, 5, 0),
        ]),
        "{\"id\":4,\"name\":\"Patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"P\"]}",
        seam_bevel(
          5,
          ("Tube", "5,0,5"),
          ("P", "0,0,0"),
          "\"distance\":\"1\",\"distance2\":\"2\"\{c.0}",
        ),
      ]),
    )
    made(model, 4)
    one_surface(model, "Tube", 4, c.1)
  }
}

///|
/// `surface_chamfer_bevels_a_wall_ending_inside_a_larger_floor`.
test "a wall inside a larger floor is bevelled along its foot" {
  let uneven = 1150.0 + 20.0 * 13.0.sqrt()
  for
    c in [
      ("", 160.0 + 1010.0 + 40.0 * 2.0.sqrt()),
      (",\"distance2\":\"3\"", uneven),
      (",\"distance2\":\"3\",\"flip\":true", uneven),
    ] {
    let model = @build.Model::open(
      design(
        [
          drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [(0, 0, 20, 0)]),
          run_out(2, "Wall", 1, ["l1"], "10"),
          ..flat_sheet(3, "Floor", "1,0,0", "0,1,0", (-5, -5), (30, 30)),
          seam_bevel(
            5,
            ("Wall", "10,0,5"),
            ("Floor", "10,10,0"),
            "\"distance\":\"2\"\{c.0}",
          ),
        ],
      ),
    )
    made(model, 4)
    one_surface(model, "Wall", 3, c.1)
    assert_eq(body_names(model), ["Wall"])
  }
}

///|
/// `surface_chamfer_bevels_the_seam_of_two_crossing_sheets`.
test "two crossing sheets are bevelled by distances, an angle and alone" {
  let bevel = (more : String, at : String) => {
    @build.Model::open(
      design(
        [
          ..flat_sheet(1, "A", "1,0,0", "0,1,0", (-10, -10), (10, 10)),
          ..flat_sheet(3, "B", "1,0,0", "0,0,1", (-10, -10), (10, 10)),
          seam_bevel(5, ("A", at), ("B", "0,0,5"), more),
        ],
      ),
    )
  }
  let model = bevel("\"distance\":\"2\"", "0,5,0")
  made(model, 4)
  one_surface(model, "A", 3, 320.0 + 40.0 * 2.0.sqrt())
  assert_eq(body_names(model), ["A"])
  let model = bevel("\"distance\":\"2\",\"distance2\":\"3\"", "0,5,0")
  made(model, 4)
  one_surface(model, "A", 3, 300.0 + 20.0 * 13.0.sqrt())
  let model = bevel("\"distance\":\"2\",\"angle\":\"30 deg\"", "0,5,0")
  made(model, 4)
  assert_eq(surface_of(model, "A").0, 3)
  let model = bevel("\"distance\":\"2\",\"trim\":\"none\"", "0,5,0")
  made(model, 4)
  one_surface(model, "A", 1, 400.0)
  one_surface(model, "B", 1, 400.0)
  let names = body_names(model).filter(n => n != "A" && n != "B")
  assert_eq(names.length(), 1)
  one_surface(model, names[0], 1, 40.0 * 2.0.sqrt())
  for
    c in [
      ("\"distance\":\"0\"", "0,5,0"),
      ("\"distance\":\"500\"", "0,5,0"),
      ("\"distance\":\"2\"", "0,1,0"),
    ] {
    let model = bevel(c.0, c.1)
    assert_true(why_not(model, 4) != "", msg=c.0)
    one_surface(model, "A", 1, 400.0)
    one_surface(model, "B", 1, 400.0)
  }
}

///|
/// `surface_chamfer_bevels_every_seam_in_every_trim_mode`.
test "both corners of a lens are bevelled in every trim mode" {
  let lens = (trim : String) => {
    @build.Model::open(
      design([
        drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [], arcs=[(0, 0, 5, 0, -5, 0)]),
        run_out(2, "A", 1, ["a1"], "16", both_ways=true),
        drawn_on(3, "0,0,0", "1,0,0", "0,1,0", [], arcs=[(0, 6, -5, 6, 5, 6)]),
        run_out(4, "B", 3, ["a1"], "16", both_ways=true),
        seam_bevel(
          5,
          ("A", "0,5,0"),
          ("B", "0,1,0"),
          "\"distance\":\"0.5\",\"trim\":\"\{trim}\"",
        ),
      ]),
    )
  }
  let h = 0.4 * 0.9975.sqrt() - 0.015
  let bevel = 16.0 * 2.0 * h
  let cap = 16.0 * 5.0 * (@values.TAU / 2.0 - 2.0 * 0.7435428224048236)
  let model = lens("none")
  made(model, 4)
  let names = body_names(model).filter(n => n != "A" && n != "B")
  assert_eq(names.length(), 2)
  for name in names {
    one_surface(model, name, 1, bevel)
  }
  let model = lens("both")
  made(model, 4)
  one_surface(model, "A", 4, 2.0 * cap + 2.0 * bevel)
  assert_eq(body_names(model), ["A"])
  let model = lens("first")
  made(model, 4)
  one_surface(model, "A", 3, cap + 2.0 * bevel)
  assert_eq(body_names(model), ["A", "B"])
}

///|
/// Both walls stand upright, so neither faces up more: the original then goes by the order its
/// sewn body has the two faces in, which isn't followed here.
test "two distances between walls that lean alike are not guessed" {
  let walls = (more : String) => {
    @build.Model::open(
      design([
        drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [(-10, 0, 10, 0), (4, -9, 4, 9)]),
        run_out(2, "A", 1, ["l1"], "10"),
        run_out(3, "B", 1, ["l2"], "10"),
        seam_bevel(4, ("A", "-6,0,5"), ("B", "4,6,5"), more),
      ]),
    )
  }
  let model = walls("\"distance\":\"2\",\"distance2\":\"1\"")
  let why = why_not(model, 3)
  assert_true(why.contains("two distances along surfaces"), msg=why)
  // alike both ways, the order says nothing
  for more in ["\"distance\":\"2\"", "\"distance\":\"2\",\"distance2\":\"2\""] {
    let model = walls(more)
    made(model, 3)
    one_surface(model, "A", 3, 120.0 + 70.0 + 20.0 * 2.0.sqrt())
  }
}

///|
/// Beside an edge that leaves the seam at a slant the bevel's end is a curve in its plane, not a
/// line between the two feet: the areas are what the released app (0.70.0) reports.
test "a bevel's end beside a slanted edge curves" {
  let square = [(0.0, -10.0), (20.0, -10.0), (20.0, 12.0), (0.0, 12.0)]
  let slant = [(5.0, -10.0), (20.0, -10.0), (20.0, 12.0), (-6.0, 12.0)]
  let sheet = (
    id : Int32,
    name : String,
    y : String,
    p : Array[(Double, Double)],
  ) => {
    [
      drawn_on(id, "0,0,0", "1,0,0", y, [
        (p[0].0, p[0].1, p[1].0, p[1].1),
        (p[1].0, p[1].1, p[2].0, p[2].1),
        (p[2].0, p[2].1, p[3].0, p[3].1),
        (p[3].0, p[3].1, p[0].0, p[0].1),
      ]),
      "{\"id\":\{id + 1},\"name\":\"Patch\{id + 1}\",\"type\":\"patch\",\"sketch\":\{id},\"profiles\":{\"type\":\"all\"},\"body_names\":[\"\{name}\"]}",
    ]
  }
  let upright = ("0,0,1", "10,0,9")
  let leaning = ("0,-0.5,0.8660254037844386", "10,-4.5,7.794228634059948")
  let steep = (
    "0,0.25881904510252074,0.9659258262890683", "10,2.3293714059226867,8.693332436601615",
  )
  for
    c in [
      (slant, square, upright, "2", "3", 73.0817508527),
      (slant, square, upright, "2", "4", 90.4862174895),
      (slant, slant, upright, "2", "4", 94.3620686505),
      (slant, square, leaning, "2", "4", 107.215922177),
      (square, slant, leaning, "2", "4", 110.113649803),
      (square, slant, steep, "4", "2", 80.4716784894),
    ] {
    let (a, b, (y, at), d, e, want) = c
    let model = @build.Model::open(
      design(
        [
          ..sheet(1, "A", "0,1,0", a),
          ..sheet(3, "B", y, b),
          seam_bevel(
            5,
            ("A", "10,9,0"),
            ("B", at),
            "\"distance\":\"\{d}\",\"distance2\":\"\{e}\",\"trim\":\"none\"",
          ),
        ],
      ),
    )
    made(model, 4)
    let names = body_names(model).filter(n => n != "A" && n != "B")
    let (faces, area) = surface_of(model, names[0])
    assert_eq(faces, 1)
    about(area, want, 1.0e-11)
  }
}

///|
/// The curve a slanted end takes where the tangents beside it meet too near a foot hangs on how
/// long the app's bevel is: from the farther of the seam's end and the two feet. The areas are
/// what the released app (0.70.0) reports; past one of the faces it differs a little, which is
/// said.
test "a bevel's cubic end is the app's" {
  let sheet = (
    id : Int32,
    name : String,
    y : String,
    l : Double,
    r : Double,
    lo : Double,
    hi : Double,
  ) => {
    let at = (s : Double, w : Double, y : Double) => (w + s * y, y)
    let p = [at(l, 0.0, lo), at(r, 12.0, lo), at(r, 12.0, hi), at(l, 0.0, hi)]
    let line = (a : Int32, b : Int32) => (p[a].0, p[a].1, p[b].0, p[b].1)
    [
      drawn_on(id, "0,0,0", "1,0,0", y, [
        line(0, 1),
        line(1, 2),
        line(2, 3),
        line(3, 0),
      ]),
      "{\"id\":\{id + 1},\"name\":\"Patch\{id + 1}\",\"type\":\"patch\",\"sketch\":\{id},\"profiles\":{\"type\":\"all\"},\"body_names\":[\"\{name}\"]}",
    ]
  }
  for
    c in [
      (0.29, 0.39, -0.28, -0.13, "3", 215.969868745, false),
      (0.0, 0.39, -0.28, -0.13, "3", 201.934037191, false),
      (0.5, 0.1, -0.4, -0.3, "3", 237.261122714, false),
      (0.2, 0.6, -0.1, -0.5, "3", 168.882999328, false),
      (0.29, 0.39, -0.28, -0.13, "3.2", 215.220169355, true),
      (0.5, 0.1, -0.4, -0.3, "3.2", 236.423636413, true),
    ] {
    let (a0, a1, b0, b1, d, want, differs) = c
    let at = 6.0 + 7.0 * (b0 + b1) / 2.0
    let model = @build.Model::open(
      design(
        [
          ..sheet(1, "A", "0,1,0", a0, a1, -10.0, 12.0),
          ..sheet(
            3, "B", "0,-0.756310380251,0.654212968936", b0, b1, -9.0, 11.0,
          ),
          seam_bevel(
            5,
            ("A", "\{6.0 - 7.0 * (a0 + a1) / 2.0},-7,0"),
            ("B", "\{at},-5.294172661757,4.579490782552"),
            "\"distance\":\"2.3\",\"distance2\":\"\{d}\",\"flip\":true,\"trim\":\"both\"",
          ),
        ],
      ),
    )
    made(model, 4)
    let (faces, area) = surface_of(model, "A")
    assert_eq(faces, 3)
    about(area, want, if differs { 1.0e-6 } else { 1.0e-11 })
    assert_eq(!body(model, "A").not_final.is_empty(), differs)
  }
}

///|
/// Where an edge beside the seam leans, a bevel's end can run over the bevel's own side. The
/// app's check of the result finds the end's edges off by twice as much and allows 0.005
/// (its answers: 0.0847 for the first, 0.0207 for the second); below that some are refused for
/// other reasons, so the body says it.
test "a bevel's end that runs over its own side is refused" {
  let sheet = (
    id : Int32,
    name : String,
    y : String,
    p : Array[(Double, Double)],
  ) => {
    let line = (a : Int32, b : Int32) => (p[a].0, p[a].1, p[b].0, p[b].1)
    [
      drawn_on(id, "0,0,0", "1,0,0", y, [
        line(0, 1),
        line(1, 2),
        line(2, 3),
        line(3, 0),
      ]),
      "{\"id\":\{id + 1},\"name\":\"Patch\{id + 1}\",\"type\":\"patch\",\"sketch\":\{id},\"profiles\":{\"type\":\"all\"},\"body_names\":[\"\{name}\"]}",
    ]
  }
  let two = (
    a : Array[(Double, Double)],
    b : Array[(Double, Double)],
    at_a : String,
    at_b : String,
    d : (String, String),
  ) => {
    @build.Model::open(
      design(
        [
          ..sheet(1, "A", "0,1,0", a),
          ..sheet(3, "B", "0,-0.756310380251,0.654212968936", b),
          seam_bevel(
            5,
            ("A", "\{at_a},-7,0"),
            ("B", "\{at_b},-5.294172661757,4.579490782552"),
            "\"distance\":\"\{d.0}\",\"distance2\":\"\{d.1}\",\"flip\":true,\"trim\":\"both\"",
          ),
        ],
      ),
    )
  }
  for
    model in [
      two(
        [(0.0, -10.0), (20.42, -10.0), (17.12, 12.0), (0.0, 12.0)],
        [(2.16, -9.0), (23.6, -9.0), (13.2, 11.0), (-2.64, 11.0)],
        "9.985",
        "6.8",
        ("2.82", "4.24"),
      ),
      two(
        [(-2.3, -10.0), (8.77, -10.0), (12.73, 12.0), (2.76, 12.0)],
        [(6.21, -9.0), (12.55, -9.0), (8.15, 11.0), (-7.59, 11.0)],
        "3.85",
        "2.1",
        ("1.34", "0.91"),
      ),
    ] {
    assert_true(why_not(model, 4).contains("run over its own side"))
    assert_eq(body_names(model), ["A", "B"])
  }
  // a cubic, over by a five hundredth of a millimetre at most: built by the app as here
  let model = two(
    [(0.0, -10.0), (13.49, -10.0), (21.19, 12.0), (0.0, 12.0)],
    [(3.42, -9.0), (13.57, -9.0), (21.17, 11.0), (-4.18, 11.0)],
    "7.27",
    "8.495",
    ("2.81", "3.97"),
  )
  made(model, 4)
  let (faces, area) = surface_of(model, "A")
  assert_eq(faces, 3)
  about(area, 313.941992379, 1.0e-6)
  assert_true(body(model, "A").not_final.any(s => s.contains("may refuse")))
}
