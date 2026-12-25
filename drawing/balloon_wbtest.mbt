// Balloons and parts lists. The rules are those of
// crates/engine/src/drawing_balloon_paper_tests.rs and crates/doc/src/drawing/balloon_tests.rs.

///|
fn a_balloon(at : Vec2) -> Balloon {
  {
    view: 8UL,
    edge: { body: "B", feature: 1UL, name: "e", path: [1UL], },
    at,
    list: None,
    along: None,
    tip: None,
  }
}

///|
fn balloon_drawn(
  at : Vec2,
  item : String,
  tip : Vec2?,
) -> (Array[Item], String?) raise {
  a_balloon(at).items(item, tip, 0.25, FilledArrow, test_letters())
}

///|
/// The rings of a balloon by their middles and radii, its leader's points, and its number.
fn balloon_parts(
  items : Array[Item],
) -> (Array[(Vec2, Double)], Array[Vec2], Array[TextRun]) {
  let rings = []
  let line = []
  for item in items {
    match item {
      Stroke(closed=true, path~, ..) =>
        if path[0] is Arc(center~, radius~, ..) {
          rings.push((center, radius))
        }
      Stroke(path~, ..) =>
        for seg in path {
          line.push(seg.start())
          line.push(seg.end())
        }
      _ => ()
    }
  }
  (rings, line, runs_of(items))
}

///|
test "a balloon is a circle round its number with a leader to its arrow" {
  let centre = vec2(60.0, 40.0)
  let tip = vec2(-40.0, 0.0)
  let (items, why) = balloon_drawn(centre, "12", Some(tip))
  assert_true(why is None)
  let (rings, line, runs) = balloon_parts(items)
  assert_true(rings is [(at, 5.0)] && at == centre)
  let way = (centre - tip).over(centre.dist(tip))
  assert_true(line[line.length() - 1].dist(centre - way.scale(5.0)) < 1.0e-9)
  assert_true(line[0].dist(tip) > 1.0 && (line[0] - tip).dot(way) > 0.0)
  assert_eq(runs.map(run => run.text), ["12"])
}

///|
test "a wide number gets a wider circle" {
  let (items, _) = balloon_drawn(vec2(0.0, 0.0), "12.34.56", None)
  let text = test_letters().text("12.34.56", TEXT_MM)
  let radius = text.half.len() + GAP_MM
  assert_true(radius > 5.0)
  assert_true(balloon_parts(items).0 is [(_, r)] && r == radius)
}

///|
test "what a balloon can't draw leaves the rest and says why" {
  let (lost, why) = balloon_drawn(vec2(0.0, 0.0), "3", None)
  let (_, line, runs) = balloon_parts(lost)
  assert_true(why is None && line.is_empty() && runs.length() == 1)
  let (empty, why) = balloon_drawn(
    vec2(100.0, 100.0),
    "",
    Some(vec2(130.0, 100.0)),
  )
  let (rings, line, runs) = balloon_parts(empty)
  assert_true(why is None && !line.is_empty() && runs.is_empty())
  assert_true(rings is [(_, 5.0)])
  for x in [0.0, 0.1, 2.0, 5.0, 5.5] {
    let (near, why) = balloon_drawn(vec2(0.0, 0.0), "3", Some(vec2(x, 0.0)))
    assert_true(balloon_parts(near).1.is_empty())
    assert_eq(why, Some("its arrow ends too near its circle to draw"))
  }
  let hostile = [0.0, 1.0e-300, 1.0, -1.0, 1.0e12, 1.0 / 0.0, 0.0 / 0.0]
  for x in hostile {
    for y in hostile {
      ignore(balloon_drawn(vec2(x, y), "1", Some(vec2(y, 1.0)))) catch {
        _ => ()
      }
    }
  }
}

///|
test "lengths of a parts list" {
  assert_eq(
    [
      (12.5, "mm"),
      (125.0, "cm"),
      (12500.0, "m"),
      (317.5, "in"),
      (3810.0, "ft"),
      (25.4 * 0.0625, "in"),
    ].map(one => length_text(one.0, one.1)),
    ["12.50 mm", "12.50 cm", "12.50 m", "12.500 in", "12.50 ft", "0.0625 in"],
  )
}

