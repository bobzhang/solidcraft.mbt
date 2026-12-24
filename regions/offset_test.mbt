// The profiles of offset curves: what `find_profiles` is asked in the tests of
// `crates/sketch/src/freeform_offset.rs`.

///|
test "an ellipse and two offsets round it make three profiles" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_point(@values.vec2(0.0, 0.0))
  let m = sk.add_point(@values.vec2(10.0, 0.0))
  let source = sk.add_curve(Ellipse(c~, m~, r=5.0))
  let a = sk.add_freeform_offset(source, true, -1.0)
  sk.add_freeform_offset(a, true, -0.5) |> ignore
  assert_eq(@regions.find_profiles(sk).length(), 3)
}
