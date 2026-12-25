// Contact in joint drives: the cases and the numbers of the original's `contact_sweep_tests.rs`.

///|
/// A step that makes a box between two corners.
fn block(
  lo : (Double, Double, Double),
  hi : (Double, Double, Double),
  how~ : String = "new_body",
) -> String {
  "\"type\":\"box\",\"corner\":[\{lo.0},\{lo.1},\{lo.2}],\"length\":\"\{hi.0 - lo.0}\",\"width\":\"\{hi.1 - lo.1}\",\"height\":\"\{hi.2 - lo.2}\",\"operation\":\"\{how}\""
}

///|
fn post(
  base : (Double, Double, Double),
  radius : Double,
  height : Double,
  how~ : String = "new_body",
) -> String {
  "\"type\":\"cylinder\",\"base\":[\{base.0},\{base.1},\{base.2}],\"axis\":[0,0,1],\"radius\":\"\{radius}\",\"height\":\"\{height}\",\"operation\":\"\{how}\""
}

///|
fn ball(centre : (Double, Double, Double), radius : Double) -> String {
  "\"type\":\"sphere\",\"center\":[\{centre.0},\{centre.1},\{centre.2}],\"radius\":\"\{radius}\",\"operation\":\"new_body\""
}

///|
/// Where a part stands that wasn't moved.
let still : String = "[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]"

///|
/// The parts A, which is grounded, and B, with a joint between them along or about `z` through the
/// origin, and both in a contact set.
fn jointed(
  kind : String,
  z : (Double, Double, Double),
  a : Array[String],
  b : Array[String],
  at_a~ : String = still,
  at_b~ : String = still,
) -> @build.Model raise {
  let steps = []
  for part, made in [a, b] {
    let name = ["A", "B"][part]
    let mut bodies = 0
    for step in made {
      let id = steps.length() + 10
      let own = if step.contains("new_body") {
        bodies += 1
        ",\"body_names\":[\"\{name}\{bodies}\"]"
      } else if step.contains("\"operation\"") {
        ",\"targets\":[\"\{name}\{bodies}\"]"
      } else {
        ""
      }
      steps.push(
        "{\"id\":\{id},\"name\":\"S\{id}\",\"component\":\{part + 1},\{step}\{own}}",
      )
    }
  }
  let x = if z.0 == 0.0 && z.1 == 0.0 { "[1,0,0]" } else { "[0,0,1]" }
  let snap = "\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":[\{z.0},\{z.1},\{z.2}],\"x\":\{x}}"
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"components\":[{\"id\":1,\"name\":\"A\",\"parent\":0},{\"id\":2,\"name\":\"B\",\"parent\":0}],\"occurrences\":[{\"id\":20,\"component\":1,\"parent\":0,\"name\":\"A:1\",\"grounded\":true,\"transform\":[\{at_a}]},{\"id\":21,\"component\":2,\"parent\":0,\"name\":\"B:1\",\"transform\":[\{at_b}]}],\"assembly\":{\"joints\":[{\"id\":50,\"name\":\"Joint\",\"kind\":\"\{kind}\",\"a\":{\"occurrence\":0,\{snap}},\"b\":{\"occurrence\":21,\{snap}},\"values\":[0],\"flip\":true}],\"contact_sets\":[{\"id\":51,\"name\":\"Contact Set1\",\"occurrences\":[20,21]}],\"contact_enabled\":true},\"features\":[\{steps.join(",")}]}",
    ),
  )
}

///|
/// Drives the joint: where it ends, and whether contact stopped it.
fn drive(model : @build.Model, to : String) -> (Double, Bool) raise {
  let moved = model.drive_joint(50, Index(0, to))
  (model.joints().joints[0].values[0], moved.stopped_by_contact is Some(_))
}

///|
/// It ends between the two, stopped by contact, and again when driven on from there.
fn stops(
  model : @build.Model,
  to : String,
  least : Double,
  most : Double,
) -> Unit raise {
  for _ in 0..<2 {
    let (value, stopped) = drive(model, to)
    assert_true(
      stopped && value >= least && value < most,
      msg="\{to}: \{stopped} \{value}, not in \{least}…\{most}",
    )
  }
}

