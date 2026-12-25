// The numbers wanted are those of the tests of crates/engine/src/cmd/surface_analysis.rs.

///|
fn block_at(corner : @values.Vec3, size : @values.Vec3) -> @brep.Brep raise {
  @primitives.make_box(corner, size).brep
}

///|
fn joined(a : @brep.Brep, b : @brep.Brep, op : @boolean.Op) -> @brep.Brep raise {
  guard! @boolean.boolean(a, b, op).body is Some(body)
  body
}

///|
fn values_of(t : @inspect.Thickness) -> Array[Double] {
  t.values.filter_map(v => v)
}

///|
fn extremes(t : @inspect.Thickness) -> (Double, Double) raise {
  guard (t.thinnest(), t.thickest()) is (Some(a), Some(b)) else {
    fail("nothing was measured")
  }
  (a.thickness, b.thickness)
}

///|
test "a box is as thick as it is across, from each face" {
  let box = block_at(v3(0.0, 0.0, 0.0), v3(40.0, 20.0, 4.0))
  let t = @inspect.thickness(box)
  let all = values_of(t)
  assert_eq((t.untold, t.left, t.not_measured()), (0, 0, None))
  assert_eq(t.measured(), all.length())
  let like = (x : Double) => all.filter(t => near(t, x, 1.0e-9)).length()
  assert_true(like(4.0) > 0 && like(40.0) > 0)
  assert_eq(like(4.0) + like(20.0) + like(40.0), all.length())
  assert_eq((t.below(5.0), t.above(30.0)), (like(4.0), like(40.0)))
  guard! t.thinnest() is Some(thin)
  assert_true(near(thin.at.z, 0.0, 1.0e-9) || near(thin.at.z, 4.0, 1.0e-9))
}

///|
test "the wall beside a hole" {
  let hole = @primitives.make_cylinder(
      v3(8.0, 10.0, 0.0),
      v3(0.0, 0.0, 1.0),
      3.0,
      10.0,
    ).brep
  let plate = block_at(v3(0.0, 0.0, 0.0), v3(40.0, 20.0, 10.0))
  let t = @inspect.thickness(joined(plate, hole, Difference))
  assert_eq(t.untold, 0)
  guard! t.thinnest() is Some(thin)
  // From a point of the hole at an angle the way to the end face is 8 / cos - 3.
  let cos = (8.0 - thin.at.x) / 3.0
  assert_true(cos > 0.9396926207859084)
  assert_true(near(thin.thickness, 8.0 / cos - 3.0, 1.0e-6))
  assert_true(thin.thickness >= 5.0 - 1.0e-9 && thin.thickness < 5.5)
}

///|
test "a ball is as thick as it is wide everywhere" {
  let ball = @primitives.make_sphere(v3(1.0, 2.0, 3.0), 10.0).brep
  for gauge in [@inspect.Gauge::Ray, Ball] {
    let t = @inspect.thickness(ball, gauge~)
    assert_eq(t.untold, 0)
    assert_true(t.measured() > 0)
    assert_true(values_of(t).iter().all(t => near(t, 20.0, 1.0e-5)))
  }
}

///|
fn tube() -> @brep.Brep raise {
  let rod = (radius : Double) => {
    @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      radius,
      30.0,
    ).brep
  }
  joined(rod(10.0), rod(8.0), Difference)
}

///|
test "a tube reads its wall, and its length along the rims" {
  let t = @inspect.thickness(tube())
  assert_eq(t.untold, 0)
  assert_true(
    values_of(t).iter().all(t => near(t, 2.0, 1.0e-6) || near(t, 30.0, 1.0e-6)),
  )
  assert_true(near(extremes(t).0, 2.0, 1.0e-6))
}

///|
test "a ring is as thick as its tube" {
  let ring = @primitives.make_torus(v3(0.0, 0.0, 0.0), 20.0, 4.0).brep
  let t = @inspect.thickness(ring, gauge=Ball)
  assert_eq(t.untold, 0)
  assert_true(values_of(t).iter().all(t => near(t, 8.0, 1.0e-5)))
}

