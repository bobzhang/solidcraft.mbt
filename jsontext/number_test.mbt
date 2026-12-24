///|
/// Texts of the original's: from its tests and from designs it saved.
test "numbers are written as the original writes them" {
  for
    t in [
      "0.0", "-0.0", "1.0", "-1.0", "40.0", "0.1", "1.4749999990191256", "0.00001",
      "0.000015", "0.000010517254452224734", "5e-6", "1e-6", "8.72664625997054e-6",
      "9.822363153944025e-7", "1e-12", "2.5e+20", "1.7976931348623157e+308", "5e-324",
      "2.2250738585072014e-308", "1000000000.0", "1234567.25", "1e+16", "1234567890123456.0",
      "9007199254740992.0", "0.30000000000000004", "-6.123233995736766e-17",
    ] {
    guard! @json.parse(t) is Number(x, ..)
    assert_eq(@jsontext.number(x), t)
  }
  assert_eq(@jsontext.number(1.0e15), "1000000000000000.0")
  assert_eq(@jsontext.number(9999999999999998.0), "9999999999999998.0")
  assert_eq(@jsontext.number(1.2345678901234567e16), "1.2345678901234568e+16")
  assert_eq(@jsontext.number(0.0 / 0.0), "null")
  assert_eq(@jsontext.number(1.0 / 0.0), "null")
}

///|
test "every number reads back as itself" {
  let mut bits = 0x9e3779b97f4a7c15UL
  for _ in 0..<20000 {
    bits = bits ^ (bits << 13)
    bits = bits ^ (bits >> 7)
    bits = bits ^ (bits << 17)
    let x = bits.reinterpret_as_double()
    if x.is_nan() || x.is_inf() {
      continue
    }
    // A plain size too, where numbers of a drawing are.
    for y in [x, (bits % 2000000000UL).to_double() / 1000.0 - 1.0e6] {
      guard! @json.parse(@jsontext.number(y)) is Number(z, ..)
      assert_eq(z.reinterpret_as_uint64(), y.reinterpret_as_uint64())
    }
  }
}
