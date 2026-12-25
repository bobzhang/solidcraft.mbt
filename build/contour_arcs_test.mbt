// Contour flanges with arcs between their lines. New in this port: the volumes and areas are worked
// out by hand, from the length of the sheet's middle line.

///|
fn arcs_rolled(sketch : String, step : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":40,"params":[],
        #|"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},
        #|"features":[
        #|{"id":1,"name":"K1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],SKETCH}},
        #|STEP]}
      )
      .replace(old="SKETCH", new=sketch)
      .replace(old="STEP", new=step),
    ),
  )
}

///|
fn comes_to(model : @build.Model, volume : Double, area : Double) -> Unit raise {
  assert_true(model.features().all(f => f.reason() is None))
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-9 * volume)
  assert_true((m.area - area).abs() < 1.0e-9 * area)
}

///|
test "an arc between two walls" {
  let model = arcs_rolled(
    (
      #|"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[43.0,0.0],"fixed":false},{"id":"p2","pos":[50.0,7.0],"fixed":false},{"id":"p3","pos":[43.0,7.0],"fixed":false},{"id":"p4","pos":[50.0,45.0],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r0","construction":false,"type":"arc","c":3,"a":1,"b":2},{"id":"l1","construction":false,"type":"line","a":2,"b":4}]
    ),
    (
      #|{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l0","r0","l1"],"distance":"30","body_names":["P"]}
    ),
  )
  comes_to(model, 5613.9822368615505, 6108.247719318987)
}

///|
test "the arc's radius is its outside where the sheet lies inside" {
  let model = arcs_rolled(
    (
      #|"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[43.0,0.0],"fixed":false},{"id":"p2","pos":[50.0,7.0],"fixed":false},{"id":"p3","pos":[43.0,7.0],"fixed":false},{"id":"p4","pos":[50.0,45.0],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r0","construction":false,"type":"arc","c":3,"a":1,"b":2},{"id":"l1","construction":false,"type":"line","a":2,"b":4}]
    ),
    (
      #|{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l0","r0","l1"],"distance":"30","body_names":["P"],"flip":true}
    ),
  )
  comes_to(model, 5425.486677646162, 5907.18578948924)
}

///|
test "a profile through the middle of the sheet" {
  let model = arcs_rolled(
    (
      #|"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[43.0,0.0],"fixed":false},{"id":"p2","pos":[50.0,7.0],"fixed":false},{"id":"p3","pos":[43.0,7.0],"fixed":false},{"id":"p4","pos":[50.0,45.0],"fixed":false},{"id":"p5","pos":[90.0,45.0],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r0","construction":false,"type":"arc","c":3,"a":1,"b":2},{"id":"l1","construction":false,"type":"line","a":2,"b":4},{"id":"l2","construction":false,"type":"line","a":4,"b":5}]
    ),
    (
      #|{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l0","r0","l1","l2"],"distance":"30","body_names":["P"],"orientation":"center","reverse":true,"symmetric":true}
    ),
  )
  comes_to(model, 15684.955592153876, 16447.787445225673)
}

///|
test "a profile on the sheet's other side" {
  let model = arcs_rolled(
    (
      #|"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[43.0,0.0],"fixed":false},{"id":"p2","pos":[50.0,7.0],"fixed":false},{"id":"p3","pos":[43.0,7.0],"fixed":false},{"id":"p4","pos":[50.0,31.0],"fixed":false},{"id":"p5","pos":[41.0,40.0],"fixed":false},{"id":"p6","pos":[41.0,31.0],"fixed":false},{"id":"p7","pos":[5.0,40.0],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r0","construction":false,"type":"arc","c":3,"a":1,"b":2},{"id":"l1","construction":false,"type":"line","a":2,"b":4},{"id":"r1","construction":false,"type":"arc","c":6,"a":4,"b":5},{"id":"l2","construction":false,"type":"line","a":5,"b":7}]
    ),
    (
      #|{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l0","r0","l1","r1","l2"],"distance":"30","body_names":["P"],"orientation":"side2","flip":true}
    ),
  )
  comes_to(model, 7876.460032938489, 8521.557368467722)
}

