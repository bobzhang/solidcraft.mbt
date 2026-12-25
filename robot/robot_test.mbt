// Ported from crates/engine/src/cmd/urdf_tests.rs: names, limits, masses and collision shapes, and
// where the links stand against the places the joints give the same parts.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dist, dot}

///|
fn box_text(
  id : Int32,
  component : Int32,
  corner : String,
  size~ : String = "\"length\":10,\"width\":10,\"height\":10",
) -> String {
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"body_names\":[\"Body\{id}\"],\"component\":\{component},\"type\":\"box\",\"corner\":\{corner},\{size},\"operation\":\"new_body\"}"
}

///|
/// A part of the design with its one occurrence, 50 more than the component's id.
priv struct Named {
  id : Int32
  name : String
  parent : Int32
  grounded : Bool
}

///|
fn named(
  id : Int32,
  name : String,
  parent~ : Int32 = 0,
  grounded~ : Bool = false,
) -> Named {
  { id, name, parent, grounded, }
}

///|
fn opened(
  features : Array[String],
  parts : Array[Named],
  more~ : String = "",
  copies~ : String = "",
) -> @build.Model raise {
  let components = parts.map(p => {
    "{\"id\":\{p.id},\"identification_color_index\":0,\"name\":\"\{p.name}\",\"parent\":\{p.parent}}"
  })
  let occurrences = parts.map(p => {
    "{\"id\":\{p.id + 50},\"component\":\{p.id},\"parent\":\{p.parent},\"name\":\"\{p.name}:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],\"grounded\":\{p.grounded}}"
  })
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":200,\"params\":[],\"features\":[\{features.join(",")}],\"components\":[\{components.join(",")}],\"occurrences\":[\{occurrences.join(",")}\{copies}]\{more}}",
    ),
  )
}

///|
/// Cubes of 10 mm in components A, at the origin, and B, at x = 20.
fn two_cubes(
  b_grounded~ : Bool = false,
  loose~ : Bool = false,
  more~ : String = "",
  copies~ : String = "",
) -> @build.Model raise {
  opened(
    [box_text(1, 1, "[0,0,0]"), box_text(2, 2, "[20,0,0]")],
    [
      named(1, "A", grounded=!b_grounded && !loose),
      named(2, "B", grounded=b_grounded),
    ],
    more~,
    copies~,
  )
}

///|
fn on_face(
  model : @build.Model,
  part : UInt64,
  x : Double,
  y : Double,
  z : Double,
) -> @joints.Origin raise {
  model.joint_side(Geometry(part, OnFace(@values.vec3(x, y, z), x=None)))
}

///|
/// The joint `name` with side A at `a` and side B at `b`, each a part and a point on a face of it.
fn join(
  model : @build.Model,
  kind : @joints.Kind,
  name : String,
  a : (UInt64, Double, Double, Double),
  b : (UInt64, Double, Double, Double),
  limits~ : Array[(String, String)?] = [],
) -> UInt64 raise {
  let a = on_face(model, a.0, a.1, a.2, a.3)
  let b = on_face(model, b.0, b.1, b.2, b.3)
  model.create_joint({
    ..@joints.NewJoint::new(kind, a, b),
    name: Some(name),
    limits,
  }).joint
}

///|
/// B's bottom face on A's top face.
fn join_cubes(
  model : @build.Model,
  kind : @joints.Kind,
  name : String,
  limits~ : Array[(String, String)?] = [],
) -> UInt64 raise {
  join(model, kind, name, (51, 5, 5, 10), (52, 25, 5, 0), limits~)
}

///|
fn close(a : @joints.Mat, b : @joints.Mat) -> Bool {
  let (a, b) = (a.columns(), b.columns())
  for c, column in a {
    for r, x in column {
      if (x - b[c][r]).abs() >= 1.0e-9 {
        return false
      }
    }
  }
  true
}

///|
/// The links' frames at the design's values of now.
fn frames_now(
  robot : @robot.Robot,
  model : @build.Model,
) -> Array[@joints.Mat] raise {
  let values = model.joints().joint_values()
  robot.frames(j => {
    match j.source {
      Some((id, k)) =>
        match values.get(id) {
          Some(list) => list.get(k).unwrap_or(0.0)
          None => 0.0
        }
      None => 0.0
    }
  })
}

