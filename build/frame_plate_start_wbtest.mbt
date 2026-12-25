// The tests of `crates/engine/src/cmd/frame_tests.rs` on what `frame.end_plate` makes of its picks.

///|
let start_beam : String = "{\"kind\":\"i_beam\",\"height\":\"100\",\"width\":\"50\",\"web\":\"4.5\",\"flange\":\"7\"}"

///|
/// The square post and `Post2` of the beam, 300 up Z at x = 200 (`two_posts`).
fn two_posts() -> Array[String] {
  [
    capped_post(frame_square),
    members_between(
      5,
      "Post2",
      [(p3(200.0, 0.0, 0.0), p3(200.0, 0.0, 300.0))],
      profile=start_beam,
    ),
  ]
}

///|
fn start_pick(text : String) -> Json raise {
  @json.parse(text)
}

///|
test "end_plate_refusal_says_why_a_pick_would_be_left_out" {
  let posts = two_posts()
  let model = trim_model(posts)
  let (top, bottom) = post_ends(posts[0])
  let up = p3(0.0, 0.0, 1.0)
  let beam_top = end_pick(
    model,
    "Post2",
    p3(200.0, 0.0, 300.0),
    up,
    line="pair1",
    feature=5,
  )
  let side = end_pick(
    model,
    "Post",
    p3(20.0, 0.0, 150.0),
    p3(1.0, 0.0, 0.0),
    line="pair1",
  )
  let ends = [top, bottom, top, beam_top, side].map(start_pick)
  let start = model.end_plate_start(ends)
  assert_eq(start.mark, "EP-1")
  assert_true(start.fitted == [0, 1])
  guard start.left_out is [(2, twice), (3, other), (4, no_end)] else {
    fail("left out \{start.left_out.length()}")
  }
  assert_eq(twice, "this end is picked twice")
  assert_true(other.contains("I-Beam") && other.contains("Rect Tube"))
  assert_true(no_end.contains("not an end of the member"))
  // The 80 by 80 plate a 40 tube gets.
  assert_true(start.plate(10.0) == Some(("-40 mm", "40 mm", "-40 mm", "40 mm")))
  // The variant with its dimensions as plain numbers, as a step takes it.
  guard start.variant is Some(variant) else { fail("no variant") }
  let plate = plate_box(40.0, 10.0)
  let made = connector(9, [], plate, profile=frame_square).replace(
    old="\"ends\":[]",
    new="\"ends\":[\{numbered_end(top, 1)}]",
  )
  let at = made.find("\"variant\":").unwrap()
  let to = made.find(",\"ends\":").unwrap()
  let step = "\{made[:at]}\"variant\":\{variant.stringify()}\{made[to:]}"
  let plated = trim_model([..posts, step])
  all_made(plated)
  assert_true(has_body(plated, "EP-1.1"))
  // The end is EP-1's now, but for EP-1 itself, which keeps to its own profile.
  let cut = end_pick(plated, "Post", p3(18.5, 0.0, 290.0), up, line="pair1")
  let cut = plated.end_plate_start([start_pick(cut)])
  assert_eq(cut.mark, "EP-2")
  assert_true(cut.left_out == [(0, "this end already has EP-1")])
  assert_true(cut.variant is None && cut.plate(0.0) is None)
}

///|
fn numbered_end(end : String, number : Int32) -> String {
  "\{end.strip_suffix("}").unwrap_or("")},\"number\":\{number}}"
}

///|
test "an_outward_type_may_take_its_own_ends_again" {
  let posts = two_posts()
  let (top, _) = post_ends(posts[0])
  let model = trim_model(
    [
      ..posts,
      connector(
        9,
        [numbered_end(top, 1)],
        plate_box(40.0, 10.0),
        profile=frame_square,
        direction="outward",
      ),
    ],
  )
  all_made(model)
  let up = p3(0.0, 0.0, 1.0)
  let beam_top = end_pick(
    model,
    "Post2",
    p3(200.0, 0.0, 300.0),
    up,
    line="pair1",
    feature=5,
  )
  let top = start_pick(top)
  let other = model.end_plate_start([top])
  assert_true(other.left_out == [(0, "this end already has EP-1")])
  let own = model.end_plate_start([top], except=9)
  assert_true(own.fitted == [0] && own.left_out.is_empty())
  let beam = model.end_plate_start([start_pick(beam_top)], except=9)
  assert_true(beam.left_out[0].1.contains("I-Beam"))
}

