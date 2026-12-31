// Holes and pockets in sheets rolled from round and half round walls. New in this port: volumes, areas
// and boxes are SolidCraft's for the same designs.

///|
fn rolled_and_cut(text : String) -> @build.Model raise {
  @build.Model::open(@utf8.encode(text))
}

///|
/// The only body has this volume, area and box.
fn is_the_sheet(
  model : @build.Model,
  volume : Double,
  area : Double,
  low : Array[Double],
  high : Array[Double],
) -> Unit raise {
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 0.02)
  assert_true((m.area - area).abs() < 0.3)
  for
    pair in [
      (m.min.x, low[0]),
      (m.min.y, low[1]),
      (m.min.z, low[2]),
      (m.max.x, high[0]),
      (m.max.y, high[1]),
      (m.max.z, high[2]),
    ] {
    assert_true((pair.0 - pair.1).abs() < 2.0e-3)
  }
}

///|
/// What the last cut's step says, where it is refused.
fn cut_said(model : @build.Model) -> String {
  let mut said = ""
  for f in model.features() {
    if f.reason() is Some(why) {
      said = why
    }
  }
  said
}

///|
/// SolidCraft's volume and area are 0.006 and 1.085 more than those worked out by hand, over the union
/// of the hole's outlines through the thickness.
test "a round hole in a recognised rolled sheet, laid flat, beside a corner is refused" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f158992","units":"mm","next_id":60,"params":[],"features":[
      #|{"base":[0,0,0],"axis":[0,0,1],"radius":"27.5","height":"45","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
      #|{"faces":[[1,-8.25,45],[1,-8.25,0]],"thickness":"2.5","id":2,"name":"S2","type":"shell","suppressed":false},
      #|{"body":"P","id":9,"name":"S9","type":"sheet_recognize","suppressed":false},
      #|{"base":[-32.5,-9.255,7.831],"axis":[1,0,0],"radius":"1.5","height":"65.0","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false},
      #|{"body":"P","id":50,"name":"S50","type":"sheet_unfold","suppressed":false}]}
    ),
  )
  // a point of the hole's edge lies close beside a corner, and SolidCraft's outline turns back there
  assert_true(
    cut_said(model).contains(
      "of a rolled sheet that SolidCraft lays flat with a kink at a corner",
    ),
  )
}

///|
test "a round hole in a half round wall, laid flat and rolled again, beside a corner is refused" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f159014","units":"mm","next_id":60,"params":[],"features":[
      #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"15","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
      #|{"corner":[10,-50,-5],"length":"75","width":"90","height":"40","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
      #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[5.5,-4,30],[5.5,-4,0],[10,-4,15.0]],"direction":"outside"},
      #|{"base":[-0.88,-27.5,5.382],"axis":[0,1,0],"radius":"2.5","height":"22.5","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false},
      #|{"body":"P","id":50,"name":"S50","type":"sheet_unfold","suppressed":false},
      #|{"body":"P","refold":true,"id":51,"name":"S51","type":"sheet_unfold","suppressed":false}]}
    ),
  )
  // a point of the hole's edge lies close beside a corner, and SolidCraft's outline turns back there
  assert_true(
    cut_said(model).contains(
      "of a rolled sheet that SolidCraft lays flat with a kink at a corner",
    ),
  )
}

///|
test "a round hole in a tube, laid flat" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f158923","units":"mm","next_id":60,"params":[],"features":[
      #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"40","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
      #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[11,-17.0,30],[11,-17.0,0]]},
      #|{"base":[9.997,-50.0,15.707],"axis":[0,1,0],"radius":"1.5","height":"90.0","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false},
      #|{"body":"P","id":50,"name":"S50","type":"sheet_unfold","suppressed":false}]}
    ),
  )
  is_the_sheet(model, 18042.338715, 15837.04597, [10.0, 19.968562, 0.0], [
    40.0, 261.020118, 2.5,
  ])
}

///|
test "a pocket that does not go through a cone is refused" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f158918","units":"mm","next_id":60,"params":[],"features":[
      #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"20","top_radius":"14.0","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cone","suppressed":false},
      #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[11,-11.0,30],[11,-11.0,0]]},
      #|{"corner":[-15,-21.575,12.947],"length":"49.961","width":"8","height":"6","operation":"cut","targets":["P"],"id":40,"name":"B40","type":"box","suppressed":false},
      #|{"body":"P","id":50,"name":"S50","type":"sheet_unfold","suppressed":false},
      #|{"body":"P","refold":true,"id":51,"name":"S51","type":"sheet_unfold","suppressed":false}]}
    ),
  )
  assert_true(
    cut_said(model).has_suffix(
      "leaves a recess in F9/F1:side: not supported yet at a slant, on a roll or in a bend",
    ),
  )
  is_the_sheet(model, 7403.679978, 6559.922433, [-10.0, -25.0, -0.49029], [
    29.96095, 15.0, 30.0,
  ])
}

