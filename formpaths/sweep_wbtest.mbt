// Ported from the tests of pipes in crates/doc/src/forms.rs.

///|
/// The corners, edges and faces of a closed cage: 2 for a ball, 0 for a ring.
fn characteristic(cage : @forms.Cage) -> Int32 raise @forms.FormError {
  cage.points.length() - cage.edges().length() + cage.faces.length()
}

///|
/// The cage of one sampled path with both ends closed or open.
fn swept(
  points : Array[@values.Vec3],
  radius : Double,
  density : Int32,
  closed : Bool,
  capped : (Bool, Bool),
) -> @forms.Cage raise @forms.FormError {
  let sweep = tube(points, radius, density, closed, capped.0, capped.1)
  let cage = @forms.Cage::new(sweep.points, sweep.faces)
  cage.validate()
  cage
}

///|
/// A closed curve that is not in a plane.
fn wavy(n : Int32, r : Double) -> Array[@values.Vec3] {
  let points = Array::makei(n, i => {
    let a = @values.TAU * i.to_double() / n.to_double()
    xyz(r * @det.cos(a), r * @det.sin(a), @det.sin(2.0 * a))
  })
  points.push(points[0])
  points
}

///|
test "sweeps have caps of quads, and frames that close out of a plane" {
  let open = [zero, xyz(0, 0, 5), xyz(3, 0, 10)]
  for density in [1, 2, 3] {
    let cage = swept(open, 0.8, density, false, (true, true))
    assert_true(cage.boundary_loops().is_empty())
    assert_true(cage.faces.iter().all(face => face.length() == 4))
    assert_eq(cage.faces.length(), 16 * density + 8 * density * density)
    assert_true(cage_volume(cage) > 0.1)
    let one_end = swept(open, 0.8, density, false, (false, true))
    let loops = one_end.boundary_loops()
    assert_true(loops.length() == 1 && loops[0].length() == 8 * density)
  }
  let cage = swept(wavy(32, 8), 0.5, 2, true, (false, false))
  assert_true(cage.boundary_loops().is_empty())
  assert_eq(cage.faces.length(), 32 * 16)
  let back = [zero, ex, zero]
  for
    wrong in [
      (open, @double.not_a_number, 1, false),
      (open, 0.5, 13, false),
      (open, 0.5, 0, false),
      (back, 0.5, 1, false),
      (back, 0.5, 1, true),
      (open, 0.5, 1, true),
    ] {
    let (points, radius, density, closed) = wrong
    assert_true(
      why(() => {
        swept(points, radius, density, closed, (!closed, !closed)) |> ignore
      }) !=
      "nothing refused",
    )
  }
}

///|
fn star(directions : Array[@values.Vec3], length : Double) -> Array[Edge] {
  directions.mapi((i, d) => {
    key: "edge\{i}",
    points: [zero, d.scale(length)],
  })
}

///|
test "junctions of three to six branches share their rims" {
  let ez = xyz(0, 0, 1)
  let axes = [ex, -ex, ey, -ey, ez, -ez]
  let h = 0.866025403784
  for
    directions in [
      [ex, xyz(-0.5, h, 0), xyz(-0.5, -h, 0)],
      [ex, -ex, ey],
      [ex, ey, ez],
      axes[:4].to_owned(),
      axes[:5].to_owned(),
      axes,
    ] {
    let network = Network::new(star(directions, 20))
    let (cage, segments) = network.pipe({
      ..round(2),
      overrides: Map([
        (network.chains[0].key, { diameter: Some(3.0), samples: Some(5), }),
      ]),
    })
    assert_true(cage.faces.iter().all(face => face.length() == 4))
    assert_true(cage.boundary_loops().is_empty())
    assert_eq(characteristic(cage), 2)
    assert_true(cage_volume(cage) > 0.0)
    assert_true(segments[0].diameter == 3.0 && segments[0].samples == 5)
    assert_eq(segments.length(), directions.length())
  }
  let short = Network::new(star([ex, ey, ez], 1))
  assert_true(why(() => ignore(short.pipe(round(10)))) != "nothing refused")
  assert_true(
    why(() => ignore(short.pipe(round(@double.infinity)))) != "nothing refused",
  )
}

///|
test "chains share out their intervals by length" {
  let network = Network::new([
    edge("a", [(0, 0), (1, 0)]),
    edge("b", [(1, 0), (11, 0)]),
    edge("c", [(11, 0), (111, 0)]),
  ])
  let (_, segments) = network.pipe(round(1))
  let path = segments[0].path
  // The short curves have one interval each and the long one seven.
  assert_eq(path.length(), 10)
  assert_true(path[1] == p(1, 0) && path[2] == p(11, 0))
  let circle = Array::makei(17, i => {
    round_at(1, @values.TAU * (i % 16).to_double() / 16.0)
  })
  let closed = Network::new([{ key: "circle", points: circle, }])
  assert_true(closed.chains[0].closed)
  let (_, segments) = closed.pipe({ ..round(0.2), path_samples: 1, })
  assert_eq(segments[0].path.length(), 4)
}

///|
test "pipes finish as closed bodies at junctions and on closed paths" {
  let h = 0.866025403784
  let ring = { key: "closed", points: wavy(24, 10), }
  for
    made in [
      (star([ex, -ex, ey], 20), round(2)),
      (star([ex, xyz(-0.5, h, 0), xyz(-0.5, -h, 0)], 20), round(2)),
      ([ring], { ..round(1), path_samples: 16, }),
    ] {
    let (cage, _) = Network::new(made.0).pipe(made.1)
    let pipe : @forms.Pipe = {
      source: Sketch(sketch=1, curves=["a"]),
      settings: made.1,
      follow_path: true,
      extrude: None,
    }
    let definition = @forms.Definition::of_pipe(
      pipe,
      cage,
      @forms.Placement::new(),
      made.1.diameter,
    )
    let body = @formsteps.convert(definition, 0.05)
    assert_true(body.solid)
  }
}