///|
/// Every placement's link is where the design has the part.
fn check_places(
  robot : @robot.Robot,
  model : @build.Model,
  what : String,
) -> Unit raise {
  let places = model.standings()
  let frames = frames_now(robot, model)
  let mut seen = 0
  for i, l in robot.links {
    if l.path.is_empty() {
      continue
    }
    guard places.iter().find_first(p => p.0 == l.path) is Some((_, want)) else {
      fail("\{what}: \{l.name} has no placement")
    }
    guard @joints.Mat::from_columns(want.columns) is Some(want) else {
      fail("\{what}: no frame")
    }
    if !close(frames[i].times(l.mesh_at), want) {
      fail("\{what}: \{l.name} is not where the design has it")
    }
    seen += 1
  }
  assert_eq(seen, places.length())
}

///|
/// Every link but the base is the child of one joint.
fn check_tree(robot : @robot.Robot) -> Unit raise {
  for i in 0..<robot.links.length() {
    let above = robot.joints.filter(j => j.child == i).length()
    assert_eq(above, if i == 0 { 0 } else { 1 })
  }
}

///|
fn warnings_of(robot : @robot.Robot) -> Array[String] raise {
  robot.urdf("t", mimic=true).1
}

///|
fn warned(robot : @robot.Robot, words : String) -> Bool raise {
  warnings_of(robot).any(w => w.contains(words))
}

///|
fn link_of(robot : @robot.Robot, name : String) -> @robot.Link raise {
  match robot.links.iter().find_first(l => l.name == name) {
    Some(l) => l
    None => fail("no link \{name} among the links")
  }
}

///|
fn weight_of(robot : @robot.Robot, name : String) -> @robot.Inertial raise {
  match link_of(robot, name).inertial {
    Some(i) => i
    None => fail("\{name} has no weight")
  }
}

///|
fn near(a : Double, b : Double, by : Double) -> Unit raise {
  if !((a - b).abs() <= by) {
    fail("\{a} is not \{b}")
  }
}

///|
test "a hinge is a base, two leaves and a joint without end" {
  let leaf = (id : Int32, component : Int32) => {
    [
      box_text(
        id,
        component,
        "[0,0,0]",
        size="\"length\":40,\"width\":30,\"height\":3",
      ),
      "{\"id\":\{id + 1},\"name\":\"Cylinder\{id}\",\"body_names\":[\"Knuckle\{id}\"],\"component\":\{component},\"type\":\"cylinder\",\"base\":[0,33,4],\"axis\":[1,0,0],\"radius\":4,\"height\":40,\"operation\":\"new_body\"}",
    ]
  }
  let model = opened([..leaf(1, 1), ..leaf(3, 2)], [
    named(1, "LeafA", grounded=true),
    named(2, "LeafB"),
  ])
  let rim = (part : UInt64) => {
    model.joint_side(
      Geometry(part, OnCircle(@values.vec3(0.0, 37.0, 4.0), z=None, x=None)),
    )
  }
  let hinge = model.create_joint({
      ..@joints.NewJoint::new(Revolute, rim(51), rim(52)),
      name: Some("Hinge"),
      flip: true,
    }).joint
  ignore(model.drive_joint(hinge, Values(["90"])))
  let robot = @robot.robot_of(model, "hinge")
  assert_eq(robot.links.length(), 3)
  assert_eq(robot.meshes.map(m => m.0), ["hinge-LeafA.stl", "hinge-LeafB.stl"])
  check_places(robot, model, "hinge")
  let (xml, warnings) = robot.urdf("hinge")
  for
    want in [
      "<link name=\"base_link\">", "<link name=\"LeafA\">", "<link name=\"LeafB\">",
      "<joint name=\"LeafA_fixed\" type=\"fixed\">", "<joint name=\"Hinge\" type=\"continuous\">",
      "<mesh filename=\"hinge-LeafB.stl\"/>", "effort=\"1000\" velocity=\"10\"",
    ] {
    if !xml.contains(want) {
      fail("no \{want} in\n\{xml}")
    }
  }
  assert_false(xml.contains("<dynamics"))
  assert_true(warnings.any(w => w.contains("not given for Hinge")))
  assert_false(
    warnings.any(w => {
      w.contains("inertia") || w.contains("no mass") || w.contains("triangles")
    }),
  )
  // Closed solids in metres, of two bodies each.
  for m in robot.meshes {
    let read = @meshio.read_stl(m.1)
    let mut volume = 0.0
    for t in read {
      let v = (p : (Float, Float, Float)) => {
        @values.vec3(p.0.to_double(), p.1.to_double(), p.2.to_double())
      }
      volume += v(t.0).dot(v(t.1).cross(v(t.2)))
    }
    near(volume / 6.0, 3600.0e-9 + 3.14159 * 16.0 * 40.0e-9, 2.0e-8)
  }
  let (xml, _) = robot.urdf("hinge", prefix="package://robot/meshes/")
  assert_true(
    xml.contains("<mesh filename=\"package://robot/meshes/hinge-LeafA.stl\"/>"),
  )
}

