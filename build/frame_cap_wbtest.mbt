// End caps. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by their names and with their
// numbers; a face is picked here as `face_pick` there does, by a point of its plane and the way it
// faces, and saved with the name it has.

///|
/// A pick of the face of `body` through `at` facing along `n`, as an End Cap saves it.
fn end_pick(
  model : Model,
  body : String,
  at : @values.Vec3,
  n : @values.Vec3,
  line~ : String,
  feature~ : Int32 = 2,
) -> String raise {
  let shape = body_named(model, body).shape
  let brep = brep_of(shape)
  let mut name : String? = None
  for i, face in brep.faces {
    if flat_side(face.surface) is Some((p, m)) &&
      looks_out(brep, face) is Some(forward) &&
      (if forward { m } else { -m }).normalized().unwrap().dot(n) > 0.999 &&
      (p - at).dot(n).abs() < 1.0e-6 {
      name = Some(shape.faces[i].name)
      break
    }
  }
  guard name is Some(name) else { fail("no such face on \{body}") }
  let plane = plane_from_normal(at, n).unwrap()
  let v = (p : @values.Vec3) => "[\{p.x},\{p.y},\{p.z}]"
  "{\"plane\":{\"type\":\"face\",\"name\":\"\{name}\",\"at\":\{v(at)},\"plane\":{\"origin\":\{v(plane.origin)},\"x_dir\":\{v(plane.x)},\"y_dir\":\{v(plane.y)}},\"anchor\":{\"author_path\":[],\"component\":0,\"coordinates\":[0,0],\"path\":[],\"x_axis\":[1,0],\"target\":{\"body\":\"\{body}\",\"certificate\":{\"kind\":\"lineage\"},\"name\":\"\{name}\",\"origin_feature\":\{feature},\"point\":\{v(at)}}}},\"member\":{\"feature\":\{feature},\"line\":\"\{line}\"}}"
}

///|
fn end_cap(id : Int32, ends : Array[String], sizes : String) -> String {
  "{\"id\":\{id},\"name\":\"Cap\{id}\",\"type\":\"frame_end_cap\",\"suppressed\":false,\"ends\":[\{ends.join(",")}],\{sizes}}"
}

///|
/// A 300 mm post up Z from the origin.
fn capped_post(
  profile : String,
  more~ : String = "",
  height~ : Double = 300.0,
) -> String {
  members_between(
    2,
    "Post",
    [(p3(0.0, 0.0, 0.0), p3(0.0, 0.0, height))],
    profile~,
    more~,
  )
}

///|
/// A design as text, features after the frame's added.
fn with_steps(design : Bytes, steps : Array[String]) -> Bytes raise {
  let text = @utf8.decode(design)
  guard text.strip_suffix("]}") is Some(head) else { fail("no design") }
  @utf8.encode("\{head},\{steps.join(",")}]}")
}

///|
fn cap_box(model : Model, name : String) -> (Double, Box) raise {
  all_made(model)
  fit_measure(body_named(model, name).shape)
}

///|
fn boxed(
  got : Box,
  lo : (Double, Double, Double),
  hi : (Double, Double, Double),
) -> Unit raise {
  if !(close3(got.lo, lo.0, lo.1, lo.2) && close3(got.hi, hi.0, hi.1, hi.2)) {
    fail(
      "from \{got.lo.x} \{got.lo.y} \{got.lo.z} to \{got.hi.x} \{got.hi.y} \{got.hi.z}",
    )
  }
}

///|
/// The ends of a post: its top at 300 and its bottom.
fn post_ends(
  post : String,
  x~ : Double = 18.5,
  y~ : Double = 0.0,
) -> (String, String) raise {
  let model = trim_model([post])
  (
    end_pick(model, "Post", p3(x, y, 300.0), p3(0.0, 0.0, 1.0), line="pair1"),
    end_pick(model, "Post", p3(x, y, 0.0), p3(0.0, 0.0, -1.0), line="pair1"),
  )
}

