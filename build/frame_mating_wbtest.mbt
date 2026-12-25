// The mating surface of end plates. The tests are those of `crates/doc/src/end_plate_mating_tests.rs`, by
// their names and with their numbers. Left out: those of the scans kept between evaluations, of copies
// scanned side by side, of bodies another kernel holds, and of what the editor asks for on demand
// (`beside`, a kind's own scan lines and clearances).

///|
let mating_column : String = "{\"kind\":\"i_beam\",\"height\":\"200\",\"width\":\"200\",\"web\":\"8\",\"flange\":\"12\"}"

///|
let turned_90 : String = ",\"angle\":\"90\""

///|
fn mating_holes(at : Array[(Double, Double)]) -> String {
  at
  .map(p => "{\"x\":\"\{p.0}\",\"y\":\"\{p.1}\",\"vertical\":false}")
  .join(",")
}

///|
fn mating_of(
  hole : String,
  top~ : String = "0",
  bottom~ : String = "0",
  slot~ : String = "0",
) -> String {
  ",\"mating\":{\"hole\":\"\{hole}\",\"slot\":\"\{slot}\",\"hole_top\":\"\{top}\",\"hole_bottom\":\"\{bottom}\"}"
}

///|
/// A connector on ends of 40 tubes; each end is its body, that body's step, and the x and way of its face.
fn mated_type(
  id : Int32,
  before : Array[String],
  ends : Array[(String, Int32, Double, Double)],
  plate : String,
  holes : Array[(Double, Double)],
  mating~ : String = mating_of("18"),
  direction~ : String = "inward",
  mark~ : String = "EP-1",
  variant~ : String = "\"tilt\":0,\"axis\":\"x\"",
) -> String raise {
  let model = trim_model(before)
  all_made(model)
  let picks = ends.mapi((i, e) => {
    plated_end(model, e.0, (e.2, 0.0), (e.3, 0.0), i + 1, feature=e.1)
  })
  connector(
    id,
    picks,
    plate,
    profile=plated_tube,
    holes=mating_holes(holes),
    direction~,
    mark~,
    variant~,
    more=mating,
  )
}

///|
/// Column `C` along Y at x 600, turned so a flange faces −X at x 500 (or not turned), and the beam `B`
/// along X from the origin to `to`.
fn beam_onto_column(
  to : Double,
  turn~ : String = turned_90,
  profile~ : String = mating_column,
  gap~ : String = "",
) -> Array[String] {
  [
    plated_member(1, "C", (600.0, -300.0), (600.0, 300.0), profile~, more=turn),
    plated_member(
      2,
      "B",
      (0.0, 0.0),
      (to, 0.0),
      profile=plated_tube,
      more="\{turned_90}\{gap}",
    ),
  ]
}

///|
fn mating_volume(run : Run, name : String) -> Double raise {
  guard run.find(name) is Some(i) && run.bodies[i].shape.brep is Some(brep) else {
    fail("no body \{name}")
  }
  stock_mass(brep).0
}

///|
fn mating_word(h : HoleState) -> String {
  match h {
    Clear => "clear"
    Shared => "shared"
    OnRoot => "root"
    OnCorner => "corner"
    Behind => "behind"
    Off => "off"
    NoPartner => "alone"
    Overlap => "overlap"
  }
}

///|
/// The kinds' holes and the lines connector `id` left.
fn mating_told(run : Run, id : UInt64) -> (Array[String], Array[String]) raise {
  guard run.mating.get(id) is Some(r) else { fail("no report") }
  (r.kinds.map(k => k.holes.map(mating_word).join(" ")), r.lines)
}

///|
fn mating_near(got : Double, want : Double) -> Unit raise {
  if !((got - want).abs() <= 1.0e-3 * want.abs()) {
    fail("\{got} is not \{want}")
  }
}

///|
let round_area : (Double) -> Double = r => @values.TAU / 2.0 * r * r

///|
test "a_beam_onto_a_column_flange_finds_the_flange_and_its_web_behind" {
  let frame = beam_onto_column(500.0)
  let ep = mated_type(
    9,
    frame,
    [("B", 2, 500.0, 1.0)],
    plate_rect(-60.0, 60.0, -60.0, 60.0, 10.0),
    [(0.0, 30.0), (50.0, 30.0)],
  )
  let run = state_of([..frame, ep])
  let k = run.mating.get(9).unwrap().kinds[0]
  assert_true(k.label.contains("flange"))
  assert_eq(k.ends, [1])
  assert_true(
    (k.thickness - 12.0).abs() < 1.0e-6 &&
    !k.tube &&
    !k.taper &&
    k.gap.abs() < 1.0e-6,
  )
  assert_true(k.plate_to_plate is None)
  let (holes, lines) = mating_told(run, 9)
  assert_eq(holes, ["behind clear"])
  assert_eq(lines, ["EP-1.1: hole 1 sits on structure behind"])
}

