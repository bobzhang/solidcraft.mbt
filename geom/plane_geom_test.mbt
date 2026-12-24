///|
/// `p` turned by `angle` about the unit `axis` through `origin` (Rodrigues).
fn turned(
  p : @values.Vec3,
  origin : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> @values.Vec3 {
  let v = p - origin
  let (s, c) = @det.sin_cos(angle)
  origin +
  v.scale(c) +
  axis.cross(v).scale(s) +
  axis.scale(axis.dot(v) * (1.0 - c))
}

///|
fn target(origin : @values.Vec3, normal : @values.Vec3) -> @values.Plane {
  @geom.plane_from_normal(origin, normal).unwrap()
}

///|
/// A parallel target, facing either way, is a plain offset along the face's normal.
test "a parallel target is an offset" {
  let z = @values.vec3_z
  let at = @values.vec3(5.0, 5.0, 10.0)
  for n in [z, -z] {
    let t = target(@values.vec3(0.0, 0.0, 15.0), n)
    assert_eq(@geom.face_onto_plane(at, z, t), Some(Offset(5.0)))
  }
}

///|
/// A target at 45°: the face turns a quarter of a half turn, whichever way the target's
/// normal points, and three points of the face land on the target plane.
test "a tilted target turns the face onto it" {
  let v = @values.vec3
  let z = @values.vec3_z
  let at = v(5.0, 5.0, 15.0)
  for n in [v(1.0, 0.0, 1.0), v(-1.0, 0.0, -1.0), v(-1.0, 0.0, 1.0)] {
    let t = target(v(0.0, 0.0, 15.0), n)
    guard @geom.face_onto_plane(at, z, t)
      is Some(Turn(origin~, axis~, angle~, translate~)) else {
      fail("no turn for \{n}")
    }
    assert_true((angle - pi / 4.0).abs() < 1.0e-12)
    let moved_normal = turned(z, @values.vec3_zero, axis, angle)
    assert_true(moved_normal.dot(z) > 0.0, msg="still faces up")
    for p in [at, v(0.0, 0.0, 15.0), v(10.0, 10.0, 15.0)] {
      let q = turned(p, origin, axis, angle) + translate
      assert_true(t.height(q).abs() < 1.0e-9)
    }
  }
}

///|
/// A zero normal has no motion.
test "a zero normal has no motion" {
  let o = @values.vec3_zero
  assert_eq(@geom.face_onto_plane(o, o, target(o, @values.vec3_z)), None)
}

///|
test "oriented face matching preserves alignment and height boundaries" {
  let v = @values.vec3
  let (x, y, z) = (@values.vec3_x, @values.vec3_y, @values.vec3_z)
  let plane : @values.Plane = { origin: v(3.0, 5.0, 7.0), x, y, }
  // In-plane displacement is irrelevant; the height bound is inclusive.
  assert_true(plane.matches_oriented_face(v(100.0, -20.0, 7.25), z, 0.5, 0.25))
  assert_true(plane.matches_oriented_face(v(100.0, -20.0, 6.75), z, 0.5, 0.25))
  assert_false(plane.matches_oriented_face(v(3.0, 5.0, 7.5), z, 0.5, 0.25))
  assert_false(plane.matches_oriented_face(plane.origin, -z, 0.5, 0.25))
  // The alignment bound is strict, even at exact equality.
  assert_false(plane.matches_oriented_face(plane.origin, z, 1.0, 0.25))
  assert_false(plane.matches_oriented_face(plane.origin, x, 0.0, 0.25))
}

///|
let down : @values.Vec3 = { x: 0.0, y: 0.0, z: -1.0, }

///|
/// The square 0..10 × 0..10 at height `z`, by its corners, facing `normal`.
fn square(z : Double, normal : @values.Vec3) -> @geom.FlatOutline {
  let v = @values.vec3
  let points = [
    v(0.0, 0.0, z),
    v(10.0, 0.0, z),
    v(10.0, 10.0, z),
    v(0.0, 10.0, z),
  ]
  { normal, points, circles: [], }
}

///|
/// A disc of radius `r` about `(x, 0, z)`, facing `normal`: no points, one circle.
fn disc(
  x : Double,
  z : Double,
  r : Double,
  normal : @values.Vec3,
) -> @geom.FlatOutline {
  let centre = @values.vec3(x, 0.0, z)
  {
    normal,
    points: [],
    circles: [(centre, centre + @values.vec3(0.0, r, 0.0))],
  }
}

///|
/// A bottom face 1.5 above a top face it overlaps (moved on by 3 sideways): the gap is
/// 1.5 along the top face's normal; below the plane it is negative, and the move goes up.
test "a facing overlapping face is its height above the plane" {
  let z = @values.vec3_z
  let top = square(10.0, z).flush_target().unwrap()
  let by = @values.vec3(3.0, 0.0, 0.0)
  assert_eq(
    @geom.flush_gap(square(11.5, down), by, top, 2.0e-4),
    Some((1.5, z)),
  )
  assert_eq(
    @geom.flush_gap(square(9.0, down), @values.vec3_zero, top, 2.0e-4).map(f => {
      f.0
    }),
    Some(-1.0),
  )
}

///|
/// Facing the same way, tilted past the tolerance, side by side with no overlap, or with
/// a zero normal: no snap.
test "faces that do not face or overlap do not snap" {
  let o = @values.vec3_zero
  let top = square(10.0, @values.vec3_z).flush_target().unwrap()
  let gap = (normal, by) => {
    @geom.flush_gap(square(12.0, normal), by, top, 2.0e-4)
  }
  assert_eq(gap(@values.vec3_z, o), None)
  assert_eq(gap(@values.vec3(0.1, 0.0, -1.0), o), None)
  assert_eq(gap(down, @values.vec3(20.0, 0.0, 0.0)), None)
  assert_eq(gap(o, o), None)
  let nothing : @geom.FlatOutline = Default::default()
  assert_eq(nothing.flush_target(), None)
}

///|
/// Two discs, off centre from each other: a disc has no outline points, only its rim, so
/// they meet as long as their rims overlap (6 apart with radii 5 and 4), and not when they
/// are apart (12 apart).
test "off centre discs meet by their rims" {
  let o = @values.vec3_zero
  let z = @values.vec3_z
  let base = disc(0.0, 10.0, 5.0, z).flush_target().unwrap()
  assert_eq(
    @geom.flush_gap(disc(6.0, 10.5, 4.0, down), o, base, 2.0e-4),
    Some((0.5, z)),
  )
  assert_eq(@geom.flush_gap(disc(12.0, 10.5, 4.0, down), o, base, 2.0e-4), None)
}

///|
/// A rectangle's centre is its middle, a disc's its centre, a ring's (two circles) its
/// centre, whatever point of the outline the plane goes through.
test "an outline's centre is the middle of what it covers" {
  let v = @values.vec3
  let rect : @geom.FlatOutline = {
    normal: @values.vec3_z,
    points: [
      v(2.0, 1.0, 5.0),
      v(12.0, 1.0, 5.0),
      v(12.0, 7.0, 5.0),
      v(2.0, 7.0, 5.0),
    ],
    circles: [],
  }
  assert_eq(rect.centre(), Some(v(7.0, 4.0, 5.0)))
  let ring : @geom.FlatOutline = {
    normal: down,
    points: [],
    circles: [
      (v(3.0, 4.0, 2.0), v(3.0, 1.0, 2.0)),
      (v(3.0, 4.0, 2.0), v(8.0, 4.0, 2.0)),
    ],
  }
  assert_eq(ring.centre(), Some(v(3.0, 4.0, 2.0)))
  let shadow = ring.shadow(ring.plane().unwrap())
  assert_eq(
    shadow.size(),
    @values.vec2(10.0, 10.0),
    msg="the outer circle's reach",
  )
  let nothing : @geom.FlatOutline = Default::default()
  assert_eq(nothing.centre(), None)
}

///|
/// `turned(a)` turns the frame about its normal from x towards y:
/// x' = x·cos a + y·sin a, y' = y·cos a − x·sin a. On XY: a = 90° gives x' = Y, y' = −X;
/// a = 30° gives x' = (√3/2, 1/2, 0), y' = (−1/2, √3/2, 0). The normal and the origin stay
/// as they were, so the turned plane's local (1, 0) is the world point origin + x'.
test "a turned plane keeps its origin and normal and turns x towards y" {
  let v = @values.vec3
  let near = (a : @values.Vec3, b : @values.Vec3) => {
    (a.x - b.x).abs() < 1.0e-12 &&
    (a.y - b.y).abs() < 1.0e-12 &&
    (a.z - b.z).abs() < 1.0e-12
  }
  let base = { ..@values.plane_xy, origin: v(1.0, 2.0, 3.0), }
  let quarter = base.turned(pi / 2.0)
  assert_true(near(quarter.x, @values.vec3_y))
  assert_true(near(quarter.y, v(-1.0, 0.0, 0.0)))
  assert_true(
    near(quarter.origin, base.origin) && near(quarter.normal(), @values.vec3_z),
  )
  let at = quarter.to_local(v(1.0, 3.0, 3.0))
  assert_true((at.x - 1.0).abs() < 1.0e-12 && at.y.abs() < 1.0e-12)
  let h = 3.0.sqrt() / 2.0
  let third = base.turned(0.5235987755982989)
  assert_true(near(third.x, v(h, 0.5, 0.0)))
  assert_true(near(third.y, v(-0.5, h, 0.0)))
  assert_true(near(third.normal(), @values.vec3_z))
}

///|
/// Points as triangles with no extent.
fn points(
  p : Array[@values.Vec3],
) -> Iter[(@values.Vec3, @values.Vec3, @values.Vec3)] {
  p.iter().map(p => (p, p, p))
}

///|
test "the farthest point is the highest off the plane on either side" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let (x, y, z) = (@values.vec3_x, @values.vec3_y, @values.vec3_z)
  let farthest = (point, normal, pts : Array[@values.Vec3]) => {
    @geom.farthest_from_plane(point, normal, pts.iter())
  }
  let pts = [v(30.0, 40.0, 5.0), v(0.0, 0.0, -8.0), v(500.0, 0.0, 1.0)]
  assert_eq(farthest(o, z, pts), Some((8.0, o, pts[1])))
  assert_eq(farthest(o, z, []), None)
  assert_eq(farthest(o, z, [v(0.0, 0.0, nan)]), None)
  // coordinates the largest double apart along x, 1 apart along the normal y: 1 off
  let m = @double.max_value
  let wide = farthest(v(-m, 0.0, 0.0), y, [v(m, 1.0, 0.0)])
  assert_eq(wide.map(f => f.0), Some(1.0))
  // The largest double apart on every axis: its point on the plane is past the largest
  // double, so there is no answer (the height itself is in plane_geom_wbtest.mbt).
  let n = v(1.0, 1.0, -1.2).normalized().unwrap()
  assert_eq(farthest(v(-m, -m, -m), n, [v(m, m, m)]), None)
  // A finite height from a point near the largest double whose point on the plane is past
  // it: y is M + 0.447 M * 0.447.
  let tilted = v(1.0, -0.5, 0.0).normalized().unwrap()
  let far = v(m, m, 0.0)
  assert_eq(farthest(o, tilted, [far]), None)
  assert_eq(@geom.gap_to_plane(o, tilted, points([far])), None)
  // a height past the largest double
  assert_eq(farthest(v(-m, 0.0, 0.0), x, [v(m, 0.0, 0.0)]), None)
  // A ball of radius 5 about (0, 0, -20), and one farther off than the search's step.
  for c in [(v(0.0, 0.0, -20.0), 25.0), (v(3.0, 0.0, 2.0e4), 2.0e4 + 5.0)] {
    let (centre, want) = c
    let closest = (p : @values.Vec3) => {
      (p - centre).normalized().map(to => centre + to.scale(5.0))
    }
    let half = v(5.0, 5.0, 5.0)
    let (d, _, at) = @geom.farthest_from_plane_in_box(
      o,
      z,
      (centre - half, centre + half),
      (centre.z - 5.0, centre.z + 5.0),
      closest,
    ).unwrap()
    assert_true(
      (d - want).abs() < 1.0e-6 && (at.dist(centre) - 5.0).abs() < 1.0e-6,
    )
  }
}

