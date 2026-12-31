// The values are those of `sketch.inspect` in the original.

///|
fn field(json : Json, path : String) -> Json {
  let mut at = json
  for key in path.split(".") {
    let key = key.to_owned()
    at = match at {
      Object(o) => o.get(key).unwrap_or(Json::null())
      Array(l) =>
        l.get(@string.parse_int(key) catch { _ => -1 }).unwrap_or(Json::null())
      _ => Json::null()
    }
  }
  at
}

///|
test "a sketch says what it holds and what is free" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(@values.vec2(1, 2))
  let b = sk.add_point(@values.vec2(11, 2))
  let l = sk.add_line_pts(a, b)
  sk.add_constraint(Length(l~, value=10), param="d1") |> ignore
  sk.add_constraint(Horizontal(l~)) |> ignore
  let c = sk.add_circle(@values.vec2(30, 0), 5)
  sk.points[a].fixed = true
  sk.solve() |> ignore
  guard! @values.Plane::named("XZ") is Some(plane)
  let told = @sketchinfo.inspect(sk, plane, expression=p => {
    if p == "d1" {
      Some("10 mm")
    } else {
      None
    }
  })
  assert_true(field(told, "dof") == 3)
  assert_true(field(told, "status") == "solved")
  assert_true(field(told, "constraints.0.expression") == "10 mm")
  assert_true(field(told, "constraints.0.name") == "LinearDimension")
  assert_true(field(told, "constraints.0.type") == "length")
  assert_true(field(told, "constraints.1.name") == "Horizontal")
  assert_true(field(told, "curves.0.fully_constrained") == true)
  assert_true(field(told, "curves.0.end_at") == [11, 2])
  assert_true(field(told, "curves.1.fully_constrained") == false)
  assert_true(field(told, "curves.1.radius") == 5)
  assert_true(
    field(told, "profiles.0.curves") == [Json::string(sk.curves[c].id)],
  )
  // Where a point stands goes by the plane.
  let points = sk.points.map(p => p.id)
  let i = points.search(sk.points[b].id).unwrap()
  assert_true(field(told, "points.\{i}.world.0") == 11)
  assert_true(field(told, "points.\{i}.world.1") == 0)
}

///|
test "constraints that can't hold are named" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(@values.vec2(0, 0))
  let b = sk.add_point(@values.vec2(10, 0))
  sk.points[a].fixed = true
  sk.points[b].fixed = true
  let l = sk.add_line_pts(a, b)
  let id = sk.add_constraint(Length(l~, value=20))
  guard! @values.Plane::named("XY") is Some(plane)
  let told = @sketchinfo.inspect(sk, plane)
  assert_true(field(told, "status") == "failed")
  assert_true(field(told, "failing") == [Json::string(id)])
}
