// Trimmed frame members. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by their names and
// with their numbers; members on lines in space are members between two points here.

///|
/// One member for each pair of points, all of one frame.
fn members_between(
  id : Int32,
  name : String,
  lines : Array[(@values.Vec3, @values.Vec3)],
  profile~ : String = "{\"kind\":\"bar\",\"width\":45,\"height\":45}",
  more~ : String = "",
) -> String {
  let at = (p : @values.Vec3) => {
    "{\"type\":\"point\",\"p\":[\{p.x},\{p.y},\{p.z}]}"
  }
  let pairs = lines.mapi((k, l) => {
    "{\"id\":\"pair\{k + 1}\",\"a\":\{at(l.0)},\"b\":\{at(l.1)}}"
  })
  "{\"id\":\{id},\"name\":\"\{name} member\",\"type\":\"frame_member\",\"suppressed\":false,\"profile\":{\"source\":\"library\",\"profile\":\{profile}},\"section_face_order\":true,\"body_name\":\"\{name}\",\"pairs\":[\{pairs.join(",")}],\"next_pair\":\{lines.length() + 1}\{more}}"
}

///|
fn member_ref(feature : Int32, pair : Int32) -> String {
  "{\"feature\":\{feature},\"line\":\"pair\{pair}\"}"
}

///|
fn trim_to(
  id : Int32,
  members : Array[String],
  to : Array[String],
  more~ : String = "",
) -> String {
  "{\"id\":\{id},\"name\":\"Trim\{id}\",\"type\":\"frame_trim\",\"suppressed\":false,\"members\":[\{members.join(",")}],\"to\":[\{to.join(",")}]\{more}}"
}

///|
fn to_member(feature : Int32, pair : Int32, side? : String) -> String {
  let side = match side {
    Some(side) => ",\"side\":\"\{side}\""
    None => ""
  }
  "{\"type\":\"member\",\"member\":\{member_ref(feature, pair)}\{side}}"
}

///|
/// The plane through a point with a normal of any length.
fn to_flat(at : @values.Vec3, n : @values.Vec3) -> String {
  let plane = plane_from_normal(at, n.normalized().unwrap()).unwrap()
  let v = (p : @values.Vec3) => "[\{p.x},\{p.y},\{p.z}]"
  "{\"type\":\"plane\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":\{v(plane.origin)},\"x_dir\":\{v(plane.x)},\"y_dir\":\{v(plane.y)}}}}"
}

///|
fn trim_model(features : Array[String]) -> Model raise {
  Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":99,\"params\":[],\"features\":[\{features.join(",")}]}",
    ),
  )
}

///|
fn all_made(model : Model) -> Unit raise {
  for f in model.features() {
    match f.outcome {
      Failed(why) | NotCovered(why) => fail(why)
      _ => ()
    }
  }
}

///|
/// Every body's volume together, and the box round them all.
fn trimmed_total(features : Array[String]) -> (Int32, Double, Box) raise {
  let model = trim_model(features)
  all_made(model)
  let mut volume = 0.0
  let mut lo = @values.vec3(1.0e9, 1.0e9, 1.0e9)
  let mut hi = -lo
  for b in model.own_bodies() {
    let (v, box) = fit_measure(b.shape)
    volume += v
    lo = @values.vec3(
      fmin(lo.x, box.lo.x),
      fmin(lo.y, box.lo.y),
      fmin(lo.z, box.lo.z),
    )
    hi = @values.vec3(
      fmax(hi.x, box.hi.x),
      fmax(hi.y, box.hi.y),
      fmax(hi.z, box.hi.z),
    )
  }
  (model.own_bodies().length(), volume, { lo, hi, })
}

///|
fn trims_to(
  features : Array[String],
  count : Int32,
  volume : Double,
  lo : (Double, Double, Double),
  hi : (Double, Double, Double),
) -> Unit raise {
  let (n, v, box) = trimmed_total(features)
  assert_eq(n, count)
  fit_same(v, volume)
  if !(close3(box.lo, lo.0, lo.1, lo.2) && close3(box.hi, hi.0, hi.1, hi.2)) {
    fail(
      "from \{box.lo.x} \{box.lo.y} \{box.lo.z} to \{box.hi.x} \{box.hi.y} \{box.hi.z}",
    )
  }
}

