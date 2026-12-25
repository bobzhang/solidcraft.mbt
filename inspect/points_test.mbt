// The numbers wanted are those of the tests of `classify_points` and `distance_to_body` in
// crates/engine/src/schema/inspect_tests.rs.

///|
fn only(s : Steps) -> @brep.Brep raise {
  guard s.model().bodies() is [{ brep: Some(brep), .. }] else {
    fail("not one body")
  }
  brep
}

///|
fn at(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn classes(
  brep : @brep.Brep,
  points : Array[@values.Vec3],
) -> Array[@inspect.Class] raise {
  @inspect.place_points(brep, points).map(p => p.class)
}

///|
fn same(
  a : @values.Vec3,
  b : @values.Vec3,
  by~ : Double = 1.0e-8,
) -> Unit raise {
  if (a - b).len() > by {
    fail("\{a.x} \{a.y} \{a.z} against \{b.x} \{b.y} \{b.z}")
  }
}

///|
test "points in, out of and on a block with a bore and a boss" {
  let s = steps()
  s.block("Block", [40.0, 40.0, 40.0], [0.0, 0.0, 0.0])
  s.rod("Block", 3.0, 40.0, [10.0, 20.0, 0.0], operation="cut")
  s.rod("Block", 4.0, 10.0, [28.0, 20.0, 40.0], operation="join")
  let found = @inspect.place_points(only(s), [
    at(5.0, 5.0, 5.0),
    at(50.0, 5.0, 5.0),
    at(10.0, 20.0, 20.0),
    at(28.0, 20.0, 45.0),
    at(10.0, 23.0, 20.0),
    at(28.0, 24.0, 45.0),
  ])
  assert_eq(found.map(p => p.class), [Inside, Outside, Outside, Inside, On, On])
  same(found[4].normal.unwrap(), at(0.0, -1.0, 0.0), by=1.0e-9)
  same(found[5].normal.unwrap(), at(0.0, 1.0, 0.0), by=1.0e-9)
}

///|
test "distances to the skin with the nearest points" {
  let s = steps()
  s.block("Block", [20.0, 20.0, 20.0], [0.0, 0.0, 0.0])
  s.rod("Block", 4.0, 20.0, [10.0, 10.0, 0.0], operation="cut")
  let found = @inspect.place_points(only(s), [
    at(10.0, 15.0, 10.0),
    at(10.0, 13.0, 10.0),
    at(10.0, 14.0, 10.0),
    at(10.0, 11.0, 24.0),
    at(23.0, 24.0, 10.0),
  ])
  let wanted = [
    (@inspect.Class::Inside, 1.0, at(10.0, 14.0, 10.0)),
    (Outside, 1.0, at(10.0, 14.0, 10.0)),
    (On, 0.0, at(10.0, 14.0, 10.0)),
    (Outside, 5.0, at(10.0, 14.0, 20.0)),
    (Outside, 5.0, at(20.0, 20.0, 10.0)),
  ]
  for i, w in wanted {
    assert_eq(found[i].class, w.0)
    close(found[i].distance, w.1, by=1.0e-8)
    same(found[i].nearest, w.2)
  }
}

///|
test "both tolerances count at a plane, a bore and a ball" {
  for scale in [1.0, 1000.0] {
    let s = steps()
    s.block("Block", [60.0 * scale, 40.0 * scale, 25.0 * scale], [0.0, 0.0, 0.0])
    s.rod(
      "Block",
      8.0 * scale,
      25.0 * scale,
      [30.0 * scale, 20.0 * scale, 0.0],
      operation="cut",
    )
    let block = only(s)
    let s = steps()
    s.ball("Ball", 20.0 * scale, [0.0, 0.0, 0.0])
    let ball = only(s)
    let wanted : Array[@inspect.Class] = [Inside, On, On, Outside]
    let offs = [-2.1e-5, -1.9e-5, 1.9e-5, 2.1e-5]
    let (y, z) = (20.0 * scale, 12.5 * scale)
    assert_eq(classes(block, offs.map(d => at(-d, y, z))), wanted)
    assert_eq(classes(block, offs.map(d => at(38.0 * scale - d, y, z))), wanted)
    assert_eq(
      classes(
        ball,
        offs.map(d => at(12.0 * scale + 0.6 * d, 16.0 * scale + 0.8 * d, 0.0)),
      ),
      wanted,
    )
  }
}

///|
test "the normal at an edge is of the face asked for" {
  let s = steps()
  s.block("Block", [10.0, 10.0, 10.0], [0.0, 0.0, 0.0])
  let block = only(s)
  let face = (p : @values.Vec3) => @inspect.place_points(block, [p])[0].face
  let edge = at(0.0, 0.0, 5.0)
  let (left, front) = (face(at(0.0, 2.0, 5.0)), face(at(2.0, 0.0, 5.0)))
  let normal = (f : Int32) => {
    @inspect.place_points(block, [edge], face=f)[0].normal.unwrap()
  }
  same(normal(left), at(-1.0, 0.0, 0.0))
  same(normal(front), at(0.0, -1.0, 0.0))
  assert_eq(@inspect.place_points(block, [edge])[0].face, left.min(front))
  let refused = try {
    @inspect.place_points(block, [at(5.0, 5.0, 10.0)], face=left) |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(refused)
}

///|
test "a thin tube, close to its edges and corners" {
  let s = steps()
  s.block("Tube", [60.0, 25.0, 238.0], [1000.0, 360.0, 0.0])
  s.block("Tube", [55.0, 20.0, 238.0], [1002.5, 362.5, 0.0], operation="cut")
  let tube = only(s)
  let points = []
  let wanted : Array[@inspect.Class] = []
  // Off a corner of the outside and of the inside, each way.
  for near in [0.001, 0.3, 1.2] {
    for sx in [-1.0, 1.0] {
      for sy in [-1.0, 1.0] {
        for z in [0.0005, 119.0] {
          points.push(at(1000.0 + sx * near, 360.0 + sy * near, z))
          wanted.push(if sx > 0.0 && sy > 0.0 { Inside } else { Outside })
          points.push(at(1002.5 + sx * near, 362.5 + sy * near, z))
          wanted.push(if sx > 0.0 && sy > 0.0 { Outside } else { Inside })
        }
      }
    }
  }
  assert_eq(classes(tube, points), wanted)
}

///|
test "points by an open or no such body are refused" {
  let s = steps()
  s.block("Block", [10.0, 10.0, 10.0], [0.0, 0.0, 0.0])
  let block = only(s)
  let refused = (brep : @brep.Brep, points : Array[@values.Vec3], face : Int32?) => {
    try {
      @inspect.place_points(brep, points, face?) |> ignore
      false
    } catch {
      _ => true
    }
  }
  let p = at(1.0, 2.0, 3.0)
  assert_false(refused(block, [p], None))
  assert_true(refused(block, [], None))
  assert_true(refused(block, Array::make(257, p), None))
  assert_true(refused(block, [at(1.0e100, 0.0, 0.0)], None))
  assert_true(refused(block, [at(0.0 / 0.0, 0.0, 0.0)], None))
  assert_true(refused(block, [p], Some(6)))
}

///|
test "the tip of a cone and the poles of a ball" {
  let s = steps()
  s.add(
    "cone", "Tip", "\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"5\",\"top_radius\":\"0\",\"height\":\"10\"",
  )
  let tip = only(s)
  let found = @inspect.place_points(tip, [
    at(0.0, 0.0, 13.0),
    at(0.3, 0.4, 13.0),
    at(4.0, 0.0, 10.0),
    at(0.0, 0.0, 9.9),
  ])
  assert_eq(found.map(p => p.class), [Outside, Outside, Outside, Inside])
  close(found[0].distance, 3.0, by=1.0e-9)
  close(found[1].distance, 9.25.sqrt(), by=1.0e-9)
  same(found[1].nearest, at(0.0, 0.0, 10.0))
  // The side runs from (5, 0) to (0, 10).
  close(found[2].distance, 8.0 / 5.0.sqrt(), by=1.0e-9)
  close(found[3].distance, 0.1 / 5.0.sqrt(), by=1.0e-9)
  let s = steps()
  s.ball("Ball", 5.0, [0.0, 0.0, 0.0])
  let found = @inspect.place_points(only(s), [
    at(0.0, 0.0, 7.0),
    at(1.0e-3, 2.0e-3, 7.0),
    at(0.0, 1.0e-6, -4.0),
  ])
  assert_eq(found.map(p => p.class), [Outside, Outside, Inside])
  for i, d in [2.0, (49.0 + 5.0e-6).sqrt() - 5.0, 1.0] {
    close(found[i].distance, d, by=1.0e-9)
  }
}
