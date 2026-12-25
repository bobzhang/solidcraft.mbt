// Sketches, fills and symbols on sheets and views. The numbers are those of
// crates/engine/src/drawing_scene_tests.rs.

///|
let paper_ids : (String, String, String) = (
  "1cqgd5pk1bn1k", "aw571vkn38fhd", "8vnj6j7xtxrcf",
)

///|
/// A sketch of `points`, the first after the origin, and `curves`, as a drawing holds one.
fn a_sketch(
  owner : (String, UInt64),
  points : Array[(Double, Double)],
  curves : Array[Json],
) -> Json {
  let spots : Array[Json] = [
    { "id": "origin", "pos": [0.0, 0.0], "fixed": true },
  ]
  for i, p in points {
    spots.push({ "id": "p\{i + 1}", "pos": [p.0, p.1], "fixed": false })
  }
  {
    "id": paper_ids.0,
    "owner": Json::object(Map([(owner.0, Json::string(encode_id(owner.1)))])),
    "name": "S",
    "sketch": {
      "points": Json::array(spots),
      "curves": Json::array(curves),
      "constraints": [],
      "counters": { "p": points.length().to_double(), "l": 4.0 },
    },
  }
}

///|
fn line_between(name : String, a : Int32, b : Int32) -> Json {
  {
    "id": name,
    "type": "line",
    "a": a.to_double(),
    "b": b.to_double(),
    "construction": false,
  }
}

///|
/// The rectangle from (15, 10) to (55, 30) on a sheet.
fn a_rectangle(sheet : UInt64) -> Json {
  a_sketch(
    ("sheet", sheet),
    [(15.0, 10.0), (55.0, 10.0), (55.0, 30.0), (15.0, 30.0)],
    [
      line_between("l1", 1, 2),
      line_between("l2", 2, 3),
      line_between("l3", 3, 4),
      line_between("l4", 4, 1),
    ],
  )
}

///|
fn a_fill(outer : Array[Json], paint : Json) -> Json {
  let corner = (x : Double, y : Double) => ([x, y] : Json)
  let side = (a : Json, b : Json) => ({ "type": "line", "a": a, "b": b } : Json)
  let c = [corner(0.0, 0.0), corner(9.0, 0.0), corner(0.0, 9.0)]
  {
    "id": paper_ids.1,
    "sketch": paper_ids.0,
    "boundary": { "outer": Json::array(outer), "holes": [] },
    "paint": paint,
    "last_region": {
      "outer": {
        "segs": [side(c[0], c[1]), side(c[1], c[2]), side(c[2], c[0])],
      },
      "holes": [],
    },
  }
}

///|
fn Drawing::shown_kind(
  self : Drawing,
  bodies : Bodies,
  kind : ObjectKind,
) -> (Array[Group], Array[String]) raise {
  let picture = self.picture(
    self.sheets[0].id,
    () => Ok(bodies),
    () => Err(Invalid("no subject")),
    Some(test_letters()),
  )
  (picture.scene.groups.filter(g => g.kind == kind), picture.missing)
}

///|
fn one_line(items : Array[Item]) -> (Vec2, Vec2, Double) raise {
  guard items is [Stroke(path=[Line(a~, b~)], width~, ..)] else {
    fail("not one line")
  }
  (a, b, width)
}

///|
test "a sheet's sketch is drawn in millimetres of paper" {
  let (_, bodies) = bodies_of(drilled_box)
  let d = Drawing::new(
    "D",
    a_sheet("a3"),
    None,
    Third,
    [],
    IdSource::seeded(3UL),
  )
  let d = d.with_fields([("sketches", [a_rectangle(d.sheets[0].id)])])
  guard d.shown_kind(bodies, Sketch) is ([group], []) else {
    fail("one sketch")
  }
  let mut around = 0.0
  for item in group.items {
    let (a, b, _) = one_line([item])
    around += a.dist(b)
    for p in [a, b] {
      assert_true((p.x == 15.0 || p.x == 55.0) && (p.y == 10.0 || p.y == 30.0))
    }
  }
  assert_true(near_to(around, 120.0, 1.0e-9))
}

