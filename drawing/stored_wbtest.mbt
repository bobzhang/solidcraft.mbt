// Drawings as designs store them, and the changes of them the page makes.

///|
let box_design : String =
  #|{"format":"solidcraft/98","name":"Box","units":"mm","next_id":2,"params":[],"features":[
  #|{"length":"40","width":"30","height":"20","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"param_names":["d1","d2","d3"],"body_names":["Body1"]}]}

///|
fn stored(changes : Map[String, Json]) -> Json {
  let out : Map[String, Json] = {
    "format": "solidcraft-drawing/32",
    "id": "0000000000001",
    "name": "D",
    "sources": [{ "id": "0000000000002" }],
    "units": "follow_model",
    "language": "en",
    "sheets": [
      {
        "id": "0000000000003",
        "name": "Sheet 1",
        "sheet": { "size": { "standard": "a3" }, "orientation": "landscape" },
        "border": Json::null(),
        "title_block": Json::null(),
      },
    ],
  }
  for name, value in changes {
    out[name] = value
  }
  Json::object(out)
}

///|
fn bodies_of(text : String) -> (@build.Model, Bodies) raise {
  let model = @build.Model::open(@utf8.encode(text))
  (model, Bodies::of(model))
}

///|
test "a drawing of a later or an unknown format is refused by name" {
  assert_eq(Drawing::read(stored({})).name, "D")
  for
    format in [
      "solidcraft-drawing/33", "solidcraft-drawing/4", "drawing/32", "",
    ] {
    assert_true(
      fails(() => Drawing::read(stored({ "format": Json::string(format) }))),
    )
  }
  for
    change in (
      [
        { "id": "0000000000000" },
        { "name": 3 },
        { "language": Json::null() },
        { "language": "not a language" },
        { "sheets": [] },
        { "sheets": 1 },
        { "projection": "second" },
      ] : Array[Map[String, Json]]) {
    assert_true(fails(() => Drawing::read(stored(change))))
  }
}

///|
test "a drawing is written back as it was read" {
  let json = stored({ "projection": "first" })
  let drawing = Drawing::read(json)
  assert_eq(Drawing::read(drawing.to_json()).to_json(), drawing.to_json())
}

///|
test "views of a box are placed, moved, drawn and removed" {
  let (_, bodies) = bodies_of(box_design)
  let ids = IdSource::seeded(5)
  let d = Drawing::new(
    "Mine",
    { size: Standard("a3"), portrait: false, },
    None,
    Third,
    [],
    ids,
  )
  let sheet = d.sheets[0].id
  let settings = { ..ViewSettings::none(), hidden: Some(true), }
  let (d, base) = d.add_base(sheet, Front, None, settings, bodies, ids)
  let (d, right) = d.add_projected(base, Side(Right), None, bodies, ids)
  let (d, corner) = d.add_projected(base, Diagonal(1.0, 1.0), None, bodies, ids)
  assert_eq(d.views.map(v => v.kind.name()), ["base", "projected", "pictorial"])
  assert_eq("\{d.resolve(right).scale}", "\{d.resolve(base).scale}")
  assert_eq(d.view_centre(base), vec2(210.0, 148.5))
  assert_eq(d.view_centre(right).y, 148.5)
  // Moved, its projected views keep in line with it.
  let moved = d.move_view(base, vec2(150.0, 120.0))
  assert_eq(moved.view_centre(right).y, 120.0)
  let picture = moved.picture(
    sheet,
    () => Ok(bodies),
    () => Err(Invalid("no design")),
    None,
  )
  assert_true(picture.missing.is_empty())
  assert_true(picture.views.iter().all(v => v.failed is None))
  assert_true(picture.to_svg().contains("<path"))
  assert_true(picture.to_dxf().has_suffix("EOF\n"))
  // Removing a view removes those made from it.
  assert_true(d.remove_view(base).views.is_empty())
  assert_eq(d.remove_view(corner).views.length(), 2)
  assert_true(fails(() => d.remove_view(1)))
  assert_true(fails(() => d.move_view(base, vec2(@double.not_a_number, 0.0))))
}

///|
test "a drawing goes into the design and comes back" {
  let (model, bodies) = bodies_of(box_design)
  let ids = IdSource::seeded(6)
  let d = Drawing::new(
    "Mine",
    { size: Standard("a4"), portrait: true, },
    None,
    First,
    [],
    ids,
  )
  let (d, _) = d.add_standard(d.sheets[0].id, Front, None, bodies, ids)
  keep_drawings(model.design, [d])
  let again = drawings_of(@design.Design::open(model.design.save()))
  assert_eq(again.length(), 1)
  assert_eq(again[0].to_json(), d.to_json())
  assert_eq(again[0].views.length(), d.views.length())
}

