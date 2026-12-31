// Ported from the tests of `solidcore/crates/solidcore-forms/src/form_symmetry.rs` and
// `crates/feature-forms/src/make_symmetric.rs`. Expected positions are the cage before it was
// pulled apart, or written out by hand.

///|
fn shape(
  kind : String,
  dimensions : (Double, Double, Double),
  segments : (Int32, Int32, Int32),
  radii~ : (Double, Double) = (20.0, 8.0),
) -> Cage raise FormError {
  { ..Parameters::new(kind), segments, dimensions, radii, }.build()
}

///|
fn block(
  dimensions : (Double, Double, Double),
  segments : (Int32, Int32, Int32),
) -> Cage raise FormError {
  shape("box", dimensions, segments)
}

///|
/// 48 points: eight columns of six, 45 degrees apart, the first on +X.
fn eight_columns() -> Cage raise FormError {
  shape("tube", (40.0, 40.0, 30.0), (2, 2, 1), radii=(20.0, 12.0))
}

///|
fn spun(degrees : Double) -> (@values.Vec3) -> @values.Vec3 {
  let angle = degrees * PI / 180.0
  let s = @det.sin(angle)
  let c = @det.cos(angle)
  p => at(p.x * c - p.y * s, p.x * s + p.y * c, p.z)
}

///|
/// Flat rings of eight points at the given radii about Z, joined by quads.
fn rings(radii : Array[Double]) -> Cage {
  let points = []
  let faces = []
  for ring, r in radii {
    for k in 0..<8 {
      points.push(spun(45.0 * k.to_double())(at(r, 0, 0)))
      if ring > 0 {
        let inner = 8 * (ring - 1)
        let outer = 8 * ring
        let on = (k + 1) % 8
        faces.push([inner + k, outer + k, outer + on, inner + on])
      }
    }
  }
  Cage::new(points, faces)
}

///|
/// The cage once for each map, as separate pieces.
fn pieces(cage : Cage, maps : Array[(@values.Vec3) -> @values.Vec3]) -> Cage {
  let points = []
  let faces = []
  for map in maps {
    let first = points.length()
    points.append(cage.points.map(map))
    faces.append(cage.faces.map(f => f.map(v => v + first)))
  }
  Cage::new(points, faces)
}

///|
fn by(d : @values.Vec3) -> (@values.Vec3) -> @values.Vec3 {
  p => p + d
}

///|
fn across_x(p : @values.Vec3) -> @values.Vec3 {
  at(-p.x, p.y, p.z)
}

///|
fn across_y(p : @values.Vec3) -> @values.Vec3 {
  at(p.x, -p.y, p.z)
}

///|
/// The partner of each point by brute force: the point nearest its image.
fn nearest(cage : Cage, image : (@values.Vec3) -> @values.Vec3) -> Array[Int32] {
  cage.points.map(p => {
    let q = image(p)
    let mut best = 0
    for v, r in cage.points {
      if r.dist(q) < cage.points[best].dist(q) {
        best = v
      }
    }
    best
  })
}

///|
fn first_where(cage : Cage, on : (@values.Vec3) -> Bool) -> Int32 {
  points_where(cage, on)[0]
}

///|
/// The cage with the points that pass `on` moved.
fn moved(
  cage : Cage,
  on : (@values.Vec3) -> Bool,
  to : (@values.Vec3) -> @values.Vec3,
) -> Cage {
  Cage::new(cage.points.map(p => if on(p) { to(p) } else { p }), cage.faces)
}

///|
fn plane(normal : @values.Vec3, offset : Double) -> @geom.MirrorPlane {
  @geom.MirrorPlane::new(normal, offset).unwrap()
}

///|
fn about_z(sectors : Int32) -> @geom.CircularAxis {
  @geom.CircularAxis::new(at(0, 0, 0), at(0, 0, 1), sectors).unwrap()
}

///|
fn same_points(
  after : Array[@values.Vec3],
  expected : Cage,
) -> Unit raise Error {
  assert_eq(after.length(), expected.points.length())
  for v, p in after {
    if !(p.dist(expected.points[v]) < 1.0e-12) {
      fail("\{v}: \{p} \{expected.points[v]}")
    }
  }
}

///|
const NOT_MIRRORED : String = "the cage layout is not mirrored about this plane; both halves need the same faces, edges and points"

///|
const WOULD_FOLD : String = "the result would fold (a face turned over, an edge across the axis, or the axis through a face that is not its own copy); move the axis to the middle of the cage, keep another sector or average all sectors"

///|
const NAMES_NO_SECTOR : String = "the point that names the kept sector lies on the axis or belongs there; choose another one"

///|
fn across(pairs : Int32) -> String {
  "the mirror plane does not lie between the two halves of the cage (pairs of points that would meet on it or cross it: \{pairs}); move the plane or keep the other side"
}

///|
let keeps : Array[MirrorKeep] = [Positive, Negative, Average]

///|
fn mirror_refusal(
  cage : Cage,
  about : @geom.MirrorPlane,
  keep : MirrorKeep,
) -> String {
  refusal(() => {
    let _ = cage.make_mirrored(about, keep, 1.0e-6)
  })
}

///|
fn repeat_refusal(
  cage : Cage,
  axis : @geom.CircularAxis,
  keep : CircularKeep,
) -> String {
  refusal(() => {
    let _ = cage.make_repeated(axis, keep, 1.0e-6)
  })
}

///|
/// One side pulled 25 mm out and 3 mm down, one seam point 0.4 mm off the plane.
test "a pulled side returns to the kept half" {
  let original = block((350, 80, 80), (6, 2, 2))
  let cage = moved(original, p => p.y > 1.0, by(at(0, 25, -3)))
  let pulled = points_where(original, p => p.y > 1.0).length()
  let seam = first_where(original, p => p.y == 0.0 && p.x > 100.0)
  cage.points[seam] = { ..cage.points[seam], y: 0.4, }
  let made = cage.make_mirrored(plane(at(0, 2, 0), 0), Negative, 1.0e-6)
  same_points(made.cage.points, original)
  assert_eq(made.symmetry.partners, nearest(original, across_y))
  let fixed = points_where(original, p => p.y == 0.0).length()
  let report = made.report
  assert_eq(
    (report.groups, report.fixed),
    ((original.points.length() - fixed) / 2, fixed),
  )
  assert_eq((report.moved, report.mismatched), (pulled + 1, 2 * pulled + 1))
  // The pulled points miss by the pull, 25 and 3 mm.
  assert_true((report.largest_move - 634.0.sqrt()).abs() < 1.0e-12)
  assert_true((report.deviation - 634.0.sqrt()).abs() < 1.0e-12)
}

