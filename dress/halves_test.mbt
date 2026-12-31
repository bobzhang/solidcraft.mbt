// New in this port, not ported: blends that end where four blocks of three levels meet. Counts,
// volumes and areas are the ones the SolidCraft app gives for the same designs (packs 451100,
// 451200 and 454900).

///|
/// Four blocks around the line x = `l`, y = `w`: `high` at the origin, `low` across from it.
fn four_blocks(
  l : Double,
  w : Double,
  high : Double,
  mid : Double,
  low : Double,
) -> @brep.Brep raise {
  let block = (x : Double, y : Double, h : Double) => {
    @primitives.make_box(point(x, y, 0.0), point(l, w, h)).brep
  }
  let mut b = block(0.0, 0.0, high)
  for c in [block(0.0, w, mid), block(l, 0.0, mid), block(l, w, low)] {
    b = @boolean.boolean(b, c, Union).body.unwrap()
  }
  b
}

///|
fn at_points(points : Array[@values.Vec3]) -> @dress.EdgePicks {
  @dress.EdgePicks::at(points)
}

///|
fn as_the_app(
  made : @dress.Dressed,
  volume : Double,
  area : Double,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  let (v, a) = @dress.measure(made.body)
  guard ((v - volume) / volume).abs() < 1.0e-9 &&
    ((a - area) / area).abs() < 1.0e-8 else {
    fail("volume \{v}, area \{a}")
  }
  let shown = @counts.merged(made.body)
  let found = (shown.faces, shown.edges, shown.vertices)
  assert_eq(found, counts)
  assert_eq(made.faces.length(), made.body.faces.length())
}

///|
test "chamfers that end where blocks of three levels meet" {
  let made = @dress.chamfer(
    four_blocks(17.0, 12.5, 21.0, 14.7, 8.4),
    at_points([
      point(8.5, 12.5, 14.7),
      point(0.0, 12.5, 17.85),
      point(17.0, 6.25, 21.0),
    ]),
    2.5,
  )
  as_the_app(made, 12489.375, 3753.872113832392, (16, 40, 26))
  let made = @dress.chamfer(
    four_blocks(20.5, 19.0, 23.0, 16.1, 9.2),
    at_points([
      point(20.5, 9.5, 16.1),
      point(20.5, 0.0, 19.55),
      point(30.75, 0.0, 16.1),
    ]),
    0.5,
  )
  as_the_app(made, 25082.635416666664, 6191.523142994704, (15, 39, 26))
}

///|
test "rounds that end where blocks of three levels meet" {
  let made = @dress.fillet(
    four_blocks(16.5, 14.5, 18.0, 12.6, 7.2),
    at_points([point(16.5, 21.75, 12.6), point(8.25, 29.0, 12.6)]),
    0.5,
  )
  as_the_app(made, 12056.548819558806, 3804.511942930223, (14, 35, 23))
  // of two levels: the body is parted between them
  let made = @dress.fillet(
    four_blocks(16.0, 13.0, 24.0, 16.8, 9.6),
    at_points([
      point(16.0, 19.5, 9.6),
      point(24.0, 26.0, 9.6),
      point(8.0, 13.0, 16.8),
    ]),
    1.5,
  )
  as_the_app(made, 13983.882912982084, 4002.2577859610883, (16, 40, 26))
}

///|
test "two chamfers that end at one corner of three levels are refused" {
  // (the original: "the chamfer meets a corner of this kind, which SMLib's blends do not handle")
  let refused = try
    @dress.chamfer(
      four_blocks(21.0, 15.0, 26.0, 16.0, 8.0),
      at_points([point(21.0, 15.0, 12.0), point(31.5, 15.0, 16.0)]),
      0.8,
    )
  catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
}