///|
test "the links follow the joints of every kind from either side" {
  let cases : Array[(@joints.Kind, Array[String], Array[String])] = [
    (Revolute, ["30"], ["-50"]),
    (Slider, ["5"], ["-3"]),
    (Cylindrical, ["30", "4"], ["-70", "-2"]),
    (PinSlot, ["30", "3"], ["100", "-6"]),
    (Planar, ["2", "3", "40"], ["-4", "7", "-20"]),
    (Ball, ["20", "30", "40"], ["-60", "10", "75"]),
    (Parallel, ["2", "3", "4", "40"], ["-4", "7", "1", "-20"]),
  ]
  for one in cases {
    let (kind, first, second) = one
    for b_grounded in [false, true] {
      let model = two_cubes(b_grounded~)
      let id = join_cubes(model, kind, "J")
      ignore(model.drive_joint(id, Values(first)))
      let robot = @robot.robot_of(model, "t")
      let what = "\{kind.name()}, B grounded \{b_grounded}"
      check_places(robot, model, what)
      check_tree(robot)
      // The same robot follows the design to other values.
      ignore(model.drive_joint(id, Values(second)))
      check_places(robot, model, what)
      assert_eq(
        robot.joints.filter(j => !(j.step is Fixed)).length(),
        first.length(),
      )
      assert_false(warned(robot, "no mass"))
    }
  }
}

///|
test "a joint's sideways offsets keep its axis" {
  for kind in [@joints.Kind::Rigid, Revolute] {
    for b_grounded in [false, true] {
      let model = two_cubes(b_grounded~)
      let a = on_face(model, 51, 5.0, 5.0, 10.0)
      let b = on_face(model, 52, 25.0, 5.0, 0.0)
      let id = model.create_joint({
          ..@joints.NewJoint::new(kind, a, b),
          flip: true,
          offset: Some("4"),
          offset_x: Some("2"),
          offset_y: Some("3"),
        }).joint
      let robot = @robot.robot_of(model, "t")
      check_places(robot, model, "offset")
      if kind is Revolute {
        ignore(model.drive_joint(id, Values(["90"])))
        check_places(robot, model, "offset, turned")
      }
    }
  }
}

///|
test "limits are in m and rad" {
  let model = two_cubes()
  ignore(join_cubes(model, Slider, "Rail", limits=[Some(("0", "10"))]))
  let (xml, _) = @robot.robot_of(model, "t").urdf("t")
  assert_true(xml.contains("<joint name=\"Rail\" type=\"prismatic\">"))
  assert_true(
    xml.contains(
      "<limit lower=\"0\" upper=\"0.01\" effort=\"1000\" velocity=\"10\"/>",
    ),
  )
  let model = two_cubes()
  ignore(join_cubes(model, Revolute, "Turn", limits=[Some(("-30", "45"))]))
  let robot = @robot.robot_of(model, "t")
  guard robot.joints.iter().find_first(j => j.name == "Turn")
    is Some({ limit: Some((lo, hi)), .. }) else {
    fail("no limit")
  }
  near(lo, -0.5235987755982988, 1.0e-12)
  near(hi, 0.7853981633974483, 1.0e-12)
  assert_true(robot.urdf("t").0.contains("type=\"revolute\">"))
  // A slide needs a limit: one without gets 1000 m each way and a warning.
  let model = two_cubes()
  ignore(join_cubes(model, Slider, "Free"))
  let robot = @robot.robot_of(model, "t")
  assert_true(robot.urdf("t").0.contains("lower=\"-1000\" upper=\"1000\""))
  assert_true(warned(robot, "`Free` slides without a limit"))
}