///|
test "an_end_cap_is_flush_with_the_outside_unless_offset" {
  let post = capped_post(frame_square)
  let (top, bottom) = post_ends(post)
  let model = trim_model([
    post,
    end_cap(3, [top], "\"thickness\":\"6\",\"chamfer\":\"0 mm\""),
    end_cap(
      4,
      [bottom],
      "\"thickness\":\"4\",\"ratio\":\"0.5\",\"chamfer\":\"0\"",
    ),
  ])
  // No offset: the plate is the profile's outside, 40 x 40, 6 thick, on top.
  let (v, b) = cap_box(model, "Post End Cap")
  fit_same(v, 40.0 * 40.0 * 6.0)
  boxed(b, (-20.0, -20.0, 300.0), (20.0, 20.0, 306.0))
  // The bottom end faces down: its cap hangs below the post, a 36 x 36 plate.
  let (_, b) = cap_box(model, "Post End Cap (2)")
  boxed(b, (-18.0, -18.0, -4.0), (18.0, 18.0, 0.0))
}

///|
/// The rectangle's frame with a cap on an end of one member.
fn capped_rectangle(
  corner : String,
  body : (Array[(String, Shape)]) -> String raise,
  at : @values.Vec3,
  n : @values.Vec3,
  sizes : String,
  line~ : String,
) -> (Model, String) raise {
  let plain = frame_design(
    frame_rectangle(),
    frame_square,
    ",\"corner\":\"\{corner}\"",
  )
  let model = Model::open(plain)
  let name = body(model.own_bodies().to_owned().map(b => (b.name, b.shape)))
  let end = end_pick(model, name, at, n, line~)
  (Model::open(with_steps(plain, [end_cap(3, [end], sizes)])), name)
}

///|
/// The body whose box holds the point and is longest along x, or along y.
fn long_side(made : Array[(String, Shape)], along_x : Bool) -> String raise {
  for one in made {
    let (_, b) = fit_measure(one.1)
    let size = b.hi - b.lo
    if along_x && size.x > 500.0 && b.hi.y < 100.0 {
      return one.0
    }
    if !along_x && size.y > 300.0 && b.hi.x < 100.0 {
      return one.0
    }
  }
  fail("no such member")
}

///|
test "an_end_cap_goes_on_a_butted_through_end" {
  for corner in ["butt", "auto"] {
    // The bottom member runs through: its start is cut square at x = -20, not at the line's end.
    let (model, name) = capped_rectangle(
      corner,
      made => long_side(made, true),
      p3(-20.0, -18.5, 0.0),
      p3(-1.0, 0.0, 0.0),
      "\"thickness\":\"6\",\"chamfer\":\"0\"",
      line="l1",
    )
    let (_, b) = cap_box(model, "\{name} End Cap")
    assert_true(
      (b.hi.x + 20.0).abs() < 1.0e-6 && (b.lo.x + 26.0).abs() < 1.0e-6,
    )
  }
}

///|
test "an_inward_end_cap_measures_a_member_as_cut" {
  let sized = (sizes : String) => {
    capped_rectangle(
      "butt",
      made => long_side(made, true),
      p3(-20.0, -18.5, 0.0),
      p3(-1.0, 0.0, 0.0),
      sizes,
      line="l1",
    ).0
  }
  // The 600 member is built 640 long (20 past each end): 620 fits, though its line is 600.
  all_made(
    sized("\"thickness\":\"620\",\"chamfer\":\"0\",\"direction\":\"inward\""),
  )
  step_fails(
    sized("\"thickness\":\"640\",\"chamfer\":\"0\",\"direction\":\"inward\""),
    2,
    "needs a longer member",
  )
  // The 400 member's end is butted against the bottom member.
  let (model, _) = capped_rectangle(
    "butt",
    made => long_side(made, false),
    p3(-18.5, 380.0, 0.0),
    p3(0.0, 1.0, 0.0),
    "\"thickness\":\"6\",\"chamfer\":\"0\",\"direction\":\"inward\"",
    line="l4",
  )
  step_fails(model, 2, "not an open end")
}

