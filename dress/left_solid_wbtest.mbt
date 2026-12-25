// New in this port, not ported: which shells are said to be left solid by SolidCraft's app.

///|
test "a shell SolidCraft leaves solid says so" {
  // f151830's: the app gives this body back unshelled, without an error
  let stepped = (height : Double, floor : Double) => {
    let body = less(
      block_of(60.0, 40.0, height),
      @primitives.make_box(v3(35.0, -1.0, -1.0), v3(40.0, 60.0, 5.0)).brep,
    )
    less(
      body,
      @primitives.make_box(v3(41.0, 10.0, floor), v3(10.0, 12.0, 10.0)).brep,
    )
  }
  let at_step = FacePicks::at([v3(58.5, 31.5, 4.0)])
  let made = shell(stepped(10.0, 6.4), at_step, 3.0)
  // (added up from its boxes)
  measures("two walls high", made.body, 13938.0, 9792.4, 1.0e-9)
  assert_eq(made.warning, LEFT_SOLID_NOTE)
  // a little higher, or with the pocket's floor a wall off, the app makes it: its measures
  let made = shell(stepped(9.4, 6.0), at_step, 2.5)
  measures("higher", made.body, 11734.0, 9807.2, 1.0e-9)
  assert_eq(made.warning, "")
  let made = shell(stepped(9.0, 6.5), at_step, 2.5)
  measures("a wall off", made.body, 11550.0, 9590.0, 1.0e-9)
  assert_eq(made.warning, "")
}
