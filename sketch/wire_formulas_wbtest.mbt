// The tests of `solidcore/crates/cad-geom/src/constraint.rs` for the formulas the 3D solve
// uses. Left out are those of `rigid_anchors`, `one_translation` and `target_progress`,
// which only the commands that move 3D curves need.

///|
/// The formulas whose derivatives are checked, over their points.
priv enum Formula {
  Midway
  SquareToPlane
  LineToCircle
  LineEndToCircle
  WayToLine
  ArcToLine
  ArcToCircle
  ArcToPlane
}

///|
fn[T : Num] Formula::of(self : Formula, p : Array[V3[T]]) -> Array[T] {
  let fixed = (x, y, z) => V3::of(@values.vec3(x, y, z))
  match self {
    Midway => [arc_midpoint3(p[0], p[1], p[2])]
    SquareToPlane => perpendicular_to_plane3(p[0], p[1], fixed(0.0, 0.0, 1.0))
    LineToCircle => line_tangent_to_circle3(p[0], p[1], p[2], p[3], p[4])
    LineEndToCircle => line_end_tangent_to_circle3(p[0], p[1], p[2], p[3], p[4])
    WayToLine => direction_tangent_to_line3(p[0], p[1], p[2], p[3])
    ArcToLine => arc_end_tangent_to_line3(p[0], p[1], p[2], 0, p[3], p[4])
    ArcToCircle =>
      arc_end_tangent_to_circle3(p[0], p[1], p[2], 0, p[3], p[4], p[5])
    ArcToPlane =>
      arc_end_tangent_to_plane3(
        p[0],
        p[1],
        p[2],
        0,
        fixed(0.0, 0.0, 3.0),
        fixed(1.0, 0.0, 0.0),
      )
  }
}

///|
/// The length each residual is weighted with, which counts as a constant.
fn Formula::weights(self : Formula, p : Array[@values.Vec3]) -> Array[Double] {
  let w = dist3(p[0], p[1])
  match self {
    Midway => [1.0]
    SquareToPlane => [w, w, w]
    LineToCircle => [1.0, 1.0, 1.0]
    LineEndToCircle => [1.0, 1.0, w, w]
    WayToLine => [1.0, 1.0, 1.0, w, w, w]
    ArcToLine => {
      let w = dist3(p[0], p[2])
      [1.0, 1.0, 1.0, w, w, w]
    }
    ArcToCircle => {
      let w = dist3(p[0], p[2])
      [1.0, 1.0, w, w, w]
    }
    ArcToPlane => [1.0, dist3(p[0], p[2])]
  }
}

///|
fn Formula::plain(self : Formula, p : Array[@values.Vec3]) -> Array[Double] {
  self.of(p.map(q => V3::of(q)))
}

///|
fn points_of(p : Array[(Double, Double, Double)]) -> Array[@values.Vec3] {
  p.map(q => @values.vec3(q.0, q.1, q.2))
}

///|
/// It is nothing at `solved`, and its derivatives at `p` are its differences.
fn check_formula(
  which : Formula,
  solved : Array[(Double, Double, Double)],
  p : Array[(Double, Double, Double)],
  within~ : Double = 1.0e-6,
) -> Unit raise {
  assert_true(which.plain(points_of(solved)).all(v => v.abs() < 1.0e-12))
  let p = points_of(p)
  let duals : Array[Dual] = which.of(
    p.mapi((k, q) => {
      x: Dual::unknown(q.x, 3 * k),
      y: Dual::unknown(q.y, 3 * k + 1),
      z: Dual::unknown(q.z, 3 * k + 2),
    }),
  )
  let plain = which.plain(p)
  let weights = which.weights(p)
  assert_eq(duals.length(), plain.length())
  for i, d in duals {
    assert_true((d.v - plain[i]).abs() < 1.0e-12)
  }
  let h = 1.0e-7
  let axes = [@values.vec3_x, @values.vec3_y, @values.vec3_z]
  for k in 0..<p.length() {
    for axis, unit in axes {
      let moved = (by : Double) => {
        let q = p.copy()
        q[k] = q[k] + unit.scale(by)
        let w = which.weights(q)
        which.plain(q).mapi((i, v) => v * (weights[i] / w[i]))
      }
      let (up, down) = (moved(h), moved(-h))
      for i, d in duals {
        let slope = (up[i] - down[i]) / (2.0 * h)
        assert_true((d.d[3 * k + axis] - slope).abs() < within)
      }
    }
  }
}

///|
test "the middle of an arc is measured along its chord" {
  let v3 = @values.vec3
  let (s, e) = (v3(0.0, 0.0, 0.0), v3(6.0, 8.0, 0.0))
  let mid = v3(3.0 - 4.0, 4.0 + 3.0, 2.5)
  let off = (m : @values.Vec3) => Formula::Midway.plain([s, m, e])[0]
  assert_true(off(mid).abs() < 1.0e-12)
  let dir = v3(0.6, 0.8, 0.0)
  assert_true((off(mid + dir.scale(1.75)) - 1.75).abs() < 1.0e-12)
  assert_true((off(mid - dir.scale(2.25)) + 2.25).abs() < 1.0e-12)
}