///|
test "an_end_cap_on_a_butted_or_coped_end_is_refused" {
  for one in [("butt", 380.0), ("coped_butt", 20.0), ("auto", 380.0)] {
    let (corner, at) = one
    // U's butted end faces up at y = 380; its cope face, flat on T's near face, down at y = 20.
    let n = if at > 200.0 { p3(0.0, 1.0, 0.0) } else { p3(0.0, -1.0, 0.0) }
    for direction in ["outward", "inward"] {
      let (model, _) = capped_rectangle(
        corner,
        made => long_side(made, false),
        p3(-18.5, at, 0.0),
        n,
        "\"thickness\":\"6\",\"chamfer\":\"0\",\"direction\":\"\{direction}\"",
        line="l4",
      )
      step_fails(model, 2, "not an open end")
    }
  }
}

///|
test "an_end_cap_on_a_mitred_end_is_refused" {
  let h = 0.5.sqrt()
  let (model, _) = capped_rectangle(
    "mitre",
    made => long_side(made, true),
    p3(-19.0, -19.0, 0.0),
    p3(-h, h, 0.0),
    "\"thickness\":\"6\",\"chamfer\":\"0\"",
    line="l1",
  )
  step_fails(model, 2, "not square")
}

///|
test "an_end_cap_made_while_another_is_suppressed_keeps_a_name_of_its_own" {
  let post = capped_post(frame_square)
  let (_, bottom) = post_ends(post)
  // the suppressed cap's name is among the design's reserved ones
  let text = "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":99,\"params\":[],\"reserved_body_names\":[\"Post End Cap\"],\"features\":[\{post},\{end_cap(4, [bottom], "\"thickness\":\"4\",\"chamfer\":\"0\"")}]}"
  let (_, b) = cap_box(Model::open(@utf8.encode(text)), "Post End Cap (2)")
  assert_true(b.hi.z < 1.0e-6)
}

///|
/// The volume of a cap on a post's top.
fn top_cap(
  profile : String,
  sizes : String,
  x~ : Double = 18.5,
  y~ : Double = 0.0,
) -> Double raise {
  let post = capped_post(profile)
  let (top, _) = post_ends(post, x~, y~)
  cap_box(trim_model([post, end_cap(3, [top], sizes)]), "Post End Cap").0
}

///|
fn top_refused(
  profile : String,
  sizes : String,
  why : String,
  x~ : Double = 18.5,
  y~ : Double = 0.0,
) -> Unit raise {
  let post = capped_post(profile)
  let (top, _) = post_ends(post, x~, y~)
  step_fails(trim_model([post, end_cap(3, [top], sizes)]), 1, why)
}

///|
test "end_cap_corner_chamfers_cut_each_corner" {
  // 36 x 36 less four 4 x 4 corner triangles.
  fit_same(
    top_cap(
      frame_square, "\"thickness\":\"5\",\"offset\":\"2\",\"chamfer\":\"4\"",
    ),
    (36.0 * 36.0 - 4.0 * 8.0) * 5.0,
  )
}

///|
test "end_cap_on_a_rounded_tube_keeps_the_rounding_less_the_inset" {
  // Outer radius 6 (twice the wall): inset 3 leaves 34 x 34 with corners of radius 3.
  let six = "\"thickness\":\"6\",\"ratio\":\"0.5\",\"chamfer\":"
  top_refused(frame_tube, six + "\"2\"", "at least the corner rounding")
  fit_same(
    top_cap(frame_tube, six + "\"0\""),
    (34.0 * 34.0 - (4.0 - FRAME_PI) * 9.0) * 6.0,
  )
  // A chamfer as long as the rounding cuts it away: four 3 x 3 triangles off the 34 square.
  fit_same(top_cap(frame_tube, six + "\"3\""), (34.0 * 34.0 - 4.0 * 4.5) * 6.0)
}