///|
fn trim_refuses(features : Array[String], why : String) -> Unit raise {
  let model = trim_model(features)
  match model.features().last().unwrap().outcome {
    Failed(said) => if !said.contains(why) { fail(said) }
    NotCovered(what) => fail("not covered: \{what}")
    _ => fail("not refused with \{why}")
  }
}

///|
fn body_named(model : Model, name : String) -> Body raise {
  guard model.own_bodies().search_by(b => b.name == name) is Some(i) else {
    fail("no \{name}")
  }
  model.own_bodies()[i]
}

///|
fn p3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
let bar10 : String = "{\"kind\":\"bar\",\"width\":10,\"height\":10}"

///|
/// The tower of tests/oracle/96-frame-tower: 18 bars, 26 608 500 mm³, by its `expected.json`.
test "the_tower_of_butted_members" {
  let (c, f) = (22.5, 577.5)
  let uprights = []
  for at in [(c, c), (f, c), (f, f), (c, f)] {
    uprights.push((p3(at.0, at.1, 0.0), p3(at.0, at.1, 1500.0)))
  }
  let rails = []
  for z in [22.5, 722.5, 1477.5] {
    rails.push((p3(c, c, z), p3(f, c, z)))
    rails.push((p3(c, f, z), p3(f, f, z)))
    rails.push((p3(c, c, z), p3(c, f, z)))
    rails.push((p3(f, c, z), p3(f, f, z)))
  }
  let cross = [
    (p3(200.0, c, 722.5), p3(200.0, f, 722.5)),
    (p3(400.0, c, 722.5), p3(400.0, f, 722.5)),
  ]
  trims_to(
    [
      members_between(1, "Upright", uprights),
      members_between(2, "Rail", rails),
      members_between(3, "Cross", cross),
      trim_to(
        4,
        Array::makei(12, k => member_ref(2, k + 1)),
        [
          for k in 1..<=4 => to_member(1, k)
        ],
      ),
      trim_to(5, [member_ref(3, 1), member_ref(3, 2)], [
        to_member(2, 5),
        to_member(2, 6),
      ]),
    ],
    18,
    26608500.0,
    (0.0, 0.0, 0.0),
    (600.0, 600.0, 1500.0),
  )
}

///|
test "trims_put_member_ends_where_the_hand_derived_answer_says" {
  let bar = (length : Double, profile : String) => {
    members_between(
      1,
      "Bar",
      [(p3(0.0, 0.0, 0.0), p3(length, 0.0, 0.0))],
      profile~,
    )
  }
  let bar45 = "{\"kind\":\"bar\",\"width\":45,\"height\":45}"
  let m = [member_ref(1, 1)]
  let start = ",\"end\":\"start\""
  let end = ",\"end\":\"end\""
  let sloped = to_flat(p3(0.0, 0.0, 0.0), p3(1.0, 1.0, 0.0))
  let parallel = to_flat(p3(30.0, 0.0, 0.0), p3(1.0, 1.0, 0.0))
  // x + y = 0 and x − y = 30 cross inside the section
  trim_refuses(
    [
      bar(30.0, bar45),
      trim_to(2, m, [sloped], more=start),
      trim_to(3, m, [parallel], more=end),
      trim_to(4, m, [to_flat(p3(30.0, 0.0, 0.0), p3(1.0, -1.0, 0.0))], more=end),
    ],
    "ends cross",
  )
  trims_to(
    [
      bar(30.0, bar45),
      trim_to(2, m, [sloped], more=start),
      trim_to(3, m, [parallel], more=end),
    ],
    1,
    60750.0,
    (-22.5, -22.5, -22.5),
    (52.5, 22.5, 22.5),
  )
  let slanted = trim_to(2, m, [to_flat(p3(150.0, 0.0, 0.0), p3(1.0, 0.0, 1.0))])
  trims_to(
    [bar(100.0, bar10), slanted],
    1,
    15000.0,
    (0.0, -5.0, -5.0),
    (155.0, 5.0, 5.0),
  )
  trims_to(
    [
      bar(100.0, bar10),
      slanted,
      trim_to(
        3,
        m,
        [to_flat(p3(-20.0, 0.0, 0.0), p3(1.0, 0.0, 0.0))],
        more=start,
      ),
    ],
    1,
    17000.0,
    (-20.0, -5.0, -5.0),
    (155.0, 5.0, 5.0),
  )
  trims_to(
    [
      bar(100.0, bar10),
      trim_to(
        2,
        m,
        [to_flat(p3(150.0, 0.0, 0.0), p3(1.0, 0.0, 0.0))],
        more=",\"gap\":\"2 mm\"",
      ),
    ],
    1,
    14800.0,
    (0.0, -5.0, -5.0),
    (148.0, 5.0, 5.0),
  )
}

