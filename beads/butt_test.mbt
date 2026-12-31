// The original's tests of butt welds from their records, with their numbers
// (`crates/feature-weld/src/weld_build_tests.rs`).

///|
fn butt(
  size : Array[(String, Double)],
  picks : Array[(String, Array[@weld.Pick])],
  edit~ : (@weld.Settings) -> @weld.Settings = s => { ..s, face: "flat", },
) -> @weld.Settings raise {
  let s = edit({
    ..@weld.Settings::default(),
    weld_type: "butt",
    size: Map::from_array(size),
    picks: Map::from_array(picks),
  })
  @weld.Settings::read(s.to_json())
}

///|
/// Plates 8 thick beside x = 0, `gap` apart, the right one `length` long and `up` higher.
fn plates(
  gap : Double,
  length~ : Double = 120.0,
  up~ : Double = 0.0,
) -> Array[(String, @brep.Brep)] raise {
  [
    ("left", block([-40.0, -8.0, 0.0], [-gap / 2.0, 0.0, 120.0])),
    ("right", block([gap / 2.0, up - 8.0, 0.0], [40.0, up, length])),
  ]
}

///|
/// The plates' tops picked, for the arrow side or for the groove itself.
fn tops(parts : Array[(String, @brep.Brep)]) -> Array[@weld.Pick] raise {
  [
    face("left", parts[0].1, [0.0, 1.0, 0.0], [-20.0, 0.0, 60.0]),
    face("right", parts[1].1, [0.0, 1.0, 0.0], [20.0, 0.0, 60.0]),
  ]
}

///|
/// The plates' ends picked in the gap.
fn walls(
  parts : Array[(String, @brep.Brep)],
  gap : Double,
) -> Array[@weld.Pick] raise {
  let x = gap / 2.0
  [
    face("left", parts[0].1, [1.0, 0.0, 0.0], [-x, -4.0, 60.0]),
    face("right", parts[1].1, [1.0, 0.0, 0.0], [x, -4.0, 60.0]),
  ]
}

///|
test "a butt weld between two plates builds from its record" {
  let parts = plates(1.0)
  for
    picks in [
      [("groove", walls(parts, 1.0)), ("area", tops(parts))],
      [("groove", tops(parts))],
      [("groove", tops(parts).rev())],
      [("groove", walls(parts, 1.0))],
    ] {
    let made = built(butt([("h", 1.0)], picks), parts)
    assert_eq(made.beads.length(), 1)
    assert_true(near(volume(made.beads), 960.0, 1.0e-6))
    let (lo, hi) = box_of(made.beads[0])
    assert_true(near(lo.y, -8.0, 1.0e-6) && near(hi.y, 0.0, 1.0e-6))
    assert_true(near(lo.x, -0.5, 1.0e-6) && near(hi.x, 0.5, 1.0e-6))
  }
}

///|
test "a butt weld past a plate's end stops there with a note" {
  let parts = plates(1.0, length=100.0)
  let made = built(
    butt([("h", 1.0)], [("groove", walls(parts, 1.0)), ("area", tops(parts))]),
    parts,
  )
  assert_true(near(volume(made.beads), 800.0, 1.0e-3))
  assert_true(says(made, "100.00 mm of the joint's 120.00 mm"))
}

///|
test "a butt weld with no groove builds a mark on each side" {
  let parts = plates(0.0)
  let made = built(
    butt([("h", 1.0)], [("groove", walls(parts, 0.0)), ("area", tops(parts))]),
    parts,
  )
  assert_eq(made.beads.length(), 2)
}

