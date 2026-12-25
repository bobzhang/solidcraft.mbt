// Ported from crates/engine/src/cmd/mjcf_tests.rs and tests/unit/cmd/sdf_tests.rs: the files are read
// back and moved as MuJoCo and Gazebo move them, against the places the design gives its parts.

///|
/// An element of an XML file, and which one it is in; -1 for the outermost.
priv struct Element {
  tag : String
  attributes : Map[String, String]
  parent : Int32
  text : String
}

///|
fn Element::get(self : Element, name : String) -> String {
  self.attributes.get(name).unwrap_or("")
}

///|
fn numbers_in(text : String) -> Array[Double] raise {
  let out = []
  for word in text.split(" ") {
    if word != "" {
      out.push(@string.parse_double(word))
    }
  }
  out
}

///|
fn Element::numbers(self : Element, name : String) -> Array[Double] raise {
  numbers_in(self.get(name))
}

///|
/// The elements of an XML file such as those written here; it fails for one not well formed.
fn elements(xml : String) -> Array[Element] raise {
  let out : Array[Element] = []
  let open : Array[Int32] = []
  for piece in xml.split("<").to_array()[1:] {
    guard piece.find(">") is Some(end) else { fail("no end of a tag") }
    let tag = piece[:end]
    if tag.has_prefix("?") || tag.has_prefix("!") {
      continue
    }
    if tag.has_prefix("/") {
      guard open.pop() is Some(i) && out[i].tag == tag[1:].to_owned() else {
        fail("\{tag} out of order")
      }
      continue
    }
    let closed = tag.has_suffix("/")
    let parts = tag.split("\"").map(p => p.to_owned()).to_array()
    let head = parts[0].split(" ").to_array()[0]
    let attributes : Map[String, String] = Map([])
    for k in 0..<(parts.length() / 2) {
      let words = parts[2 * k].split(" ").to_array()
      let name = words[words.length() - 1].trim(chars="=").to_owned()
      assert_false(attributes.contains(name))
      attributes[name] = parts[2 * k + 1]
    }
    out.push({
      tag: head.trim(chars="/").to_owned(),
      attributes,
      parent: open.last().unwrap_or(-1),
      text: if closed {
        ""
      } else {
        piece[end + 1:].trim().to_owned()
      },
    })
    if !closed {
      open.push(out.length() - 1)
    }
  }
  assert_true(open.is_empty())
  out
}

///|
/// Elements `tag` in an element `parent`.
fn within(
  all : Array[Element],
  parent : String,
  tag : String,
) -> Array[Element] {
  all.filter(e => e.tag == tag && e.parent >= 0 && all[e.parent].tag == parent)
}

///|
fn shifted(x : Double, y : Double, z : Double) -> @joints.Mat raise {
  match
    @joints.Mat::from_columns([
      [1.0, 0.0, 0.0, 0.0],
      [0.0, 1.0, 0.0, 0.0],
      [0.0, 0.0, 1.0, 0.0],
      [x, y, z, 1.0],
    ]) {
    Some(m) => m
    None => fail("no frame")
  }
}

///|
/// A turn about a unit axis, by Rodrigues' formula for each unit vector.
fn turned(axis : Array[Double], angle : Double) -> @joints.Mat raise {
  let u = @values.vec3(axis[0], axis[1], axis[2])
  let (s, c) = @det.sin_cos(angle)
  let columns = [@values.vec3_x, @values.vec3_y, @values.vec3_z].map(v => {
    let w = v.scale(c) + u.cross(v).scale(s) + u.scale(u.dot(v) * (1.0 - c))
    [w.x, w.y, w.z, 0.0]
  })
  columns.push([0.0, 0.0, 0.0, 1.0])
  match @joints.Mat::from_columns(columns) {
    Some(m) => m
    None => fail("no frame")
  }
}

///|
/// The frame that `pos` and `xyaxes` give.
fn Element::pose(self : Element) -> @joints.Mat raise {
  let a = self.numbers("xyaxes")
  let at = self.numbers("pos")
  let x = @values.vec3(a[0], a[1], a[2])
  let y = @values.vec3(a[3], a[4], a[5])
  let z = x.cross(y)
  match
    @joints.Mat::from_columns([
      [x.x, x.y, x.z, 0.0],
      [y.x, y.y, y.z, 0.0],
      [z.x, z.y, z.z, 0.0],
      [at[0], at[1], at[2], 1.0],
    ]) {
    Some(m) => m
    None => fail("no frame")
  }
}