///|
/// The XY plane drawn at the origin, and points far from it.
test "a plane runs on for ever so its gap is the height of the nearest point" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let z = @values.vec3_z
  let above = [v(30.0, 40.0, 5.0), v(40.0, 50.0, 15.0)]
  assert_eq(
    @geom.gap_to_plane(o, z, points(above)),
    Some((5.0, v(30.0, 40.0, 0.0), above[0])),
  )
  let below = [v(1.0, 2.0, -7.0), v(1.0, 2.0, -3.0)]
  assert_eq(@geom.gap_to_plane(o, z, points(below)).map(g => g.0), Some(3.0))
  // A plane through (0, 0, 2) facing -Z: the same heights, mirrored.
  assert_eq(
    @geom.gap_to_plane(v(0.0, 0.0, 2.0), down, points([v(9.0, 9.0, 5.0)])).map(g => {
      g.0
    }),
    Some(3.0),
  )
}

///|
/// A triangle that reaches both sides meets the plane: the gap is 0 and both points are
/// where its side crosses.
test "a triangle across the plane has no gap" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let z = @values.vec3_z
  let across = (v(30.0, 40.0, -5.0), v(30.0, 40.0, 5.0), v(36.0, 40.0, 5.0))
  let at = v(30.0, 40.0, 0.0)
  assert_eq(@geom.gap_to_plane(o, z, [across].iter()), Some((0.0, at, at)))
  // Heights near the largest double whose difference overflows still cross in the middle,
  // not at a corner.
  let most = 0.45 * @double.max_value
  let big = v(most, most, 0.0)
  let tilted = v(1.0, 1.0, 0.0).normalized().unwrap()
  assert_false((big.dot(tilted) - (-big).dot(tilted)).is_finite())
  let (d, a, _) = @geom.gap_to_plane(o, tilted, [(big, -big, -big)].iter()).unwrap()
  assert_eq((d, a), (0.0, o))
  // A corner on the plane and the rest above it: touching.
  let touching = points([v(1.0, 1.0, 0.0), v(1.0, 1.0, 4.0)])
  assert_eq(@geom.gap_to_plane(o, z, touching).map(g => g.0), Some(0.0))
}

