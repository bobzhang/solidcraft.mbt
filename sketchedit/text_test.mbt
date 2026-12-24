///|
test "words are kept with one kind of line break" {
  assert_eq(
    @sketchedit.clean_text("a\r\nb\rc\u{2028}d\n\ne\u{feff}\u{fe0f}"),
    "a\nb\nc\nd\n\ne",
  )
}