///|
test "a view's sketch goes with its view, its scale and its turn" {
  let (_, bodies) = bodies_of(drilled_box)
  for
    one in [
      ("1:2", 0.0, 25.0),
      ("1:1", 0.0, 50.0),
      ("1:2", 90.0, 25.0),
      ("1:2", 30.0, 25.0),
    ] {
    let (scale, turn, length) = one
    let ids = IdSource::seeded(3UL)
    let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
    let (d, view) = d.add_base(
      d.sheets[0].id,
      Front,
      Some(vec2(200.0, 150.0)),
      { ..ViewSettings::none(), scale: Some(Scale::parse(scale)), },
      bodies,
      ids,
    )
    let d = if turn == 0.0 {
      d
    } else {
      d.with_fields([
        ("views", d.changed_view(view, f => f["rotation"] = number(turn))),
      ])
    }
    let d = d.with_fields([
      (
        "sketches",
        [
          a_sketch(("view", view), [(0.0, 0.0), (50.0, 0.0)], [
            line_between("l1", 1, 2),
          ]),
        ],
      ),
    ])
    guard d.shown_kind(bodies, Sketch) is ([group], []) else {
      fail("one sketch")
    }
    let (a, b, width) = one_line(group.items)
    // From the model's point at the view's plane's origin, along its x axis, in a line as wide as
    // the view's.
    let resolved = d.resolve(view)
    let frame = bodies.view_frame(resolved, d.view_centre(view))
    let at = (u : Double) => {
      frame.to_paper(resolved.basis.origin + resolved.basis.x.scale(u))
    }
    assert_true(a.dist(at(0.0)) < 1.0e-9 && b.dist(at(50.0)) < 1.0e-9)
    let angle = turn * (PI / 180.0)
    assert_true(
      (b - a).dist(vec2(@det.cos(angle), @det.sin(angle)).scale(length)) <
      1.0e-9,
    )
    assert_eq(width, resolved.line_group.wide())
  }
}

///|
test "a fill covers its outline, and says when that is gone" {
  let (_, bodies) = bodies_of(drilled_box)
  let d = Drawing::new(
    "D",
    a_sheet("a3"),
    None,
    Third,
    [],
    IdSource::seeded(3UL),
  )
  let sketch = a_rectangle(d.sheets[0].id)
  let pattern : Json = {
    "id": paper_ids.2,
    "pattern": {
      "name": "LINES",
      "description": "",
      "families": [
        {
          "angle": 0.0,
          "origin": [0.0, 0.0],
          "delta_x": 0.0,
          "delta_y": 2.5,
          "dashes": [],
        },
      ],
    },
  }
  let whole : Array[Json] = ["l1", "l2", "l3", "l4"]
  let shown = (outer : Array[Json], paint : Json) => {
    d
    .with_fields([
      ("sketches", [sketch]),
      ("patterns", [pattern]),
      ("fills", [a_fill(outer, paint)]),
    ])
    .shown_kind(bodies, Fill)
  }
  guard shown(whole, { "kind": "solid" })
    is ([{ items: [Fill([ring])], .. }], []) else {
    fail("one solid fill")
  }
  assert_true(
    near_to(
      @profile.Loop2Geom::signed_area(({ segs: ring, } : @values.Loop2)).abs(),
      800.0,
      1.0e-9,
    ),
  )
  // Lines 2.5 mm apart, from 10 to 30 mm up.
  let hatch : Json = {
    "kind": "hatch",
    "pattern": paper_ids.2,
    "pen_width_mm": 0.18,
  }
  guard shown(whole, hatch) is ([{ items, .. }], []) else { fail("one hatch") }
  assert_true(items.length() >= 7)
  for item in items {
    let (a, b, width) = one_line([item])
    assert_true(near_to(a.dist(b), 40.0, 1.0e-9) && a.y == b.y && width == 0.18)
    assert_true(near_to(a.y / 2.5, (a.y / 2.5).round(), 1.0e-9))
  }
  // Its outline isn't in the sketch any more: as it last was, and said.
  guard shown(["l1", "l9"], { "kind": "solid" })
    is ([{ items: [Fill([last])], .. }], [said]) else {
    fail("the last outline")
  }
  assert_eq(last.length(), 3)
  assert_true(said.contains("no longer in its sketch"))
}

///|
test "a symbol is drawn at its place, scale and angle, and refused when it is damaged" {
  let (_, bodies) = bodies_of(drilled_box)
  let d = Drawing::new(
    "D",
    a_sheet("a3"),
    None,
    Third,
    [],
    IdSource::seeded(3UL),
  )
  let symbol : Json = {
    "id": paper_ids.2,
    "name": "Drop",
    "pieces": [
      {
        "stroke": {
          "path": [{ "type": "line", "a": [1.0, 0.0], "b": [4.0, 0.0] }],
          "closed": false,
          "line": "visible",
        },
      },
    ],
  }
  let shown = (scale : Double) => {
    d
    .with_fields([
      ("symbols", [symbol]),
      (
        "placed_symbols",
        [
          {
            "id": paper_ids.1,
            "symbol": paper_ids.2,
            "anchor": { "sheet": encode_id(d.sheets[0].id) },
            "at": [100.0, 50.0],
            "scale": scale,
            "angle": PI / 2.0,
          },
        ],
      ),
    ])
    .shown_kind(bodies, PlacedSymbol)
  }
  guard shown(2.0) is ([group], []) else { fail("one symbol") }
  let (a, b, width) = one_line(group.items)
  assert_true(a.dist(vec2(100.0, 52.0)) < 1.0e-9)
  assert_true(b.dist(vec2(100.0, 58.0)) < 1.0e-9)
  // Its lines are as wide as the sheet's, whatever its scale.
  assert_eq(width, d.line_group.wide())
  guard shown(200.0) is ([], [said]) else { fail("refused") }
  assert_true(said.contains("its scale is 0.01 to 100"))
}