///|
/// Pieces on opposite sides that never meet the plane stand off it by the nearer one.
test "pieces on both sides are not a crossing" {
  let v = @values.vec3
  let apart = points([v(1.0, 1.0, -3.0), v(1.0, 1.0, 2.0)])
  assert_eq(
    @geom.gap_to_plane(@values.vec3_zero, @values.vec3_z, apart),
    Some((2.0, v(1.0, 1.0, 0.0), v(1.0, 1.0, 2.0))),
  )
}

///|
/// No triangles, or a corner that isn't a number, gives no gap.
test "nothing to measure gives no gap" {
  let o = @values.vec3_zero
  let z = @values.vec3_z
  assert_eq(@geom.gap_to_plane(o, z, points([])), None)
  assert_eq(
    @geom.gap_to_plane(o, z, points([@values.vec3(0.0, 0.0, nan)])),
    None,
  )
}

///|
test "levels give the gap and the side" {
  assert_eq(@geom.gap_of_levels(2.0, 5.0), (2.0, 1.0))
  assert_eq(@geom.gap_of_levels(-5.0, -2.0), (2.0, -1.0))
  assert_eq(@geom.gap_of_levels(-1.0, 1.0), (0.0, 0.0))
}

///|
/// A ball of radius 5 centred at (7, 0, `z`).
fn ball(z : Double) -> (@values.Vec3) -> @values.Vec3? {
  let centre = @values.vec3(7.0, 0.0, z)
  p => Some(centre + (p - centre).scale(5.0 / p.dist(centre)))
}

