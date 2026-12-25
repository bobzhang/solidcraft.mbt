///|
test "names that tell faces apart by a number" {
  for
    name in [
      "F4:face:7", "F2:side#3", "F5:groove:side:0", "F4:blend(F3:face:0~2)", "F7:link:3e#2",
    ] {
    assert_true(is_numbered(name))
  }
  for
    name in [
      "F1:+z", "F12:side:c1", "F3:blend(F1:+z|F2:side)#[F1:+z]", "F7:link:3e09",
      "F2:wall:c2:end",
    ] {
    assert_true(!is_numbered(name))
  }
}
