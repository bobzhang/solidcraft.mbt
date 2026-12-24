///|
/// A reproducible stream of doubles in `[1, 2)` times `2^(0..<span)`.
fn stream(
  count : Int32,
  span : Int32,
  f : (Double) -> Unit raise,
) -> Unit raise {
  let mut s = 0x9E3779B97F4A7C15UL
  for i in 0..<count {
    s = s ^ (s << 13)
    s = s ^ (s >> 7)
    s = s ^ (s << 17)
    let m = (s >> 12) | (1023UL << 52)
    f(m.reinterpret_as_double() * power_of_two(i % span))
  }
}

///|
/// The correct rounding by definition: `m` between the cubes of the two
/// points halfway to the neighbours.
fn cbrt_is_nearest(m : Double, r : Double) -> Bool {
  let big = (x : Double) => {
    @bigint.BigInt::from_uint64((x * 0x1.0p53).to_uint64())
  }
  let one = @bigint.BigInt::from_int(1)
  let low = big(r) - one
  let high = big(r) + one
  let cube = big(m) << 106
  low * low * low < cube && cube < high * high * high
}

///|
test "cbrt is correctly rounded" {
  stream(5000, 3, m => {
    let r = cbrt_unit(m)
    if !cbrt_is_nearest(m, r) {
      fail("cbrt(\{m}) = \{r}")
    }
  })
}

///|
/// The exact comparison is almost never reached from `cbrt`: call it with
/// each side of the root, and with the wrong neighbours.
test "cbrt's exact comparison finds the nearest" {
  stream(5000, 3, m => {
    let r = cbrt_unit(m)
    assert_eq(cbrt_break_tie(m, r, true), r)
    if r > 1.0 {
      assert_eq(cbrt_break_tie(m, r, false), r)
      assert_eq(cbrt_break_tie(m, r - 0x1.0p-52, true), r)
    }
    assert_eq(cbrt_break_tie(m, r + 0x1.0p-52, false), r)
  })
}

///|
/// `div2` takes its residual by two exact subtractions where the original
/// calls `fma`.
test "div2's residual is fma's" {
  let mut n = 1.0
  stream(20000, 40, x => {
    let d = 1.0 + 2.0 / x
    let q = n / d * power_of_two(-(x.to_uint64() % 60UL).to_int())
    for pair in [(q, d), (n, d), (d - 1.0, d)] {
      let (nh, dh) = pair
      let h = nh / dh
      let (p, e) = two_prod(h, dh)
      assert_eq(
        (nh - p - e).reinterpret_as_uint64(),
        fma(-h, dh, nh).reinterpret_as_uint64(),
      )
    }
    n = d
  })
}

///|
/// Each entry of `exp2_table` against the definition it was computed from,
/// as far as double arithmetic tells: `v + eps` is a double, and the entry
/// is `2^v` to within the size of `eps`.
test "exp2_table is ordered and near its powers" {
  assert_eq(exp2_table.length(), 512)
  assert_eq(exp2_table[256], 1.0)
  assert_eq(exp2_table[257], 0.0)
  for i in 0..<256 {
    let v = (i - 128).to_double() / 256.0
    let eps = exp2_table[2 * i + 1]
    assert_eq(v + eps - v, eps)
    let want = powf(2.0, v)
    assert_true((exp2_table[2 * i] - want - want * eps * LN2).abs() < 0x1.8p-52)
  }
}
