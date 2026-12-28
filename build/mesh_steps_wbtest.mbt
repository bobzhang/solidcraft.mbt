///|
test "the digits of a mesh are the original's" {
  let points = [
    @values.vec3(0, -0.0, 0),
    @values.vec3(1, 0, 0),
    @values.vec3(0, 1, 0),
  ]
  let digest = kind => mesh_digest(STANDARD, kind, 1, 0.01, points, [(0, 1, 2)])
  assert_eq(
    digest(0),
    "2b85ddcdb826582a9d392dd981499209eb69c06ae3f6ebacaca0c02a4e29a278",
  )
  assert_eq(
    digest(1),
    "3cbe2d7ca4e75f8b65845f9d84844cfe94e5236c8235692f6badf053aa649856",
  )
}
