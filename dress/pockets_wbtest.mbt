// Shells of a shape less pockets, holes and notches, some of them near a side: what the web app
// 0.70.0 gave for the same bodies, and what is refused.

///|
test "a notch near a side, opened at its end" {
  let b = cut_by(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(31.0, 42.0, 20.0)).brep,
    [@primitives.make_box(v3(7.0, -4.0, 6.0), v3(6.0, 13.0, 26.0)).brep],
  )
  let made = shell(b, FacePicks::at([v3(10.1, 9.0, 13.3)]), 1.0).body
  between_as("rn-01", made, 5300, 10648, (20, 52, 34))
}

///|
test "a pocket opened at its side, two walls over the bottom" {
  let b = cut_by(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(50.0, 33.0, 26.0)).brep,
    [@primitives.make_box(v3(11.0, 18.0, 6.0), v3(6.0, 14.0, 32.0)).brep],
  )
  let made = shell(b, FacePicks::at([v3(11.0, 25.2, 16.3)]), 3.0).body
  between_as("rn-02", made, 20160, 13554, (21, 52, 34))
}

///|
test "a pocket opened at its floor" {
  let b = cut_by(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(33.0, 28.0, 24.0)).brep,
    [@primitives.make_box(v3(7.0, 2.0, 6.0), v3(7.0, 9.0, 30.0)).brep],
  )
  let made = shell(b, FacePicks::at([v3(10.5, 6.7, 6.0)]), 3.0).body
  between_as("rn-05", made, 12495, 8522, (21, 52, 34))
}

///|
test "two pockets and two openings" {
  let b = cut_by(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(31.0, 36.0, 26.0)).brep,
    [
      @primitives.make_box(v3(5.89, 5.52, 17.0), v3(14.0, 14.0, 13.0)).brep,
      @primitives.make_box(v3(21.39, 1.63, 6.0), v3(7.0, 11.0, 24.0)).brep,
    ],
  )
  let made = shell(
      b,
      FacePicks::at([v3(30.5, 0.0, 13.0), v3(30.6, 35.6, 0.0)]),
      3.0,
    ).body
  between_as("k011-", made, 12790.331, 8883.44, (28, 72, 48))
}

///|
test "a round hole nearer an opening than a wall" {
  let b = cut_by(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(50.0, 33.0, 27.0)).brep,
    [
      @primitives.make_cylinder(
        v3(21.98, 26.48, -2.0),
        v3(0.0, 0.0, 1.0),
        5.0,
        33.0,
      ).brep,
    ],
  )
  let made = shell(
      b,
      FacePicks::at([v3(49.5, 0.0, 13.5), v3(49.5, 33.0, 13.5)]),
      2.0,
    ).body
  between_as("k035-", made, 11018.2362023, 11615.3967603, (12, 33, 22))
}

///|
test "a pocket in a cylinder" {
  let b = cut_by(
    @primitives.make_cylinder(v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), 19.0, 16.0).brep,
    [@primitives.make_box(v3(-0.33, 1.65, 4.0), v3(10.0, 10.0, 16.0)).brep],
  )
  let made = shell(b, FacePicks::at([v3(-18.62, 0.0, 16.0)]), 2.0).body
  between_as("k021-", made, 6965.64832677, 6870.06790992, (14, 30, 20))
}

///|
test "a block round a space" {
  // shell-cavity-0.64.0.sc: a wall along the outside and one along the space
  let b = cut_by(
    @primitives.make_box(v3(-20.0, -20.0, 0.0), v3(40.0, 40.0, 20.0)).brep,
    [@primitives.make_box(v3(-15.0, -15.0, 5.0), v3(30.0, 30.0, 10.0)).brep],
  )
  let made = shell(b, FacePicks::at([]), 1.0).body
  measures("both", made, 6008.0 + 3288.0, 12024.0 + 6584.0, 1.0e-9)
  assert_eq(@boolean.material_regions(made).length(), 2)
}

///|
test "a ring bored from the side" {
  // ring-bored-shell-0.69.0.sc
  let up = v3(0.0, 0.0, 1.0)
  let b = cut_by(
    @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, 20.0, 5.0).brep,
    [
      @primitives.make_cylinder(v3(0.0, 0.0, -1.0), up, 10.0, 7.0).brep,
      @primitives.make_cylinder(v3(0.0, 0.0, 2.5), v3(0.0, 1.0, 0.0), 1.0, 30.0).brep,
    ],
  )
  let made = shell(b, FacePicks::at([v3(9.6, 11.5, 0.0)]), 0.5).body
  between_as("ring", made, 927.623349815, 3803.18308366, (10, 18, 12))
}

///|
test "a block trimmed by a ball whose cavity is a block" {
  // ball-trimmed-block-hollow-refused-0.69.0.sc
  let block = @primitives.make_box(v3(-30.0, -20.0, 0.0), v3(60.0, 40.0, 25.0)).brep
  let ball = @primitives.make_sphere(v3(0.0, 0.0, 12.5), 35.75).brep
  let b = combined(block, ball, Intersection).0
  let made = shell(b, FacePicks::at([]), 4.0).body
  between_as("trimmed", made, 31538.9761523, 15842.5429346, (16, 36, 24))
}

///|
test "walls that would meet along a line" {
  // the app: "the wall reaches half the width between two opposite faces"
  let b = cut_by(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(36.0, 37.0, 24.0)).brep,
    [@primitives.make_box(v3(13.0, 3.0, -2.0), v3(7.0, 10.0, 30.0)).brep],
  )
  let draft = Draft::of(b)
  let top = resolve_faces(draft, FacePicks::at([v3(35.0, 36.0, 24.0)]), [])
  let made = draft.hollowed_less_pockets(b, top, 1.5) catch {
    NotCovered(m) => {
      assert_eq(m, "walls that would meet along a line")
      return
    }
    e => fail("\{e}")
  }
  fail("built: \{made is Some(_)}")
}
