// Ends fitted to the members of earlier frames. The tests are those of
// `crates/doc/src/frame_earlier_tests.rs` and of `crates/engine/src/cmd/frame_tests.rs`, by their names and
// with their numbers; the frames' lines are pairs of points here.

///|
type SpaceLine = (@values.Vec3, @values.Vec3)

///|
fn flat_line(ax : Double, ay : Double, bx : Double, by : Double) -> SpaceLine {
  (p3(ax, ay, 0.0), p3(bx, by, 0.0))
}

///|
fn raised_line(line : SpaceLine, z : Double) -> SpaceLine {
  ({ ..line.0, z, }, { ..line.1, z, })
}

///|
fn thin_square(size : Double) -> String {
  "{\"kind\":\"rect_tube\",\"width\":\{size},\"height\":\{size},\"wall\":2}"
}

///|
/// Frame `A`: a 600 × 400 rectangle in 40 × 40 tube, every end square.
fn earlier_frame() -> String {
  members_between(
    1,
    "A",
    [
      flat_line(0.0, 0.0, 600.0, 0.0),
      flat_line(600.0, 0.0, 600.0, 400.0),
      flat_line(600.0, 400.0, 0.0, 400.0),
      flat_line(0.0, 400.0, 0.0, 0.0),
    ],
    profile=frame_tube,
  )
}

///|
fn later_frame(
  id : Int32,
  lines : Array[SpaceLine],
  size : Double,
  corner~ : String = "auto",
  more~ : String = "",
) -> String {
  members_between(
    id,
    "B",
    lines,
    profile=thin_square(size),
    more=",\"corner\":\"\{corner}\",\"fit_ends\":true\{more}",
  )
}

///|
/// The bodies of B, each with its name, volume and box.
fn later_bodies(features : Array[String]) -> Array[(String, Double, Box)] raise {
  let model = trim_model(features)
  all_made(model)
  let out = []
  for b in model.own_bodies() {
    if b.name.has_prefix("B") {
      let (v, box) = fit_measure(b.shape)
      out.push((b.name, v, box))
    }
  }
  out
}

///|
/// B is one body from y `lo` to `hi`.
fn b_runs(features : Array[String], lo : Double, hi : Double) -> Unit raise {
  match later_bodies(features) {
    [(_, _, b)] if (b.lo.y - lo).abs() < 1.0e-6 && (b.hi.y - hi).abs() < 1.0e-6 =>
      ()
    [(_, _, b)] => fail("B runs y \{b.lo.y}…\{b.hi.y}, not \{lo}…\{hi}")
    all => fail("\{all.length()} bodies")
  }
}

///|
let across : SpaceLine = (
  @values.vec3(300.0, 0.0, 0.0),
  @values.vec3(300.0, 400.0, 0.0),
)

///|
/// The volume all the bodies share, pair by pair, of which one is `B`'s.
fn b_overlaps(features : Array[String]) -> Double raise {
  let model = trim_model(features)
  all_made(model)
  let mut sum = 0.0
  let all = model.own_bodies()
  for i in 0..<all.length() {
    for j in 0..<i {
      if all[i].name.has_prefix("B") || all[j].name.has_prefix("B") {
        if boolean_brep(brep_of(all[i].shape), brep_of(all[j].shape), Intersect)
          is Some((c, _)) {
          sum += stock_mass(c).0
        }
      }
    }
  }
  sum
}

///|
test "fit_ends_fits_a_later_frame_to_an_earlier_one" {
  b_runs([earlier_frame(), later_frame(2, [across], 25.0)], 20.0, 380.0)
  b_runs(
    [earlier_frame(), later_frame(2, [across], 25.0, corner="mitre")],
    20.0,
    380.0,
  )
  b_runs(
    [earlier_frame(), later_frame(2, [across], 25.0, corner="none")],
    0.0,
    400.0,
  )
}

///|
test "two_braces_meeting_inside_an_earlier_tube_are_fitted_not_mitred" {
  let braces = "{\"id\":2,\"name\":\"Later\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":4,\"c\":9,\"l\":9,\"a\":9},\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":1,\"b\":3,\"construction\":false}],\"points\":[{\"id\":\"p0\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[300,0],\"fixed\":false},{\"id\":\"p2\",\"pos\":[150,200],\"fixed\":false},{\"id\":\"p3\",\"pos\":[450,200],\"fixed\":false}]}}"
  let frame = "{\"id\":3,\"name\":\"B member\",\"type\":\"frame_member\",\"suppressed\":false,\"path_sketch\":2,\"profile\":{\"source\":\"library\",\"profile\":\{thin_square(20.0)}},\"section_face_order\":true,\"body_name\":\"B\",\"corner\":\"auto\",\"fit_ends\":true}"
  let made = later_bodies([earlier_frame(), braces, frame])
  assert_eq(made.length(), 2)
  for b in made {
    assert_true((b.2.lo.y - 20.0).abs() < 1.0e-6)
  }
}