///|
test "two_columns_one_with_a_stiffener_are_two_kinds" {
  let columns = [
    plated_member(
      1,
      "C1",
      (600.0, -300.0),
      (600.0, 300.0),
      profile=mating_column,
      more=turned_90,
    ),
    plated_member(
      3,
      "C2",
      (-100.0, -300.0),
      (-100.0, 300.0),
      profile=mating_column,
      more=turned_90,
    ),
    // A stiffener between C2's flanges, 30 thick across the column, under the plate.
    "{\"id\":4,\"name\":\"Rib\",\"type\":\"box\",\"suppressed\":false,\"body_names\":[\"Rib\"],\"corner\":[-189,15,-90],\"length\":\"178\",\"width\":\"30\",\"height\":\"180\"}",
    "{\"id\":5,\"name\":\"Join\",\"type\":\"combine\",\"suppressed\":false,\"target\":\"C2\",\"tools\":[\"Rib\"],\"operation\":\"join\"}",
    plated_member(
      2,
      "B",
      (0.0, 0.0),
      (500.0, 0.0),
      profile=plated_tube,
      more=turned_90,
    ),
  ]
  let ep = mated_type(
    9,
    columns,
    [("B", 2, 0.0, -1.0), ("B", 2, 500.0, 1.0)],
    plate_rect(-60.0, 60.0, -60.0, 60.0, 10.0),
    [(50.0, 0.0), (-50.0, 0.0)],
  )
  let run = state_of([..columns, ep])
  let kinds = run.mating.get(9).unwrap().kinds
  let ends = kinds.map(k => k.ends)
  ends.sort()
  assert_eq(ends, [[1], [2]])
  for k in kinds {
    assert_true(
      k.label.contains("flange") && (k.thickness - 12.0).abs() < 1.0e-6,
    )
    assert_true(k.holes.all(h => h == Clear))
  }
}

///|
test "a_gap_of_3_mm_still_finds_the_face_and_says_so" {
  let frame = beam_onto_column(497.0, gap=",\"gap\":\"3\"")
  let ep = mated_type(
    9,
    frame,
    [("B", 2, 497.0, 1.0)],
    plate_rect(-60.0, 60.0, -60.0, 60.0, 10.0),
    [(50.0, 30.0)],
  )
  let run = state_of([..frame, ep])
  assert_true((run.mating.get(9).unwrap().kinds[0].gap - 3.0).abs() < 1.0e-6)
  let (holes, lines) = mating_told(run, 9)
  assert_eq(holes, ["clear"])
  assert_eq(lines, ["EP-1.1: plate is 3 mm off the face"])
}

///|
test "nothing_behind_is_an_info_line_and_no_error" {
  let ep = mated_type(
    9,
    [tube_600],
    [("T", 2, 0.0, -1.0), ("T", 2, 600.0, 1.0)],
    plate_box(40.0, 10.0),
    [(0.0, 0.0)],
  )
  let (holes, lines) = mating_told(state_of([tube_600, ep]), 9)
  assert_eq(holes, [])
  assert_eq(lines, ["EP-1.1, EP-1.2: nothing behind this plate"])
}

///|
test "a_mating_body_later_in_the_timeline_is_not_a_candidate" {
  let frame = beam_onto_column(500.0)
  let ep = mated_type(
    9,
    [frame[1]],
    [("B", 2, 500.0, 1.0)],
    plate_rect(-60.0, 60.0, -60.0, 60.0, 10.0),
    [(50.0, 30.0)],
  )
  let (holes, lines) = mating_told(state_of([frame[1], ep, frame[0]]), 9)
  assert_eq(holes, [])
  assert_eq(lines, ["EP-1.1: nothing behind this plate"])
}

///|
fn mating_channel(more~ : String = "") -> String {
  "{\"kind\":\"channel\",\"height\":\"200\",\"width\":\"75\",\"web\":\"8\",\"flange\":\"12\"\{more}}"
}

///|
/// The inside of an unturned column's web, seen from −X.
fn inside_web(column : String, thick : Double) -> Double raise {
  let (_, box) = cap_box(trim_model([column]), "C")
  box.hi.x - thick
}

