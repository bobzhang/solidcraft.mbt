// The original's tests of fillets laid in passes, with their numbers.

///|
fn tee_in_passes(
  z : Double,
  edit : (@weld.Settings) -> @weld.Settings,
) -> @beads.Built raise {
  let parts = tee()
  built(
    fillet([("z", z)], tee_line(parts), edit=s => edit(flat_by_leg(s))),
    parts,
  )
}

///|
fn layout_of(made : @beads.Built) -> Array[UInt32]? {
  for n in made.notices {
    if n is PassLayout(layout) {
      return Some(layout)
    }
  }
  None
}

///|
test "a straight fillet past the single pass size is laid in passes" {
  let whole = tee_in_passes(12.0, s => { ..s, process: Some("141"), })
  assert_eq(whole.beads.length(), 1)
  let auto = tee_in_passes(12.0, s => { ..s, process: Some("135"), })
  assert_eq(auto.beads.length(), 3)
  assert_eq(layout_of(auto), Some([1, 2]))
  assert_true(
    says(
      auto, "One pass lays at most 10 mm here (AWS D1.1:2025 Table 5.3): the weld is laid in 3 passes. Set the passes under Multiple passes.",
    ),
  )
  assert_true(near(volume(auto.beads), volume(whole.beads), 1.0e-6 * 2880.0))
  // the root pass sits in the corner and reaches neither toe
  let (lo, hi) = box_of(auto.beads[0])
  assert_true(hi.z < 18.0 && lo.x > -14.0)
  assert_true(near(lo.z, 8.0, 1.0e-6) && near(hi.x, -4.0, 1.0e-6))
  let unnamed = tee_in_passes(12.0, s => s)
  assert_eq(unnamed.beads.length(), 3)
  assert_true(says(unnamed, "no process set: 135 taken"))
}

///|
test "both sides are laid in passes, each in its own corner" {
  let made = tee_in_passes(12.0, s => {
    ..s,
    process: Some("135"),
    both_sides: true,
  })
  assert_eq(made.beads.length(), 6)
  assert_eq(layout_of(made), Some([1, 2]))
  assert_true(near(volume(made.beads), 5760.0, 1.0e-3))
  let far = made.beads.map(box_of).filter(b => b.0.x >= 4.0 - 1.0e-6)
  assert_eq(far.length(), 3)
  assert_true(
    far
    .iter()
    .any(b => {
      near(b.0.x, 4.0, 1.0e-6) && near(b.0.z, 8.0, 1.0e-6) && b.1.z < 18.0
    }),
  )
}

///|
test "passes set by hand, by a height, side by side" {
  let by_hand = tee_in_passes(9.0, s => {
    ..s,
    passes_shown: true,
    passes: [1, 2, 3],
  })
  assert_eq(by_hand.beads.length(), 6)
  assert_true(near(volume(by_hand.beads), 1620.0, 1.0e-3))
  assert_eq(layout_of(by_hand), Some([1, 2, 3]))
  // 9 mm legs stand 6.36 mm out of the corner
  let by_height = tee_in_passes(9.0, s => { ..s, pass_height: Some(3.5), })
  assert_eq(layout_of(by_height), Some([1, 2]))
  let beside = tee_in_passes(9.0, s => {
    ..s,
    passes_shown: true,
    passes: [1, 1, 1],
    passes_vertical: true,
  })
  assert_eq(beside.beads.length(), 3)
  assert_true(near(volume(beside.beads), 1620.0, 1.0e-3))
  let one = tee_in_passes(9.0, s => { ..s, passes_shown: true, passes: [1], })
  assert_eq(one.beads.length(), 1)
}

///|
test "a leg of 70 laid in passes" {
  let web = block([-10.0, 0.0, 20.0], [10.0, 100.0, 150.0])
  let base = block([-120.0, 0.0, 0.0], [120.0, 100.0, 20.0])
  let parts = [("Web", web), ("Base", base)]
  let line = [
    face("Web", web, [1.0, 0.0, 0.0], [10.0, 50.0, 60.0]),
    face("Base", base, [0.0, 0.0, 1.0], [50.0, 50.0, 20.0]),
  ]
  let made = built(fillet([("z", 70.0)], line, edit=flat_by_leg), parts)
  assert_true(near(volume(made.beads), 245000.0, 1.0e-2))
  assert_eq(layout_of(made).map(l => l.length()), Some(7))
}

///|
/// A web of `w` by `l` and `h` high on a base of `b` by 200, `t` thick, welded at the web's far foot.
fn web_in_passes(
  sizes : (Double, Double, Double, Double, Double),
  z : Double,
  edit : (@weld.Settings) -> @weld.Settings,
) -> @beads.Built raise {
  let (w, l, h, b, t) = sizes
  let web = block([0.0, 100.0, 0.0], [w, 100.0 + l, h])
  let base = block([0.0, 0.0, -t], [b, 200.0, 0.0])
  let line = [edge("Web", web, [w / 2.0, 100.0, 0.0])]
  built(fillet([("z", z)], line, edit=s => edit(flat_by_leg(s))), [
    ("Base", base),
    ("Web", web),
  ])
}

///|
fn has_volumes(made : @beads.Built, want : Array[Double]) -> Unit raise {
  assert_eq(made.beads.length(), want.length())
  for i, bead in made.beads {
    assert_true(
      near(@tess.measure(bead).volume, want[i], 1.0e-5 * want[i].max(1.0)),
      msg="pass \{i + 1}",
    )
  }
}

///|
test "passes whose outlines only touch each other are laid, as in the app" {
  has_volumes(
    web_in_passes((18.0, 27.0, 67.0, 22.0, 24.0), 17.2, s => {
      ..s,
      passes_shown: true,
      passes: [3, 3],
    }),
    [
      76.59175704778349, 275.57693765227305, 158.5137535431011, 442.2063479618913,
      1014.1682889892517, 695.5029259403975,
    ],
  )
  has_volumes(
    web_in_passes((26.0, 8.0, 50.0, 26.0, 38.0), 5.8, s => {
      ..s,
      pass_height: Some(2.6),
      passes_vertical: true,
    }),
    [
      39.06370939787503, 25.3315575929072, 123.24757065774533, 27.837204500819578,
      69.15466852953686, 82.41899871896945, 6.760230590118051, 12.902167893429018,
      19.622583531293643, 30.981308587279425,
    ],
  )
}
