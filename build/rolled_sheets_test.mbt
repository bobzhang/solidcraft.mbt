// Rolled faces made sheet metal and laid flat. Each design was given to SolidCraft 0.70.0, and the
// volumes, areas and places here are its answers.

///|
/// The last step leaves one body with this volume and area, in this box.
fn rolls_to(
  text : String,
  volume : Double,
  area : Double,
  low : @values.Vec3,
  high : @values.Vec3,
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  for f in model.features() {
    assert_eq(f.reason(), None)
  }
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  if (m.volume - volume).abs() > 1.0e-6 * volume ||
    (m.area - area).abs() > 1.0e-6 * area {
    fail("\{m.volume} \{m.area}")
  }
  for two in [(m.min, low), (m.max, high)] {
    let d = two.0 - two.1
    if d.x.abs() + d.y.abs() + d.z.abs() > 1.0e-4 {
      fail("box \{two.0.x} \{two.0.y} \{two.0.z}")
    }
  }
}

///|
test "rolled sheet: tube inside folded" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"27.5","height":"60","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[11,-13.25,60],[11,-13.25,0]]}
    #|]}
  rolls_to(
    text,
    24382.087601550,
    20618.406334625,
    @values.vec3(-17.500000000, -32.500000000, 0.000000000),
    @values.vec3(37.500000000, 22.500000000, 60.000000000),
  )
}

///|
test "rolled sheet: cone outside folded" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[0,0,0],"axis":[0,0,1],"radius":"40","top_radius":"56.0","height":"60","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cone","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[1,-12.0,60],[1,-12.0,0]],"direction":"outside"}
    #|]}
  rolls_to(
    text,
    47599.756266646,
    39923.381059291,
    @values.vec3(-58.415587349, -58.415587349, -0.644156627),
    @values.vec3(58.401035282, 58.415587349, 60.000000000),
  )
}

///|
test "rolled sheet: half outside folded" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"15","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"corner":[10,-50,-5],"length":"75","width":"90","height":"40","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[5.5,-4,30],[5.5,-4,0],[10,-4,15.0]],"direction":"outside"}
    #|]}
  rolls_to(
    text,
    3828.816046575,
    3468.307240365,
    @values.vec3(-7.500000000, -22.500000000, 0.000000000),
    @values.vec3(10.000000000, 12.500000000, 30.000000000),
  )
}

///|
test "rolled sheet: tube inside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"40","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[11,-17.0,45],[11,-17.0,0]]},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    27118.300010963,
    23124.897787035,
    @values.vec3(10.000000000, 19.968562500, 0.000000000),
    @values.vec3(55.000000000, 261.020118153, 2.500000000),
  )
}

///|
test "rolled sheet: cone outside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[0,0,0],"axis":[0,0,1],"radius":"20","top_radius":"14.0","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cone","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[1,-6.0,30],[1,-6.0,0]],"direction":"outside"},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    8553.317532275,
    7554.791383205,
    @values.vec3(27.063690957, 1.326574647, 97.500000000),
    @values.vec3(108.222260086, 101.638225461, 100.000000000),
  )
}

///|
test "rolled sheet: halfcone outside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"27.5","top_radius":"19.25","height":"60","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cone","suppressed":false},
    #|{"corner":[10,-87.5,-5],"length":"137.5","width":"165.0","height":"70","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[1.75,-4,60],[1.75,-4,0],[10,-4,30.0]],"direction":"outside"},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    11707.898444101,
    10055.766988717,
    @values.vec3(130.469614047, -131.315547581, 197.500000000),
    @values.vec3(216.161524181, -36.938007872, 200.000000000),
  )
}

///|
test "rolled sheet: recog inside folded" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"27.5","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"faces":[[11,-13.25,45],[11,-13.25,0]],"thickness":"2.5","id":2,"name":"S2","type":"shell","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_recognize","suppressed":false}
    #|]}
  rolls_to(
    text,
    18286.565701162,
    15666.988814315,
    @values.vec3(-17.500000000, -32.500000000, 0.000000000),
    @values.vec3(37.500000000, 22.500000000, 45.000000000),
  )
}

