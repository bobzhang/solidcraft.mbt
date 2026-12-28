// From the tests of crates/engine/src/cmd/drawing_dimension_tests.rs and
// crates/feature-drawing/src/arc_span_tests.rs.

///|
fn overall_of(
  steps : Array[String],
  view : NamedView,
  height : Bool,
) -> (Measures, Double) raise {
  let bodies = Bodies::of(hole_model(steps))
  let basis = view.basis()
  let kind = bodies.overall_kind(bodies.parts[0].name, [], basis, height)
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let (d, view) = d.add_base(
    d.sheets[0].id,
    view,
    None,
    ViewSettings::none(),
    bodies,
    ids,
  )
  let (d, id) = d.add_overall(
    view,
    bodies.parts[0].name,
    height~,
    NewDimension::usual(),
    bodies,
    ids,
  )
  let made = d.stored_dimension(id)
  assert_eq(made.kind.to_json(), kind.to_json())
  // It reads the same again, as the drawing finds it.
  (kind, bodies.measured(made, d.resolve(view)).value)
}

///|
fn a_rod(
  id : Int32,
  base : String,
  radius : Double,
  height : Double,
  operation : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Rod\{id}\",\"type\":\"cylinder\",\"base\":[\{base}],\"axis\":[0,0,1],\"radius\":\"\{radius}\",\"height\":\"\{height}\",\"operation\":\"\{operation}\"}"
}

///|
test "an overall size runs between two flat faces" {
  let steps = [a_box(1, "0,0,0", (80.0, 40.0, 30.0), "new_body")]
  let (kind, value) = overall_of(steps, Front, false)
  assert_true(kind is Faces(_, _, Aligned))
  assert_eq(value, 80.0)
  assert_eq(overall_of(steps, Front, true).1, 30.0)
  let bodies = Bodies::of(hole_model(steps))
  assert_true(
    refused_as("no body `Nope`: the bodies are `", () => {
      bodies.overall_kind("Nope", [], NamedView::Front.basis(), false) |> ignore
    }),
  )
}

///|
test "an overall size reads to the tangent of a round end" {
  let plate = a_box(1, "0,0,0", (80.0, 40.0, 10.0), "new_body")
  let one = [plate, a_rod(2, "80,20,0", 20.0, 10.0, "join")]
  let both = [..one, a_rod(3, "0,20,0", 20.0, 10.0, "join")]
  for view in [NamedView::Top, Front] {
    for item in [(one, 100.0), (both, 120.0)] {
      let (steps, wide) = item
      let (kind, value) = overall_of(steps, view, false)
      assert_true(kind is Faces(_, _, Horizontal))
      assert_true((value - wide).abs() < 1.0e-9)
    }
  }
  let (kind, value) = overall_of(one, Top, true)
  assert_true(kind is Faces(_, _, Aligned))
  assert_eq(value, 40.0)
}

///|
test "an overall size of a round body is its diameter" {
  let disc = [a_rod(1, "0,0,0", 20.0, 10.0, "new_body")]
  let (kind, value) = overall_of(disc, Front, false)
  assert_true(kind is Cylinder(_))
  assert_eq(value, 40.0)
  let (kind, value) = overall_of(disc, Front, true)
  assert_true(kind is Faces(_, _, _))
  assert_true((value - 10.0).abs() < 1.0e-9)
  for height in [false, true] {
    let (kind, value) = overall_of(disc, Top, height)
    assert_true(kind is Radial(_, diameter=true))
    assert_true((value - 40.0).abs() < 1.0e-9)
  }
  // With a flat it reads from that to the tangent across.
  let flatted = [..disc, a_box(2, "12,-30,-1", (20.0, 60.0, 12.0), "cut")]
  for view in [NamedView::Top, Front] {
    let (kind, value) = overall_of(flatted, view, false)
    assert_true(kind is Faces(_, _, Horizontal))
    assert_true((value - 32.0).abs() < 1.0e-9)
  }
}