///|
fn free(model : @build.Model, to : String, value : Double) -> Unit raise {
  let (at, stopped) = drive(model, to)
  assert_true(!stopped && (at - value).abs() < 1.0e-9, msg="\{to}: \{at}")
}

///|
/// Sliding along x: B from 10 mm off, the wall of A in its way.
fn rail_in_contact() -> @build.Model raise {
  jointed("slider", (1, 0, 0), [block((0, 0, 0), (10, 10, 10))], [
    block((20, 0, 0), (30, 10, 10)),
  ])
}

///|
test "a slider can't go through a part to a clear place behind it" {
  let model = rail_in_contact()
  stops(model, "-40", -10.0, -10.0 + 2.0e-3)
  free(model, "0", 0)
  @motion.use_contacts(model, Off)
  free(model, "-100000", -100000)
  // Parts in each other at the start may be driven out.
  free(model, "-15", -15)
  @motion.use_contacts(model, Sets)
  debug_inspect(
    model.contacts(),
    content=(
      #|[("A:1", "B:1")]
    ),
  )
  free(model, "0", 0)
  debug_inspect(model.contacts(), content="[]")
  // A suppressed set stops nothing, all parts do.
  ignore(
    @motion.save_contacts(model, asked("{\"set\":51,\"suppressed\":true}")),
  )
  free(model, "-40", -40)
  free(model, "0", 0)
  @motion.use_contacts(model, All)
  stops(model, "-40", -10.0, -10.0 + 2.0e-3)
}

///|
test "a flat arm stops on a round post, and turns on the plate it lies on" {
  let (pi, out) = (3.141592653589793, 9800.0.sqrt())
  // The arm's side is 12 from its middle, the post's radius 10.
  let want = pi / 4.0 - @math.asin(22.0 / out)
  let lever = (out * out - 22.0 * 22.0).sqrt()
  assert_true((want * 180.0 / pi - 32.159745).abs() < 1.0e-6)
  let arm = (z : Double) => {
    [
      block((0, -12, z), (120, 12, z + 10.0)),
      post((120, 0, z), 12, 10, how="join"),
    ]
  }
  let model = jointed(
    "revolute",
    (0, 0, 1),
    [post((70, 70, 0), 10, 10)],
    arm(0),
  )
  for start in ["0", "-70", "31.7"] {
    assert_false(drive(model, start).1)
    stops(model, "80", want - 1.0e-3 / lever, want)
  }
  for off in [0.0, 1.0e-9, -1.0e-9] {
    let plate = [
      block((-150, -150, -10), (150, 150, 0)),
      post((70, 70, 0), 10, 20, how="join"),
    ]
    let model = jointed("revolute", (0, 0, 1), plate, arm(off))
    free(model, "-90", -pi / 2.0)
    stops(model, "80", want - 1.0e-3 / lever, want)
  }
}

///|
test "a block on a plate can't be pressed into it" {
  for off in [0.0, 1.0e-9, -1.0e-9, 1.0e-7, -1.0e-7] {
    let model = jointed(
      "slider",
      (0, 0, 1),
      [block((0, 0, 0), (100, 100, 10))],
      [block((40, 40, 10.0 + off), (60, 60, 20.0 + off))],
    )
    stops(model, "-5", -1.0000001e-6, 1.0000001e-6)
    free(model, "5", 5)
    stops(model, "-5", -1.0e-6, 1.0e-3)
  }
}

///|
test "a stepped plug stops on its flange" {
  let model = jointed(
    "slider",
    (0, 0, 1),
    [
      block((0, 0, 0), (40, 40, 20)),
      block((10, 10, 12), (30, 30, 20), how="cut"),
    ],
    [
      block((10.5, 10.5, 25), (29.5, 29.5, 31)),
      block((5, 5, 31), (35, 35, 36), how="join"),
    ],
  )
  stops(model, "-30", -11.0, -11.0 + 1.0e-3)
}