///|
test "a_plate_too_tall_for_a_channel_web_runs_onto_the_root_radius" {
  // Its web is flat for 160 between the radii. It opens towards −X, its web on the +X side: the beam
  // comes in onto the inside of the web.
  let web = inside_web(
    beam_onto_column(0.0, turn="", profile=mating_channel())[0],
    8.0,
  )
  let frame = beam_onto_column(web, turn="", profile=mating_channel())
  let ep = mated_type(
    9,
    frame,
    [("B", 2, web, 1.0)],
    plate_rect(-85.0, 85.0, -30.0, 30.0, 10.0),
    [(0.0, 0.0)],
  )
  let run = state_of([..frame, ep])
  assert_true(run.mating.get(9).unwrap().kinds[0].label.contains("web"))
  let (holes, lines) = mating_told(run, 9)
  assert_eq(holes, ["clear"])
  assert_eq(lines, [
    "EP-1.1: the plate runs onto the root radius, so it can't sit flat",
  ])
}

///|
test "a_long_slots_side_over_the_web_is_on_structure_behind" {
  let frame = beam_onto_column(500.0)
  let ep = mated_type(
    9,
    frame,
    [("B", 2, 500.0, 1.0)],
    plate_rect(-80.0, 80.0, -60.0, 60.0, 10.0),
    [(-15.0, 30.0)],
    mating=mating_of("18", slot="70"),
  )
  assert_eq(mating_told(state_of([..frame, ep]), 9).0, ["behind"])
}

///|
test "a_tapered_flange_is_clear_with_taper_washers" {
  // A taper flange channel turned so a flange faces −X at x 500; the web lies along one side, so one of
  // the two holes is on the flange clear of it.
  let profile = "{\"kind\":\"channel\",\"height\":\"200\",\"width\":\"100\",\"web\":\"10\",\"flange\":\"14\",\"flange_slope\":\"5\"}"
  let frame = beam_onto_column(500.0, profile~)
  let told = [10.0, -10.0].map(x => {
    let ep = mated_type(
      9,
      frame,
      [("B", 2, 500.0, 1.0)],
      plate_rect(-80.0, 80.0, -40.0, 40.0, 10.0),
      [(x, 0.0)],
    )
    let run = state_of([..frame, ep])
    let k = run.mating.get(9).unwrap().kinds[0]
    assert_true(k.taper && k.label.contains("flange"))
    let (holes, lines) = mating_told(run, 9)
    assert_true(lines.contains("EP-1.1: taper washers needed"))
    holes[0]
  })
  assert_true(told.contains("clear"))
}

///|
test "a_root_radius_narrower_than_the_grid_is_still_a_plate_conflict" {
  let profile = mating_channel(more=",\"root_radius\":\"10\"")
  let web = inside_web(beam_onto_column(0.0, turn="", profile~)[0], 8.0)
  let frame = beam_onto_column(web, turn="", profile~)
  let ep = mated_type(
    9,
    frame,
    [("B", 2, web, 1.0)],
    plate_rect(-95.0, 95.0, -30.0, 30.0, 10.0),
    [(0.0, 0.0)],
  )
  let run = state_of([..frame, ep])
  assert_true(
    !run.mating.get(9).unwrap().kinds[0].plate_on.contains(RootRadius),
  )
  assert_true(
    mating_told(run, 9).1.contains(
      "EP-1.1: the plate runs onto the root radius, so it can't sit flat",
    ),
  )
}

///|
let four_mating_holes : Array[(Double, Double)] = [
  (50.0, 30.0),
  (-50.0, 30.0),
  (50.0, -30.0),
  (-50.0, -30.0),
]

///|
/// How much of `C` connector 9 takes, on a frame with one end of `B` at x `at`.
fn mating_lost(
  frame : Array[String],
  at : Double,
  holes : Array[(Double, Double)],
  mating : String,
  direction~ : String = "inward",
) -> (Double, Run) raise {
  let ep = mated_type(
    9,
    frame,
    [("B", 2, at, 1.0)],
    plate_rect(-80.0, 80.0, -60.0, 60.0, 10.0),
    holes,
    mating~,
    direction~,
  )
  let run = state_of([..frame, ep])
  (mating_volume(state_of(frame), "C") - mating_volume(run, "C"), run)
}

///|
test "a_column_flange_loses_exactly_the_hole_volume" {
  let (lost, run) = mating_lost(
    beam_onto_column(500.0),
    500.0,
    four_mating_holes,
    mating_of("22"),
  )
  assert_eq(mating_told(run, 9), (["clear clear clear clear"], []))
  mating_near(lost, 4.0 * round_area(11.0) * 12.0)
}

///|
let mating_rhs : String = "{\"kind\":\"rect_tube\",\"width\":\"200\",\"height\":\"200\",\"wall\":\"10\"}"

