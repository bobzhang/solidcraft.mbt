// Expected controls, counts and volumes are worked out by hand in each test.
// Ported from solidcore/crates/cad-geom/src/cage_profile/tests.rs.

///|
const PI : Double = 3.141592653589793

///|
fn p(x : Double, y : Double) -> @values.Vec3 {
  @values.vec3(x, y, 0)
}

///|
fn xyz(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn near(a : @values.Vec3, b : @values.Vec3) -> Bool {
  a.dist(b) < 1.0e-9
}

///|
fn radians(degrees : Double) -> Double {
  degrees * (PI / 180.0)
}

///|
/// A point of the circle of radius `r` about the origin, `angle` in radians.
fn round_at(r : Double, angle : Double) -> @values.Vec3 {
  let (sin, cos) = @det.sin_cos(angle)
  p(r * cos, r * sin)
}

///|
fn path(
  points : Array[@values.Vec3],
  pieces~ : Array[Piece] = [],
  tolerance~ : Double = 0.0,
  forward~ : Bool = true,
) -> Path {
  { points, pieces, tolerance, forward, }
}

///|
/// The sides of the polygon through `corners`, one path each.
fn sides(corners : Array[@values.Vec3]) -> Array[Path] {
  @geom.Ring::new(corners).edges().map(side => path([side.0, side.1])).collect()
}

///|
/// How many controls a ring has: the first side face has two of the first ring and two of the next.
fn ring_of(cage : Extruded) -> Int32 {
  cage.faces[0]
  .iter()
  .filter(v => v > 1)
  .fold(init=cage.points.length(), (a, b) => @cmp.minimum(a, b))
}

///|
fn outline(corners : Array[(Double, Double)]) -> Array[Path] {
  sides(corners.map(c => p(c.0, c.1)))
}

///|
fn rectangle() -> Array[Path] {
  outline([(0, 0), (40, 0), (40, 30), (0, 30)])
}

///|
fn settings(
  segments : Int32,
  corner_angle : Double,
  caps : Bool,
) -> @forms.ExtrudeSettings {
  { distance: 10, symmetric: false, segments, layers: 2, corner_angle, caps, }
}

///|
fn refusal(f : () -> Extruded raise Refused) -> Refused? {
  try f() catch {
    why => Some(why)
  } noraise {
    _ => None
  }
}

///|
/// The volume the faces enclose when they face outward (the divergence theorem, each face as a fan of
/// triangles).
fn volume(cage : Extruded) -> Double {
  let mut sum = 0.0
  for face in cage.faces {
    let at = face.map(index => cage.points[index])
    for i in 1..<(at.length() - 1) {
      sum += at[0].dot(at[i].cross(at[i + 1]))
    }
  }
  sum / 6.0
}

///|
/// How many edges have a face on one side only. Stops when two faces run along an edge the same way,
/// or more than two share it.
fn open_edges(cage : Extruded) -> Int32 raise {
  let uses : Set[(Int32, Int32)] = Set([])
  for face in cage.faces {
    assert_eq(face.length(), 4)
    for edge in @geom.Ring::new(face).edges() {
      assert_true(uses.insert_and_check(edge))
    }
  }
  uses.iter().filter(edge => !uses.contains((edge.1, edge.0))).count()
}

///|
test "a rectangle with closed ends is a creased box of its volume" {
  let cage = extruded(rectangle(), None, settings(14, 30, true))
  // 140 mm of outline in fourteen segments is 10 mm each: 4, 3, 4 and 3 a side.
  assert_eq(ring_of(cage), 14)
  let ring = [
    ..[0.0, 10, 20, 30].map(x => p(x, 0)),
    ..[0.0, 10, 20].map(y => p(40, y)),
    ..[40.0, 30, 20, 10].map(x => p(x, 30)),
    ..[30.0, 20, 10].map(y => p(0, y)),
  ]
  // Straight sides keep their controls on the outline; the three rings lie at 0, 5 and 10.
  for layer, z in [0.0, 5, 10] {
    for index, point in ring {
      assert_true(near(cage.points[layer * 14 + index], point + xyz(0, 0, z)))
    }
  }
  // Each cap is a grid of 4 by 3 quads with 3 by 2 controls inside.
  assert_eq(cage.points.length(), 3 * 14 + 2 * 6)
  assert_eq(cage.faces.length(), 2 * 14 + 2 * 12)
  // The first control inside the start cap is one cell in from the first corner.
  assert_true(near(cage.points[42], p(10, 10)))
  assert_true(near(cage.points[48], xyz(10, 10, 10)))
  assert_eq(open_edges(cage), 0)
  assert_true((volume(cage) - 40.0 * 30.0 * 10.0).abs() < 1.0e-9)
  // Four corner columns over two layers and two rims of fourteen edges.
  assert_eq(cage.creases.length(), 4 * 2 + 2 * 14)
  for
    crease in [(0, 14), (4, 18), (21, 35), (0, 1), (13, 0), (28, 29), (41, 28)] {
    assert_true(cage.creases.contains(crease))
  }
  assert_false(cage.creases.contains((1, 15)))
}

///|
test "equal sides take equal numbers of segments and open ends leave two rims" {
  let cage = extruded(rectangle(), None, settings(16, 30, false))
  // Sixteen segments: the 40 mm sides take five of 8 mm, the 30 mm sides three of 10 mm.
  for at in [(1, 8.0, 0.0), (5, 40, 0), (6, 40, 10), (8, 40, 30), (13, 0, 30)] {
    assert_true(near(cage.points[at.0], p(at.1, at.2)))
  }
  assert_eq((cage.points.length(), cage.faces.length()), (3 * 16, 2 * 16))
  // Without caps only the corner columns are sharp, and both rims are open.
  assert_eq(cage.creases.length(), 4 * 2)
  assert_eq(open_edges(cage), 2 * 16)
  // An odd number is kept for open ends and raised by one for closed ones.
  assert_eq(ring_of(extruded(rectangle(), None, settings(13, 30, false))), 13)
  assert_eq(ring_of(extruded(rectangle(), None, settings(13, 30, true))), 14)
}

///|
test "a ring without corners has controls whose curve passes through its stations" {
  // A regular hexagon of radius 2 read as a smooth outline: its six stations are its vertices. By
  // symmetry the controls are k times the stations, and the two neighbours of a control add up to the
  // control itself (2 cos 60 degrees = 1), so (k + 4 k) / 6 = 1 and k = 1.2.
  let high = @det.sqrt(3.0)
  let hexagon = [
    p(2, 0),
    p(1, high),
    p(-1, high),
    p(-2, 0),
    p(-1, -high),
    p(1, -high),
  ]
  let cage = extruded(sides(hexagon), None, settings(6, 90, false))
  for index, station in hexagon {
    assert_true(near(cage.points[index], station.scale(1.2)))
  }
  assert_true(cage.creases.is_empty())
  // A square read the same way: the neighbours of a control cancel, so 4 k / 6 = 1.
  let square = [p(1, 1), p(-1, 1), p(-1, -1), p(1, -1)]
  let cage = extruded(sides(square), None, settings(4, 100, false))
  for index, station in square {
    assert_true(near(cage.points[index], station.scale(1.5)))
  }
}

///|
test "a span between two corners is solved with the corners fixed" {
  // A straight side from A to B and a side that bends by 53 degrees at M on its way back. With
  // corners above 60 degrees A and B are sharp and M is not. Four segments are two a side; the bent
  // side's middle station is M, and its control c has (B + 4 c + A) / 6 = M:
  // c = (6 (2, 1) - (4, 0) - (0, 0)) / 4 = (2, 1.5). The straight side's middle control stays on it:
  // (6 (2, 0) - (0, 0) - (4, 0)) / 4 = (2, 0).
  let (a, b, m) = (p(0, 0), p(4, 0), p(2, 1))
  let cage = extruded(
    [path([a, b]), path([b, m, a])],
    None,
    settings(4, 60, false),
  )
  for index, expected in [a, p(2, 0), b, p(2, 1.5)] {
    assert_true(near(cage.points[index], expected))
  }
  // The columns at A and B, over two layers.
  assert_eq(cage.creases, [(0, 4), (2, 6), (4, 8), (6, 10)])
}

///|
test "a circle of sixteen segments keeps its stations and takes a square grid" {
  // A circle of radius 10 as 720 chords: sixteen stations are every 45th vertex. The neighbours of a
  // control add up to 2 cos 22.5 degrees of it, so its radius is 10 * 6 / (4 + 2 cos 22.5 degrees).
  let circle = Array::makei(721, step => {
    round_at(10, radians((step % 720).to_double()) * 0.5)
  })
  let cage = extruded([path(circle)], None, settings(16, 30, true))
  let radius = 60.0 / (4.0 + 2.0 * @det.cos(radians(22.5)))
  for index in 0..<16 {
    assert_true((cage.points[index].len() - radius).abs() < 1.0e-9)
  }
  assert_true(near(cage.points[0], p(radius, 0)))
  // Each cap is a grid of 4 by 4 quads with 3 by 3 controls inside.
  assert_eq(cage.points.length(), 3 * 16 + 2 * 9)
  assert_eq(cage.faces.length(), 2 * 16 + 2 * 16)
  assert_eq(open_edges(cage), 0)
  assert_eq(cage.creases.length(), 2 * 16)
  // A circle of 100 chords, where most stations fall between two samples and no two turn by quite the
  // same angle, takes the same square grid: none of them is a corner.
  let coarse = Array::makei(101, step => {
    round_at(10, (step % 100).to_double() * @values.TAU / 100.0)
  })
  let cage = extruded([path(coarse)], None, settings(16, 30, true))
  assert_eq(cage.points.length(), 3 * 16 + 2 * 9)
  assert_eq(open_edges(cage), 0)
}

///|
test "the faces point outward whichever way the profile runs and goes" {
  let backward = rectangle().map(side => { ..side, forward: false, })
  backward.rev_in_place()
  let z_range = (cage : Extruded) => {
    let zs = cage.points.map(p => p.z)
    zs.sort()
    (zs[0], zs[zs.length() - 1])
  }
  // Run clockwise about +Z, the chain's own normal is -Z.
  let own = extruded(backward, None, settings(14, 30, true))
  assert_eq(z_range(own), (-10, 0))
  assert_true((volume(own) - 12000.0).abs() < 1.0e-9)
  // A sketch plane's normal decides instead when it is given.
  let up = Some(xyz(0, 0, 1))
  let toward = extruded(backward, up, settings(14, 30, true))
  assert_eq(z_range(toward), (0, 10))
  assert_true((volume(toward) - 12000.0).abs() < 1.0e-9)
  let both = { ..settings(14, 30, true), distance: -10, symmetric: true, }
  let cage = extruded(backward, up, both)
  assert_eq(z_range(cage), (-5, 5))
  assert_eq(open_edges(cage), 0)
  assert_true((volume(cage) - 12000.0).abs() < 1.0e-9)
  // The rings run from the start of the distance to its end.
  assert_eq((cage.points[0].z, cage.points[28].z), (5, -5))
}

///|
/// Whether every face is a flat quad without a corner that turns back.
fn convex_quads(cage : Extruded) -> Bool {
  cage.faces
  .iter()
  .all(face => {
    let at = face.map(index => cage.points[index])
    let normal = (at[2] - at[0]).cross(at[3] - at[1])
    face.length() == 4 &&
    @geom.Ring::new(at)
    .corners()
    .all(c => (c.1 - c.0).cross(c.2 - c.1).dot(normal) > -1.0e-12)
  })
}

///|
/// The controls of the first ring that are a corner of the grid on that end: each is in one of its
/// quads only. `layers` is the number of layers the cage was made with.
fn grid_corners(cage : Extruded, layers : Int32) -> Array[@values.Vec3] {
  let sides = layers * ring_of(cage)
  let half = (cage.faces.length() - sides) / 2
  let cap = cage.faces[sides:sides + half]
  let out = []
  for control in 0..<ring_of(cage) {
    if cap.iter().filter(face => face.contains(control)).count() == 1 {
      out.push(cage.points[control])
    }
  }
  out
}

///|
test "the grid of an end has its corners where the outline turns" {
  // A slot: a 40 by 16 rectangle between two half circles of radius 8, without a sharp corner. The
  // corners of a square grid would lie on its straight sides, where the quad at a corner is a
  // triangle; the grid taken has all four on the half circles or at their ends.
  let arc = (centre : Double, from : Double) => {
    path(
      Array::makei(181, step => {
        round_at(8, radians(from + step.to_double())) + p(centre, 8)
      }),
    )
  }
  let slot = [
    path([p(0, 0), p(40, 0)]),
    arc(40, -90),
    path([p(40, 16), p(0, 16)]),
    arc(0, 90),
  ]
  for segments in [16, 24, 32] {
    let cage = extruded(slot, None, settings(segments, 30, true))
    assert_true(convex_quads(cage))
    assert_eq(open_edges(cage), 0)
    let corners = grid_corners(cage, 2)
    assert_eq(corners.length(), 4)
    assert_true(corners.iter().all(c => c.x < 1.0 || c.x > 39.0))
  }
  // A quadrilateral of 1162.5 mm2 whose opposite sides take unequal numbers of segments, so that no
  // grid has all its corners on the outline's. The grid tried first folds; a later one closes the
  // ends with convex quads.
  let cage = extruded(
    outline([(0, 0), (50, 0), (40, 25), (5, 30)]),
    None,
    settings(24, 30, true),
  )
  assert_true(convex_quads(cage))
  assert_eq(open_edges(cage), 0)
  assert_true((volume(cage) - 11625.0).abs() < 1.0e-9)
}

///|
test "closed ends are refused where no grid fills the outline" {
  let refused = (corners, segments, corner_angle, caps) => {
    refusal(() => {
      extruded(outline(corners), None, settings(segments, corner_angle, caps))
    })
  }
  let counts = (corners, segments, corner_angle) => {
    let cage = extruded(
      outline(corners),
      None,
      settings(segments, corner_angle, false),
    )
    (cage.points.length(), cage.faces.length())
  }
  // An arrowhead whose corner at (3, 5) turns inward, a plus sign of five unit squares and an L of
  // two rectangles: each has a sharp corner that turns inward, whatever the segments.
  let dart : Array[(Double, Double)] = [(0, 0), (10, 5), (0, 10), (3, 5)]
  assert_true(refused(dart, 4, 30, true) is Some(InwardCorner))
  assert_eq(counts(dart, 4, 30), (3 * 4, 2 * 4))
  let plus : Array[(Double, Double)] = [
    (1, 0),
    (2, 0),
    (2, 1),
    (3, 1),
    (3, 2),
    (2, 2),
    (2, 3),
    (1, 3),
    (1, 2),
    (0, 2),
    (0, 1),
    (1, 1),
  ]
  assert_true(refused(plus, 12, 30, true) is Some(InwardCorner))
  assert_eq(counts(plus, 12, 30), (3 * 12, 2 * 12))
  let l_shape : Array[(Double, Double)] = [
    (0, 0),
    (40, 0),
    (40, 10),
    (10, 10),
    (10, 30),
    (0, 30),
  ]
  for segments in [12, 16, 24, 32] {
    assert_true(refused(l_shape, segments, 30, true) is Some(InwardCorner))
  }
  // The arrowhead read without a sharp corner (none turns by more than 180 degrees). A ring of four
  // controls is the centre (3.25, 5) of its stations plus 1.5 times what turns once round, (0, -5),
  // (3.5, 0), (0, 5), (-3.5, 0), plus 3 times what alternates, (-3.25, 0) and (3.25, 0): the controls
  // (-6.5, -2.5), (18.25, 5), (-6.5, 12.5) and (7.75, 5). The last still lies inside the other three,
  // and the only grid of four controls is that quad.
  assert_true(refused(dart, 4, 180, true) is Some(NoCap))
  assert_eq(counts(dart, 4, 180), (3 * 4, 2 * 4))
  // A ring with an odd number of controls has no grid; four controls are one quad.
  let up = xyz(0, 0, 1)
  let pentagon = [p(0, 0), p(2, 0), p(3, 2), p(1, 3), p(-1, 2)]
  assert_true(cap_grid(pentagon, up) is None)
  guard cap_grid(pentagon[:4].to_owned(), up) is Some(quad) else {
    fail("no grid")
  }
  assert_true(quad.points.is_empty())
  assert_eq(quad.faces, [[0, 1, 2, 3]])
  // Four controls out and back along one line turn nowhere against the ring and enclose nothing.
  assert_true(cap_grid([p(0, 0), p(1, 0), p(2, 0), p(1, 0)], up) is None)
}

///|
test "refusals say what is wrong with the settings or the source" {
  let good = settings(14, 30, true)
  let with_settings = (s : @forms.ExtrudeSettings) => {
    refusal(() => extruded(rectangle(), None, s))
  }
  assert_true(with_settings(good) is None)
  // Four corners need four segments; closed ends would raise three to four.
  assert_true(
    with_settings({ ..good, segments: 3, caps: false, }) is Some(Corners(4)),
  )
  let refused = paths => {
    refusal(() => extruded(paths, None, settings(8, 30, true)))
  }
  assert_true(refused([]) is Some(Source))
  assert_true(refused([path([p(0, 0)])]) is Some(Source))
  let nan = @double.not_a_number
  for far in [p(1.0e6, 0), p(nan, 0)] {
    assert_true(
      refused([path([p(0, 0), far, p(0, 1), p(0, 0)])]) is Some(Source),
    )
  }
  // Three sides of the rectangle, and four of which the second starts 1 mm from the end of the first.
  let whole = rectangle()
  assert_true(refused(whole[:3].to_owned()) is Some(Open))
  assert_true(refused(whole[:1].to_owned()) is Some(Open))
  whole[1].points[0] = p(40, 1)
  assert_true(refused(whole) is Some(Open))
  // Out along a line and back within a billionth of a millimetre of it (2e-9 mm2 inside 8 mm of
  // outline), and a corner lifted out of the plane.
  assert_true(
    refused([path([p(0, 0), p(4, 0)]), path([p(4, 0), p(2, 1.0e-9), p(0, 0)])])
    is Some(NotFlat),
  )
  assert_true(
    refused(sides([p(0, 0), p(40, 0), xyz(40, 30, 1), p(0, 30)]))
    is Some(NotFlat),
  )
  // A sliver whose short sides are below the least distance between two stations.
  assert_true(
    refused(outline([(0, 0), (10, 0), (10, 8.0e-8), (0, 8.0e-8)]))
    is Some(Crowded),
  )
}

///|
test "a profile has corners only where the directions of two pieces differ" {
  let (up, down, right, left) = (p(0, 1), p(0, -1), p(1, 0), p(-1, 0))
  // The corners of a regular octagon of radius 10 from (10, 0), anticlockwise, and the first again: a
  // circle as eight chords that turn by 45 degrees each.
  let points = Array::makei(9, step => {
    round_at(10, radians((step % 8 * 45).to_double()))
  })
  let open = (paths : Array[Path], angle : Double) => {
    extruded(paths, None, settings(8, angle, false))
  }
  // Eight stations on a circle: the neighbours of a control add up to 2 cos 45 degrees of it, so the
  // controls lie at 10 * 6 / (4 + 2 cos 45 degrees) from the centre.
  let radius = 60.0 / (4.0 + @det.sqrt(2.0))
  let is_round = (cage : Extruded) => {
    cage.creases.is_empty() &&
    cage.points.iter().all(c => (p(c.x, c.y).len() - radius).abs() < 1.0e-9)
  }
  // One smooth piece that ends as it starts, heading up at (10, 0). No chord is a corner, even with
  // corners above 1 degree.
  let whole = path(points, pieces=[{ last: 8, leaves: up, arrives: up, }])
  assert_true(is_round(open([whole], 1)))
  // Where a piece gives no direction, its first and last chords are its directions: they differ by 45
  // degrees at (10, 0), the one corner, sharp over the two layers.
  let undirected = path(points, pieces=[
    { last: 8, leaves: p(0, 0), arrives: p(0, 0), },
  ])
  assert_eq(open([undirected], 30).creases, [(0, 8), (8, 16)])
  assert_true(is_round(open([undirected], 50)))
  // As a polyline it has eight corners of 45 degrees, which are its controls.
  let cage = open([path(points)], 30)
  assert_eq(cage.creases.length(), 8 * 2)
  for index in 0..<8 {
    assert_true(near(cage.points[index], points[index]))
  }
  assert_true(is_round(open([path(points)], 50)))
  // Two pieces that meet at (-10, 0) heading down. Then two half circles as two curves, the lower one
  // stored clockwise from (10, 0) and read backward: a quarter that leaves heading down and arrives at
  // (0, -10) heading left, and one that goes on to arrive heading up.
  let upper_half : Piece = { last: 4, leaves: up, arrives: down, }
  let halves = path(points, pieces=[
    upper_half,
    { last: 8, leaves: down, arrives: up, },
  ])
  assert_true(is_round(open([halves], 1)))
  let upper = path(points[:5].to_owned(), pieces=[upper_half])
  let clockwise = points[4:].to_owned()
  clockwise.rev_in_place()
  let lower = path(clockwise, forward=false, pieces=[
    { last: 2, leaves: down, arrives: left, },
    { last: 4, leaves: left, arrives: up, },
  ])
  assert_true(is_round(open([upper, lower], 1)))
  // The upper half circle closed by a straight side: it arrives at (-10, 0) heading down and leaves to
  // the right, and arrives at (10, 0) heading right and leaves up. Those are the two corners, of 90
  // degrees; the chords of the half circle turn by 45 degrees and are none. The half circle's four
  // chords are 30.6 mm and take five of eight segments.
  let side = path([p(-10, 0), p(10, 0)])
  let lens = open([upper, side], 30)
  assert_eq(lens.creases, [(0, 8), (5, 13), (8, 16), (13, 21)])
  assert_true(near(lens.points[0], p(10, 0)) && near(lens.points[5], p(-10, 0)))
  assert_true(open([upper, side], 91).creases.is_empty())
  // The same outline as one curve of two pieces.
  let around = [..points[:5], p(10, 0)]
  let straight : Piece = { last: 5, leaves: right, arrives: right, }
  let one = open([path(around, pieces=[upper_half, straight])], 30)
  assert_true(one.points == lens.points && one.faces == lens.faces)
  assert_eq(one.creases, lens.creases)
  // Pieces that do not match the samples: one past the last sample, none that reaches it, one without
  // a sample of its own, and a direction that is no number.
  for
    wrong in [
      [upper_half, { ..straight, last: 6, }],
      [upper_half],
      [upper_half, upper_half, straight],
      [upper_half, { ..straight, arrives: p(@double.not_a_number, 0), }],
    ] {
    assert_true(
      refusal(() => open([path(around, pieces=wrong)], 30)) is Some(Source),
    )
  }
}

///|
/// The lower half of the circle of radius 10 about (0, `height`) from (10, `height`) to (-10,
/// `height`) in `chords` chords, and the outline round it whose side from (-20, 0) to (20, 0) passes
/// under it. With `bump` that side lies at -`height` instead and rises to the half circle in its
/// mirror image, the upper half of the circle about (0, -`height`). The chords lie up to `tolerance`
/// from the half circles. Extruded with open ends.
fn dipping(
  height : Double,
  chords : Int32,
  tolerance : Double,
  bump : Bool,
) -> Refused? {
  let half = (sign : Double) => {
    Array::makei(chords + 1, step => {
      let (sin, cos) = @det.sin_cos(PI * step.to_double() / chords.to_double())
      p(sign * 10.0 * cos, sign * (height - 10.0 * sin))
    })
  }
  let floor = if bump { -height } else { 0.0 }
  let around = [p(-10, height), p(-20, height), p(-20, floor)]
  if bump {
    around.append(half(-1))
  }
  around.append([p(20, floor), p(20, height), p(10, height)])
  let arc = path(half(1), tolerance~, pieces=[
    { last: chords, leaves: p(0, -1), arrives: p(0, 1), },
  ])
  refusal(() => {
    extruded([arc, path(around, tolerance~)], None, settings(24, 30, false))
  })
}

///|
test "a curve that touches another part is refused wherever its samples fall" {
  // A half circle that touches the side under it at (0, 0). In 16 chords it has a sample there; in 15
  // its lowest chord passes 10 (1 - cos 6 degrees) = 0.0548 above the side. Both are within 0.06 of
  // the half circle, and both are refused as its samples.
  assert_true(dipping(10, 16, 0.06, false) is Some(MeetsItself))
  assert_true(dipping(10, 15, 0.06, false) is Some(MeetsItself))
  // Taken as the profile themselves, the 15 chords touch nothing.
  assert_true(dipping(10, 15, 0, false) is None)
  // Two half circles that touch at (0, 0), each in 15 chords: the two chords nearest to it are twice
  // 0.0548 apart, and each within 0.06 of its half circle.
  assert_true(dipping(10, 15, 0.06, true) is Some(MeetsItself))
  // A quarter of a millimetre higher, more than four times the 0.06, the half circle is clear of the
  // side however it is sampled, and half a millimetre clear of its mirror image.
  assert_true(dipping(10.25, 16, 0.06, false) is None)
  assert_true(dipping(10.25, 15, 0.06, false) is None)
  assert_true(dipping(10.25, 15, 0.06, true) is None)
}

///|
/// A lens between (-`half`, 0) and (`half`, 0) of two arcs of radius `radius`, each in 16 chords up to
/// `tolerance` from it, extruded with open ends.
fn lens(half : Double, radius : Double, tolerance : Double) -> Refused? {
  let reach = @det.asin(half / radius)
  let drop = @det.sqrt(radius * radius - half * half)
  let (sin, cos) = @det.sin_cos(reach)
  // The lower arc from the left tip to the right one about (0, drop), the upper one back.
  let arc = (sign : Double) => {
    path(
      Array::makei(17, step => {
        let (sin, cos) = @det.sin_cos(reach * (step.to_double() / 8.0 - 1.0))
        p(sign * radius * sin, sign * (drop - radius * cos))
      }),
      tolerance~,
      pieces=[
        {
          last: 16,
          leaves: p(sign * cos, -sign * sin),
          arrives: p(sign * cos, sign * sin),
        },
      ],
    )
  }
  refusal(() => extruded([arc(1), arc(-1)], None, settings(24, 5, false)))
}

///|
test "a thin tip and a thin profile are not a curve that touches another part" {
  // Arcs of radius 100 between tips 20 apart meet at 2 asin 0.1 = 11.5 degrees and are 1 mm apart in
  // the middle. In 16 chords of 1.25 mm each, the first chord of one and the second of the other are
  // 1.25 sin 11.5 degrees = 0.25 mm apart, within twice a tolerance of 0.15: the two sides of a tip,
  // between which the profile is that thin.
  assert_true(lens(10, 100, 0.15) is None)
  assert_true(lens(10, 100, 0) is None)
  // Arcs of radius 4000 between tips 40 apart meet at 0.57 degrees and are 0.1 mm apart in the middle:
  // every chord of one is within 0.3 of the other, from tip to tip.
  assert_true(lens(20, 4000, 0.15) is None)
  assert_true(lens(20, 4000, 0.001) is None)
}

///|
test "a tip is followed to its point where its chords waver" {
  let refused = (corners : Array[(Double, Double)]) => {
    refusal(() => {
      extruded(
        [path([..corners, corners[0]].map(c => p(c.0, c.1)), tolerance=0.15)],
        None,
        settings(24, 30, false),
      )
    })
  }
  // A tip at (0, 0) whose one side runs along y = 0 to (30, 0) and whose other side passes through
  // (10, 0.6) and (20, 0.6) to (30, 0.25), each in three chords, and the triangle through (40, 10) and
  // (40, -10) that closes it. The two sides are 0.25 apart at x = 30, within twice 0.15, and 0.6 apart
  // at x = 10 and 20: within six times 0.15, as far as chords 0.15 from two curves that are 0.3 apart
  // or closer can be. The tip is thin from there to its point.
  assert_true(
    refused([
      (0, 0),
      (10, 0.6),
      (20, 0.6),
      (30, 0.25),
      (40, 10),
      (40, -10),
      (30, 0),
      (20, 0),
      (10, 0),
    ])
    is None,
  )
  // The triangle beyond is not: its two sides from the tip's mouth touch there, and no tip joins them.
  assert_true(
    refused([
      (0, 0),
      (20, 10),
      (30, 0.25),
      (40, 10),
      (40, -10),
      (30, 0),
      (20, -10),
    ])
    is Some(MeetsItself),
  )
}

///|
test "a profile that crosses or touches itself is refused with open and with closed ends" {
  let refused = (corners, caps) => {
    refusal(() => extruded(outline(corners), None, settings(12, 30, caps)))
  }
  let on_a_side = (height : Double) => {
    ([(0, 0), (4, 0), (4, 3), (2, height), (0, 3)] : Array[(Double, Double)])
  }
  let star = [0.0, 1, 2, 3, 4].map(k => {
    let at = round_at(20, 0.8 * PI * k)
    (at.x, at.y)
  })
  // A bow tie whose second and fourth sides cross at (120/7, 80/7), a pentagram, a corner that lies on
  // another side or within the distance at which two curves join, and two triangles that share a
  // corner.
  let wrong : Array[Array[(Double, Double)]] = [
    [(0, 0), (40, 0), (0, 20), (30, 20)],
    star,
    on_a_side(0),
    on_a_side(5.0e-8),
    [(0, 0), (2, -1), (2, 1), (0, 0), (-2, 1), (-2, -1)],
  ]
  for corners in wrong {
    for caps in [false, true] {
      assert_true(refused(corners, caps) is Some(MeetsItself))
    }
  }
  // A thousandth of a millimetre above the side the corner touches nothing.
  assert_true(refused(on_a_side(0.001), false) is None)
}

///|
test "a profile with too many sides close together is refused and not searched" {
  let around = (corners : Array[@values.Vec3]) => {
    refusal(() => {
      extruded([path([..corners, corners[0]])], None, settings(256, 30, false))
    })
  }
  // A zigzag between the corners (-k h, k h) and (1, 1) + (k + 1/2) h (-1, 1), with h = 0.00005: sides
  // 1.4 mm long and 0.00007 mm apart, whose boxes all meet one another. It returns through (-5, -5),
  // clear of them and nearly in line with its last and its first side, so each side of the zigzag adds
  // a corner.
  let zigzag = (teeth : Int32) => {
    let at = (tooth : Double) => p(-tooth * 5.0e-5, tooth * 5.0e-5)
    let corners = []
    for tooth in 0..<teeth {
      corners.push(at(tooth.to_double()))
      corners.push(p(1, 1) + at(tooth.to_double() + 0.5))
    }
    corners.push(at(teeth.to_double()))
    corners.push(p(-5, -5))
    around(corners)
  }
  // 50 teeth are 100 sides and 100 corners.
  assert_true(zigzag(50) is None)
  // 2200 teeth are 4400 sides, 4400 * 4399 / 2 = 9677800 pairs of them: all but the neighbours are
  // measured, none meets, and 4400 corners are more than 256 segments.
  assert_true(zigzag(2200) is Some(Corners(4400)))
  // 2300 teeth are 4600 * 4599 / 2 - 4599 = 10573101 pairs that are not neighbours, above the 10
  // million that are measured.
  assert_true(zigzag(2300) is Some(Tangled))
  // A comb of 8000 sides between x = 0 and x = 1, each 0.001 mm above the last: 32 million pairs lie
  // beside one another along x, but no box meets another but its neighbours', so none is measured. It
  // returns from (0, 8) through (40, 9) and (40, -1), above and below the comb, and each of its 8003
  // points is a corner. The same comb with x and y exchanged lies the other way to whichever direction
  // the sides are swept along.
  let comb = Array::makei(8001, step => {
    p((step % 2).to_double(), step.to_double() * 1.0e-3)
  })
  comb.append([p(40, 9), p(40, -1)])
  assert_true(around(comb) is Some(Corners(8003)))
  assert_true(around(comb.map(c => p(c.y, c.x))) is Some(Corners(8003)))
}

///|
test "stations that lie in one line make no ring and are refused" {
  let open = (corners, segments) => {
    extruded(outline(corners), None, settings(segments, 180, false))
  }
  // A W under the x axis, closed over (2, 1): six sides of sqrt 5 each. Read without corners, three
  // stations a third of the outline apart are (0, 0), (2, 0) and (4, 0), in one line. The controls of
  // a ring of three add up to its stations, so each is twice its station less a third of that sum:
  // (-2, 0), (2, 0) and (6, 0), whose side quads lie in one plane. With (2, 0) a billionth of a
  // millimetre higher the stations lie that close to one line, and their controls enclose 8e-9 mm2
  // inside 16 mm of ring: still none.
  let w = (height : Double) => {
    (
      [(0, 0), (1, -2), (2, height), (3, -2), (4, 0), (2, 1)] :
      Array[(Double, Double)])
  }
  assert_true(refusal(() => open(w(0), 3)) is Some(Collapsed))
  assert_true(refusal(() => open(w(1.0e-9), 3)) is Some(Collapsed))
  // Four stations of it, 1.5 sides apart, are (0, 0), (1.5, -1), (3, -2) and (3, 0.5): a ring round an
  // area.
  assert_eq(ring_of(open(w(0), 4)), 4)
  // Three stations that are not in one line, the corners of a triangle with sides of 2, are a ring:
  // its controls are twice each corner less their centre (1, sqrt 3 / 3).
  let height = @det.sqrt(3.0)
  let ring = open([(0, 0), (2, 0), (1, height)], 3)
  for
    index, expected in [
      p(-1, -height / 3.0),
      p(3, -height / 3.0),
      p(1, 5.0 * height / 3.0),
    ] {
    assert_true(near(ring.points[index], expected))
  }
}