///|
test "round parts, rounded ones and turned ones stop on their solids" {
  let wall = block((0, -25, -25), (10, 25, 25))
  let cube = block((15, -5, -5), (25, 5, 5))
  let slide = b => jointed("slider", (1, 0, 0), [wall], b)
  stops(slide([ball((20, 0, 0), 5)]), "-30", -5.0 - 1.0e-6, -4.9)
  let round = "\"type\":\"fillet\",\"edges\":[[15,-5,0]],\"body\":\"B1\",\"radius\":\"2\""
  stops(slide([cube, round]), "-30", -5.0 - 1.0e-6, -4.9)
  let chamfer = "\"type\":\"chamfer\",\"edges\":[[15,-5,0],[15,0,5]],\"body\":\"B1\",\"distance\":\"2\""
  stops(slide([cube, chamfer]), "-30", -5.0 - 1.0e-6, -5.0 + 0.0173206)
  // A cube turned by 30° about (1, 1, 1) through its middle.
  let turn = 3.141592653589793 / 6.0
  let (c, d) = (@math.cos(turn), (1.0 - @math.cos(turn)) / 3.0)
  let e = @math.sin(turn) / 3.0.sqrt()
  let reach = 5.0 * ((c + d).abs() + (d - e).abs() + (d + e).abs())
  let want = -(10.0 - reach)
  stops(
    jointed("slider", (1, 0, 0), [wall], [
      cube, "\"type\":\"move\",\"bodies\":[\"B1\"],\"translate\":[\"0\",\"0\",\"0\"],\"rotate_axis\":[1,1,1],\"origin\":[20,0,0],\"angle\":\"30 deg\"",
    ]),
    "-30",
    want - 1.0e-6,
    want + 2.0e-6,
  )
}

///|
test "of a flat and a round body the first to meet stops the drive" {
  for
    one in [
      (17.0, -5.0, 0.1),
      (13.0, -3.0, 1.0e-3),
      (15.5, -5.0, 0.1),
      (14.5, -4.5, 1.0e-3),
    ] {
    let (front, want, tol) = one
    let model = jointed(
      "slider",
      (1, 0, 0),
      [block((0, -10, -10), (10, 40, 10))],
      [block((front, -5, -5), (front + 6.0, 5, 5)), ball((20, 25, 0), 5)],
    )
    let (value, stopped) = drive(model, "-30")
    assert_true(
      stopped && value > want - 2.0e-5 && value < want + tol,
      msg="\{front}: \{value}",
    )
  }
}

///|
test "a lug stops at a rib it would be past between two samples" {
  for one in [(0.4, 0.5), (0.2, 0.2), (1.0, 0.05), (0.02, 0.03)] {
    let (gap, thick) = one
    let hole = x => post((x, 5, 0), 1, 30, how="cut")
    let rib = -10.0 + gap
    let model = jointed(
      "slider",
      (1, 0, 0),
      [
        block((1.7, 0, 0), (20, 10, 20)),
        block((-20, 0, 20), (20, 10, 30), how="join"),
        block((rib, 0, 11), (rib + thick, 10, 20), how="join"),
        hole(15),
      ],
      [
        block((-20, 0, 0), (0, 10, 10)),
        block((-10.0 - thick, 0, 10), (-10, 10, 19), how="join"),
        hole(-15),
      ],
    )
    let (value, stopped) = drive(model, "10")
    let bands = (gap - value) / (2600.0.sqrt() * 1.0e-6)
    assert_true(
      stopped && bands > 1.4 && bands < 2.1,
      msg="\{gap}: \{value}, \{bands}",
    )
  }
}

///|
test "a study stops where parts touch, played and exported" {
  let model = rail_in_contact()
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Crossing\",\"steps\":100,\"keys\":[{\"joint\":50,\"points\":[[0,0],[100,-40]]}]}",
      ),
    ),
  )
  let played = @motion.play(model, Json::string("Crossing"), 100)
  assert_true(played.stopped_by_contact is Some(("B:1", "A:1", _)))
  assert_true((model.joints().joints[0].values[0] + 10.0).abs() < 2.0e-3)
}