///|
test "a_box_column_is_cut_through_both_walls" {
  let (lost, run) = mating_lost(
    beam_onto_column(500.0, profile=mating_rhs),
    500.0,
    four_mating_holes,
    mating_of("22"),
  )
  assert_eq(mating_told(run, 9).1, [])
  let k = run.mating.get(9).unwrap().kinds[0]
  assert_true(k.tube && (k.thickness - 10.0).abs() < 1.0e-6)
  mating_near(lost, 2.0 * 4.0 * round_area(11.0) * 10.0)
}

///|
test "chamfers_cut_on_the_entry_face_and_the_far_side" {
  let (lost, run) = mating_lost(
    beam_onto_column(500.0),
    500.0,
    four_mating_holes,
    mating_of("22", top="2", bottom="1"),
  )
  // a Ø22 hole's ring taken off by a 45° chamfer `d` wide
  let ring = (d : Double) => {
    @values.TAU / 2.0 * (11.0 * d * d + d * d * d / 3.0)
  }
  mating_near(lost, 4.0 * (round_area(11.0) * 12.0 + ring(2.0) + ring(1.0)))
  // Each where it belongs: the first mm of the flange loses the wider top chamfer's cone, the last the
  // bottom one's.
  let before = state_of(beam_onto_column(500.0))
  let slab_lost = (x0 : Double) => {
    let slab = ws_box((x0, -200.0, -150.0), (1.0, 400.0, 300.0))
    let part = (run : Run) => {
      guard run.find("C") is Some(i) && run.bodies[i].shape.brep is Some(brep) else {
        fail("no column")
      }
      stock_mass(ws_with(brep, slab, Intersect)).0
    }
    part(before) - part(run)
  }
  let cone = (w : Double) => {
    @values.TAU /
    2.0 *
    ((w * w * w - (w - 1.0) * (w - 1.0) * (w - 1.0)) / 3.0 - 121.0)
  }
  mating_near(slab_lost(500.0), 4.0 * (round_area(11.0) + cone(13.0)))
  mating_near(slab_lost(511.0), 4.0 * (round_area(11.0) + cone(12.0)))
}

///|
test "a_hole_over_a_tubes_diaphragm_stops_at_the_wall" {
  // A diaphragm 30 thick across the column's inside under hole 1: holes 2 and 3 go through both walls,
  // hole 1 only through the near one, the diaphragm and the far wall left whole.
  let told = [15, -45].map(y => {
    let frame = [
      ..beam_onto_column(500.0, profile=mating_rhs),
      "{\"id\":4,\"name\":\"Rib\",\"type\":\"box\",\"suppressed\":false,\"body_names\":[\"Rib\"],\"corner\":[510,\{y},-90],\"length\":\"180\",\"width\":\"30\",\"height\":\"180\"}",
      "{\"id\":5,\"name\":\"Join\",\"type\":\"combine\",\"suppressed\":false,\"target\":\"C\",\"tools\":[\"Rib\"],\"operation\":\"join\"}",
    ]
    let (lost, run) = mating_lost(
      frame,
      500.0,
      [(50.0, 30.0), (50.0, -30.0), (-50.0, -30.0)],
      mating_of("22"),
    )
    let (holes, lines) = mating_told(run, 9)
    if holes[0] == "behind clear clear" {
      assert_true(run.mating.get(9).unwrap().kinds[0].tube)
      assert_eq(lines, ["EP-1.1: hole 1 sits on structure behind"])
      mating_near(lost, round_area(11.0) * 10.0 * (2.0 * 2.0 + 1.0))
    }
    holes[0]
  })
  assert_true(told.contains("behind clear clear"))
}

///|
let mating_corners : Array[(Double, Double)] = [
  (25.0, 25.0),
  (-25.0, 25.0),
  (25.0, -25.0),
  (-25.0, -25.0),
]

///|
test "another_connectors_face_plate_is_bolted_to_not_cut" {
  // EP-1 (outward) on A's end at 500 with a face plate: end plate 500 to 510, face plate 510 to 522. B
  // starts at 532 and EP-2's outward plate (522 to 532) meets the face plate.
  let frame = [
    plated_member(1, "A", (0.0, 0.0), (500.0, 0.0), profile=plated_tube),
    plated_member(2, "B", (532.0, 0.0), (1000.0, 0.0), profile=plated_tube),
  ]
  let first = mated_type(
    8,
    frame,
    [("A", 1, 500.0, 1.0)],
    plate_box(40.0, 10.0),
    mating_corners,
    mating=face_plate(50.0, 12.0),
    direction="outward",
  )
  let second = mated_type(
    9,
    frame,
    [("B", 2, 532.0, -1.0)],
    plate_box(40.0, 10.0),
    mating_corners,
    direction="outward",
    mark="EP-2",
  )
  let run = state_of([..frame, first, second])
  assert_eq(mating_told(run, 9), (["shared shared shared shared"], []))
  assert_eq(
    run.mating.get(9).unwrap().kinds[0].plate_to_plate,
    Some("EP-1.1 FP"),
  )
  let before = mating_volume(state_of([..frame, first]), "EP-1.1 FP")
  assert_true((mating_volume(run, "EP-1.1 FP") - before).abs() < 1.0e-6)
}