///|
test "an overall size reads to the tangent of a ball's cap" {
  let ball =
    #|{"type":"sphere","radius":"10","center":[4,0,0],"operation":"new_body","id":1,"name":"S","suppressed":false}
  let cap = [ball, a_box(2, "-18,-20,-20", (25.0, 40.0, 40.0), "cut")]
  let (kind, value) = overall_of(cap, Front, false)
  assert_true(kind is Faces(_, _, Horizontal))
  assert_true((value - 7.0).abs() < 1.0e-9)
}

///|
test "arcs reach across a circle only where they reach both ends" {
  let arc = (center : Vec3, start : Vec3, angle : Double) => {
    let made : RimArc = {
      center,
      axis: vec3(0.0, 0.0, 1.0),
      radius: 20.0,
      start,
      angle,
    }
    made
  }
  let o = vec3(0.0, 0.0, 0.0)
  let (x, y) = (vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0))
  let (east, west) = (vec3(20.0, 0.0, 0.0), vec3(-20.0, 0.0, 0.0))
  let span = (arcs : Array[RimArc], way : Vec3) => {
    arcs_span_across(arcs, arcs[0], way, 1.0e-9)
  }
  assert_true(span([arc(o, east, TAU)], x))
  assert_true(span([arc(o, east, PI)], x))
  assert_false(span([arc(o, east, PI)], y))
  assert_false(span([arc(o, east, PI / 2.0)], x))
  assert_true(span([arc(o, east, PI / 2.0), arc(o, west, PI / 2.0)], x))
  assert_false(span([arc(o, east, PI / 2.0), arc(x, west, PI / 2.0)], x))
  assert_false(span([arc(o, east, TAU)], vec3(0.0, 0.0, 1.0)))
  assert_true(span([arc(o, east, TAU)], vec3(1.0, 0.0, 5.0)))
}

///|
test "every face that fits a slot is told with what it would read" {
  let cut = a_box(2, "-1,-1,-1", (7.0, 9.0, 12.0), "cut")
  let bodies = plate_with(Some(cut))
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let (d, view) = d.add_base(
    d.sheets[0].id,
    Top,
    None,
    ViewSettings::none(),
    bodies,
    ids,
  )
  let body = bodies.parts[0].name
  let (d, id) = d.add_overall(
    view,
    body,
    height=false,
    NewDimension::usual(),
    bodies,
    ids,
  )
  let faces = d.faces_for(id, B, bodies)
  let values = faces.map(f => f.value)
  values.sort()
  // From one end: the wall of the cut 6 further in, and the other end, or as seen from there.
  assert_true(values == [6.0, 40.0] || values == [34.0, 40.0])
  for face in faces {
    let next = d.attach_dimension(id, B, face.picked, bodies)
    assert_eq(next.read_dimension(id, bodies).value, face.value)
    assert_false(face.lines.is_empty())
  }
}

///|
test "a length that stops short of its body and a text off the paper are told" {
  let (d, model, bodies, at, ids) = plate_sheet()
  let (sheet, front) = (at[0], at[1])
  let warned = (told : Map[String, Json]) => {
    match told.get("warnings") {
      Some(Array([String(one)])) => one
      _ => ""
    }
  }
  let look = { ..NoteLook::usual(), align: Some(Center), }
  let long = "ALL HOLES THROUGH. MATERIAL: AL 6061."
  let (d, edge) = d.add_sheet_note(sheet, vec2(10.0, 40.0), long, look, ids)
  let (d, inside) = d.add_sheet_note(sheet, vec2(200.0, 40.0), long, look, ids)
  let (d, on_view) = d.add_view_note(
    front,
    vec2(5.0, 180.0),
    long,
    [],
    look,
    bodies,
    ids,
  )
  assert_true(
    warned(asked(d, edge, sheet, model, bodies)).has_prefix(
      "its text runs off the paper: it spans -",
    ),
  )
  assert_eq(warned(asked(d, inside, sheet, model, bodies)), "")
  assert_true(
    warned(asked(d, on_view, sheet, model, bodies)).contains("off the paper"),
  )
  // The plate's lower edge, whole and with its corner cut away.
  let cut = a_box(2, "-1,-1,-1", (7.0, 9.0, 22.0), "cut")
  for item in [([], 100.0, ""), ([cut], 94.0, "but body `")] {
    let (more, length, wanted) = item
    let model = hole_model(
      [a_box(1, "0,0,0", (100.0, 80.0, 20.0), "new_body"), ..more],
    )
    let bodies = Bodies::of(model)
    let ids = IdSource::seeded(5UL)
    let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
    let (d, top) = d.add_base(
      d.sheets[0].id,
      Top,
      Some(vec2(150.0, 150.0)),
      { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), },
      bodies,
      ids,
    )
    guard! d.pick(top, vec2(150.0, 110.0), bodies) is Some(low)
    let (d, id) = d.add_dimension(
      top,
      [low],
      NewDimension::usual(),
      bodies,
      ids,
    )
    let told = asked(d, id, d.sheets[0].id, model, bodies)
    guard! told.get("value") is Some(Number(value, ..))
    assert_eq(value, length)
    let why = warned(told)
    assert_true(if wanted == "" { why == "" } else { why.contains(wanted) })
    if wanted != "" {
      assert_true(why.contains("reads 94.00 mm"))
      assert_true(why.contains("reaches 100.00 mm the same way"))
    }
  }
}

