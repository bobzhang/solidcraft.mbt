// Numbers from the tests of crates/doc/src/display_units.rs and length_format.rs, and what the
// app writes for the same dimensions.

///|
fn numbers(x : Double, decimals : Int32) -> (String, String) {
  let read = (half_even : Bool) => {
    shown_value(x, 1.0, decimals, { ..plain_numbers, half_even, }).unwrap().0
  }
  (read(true), read(false))
}

///|
test "ties go to the even digit or away from zero" {
  debug_inspect(
    [
      numbers(0.125, 2),
      numbers(0.375, 2),
      numbers(12.5, 0),
      numbers(-12.5, 0),
      numbers(13.5, 0),
      numbers(2.675, 2),
      numbers(2.665, 2),
      numbers(1.005, 2),
      numbers(0.285, 2),
    ],
    content=(
      #|[
      #|  ("0.12", "0.13"),
      #|  ("0.38", "0.38"),
      #|  ("12", "13"),
      #|  ("−12", "−13"),
      #|  ("14", "14"),
      #|  ("2.68", "2.68"),
      #|  ("2.66", "2.67"),
      #|  ("1.00", "1.01"),
      #|  ("0.28", "0.29"),
      #|]
    ),
  )
}

///|
test "groups, commas and dropped zeros" {
  let house = {
    ..plain_numbers,
    comma: true,
    groups: true,
    leading_zero: false,
    trailing_zeros: false,
  }
  assert_eq(shown_value(12345.5, 1.0, 2, house).unwrap().0, "12\u{202f}345,5")
  assert_eq(shown_value(0.5, 1.0, 2, house).unwrap().0, ",5")
  assert_eq(shown_value(0.0, 1.0, 2, house).unwrap().0, "0")
  assert_true(shown_value(1.0e13, 1.0, 2, house) is None)
}

///|
test "inches in fractions" {
  assert_eq(fractional_inches(3.9375, 16), Some("3 15/16"))
  assert_eq(fractional_inches(0.5, 16), Some("1/2"))
  assert_eq(fractional_inches(-1.25, 8), Some("-1 1/4"))
  assert_eq(fractional_inches(-0.001, 8), Some("0"))
  assert_eq(fractional_inches(2.0e9, 8), None)
}

///|
test "a typed text holds the measured number where it says so" {
  debug_inspect(
    [
      text_pieces("2x {value} typ."),
      text_pieces("{{a}} {value}"),
      text_pieces("{x} {value}"),
    ],
    content=(
      #|[
      #|  [Some("2x "), None, Some(" typ.")],
      #|  [Some("{a} "), None],
      #|  [Some("{x} {value}")],
      #|]
    ),
  )
}

///|
fn shown_text(
  kind : Json,
  value : Double,
  more : Map[String, Json],
) -> String raise {
  let record : Map[String, Json] = Map([
    ("id", "0000000000001"),
    ("view", "0000000000002"),
    ("kind", kind),
    ("offset_mm", 10),
    ("text", "centred"),
    ("decimals", 2),
  ])
  for key, json in more {
    record[key] = json
  }
  let d = Dimension::read(Json::object(record))
  match
    d.shown(value, { mm: 1.0, decimals: 2, fraction: 0, format: plain_numbers, }) {
    Plain(text) => text
    Stacked(before, upper, lower, after, ..) =>
      "\{before} [\{upper} \{lower}] \{after}"
  }
}

///|
test "what dimensions say" {
  let edge : Json = { "body": "Body1", "origin_feature": 1, "name": "F1:side" }
  let round : Json = { "radial": { "edge": edge, "diameter": true } }
  let length : Json = {
    "length": { "edge": edge, "direction": "aligned", "reading": "projected" },
  }
  assert_eq(shown_text(round, 12.0, {}), "Ø12.00")
  assert_eq(shown_text(length, -0.001, {}), "0.00")
  assert_eq(shown_text(length, 5.0, { "role": "auxiliary" }), "(5.00)")
  assert_eq(
    shown_text(round, 5.0, { "tolerance": { "fit": "H7" } }),
    "Ø5.00 H7",
  )
  assert_eq(
    shown_text(length, 5.0, { "tolerance": { "plus": 0.1, "minus": 0.1 } }),
    "5.00 ±0.10",
  )
  assert_eq(
    shown_text(round, 5.0, { "tolerance": { "plus": 0.2, "minus": 0.05 } }),
    "Ø5.00 [+0.20 −0.05] ",
  )
  assert_eq(
    shown_text(length, 5.0, { "tolerance": { "plus": 0.125, "minus": 0 } }),
    "5.00 [+0.125 0] ",
  )
  assert_eq(
    shown_text(round, 5.0, { "tolerance": { "upper": 5.1, "lower": 4.9 } }),
    "Ø [5.10 4.90] ",
  )
}