///|
test "contact sets made, renamed, listed and deleted" {
  let model = rail()
  let save = text => @motion.save_contacts(model, asked(text))
  debug_inspect(
    [
      refusal(() => ignore(save("{\"occurrences\":[20]}"))),
      refusal(() => ignore(save("{}"))),
      refusal(() => ignore(save("{\"set\":\"None\",\"suppressed\":true}"))),
      refusal(() => ignore(@motion.delete_contacts(model, Json::number(7)))),
    ],
    content=(
      #|[
      #|  "a contact set needs two or more occurrences",
      #|  "`occurrences` must list occurrences",
      #|  "no contact set `None`",
      #|  "no contact set `7`",
      #|]
    ),
  )
  let first = save("{\"occurrences\":[\"A:1\",21]}")
  ignore(save("{\"name\":\" Doors \",\"occurrences\":[20,21]}"))
  ignore(save("{\"set\":\"Doors\",\"name\":\"Gates\",\"suppressed\":true}"))
  debug_inspect(
    @motion.contacts(model),
    content=(
      #|{
      #|  enabled: true,
      #|  all: false,
      #|  sets: [
      #|    {
      #|      id: 60,
      #|      name: "Contact Set1",
      #|      occurrences: [20, 21],
      #|      suppressed: false,
      #|    },
      #|    { id: 61, name: "Gates", occurrences: [20, 21], suppressed: true },
      #|  ],
      #|}
    ),
  )
  assert_eq(
    @motion.delete_contacts(model, Json::number(first.id.to_double())),
    "Contact Set1",
  )
  debug_inspect(
    @motion.contacts(model).sets.map(s => s.name),
    content=(
      #|["Gates"]
    ),
  )
}

///|
/// A, grounded, and B on a slider toward it, 10 mm clear, in one contact set; C on B, on a slider
/// square to that, and a grounded D, which C meets after 18 mm (`blocks_on_a_rail`).
fn rail_and_cross_slide(meets_d~ : Bool = false) -> @build.Model raise {
  let part = (id : Int32, name : String, lo, hi) => {
    "{\"id\":\{id},\"name\":\"S\{id}\",\"component\":\{id - 9},\{block(lo, hi)},\"body_names\":[\"\{name}\"]}"
  }
  let slider = (id : Int32, name, a : Int32, b : Int32, z, limits) => {
    let side = (o : Int32) => {
      "{\"occurrence\":\{o},\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":\{z},\"x\":[0,0,1]}}"
    }
    "{\"id\":\{id},\"name\":\"\{name}\",\"kind\":\"slider\",\"a\":\{side(a)},\"b\":\{side(b)},\"values\":[0],\"flip\":true\{limits}}"
  }
  let names = ["A", "B", "C", "D"]
  let sets = "{\"id\":52,\"name\":\"One\",\"occurrences\":[20,21]}" +
    (if meets_d {
      ",{\"id\":53,\"name\":\"Two\",\"occurrences\":[22,23]}"
    } else {
      ""
    })
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"components\":[\{names.mapi((i, n) => "{\"id\":\{i + 1},\"name\":\"\{n}\",\"parent\":0}").join(",")}],\"occurrences\":[\{names.mapi((i, n) => "{\"id\":\{20 + i},\"component\":\{i + 1},\"parent\":0,\"name\":\"\{n}:1\",\"grounded\":\{n == "A" || n == "D"},\"transform\":[\{still}]}").join(",")}],\"assembly\":{\"joints\":[\{slider(50, "Rail", 20, 21, "[1,0,0]", ",\"limits\":[[-20,90]]")},\{slider(51, "Cross", 21, 22, "[0,1,0]", "")}],\"contact_sets\":[\{sets}],\"contact_enabled\":true},\"features\":[\{part(10, "A", (0, 0, 0), (10, 10, 10))},\{part(11, "B", (20, 0, 0), (30, 10, 10))},\{part(12, "C", (20, 20, 0), (30, 30, 10))},\{part(13, "D", (0, 48, 0), (40, 58, 10))}]}",
    ),
  )
}

///|
test "a part pulled by a point stops at a contact" {
  let model = rail_and_cross_slide()
  let pull = () => {
    model.reach_point(
      @joints.Target::new(21, @values.vec3(25, 5, 5), @values.vec3(0, 5, 5)),
    )
  }
  let r = pull()
  assert_true(r.stopped_by_contact is Some(_) && r.limits.is_empty())
  assert_true(!r.reached && r.moved)
  assert_true(r.point.x >= 15.0 - 1.0e-6 && r.point.x < 15.001)
  debug_inspect(model.contacts(), content="[]")
  // Off, it goes through A to the slider's limit.
  let model = rail_and_cross_slide()
  @motion.use_contacts(model, Off)
  let r = model.reach_point(
    @joints.Target::new(21, @values.vec3(25, 5, 5), @values.vec3(0, 5, 5)),
  )
  assert_true(r.stopped_by_contact is None && r.limits.length() == 1)
  assert_true((r.point.x - 5.0).abs() < 1.0e-6)
}

