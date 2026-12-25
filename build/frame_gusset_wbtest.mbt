// Gussets. The tests are `crates/engine/src/cmd/frame_tests.rs`'s (`gusset_…`), by their names and with
// their numbers.

///|
fn joint_box(
  id : Int32,
  name : String,
  corner : String,
  sizes : (String, String, String),
) -> String {
  "{\"id\":\{id},\"name\":\"\{name} feature\",\"type\":\"box\",\"suppressed\":false,\"body_names\":[\"\{name}\"],\"corner\":\{corner},\"length\":\"\{sizes.0}\",\"width\":\"\{sizes.1}\",\"height\":\"\{sizes.2}\",\"operation\":\"new_body\"}"
}

///|
/// Perpendicular faces with room for an 80 × 100 mm plate.
fn joint_boxes(post_length~ : String = "40") -> Array[String] {
  [
    joint_box(2, "Post", "[-20,-20,0]", (post_length, "40", "300")),
    joint_box(3, "Rail", "[20,-20,0]", ("300", "40", "40")),
  ]
}

///|
fn joint_support(
  model : Model,
  body : String,
  at : @values.Vec3,
  n : @values.Vec3,
  feature : Int32,
  member_~ : Bool = false,
) -> String raise {
  let text = end_pick(model, body, at, n, line="pair1", feature~)
  if member_ {
    return text
  }
  "\{text[:text.find(",\"member\"").unwrap()]},\"member\":null}"
}

///|
/// The post's side first and the rail's top second, so the joint runs along -Y.
fn joint_supports(
  model : Model,
  member_~ : Bool = false,
) -> (String, String) raise {
  (
    joint_support(
      model,
      "Post",
      p3(20.0, 0.0, 100.0),
      p3(1.0, 0.0, 0.0),
      2,
      member_~,
    ),
    joint_support(
      model,
      "Rail",
      p3(100.0, 0.0, 40.0),
      p3(0.0, 0.0, 1.0),
      3,
      member_~,
    ),
  )
}

///|
fn gusset_of(
  supports : (String, String),
  id~ : Int32 = 7,
  name~ : String = "\"Gusset\"",
  legs~ : (String, String) = ("80", "100"),
  thickness~ : String = "6",
  relief~ : String = "0 mm",
  clip~ : String = "0 mm",
  offset~ : String = "0 mm",
  placement~ : String = "center",
) -> String {
  "{\"id\":\{id},\"name\":\"Gusset\{id}\",\"type\":\"frame_gusset\",\"suppressed\":false,\"body_names\":[\{name}],\"supports\":[\{supports.0},\{supports.1}],\"leg1\":\"\{legs.0}\",\"leg2\":\"\{legs.1}\",\"thickness\":\"\{thickness}\",\"relief\":\"\{relief}\",\"clip\":\"\{clip}\",\"offset\":\"\{offset}\",\"placement\":\"\{placement}\"}"
}

///|
fn near_volume(got : Double, want : Double) -> Unit raise {
  if !((got - want).abs() <= want.abs() * 1.0e-7) {
    fail("\{got}, not \{want}")
  }
}

///|
test "gusset_triangle_and_clipped_relief_have_analytic_volumes" {
  let boxes = joint_boxes()
  let supports = joint_supports(trim_model(boxes))
  for x in [(0.0, 0.0), (10.0, 0.0), (0.0, 10.0), (10.0, 10.0)] {
    let (r, c) = x
    let model = trim_model(
      [..boxes, gusset_of(supports, relief="\{r}", clip="\{c}")],
    )
    near_volume(
      cap_box(model, "Gusset").0,
      (80.0 * 100.0 / 2.0 - r * r / 2.0 - c * c / 2.0 * 180.0 / 16400.0.sqrt()) *
      6.0,
    )
    assert_eq(model.own_bodies().length(), 3)
  }
}

///|
test "gusset_without_a_body_name_is_named_gusset" {
  let boxes = joint_boxes()
  let supports = joint_supports(trim_model(boxes))
  let model = trim_model(
    [..boxes, gusset_of(supports, name=""), gusset_of(supports, id=8, name="")],
  )
  all_made(model)
  assert_true(has_body(model, "Gusset"))
  assert_true(has_body(model, "Gusset (2)"))
}

///|
test "gusset_thickness_placement_and_offset_have_predictable_bounds" {
  let boxes = joint_boxes()
  let supports = joint_supports(trim_model(boxes))
  for
    x in [
      ("center", -8.0, -2.0),
      ("positive", -11.0, -5.0),
      ("negative", -5.0, 1.0),
    ] {
    let model = trim_model(
      [..boxes, gusset_of(supports, placement=x.0, offset="5")],
    )
    boxed(cap_box(model, "Gusset").1, (20.0, x.1, 40.0), (120.0, x.2, 120.0))
  }
}

///|
test "gusset_follows_support_edits" {
  let supports = joint_supports(trim_model(joint_boxes()))
  let model = trim_model([..joint_boxes(post_length="60"), gusset_of(supports)])
  let (volume, at) = cap_box(model, "Gusset")
  boxed(at, (40.0, -3.0, 40.0), (140.0, 3.0, 120.0))
  near_volume(volume, 24000.0)
}