///|
test "a kind of dimension that isn't drawn is said by name" {
  let kind : Json = { "chamfer": {} }
  let said = (shown_text(kind, 1.0, {}) : String) catch { e => "\{e}" }
  assert_true(said.contains("unknown kind of dimension `chamfer`"))
}

///|
test "edges with like names are told apart by the saved value or not at all" {
  let (_, bodies) = bodies_of(drilled_box)
  let part = bodies.parts[0]
  let named = bodies.named(part)
  // Every edge of the box is found again by its own name, whole.
  for i in 0..<named.count() {
    let found = bodies.matching(part, named.name(i))
    assert_true(found.whole)
    assert_true(found.pieces.length() == 1)
  }
  let gone = try bodies.matching(part, "F9:side|F9:top") catch {
    e => e.message()
  } noraise {
    _ => "found"
  }
  assert_eq(gone, "edge `F9:side|F9:top` no longer exists")
}

///|
test "a dimension is made of what is picked on a view" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, top) = d.add_base(
    sheet,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  // The box is 40 by 30 round the view's middle; the hole's middle is at (15, 12) of it.
  let at = (x : Double, y : Double) => vec2(180.0 + x, 135.0 + y)
  let pick = (x : Double, y : Double) => d.pick(top, at(x, y), bodies).unwrap()
  assert_eq(pick(20.0, 0.4).kind, "edge")
  assert_eq(pick(0.3, 0.2).kind, "corner")
  assert_eq(pick(20.2, 12.0).kind, "circle")
  assert_true(d.pick(top, at(30.0, 20.0), bodies) is None)
  let add = (picks : Array[Picked], how : NewDimension) => {
    let (next, id) = d.add_dimension(top, picks, how, bodies, ids)
    let (_, read, _) = next.dimensions_on(sheet)[0]
    let made = read.unwrap_or_error()
    assert_eq(made.id, id)
    (next, made)
  }
  let usual = NewDimension::usual()
  let (_, length) = add([pick(20.0, 0.0)], {
    ..usual,
    at: Some(at(21.0, -12.0)),
  })
  assert_eq(length.last_good, Some(40.0))
  assert_eq(length.offset, -12.0)
  assert_true(length.text is None)
  let (_, hole) = add([pick(20.0, 12.0)], usual)
  assert_true(hole.kind is Radial(_, diameter=true))
  assert_true(near_to(hole.last_good.unwrap(), 10.0, 1.0e-9))
  let (_, far) = add([pick(0.0, 0.0), pick(20.0, 12.0)], {
    ..usual,
    direction: "horizontal",
  })
  assert_true(near_to(far.last_good.unwrap(), 15.0, 1.0e-9))
  let (_, wide) = add([pick(20.0, 0.0), pick(30.0, 30.0)], usual)
  assert_eq(wide.last_good, Some(30.0))
  let (sheeted, angle) = add([pick(20.0, 0.0), pick(0.0, 20.0)], usual)
  assert_true(near_to(angle.last_good.unwrap(), PI / 2.0, 1.0e-12))
  // It goes with its view, by itself, or is changed.
  assert_eq(sheeted.remove_view(top).stored("dimensions").length(), 0)
  assert_eq(sheeted.remove_dimension(angle.id).stored("dimensions").length(), 0)
  let told = sheeted.set_dimension(angle.id, decimals=0, text="{value} typ.")
  let (_, read, _) = told.dimensions_on(sheet)[0]
  assert_eq(read.unwrap_or_error().override_text, Some("{value} typ."))
  assert_true(fails(() => sheeted.set_dimension(angle.id, decimals=9)))
}