///|
test "effort, velocity and prefix that can't be written are refused" {
  let model = two_cubes()
  ignore(join_cubes(model, Revolute, "Turn"))
  let robot = @robot.robot_of(model, "t")
  let (xml, warnings) = robot.urdf("t", effort=5.0, velocity=2.0)
  assert_true(xml.contains("effort=\"5\" velocity=\"2\""))
  assert_false(warnings.any(w => w.contains("not given")))
  let refused = (ask : () -> (String, Array[String]) raise @robot.Refused) => {
    try ask() catch {
      Refused(why) => why
    } noraise {
      _ => ""
    }
  }
  assert_true(
    refused(() => robot.urdf("t", effort=0.0)).contains("positive number"),
  )
  assert_true(
    refused(() => robot.urdf("t", prefix="a\u{1}b")).contains("mesh_prefix"),
  )
  assert_true(
    refused(() => robot.urdf("t", prefix="a".repeat(5000))).contains(
      "longer than",
    ),
  )
  for name in ["a--b", "x\u{1}y", "<&>"] {
    let (xml, _) = robot.urdf(name)
    assert_true(xml.iter().all(c => c == '\n' || c >= ' '))
    assert_false(xml.contains("<&>"))
  }
  assert_true(
    refused(() => @robot.robot_of(model, "t", chord=0.0).urdf("t")).contains(
      "chord",
    ),
  )
}

///|
test "colours keep their opacity" {
  let robot = @robot.robot_of(two_cubes(), "t", look=b => {
    if b.name == "Body2" {
      Some((1.0, 0.0, 0.0, 0.5))
    } else {
      None
    }
  })
  let (xml, _) = robot.urdf("t")
  assert_true(
    xml.contains(
      "<material name=\"B_color\"><color rgba=\"1 0 0 0.5\"/></material>",
    ),
  )
  assert_false(xml.contains("A_color"))
}

///|
test "weights are in kg and kg·m²" {
  let robot = @robot.robot_of(
    two_cubes(more=",\"materials\":{\"Body2\":\"Aluminum\"}"),
    "t",
  )
  let i = weight_of(robot, "B")
  let want = 0.0027 * 0.0002 / 12.0
  near(i.mass, 0.0027, 1.0e-12)
  for k in 0..<3 {
    near(i.inertia[k][k], want, 1.0e-15)
  }
  near(i.inertia[0][1], 0.0, 1.0e-15)
  assert_true(i.centre.dist(@values.vec3(25.0, 5.0, 5.0)) < 1.0e-9)
  // The base has nothing of its own.
  assert_true(robot.links[0].inertial is None)
}

///|
test "a cylinder's inertia is its solid's, near and far, at any chord" {
  for base in [(0.0, 0.0, 0.0), (100000.0, -200000.0, 50000.0)] {
    let model = opened(
      [
        "{\"id\":1,\"name\":\"Cylinder1\",\"body_names\":[\"Shaft\"],\"component\":0,\"type\":\"cylinder\",\"base\":[\{base.0},\{base.1},\{base.2}],\"axis\":[0,0,1],\"radius\":10,\"height\":30,\"operation\":\"new_body\"}",
      ],
      [],
      more=",\"materials\":{\"Shaft\":\"Aluminum\"}",
    )
    let i = weight_of(@robot.robot_of(model, "t"), "base_link")
    let mass = 3.141592653589793 * 100.0 * 30.0 * 2.7e-6
    near(i.mass, mass, mass * 1.0e-9)
    let axial = mass * 100.0 / 2.0 * 1.0e-6
    let across = mass * (300.0 + 900.0) / 12.0 * 1.0e-6
    for r in 0..<3 {
      for c in 0..<3 {
        let want = if r != c { 0.0 } else if r == 2 { axial } else { across }
        near(i.inertia[r][c], want, axial * 1.0e-6)
      }
    }
    let coarse = weight_of(@robot.robot_of(model, "t", chord=1.0), "base_link")
    assert_eq(coarse.mass, i.mass)
    assert_eq(coarse.inertia, i.inertia)
  }
}

///|
test "names are given once among links, joints and files" {
  let model = opened(
    [
      box_text(1, 1, "[0,0,0]"),
      box_text(2, 2, "[0,0,0]"),
      box_text(3, 3, "[0,0,0]"),
      box_text(4, 0, "[50,50,0]"),
    ],
    [named(1, "Arm"), named(2, "base", grounded=true), named(3, "Arm_link1")],
  )
  ignore(join(model, Cylindrical, "Arm", (52, 5, 5, 10), (51, 5, 5, 0)))
  let robot = @robot.robot_of(model, "t")
  let all = [
    ..robot.links.map(l => l.name),
    ..robot.joints.map(j => j.name),
    ..robot.meshes.map(m => m.0),
  ]
  assert_eq(Set::from_iter(all.iter()).length(), all.length())
  assert_true(robot.joints.any(j => j.name == "Arm"))
  assert_eq(robot.links[0].visual, Some("t-base.stl"))
}

