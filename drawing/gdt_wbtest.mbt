// Tolerance frames and datums, by crates/geom/src/gdt_tests.rs,
// crates/feature-drawing/src/gdt_leader_tests.rs and crates/engine/src/cmd/drawing_gdt_tests.rs.

///|
fn a_position() -> ToleranceFrame {
  {
    asme: false,
    characteristic: Position,
    size: true,
    value: 0.1,
    shape: Diameter,
    material: Some(Maximum),
    projected: None,
    datums: [("A", None), ("B", None), ("C", None)],
  }
}

///|
/// A frame of `what` that its standard takes.
fn a_right_frame(what : Characteristic) -> ToleranceFrame {
  let frame = a_position()
  {
    ..frame,
    characteristic: what,
    material: None,
    shape: if what is Concentricity {
      Diameter
    } else {
      Width
    },
    size: what is (Position | Concentricity | Symmetry),
    datums: if what.is_form() {
      []
    } else {
      frame.datums
    },
  }
}

///|
test "a frame's compartments in reading order" {
  let frame = a_position()
  assert_eq(frame.cells(1.0).join(" | "), "⌖ | ⌀0.1Ⓜ | A | B | C")
  let turned = {
    ..frame,
    datums: [("C", Some(Least)), ("B", None), ("A", None)],
  }
  assert_eq(turned.cells(1.0).join(" | "), "⌖ | ⌀0.1Ⓜ | CⓁ | B | A")
  let asme = { ..frame, asme: true, projected: Some(12.0), }
  assert_eq(asme.cells(1.0)[1], "⌀0.1ⓂⓅ12")
  assert_eq({ ..frame, value: 0.127, }.cells(1.0 / 25.4)[1], "⌀0.005Ⓜ")
  assert_eq({ ..frame, value: 0.0, }.cells(1.0)[1], "⌀0Ⓜ")
}

///|
test "all characteristics are drawn and ASME has twelve" {
  let mut asme = 0
  for one in characteristics {
    let frame = a_right_frame(one.0)
    let (items, size) = frame.layout(3.5, 1.0)
    assert_true(items.length() > 2 && size.x > 14.0 && size.y == 7.0)
    match (Ok({ ..frame, asme: true, }.check()) catch { e => Err(e) }) {
      Ok(_) => asme += 1
      Err(_) => assert_true(one.0 is (Concentricity | Symmetry))
    }
    let bare = { ..frame, datums: [], }
    let holds = (Ok(bare.check()) catch { e => Err(e) }) is Ok(_)
    assert_eq(holds, !one.0.needs_datum())
    if one.0.is_form() {
      ignore(why_not(() => { ..frame, datums: [("A", None)], }.check()))
    }
  }
  assert_eq(asme, 12)
}

///|
test "what a frame can't say is refused" {
  let frame = a_position()
  let bad = [
    { ..frame, datums: [..frame.datums, ("D", None)], },
    { ..frame, datums: [("A", None), ("A", None)], },
    { ..frame, value: 0.0, material: None, },
    { ..frame, value: -0.1, },
    { ..frame, value: @double.not_a_number, },
    { ..frame, value: 10001.0, },
    { ..frame, size: false, },
    { ..frame, projected: Some(10.0), },
    { ..frame, asme: true, projected: Some(0.0), },
    { ..a_right_frame(Flatness), material: Some(Maximum), },
    { ..a_right_frame(Flatness), shape: Diameter, },
    { ..a_right_frame(Perpendicularity), shape: SphericalDiameter, },
  ]
  for one in bad {
    ignore(why_not(() => one.check()))
  }
  for
    letters in [
      "", "A-B", "A1", "a", "ABC", "Å", "I", "O", "Q", "AI", "QA", "A\n",
    ] {
    ignore(why_not(() => check_datum_letters(letters)))
  }
  // A tolerance too small for four decimals isn't written as 0.
  assert_true(
    why_not(() => ignore({ ..frame, value: 0.00001, }.cells(1.0))).contains(
      "round to zero",
    ),
  )
  assert_true(
    why_not(() => ignore({ ..frame, value: 0.001, }.cells(1.0 / 25.4))).contains(
      "round to zero",
    ),
  )
}

