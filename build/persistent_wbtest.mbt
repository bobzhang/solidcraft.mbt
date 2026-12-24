// The name tests of `crates/doc/src/persistent_name/tests.rs` that read and write.

///|
fn face_back(s : String) -> String raise Unread {
  ReadFace::parse(s, 0).write()
}

///|
test "names of today write back as they are" {
  for
    s in [
      "F2:top", "F4:side#1", "F2:side:l4", "F2:side:s1.l4", "F3:+x", "F3:-z", "F2:face:7",
      "F9:cap:high:0", "F12:boss:side:3", "Body1:face:3", "Plate:rim.end", "F2:side:s01.l4",
      "F2:top#[F2:side:l2,F4:side:l2]", "F2:top#[F4:side:l2]#1", "F2:top#2", "F2:side:l1@F7.2",
      "F2:side:l1@F7.2#[F8:x]", "F5:blend(F2:side:l2|F2:top#[F2:side:l2,F4:side:l2])",
      "F4:blend(F3:+x|F3:+z)#[F3:-y,F5:-y]", "F4:blend(F3:+x|F3:+z)@F6.1#[F7:a]",
      "F3:inner(F2:top#[F2:side:l2])", "F4:relief(F2:side:l1|F2:side:l2)#[F2:bottom,F2:top]#1",
      "F3:inner(F2:top)#[F2:side:l2,F6:x]", "F1:blend(F10:start)",
    ] {
    assert_eq(face_back(s), s)
  }
  for
    s in [
      "F2:side:l1|F2:side:l2", "F2:side:l1|F2:top~1", "F6:blend(F4:blend(a|b)|c)|d",
      "F2:x|F5:blend(a|b)~1", "F5:blend(3)|F2:top", "x|y|z", "F2:top",
    ] {
    assert_eq(ReadEdge::parse(s, 0).write(), s)
  }
}

///|
test "names of the older form are read as they were" {
  assert_eq(
    face_written_now("F3:blend:F1:+x|F1:+z#[F1:+x,F2:+x]"),
    "F3:blend(F1:+x|F1:+z#[F1:+x,F2:+x])",
  )
  assert_eq(
    face_written_now("F2:blend:F1:+x|F1:+z#[F1:+y,F3:+y]"),
    "F2:blend(F1:+x|F1:+z)#[F1:+y,F3:+y]",
  )
  // The third face is the outer edge's.
  assert_eq(edge_written_now("F5:blend:a|b|c"), "F5:blend(a|b)|c")
  assert_eq(
    edge_written_now("F6:inner:F2:side:l5@F5.1|F6:inner:F2:side:l6@F5.1"),
    "F6:inner(F2:side:l5@F5.1)|F6:inner(F2:side:l6@F5.1)",
  )
  assert_eq(face_written_now("F3:inner:F2:side@F5.1"), "F3:inner(F2:side)@F5.1")
  assert_eq(face_written_now("F5:blend:3"), "F5:blend(3)")
}

///|
test "hostile names are left as they are" {
  let nested = "F1:inner(".repeat(64) + "x" + ")".repeat(64)
  for
    s in [
      "",
      "|",
      "||",
      "#[",
      "#[]",
      "x#[",
      "x#[]",
      "x#[y",
      "x#[y,",
      "]",
      "x]",
      "F1:blend:",
      "F1:blend:x|",
      "F1:blend(",
      "F1:blend()",
      "F1:inner(",
      "F1:blend(a|b",
      "F1:relief(",
      "F1:relief()",
      "F1:relief(a|b",
      "F1:relief(a|b)x",
      "F2:top#[F3:x",
      "F4:relief(F2:side:l1|)",
      nested,
      "x" + "#[x".repeat(64) + "]".repeat(64),
    ] {
    let read = Some(face_back(s)) catch { _ => None }
    assert_true(read is None, msg=s)
    ignore(edge_written_now(s + ":blend:"))
    ignore(face_written_now("F1:inner:" + s))
  }
  for
    s in [
      "@F", "x@F1.", "x~", "x|y~", "x|y~01", "x#0x", "F01:top", "x#99999999999",
      "F99999999999999999999999:top",
    ] {
    ignore(edge_written_now(s + ":inner:" + s))
  }
}
