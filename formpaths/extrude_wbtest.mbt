// Ported from crates/feature-forms/src/profile_extrusion.rs, crates/doc/src/forms.rs and
// crates/engine/src/cmd/forms_prototype/extrude.rs.

///|
let plain : @forms.ExtrudeSettings = @forms.ExtrudeSettings::new()

///|
/// A 40 by 30 rectangle: its bottom and right sides forward, its top and left sides stored against
/// the way the chain runs.
fn sides_of_rectangle() -> Array[Edge] {
  [
    edge("a", [(0, 0), (40, 0)]),
    edge("b", [(40, 0), (40, 30)]),
    edge("c", [(0, 30), (40, 30)]),
    edge("d", [(0, 0), (0, 30)]),
  ]
}

///|
fn cage_of(
  edges : Array[Edge],
  settings : @forms.ExtrudeSettings,
  pieces~ : Map[String, Array[Piece]] = Map([]),
) -> @forms.Cage raise @forms.FormError {
  Network::new(edges).extruded(settings, pieces, 0.0, Some(xyz(0, 0, 1)))
}

///|
test "a rectangle becomes a valid cage with sharp corners and rims" {
  let cage = cage_of(sides_of_rectangle(), {
    ..plain,
    distance: 10,
    segments: 14,
  })
  // Three rings of 14 and two caps of 4 by 3 quads with 3 by 2 controls inside; four corner columns
  // over two layers and two rims of 14 edges, all fully sharp.
  assert_eq(cage.points.length(), 3 * 14 + 2 * 6)
  assert_eq(cage.faces.length(), 2 * 14 + 2 * 12)
  assert_eq(cage.edge_creases.length(), 4 * 2 + 2 * 14)
  assert_true(cage.edge_creases.iter().all(crease => crease.sharpness == 10.0))
  assert_true(cage.vertex_creases.is_empty())
  // The third side is read backwards: the ring goes on from (40, 30) to (30, 30).
  assert_true(cage.points[7] == p(40, 30) && cage.points[8] == p(30, 30))
  assert_true(cage.points.iter().all(p => p.z >= 0.0 && p.z <= 10.0))
}

///|
test "refusals name what the profile or the settings lack" {
  let edges = sides_of_rectangle()
  let says = (
    edges : Array[Edge],
    settings : @forms.ExtrudeSettings,
    words : String,
  ) => refused_with(() => ignore(cage_of(edges, settings)), words)
  assert_true(says(edges[0:3].to_owned(), plain, "leave it open"))
  let apart = edges.copy()
  apart.push(edge("e", [(90, 0), (99, 0)]))
  assert_true(says(apart, plain, "2 separate runs"))
  assert_true(
    says(edges, { ..plain, segments: 3, caps: false, }, "at least 4 segments"),
  )
  for
    wrong in [
      { ..plain, distance: 0.0, },
      { ..plain, distance: 1.0e9, },
      { ..plain, distance: @double.not_a_number, },
      { ..plain, segments: 2, },
      { ..plain, segments: 257, },
      { ..plain, layers: 0, },
      { ..plain, layers: 65, },
      { ..plain, corner_angle: 0.0, },
      { ..plain, corner_angle: 181.0, },
    ] {
    assert_true(refused_with(() => wrong.validate(), "0.001 to 10000 mm"))
    assert_true(says(edges, wrong, "0.001 to 10000 mm"))
  }
  plain.validate()
  let l = [
    edge("l", [(0, 0), (40, 0), (40, 10), (10, 10), (10, 30), (0, 30), (0, 0)]),
  ]
  assert_true(says(l, plain, "corner that turns inward"))
  let dart = [edge("dart", [(0, 0), (10, 5), (0, 10), (3, 5), (0, 0)])]
  assert_true(
    says(dart, { ..plain, segments: 4, corner_angle: 180, }, "without folding"),
  )
  // A W closed over (2, 1), read without corners: its stations are (0, 0), (2, 0) and (4, 0).
  let w = [
    edge("w", [(0, 0), (1, -2), (2, 0), (3, -2), (4, 0), (2, 1), (0, 0)]),
  ]
  let three = { ..plain, segments: 3, corner_angle: 180, caps: false, }
  assert_true(says(w, three, "fall in one line"))
  let bow_tie = [edge("bow", [(0, 0), (40, 0), (0, 20), (30, 20), (0, 0)])]
  for caps in [false, true] {
    assert_true(says(bow_tie, { ..plain, caps, }, "crosses or touches itself"))
  }
}

///|
test "a curve has corners only between its pieces" {
  // A circle of radius 10 as eight chords from (10, 0), where it heads up, as one piece.
  let points = Array::makei(9, i => round_at(10, (i % 8).to_double() * PI / 4.0))
  let octagon = [{ key: "o", points, }]
  let settings = { ..plain, segments: 8, caps: false, }
  let one : Map[String, Array[Piece]] = Map([
    ("o", [{ last: 8, leaves: ey, arrives: ey, }]),
  ])
  assert_true(cage_of(octagon, settings, pieces=one).edge_creases.is_empty())
  // As a polyline it turns by 45 degrees at eight corners: eight sharp columns over two layers.
  assert_eq(cage_of(octagon, settings).edge_creases.length(), 8 * 2)
}