///|
/// A box a ring cuts, whose faces from the ring have names that differ in a number alone.
let ringed_box : String =
  #|{"format":"solidcraft/98","name":"Ring","units":"mm","next_id":4,"params":[],"features":[
  #|{"length":"35","width":"41","height":"21","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"param_names":["d1","d2","d3"],"body_names":["Body1"]},
  #|{"type":"torus","center":[23.5,38,19],"major":"11","minor":"5","operation":"intersect","id":3,"name":"Torus1","suppressed":false,"param_names":["d5","d6"],"name_kept_by":[]}]}

///|
test "a corner named by faces' numbers is told by the saved value alone" {
  let (_, bodies) = bodies_of(ringed_box)
  let ids = IdSource::seeded(6UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, front) = d.add_base(
    d.sheets[0].id,
    Front,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let view = d.resolve(front)
  let named = bodies.named(bodies.parts[0])
  // The corners on the plane x = 35 between two of the ring's faces.
  let ring = []
  for i in 0..<named.count() {
    let name = named.name(i)
    if !(name.contains("F3:face:") && !name.contains("F1:")) {
      continue
    }
    if named.ends(i) is Some((a, b)) {
      let end = if near_to(a.x, 35.0, 1.0e-9) { a } else { b }
      let (one, other) = name.split_once("|").unwrap()
      ring.push(
        (
          [name, "F1:+x|\{one}", "F1:+x|\{other}"].map(n => Json::string(n)),
          end,
        ),
      )
    }
  }
  assert_eq(ring.length(), 2)
  let corner = (edges : Array[Json]) => {
    (
      { "body": "Body1", "origin_feature": 1, "edges": Json::array(edges) } :
      Json)
  }
  let top = []
  for i in 0..<named.count() {
    let at = vec3(35.0, 41.0, 21.0)
    if named.ends(i) is Some((a, b)) &&
      (a.dist(at) < 1.0e-9 || b.dist(at) < 1.0e-9) {
      top.push(Json::string(named.name(i)))
    }
  }
  let plain = corner(top)
  let measured = (a : Json, b : Json, saved : Json) => {
    let record : Map[String, Json] = Map([
      ("id", "0000000000001"),
      ("view", id_json(front)),
      (
        "kind",
        {
          "linear": {
            "a": a,
            "b": b,
            "direction": "vertical",
            "reading": "projected",
          },
        },
      ),
      ("offset_mm", 10),
      ("text", "centred"),
      ("decimals", 2),
      ("last_good", saved),
    ])
    bodies.measured(Dimension::read(Json::object(record)), view)
  }
  // Whichever of the two is named, the saved height tells which is meant.
  for one in ring {
    for meant in ring {
      let height = 21.0 - meant.1.z
      let found = measured(plain, corner(one.0), number(height))
      assert_true(found.points[1].dist(meant.1) < 1.0e-9)
    }
    // A height of neither, or none saved, tells nothing.
    assert_true(fails(() => measured(plain, corner(one.0), number(9.0))))
    assert_true(fails(() => measured(plain, corner(one.0), Json::null())))
  }
  // Both ends doubtful: each way round reads the same height, so neither is taken.
  let (a, b) = (ring[0], ring[1])
  let height = (a.1.z - b.1.z).abs()
  assert_true(fails(() => measured(corner(a.0), corner(b.0), number(height))))
}

///|
test "dimensions between outlines and between faces" {
  // A plate with two bores through it and a fillet on one of its corners.
  let text =
    #|{"format":"solidcraft/98","name":"Plate","units":"mm","next_id":9,"params":[],"features":[
    #|{"length":"60","width":"30","height":"12","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"body_names":["Body1"]},
    #|{"type":"cylinder","base":[15,10,0],"axis":[0,0,1],"radius":"4","height":"12","operation":"cut","id":2,"name":"C2","suppressed":false},
    #|{"type":"cylinder","base":[40,20,0],"axis":[0,0,1],"radius":"7","height":"12","operation":"cut","id":3,"name":"C3","suppressed":false},
    #|{"type":"cylinder","base":[60,15,0],"axis":[0,0,1],"radius":"5","height":"12","operation":"join","id":4,"name":"C4","suppressed":false}]}
  let (_, bodies) = bodies_of(text)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let at = Some(vec2(200.0, 150.0))
  let sheet = d.sheets[0].id
  let (d, front) = d.add_base(sheet, Front, at, settings, bodies, ids)
  let (d, top) = d.add_base(sheet, Top, at, settings, bodies, ids)
  let brep = bodies.parts[0].own.shape.brep.unwrap()
  let face = (x : Double, y : Double, r : Double) => {
    for i, f in brep.faces {
      let hit = match f.surface {
        Cylinder(frame~, radius~) =>
          r > 0.0 &&
          near_to(radius, r, 1.0e-9) &&
          near_to(frame.origin.x, x, 1.0e-9) &&
          near_to(frame.origin.y, y, 1.0e-9)
        _ =>
          r == 0.0 &&
          level_of(brep, i) is Some((p, n)) &&
          near_to(n.x.abs(), 1.0, 1.0e-9) &&
          near_to(p.x, x, 1.0e-9)
      }
      if hit {
        return (
          {
            "body": "Body1",
            "origin_feature": 1,
            "name": bodies.parts[0].own.shape.faces[i].name,
          } : Json)
      }
    }
    abort("no such face")
  }
  let on = (view : UInt64, kind : Json) => {
    let record : Json = {
      "id": "0000000000001",
      "view": id_json(view),
      "kind": kind,
      "offset_mm": 10,
      "text": "centred",
      "decimals": 2,
    }
    let one = Dimension::read(record)
    assert_eq(one.kind.to_json(), kind)
    bodies.measured(one, d.resolve(view))
  }
  let small = face(15.0, 10.0, 4.0)
  let wide = face(40.0, 20.0, 7.0)
  let nose = face(60.0, 15.0, 5.0)
  let left = face(0.0, 0.0, 0.0)
  let bore = on(front, { "cylinder": { "face": small } })
  assert_eq(bore.value, 8.0)
  let xs = bore.points.map(p => p.x)
  xs.sort()
  assert_true(near_to(xs[0], 11.0, 1.0e-9) && near_to(xs[3], 19.0, 1.0e-9))
  assert_true(
    bore.points.all(p => near_to(p.z, 0.0, 1.0e-9) || near_to(p.z, 12.0, 1.0e-9)),
  )
  // From above it is a circle; the nose has half of its cylinder only.
  assert_true(fails(() => on(top, { "cylinder": { "face": small } })))
  assert_true(fails(() => on(front, { "cylinder": { "face": left } })))
  let between = (a : Json, b : Json, side_a : String, side_b : String) => {
    let kind : Json = {
      "silhouettes": {
        "a": { "face": a, "side": Json::string(side_a) },
        "b": { "face": b, "side": Json::string(side_b) },
        "direction": "aligned",
      },
    }
    on(front, kind).value
  }
  assert_true(near_to(between(small, wide, "near", "near"), 14.0, 1.0e-9))
  assert_true(near_to(between(small, wide, "far", "far"), 36.0, 1.0e-9))
  assert_true(near_to(between(wide, small, "near", "far"), 22.0, 1.0e-9))
  let faces = (a : Json, b : Json, way : String) => {
    let kind : Json = {
      "faces": { "a": a, "b": b, "direction": Json::string(way) },
    }
    on(front, kind).value
  }
  // To the nose's outermost line, from the far side of the plate.
  assert_true(near_to(faces(left, nose, "aligned"), 65.0, 1.0e-9))
  assert_true(near_to(faces(nose, left, "horizontal"), 65.0, 1.0e-9))
  assert_true(fails(() => faces(left, nose, "vertical")))
  // The bores are not the outside of anything.
  assert_true(fails(() => faces(left, small, "aligned")))
  assert_true(fails(() => faces(left, left, "aligned")))
  // The same by picking the lines on the sheet: a bore's two sides, then a side of each bore.
  let shown = { ..settings, hidden: Some(true), }
  let (d, seen) = d.add_base(sheet, Front, at, shown, bodies, ids)
  let side = (x : Double) => {
    guard d.pick(seen, vec2(167.5 + x, 150.0), bodies) is Some(picked) else {
      fail("nothing at \{x}")
    }
    assert_eq(picked.kind, "outline")
    picked
  }
  let measured = (picks : Array[Picked]) => {
    let (d, id) = d.add_dimension(
      seen,
      picks,
      NewDimension::usual(),
      bodies,
      ids,
    )
    let one = d
      .stored("dimensions")
      .map(json => Dimension::read(json))
      .iter()
      .find_first(x => x.id == id)
      .unwrap()
    bodies.measured(one, d.resolve(seen)).value
  }
  assert_true(near_to(measured([side(11.0), side(19.0)]), 8.0, 1.0e-9))
  assert_true(near_to(measured([side(19.0), side(33.0)]), 14.0, 1.0e-9))
  assert_true(near_to(measured([side(47.0), side(11.0)]), 36.0, 1.0e-9))
}

///|
test "sizes of balls, cones and rounded edges" {
  // A whole ball; half a ball on a plate; a cone cut off at its top; a ring.
  let text =
    #|{"format":"solidcraft/98","name":"Rounds","units":"mm","next_id":9,"params":[],"features":[
    #|{"type":"sphere","radius":"6","center":[-40,0,20],"operation":"new_body","id":1,"name":"S1","suppressed":false,"body_names":["Body1"]},
    #|{"length":"40","width":"40","height":"10","corner":[0,-20,0],"operation":"new_body","type":"box","id":2,"name":"Box1","suppressed":false,"body_names":["Body2"]},
    #|{"type":"sphere","radius":"9","center":[20,0,10],"operation":"join","id":3,"name":"S2","suppressed":false},
    #|{"type":"cone","radius":"12","top_radius":"4","height":"8","base":[80,0,0],"axis":[0,0,1],"operation":"new_body","id":4,"name":"K1","suppressed":false,"body_names":["Body3"]},
    #|{"type":"torus","major":"13","minor":"4.5","center":[130,0,0],"operation":"new_body","id":5,"name":"T1","suppressed":false,"body_names":["Body4"]}]}
  let (_, bodies) = bodies_of(text)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let at = Some(vec2(200.0, 150.0))
  let sheet = d.sheets[0].id
  let (d, front) = d.add_base(sheet, Front, at, settings, bodies, ids)
  let (d, top) = d.add_base(sheet, Top, at, settings, bodies, ids)
  let (d, iso) = d.add_base(sheet, IsoFrontRight, at, settings, bodies, ids)
  let face = (body : String, feature : Double, hit : (@brep.Face) -> Bool) => {
    let part = bodies.parts.iter().find_first(p => p.own.name == body).unwrap()
    let brep = part.own.shape.brep.unwrap()
    for i, f in brep.faces {
      if hit(f) {
        return (
          {
            "body": Json::string(body),
            "origin_feature": number(feature),
            "name": part.own.shape.faces[i].name,
          } : Json)
      }
    }
    abort("no such face")
  }
  let on = (view : UInt64, kind : Json) => {
    let record : Json = {
      "id": "0000000000001",
      "view": id_json(view),
      "kind": kind,
      "offset_mm": 10,
      "text": "centred",
      "decimals": 2,
    }
    let one = Dimension::read(record)
    assert_eq(one.kind.to_json(), kind)
    bodies.measured(one, d.resolve(view))
  }
  let ball = face("Body1", 1.0, f => ball_of(f) is Some(_))
  let dome = face("Body2", 2.0, f => ball_of(f) is Some(_))
  let floor = face("Body2", 2.0, f => {
    f.surface is Plane(origin~, u_axis~, v_axis~) &&
    near_to(origin.z, 0.0, 1.0e-9) &&
    near_to(u_axis.cross(v_axis).z.abs(), 1.0, 1.0e-9)
  })
  let cone = face("Body3", 4.0, f => spire_of(f) is Some(_))
  let ring = face("Body4", 5.0, f => ring_of(f) is Some(_))
  for view in [front, top, iso] {
    let whole = on(view, { "sphere": { "face": ball } })
    assert_eq((whole.value, whole.sign), (12.0, Some("SØ")))
    assert_true(
      whole.points[1:]
      .iter()
      .all(p => near_to(p.dist(whole.points[0]), 6.0, 1.0e-9)),
    )
  }
  // The upper half of the dome's outline from the front, all of it from above.
  let half = on(front, { "sphere": { "face": dome } })
  assert_eq((half.value, half.sign), (9.0, Some("SR")))
  let ends = [half.points[1], half.points[3]]
  assert_true(ends.all(p => near_to(p.z, 10.0, 1.0e-6)))
  assert_true(near_to(half.points[2].z, 19.0, 1.0e-6))
  assert_eq(on(top, { "sphere": { "face": dome } }).value, 9.0)
  // Its sides go in 8 on a height of 8.
  let angle = on(front, { "cone": { "face": cone } })
  assert_true(near_to(angle.value, PI / 2.0, 1.0e-9))
  let zs = angle.points.map(p => p.z)
  assert_true(
    near_to(zs[0], 8.0, 1.0e-6) &&
    near_to(zs[1], 0.0, 1.0e-6) &&
    near_to(zs[2], 8.0, 1.0e-6),
  )
  assert_true(fails(() => on(top, { "cone": { "face": cone } })))
  assert_true(fails(() => on(front, { "cone": { "face": ball } })))
  let tube = on(front, { "torus": { "face": ring } })
  assert_eq(tube.value, 4.5)
  assert_true(near_to((tube.points[0].x - 130.0).abs(), 13.0, 1.0e-9))
  assert_true(fails(() => on(top, { "torus": { "face": ring } })))
  let faces = (view : UInt64, a : Json, b : Json, way : String) => {
    let kind : Json = {
      "faces": { "a": a, "b": b, "direction": Json::string(way) },
    }
    on(view, kind).value
  }
  // The dome's top over the plate's floor, and each round's widest size.
  assert_true(near_to(faces(front, floor, dome, "aligned"), 19.0, 1.0e-9))
  assert_true(near_to(faces(front, ball, ball, "vertical"), 12.0, 1.0e-9))
  assert_true(near_to(faces(front, ring, ring, "horizontal"), 35.0, 1.0e-9))
  assert_true(near_to(faces(top, ball, ring, "horizontal"), 193.5, 1.0e-9))
  assert_true(fails(() => faces(front, ball, ball, "aligned")))
}

///|
test "numbers of a set that would overlap move apart as little as can be" {
  assert_eq(spread_along([0.0, 10.0, 30.0], 4.0), Some([0.0, 10.0, 30.0]))
  assert_eq(spread_along([10.0, 11.0], 4.0), Some([8.5, 12.5]))
  assert_eq(spread_along([0.0, 0.0, 0.0], 3.0), Some([-3.0, 0.0, 3.0]))
  assert_eq(spread_along([1.0, 2.0], 0.0), None)
  let box : Aabb2 = { min: vec2(0.0, 0.0), max: vec2(10.0, 10.0), }
  assert_true(crosses_inside(vec2(-5.0, 5.0), vec2(15.0, 5.0), box))
  assert_false(crosses_inside(vec2(-5.0, 10.0), vec2(15.0, 10.0), box))
  assert_false(crosses_inside(vec2(-5.0, 5.0), vec2(-1.0, 5.0), box))
}

///|
test "what an ordinate set reads" {
  let basis : Plane = {
    origin: vec3(0.0, 0.0, 0.0),
    x: vec3(1.0, 0.0, 0.0),
    y: vec3(0.0, 1.0, 0.0),
  }
  let points = [
    vec3(30.0, 15.0, 0.0),
    vec3(10.0, 15.0, 4.0),
    vec3(30.0, 2.0, 0.0),
    vec3(60.0, 15.0, 0.0),
  ]
  let read = (way : Way) => measure_ordinate(basis, points, way)
  // One before its origin reads negative, one in line with it 0.
  assert_eq(read(Horizontal), ([-20.0, 0.0, 30.0], 30.0))
  assert_eq(read(Vertical), ([0.0, -13.0, 0.0], 13.0))
  // Along a direction the last target is on the positive side.
  assert_eq(read(Along(vec2(-1.0, 0.0))), ([-20.0, 0.0, 30.0], 30.0))
}

///|
/// A plate, 60 by 30, with a hole at (15, 10).
let drilled_plate : String =
  #|{"format":"solidcraft/98","name":"Plate","units":"mm","next_id":9,"params":[],"features":[
  #|{"length":"60","width":"30","height":"12","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"body_names":["Body1"]},
  #|{"type":"cylinder","base":[15,10,0],"axis":[0,0,1],"radius":"4","height":"12","operation":"cut","id":2,"name":"C2","suppressed":false}]}

///|
test "chains and sets of picked corners, put where they are dragged" {
  let (_, bodies) = bodies_of(drilled_plate)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, view) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  // The plate's corners are 30 and 15 from the view's middle.
  let pick = (x : Double, y : Double) => {
    d.pick(view, vec2(170.0 + x, 135.0 + y), bodies).unwrap()
  }
  let picks = [pick(0.0, 0.0), pick(19.0, 10.0), pick(60.0, 0.0)]
  let how = { ..NewDimension::usual(), direction: "horizontal", }
  let read = (d : Drawing, id : UInt64) => {
    let one = d
      .stored("dimensions")
      .map(json => Dimension::read(json))
      .iter()
      .find_first(x => x.id == id)
      .unwrap()
    (one, bodies.measured(one, d.resolve(view)))
  }
  for kind in ["chain", "baseline", "ordinate"] {
    let (d, id) = d.add_dimension_set(view, kind, picks, how, bodies, ids)
    let (one, found) = read(d, id)
    // Below the plate, whose bottom corners they start at.
    assert_eq(one.offset, -10.0)
    assert_eq(
      found.members,
      if kind == "chain" {
        [15.0, 45.0]
      } else {
        [15.0, 60.0]
      },
    )
    let own = d.read_dimension(id, bodies)
    assert_true(own.members == found.members && own.value == found.value)
    assert_true(!own.is_angle && d.dimensions().contains(id))
    assert_true(fails(() => d.read_dimension(id + 1UL, bodies)))
    // Below the plate: a chain goes by its ends, the others by what is outermost.
    let d = d.move_dimension(id, vec2(200.0, 115.0), bodies)
    assert_true(near_to(read(d, id).0.offset, -20.0, 1.0e-9))
    let d = d.move_dimension(id, vec2(200.0, 175.0), bodies)
    let above = match kind {
      "chain" => 40.0
      "baseline" => 30.0
      _ => 10.0
    }
    assert_true(near_to(read(d, id).0.offset, above, 1.0e-9))
    let drawn = d.picture(
      d.sheets[0].id,
      () => Ok(bodies),
      () => Err(Invalid("no subject")),
      Some(test_letters()),
    )
    assert_eq(drawn.missing, [])
  }
  assert_true(
    fails(() => {
      d.add_dimension_set(
        view,
        "baseline",
        [picks[0], picks[1]],
        how,
        bodies,
        ids,
      )
    }),
  )
}

