// Joint plates. The tests are `crates/engine/src/cmd/frame_tests.rs`'s (`joint_plate_…`), by their names and
// with their numbers, the members given by pairs of points instead of sketches. Left out: those of undo, the
// clipboard, copied components, parameter names and moves still pending, and of the check command.

///|
let shs_100 : String = "{\"kind\":\"rect_tube\",\"size\":\"SHS 100x100x5\"}"

///|
let shs_80 : String = "{\"kind\":\"rect_tube\",\"size\":\"SHS 80x80x5\"}"

///|
/// The K joint: a chord along X and two braces from its middle, all with Auto corners.
fn joint_k(brace : String, y0~ : Double = 0.0) -> Array[String] {
  let auto = ",\"corner\":\"auto\""
  [
    members_between(
      2,
      "Chord",
      [(p3(-500.0, 0.0, 0.0), p3(500.0, 0.0, 0.0))],
      profile=shs_100,
      more=auto,
    ),
    members_between(
      3,
      "Brace",
      [
        (p3(0.0, y0, 0.0), p3(300.0, 300.0 + y0, 0.0)),
        (p3(0.0, y0, 0.0), p3(-300.0, 300.0 + y0, 0.0)),
      ],
      profile=brace,
      more=auto,
    ),
  ]
}

///|
fn joint_on(face : String, members : Array[String]) -> String {
  let plane = face[9:face.find(",\"member\"").unwrap()].to_owned()
  "{\"plane\":\{plane},\"members\":[\{members.join(",")}]}"
}

///|
fn joint_member(feature : Int32, pair : Int32, reach~ : String = "") -> String {
  let own = if reach.is_empty() { "" } else { ",\"reach\":\"\{reach}\"" }
  "{\"member\":\{member_ref(feature, pair)}\{own}}"
}

///|
fn k_members() -> Array[String] {
  [joint_member(2, 1), joint_member(3, 1), joint_member(3, 2)]
}

///|
fn joint_plate_of(
  joints : Array[String],
  id~ : Int32 = 7,
  names~ : Array[String] = [],
  reach~ : String = "260",
  sides~ : String = "one",
  more~ : String = "",
) -> String {
  let names = names.map(n => "\"\{n}\"").join(",")
  "{\"id\":\{id},\"name\":\"JP\{id}\",\"type\":\"frame_joint_plate\",\"suppressed\":false,\"body_names\":[\{names}],\"joints\":[\{joints.join(",")}],\"reach\":\"\{reach}\",\"edges\":\"straight\",\"thickness\":\"10\",\"sides\":\"\{sides}\",\"cutback\":\"0\",\"setback\":\"0\",\"lines\":\"none\",\"pattern\":\"opposite\",\"hole_diameter\":\"18\",\"edge_distance\":\"30\",\"pitch\":\"60\",\"gauge\":\"50\",\"end_clearance\":\"10\"\{more}}"
}

///|
fn chord_face(model : Model, x~ : Double = -400.0) -> String raise {
  end_pick(model, "Chord", p3(x, 0.0, 50.0), p3(0.0, 0.0, 1.0), line="pair1")
}

///|
/// The names and volumes of the bodies the joint plate made.
fn joint_plate_bodies(model : Model) -> Array[(String, Double, Box)] raise {
  let out = []
  for b in model.own_bodies() {
    if b.name.contains("plate") || b.name.contains("node") {
      let (v, box) = fit_measure(b.shape)
      out.push((b.name, v, box))
    }
  }
  out
}

