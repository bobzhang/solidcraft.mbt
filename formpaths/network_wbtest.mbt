// Ported from solidcore/crates/solidcore-forms/src/form_pipe.rs,
// solidcore/crates/solidcore-ops/src/form_pipe.rs and crates/doc/src/forms.rs; the networks with
// their counts are worked out by hand.

///|
let zero : @values.Vec3 = @values.vec3(0, 0, 0)

///|
let ex : @values.Vec3 = @values.vec3(1, 0, 0)

///|
let ey : @values.Vec3 = @values.vec3(0, 1, 0)

///|
fn why(f : () -> Unit raise @forms.FormError) -> String {
  try f() catch {
    FormError(why) => why
  } noraise {
    _ => "nothing refused"
  }
}

///|
fn refused_with(f : () -> Unit raise @forms.FormError, words : String) -> Bool {
  let said = why(f)
  if !said.contains(words) {
    println("\{said} ... instead of ... \{words}")
  }
  said.contains(words)
}

///|
test "a network joins ends within the tolerance in a stable order" {
  let (paths, nodes, ends) = prepared([
    [zero, zero, ex],
    [ex + ey.scale(JOIN_TOLERANCE * 0.5), ex + ey],
  ])
  assert_true(nodes == [zero, ex, ex + ey])
  assert_true(ends == [(0, 1), (1, 2)])
  assert_true(paths[0] == [zero, ex] && paths[1][0] == ex)
  let (_, _, ends) = prepared([[zero, ex, zero]])
  assert_true(ends == [(0, 0)])
  assert_true(
    refused_with(() => ignore(prepared([[zero, zero]])), "positive length"),
  )
  assert_true(
    refused_with(
      () => ignore(prepared([[zero, @values.vec3(@double.not_a_number, 0, 0)]])),
      "finite and bounded",
    ),
  )
}

///|
test "stations follow the way of each curve, and a cut goes along the path" {
  let a = [zero, ex]
  let b = [ex.scale(10), ex]
  let path = stations([(a, true), (b, false)], 3, 1)
  assert_eq(path.length(), 7)
  assert_true(path[1] == ex && path[6] == ex.scale(10))
  assert_true(
    trimmed([zero, ex, ex + ey], 0.5, 0.25) ==
    [ex.scale(0.5), ex, ex + ey.scale(0.75)],
  )
  assert_true(
    refused_with(
      () => ignore(trimmed(a, 0.7, 0.3)),
      "too short for this diameter",
    ),
  )
}

///|
test "branches keep clear of one another by their angle" {
  let kept = clearance([(zero, ex, 2.0), (zero, ey, 1.0)])
  assert_true((kept - 2.2 * 0.75 * 2.0.sqrt()).abs() < 1.0e-12)
  assert_true(
    why(() => {
      ignore(clearance([(zero, ex, 2.0), (zero, ex + ey.scale(0.01), 1.0)]))
    }) !=
    "nothing refused",
  )
  assert_true(
    refused_with(
      () => ignore(clearance(Array::make(7, (zero, ex, 1.0)))),
      "at most six branches",
    ),
  )
}

///|
fn edge(key : String, points : Array[(Double, Double)]) -> Edge {
  { key, points: points.map(at => p(at.0, at.1)), }
}

///|
fn round(diameter : Double) -> @forms.PipeSettings {
  { diameter, section_density: 1, path_samples: 3, overrides: Map([]), }
}

///|
/// How often every edge of the cage is used, and the volume within it.
fn cage_volume(cage : @forms.Cage) -> Double {
  let mut sum = 0.0
  for face in cage.faces {
    let a = cage.points[face[0]]
    for i in 1..<(face.length() - 1) {
      sum += a.dot(cage.points[face[i]].cross(cage.points[face[i + 1]]))
    }
  }
  sum / 6.0
}