///|
test "an_end_cap_on_an_i_beam_closes_its_whole_end_square" {
  // An I-beam is open, so its cap is the 50 x 100 rectangle round it, in by 1: 48 x 98.
  let beam = "{\"kind\":\"i_beam\",\"height\":100,\"width\":50,\"web\":4.5,\"flange\":7}"
  let sizes = "\"thickness\":\"6\",\"offset\":\"1\",\"chamfer\":"
  fit_same(top_cap(beam, sizes + "\"0\"", x=0.0), 48.0 * 98.0 * 6.0)
  // A 2 mm chamfer cuts the rectangle's four corners.
  fit_same(
    top_cap(beam, sizes + "\"2\"", x=0.0),
    (48.0 * 98.0 - 4.0 * 2.0) * 6.0,
  )
  // An inset of half the beam's width leaves no plate.
  top_refused(
    beam,
    "\"thickness\":\"6\",\"offset\":\"25\",\"chamfer\":\"0\"",
    "leaves no plate",
    x=0.0,
  )
}

///|
test "an_inward_end_cap_cuts_the_member_back" {
  let post = capped_post(frame_round)
  let (top, _) = post_ends(post)
  let model = trim_model([
    post,
    end_cap(
      3,
      [top],
      "\"thickness\":\"4\",\"ratio\":\"0.5\",\"chamfer\":\"0\",\"direction\":\"inward\"",
    ),
  ])
  let ring = FRAME_PI * (400.0 - 289.0)
  let (v, b) = cap_box(model, "Post")
  fit_same(v, ring * 296.0)
  assert_true((b.hi.z - 296.0).abs() < 1.0e-6)
  // Radius 20 less an inset of 2, 4 thick, flush with the old end.
  let (v, b) = cap_box(model, "Post End Cap")
  fit_same(v, FRAME_PI * 18.0 * 18.0 * 4.0)
  assert_true(
    (b.lo.z - 296.0).abs() < 1.0e-6 && (b.hi.z - 300.0).abs() < 1.0e-6,
  )
}

///|
test "an_inward_end_cap_cuts_a_member_in_a_placed_component_where_it_stands" {
  // The post in a component placed 50 along Y, capped from the top of the design. There the body is moved
  // into the component by `body_components`, which this port reads for imported bodies only; here the
  // frame itself is the component's.
  let post = capped_post(frame_square)
  let (top, _) = post_ends(post)
  let top = top
    .replace_all(old="[18.5,0,300]", new="[18.5,50,300]")
    .replace(old="\"component\":0", new="\"component\":1")
    .replace(old="\"path\":[]", new="\"path\":[7]")
  let post = capped_post(frame_square, more=",\"component\":1")
  let cap = end_cap(
    3,
    [top],
    "\"thickness\":\"4\",\"chamfer\":\"0\",\"direction\":\"inward\"",
  )
  let model = Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":99,\"params\":[],\"components\":[{\"id\":1,\"name\":\"Holder\",\"parent\":0}],\"occurrences\":[{\"id\":7,\"component\":1,\"parent\":0,\"name\":\"Holder:1\",\"grounded\":false,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,50,0,1]]}],\"features\":[\{post},\{cap}]}",
    ),
  )
  all_made(model)
  let post = body_named(model, "Post")
  let (v, b) = fit_measure(post.shape)
  boxed(b, (-20.0, -20.0, 0.0), (20.0, 20.0, 296.0))
  fit_same(v, (1600.0 - 34.0 * 34.0) * 296.0)
  let (_, b) = cap_box(model, "Post End Cap")
  boxed(b, (-20.0, 30.0, 296.0), (20.0, 70.0, 300.0))
}