///|
/// Odd segment counts put no point on x = 0: the faces that cross it go onto themselves.
test "a plane through face centres pairs across the faces" {
  for segments in [(1, 1, 1), (3, 2, 1)] {
    let original = block((6, 4, 2), segments)
    let cage = original.copy()
    let pulled = first_where(original, p => p.x < 0.0)
    cage.points[pulled] = cage.points[pulled] + at(-0.5, 0.25, 0)
    let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Positive, 1.0e-6)
    assert_eq(made.symmetry.partners, nearest(original, across_x))
    assert_eq(made.report.fixed, 0)
    same_points(made.cage.points, original)
  }
}

///|
test "a tilted plane keeps the pairs of the layout" {
  let cage = block((4, 2, 2), (2, 1, 1))
  let angle = 20.0 * PI / 180.0
  let cos = @det.cos(angle)
  let normal = at(cos, 0, @det.sin(angle))
  let offset = 0.1 * cos
  let height = (p : @values.Vec3) => normal.dot(p) - offset
  let made = cage.make_mirrored(plane(normal, offset), Positive, 1.0e-6)
  let partners = made.symmetry.partners
  assert_eq(partners, nearest(cage, across_x))
  assert_eq(made.report.fixed, 4)
  for v, w in partners {
    let p = made.cage.points[v]
    let q = made.cage.points[w]
    assert_true((p - normal.scale(2.0 * height(p))).dist(q) < 1.0e-12)
    if height(cage.points[v]) > height(cage.points[w]) {
      assert_eq(p, cage.points[v])
    }
  }
}

///|
/// A corner 0.2 mm off: two points miss for a tolerance of 0.15 mm, none for 0.3 mm.
test "averaging meets halfway and the tolerance only counts" {
  let cage = block((4, 2, 2), (2, 1, 1))
  let corner = first_where(cage, p => p.x > 1.0 && p.y > 0.0 && p.z > 0.0)
  cage.points[corner] = { ..cage.points[corner], x: 2.2, }
  for tried in [(0.15, (2, 0)), (0.3, (0, 0)), (0.01, (2, 2))] {
    let (tolerance, counted) = tried
    let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Average, tolerance)
    let report = made.report
    assert_eq((report.mismatched, report.moved), counted)
    assert_true((report.deviation - 0.2).abs() < 1.0e-12)
    assert_true((report.largest_move - 0.1).abs() < 1.0e-12)
    let points = made.cage.points
    let partner = made.symmetry.partners[corner]
    assert_true(points[corner].dist(at(2.1, 1, 1)) < 1.0e-12)
    assert_true(points[partner].dist(at(-2.1, 1, 1)) < 1.0e-12)
  }
}

///|
test "cages that are not mirrored are refused" {
  let refused = (cage : Cage, x : Double) => {
    mirror_refusal(cage, plane(at(1, 0, 0), x), Positive)
  }
  // A quad with a triangle on one edge and a quad on the next.
  let uneven = Cage::new(
    [
      at(0, 0, 0),
      at(1, 0, 0),
      at(1, 1, 0),
      at(0, 1, 0),
      at(2, 0.5, 0),
      at(1, 2, 0),
      at(0, 2, 0),
    ],
    [[0, 1, 2, 3], [2, 1, 4], [3, 2, 5, 6]],
  )
  assert_eq(refused(uneven, 0.5), NOT_MIRRORED)
  // A quad and a triangle in a row along x. The layout mirrors about y = 0 only, which leaves
  // every point on its side of x = 1.
  let row = Cage::new(
    [at(0, -1, 0), at(2, -1, 0), at(2, 1, 0), at(0, 1, 0), at(3, 0, 0)],
    [[0, 1, 2, 3], [2, 1, 4]],
  )
  assert_eq(refused(row, 1), NOT_MIRRORED)
  // Beside the cage, and touching its end faces.
  for x in [5.0, -5.0, 2.0, -2.0] {
    assert_eq(
      refused(block((4, 2, 2), (2, 1, 1)), x),
      "the mirror plane does not pass through the Form",
    )
  }
}

///|
/// Two points of the ring at x = 1 drift to `x`: across the plane, level with their partners or
/// exactly onto it. The layout still knows their side, so either half returns.
test "points drifted across or onto the plane return" {
  let original = block((6, 2, 2), (3, 1, 1))
  for x in [-0.2, -1.0, 0.0, 1.0e-10] {
    let cage = moved(original, p => (p.x - 1.0).abs() < 1.0e-9 && p.z > 0.0, p => {
      ..p,
      x,
    })
    for keep in ([Negative, Positive] : Array[MirrorKeep]) {
      let made = cage.make_mirrored(plane(at(1, 0, 0), 0), keep, 0.01)
      assert_eq(made.symmetry.partners, nearest(original, across_x))
      assert_eq((made.report.mismatched, made.report.fixed), (4, 0))
      // The image of (x, ..) is at -x, its partner at -1.
      assert_true((made.report.deviation - (1.0 - x)).abs() < 1.0e-12)
      same_points(made.cage.points, original)
    }
  }
}

///|
/// A strayed point of the kept half is placed as most of its neighbours are, not as the one that
/// was pulled away.
test "a strayed point ignores one pulled neighbour" {
  let expected = block((6, 4, 2), (3, 2, 1))
  let pulled = first_where(expected, p => p.x > 2.0 && p.y == 0.0 && p.z > 0.0)
  let strayed = first_where(expected, p => {
    (p.x - 1.0).abs() < 1.0e-9 && p.y == 0.0 && p.z > 0.0
  })
  let partners = nearest(expected, across_x)
  let cage = expected.copy()
  let up = at(0, 0, 5)
  cage.points[pulled] = cage.points[pulled] + up
  cage.points[strayed] = { ..cage.points[strayed], x: -0.5, }
  expected.points[pulled] = expected.points[pulled] + up
  expected.points[partners[pulled]] = expected.points[partners[pulled]] + up
  let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Positive, 1.0e-6)
  same_points(made.cage.points, expected)
}