///|
test "ends_at_a_free_corner_are_fitted_to_each_other_too" {
  // as pairs too (`pair_braces_meeting_inside_an_earlier_tube_are_fitted_not_chained`)
  let features = [
    earlier_frame(),
    later_frame(
      2,
      [flat_line(300.0, 0.0, 300.0, 300.0), flat_line(300.0, 0.0, 500.0, 200.0)],
      20.0,
    ),
  ]
  let made = later_bodies(features)
  assert_eq(made.length(), 2)
  for b in made {
    assert_true(b.2.lo.y >= 20.0 - 1.0e-6)
  }
  assert_true(b_overlaps(features) < 1.0e-3)
}

///|
test "a_moved_mirrored_or_patterned_earlier_frame_is_fitted" {
  let names = "\"A\",\"A (2)\",\"A (3)\",\"A (4)\""
  let copies = (id : Int32, kind : String, more : String) => {
    "{\"id\":\{id},\"name\":\"\{kind}\",\"type\":\"\{kind}\",\"suppressed\":false,\"operation\":\"new_body\",\{more}}"
  }
  b_runs(
    [
      earlier_frame(),
      copies(
        2,
        "move",
        "\"bodies\":[\{names}],\"translate\":[\"0\",\"0\",\"100\"]",
      ),
      later_frame(3, [raised_line(across, 100.0)], 25.0),
    ],
    20.0,
    380.0,
  )
  b_runs(
    [
      earlier_frame(),
      copies(
        2,
        "move",
        "\"copy\":true,\"bodies\":[\{names}],\"translate\":[\"0\",\"0\",\"300\"]",
      ),
      later_frame(3, [raised_line(across, 300.0)], 25.0),
    ],
    20.0,
    380.0,
  )
  b_runs(
    [
      earlier_frame(),
      copies(
        2,
        "mirror",
        "\"bodies\":[\{names}],\"features\":[],\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"}",
      ),
      later_frame(3, [flat_line(-300.0, 0.0, -300.0, 400.0)], 25.0),
    ],
    20.0,
    380.0,
  )
  b_runs(
    [
      earlier_frame(),
      copies(
        2, "pattern", "\"features\":[1],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[\"0\",\"0\",\"1\"],\"count1\":\"2\",\"spacing1\":\"300\"}",
      ),
      later_frame(3, [raised_line(across, 300.0)], 25.0),
    ],
    20.0,
    380.0,
  )
}

///|
test "an_end_on_the_second_diagonal_of_an_earlier_x_brace_is_fitted_to_it" {
  let features = [
    members_between(
      1,
      "A",
      [flat_line(0.0, 0.0, 400.0, 400.0), flat_line(0.0, 400.0, 400.0, 0.0)],
      profile="{\"kind\":\"bar\",\"width\":40,\"height\":40}",
    ),
    later_frame(2, [flat_line(300.0, 100.0, 450.0, 250.0)], 25.0),
  ]
  assert_true(b_overlaps(features) < 1.0e-3)
  // square on the diagonal's side, 20 along
  let r = 2.0.sqrt()
  let box = later_bodies(features)[0].2
  assert_true((box.lo.y - (100.0 + (20.0 - 12.5) / r)).abs() < 1.0e-6)
}

///|
test "a_later_end_fits_to_an_earlier_frames_piece" {
  // D2 is cut where it crosses D1, and B stands on its later piece.
  let features = [
    members_between(
      1,
      "D",
      [flat_line(0.0, 0.0, 600.0, 400.0), flat_line(0.0, 400.0, 600.0, 0.0)],
      profile=frame_tube,
      more=",\"corner\":\"auto\"",
    ),
    later_frame(2, [flat_line(450.0, 100.0, 530.0, 220.0)], 25.0),
  ]
  let r = 13.0.sqrt()
  let made = later_bodies(features)
  assert_eq(made.length(), 1)
  let box = made[0].2
  assert_true(
    close3(box.lo, 450.0 + 2.5 / r, 100.0 + 35.0 / r, -12.5) &&
    close3(box.hi, 530.0 + 37.5 / r, 220.0 + 25.0 / r, 12.5),
  )
  assert_true(b_overlaps(features) < 1.0e-3)
}

