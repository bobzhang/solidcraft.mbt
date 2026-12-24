///|
/// Of the tests of `ellipse_distance.rs`. Stopped after a handful of splits the
/// search can't close its bound: it says so, and its gap covers the distance it would
/// have found.
test "a search stopped at its cap says it is approximate" {
  let v = @values.vec3
  let flat = (a, b) => {
    (
      { center: @values.vec3_zero, u: v(a, 0.0, 0.0), v: v(0.0, b, 0.0), } :
      Ellipse)
  }
  let e = flat(500.0, 100.0)
  let deg = 80.0 * (PI / 180.0)
  let nx = @det.cos(deg)
  let ny = @det.sin(deg)
  let foot = v(nx * 600.0, ny * 600.0, 0.0)
  let along = v(-ny, nx, 0.0).scale(2000.0)
  let line : EllipseTarget = Segment(foot - along, foot + along)
  let want = 600.0 - (250000.0 * nx * nx + 10000.0 * ny * ny).sqrt()
  let c = ellipse_closest_capped(e, 0.0, @values.TAU, line, 10, () => false).unwrap()
  assert_false(c.certified)
  assert_true(c.gap > ELLIPSE_TOLERANCE * 500.0)
  assert_true(c.distance >= want - 1.0e-9, msg="never below the true distance")
  assert_true(
    c.distance - c.gap <= want + 1.0e-9,
    msg="the gap reaches the true distance",
  )
  // A distance the same all round never closes within the cap: a round ellipse of
  // radius 10 against a circle of radius 20 about the same centre is 10 everywhere.
  let ring : EllipseTarget = Circle(
    center=@values.vec3_zero,
    axis=unit_z,
    radius=20.0,
  )
  let c = ellipse_closest(flat(10.0, 10.0), ring).unwrap()
  assert_false(c.certified)
  assert_true((c.distance - 10.0).abs() < 1.0e-12)
  assert_true(c.gap > 0.0 && c.gap < 1.0e-3)
}

///|
/// New: the open spans come out least bound first.
test "the open spans are a heap" {
  let open = OpenSpans([])
  let mut s = 0x9e3779b97f4a7c15UL
  for _ in 0..<500 {
    s = s ^ (s << 13)
    s = s ^ (s >> 7)
    s = s ^ (s << 17)
    open.push({ lower: (s % 97UL).to_double(), lo: 0.0, hi: 0.0, })
  }
  let mut last = 0.0
  for _ in 0..<500 {
    guard! open.peek() is Some(top)
    assert_true(top.lower >= last)
    last = top.lower
    open.pop()
  }
  assert_true(open.peek() is None)
}