///|
test "a joint that closes a loop is left out" {
  let model = opened(
    [
      box_text(1, 1, "[0,0,0]"),
      box_text(2, 2, "[20,0,0]"),
      box_text(3, 3, "[40,0,0]"),
    ],
    [named(1, "A", grounded=true), named(2, "B"), named(3, "C")],
  )
  ignore(model.group_rigidly([51, 52, 53]))
  ignore(model.create_joint_as_built(Rigid, 52, 53))
  let robot = @robot.robot_of(model, "t")
  assert_true(warned(robot, "closes a loop"))
  check_tree(robot)
  check_places(robot, model, "loop")
}

///|
test "parts without a joint or a ground are held where they are" {
  let model = two_cubes()
  let robot = @robot.robot_of(model, "t")
  assert_true(warned(robot, "`B` has no joint"))
  check_tree(robot)
  check_places(robot, model, "loose")
  let model = two_cubes(loose=true)
  let id = join_cubes(model, Revolute, "Turn")
  ignore(model.drive_joint(id, Values(["20"])))
  let robot = @robot.robot_of(model, "t")
  assert_true(warned(robot, "`A` is not grounded"))
  assert_true(robot.joints.any(j => j.name == "Turn" && j.step is Revolute))
  check_places(robot, model, "ungrounded")
  ignore(model.drive_joint(id, Values(["-70"])))
  check_places(robot, model, "ungrounded, driven")
}

///|
test "a part inside another moves with it, and each copy has its own" {
  let model = opened(
    [
      box_text(1, 1, "[0,0,0]"),
      box_text(2, 2, "[20,0,0]"),
      box_text(3, 3, "[22,2,10]", size="\"length\":4,\"width\":4,\"height\":4"),
    ],
    [named(1, "A", grounded=true), named(2, "B"), named(3, "Pin", parent=2)],
  )
  let id = join_cubes(model, Revolute, "Turn")
  ignore(model.drive_joint(id, Values(["30"])))
  let robot = @robot.robot_of(model, "t")
  assert_false(warned(robot, "Pin"))
  let at = (name : String) => {
    robot.links.search_by(l => l.name == name).unwrap_or(-1)
  }
  assert_true(
    robot.joints.any(j => j.child == at("Pin") && j.parent == at("B")),
  )
  check_places(robot, model, "inside")
  ignore(model.drive_joint(id, Values(["120"])))
  check_places(robot, model, "inside, driven")
  // Two legs with a foot each.
  let model = opened(
    [
      box_text(1, 1, "[0,0,0]", size="\"length\":10,\"width\":10,\"height\":30"),
      box_text(
        2,
        2,
        "[-1,-1,-2]",
        size="\"length\":12,\"width\":12,\"height\":2",
      ),
    ],
    [named(1, "Leg"), named(2, "Foot", parent=1)],
    copies=",{\"id\":60,\"component\":1,\"parent\":0,\"name\":\"Leg:2\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[50,0,0,1]],\"grounded\":false}",
  )
  let robot = @robot.robot_of(model, "t")
  assert_eq(robot.links.length(), 5)
  assert_eq(robot.meshes.length(), 2)
  check_places(robot, model, "copies")
  check_tree(robot)
}

///|
test "a joint's own effort and damping come first" {
  // The design with a joint, and the text put into that joint.
  let moving = (kind : @joints.Kind, b_grounded : Bool, dynamics : String) => {
    let model = two_cubes(b_grounded~)
    ignore(join_cubes(model, kind, "Sleeve"))
    let text = @utf8.decode(model.save())
    let parts = text
      .split("\"name\":\"Sleeve\"")
      .map(p => p.to_owned())
      .to_array()
    assert_eq(parts.length(), 2)
    @build.Model::open(
      @utf8.encode(
        "\{parts[0]}\"name\":\"Sleeve\",\"dynamics\":\{dynamics}\{parts[1]}",
      ),
    )
  }
  let robot = @robot.robot_of(
    moving(
      Revolute,
      false,
      "[{\"effort\":12.5,\"velocity\":2,\"damping\":0.1}]",
    ),
    "t",
  )
  let (xml, warnings) = robot.urdf("t", effort=77.0, velocity=7.0)
  assert_true(xml.contains("effort=\"12.5\" velocity=\"2\""))
  assert_true(xml.contains("<dynamics damping=\"0.1\"/>"))
  assert_false(warnings.any(w => w.contains("not given")))
  // Reached from B, each value keeps its own.
  let robot = @robot.robot_of(
    moving(Cylindrical, true, "[{\"damping\":0.1},{\"damping\":0.2}]"),
    "t",
  )
  for j in robot.joints {
    match j.step {
      Revolute => assert_eq(j.dynamics.damping, Some(0.1))
      Prismatic => assert_eq(j.dynamics.damping, Some(0.2))
      Fixed => ()
    }
  }
  let robot = @robot.robot_of(
    moving(Revolute, false, "[{\"velocity\":-1,\"friction\":-2}]"),
    "t",
  )
  let (xml, warnings) = robot.urdf("t")
  assert_false(xml.contains("<dynamics"))
  assert_true(xml.contains("effort=\"1000\" velocity=\"10\""))
  assert_true(warnings.any(w => w.contains("dynamics")))
}