///|
test "a hole that runs over the edge of a rolled wall is refused" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f158945","units":"mm","next_id":60,"params":[],"features":[
      #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"27.5","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
      #|{"corner":[1.75,-87.5,-5],"length":"137.5","width":"165.0","height":"40","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
      #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[-6.5,-4,30],[-6.5,-4,0]],"direction":"outside"},
      #|{"base":[-1.606,-37.843,17.469],"axis":[0,1,0],"radius":"1.5","height":"65.686","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false},
      #|{"body":"P","id":50,"name":"S50","type":"sheet_unfold","suppressed":false},
      #|{"body":"P","refold":true,"id":51,"name":"S51","type":"sheet_unfold","suppressed":false}]}
    ),
  )
  assert_true(
    cut_said(model).has_suffix(
      "reaches the edge of F9/F1:side: not supported yet at a slant, on a roll or across a bend",
    ),
  )
  is_the_sheet(model, 8746.799565, 7880.559623, [-20.0, -32.842939, 0.0], [
    4.25, 22.842939, 30.0,
  ])
}

///|
test "a round hole over the seam of a notched roll, beside a corner is refused" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f158892","units":"mm","next_id":60,"params":[],"features":[
      #|{"base":[10,-5,0],"axis":[0,0,1],"radius":"15","height":"60","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
      #|{"corner":[10,-9.5,50],"length":"30","width":"9.0","height":"20","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
      #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[9,-9.5,60],[11,-9.5,0],[17.5,-4,50],[17.5,-9.5,56],[17.5,-0.5,56]]},
      #|{"base":[-10,-3.656,26.101],"axis":[1,0,0],"radius":"4","height":"20.0","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false}]}
    ),
  )
  // a point of the hole's edge lies close beside a corner, and SolidCraft's outline turns back there
  assert_true(
    cut_said(model).contains(
      "of a rolled sheet that SolidCraft lays flat with a kink at a corner",
    ),
  )
}

///|
test "a round hole whose axis passes close beside the axis of a roll is refused" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f158927","units":"mm","next_id":60,"params":[],"features":[
      #|{"base":[0,0,0],"axis":[0,0,1],"radius":"40","height":"30","operation":"new_body","body_names":["P"],"id":1,"name":"C1","type":"cylinder","suppressed":false},
      #|{"corner":[12.0,-120,-5],"length":"200","width":"240","height":"40","operation":"cut","id":2,"name":"B2","type":"box","suppressed":false},
      #|{"body":"P","id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"skip":[[0.0,1,30],[0.0,1,0],[12.0,1,15.0]],"direction":"outside"},
      #|{"base":[-47.5,0.141,25.246],"axis":[1,0,0],"radius":"2.5","height":"65.25","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false},
      #|{"body":"P","id":50,"name":"S50","type":"sheet_unfold","suppressed":false},
      #|{"body":"P","refold":true,"id":51,"name":"S51","type":"sheet_unfold","suppressed":false}]}
    ),
  )
  assert_true(
    cut_said(model).has_suffix(
      "the cut's outline on F9/F1:side can't be followed round",
    ),
  )
}

///|
test "a round hole over the seam of a wall and a roll it runs on into" {
  let model = rolled_and_cut(
    (
      #|{"format":"solidcraft/99","name":"f158928","units":"mm","next_id":60,"params":[],"features":[
      #|{"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[14,0],"fixed":false},{"id":"p1","pos":[26,0],"fixed":false},{"id":"p2","pos":[40,14],"fixed":false},{"id":"p3","pos":[40,30],"fixed":false},{"id":"p4","pos":[26,44],"fixed":false},{"id":"p5","pos":[14,44],"fixed":false},{"id":"p6","pos":[0,30],"fixed":false},{"id":"p7","pos":[0,14],"fixed":false},{"id":"p8","pos":[26,14],"fixed":false},{"id":"p9","pos":[26,30],"fixed":false},{"id":"p10","pos":[14,30],"fixed":false},{"id":"p11","pos":[14,14],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r1","construction":false,"type":"arc","c":8,"a":1,"b":2},{"id":"l2","construction":false,"type":"line","a":2,"b":3},{"id":"r3","construction":false,"type":"arc","c":9,"a":3,"b":4},{"id":"l4","construction":false,"type":"line","a":4,"b":5},{"id":"r5","construction":false,"type":"arc","c":10,"a":5,"b":6},{"id":"l6","construction":false,"type":"line","a":6,"b":7},{"id":"r7","construction":false,"type":"arc","c":11,"a":7,"b":0}]},"id":1,"name":"S1","type":"sketch","suppressed":false},
      #|{"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"60"},"operation":"new_body","body_names":["P"],"id":2,"name":"E2","type":"extrude","suppressed":false},
      #|{"body":"P","skip":[[13.333333333333334,22.0,60],[13.333333333333334,22.0,0]],"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"direction":"outside"},
      #|{"base":[24.731,-7.5,16.129],"axis":[0,1,0],"radius":"2.5","height":"29.5","operation":"cut","targets":["P"],"id":40,"name":"C40","type":"cylinder","suppressed":false}]}
    ),
  )
  is_the_sheet(model, 22331.110039, 18950.542022, [-2.5, -2.5, 0.0], [
    42.5, 46.5, 60.0,
  ])
}