///|
let web_holes : Array[(Double, Double)] = [
  (40.0, 25.0),
  (-40.0, 25.0),
  (40.0, -25.0),
  (-40.0, -25.0),
]

///|
/// An upright I-column, its web across X at x 596 to 604, with a beam from each side to `b1` and `b2`.
fn both_sides(b1 : Double, b2 : Double) -> Array[String] {
  [
    plated_member(
      1,
      "C",
      (600.0, -300.0),
      (600.0, 300.0),
      profile=mating_column,
    ),
    plated_member(
      2,
      "B1",
      (0.0, 0.0),
      (b1, 0.0),
      profile=plated_tube,
      more=turned_90,
    ),
    plated_member(
      3,
      "B2",
      (1200.0, 0.0),
      (b2, 0.0),
      profile=plated_tube,
      more=turned_90,
    ),
  ]
}

///|
let web_plate : String = plate_rect(-60.0, 60.0, -40.0, 40.0, 10.0)

///|
test "beams_on_both_sides_of_a_web_share_bolts" {
  let frame = both_sides(596.0, 604.0)
  let first = mated_type(
    8,
    frame,
    [("B1", 2, 596.0, 1.0)],
    web_plate,
    web_holes,
  )
  let second = mated_type(
    9,
    frame,
    [("B2", 3, 604.0, -1.0)],
    web_plate,
    web_holes,
    mark="EP-2",
  )
  let run = state_of([..frame, first, second])
  assert_eq(mating_told(run, 8), (["clear clear clear clear"], []))
  assert_eq(mating_told(run, 9), (["shared shared shared shared"], []))
  // Cut once, by the first; the second cuts nothing.
  let before = mating_volume(state_of(frame), "C")
  let after_first = mating_volume(state_of([..frame, first]), "C")
  mating_near(before - after_first, 4.0 * round_area(9.0) * 8.0)
  assert_true((mating_volume(run, "C") - after_first).abs() < 1.0e-6)
}

///|
test "beams_drawn_to_a_webs_middle_bolt_to_the_web_not_each_others_ends" {
  // Each beam runs 4 into the web, so each plate does too, and the beams' ends meet inside it.
  let frame = both_sides(600.0, 600.0)
  let first = mated_type(
    8,
    frame,
    [("B1", 2, 600.0, 1.0)],
    web_plate,
    web_holes,
  )
  let second = mated_type(
    9,
    frame,
    [("B2", 3, 600.0, -1.0)],
    web_plate,
    web_holes,
    mark="EP-2",
  )
  let run = state_of([..frame, first, second])
  for
    row in [
      (8UL, "EP-1", "clear clear clear clear"),
      (9UL, "EP-2", "shared shared shared shared"),
    ] {
    let (id, mark, state) = row
    let k = run.mating.get(id).unwrap().kinds[0]
    assert_true(k.label.has_suffix("web") && (k.thickness - 8.0).abs() < 1.0e-6)
    let (holes, lines) = mating_told(run, id)
    assert_eq(holes, [state])
    assert_eq(lines, [
      "\{mark}.1: plate runs 4 mm into \{k.label}; turn on Fit Ends",
    ])
  }
  let before = mating_volume(state_of(frame), "C")
  let after_first = mating_volume(state_of([..frame, first]), "C")
  mating_near(before - after_first, 4.0 * round_area(9.0) * 8.0)
  assert_true((mating_volume(run, "C") - after_first).abs() < 1.0e-6)
}

///|
/// A box stiffener on the column's web, from x `x0` to 596, y 36..56, z ±100: under the plate's edge,
/// clear of its holes.
fn mating_stiffener(x0 : Double) -> String {
  "{\"id\":7,\"name\":\"Rib\",\"type\":\"box\",\"suppressed\":false,\"body_names\":[\"Rib\"],\"corner\":[\{x0},36,-100],\"length\":\"\{596.0 - x0}\",\"width\":\"20\",\"height\":\"200\"}"
}