///|
test "an extrusion takes a cage of at most 1875 faces" {
  let edges = sides_of_rectangle()
  assert_eq(@forms.MAX_EXTRUDED_FACES, 1875)
  let open = (segments, layers) => { ..plain, segments, layers, caps: false, }
  assert_eq(cage_of(edges, open(125, 15)).faces.length(), 1875)
  assert_true(
    refused_with(
      () => open(126, 15).validate(),
      "the sides of this extrusion have 1890 cage faces",
    ),
  )
  assert_true(
    refused_with(() => open(256, 64).validate(), "have 16384 cage faces"),
  )
  // 116 segments are 29 a side: 116 + 2 * 29 * 29. 120 segments are 30: 120 + 2 * 900.
  let square = [edge("q", [(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)])]
  let capped = segments => { ..plain, segments, layers: 1, }
  capped(120).validate()
  assert_eq(cage_of(square, capped(116)).faces.length(), 1798)
  assert_true(
    refused_with(
      () => ignore(cage_of(square, capped(120))),
      "this extrusion has 1920 cage faces",
    ),
  )
}

///|
fn reach(cage : @forms.Cage, of : (@values.Vec3) -> Double) -> (Double, Double) {
  cage.points
  .map(of)
  .fold(init=(1.0e9, -1.0e9), (range, x) => {
    (@cmp.minimum(range.0, x), @cmp.maximum(range.1, x))
  })
}

///|
test "an extrusion follows the exact circle of a sketch" {
  let sketch = @sketch.Sketch::new()
  sketch.add_circle(@values.vec2(5, 0), 10, id="rim") |> ignore
  let settings = { ..plain, distance: -4, }
  let made = () => {
    sketch_profile(sketch, @values.plane_xy, 7, ["rim"]).extruded(
      settings,
      toward=xyz(0, 0, 1),
    )
  }
  let cage = made()
  // Three rings of 16 and two caps of 4 by 4 quads with 3 by 3 controls inside.
  assert_eq(cage.points.length(), 3 * 16 + 2 * 9)
  assert_eq(cage.faces.length(), 2 * 16 + 2 * 16)
  // Against the plane's normal.
  assert_true(reach(cage, p => p.z) == (-4.0, 0.0))
  // The controls lie outside the circle they round off to: 10 * 6 / (4 + 2 cos 22.5 degrees).
  let (low, high) = reach(cage, p => p.x)
  assert_true((low + 5.26).abs() < 0.01 && (high - 15.26).abs() < 0.01)
  guard sketch.curves[0].kind is Circle(c~, ..) else { fail("no circle") }
  sketch.curves[0].kind = Circle(c~, r=20.0)
  let (low, high) = reach(made(), p => p.x)
  assert_true((low + 15.52).abs() < 0.01 && (high - 25.52).abs() < 0.01)
}

///|
test "a triangle drawn clockwise goes along the normal of its plane" {
  let sketch = @sketch.Sketch::new()
  let at = @values.vec2
  sketch.add_line(at(0, 0), at(0, 40), id="a") |> ignore
  sketch.add_line(at(0, 40), at(30, 0), id="b") |> ignore
  sketch.add_line(at(30, 0), at(0, 0), id="c") |> ignore
  let settings = { ..plain, distance: 5, segments: 6, caps: false, }
  let cage = sketch_profile(sketch, @values.plane_xy, 8, ["a", "b", "c"]).extruded(
    settings,
    toward=xyz(0, 0, 1),
  )
  assert_true(reach(cage, p => p.z) == (0.0, 5.0))
}

///|
test "an ellipse is followed within a quarter of 0.001 mm" {
  let sketch = @sketch.Sketch::new()
  let center = sketch.add_point(@values.vec2(0, 0))
  let major = sketch.add_point(@values.vec2(200, 0))
  sketch.add_curve(Ellipse(c=center, m=major, r=120), id="e") |> ignore
  let settings = {
    ..plain,
    distance: 10,
    segments: 64,
    layers: 1,
    caps: false,
  }
  let cage = sketch_profile(sketch, @values.plane_xy, 1, ["e"]).extruded(
    settings,
  )
  assert_true(cage.edge_creases.is_empty())
  for i in 0..<64 {
    let q = (cage.points[(i + 63) % 64] +
    cage.points[i].scale(4) +
    cage.points[(i + 1) % 64]).scale(1.0 / 6.0)
    let miss = q.x * q.x / 40000.0 + q.y * q.y / 14400.0 - 1.0
    let slope = (q.x * q.x / 1.6e9 + q.y * q.y / 2.0736e8).sqrt()
    assert_true(miss.abs() / (2.0 * slope) < 0.0003)
  }
}

///|
test "curves that make no profile are refused in words" {
  let sketch = @sketch.Sketch::new()
  let at = @values.vec2
  sketch.add_line(at(0, 0), at(20, 0), id="a") |> ignore
  sketch.add_line(at(20, 0), at(20, 10), id="b") |> ignore
  sketch.add_circle(at(50, 0), 10, id="outer") |> ignore
  sketch.add_circle(at(50, 0), 4, id="inner") |> ignore
  sketch.add_line(at(20, 0), at(40, 0), id="c") |> ignore
  sketch.add_circle(at(2.0e5, 0), 4, id="far") |> ignore
  let says = (names : Array[String], words : String) => {
    refused_with(
      () => {
        sketch_profile(sketch, @values.plane_xy, 1, names).extruded(plain)
        |> ignore
      },
      words,
    )
  }
  assert_true(says(["a", "b"], "leave it open"))
  assert_true(says(["outer", "inner"], "2 separate runs"))
  assert_true(says(["a", "b", "outer", "inner"], "3 separate runs"))
  assert_true(says(["a", "b", "c"], "3 ends of these curves meet in one point"))
  assert_true(says(["far"], "further than 100000 mm"))
  assert_true(says(["gone"], "is missing from its sketch"))
  assert_true(
    refused_with(
      () => edge_profile([("e", [Line(a=zero, b=zero)])]) |> ignore,
      "has no length",
    ),
  )
}
