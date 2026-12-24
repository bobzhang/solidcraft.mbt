// The tests of `solidcore-tess/src/mesher/cutgrid.rs`.

///|
let unit : @values.Vec2 = { x: 1.0, y: 1.0, }

///|
fn even_lines(a : Double, b : Double, n : Int32) -> Array[Double] {
  Array::makei(n + 1, k => a + (b - a) * k.to_double() / n.to_double())
}

///|
test "a_disc_is_cells_and_a_band" {
  let b = circle_points((0.0, 0.0), 1.0, 64, true)
  let g = even_lines(-1.0, 1.0, 10)
  guard! cut_grid(b, [(0, 64)], g, g, [], unit) is Some(out)
  check_cover(b, [(0, 64)], round_area(64), out)
  // Most of the disc is grid cells (two triangles each).
  assert_true(out.1.length() > 100)
}

///|
test "a_square_with_a_hole" {
  let b = points([(0.0, 0.0), (4.0, 0.0), (4.0, 4.0), (0.0, 4.0)]) +
    circle_points((2.0, 2.0), 1.0, 32, false)
  let g = even_lines(0.0, 4.0, 16)
  guard! cut_grid(b, [(0, 4), (4, 36)], g, g, [], unit) is Some(out)
  check_cover(b, [(0, 4), (4, 36)], 16.0 - round_area(32), out)
}

///|
/// A three-cornered patch (as a vertex blend in its parameters), u twice as long as v.
test "a_curved_triangle_in_a_stretched_metric" {
  let b = Array::makei(9, k => v2(k.to_double() / 8.0, 0.0))
  for k in 1..<8 {
    let a = FRAC_PI_2 * k.to_double() / 8.0
    b.push(v2(@det.cos(a), @det.sin(a)))
  }
  for k in 1..<8 {
    b.push(v2(0.0, (8 - k).to_double() / 8.0))
  }
  let loops = [(0, b.length())]
  guard! cut_grid(
      b,
      loops,
      even_lines(0.0, 1.0, 12),
      even_lines(0.0, 1.0, 6),
      [],
      v2(2.0, 1.0),
    )
    is Some(out)
  check_cover(b, loops, polygon_area(b), out)
}

///|
/// The hole's motorcycle traces (lines through its four extremes) become T-mesh lines that
/// stop where the traces stop; the mesh stays exact on the boundary and covers the region.
test "a_square_with_a_hole_and_its_traces" {
  let b = points([(0.0, 0.0), (4.0, 0.0), (4.0, 4.0), (0.0, 4.0)]) +
    circle_points((1.7, 2.3), 1.0, 32, false)
  let loops = [(0, 4), (4, 36)]
  let t = traces(b, loops, unit, 0.0)
  assert_eq(t.length(), 4)
  let g = even_lines(0.0, 4.0, 16)
  guard! cut_grid(b, loops, g, g, t, unit) is Some(out)
  check_cover(b, loops, 16.0 - round_area(32), out)
  // The traces run through the hole's extremes: along v = 2.3 from its u-extremes and
  // along u = 1.7 from its v-extremes; their lines are in the grid.
  assert_true(out.0.iter().any(p => (p.x - 1.7).abs() < 1.0e-9))
  assert_true(out.0.iter().any(p => (p.y - 2.3).abs() < 1.0e-9))
}

///|
test "nothing_kept_is_refused" {
  let b = circle_points((0.0, 0.0), 0.1, 16, true)
  let g = even_lines(-1.0, 1.0, 1)
  assert_true(cut_grid(b, [(0, 16)], g, g, [], unit) is None)
}

///|
test "segments_meet_boxes" {
  let meets = (a, b) => segment_meets_box(a, b, v2(0.0, 0.0), v2(1.0, 1.0))
  assert_true(meets(v2(-1.0, 0.5), v2(2.0, 0.5)))
  assert_false(meets(v2(-1.0, 2.0), v2(2.0, 2.0)))
  assert_true(meets(v2(0.5, 0.5), v2(0.6, 0.6)))
  assert_false(meets(v2(2.0, 0.0), v2(3.0, 1.0)))
}
