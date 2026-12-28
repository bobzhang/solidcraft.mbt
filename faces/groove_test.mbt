// Delete Face on a groove or a collar all round a wall, which leaves two pieces of one surface.
// The first case is the original's
// (deleting_ring_groove_faces_restores_the_shaft_and_tracks_both_supports in
// crates/kernel-solidcore/src/delete_face.rs), the rest closed forms.

///|
test "deleting ring groove faces restores the shaft and tracks both supports" {
  let up = (0.0, 0.0, 1.0)
  let shaft = join(
    join(
      rod((0.0, 0.0, 0.0), up, 4.0, 20.0),
      rod((0.0, 0.0, 0.0), up, 5.0, 8.0),
    ),
    rod((0.0, 0.0, 12.0), up, 5.0, 8.0),
  )
  let r = deleted(shaft, [(0.0, 4.5, 8.0), (0.0, 4.0, 10.0), (0.0, 4.5, 12.0)])
  check(r, 500.0 * PI, area=250.0 * PI, counts=(3, 3, 2))
  let wall = r.faces[pick(r.body, 0.0, 5.0, 10.0)]
  assert_true(wall.contains(pick(shaft, 0.0, 5.0, 4.0)))
  assert_true(wall.contains(pick(shaft, 0.0, 5.0, 16.0)))
  assert_eq(r.added, [])
}

///|
test "a collar, a bore's groove and one of two grooves deleted" {
  let up = (0.0, 0.0, 1.0)
  let collar = join(
    rod((0.0, 0.0, 0.0), up, 5.0, 20.0),
    rod((0.0, 0.0, 6.0), up, 8.0, 3.0),
  )
  check(
    deleted(collar, [(6.0, 0.0, 6.0), (8.0, 0.0, 7.0), (6.0, 0.0, 9.0)]),
    500.0 * PI,
    counts=(3, 3, 2),
  )
  let bore = cut(
    cut(brick(), rod((20.0, 15.0, -1.0), up, 5.0, 22.0)),
    rod((20.0, 15.0, 6.0), up, 7.0, 3.0),
  )
  check(
    deleted(bore, [(26.0, 15.0, 6.0), (27.0, 15.0, 7.0), (26.0, 15.0, 9.0)]),
    24000.0 - 500.0 * PI,
    faces=7,
  )
  let ring = (z : Double) => {
    cut(
      rod((0.0, 0.0, z), up, 9.0, 2.0),
      rod((0.0, 0.0, z - 1.0), up, 4.0, 4.0),
    )
  }
  let two = cut(cut(rod((0.0, 0.0, 0.0), up, 5.0, 20.0), ring(5.0)), ring(12.0))
  check(
    deleted(two, [(4.5, 0.0, 5.0), (4.0, 0.0, 6.0), (4.5, 0.0, 7.0)]),
    500.0 * PI - 18.0 * PI,
    faces=7,
  )
  // both at once: refused there, though each closes alone
  assert_true(
    not_deleted(two, [
      (4.5, 0.0, 5.0),
      (4.0, 0.0, 6.0),
      (4.5, 0.0, 7.0),
      (4.5, 0.0, 12.0),
      (4.0, 0.0, 13.0),
      (4.5, 0.0, 14.0),
    ]).contains("healing this selection requires planar neighbours"),
  )
}

///|
test "one side of a V groove in part of a turn takes the other along" {
  let point = (r : Double, z : Double) => @values.Vec2::{ x: r, y: z, }
  let front : @values.Plane = { origin: ground.origin, x: ground.x, y: up, }
  let part = @primitives.revolve_region(
      front,
      {
        outer: @values.Loop2::polygon([
          point(0.0, 0.0),
          point(9.0, 0.0),
          point(9.0, 5.0),
          point(7.0, 6.0),
          point(9.0, 8.0),
          point(9.0, 20.0),
          point(0.0, 20.0),
        ]),
        holes: [],
      },
      point(0.0, 0.0),
      point(0.0, 1.0),
      PI / 2.0,
    ).brep
  let whole = 81.0 * PI * 20.0 / 4.0
  let mid = 0.5.sqrt()
  for p in [(8.0, 5.5), (8.0, 7.0)] {
    let (r, z) = p
    check(
      deleted(part, [(r * mid, -r * mid, z)]),
      whole,
      area=81.0 * PI / 2.0 + 90.0 * PI + 360.0,
      counts=(5, 9, 6),
    )
  }
}