///|
/// EP-1 on B1 drawn to the web's middle bolts to the web (its flat, 160 by the column's 600), clear, says
/// it runs 4 into it, and cuts its four holes through it.
fn bolts_to_the_web(frame : Array[String]) -> Unit raise {
  let ep = mated_type(9, frame, [("B1", 2, 600.0, 1.0)], web_plate, web_holes)
  let run = state_of([..frame, ep])
  let k = run.mating.get(9).unwrap().kinds[0]
  assert_true(k.label.has_suffix("web") && (k.thickness - 8.0).abs() < 1.0e-6)
  let (holes, lines) = mating_told(run, 9)
  assert_eq(holes, ["clear clear clear clear"])
  assert_eq(lines, ["EP-1.1: plate runs 4 mm into \{k.label}; turn on Fit Ends"])
  let b = @geom.Aabb2::from_iter(k.outline[0].iter())
  let sides = [b.max.x - b.min.x, b.max.y - b.min.y]
  sides.sort()
  assert_true(
    (sides[0] - 160.0).abs() < 1.0e-3 && (sides[1] - 600.0).abs() < 1.0e-3,
  )
  mating_near(
    mating_volume(state_of(frame), "C") - mating_volume(run, "C"),
    4.0 * round_area(9.0) * 8.0,
  )
}

///|
test "a_beam_drawn_to_a_webs_middle_alone_bolts_to_the_web" {
  bolts_to_the_web(both_sides(600.0, 604.0)[0:2].to_owned())
}

///|
test "a_beam_drawn_to_a_webs_middle_past_another_beams_end_bolts_to_the_web" {
  // B2 ends 2 into the web, nearer the plate's outer face than the web face it runs through.
  bolts_to_the_web(both_sides(600.0, 598.0))
}

///|
test "a_beam_drawn_to_a_webs_middle_past_another_beams_end_and_a_stiffener_bolts_to_the_web" {
  bolts_to_the_web([..both_sides(600.0, 600.0), mating_stiffener(591.0)])
}

///|
test "a_fitted_plate_clipping_a_stiffener_still_bolts_to_the_web" {
  let frame = [
    ..both_sides(596.0, 604.0)[0:2].to_owned(),
    mating_stiffener(590.0),
  ]
  let ep = mated_type(9, frame, [("B1", 2, 596.0, 1.0)], web_plate, web_holes)
  let run = state_of([..frame, ep])
  assert_eq(mating_told(run, 9), (["clear clear clear clear"], []))
  let k = run.mating.get(9).unwrap().kinds[0]
  assert_true(k.label.has_suffix("web") && (k.thickness - 8.0).abs() < 1.0e-6)
  mating_near(
    mating_volume(state_of(frame), "C") - mating_volume(run, "C"),
    4.0 * round_area(9.0) * 8.0,
  )
}

///|
test "one_connectors_ends_on_both_sides_of_a_web_cut_its_holes_once" {
  // The pattern has a hole off the middle (15, 0), so an end read with the wrong hand would miss it.
  let frame = both_sides(596.0, 604.0)
  let ep = mated_type(
    9,
    frame,
    [("B1", 2, 596.0, 1.0), ("B2", 3, 604.0, -1.0)],
    web_plate,
    [..web_holes, (15.0, 0.0)],
  )
  let run = state_of([..frame, ep])
  let (_, lines) = mating_told(run, 9)
  assert_eq(lines, [])
  for k in run.mating.get(9).unwrap().kinds {
    let want : HoleState = if k.ends == [1] { Clear } else { Shared }
    assert_true(k.holes.length() == 5 && k.holes.all(h => h == want))
  }
  mating_near(
    mating_volume(state_of(frame), "C") - mating_volume(run, "C"),
    5.0 * round_area(9.0) * 8.0,
  )
}

///|
test "one_connectors_ends_on_both_flanges_of_a_column_cut_both" {
  let frame = [
    ..beam_onto_column(500.0),
    plated_member(
      3,
      "B2",
      (1200.0, 0.0),
      (700.0, 0.0),
      profile=plated_tube,
      more=turned_90,
    ),
  ]
  let ep = mated_type(
    9,
    frame,
    [("B", 2, 500.0, 1.0), ("B2", 3, 700.0, -1.0)],
    plate_rect(-80.0, 80.0, -60.0, 60.0, 10.0),
    four_mating_holes,
    mating=mating_of("22"),
  )
  let run = state_of([..frame, ep])
  assert_eq(mating_told(run, 9).1, [])
  for k in run.mating.get(9).unwrap().kinds {
    assert_true(k.holes.all(h => h == Clear))
  }
  mating_near(
    mating_volume(state_of(frame), "C") - mating_volume(run, "C"),
    2.0 * 4.0 * round_area(11.0) * 12.0,
  )
}

