// New in this port, not ported: shells whose wall round a pocket or a blind hole would come out
// through the opened face. The block's volumes are those of SolidCraft's app; all are the closed
// formulas'.

///|
test "a pocket nearer to the opened face than the walls are thick" {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(100.0, 50.0, 10.0)).brep
  let tool = @primitives.make_box(v3(10.0, 10.0, 2.0), v3(12.0, 10.0, 20.0)).brep
  let (body, _) = combined(block, tool, Difference)
  for
    c in [
      (1.5, 11848.5, 16248.0),
      (2.5, 18890.0, 15932.0),
      (3.0, 22104.0, 15760.0),
    ] {
    let (t, volume, area) = c
    let made = shell(body, FacePicks::at([v3(50.0, 40.0, 0.0)]), t)
    measures("\{t}", made.body, volume, area, 1.0e-10)
    assert_eq(made.faces.length(), made.body.faces.length())
  }
}

///|
test "a blind hole nearer to the opened face than the walls are thick" {
  let up = v3(0.0, 0.0, 1.0)
  let block = @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, 20.0, 12.0).brep
  let tool = @primitives.make_cylinder(v3(0.0, 0.0, 1.5), up, 5.0, 12.0).brep
  let (body, _) = combined(block, tool, Difference)
  for
    c in [
      (1.0, 2967.2342613155597, 6060.132228774711),
      (2.0, 5615.5968682917555, 5921.90215201676),
    ] {
    let (t, volume, area) = c
    let made = shell(body, FacePicks::at([v3(15.0, 0.0, 0.0)]), t)
    measures("\{t}", made.body, volume, area, 1.0e-10)
  }
}