///|
test "formulas are nothing where they hold, and their derivatives are right" {
  check_formula(
    Midway,
    [(0.0, 0.0, 0.0), (-1.0, 7.0, 2.5), (6.0, 8.0, 0.0)],
    [(1.2, -0.7, 3.4), (2.8, 1.9, -0.5), (5.1, 2.3, 4.6)],
    within=1.0e-8,
  )
  check_formula(SquareToPlane, [(1.0, 2.0, 0.0), (1.0, 2.0, 7.0)], [
    (1.0, -2.0, 0.5),
    (2.5, 1.3, 4.2),
  ])
  let circle = [(5.0, 0.0, 0.0), (0.0, 5.0, 0.0), (-5.0, 0.0, 0.0)]
  check_formula(LineToCircle, [(-4.0, 5.0, 0.0), (8.0, 5.0, 0.0), ..circle], [
    (-3.0, 6.2, 0.4),
    (7.1, 4.8, -0.3),
    (5.1, 0.2, 0.1),
    (-0.2, 4.9, -0.2),
    (-5.0, -0.1, 0.3),
  ])
  check_formula(LineEndToCircle, [(0.0, 5.0, 0.0), (6.0, 5.0, 0.0), ..circle], [
    (0.4, 5.2, 0.3),
    (6.1, 4.7, -0.5),
    (5.0, 0.1, -0.1),
    (-0.1, 5.0, 0.2),
    (-5.1, 0.0, 0.1),
  ])
  check_formula(
    WayToLine,
    [(4.0, 0.0, 0.0), (8.0, 0.0, 0.0), (0.0, 0.0, 0.0), (10.0, 0.0, 0.0)],
    [(4.1, 0.3, -0.2), (7.8, 0.9, 0.5), (0.1, -0.2, 0.1), (10.2, 0.4, -0.3)],
  )
  check_formula(
    ArcToLine,
    [
      (0.0, 0.0, 0.0),
      (5.0, 5.0, 0.0),
      (10.0, 0.0, 0.0),
      (0.0, -5.0, 0.0),
      (0.0, 5.0, 0.0),
    ],
    [
      (0.2, 0.1, 0.3),
      (5.1, 4.9, -0.2),
      (9.8, 0.3, 0.4),
      (0.1, -4.8, -0.1),
      (-0.2, 5.2, 0.2),
    ],
  )
  check_formula(
    ArcToCircle,
    [(5.0, 0.0, 0.0), (10.0, 5.0, 0.0), (15.0, 0.0, 0.0), ..circle],
    [
      (5.2, 0.1, 0.3),
      (10.1, 4.8, -0.4),
      (14.9, -0.2, 0.2),
      (5.1, -0.2, 0.1),
      (0.2, 5.1, -0.2),
      (-4.9, 0.3, 0.1),
    ],
  )
  check_formula(
    ArcToPlane,
    [(0.0, 0.0, 3.0), (5.0, 0.0, 8.0), (10.0, 0.0, 3.0)],
    [(0.1, 0.2, 3.3), (5.2, -0.1, 7.8), (10.1, 0.3, 3.1)],
  )
  let o = V3::of(@values.vec3(0.0, 0.0, 3.0))
  let n = V3::of(@values.vec3(0.0, 0.0, 1.0))
  let along : Array[Double] = direction_tangent_to_plane3(
    V3::of(@values.vec3(1.0, 2.0, 3.0)),
    V3::of(@values.vec3(4.0, 5.0, 3.0)),
    o,
    n,
  )
  assert_true(along.all(v => v.abs() < 1.0e-12))
}

///|
test "a corner is rounded while its legs are long enough" {
  let v3 = @values.vec3
  let corner = v3(0.0, 0.0, 0.0)
  let round = (r : Double) => {
    corner_round_fit3(corner, v3(10.0, 0.0, 0.0), v3(0.0, 10.0, 0.0), r)
  }
  guard round(3.0) is Some((a, _, b)) else { fail("it fits") }
  assert_true((a.x - 3.0).abs() < 1.0e-12 && (b.y - 3.0).abs() < 1.0e-12)
  assert_true(round(10.0) is None)
  assert_true(round(12.0) is None)
  assert_true(distinct_points3(corner, v3(0.0, 0.0, 1.0e-5), 1.0e-6))
  assert_false(distinct_points3(corner, v3(0.0, 0.0, 1.0e-7), 1.0e-6))
  assert_false(
    distinct_points3(corner, v3(@double.not_a_number, 0.0, 0.0), 1.0e-6),
  )
}