///|
/// Rings at x = -3, -1, 1 and 3. A plane between the two middle rings passes between the halves:
/// either one is kept, or both move to the plane. On a middle ring or beyond it the halves meet
/// beside the plane, so the layout is not mirrored about it. The tolerance changes nothing.
test "a plane off the middle must pass between the halves" {
  let cage = block((6, 2, 2), (3, 1, 1))
  for
    tried in [
      (0.6, true),
      (-0.9, true),
      (1.0, false),
      (-1.0, false),
      (1.4, false),
      (2.9, false),
    ] {
    let (x, between) = tried
    let about = plane(at(1, 0, 0), x)
    for tolerance in [0.0, 10.0] {
      if !between {
        for keep in keeps {
          assert_eq(mirror_refusal(cage, about, keep), NOT_MIRRORED)
        }
        continue
      }
      let check = (keep, image : (Double) -> Double) => {
        same_points(
          cage.make_mirrored(about, keep, tolerance).cage.points,
          moved(cage, _ => true, p => { ..p, x: image(p.x), }),
        )
      }
      check(Negative, p => if p < 0.0 { p } else { 2.0 * x + p })
      // Both halves move to the plane.
      check(Average, p => p + x)
      check(Positive, p => if p > 0.0 { p } else { 2.0 * x + p })
    }
  }
}

///|
/// A box of two segments with one end extruded by 8 mm has its rings at x = -20, 0, 20 and 28. Its
/// layout is mirrored between the rings at 0 and 20, but not about the ring at x = 0, the middle
/// of the box before; nor is the box extruded twice, whose middle ring is the one at x = 20.
test "a box with an extruded end is not mirrored about its old middle" {
  let bar = (rings : Array[Double]) => {
    let segments = rings.length() - 1
    let half = segments.to_double() / 2.0
    // The rings of the block are 1 mm apart.
    moved(block((segments.to_double(), 20, 20), (segments, 1, 1)), _ => true, p => {
      ..p,
      x: rings[(p.x + half).round().to_int()],
    })
  }
  let once = bar([-20, 0, 20, 28])
  let twice = bar([-20, 0, 20, 28, 36])
  for keep in keeps {
    // A ring within 1e-10 mm of the plane lies on it.
    for x in [0.0, 1.0e-10, 20.0, 20.0 - 1.0e-10] {
      assert_eq(mirror_refusal(once, plane(at(1, 0, 0), x), keep), NOT_MIRRORED)
    }
    assert_eq(mirror_refusal(twice, plane(at(1, 0, 0), 0), keep), NOT_MIRRORED)
  }
  // The rings at 20 and 28 stay, their images about x = 5 lie at -10 and -18.
  let made = once.make_mirrored(plane(at(1, 0, 0), 5), Positive, 1.0e-6)
  same_points(made.cage.points, bar([-18, -10, 20, 28]))
}

///|
/// The far end of a bar pushed through to x = -2 turns its faces over, and a kept point 1.5 mm
/// across the plane strays. Only faces that also turned against their own former side count as
/// folded, so the kept half returns.
test "a folded far end still returns to the kept half" {
  let original = block((6, 2, 2), (3, 1, 1))
  let cage = moved(original, p => p.x > 2.5, p => { ..p, x: -2.0, })
  let inner = first_where(original, p => p.x < -0.5 && p.x > -1.5)
  cage.points[inner] = { ..cage.points[inner], x: 0.5, }
  let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Negative, 1.0e-6)
  same_points(made.cage.points, original)
}

///|
/// Averaging, a point dragged 2.5 mm across the plane and past its partner. The partner, placed by
/// its own neighbours first, brings it back.
test "a point dragged past its partner is averaged back" {
  let original = block((6, 2, 2), (3, 1, 1))
  let cage = original.copy()
  let dragged = first_where(original, p => p.x > 0.5 && p.x < 1.5)
  cage.points[dragged] = cage.points[dragged] - at(2.5, 0, 0)
  let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Average, 1.0e-6)
  same_points(made.cage.points, original)
}

///|
/// Rings at x = -10 and x = 14, both within the tolerance of the plane.
test "a tolerance wider than the cage still pairs" {
  let original = block((20, 2, 2), (1, 1, 1))
  let cage = moved(original, p => p.x > 0.0, p => { ..p, x: 14.0, })
  let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Positive, 12)
  assert_eq(made.symmetry.partners, nearest(original, across_x))
  assert_eq(made.report.mismatched, 0)
  assert_true(made.cage.points.all(p => p.x.abs() == 14.0))
}

///|
/// Parts of small cages moved farther than the cage is large. Each case needs another part of the
/// search: to count the points that miss before adding up by how much, more than one image, the
/// face nearest to the plane as a start besides the farthest one, the farthest one, starts with
/// rare corners, and images taken in the order of their place in the shell.
test "parts moved far away keep their pairs" {
  let check = (original : Cage, moves, d) => {
    let map = @geom.SymmetryMap::Mirror(plane(at(1, 0, 0), 0))
    match pair(moved(original, moves, by(d)), map, { left: PAIR_WORK, }) {
      Ok(found) => assert_eq(found.partners, nearest(original, across_x))
      Err(_) => fail("no pairing")
    }
  }
  let sheet = (rows : Int32) => {
    shape("plane", (2, rows.to_double(), 1), (2, rows, 1))
  }
  let right = (p : @values.Vec3) => p.x > 0.5
  let left_top = (p : @values.Vec3) => p.z > 0.5 && p.x < -0.5
  let right_top = (p : @values.Vec3) => p.z > 1.5 && p.x > -0.5 && p.y < 0.5
  check(sheet(2), right, at(0, 4, 0))
  check(block((4, 4, 4), (2, 2, 2)), left_top, at(30, 0, 0))
  check(block((4, 4, 4), (2, 2, 2)), right_top, at(0, 0, 30))
  check(sheet(8), right, at(0, -40, 0))
  let ring = shape("torus", (40, 40, 30), (1, 1, 1), radii=(20, 7))
  check(ring, right, at(0, 4, 0))
}

///|
/// The right end of a bar turned by half a turn. Each corner then lies exactly at the mirror image
/// of the opposite one, but those pairs do not split the bar into two halves.
test "a twisted bar is untwisted" {
  let original = block((20, 4, 2), (1, 1, 1))
  let cage = moved(original, p => p.x > 0.0, p => at(p.x, -p.y, -p.z))
  let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Negative, 1.0e-6)
  assert_eq(made.symmetry.partners, nearest(original, across_x))
  same_points(made.cage.points, original)
}

///|
/// Two wing halves 10 mm apart with nothing on the plane, one tip pulled.
test "separate halves pair with each other" {
  let wing = block((4, 2, 2), (2, 1, 1))
  let original = pieces(wing, [by(at(5, 0, 0)), by(at(-5, 0, 0))])
  let cage = original.copy()
  let tip = first_where(original, p => p.x < -6.0)
  cage.points[tip] = cage.points[tip] + at(-3, 0.5, 0)
  let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Positive, 1.0e-6)
  assert_eq(made.symmetry.partners, nearest(original, across_x))
  assert_eq(
    (made.report.groups, made.report.mismatched),
    (wing.points.length(), 2),
  )
  same_points(made.cage.points, original)
}

