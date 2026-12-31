// Notes. The rules are those of crates/engine/src/drawing_note_paper_tests.rs and
// crates/doc/src/drawing/note_tests.rs, with the test font's widths: a letter is 6/7 of its cap.

///|
fn a_note(at : Vec2, align : TextAlign?, wrap : Double?) -> Note {
  {
    on: Sheet(1UL),
    ends: [],
    branches: 0,
    at,
    content: [Words("aaaaa")],
    cap: None,
    wrap,
    align,
    hardware: None,
  }
}

///|
fn note_drawn(
  note : Note,
  text : String,
  tips : Array[Vec2],
) -> (Array[Item], String?) raise {
  note.items(text, tips, 0.25, FilledArrow, test_letters())
}

///|
fn runs_of(items : Array[Item]) -> Array[TextRun] {
  items.filter_map(item => if item is Text(run) { Some(run) } else { None })
}

///|
fn leaders_of(items : Array[Item]) -> Array[Array[Vec2]] {
  items.filter_map(item => {
    guard item is Stroke(path~, ..) else { return None }
    Some([path[0].start(), ..path.map(seg => seg.end())])
  })
}

///|
fn note_width(count : Int32) -> Double {
  count.to_double() * TEXT_MM * 6.0 / 7.0
}

///|
test "a note starts at, is centred on or ends at its place" {
  let w = note_width(5)
  for
    one in (
      [
        (Some(Left), 15.0),
        (Some(Center), 15.0 - w / 2.0),
        (Some(Right), 15.0 - w),
        (None, 15.0 - w / 2.0),
      ] : Array[(TextAlign?, Double)]) {
    let (items, why) = note_drawn(
      a_note(vec2(15.0, 60.0), one.0, None),
      "aaaaa",
      [],
    )
    let runs = runs_of(items)
    assert_true(runs.length() == 1 && why is None)
    assert_true(near(runs[0].origin.x, one.1))
    // The capitals' middle is level with the place.
    assert_true(near(runs[0].origin.y, 60.0 - TEXT_MM / 2.0))
  }
}

///|
test "each line of a note stands as the note does" {
  let starts = (align : TextAlign?) => {
    let note = a_note(vec2(100.0, 60.0), align, None)
    let runs = runs_of(note_drawn(note, "aaaaaa\naa", []).0)
    (runs[0].origin.x, runs[1].origin.x)
  }
  let (long, short) = (note_width(6), note_width(2))
  let same = (a : (Double, Double), b : (Double, Double)) => {
    near(a.0, b.0) && near(a.1, b.1)
  }
  assert_true(same(starts(Some(Left)), (100.0, 100.0)))
  assert_true(
    same(starts(Some(Center)), (100.0 - long / 2.0, 100.0 - short / 2.0)),
  )
  assert_true(same(starts(Some(Right)), (100.0 - long, 100.0 - short)))
  // One saved before alignments is a block centred on its place.
  assert_true(same(starts(None), (100.0 - long / 2.0, 100.0 - long / 2.0)))
}

///|
test "leaders from one side meet at its landing" {
  let half = note_width(5) / 2.0 + GAP_MM
  let landing = LANDING_WIDTHS * 0.25
  let tips = [vec2(-40.0, -30.0), vec2(-50.0, 10.0), vec2(60.0, 25.0)]
  let note = a_note(vec2(0.0, 0.0), None, None)
  let (items, why) = note_drawn(note, "aaaaa", tips)
  assert_true(why is None)
  let knee = (side : Double) => vec2(side * (half + landing), 0.0)
  let by_text = (side : Double) => vec2(side * half, 0.0)
  let base = (tip : Vec2, to : Vec2) => {
    tip + (to - tip).scale(ARROW_MM / tip.dist(to))
  }
  let expected = [
    [base(tips[0], knee(-1.0)), knee(-1.0), by_text(-1.0)],
    [base(tips[1], knee(-1.0)), knee(-1.0)],
    [base(tips[2], knee(1.0)), knee(1.0), by_text(1.0)],
  ]
  let lines = leaders_of(items)
  assert_eq(lines.length(), 3)
  for i, line in lines {
    assert_eq(line.length(), expected[i].length())
    for k, p in line {
      assert_true(p.dist(expected[i][k]) < 1.0e-9)
    }
  }
  // The first from the left is too short to draw: the second draws the landing.
  let short = vec2(-(half + landing + 0.1), 0.0)
  let (items, why) = note_drawn(note, "aaaaa", [short, tips[0]])
  assert_eq(why, Some("its leader ends too near its text to draw"))
  let lines = leaders_of(items)
  assert_true(lines.length() == 1 && lines[0].length() == 3)
  assert_true(lines[0][2].dist(by_text(-1.0)) < 1.0e-9)
  assert_eq(runs_of(items).length(), 1)
  // From over the text straight to the nearer side.
  for one in [(vec2(-1.0, 30.0), -1.0), (vec2(1.0, -30.0), 1.0)] {
    let lines = leaders_of(note_drawn(note, "aaaaa", [one.0]).0)
    assert_true(lines.length() == 1 && lines[0].length() == 2)
    assert_true(lines[0][1].dist(by_text(one.1)) < 1.0e-9)
  }
}

