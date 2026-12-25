// Rounded seams against the original's own tests (crates/engine/src/cmd/surface.rs, "Surface
// Fillet") and what the released app reports for the same sheets.

///|
let flat_xz : @values.Plane = {
  origin: { x: 0.0, y: 0.0, z: 0.0, },
  x: { x: 1.0, y: 0.0, z: 0.0, },
  y: { x: 0.0, y: 0.0, z: 1.0, },
}

///|
let flat_yz : @values.Plane = {
  origin: { x: 0.0, y: 0.0, z: 0.0, },
  x: { x: 0.0, y: 1.0, z: 0.0, },
  y: { x: 0.0, y: 0.0, z: 1.0, },
}

///|
let half_pi : Double = @values.TAU / 4.0

///|
fn flat(
  plane : @values.Plane,
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> @brep.Brep raise {
  @surfaces.patch(plane, rect(x0, y0, x1, y1)).body
}

///|
/// Whether the round's faces come from the seam's edges.
fn rounds(m : @surfaces.Made) -> Int32 {
  m.faces.filter(h => h.origins.iter().any(o => o is Edge(..))).length()
}

///|
fn unrounded(run : () -> @surfaces.SeamRound raise) -> String {
  try run() catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
}

///|
/// `surface_fillet_rounds_the_seam_of_two_crossing_sheets`.
test "two crossing sheets rounded" {
  let a = flat(@values.plane_xy, -10.0, -10.0, 10.0, 10.0)
  let b = flat(flat_xz, -10.0, -10.0, 10.0, 10.0)
  let r = @surfaces.round_seam(
    a,
    b,
    p3(0.0, 5.0, 0.0),
    p3(0.0, 0.0, 5.0),
    2.0,
    false,
  )
  let (volume, area, seen, _) = tuple(r.both)
  assert_true(volume is None)
  assert_true(near(area, 320.0 + half_pi * 40.0))
  assert_eq(seen, [3, 6, 4])
  assert_eq(rounds(r.both), 1)
  assert_true(near(tuple(r.first).1, 160.0 + half_pi * 40.0))
  assert_true(near(tuple(r.round).1, half_pi * 40.0))
  // a pick between the seam and the round, a round that takes a whole face
  let on = (pick, radius) => {
    unrounded(() => {
      @surfaces.round_seam(a, b, pick, p3(0.0, 0.0, 9.0), radius, false)
    })
  }
  assert_true(on(p3(0.0, 1.0, 0.0), 2.0).contains("farther from the seam"))
  for radius in [10.0, 12.0, 1.0e9, 0.0, -1.0, @double.not_a_number] {
    assert_true(on(p3(0.0, 9.5, 0.0), radius) != "made")
  }
}

///|
/// Sheets that lean: the round takes r / tan(a / 2) of each, and turns by 180 degrees less a.
test "a round between leaning sheets" {
  for degrees in [30, 60, 120, 150] {
    let turn = degrees.to_double() / 360.0 * @values.TAU
    let (cos, sin) = (@det.cos(turn), @det.sin(turn))
    let leaning : @values.Plane = {
      origin: p3(0.0, 0.0, 0.0),
      x: p3(1.0, 0.0, 0.0),
      y: p3(0.0, cos, sin),
    }
    let r = @surfaces.round_seam(
      flat(@values.plane_xy, -10.0, -30.0, 10.0, 30.0),
      flat(leaning, -10.0, -30.0, 10.0, 30.0),
      p3(0.0, 20.0, 0.0),
      p3(0.0, 20.0 * cos, 20.0 * sin),
      2.0,
      false,
    )
    let back = 2.0 * (1.0 + cos) / sin
    let want = 2.0 * 20.0 * (30.0 - back) +
      20.0 * 2.0 * (@values.TAU / 2.0 - turn)
    let (_, area, seen, _) = tuple(r.both)
    assert_true(near(area, want))
    assert_eq(seen, [3, 6, 4])
  }
}

///|
/// `surface_fillet_rounds_a_wall_ending_inside_a_larger_floor`.
test "a wall on a larger floor" {
  let wall = flat(flat_xz, 0.0, 0.0, 20.0, 10.0)
  let floor = flat(@values.plane_xy, -5.0, -5.0, 30.0, 30.0)
  let r = @surfaces.round_seam(
    wall,
    floor,
    p3(10.0, 0.0, 5.0),
    p3(10.0, 10.0, 0.0),
    2.0,
    false,
  )
  assert_true(near(tuple(r.both).1, 160.0 + 1010.0 + 20.0 * 2.0 * half_pi))
  assert_eq(@counts.merged(r.both.body).faces, 3)
  assert_true(near(tuple(r.round).1, 20.0 * 2.0 * half_pi))
}

///|
/// The second surface in two level pieces, both cut back: as one piece.
test "a seam along two level faces of the second surface" {
  let two = @surfaces.stitch(
      [
        flat(@values.plane_xy, -10.0, -10.0, 0.0, 10.0),
        flat(@values.plane_xy, 0.0, -10.0, 10.0, 10.0),
      ],
      0.0,
    ).body
  let wall = flat(flat_xz, -10.0, -10.0, 10.0, 10.0)
  let up = p3(5.0, 0.0, 5.0)
  let on = p3(5.0, 5.0, 0.0)
  let r = @surfaces.round_seam(wall, two, up, on, 2.0, false)
  let (_, area, seen, _) = tuple(r.both)
  assert_true(near(area, 320.0 + half_pi * 40.0))
  assert_eq(seen, [3, 6, 4])
  assert_true(near(tuple(r.first).1, 160.0 + half_pi * 40.0))
  // across the first surface's faces it is refused, not built
  assert_true(
    unrounded(() => @surfaces.round_seam(two, wall, on, up, 2.0, false)).contains(
      "several faces",
    ),
  )
}

///|
/// The designs surface-fillet-narrow-sheet-on-a-box and -across-a-split-top, with the face
/// whole: the sheet and the round, the box left alone.
test "a sheet rounded onto a solid's face" {
  let box_ = @extrude.extrude_region(
      { ..@values.plane_xy, origin: p3(0.0, 0.0, -10.0), },
      rect(-10.0, 0.0, 10.0, 10.0),
      0.0,
      10.0,
    ).brep
  for x in [0.0, 5.0] {
    let sheet = flat(flat_yz, x, -5.0, 10.0, 10.0)
    let r = @surfaces.round_seam_on_solid(
      sheet,
      box_,
      p3(0.0, 8.0, 6.0),
      p3(5.0, 7.0, 0.0),
      2.0,
      false,
    )
    let long = 10.0 - x
    let (_, area, seen, raw) = tuple(r.first)
    assert_true(near(area, long * 8.0 + long * 2.0 * half_pi))
    assert_eq(seen, [2, 3, 2])
    assert_eq(raw, [2, 7, 6])
  }
}

///|
/// A pick counts for the face it is nearest to, though it lies past the sheet's edge, but not for
/// the round; one as near the round as its own face is taken for the round's. (What SolidCraft's app
/// makes of the designs f420011, f420025 and f420021 of this port's random packs.)
test "picks off their sheets" {
  let floor = flat(@values.plane_xy, -9.0, -6.0, 7.5, 16.0)
  let wall = flat(flat_xz, -6.5, -5.0, 6.5, 10.5)
  let r = @surfaces.round_seam(
    wall,
    floor,
    p3(1.0, 0.0, -7.5),
    p3(1.0, -5.0, 0.0),
    3.0,
    false,
  )
  assert_true(near(tuple(r.round).1, 61.26105674500097))
  let floor = flat(@values.plane_xy, -10.0, -10.0, 10.0, 10.0)
  let wall = flat(flat_xz, -10.0, -10.0, 10.0, 10.0)
  assert_true(
    unrounded(() => {
      @surfaces.round_seam(
        floor,
        wall,
        p3(2.0, 6.0, 0.0),
        p3(-2.0, 0.0, 7.5),
        6.0,
        false,
      )
    }).contains("farther from the seam"),
  )
}
