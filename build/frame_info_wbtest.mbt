// What a design tells of its frame members. SolidCraft has nothing of the kind, so the expected values are worked
// out by hand.

///|
fn told(model : Model, body : String) -> MemberInfo raise {
  guard model.frame_member_info(body) is Some(info) else {
    fail("\{body} is no member")
  }
  info
}

///|
fn as_long(length : Double?, want : Double) -> Unit raise {
  guard length is Some(l) && (l - want).abs() < 1.0e-6 else {
    fail("\{length.unwrap_or(-1.0)} long, not \{want}")
  }
}

///|
test "a_capped_post_tells_its_section_length_and_cap" {
  let post = capped_post(frame_square)
  let (top, bottom) = post_ends(post)
  let sizes = "\"thickness\":\"6\",\"chamfer\":\"0\",\"direction\":\"inward\""
  let model = trim_model([post, end_cap(3, [top], sizes)])
  all_made(model)
  let info = told(model, "Post")
  assert_eq((info.feature, info.line, info.bent), (2UL, "pair1", false))
  // the inward cap takes its thickness off the member
  as_long(info.length, 294.0)
  assert_true(info.start.cut == Square && info.end.cut == Square)
  assert_eq(info.start.parts.length(), 0)
  assert_true(info.end.parts == ["Post End Cap"])
  assert_true(model.frame_member_info("Post End Cap") is None)
  // the bottom is free, the top's face is where the cap now begins
  let ask = (end : String, plate : Bool) => {
    model.frame_end_refusal(
      @json.parse(end) catch {
        _ => Json::null()
      },
      plate~,
    )
  }
  assert_true(ask(bottom, false) is None)
  assert_true(ask(bottom, true) is None)
  assert_true(ask(top, false) is Some(_))
}

///|
test "a_mitred_rectangle_is_two_and_two" {
  let sides = [
    fl("l1", 0.0, 0.0, 600.0, 0.0),
    fl("l2", 600.0, 0.0, 600.0, 400.0),
    fl("l3", 600.0, 400.0, 0.0, 400.0),
    fl("l4", 0.0, 400.0, 0.0, 0.0),
  ]
  let model = Model::open(
    frame_design(sides, frame_square, ",\"corner\":\"mitre\""),
  )
  all_made(model)
  let lines = model.cut_list()
  assert_eq(lines.length(), 2)
  for k, want in [640.0, 440.0] {
    as_long(lines[k].length, want)
    assert_eq(lines[k].bodies.length(), 2)
    guard lines[k].start is Mitred(a) && lines[k].end is Mitred(b) else {
      fail("not mitred")
    }
    assert_true((a - 45.0).abs() < 1.0e-9 && (b - 45.0).abs() < 1.0e-9)
  }
  let first = lines[0].bodies[0]
  let met = model.members_at(first, true)
  assert_eq(met.length(), 1)
  assert_true(met[0] == lines[1].bodies[0])
}

///|
test "a_coped_tube_says_so_and_names_its_mate" {
  let model = coped_joint("40", along_y)
  let tube = told(model, "Tube")
  assert_true(tube.start.cut == Coped && tube.end.cut == Square)
  // equal tubes at a right angle: the saddle's tips lie on the mate's axis
  as_long(tube.length, 200.0)
  assert_eq(model.cut_list().length(), 2)
  assert_eq(model.members_at("Tube", true).length(), 0)
}
