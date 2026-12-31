// Ported from the tests in `solidcore/crates/cad-geom/src/ribbon.rs`.

///|
/// 20 mm along X, a quarter turn of radius 5 to Y, and 20 mm along Y.
fn corner() -> Array[@geom.PathSpan] {
  [
    Line(a=at(0, 0, 0), b=at(20, 0, 0)),
    Arc(a=at(20, 0, 0), center=at(20, 5, 0), axis=at(0, 0, 1), angle=PI / 2.0),
    Line(a=at(25, 5, 0), b=at(25, 25, 0)),
  ]
}

///|
fn refused_lay(
  path : Array[@geom.PathSpan],
  holds : Array[@cables.Hold],
) -> @cables.RibbonError? {
  let _ = @cables.lay(path, holds) catch { e => return Some(e) }
  None
}

///|
test "a ribbon takes a corner flat when its face looks into the bend" {
  let laid = @cables.lay(corner(), [
    Joint(span=0, normal=at(0, 1, 0)),
    Arc(span=1, normal=None),
  ])
  guard! laid.bends is [bend]
  near(bend.edgewise, 0.0, by=1.0e-9)
  near(bend.radius, 5.0, by=1.0e-9)
  assert_false(laid.twisted())
  let end = laid.station(2, 1.0).unwrap()
  near(end.normal.x.abs(), 1.0, by=1.0e-9)
  near(end.width.z.abs(), 1.0, by=1.0e-9)
}

///|
test "a ribbon on its edge bends edgewise" {
  let on_edge = @cables.lay(corner(), [
    Joint(span=0, normal=at(0, 0, 1)),
    Arc(span=1, normal=Some(at(0, 0, 1))),
  ])
  near(on_edge.bends[0].edgewise, PI / 2.0, by=1.0e-9)
  // Held halfway to the inside of the bend.
  let k = 1.0 / 2.0.sqrt()
  let leaning = @cables.lay(corner(), [Arc(span=1, normal=Some(at(-k, k, 1)))])
  near(leaning.bends[0].edgewise, PI / 4.0, by=1.0e-9)
}

///|
test "a twist is spread evenly" {
  let laid = @cables.lay([Line(a=at(0, 0, 0), b=at(40, 0, 0))], [
    Joint(span=0, normal=at(0, 0, 1)),
    Joint(span=1, normal=at(0, 1, 0)),
  ])
  guard! laid.twists is [twist]
  near(twist.angle.abs(), PI / 2.0, by=1.0e-9)
  near(twist.length, 40.0, by=1.0e-9)
  let quarter = laid.station(0, 0.25).unwrap()
  near(quarter.normal.z, @det.cos(PI / 8.0), by=1.0e-9)
  near(quarter.normal.y.abs(), @det.sin(PI / 8.0), by=1.0e-9)
  assert_eq(laid.stations(PI / 18.0, 100.0).unwrap().length(), 10)
  assert_eq(laid.stations(PI / 18.0, 2.0).unwrap().length(), 21)
  assert_true(laid.stations(PI / 18.0, 1.0e-9) is None)
  assert_true(laid.stations(0.0, 1.0) is None)
}

///|
test "an arc of a negative angle lays as the one about the opposite axis" {
  let line = @geom.PathSpan::Line(a=at(0, -5, 0), b=at(-20, -5, 0))
  let along = (z : Double, angle : Double) => {
    @cables.lay(
      [Arc(a=at(5, 0, 0), center=at(0, 0, 0), axis=at(0, 0, z), angle~), line],
      [Joint(span=0, normal=at(0, 0, 1))],
    )
    .station(1, 1.0)
    .unwrap()
  }
  let a = along(1, -PI / 2.0)
  near(dist(a.normal, along(-1, PI / 2.0).normal), 0.0, by=1.0e-9)
  near(a.tangent.x, -1.0, by=1.0e-9)
}

///|
test "holds at one place must agree" {
  let path : Array[@geom.PathSpan] = [Line(a=at(0, 0, 0), b=at(40, 0, 0))]
  let start = (normal : @values.Vec3) => @cables.Hold::Joint(span=0, normal~)
  let end = @cables.Hold::Joint(span=1, normal=at(0, 1, 0))
  assert_eq(
    refused_lay(path, [start(at(0, 0, 1)), start(at(0, 1, 0)), end]),
    Some(Conflicting(1)),
  )
  let agreeing = @cables.lay(path, [start(at(0, 0, 1)), start(at(0, 0, 2)), end])
  assert_eq(agreeing.twists.length(), 1)
}

///|
test "a ribbon needs a hold and a normal across the path" {
  let path = corner()
  assert_eq(refused_lay(path, []), Some(Unheld))
  assert_eq(
    refused_lay(path, [Joint(span=0, normal=at(1, 0, 0))]),
    Some(AlongPath(0)),
  )
  assert_eq(refused_lay(path, [Arc(span=0, normal=None)]), Some(NoPath))
  assert_eq(refused_lay([], [Joint(span=0, normal=at(0, 0, 1))]), Some(NoPath))
  for span in [-1, 4] {
    assert_eq(
      refused_lay(path, [Joint(span~, normal=at(0, 0, 1))]),
      Some(NoPath),
    )
  }
  assert_eq(refused_lay(path, [Arc(span=-1, normal=None)]), Some(NoPath))
}

///|
test "a ribbon across a corner too shallow for an arc" {
  let pose = [at(0, 0, 0), at(10, 0, 0), at(20, 1.0e-8, 0)]
  let z = Some(at(0, 0, 1))
  let laid = @cables.laid_ribbon(pose, [(1, 1000.0)], [z, None, z])
  assert_true(laid.arcs.is_empty() && laid.lay.bends.is_empty())
  assert_false(laid.lay.twisted())
}

///|
test "a flat cable along a route" {
  let pose = [at(0, 0, 0), at(20, 0, 0), at(20, 20, 0)]
  let laid = @cables.laid_ribbon(pose, [(1, 5.0)], [
    Some(at(0, 0, 1)),
    None,
    None,
  ])
  assert_eq((laid.holds, laid.arcs), ([0, 1], [(1, 1)]))
  // Flat on the bend from standing across it: a quarter turn.
  near(laid.lay.twists[0].angle.abs(), PI / 2.0, by=1.0e-9)
  let why = (corners : Array[(Int32, Double)], normals : Array[@values.Vec3?]) => {
    let _ = @cables.laid_ribbon(pose, corners, normals) catch {
      e => return Some(e)
    }
    None
  }
  assert_eq(why([(1, 5.0)], [None, None]), Some(Laid(NoRoute)))
  assert_eq(why([], [None, None, None]), Some(Laid(Sharp(1))))
  assert_eq(
    why([(1, 5.0)], [None, None, Some(at(0, 1, 0))]),
    Some(NormalAlong(2)),
  )
  let straight = [at(0, 0, 0), at(20, 0, 0)]
  let _ = @cables.laid_ribbon(straight, [], [None, None]) catch {
    e => {
      assert_eq(e, NoFace)
      return
    }
  }
  fail("nothing holds its face")
}