///|
test "an_inward_default_plate_covers_each_ends_section" {
  let corner = members_between(
    2,
    "L",
    [
      (p3(0.0, 0.0, 0.0), p3(400.0, 0.0, 0.0)),
      (p3(0.0, 0.0, 0.0), p3(0.0, 300.0, 0.0)),
    ],
    profile=frame_square,
    more=",\"corner\":\"mitre\"",
  )
  let model = trim_model([corner])
  all_made(model)
  let r = 0.5.sqrt()
  let names = model.own_bodies().map(b => b.name)
  let a = end_pick(
    model,
    names[0],
    p3(18.5, 18.5, 0.0),
    p3(-r, r, 0.0),
    line="pair1",
  )
  let b = end_pick(
    model,
    names[1],
    p3(18.5, 18.5, 0.0),
    p3(r, -r, 0.0),
    line="pair2",
  )
  let middle = (start : PlateStart, depth : Double, k : Int32) => {
    let mut low = @double.infinity
    let mut high = @double.neg_infinity
    for q in start.sections(depth)[k][0] {
      low = fmin(low, q.x)
      high = fmax(high, q.x)
    }
    (low + high) / 2.0
  }
  let one = model.end_plate_start([start_pick(a)])
  assert_true(middle(one, 0.0, 0).abs() < 1.0e-6)
  let ten = middle(one, 10.0, 0)
  assert_true((ten.abs() - 10.0).abs() < 1.0e-6)
  assert_true((middle(one, 22.0, 0) - 2.2 * ten).abs() < 1.0e-6)
  let both = model.end_plate_start([a, b].map(start_pick))
  assert_true(both.fitted == [0, 1])
  assert_true((middle(both, 22.0, 0) - middle(both, 22.0, 1)).abs() > 40.0)
  // 40·√2 long sections 22 to either side of the middle, and 20 all round.
  let long = 20.0 * 2.0.sqrt() + 22.0 + 20.0
  guard both.plate(22.0) is Some((x0, x1, y0, y1)) else { fail("no plate") }
  let number = (t : String) => {
    @string.parse_double(t.strip_suffix(" mm").unwrap_or("")) catch {
      _ => 0.0
    }
  }
  assert_true((number(x0) + long).abs() < 1.0e-3)
  assert_true((number(x1) - long).abs() < 1.0e-3)
  assert_true(y0 == "-40 mm" && y1 == "40 mm")
}

///|
/// Ours: an inward plate cuts its members back, and its own saved ends still fit when it is edited.
test "an_inward_type_may_take_its_own_ends_again" {
  let posts = two_posts()
  let (top, bottom) = post_ends(posts[0])
  let model = trim_model(
    [
      ..posts,
      connector(
        9,
        [numbered_end(top, 1), numbered_end(bottom, 2)],
        plate_box(40.0, 10.0),
        profile=frame_square,
      ),
    ],
  )
  all_made(model)
  let shown = model.own_bodies().to_owned()
  let ends = [top, bottom, top].map(start_pick)
  let fresh = trim_model(posts).end_plate_start(ends)
  for _ in 0..<2 {
    let own = model.end_plate_start(ends, except=9)
    assert_true(own.fitted == [0, 1])
    assert_true(own.left_out == [(2, "this end is picked twice")])
    assert_true(own.plate(10.0) == fresh.plate(10.0))
  }
  // The model is as it was, and what it keeps still serves it.
  let kept = model.run.kept.length()
  assert_true(kept > 0)
  model.update()
  all_made(model)
  let now = model.own_bodies().to_owned()
  assert_eq(now.length(), shown.length())
  for i, b in now {
    assert_true(brep_of(b.shape) == brep_of(shown[i].shape))
  }
  assert_eq(model.run.kept.length(), kept)
}
