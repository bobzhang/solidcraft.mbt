// Profiles outside a frame. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by their names and with their
// numbers, the design's file and the drawn sketch in place of commands. Left out: undo, refusals of the kinds of a
// command's parameters, and the extrusion of a drawn channel (its profile's area is checked instead).

///|
fn no_design() -> Model raise {
  trim_model([])
}

///|
fn profile_json(text : String) -> Json raise {
  @json.parse(text)
}

///|
fn figures(text : String) -> (@frame.Section, @frame.Profile, String) raise {
  no_design().profile_section(profile_json(text))
}

///|
/// The areas a sketch closes, largest first.
fn closed_areas(sk : @sketch.Sketch) -> Array[Double] {
  let all = @regions.find_drawn_profiles(sk).map(p => {
    @frame.section(p.region).area
  })
  all.sort()
  all.rev()
}

///|
test "properties_fill_defaults_and_give_mass_per_metre" {
  let area = 40.0 * 40.0 - 34.0 * 34.0
  let (s, _, _) = figures(frame_square)
  fit_same(s.area, area, part=1.0e-12)
  fit_same(mass_per_metre(s.area, 7850.0), area * 1.0e-6 * 7850.0, part=1.0e-12)
  let four = (x : Double) => x * x * x * x
  fit_same(s.ixx, (four(40.0) - four(34.0)) / 12.0, part=1.0e-12)
  let (_, p, _) = figures(
    "{\"kind\":\"rect_tube\",\"width\":40,\"height\":40,\"wall\":3}",
  )
  guard p is RectTube(outer_radius=Some(r), ..) else { fail("no radius") }
  assert_eq(r, 6.0)
}

///|
test "bad_profiles_are_refused_with_the_reason" {
  for
    one in [
      ("{\"kind\":\"hexagon\"}", "hexagon"),
      ("{\"kind\":\"rect_tube\",\"width\":10,\"height\":10,\"wall\":5}", "wall"),
      ("{\"kind\":\"round_bar\",\"diameter\":-1}", "diameter"),
      ("{\"size\":\"RSC 203x89\",\"height\":200}", "brings its own dimensions"),
      ("{\"size\":\"RSC 999x99\"}", "unknown size"),
      (
        "{\"size\":\"RSC 203x89\",\"kind\":\"rect_tube\"}", "is a channel profile",
      ),
    ] {
    let sk = @sketch.Sketch::new()
    let model = no_design()
    let p = profile_json(one.0)
    for
      ask in [
        () => model.profile_section(p) |> ignore,
        () => model.draw_profile(sk, p) |> ignore,
      ] {
      let why = try ask() catch {
        ProfileError(why) => why
      } noraise {
        _ => "made"
      }
      if !why.contains(one.1) {
        fail("\{one.0}: \{why}")
      }
    }
    assert_eq(sk.curves.length(), 0)
  }
  let why = try mass_per_metre(1.0, -1.0) catch {
    ProfileError(why) => why
  } noraise {
    _ => "made"
  }
  assert_true(why.contains("density"))
}

///|
test "inserted_tube_is_one_profile_with_its_hole" {
  let sk = @sketch.Sketch::new()
  let made = no_design().draw_profile(sk, profile_json(frame_round_corners))
  let want = 1600.0 -
    (4.0 - FRAME_PI) * 36.0 -
    (34.0 * 34.0 - (4.0 - FRAME_PI) * 9.0)
  // four lines and four arcs outside, the same inside
  assert_eq(made.length(), 16)
  let areas = closed_areas(sk)
  assert_eq(areas.length(), 2)
  assert_true(areas.any(a => (a - want).abs() < 1.0e-9 * want))
}

///|
let frame_round_corners : String = "{\"kind\":\"rect_tube\",\"width\":40,\"height\":40,\"wall\":3}"

///|
test "inserted_channel_is_its_section_at_its_corner" {
  let sk = @sketch.Sketch::new()
  let channel = "{\"kind\":\"channel\",\"height\":60,\"width\":45,\"web\":5,\"flange\":6}"
  no_design().draw_profile(
    sk,
    profile_json(channel),
    at=@values.vec2(100.0, 50.0),
    anchor=BottomLeft,
  )
  |> ignore
  let area = figures(channel).0.area
  assert_true(closed_areas(sk).any(a => (a - area).abs() < 1.0e-9 * area))
  let mut x = 1.0e9
  let mut y = 1.0e9
  // the first is the sketch's origin
  for p in sk.points[1:] {
    x = fmin(x, p.pos.x)
    y = fmin(y, p.pos.y)
  }
  assert_true((x - 100.0).abs() < 1.0e-9 && (y - 50.0).abs() < 1.0e-9)
}

///|
test "inserted_profile_turns_about_its_anchor_and_stays_fixed" {
  let sk = @sketch.Sketch::new()
  let made = no_design().draw_profile(
    sk,
    profile_json(
      "{\"kind\":\"angle\",\"width\":60,\"height\":40,\"thickness\":5}",
    ),
    anchor=BottomLeft,
    angle=FRAME_PI / 2.0,
  )
  assert_true(!made.is_empty() && made.all(c => sk.curves[c].fixed))
  // Turned a quarter about the heel at the origin: the 60 mm leg runs up y, the 40 mm one along −x.
  let mut x0 = 1.0e9
  let mut y0 = 1.0e9
  let mut x1 = -1.0e9
  let mut y1 = -1.0e9
  for p in sk.points {
    x0 = fmin(x0, p.pos.x)
    y0 = fmin(y0, p.pos.y)
    x1 = fmax(x1, p.pos.x)
    y1 = fmax(y1, p.pos.y)
  }
  assert_true(
    (x0 + 40.0).abs() < 1.0e-9 &&
    x1.abs() < 1.0e-9 &&
    y0.abs() < 1.0e-9 &&
    (y1 - 60.0).abs() < 1.0e-9,
  )
  // Unlocked on request.
  let made = no_design().draw_profile(
    sk,
    profile_json("{\"kind\":\"round_tube\",\"diameter\":20,\"wall\":2}"),
    at=@values.vec2(200.0, 0.0),
    fixed=false,
  )
  assert_eq(made.length(), 2)
  assert_true(made.all(c => !sk.curves[c].fixed))
}

///|
test "standard_sizes_are_their_sections" {
  let (s, p, name) = figures("{\"size\":\"RSC 203x89\"}")
  assert_eq(name, "RSC 203x89")
  assert_true((s.area - 3790.0).abs() < 0.005 * 3790.0)
  guard p is Channel(flange_slope=Some(slope), ..) else { fail("no slope") }
  assert_eq(slope, 5.0)
  for size in @frame.standard_sizes() {
    let (s, _, name) = figures("{\"size\":\"\{size.name}\"}")
    assert_true(s.area > 0.0 && name == size.name)
  }
}