///|
test "the nearest point of a ball is found from any point of it" {
  let start = @values.vec3(12.0, 0.0, 20.0)
  let x = @geom.lowest_point(
    @values.vec3_zero,
    @values.vec3_z,
    start,
    15.0,
    ball(20.0),
  )
  assert_true(x.dist(@values.vec3(7.0, 0.0, 15.0)) < 1.0e-3)
  assert_true((x.z - 15.0).abs() <= 1.0e-8)
}

///|
test "a point on both a ball and a plane" {
  let o = @values.vec3_zero
  let z = @values.vec3_z
  let start = @values.vec3(12.0, 1.0, 0.0)
  let x = @geom.point_on_both(o, z, start, ball(3.0)).unwrap()
  assert_true(x.z.abs() <= 1.0e-7)
  assert_true((x.dist(@values.vec3(7.0, 0.0, 3.0)) - 5.0).abs() <= 1.0e-7)
  assert_eq(@geom.point_on_both(o, z, o, ball(30.0)), None)
}

///|
test "a surface is searched from its box" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let up = @values.vec3_z
  let around = z => (v(2.0, -5.0, z - 5.0), v(12.0, 5.0, z + 5.0))
  let x = @geom.lowest_point_in_box(o, up, around(20.0), 15.0, ball(20.0))
  assert_true(x is Some(x) && x.dist(v(7.0, 0.0, 15.0)) < 1.0e-3)
  // A level the surface never comes down to.
  assert_eq(
    @geom.lowest_point_in_box(o, up, around(20.0), 1.0, ball(20.0)),
    None,
  )
  let x = @geom.point_on_both_in_box(o, up, around(3.0), ball(3.0))
  assert_true(x is Some(x) && x.z.abs() <= 1.0e-7)
}