///|
/// The plate worked out for the K joint (103792.8066 mm² × 10), and with smaller braces a packer under each.
test "joint_plate_creates_plate_and_packers" {
  let k = joint_k(shs_100)
  let joint = joint_on(chord_face(trim_model(k)), k_members())
  let model = trim_model([..k, joint_plate_of([joint])])
  all_made(model)
  guard joint_plate_bodies(model) is [(name, volume, _)] else {
    fail("one plate")
  }
  assert_eq(name, "Joint plate")
  near_volume(volume, 103792.8066 * 10.0)
  let k = joint_k(shs_80)
  let joint = joint_on(chord_face(trim_model(k)), k_members())
  let model = trim_model([..k, joint_plate_of([joint])])
  all_made(model)
  let made = joint_plate_bodies(model)
  assert_eq(made.map(b => b.0), [
    "Joint plate", "Joint plate packer 1", "Joint plate packer 2",
  ])
  for b in made[1:] {
    assert_true((b.2.lo.z - 40.0).abs() < 1.0e-6)
    assert_true((b.2.hi.z - 50.0).abs() < 1.0e-6)
  }
  // Both sides: a far plate, and a far packer under each brace.
  let both = trim_model([..k, joint_plate_of([joint], sides="both")])
  all_made(both)
  assert_eq(joint_plate_bodies(both).length(), 6)
}

///|
test "joint_plate_refuses_hostile_params" {
  let k = joint_k(shs_100)
  let joint = joint_on(chord_face(trim_model(k)), k_members())
  let refused = (feature : String, why : String) => {
    step_fails(trim_model([..k, feature]), 2, why)
  }
  refused(joint_plate_of(Array::make(65, joint)), "1 to 64 joints")
  refused(joint_plate_of([]), "1 to 64 joints")
  let seven = Array::make(7, joint_member(2, 1))
  refused(
    joint_plate_of([joint_on(chord_face(trim_model(k)), seven)]),
    "2 to 6 members",
  )
  refused(joint_plate_of([joint], reach="0"), "0.01…1e6 mm")
  for n in ["0", "61"] {
    refused(
      joint_plate_of([joint], more=",\"fit_holes\":\{n}"),
      "a joint plate fits 1 to 60 holes a member",
    )
  }
  let gone = [joint_member(2, 1), joint_member(9, 1)]
  refused(
    joint_plate_of([joint_on(chord_face(trim_model(k)), gone)]),
    "joint of pair1, pair1 doesn't meet at one point",
  )
}

///|
/// Members turned in place by a Move after they were made are refused as moved, by name, not as turned off
/// square to the plate.
test "joint_plate_refuses_members_moved_after_they_were_made" {
  let k = joint_k(shs_100)
  let joint = joint_on(chord_face(trim_model(k)), k_members())
  let turned = "{\"id\":5,\"name\":\"M\",\"type\":\"move\",\"suppressed\":false,\"bodies\":[\"Brace\",\"Brace (2)\"],\"translate\":[0,0,0],\"rotate_axis\":[0,0,1],\"angle\":\"45\"}"
  let model = trim_model([..k, turned, joint_plate_of([joint])])
  assert_true(model.features()[2].outcome is Made)
  step_fails(
    model, 3, "not supported yet: a frame member moved after it was made",
  )
}

///|
/// A plate's face must be a member's.
test "joint_plate_refuses_a_face_off_the_members" {
  let k = joint_k(shs_100)
  let block = joint_box(5, "Block", "[600,-50,-50]", ("100", "100", "100"))
  let face = end_pick(
    trim_model([..k, block]),
    "Block",
    p3(650.0, 0.0, 50.0),
    p3(0.0, 0.0, 1.0),
    line="pair1",
    feature=5,
  )
  step_fails(
    trim_model([..k, block, joint_plate_of([joint_on(face, k_members())])]),
    3,
    "a joint plate needs a planar face picked on a frame member",
  )
}

///|
/// A body's name stays on its plate or packer: each has a slot of its own, empty ones are passed over.
test "joint_plate_names_follow_their_bodies" {
  let k = joint_k(shs_80)
  let joint = joint_on(chord_face(trim_model(k)), k_members())
  let names = Array::make(98, "")
  names[0] = "Left node"
  // The near packer under the second member.
  names[2 + 8] = "Brace shim node"
  let model = trim_model([..k, joint_plate_of([joint], names~, sides="both")])
  all_made(model)
  let made = joint_plate_bodies(model)
  assert_eq(made.map(b => b.0), [
    "Left node", "Joint plate", "Brace shim node", "Joint plate packer 1", "Joint plate packer 2",
    "Joint plate packer 3",
  ])
  assert_true(made[2].2.hi.x > 100.0)
}