///|
/// Two halves 0.6 mm apart, the right one moved by 0.1 mm, so that every point misses its partner,
/// and one corner of each 0.1 mm across the plane: each half still pairs with the other one, not
/// with itself.
test "drifted separate halves pair with each other" {
  let wing = block((4, 2, 2), (2, 1, 1))
  let original = pieces(wing, [by(at(2.3, 0, 0)), by(at(-2.3, 0, 0))])
  let cage = moved(original, p => p.x > 0.0, by(at(0, 0.1, 0)))
  for side in [1.0, -1.0] {
    let inner = first_where(original, p => {
      p.x.abs() < 1.0 && p.x * side > 0.0 && p.y * side > 0.0
    })
    cage.points[inner] = cage.points[inner] - at(0.4 * side, 0, 0)
  }
  let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Average, 1.0e-6)
  assert_eq(made.symmetry.partners, nearest(original, across_x))
}

///|
/// Unit sheets parallel to the plane at `x`, from `y` on, added to a cage; every second one lists
/// its corners the other way round, as a mirror image does.
fn with_sheets(cage : Cage, sheets : Array[(Double, Double)]) -> Cage {
  let out = cage.copy()
  for index, sheet in sheets {
    let (x, y) = sheet
    let first = out.points.length()
    let corners = [
      at(x, y, 0),
      at(x, y + 1.0, 0),
      at(x, y + 1.0, 1),
      at(x, y, 1),
    ]
    if index % 2 == 1 {
      corners.rev_in_place()
    }
    out.points.append(corners)
    out.faces.push([first, first + 1, first + 2, first + 3])
  }
  out
}

///|
/// A bar across the plane and two equal sheets beside it. With both sheets on one side of the
/// plane the layout still pairs them, but the plane does not pass between them: that pairing would
/// carry one sheet across instead of mirroring it. So it is for two rows of two sheets, one row on
/// either side and 10 mm along the plane from the other, where each sheet is nearest to the image
/// of its neighbour. With one sheet on either side they mirror each other.
test "separate pieces on one side of the plane are not mirrored" {
  let bar = block((4, 2, 2), (2, 1, 1))
  let rows = [(1.0, 0.0), (2.0, 0.0), (-1.0, 10.0), (-2.0, 10.0)]
  for
    cage in [
      with_sheets(bar, [(5, 3), (6, 3)]),
      with_sheets(bar, [(-5, 3), (-6, 3)]),
      with_sheets(Cage::new([], []), rows),
    ] {
    for keep in keeps {
      assert_eq(mirror_refusal(cage, plane(at(1, 0, 0), 0), keep), NOT_MIRRORED)
    }
  }
  // Sheets at x = 5 and x = -6: the kept one stays, or both meet 5.5 mm from the plane.
  let cage = with_sheets(bar, [(5, 3), (-6, 3)])
  for i, x in [5.0, 6.0, 5.5] {
    let made = cage.make_mirrored(plane(at(1, 0, 0), 0), keeps[i], 1.0e-6)
    same_points(made.cage.points, with_sheets(bar, [(x, 3), (-x, 3)]))
  }
}

///|
/// Bars at x = -20 and 20 with two cubes between them, whose faces have the same corners as the
/// ends of the bars. The right bar is three times as long, and moved along the plane by up to
/// 500 mm.
test "a changed part finds its counterpart among others" {
  let bar = block((4, 2, 2), (2, 1, 1))
  let cube = block((2, 2, 2), (1, 1, 1))
  let parts = right => {
    let out = pieces(bar, [by(at(-20, 0, 0)), right])
    let cubes = pieces(cube, [by(at(0, 0, 0)), by(at(0, 0, 4))])
    let first = out.points.length()
    out.points.append(cubes.points)
    out.faces.append(cubes.faces.map(f => f.map(v => v + first)))
    out
  }
  let original = parts(by(at(20, 0, 0)))
  for away in [0.0, 10.0, 500.0] {
    let cage = parts(p => at(3.0 * p.x + 20.0, p.y + away, p.z))
    let made = cage.make_mirrored(plane(at(1, 0, 0), 0), Negative, 1.0e-6)
    same_points(made.cage.points, original)
  }
}

///|
/// A plane tilted until it cuts through the corners of both halves. The corners of the kept half
/// beyond it would fold the faces beside them, wherever they go.
test "a plane through the corners of both halves is refused" {
  let cage = block((8, 4, 2), (1, 4, 1))
  assert_eq(mirror_refusal(cage, plane(at(7, 24, 0), 0), Positive), across(2))
  let made = cage.make_mirrored(plane(at(3, 24, 0), 0), Positive, 1.0e-6)
  assert_eq(made.symmetry.partners, nearest(cage, across_y))
}

///|
/// The column of six points on +X pulled by (9, 3, 2), the one a quarter turn on kept.
test "a pulled sector returns to the kept one" {
  let original = eight_columns()
  let pull = at(9, 3, 2)
  let cage = moved(original, p => p.x > 1.0 && p.y.abs() < 1.0e-9, by(pull))
  let quarter = first_where(original, p => p.y > 1.0 && p.x.abs() < 1.0e-9)
  let made = cage.make_repeated(about_z(8), Sector(quarter), 1.0e-6)
  same_points(made.cage.points, original)
  assert_eq(made.cage.points[quarter], original.points[quarter])
  assert_eq(made.symmetry.partners, nearest(original, spun(45)))
  // A pulled point misses its partner, and so does the point turned onto it.
  let report = made.report
  assert_eq(
    (report.groups, report.fixed, report.moved, report.mismatched),
    (6, 0, 6, 12),
  )
  assert_true((report.largest_move - 94.0.sqrt()).abs() < 1.0e-12)
  // Averaged, every sector takes an eighth of the pull, turned with it.
  let averaged = cage.make_repeated(about_z(8), Average, 1.0e-6)
  let first = first_where(original, p => p.x > 1.0 && p.y.abs() < 1.0e-9)
  let wanted = original.points[first] + pull.scale(0.125)
  assert_true(averaged.cage.points[first].dist(wanted) < 1.0e-12)
}