///|
test "a note wraps its lines to its width" {
  let wrap = note_width(5) + 0.5
  let note = a_note(vec2(100.0, 60.0), Some(Left), Some(wrap))
  let runs = runs_of(note_drawn(note, "aa aa aaa a aaaaaaa", []).0)
  assert_eq(runs.map(r => r.text), ["aa aa", "aaa a", "aaaaaaa"])
  for run in runs {
    assert_true(near(run.origin.x, 100.0))
  }
}

///|
test "the notes' rules are kept on reading" {
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = id_json(d.sheets[0].id)
  let said = (change : (Map[String, Json]) -> Unit) => {
    let note : Map[String, Json] = Map([
      ("id", id_json(77UL)),
      ("anchor", { "sheet": sheet }),
      ("at", [20, 30]),
      ("content", [{ "text": "x" }]),
    ])
    change(note)
    try d.with_fields([("notes", Json::array([Json::object(note)]))]) catch {
      e => e.message()
    } noraise {
      _ => "read"
    }
  }
  let rule = (why : String) => "note \{encode_id(77UL)}: \{why}"
  let nothing = encode_id(99UL)
  let holds = (said : String, why : String) => {
    if !said.has_suffix(rule(why)) {
      fail("\{said} for \{why}")
    }
  }
  assert_eq(said(_ => ()), "read")
  holds(
    said(n => n["anchor"] = { "sheet": Json::string(nothing) }),
    "it is on sheet \{nothing}, which the drawing doesn't have",
  )
  holds(
    said(n => n["anchor"] = { "view": Json::string(nothing) }),
    "it is on view \{nothing}, which the drawing doesn't have",
  )
  holds(said(n => n["content"] = Json::array([])), "it has some text")
  for source in ["prompt", "row"] {
    holds(
      said(n => {
        n["content"] = [
          { "field": { "source": Json::string(source), "key": "x" } },
        ]
      }),
      "its fields read the drawing, its sheet, its component or its newest revision",
    )
  }
  assert_eq(
    said(n => {
      n["content"] = [{ "field": { "source": "component", "key": "weight" } }]
    }),
    "read",
  )
  let edge : Json = {
    "edge": { "body": "Bolt", "origin_feature": 4, "name": "e" },
  }
  holds(
    said(n => n["branches"] = [edge]),
    "a note on a sheet has no branches: it points at no model",
  )
  assert_eq(said(n => n["at"] = [5000, -5000]), "read")
  holds(
    said(n => n["at"] = [5000.001, 0]),
    "its place is at most 5000 mm on paper",
  )
  for cap in [0.5, 100.0] {
    assert_eq(said(n => n["cap_mm"] = number(cap)), "read")
  }
  for cap in [0.49, 100.1] {
    holds(
      said(n => n["cap_mm"] = number(cap)),
      "its text height is 0.5 to 100 mm",
    )
  }
  assert_true(said(n => n["leader"] = [0, 0]) != "read")
}