///|
test "a network has chains between its junctions, named whatever the order" {
  // Two curves on end, one of them drawn the other way, and two more from where they end.
  let edges = [
    edge("b", [(20, 0), (10, 0)]),
    edge("a", [(0, 0), (10, 0)]),
    edge("cc", [(20, 0), (30, 10)]),
    edge("d", [(20, 0), (30, -10)]),
  ]
  let network = Network::new(edges)
  assert_true(
    network.chains.map(chain => chain.key) == ["1:a|1:b", "1:d", "2:cc"],
  )
  let long = network.chains[0]
  assert_false(long.closed)
  assert_true(network.degree.iter().filter(n => n == 3).count() == 1)
  let other = Network::new(edges.rev())
  assert_true(other.chains.map(c => c.key) == network.chains.map(c => c.key))
  let (cage, segments) = network.pipe(round(2))
  let (again, _) = other.pipe(round(2))
  assert_true(cage == again)
  assert_true(cage.boundary_loops().is_empty() && cage_volume(cage) > 0.0)
  assert_true(segments.map(s => s.key) == ["1:a|1:b", "1:d", "2:cc"])
  // Every face of a segment is named once, and the junction's come after them.
  assert_eq(segments[0].faces.0, 0)
  assert_eq(segments[1].faces.0, segments[0].faces.1)
  assert_eq(segments[2].faces.0, segments[1].faces.1)
  assert_true(segments[2].faces.1 <= cage.faces.length())
}

///|
test "a segment takes its own diameter and stations" {
  let network = Network::new([
    edge("a", [(0, 0), (20, 0)]),
    edge("b", [(0, 0), (-20, 0)]),
    edge("c", [(0, 0), (0, 20)]),
  ])
  let settings = {
    ..round(2),
    overrides: Map([("1:c", { diameter: Some(4.0), samples: Some(5), })]),
  }
  let (cage, segments) = network.pipe(settings)
  assert_true(segments.map(s => s.diameter) == [2.0, 2.0, 4.0])
  assert_true(segments.map(s => s.samples) == [3, 3, 5])
  assert_true(cage.boundary_loops().is_empty())
  assert_true(cage_volume(cage) > cage_volume(network.pipe(round(2)).0))
}

///|
test "a closed path makes a ring" {
  let network = Network::new([
    edge("s", [(0, 0), (20, 0), (20, 20), (0, 20), (0, 0)]),
  ])
  assert_true(network.chains[0].closed)
  let (cage, _) = network.pipe(round(2))
  // Three stations at least, and no ends.
  assert_eq(cage.points.length(), cage.faces.length())
  assert_true(cage.boundary_loops().is_empty())
}

///|
test "a network is refused in words" {
  let line = edge("a", [(0, 0), (1, 0)])
  for
    wrong in [
      [],
      [{ ..line, key: "", }],
      [{ ..line, key: "a\u{0}", }],
      [{ ..line, points: [zero], }],
      [{ ..line, key: "a".repeat(4097), }],
      Array::makei(129, i => { ..line, key: "\{i}", }),
      [{ ..line, points: Array::make(MAX_SOURCE_POINTS + 1, zero), }],
    ] {
    assert_true(
      refused_with(
        () => ignore(Network::new(wrong)),
        "1..128 named source edges",
      ),
    )
  }
  assert_true(
    refused_with(() => ignore(Network::new([line, line])), "must be distinct"),
  )
  let star = Array::makei(7, i => edge("\{i}", [(0, 0), (10, i.to_double())]))
  assert_true(
    refused_with(() => ignore(Network::new(star)), "at most six branches"),
  )
  let short = Network::new([
    edge("a", [(0, 0), (1, 0)]),
    edge("b", [(0, 0), (-1, 0)]),
    edge("c", [(0, 0), (0, 1)]),
  ])
  assert_true(
    refused_with(
      () => ignore(short.pipe(round(10))),
      "too short for this diameter",
    ),
  )
}

///|
test "a pipe follows the curves of a sketch" {
  let sketch = @sketch.Sketch::new()
  for
    line in [
      ("a", @values.vec2(20, 0)),
      ("b", @values.vec2(-20, 0)),
      ("c", @values.vec2(0, 20)),
    ] {
    sketch.add_line(@values.vec2(0, 0), line.1, id=line.0) |> ignore
  }
  guard sketch_source(sketch, 7, []) is Sketch(sketch=7, curves~) else {
    fail("no source")
  }
  assert_true(curves == ["a", "b", "c"])
  let made = () => {
    sketch_path(sketch, @values.plane_xy, 7, curves).pipe(round(2))
  }
  let (first, segments) = made()
  assert_true(segments.map(s => s.key) == ["4:s7:a", "4:s7:b", "4:s7:c"])
  assert_false(first.points.iter().any(p => p.x > 34.9))
  guard sketch.curves[0].kind is Line(b~, ..) else { fail("no line") }
  sketch.points[b].pos = @values.vec2(35, 0)
  assert_true(made().0.points.iter().any(p => p.x > 34.9))
  assert_true(
    refused_with(
      () => ignore(sketch_path(sketch, @values.plane_xy, 7, ["x"])),
      "curve `x` is missing",
    ),
  )
}