///|
test "butt plates out of line keep both marks" {
  let build = (up : Double) => {
    let parts = plates(0.0, up~)
    built(
      butt([("h", 1.0)], [("groove", [walls(plates(0.0), 0.0)[0]])], edit=s => s),
      parts,
    )
  }
  let flush = volume(build(0.0).beads)
  for up in [1.0e-4, 1.0e-3, 0.1, 0.5, -0.5] {
    let made = build(up)
    assert_eq(made.beads.length(), 2)
    let boxes = made.beads.map(box_of)
    assert_true(boxes.iter().any(b => b.1.y > up.max(0.0) + 0.1))
    assert_true(boxes.iter().any(b => b.0.y < -8.0 + up.min(0.0) - 0.1))
    if up.abs() <= 1.0e-3 {
      assert_true(near(volume(made.beads), flush, 1.0e-2 * flush))
    }
  }
}

///|
test "a butt weld bridges no more than its groove's root gap" {
  let weld = (gap : Double) => {
    let parts = plates(gap)
    (butt([("h", 1.0)], [("groove", tops(parts))]), parts)
  }
  let (s, parts) = weld(3.9)
  assert_eq(built(s, parts).beads.length(), 1)
  let (s, parts) = weld(4.1)
  assert_eq(
    refusal(s, parts),
    "the parts are 4.1 mm apart; a single-V butt weld allows at most 4.0 mm (ISO 9692-1:2004, Table 1, ref. 1.3)",
  )
}

///|
test "a butt weld is built at the root gap asked" {
  for apart in [0.0, 1.0] {
    let parts = plates(apart)
    let s = butt([("h", 1.0)], [("groove", tops(parts))], edit=s => {
      ..s,
      face: "flat",
      groove: "square",
      root_gap: Some(3.0),
    })
    let (lo, hi) = box_of(built(s, parts).beads[0])
    assert_true(near(lo.x, -1.5, 1.0e-6) && near(hi.x, 1.5, 1.0e-6))
  }
}

///|
test "a butt weld from one plate doesn't reach a far plate" {
  let parts = [
    ("left", block([-40.0, -8.0, 0.0], [-0.5, 0.0, 120.0])),
    ("far", block([17.5, -8.0, 0.0], [60.0, 0.0, 120.0])),
  ]
  let s = butt([("h", 1.0)], [
    ("groove", [face("left", parts[0].1, [1.0, 0.0, 0.0], [-0.5, -4.0, 60.0])]),
  ])
  assert_true(
    refusal(s, parts).has_prefix(
      "the parts are 18.0 mm apart; a single-V butt weld allows at most 4.0 mm",
    ),
  )
}

///|
/// A plate 60 long from the corners of its section, turned over for the left one.
fn cut_plate(
  side : Double,
  corners : Array[(Double, Double)],
  length~ : Double = 60.0,
) -> @brep.Brep raise {
  let points = corners.map(p => ({ x: side * p.0, y: p.1, } : @values.Vec2))
  if side < 0.0 {
    points.rev_in_place()
  }
  @extrude.extrude_region(
    {
      origin: vec3(0.0, 0.0, 0.0),
      x: vec3(1.0, 0.0, 0.0),
      y: vec3(0.0, 1.0, 0.0),
    },
    { outer: @values.Loop2::polygon(points), holes: [], },
    0.0,
    length,
  ).brep
}

///|
/// A round bar of radius 4 along z.
fn bar(x : Double, y : Double) -> @brep.Brep raise {
  @primitives.make_cylinder(vec3(x, y, -1.0), vec3(0.0, 0.0, 1.0), 4.0, 62.0).brep
}

