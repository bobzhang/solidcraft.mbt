// Mounting plates. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by their names and with
// their numbers; the post here stands up Z between two points at (200, 0) as its sketched one does.

///|
fn plate_post(
  height~ : Double = 300.0,
  more~ : String = "",
  id~ : Int32 = 2,
) -> String {
  members_between(
    id,
    "Post",
    [(p3(200.0, 0.0, 0.0), p3(200.0, 0.0, height))],
    profile=frame_square,
    more~,
  )
}

///|
/// Where a plate was picked: the plane as an End Cap saves one, and the member.
fn plate_pick(
  model : Model,
  high~ : Bool,
  body~ : String = "Post",
  x~ : Double = 218.5,
  y~ : Double = 0.0,
  member_~ : Bool = true,
  line~ : String = "pair1",
) -> String raise {
  let (at, n) = if high {
    (p3(x, y, 300.0), p3(0.0, 0.0, 1.0))
  } else {
    (p3(x, y, 0.0), p3(0.0, 0.0, -1.0))
  }
  let text = end_pick(model, body, at, n, line~)
  guard text.strip_prefix("{") is Some(inner) &&
    inner.strip_suffix("}") is Some(inner) else {
    fail("no pick")
  }
  if member_ {
    inner.to_owned()
  } else {
    inner[:inner.find(",\"member\"").unwrap()].to_owned()
  }
}

///|
fn mounting_plate(
  pick : String,
  name~ : String = "EndPlate",
  shape~ : String = "{\"shape\":\"rectangle\",\"width\":\"100\",\"height\":\"80\"}",
  holes~ : String = "{\"pattern\":\"none\"}",
  thickness~ : String = "8",
  at~ : (String, String, String, String) = ("0 mm", "0 mm", "0 mm", "0 deg"),
  id~ : Int32 = 7,
) -> String {
  "{\"id\":\{id},\"name\":\"Plate\{id}\",\"type\":\"frame_plate\",\"suppressed\":false,\"body_names\":[\"\{name}\"],\{pick},\"shape\":\{shape},\"holes\":\{holes},\"thickness\":\"\{thickness}\",\"offset\":\"\{at.0}\",\"x_offset\":\"\{at.1}\",\"y_offset\":\"\{at.2}\",\"angle\":\"\{at.3}\"}"
}

///|
test "mounting_plates_are_centred_on_hollow_member_ends_and_leave_the_member_alone" {
  let plain = trim_model([plate_post()])
  let (v, b) = cap_box(plain, "Post")
  let model = trim_model([
    plate_post(),
    mounting_plate(
      plate_pick(plain, high=true),
      holes="{\"pattern\":\"rectangle\",\"diameter\":\"10\",\"pitch_x\":\"70\",\"pitch_y\":\"50\"}",
    ),
    mounting_plate(plate_pick(plain, high=false), name="BasePlate", id=8),
  ])
  let (after, box) = cap_box(model, "Post")
  assert_true(v == after && same_box(b, box))
  let (v, b) = cap_box(model, "EndPlate")
  boxed(b, (150.0, -40.0, 300.0), (250.0, 40.0, 308.0))
  fit_same(v, (100.0 * 80.0 - 4.0 * FRAME_PI * 25.0) * 8.0)
  boxed(cap_box(model, "BasePlate").1, (150.0, -40.0, -8.0), (250.0, 40.0, 0.0))
}

///|
test "round_bolted_end_plate_has_the_analytic_volume" {
  let model = trim_model([
    plate_post(),
    mounting_plate(
      plate_pick(trim_model([plate_post()]), high=true),
      name="Flange",
      shape="{\"shape\":\"round\",\"diameter\":\"120\"}",
      holes="{\"pattern\":\"circle\",\"diameter\":\"10\",\"pitch_diameter\":\"90\",\"count\":6,\"angle\":\"15 deg\"}",
    ),
  ])
  let (v, b) = cap_box(model, "Flange")
  boxed(b, (140.0, -60.0, 300.0), (260.0, 60.0, 308.0))
  fit_same(v, FRAME_PI * (3600.0 - 6.0 * 25.0) * 8.0)
}