///|
test "a refused number of sectors names the ones that fit" {
  let refused = (cage, axis) => repeat_refusal(cage, axis, Average)
  // A tube's faces also repeat 12 and 24 times when a turn about the axis goes with one around the
  // tube's own section; that is no turn about the axis.
  let tube = eight_columns()
  for sectors in [3, 5, 6, 12, 16, 24] {
    assert_eq(
      refused(tube, about_z(sectors)),
      not_repeated(sectors, Some([2, 4, 8])),
    )
  }
  for sectors in [2, 4, 8] {
    let report = tube.make_repeated(about_z(sectors), Average, 1.0e-6).report
    assert_eq(
      (report.groups, report.fixed, report.moved, report.mismatched),
      (48 / sectors, 0, 0, 0),
    )
  }
  // The square grids of the cylinder's caps repeat four times; their centres lie on the axis.
  let cylinder = shape("cylinder", (40, 40, 30), (1, 2, 1))
  // A centre dragged off the axis changes nothing, since it would be put back.
  let centre = first_where(cylinder, p => p.x == 0.0 && p.y == 0.0)
  let dragged = cylinder.copy()
  dragged.points[centre] = { ..dragged.points[centre], x: 1.0, }
  for cage in [cylinder, dragged] {
    assert_eq(refused(cage, about_z(8)), not_repeated(8, Some([2, 4])))
  }
  assert_eq(cylinder.make_repeated(about_z(4), Average, 1.0e-6).report.fixed, 2)
  // A cube turns three times about its diagonal. That is no turn about Z, also when the top has
  // drifted by 0.1 mm.
  let cube = moved(
    block((20, 20, 20), (1, 1, 1)),
    p => p.z > 0.0,
    by(at(0.1, 0, 0)),
  )
  assert_eq(refused(cube, about_z(3)), not_repeated(3, Some([2, 4])))
  // Four turns of the ring's faces also lead around an axis across the ring, but not by quarters.
  let ring = shape("torus", (1, 1, 1), (1, 1, 1), radii=(20, 7))
  let about_x = @geom.CircularAxis::new(at(0, 0, 0), at(1, 0, 0), 4).unwrap()
  assert_eq(refused(ring, about_x), not_repeated(4, Some([2])))
  let beside = @geom.CircularAxis::new(at(100, 0, 0), at(0, 0, 1), 4).unwrap()
  assert_eq(
    refused(tube, beside),
    "the circular symmetry axis does not pass through the Form",
  )
}

///|
/// One quad with its corners at (9, -5), (-12, 16), (-15, 8) and (-13, 4). Its layout repeats
/// twice and four times. Its opposite corners (-12, 16) and (-13, 4) do not lie opposite each
/// other, so it is refused for two sectors: by where the corners lie, which says nothing about
/// four. With four, the corners meet at the mean of the first, the second turned back a quarter to
/// (16, 12), the third turned back a half to (15, -8) and the fourth turned on a quarter to
/// (-4, -13): (9, -3.5). Three is refused by the layout, which rules out six, and names four as
/// well.
test "a number the positions refuse does not rule out its multiples" {
  let quad = Cage::new(
    [at(9, -5, 0), at(-12, 16, 0), at(-15, 8, 0), at(-13, 4, 0)],
    [[0, 1, 2, 3]],
  )
  for sectors in [2, 3] {
    assert_eq(
      repeat_refusal(quad, about_z(sectors), Average),
      not_repeated(sectors, Some([4])),
    )
  }
  let square = Cage::new(
    [at(9, -3.5, 0), at(3.5, 9, 0), at(-9, 3.5, 0), at(-3.5, -9, 0)],
    [[0, 1, 2, 3]],
  )
  let made = quad.make_repeated(about_z(4), Average, 1.0e-6)
  same_points(made.cage.points, square)
}

///|
/// Both poles of the sphere belong on the axis, so neither can name a sector.
test "poles go onto the axis" {
  let cage = shape("sphere", (40, 40, 40), (1, 1, 1))
  let south = cage.points.length() - 1
  assert_eq(cage.points[0], at(0, 0, 20))
  cage.points[0] = cage.points[0] + at(300, -200, 5)
  let made = cage.make_repeated(about_z(4), Average, 1.0e-6)
  assert_eq(made.cage.points[0], at(0, 0, 25))
  assert_eq((made.report.fixed, made.report.mismatched), (2, 1))
  assert_eq(repeat_refusal(cage, about_z(4), Sector(0)), NAMES_NO_SECTOR)
  assert_eq(repeat_refusal(cage, about_z(4), Sector(south)), NAMES_NO_SECTOR)
  assert_eq(
    repeat_refusal(cage, about_z(4), Sector(south + 1)),
    "the point that names the kept sector does not exist",
  )
}

///|
/// A hub ring of radius 0.5 whose points drifted 0.3 mm sideways, one way and the other in turn:
/// none of them is about one sector on from the last, yet the layout repeats, and the drifts
/// cancel.
test "a ring drifted near the axis only mismatches" {
  let original = rings([0.5, 10, 20])
  let cage = original.copy()
  for k in 0..<8 {
    let p = cage.points[k]
    let far = if k % 2 == 0 { 0.6 } else { -0.6 }
    cage.points[k] = p + at(-p.y * far, p.x * far, 0)
  }
  let made = cage.make_repeated(about_z(8), Average, 0.01)
  assert_eq(made.symmetry.partners, nearest(original, spun(45)))
  assert_eq((made.report.fixed, made.report.mismatched), (0, 8))
  same_points(made.cage.points, original)
}

///|
test "a ring within the tolerance of the axis still turns" {
  let cage = rings([0.005, 10])
  let made = cage.make_repeated(about_z(8), Average, 0.01)
  assert_eq(made.symmetry.partners, nearest(cage, spun(45)))
  assert_eq((made.report.fixed, made.report.mismatched), (0, 0))
}

///|
/// Four blades 10 mm out, a quarter turn apart, the tip of the second one pulled.
test "separate blades turn onto each other" {
  let blade = pieces(block((8, 2, 1), (2, 1, 1)), [by(at(10, 0, 0))])
  let original = pieces(blade, [spun(0), spun(90), spun(180), spun(270)])
  let cage = original.copy()
  let tip = first_where(original, p => p.y > 13.0)
  cage.points[tip] = cage.points[tip] + at(0.5, 2, 0)
  let made = cage.make_repeated(about_z(4), Sector(0), 1.0e-6)
  assert_eq(made.symmetry.partners, nearest(original, spun(90)))
  assert_eq(
    (made.report.groups, made.report.fixed, made.report.mismatched),
    (blade.points.length(), 0, 2),
  )
  same_points(made.cage.points, original)
  // Twice around, the edges do not lead from the kept blade to the two beside it. Of those the one
  // nearer by angle counts, at 90 degrees for a point at 4.
  let cage = original.copy()
  let tip = first_where(original, p => p.y < -13.0)
  cage.points[tip] = cage.points[tip] - at(0, 2, 0)
  let kept = first_where(original, p => p.x > 13.0 && p.y > 0.0)
  let made = cage.make_repeated(about_z(2), Sector(kept), 1.0e-6)
  same_points(made.cage.points, original)
}

