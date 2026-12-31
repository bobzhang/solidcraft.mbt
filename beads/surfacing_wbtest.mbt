// The original's tests of surfacing, with their numbers
// (`crates/feature-weld/src/weld_surfacing_tests.rs`). Regions aren't here: no weld asks for one.

///|
let top_point : Vec3 = vec3(20.0, 12.5, 10.0)

///|
fn slab() -> Part raise {
  cuboid(vec3(0.0, 0.0, 0.0), vec3(40.0, 25.0, 10.0))
}

///|
fn near(body : Part, want : Double) -> Unit raise {
  is_volume(body, want)
  assert_true((volume(body) - want).abs() <= 1.0e-9 * want)
}

///|
test "a layer on a flat face, square and rounded" {
  let (square, _) = surfacing(slab(), [top_point], 3.0, 1, false, None)
  near(square[0], 40.0 * 25.0 * 3.0)
  let (lo, hi) = square[0].bounds()
  assert_true(like(lo.z, 10.0) && like(hi.z, 13.0))
  let (round, notices) = surfacing(slab(), [top_point], 3.0, 1, true, None)
  assert_true(notices.is_empty())
  let r = 3.0
  near(
    round[0],
    (40.0 - 2.0 * r) * (25.0 - 2.0 * r) * r +
    2.0 * (40.0 - 2.0 * r + 25.0 - 2.0 * r) * (PI * r * r / 4.0) +
    4.0 * (2.0 * r * r * r / 3.0),
  )
}

///|
test "two layers are two bodies, the outer one rounded along its top" {
  let (square, _) = surfacing(slab(), [top_point], 2.0, 2, false, None)
  assert_eq(square.length(), 2)
  for layer in square {
    near(layer, 40.0 * 25.0 * 2.0)
  }
  let (lo, hi) = square[1].bounds()
  assert_true(like(lo.z, 12.0) && like(hi.z, 14.0))
  let (round, _) = surfacing(slab(), [top_point], 2.0, 2, true, None)
  near(round[0], 40.0 * 25.0 * 2.0)
  let (l, w, r) = (40.0, 25.0, 2.0)
  let whole = l * w * 4.0 -
    2.0 * (l - 2.0 * r + w - 2.0 * r) * (1.0 - PI / 4.0) * r * r -
    4.0 * (r * r * r / 3.0)
  near(round[1], whole - l * w * 2.0)
  let hit = round[1].hits(vec3(50.0, 24.8, 12.02), vec3(-1.0, 0.0, 0.0))[0]
  assert_true(hit.distance < 10.01)
}

///|
test "a shaft, a bore, and a bore the layer closes" {
  let shaft = column(vec3(0.0, 0.0, 0.0), up_z, 4.0, 0.0, 20.0)
  let on = (part : Part, r : Double, t : Double) => {
    surfacing(part, [vec3(r, 0.0, 10.0)], t, 1, false, None).0[0]
  }
  near(on(shaft, 4.0, 2.0), PI * (36.0 - 16.0) * 20.0)
  let bored = (r : Double) => {
    less(
      cuboid(vec3(-10.0, -10.0, 0.0), vec3(10.0, 10.0, 20.0)),
      column(vec3(0.0, 0.0, 0.0), up_z, r, -1.0, 21.0),
    )
  }
  near(on(bored(5.0), 5.0, 2.0), PI * (25.0 - 9.0) * 20.0)
  inspect(
    refusal_of(() => on(bored(2.5), 2.5, 3.0) |> ignore),
    content="layers this thick close up on the picked faces; at most 2.49 mm in all fits",
  )
}

///|
test "two faces across an edge take one layer" {
  let points = [top_point, vec3(40.0, 12.5, 5.0)]
  let (layers, _) = surfacing(slab(), points, 3.0, 1, false, None)
  near(layers[0], 40.0 * 25.0 * 3.0 + 25.0 * 10.0 * 3.0 + 3.0 * 3.0 * 25.0)
}

///|
test "bead rows lie within the layer, on one flat face with a straight edge" {
  let rows : Rows = { width: 10.0, overlap: 0.5, }
  let (layers, _) = surfacing(slab(), [top_point], 3.0, 1, true, Some(rows))
  let v = volume(layers[0])
  layers[0].brep.validate_built()
  assert_true(v > 1500.0 && v < 3000.0)
  let (lo, hi) = layers[0].bounds()
  assert_true(like(lo.z, 10.0) && hi.z <= 13.0 + 1.0e-9)
  assert_true(lo.x >= -1.0e-9 && hi.x <= 40.0 + 1.0e-9)
  let refused = (part : Part, points : Array[Vec3]) => {
    refusal_of(() => surfacing(part, points, 2.0, 1, true, Some(rows)) |> ignore)
  }
  inspect(
    refused(slab(), [top_point, vec3(40.0, 12.5, 5.0)]),
    content="bead rows are laid on one face at a time: pick one face, or use a smooth layer",
  )
  let shaft = column(vec3(0.0, 0.0, 0.0), up_z, 10.0, 0.0, 20.0)
  inspect(
    refused(shaft, [vec3(0.0, 0.0, 20.0)]),
    content="the face has no straight edge for the bead rows to run along: give their direction",
  )
  inspect(
    refused(shaft, [vec3(10.0, 0.0, 10.0)]),
    content="bead rows on a face that is not flat are not built yet: use a smooth layer there",
  )
}

///|
test "a pick beside an edge takes the face it lies on" {
  let plate = cuboid(vec3(0.0, 0.0, 0.0), vec3(100.0, 100.0, 1.0))
  let (layers, _) = surfacing(
    plate,
    [vec3(50.0, 1.0, 1.0)],
    3.0,
    1,
    false,
    None,
  )
  near(layers[0], 100.0 * 100.0 * 3.0)
}

///|
test "a layer round a shaft keeps its edges square" {
  let shaft = column(vec3(0.0, 0.0, 0.0), up_z, 6.0, 0.0, 9.0)
  let (beads, notices) = surfacing(
    shaft,
    [vec3(6.0, 0.0, 4.5)],
    2.2,
    1,
    true,
    None,
  )
  let (r, t) = (6.0, 2.2)
  let whole = @values.TAU / 2.0 * ((r + t) * (r + t) - r * r) * 9.0
  assert_true((volume(beads[0]) - whole).abs() < 1.0e-9 * whole)
  assert_true(
    notices is [EdgesSquare(why)] &&
    why.contains("is smooth: its faces meet tangentially"),
  )
}