///|
test "many_long_slots_are_sampled_within_the_scans_cap" {
  let holes : Array[@frame.HoleAt] = Array::makei(32, i => {
    x: -70.0 + 20.0 * (i % 8).to_double(),
    y: -45.0 + 30.0 * (i / 8).to_double(),
    vertical: false,
  })
  let ask = @frame.plate_samples(
    { ..square_plate, x0: -80, x1: 80, y0: -60, y1: 60, hole: 4, slot: 300, },
    holes,
    MAX_WALL_POINTS,
  )
  assert_true(ask.points.length() <= MAX_WALL_POINTS)
}

///|
test "a_mitred_pair_of_one_type_bolts_plate_to_plate" {
  let corner = plated_corner(600.0)
  let model = trim_model([corner])
  let ends = [
    plated_end(model, "T", (600.0, 0.0), (1.0, 1.0), 1),
    plated_end(model, "T (2)", (600.0, 0.0), (-1.0, -1.0), 2, line="pair2"),
  ]
  // The holes suit the mirror: the plates face each other.
  let holes = mating_holes([
    (15.0, 15.0),
    (-15.0, 15.0),
    (15.0, -15.0),
    (-15.0, -15.0),
  ])
  let ep = connector(
    9,
    ends,
    plate_box(30.0, 5.0),
    profile=plated_tube,
    variant="\"tilt\":0.7853981633974483,\"axis\":\"y\"",
    holes~,
    more=",\"mating\":{\"slot\":\"0\",\"hole_top\":\"0\",\"hole_bottom\":\"0\"}",
  )
  let run = state_of([corner, ep])
  assert_eq(mating_told(run, 9).1, [])
  let kinds = run.mating.get(9).unwrap().kinds
  let partners = kinds.map(k => k.plate_to_plate.unwrap())
  partners.sort()
  assert_eq(partners, ["EP-1.1", "EP-1.2"])
  for k in kinds {
    assert_true(k.holes.all(h => h == Shared))
  }
  // Neither plate is cut: each keeps its own four Ø18 holes.
  for name in ["EP-1.1", "EP-1.2"] {
    mating_near(
      mating_volume(run, name),
      (60.0 * 60.0 - 4.0 * round_area(9.0)) * 5.0,
    )
  }
}

///|
/// Tube `A` along X from the origin with a square end at x 500, and tube `B` at 30° from (520, 0) trimmed
/// flat to the plane x = 520: an angled end facing A's. `EP-1` (outward, its outer face at 510) on A's end,
/// then `EP-2` (outward onto it) on B's with `ep2`.
fn square_meets_angled(ep2 : Array[(Double, Double)]) -> Array[String] raise {
  let frame = [
    plated_member(1, "A", (0.0, 0.0), (500.0, 0.0), profile=plated_tube),
    plated_member(
      2,
      "B",
      (520.0, 0.0),
      (520.0 + 400.0 * 0.8660254037844387, 200.0),
      profile=plated_tube,
    ),
    trim_to(3, [member_ref(2, 1)], [
      "{\"type\":\"plane\",\"plane\":{\"type\":\"offset\",\"distance\":\"520\",\"base\":{\"type\":\"origin\",\"name\":\"YZ\"}}}",
    ]),
  ]
  let first = mated_type(
    8,
    frame,
    [("A", 1, 500.0, 1.0)],
    plate_box(40.0, 10.0),
    mating_corners,
    direction="outward",
  )
  let second = mated_type(
    9,
    frame,
    [("B", 2, 520.0, -1.0)],
    plate_box(40.0, 10.0),
    ep2,
    direction="outward",
    mark="EP-2",
    variant="\"tilt\":0.5235987755982988,\"axis\":\"y\"",
  )
  [..frame, first, second]
}

///|
test "a_square_end_meeting_an_angled_end_reports_a_missing_hole" {
  let run = state_of(square_meets_angled([..mating_corners, (0.0, 0.0)]))
  assert_eq(
    mating_told(run, 9),
    (["shared shared shared shared alone"], ["EP-2.1: EP-1.1 has no hole here"]),
  )
  assert_eq(run.mating.get(9).unwrap().kinds[0].plate_to_plate, Some("EP-1.1"))
}

///|
test "two_connectors_bolting_to_each_other_do_not_loop" {
  let run = state_of(square_meets_angled(mating_corners))
  // The earlier sees nothing (the later plate is not there yet); the later checks against it.
  assert_eq(mating_told(run, 8), ([], ["EP-1.1: nothing behind this plate"]))
  assert_eq(mating_told(run, 9), (["shared shared shared shared"], []))
  for name in ["EP-1.1", "EP-2.1"] {
    mating_near(
      mating_volume(run, name),
      (80.0 * 80.0 - 4.0 * round_area(9.0)) * 10.0,
    )
  }
}

