// Cuts that open the flat pattern otherwise than their bore. The numbers are the original's own
// flat pattern of the same designs.

///|
/// A plate 200 by 100, `thick` mm thick, with a flange along its edge at x = 200 and `steps` after.
fn plate_with(thick : String, steps : String) -> @build.Model raise {
  let corners = [(0, 0), (200, 0), (200, 100), (0, 100)]
  let points = Array::makei(4, i => {
    "{\"id\":\"p\{i + 1}\",\"pos\":[\{corners[i].0},\{corners[i].1}],\"fixed\":false}"
  })
  let curves = Array::makei(4, i => {
    "{\"id\":\"l\{i + 1}\",\"type\":\"line\",\"a\":\{i + 1},\"b\":\{(i + 1) % 4 + 1},\"construction\":false}"
  })
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/95\",\"name\":\"t\",\"units\":\"mm\",\"params\":[],\"next_id\":90,\"next_component_color_index\":0,\"sheet\":{\"active\":\"AL2\",\"rules\":[{\"name\":\"AL2\",\"thickness\":\"\{thick} mm\",\"bend_radius\":\"2 mm\",\"k_factor\":\"0.44\",\"gap\":\"2 mm\",\"hem_gap\":\"0.01 mm\",\"relief_width\":\"Thickness\",\"relief_depth\":\"Thickness * 0.5\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\"}]},\"features\":[" +
      "{\"id\":1,\"name\":\"Sk1\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"l\":4,\"p\":4},\"curves\":[" +
      curves.join(",") +
      "],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]}," +
      points.join(",") +
      "]}},{\"id\":2,\"name\":\"base\",\"type\":\"sheet_base\",\"suppressed\":false,\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"P\"],\"flip\":false}," +
      "{\"id\":3,\"name\":\"flange\",\"type\":\"sheet_flange\",\"suppressed\":false,\"edges\":[[200,50,\{thick}]],\"edge_names\":[\"F2:side:l2|F2:top\"],\"height\":\"30\",\"angle\":\"90 deg\",\"position\":\"inside\"}," +
      steps +
      "]}",
    ),
  )
}

///|
test "a countersink deeper than the sheet opens its flat wider than its bore" {
  let hole = (x : Int32, wide : Int32) => {
    "{\"id\":5,\"name\":\"hole5\",\"type\":\"hole\",\"suppressed\":false,\"position\":[\{x},50,2],\"direction\":[0,0,-1],\"diameter\":\"\{wide}\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"9\",\"cs_angle\":\"90 deg\"}}"
  }
  let opened = (x : Int32, wide : Int32) => {
    guard plate_with("2", hole(x, wide)).flat_drawing("P") is Ok(flat) else {
      fail("no flat")
    }
    flat.sheet.regions
  }
  // 9 across and 2 deep at 45 degrees: 5 across at the other face, wider than a bore of 4.
  for one in [(4, 2.5), (6, 3.0)] {
    let (bore, radius) = one
    guard opened(50, bore) is [{ holes: [{ segs, }], .. }] else {
      fail("not one opening")
    }
    for s in segs {
      assert_true(s is Arc(radius=r, ..) && (r - radius).abs() < 1.0e-9)
    }
  }
  // One that only touches the edge is round still.
  guard plate_with(
      "1", "{\"id\":5,\"name\":\"hole5\",\"type\":\"hole\",\"suppressed\":false,\"position\":[20,2,1],\"direction\":[0,0,-1],\"diameter\":\"2\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"6\",\"cs_angle\":\"90 deg\"}}",
    ).flat_drawing("P")
    is Ok(touching) else {
    fail("no flat")
  }
  assert_true(
    touching.sheet.regions
    is [{ holes: [{ segs: [Arc(radius=r, ..), ..], }], .. }] &&
    (r - 2.0).abs() < 1.0e-9,
  )
  // Near the edge it is a notch in the outline.
  guard opened(2, 4) is [{ outer, holes: [], }] else { fail("no notch") }
  assert_true(
    outer.segs.any(s => s is Arc(radius=r, ..) && (r - 2.5).abs() < 1.0e-9),
  )
}

///|
test "a cut that only touches a bend is in the flat" {
  // Its rim reaches x = 195, where the bend of a sheet 3 mm thick begins.
  let cut = "{\"id\":5,\"name\":\"unfold5\",\"type\":\"sheet_unfold\",\"suppressed\":false}," +
    "{\"id\":6,\"name\":\"cylinder6\",\"type\":\"cylinder\",\"suppressed\":false,\"base\":[192,50,-1],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"10\",\"operation\":\"cut\"}," +
    "{\"id\":7,\"name\":\"unfold7\",\"type\":\"sheet_unfold\",\"suppressed\":false,\"refold\":true}"
  for thick in ["2.9", "3"] {
    guard plate_with(thick, cut).flat_drawing("P") is Ok(flat) else {
      fail("no flat")
    }
    assert_true(flat.left_out.is_empty())
    assert_true(
      flat.sheet.regions
      is [{ holes: [{ segs: [Arc(radius=r, ..), ..], }], .. }] &&
      (r - 3.0).abs() < 1.0e-9,
    )
  }
}

///|
test "a hole that only touches the sheet's edge is in the flat" {
  for
    kind in [
      "\"type\":\"simple\"", "\"type\":\"countersink\",\"cs_diameter\":\"6\",\"cs_angle\":\"90 deg\"",
    ] {
    let hole = "{\"id\":5,\"name\":\"hole5\",\"type\":\"hole\",\"suppressed\":false,\"position\":[37.5,2,1.5],\"direction\":[0,0,-1],\"diameter\":\"4\",\"hole\":{\{kind}}}"
    guard plate_with("1.5", hole).flat_drawing("P") is Ok(flat) else {
      fail("no flat")
    }
    assert_true(
      flat.sheet.regions
      is [{ holes: [{ segs: [Arc(radius=r, ..), ..], }], .. }] &&
      (r - 2.0).abs() < 1.0e-9,
    )
  }
}