///|
/// A grounded cube and one more for each kind, on a joint to it: `J0`, `J1` …
fn fan(kinds : Array[@joints.Kind]) -> (@build.Model, Array[UInt64]) raise {
  let features = [box_text(1, 1, "[0,0,0]")]
  let parts = [named(1, "Hub", grounded=true)]
  for i in 0..<kinds.length() {
    features.push(box_text(i + 2, i + 2, "[\{20 * (i + 1)},0,0]"))
    parts.push(named(i + 2, "P\{i}"))
  }
  let model = opened(features, parts)
  let ids = []
  for i, kind in kinds {
    let x = 20.0 * (i + 1).to_double() + 5.0
    ids.push(
      join(
        model,
        kind,
        "J\{i}",
        (51, 5, 5, 10),
        (52UL + i.to_uint64(), x, 5, 0),
      ),
    )
  }
  (model, ids)
}

///|
/// The name of the joint that `name` follows, the multiplier and the offset, as the file has them.
fn mimic_of(
  robot : @robot.Robot,
  name : String,
) -> (String, Double, Double)? raise {
  let all = elements(robot.urdf("t", mimic=true).0)
  for i, e in all {
    if e.tag == "mimic" && all[e.parent].get("name") == name {
      ignore(i)
      return Some(
        (e.get("joint"), e.numbers("multiplier")[0], e.numbers("offset")[0]),
      )
    }
  }
  None
}

///|
test "gears and racks are mimics in rad and m, only when asked" {
  let (model, j) = fan([Revolute, Revolute])
  ignore(
    model.couple_joints(
      j[0],
      j[1],
      Gears(
        ra=Some(@joints.Size::Length(10.0)),
        rb=Some(@joints.Size::Length(20.0)),
        internal=false,
      ),
    ),
  )
  let robot = @robot.robot_of(model, "t")
  assert_eq(mimic_of(robot, "J1"), Some(("J0", -0.5, 0.0)))
  assert_eq(mimic_of(robot, "J0"), None)
  assert_true(
    robot.urdf("t", mimic=true).0.contains(
      "<mimic joint=\"J0\" multiplier=\"-0.5\" offset=\"0\"/>",
    ),
  )
  assert_false(@robot.robot_of(model, "t").urdf("t").0.contains("<mimic"))
  let (model, j) = fan([Revolute, Slider])
  ignore(
    model.couple_joints(
      j[0],
      j[1],
      Rack(radius=Some(@joints.Size::Length(5.0))),
    ),
  )
  let robot = @robot.robot_of(model, "t")
  guard mimic_of(robot, "J1") is Some((_, by, _)) else { fail("no mimic") }
  near(by.abs(), 0.005, 1.0e-12)
}

///|
test "a chain of motion links goes back to its first driver" {
  let (model, j) = fan([Revolute, Revolute, Revolute])
  ignore(model.link_joints((j[0], 0), (j[1], 0), 2.0))
  ignore(model.link_joints((j[1], 0), (j[2], 0), 3.0))
  let robot = @robot.robot_of(model, "t")
  assert_eq(mimic_of(robot, "J1"), Some(("J0", 2.0, 0.0)))
  assert_eq(mimic_of(robot, "J2"), Some(("J0", 6.0, 0.0)))
  // At values of the driver the links are where the design puts the parts.
  ignore(model.drive_joint(j[0], Values(["12"])))
  check_places(robot, model, "linked")
  // Without the first joint the second is free and drives the third.
  let gone : @joints.Change = {
    ..@joints.Change::none(),
    suppressed: Some(true),
  }
  ignore(model.edit_joint(j[0], gone))
  let robot = @robot.robot_of(model, "t")
  assert_eq(mimic_of(robot, "J1"), None)
  assert_eq(mimic_of(robot, "J2"), Some(("J1", 3.0, 0.0)))
  assert_true(
    warnings_of(robot).any(w => w.contains("J1") && w.contains("free")),
  )
}