///|
test "a_left_handed_end_reads_and_cuts_an_asymmetric_pattern_where_it_lies" {
  // Beam B between two columns, its ends of opposite hands. Each column has a stiffener behind its flange
  // on one side of the web only, where plate x 55 lands at both ends: hole 1 is over it, hole 2 at -30
  // clear. Both ends read alike: one kind.
  let told = [40, -70].map(z => {
    let frame = []
    for row in [(1, "C1", 600.0, 512), (3, "C2", -100.0, -188)] {
      let (id, name, x, inside) = row
      frame.push(
        plated_member(
          id,
          name,
          (x, -300.0),
          (x, 300.0),
          profile=mating_column,
          more=turned_90,
        ),
      )
      frame.push(
        "{\"id\":\{id + 20},\"name\":\"Rib\{id}\",\"type\":\"box\",\"suppressed\":false,\"body_names\":[\"Rib\{id}\"],\"corner\":[\{inside},-100,\{z}],\"length\":\"176\",\"width\":\"200\",\"height\":\"30\"}",
      )
      frame.push(
        "{\"id\":\{id + 30},\"name\":\"Join\{id}\",\"type\":\"combine\",\"suppressed\":false,\"target\":\"\{name}\",\"tools\":[\"Rib\{id}\"],\"operation\":\"join\"}",
      )
    }
    frame.push(
      plated_member(
        2,
        "B",
        (0.0, 0.0),
        (500.0, 0.0),
        profile=plated_tube,
        more=turned_90,
      ),
    )
    let ep = mated_type(
      9,
      frame,
      [("B", 2, 0.0, -1.0), ("B", 2, 500.0, 1.0)],
      plate_rect(-80.0, 80.0, -60.0, 60.0, 10.0),
      [(55.0, 0.0), (-30.0, 0.0)],
    )
    let run = state_of([..frame, ep])
    let (holes, lines) = mating_told(run, 9)
    if holes == ["behind clear"] {
      assert_eq(run.mating.get(9).unwrap().kinds[0].ends, [1, 2])
      assert_eq(lines, ["EP-1.1, EP-1.2: hole 1 sits on structure behind"])
      let before = state_of(frame)
      for name in ["C1", "C2"] {
        mating_near(
          mating_volume(before, name) - mating_volume(run, name),
          round_area(9.0) * 2.0 * 12.0,
        )
      }
    }
    holes.join(", ")
  })
  // on the web's other side no hole is over a stiffener
  assert_true(told.contains("behind clear") && told.contains("clear clear"))
}

///|
test "an_outward_plate_cuts_the_face_it_stands_on" {
  // The beam stops 10 short of the flange; the outward plate fills the gap.
  let (lost, run) = mating_lost(
    beam_onto_column(490.0),
    490.0,
    four_mating_holes,
    mating_of("22"),
    direction="outward",
  )
  assert_eq(mating_told(run, 9), (["clear clear clear clear"], []))
  assert_true(run.mating.get(9).unwrap().kinds[0].gap.abs() < 1.0e-6)
  mating_near(lost, 4.0 * round_area(11.0) * 12.0)
}

///|
test "a_plate_across_both_flange_toes_bolts_to_both" {
  let frame = beam_onto_column(500.0, turn="")
  let plate = plate_rect(-110.0, 110.0, -60.0, 60.0, 10.0)
  let toes = [(-94.0, 0.0), (94.0, 0.0)]
  let with_holes = (holes : Array[(Double, Double)]) => {
    let ep = mated_type(
      9,
      frame,
      [("B", 2, 500.0, 1.0)],
      plate,
      holes,
      mating=mating_of("6"),
    )
    state_of([..frame, ep])
  }
  let run = with_holes([..toes, (0.0, 0.0)])
  assert_eq(
    mating_told(run, 9),
    (["clear clear off"], ["EP-1.1: hole 3 sits off the member"]),
  )
  let outline = run.mating.get(9).unwrap().kinds[0].outline
  assert_eq(outline.length(), 2)
  for ring in outline {
    let b = @geom.Aabb2::from_iter(ring.iter())
    assert_true(
      (b.max.x - b.min.x - 12.0).abs() < 1.0e-3 &&
      (b.max.y - b.min.y - 600.0).abs() < 1.0e-3,
    )
  }
  // Without the hole between the toes, the column loses exactly the two holes through its toes.
  mating_near(
    mating_volume(state_of(frame), "C") - mating_volume(with_holes(toes), "C"),
    2.0 * round_area(3.0) * 200.0,
  )
}