///|
test "an_end_added_before_a_kept_end_leaves_that_cap_its_name" {
  // and with it `an_end_cap_edit_that_drops_an_end_keeps_each_remaining_cap_its_name`
  let post = capped_post(frame_square)
  let (top, bottom) = post_ends(post)
  let names = (ends : Array[String], stored : String) => {
    let model = trim_model([
      post,
      end_cap(
        3,
        ends,
        "\"thickness\":\"6\",\"chamfer\":\"0\",\"body_names\":[\{stored}]",
      ),
    ])
    all_made(model)
    model
  }
  let both = names([top, bottom], "\"\",\"Post End Cap\"")
  assert_true(cap_box(both, "Post End Cap").1.hi.z < 1.0e-6)
  assert_true(cap_box(both, "Post End Cap (2)").1.lo.z > 299.0)
  let left = names([bottom], "\"Post End Cap (2)\"")
  assert_true(cap_box(left, "Post End Cap (2)").1.hi.z < 1.0e-6)
}

///|
test "end_caps_follow_member_edits" {
  // The first half of `end_caps_follow_member_edits_renames_undo_and_reopen`: caps saved on a
  // 40 x 40 post stay on its ends as it becomes 60 x 40, and as it grows.
  let (top, bottom) = post_ends(capped_post(frame_square))
  let wide = "{\"kind\":\"rect_tube\",\"width\":60,\"height\":40,\"wall\":3,\"outer_radius\":0}"
  let cap = end_cap(
    3,
    [top, bottom],
    "\"thickness\":\"6\",\"ratio\":\"0.5\",\"chamfer\":\"0\"",
  )
  let model = trim_model([capped_post(wide), cap])
  let (v, b) = cap_box(model, "Post End Cap")
  fit_same(v, 54.0 * 34.0 * 6.0)
  assert_true(close3(b.lo, -27.0, -17.0, 300.0))
  assert_true(cap_box(model, "Post End Cap (2)").1.lo.z < -5.9)
  let model = trim_model([capped_post(wide, height=350.0), cap])
  assert_true(close3(cap_box(model, "Post End Cap").1.lo, -27.0, -17.0, 350.0))
}

///|
test "end_caps_refuse_bad_picks_and_values" {
  let post = capped_post(frame_square)
  let plain = trim_model([post])
  let up = p3(0.0, 0.0, 1.0)
  let pick = (at, n) => end_pick(plain, "Post", at, n, line="pair1")
  let top = pick(p3(18.5, 0.0, 300.0), up)
  let side = pick(p3(20.0, 0.0, 150.0), p3(1.0, 0.0, 0.0))
  // The same end face picked at another point on it is still the same end.
  let again = pick(p3(0.0, 18.5, 300.0), up)
  let six = "\"thickness\":\"6\",\"chamfer\":\"0\""
  let refused = (ends : Array[String], sizes : String, why : String) => {
    step_fails(trim_model([post, end_cap(3, ends, sizes)]), 1, why)
  }
  refused([side], six, "not an end")
  refused([top, top], six, "twice")
  refused([top, again], six, "twice")
  refused([again, again], six + ",\"direction\":\"inward\"", "twice")
  refused([], six, "at least one")
  refused([top], six + ",\"offset\":\"20\"", "leaves no plate")
  refused([top], six + ",\"ratio\":\"4\"", "leaves no plate")
  refused([top], six + ",\"offset\":\"1\",\"ratio\":\"0.5\"", "not both")
  refused([top], "\"thickness\":\"6\",\"chamfer\":\"25\"", "too large")
  refused([top], "\"thickness\":\"-1\",\"chamfer\":\"0\"", "thickness")
  refused([top], "\"thickness\":\"0\",\"chamfer\":\"0\"", "thickness")
  refused([top], six + ",\"ratio\":\"-1\"", "ratio")
  refused(
    [top],
    "\"thickness\":\"300\",\"offset\":\"0\",\"chamfer\":\"0\",\"direction\":\"inward\"",
    "longer member",
  )
  let block = "{\"id\":5,\"name\":\"Block\",\"type\":\"box\",\"suppressed\":false,\"operation\":\"new_body\",\"body_names\":[\"Block\"],\"corner\":[100,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\"}"
  let on_block = end_pick(
    trim_model([post, block]),
    "Block",
    p3(105.0, 5.0, 10.0),
    up,
    line="pair1",
    feature=5,
  )
  step_fails(
    trim_model([post, block, end_cap(6, [on_block], six)]),
    2,
    "not on a frame member",
  )
  // An angle is open too: its cap is the 40 x 40 square round it, in by 1 (half of 2).
  fit_same(
    top_cap(
      "{\"kind\":\"angle\",\"width\":40,\"height\":40,\"thickness\":4}",
      "\"thickness\":\"2\",\"ratio\":\"0.5\",\"chamfer\":\"0\"",
      x=-18.0,
      y=-19.0,
    ),
    38.0 * 38.0 * 2.0,
  )
}