///|
test "rolls unfold about their middle, bends by the rule" {
  let model = arcs_rolled(
    (
      #|"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[43.0,0.0],"fixed":false},{"id":"p2","pos":[50.0,7.0],"fixed":false},{"id":"p3","pos":[43.0,7.0],"fixed":false},{"id":"p4","pos":[50.0,45.0],"fixed":false},{"id":"p5","pos":[90.0,45.0],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r0","construction":false,"type":"arc","c":3,"a":1,"b":2},{"id":"l1","construction":false,"type":"line","a":2,"b":4},{"id":"l2","construction":false,"type":"line","a":4,"b":5}]
    ),
    (
      #|{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l0","r0","l1","l2"],"distance":"30","body_names":["P"]},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
  )
  comes_to(model, 7784.681330618017, 8423.660085992551)
}

///|
let l_with_an_arc =
  #|"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[43,0],"fixed":false},{"id":"p2","pos":[50,7],"fixed":false},{"id":"p3","pos":[43,7],"fixed":false},{"id":"p4","pos":[50,45],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"r0","type":"arc","c":3,"a":1,"b":2,"construction":false},{"id":"l1","type":"line","a":2,"b":4,"construction":false}]

///|
fn contour_along(curves : String, more~ : String = "") -> String {
  "{\"id\":2,\"name\":\"C2\",\"type\":\"sheet_contour\",\"suppressed\":false,\"sketch\":1,\"curves\":[\{curves}],\"distance\":\"30\",\"body_names\":[\"P\"]\{more}}"
}

///|
test "a roll has a panel's names and no bend's" {
  let model = arcs_rolled(l_with_an_arc, contour_along("\"l0\",\"r0\",\"l1\""))
  guard! model.own_bodies() is [body]
  let names = body.shape.faces.map(f => f.name)
  for name in ["F2:top:r0", "F2:bottom:r0", "F2:top:l0", "F2:bottom:l1"] {
    assert_eq(names.filter(n => n == name).length(), 1)
  }
  assert_false(names.any(n => n.contains("bend")))
}

///|
test "a roll is drawn by three lines and is no bend of the flat" {
  let model = arcs_rolled(l_with_an_arc, contour_along("\"l0\",\"r0\",\"l1\""))
  guard! model.flat_drawing("P") is Ok(flat)
  assert_eq(flat.sheet.bend_count, 0)
  assert_true(flat.sheet.bends.is_empty())
  assert_eq(flat.sheet.rolls.length(), 3)
  for line in flat.sheet.rolls {
    assert_true(((line.1.y - line.0.y).abs() - 30.0).abs() < 1.0e-9)
  }
  // The arc is the outside of the sheet's inside: its middle is a millimetre further out.
  let wide = (flat.sheet.rolls[0].0.x - flat.sheet.rolls[1].0.x).abs()
  assert_true((wide - 8.0 * 3.141592653589793 / 2.0).abs() < 1.0e-9)
}

///|
fn contour_refused(model : @build.Model) -> String {
  model.features()[1].reason().unwrap_or("made")
}

///|
test "profiles that make no sheet" {
  let points =
    #|"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[43,0],"fixed":false},{"id":"p2","pos":[50,7],"fixed":false},{"id":"p3","pos":[43,7],"fixed":false},{"id":"p4","pos":[80,7],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"r0","type":"arc","c":3,"a":1,"b":2,"construction":false},{"id":"l1","type":"line","a":2,"b":4,"construction":false}]
  assert_eq(
    contour_refused(arcs_rolled(points, contour_along("\"l0\",\"r0\",\"l1\""))),
    "not supported yet: the arc `r0` is not tangent to the curve beside it: make it tangent, or draw a line there for a bend (#15576)",
  )
  let tight = l_with_an_arc
    .replace(old="[43,0]", new="[48,0]")
    .replace(old="[43,7]", new="[48,2]")
    .replace(old="[50,7]", new="[50,2]")
  assert_eq(
    contour_refused(
      arcs_rolled(
        tight,
        contour_along("\"l0\",\"r0\",\"l1\"", more=",\"flip\":true"),
      ),
    ),
    "a contour arc's radius is no larger than the sheet is thick",
  )
}

///|
/// A sheet 30 wide and 2 thick whose middle line is `long` has this volume and area.
fn strip_measures(model : @build.Model, long : Double) -> Unit raise {
  comes_to(model, 60.0 * long, 64.0 * long + 120.0)
}

///|
test "a profile that ends or starts with an arc" {
  let quarter = 8.0 * 3.141592653589793 / 2.0
  strip_measures(
    arcs_rolled(l_with_an_arc, contour_along("\"l0\",\"r0\"")),
    43.0 + quarter,
  )
  strip_measures(
    arcs_rolled(l_with_an_arc, contour_along("\"r0\",\"l1\"")),
    38.0 + quarter,
  )
  strip_measures(
    arcs_rolled(l_with_an_arc, contour_along("\"r0\"")),
    quarter,
  )
}

///|
test "arcs that run on into each other" {
  let two =
    #|"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[43,0],"fixed":false},{"id":"p2","pos":[50,7],"fixed":false},{"id":"p3","pos":[43,7],"fixed":false},{"id":"p4","pos":[57,14],"fixed":false},{"id":"p5","pos":[57,7],"fixed":false},{"id":"p6","pos":[90,14],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"r0","type":"arc","c":3,"a":1,"b":2,"construction":false},{"id":"r1","type":"arc","c":5,"a":4,"b":2,"construction":false},{"id":"l1","type":"line","a":4,"b":6,"construction":false}]
  let model = arcs_rolled(two, contour_along("\"l0\",\"r0\",\"r1\",\"l1\""))
  // The second arc turns the other way: its middle is a millimetre further in.
  strip_measures(model, 76.0 + (8.0 + 6.0) * 3.141592653589793 / 2.0)
  guard! model.flat_drawing("P") is Ok(flat)
  assert_eq(flat.sheet.bend_count, 0)
  assert_eq(flat.sheet.rolls.length(), 6)
}
