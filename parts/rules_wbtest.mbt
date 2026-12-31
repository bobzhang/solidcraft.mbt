// The rules that SolidCraft's own tests hold the parts to, ported from crates/engine/src/cmd/
// parts.rs and fastener_stack.rs.

///|
/// What is under a screw at the top of layers given as (from, to, diameter), of threads of 6 mm
/// and 1 mm pitch, 1.5 diameters deep.
fn under(
  layers : Array[(Double, Double, Double)],
) -> (Fit, Result[Need, String]) {
  let reaches : Array[Reach] = layers.map(l => { from: l.0, to: l.1, d: l.2, })
  let fit = Fit::of(reaches, 6.0, None)
  let rules : LengthRules = { engagement: 1.5, washer: 0.0, through: false, }
  (fit, fit.need(0.0, 6.0, 1.0, None, rules))
}

///|
fn near(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-9
}

///|
test "a thin tapped plate between plain ones holds over its own thickness" {
  let (fit, need) = under([(0.0, 5.0, 6.6), (5.0, 8.0, 5.0), (8.0, 13.0, 6.6)])
  assert_true(fit.tapped)
  assert_true(
    near(fit.grip, 5.0) && near(fit.tapped_end, 8.0) && near(fit.end, 13.0),
  )
  guard need is Ok(need) else { fail("no length") }
  assert_true(near(need.low, 8.0) && near(need.grip, 5.0))
}

///|
test "a thick tapped layer holds as deep as is asked" {
  let (fit, need) = under([(0.0, 5.0, 6.6), (5.0, 25.0, 5.0)])
  assert_true(near(fit.tapped_end, 25.0))
  guard need is Ok(need) else { fail("no length") }
  assert_true(near(need.low, 14.0))
}

///|
test "holes with no tapped layer end where the last one ends" {
  let (fit, need) = under([(0.0, 5.0, 6.6), (5.0, 9.0, 6.6)])
  assert_false(fit.tapped)
  assert_true(near(fit.tapped_end, 9.0) && near(fit.grip, 9.0))
  assert_true(need is Err(_))
}

///|
test "a hole gives the size it was drilled for" {
  let cases : Array[(String, Double, String?)] = [
    ("socket_head_cap_screw", 2.5, Some("M3")),
    ("socket_head_cap_screw", 6.8, Some("M8")),
    ("socket_head_cap_screw", 10.2, Some("M12")),
    ("socket_head_cap_screw", 6.6468, Some("M8")),
    ("socket_head_cap_screw", 1.6, Some("M2")),
    ("socket_head_cap_screw", 3.2, Some("M3")),
    ("socket_head_cap_screw", 3.4, Some("M3")),
    ("socket_head_cap_screw", 4.5, Some("M4")),
    ("socket_head_cap_screw", 5.3, Some("M5")),
    ("socket_head_cap_screw", 6.4, Some("M6")),
    ("socket_head_cap_screw", 8.4, Some("M8")),
    ("socket_head_cap_screw", 0.5, None),
    ("dowel_pin", 4.0, Some("4")),
    ("dowel_pin", 4.1, Some("4")),
    ("dowel_pin", 3.0, Some("3")),
    ("washer", 3.2, None),
    ("bearing", 8.0, None),
    ("tee_nut", 5.6, Some("M4")),
    ("tee_nut", 6.5, Some("M5")),
    ("tee_nut", 7.7, Some("M6")),
    ("tee_nut", 8.0, Some("M6")),
    ("tee_nut", 10.0, Some("M8")),
    ("tee_nut", 12.0, Some("M10")),
    ("tee_nut", 5.0, None),
    ("wood_screw", 3.0, Some("3")),
    ("wood_screw", 4.0, Some("4")),
    ("wood_screw", 4.2, Some("4")),
    ("wood_screw", 6.5, Some("6")),
    ("wood_screw", 2.5, None),
  ]
  for row in cases {
    let (family, hole, size) = row
    assert_eq(size_in_hole(family, hole, None), size, msg="\{family} \{hole}")
  }
}

