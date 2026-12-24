///|
/// The ends of the arc are 28.28 and 28.30 from its centre in the file. SolidCraft 0.70.0
/// turns the sketch `ball_o-2` with these points into a face of 2592.62651642 mm²: 150
/// degrees times the integral of the height over the axis along the arc.
test "the ends of an arc at two distances are brought together" {
  let sketch = @sketch.Sketch::open(
      "{\"constraints\":[],\"counters\":{\"k\":0,\"l\":1,\"p\":3},\"curves\":[{\"construction\":false,\"id\":\"c1\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":1}],\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[10,20],\"fixed\":false},{\"id\":\"p2\",\"pos\":[45,24],\"fixed\":false},{\"id\":\"p3\",\"pos\":[30,0],\"fixed\":false}]}",
    ).sketch
  let (now, trouble) = @design.settled(sketch)
  assert_true(trouble is None)
  let at = i => now.points[i].pos
  let far = (d : @values.Vec2) => (d.x * d.x + d.y * d.y).sqrt()
  let radius = far(at(2) - at(3))
  assert_true((radius - far(at(1) - at(3))).abs() < 1.0e-9)
  // The height over the axis along the arc: its centre comes to lie a little off it.
  let turn = @math.atan2(at(1).y - at(3).y, at(1).x - at(3).x) -
    @math.atan2(at(2).y - at(3).y, at(2).x - at(3).x)
  let area = @math.PI *
    150.0 /
    180.0 *
    radius *
    (at(2).x - at(1).x + at(3).y * turn)
  assert_true((area - 2592.62651642).abs() < 1.0e-6)
  // The one it was given is left alone, and a solved sketch stays as it is.
  assert_eq(sketch.points[1].pos.x, 10.0)
  assert_eq(@design.settled(now).0, now)
}