///|
test "notes on a sheet and on a drilled box, moved, changed and removed" {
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
  let (d, own) = d.add_sheet_note(
    sheet,
    vec2(30.0, 40.0),
    "aaa",
    NoteLook::usual(),
    ids,
  )
  // The box is 40 by 30 round the view's middle, its hole of 10 across at (15, 12) of it: a corner,
  // the hole's rim and an edge.
  let at = (x : Double, y : Double) => vec2(180.0 + x, 135.0 + y)
  let pick = (p : Vec2) => d.pick(top, p, bodies).unwrap()
  let picks = [pick(at(0.0, 30.0)), pick(at(20.0, 12.0)), pick(at(30.0, 30.0))]
  let (d, on_view) = d.add_view_note(
    top,
    at(-60.0, 50.0),
    "aa",
    picks,
    NoteLook::usual(),
    bodies,
    ids,
  )
  let none : () -> Result[Subject, DrawingError] = () => {
    Err(Invalid("not asked for"))
  }
  let show = (d : Drawing) => {
    d.picture(sheet, () => Ok(bodies), none, Some(test_letters()))
  }
  let picture = show(d)
  assert_true(picture.missing.is_empty())
  assert_eq(picture.notes.map(n => n.id), [on_view, own])
  let group_of = (picture : SheetPicture, id : UInt64) => {
    picture.scene.groups.iter().find_first(g => g.object == id).unwrap().items
  }
  // Each arrowhead's tip is where its leader points.
  let tips = group_of(picture, on_view).filter_map(item => {
    if item is Fill([[first, ..], ..]) {
      Some(first.start())
    } else {
      None
    }
  })
  assert_eq(tips.length(), 3)
  assert_true(tips[0].dist(at(0.0, 30.0)) < 1.0e-9)
  assert_true((tips[1].dist(at(15.0, 12.0)) - 5.0).abs() < 0.05)
  assert_true(tips[2].dist(at(20.0, 30.0)) < 1.0e-9)
  assert_true(d.note_place(on_view).dist(at(-60.0, 50.0)) < 1.0e-9)
  // A note on a view goes with it; one on the sheet stays.
  let moved_view = d.move_view(top, vec2(210.0, 160.0))
  assert_true(
    moved_view.note_place(on_view).dist(at(-50.0, 60.0)) < 1.0e-9 &&
    moved_view.note_place(own) == vec2(30.0, 40.0),
  )
  let changed = d
    .move_note(on_view, at(80.0, 10.0))
    .set_note(on_view, text="aaaa", look={
      ..NoteLook::usual(),
      cap_mm: Some(5.0),
    })
  let runs = runs_of(group_of(show(changed), on_view))
  assert_eq(runs.map(r => r.text), ["aaaa"])
  assert_true(near(runs[0].origin.x, 260.0))
  assert_true(near(runs[0].origin.y, 145.0 - 2.5))
  let left = d.remove_note(own)
  assert_eq(show(left).notes.map(n => n.id), [on_view])
  assert_true(left.remove_view(top).stored("notes").is_empty())
}

///|
test "a view square to an edge of its parent, and one along it" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, top) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  // The far edge of the box, 40 by 30 round the view's middle.
  let edge = d.pick(top, vec2(190.0, 165.0), bodies).unwrap()
  let (d, folded) = d.add_auxiliary(top, edge, None, None, bodies, ids)
  let theirs = d.boundary(top, bodies)
  let ours = d.boundary(folded, bodies)
  assert_true((ours.min.y - theirs.max.y - 20.0).abs() < 1.0e-9)
  assert_true((ours.min.x - 180.0).abs() < 1.0e-9)
  assert_true(d.view(folded).unwrap().kind is Auxiliary(_, { x: 0.0, y: 1.0, }))
  let (d, along) = d.add_auxiliary(
    top,
    edge,
    None,
    None,
    bodies,
    ids,
    along=true,
  )
  // Seen end-on, the box is 30 long and as high as it is, beside its parent.
  let ours = d.boundary(along, bodies)
  let size = ours.max - ours.min
  let high = d.boundary(folded, bodies)
  assert_true((size.x - 30.0).abs() < 1.0e-9 || (size.y - 30.0).abs() < 1.0e-9)
  assert_true(high.max.y - high.min.y > 0.0)
  // The other side can be asked for, a side along the edge can't.
  let (below, id) = d.add_auxiliary(
    top,
    edge,
    Some(vec2(0.0, -2.0)),
    None,
    bodies,
    ids,
  )
  assert_true(below.boundary(id, bodies).max.y < theirs.min.y)
  let refused = try
    d.add_auxiliary(top, edge, Some(vec2(1.0, 0.0)), None, bodies, ids)
  catch {
    e => e.message()
  } noraise {
    _ => ""
  }
  assert_true(refused.contains("along the fold line"))
}