///|
/// The plates of each groove the weld panel offers, 2 apart.
fn grooved(shape : String) -> Array[(String, @brep.Brep)] raise {
  let plain = (side : Double) => {
    if side < 0.0 {
      block([-41.0, -10.0, 0.0], [-1.0, 0.0, 60.0])
    } else {
      block([1.0, -10.0, 0.0], [41.0, 0.0, 60.0])
    }
  }
  let to = (corners : Array[(Double, Double)]) => {
    [(41.0, -10.0), ..corners, (41.0, 0.0)]
  }
  let vee = to([(1.0, -10.0), (1.0, -8.0), (5.62, 0.0)])
  let bevel = to([(1.0, -10.0), (1.0, -8.0), (9.0, 0.0)])
  let wye = to([(1.0, -10.0), (1.0, -5.0), (3.89, 0.0)])
  let ex = to([(3.31, -10.0), (1.0, -6.0), (1.0, -4.0), (3.31, 0.0)])
  let kay = to([(5.0, -10.0), (1.0, -6.0), (1.0, -4.0), (5.0, 0.0)])
  let cut = (from : @brep.Brep, tool : @brep.Brep) => op(from, tool, Difference)
  let (left, right) = match shape {
    "square" => (plain(-1.0), plain(1.0))
    "v" => (cut_plate(-1.0, vee), cut_plate(1.0, vee))
    "bevel" => (plain(-1.0), cut_plate(1.0, bevel))
    "y" => (cut_plate(-1.0, wye), cut_plate(1.0, wye))
    "hy" => (plain(-1.0), cut_plate(1.0, wye))
    "x" => (cut_plate(-1.0, ex), cut_plate(1.0, ex))
    "k" => (plain(-1.0), cut_plate(1.0, kay))
    "u" => {
      let walls = block([-4.0, -4.0, -1.0], [4.0, 1.0, 61.0])
      (
        cut(cut(plain(-1.0), bar(0.0, -4.0)), walls),
        cut(cut(plain(1.0), bar(0.0, -4.0)), walls),
      )
    }
    "j" => {
      let wall = block([1.0, -4.0, -1.0], [5.0, 1.0, 61.0])
      (plain(-1.0), cut(cut(plain(1.0), bar(1.0, -4.0)), wall))
    }
    _ => {
      let (x, x0) = if shape == "uu" { (0.0, -4.0) } else { (1.0, 1.0) }
      let walls = (y0 : Double, y1 : Double) => {
        block([x0, y0, -1.0], [x + 4.0, y1, 61.0])
      }
      let thick = (side : Double) => {
        if side < 0.0 {
          block([-41.0, -20.0, 0.0], [-1.0, 0.0, 60.0])
        } else {
          block([1.0, -20.0, 0.0], [41.0, 0.0, 60.0])
        }
      }
      let both = (p : @brep.Brep) => {
        let top = cut(cut(p, bar(x, -4.0)), walls(-4.0, 1.0))
        cut(cut(top, bar(x, -16.0)), walls(-21.0, -16.0))
      }
      if shape == "uu" {
        (both(thick(-1.0)), both(thick(1.0)))
      } else {
        (thick(-1.0), both(thick(1.0)))
      }
    }
  }
  [("left", left), ("right", right)]
}

///|
/// The weld of a groove from the plates' tops, with a process no table has passes for.
fn groove_weld(shape : String, both_sides : Bool) -> @beads.Built raise {
  let parts = grooved(shape)
  let picks = [
    face("left", parts[0].1, [0.0, 1.0, 0.0], [-30.0, 0.0, 30.0]),
    face("right", parts[1].1, [0.0, 1.0, 0.0], [30.0, 0.0, 30.0]),
  ]
  built(
    butt([("h", 1.0)], [("groove", picks)], edit=s => {
      ..s,
      face: "flat",
      both_sides,
      process: Some("141"),
    }),
    parts,
  )
}

///|
test "every groove shape is built as one bead" {
  // the section each shape's groove has from the plates' tops to its root
  let cases = [
    ("square", 20.0),
    ("v", 20.0 + 4.62 * 8.0),
    ("bevel", 20.0 + 4.0 * 8.0),
    ("y", 20.0 + 2.89 * 5.0),
    ("hy", 20.0 + 2.89 * 5.0 / 2.0),
    ("u", 0.0),
    ("j", 0.0),
    ("x", 0.0),
    ("k", 0.0),
    ("uu", 0.0),
    ("jj", 0.0),
  ]
  for one in cases {
    let (shape, area) = one
    let made = groove_weld(shape, false) catch {
      @beads.Refusal::Refused(why) => fail("\{shape}: \{why}")
      @beads.Refusal::NotCovered(why) => fail("\{shape}: not covered: \{why}")
      e => raise e
    }
    assert_eq((shape, made.beads.length()), (shape, 1))
    assert_true(volume(made.beads) > 0.0)
    if area > 0.0 {
      assert_true(near(volume(made.beads), area * 60.0, 1.0e-3))
    }
  }
}

