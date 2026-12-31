// Holes drilled into a sheet's rim, bends with no relief, reliefs that part the sheet:
// `a_hole_drilled_into_a_rim_is_a_bore_the_sheet_keeps_when_it_unfolds`,
// `a_blind_hole_into_a_rim_is_as_deep_as_drilled` and
// `a_bend_relief_left_out_is_reported_on_the_flange` of `crates/engine/src/cmd/sheet_tests.rs`.
// The other volumes are SolidCraft 0.70.0's.

///|
/// The volume of the one body of a design, and what its last step says.
fn last_made(text : String) -> (Double, Array[String]) raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features().last() is Some(last)
  @debug.assert_eq(last.reason(), None)
  guard! model.bodies() is [{ brep: Some(brep), not_final: None, .. }]
  (@tess.measure(brep).volume, last.notes)
}

///|
fn nearly_is(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-9 * b
}

///|
const BORED_THROUGH : String =
  #|{"format":"solidcraft/99","name":"rim bore 0","units":"mm","next_id":40,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2.5","k_factor":"0.44","bend_radius":"2.5"}]},"features":[{"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[60,0],"fixed":false},{"id":"p3","pos":[60,40],"fixed":false},{"id":"p4","pos":[0,40],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}],"constraints":[],"counters":{"c":99,"p":99,"l":99,"a":99}},"id":1,"name":"X1","suppressed":false},{"type":"sheet_base","sketch":1,"profiles":{"type":"all"},"flip":false,"body_names":["P"],"id":2,"name":"X2","suppressed":false},{"type":"sheet_flange","edges":[[30,40,0]],"height":"30","angle":"90 deg","position":"inside","id":3,"name":"X3","suppressed":false},{"type":"hole","position":[60,20,1.25],"direction":[-1,0,0],"diameter":"1.5","id":4,"name":"X4","suppressed":false}]}

///|
const BORED_FLAT : String =
  #|{"format":"solidcraft/99","name":"rim bore 1","units":"mm","next_id":40,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2.5","k_factor":"0.44","bend_radius":"2.5"}]},"features":[{"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[60,0],"fixed":false},{"id":"p3","pos":[60,40],"fixed":false},{"id":"p4","pos":[0,40],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}],"constraints":[],"counters":{"c":99,"p":99,"l":99,"a":99}},"id":1,"name":"X1","suppressed":false},{"type":"sheet_base","sketch":1,"profiles":{"type":"all"},"flip":false,"body_names":["P"],"id":2,"name":"X2","suppressed":false},{"type":"sheet_flange","edges":[[30,40,0]],"height":"30","angle":"90 deg","position":"inside","id":3,"name":"X3","suppressed":false},{"type":"hole","position":[60,20,1.25],"direction":[-1,0,0],"diameter":"1.5","id":4,"name":"X4","suppressed":false},{"type":"sheet_unfold","body":"P","id":5,"name":"X5","suppressed":false}]}

///|
const BORED_BLIND : String =
  #|{"format":"solidcraft/99","name":"blind rim bore 0","units":"mm","next_id":40,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2.5","k_factor":"0.44","bend_radius":"2.5"}]},"features":[{"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[60,0],"fixed":false},{"id":"p3","pos":[60,40],"fixed":false},{"id":"p4","pos":[0,40],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}],"constraints":[],"counters":{"c":99,"p":99,"l":99,"a":99}},"id":1,"name":"X1","suppressed":false},{"type":"sheet_base","sketch":1,"profiles":{"type":"all"},"flip":false,"body_names":["P"],"id":2,"name":"X2","suppressed":false},{"type":"sheet_flange","edges":[[30,40,0]],"height":"30","angle":"90 deg","position":"inside","id":3,"name":"X3","suppressed":false},{"type":"hole","position":[30,0,1.25],"direction":[0,1,0],"diameter":"1.5","depth":"10","id":4,"name":"X4","suppressed":false}]}

///|
const BORED_FOLDED : String =
  #|{"format":"solidcraft/99","name":"bore, fold, it moves","units":"mm","next_id":40,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2.5","k_factor":"0.44","bend_radius":"2.5"}]},"features":[{"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[60,0],"fixed":false},{"id":"p3","pos":[60,40],"fixed":false},{"id":"p4","pos":[0,40],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":1,"construction":false}],"constraints":[],"counters":{"c":99,"p":99,"l":99,"a":99}},"id":1,"name":"X1","suppressed":false},{"type":"sheet_base","sketch":1,"profiles":{"type":"all"},"flip":false,"body_names":["P"],"id":2,"name":"X2","suppressed":false},{"type":"hole","position":[60,20,1.25],"direction":[-1,0,0],"diameter":"1.5","depth":"10","id":3,"name":"X3","suppressed":false},{"type":"sheet_fold","a":[30,0,2.5],"b":[30,40,2.5],"angle":"90 deg","position":"centerline","fixed":[5,30,2.5],"id":4,"name":"X4","suppressed":false}]}