///|
test "each face with thin points, the thinnest first" {
  let rod = (x : Double, radius : Double, height : Double) => {
    @primitives.make_cylinder(
      v3(x, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      radius,
      height,
    ).brep
  }
  let slug = joined(rod(0.0, 10.0, 10.0), rod(5.0, 2.0, 9.5), Difference)
  let slug = joined(slug, rod(-5.0, 2.0, 9.9), Difference)
  let t = @inspect.thickness(slug)
  let thin = t.thin_faces(1.0)
  assert_eq(thin.fold(init=0, (n, f) => n + f.1), t.below(1.0))
  for i in 1..<thin.length() {
    assert_true(thin[i - 1].0.thickness <= thin[i].0.thickness)
  }
  for want in [(0.1, -5.0, 9.9), (0.5, 5.0, 9.5)] {
    let (thickness, x, z) = want
    assert_true(
      thin
      .iter()
      .any(f => {
        near(f.0.thickness, thickness, 1.0e-6) &&
        near(f.0.at.z, z, 1.0e-6) &&
        (f.0.at.x - x).abs() <= 2.0 + 1.0e-6
      }),
    )
  }
  assert_true(t.thin_faces(0.05).is_empty())
}

///|
test "a margin leaves out the points beside sharp edges" {
  let box = block_at(v3(0.0, 0.0, 0.0), v3(40.0, 20.0, 4.0))
  for gauge in [@inspect.Gauge::Ray, Ball] {
    let t = @inspect.thickness(box, gauge~, margin=3.0)
    let left_out = t.near_edge.filter(x => x).length()
    assert_true(left_out > 0 && t.measured() > 0)
    assert_eq(left_out + t.measured(), t.places.length())
    for i, p in t.places {
      let inside = (x : Double, w : Double) => if x < w - x { x } else { w - x }
      let sides = [inside(p.0.x, 40.0), inside(p.0.y, 20.0), inside(p.0.z, 4.0)]
      sides.sort()
      let from_edge = (sides[0] * sides[0] + sides[1] * sides[1]).sqrt()
      assert_eq(t.near_edge[i], from_edge <= 3.0 + 1.0e-9)
      assert_eq(t.shades()[i] is None, t.near_edge[i])
    }
    assert_true(values_of(t).iter().all(t => near(t, 4.0, 1.0e-4)))
  }
}

///|
test "balls in a plate are no larger than it is thick, and none fits in its corners" {
  let box = block_at(v3(0.0, 0.0, 0.0), v3(40.0, 20.0, 4.0))
  let t = @inspect.thickness(box, gauge=Ball)
  assert_eq((t.untold, t.left), (0, 0))
  let (least, most) = extremes(t)
  assert_eq(least, 0.0)
  assert_true(near(most, 4.0, 1.0e-4))
  guard! t.thickest() is Some({ centre: Some(centre), .. })
  assert_true(near(centre.z, 2.0, 1.0e-4))
}

///|
test "the largest ball sits where a rib or a boss meets a wall" {
  let plate = block_at(v3(-15.0, -10.0, 0.0), v3(30.0, 20.0, 2.0))
  let rib = block_at(v3(-1.0, -10.0, 2.0), v3(2.0, 20.0, 8.0))
  let tee = joined(plate, rib, Union)
  // Under the middle of the rib it touches both of its corners: 2.5 across.
  let most = extremes(@inspect.thickness(tee, gauge=Ball)).1
  assert_true(most > 2.05 && most <= 2.5 + 1.0e-3)
  let wall = block_at(v3(-15.0, -15.0, 0.0), v3(30.0, 30.0, 2.0))
  let boss = @primitives.make_cylinder(
      v3(0.0, 0.0, 2.0),
      v3(0.0, 0.0, 1.0),
      3.0,
      8.0,
    ).brep
  let most = extremes(@inspect.thickness(joined(wall, boss, Union), gauge=Ball)).1
  assert_true(most > 3.0 && most <= 6.5 + 1.0e-2)
  // With its corners rounded by 1 it is 3 across.
  let picks = @dress.EdgePicks::at([v3(-1.0, 0.0, 2.0), v3(1.0, 0.0, 2.0)])
  let round = @dress.fillet(tee, picks, 1.0).body
  let most = extremes(@inspect.thickness(round, gauge=Ball)).1
  assert_true(most > 2.75 && most <= 3.0 + 2.0e-2)
}

///|
test "the largest ball in a corner rounded inside" {
  let floor = block_at(v3(0.0, -10.0, 0.0), v3(20.0, 20.0, 2.0))
  let wall = block_at(v3(0.0, -10.0, 2.0), v3(2.0, 20.0, 18.0))
  let picks = @dress.EdgePicks::at([v3(2.0, 0.0, 2.0)])
  let body = @dress.fillet(joined(floor, wall, Union), picks, 1.0).body
  guard! @inspect.thickness(body, gauge=Ball).thickest() is Some(most)
  assert_true(most.thickness > 2.3 && most.thickness <= 2.7 + 2.0e-2)
  guard! most.centre is Some(centre)
  assert_true(centre.x < 3.0 && centre.z < 3.0)
}

///|
test "every face of rounded plates has a measured point" {
  let plate = block_at(v3(0.0, 0.0, 0.0), v3(30.0, 20.0, 10.0))
  let hole = @primitives.make_cylinder(
      v3(15.0, 10.0, 0.0),
      v3(0.0, 0.0, 1.0),
      3.0,
      10.0,
    ).brep
  let picks = @dress.EdgePicks::at([
    v3(0.0, 0.0, 5.0),
    v3(30.0, 0.0, 5.0),
    v3(0.0, 20.0, 5.0),
    v3(30.0, 20.0, 5.0),
  ])
  let body = @dress.fillet(joined(plate, hole, Difference), picks, 2.0).body
  let t = @inspect.thickness(body)
  assert_eq((t.untold, t.left), (0, 0))
  let diagonal = 1400.0.sqrt()
  assert_true(values_of(t).iter().all(t => t > 0.0 && t <= diagonal + 1.0e-6))
}

///|
test "at a knife edge nothing is told" {
  // A wedge of 30°: straight in from its tip leads out at once.
  let wedge = @extrude.extrude_region(
      { origin: v3(0.0, 0.0, 0.0), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 0.0, 1.0), },
      {
        outer: @values.Loop2::polygon([
          @values.vec2(0.0, 0.0),
          @values.vec2(20.0, 0.0),
          @values.vec2(20.0, 11.547005383792516),
        ]),
        holes: [],
      },
      0.0,
      10.0,
    ).brep
  let t = @inspect.thickness(wedge)
  assert_true(t.untold > 0)
  assert_true(t.not_measured() is Some(_))
  for i, v in t.values {
    let (p, _) = t.places[i]
    if p.x < 1.0e-9 {
      assert_true(v is None || near(v.unwrap_or(0.0), 10.0, 1.0e-9))
    }
  }
}

