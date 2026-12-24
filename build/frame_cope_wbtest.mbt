// Copes of round tubes. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by their names and with
// their numbers; the template of each cut is in `frame/tube_cope_test.mbt`, and here the material at the
// middle of the wall tells where the cut is, as `check_cope` does there.

///|
fn round_profile(diameter : String) -> String {
  "{\"kind\":\"round_tube\",\"diameter\":\"\{diameter}\",\"wall\":2}"
}

///|
/// A round tube of wall 2 between two points.
fn round_stock(
  id : Int32,
  name : String,
  a : @values.Vec3,
  b : @values.Vec3,
  diameter : String,
  more~ : String = "",
) -> String {
  members_between(id, name, [(a, b)], profile=round_profile(diameter), more~)
}

///|
fn cope(
  id : Int32,
  member_ : String,
  tools : Array[String],
  end : String,
) -> String {
  let tools = tools.map(t => "\"\{t}\"").join(",")
  "{\"id\":\{id},\"name\":\"Cope\{id}\",\"type\":\"frame_cope\",\"suppressed\":false,\"member\":\"\{member_}\",\"tools\":[\{tools}],\"end\":\"\{end}\"}"
}

///|
/// Where the stock starts beyond the mates, on the line through `radial` along `axis`
/// (`cope_station`).
fn cope_station(
  axis : @values.Vec3,
  radial : @values.Vec3,
  mates : Array[(@values.Vec3, Double)],
) -> Double {
  let mut most = @double.neg_infinity
  for mate in mates {
    let (m, r) = mate
    let (c, w) = (axis.dot(m), radial.dot(m))
    let a = 1.0 - c * c
    most = fmax(
      most,
      (c * w + (w * w + a * (r * r - radial.dot(radial))).sqrt()) / a,
    )
  }
  most
}