///|
/// A body's frame (m) with the hinges and slides at the values `q` and the others at `ref`, as
/// MuJoCo has it: each joint moves the body in the frame that those before it leave.
fn body_frame(
  all : Array[Element],
  at : Int32,
  q : Map[String, Double],
) -> @joints.Mat raise {
  let e = all[at]
  let mut m = if all[e.parent].tag == "body" {
    body_frame(all, e.parent, q).times(e.pose())
  } else {
    e.pose()
  }
  for j in all {
    if j.tag != "joint" || j.parent != at || j.get("type") == "ball" {
      continue
    }
    guard q.get(j.get("name")) is Some(value) else { continue }
    let by = value - j.numbers("ref")[0]
    let axis = j.numbers("axis")
    let pos = j.numbers("pos")
    m = if j.get("type") == "slide" {
      m.times(shifted(axis[0] * by, axis[1] * by, axis[2] * by))
    } else {
      m
      .times(shifted(pos[0], pos[1], pos[2]))
      .times(turned(axis, by))
      .times(shifted(-pos[0], -pos[1], -pos[2]))
    }
  }
  m
}

///|
/// Every part of `model` is where its body is with the joints at `q`: compared by the mesh, whose
/// frame is the part's.
fn check_bodies(
  robot : @robot.Robot,
  model : @build.Model,
  all : Array[Element],
  q : Map[String, Double],
) -> Unit raise {
  let places = model.standings()
  let mut seen = 0
  for i, e in all {
    if e.tag != "body" {
      continue
    }
    guard robot.links.iter().find_first(l => l.name == e.get("name"))
      is Some(link) &&
      all.iter().find_first(g => g.tag == "geom" && g.parent == i) is Some(geom) &&
      places.iter().find_first(p => p.0 == link.path) is Some((_, want)) &&
      @joints.Mat::from_columns(want.columns) is Some(want) else {
      fail("no such part")
    }
    let mesh = body_frame(all, i, q).times(geom.pose())
    for p in [@values.vec3_zero, @values.vec3_x, @values.vec3_y] {
      let got = mesh.point(p.scale(0.001)).scale(1000.0)
      assert_true(got.dist(want.point(p)) < 1.0e-9)
    }
    seen += 1
  }
  assert_eq(seen, places.length())
}

///|
test "MJCF has each joint in one body, which moves as the design's part" {
  let cases : Array[(@joints.Kind, Array[String], Array[String], Array[String])] = [
    (Revolute, ["30"], ["120"], ["hinge"]),
    (Slider, ["60"], ["8"], ["slide"]),
    (Planar, ["2", "3", "40"], ["-4", "7", "-20"], ["slide", "slide", "hinge"]),
    (PinSlot, ["30", "3"], ["100", "-6"], ["slide", "hinge"]),
    (Cylindrical, ["30", "4"], ["-70", "-2"], ["hinge", "slide"]),
    (
      Parallel,
      ["1", "2", "3", "25"],
      ["-4", "7", "1", "-20"],
      ["slide", "slide", "slide", "hinge"],
    ),
    (Ball, ["20", "30", "40"], ["20", "30", "40"], ["ball"]),
  ]
  for one in cases {
    let (kind, first, second, types) = one
    for b_grounded in [false, true] {
      let model = two_cubes(b_grounded~)
      let id = join_cubes(model, kind, "J")
      ignore(model.drive_joint(id, Values(first)))
      let robot = @robot.robot_of(model, "t")
      let (xml, warnings) = robot.mjcf("t")
      assert_eq(warnings, [])
      let all = elements(xml)
      let found = within(all, "body", "joint").map(j => j.get("type"))
      assert_eq(found, if b_grounded { types.rev() } else { types })
      check_bodies(robot, model, all, Map([]))
      ignore(model.drive_joint(id, Values(second)))
      guard model.joints().joint_values().get(id) is Some(values) else {
        fail("no values")
      }
      let q : Map[String, Double] = Map([])
      for j in robot.joints {
        if j.source is Some((_, k)) {
          q[j.name] = values[k] *
            (if j.step is Prismatic { 1.0e-3 } else { 1.0 })
        }
      }
      check_bodies(robot, model, all, q)
    }
  }
}