///|
/// The long edges run 157 degrees around the axis, from (10, 2) to (-10, 2), and nothing is folded.
test "a slender bar repeats twice" {
  let bar = block((20, 4, 2), (1, 1, 1))
  let made = bar.make_repeated(about_z(2), Average, 1.0e-6)
  assert_eq(made.symmetry.partners, nearest(bar, spun(180)))
  same_points(made.cage.points, bar)
}

///|
/// A quarter around the point at 0 degrees ends at 45: the point there is kept, pulled out to 25
/// mm, and not the one at -45 degrees.
test "the kept sector reaches half a sector either side" {
  let expected = rings([10, 20])
  let cage = expected.copy()
  cage.points[9] = cage.points[9].scale(1.25)
  let made = cage.make_repeated(about_z(4), Sector(8), 1.0e-6)
  for k in [9, 11, 13, 15] {
    expected.points[k] = expected.points[k].scale(1.25)
  }
  same_points(made.cage.points, expected)
}

///|
/// Flat rings of radius 10 and 20, repeated about x = 12. The column at -X lies 22 and 32 mm from
/// that axis and repeats, although the whole inner ring lies on that side of the axis, its point at
/// +X at the very same angle. At +X the outer point lies 8 mm from the axis on one side and its
/// neighbour 2 mm on the other, so the turned edges would cross on the axis.
test "an axis off the middle keeps a sector or refuses" {
  let cage = rings([10, 20])
  let axis = @geom.CircularAxis::new(at(12, 0, 0), at(0, 0, 1), 8).unwrap()
  let over = by(at(12, 0, 0))
  same_points(
    cage.make_repeated(axis, Sector(12), 1.0e-6).cage.points,
    pieces(rings([22, 32]), [over]),
  )
  assert_eq(repeat_refusal(cage, axis, Sector(8)), WOULD_FOLD)
  // Averaged, the rings move to the axis.
  same_points(
    cage.make_repeated(axis, Average, 1.0e-6).cage.points,
    pieces(cage, [over]),
  )
}

///|
/// The outer point at 90 degrees drifted to the angle of the one at 0: whichever of the two names
/// the sector stays.
test "the named point stays" {
  let cage = rings([10, 20])
  cage.points[10] = at(26, 1.0e-11, 0)
  for tried in [(8, 20.0), (10, 26.0)] {
    let (named, radius) = tried
    let made = cage.make_repeated(about_z(4), Sector(named), 1.0e-6)
    let points = made.cage.points
    assert_eq(points[named], cage.points[named])
    for turn in [(0.0, 8), (90.0, 10), (180.0, 12), (270.0, 14)] {
      let (k, copy) = turn
      // The copy at 90 degrees drifted to 0 and turns on from there.
      let from = if named == 10 { -90.0 } else { 0.0 }
      let place = spun(from)(spun(k)(at(radius, 0, 0)))
      assert_true(points[copy].dist(place) < 1.0e-9)
    }
  }
}

///|
/// A hub point dragged exactly onto the axis: the other sectors put it back.
test "a point dragged onto the axis returns" {
  let original = rings([10, 20])
  let cage = original.copy()
  cage.points[0] = at(0, 0, 0)
  for named in [8, 9, 12] {
    let made = cage.make_repeated(about_z(8), Sector(named), 1.0e-6)
    assert_eq(made.report.fixed, 0)
    same_points(made.cage.points, original)
  }
  // On the axis it has no angle, so it cannot name a sector itself.
  assert_eq(repeat_refusal(cage, about_z(8), Sector(0)), NAMES_NO_SECTOR)
}

///|
/// A box of four columns of five points. The top one of the column at (10, 10) is dragged across
/// the top face, past the corner opposite, to (-15, -15): the top now faces down. Its corners are
/// the four copies of one point, so it is a square around the axis again wherever that point is
/// kept. The sector of a point in another column gives the box back. Averaged, the dragged point
/// counts a quarter: (3 * 10 - 15) / 4 = 3.75.
test "a face around the axis that was turned over is put back" {
  let original = block((20, 20, 20), (1, 1, 4))
  let dragged = first_where(original, p => p == at(10, 10, 10))
  let cage = original.copy()
  cage.points[dragged] = at(-15, -15, 10)
  for kept, p in original.points {
    if p.x < 0.0 || p.y < 0.0 {
      let made = cage.make_repeated(about_z(4), Sector(kept), 1.0e-6)
      same_points(made.cage.points, original)
      assert_eq((made.report.moved, made.report.mismatched), (1, 2))
    } else {
      // The sector of a point in the dragged one's column reaches it along their edge, which runs
      // from (10, 10) to (-15, -15), across the axis.
      assert_eq(repeat_refusal(cage, about_z(4), Sector(kept)), WOULD_FOLD)
    }
  }
  same_points(
    cage.make_repeated(about_z(4), Average, 1.0e-6).cage.points,
    moved(original, p => p.z == 10.0, p => at(p.x * 0.375, p.y * 0.375, 10)),
  )
}

///|
/// A cube, twice about X. Its end face at x = 10 lies around the axis: (10, 10), (-10, 10) and
/// their copies (-10, -10), (10, -10) in y and z. The point at (-10, 10) is dragged past its
/// neighbour to (12, 10). With its sector kept, its copy lands at (-12, -10) and the end face runs
/// (10, 10), (12, 10), (-10, -10), (-12, -10): the other way around, though no point was placed by
/// its neighbours and with two sectors no edge counts as across the axis.
test "a sector dragged over its neighbour is refused" {
  let cage = block((20, 20, 20), (1, 1, 1))
  let dragged = first_where(cage, p => p == at(10, -10, 10))
  cage.points[dragged] = at(10, 12, 10)
  let axis = @geom.CircularAxis::new(at(0, 0, 0), at(1, 0, 0), 2).unwrap()
  assert_eq(repeat_refusal(cage, axis, Sector(dragged)), WOULD_FOLD)
}