///|
test "a driver that can go past the follower's limits is warned of" {
  for one in [("20", true), ("90", false)] {
    let (model, j) = fan([Revolute, Revolute])
    ignore(model.link_joints((j[0], 0), (j[1], 0), 2.0))
    ignore(model.limit_joint(j[0], 0, Some(("-30", "30"))))
    ignore(model.limit_joint(j[1], 0, Some(("-\{one.0}", one.0))))
    let robot = @robot.robot_of(model, "t")
    assert_eq(warned(robot, "exceed"), one.1)
  }
}

///|
test "an origin that is a frame to export is a link without weight" {
  let model = two_cubes()
  let id = join_cubes(model, Revolute, "Turn")
  // The joint has moved B onto A: its top is at z = 20 now.
  let top = on_face(model, 52, 5.0, 5.0, 20.0)
  ignore(model.name_joint_origin(top, name="tool0", export_frame=true))
  for angle in ["0", "40"] {
    ignore(model.drive_joint(id, Values([angle])))
    let robot = @robot.robot_of(model, "t")
    let tool = link_of(robot, "tool0")
    assert_true(
      tool.inertial is None && tool.visual is None && tool.collision.is_empty(),
    )
    guard robot.links.search_by(l => l.name == "tool0") is Some(at) &&
      robot.joints.iter().find_first(j => j.child == at) is Some(j) else {
      fail("no joint")
    }
    assert_eq(robot.links[j.parent].name, "B")
    let o = frames_now(robot, model)[at].point(@values.vec3_zero)
    assert_true(o.dist(@values.vec3(5.0, 5.0, 20.0)) < 1.0e-9)
  }
  model.frame_joint_origin("tool0", false)
  let robot = @robot.robot_of(model, "t")
  assert_false(robot.links.any(l => l.name == "tool0"))
  // A joint's name comes first.
  let model = two_cubes()
  ignore(join_cubes(model, Revolute, "Turn"))
  let top = on_face(model, 52, 5.0, 5.0, 20.0)
  ignore(model.name_joint_origin(top, name="Turn", export_frame=true))
  let robot = @robot.robot_of(model, "t")
  assert_true(robot.links.any(l => l.name == "Turn_2"))
  assert_true(robot.joints.any(j => j.name == "Turn"))
}

///|
test "a mass override counts in place of the bodies" {
  let plain = weight_of(@robot.robot_of(two_cubes(), "t"), "B")
  let model = two_cubes()
  @components.set_physical_override(
    model,
    2,
    Some(plain.mass * 2.0),
    has_mass=true,
  )
  let twice = weight_of(@robot.robot_of(model, "t"), "B")
  near(twice.mass, plain.mass * 2.0, 1.0e-12)
  for r in 0..<3 {
    for c in 0..<3 {
      near(twice.inertia[r][c], plain.inertia[r][c] * 2.0, 1.0e-15)
    }
  }
  assert_true(twice.centre.dist(plain.centre) < 1.0e-12)
  // All of it, on a second placement turned a quarter about z.
  let model = two_cubes(
    copies=",{\"id\":60,\"component\":2,\"parent\":0,\"name\":\"B:2\",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[0,0,0,1]],\"grounded\":false}",
  )
  @components.set_physical_override(
    model,
    2,
    Some(3.0),
    com=[21.0, 2.0, 3.0],
    inertia=[1.0, 2.0, 3.0, 0.1, 0.2, 0.3],
    has_mass=true,
  )
  let robot = @robot.robot_of(model, "t")
  let i = weight_of(robot, "B_1")
  assert_eq(i.mass, 3.0)
  assert_eq(i.inertia, [[1.0, 0.1, 0.2], [0.1, 2.0, 0.3], [0.2, 0.3, 3.0]])
  let at = robot.links.search_by(l => l.name == "B_2").unwrap_or(0)
  let world = frames_now(robot, model)[at].point(weight_of(robot, "B_2").centre)
  assert_true(world.dist(@values.vec3(-2.0, 21.0, 3.0)) < 1.0e-9)
  // One that no body can have.
  let model = two_cubes()
  @components.set_physical_override(
    model,
    2,
    Some(1.0),
    inertia=[10.0, 1.0, 1.0, 0.0, 0.0, 0.0],
    has_mass=true,
  )
  assert_true(
    warned(@robot.robot_of(model, "t"), "the inertia of `B` is not physically"),
  )
}