///|
/// A frame design with a cap of 6 on one end of one of its bodies.
fn capped_frame(
  design : Bytes,
  body : String,
  at : @values.Vec3,
  n : @values.Vec3,
  line~ : String,
) -> Model raise {
  let end = end_pick(Model::open(design), body, at, n, line~)
  Model::open(
    with_steps(design, [
      end_cap(3, [end], "\"thickness\":\"6\",\"chamfer\":\"0\""),
    ]),
  )
}

///|
test "end_cap_goes_on_a_pieces_line_end_and_not_its_cut_end" {
  let plus = frame_design(
    [fl("h", 0.0, 0.0, 400.0, 0.0), fl("v", 200.0, -100.0, 200.0, 100.0)],
    frame_square,
    ",\"corner\":\"auto\",\"names\":{\"h\":\"H\",\"v\":\"V\"}",
  )
  // On its line's end: the profile's outside, 40 × 40, 6 thick, beyond y = 100.
  let model = capped_frame(
    plus,
    "V · H",
    p3(218.5, 100.0, 0.0),
    p3(0.0, 1.0, 0.0),
    line="v>h",
  )
  boxed(
    cap_box(model, "V · H End Cap").1,
    (180.0, 100.0, -20.0),
    (220.0, 106.0, 20.0),
  )
  // Its cut end at the crossing is fitted to h: not an open end.
  let model = capped_frame(
    plus,
    "V · H",
    p3(218.5, 20.0, 0.0),
    p3(0.0, -1.0, 0.0),
    line="v>h",
  )
  step_fails(model, 2, "not an open end")
}

///|
test "an_end_cap_on_the_third_member_fitted_at_a_point_is_refused" {
  let tee = [
    fl("l1", 0.0, 0.0, 300.0, 0.0),
    fl("l2", 300.0, 0.0, 600.0, 0.0),
    fl("up", 300.0, 0.0, 300.0, 300.0),
  ]
  for corner in ["mitre", "butt", "coped_butt"] {
    let model = capped_frame(
      frame_design(
        tee,
        frame_square,
        ",\"corner\":\"\{corner}\",\"names\":{\"up\":\"Up\"}",
      ),
      "Up",
      p3(281.5, 20.0, 0.0),
      p3(0.0, -1.0, 0.0),
      line="up",
    )
    step_fails(model, 2, "not an open end")
  }
}

///|
test "an_end_cap_on_an_overlap_pieces_cut_end_is_refused" {
  // A brace between points crossing a rail: its later piece runs from its cut at the rail's face y = 20 to
  // its line's end y = 200.
  let frame = members_between(
    2,
    "T",
    [
      (p3(0.0, 0.0, 0.0), p3(600.0, 0.0, 0.0)),
      (p3(300.0, -200.0, 0.0), p3(300.0, 200.0, 0.0)),
    ],
    profile=frame_square,
    more=",\"corner\":\"auto\"",
  )
  let plain = trim_model([frame])
  let capped = (body, at, n, line) => {
    let end = end_pick(plain, body, at, n, line~)
    trim_model([
      frame,
      end_cap(3, [end], "\"thickness\":\"6\",\"chamfer\":\"0\""),
    ])
  }
  let y = p3(0.0, 1.0, 0.0)
  let model = capped("T (2) · T", p3(318.5, 200.0, 0.0), y, "pair2>pair1")
  boxed(
    cap_box(model, "T (2) · T End Cap").1,
    (280.0, 200.0, -20.0),
    (320.0, 206.0, 20.0),
  )
  step_fails(
    capped("T (2) · T", p3(318.5, 20.0, 0.0), -y, "pair2>pair1"),
    1,
    "not an open end",
  )
  step_fails(
    capped("T (2)", p3(318.5, -20.0, 0.0), y, "pair2"),
    1,
    "not an open end",
  )
}

