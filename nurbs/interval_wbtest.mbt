///|
/// Each operation holds its exact result (checked with a fused multiply-add, which
/// rounds once, so its sign is the exact one's), including where it rounds below
/// the normal range or to zero, and where `1 − α` loses most of α's digits; and a
/// midpoint is held even there.
test "every operation holds its exact result" {
  let holds = (x : Interval, k : Double, target : Double) => {
    @det.fma(x.lo, k, -target) <= 0.0 && @det.fma(x.hi, k, -target) >= 0.0
  }
  let point = Interval::point
  let third = point(1.0).over(point(3.0))
  assert_true(holds(third, 3.0, 1.0))
  let tiny = point(5.0e-324).times(point(0.5))
  assert_true(tiny.lo < 0.0 && tiny.hi > 0.0)
  // α = (1.5 − 2⁻⁵²)/1.5; the exact 1 − α is 2⁻⁵²/1.5.
  let ulp = @det.powi(2.0, -52)
  let rest = point(1.0).less(point(1.5 - ulp).over(point(1.5)))
  assert_true(holds(rest, 1.5, ulp))
  assert_true(point(1.0).over(point(0.0)) == interval_entire)
  let most = point(@double.max_value)
  assert_true(!most.plus(most).is_finite())
  assert_true(!point(0.0).times(point(@double.infinity)).is_finite())
  // `lo/2 + hi/2` rounds the smallest subnormal to 0, outside [η, η].
  for x in [5.0e-324, 1.5e-323] {
    assert_eq(point(x).mid(), x)
  }
}
