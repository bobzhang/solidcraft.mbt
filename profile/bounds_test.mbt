///|
/// A similarity undone takes each point back where it came from, turned or not.
test "a similarity undone gives each point back" {
  for pair in [(0.5, 0.0), (2.0, 1.0), (1.0e-3, -2.5)] {
    let (scale, angle) = pair
    let map = @profile.Similarity2::new(scale, angle, v(185.0, -143.5)).unwrap()
    for p in [v(0.0, 0.0), v(-40.0, 10.0), v(1.0e6, -3.0)] {
      let back = map.unapply(map.apply(p))
      let size = if p.len() > 1.0 { p.len() } else { 1.0 }
      assert_true((back - p).len() <= 1.0e-9 * size, msg="\{scale} \{angle}")
    }
  }
}

///|
/// Whether the box of `seg` is `want` (its least x and y, then its greatest)
/// within `by`.
fn boxed(
  seg : @values.Seg2,
  want : (Double, Double, Double, Double),
  by : Double,
) -> Bool {
  let b = seg.bounds()
  close(b.min.x, want.0, by) &&
  close(b.min.y, want.1, by) &&
  close(b.max.x, want.2, by) &&
  close(b.max.y, want.3, by)
}

///|
/// A line's box is its ends'; an arc's takes each quarter point it passes,
/// whichever way it runs and wherever its angles start; a curve's follows it, not
/// its control points.
test "a piece's bounds are the box round it" {
  let near = (seg, want) => assert_true(boxed(seg, want, 1.0e-3))
  let bow = (start, sweep) => arc(v(10.0, 20.0), 5.0, start, sweep)
  let (sin, cos) = (@det.sin, @det.cos)
  near(line(v(3.0, 1.0), v(-1.0, 2.0)), (-1.0, 1.0, 3.0, 2.0))
  near(bow(0.0, FRAC_PI_2), (10.0, 20.0, 15.0, 25.0))
  near(bow(FRAC_PI_2, PI), (5.0, 15.0, 10.0, 25.0))
  near(bow(0.0, -FRAC_PI_2), (10.0, 15.0, 15.0, 20.0))
  near(bow(0.0, TAU), (5.0, 15.0, 15.0, 25.0))
  near(bow(0.0, -TAU), (5.0, 15.0, 15.0, 25.0))
  near(
    bow(TAU + 0.1, 0.2),
    (
      10.0 + 5.0 * cos(0.3),
      20.0 + 5.0 * sin(0.1),
      10.0 + 5.0 * cos(0.1),
      20.0 + 5.0 * sin(0.3),
    ),
  )
  near(
    bow(3.0, 1.0),
    (5.0, 20.0 + 5.0 * sin(4.0), 10.0 + 5.0 * cos(4.0), 20.0 + 5.0 * sin(3.0)),
  )
  near(
    cubic(v(0.0, 0.0), v(0.0, 10.0), v(10.0, 10.0), v(10.0, 0.0)),
    (0.0, 0.0, 10.0, 7.5),
  )
}

///|
/// A curve's box is where it turns, to round-off, not its polyline's, which falls
/// short by up to the chord error. The cubic (2,5), (14,5), (14,15), (2,15) turns
/// at x = 11 for t = 1/2; a polyline within a thousandth reads about 10.99924. The
/// conic of weight 1/2 from (1/2, -√3/2) by (2, 0) to (1/2, √3/2) is the unit
/// circle's third, its x turning at 1 when t = 1/2 (its derivative's numerator
/// linear there). The quartic of x controls 0, 4, 8, 4, 0 is x = 16 s (1 + s) for
/// s = t (1 - t), 5 at t = 1/2; y = 4t. Its box is never smaller and larger by at
/// most a billionth of its largest coordinate (8), and round-off.
test "a curve's bounds are where it turns" {
  assert_true(
    boxed(
      cubic(v(2.0, 5.0), v(14.0, 5.0), v(14.0, 15.0), v(2.0, 15.0)),
      (2.0, 5.0, 11.0, 15.0),
      1.0e-12,
    ),
  )
  let h = @det.sqrt(3.0) / 2.0
  assert_true(
    boxed(
      Conic(a=v(0.5, -h), apex=v(2.0, 0.0), b=v(0.5, h), w=0.5),
      (0.5, -h, 1.0, h),
      1.0e-12,
    ),
  )
  let quartic = @profile.bezier([
    v(0.0, 0.0),
    v(4.0, 1.0),
    v(8.0, 2.0),
    v(4.0, 3.0),
    v(0.0, 4.0),
  ]).unwrap()
  assert_true(quartic is Bezier([_, _, _, _, _]))
  let b = quartic.bounds()
  for pair in [(b.min.x, 0.0), (b.min.y, 0.0), (5.0, b.max.x), (4.0, b.max.y)] {
    let (low, high) = pair
    assert_true(low <= high && high - low <= 1.0e-8)
  }
}

///|
/// A region's box is its pieces' boxes together, so it follows a curve, not its
/// controls. The cubic (2,5), (14,5), (14,15), (2,15) reaches x = 2/8 + 3·14/8 +
/// 3·14/8 + 2/8 = 11 at t = 1/2, its farthest; its controls reach 14. Closed by a
/// line, the region is 9 wide (2..11) and 10 high (5..15); with no pieces, the box
/// is empty.
test "a region's bounds follow its curves" {
  let region = solid({
    segs: [
      cubic(v(2.0, 5.0), v(14.0, 5.0), v(14.0, 15.0), v(2.0, 15.0)),
      line(v(2.0, 15.0), v(2.0, 5.0)),
    ],
  })
  let b = region.bounds()
  assert_true(close(b.min.x, 2.0, 1.0e-3) && close(b.min.y, 5.0, 1.0e-3))
  assert_true(close(b.max.x, 11.0, 1.0e-3) && close(b.max.y, 15.0, 1.0e-3))
  assert_true(close(b.size().x, 9.0, 2.0e-3))
  assert_true(solid({ segs: [], }).bounds().is_empty())
}