///|
/// A post along Y at x = 0 and a rail along X from x = 100.
fn post_and_rail() -> Array[String] {
  [
    members_between(1, "Post", [(p3(0.0, -100.0, 0.0), p3(0.0, 100.0, 0.0))]),
    members_between(2, "Bar", [(p3(100.0, 0.0, 0.0), p3(300.0, 0.0, 0.0))]),
  ]
}

///|
test "a_side_given_must_face_the_member" {
  for side in [None, Some("left")] {
    trims_to(
      [
        ..post_and_rail(),
        trim_to(3, [member_ref(2, 1)], [to_member(1, 1, side?)]),
      ],
      2,
      966937.5,
      (-22.5, -100.0, -22.5),
      (300.0, 100.0, 22.5),
    )
  }
  for side in ["right", "top"] {
    trim_refuses(
      [
        ..post_and_rail(),
        trim_to(3, [member_ref(2, 1)], [to_member(1, 1, side~)]),
      ],
      "faces away",
    )
  }
}

///|
test "bad_trims_are_refused_with_the_reason" {
  let rail = member_ref(2, 1)
  let post = to_member(1, 1)
  let beside = to_flat(p3(0.0, 50.0, 0.0), p3(0.0, 1.0, 0.0))
  for
    case in [
      (trim_to(3, [], [post]), "a trim takes 1…1000 members"),
      (trim_to(3, [rail], []), "a trim takes 1…256 targets"),
      (
        trim_to(3, [rail, rail], [post]),
        "member `pair1` of Bar member is listed twice",
      ),
      (
        trim_to(3, [rail], [post], more=",\"gap\":\"-1 mm\""),
        "the gap must be 0…1000 mm",
      ),
      (
        trim_to(3, [member_ref(2, 7)], [post]),
        "member on line `pair7` of `Bar member`",
      ),
      (
        trim_to(3, [member_ref(3, 1)], [post]),
        "`Trim3` is not a frame member feature",
      ),
      (
        trim_to(3, [rail], [to_member(2, 1)]),
        "`Bar` can't be trimmed to itself",
      ),
      (trim_to(3, [rail], [beside]), "`Bar` meets none of the targets"),
      (
        trim_to(3, [rail], [
          post, "{\"type\":\"plane\",\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"}}",
        ]),
        "targets 1 and 2 both trim the start of `Bar` (trim them in separate features)",
      ),
      (
        trim_to(3, [rail], ["{\"type\":\"body\",\"body\":\"Nope\"}"]),
        "body `Nope`",
      ),
      (
        trim_to(3, [rail], ["{\"type\":\"body\",\"body\":\"Bar\"}"]),
        "can't be trimmed to itself",
      ),
    ] {
    trim_refuses([..post_and_rail(), case.0], case.1)
  }
  // A member a later feature changed is not rebuilt, nor trimmed to.
  let move_ = body => {
    "{\"id\":3,\"name\":\"Move1\",\"type\":\"move\",\"suppressed\":false,\"bodies\":[\"\{body}\"],\"translate\":[\"0\",\"0\",\"5 mm\"],\"axis\":[0,0,1],\"angle\":\"0 deg\",\"pivot\":[0,0,0]}"
  }
  for body in ["Bar", "Post"] {
    trim_refuses(
      [..post_and_rail(), move_(body), trim_to(4, [rail], [post])],
      "`\{body}` was changed after it was made: trim it before the features that change it",
    )
  }
}

///|
/// A round post of radius 50 on Z at x = 300, a pin off to the side and a plate across the bar's way.
fn trim_obstacles() -> Array[String] {
  [
    members_between(1, "Bar", [(p3(0.0, 0.0, 0.0), p3(100.0, 0.0, 0.0))]),
    "{\"id\":2,\"name\":\"Cylinder1\",\"type\":\"cylinder\",\"suppressed\":false,\"operation\":\"new_body\",\"base\":[300,0,-100],\"axis\":[0,0,1],\"radius\":\"50\",\"height\":\"200\",\"body_names\":[\"Post\"]}",
    "{\"id\":3,\"name\":\"Cylinder2\",\"type\":\"cylinder\",\"suppressed\":false,\"operation\":\"new_body\",\"base\":[300,200,-100],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"200\",\"body_names\":[\"Pin\"]}",
    "{\"id\":4,\"name\":\"Box1\",\"type\":\"box\",\"suppressed\":false,\"operation\":\"new_body\",\"corner\":[200,-100,-50],\"length\":\"10\",\"width\":\"200\",\"height\":\"100\",\"body_names\":[\"Plate\"]}",
  ]
}

