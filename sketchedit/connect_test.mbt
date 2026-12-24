// What drawing next to something does, as in the original's drawing commands.

///|
test "a rectangle drawn beside another shares its corners" {
  let sk = @sketch.Sketch::new()
  rectangle(sk, v(0.0, 0.0), v(10.0, 10.0)) |> ignore
  let first = sk.points.length()
  rectangle(sk, v(10.0, 0.0), v(25.0, 10.0)) |> ignore
  assert_eq(@sketchedit.connect_new(sk, first), [])
  // The corner on the origin has a point of its own there.
  assert_eq(sk.points.length(), 7)
  assert_eq(count_at(sk, v(10.0, 0.0)), 1)
  assert_eq(count_at(sk, v(10.0, 10.0)), 1)
}

///|
test "a point drawn on the origin is held on it" {
  let sk = @sketch.Sketch::new()
  let first = sk.points.length()
  line(sk, v(0.0, 0.0), v(5.0, 0.0)) |> ignore
  let made = @sketchedit.connect_new(sk, first)
  assert_eq(made.length(), 1)
  assert_eq(how_many(sk, k => k is Coincident(..)), 1)
  assert_eq(@sketchedit.connect_new(sk, first), [])
}
