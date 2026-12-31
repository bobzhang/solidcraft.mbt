// Whole joints read from their picks. Two posts: the original's
// `crates/engine/tests/weld_curved_app_joint.rs`.

///|
fn read_all(
  line : Array[@curvedbead.Pick],
  parts : Array[@brep.Brep],
  around : Bool,
) -> @curvedbead.Reading? raise {
  @curvedbead.read(
    line,
    parts.map(p => @curvedbead.Body::new(p)),
    Array::makei(parts.length(), i => "part\{i}"),
    around,
    false,
  )
}

///|
fn total(bodies : Array[@brep.Brep]) -> Double raise {
  let mut sum = 0.0
  for b in bodies {
    sum += @boolean.measure(b).0
  }
  sum
}

///|
test "two posts on a plate, one edge of each picked, all around" {
  let block = (lo, hi : @values.Vec3) => @primitives.make_box(lo, hi - lo).brep
  let plate = block(vec3(-60.0, -40.0, -8.0), vec3(60.0, 40.0, 0.0))
  let one = block(vec3(-40.0, -10.0, 0.0), vec3(-20.0, 10.0, 40.0))
  let two = block(vec3(20.0, -10.0, 0.0), vec3(40.0, 10.0, 40.0))
  let foot = (post : @brep.Brep) => {
    for i, e in post.edges {
      if post.vertices[e.vertices.0].point.z.abs() < 1.0e-9 &&
        post.vertices[e.vertices.1].point.z.abs() < 1.0e-9 {
        return i
      }
    }
    fail("no foot")
  }
  let line : Array[@curvedbead.Pick] = [
    { part: 0, index: foot(one), edge: true, },
    { part: 1, index: foot(two), edge: true, },
  ]
  // 3 up the posts and 5 along the plate
  guard read_all(line, [one, two, plate], true) is Some(joint) else {
    fail("not read")
  }
  let made = joint.weld({ legs: (3.0, 5.0), finish: Flat, }, Square)
  assert_eq(made.notices, [])
  assert_true((total(made.bodies) - 8.0 * 150.0).abs() < 1.0e-6)
  // straight edges of one part are another builder's
  assert_true(read_all([line[0]], [one, plate], true) is None)
}
