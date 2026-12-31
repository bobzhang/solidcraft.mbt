// The original's tests of press-in hardware (`sheet_surface_cut_tests.rs`), on a plate with a
// flange.

///|
/// A plate of 200 x 100 x 2 with a flange along its far side, then `steps`; `units` and
/// `parameters` are the design's.
fn pressed_plate(
  steps : Array[String],
  units~ : String = "mm",
  parameters~ : String = "",
) -> @build.Model raise {
  let plate =
    #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
    #|,{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
    #|,{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
  let rule = "{\"name\":\"AL2\",\"thickness\":\"2 mm\",\"bend_radius\":\"2 mm\",\"k_factor\":\"0.44\",\"gap\":\"2 mm\",\"relief_width\":\"Thickness\",\"relief_depth\":\"Thickness * 0.5\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\",\"hem_gap\":\"0.01 mm\"}"
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/98\",\"name\":\"t\",\"units\":\"\{units}\",\"next_id\":90,\"params\":[\{parameters}],\"sheet\":{\"active\":\"AL2\",\"rules\":[\{rule}]},\"components\":[{\"id\":80,\"identification_color_index\":0,\"name\":\"part\",\"parent\":0}],\"occurrences\":[{\"component\":80,\"grounded\":true,\"id\":81,\"name\":\"part:1\",\"parent\":0,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}],\"features\":[\{[plate, ..steps].join(",")}]}",
    ),
  )
}

///|
/// A hole through the plate at (x, y), for the hardware `for_` when that isn't empty.
fn pressed_hole(
  id : Int32,
  x : Double,
  y : Double,
  diameter : String,
  for_~ : String = "",
) -> String {
  let hardware = if for_ == "" { "" } else { ",\"hardware\":{\{for_}}" }
  "{\"id\":\{id},\"name\":\"Hole\{id}\",\"type\":\"hole\",\"suppressed\":false,\"position\":[\{x},\{y},2.0],\"direction\":[0.0,0.0,-1.0],\"diameter\":\"\{diameter}\",\"hole\":{\"type\":\"simple\"}\{hardware}}"
}

///|
let nut_m4 =
  #|"kind":"nut","part":"nut.m4","thread":"M4"

///|
fn pressed_in(model : @build.Model) -> Array[@build.PressedIn] raise {
  for f in model.features() {
    if f.reason() is Some(why) {
      fail("\{f.name}: \{why}")
    }
  }
  match model.press_in_hardware("P") {
    Ok(list) => list
    Err(why) => fail(why)
  }
}

///|
/// Each as its step, its copy, its part and its place.
fn pressed_list(model : @build.Model) -> Array[String] raise {
  pressed_in(model).map(p => {
    "\{p.feature}/\{p.copy} \{p.part} \{(p.at.x * 1000.0).round() / 1000.0} \{(p.at.y * 1000.0).round() / 1000.0}"
  })
}

///|
fn pressed_notes(model : @build.Model, id : UInt64) -> Array[String] {
  match model.features().iter().find_first(f => f.id == id) {
    Some(f) => f.notes
    None => ["no step"]
  }
}

///|
test "the flat lists each hole of press-in hardware and no plain one" {
  let stud =
    #|"kind":"stud","part":"stud.m4","thread":"M4","length":"10 mm"
  let model = pressed_plate([
    pressed_hole(5, 50.0, 50.0, "5.4", for_=nut_m4),
    pressed_hole(6, 120.0, 40.0, "4", for_=stud),
    pressed_hole(7, 90.0, 20.0, "3"),
  ])
  assert_eq(pressed_list(model), ["5/0 nut.m4 50 50", "6/0 stud.m4 120 40"])
  let all = pressed_in(model)
  assert_eq(all.map(p => p.kind), ["nut", "stud"])
  assert_eq(all.map(p => p.length), [None, Some(10.0)])
  assert_true((all[0].radius - 2.7).abs() < 1.0e-9)
  // The points lie on the hole's edges, one on each face.
  guard! all[0].edges is Some((a, b))
  let on = (p : @values.Vec3) => {
    let (x, y) = (p.x - 50.0, p.y - 50.0)
    assert_true(((x * x + y * y).sqrt() - 2.7).abs() < 1.0e-9)
  }
  on(a)
  on(b)
  assert_true((a.z + b.z - 2.0).abs() < 1.0e-9 && (a.z - b.z).abs() > 1.9)
  assert_eq(pressed_notes(model, 5UL), [])
}