///|
test "bodies collide as the design says" {
  let shaped = (shape : String) => {
    @robot.robot_of(
      two_cubes(more=",\"collision_shapes\":{\"Body2\":\"\{shape}\"}"),
      "t",
    )
  }
  let robot = @robot.robot_of(two_cubes(), "t")
  assert_true(link_of(robot, "B").collision is [AsMesh("t-B.stl", _)])
  let robot = shaped("none")
  assert_true(link_of(robot, "B").collision.is_empty())
  assert_eq(robot.meshes.length(), 2)
  assert_false(warned(robot, "collision"))
  let robot = shaped("box")
  guard link_of(robot, "B").collision is [AsBox(at, _)] else { fail("no box") }
  assert_true(
    at.point(@values.vec3_zero).dist(@values.vec3(25.0, 5.0, 5.0)) < 1.0e-9,
  )
  assert_true(robot.urdf("t").0.contains("<box size=\"0.01 0.01 0.01\"/>"))
  guard link_of(shaped("sphere"), "B").collision is [AsSphere(_, r)] else {
    fail("no sphere")
  }
  near(r, 5.0, 1.0e-9)
  // Along the longest side, y.
  let model = opened(
    [box_text(1, 1, "[0,0,0]", size="\"length\":10,\"width\":40,\"height\":10")],
    [named(1, "Post")],
    more=",\"collision_shapes\":{\"Body1\":\"cylinder\"}",
  )
  let robot = @robot.robot_of(model, "t")
  guard link_of(robot, "Post").collision is [AsCylinder(at, radius, length)] else {
    fail("no cylinder")
  }
  near(length, 40.0, 1.0e-9)
  near(radius, 5.0, 1.0e-9)
  near(at.axis(2).y.abs(), 1.0, 1.0e-9)
  near(at.point(@values.vec3_zero).y, 20.0, 1.0e-9)
}

///|
test "a body left out of the mass still collides, and a sheet is only drawn" {
  let plain = @robot.robot_of(two_cubes(), "t")
  let robot = @robot.robot_of(
    two_cubes(more=",\"massless_bodies\":[\"Body2\"]"),
    "t",
  )
  assert_eq(weight_of(robot, "B").mass, 1.0e-6)
  assert_eq(weight_of(robot, "A").mass, weight_of(plain, "A").mass)
  assert_true(link_of(robot, "B").collision is [AsMesh("t-B.stl", _)])
  assert_false(warned(robot, "mass"))
  // A wall of a line drawn up, beside a cube.
  let wall = "{\"id\":2,\"name\":\"S\",\"component\":1,\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"l1.start\",\"pos\":[30,0],\"fixed\":false},{\"id\":\"l1.end\",\"pos\":[40,0],\"fixed\":false}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false}],\"constraints\":[],\"counters\":{\"l\":1}}},{\"id\":3,\"name\":\"Wall3\",\"body_names\":[\"Wall\"],\"component\":1,\"type\":\"surface_extrude\",\"sketch\":2,\"curves\":[\"l1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"10\"},\"operation\":\"new_body\",\"stays_surface\":true}"
  let robot = @robot.robot_of(
    opened([box_text(1, 1, "[0,0,0]"), wall], [named(1, "Part")]),
    "t",
  )
  let link = link_of(robot, "Part")
  assert_eq(link.visual, Some("t-Part.stl"))
  assert_true(link.collision is [AsMesh("t-Part-collision.stl", _)])
  assert_true(warned(robot, "`Wall` is not a closed solid"))
  // Alone it has a token mass and no collision, or the box it is given.
  let robot = @robot.robot_of(opened([wall], [named(1, "Sheet")]), "t")
  let link = link_of(robot, "Sheet")
  assert_true(link.visual is Some(_) && link.collision.is_empty())
  assert_eq(weight_of(robot, "Sheet").mass, 1.0e-6)
  let robot = @robot.robot_of(
    opened(
      [wall],
      [named(1, "Sheet")],
      more=",\"collision_shapes\":{\"Wall\":\"box\"}",
    ),
    "t",
  )
  assert_true(link_of(robot, "Sheet").collision is [AsBox(_, _)])
}
