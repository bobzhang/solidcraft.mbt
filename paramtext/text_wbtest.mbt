///|
test "numbers are written as Rust's {} writes them" {
  for
    pair in [
      (0.0, "0"),
      (-0.0, "-0"),
      (15.0, "15"),
      (30.48, "30.48"),
      (-0.05, "-0.05"),
      (1.0e-7, "0.0000001"),
      (1.5e-10, "0.00000000015"),
      (1.0e21, "1000000000000000000000"),
      (-1.25e23, "-125000000000000000000000"),
      (123456789012345680.0, "123456789012345680"),
    ] {
    assert_eq(display_number(pair.0), pair.1)
  }
  assert_eq(display_number(1.0e300), "1" + "0".repeat(300))
  assert_eq(display_number(5.0e-324), "0." + "0".repeat(323) + "5")
}

///|
/// Rounded from the exact value, a tie to the even digit.
test "decimals are rounded as Rust's {:.*} rounds them" {
  for
    case in [
      (0.0, 0, "0"),
      (0.5, 0, "0"),
      (1.5, 0, "2"),
      (2.5, 0, "2"),
      (0.125, 2, "0.12"),
      (0.375, 2, "0.38"),
      // Below and above the tie they look like.
      (1.005, 2, "1.00"),
      (0.35, 1, "0.3"),
      (0.45, 1, "0.5"),
      (9.9996, 3, "10.000"),
      (-9.5, 0, "-10"),
      (-0.006, 2, "-0.01"),
      (-0.004, 2, "0.00"),
      (0.00000001, 8, "0.00000001"),
      (1.0e12, 8, "1000000000000.00000000"),
      (999999999999.9999, 3, "1000000000000.000"),
      (5.0e-324, 8, "0.00000000"),
    ] {
    assert_eq(fixed(case.0, case.1), case.2)
  }
}

///|
test "a quote that has no pair is found" {
  for s in ["'", "a'b", "'''", "''a'", "a'''''"] {
    assert_true(has_single(s, '\''), msg=s)
  }
  for s in ["", "a", "''", "a''''b''", "\""] {
    assert_false(has_single(s, '\''), msg=s)
  }
}