///|
fn trimmed_bar(to : String, more~ : String = "") -> (Double, Box) raise {
  let model = trim_model(
    [..trim_obstacles(), trim_to(5, [member_ref(1, 1)], [to], more~)],
  )
  all_made(model)
  fit_measure(body_named(model, "Bar").shape)
}

///|
test "a_member_extends_square_to_a_point_and_through_a_line" {
  let point = "{\"type\":\"point\",\"point\":{\"type\":\"point\",\"p\":[150,30,10]}}"
  let (volume, box) = trimmed_bar(point)
  fit_same(volume, 2025.0 * 150.0)
  assert_true(close3(box.hi, 150.0, 22.5, 22.5))
  let (volume, _) = trimmed_bar(point, more=",\"gap\":\"5 mm\"")
  fit_same(volume, 2025.0 * 145.0)
  // Lines across the bar at x = 150 and at 45° through (200, 0): x − y = 200 is the plane nearest square.
  let line = (ax : Double, bx : Double) => {
    let sketch = "{\"id\":2,\"name\":\"Stops\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":3,\"c\":9,\"l\":9,\"a\":9},\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false}],\"points\":[{\"id\":\"p0\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[\{ax},-50],\"fixed\":false},{\"id\":\"p2\",\"pos\":[\{bx},50],\"fixed\":false}]}}"
    trimmed_total([
      members_between(1, "Bar", [(p3(0.0, 0.0, 0.0), p3(100.0, 0.0, 0.0))]),
      sketch,
      trim_to(3, [member_ref(1, 1)], [
        "{\"type\":\"line\",\"line\":{\"type\":\"sketch_curve\",\"sketch\":2,\"curve\":\"l1\"}}",
      ]),
    ])
  }
  let square = line(150.0, 150.0)
  fit_same(square.1, 2025.0 * 150.0)
  assert_true((square.2.hi.x - 150.0).abs() < 1.0e-6)
  let slanted = line(150.0, 250.0)
  fit_same(slanted.1, 2025.0 * 200.0)
  assert_true((slanted.2.hi.x - 222.5).abs() < 1.0e-6)
  trim_refuses(
    [
      members_between(1, "Bar", [(p3(0.0, 0.0, 0.0), p3(100.0, 0.0, 0.0))]),
      trim_to(2, [member_ref(1, 1)], [
        "{\"type\":\"line\",\"line\":{\"type\":\"world\",\"axis\":\"X\"}}",
      ]),
    ],
    "the line runs along `Bar`, so it gives no end: pick a line across it",
  )
}

///|
test "a_member_is_coped_to_a_body_and_reads_as_changed" {
  let plate = "{\"type\":\"body\",\"body\":\"Plate\"}"
  let (volume, box) = trimmed_bar(plate)
  fit_same(volume, 2025.0 * 200.0)
  assert_true(close3(box.hi, 200.0, 22.5, 22.5))
  let (volume, _) = trimmed_bar(plate, more=",\"gap\":\"2 mm\"")
  fit_same(volume, 2025.0 * 198.0)
  // The post's round side, as a body: ∫ (300 − √(r² − y²)) dy over the bar's width, by its height.
  for gap in [0.0, 2.0] {
    let r = 50.0 + gap
    let arc = (y : Double) => {
      (y * (r * r - y * y).sqrt() + r * r * @det.asin(y / r)) / 2.0
    }
    let (volume, box) = trimmed_bar(
      "{\"type\":\"body\",\"body\":\"Post\"}",
      more=",\"gap\":\"\{gap} mm\"",
    )
    fit_same(volume, 45.0 * (300.0 * 45.0 - 2.0 * arc(22.5)))
    let far = 300.0 - (r * r - 22.5 * 22.5).sqrt()
    assert_true((box.hi.x - far).abs() < 1.0e-6)
  }
  let coped = trim_to(5, [member_ref(1, 1)], [plate])
  trim_refuses(
    [
      ..trim_obstacles(),
      coped,
      trim_to(6, [member_ref(1, 1)], [
        to_flat(p3(-50.0, 0.0, 0.0), p3(1.0, 0.0, 0.0)),
      ]),
    ],
    "changed after it was made",
  )
  trim_refuses(
    [
      ..trim_obstacles(),
      trim_to(5, [member_ref(1, 1)], ["{\"type\":\"body\",\"body\":\"Pin\"}"]),
    ],
    "`Pin` doesn't cut across `Bar`: it must reach across the member's whole section",
  )
}