///|
/// The material 0.1 mm each way of the cut, at the middle of the wall all round.
fn check_cope(
  model : Model,
  body : String,
  r : Double,
  mates : Array[(@values.Vec3, Double)],
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> Unit raise {
  all_made(model)
  let brep = brep_of(body_named(model, body).shape)
  brep.validate_built()
  let plane = plane_from_normal(origin, axis).unwrap()
  let rho = r - 1.0
  for k in 0..<16 {
    let theta = @values.TAU * k.to_double() / 16.0
    let at = plane.x.scale(rho * @det.cos(theta)) +
      plane.y.scale(rho * @det.sin(theta))
    let t = cope_station(axis, at, mates)
    let near = (dt : Double) => origin + axis.scale(t + dt) + at
    let found = @boolean.contains(brep, [near(-0.1), near(0.1)][:])
    assert_eq(found, [false, true])
  }
}

///|
/// A tube of 40 from the origin along X, coped to a mate through it.
fn coped_joint(diameter : String, dir : @values.Vec3) -> Model raise {
  trim_model([
    round_stock(2, "Tube", p3(0.0, 0.0, 0.0), p3(200.0, 0.0, 0.0), "40"),
    round_stock(3, "Mate", dir.scale(-150.0), dir.scale(150.0), diameter),
    cope(4, "Tube", ["Mate"], "start"),
  ])
}

///|
let along_x : @values.Vec3 = @values.vec3(1.0, 0.0, 0.0)

///|
let along_y : @values.Vec3 = @values.vec3(0.0, 1.0, 0.0)

///|
test "an_equal_perpendicular_cope_matches_its_closed_form_cut" {
  let model = coped_joint("40", along_y)
  check_cope(model, "Tube", 20.0, [(along_y, 20.0)], @values.vec3_zero, along_x)
}

///|
test "an_unequal_oblique_cope_keeps_its_closed_form_cut" {
  let m = p3(0.5, (1.0 - 0.25).sqrt(), 0.0)
  let model = coped_joint("60", m)
  check_cope(model, "Tube", 20.0, [(m, 30.0)], @values.vec3_zero, along_x)
}

///|
test "a_cope_against_two_perpendicular_mates_keeps_the_surviving_envelope" {
  let model = trim_model([
    round_stock(2, "Tube", p3(0.0, 0.0, 0.0), p3(200.0, 0.0, 0.0), "40"),
    round_stock(3, "Mate0", p3(0.0, -150.0, 0.0), p3(0.0, 150.0, 0.0), "40"),
    round_stock(4, "Mate1", p3(0.0, 0.0, -150.0), p3(0.0, 0.0, 150.0), "40"),
    cope(5, "Tube", ["Mate0", "Mate1"], "start"),
  ])
  check_cope(
    model,
    "Tube",
    20.0,
    [(along_y, 20.0), (p3(0.0, 0.0, 1.0), 20.0)],
    @values.vec3_zero,
    along_x,
  )
}

///|
test "a_bent_tube_is_coped_at_its_far_end" {
  // `a_bent_tube_exports_its_far_end_cope_with_an_inward_datum` and
  // `a_bent_tubes_far_end_wraps_right_handed_about_its_inward_axis`
  let (c, h) = (0.5, 0.75.sqrt())
  for m in [along_y, p3(c, h, 0.0)] {
    let at = p3(-300.0, 100.0, 0.0)
    let after = ",\{round_stock(3, "Mate", at - m.scale(150.0), at + m.scale(150.0), "60")},\{cope(4, "Tube", ["Mate"], "end")}"
    let model = stock_model(
      chassis,
      round_profile("40"),
      whole_chassis + ",\"body_name\":\"Tube\"",
      after~,
    )
    // The path ends at (-300, 100, 0), and the stock runs back into +X from there.
    check_cope(model, "Tube", 20.0, [(m, 30.0)], at, along_x)
  }
}

///|
test "a_bend_whose_tangent_join_is_a_hair_off_still_copes_at_its_far_end" {
  // The first line leans 5e-7 rad off the arc's tangent.
  let curves = chassis.replace(old="[100,-200]", new="[99.9999,-200]")
  let after = ",\{round_stock(3, "Mate", p3(-300.0, -50.0, 0.0), p3(-300.0, 250.0, 0.0), "60")},\{cope(4, "Tube", ["Mate"], "end")}"
  let model = stock_model(
    curves,
    round_profile("40"),
    whole_chassis + ",\"body_name\":\"Tube\"",
    after~,
  )
  check_cope(
    model,
    "Tube",
    20.0,
    [(along_y, 30.0)],
    p3(-300.0, 100.0, 0.0),
    along_x,
  )
}

///|
/// A post at the origin, a rail from it along X, and a brace from the rail at `x` down Y.
fn post_rail_brace(x : Double) -> Array[String] {
  [
    round_stock(2, "Post", p3(0.0, -150.0, 0.0), p3(0.0, 150.0, 0.0), "60"),
    round_stock(3, "Rail", p3(0.0, 0.0, 0.0), p3(400.0, 0.0, 0.0), "40"),
    round_stock(4, "Brace", p3(x, 0.0, 0.0), p3(x, -200.0, 0.0), "30"),
  ]
}

///|
test "a_brace_copes_onto_a_rail_whose_ends_are_already_coped" {
  let rail = cope(5, "Rail", ["Post"], "start")
  let brace = cope(6, "Brace", ["Rail"], "start")
  let volumes = [[rail, brace], [brace, rail]].map(order => {
    let model = trim_model([..post_rail_brace(200.0), ..order])
    check_cope(
      model,
      "Brace",
      15.0,
      [(along_x, 20.0)],
      p3(200.0, 0.0, 0.0),
      -along_y,
    )
    fit_measure(body_named(model, "Brace").shape).0
  })
  fit_same(volumes[0], volumes[1], part=1.0e-12)
}

///|
test "cope_refusals_name_the_condition_that_failed" {
  // A joint reaching the mate's own cope: the rail's start cope reaches 30 mm in.
  let model = trim_model(
    [
      ..post_rail_brace(40.0),
      cope(5, "Rail", ["Post"], "start"),
      cope(6, "Brace", ["Rail"], "start"),
    ],
  )
  step_fails(model, 4, "reaches a coped end of `Rail`")
  let tube = (x, mate) => {
    trim_model([
      round_stock(2, "Tube", p3(x, 0.0, 0.0), p3(200.0, 0.0, 0.0), "40"),
      round_stock(3, "Mate", p3(0.0, -150.0, 0.0), p3(0.0, 150.0, 0.0), mate),
      cope(4, "Tube", ["Mate"], "start"),
    ])
  }
  // A member drawn to the mate's wall, 20 mm off its axis.
  step_fails(tube(20.0, "40"), 2, "20.000000 mm from the axis of `Mate`")
  // A mate smaller than the member.
  step_fails(
    tube(0.0, "30"),
    2,
    "`Mate` (OD 30.000 mm) is smaller than this member (OD 40.000 mm)",
  )
}

///|
test "cope_refuses_unsupported_or_modified_stock" {
  let steps = [
    round_stock(2, "Tube", p3(0.0, 0.0, 0.0), p3(200.0, 0.0, 0.0), "40"),
    round_stock(3, "Mate", p3(0.0, -150.0, 0.0), p3(0.0, 150.0, 0.0), "60"),
    cope(4, "Tube", ["Mate"], "start"),
  ]
  let with_cope = (last : String, why : String) => {
    step_fails(trim_model([..steps, last]), 3, why)
  }
  with_cope(cope(5, "Tube", [], "end"), "1..16 mating members")
  with_cope(cope(5, "Tube", ["Tube"], "end"), "must be distinct")
  with_cope(cope(5, "Tube", ["Mate", "Mate"], "end"), "must be distinct")
  with_cope(cope(5, "Tube", ["Mate"], "start"), "without an existing cope")
  // A symmetric rotation keeps a tube's bounds and face counts; it still is no stock any more.
  let turn = "{\"id\":9,\"name\":\"Move\",\"type\":\"move\",\"suppressed\":false,\"bodies\":[\"Tube\"],\"translate\":[\"0\",\"0\",\"0\"],\"axis\":[1,0,0],\"angle\":\"180 deg\"}"
  let model = trim_model([
    steps[0],
    steps[1],
    turn,
    cope(5, "Tube", ["Mate"], "start"),
  ])
  step_fails(model, 3, "unmodified round-tube")
}

///|
test "rotated_straight_member_copes_keep_their_pivot" {
  // `rotated_straight_member_copes_keep_their_pivot_seam_and_cached_terminals`
  let wire = "\"curves\":[],\"points\":[],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"fit\":[[0,0,0],[200,0,0]],\"pts\":[[0,0,0],[200,0,0]]}]"
  for continuous in [false, true] {
    for place in [("origin", 0.0), ("bottom_left", 20.0)] {
      let (anchor, off) = place
      let line = if continuous { "$path" } else { "w1" }
      let after = [
        "{\"id\":3,\"name\":\"Rotate\",\"type\":\"frame_member_turn\",\"suppressed\":false,\"member\":{\"feature\":2,\"line\":\"\{line}\"},\"angle\":\"45 deg\"}",
        round_stock(
          4,
          "Start mate",
          p3(0.0, off - 150.0, off),
          p3(0.0, off + 150.0, off),
          "60",
        ),
        round_stock(
          5,
          "End mate",
          p3(200.0, off - 150.0, off),
          p3(200.0, off + 150.0, off),
          "60",
        ),
        cope(6, "Tube", ["Start mate"], "start"),
        cope(7, "Tube", ["End mate"], "end"),
      ].join(",")
      let model = stock_model(
        wire,
        round_profile("40"),
        "\"continuous\":\{continuous},\"lines\":[\"w1\"],\"anchor\":\"\{anchor}\",\"body_name\":\"Tube\"",
        after="," + after,
      )
      for end in [(0.0, along_x), (200.0, -along_x)] {
        check_cope(
          model,
          "Tube",
          20.0,
          [(along_y, 30.0)],
          p3(end.0, off, off),
          end.1,
        )
      }
    }
  }
}

///|
test "finished_frames_build_but_refuse_nominal_cope" {
  // `finished_frames_build_but_refuse_nominal_cope_and_export_without_damage`
  for corner in ["auto", "mitre", "butt"] {
    let frame = frame_design(
      frame_rectangle(),
      "{\"kind\":\"round_tube\",\"diameter\":40,\"wall\":3}",
      ",\"corner\":\"\{corner}\",\"coped\":true,\"body_name\":\"Finished\"",
    )
    let mate = round_stock(
      3,
      "Mate",
      p3(0.0, -150.0, 0.0),
      p3(0.0, 150.0, 0.0),
      "60",
    )
    let plain = Model::open(with_steps(frame, [mate]))
    let names = plain
      .own_bodies()
      .iter()
      .map(b => b.name)
      .filter(n => n != "Mate")
      .collect()
    assert_true(!names.is_empty())
    for name in names {
      let model = Model::open(
        with_steps(frame, [mate, cope(4, name, ["Mate"], "start")]),
      )
      step_fails(model, 3, "unmodified")
      step_fails(model, 3, "corner None")
    }
  }
}

///|
test "cope_datums_follow_the_selected_groups_anchor_and_angle" {
  // `cope_datums_follow_the_selected_groups_anchor_and_angle_after_cached_reopen`
  let wire = (id : String, y : Int32) => {
    "{\"id\":\"\{id}\",\"space\":\"component\",\"fit\":[[0,\{y},0],[200,\{y},0]],\"pts\":[[0,\{y},0],[200,\{y},0]]}"
  }
  let model = stock_model(
    "\"curves\":[],\"points\":[],\"view\":{\"three_d\":true},\"wires\":[\{wire("w1", 0)},\{wire("w2", 300)}]",
    round_profile("40"),
    "\"groups\":[{\"lines\":[\"w1\"],\"body_name\":\"Other\"},{\"lines\":[\"w2\"],\"anchor\":\"bottom_left\",\"angle\":\"90 deg\",\"body_name\":\"Tube\"}]",
    after=",\{round_stock(3, "Mate", p3(0.0, 130.0, 20.0), p3(0.0, 430.0, 20.0), "60")},\{cope(4, "Tube", ["Mate"], "start")}",
  )
  // The second group's +X line has section axes +Z,-Y. Its bottom-left anchor puts the physical centre
  // at y=280,z=20, rather than y=300,z=0.
  check_cope(
    model,
    "Tube",
    20.0,
    [(along_y, 30.0)],
    p3(0.0, 280.0, 20.0),
    along_x,
  )
}