///|
test "a pattern of one hardware keeps every copy, and each its number" {
  let copies =
    #|{"id":6,"name":"Pat","type":"pattern","suppressed":false,"features":[5],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"3","spacing1":"30"}}
  let model = pressed_plate([
    pressed_hole(5, 50.0, 50.0, "5.4", for_=nut_m4),
    copies,
  ])
  assert_eq(pressed_list(model), [
    "5/0 nut.m4 50 50", "6/0 nut.m4 80 50", "6/1 nut.m4 110 50",
  ])
  // A later cut takes the first copy away: the second keeps its number.
  let gone =
    #|{"id":7,"name":"Cut","type":"box","suppressed":false,"corner":[70,40,-5],"length":"20","width":"20","height":"20","operation":"cut","body_names":[],"participants":["P"]}
  let model = pressed_plate([
    pressed_hole(5, 50.0, 50.0, "5.4", for_=nut_m4),
    copies,
    gone,
  ])
  assert_eq(pressed_list(model), ["5/0 nut.m4 50 50", "6/1 nut.m4 110 50"])
}

///|
test "copies of hardware beside a plain hole are not told apart, and the step says so" {
  let copies =
    #|{"id":7,"name":"Pat","type":"pattern","suppressed":false,"features":[5,6],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"30"}}
  let model = pressed_plate([
    pressed_hole(5, 50.0, 60.0, "5.4", for_=nut_m4),
    pressed_hole(6, 50.0, 30.0, "3"),
    copies,
  ])
  assert_eq(pressed_list(model), ["5/0 nut.m4 50 60"])
  assert_eq(pressed_notes(model, 7UL), [
    "Pat copies holes for different press-in hardware, or a plain hole with it: the copies are not recorded as hardware (copy each kind in a pattern of its own)",
  ])
}

///|
test "a stud's length is read in the design's unit, and followed when it changes" {
  let stud =
    #|"kind":"stud","part":"stud.m4","thread":"M4","length":"1 - w"
  let flange =
    #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"edges":[[0.0,50.0,2.0]],"edge_names":["F2:side:l4|F2:top"],"height":"15 mm","angle":"90 deg","position":"inside"}
  let model = pressed_plate(
    [pressed_hole(5, 50.0, 50.0, "4 mm", for_=stud), flange],
    units="in",
    parameters=(
      #|{"name":"w","expr":"0.2","unit":"in","model":false}
    ),
  )
  let length = () => {
    guard pressed_in(model) is [{ length: Some(v), .. }] else {
      fail("no stud")
    }
    v
  }
  assert_true((length() - 20.32).abs() < 1.0e-9)
  ignore(model.set_parameter("w", "0.5"))
  assert_true((length() - 12.7).abs() < 1.0e-9)
}

///|
test "what a sheet lacks for its hardware is said" {
  let far =
    #|"kind":"stud","part":"stud.m8","thread":"M8","length":"10 mm"
  let model = pressed_plate([
    pressed_hole(5, 3.0, 50.0, "5.4", for_=nut_m4),
    pressed_hole(6, 60.0, 92.0, "5.6", for_=nut_m4),
    pressed_hole(7, 150.0, 50.0, "8", for_=far),
  ])
  assert_eq(pressed_notes(model, 5UL), [
    "The hole at (3, 50) is 3 mm from the nearest edge, cut-out or other hole: an M4 nut needs 6.9 mm",
  ])
  let near = pressed_notes(model, 6UL)
  assert_eq(near.length(), 2)
  assert_eq(
    near[0],
    "The hole at (60, 92) is 5.6 mm across: an M4 nut takes a hole of 5.4 to 5.48 mm",
  )
  assert_true(near[1].contains("mm from a bend (to where the bend starts)"))
  assert_eq(pressed_notes(model, 7UL), [
    "P is 2 mm thick: an M8 stud is made for a sheet of at least 2.4 mm",
  ])
}