///|
test "a sheet with what isn't drawn is shown but not written to a file" {
  let (_, bodies) = bodies_of(box_design)
  let d = Drawing::new(
    "Mine",
    { size: Standard("a3"), portrait: false, },
    Some(BorderProfile::iso()),
    Third,
    [],
    IdSource::seeded(7),
  )
  let picture = d.picture(
    d.sheets[0].id,
    () => Ok(bodies),
    () => Err(Invalid("no design")),
    None,
  )
  assert_eq(picture.missing, ["its texts, as the drawing fonts aren't loaded"])
  assert_true(picture.scene.to_svg().contains("<path"))
  assert_true(fails(() => picture.to_svg()))
  assert_true(fails(() => picture.to_dxf()))
}

///|
/// `box_design` with its box in a component placed three times: moved, turned in a moved
/// component, and turned about two axes.
fn placed_boxes() -> String {
  box_design
  .replace(
    old="\"features\":[",
    new=(
      #|"components":[{"id":1,"name":"Part"},{"id":5,"name":"Sub"}],"occurrences":[
      #|{"component":1,"grounded":true,"id":11,"name":"Part:1","parent":0,"transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[80,30,10,1]]},
      #|{"component":5,"grounded":false,"id":12,"name":"Sub:1","parent":0,"transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[-200,0,5,1]]},
      #|{"component":1,"grounded":false,"id":13,"name":"Part:2","parent":5,"transform":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[0,50,0,1]]},
      #|{"component":1,"grounded":false,"id":14,"name":"Part:3","parent":0,"transform":[[1,0,0,0],[0,0,1,0],[0,-1,0,0],[0,120,15,1]]}],"features":[
    ),
  )
  .replace(
    old="\"id\":1,\"name\":\"Box1\"",
    new="\"component\":1,\"id\":1,\"name\":\"Box1\"",
  )
}

///|
test "bodies of placed components are drawn where their components stand" {
  let (model, bodies) = bodies_of(placed_boxes())
  let frame = bodies.frame(
    @values.Plane::named("XY").unwrap(),
    Scale::new(1.0, 1.0),
    vec2(0.0, 0.0),
  )
  let shown = model.bodies()
  assert_eq(bodies.bodies.length(), shown.length())
  assert_eq(shown.length(), 3)
  let boxes = view_lines(bodies.bodies, frame, hidden=true, tangent_edges=false)
  let corner = frame.to_paper(vec3(0.0, 0.0, 0.0))
  let wanted = [
    (80.0, 30.0, 120.0, 60.0),
    (0.0, 100.0, 40.0, 120.0),
    (-230.0, 50.0, -200.0, 90.0),
  ]
  let found = Array::make(
    3,
    (
      @double.infinity, @double.infinity, @double.neg_infinity, @double.neg_infinity,
    ),
  )
  for line in boxes.lines {
    for piece in line.pieces {
      for seg in piece.path {
        guard seg is Line(a~, b~) else { fail("a box has straight edges only") }
        for p in [a, b] {
          let (x, y) = (p.x - corner.x, p.y - corner.y)
          let (x0, y0, x1, y1) = found[line.body]
          found[line.body] = (
            fmin(x0, x),
            fmin(y0, y),
            fmax(x1, x),
            fmax(y1, y),
          )
        }
      }
    }
  }
  for i in 0..<3 {
    let (a, b) = (found[i], wanted[i])
    assert_true(
      (a.0 - b.0).abs() < 1.0e-9 &&
      (a.1 - b.1).abs() < 1.0e-9 &&
      (a.2 - b.2).abs() < 1.0e-9 &&
      (a.3 - b.3).abs() < 1.0e-9,
    )
  }
}

///|
test "parts of a component linked to a file are drawn, a view of that file is refused as SolidCraft does" {
  let linked = placed_boxes().replace(
    old="\"features\":[",
    new="\"links\":{\"1\":{\"path\":\"part.solidcraft\",\"feature\":1}},\"features\":[",
  )
  let (_, bodies) = bodies_of(linked)
  let (_, plain) = bodies_of(placed_boxes())
  let drawn = (bodies : Bodies) => {
    let frame = bodies.frame(
      @values.Plane::named("XY").unwrap(),
      Scale::new(1.0, 1.0),
      vec2(0.0, 0.0),
    )
    view_lines(bodies.bodies, frame, hidden=true, tangent_edges=false)
    .strokes(Mm0_5)
    .map(one => item_numbers(one.0))
  }
  assert_true(!drawn(plain).is_empty())
  assert_eq(drawn(bodies), drawn(plain))
  let d = Drawing::read(
    stored({
      "sources": [
        { "id": "0000000000002" },
        { "id": "0000000000004", "path": "part.solidcraft" },
      ],
    }),
  )
  let read = (source : Source) => {
    d.source_bodies({ ..from_above(Visible), source: source.id, }, () => {
      Ok(plain)
    })
  }
  assert_eq(read(d.sources[0]).bodies.length(), 3)
  assert_true(
    refused_as("not supported yet: reading a linked design (#3890)", () => {
      ignore(read(d.sources[1]))
    }),
  )
}
