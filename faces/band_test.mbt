// New in this port: which bands of round faces Delete Face closes. The numbers and the texts are
// SolidCraft 0.70.0's for the same designs (f105003, f440012, f441034, f441084, f441138, f442077
// and others of its random sets), except where a comment says how they follow by hand.

///|
/// A profile (radius, height) turned by an angle about Z, from X towards -Y.
fn part_turn(
  points : Array[(Double, Double)],
  degrees : Double,
) -> @brep.Brep raise {
  let front : @values.Plane = { origin: ground.origin, x: ground.x, y: up, }
  let n = points.length()
  @primitives.revolve_region(
    front,
    {
      outer: {
        segs: Array::makei(n, i => line2(points[i], points[(i + 1) % n])),
      },
      holes: [],
    },
    @values.vec2(0.0, 0.0),
    @values.vec2(0.0, 1.0),
    degrees * PI / 180.0,
  ).brep
}

///|
/// The face over the middle of a side of the profile, halfway round.
fn side_of(
  b : @brep.Brep,
  points : Array[(Double, Double)],
  side : Int32,
  degrees : Double,
) -> Int32 raise {
  let p = points[side - 1]
  let q = points[side % points.length()]
  let r = (p.0 + q.0) / 2.0
  let z = (p.1 + q.1) / 2.0
  let a = degrees * PI / 360.0
  let mesh = @tess.tessellate(b, Display(Fine))
  let mut best = 1.0e300
  let mut face = -1
  // whichever way the turn goes
  for y in [r * @det.sin(a), -r * @det.sin(a)] {
    let at = at3(r * @det.cos(a), y, z)
    for k, t in mesh.triangles {
      let d = triangle_gap(
        mesh.positions[t.0],
        mesh.positions[t.1],
        mesh.positions[t.2],
        at,
      )
      if d < best {
        best = d
        face = mesh.face_of_triangle[k]
      }
    }
  }
  face
}

///|
fn band_refusal(
  points : Array[(Double, Double)],
  sides : Array[Int32],
  degrees : Double,
) -> String raise {
  let b = part_turn(points, degrees)
  let faces = sides.map(s => side_of(b, points, s, degrees))
  refusal(() => @faces.delete_faces(b, faces, grow=true))
}

///|
fn band_deleted(
  points : Array[(Double, Double)],
  sides : Array[Int32],
  degrees : Double,
) -> @faces.Edited raise {
  let b = part_turn(points, degrees)
  @faces.delete_faces(
    b,
    sides.map(s => side_of(b, points, s, degrees)),
    grow=true,
  )
}

///|
const CHAIN : String = "to remove a tangent chain of rounds, select all the round faces"

///|
test "cones round a gap aren't run on out of its reach" {
  // f105003: they would meet on the axis, the body four times as large
  let why = band_refusal([(16.0, -4.0), (34.0, 3.0), (27.0, 24.0)], [3], 90.0)
  assert_true(why.contains(CHAIN) && why.contains("(a cone), borders face"))
  // f440012, f441063
  assert_true(
    band_refusal([(15.0, -5.0), (26.0, -3.0), (25.0, 11.0)], [3], 60.0).contains(
      CHAIN,
    ),
  )
  assert_true(
    band_refusal([(12.0, -5.5), (20.5, 0.0), (23.5, 23.5)], [1], 90.0).contains(
      CHAIN,
    ),
  )
  // f441084: a cone opening out over a cylinder and a chamfer, 4.8 times the body
  assert_true(
    band_refusal(
      [
        (0.0, 0.0),
        (4.5, 0.0),
        (10.0, 4.0),
        (10.0, 16.0),
        (5.0, 20.0),
        (0.0, 20.0),
      ],
      [4, 3],
      180.0,
    ).contains("no round or chamfer could be taken off with this selection"),
  )
}