///|
test "the thickness of a design's bodies" {
  let model = opened(
    "\"features\":[\{boxed(1, "\"0\",\"0\",\"0\"", "10,10,5", 0)},\{boxed(2, "\"0\",\"20\",\"0\"", "8,10,2", 0)}]",
  )
  let (bodies, past) = @inspect.thicknesses(model)
  assert_true(past.is_empty())
  let said = bodies.map(b => {
    (b.title, b.why, b.found.map(f => f.thinnest().map(p => p.thickness)))
  })
  debug_inspect(
    said,
    content=(
      #|[("Body1", None, Some(Some(5))), ("Body2", None, Some(Some(2)))]
    ),
  )
  for
    wrong in [
      () => @inspect.thicknesses(model, margin=-1.0),
      () => @inspect.thicknesses(model, margin=1.0e7),
    ] {
    let refused = try wrong() catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
  }
}

///|
test "a ball fits behind every point of a rounded corner" {
  // The corner is an eighth of a ball, in whose middle every way is as near.
  let box = block_at(v3(0.0, 0.0, 0.0), v3(20.0, 14.0, 9.0))
  let picks = @dress.EdgePicks::at([
    v3(0.0, 0.0, 4.5),
    v3(10.0, 0.0, 0.0),
    v3(0.0, 7.0, 0.0),
  ])
  let body = @dress.fillet(box, picks, 3.0).body
  let t = @inspect.thickness(body, gauge=Ball)
  assert_eq((t.untold, t.left), (0, 0))
  for i, v in t.values {
    let (p, _) = t.places[i]
    if p.x < 3.0 - 1.0e-6 && p.y < 3.0 - 1.0e-6 && p.z < 3.0 - 1.0e-6 {
      guard! v is Some(v)
      assert_true(near(v, 6.0, 1.0e-3))
    }
  }
}