///|
test "MJCF has a range only for a limit, and a constraint for one value" {
  let model = two_cubes()
  ignore(join_cubes(model, Slider, "Rail", limits=[Some(("0", "10"))]))
  let joint = (model : @build.Model) => {
    let (xml, warnings) = @robot.robot_of(model, "t").mjcf("t")
    assert_eq(warnings, [])
    (elements(xml), within(elements(xml), "body", "joint")[0])
  }
  assert_eq(joint(model).1.numbers("range"), [0.0, 0.01])
  let model = two_cubes()
  ignore(join_cubes(model, Slider, "Free"))
  assert_eq(joint(model).1.get("range"), "")
  let model = two_cubes()
  ignore(join_cubes(model, Revolute, "Turn", limits=[Some(("20", "20"))]))
  let (all, turn) = joint(model)
  assert_eq(turn.get("range"), "")
  guard within(all, "equality", "joint") is [held] else {
    fail("one constraint")
  }
  assert_eq(held.get("joint1"), "Turn")
  near(
    held.numbers("polycoef")[0],
    0.3490658503988659 - turn.numbers("ref")[0],
    1.0e-12,
  )
  // Nothing drives it.
  assert_true(within(all, "actuator", "motor").is_empty())
}

///|
/// A on the ground, B turning on it, C on A a millimetre above B, and `kind` closing the loop on
/// B's top face, on the axis of its turn.
fn loop_of(kind : @joints.Kind) -> @build.Model raise {
  let model = opened(
    [
      box_text(1, 1, "[0,0,0]"),
      box_text(2, 2, "[20,0,0]"),
      box_text(3, 3, "[0,0,21]"),
    ],
    [named(1, "A", grounded=true), named(2, "B"), named(3, "C")],
  )
  ignore(join_cubes(model, Revolute, "AB"))
  ignore(model.create_joint_as_built(Rigid, 51, 53, name="AC"))
  let at = on_face(model, 52, 5.0, 5.0, 20.0)
  ignore(model.create_joint_as_built(kind, 52, 53, at~, name="BC"))
  model
}

///|
test "MJCF closes loops where the joints are" {
  let read = (kind : @joints.Kind) => {
    let (xml, warnings) = @robot.robot_of(loop_of(kind), "t").mjcf("t")
    let all = elements(xml)
    let held = all
      .filter(e => e.tag == "connect")
      .map(c => {
        guard all.search_by(e => {
            e.tag == "body" && e.get("name") == c.get("body1")
          })
          is Some(body) else {
          fail("no body")
        }
        let at = c.numbers("anchor")
        body_frame(all, body, Map([])).point(@values.vec3(at[0], at[1], at[2]))
      })
    (all, held, warnings)
  }
  guard read(Rigid).0.filter(e => e.tag == "weld") is [weld] else {
    fail("one weld")
  }
  assert_eq((weld.get("body1"), weld.get("body2")), ("B", "C"))
  let top = @values.vec3(0.005, 0.005, 0.02)
  guard read(Revolute).1 is [near_end, far_end] else { fail("two points") }
  assert_true(near_end.dist(top) < 1.0e-12)
  near((far_end - top).z.abs(), 0.01, 1.0e-12)
  near(far_end.dist(top), 0.01, 1.0e-12)
  guard read(Ball).1 is [centre] else { fail("one point") }
  assert_true(centre.dist(top) < 1.0e-12)
  let (all, _, warnings) = read(Slider)
  assert_false(all.any(e => e.tag == "equality"))
  assert_true(warnings.any(w => w.contains("joint `BC` closes a loop as a")))
}