///|
test "past a contact the joints go on that move neither part" {
  for meets_d in [false, true] {
    let y = if meets_d { 43.0 } else { 55.0 }
    let model = rail_and_cross_slide(meets_d~)
    let from = @values.vec3(25, 25, 5)
    let to = @values.vec3(0, 55, 5)
    let mut at = from
    for _ in 0..<2 {
      let r = model.reach_point(@joints.Target::new(22, at, to))
      assert_true(meets_d || r.stopped_by_contact is Some(_))
      at = r.point
      assert_true(
        (at.x - 15.0).abs() < 1.0e-2 && at.y < y + 1.0e-6 && at.y > y - 1.0e-2,
        msg="\{at.x} \{at.y}",
      )
    }
    // Dragged there by frames, the design unchanged until it is let go.
    let model = rail_and_cross_slide(meets_d~)
    let setting = model.joint_setting()
    let assembly = model.joints()
    let drag = model.take_hold(22, from)
    for t in [0.2, 0.5, 0.8, 1.0, 1.0] {
      let r = setting.drag_frame(assembly, drag, from + (to - from).scale(t))
      at = r.point
    }
    assert_true(
      (at.x - 15.0).abs() < 1.0e-2 && at.y < y + 1.0e-6 && at.y > y - 1.0e-2,
      msg="dragged \{at.x} \{at.y}",
    )
    let r = model.let_go(drag)
    assert_true(
      r.moved &&
      (r.point.x - at.x).abs() < 1.0e-9 &&
      (r.point.y - at.y).abs() < 1.0e-9,
    )
    let values = model.joints().joints.map(j => j.values[0])
    assert_true(
      (values[0] + 10.0).abs() < 1.0e-2 &&
      (values[1] - (y - 25.0)).abs() < 1.0e-2,
    )
    debug_inspect(model.contacts(), content="[]")
  }
}

///|
test "a drive says how much earlier SolidCraft stops round parts" {
  let model = jointed("slider", (1, 0, 0), [block((0, 0, 0), (10, 10, 10))], [
    ball((20, 5, 5), 5),
  ])
  let moved = model.drive_joint(50, Index(0, "-20"))
  debug_inspect(
    (moved.held.map(h => h.why), moved.warnings),
    content=(
      #|(
      #|  ["distance stopped at contact"],
      #|  ["the parts stop where they touch; SolidCraft stops round parts up to 0.02 mm earlier"],
      #|)
    ),
  )
}

///|
test "a contact set doesn't stop the check of what goes into each other along a study" {
  let model = rail_and_cross_slide()
  ignore(
    @motion.save(model, {
      "name": "In",
      "steps": 4,
      "keys": [{ "joint": 50, "points": [[0, 0], [4, -16]] }],
    }),
  )
  let done = @motion.interference(model, { "study": "In" })
  assert_true(done.stopped.at is None && !done.clear && done.samples == 5)
  debug_inspect(
    done.collisions.map(c => (c.a, c.b, c.steps, c.volume)),
    content=(
      #|[("A:1", "B:1", [(3, 4)], 600)]
    ),
  )
}

