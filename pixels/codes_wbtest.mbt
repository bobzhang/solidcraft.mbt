///|
test "a light's code is the one its power gives" {
  for i in 0..<20001 {
    let v = i.to_double() / 20000.0
    assert_eq(code_of(v), encoded(v))
  }
  for start in codes8.starts {
    for
      v in [
        start,
        start * (1.0 - 1.0e-15),
        start * (1.0 + 1.0e-8),
        start * (1.0 - 1.0e-8),
      ] {
      assert_eq(code_of(v), encoded(v))
    }
  }
  for
    v in [0.0, -1.0, 1.0, 1.0e-300, 7.0, @double.infinity, @double.not_a_number] {
    assert_eq(code_of(v), encoded(v))
  }
}