///|
/// Two separate square sheets of 8 mm around (1, 0, 0) and (-1, 0, 0.1): the axis passes through
/// both. Each is the other's half-turn copy, so the copy of the kept one would lie in its plane and
/// cover it from x = -3 to 3. Around (5, 0, 0) and (-5, 0, 0.1) the axis passes between them and
/// the second becomes the copy of the first, at z = 0: its corner at (1, -4) goes to (-1, 4). The
/// top of a cube lies around the axis too, but it is its own copy; that of a block of two segments
/// is two faces that meet along an edge through the axis, which passes through neither.
test "a sheet the axis passes through is not copied onto itself" {
  let sheets = (x : Double, z : Double) => {
    let square = (x : Double, z : Double) => {
      [
        at(x - 4.0, -4, z),
        at(x + 4.0, -4, z),
        at(x + 4.0, 4, z),
        at(x - 4.0, 4, z),
      ]
    }
    Cage::new([..square(x, 0), ..square(-x, z)], [[0, 1, 2, 3], [4, 5, 6, 7]])
  }
  for keep in ([Sector(0), Sector(4), Average] : Array[CircularKeep]) {
    assert_eq(repeat_refusal(sheets(1, 0.1), about_z(2), keep), WOULD_FOLD)
  }
  let made = sheets(5, 0.1).make_repeated(about_z(2), Sector(0), 1.0e-6)
  assert_eq(made.symmetry.partners, [6, 7, 4, 5, 2, 3, 0, 1])
  same_points(made.cage.points, sheets(5, 0))
  for segments in [(1, 1, 1), (2, 1, 1)] {
    let cage = block((20, 20, 20), segments)
    let made = cage.make_repeated(about_z(2), Average, 1.0e-6)
    same_points(made.cage.points, cage)
  }
}

///|
/// Faces are not tested against each other. Four separate sheets around the axis, at 0, 90, 180
/// and 270 degrees, each from 2 to 4 mm out and 60 degrees wide: with s = sqrt(3) the first has
/// its inner corners at (s, -1) and (s, 1) and its outer ones at (2 s, -2) and (2 s, 2). Its outer
/// corners are dragged to (2, -2 s) and (2, 2 s), 120 degrees apart, and its sector is kept. No
/// face is turned over, no edge runs across the axis and the axis passes through no face, so the
/// other three become its quarter turns, and each lies in the next for 30 degrees. This pins that
/// the result is made; a check of faces against each other would refuse it.
test "copies that overlap away from the axis are made" {
  let s = 3.0.sqrt()
  let given = [(s, -1.0), (2.0 * s, -2.0), (2.0 * s, 2.0), (s, 1.0)]
  let dragged = [(s, -1.0), (2.0, -2.0 * s), (2.0, 2.0 * s), (s, 1.0)]
  let sheets = (
    first : Array[(Double, Double)],
    others : Array[(Double, Double)],
  ) => {
    let points = []
    let faces = []
    for k in 0..<4 {
      for corner in (if k == 0 { first } else { others }) {
        let (x, y) = corner
        // Quarter turns about Z.
        points.push(
          match k {
            0 => at(x, y, 0)
            1 => at(-y, x, 0)
            2 => at(-x, -y, 0)
            _ => at(y, -x, 0)
          },
        )
      }
      faces.push([4 * k, 4 * k + 1, 4 * k + 2, 4 * k + 3])
    }
    Cage::new(points, faces)
  }
  let cage = sheets(dragged, given)
  let made = cage.make_repeated(about_z(4), Sector(0), 1.0e-6)
  assert_eq(made.symmetry.partners, Array::makei(16, v => (v + 4) % 16))
  same_points(made.cage.points, sheets(dragged, dragged))
  assert_true(made.cage.points[5].dist(at(2.0 * s, 2, 0)) < 1.0e-12)
}

///|
/// Copies that would end on the axis are refused as that, not as a fold. A closed cage of six
/// faces between two poles on the axis, at z = 5 and -5: each face runs from the top pole down one
/// of six points around the axis to the bottom pole and up the next, so those six have only the
/// poles for neighbours. Four of them lie at (17, 10, 0), (-17, 10, 0) and half a turn from each.
/// The other two should lie half a turn apart too, but one was dragged from (-5, 0, 0) to
/// (5, 0, 1), beside its partner at (5, 0, 0): turned back by half a turn it lies at (-5, 0, 1),
/// and the average of the two is (0, 0, 0.5), on the axis. The poles belong on the axis and say
/// nothing of where the pair belongs. Left at (-5, 0, 0) the cage is made as it is.
test "copies that would end on the axis with no neighbour to place them are refused as that" {
  let melon = dragged => {
    Cage::new(
      [
        at(0, 0, 5),
        at(0, 0, -5),
        at(5, 0, 0),
        at(17, 10, 0),
        at(-17, 10, 0),
        dragged,
        at(-17, -10, 0),
        at(17, -10, 0),
      ],
      Array::makei(6, k => [0, 2 + k, 1, 2 + (k + 1) % 6]),
    )
  }
  assert_eq(
    repeat_refusal(melon(at(5, 0, 1)), about_z(2), Average),
    "points that belong around the axis would meet their copies on it (groups of copies: 1); move them off the axis, keep one sector instead of the average or move the axis",
  )
  let whole = melon(at(-5, 0, 0))
  let made = whole.make_repeated(about_z(2), Average, 1.0e-6)
  assert_eq(made.symmetry.partners, [0, 1, 5, 6, 7, 2, 3, 4])
  same_points(made.cage.points, whole)
}

///|
/// A point the cage does not have is refused before the layout is searched: a cube does not
/// repeat three times about Z.
test "a missing point is refused whatever the layout" {
  let cube = block((20, 20, 20), (1, 1, 1))
  for sectors in [3, 4] {
    assert_eq(
      repeat_refusal(cube, about_z(sectors), Sector(cube.points.length())),
      "the point that names the kept sector does not exist",
    )
  }
}

///|
/// The other numbers that fit only word the refusal, so a large cage is refused without them: a
/// tube of 2176 points in 64 columns repeats 2, 4, 8, 16, 32 and 64 times, and finding that takes
/// longer than the refusal is worth. For a torus of 256 points in 16 columns they are named.
test "a large cage is refused without the numbers that fit" {
  let tube = shape("tube", (40, 40, 30), (16, 16, 16), radii=(20, 12))
  assert_eq(tube.points.length(), 2176)
  assert_eq(repeat_refusal(tube, about_z(3), Average), not_repeated(3, None))
  let torus = shape("torus", (40, 40, 30), (4, 4, 1), radii=(20, 7))
  assert_eq(torus.points.length(), 256)
  assert_eq(
    repeat_refusal(torus, about_z(3), Average),
    not_repeated(3, Some([2, 4, 8, 16])),
  )
}

