///|
test "an open chain has two open ends and no untied ones" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(10.0, 0.0))
  guard! sk.curves[a].kind is Line(b~, ..)
  sk.add_line(v(10.0, 0.0), v(10.0, 5.0), a=b) |> ignore
  let ends = @sketchedit.loose_ends(sk)
  assert_eq(ends.open.length(), 2)
  assert_eq(ends.untied.length(), 0)
}

///|
test "corners that only touch are tied once each" {
  let sk = @sketch.Sketch::new()
  let corners = [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 5.0), v(0.0, 5.0)]
  for i in 0..<4 {
    sk.add_line(corners[i], corners[(i + 1) % 4]) |> ignore
  }
  assert_eq(@sketchedit.loose_ends(sk).untied.length(), 4)
  assert_eq(@sketchedit.tie_ends(sk).length(), 4)
  let ends = @sketchedit.loose_ends(sk)
  assert_eq((ends.open.length(), ends.untied.length()), (0, 0))
}

///|
test "an end on the side of a line is tied to it" {
  let sk = @sketch.Sketch::new()
  sk.add_line(v(0.0, 0.0), v(10.0, 0.0)) |> ignore
  let l = sk.add_line(v(4.0, 0.0), v(4.0, 6.0))
  guard! sk.curves[l].kind is Line(a~, ..)
  guard! @sketchedit.loose_ends(sk).untied is [Side(p, curve=0)]
  assert_eq(p, a)
  @sketchedit.tie_ends(sk, only=a) |> ignore
  assert_eq(@sketchedit.loose_ends(sk).open.length(), 3)
  assert_true(sk.constraints.any(c => c.kind is PointOnCurve(..)))
}

///|
test "an end held on the run of a line past its end is open" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(10.0, 0.0))
  let m = sk.add_line(v(15.0, 0.0), v(15.0, 6.0))
  guard! sk.curves[m].kind is Line(a~, ..)
  sk.add_constraint(PointOnCurve(p=a, c=l)) |> ignore
  assert_eq(@sketchedit.loose_ends(sk).open.length(), 4)
}