///|
test "rolled sheet: notch outside folded" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[0,0,0],"axis":[0,0,1],"radius":"20","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"corner":[-60,-4,20],"length":"120","width":"8","height":"20","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[1,-6.0,0],[0,-14.0,30],[0,14.0,30],[0,-4,26],[0,4,26],[0,0,20]],"direction":"outside"}
    #|]}
  rolls_to(
    text,
    9386.722251650,
    8413.684990210,
    @values.vec3(-22.500000000, -22.500000000, 0.000000000),
    @values.vec3(22.500000000, 22.500000000, 30.000000000),
  )
}

///|
test "rolled sheet: lean outside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[0,0,0],"axis":[0.2672612419124244,0.5345224838248488,0.8017837257372732],"radius":"15","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[12.026755886059098,24.053511772118195,36.08026765817729],[0.0,0.0,0.0]],"direction":"outside"},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    11181.760639650,
    9667.375651260,
    @values.vec3(0.000000000, -51.155872954, -35.484000337),
    @values.vec3(44.031238129, 39.552008052, 31.660878717),
  )
}

///|
test "rolled sheet: windowbox inside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"40","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"corner":[-110,-8,19.5],"length":"240","width":"6","height":"6","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[11,-17.0,45],[11,-17.0,0],[10,-8,22.5],[10,-2,22.5],[10,-5,19.5],[10,-5,25.5]]},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    26943.761119207,
    23103.446304216,
    @values.vec3(10.000000000, 19.968562500, 0.000000000),
    @values.vec3(55.000000000, 261.020118153, 2.500000000),
  )
}

///|
test "rolled sheet: notch inside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"40","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"corner":[-110,-9,35],"length":"240","width":"8","height":"20","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[11,-17.0,0],[10,-33.0,45],[10,23.0,45],[10,-9,41],[10,-1,41],[10,-5,35]]},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    26730.151253962,
    22914.378781435,
    @values.vec3(10.000000000, -223.504868153, 0.000000000),
    @values.vec3(55.000000000, 17.546687500, 2.500000000),
  )
}

///|
test "rolled sheet: elbow inside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"15","height":"60","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"plane":{"type":"custom","plane":{"origin":[0,-50,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[-35,31.610321727236215],"fixed":false},{"id":"p1","pos":[55,64.36764281119443],"fixed":false},{"id":"p2","pos":[55,195],"fixed":false},{"id":"p3","pos":[-35,195],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2},{"id":"l2","construction":false,"type":"line","a":2,"b":3},{"id":"l3","construction":false,"type":"line","a":3,"b":0}]},"id":2,"name":"S2","type":"sketch","suppressed":false},
    #|{"sketch":2,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"-90"},"operation":"cut","id":3,"name":"E3","type":"extrude","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[10,-4,47.98898226921532],[11,-9.5,0]]},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    10064.746939587,
    8747.809608258,
    @values.vec3(10.000000000, -81.817839640, 0.000000000),
    @values.vec3(63.448536813, 3.430125000, 2.500000000),
  )
}

///|
test "rolled sheet: leanhalf outside flat" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[1,0,0],"radius":"27.5","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"corner":[5,-87.5,0],"length":"55","width":"165.0","height":"82.5","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[10,-4,-11.0],[55,-4,-11.0],[32.5,-4,0]],"direction":"outside"},
    #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}
    #|]}
  rolls_to(
    text,
    10161.088738988,
    8805.474935145,
    @values.vec3(10.000000000, -5.000000000, 0.000000000),
    @values.vec3(12.500000000, 40.000000000, 90.320788791),
  )
}

///|
test "rolled sheet: recoghalf inside folded" {
  let text =
    #|{"format":"solidcraft/99","name":"roll","units":"mm","next_id":30,"params":[],"features":[
    #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"15","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
    #|{"faces":[[11,-9.5,45],[11,-9.5,0]],"thickness":"2.5","id":2,"name":"S2","type":"shell","suppressed":false},
    #|{"corner":[16.0,-50,-5],"length":"75","width":"90","height":"55","operation":"cut","id":3,"name":"B3","type":"box","suppressed":false},
    #|{"body":"P","id":9,"name":"S9","type":"sheet_recognize","suppressed":false}
    #|]}
  rolls_to(
    text,
    6132.781378575,
    5403.793164130,
    @values.vec3(-5.000000000, -20.000000000, 0.000000000),
    @values.vec3(16.000000000, 10.000000000, 45.000000000),
  )
}