///|
const UNRELIEVED : String =
  #|{"format":"solidcraft/99","name":"relief 0 wide","units":"mm","next_id":40,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2 mm","k_factor":"0.5","bend_radius":"1 mm","gap":"0.5 mm","relief_width":"0 mm"}]},"features":[{"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[160,0],"fixed":false},{"id":"p3","pos":[160,30],"fixed":false},{"id":"p4","pos":[20,30],"fixed":false},{"id":"p5","pos":[20,60],"fixed":false},{"id":"p6","pos":[0,60],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":1,"construction":false}],"constraints":[],"counters":{"p":99,"l":99,"c":99}},"id":1,"name":"X1","suppressed":false},{"type":"sheet_base","sketch":1,"profiles":{"type":"all"},"flip":false,"body_names":["P"],"id":2,"name":"X2","suppressed":false},{"type":"sheet_flange","edges":[[90,30,2]],"height":"15","angle":"90 deg","position":"inside","id":3,"name":"X3","suppressed":false}]}

///|
const PARTED : String =
  #|{"format":"solidcraft/99","name":"tray 90 round 100 mm","units":"mm","next_id":40,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2 mm","k_factor":"0.5","bend_radius":"1 mm","gap":"0.5 mm","corner_relief_shape":"round","corner_relief":"100 mm"}]},"features":[{"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[120,0],"fixed":false},{"id":"p3","pos":[120,90],"fixed":false},{"id":"p4","pos":[0,90],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false}],"constraints":[],"counters":{"p":99,"l":99,"c":99}},"id":1,"name":"X1","suppressed":false},{"type":"sheet_base","sketch":1,"profiles":{"type":"all"},"flip":false,"body_names":["P"],"id":2,"name":"X2","suppressed":false},{"type":"sheet_flange","edges":[[60,0,2],[120,45,2],[60,90,2],[0,45,2]],"height":"38.6","angle":"90 deg","position":"inside","id":3,"name":"X3","suppressed":false}]}

///|
test "a hole drilled into a rim is a bore the sheet keeps when it unfolds" {
  let bore = PI * 0.75 * 0.75
  // 60 through the base, folded and laid flat
  assert_true(
    nearly_is(last_made(BORED_THROUGH).0, 9883.572933793966 - bore * 60.0),
  )
  assert_true(
    nearly_is(last_made(BORED_FLAT).0, 9848.230016469244 - bore * 60.0),
  )
  // 10 deep, as drilled
  assert_true(
    nearly_is(last_made(BORED_BLIND).0, 9883.572933793966 - bore * 10.0),
  )
}

///|
test "the flat of a sheet bored along a panel says so" {
  let model = @build.Model::open(@utf8.encode(BORED_THROUGH))
  guard! model.flat_drawing("P") is Ok(flat)
  assert_eq(flat.sheet.regions.map(r => r.holes.length()), [0])
  assert_true(flat.pockets.is_empty())
  @debug.assert_eq(flat.left_out, [
    "the holes drilled along a panel of `P` into its rim, to be drilled after cutting",
  ])
}

///|
test "a bore goes with the side that folds, with a word" {
  let (volume, notes) = last_made(BORED_FOLDED)
  assert_true(nearly_is(volume, 6023.561944901923 - PI * 0.75 * 0.75 * 10.0))
  @debug.assert_eq(notes, [
    "`P`: a hole drilled along the panel goes with the side that folds; SolidCraft loses it there",
  ])
}

///|
test "a bend relief left out is reported on the flange" {
  let (volume, notes) = last_made(UNRELIEVED)
  // 2 thick: the bar and its leg less the setback, the bend's allowance and the flange's 12
  let area = 5400.0 - 140.0 * 3.0 + 140.0 * (PI + 12.0)
  assert_true(nearly_is(volume, 2.0 * area))
  @debug.assert_eq(notes, [
    "no bend relief at (20.000, 27.000, 2.000): the relief width 0.0000 mm leaves nothing to cut",
  ])
}

///|
test "corner reliefs that take the bends away leave loose walls, with a word" {
  let (volume, notes) = last_made(PARTED)
  assert_true((volume - 10078.6131895).abs() < 1.0e-5)
  @debug.assert_eq(notes, ["the sheet comes apart into 3 pieces"])
}