///|
fn turned(body : String, axis : String, angle : Double) -> String {
  "{\"type\":\"move\",\"bodies\":[\"\{body}\"],\"translate\":[\"0\",\"0\",\"0\"],\"rotate_axis\":[\{axis}],\"angle\":\"\{angle} deg\",\"id\":8,\"name\":\"M\",\"suppressed\":false}"
}

///|
test "a cone and a dome read from their tip to their base" {
  let cone =
    #|{"type":"cone","radius":"10","top_radius":"0","height":"16","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","id":1,"name":"K","suppressed":false}
  let (kind, value) = overall_of([cone], Front, true)
  assert_true(kind is Linear(_, _, Vertical, ..))
  assert_true((value - 16.0).abs() < 1.0e-9)
  let ball =
    #|{"type":"sphere","radius":"10","center":[0,0,0],"operation":"new_body","id":1,"name":"S","suppressed":false}
  let dome = [ball, a_box(2, "-20,-20,-20", (40.0, 40.0, 20.0), "cut")]
  let (_, value) = overall_of(dome, Front, true)
  assert_true((value - 10.0).abs() < 1.0e-9)
}

///|
test "a turned body reads where the view is square to it, and is refused by name elsewhere" {
  let plate = "{\"id\":1,\"name\":\"P\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"40\",\"width\":\"30\",\"height\":\"5\",\"operation\":\"new_body\",\"body_names\":[\"Plate\"]}"
  let steps = [plate, turned("Plate", "0,0,1", 90.0)]
  let (_, value) = overall_of(steps, Top, false)
  assert_true((value - 30.0).abs() < 1.0e-9)
  // A rod leaning by 30 degrees.
  let rod = "{\"id\":1,\"name\":\"R\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"40\",\"operation\":\"new_body\",\"body_names\":[\"Rod\"]}"
  let bodies = Bodies::of(hole_model([rod, turned("Rod", "0,1,0", 30.0)]))
  let extent = 40.0 * @det.cos(PI / 6.0) + 20.0 * @det.sin(PI / 6.0)
  assert_true(
    refused_as(
      "body `Rod` has no flat face square to the view's height, and no supported round bounds its overall height (\{fixed(extent, 3)} mm)",
      () => {
        bodies.overall_kind("Rod", [], NamedView::Front.basis(), true) |> ignore
      },
    ),
  )
}

///|
test "a ring reads between its own tangents" {
  let ring =
    #|{"type":"torus","major":"13","minor":"4.5","center":[0,0,0],"operation":"new_body","id":1,"name":"T","suppressed":false}
  let (kind, value) = overall_of([ring], Front, false)
  assert_true(kind is Faces(_, _, Horizontal))
  assert_true((value - 35.0).abs() < 1.0e-9)
}

