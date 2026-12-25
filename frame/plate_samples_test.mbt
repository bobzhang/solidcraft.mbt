// The test of `solidcore/crates/cad-geom/src/plate_samples.rs`.

///|
/// A round hole and a slot on a 100 x 100 plate with 10 mm chamfers: each hole's centre, rim and slot
/// sides, then the 6 x 6 grid less its chamfered corners, and four lines each way.
test "a plate asks its holes then its grid" {
  let plate = (corner : Double, slot : Double) => {
    (
      {
        x0: 0.0,
        x1: 100.0,
        y0: 0.0,
        y1: 100.0,
        t: 10.0,
        hole: 10.0,
        slot,
        limit: 0.0,
        corner,
        top: 0.0,
        bottom: 0.0,
        hole_top: 0.0,
        hole_bottom: 0.0,
      } : @frame.PlateNums)
  }
  let round : @frame.HoleAt = { x: 20.0, y: 20.0, vertical: false, }
  let slot : @frame.HoleAt = { x: 50.0, y: 50.0, vertical: true, }
  let s = @frame.plate_samples(plate(10.0, 0.0), [round, slot], 4096)
  assert_eq(s.holes, [(0, 17), (17, 34)])
  assert_eq(s.points[0], @values.vec2(20.0, 20.0))
  assert_eq(s.points[1], @values.vec2(20.0 + (5.0 - 0.05), 20.0))
  assert_eq(s.plate, (34, 34 + 36 - 4))
  assert_eq(s.outline.length(), 8)
  assert_eq(s.lines.length(), 8)
  assert_eq(s.lines[0], (@values.vec2(0.0, 12.5), @values.vec2(100.0, 12.5)))
  let sides = @frame.plate_samples(plate(0.0, 20.0), [slot], 4096)
  // 20 mm of slot at 5 mm: 3 points between its ends, each side.
  assert_eq(sides.holes, [(0, 1 + 16 + 6)])
  assert_eq(sides.points[17], @values.vec2(50.0 + (5.0 - 0.05), 45.0))
}