///|
test "where leaders end" {
  let (a, b, middle) = (vec2(0.0, 0.0), vec2(10.0, 0.0), vec2(5.0, 0.0))
  assert_true(
    foot_on_line(a, b, middle, vec2(3.0, 7.0)) is Some(p) &&
    p.dist(vec2(3.0, 0.0)) < 1.0e-12,
  )
  assert_eq(foot_on_line(a, b, middle, vec2(-4.0, 7.0)), Some(vec2(0.5, 0.0)))
  assert_true(foot_on_line(a, b, vec2(5.0, 1.0), vec2(3.0, 7.0)) is None)
  assert_true(foot_on_line(a, a, a, vec2(3.0, 7.0)) is None)
  let (min, max) = (vec2(0.0, 0.0), vec2(20.0, 7.0))
  assert_eq(
    [vec2(-10.0, 0.0), vec2(30.0, 50.0), vec2(5.0, -9.0), vec2(5.0, 9.0)].map(to => {
      nearest_side(min, max, to)
    }),
    [vec2(0.0, 3.5), vec2(20.0, 3.5), vec2(5.0, 0.0), vec2(5.0, 7.0)],
  )
  let lines = [
    [vec2(0.0, 0.0), vec2(10.0, 0.0), vec2(10.0, 5.0)],
    [vec2(0.0, 20.0), vec2(10.0, 20.0)],
  ]
  assert_eq(
    [vec2(4.0, 3.0), vec2(14.0, 3.0), vec2(4.0, 16.0), vec2(-6.0, 1.0)].map(to => {
      foot_on_lines(lines, to)
    }),
    [
      Some(vec2(4.0, 0.0)),
      Some(vec2(10.0, 3.0)),
      Some(vec2(4.0, 20.0)),
      Some(vec2(0.0, 0.0)),
    ],
  )
  assert_true(foot_on_lines([], a) is None)
  assert_true(foot_on_lines([[a, a], [a], []], b) is None)
}

///|
test "a datum's triangle sits on its line and ends at its box" {
  let corners = (to : Vec2) => {
    guard datum_triangle(vec2(0.0, 0.0), to) is [Fill([loop_]), .. rest] else {
      return ([], rest_count([]))
    }
    (loop_.map(seg => seg.start()), rest_count(rest.to_owned()))
  }
  let whole = [vec2(2.5, 0.0), vec2(0.0, 2.5), vec2(-2.5, 0.0)]
  assert_eq(corners(vec2(0.0, 10.0)), (whole, 1))
  assert_eq(corners(vec2(0.0, 4.0)), (whole, 1))
  assert_eq(corners(vec2(0.0, 2.5)), (whole, 0))
  assert_eq(
    corners(vec2(0.0, 1.0)),
    ([vec2(2.5, 0.0), vec2(0.0, 1.0), vec2(-2.5, 0.0)], 0),
  )
  assert_true(datum_triangle(vec2(1.0, 1.0), vec2(1.0, 1.0)).is_empty())
}

///|
fn rest_count(items : Array[Item]) -> Int32 {
  items.length()
}

///|
/// A front view of a plate and pins with its top line and a dimension of its length, an edge picked
/// on it, on an A3 sheet.
fn a_toleranced() -> (Drawing, UInt64, Picked, UInt64, Bodies, IdSource) raise {
  let (d, front, _, _, _, bodies, ids) = lined_up()
  guard d.pick(front, vec2(144.0, 145.0), bodies) is Some(edge) else {
    fail("no edge")
  }
  let (d, size) = d.add_dimension(
    front,
    [edge],
    NewDimension::usual(),
    bodies,
    ids,
  )
  (d, front, edge, size, bodies, ids)
}

///|
let a_parallelism : FrameSpec = {
  characteristic: "parallelism",
  tolerance: 0.127,
  diameter: false,
  material: "none",
  projected: None,
  datums: [("A", "none")],
}