///|
test "plates_follow_frame_edits" {
  // the first part of `plates_follow_frame_edits_and_renames_and_survive_undo_and_reopen`
  let plate = mounting_plate(plate_pick(trim_model([plate_post()]), high=true))
  let model = trim_model([plate_post(height=450.0), plate])
  boxed(
    cap_box(model, "EndPlate").1,
    (150.0, -40.0, 450.0),
    (250.0, 40.0, 458.0),
  )
}

///|
test "plate_offsets_and_rotation_are_in_the_support_face_frame" {
  // The selected face's canonical frame is X/Y; offsets apply before the plate turns.
  let model = trim_model([
    plate_post(),
    mounting_plate(
      plate_pick(trim_model([plate_post()]), high=true),
      at=("2", "10", "20", "90 deg"),
    ),
  ])
  boxed(
    cap_box(model, "EndPlate").1,
    (170.0, -30.0, 302.0),
    (250.0, 70.0, 310.0),
  )
}

///|
test "invalid_plates_and_hole_patterns_are_refused" {
  let pick = plate_pick(trim_model([plate_post()]), high=true)
  let refused = (plate : String, why : String) => {
    step_fails(trim_model([plate_post(), plate]), 1, why)
  }
  let holes = (holes : String) => mounting_plate(pick, holes~)
  let ring = (count : Int32) => {
    holes(
      "{\"pattern\":\"circle\",\"diameter\":\"10\",\"pitch_diameter\":\"50\",\"count\":\{count},\"angle\":\"0\"}",
    )
  }
  let four = (more : String) => {
    holes("{\"pattern\":\"rectangle\",\"diameter\":\"10\",\{more}}")
  }
  let bounds = "plate lengths must be finite"
  refused(mounting_plate(pick, thickness="0"), bounds)
  refused(
    mounting_plate(
      pick,
      shape="{\"shape\":\"rectangle\",\"width\":\"-1\",\"height\":\"80\"}",
    ),
    bounds,
  )
  refused(
    mounting_plate(pick, at=("0", "0", "0", "1e20")),
    "plate angle must be finite",
  )
  refused(mounting_plate(pick, at=("1e20", "0", "0", "0")), bounds)
  refused(
    mounting_plate(
      pick,
      shape="{\"shape\":\"rectangle\",\"width\":\"100\",\"height\":\"80\",\"diameter\":\"100\"}",
    ),
    "damaged design",
  )
  refused(mounting_plate(pick, shape="{\"shape\":\"round\"}"), "")
  refused(ring(129), "2…128 holes")
  refused(ring(0), "2…128 holes")
  refused(four("\"pitch_x\":\"90\",\"pitch_y\":\"50\""), "strictly inside")
  refused(four("\"pitch_x\":\"5\",\"pitch_y\":\"50\""), "overlap or touch")
  refused(
    four("\"pitch_x\":\"70\",\"pitch_y\":\"50\",\"typo\":3"),
    "damaged design",
  )
}

///|
test "losing_the_support_face_never_attaches_a_plate_to_a_nearby_body" {
  let plate = mounting_plate(plate_pick(trim_model([plate_post()]), high=true))
  let block = "{\"id\":9,\"name\":\"Box\",\"type\":\"box\",\"suppressed\":false,\"operation\":\"new_body\",\"body_names\":[\"Replacement\"],\"corner\":[180,-20,0],\"length\":\"40\",\"width\":\"40\",\"height\":\"300\"}"
  let model = trim_model([block, plate])
  step_fails(model, 1, "plate support producer no longer exists")
  assert_true(model.own_bodies().iter().all(b => b.name != "EndPlate"))
}