///|
/// The members of an L along (0, 0), (300, 0), (300, 300), and after a trim of the first.
fn trimmed_corner(
  corner : String,
  trims : Array[String],
) -> Array[(Double, Box)] raise {
  let more = ",\"corner\":\"\{corner}\"}" + trims.map(t => "," + t).join("")
  // the frame's own closing brace is moved past the trims
  let bytes = frame_design(
    frame_path([(0.0, 0.0), (300.0, 0.0), (300.0, 300.0)]),
    frame_tube,
    more[:more.length() - 1].to_owned(),
  )
  let model = Model::open(bytes)
  all_made(model)
  model.own_bodies().map(b => fit_measure(b.shape))
}

///|
test "trimming_a_jointed_member_keeps_or_replaces_its_corner_cut" {
  let of_line = line => "{\"feature\":2,\"line\":\"\{line}\"}"
  let at = (x : Double) => to_flat(p3(x, 0.0, 0.0), p3(1.0, 0.0, 0.0))
  for corner in ["auto", "mitre", "butt"] {
    let plain = trimmed_corner(corner, [])
    let free = trimmed_corner(corner, [
      trim_to(3, [of_line("l1")], [at(100.0)], more=",\"end\":\"start\""),
    ])
    fit_same(free[0].0, plain[0].0 - frame_tube_area() * 100.0)
    let was = plain[0].1
    assert_true(close3(free[0].1.lo, 100.0, was.lo.y, was.lo.z))
    assert_true(close3(free[0].1.hi, was.hi.x, was.hi.y, was.hi.z))
    fit_same(free[1].0, plain[1].0)
    let cut = trimmed_corner(corner, [
      trim_to(3, [of_line("l1")], [at(200.0)], more=",\"end\":\"end\""),
    ])
    fit_same(cut[0].0, frame_tube_area() * 200.0)
    assert_true(close3(cut[0].1.lo, 0.0, -20.0, -20.0))
    assert_true(close3(cut[0].1.hi, 200.0, 20.0, 20.0))
    // run out past the free end it keeps its cut too: 40 mm more
    let out = trimmed_corner(corner, [
      trim_to(3, [of_line("l1")], [at(-40.0)], more=",\"end\":\"start\""),
    ])
    fit_same(out[0].0, plain[0].0 + frame_tube_area() * 40.0)
  }
}

///|
/// The free end trimmed to x + y = −10 is cut and extended to it: 10 mm of the section more.
test "a_jointed_members_end_trimmed_to_a_slanted_plane_is_cut_and_extended_to_it" {
  let plain = trimmed_corner("mitre", [])[0]
  let made = trimmed_corner("mitre", [
      trim_to(3, ["{\"feature\":2,\"line\":\"l1\"}"], [
        to_flat(p3(-10.0, 0.0, 0.0), p3(1.0, 1.0, 0.0)),
      ]),
    ])[0]
  fit_same(made.0, plain.0 + 10.0 * frame_tube_area())
  assert_true((made.1.lo.x + 30.0).abs() < 1.0e-6)
}

///|
test "a_trimmed_member_keeps_its_face_names" {
  let bar = members_between(1, "Bar", [(p3(0.0, 0.0, 0.0), p3(100.0, 0.0, 0.0))])
  let names = (features : Array[String]) => {
    let model = trim_model(features)
    all_made(model)
    let names = body_named(model, "Bar").shape.faces.map(n => n.name)
    names.sort()
    names
  }
  let before = names([bar])
  assert_eq(before.length(), 6)
  for n in [p3(1.0, 0.0, 0.0), p3(1.0, 0.0, 1.0)] {
    assert_eq(
      names([
        bar,
        trim_to(2, [member_ref(1, 1)], [to_flat(p3(80.0, 0.0, 0.0), n)]),
      ]),
      before,
    )
  }
}