///|
/// The numbers are SolidCraft's for the same design.
test "a rounded and chamfered body is measured past its free-form faces" {
  let steps = [
    (
      #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"type":"box","corner":[0,0,0],"length":"28","width":"20","height":"30","operation":"new_body"}
    ),
    (
      #|{"id":2,"name":"Cylinder1","suppressed":false,"type":"cylinder","base":[0,20,15],"axis":[0,0,1],"radius":"5","height":"35","operation":"join"}
    ),
    (
      #|{"id":3,"name":"Fillet1","suppressed":false,"edge_names":["F2:top|F2:side"],"type":"fillet","edges":[[-4.089341163635254,17.12297248840332,50]],"radius":"2","turn":"auto","overflow":"keep_edges"}
    ),
    (
      #|{"id":4,"name":"Chamfer1","suppressed":false,"edge_names":["F2:side|F3:blend(F2:side|F2:top)","F2:side|F2:bottom"],"type":"chamfer","edges":[[-4.089341163635254,17.12297248840332,48],[-4.394467353820801,22.385089874267578,15]],"distance":"0.5","measure":"exact"}
    ),
  ]
  let (kind, value) = overall_of(steps, Left, false)
  assert_true(kind is Faces(_, _, Horizontal))
  assert_true((value - 25.0).abs() < 1.0e-9)
  assert_true((overall_of(steps, Left, true).1 - 50.0).abs() < 1.0e-9)
  let bodies = Bodies::of(hole_model(steps))
  let slant = pictorial_basis(
    NamedView::Left.basis(),
    1.0,
    1.0,
    Third,
    Isometric,
  )
  for item in [(false, "38.941"), (true, "51.089")] {
    assert_true(
      refused_as("(\{item.1} mm)", () => {
        bodies.overall_kind("Body1", [], slant, item.0) |> ignore
      }),
    )
  }
}

///|
/// The number is SolidCraft's for the same design. Its corner is a patch of a ball that reaches
/// farther than the edges round it.
test "a body is measured to the top of a corner rounded three ways" {
  let steps = [
    (
      #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"type":"box","corner":[0.0,0.0,0.0],"length":"42","width":"46","height":"20","operation":"new_body"}
    ),
    (
      #|{"id":2,"name":"Mirror1","suppressed":false,"body_names":["Body1 (2)"],"type":"mirror","features":[],"plane":{"type":"origin","name":"XY"},"bodies":["Body1"]}
    ),
    (
      #|{"id":3,"name":"Shell1","suppressed":false,"face_names":["F1:+y"],"type":"shell","faces":[[28.0,46.0,6.667]],"thickness":"1"}
    ),
    (
      #|{"id":4,"name":"Fillet1","suppressed":false,"edge_names":["F1:+y@F2.1|F1:-x@F2.1","F1:+z@F2.1|F1:-x@F2.1"],"type":"fillet","edges":[[0.0,46.0,-10.0],[0.0,23.0,-20.0]],"radius":"2","turn":"auto","overflow":"keep_edges"}
    ),
    (
      #|{"id":5,"name":"Fillet2","suppressed":false,"edge_names":["F1:-x@F2.1|F4:blend(F1:+y@F2.1|F1:-x@F2.1)","F1:-z@F2.1|F4:blend(F1:+y@F2.1|F1:-x@F2.1)"],"type":"fillet","edges":[[0.0,44.0,-9.0],[0.5857864618301392,45.414215087890625,0.0]],"radius":"2","turn":"auto","overflow":"keep_edges"}
    ),
  ]
  let bodies = Bodies::of(hole_model(steps))
  assert_true(
    refused_as("(50.990 mm)", () => {
      bodies.overall_kind(
        "Body1 (2)",
        [],
        NamedView::IsoFrontRight.basis(),
        true,
      )
      |> ignore
    }),
  )
  let part = bodies.parts[1]
  let on = bodies.on_all_faces(part)
  let mut patches = 0
  for i, face in on.brep.faces {
    guard ball_of(face) is Some((center, radius)) else { continue }
    patches += 1
    let one = { ..on, faces: [i], }
    let at = (way : Vec3) => {
      one.holds(center + way.normalized().unwrap_or(way).scale(radius), 1.0e-6)
    }
    assert_true(at(vec3(-1.0, 1.0, 1.0)) && at(vec3(-1.0, 0.0, 0.0)))
    assert_false(at(vec3(1.0, 1.0, 1.0)))
    assert_false(at(vec3(-1.0, -0.1, 0.5)))
    assert_false(one.holds(center, 1.0e-6))
  }
  assert_eq(patches, 1)
}