///|
test "a flat face beside a gap in a part turn may lose its edges" {
  // f441138, f441079, f441047
  for
    x in [
      (
        [(0.0, 0.0), (11.0, 0.0), (13.5, 12.5), (12.0, 14.0), (0.0, 14.0)],
        2,
        90.0,
        "-Z (down)",
      ),
      (
        [
          (0.0, 0.0),
          (9.5, 0.0),
          (9.5, 9.5),
          (6.5, 12.0),
          (6.5, 16.0),
          (0.0, 16.0),
        ],
        2,
        45.0,
        "-Z (down)",
      ),
      (
        [(0.0, 0.0), (10.0, 0.0), (13.5, 3.0), (11.5, 13.5), (0.0, 13.5)],
        3,
        45.0,
        "+Z (up)",
      ),
    ] {
    let why = band_refusal(x.0, [x.1], x.2)
    assert_true(
      why.contains("the flat face facing \{x.3} would be left with no edges"),
      msg=why,
    )
  }
  // f441034, a quarter of a cylinder after it: a chamfer between a flat face and a cylinder is taken off first
  check(
    band_deleted(
      [(0.0, 0.0), (13.0, 0.0), (13.0, 4.5), (2.5, 9.5), (0.0, 9.5)],
      [3],
      90.0,
    ),
    1605.5 * PI / 4.0,
    area=146.25 * PI + 247.0,
    counts=(5, 9, 6),
  )
}

///|
test "walls run on through the part are refused" {
  // f441042: the groove's floor, its walls 5.5 and 5 deep
  let why = band_refusal(
    [
      (0.0, 0.0),
      (14.0, 0.0),
      (14.0, 5.5),
      (8.5, 5.5),
      (8.5, 8.0),
      (13.5, 8.0),
      (13.5, 29.5),
      (0.0, 29.5),
    ],
    [4],
    90.0,
  )
  assert_true(
    why.contains(
      "would run its neighbouring faces through the rest of the part",
    ),
  )
}

///|
test "a spline edge isn't stretched" {
  // f105005, f444005: the original keeps a tapered wall's edges as splines
  let sharp = block((0.0, 0.0, 0.0), (20.0, 12.0, 8.0))
  let b = @dress.chamfer(
      sharp,
      @dress.EdgePicks::at([at3(20.0, 12.0, 4.0)]),
      3.0,
    ).body
  let f = pick(b, 18.5, 10.5, 4.0)
  let why = refusal(() => {
    @faces.delete_faces(b, [f], grow=true, stiff=(_, _) => true)
  })
  assert_true(why.contains("has a curved edge that would have to stretch"))
  check(deleted(b, [(18.5, 10.5, 4.0)]), 1920.0, counts=(6, 12, 8))
  // a round is taken off another way
  let b = rounded(sharp, [at3(20.0, 12.0, 4.0)], 3.0)
  let f = pick(
    b,
    20.0 - 3.0 + 3.0 * 0.5.sqrt(),
    12.0 - 3.0 + 3.0 * 0.5.sqrt(),
    4.0,
  )
  check(
    @faces.delete_faces(b, [f], stiff=(_, _) => true),
    1920.0,
    counts=(6, 12, 8),
  )
}

///|
test "two chamfers of a cylinder run on until they meet" {
  // f900207: the wall between them deleted, two cones of 40 by 40 less their tips
  let b = turned([
    line2((0.0, 0.0), (9.0, 0.0)),
    line2((9.0, 0.0), (10.0, 1.0)),
    line2((10.0, 1.0), (10.0, 59.0)),
    line2((10.0, 59.0), (9.0, 60.0)),
    line2((9.0, 60.0), (0.0, 60.0)),
    line2((0.0, 60.0), (0.0, 0.0)),
  ])
  // from 9 at the ends to 39 halfway up
  check(
    deleted(b, [(0.0, -10.0, 30.0)], grow=true),
    2.0 * PI * 30.0 / 3.0 * (81.0 + 9.0 * 39.0 + 1521.0),
    counts=(4, 5, 3),
  )
}