///|
test "frames and datums on a sheet, and what goes with them" {
  let (d, front, edge, size, bodies, ids) = a_toleranced()
  let sheet = d.sheets[0].id
  let show = (d : Drawing) => {
    d.picture(
      sheet,
      () => Ok(bodies),
      () => Err(Invalid("no subject")),
      Some(test_letters()),
    )
  }
  // No datum A yet.
  assert_true(
    why_not(() => {
      ignore(
        d.add_feature_frame(
          front,
          Picked(edge),
          vec2(150.0, 210.0),
          a_parallelism,
          ids,
        ),
      )
    }).contains("lettered A"),
  )
  let (d, datum) = d.add_datum_feature(
    front,
    Picked(edge),
    vec2(150.0, 190.0),
    ids,
  )
  let (d, on_size) = d.add_datum_feature(
    front,
    Dimension(size),
    vec2(190.0, 190.0),
    ids,
  )
  assert_eq(d.datum_features().map(one => one.letters).length(), 2)
  assert_eq(next_datum_letters(["A", "B"]), "C")
  let (d, frame) = d.add_feature_frame(
    front,
    Picked(edge),
    vec2(150.0, 210.0),
    a_parallelism,
    ids,
  )
  let (d, place) = d.add_feature_frame(
    front,
    Dimension(size),
    vec2(150.0, 230.0),
    { ..a_parallelism, characteristic: "position", diameter: true, },
    ids,
  )
  let picture = show(d)
  assert_eq(picture.to_check, [])
  assert_eq(picture.left_out, [])
  assert_eq(picture.missing, [])
  assert_eq(picture.gdt.length(), 4)
  let of = (picture : SheetPicture, id : UInt64) => {
    picture.gdt.iter().find_first(one => one.id == id).unwrap()
  }
  assert_eq(of(picture, frame).text, "∥ | 0.127 | A")
  assert_eq(of(picture, place).text, "⌖ | ⌀0.127 | A")
  // Every datum has its triangle; a frame on a size has no arrow.
  let filled = (id : UInt64) => {
    picture.scene.groups.iter().find_first(g => g.object == id).unwrap().items
    .iter()
    .any(item => item is Fill([[Line(..), Line(..), Line(..)]]))
  }
  assert_eq([datum, on_size, frame, place].map(filled), [
    true, true, true, false,
  ])
  // The size's edge is gone: the datum on it stands without its leader, and the sheet says so.
  let sizes = Json::array(d.stored("dimensions")).stringify()
  let renamed = sizes.replace_all(old="\"name\":\"", new="\"name\":\"F9:side|")
  let lost = show(d.with_fields([("dimensions", @json.parse(renamed))]))
  // As SolidCraft does, a file is written without the size.
  assert_eq(lost.missing, [])
  assert_eq(
    lost.left_out.filter(why => why.has_prefix("a dimension (")).length(),
    1,
  )
  ignore(lost.to_svg())
  assert_true(lost.left_out.any(why => why.contains("isn't drawn")))
  // Another letter leaves the frames naming the old one, and the sheet says so.
  let other = d.set_datum_letters(datum, "K")
  assert_eq(other.gdt_findings().length(), 2)
  assert_eq(show(other).to_check.length(), 2)
  assert_true(
    why_not(() => ignore(d.set_datum_letters(datum, "B"))).contains(
      "already on the drawing",
    ),
  )
  // ISO's symmetry isn't in ASME.
  let iso = d.set_feature_frame(place, {
    ..a_parallelism,
    characteristic: "symmetry",
  })
  assert_eq(iso.gdt_findings(), [])
  let asme = iso.set_gdt_standard(true)
  assert_eq(asme.gdt_findings().map(f => f.0), [place])
  assert_true(show(asme).left_out.any(why => why.contains("ASME")))
  // A dimension takes what is on it with it, a view everything.
  let less = d.remove_dimension(size)
  assert_eq(
    (less.feature_frames().map(f => f.id), less.datum_features().map(f => f.id)),
    ([frame], [datum]),
  )
  let none = d.remove_view(front)
  assert_eq(
    (none.feature_frames().length(), none.datum_features().length()),
    (0, 0),
  )
  assert_eq(d.remove_gdt(place).feature_frames().length(), 1)
  // Saved and read again it is the same.
  assert_eq(Drawing::read(d.to_json()).to_json(), d.to_json())
}

///|
test "a copied view takes its frames, on the copy of their dimension" {
  let (d, front, edge, size, _, ids) = a_toleranced()
  let (d, _) = d.add_datum_feature(front, Picked(edge), vec2(150.0, 190.0), ids)
  let at = vec2(150.0, 210.0)
  let (d, _) = d.add_feature_frame(front, Picked(edge), at, a_parallelism, ids)
  let (d, _) = d.add_feature_frame(
    front,
    Dimension(size),
    at,
    { ..a_parallelism, characteristic: "position", },
    ids,
  )
  let (d, copies) = d.copy_view_to_sheet(
    front,
    d.sheets[1].id,
    None,
    Some(false),
    ids,
  )
  let copied = d.feature_frames().filter(f => f.view == copies[0])
  assert_eq(copied.length(), 2)
  assert_eq((d.feature_frames().length(), d.datum_features().length()), (4, 1))
  let sizes = copied.filter_map(f => {
    if f.controls is Size(id) {
      Some(id)
    } else {
      None
    }
  })
  assert_true(sizes is [id] && id != size)
  assert_eq(d.gdt_findings(), [])
}

///|
test "a drawing keeps its standard when another sheet comes first" {
  let (d, _, _, _, _, ids) = a_toleranced()
  let (d, letter) = d.add_sheet("Letter", a_sheet("ansi_b"), None, ids)
  assert_false(d.is_asme())
  let order = [letter, ..d.sheets.map(s => s.id).filter(id => id != letter)]
  let turned = d.order_sheets(order)
  assert_eq(turned.sheets[0].id, letter)
  assert_false(turned.is_asme())
}