///|
test "a groove cut from both sides is one bead through" {
  for one in [("x", 38.48), ("k", 36.0), ("uu", 0.0), ("jj", 0.0)] {
    let made = groove_weld(one.0, true)
    assert_eq((one.0, made.beads.length()), (one.0, 1))
    if one.1 > 0.0 {
      assert_true(near(volume(made.beads), one.1 * 60.0, 1.0e-3 * one.1 * 60.0))
    }
  }
}

///|
/// Plates 8 thick, 2 apart at the root, their ends 30° from upright; the picks of their bevels
/// and tops.
fn vee_plates() -> (
  Array[(String, @brep.Brep)],
  Array[(String, Array[@weld.Pick])],
) raise {
  let t = 1.0 / 3.0.sqrt()
  let corners = [(1.0, -8.0), (40.0, -8.0), (40.0, 0.0), (1.0 + 8.0 * t, 0.0)]
  let parts = [
    ("left", cut_plate(-1.0, corners, length=120.0)),
    ("right", cut_plate(1.0, corners, length=120.0)),
  ]
  let x = 1.0 + 4.0 * t
  let lean = 3.0.sqrt() / 2.0
  let groove = [
    face("left", parts[0].1, [lean, 0.5, 0.0], [-x, -4.0, 60.0]),
    face("right", parts[1].1, [-lean, 0.5, 0.0], [x, -4.0, 60.0]),
  ]
  (parts, [("groove", groove), ("area", tops(parts))])
}

///|
test "a groove's passes build from its record" {
  let (parts, picks) = vee_plates()
  let made = built(
    butt([("h", 1.0)], picks, edit=s => {
      ..s,
      face: "flat",
      passes_shown: true,
      passes: [1, 2],
    }),
    parts,
  )
  assert_eq(made.beads.length(), 3)
  let whole = built(butt([("h", 1.0)], picks), parts)
  assert_true(near(volume(made.beads), volume(whole.beads), 1.0e-6 * 6300.0))
  // shown, with no layout saved: one pass
  let one = built(
    butt([("h", 1.0)], picks, edit=s => {
      ..s,
      face: "flat",
      passes_shown: true,
    }),
    parts,
  )
  assert_eq(one.beads.length(), 1)
  assert_false(one.notices.contains(PassesNotShown))
}

///|
test "a groove taller than one pass lays is laid in passes by itself" {
  let (parts, picks) = vee_plates()
  let build = (edit : (@weld.Settings) -> @weld.Settings) => {
    built(butt([("h", 1.0)], picks, edit~), parts)
  }
  let whole = build(s => s)
  assert_eq(whole.beads.length(), 1)
  let all = volume(whole.beads)
  let auto = build(s => { ..s, process: Some("135"), position: Some("PC"), })
  assert_eq(auto.beads.length(), 2)
  assert_true(
    auto.notices.contains(
      PassesByThemselves(passes=2, limit=8.0, table="AWS D1.1:2025 Table 5.3"),
    ),
  )
  assert_true(near(volume(auto.beads), all, 1.0e-6 * all))
  assert_eq(build(s => { ..s, process: Some("135"), }).beads.length(), 1)
  for one in [(false, 3), (true, 4)] {
    let set = build(s => {
      ..s,
      pass_height: Some(3.0),
      passes_vertical: one.0,
    })
    assert_eq(set.beads.length(), one.1)
    assert_false(
      set.notices
      .iter()
      .any(n => n is (PassesByThemselves(..) | PassesNotShown)),
    )
    assert_true(near(volume(set.beads), all, 1.0e-6 * all))
  }
}