///|
/// `cone_roll_recognizes_and_converts_at_any_sweep_angle` of
/// crates/doc/src/sheet_surface_convert.rs: a part of a cone 1 mm thick, wherever it ends, is one
/// sheet that keeps its volume, and is as large laid flat. A whole one opens by the rule's gap.
test "a cone rolled to any angle is a sheet" {
  let design = (degrees : Double) => {
    @utf8.encode(
      (
        $|{"format":"solidcraft/99","name":"cone","units":"mm","next_id":9,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.5","gap":"0.1 mm","relief_width":"1 mm","relief_depth":"1 mm","corner_relief":"1 mm","corner_relief_shape":"round","hem_gap":"0.5 mm"}]},"features":[
        $|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"p0","pos":[60,0]},{"id":"p1","pos":[30,40]},{"id":"p2","pos":[29.2,39.4]},{"id":"p3","pos":[59.2,-0.6]}],"curves":[{"id":"l0","type":"line","a":0,"b":1},{"id":"l1","type":"line","a":1,"b":2},{"id":"l2","type":"line","a":2,"b":3},{"id":"l3","type":"line","a":3,"b":0}],"constraints":[]}},
        $|{"id":2,"name":"R2","type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"axis":"Z","type":"world"},"angle":"\{degrees} deg","convention":"sketch_normal","operation":"new_body","body_names":["P"]},
        $|{"id":3,"name":"C3","type":"sheet_recognize","body":"P"}]}
      ),
    )
  }
  for degrees in [10.0, 45.0, 90.0, 100.0, 180.0, 200.0, 270.0, 359.9, 360.0] {
    let model = @build.Model::open(design(degrees))
    for f in model.features() {
      assert_eq(f.reason(), None)
    }
    guard! model.bodies() is [{ brep: Some(brep), .. }]
    let volume = @tess.measure(brep).volume
    guard! model.flat_drawing("P") is Ok(drawing)
    assert_eq(drawing.sheet.regions.length(), 1)
    let area = @profile.Region2Geom::area(drawing.sheet.regions[0])
    let whole = 50.0 * 44.6 * degrees * 3.14159265358979323846 / 180.0
    let rolls = drawing.sheet.rolls
    assert_eq(rolls.length(), if degrees < 360.0 { 3 } else { 1 })
    for line in rolls {
      let d = line.1 - line.0
      assert_true((@det.hypot(d.x, d.y) - 50.0).abs() < 0.05)
    }
    if degrees < 360.0 {
      assert_true((volume - whole).abs() < 0.2)
      assert_true((area - whole).abs() < 0.2)
    } else {
      assert_true(volume > whole - 10.0 && volume < whole)
      assert_true(area > whole - 10.0 && area < whole)
    }
  }
}

///|
test "a quarter cut out of a tube, laid flat: its place is SolidCraft's or a turn from it" {
  let text =
    #|{"format":"solidcraft/99","name":"f158455","units":"mm","next_id":30,"params":[],"features":[{"base":[0,0,0],"axis":[0,0,1],"radius":"15","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},{"corner":[0,-45,-5],"length":"45","width":"45","height":"40","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},{"body":"P","skip":[[-3,3,30],[-3,3,0],[6.0,0,15.0],[0,-6.0,15.0]],"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"direction":"outside"},{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true((m.volume - 5743.2240699).abs() <= 1.0e-6 * m.volume)
  assert_true((m.area - 5127.4608605799995).abs() <= 1.0e-6 * m.area)
  // SolidCraft's begins at 25.52544, a full turn further along.
  assert_true(
    (m.min.y - 25.52544031 + 2.0 * @det.acos(-1.0) * 16.25).abs() <= 1.0e-6,
  )
  @debug.assert_eq(model.features().last().unwrap().notes, [
    "SolidCraft may lay the same shape a full turn of the roll away, 102.1 mm toward +Y",
  ])
}