///|
test "an_end_cap_follows_a_turned_member" {
  let post = capped_post(frame_square)
  let (top, _) = post_ends(post)
  let model = trim_model([
    post,
    end_cap(3, [top], "\"thickness\":\"6\",\"chamfer\":\"0\""),
    turn_of(4, "30 deg"),
  ])
  let post = cap_box(model, "Post").1
  let cap = cap_box(model, "Post End Cap").1
  // Turned 30°, the 40 × 40 section spans 20 (cos 30° + sin 30°) each side in X and Y.
  let half = 20.0 * (3.0.sqrt() / 2.0 + 0.5)
  boxed(post, (-half, -half, 0.0), (half, half, 300.0))
  boxed(cap, (-half, -half, 300.0), (half, half, 306.0))
}

///|
test "an_end_cap_on_a_removed_member_reports_a_broken_reference" {
  let of = lines => members_between(2, "Post", lines, profile=frame_square)
  let upright = (p3(600.0, 0.0, 0.0), p3(600.0, 0.0, 400.0))
  let rail = (p3(0.0, 0.0, 0.0), p3(600.0, 0.0, 0.0))
  let both = of([upright, rail])
  let top = end_pick(
    trim_model([both]),
    "Post",
    p3(618.5, 0.0, 400.0),
    p3(0.0, 0.0, 1.0),
    line="pair1",
  )
  let left = of([rail]).replace(old="\"id\":\"pair1\"", new="\"id\":\"pair2\"")
  let model = trim_model([
    left,
    end_cap(3, [top], "\"thickness\":\"6\",\"chamfer\":\"0\""),
  ])
  match model.features()[1].outcome {
    Failed(_) => ()
    _ => fail("the End Cap shows no broken reference")
  }
}

///|
test "a_continuous_straight_member_rotates_about_its_profile_centre_and_keeps_its_cap" {
  // The cap's half; the member's is in `frame_paths_wbtest.mbt`.
  let post = "\"curves\":[],\"points\":[],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"fit\":[[0,0,0],[0,0,300]],\"pts\":[[0,0,0],[0,0,300]]}]"
  let frame = "\"continuous\":true,\"lines\":[\"w1\"],\"anchor\":\"bottom_left\",\"body_name\":\"Post\""
  let turn = ",{\"id\":3,\"name\":\"Rotate\",\"type\":\"frame_member_turn\",\"suppressed\":false,\"member\":{\"feature\":2,\"line\":\"$path\"},\"angle\":\"45 deg\"}"
  let turned = stock_model(post, frame_square, frame, after=turn)
  let c = stock_mass(brep_of(body_named(turned, "Post").shape)).1
  let r = 18.5 / 2.0.sqrt()
  let top = end_pick(
    turned,
    "Post",
    p3(c.x + r, c.y + r, 300.0),
    p3(0.0, 0.0, 1.0),
    line="$path",
  )
  let model = stock_model(
    post,
    frame_square,
    frame,
    after="\{turn},\{end_cap(4, [top], "\"thickness\":\"6\",\"chamfer\":\"0\"")}",
  )
  let (v, b) = cap_box(model, "Post End Cap")
  fit_same(v, 40.0 * 40.0 * 6.0)
  assert_true((b.hi.x - b.lo.x - 40.0 * 2.0.sqrt()).abs() < 1.0e-9 * 57.0)
  let m = stock_mass(brep_of(body_named(model, "Post End Cap").shape)).1
  assert_true(close3(m, c.x, c.y, 303.0))
}
