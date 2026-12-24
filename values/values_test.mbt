///|
test "operators are component-wise and json is an array" {
  let a = @values.vec3(1.0, 2.0, 3.0)
  let b = @values.vec3(-4.0, 0.5, 8.0)
  debug_inspect(a + b, content="{ x: -3, y: 2.5, z: 11 }")
  assert_true(a - b == @values.vec3(5.0, 1.5, -5.0))
  assert_true(a.scale(2.0) == @values.vec3(2.0, 4.0, 6.0))
  assert_true(b.over(2.0) == @values.vec3(-2.0, 0.25, 4.0))
  assert_true(-a == @values.vec3(-1.0, -2.0, -3.0))
  json_inspect(a, content=[1, 2, 3])
  let v : @values.Vec2 = @json.from_json([0.5, -1.0])
  assert_true(v == @values.vec2(0.5, -1.0))
  assert_true(@values.vec2(1.0, 2.0).with_z(3.0) == a)
  assert_false(@values.vec3(@double.not_a_number, 0.0, 0.0).is_finite())
}

///|
test "a point shows as parameters write it" {
  inspect(
    @values.vec3(-1060.6601717798214, 1060.66, 0.0),
    content="[-1060.66, 1060.66, 0]",
  )
  inspect(@values.vec3(-0.0001, 2.5, -0.0), content="[0, 2.5, 0]")
}

///|
test "planes by name, and json keeps the saved names" {
  assert_true(@values.Plane::named("front") == Some(@values.plane_xz))
  assert_true(@values.Plane::named("nope") is None)
  let j = ToJson::to_json(@values.plane_yz)
  assert_true(j is { "x_dir": _, "y_dir": _, "origin": _, .. })
  let back : @values.Plane = @json.from_json(j)
  assert_true(back == @values.plane_yz)
}

///|
test "loops" {
  let sq = @values.Loop2::polygon([
    @values.vec2(0.0, 0.0),
    @values.vec2(1.0, 0.0),
    @values.vec2(1.0, 1.0),
  ])
  assert_eq(sq.segs.length(), 3)
  assert_true(
    sq.segs[2] is Line(a~, b~) &&
    a == @values.vec2(1.0, 1.0) &&
    b == @values.vec2(0.0, 0.0),
  )
  let c = @values.Loop2::circle(@values.vec2_zero, 2.0)
  let r : @values.Region2 = { outer: sq, holes: [c], }
  assert_eq(r.loops().length(), 2)
}
