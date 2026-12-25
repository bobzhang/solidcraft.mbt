// Ported from crates/geom/src/compare_tests.rs and crates/engine/src/cmd/compare_tests.rs.

///|
fn cuboid(
  lo : (Double, Double, Double),
  size : (Double, Double, Double),
) -> @brep.Brep raise {
  @primitives.make_box(
    @values.vec3(lo.0, lo.1, lo.2),
    @values.vec3(size.0, size.1, size.2),
  ).brep
}

///|
let plain : @inspect.CompareRules = {
  ..@inspect.CompareRules::usual(),
  exact: false,
}

///|
/// How the volume of the place is known.
fn how(r : @inspect.Differing) -> String {
  match r.by {
    Cut => "cut"
    Lines => "lines"
    Not(why) => why
  }
}

///|
test "a body and its copy are the same" {
  let a = cuboid((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
  let c = @inspect.compare(a, a)
  assert_eq(c.regions.length(), 0)
  assert_eq(c.warnings, [])
  assert_true(c.from_first.most < 1.0e-9 && c.from_second.most < 1.0e-9)
  close(c.from_first.area, 2.0 * (1200.0 + 400.0 + 300.0))
  close(c.from_first.beyond, 0.0)
  close(c.spacing, 0.5)
  inspect(
    c.verdict(("A", "B"), 0.01),
    content="The same within 0.01 mm: the most they are apart is 0 mm.",
  )
}

///|
test "a box moved up has a slab on top and lacks one below" {
  let a = cuboid((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
  let b = cuboid((0.0, 0.0, 0.3), (40.0, 30.0, 10.0))
  let c = @inspect.compare(a, b)
  assert_eq(c.regions.length(), 2)
  close(c.from_first.most, 0.3)
  close(c.from_second.most, 0.3)
  for r in c.regions {
    assert_eq(how(r), "cut")
    close(r.volume, 360.0)
    let z = if r.in_first { 0.15 } else { 10.15 }
    close(r.centre.z, z)
    close(r.lo.z, z - 0.15)
    close(r.hi.z, z + 0.15)
    // The bottom or top of both, and the sides of the one that reaches further, less what is
    // within the tolerance of the other.
    let (outer, inner) = if r.in_first {
      r.areas
    } else {
      (r.areas.1, r.areas.0)
    }
    close(outer, 1200.0 + 140.0 * 0.29, by=2.0)
    close(inner, 39.98 * 29.98, by=2.0)
  }
  assert_true(c.regions[0].in_first != c.regions[1].in_first)
}

///|
test "a box inside another" {
  let a = cuboid((0.0, 0.0, 0.0), (20.0, 20.0, 20.0))
  let b = cuboid((5.0, 5.0, 5.0), (10.0, 10.0, 10.0))
  let c = @inspect.compare(a, b, rules=plain)
  assert_eq(c.regions.length(), 1)
  let r = c.regions[0]
  assert_true(r.in_first)
  assert_eq(r.faces.0.length(), 6)
  assert_eq(r.faces.1.length(), 6)
  assert_true(how(r) == "the volumes were not asked for" && r.volume.is_nan())
}

///|
test "fewer points are further apart" {
  let a = cuboid((0.0, 0.0, 0.0), (400.0, 300.0, 100.0))
  let c = @inspect.compare(a, a, rules={ ..plain, points: 20000, })
  assert_true(c.spacing > 0.5)
  assert_true(c.from_first.points >= 5000 && c.from_first.points <= 24000)
  assert_eq(c.regions.length(), 0)
}

///|
test "a pocket and a boss" {
  let s = steps()
  s.block("A", [40.0, 30.0, 10.0], [0.0, 0.0, 0.0])
  s.block("B", [40.0, 30.0, 10.0], [0.0, 0.0, 0.0])
  s.block("B", [10.0, 8.0, 0.5], [10.0, 10.0, 9.5], operation="cut")
  s.block("C", [40.0, 30.0, 10.0], [0.0, 0.0, 0.0])
  s.block("C", [6.0, 5.0, 2.0], [5.0, 5.0, 10.0], operation="join")
  let bodies = s.model().bodies()
  let shape = (i : Int32) => {
    guard bodies[i].brep is Some(brep) else { fail("no body") }
    brep
  }
  let c = @inspect.compare(shape(0), shape(1))
  assert_eq(c.regions.length(), 1)
  let r = c.regions[0]
  assert_true(r.in_first && how(r) == "cut")
  close(r.volume, 40.0)
  close(r.most, 0.5)
  for
    pair in [
      (r.centre, (15.0, 14.0, 9.75)),
      (r.lo, (10.0, 10.0, 9.5)),
      (r.hi, (20.0, 18.0, 10.0)),
    ] {
    close(pair.0.x, pair.1.0)
    close(pair.0.y, pair.1.1)
    close(pair.0.z, pair.1.2)
  }
  assert_eq((r.faces.0.length(), r.faces.1.length()), (1, 5))
  inspect(
    c.verdict(("A", "B"), 0.01),
    content="They differ by more than 0.01 mm: only `A` has material in 1 place (40 mm³).",
  )
  // The other way round the same material is in the second.
  let c = @inspect.compare(shape(1), shape(0))
  assert_true(c.regions.length() == 1 && !c.regions[0].in_first)
  let c = @inspect.compare(shape(0), shape(2))
  assert_eq(c.regions.length(), 1)
  let r = c.regions[0]
  assert_true(!r.in_first)
  close(r.volume, 60.0)
  close(r.most, 2.0)
  // The boss's top and sides, not the top it stands on.
  let (a, b) = c.faces_to_show(r)
  assert_eq((a.length(), b.length()), (0, 5))
}

///|
test "a hole moved 2 mm leaves two crescents" {
  let s = steps()
  s.plate("Before", 0.0, 2.5, Some((20.0, 15.0, 5.0)))
  s.plate("After", 0.0, 2.5, Some((22.0, 15.0, 5.0)))
  let bodies = s.model().bodies()
  guard bodies[0].brep is Some(a) && bodies[1].brep is Some(b) else {
    fail("no bodies")
  }
  let c = @inspect.compare(a, b)
  assert_eq(c.regions.length(), 2)
  for r in c.regions {
    assert_eq(how(r), "cut")
    close(r.volume, 24.31634, by=1.0e-4)
    close(r.centre.y, 15.0)
    close(r.centre.z, 1.25)
    // What only the first has is where the hole of the second is.
    if r.in_first {
      assert_true(r.centre.x > 21.5)
    } else {
      assert_true(r.centre.x < 20.5)
    }
  }
  assert_true(c.regions[0].in_first != c.regions[1].in_first)
}

///|
test "a rounded body is the same as itself" {
  let ball = @primitives.make_sphere(@values.vec3(1.0, 2.0, 3.0), 7.0).brep
  let c = @inspect.compare(ball, ball)
  assert_eq(c.regions.length(), 0)
  // Another a hair larger agrees within the tolerance, one larger still does not.
  let near = @primitives.make_sphere(@values.vec3(1.0, 2.0, 3.0), 7.005).brep
  assert_eq(@inspect.compare(ball, near).regions.length(), 0)
  let more = @primitives.make_sphere(@values.vec3(1.0, 2.0, 3.0), 7.05).brep
  let c = @inspect.compare(ball, more)
  assert_true(c.regions.length() == 1 && !c.regions[0].in_first)
  let shell = 4.0 / 3.0 * pi * (7.05 * 7.05 * 7.05 - 7.0 * 7.0 * 7.0)
  close(c.regions[0].volume, shell, by=1.0e-4 * shell)
}