///|
/// Two plates of one part number placed three times in all, and a pin placed once.
fn plates_and_pin() -> String {
  let box = (id : Int32, component : Int32, size : (Int32, Int32, Int32)) => {
    (
      $|{"id":\{id},"name":"Box\{id}","suppressed":false,"body_names":["Body\{id}"],"param_names":[],
      $| "component":\{component},"type":"box","operation":"new_body","corner":[0,0,0],
      $| "length":"\{size.0}","width":"\{size.1}","height":"\{size.2}"}
    )
  }
  let placed = (id : Int32, component : Int32, x : Int32) => {
    (
      $|{"id":\{id},"component":\{component},"name":"O\{id}","parent":0,"grounded":false,
      $| "transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{x},0,0,1]]}
    )
  }
  let of_number = (id : Int32, name : String) => {
    (
      $|{"id":\{id},"name":"\{name}","metadata":{"part_number":"P-1"}}
    )
  }
  let components = [
    of_number(1, "Plate"),
    of_number(2, "Plate B"),
    (
      #|{"id":3,"name":"Pin"}
    ),
  ]
  let features = [
    box(10, 1, (20, 30, 10)),
    box(11, 2, (20, 30, 10)),
    box(12, 3, (4, 4, 40)),
  ]
  let placements = [
    placed(21, 1, 0),
    placed(22, 1, 30),
    placed(23, 2, 60),
    placed(24, 3, 90),
  ]
  (
    $|{"format":"solidcraft/99","name":"Set","units":"mm","next_id":100,"params":[],
    $| "features":[\{features.join(",")}],"components":[\{components.join(",")}],
    $| "occurrences":[\{placements.join(",")}]}
  )
}

///|
test "a parts list, balloons, revisions and a tag on a sheet" {
  let (model, bodies) = bodies_of(plates_and_pin())
  let ids = IdSource::seeded(5UL)
  let letters = Some(test_letters())
  let subject = Subject::of(model)
  let subject : () -> Result[Subject, DrawingError] = () => Ok(subject)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let middle = vec2(200.0, 150.0)
  let (d, front) = d.add_base(sheet, Front, Some(middle), settings, bodies, ids)
  let (d, list) = d.add_parts_list(
    sheet,
    { ..ListLook::usual(), mass: Some(("g", 1)), },
    subject,
    letters,
    ids,
  )
  // The view is 94 wide and 40 high: the top of the second plate, and of the pin.
  let at = (x : Double, z : Double) => middle + vec2(x - 47.0, z - 20.0)
  let plate = d.pick(front, at(35.0, 10.0), bodies).unwrap()
  let pin = d.pick(front, at(94.0, 25.0), bodies).unwrap()
  let (d, first) = d.add_balloon(front, plate, at(30.0, 60.0), ids)
  let (d, second) = d.add_balloon(front, pin, at(110.0, 60.0), ids, list~)
  let show = (d : Drawing) => {
    d.picture(sheet, () => Ok(bodies), subject, letters)
  }
  let picture = show(d)
  assert_eq((picture.missing, picture.left_out), ([], []))
  let shown = Map::from_array(picture.balloons.map(b => (b.id, b.item)))
  assert_eq((shown.get(first), shown.get(second)), (Some("1"), Some("2")))
  guard picture.tables is [table] else { fail("one table") }
  assert_eq((table.id, table.rows.length()), (list, 2))
  // At the top right of the drawing space.
  let space = d.room(d.sheets[0]).space
  assert_true(table.box.max.dist(space.max) < 1.0e-9)
  let words = picture.scene.groups
    .filter(g => g.object == list)
    .fold(init=[], (all, g) => [..all, ..runs_of(g.items).map(r => r.text)])
  // Six cubic centimetres of the material of a body without one, 1.29 g/cm³.
  for word in ["1", "3", "Plate; Plate B", "Default", "7.7", "2", "Pin", "0.8"] {
    assert_true(words.contains(word))
  }
  assert_false(words.contains("BALLOONED"))
  // A typed text stands for the value, and goes again.
  let typed = d.set_cell(list, table.rows[0].key, "name", Some("Both plates"))
  assert_eq(
    show(typed).tables[0].rows[0].cells[2].replaced,
    Some("Plate; Plate B"),
  )
  let back = typed.set_cell(list, table.rows[0].key, "name", None)
  assert_true(show(back).tables[0].rows[0].cells[2].replaced is None)
  // A second list of the same corner stands under the first.
  let (two, other) = d.add_parts_list(
    sheet,
    ListLook::usual(),
    subject,
    letters,
    ids,
  )
  let boxes = Map::from_array(show(two).tables.map(t => (t.id, t.box)))
  let (a, b) = (boxes.get(list).unwrap(), boxes.get(other).unwrap())
  assert_true((a.min.y - b.max.y - 5.0).abs() < 1.0e-9)
  // The list a balloon names keeps it; one that names none has two to choose from.
  let picture = show(two)
  let shown = Map::from_array(picture.balloons.map(b => (b.id, b.item)))
  assert_eq((shown.get(first), shown.get(second)), (Some(""), Some("2")))
  assert_eq(picture.left_out.length(), 1)
  let one = two.remove_table(list)
  assert_eq(show(one).balloons.map(b => b.item).length(), 2)
  assert_true(show(one).left_out.is_empty())
  // Revisions are numbered on, and a tag keeps what it showed.
  let (d, first_row) = d.add_revision(
    Map([("description", "First issue")]),
    ids,
  )
  let (d, next_row) = d.add_revision(
    Map([("description", "Hole moved"), ("date", "2026-12-25")]),
    ids,
  )
  assert_eq(d.revision_rows().map(r => r.texts.get("revision").unwrap_or("")), [
    "1", "2",
  ])
  let (d, revisions) = d.add_revision_table(sheet, subject, letters, ids)
  let (d, tag) = d.add_revision_tag(next_row, sheet, vec2(60.0, 200.0), ids)
  let d = d
    .set_revision(first_row, Map([]), hidden=true)
    .remove_revision(next_row)
  assert_eq(d.next_revision(), "2")
  let picture = show(d)
  assert_true(picture.missing.is_empty())
  let table = picture.tables.iter().find_first(t => t.id == revisions).unwrap()
  assert_true(table.rows.is_empty())
  assert_true(table.box.min.dist(space.min) < 1.0e-9)
  let tagged = picture.scene.groups.iter().find_first(g => g.object == tag)
  assert_eq(runs_of(tagged.unwrap().items).map(r => r.text), ["2"])
  let file = pdf_of([picture, show(back)], "Sheets \u{e9}")
  let text = @utf8.decode_lossy(file)
  for
    part in [
      "/Count 2",
      "/Title <FEFF005300680065006500740073002000E9>",
      "/MediaBox [0 0 1190.5512 841.8898]",
      "/Type /OCG\n  /Name \{pdf_text("PARTS_LIST")}",
      "startxref",
    ] {
    assert_true(text.contains(part))
  }
  // A view takes its balloons with it.
  assert_true(show(d.remove_view(front)).balloons.is_empty())
  // A sheet goes with what is on it, but not the only one.
  let (more, second_sheet) = d.add_sheet("More", a_sheet("a4"), None, ids)
  let (more, _) = more.add_sheet_note(
    sheet,
    vec2(30.0, 40.0),
    "Gone with it",
    NoteLook::usual(),
    ids,
  )
  let more = more
    .order_sheets([second_sheet, sheet])
    .rename_sheet(second_sheet, "Rest")
  assert_eq(more.sheets.map(s => s.name)[0], "Rest")
  let rest = more.remove_sheet(sheet)
  assert_eq(rest.sheets.length(), 1)
  assert_true(rest.views.is_empty())
  for key in ["tables", "balloons", "notes"] {
    assert_true(rest.stored(key).is_empty())
  }
  assert_true(
    why_not(() => ignore(rest.remove_sheet(second_sheet))).contains(
      "at least one",
    ),
  )
  assert_true(
    why_not(() => ignore(more.order_sheets([sheet, sheet]))).contains(
      "every sheet",
    ),
  )
  // What is stored reads back as it is.
  ignore(Drawing::read(d.to_json()))
  d.keep_numbers(list, model)
}

///|
test "a reference part is drawn thin inside the box of the others" {
  let text = plates_and_pin()
    .replace(
      old="\"name\":\"Pin\"",
      new="\"name\":\"Pin\",\"metadata\":{\"bom_type\":\"reference\"}",
    )
    .replace(old="[90,0,0,1]", new="[35,-10,0,1]")
  let (_, bodies) = bodies_of(text)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let middle = vec2(200.0, 150.0)
  let (d, front) = d.add_base(
    d.sheets[0].id,
    Front,
    Some(middle),
    settings,
    bodies,
    ids,
  )
  let view = d.resolve(front)
  // The three plates alone: 80 wide and 10 high.
  let box = bodies.shown_box(view)
  assert_eq((box.max.x - box.min.x, box.max.y - box.min.y), (80.0, 10.0))
  // How long the lines of the pin and those of the plates are.
  let lengths = (look : ReferenceLook) => {
    let view = { ..view, reference: look, }
    let lines = view_lines(
      bodies.bodies,
      bodies.view_frame(view, middle),
      hidden=false,
      tangent_edges=false,
      references=(look, bodies.shows(view.drawn(), look.shown_percent)),
    )
    let long = (reference : Bool) => {
      let mut long = 0.0
      for line in lines.lines {
        if line.reference == reference {
          for piece in line.pieces {
            for seg in piece.path {
              long += seg.length()
            }
          }
        }
      }
      (long * 1.0e6).round() / 1.0e6
    }
    (long(true), long(false))
  }
  let usual = { hidden: false, hides_model: false, shown_percent: 0.0, }
  // Two sides of 10 and its foot.
  assert_eq(lengths(usual), (24.0, 180.0))
  // All of it.
  assert_eq(lengths({ ..usual, shown_percent: 100.0, }), (88.0, 180.0))
  // It hides 4 mm of the plate's top and of its foot.
  assert_eq(lengths({ ..usual, hides_model: true, }), (24.0, 172.0))
  // Its lines are narrow, the others wide.
  let widths : Map[Double, Int32] = Map([])
  for stroke in bodies.picture(view).items {
    if stroke is Stroke(width~, ..) {
      widths[width] = widths.get(width).unwrap_or(0) + 1
    }
  }
  assert_eq(widths.get(0.25), Some(3))
}

///|
test "a PDF's texts are text: each glyph's code stands for its character" {
  let k = 0.01
  let square : Array[Array[Seg2]] = [
    [
      Line(a=vec2(0.0, 0.0), b=vec2(500.0, 0.0)),
      Conic(
        a=vec2(500.0, 0.0),
        apex=vec2(500.0, 300.0),
        b=vec2(0.0, 300.0),
        w=1.0,
      ),
      Line(a=vec2(0.0, 300.0), b=vec2(0.0, 0.0)),
    ],
  ]
  let run : TextRun = {
    text: "ab a",
    symbols: false,
    units_per_em: 2000,
    scale: k,
    origin: vec2(10.0, 20.0),
    angle: PI / 2.0,
    glyphs: [
      { id: 5, x: 0.0, advance: 6.0, outline: square, },
      { id: 6, x: 6.0, advance: 4.0, outline: square, },
      { id: 3, x: 10.0, advance: 3.0, outline: [], },
      { id: 5, x: 13.0, advance: 6.0, outline: square, },
    ],
  }
  let book = TextBook::new()
  let used = []
  debug_inspect(
    book.set(run, used).split("\n").map(l => l.to_owned()).to_array(),
    content=(
      #|[
      #|  "BT",
      #|  "/TF0 1 Tf",
      #|  "0 20 -20 0 10 20 Tm <01> Tj",
      #|  "0 20 -20 0 10 26 Tm <02> Tj",
      #|  "0 20 -20 0 10 30 Tm <03> Tj",
      #|  "0 20 -20 0 10 33 Tm <01> Tj",
      #|  "ET",
      #|  "",
      #|]
    ),
  )
  let objects = book.objects(7)
  assert_eq((used, objects.length(), book.places()), ([0], 5, [0]))
  for
    part in [
      "/CharProcs << /g1 9 0 R /g2 10 0 R /g3 11 0 R >>", "/Differences [1 /g1 /g2 /g3]",
      "/Widths [300 200 150]", "/ToUnicode 8 0 R",
    ] {
    assert_true(objects[0].contains(part))
  }
  assert_true(
    objects[1].contains(
      "3 beginbfchar\n<01> <0061>\n<02> <0062>\n<03> <0020>\n",
    ),
  )
  assert_true(
    objects[2].contains(
      "300 0 0 0 250 150 d1\n0 0 m\n250 0 l\n250 100 166.666667 150 0 150 c\n0 0 l\nh\nf\n",
    ),
  )
  assert_true(objects[4].contains("150 0 0 0 0 0 d1\n\nendstream"))
  // A font of 255 codes is full.
  let many = TextBook::new()
  for from = 0; from < 300; from = from + 100 {
    let chars = Array::makei(100, i => (0x4000 + from + i).unsafe_to_char())
    let glyphs : Array[PlacedGlyph] = Array::makei(100, i => {
      id: 100 + from + i,
      x: 0.0,
      advance: 1.0,
      outline: [],
    })
    many.set({ ..run, text: String::from_array(chars), glyphs, }, used)
    |> ignore
  }
  assert_eq(many.fonts.map(f => f.codes.length()), [255, 45])
  assert_eq(many.places(), [0, 257])
}
