// New in this port, not ported: the numbers are SolidCraft's own app's for the same design.

///|
test "two rounds of one ring stay two when the face beside them moves" {
  let post = (x : Double, r : Double) => {
    rod((x, 0.0, 20.0), (0.0, 0.0, 1.0), r, 10.8)
  }
  let block = block((-40.0, -40.0, 0.0), (40.0, 40.0, 20.0))
  let made = @dress.fillet(
      join(join(block, post(0.0, 9.0)), post(11.1, 3.9)),
      @dress.EdgePicks::at([at3(-9.0, 0.0, 20.0)]),
      1.1,
      tangent_chain=true,
    ).body
  let made = moved(made, [(-39.0, -39.0, 20.0)], -1.9)
  let rounds = made.body.faces.filter(f => f.surface is Blend(..))
  assert_eq(rounds.length(), 2)
  assert_true(rounds[0].surface != rounds[1].surface)
  check(made, 119600.40263317777, area=19438.073036114984, faces=11)
}

///|
/// f488008: the feet of two posts that cross, each rounded by a face of its own.
test "the rounds of two crossed posts' feet go with the face they stand on" {
  let post = (x : Double, r : Double) => {
    rod((x, 0.0, 20.0), (0.0, 0.0, 1.0), r, 9.9)
  }
  let block = block((-40.0, -40.0, 0.0), (40.0, 40.0, 20.0))
  let rounded = @dress.fillet(
      join(join(block, post(0.0, 8.0)), post(-7.4, 4.8)),
      @dress.EdgePicks::at([at3(8.0, 0.0, 20.0), at3(-12.2, 0.0, 20.0)]),
      1.4,
      tangent_chain=true,
      keep_edges=true,
    ).body
  let made = moved(rounded, [(-39.0, -39.0, 20.0)], 0.5)
  let whole = @dress.chamfer(
      made.body,
      @dress.EdgePicks::at([at3(8.0, 0.0, 29.9)]),
      0.5,
      tangent_chain=true,
    ).body
  let measured = @dress.measure(whole)
  close_to(measured.0, 133441.39898015556, "volume")
  close_to(measured.1, 19851.930895639012, "area")
}