///|
test "fit_ends_notches_against_an_earlier_frame" {
  for corner in ["auto", "butt"] {
    for gap in [0.0, 2.0] {
      let made = later_bodies([
        earlier_frame(),
        later_frame(
          2,
          [flat_line(300.0, -100.0, 300.0, 100.0)],
          25.0,
          corner~,
          more=",\"gap\":\"\{gap}\"",
        ),
      ])
      assert_eq(made.map(b => b.0), ["B", "B · A"])
      let (first, later) = (made[0].2, made[1].2)
      assert_true(
        (first.lo.y + 100.0).abs() < 1.0e-6 &&
        (first.hi.y + 20.0 + gap).abs() < 1.0e-6 &&
        (later.lo.y - 20.0 - gap).abs() < 1.0e-6 &&
        (later.hi.y - 100.0).abs() < 1.0e-6,
      )
      fit_same(made[0].1, made[1].1)
    }
  }
}

///|
test "a_tube_whose_middle_lies_in_an_earlier_tube_keeps_what_sticks_out" {
  b_runs(
    [
      earlier_frame(),
      later_frame(2, [flat_line(100.0, 0.0, 100.0, 30.0)], 25.0),
    ],
    20.0,
    30.0,
  )
}

///|
test "later_frames_fit_to_each_earlier_groups_actual_placement" {
  let sketch = "{\"id\":1,\"name\":\"Rails\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":5,\"c\":9,\"l\":9,\"a\":9},\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":3,\"b\":4,\"construction\":false}],\"points\":[{\"id\":\"p0\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[0,0],\"fixed\":false},{\"id\":\"p2\",\"pos\":[600,0],\"fixed\":false},{\"id\":\"p3\",\"pos\":[0,200],\"fixed\":false},{\"id\":\"p4\",\"pos\":[600,200],\"fixed\":false}]}}"
  let rails = "{\"id\":2,\"name\":\"A member\",\"type\":\"frame_member\",\"suppressed\":false,\"path_sketch\":1,\"profile\":{\"source\":\"library\",\"profile\":\{thin_square(40.0)}},\"section_face_order\":true,\"groups\":[{\"lines\":[\"l1\"],\"body_name\":\"Centred\"},{\"lines\":[\"l2\"],\"anchor\":\"bottom_left\",\"mirror\":true,\"angle\":\"90 deg\",\"body_name\":\"Offset\"}]}"
  let made = later_bodies([
    sketch,
    rails,
    later_frame(
      3,
      [
        flat_line(100.0, 0.0, 100.0, 100.0),
        flat_line(100.0, 180.0, 100.0, 300.0),
      ],
      10.0,
      more=",\"anchor\":\"bottom_left\"",
    ),
  ])
  assert_eq(made.length(), 2)
  let boxes = made.map(b => (b.2.lo.y, b.2.hi.y))
  assert_true(
    (boxes[0].0 - 20.0).abs() < 1.0e-6 && (boxes[0].1 - 100.0).abs() < 1.0e-6,
  )
  assert_true(
    (boxes[1].0 - 200.0).abs() < 1.0e-6 && (boxes[1].1 - 300.0).abs() < 1.0e-6,
  )
}

///|
test "a_long_chain_of_overlap_pieces_is_followed_back" {
  // The original cuts the ids short after 16 frames; the names are whole in both.
  let line = (k : Int32) => {
    let n = ((k - 1) / 2).to_double()
    let h = (k / 2).to_double()
    if k == 0 {
      flat_line(100.0, -100.0, 100.0, 100.0)
    } else if k == 1 {
      flat_line(0.0, 0.0, 300.0, 0.0)
    } else if k % 2 == 1 {
      flat_line(50.0 + 100.0 * n, 100.0 * n, 300.0 + 100.0 * n, 100.0 * n)
    } else {
      let x = 150.0 + 100.0 * h
      flat_line(x, -250.0 + 100.0 * h, x, 50.0 + 100.0 * h)
    }
  }
  let model = trim_model(
    Array::makei(19, k => {
      members_between(
        k + 1,
        "F\{k}",
        [line(k)],
        profile=thin_square(10.0),
        more=if k == 0 { "" } else { ",\"corner\":\"auto\",\"fit_ends\":true" },
      )
    }),
  )
  all_made(model)
  let last = model.own_bodies().filter(b => b.name.has_prefix("F18 · "))
  assert_eq(last.length(), 1)
  assert_true(last[0].name.has_suffix("F2 · F1 · F0"))
}

