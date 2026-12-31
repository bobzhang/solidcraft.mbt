// Tests of crates/engine/src/cmd/drawing_hardware_callout_tests.rs and of the hardware rows of a
// parts list, on a plate with a flange.

///|
/// A plate of 200 x 100 x 2 with a flange along its far side, then `steps`; `units` and
/// `parameters` are the design's.
fn pressed_plate(
  steps : Array[String],
  units~ : String = "mm",
  parameters~ : String = "",
  component~ : Int32 = 0,
) -> @build.Model raise {
  let plate =
    #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
    #|,{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
    #|,{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
  let rule = "{\"name\":\"AL2\",\"thickness\":\"2 mm\",\"bend_radius\":\"2 mm\",\"k_factor\":\"0.44\",\"gap\":\"2 mm\",\"relief_width\":\"Thickness\",\"relief_depth\":\"Thickness * 0.5\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\",\"hem_gap\":\"0.01 mm\"}"
  let all = [plate, ..steps]
    .join(",")
    .replace_all(
      old="\"suppressed\":false",
      new="\"suppressed\":false,\"component\":\{component}",
    )
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/98\",\"name\":\"t\",\"units\":\"\{units}\",\"next_id\":90,\"params\":[\{parameters}],\"sheet\":{\"active\":\"AL2\",\"rules\":[\{rule}]},\"components\":[{\"id\":80,\"identification_color_index\":0,\"name\":\"part\",\"parent\":0}],\"occurrences\":[{\"component\":80,\"grounded\":true,\"id\":81,\"name\":\"part:1\",\"parent\":0,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}],\"features\":[\{all}]}",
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
fn flush_nut(thread : String) -> String {
  "\"kind\":\"flush_nut\",\"part\":\"flush_nut.\{thread.to_lower()}\",\"thread\":\"\{thread}\""
}

///|
/// A cut through the plate from (x, y), 10 by 10.
fn pressed_cut(id : Int32, x : Double, y : Double) -> String {
  a_box(id, "\{x},\{y},-5", (10.0, 10.0, 20.0), "cut")
}

///|
/// The nut of step 5 again, at 25 and 50 mm along x.
let two_more_nuts =
  #|{"id":7,"name":"Pattern7","type":"pattern","suppressed":false,"features":[5],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"3","spacing1":"25"}}

///|
/// Two flush nuts, 5 at (20, 30) and 6 at (80, 30); a flat view and a top view of the plate.
fn two_nuts(
  steps : Array[String],
) -> (Drawing, Bodies, UInt64, UInt64, IdSource) raise {
  let bodies = Bodies::of(pressed_plate(steps))
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a2"), None, Third, [], ids)
  let on = d.sheets[0].id
  let one = Some(Scale::parse("1:1"))
  let (d, flat) = d.add_flat(
    on,
    "P",
    Turned(90),
    one,
    Some(vec2(400.0, 150.0)),
    bodies,
    ids,
  )
  let (d, top) = d.add_base(
    on,
    Top,
    Some(vec2(150.0, 200.0)),
    { ..ViewSettings::none(), scale: one, },
    bodies,
    ids,
  )
  (d, bodies, flat, top, ids)
}

///|
fn nut_steps(first : String) -> Array[String] {
  [
    pressed_hole(5, 20.0, 30.0, "7", for_=flush_nut(first)),
    pressed_hole(6, 80.0, 30.0, "7", for_=flush_nut("M5")),
  ]
}

///|
/// What the drawing tells of note `id` with these bodies.
fn note_told(
  d : Drawing,
  id : UInt64,
  bodies : Bodies,
) -> Map[String, Json] raise {
  asked(d, id, d.sheets[0].id, bodies.model, bodies)
}

///|
/// Where the leader of note `id` ends, from the middle of view `view`.
fn flat_tip(
  d : Drawing,
  view : UInt64,
  bodies : Bodies,
  id : UInt64,
) -> Vec2? raise {
  let resolved = d.resolve(view)
  guard! d.stored("notes").iter().find_first(n => stored_id(n) == Some(id))
    is Some(json)
  guard! Note::read(json).hardware is Some(hole)
  let now = bodies.hardware_now(hole) catch { _ => return None }
  resolved.flat_hole(now)
}

///|
test "a callout on a flat view tells its hardware and ends on its hole" {
  // Unlike ones, as the tests' letters have no "×".
  let (d, bodies, flat, _, ids) = two_nuts(nut_steps("M4"))
  let at = vec2(440.0, 260.0)
  let (d, first) = d.add_hardware_callout(flat, 5UL, at, bodies, ids)
  let (d, second) = d.add_hardware_callout(flat, 6UL, at, bodies, ids)
  let told = note_told(d, first, bodies)
  assert_eq(told["text"], "FLUSH NUT M4")
  assert_eq(told["status"], "ok")
  guard! told["record"] is Object({ "hardware": hardware, "align": align, .. })
  assert_eq(hardware, { "feature": 5, "copy": 0 })
  assert_eq(align, "left")
  // Turned a quarter: the flat's x runs down.
  guard! flat_tip(d, flat, bodies, first) is Some(a)
  guard! flat_tip(d, flat, bodies, second) is Some(b)
  assert_true((a - b).len() - 60.0 < 1.0e-9 && (a.x - b.x).abs() < 1.0e-9)
  let sheet = shown_as(d, d.sheets[0].id, bodies)
  assert_eq(sheet.notes.length(), 2)
  assert_eq(sheet.left_out, [])
  // The arrowhead ends on the hole's centre.
  let frame = bodies.view_frame(d.resolve(flat), d.view_centre(flat))
  for one in [(first, a), (second, b)] {
    guard! sheet.notes.iter().find_first(n => n.id == one.0) is Some(note)
    let tip = frame.map.apply(one.1)
    assert_true(
      (note.box.min.y - tip.y).abs() < 0.6 ||
      (note.box.min.x - tip.x).abs() < 0.6,
    )
  }
  // The holes to choose from.
  let alike = Bodies::of(pressed_plate(nut_steps("M5")))
  assert_eq(
    d.hardware_holes(flat, alike).map(h => (h.feature, h.copy, h.text)),
    [(5UL, 0, "2× FLUSH NUT M5"), (6UL, 0, "2× FLUSH NUT M5")],
  )
}

///|
test "a callout follows its hardware, and is lost with it" {
  let (d, bodies, flat, _, ids) = two_nuts(nut_steps("M3"))
  let at = vec2(440.0, 260.0)
  let (d, note) = d.add_hardware_callout(flat, 5UL, at, bodies, ids)
  let other = Bodies::of(pressed_plate(nut_steps("M4")))
  assert_eq(note_told(d, note, other)["text"], "FLUSH NUT M4")
  let gone = Bodies::of(pressed_plate([nut_steps("M5")[1]]))
  let told = note_told(d, note, gone)
  assert_eq(told["status"], "lost")
  assert_eq(told["why"], "the feature has no press-in hardware hole now")
  assert_eq(told["text"], "FLUSH NUT M3")
  assert_true(flat_tip(d, flat, gone, note) is None)
}

///|
test "a cut away copy loses only its own callout" {
  let steps = [
    pressed_hole(5, 20.0, 30.0, "7", for_=flush_nut("M5")),
    two_more_nuts,
  ]
  let (d, bodies, flat, top, ids) = two_nuts(steps)
  let at = vec2(440.0, 260.0)
  let (d, first) = d.add_hardware_callout(flat, 7UL, copy=0, at, bodies, ids)
  let (d, second) = d.add_hardware_callout(flat, 7UL, copy=1, at, bodies, ids)
  assert_eq(d.hardware_holes(top, bodies)[2].text, "3× FLUSH NUT M5")
  guard! flat_tip(d, flat, bodies, second) is Some(before)
  let cut = Bodies::of(pressed_plate([..steps, pressed_cut(8, 40.0, 25.0)]))
  assert_true(
    refused_as("the feature has no hardware hole 0 now", () => {
      ignore(cut.hardware_now({ feature: 7, copy: 0, }))
    }),
  )
  assert_true(flat_tip(d, flat, cut, first) is None)
  assert_eq(cut.hardware_now({ feature: 7, copy: 1, }).hardware.count, 2)
  guard! flat_tip(d, flat, cut, second) is Some(after)
  assert_true((after - before).len() < 1.0e-6)
  assert_eq(d.hardware_holes(top, cut).map(h => (h.feature, h.copy)), [
    (5UL, 0),
    (7UL, 1),
  ])
}

///|
test "a callout on a view of the model finds the hole's edge" {
  let (d, bodies, _, top, ids) = two_nuts(nut_steps("M4"))
  let at = vec2(100.0, 300.0)
  for one in [(5UL, 20.0, "M4"), (6UL, 80.0, "M5")] {
    let (d, note) = d.add_hardware_callout(top, one.0, at, bodies, ids)
    let told = note_told(d, note, bodies)
    assert_eq(told["status"], "ok")
    assert_eq(told["text"], "FLUSH NUT \{one.2}")
    guard! told["point"] is Array([Number(x, ..), Number(y, ..), Number(z, ..)])
    assert_true((x - one.1).abs() < 1.0e-6 && (y - 30.0).abs() < 1.0e-6)
    assert_true(z.abs() < 1.0e-6 || (z - 2.0).abs() < 1.0e-6)
    // Lost: no point.
    let gone = Bodies::of(pressed_plate([]))
    let told = note_told(d, note, gone)
    assert_eq(told["status"], "lost")
    assert_true(told.get("point") is (None | Some(Null)))
  }
}

///|
test "what a hardware callout refuses" {
  let (d, bodies, flat, top, ids) = two_nuts(
    [..nut_steps("M5"), pressed_hole(9, 50.0, 10.0, "3")],
  )
  let at = vec2(440.0, 260.0)
  let add = (
    view : UInt64,
    feature : UInt64,
    copy : Int32,
    at : Vec2,
    corner : Picked?,
  ) => {
    ignore(
      d.add_hardware_callout(view, feature, copy~, at, corner?, bodies, ids),
    )
  }
  assert_true(
    refused_as("no press-in hardware", () => add(flat, 9, 0, at, None)),
  )
  assert_true(
    refused_as("no press-in hardware", () => add(flat, 99, 0, at, None)),
  )
  assert_true(refused_as("no hardware hole 1", () => add(flat, 5, 1, at, None)))
  assert_true(
    refused_as("copy is 0 to 9999", () => add(flat, 5, 10000, at, None)),
  )
  assert_true(refused_as("no view", () => add(1, 5, 0, at, None)))
  assert_true(
    refused_as("on paper", () => add(flat, 5, 0, vec2(1.0e300, 0.0), None)),
  )
  let centre = d.view_centre(top)
  // An outer corner of the plate, 200 by 100 at the least.
  guard! d.pick(top, centre + vec2(-100.0, -50.0), bodies) is Some(corner)
  assert_true(
    refused_as("give no `corner`", () => add(flat, 5, 0, at, Some(corner))),
  )
}

///|
test "a stored hardware callout is checked" {
  let hole = (json : Json) => ignore(HardwareRef::read(json))
  let first = HardwareRef::read({ "feature": 7 })
  assert_eq((first.feature, first.copy), (7, 0))
  assert_true(
    refused_as("copy is 0 to 9999", () => hole({ "feature": 7, "copy": 10000 })),
  )
  assert_true(fails(() => hole({ "feature": 7, "copy": 0.5 })))
  assert_true(fails(() => hole({ "feature": 7, "copy": -1 })))
  assert_true(fails(() => hole({ "copy": 1 })))
  assert_true(fails(() => hole({ "feature": 7, "holes": 1 })))
  let on = (anchor : Json) => {
    ignore(
      Note::read({
        "id": id_json(5),
        "anchor": anchor,
        "at": [0, 0],
        "content": [{ "text": "a" }],
        "hardware": { "feature": 7, "copy": 0 },
      }),
    )
  }
  on({ "view": id_json(3) })
  assert_true(
    refused_as("a hardware callout is on a view", () => {
      on({ "sheet": id_json(3) })
    }),
  )
}

///|
test "a parts list has a row for each kind of press-in hardware" {
  let model = pressed_plate(
    [
      ..nut_steps("M5"),
      two_more_nuts,
      pressed_hole(8, 150.0, 60.0, "4.25", for_=flush_nut("M3")),
    ],
    component=80,
  )
  let bodies = Bodies::of(model)
  let subject = Subject::of(model)
  let ids = IdSource::seeded(5UL)
  let letters = Some(test_letters())
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let (d, list) = d.add_parts_list(
    d.sheets[0].id,
    ListLook::usual(),
    () => Ok(subject),
    letters,
    ids,
  )
  let picture = d.picture(
    d.sheets[0].id,
    () => Ok(bodies),
    () => Ok(subject),
    letters,
  )
  assert_eq(picture.missing, [])
  let words = picture.scene.groups
    .filter(g => g.object == list)
    .fold(init=[], (all, g) => [..all, ..runs_of(g.items).map(r => r.text)])
  assert_true(words.contains("Flush nut M5"))
  assert_true(words.contains("Flush nut M3"))
  assert_true(words.contains("4"))
}