///|
test "MJCF couples linked joints, stiff enough" {
  let (model, j) = fan([Revolute, Slider])
  ignore(
    model.couple_joints(
      j[0],
      j[1],
      Rack(radius=Some(@joints.Size::Length(5.0))),
    ),
  )
  for angle in ["0", "50"] {
    ignore(model.drive_joint(j[0], Values([angle])))
    let (xml, warnings) = @robot.robot_of(model, "t").mjcf("t")
    assert_eq(warnings, [])
    let all = elements(xml)
    guard within(all, "equality", "joint") is [c] else { fail("one coupling") }
    // Written from the rack to the pinion: 1 m is 200 rad.
    assert_eq((c.get("joint1"), c.get("joint2")), ("J0", "J1"))
    let p = c.numbers("polycoef")
    near(p[0], 0.0, 1.0e-9)
    near(p[1].abs(), 200.0, 1.0e-9)
    assert_eq(within(all, "actuator", "motor").map(m => m.get("joint")), ["J0"])
  }
  let (model, j) = fan([Revolute, Ball])
  ignore(model.link_joints((j[0], 0), (j[1], 0), 2.0)) catch {
    _ => return
  }
  let (xml, warnings) = @robot.robot_of(model, "t").mjcf("t")
  assert_false(xml.contains("<equality>"))
  assert_true(warnings.any(w => w.contains("no values to couple")))
}

///|
test "MuJoCo's world stays its own" {
  let model = opened([box_text(1, 1, "[0,0,0]"), box_text(2, 2, "[20,0,0]")], [
    named(1, "A", grounded=true),
    named(2, "world"),
  ])
  let robot = @robot.robot_of(model, "t")
  let all = elements(robot.mjcf("t").0)
  assert_eq(all.filter(e => e.tag == "body").map(b => b.get("name")), [
    "A", "world_2",
  ])
  // SDFormat keeps the name too.
  let (files, warnings) = robot.sdf("t")
  let all = elements(@utf8.decode(files[files.length() - 1].1))
  assert_true(all.any(e => e.tag == "link" && e.get("name") == "world_link"))
  assert_true(warnings.any(w => w.contains("SDFormat reserves that name")))
}

///|
test "SDF has the links where the parts are and moves the limits with them" {
  let model = two_cubes()
  let id = join_cubes(model, Revolute, "Turn", limits=[Some(("-30", "90"))])
  ignore(model.drive_joint(id, Values(["60"])))
  let robot = @robot.robot_of(model, "t")
  let (files, _) = robot.sdf("Two cubes", description="a <pair>")
  assert_eq(files.map(f => f.0), [
    "meshes/t-A.stl", "meshes/t-B.stl", "model.config", "model.sdf",
  ])
  let config = @utf8.decode(files[2].1)
  assert_true(config.contains("<description>a &lt;pair&gt;</description>"))
  ignore(elements(config))
  let xml = @utf8.decode(files[3].1)
  let all = elements(xml)
  let text = (parent : String, tag : String) => {
    within(all, parent, tag).map(e => e.text)
  }
  assert_eq(text("model", "static"), ["false"])
  assert_eq(text("joint", "parent"), ["world", "base_link", "A"])
  assert_eq(text("mesh", "uri"), [
    "meshes/t-A.stl", "meshes/t-A.stl", "meshes/t-B.stl", "meshes/t-B.stl",
  ])
  // From where it is now, 60°: 90° back and 30° on.
  near(numbers_in(text("limit", "lower")[0])[0], -1.5707963267948966, 1.0e-12)
  near(numbers_in(text("limit", "upper")[0])[0], 0.5235987755982988, 1.0e-12)
  // B's link is on the hinge, at the middle of A's top.
  let at = numbers_in(text("link", "pose")[2])
  near(at[0], 0.005, 1.0e-12)
  near(at[1], 0.005, 1.0e-12)
  near(at[2], 0.01, 1.0e-12)
  // Scenery has no weights and isn't held; nor is what has nothing grounded.
  let still = @utf8.decode(robot.sdf("t", fixed=true).0[3].1)
  assert_false(still.contains("<inertial>") || still.contains("world_to_"))
  let loose = @robot.robot_of(two_cubes(loose=true), "t").sdf("t").0[3].1
  assert_false(@utf8.decode(loose).contains("world_to_"))
  for name in ["", "  ", "a/b", "a\\b", "c:", "x\ny"] {
    let refused = try robot.sdf(name) catch {
      Refused(_) => true
    } noraise {
      _ => false
    }
    assert_true(refused)
  }
}
