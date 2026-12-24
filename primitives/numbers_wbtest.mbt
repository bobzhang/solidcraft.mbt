// The numbers in the messages, as Rust's `{}` and the kernel's `trimmed_mm` write them.

///|
test "numbers as Rust writes them" {
  assert_eq(shown(10), "10")
  assert_eq(shown(-0.0), "-0")
  assert_eq(shown(1.0e-7), "0.0000001")
  assert_eq(shown(-1.5e22), "-15000000000000000000000")
  assert_eq(shown(@double.neg_infinity), "-inf")
}

///|
test "lengths with six decimals at most" {
  assert_eq(trimmed(3), "3")
  assert_eq(trimmed(0.0002), "0.0002")
  assert_eq(trimmed(-2.9999996), "-3")
  assert_eq(trimmed(-2.9991234567), "-2.999123")
  // halfway in binary: to the even digit
  assert_eq(trimmed(0.0000152587890625), "0.000015")
  assert_eq(trimmed(1.0 + 1.0 / 128.0), "1.007812")
  assert_eq(trimmed(1.0 + 3.0 / 128.0), "1.023438")
  assert_eq(trimmed(1.0e20), "100000000000000000000")
}