///|
test "i_beams_fit_to_an_earlier_channel_with_a_gap_wider_than_its_root_radius" {
  let beam = "{\"kind\":\"i_beam\",\"height\":177.8,\"width\":101.2,\"web\":4.8,\"flange\":7.7,\"root_radius\":7.6}"
  let channel = members_between(
    1,
    "A",
    [flat_line(0.0, 0.0, 600.0, 0.0)],
    profile="{\"kind\":\"channel\",\"height\":200,\"width\":75,\"web\":6,\"flange\":9,\"root_radius\":5}",
  )
  let ends = (gap : Double) => {
    let made = later_bodies([
      channel,
      members_between(
        2,
        "B",
        [
          flat_line(200.0, 0.0, 200.0, 400.0),
          flat_line(400.0, 0.0, 400.0, 400.0),
        ],
        profile=beam,
        more=",\"corner\":\"auto\",\"fit_ends\":true,\"gap\":\"\{gap}\"",
      ),
    ])
    assert_eq(made.length(), 2)
    made.map(b => {
      assert_true((b.2.hi.y - 400.0).abs() < 1.0e-6)
      b.2.lo.y
    })
  }
  let (flush, gapped) = (ends(0.0), ends(10.0))
  for k, y in flush {
    assert_true((gapped[k] - y - 10.0).abs() < 1.0e-6)
  }
}

///|
/// The channel rail along X in y −90…0, z −200…0, its web at y −90…−83, turned half round or not.
fn channel_rail(turned : Bool) -> String {
  members_between(
    1,
    "Rail",
    [flat_line(0.0, 0.0, 600.0, 0.0)],
    profile="{\"kind\":\"channel\",\"height\":200,\"width\":90,\"web\":7,\"flange\":14,\"root_radius\":0}",
    more=",\"anchor\":\"top_right\"" +
      (if turned { ",\"turns\":{\"pair1\":180}" } else { "" }),
  )
}

///|
test "a_fitted_beam_never_runs_past_its_line_end_or_the_face_it_meets" {
  let beam = "{\"kind\":\"i_beam\",\"height\":177.8,\"width\":101.2,\"web\":4.8,\"flange\":7.9,\"root_radius\":0}"
  let cases : Array[(Bool, Double, Double, Double?)] = [
    (true, -90.0, 0.0, None),
    (true, -90.0005, 0.0, None),
    (true, -80.0, 0.0, None),
    (true, -100.0, 0.0, Some(-7.0)),
    (false, -90.0, -83.0, None),
    (false, -90.0005, -83.0, None),
    (false, -80.0, -83.0, None),
    (false, -100.0, -83.0, Some(-90.0)),
  ]
  for case in cases {
    let (turned, end, from, stub) = case
    let made = later_bodies([
      channel_rail(turned),
      members_between(
        2,
        "B",
        [flat_line(300.0, 400.0, 300.0, end)],
        profile=beam,
        more=",\"anchor\":\"top_right\",\"corner\":\"butt\",\"fit_ends\":true",
      ),
    ])
    let said = "\{turned} \{end}: " +
      made.map(b => "\{b.0} \{b.2.lo.y}…\{b.2.hi.y}").join(", ")
    if made.length() != (if stub is None { 1 } else { 2 }) ||
      (made[0].2.lo.y - from).abs() > 1.0e-6 ||
      (made[0].2.hi.y - 400.0).abs() > 1.0e-6 {
      fail(said)
    }
    if stub is Some(top) &&
      (
        (made[1].2.lo.y - end).abs() > 1.0e-6 ||
        (made[1].2.hi.y - top).abs() > 1.0e-6
      ) {
      fail(said)
    }
  }
}

///|
test "a_line_ending_on_a_closed_tubes_far_face_is_fitted_to_its_near_side" {
  for
    rail in [
      (frame_square, 20.0),
      (frame_round, (20.0 * 20.0 - 12.5 * 12.5).sqrt()),
    ] {
    b_runs(
      [
        members_between(
          1,
          "Rail",
          [flat_line(0.0, 0.0, 600.0, 0.0)],
          profile=rail.0,
        ),
        later_frame(
          2,
          [flat_line(300.0, 400.0, 300.0, -20.0)],
          25.0,
          corner="butt",
        ),
      ],
      rail.1,
      400.0,
    )
  }
}