///|
test "half a cone laid flat lies a turn about the apex from SolidCraft's" {
  let text =
    #|{"format":"solidcraft/99","name":"f158466","units":"mm","next_id":30,"params":[],"features":[{"base":[0,0,0],"axis":[0,0,1],"radius":"15","height":"45","operation":"new_body","body_names":["P"],"top_radius":"7.5","id":1,"name":"C1","type":"cone","suppressed":false},{"corner":[-45,0,-5],"length":"90","width":"45","height":"55","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},{"body":"P","skip":[[0,-3,45],[0,-3,0],[0,0,22.5]],"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false},{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true((m.volume - 3589.136784061708).abs() <= 1.0e-6 * m.volume)
  assert_true((m.area - 3256.759809482813).abs() <= 1.0e-6 * m.area)
  // SolidCraft's middle, as far from the apex.
  let (x, y) = (60.979708621480874, -16.106875932277624)
  assert_true(
    (@det.hypot(m.centre.x, m.centre.y) - @det.hypot(x, y)).abs() <= 1.0e-4,
  )
  @debug.assert_eq(model.features().last().unwrap().notes, [
    "SolidCraft may lay the same shape a full turn of the roll away, turned 59.2° clockwise about the cone's apex, seen from +Z",
  ])
}

///|
test "a tube cut at a slant, slit where its rim's first piece is shorter than the slit" {
  let text =
    #|{"format":"solidcraft/99","name":"f158004","units":"mm","next_id":30,"params":[],"features":[{"base":[10,-5,0],"axis":[0,0,1],"radius":"40","height":"60","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},{"plane":{"type":"custom","plane":{"origin":[0,-173.0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[-158.0,-33.1763799721478],"fixed":false},{"id":"p1","pos":[178.0,89.11761874129618],"fixed":false},{"id":"p2","pos":[178.0,564.0],"fixed":false},{"id":"p3","pos":[-158.0,564.0],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2},{"id":"l2","construction":false,"type":"line","a":2,"b":3},{"id":"l3","construction":false,"type":"line","a":3,"b":0}]},"id":2,"name":"S2","type":"sketch","suppressed":false},{"sketch":2,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"-336.0"},"operation":"cut","id":3,"name":"E3","type":"extrude","suppressed":false},{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[10,-4,27.970619384574192],[11,-17.0,0]],"direction":"outside"},{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false},{"body":"P","refold":true,"id":21,"name":"S21","type":"sheet_unfold","suppressed":false}]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true((m.volume - 17866.648057375947).abs() <= 1.0e-6 * m.volume)
  assert_true((m.area - 15795.298527232377).abs() <= 1.0e-6 * m.area)
  assert_true((m.max.z - 42.52943150058628).abs() <= 1.0e-4)
  @debug.assert_eq((brep.faces.length(), brep.edges.length()), (8, 18))
}

///|
test "a cut in rolls that go on into each other is refused beside a corner" {
  let text =
    #|{"format":"solidcraft/99","name":"f159027","units":"mm","next_id":60,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[1.3397459621556127,4.999999999999998],"fixed":false},{"id":"c0","pos":[10.0,-6.123233995736766e-16],"fixed":false},{"id":"p3","pos":[9.999999999999998,10.0],"fixed":false},{"id":"c1","pos":[10.0,-8.881784197001252e-16],"fixed":false},{"id":"p5","pos":[15.0,8.660254037844387],"fixed":false},{"id":"c2","pos":[10.0,0.0],"fixed":false}],"curves":[{"id":"r0","construction":false,"type":"arc","c":2,"a":1,"b":0},{"id":"r1","construction":false,"type":"arc","c":4,"a":3,"b":1},{"id":"r2","construction":false,"type":"arc","c":6,"a":5,"b":3}]},"id":1,"name":"S1","type":"sketch","suppressed":false},{"sketch":1,"curves":["r0","r1","r2"],"distance":"35","body_names":["P"],"id":2,"name":"S2","type":"sheet_contour","suppressed":false,"reverse":true},{"base":[-10.596,-5,1.798],"axis":[0,1,0],"radius":"1.5","height":"25.0","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false}]}
  let model = @build.Model::open(@utf8.encode(text))
  @debug.assert_eq(model.features().map(f => f.reason()), [
    None,
    None,
    Some(
      "Not rebuilt: a cut in the sheet metal `P` (a cut on F2/r0 of a rolled sheet that SolidCraft lays flat with a kink at a corner) can't be rebuilt yet.",
    ),
  ])
}