///|
test "inch lengths are fractions" {
  let inch = "hex_cap_screw_inch"
  assert_eq(length_label(inch, 1.5 * 25.4), Some("1-1/2 in"))
  assert_eq(length_label(inch, 0.75 * 25.4), Some("3/4 in"))
  assert_eq(length_label(inch, 8.0 * 25.4), Some("8 in"))
  assert_eq(length_label(inch, 20.0), None)
  assert_eq(length_label("socket_head_cap_screw", 25.4), None)
  for bad in [@double.not_a_number, @double.infinity, -25.4, 0.0, 1.0e300] {
    assert_eq(length_label(inch, bad), None)
  }
}

///|
/// A plate with a hole through it.
fn drilled_plate() -> (@build.Model, Solid) raise {
  let text =
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "40", "width": "30", "height": "10", "operation": "new_body", "body_names": ["Body1"]}, {"id": 2, "name": "Cyl2", "type": "cylinder", "base": [15, 15, 0], "axis": [0, 0, 1], "radius": "3", "height": "10", "operation": "cut", "participants": ["Body1"]}]}
  let model = @build.Model::open(@utf8.encode(text))
  guard solids(model) is [solid] else { fail("no plate") }
  (model, solid)
}

///|
/// The plate, `faces` of its faces left.
fn plate(faces? : Int32) -> Solid raise {
  let (_, solid) = drilled_plate()
  match faces {
    Some(n) => {
      let brep = { ..solid.brep, faces: solid.brep.faces[:n].to_owned(), }
      { ..solid, brep, caster: None, }
    }
    None => solid
  }
}

///|
fn said(ask : () -> Unit raise @timeline.Refused) -> String {
  try ask() catch {
    e => @timeline.said(e)
  } noraise {
    _ => "an answer"
  }
}

///|
test "a pick on a body whose faces can't be read is refused, not taken as beside it" {
  let (on, off) = (@values.vec3(18, 15, 5), @values.vec3(30, 15, 5))
  let whole = plate()
  guard hole_at([whole], on) is Some((wall, _)) else { fail("no hole") }
  assert_true(near(wall.radius, 3.0) && wall.open)
  assert_true(hole_at([whole], off) is None)
  assert_true(whole.on(0, @values.vec3(500, 500, 500), 1.0e-3) is false)
  // a point on the skin is an answer
  assert_true(whole.inside([on]) is None && !whole.outside(on))
  let broken = plate(faces=6)
  let why = "the faces of `\{broken.title}` can't be read: "
  for
    ask in [
      () => ignore(broken.on(0, on, 1.0e-3)),
      () => ignore(broken.outside(off)),
      () => ignore(broken.distance(0, on)),
      () => ignore(body_near([broken, whole], off)),
    ] {
    assert_true(said(ask).has_prefix(why))
  }
}

///|
test "the way out of a flat face is found, clearly absent, or refused" {
  let (model, solid) = drilled_plate()
  let (top, inside) = (@values.vec3(30, 15, 10), @values.vec3(30, 15, 5))
  guard outward_at(model, [solid], [], top) is Some(n) else {
    fail("no way out")
  }
  assert_true(near(n.z, 1.0))
  assert_true(outward_at(model, [solid], [], inside) is None)
  // a place the design doesn't have
  let elsewhere = { ..solid, path: [77], }
  assert_eq(
    said(() => ignore(outward_at(model, [elsewhere], [77], top))),
    "the way out of the flat face at `at` can't be found: occurrence transform",
  )
  // a ball has no flat face
  let ball =
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Ball1", "type": "sphere", "center": [0, 0, 0], "radius": "10", "operation": "new_body", "body_names": ["Body1"]}]}
  let model = @build.Model::open(@utf8.encode(ball))
  guard solids(model) is [round] else { fail("no ball") }
  assert_true(outward_at(model, [round], [], @values.vec3(10, 0, 0)) is None)
}
