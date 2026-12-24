///|
test "a shared corner comes apart and stays where it is" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(10.0, 0.0))
  guard! sk.curves[a].kind is Line(b=corner, ..)
  let b = sk.add_line(v(10.0, 0.0), v(10.0, 5.0), a=corner)
  let own = @sketchedit.detach_point(sk, b, corner)
  assert_true(own != corner)
  assert_true(sk.curves[b].kind is Line(a~, ..) && a == own)
  assert_true(sk.points[own].pos == v(10.0, 0.0))
  assert_eq(@sketchedit.loose_ends(sk).untied.length(), 1)
}

///|
test "a corner tied by a constraint loses it" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(10.0, 0.0))
  let b = sk.add_line(v(10.0, 0.0), v(10.0, 5.0))
  @sketchedit.tie_ends(sk) |> ignore
  guard! sk.curves[a].kind is Line(b=end, a=start)
  assert_eq(@sketchedit.detach_point(sk, a, end), end)
  assert_eq(sk.constraints.length(), 0)
  assert_true(sk.curves[b].kind.uses(start) == false)
  let refused = try {
    @sketchedit.detach_point(sk, a, start) |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(refused)
}
