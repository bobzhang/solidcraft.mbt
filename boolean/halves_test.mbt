///|
/// A cone cut in two through its axis and joined again: its seam runs on over both halves, so the
/// side is one face with that seam, as before.
test "the halves of a cone make the cone again" {
  let cone = @primitives.make_cone(
      at(-20.0, 0.0, 0.0),
      at(1.0, 0.0, 0.0),
      10.0,
      6.0,
      40.0,
    ).brep
  for
    half in [
      (at(-30.0, -20.0, 0.0), at(80.0, 40.0, 20.0)),
      (at(-30.0, 0.0, -20.0), at(80.0, 20.0, 40.0)),
    ] {
    let away = block(half.0, half.1)
    let one = run(as_body(cone), away, Difference)
    let other = run(as_body(cone), away, Intersection)
    let whole = run(as_body(one), as_body(other), Union)
    whole.validate()
    assert_eq(@counts.merged(whole), @counts.merged(cone))
    let exact = @values.TAU * 20.0 / 3.0 * 196.0
    assert_near(@tess.measure(whole).volume, exact, 1.0e-6 * exact)
  }
}
