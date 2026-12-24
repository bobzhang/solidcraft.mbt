///|
test "powi is the same bits on every target" {
  let cases : Array[(UInt64, Int32, UInt64)] = [
    (0x3fb9_fb71_fbc5_de9dUL, 7, 0x3e7d_c71d_726e_dab6UL),
    (0x3fb9_fb71_fbc5_de9dUL, 17, 0x3c6d_aa38_9047_851aUL),
    (0x3fba_5ea1_87a2_ecc3UL, -7, 0x415f_00dd_63c4_adb6UL),
  ]
  for c in cases {
    let (x, n, want) = c
    assert_eq(
      @numerics.powi(x.reinterpret_as_double(), n).reinterpret_as_uint64(),
      want,
    )
  }
  assert_eq(@numerics.powi(-3.0, 0), 1.0)
  assert_eq(@numerics.powi(2.0, -1023), (1UL << 51).reinterpret_as_double())
  // 2^1074 overflows, so its reciprocal is zero, as `__powidf2` gives it.
  assert_eq(@numerics.powi(2.0, -1074), 0.0)
}

///|
test "one ulp steps" {
  assert_eq(@numerics.next_up(1.0), 1.0000000000000002)
  assert_eq(@numerics.next_down(1.0), 0.9999999999999999)
  assert_eq(@numerics.next_up(0.0).reinterpret_as_uint64(), 1UL)
  assert_eq(
    @numerics.next_down(0.0).reinterpret_as_uint64(),
    0x8000_0000_0000_0001UL,
  )
  assert_true(@numerics.next_up(@double.not_a_number).is_nan())
}