///|
test "where two lines meet, in space or on the view" {
  let top : Plane = {
    origin: vec3(0.0, 0.0, 0.0),
    x: vec3(1.0, 0.0, 0.0),
    y: vec3(0.0, 1.0, 0.0),
  }
  let x = vec3(2.0, 0.0, 0.0)
  let y = vec3(0.0, -3.0, 0.0)
  let meet = (a : Vec3, da : Vec3, b : Vec3, db : Vec3) => {
    meeting(a, da, b, db, top, 1.0e-6)
  }
  let (p, in_space) = meet(vec3(1.0, 5.0, 2.0), x, vec3(7.0, 1.0, 2.0), y)
  assert_true(in_space && p.dist(vec3(7.0, 5.0, 2.0)) < 1.0e-9)
  // 3 apart in height: on the view's own plane.
  let (p, in_space) = meet(vec3(1.0, 5.0, 2.0), x, vec3(7.0, 1.0, 5.0), y)
  assert_true(!in_space && p.dist(vec3(7.0, 5.0, 0.0)) < 1.0e-9)
  assert_true(fails(() => meet(vec3(0.0, 0.0, 0.0), x, vec3(0.0, 1.0, 0.0), x)))
  assert_true(
    fails(() => {
      meet(vec3(0.0, 0.0, 0.0), x, vec3(1.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0))
    }),
  )
}