///|
/// A direction's sketch parts don't depend on where the plane is: on a level plane far
/// from the origin they are its x and y; on a tilted plane they undo `dir_to_world`, match
/// the difference of two points' `to_local`, and drop the part along the normal.
test "a direction's sketch parts are its parts along the axes" {
  let v = @values.vec3
  let level = target(v(5.0, 6.0, 7.0), @values.vec3_z)
  assert_eq(level.dir_to_local(v(3.0, 4.0, 9.0)), @values.vec2(3.0, 4.0))
  let tilted = @geom.plane_new(
    v(-2.0, 1.0, 4.0),
    @values.vec3_x,
    v(0.0, 1.0, 1.0),
  ).unwrap()
  let near = (a : @values.Vec2, b : @values.Vec2) => {
    (a.x - b.x).abs() <= 1.0e-12 && (a.y - b.y).abs() <= 1.0e-12
  }
  let d = @values.vec2(7.5, -3.25)
  assert_true(near(tilted.dir_to_local(tilted.dir_to_world(d)), d))
  let a = v(1.0, 2.0, 3.0)
  let b = v(-4.0, 8.0, 0.5)
  assert_true(
    near(tilted.dir_to_local(b - a), tilted.to_local(b) - tilted.to_local(a)),
  )
  assert_true(
    near(tilted.dir_to_local(tilted.normal().scale(9.0)), @values.vec2_zero),
  )
}

///|
/// A cut is the same as itself read back with a rounding, and not the same moved by a
/// micrometre, turned over, or through another point of the same plane.
test "a cut is the same to a rounding only" {
  let v = @values.vec3
  let cut = (v(20.0, 0.0, 0.0), v(1.0, 0.0, 0.0))
  assert_true(@geom.same_cut(cut, (v(20.0 + 1.0e-12, 0.0, 0.0), cut.1)))
  assert_false(@geom.same_cut(cut, (v(20.001, 0.0, 0.0), cut.1)))
  assert_false(@geom.same_cut(cut, (cut.0, v(-1.0, 0.0, 0.0))))
  assert_false(@geom.same_cut(cut, (v(20.0, 5.0, 0.0), cut.1)))
}

///|
/// Not in the original here: the plane's methods no other test reaches.
test "flipped, offset and crossed planes" {
  let v = @values.vec3
  let xy = @values.plane_xy
  assert_eq(xy.flipped(false).normal(), down)
  assert_eq(xy.flipped(true), { ..xy, x: v(-1.0, 0.0, 0.0), })
  let up = xy.offset(2.5)
  assert_eq(up.origin, v(0.0, 0.0, 2.5))
  assert_eq(up.to_world(@values.vec2(3.0, 4.0)), v(3.0, 4.0, 2.5))
  assert_eq(
    up.intersect_ray(v(1.0, 1.0, 0.5), v(0.0, 1.0, -1.0)),
    Some(v(1.0, -1.0, 2.5)),
  )
  assert_eq(up.intersect_ray(v(1.0, 1.0, 0.5), v(1.0, 0.0, 0.0)), None)
  // A steep normal's x axis is the horizontal direction Z × n.
  let side = target(@values.vec3_zero, v(3.0, 0.0, 0.0))
  assert_eq((side.x, side.y), (@values.vec3_y, @values.vec3_z))
}