///|
/// Braces meeting 20 mm off the chord: refused, naming the joint.
test "joint_plate_refuses_an_offset_joint" {
  let k = joint_k(shs_100, y0=20.0)
  let joint = joint_on(chord_face(trim_model(k)), k_members())
  let model = trim_model([..k, joint_plate_of([joint])])
  step_fails(model, 2, "joint of pair1, pair1, pair2 doesn't meet at one point")
}

///|
/// New here: braces that lie equally deep under a slanted plate, where rounding decides whose packer fills the
/// place they share, say so; on a plate along the axes nothing hangs on it.
test "packers_equally_deep_under_a_slanted_plate_say_that_rounding_decides" {
  let square = joint_k(shs_80)
  let joint = joint_on(chord_face(trim_model(square)), k_members())
  let model = trim_model([..square, joint_plate_of([joint])])
  all_made(model)
  assert_true(model.own_bodies().all(b => b.not_final.is_empty()))
  // The same joint in the plane through X that rises 1 in 3.
  let (c, s) = (3.0 / 10.0.sqrt(), 1.0 / 10.0.sqrt())
  let at = (x : Double, y : Double, z : Double) => {
    p3(x, y * c - z * s, y * s + z * c)
  }
  let auto = ",\"corner\":\"auto\""
  let o = at(0.0, 0.0, 0.0)
  let slanted = [
    members_between(
      2,
      "Chord",
      [(at(-500.0, 0.0, 0.0), at(500.0, 0.0, 0.0))],
      profile=shs_100,
      more="\{auto},\"angle\":\"\{@det.atan2(s, c) * 360.0 / @values.TAU}\"",
    ),
    members_between(
      3,
      "Brace",
      [(o, at(200.0, 346.0, 0.0)), (o, at(-200.0, 346.0, 0.0))],
      profile=shs_80,
      more=auto,
    ),
  ]
  let model = trim_model(slanted)
  all_made(model)
  let face = end_pick(
    model,
    "Chord",
    at(-400.0, 0.0, 50.0),
    at(0.0, 0.0, 1.0),
    line="pair1",
  )
  let model = trim_model(
    [..slanted, joint_plate_of([joint_on(face, k_members())])],
  )
  all_made(model)
  for b in model.own_bodies() {
    if b.name.has_prefix("Joint plate packer") {
      assert_eq(b.not_final, [PACKER_HANGS_ON_ROUNDING])
    } else {
      assert_true(b.not_final.is_empty())
    }
  }
}

///|
/// New here: four arcs of one circle are one wall.
test "a_round_plate_has_one_round_wall" {
  let cross = [
    members_between(
      2,
      "Chord",
      [(p3(-500.0, 0.0, 0.0), p3(500.0, 0.0, 0.0))],
      profile=shs_100,
    ),
    members_between(
      3,
      "Post",
      [(p3(0.0, -500.0, 0.0), p3(0.0, 500.0, 0.0))],
      profile=shs_100,
    ),
  ]
  let members = [joint_member(2, 1), joint_member(3, 1)]
  let joint = joint_on(chord_face(trim_model(cross)), members)
  let plate = joint_plate_of([joint]).replace(old="straight", new="arc")
  let model = trim_model([..cross, plate])
  all_made(model)
  let brep = body_named(model, "Joint plate").shape.brep.unwrap()
  assert_eq(brep.faces.length(), 3)
  near_volume(
    joint_plate_bodies(model)[0].1,
    @values.TAU / 2.0 * 260.0 * 260.0 * 10.0,
  )
}