///|
/// The sharpness on each of the given edges.
fn sharpness(cage : Cage, edges : Array[(Int32, Int32)]) -> Array[Double] {
  edges.map(e => {
    match
      cage.edge_creases.iter().find_first(c => key(c.a, c.b) == key(e.0, e.1)) {
      Some(c) => c.sharpness
      None => 0.0
    }
  })
}

///|
fn corner_creases(cage : Cage) -> Array[(Int32, Double)] {
  let out = cage.vertex_creases.map(c => (c.vertex, c.sharpness))
  out.sort()
  out
}

///|
/// Sharpness 2 on a corner at -X, 5 on its partner, 3 on an edge at -X only.
test "a mirror copies the creases of the kept side" {
  let cage = block((40, 40, 40), (2, 2, 2))
  let partners = Symmetry::new(cage, 0).partners
  let corner = first_where(cage, p => p.x < -1.0 && p.y > 1.0 && p.z > 1.0)
  let edge = edges_where(cage, p => p.x < -1.0)[0]
  let edges = [edge, (partners[edge.0], partners[edge.1])]
  let seam = first_where(cage, p => p.x == 0.0)
  let creased = cage
    .with_creases([edge], [], 3)
    .with_creases([], [corner], 2)
    .with_creases([], [partners[corner]], 5)
    .with_creases([], [seam], 1)
  let about = plane(at(1, 0, 0), 0)
  let of_corner = (s : Double) => {
    let out = [(corner, s), (partners[corner], s)]
    out.sort()
    out
  }
  for i, wanted in [(5.0, 0.0), (2.0, 3.0), (5.0, 3.0)] {
    let made = creased.make_mirrored(about, keeps[i], 1.0e-6)
    made.symmetry.validate_reflection(made.cage)
    let corners = [..of_corner(wanted.0), (seam, 1.0)]
    corners.sort()
    assert_eq(corner_creases(made.cage), corners)
    assert_eq(sharpness(made.cage, edges), [wanted.1, wanted.1])
    // A crease only on the side that gives way is dropped, not written with sharpness 0.
    assert_eq(
      made.cage.edge_creases.length(),
      if wanted.1 > 0.0 {
        2
      } else {
        0
      },
    )
  }
  // Averaged, the sharper of the two corners wins, whichever of them comes first.
  for tried in [(2.0, 5.0), (5.0, 2.0)] {
    let (a, b) = tried
    let creased = cage
      .with_creases([], [corner], a)
      .with_creases([], [partners[corner]], b)
    let made = creased.make_mirrored(about, Average, 1.0e-6).cage
    assert_eq(corner_creases(made), of_corner(5))
  }
  // Creases that are mirrored already stay as they were written.
  let mirrored = cage.with_creases(edges, [], 4)
  mirrored.edge_creases.rev_in_place()
  assert_true(
    mirrored.make_mirrored(about, Positive, 1.0e-6).cage.edge_creases ==
    mirrored.edge_creases,
  )
}

///|
/// Eight sectors leave one column of the tube in the kept one. The edges to both columns beside it
/// touch it, and the sharper one is copied. Its corner crease is copied, not the one farther away.
test "a circular repeat copies the creases of the kept sector" {
  let cage = eight_columns()
  // The outer top rim, one point every 45 degrees from +X on.
  let rim = Array::makei(8, k => 16 + k)
  for k, v in rim {
    let place = spun(45.0 * k.to_double())(at(20, 0, 15))
    assert_true(cage.points[v].dist(place) < 1.0e-12)
  }
  let around = (k : Int32) => (rim[k % 8], rim[(k + 1) % 8])
  let all = Array::makei(8, around)
  let creased = cage
    .with_creases([around(1)], [rim[2]], 2)
    .with_creases([around(2)], [rim[5]], 5)
  let tries : Array[(CircularKeep, Double, Double)] = [
    (Sector(rim[2]), 5, 2),
    (Sector(rim[1]), 2, 0),
    (Sector(rim[3]), 5, 0),
    (Average, 5, 5),
  ]
  for tried in tries {
    let (keep, edge, corner) = tried
    let made = creased.make_repeated(about_z(8), keep, 1.0e-6)
    made.symmetry.validate_reflection(made.cage)
    let made = made.cage
    assert_eq(sharpness(made, all), Array::make(8, edge))
    assert_eq(made.edge_creases.length(), 8)
    assert_eq(made.vertex_creases.length(), if corner > 0.0 { 8 } else { 0 })
    for c in made.vertex_creases {
      assert_true(rim.contains(c.vertex) && c.sharpness == corner)
    }
  }
  // A sector without a crease takes the others' away.
  let bare = creased.make_repeated(about_z(8), Sector(rim[6]), 1.0e-6).cage
  assert_true(bare.edge_creases.is_empty() && bare.vertex_creases.is_empty())
}

///|
test "the partners are recorded and the kept half stays" {
  let original = block((6, 4, 2), (2, 2, 1))
  let cage = original.copy()
  let pulled = first_where(original, p => p.y > 1.0)
  cage.points[pulled] = cage.points[pulled] + at(0, 3, -4)
  let made = cage.make_mirrored(plane(at(0, 2, 0), 0), Negative, 1.0e-6)
  assert_true(made.symmetry == Symmetry::new(original, 1))
  same_points(made.cage.points, original)
  assert_eq((made.report.moved, made.report.largest_move), (1, 5.0))
}

///|
test "refusals name the reason" {
  let repeats = "the cage layout does not repeat 3 times around this axis"
  assert_eq(
    not_repeated(3, Some([2, 4, 8])),
    "\{repeats}; it repeats 2, 4 or 8 times",
  )
  assert_eq(not_repeated(3, Some([5])), "\{repeats}; it repeats 5 times")
  assert_true(
    not_repeated(3, Some([])).has_prefix(
      "\{repeats}, nor any other number of times",
    ),
  )
  assert_eq(
    not_repeated(3, None),
    "\{repeats}; the cage is too large to try other numbers",
  )
  // Both points of each inner pair on the plane would end in one place.
  let about = plane(at(1, 0, 0), 0)
  let bar = block((6, 2, 2), (3, 1, 1))
  let flat = moved(bar, p => p.x.abs() < 2.0, p => { ..p, x: 0.0, })
  assert_eq(mirror_refusal(flat, about, Positive), across(4))
  // Two corners of the kept side in one place.
  let corners = points_where(bar, p => p.x > 2.0)
  bar.points[corners[0]] = bar.points[corners[1]]
  assert_true(mirror_refusal(bar, about, Positive).contains("coincident"))
}