///|
test "gusset_refuses_bad_geometry_atomically" {
  let boxes = joint_boxes()
  let supports = joint_supports(trim_model(boxes))
  let sizes = "gusset sizes must be 0.01…1e6 mm"
  let contact = "gusset contact must fit entirely on both selected faces"
  for
    x in [
      (gusset_of(supports, legs=("-1", "100")), sizes),
      (gusset_of(supports, legs=("80", "400")), contact),
      (gusset_of(supports, thickness="41"), contact),
      (gusset_of(supports, offset="100"), contact),
      (gusset_of(supports, relief="80"), "relief and clipping"),
      (gusset_of(supports, clip="80"), "relief and clipping"),
      (gusset_of(supports, placement="elsewhere"), "placement"),
      (gusset_of(supports, legs=("1e99 mm", "100")), sizes),
      (
        gusset_of((supports.0, supports.0)),
        "select two different support faces",
      ),
    ] {
    let model = trim_model([..boxes, x.0])
    step_fails(model, 2, x.1)
    assert_eq(model.own_bodies().length(), 2)
  }
}

///|
test "gusset_contact_detects_a_hole_between_its_endpoints" {
  let boxes = joint_boxes()
  let supports = joint_supports(trim_model(boxes))
  let drill = "{\"id\":4,\"name\":\"Drill\",\"type\":\"cylinder\",\"suppressed\":false,\"body_names\":[],\"base\":[70,0,0],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"60\",\"operation\":\"cut\",\"targets\":[\"Rail\"]}"
  let model = trim_model([..boxes, drill, gusset_of(supports)])
  step_fails(model, 3, "gusset contact must fit entirely")
}

///|
test "gusset_tracks_frame_member_profile_edits" {
  let member_ = (id : Int32, name : String, width : Int32, a, b) => {
    members_between(
      id,
      name,
      [(a, b)],
      profile="{\"kind\":\"rect_tube\",\"width\":\{width},\"height\":40,\"wall\":3,\"outer_radius\":0}",
    )
  }
  let post = (w : Int32) => {
    member_(2, "Post", w, p3(0.0, 0.0, 0.0), p3(0.0, 0.0, 300.0))
  }
  let rail = member_(3, "Rail", 40, p3(20.0, 0.0, 20.0), p3(320.0, 0.0, 20.0))
  let supports = joint_supports(trim_model([post(40), rail]), member_=true)
  let model = trim_model([post(60), rail, gusset_of(supports)])
  let (volume, at) = cap_box(model, "Gusset")
  assert_true(close3(at.lo, 30.0, -3.0, 40.0))
  near_volume(volume, 24000.0)
  // A saved line isn't replaced by another one.
  let other = supports.0.replace(old="\"pair1\"", new="\"a different line\"")
  step_fails(
    trim_model([post(40), rail, gusset_of((other, supports.1))]),
    2,
    "gusset support's member identity changed",
  )
}

///|
test "gusset_nonorthogonal_faces_use_the_actual_included_angle" {
  let post = joint_box(2, "Post", "[-40,-20,-100]", ("40", "40", "400"))
  let c = @det.cos(@values.TAU / 12.0)
  // the rail turned 30° down about Y
  let rail = "{\"id\":3,\"name\":\"Rail feature\",\"type\":\"frame_member\",\"suppressed\":false,\"profile\":{\"source\":\"library\",\"profile\":{\"kind\":\"bar\",\"width\":40,\"height\":40}},\"section_face_order\":true,\"body_name\":\"Rail\",\"pairs\":[{\"id\":\"pair1\",\"a\":{\"type\":\"point\",\"p\":[\{-20.0 * c - 10.0},0,\{-20.0 * c + 10.0}]},\"b\":{\"type\":\"point\",\"p\":[\{300.0 * c - 10.0},0,\{-150.0 - 20.0 * c}]}}],\"next_pair\":2}"
  let model = trim_model([post, rail])
  let supports = (
    joint_support(model, "Post", p3(0.0, 0.0, 100.0), p3(1.0, 0.0, 0.0), 2),
    joint_support(
      model,
      "Rail",
      p3(100.0 * c, 0.0, -50.0),
      p3(0.5, 0.0, c),
      3,
      member_=true,
    ),
  )
  let made = trim_model([post, rail, gusset_of(supports)])
  near_volume(cap_box(made, "Gusset").0, 24000.0 * c)
}

///|
test "a gusset on a face with an elliptical edge is refused as the app does" {
  let boxes = joint_boxes()
  let supports = joint_supports(trim_model(boxes))
  let drill = "{\"id\":4,\"name\":\"Drill\",\"type\":\"cylinder\",\"suppressed\":false,\"body_names\":[],\"base\":[220,0,-10],\"axis\":[0.4,0,1],\"radius\":\"5\",\"height\":\"90\",\"operation\":\"cut\",\"targets\":[\"Rail\"]}"
  let model = trim_model([..boxes, drill, gusset_of(supports)])
  step_fails(model, 3, "a gusset on a face bounded by a free-form spline edge")
}
