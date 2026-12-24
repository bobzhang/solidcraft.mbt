///|
test "a file kept in a design's package, by its name" {
  let name = "blobs/\{"0f".repeat(32)}.step"
  let document = @utf8.encode(by_hand)
  let design = @design.Design::open(
    package_of([
      ("container.json", marker),
      ("document.json", document),
      (name, b"ISO-10303-21;"),
    ]),
  )
  assert_eq(design.blob(name), Some(b"ISO-10303-21;"))
  for
    other in [
      "blobs/\{"0e".repeat(32)}.step",
      "document.json",
      "blobs/../document.json",
      "blobs/\{"0F".repeat(32)}.step",
      "",
    ] {
    assert_eq(design.blob(other), None)
  }
  // More than was asked for.
  let refused = try {
    design.blob(name, limit=5) |> ignore
    false
  } catch {
    Invalid(_) => true
  } noraise {
    r => r
  }
  assert_true(refused)
  assert_eq(@design.Design::open(document).blob(name), None)
}