///|
/// A plate with a round hole through it, on a slider, and a block with a post that turns about an axis
/// square to the hole, the block's top under the plate's side.
fn plate_and_post() -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":104,\"components\":[{\"id\":1,\"name\":\"P0\",\"parent\":0},{\"id\":2,\"name\":\"P1\",\"parent\":0},{\"id\":3,\"name\":\"P2\",\"parent\":0}],\"occurrences\":[{\"id\":40,\"component\":1,\"parent\":0,\"name\":\"P0:1\",\"grounded\":true,\"transform\":[[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[1.0,0.0,0.0,0.0],[0.0,-3.0,0.0,1.0]]},{\"id\":41,\"component\":2,\"parent\":0,\"name\":\"P1:1\",\"grounded\":false,\"transform\":[[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[1.0,0.0,0.0,0.0],[17.3636774500417,-2.9772419124687266,2.0,1.0]]},{\"id\":42,\"component\":3,\"parent\":0,\"name\":\"P2:1\",\"grounded\":false,\"transform\":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[33.0,4.0,-4.0,1.0]]}],\"features\":[{\"id\":10,\"name\":\"S11\",\"body_names\":[\"P0\"],\"component\":1,\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"10\",\"width\":\"8\",\"height\":\"6\",\"operation\":\"new_body\"},{\"id\":12,\"name\":\"S13\",\"body_names\":[\"P1\"],\"component\":2,\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"14\",\"width\":\"12\",\"height\":\"6\",\"operation\":\"new_body\"},{\"id\":13,\"name\":\"S14\",\"body_names\":[\"P1\"],\"component\":2,\"type\":\"cylinder\",\"base\":[7.0,6.0,-1.0],\"axis\":[0.0,0.0,1.0],\"radius\":\"3\",\"height\":\"10\",\"operation\":\"cut\"},{\"id\":14,\"name\":\"S15\",\"body_names\":[\"P2\"],\"component\":3,\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"10\",\"width\":\"8\",\"height\":\"6\",\"operation\":\"new_body\"},{\"id\":15,\"name\":\"S16\",\"body_names\":[\"P2\"],\"component\":3,\"type\":\"cylinder\",\"base\":[5.0,4.0,5.0],\"axis\":[0.0,0.0,1.0],\"radius\":\"3\",\"height\":\"5\",\"operation\":\"join\"}],\"assembly\":{\"joints\":[{\"id\":100,\"name\":\"Slider Joint1\",\"kind\":\"slider\",\"a\":{\"occurrence\":41,\"snap\":{\"type\":\"frame\",\"origin\":[5.0,0.0,-4.0],\"z\":[0.6,0.0,0.8],\"x\":[0.0,-1.0,0.0]}},\"b\":{\"occurrence\":40,\"snap\":{\"type\":\"frame\",\"origin\":[4.0,2.0,12.0],\"z\":[0.6,0.0,0.8],\"x\":[0.0,-1.0,0.0]}},\"values\":[-1.7045968125521223],\"flip\":true,\"offset\":0.0,\"angle\":0.0},{\"id\":101,\"name\":\"Revolute Joint1\",\"kind\":\"revolute\",\"a\":{\"occurrence\":42,\"snap\":{\"type\":\"frame\",\"origin\":[-4.0,-11.0,0.0],\"z\":[0.0,0.0,1.0],\"x\":[0.0,1.0,0.0]}},\"b\":{\"occurrence\":40,\"snap\":{\"type\":\"frame\",\"origin\":[-4.0,-4.0,29.0],\"z\":[0.0,1.0,0.0],\"x\":[1.0,0.0,0.0]}},\"values\":[0.0],\"flip\":true,\"offset\":0.0,\"angle\":0.0}],\"contact_enabled\":true,\"contact_sets\":[{\"id\":103,\"name\":\"Contact Set1\",\"occurrences\":[40,41,42]}]},\"params\":[]}",
    ),
  )
}

///|
test "a post stops at a plate the block under it slides along, a hole across the plate" {
  let model = plate_and_post()
  let end = (to : Double) => {
    let copy = @build.Model::of(model.design.copy())
    copy.change_joints((setting, assembly, _) => {
      let run = setting.drive(assembly, 101, [to * 3.141592653589793 / 180.0], [
        0,
      ])
      let j = run.placed.written.assembly.joint(101).unwrap()
      ((j.values[0] * 180.0 / 3.141592653589793, run), run.placed, true, [])
    })
  }
  // As the app has them.
  let (free, _) = end(-39.63)
  assert_true((free + 39.63).abs() < 1.0e-9)
  for to in [-40.0, -45.0] {
    let (at, run) = end(to)
    assert_true((at + 39.6316216763).abs() < 1.0e-9)
    guard run.stopped_by_contact is Some(("P2:1", "P1:1", _)) else {
      fail("not stopped at \{to}")
    }
  }
}