///|
test "a_root_plate_follows_the_placement_of_its_support_occurrence" {
  // `a_root_plate_follows_later_rotation_and_translation_of_its_support_occurrence`: the post's component
  // moved by (100, 200, 300), then turned 90° about Z where the world has its origin and moved by
  // (10, 20, 30); the plate's plane was saved before the turn.
  let pick = plate_pick(trim_model([plate_post()]), high=true)
    .replace(old="[218.5,0,300]", new="[318.5,200,600]")
    .replace(old="\"origin\":[218.5,0,300]", new="\"origin\":[318.5,200,600]")
    .replace(old="\"component\":0", new="\"component\":1")
    .replace(old="\"path\":[]", new="\"path\":[7]")
  let model = (transform : String) => {
    Model::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":99,\"params\":[],\"components\":[{\"id\":1,\"name\":\"PostPart\",\"parent\":0}],\"occurrences\":[{\"id\":7,\"component\":1,\"parent\":0,\"name\":\"PostPart:1\",\"grounded\":false,\"transform\":\{transform}}],\"features\":[\{plate_post(more=",\"component\":1")},\{mounting_plate(pick)}]}",
      ),
    )
  }
  boxed(
    cap_box(
      model("[[1,0,0,0],[0,1,0,0],[0,0,1,0],[100,200,300,1]]"),
      "EndPlate",
    ).1,
    (250.0, 160.0, 600.0),
    (350.0, 240.0, 608.0),
  )
  // The original's box: the post's axis (300, 200) turns to (-200, 300), and by (10, 20) to (-190, 320).
  boxed(
    cap_box(
      model("[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[-190,120,330,1]]"),
      "EndPlate",
    ).1,
    (-230.0, 270.0, 630.0),
    (-150.0, 370.0, 638.0),
  )
}

///|
test "a_reused_name_in_the_same_frame_feature_does_not_steal_a_plate" {
  let plate = mounting_plate(plate_pick(trim_model([plate_post()]), high=true))
  // The line the plate was picked on makes the body `Other` now, and a new one `Post`.
  let frame = members_between(
    2,
    "Post",
    [
      (p3(200.0, 0.0, 0.0), p3(200.0, 0.0, 300.0)),
      (p3(400.0, 0.0, 0.0), p3(400.0, 0.0, 300.0)),
    ],
    profile=frame_square,
    more=",\"names\":{\"pair1\":\"Other\",\"pair2\":\"Post\"}",
  )
  let model = trim_model([frame, plate])
  step_fails(model, 1, "member identity changed")
}

///|
test "a_plate_can_attach_to_another_member_of_the_feature" {
  // `a_plate_can_attach_to_a_member_from_a_line_added_after_the_member_feature`
  let frame = members_between(
    2,
    "Post",
    [
      (p3(200.0, 0.0, 0.0), p3(200.0, 0.0, 300.0)),
      (p3(400.0, 0.0, 0.0), p3(400.0, 0.0, 300.0)),
    ],
    profile=frame_square,
  )
  let pick = plate_pick(
    trim_model([frame]),
    high=true,
    body="Post (2)",
    x=418.5,
    line="pair2",
  )
  let model = trim_model([frame, mounting_plate(pick)])
  boxed(
    cap_box(model, "EndPlate").1,
    (350.0, -40.0, 300.0),
    (450.0, 40.0, 308.0),
  )
}

///|
test "saved_plate_planes_cannot_silently_ignore_a_wrapped_offset" {
  let pick = plate_pick(trim_model([plate_post()]), high=true)
  let (head, tail) = (
    pick[:pick.find(",\"member\"").unwrap()].to_owned(),
    pick[pick.find(",\"member\"").unwrap():].to_owned(),
  )
  let plane = head.strip_prefix("\"plane\":").unwrap().to_owned()
  let wrapped = "\"plane\":{\"type\":\"offset\",\"base\":\{plane},\"distance\":\"10 mm\"}\{tail}"
  step_fails(
    trim_model([plate_post(), mounting_plate(wrapped)]),
    1,
    "direct persistent planar face",
  )
}

///|
test "a_mounting_plate_places_on_a_patterned_copy_of_a_frame_member" {
  let row = "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"suppressed\":false,\"features\":[],\"bodies\":[\"Post\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"200\"}}"
  let copies = trim_model([plate_post(), row])
  let pick = plate_pick(
    copies,
    high=true,
    body="Post (2)",
    x=418.5,
    member_=false,
  )
  let model = trim_model([
    plate_post(),
    row,
    mounting_plate(pick, name="CopyPlate"),
  ])
  boxed(
    cap_box(model, "CopyPlate").1,
    (350.0, -40.0, 300.0),
    (450.0, 40.0, 308.0),
  )
  // Without the pattern the copy is gone, and its plate with it.
  let left = trim_model([plate_post(), mounting_plate(pick, name="CopyPlate")])
  step_fails(left, 1, "plate support body no longer exists")
}