///|
test "outermost points, axes and corners that no edge has" {
  let text =
    #|{"format":"solidcraft/98","name":"Plate","units":"mm","next_id":9,"params":[],"features":[
    #|{"length":"60","width":"30","height":"12","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"body_names":["Body1"]},
    #|{"type":"cylinder","base":[15,10,0],"axis":[0,0,1],"radius":"4","height":"12","operation":"cut","id":2,"name":"C2","suppressed":false}]}
  let (_, bodies) = bodies_of(text)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let at = Some(vec2(200.0, 150.0))
  let sheet = d.sheets[0].id
  let (d, front) = d.add_base(sheet, Front, at, settings, bodies, ids)
  let (d, top) = d.add_base(sheet, Top, at, settings, bodies, ids)
  let part = bodies.parts[0]
  let named = part.own.named_edges().unwrap()
  let edge = (middle : Vec3) => {
    for i in 0..<named.count() {
      let line = named.points(i, 2)
      let half = if line is [a, b] { a.lerp(b, 0.5) } else { line[1] }
      if half.dist(middle) < 1.0e-6 ||
        (named.round(i) is Some(arc) && arc.center.dist(middle) < 1.0e-6) {
        return named.name(i)
      }
    }
    abort("no such edge")
  }
  let one = (name : String) => {
    Map([
      ("body", Json::string("Body1")),
      ("origin_feature", Json::number(1.0)),
      ("name", Json::string(name)),
    ])
  }
  let point = (name : String, more : Map[String, Json]) => {
    let fields = one(name)
    fields.remove("name")
    fields["edges"] = Json::array([Json::string(name)])
    for key, json in more {
      fields[key] = json
    }
    Json::object(fields)
  }
  let on = (view : UInt64, kind : Json) => {
    let record : Json = {
      "id": "0000000000001",
      "view": id_json(view),
      "kind": kind,
      "offset_mm": 10,
      "text": "centred",
      "decimals": 2,
    }
    let one = Dimension::read(record)
    assert_eq(one.kind.to_json(), kind)
    bodies.measured(one, d.resolve(view))
  }
  let linear = (view : UInt64, a : Json, b : Json, way : Json) => {
    let kind : Json = {
      "linear": { "a": a, "b": b, "direction": way, "reading": "projected" },
    }
    on(view, kind).value
  }
  let rim = edge(vec3(15.0, 10.0, 12.0))
  let left = edge(vec3(0.0, 0.0, 6.0))
  let low = point(rim, { "extreme": "low" })
  let high = point(rim, { "extreme": "high", "extreme_along": [1, 0, 0] })
  let middle = point(left, { "end_of_first": "midpoint" })
  assert_true(near_to(linear(top, low, high, "horizontal"), 8.0, 1.0e-9))
  assert_true(near_to(linear(top, middle, low, "horizontal"), 11.0, 1.0e-9))
  assert_true(near_to(linear(top, middle, high, "horizontal"), 19.0, 1.0e-9))
  // An aligned one has no direction to be outermost along, nor is one picked across it.
  assert_true(fails(() => linear(top, middle, low, "aligned")))
  assert_true(fails(() => linear(top, middle, high, "vertical")))
  // The bore's axis against the plate's edge, and where it meets the bottom's front edge on the view.
  let bore = part.own.shape.faces[part.own.shape.brep.unwrap().faces
    .search_by(f => barrel_of(f) is Some(_))
    .unwrap()].name
  let axis : Json = { "axis": Json::object(one(bore)) }
  let bottom = edge(vec3(30.0, 0.0, 0.0))
  let angle : Json = {
    "angle": {
      "a": axis,
      "b": Json::object(one(bottom)),
      "reading": "projected",
    },
  }
  assert_true(near_to(on(front, angle).value, PI / 2.0, 1.0e-9))
  assert_true(fails(() => on(top, angle)))
  let sharp : Json = {
    "intersection": { "a": axis, "b": { "edge": Json::object(one(bottom)) } },
  }
  assert_true(near_to(linear(front, middle, sharp, "horizontal"), 15.0, 1.0e-9))
  assert_true(near_to(linear(front, middle, sharp, "vertical"), 6.0, 1.0e-9))
  // The bore's rim where a section 2 beside its axis cuts it.
  let (d, cut) = d.add_section(
    front,
    vec2(183.0, 140.0),
    vec2(183.0, 160.0),
    true,
    None,
    bodies,
    ids,
  )
  let crossing = (y : Double) => {
    let near : Json = [13.0, Json::number(y), 12.0]
    let point : Json = {
      "crossing": { "edge": Json::object(one(rim)), "near": near },
    }
    read_model_point(point)
  }
  let across = (view : ResolvedView) => {
    let (p, q) = (
      bodies.point(crossing(5.0), view~),
      bodies.point(crossing(15.0), view~),
    )
    p.dist(q)
  }
  assert_true(near_to(across(d.resolve(cut)), 2.0 * 12.0.sqrt(), 1.0e-9))
  assert_true(fails(() => across(d.resolve(top))))
}
