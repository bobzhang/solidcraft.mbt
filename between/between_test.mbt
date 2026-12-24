// Distances known by formula.

///|
fn v(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn close(a : Double, b : Double) -> Unit raise {
  if !((a - b).abs() <= 1.0e-9 * (1.0 + b.abs())) {
    fail("\{a} is not \{b}")
  }
}

///|
/// The face of this kind, the `n`th of them.
fn face(
  b : @brep.Brep,
  is_it : (@brep.Surface) -> Bool,
  n~ : Int32 = 0,
) -> @between.Pick {
  let mut left = n
  for i, f in b.faces {
    if is_it(f.surface) {
      if left == 0 {
        return Face(i)
      }
      left -= 1
    }
  }
  abort("no such face")
}

///|
fn edge(b : @brep.Brep, is_it : (@brep.Edge) -> Bool) -> @between.Pick {
  for i, e in b.edges {
    if is_it(e) {
      return Edge(i)
    }
  }
  abort("no such edge")
}

///|
fn far(b : @brep.Brep, e : @brep.Edge, at : (@values.Vec3) -> Bool) -> Bool {
  at(b.vertices[e.vertices.0].point) && at(b.vertices[e.vertices.1].point)
}

///|
test "two cylinders side by side, one longer" {
  let a = @primitives.make_cylinder(v(0, 0, 0), v(0, 0, 1), 5, 20).brep
  let b = @primitives.make_cylinder(v(30, 40, 3), v(0, 0, 1), 7, 9).brep
  let round = s => s is @brep.Surface::Cylinder(..)
  let m = @between.between((a, face(a, round)), (b, face(b, round)))
  close(m.distance, 50.0 - 12.0)
  assert_true(m.exact)
  guard m.centres is Some((d, _, _)) else { fail("no axes") }
  close(d, 50)
}

///|
test "two crossing cylinders of which one passes over the other" {
  let a = @primitives.make_cylinder(v(-20, 0, 0), v(1, 0, 0), 5, 40).brep
  // Aslant, over the middle of the other at 13.
  let along = v(0.8, 0.6, 0)
  let b = @primitives.make_cylinder(v(-16, -12, 13), along, 3, 40).brep
  let round = s => s is @brep.Surface::Cylinder(..)
  let m = @between.between((a, face(a, round)), (b, face(b, round)))
  close(m.distance, 13.0 - 5.0 - 3.0)
  assert_true(m.exact)
}

///|
test "a ball over a flat face, over its edge and off its corner" {
  let box_ = @primitives.make_box(v(0, 0, 0), v(40, 30, 10)).brep
  let ball = s => s is @brep.Surface::Sphere(..)
  let top = {
    let mut found = None
    for i, f in box_.faces {
      let m = @between.measure(box_, Face(i))
      if m.direction is Some(d) && d.z > 0.5 {
        found = Some(@between.Face(i))
      }
      ignore(f)
    }
    guard found is Some(top) else { fail("no top") }
    top
  }
  let check = (at, expected) => {
    let b = @primitives.make_sphere(at, 4).brep
    let m = @between.between((box_, top), (b, face(b, ball)))
    close(m.distance, expected)
    assert_true(m.exact)
  }
  check(v(17.3, 11.1, 25), 11)
  // Beyond the side: from the edge.
  check(v(43, 11.1, 14), 1)
  // Beyond a corner: 2, 3 and 6 away.
  check(v(42, 33, 16), 3)
}

///|
test "a circle to a straight edge, and to a point on its axis" {
  let a = @primitives.make_cylinder(v(0, 0, 0), v(0, 0, 1), 5, 20).brep
  let b = @primitives.make_box(v(11, -7, 28), v(10, 10, 10)).brep
  let top = edge(a, e => e.curve is Circle(..) && far(a, e, p => p.z == 20.0))
  let low = edge(b, e => far(b, e, p => p.z == 28.0 && p.x == 11.0))
  let m = @between.between((a, top), (b, low))
  close(m.distance, 10) // 6 out and 8 up
  assert_true(m.exact)
  guard m.centres is Some((d, _, _)) else { fail("no centre") }
  close(d, (121.0 + 64.0).sqrt())
}

///|
test "a torus and a cone" {
  let a = @primitives.make_torus(v(0, 0, 0), 20, 4).brep
  let b = @primitives.make_cylinder(v(0, 0, -10), v(0, 0, 1), 6, 20).brep
  let m = @between.between(
    (a, face(a, s => s is Torus(..))),
    (b, face(b, s => s is Cylinder(..))),
  )
  close(m.distance, 10)
  assert_true(m.exact)
  // A cone 45 degrees steep, and a point 10 out from its middle.
  let c = @primitives.make_cone(v(0, 0, 0), v(0, 0, 1), 20, 0, 20).brep
  let d = @primitives.make_sphere(v(20, 0, 10), 1).brep
  let m = @between.between(
    (c, face(c, s => s is Cone(..))),
    (d, face(d, s => s is Sphere(..))),
  )
  close(m.distance, 10.0 / 2.0.sqrt() - 1.0)
  assert_true(m.exact)
}

///|
test "what crosses is no distance apart, and angles" {
  let a = @primitives.make_cylinder(v(0, 0, 0), v(0, 0, 1), 5, 20).brep
  let b = @primitives.make_box(v(3, -10, 5), v(10, 20, 5)).brep
  let low = {
    let mut found = None
    for i in 0..<b.faces.length() {
      if @between.measure(b, Face(i)).direction is Some(d) && d.z < -0.5 {
        found = Some(@between.Face(i))
      }
    }
    guard found is Some(low) else { fail("no underside") }
    low
  }
  let m = @between.between((a, face(a, s => s is Cylinder(..))), (b, low))
  close(m.distance, 0)
  let side = {
    let mut found = None
    for i in 0..<b.faces.length() {
      if @between.measure(b, Face(i)).direction is Some(d) && d.x > 0.5 {
        found = Some(@between.Face(i))
      }
    }
    guard found is Some(side) else { fail("no side") }
    side
  }
  let m = @between.between((b, low), (b, side))
  close(m.distance, 0)
  guard m.angle is Some(angle) else { fail("no angle") }
  close(angle, 90)
}

///|
test "one item" {
  let pi = 3.141592653589793
  let a = @primitives.make_cylinder(v(0, 0, 0), v(0, 0, 1), 5, 20).brep
  let m = @between.measure(a, face(a, s => s is Cylinder(..)))
  guard m.area is Some(area) && m.radius is Some(r) else { fail("no numbers") }
  close(area, 200.0 * pi)
  close(r, 5)
  guard m.centre is Some(centre) else { fail("no centre") }
  close(centre.z, 10)
  let m = @between.measure(a, edge(a, e => e.curve is Circle(..)))
  guard m.length is Some(l) else { fail("no length") }
  close(l, 10.0 * pi)
  let ring = @primitives.make_torus(v(1, 2, 3), 20, 4).brep
  let m = @between.measure(ring, face(ring, s => s is Torus(..)))
  guard m.area is Some(area) else { fail("no area") }
  close(area, 4.0 * pi * pi * 80.0)
}

///|
test "an arc ends where its edge does" {
  // A quarter turn of a rectangle 5 wide and 20 high.
  let b = @primitives.revolve_region(
      { origin: v(0, 0, 0), x: v(1, 0, 0), y: v(0, 0, 1), },
      {
        outer: @values.Loop2::polygon([
          @values.vec2(0, 0),
          @values.vec2(5, 0),
          @values.vec2(5, 20),
          @values.vec2(0, 20),
        ]),
        holes: [],
      },
      @values.vec2(0, 0),
      @values.vec2(0, 1),
      3.141592653589793 / 2.0,
    ).brep
  let foot = (p : @values.Vec3) => {
    p.z.abs() < 1.0e-9 && ((p.x * p.x + p.y * p.y).sqrt() - 5.0).abs() < 1.0e-9
  }
  let arc = edge(b, e => far(b, e, foot))
  let m = @between.measure(b, arc)
  guard m.sweep is Some(sweep) && m.length is Some(l) else { fail("no arc") }
  close(sweep, 90)
  close(l, 2.5 * 3.141592653589793)
  // It ends at (5, 0) and at 5 on y, up or down; the ball is on the other side of (5, 0).
  let up = b.vertices.iter().any(p => foot(p.point) && p.point.y > 1.0)
  let ball = @primitives.make_sphere(v(9, if up { -12 } else { 12 }, 0), 1).brep
  let m = @between.between((b, arc), (ball, face(ball, s => s is Sphere(..))))
  close(m.distance, 160.0.sqrt() - 1.0)
  assert_true(m.exact)
}