///|
/// A plate of a box made sheet metal, by its steps.
fn pressed_box(steps : String) -> @build.Model raise {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"features\":[\{steps}]}",
    ),
  )
  for f in model.features() {
    if f.reason() is Some(why) {
      fail("\{f.name}: \{why}")
    }
  }
  model
}

///|
/// The holes of `Plate`, each as its step, its copy and its place to a tenth.
fn boxed_list(model : @build.Model) -> Array[String] raise {
  match model.press_in_hardware("Plate") {
    Ok(list) =>
      list.map(p => {
        "\{p.feature}/\{p.copy} \{(p.at.x * 10.0).round() / 10.0} \{(p.at.y * 10.0).round() / 10.0}"
      })
    Err(why) => fail(why)
  }
}

///|
test "copies on a flange's wall are numbered along the wall's own chart" {
  let model = pressed_box(
    (
      #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"168","width":"108.8","height":"2","operation":"new_body"},
      #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[84,54.4,2]},
      #|{"id":5,"name":"EdgeFlange1","suppressed":false,"edge_names":["F3:+z|F4:side(F3:+z|F3:-y)"],"type":"sheet_flange","edges":[[84,0,2]],"height":"64.2","angle":"90 deg","position":"inside"},
      #|{"id":6,"name":"H0","suppressed":false,"face_names":["F5:bottom"],"type":"hole","position":[42.6,0,46.1],"direction":[0,1,6.751356230828656e-17],"diameter":"4.4 mm","hole":{"type":"simple"},"hardware":{"kind":"flush_nut","thread":"M3","part":"flush-nut.m3"}},
      #|{"id":7,"name":"H1","suppressed":false,"face_names":["F5:bottom"],"type":"hole","position":[41.7,0,37.3],"direction":[-1.9036218755333296e-33,1,6.751356230828655e-17],"diameter":"4.25 mm","hole":{"type":"simple"},"hardware":{"kind":"nut","thread":"M3","part":"nut.m3"}},
      #|{"id":8,"name":"PH0","suppressed":false,"type":"pattern","features":[6],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"3","spacing1":"14.8"},"blend_copies_together":true},
      #|{"id":9,"name":"PH1","suppressed":false,"type":"pattern","features":[7],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"3","spacing1":"14.1"},"blend_copies_together":true}
    ),
  )
  assert_eq(boxed_list(model), [
    "6/0 42.6 -42.3", "7/0 41.7 -33.5", "8/0 72.2 -42.3", "8/1 57.4 -42.3", "9/0 69.9 -33.5",
    "9/1 55.8 -33.5",
  ])
}

///|
test "a hole in a bend is told of, one over the line where the bend starts isn't listed" {
  let model = (x : String) => {
    pressed_box(
      (
        #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"130","width":"90","height":"1.5","operation":"new_body"},
        #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[65,45,1.5]},
        #|{"id":5,"name":"EdgeFlange1","suppressed":false,"edge_names":["F3:+z|F4:side(F3:+z|F3:-x)"],"type":"sheet_flange","edges":[[0,45,1.5]],"height":"40","angle":"90 deg","radius":"20","position":"inside"},
        #|{"id":6,"name":"Unfold1","suppressed":false,"type":"sheet_unfold"},
        #|{"id":7,"name":"Hole1","suppressed":false,"face_names":["F5:bend.inner"],"type":"hole","diameter":"4.25 mm","direction":[0,0,-1],"hole":{"type":"simple"},"hardware":{"kind":"nut","thread":"M3","part":"nut.m3"},"position":[
      ) +
      x +
      ",45,1.5]}",
    )
  }
  let inside = model("6")
  assert_eq(boxed_list(inside), ["7/0 6 45"])
  assert_eq(pressed_notes(inside, 7), [
    "The hole at (6, 45) is in a bend: an M3 nut needs its centre 4.8 mm from where a bend starts",
  ])
  for x in ["-9", "21.5", "23"] {
    assert_eq(boxed_list(model(x)), [])
    assert_eq(pressed_notes(model(x), 7), [])
  }
  assert_eq(boxed_list(model("28")), ["7/0 28 45"])
}
