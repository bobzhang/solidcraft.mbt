///|
test "a part is moved by a point of it" {
  let model = parts_design([
    ("Door", [Block(corner=(0, 0, 0), size=(100, 4, 50))]),
  ])
  let hinge = joined_as_built(model, Revolute, 0, 51, (0, 0, 0), (0, 0, 1))
  let to = @values.vec3(0, 100, 0)
  let r = model.reach_point(
    @joints.Target::new(51, @values.vec3(100, 0, 0), to),
  )
  assert_true(
    r.reached &&
    r.moved &&
    (r.point.x - to.x).abs() < 1.0e-6 &&
    (r.point.y - to.y).abs() < 1.0e-6,
  )
  let turned = model.joints().joint(hinge).unwrap().values[0]
  assert_true((turned.abs() - 1.5707963267948966).abs() < 1.0e-9)
  let still = model.reach_point(@joints.Target::new(51, to, to))
  assert_true(still.reached && !still.moved)
}
