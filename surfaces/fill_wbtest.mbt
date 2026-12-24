// The original's own tests of its fill (crates/geom/src/fill_iso_tests.rs,
// crates/geom/src/linkage_tests.rs, and `mod` linkage of
// crates/kernel-solidcore/src/fill_general_tests.rs), those of one patch on three or four sides.

///|
const R : Double = 10.0

///|
/// The window's half-widths in longitude and latitude.
const ALPHA : Double = 0.5

///|
const BETA : Double = 0.35

///|
fn plain_spec(
  tol~ : Double = 1.0e-6,
  crown~ : Double = 0.0,
  points~ : Array[@values.Vec3] = [],
) -> FillSpec {
  { tol, angle_tol: 0.05 * PI / 180.0, crown, corner_turn: PI / 180.0, points, }
}

///|
/// The arc about `o` from `a0` to `a1` as the original's `forms::conic` holds one: a rational
/// quadratic for each quarter turn from `x`, cut to the arc. It runs over 0 to 1.
fn arc_of(
  o : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  r : Double,
  a0 : Double,
  a1 : Double,
) -> Form raise SurfacesError {
  if a1 < a0 {
    return arc_of(o, x, y, r, a1, a0).back()
  }
  let q = PI / 2.0
  let first = (a0 / q + 1.0e-9).floor().to_int()
  let last = (a1 / q - 1.0e-9).ceil().to_int()
  let at = (a : Double, r : Double) => {
    o + x.scale(r * @det.cos(a)) + y.scale(r * @det.sin(a))
  }
  let w = @det.cos(q / 2.0)
  let knots = [first.to_double()]
  let points = [hp(at(first.to_double() * q, r), 1.0)]
  for k in first..<last {
    let a = k.to_double() * q
    knots.push(k.to_double())
    knots.push(k.to_double())
    points.push(hp(at(a + q / 2.0, r / w), w))
    points.push(hp(at(a + q, r), 1.0))
  }
  for _ in 0..<3 {
    knots.push(last.to_double())
  }
  // The parameter of an angle within its quarter.
  let along = (a : Double) => {
    let k = (a / q).floor()
    let part = a - k * q
    let (s, e) = (@det.sin(part / 2.0), @det.sin((q - part) / 2.0))
    k + s / (s + e)
  }
  let cut = ({ knots, points, } : Form).part(along(a0), along(a1))
  let (lo, hi) = cut.domain()
  { ..cut, knots: cut.knots.map(k => (k - lo) / (hi - lo)), }
}

///|
fn segment_of(a : @values.Vec3, b : @values.Vec3) -> Form {
  { knots: [0.0, 0.0, 1.0, 1.0], points: [hp(a, 1.0), hp(b, 1.0)], }
}

///|
let ex : @values.Vec3 = @values.vec3(1.0, 0.0, 0.0)

///|
let ey : @values.Vec3 = @values.vec3(0.0, 1.0, 0.0)

///|
let ez : @values.Vec3 = @values.vec3(0.0, 0.0, 1.0)

///|
/// A window in a sphere of radius `R` about the origin.
fn window() -> Array[Form] raise SurfacesError {
  let radial = (u : Double) => v3(@det.cos(u), @det.sin(u), 0.0)
  let zero = v3(0.0, 0.0, 0.0)
  let high = ez.scale(R * @det.sin(BETA))
  let r = R * @det.cos(BETA)
  [
    arc_of(-high, ex, ey, r, -ALPHA, ALPHA),
    arc_of(zero, radial(ALPHA), ez, R, -BETA, BETA),
    arc_of(high, ex, ey, r, ALPHA, -ALPHA),
    arc_of(zero, radial(-ALPHA), ez, R, BETA, -BETA),
  ]
}

///|
/// The exact partials of the sphere at longitude `u` and latitude `v`.
fn sphere_partials(r : Double, u : Double, v : Double) -> Array[@values.Vec3] {
  let size = FILL_MAX_ORDER + 1
  let turn = (t : Double, k : Int32) => {
    match k % 4 {
      0 => (@det.cos(t), @det.sin(t))
      1 => (-@det.sin(t), @det.cos(t))
      2 => (-@det.cos(t), -@det.sin(t))
      _ => (@det.sin(t), -@det.cos(t))
    }
  }
  Array::makei(size * size, k => {
    let (i, j) = (k / size, k % size)
    let (cu, su) = turn(u, i)
    let (cv, sv) = turn(v, j)
    v3(r * cv * cu, r * cv * su, if i == 0 { r * sv } else { 0.0 })
  })
}

///|
/// The sphere round the window, met with continuity `order`.
fn sphere_beside(edges : Array[Form], order : Int32) -> AcrossAt {
  (k, t) => {
    let (p, _) = curve_at(at(edges, k).curve(), t)
    let u = @det.atan2(p.y, p.x)
    let v = @det.asin(fmin(fmax(p.z / R, -1.0), 1.0))
    let d = sphere_partials(R, u, v)
    let (su, sv) = (d[FILL_MAX_ORDER + 1], d[1])
    let normal = unit_of(su.cross(sv))
    let leave = match k {
      0 => unit_of(sv)
      1 => -unit_of(su)
      2 => -unit_of(sv)
      _ => unit_of(su)
    }
    let jet = if order >= 2 { jet_of(d, normal, leave, order) } else { None }
    Some({ normal, leave, jet, })
  }
}

///|
/// The largest jump of order `k` across the window's edges, clear of the corners, read off the
/// patch's record.
fn jump_of(
  fill : Filled,
  edges : Array[Form],
  k : Int32,
) -> Double raise SurfacesError {
  let surface = fill.patch.surface()
  let beside = sphere_beside(edges, k)
  let size = FILL_MAX_ORDER + 1
  let mut worst = 0.0
  for side, _ in edges {
    for i in 1..<40 {
      let f = i.to_double() / 40.0
      if f < CORNER_SHARE || f > 1.0 - CORNER_SHARE {
        continue
      }
      guard beside(side, f) is Some({ normal: n, leave: w, jet: Some(jet), }) else {
        raise Broken("a sphere without a jet")
      }
      let (uv, (du, dv), sign) = station_on(side, f)
      let d = fill_partials(surface, uv, k)
      let c = Array::makei(k, m => {
        d[(m + 1) * du * size + (m + 1) * dv].scale(@det.powi(sign, m + 1))
      })
      let t = n.cross(w)
      let want = jet.linearised(c.map(d => (d.dot(t), d.dot(w))))
      let foot = (c[0] - n.scale(c[0].dot(n))).len()
      let here = (n.dot(c[k - 1]) - at(want, k - 2).value) / @det.powi(foot, k)
      worst = fmax(worst, here.abs())
    }
  }
  worst
}

///|
test "a sphere window on rational arcs holds each order asked and not the next" {
  let edges = window()
  let spec = plain_spec()
  let size = 10.5
  for order in 1..<5 {
    let fill = iso_fill(edges, sphere_beside(edges, order), spec)
    let measured = [2, 3, 4].map(k => jump_of(fill, edges, k))
    for k in 2..<=order {
      assert_true(turn(measured[k - 2], k, size) <= 2.0 * spec.angle_tol)
    }
    if order == 2 || order == 3 {
      assert_true(
        measured[order - 1] > 10.0 * fmax(measured[order - 2], 1.0e-12),
      )
    }
    assert_false(fill.patch.folds())
    for i in 0..<=16 {
      for j in 0..<=16 {
        let q = fill.patch.eval(
          v2(i.to_double() / 16.0, j.to_double() / 16.0),
          0,
          0,
        )
        assert_true((q.len() - R).abs() < 0.05 * R)
      }
    }
  }
}

///|
test "hostile edges are refused" {
  let refused = (edges : Array[Form]) => {
    try iso_fill(edges, sphere_beside(edges, 2), plain_spec()) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  assert_false(refused(window()))
  for w in [-1.0, @double.not_a_number, 2.0] {
    let bad = window()
    let h = bad[0].points[0]
    bad[0].points[0] = hp(plain(h), w)
    assert_true(refused(bad))
  }
}

///|
test "a rational patch's derivatives are its differences" {
  let edges = window()
  guard loop_sides(edges, PI / 180.0) is Some(sides) else { fail("no corners") }
  let p = start_patch(edges, sides, ([], []), 3)
  assert_true(p.basis.rational)
  let (u, v, h) = (0.3, 0.6, 1.0e-5)
  for item in [(1, 0), (0, 1), (2, 0), (0, 2), (1, 1), (3, 0), (0, 3)] {
    let (du, dv) = item
    let exact = p.eval(v2(u, v), du, dv)
    let (lu, lv) = if du > 0 { (du - 1, dv) } else { (du, dv - 1) }
    let step = if du > 0 { v2(h, 0.0) } else { v2(0.0, h) }
    let a = p.eval(v2(u + step.x, v + step.y), lu, lv)
    let b = p.eval(v2(u - step.x, v - step.y), lu, lv)
    let differences = (a - b).scale(0.5 / h)
    assert_true(exact.dist(differences) < 1.0e-5 * fmax(exact.len(), 1.0))
  }
}

///|
let no_face : AcrossAt = (_, _) => None

///|
/// The angle between a patch's two directions at a corner, in degrees.
fn corner_angle(
  p : FillPatch,
  uv : @values.Vec2,
) -> (Double, Double, Double) raise SurfacesError {
  let a = p.eval(uv, 1, 0)
  let b = p.eval(uv, 0, 1)
  let angle = @det.atan2(a.cross(b).len(), a.dot(b)) * 180.0 / PI
  (angle, a.len(), b.len())
}

///|
let unit_corners : ReadOnlyArray[(Double, Double)] = [
  (0.0, 0.0),
  (1.0, 0.0),
  (1.0, 1.0),
  (0.0, 1.0),
]

///|
test "a loop whose edges run straight on at seams is one patch on its corners" {
  let seam = 35.12 * PI / 180.0
  let h = PI / 2.0
  let zero = v3(0.0, 0.0, 0.0)
  let high = ez.scale(20.0)
  let edges = [
    arc_of(zero, ex, ey, 10.0, seam, h),
    segment_of(v3(0.0, 10.0, 0.0), v3(0.0, 10.0, 20.0)),
    arc_of(high, ex, ey, 10.0, h, seam),
    arc_of(high, ex, ey, 10.0, seam, -h),
    segment_of(v3(0.0, -10.0, 20.0), v3(0.0, -10.0, 0.0)),
    arc_of(zero, ex, ey, 10.0, -h, seam),
  ]
  let fill = iso_fill(edges, no_face, plain_spec(tol=2.0e-5))
  assert_eq(fill.sides.length(), 4)
  assert_eq(fill.sides.map(s => s.length()), [1, 2, 1, 2])
  for s in fill.sides {
    assert_eq(s[0].at.0, 0.0)
    assert_eq(s[s.length() - 1].at.1, 1.0)
  }
  assert_false(fill.patch.folds())
  for c in unit_corners {
    let (angle, _, _) = corner_angle(fill.patch, v2(c.0, c.1))
    assert_true(angle > 0.5 && angle < 179.5)
  }
}

///|
test "a crown fills out to the side the neighbours face" {
  let edges = window()
  let middle = (f : Filled) => f.patch.eval(v2(0.5, 0.5), 0, 0).len()
  let out = sphere_beside(edges, 1)
  let inward : AcrossAt = (k, t) => {
    out(k, t).map(a => { ..a, normal: -a.normal, })
  }
  let plain = middle(iso_fill(edges, out, plain_spec()))
  let full = middle(iso_fill(edges, out, plain_spec(crown=0.1)))
  let sunk = middle(iso_fill(edges, inward, plain_spec(crown=0.1)))
  assert_true(full > plain + 0.1 && sunk < plain - 0.1)
}

///|
fn square_edges(shift : @values.Vec3) -> Array[Form] {
  let c = [
    v3(0.0, 0.0, 2.0),
    v3(10.0, 0.0, 2.0),
    v3(10.0, 10.0, 2.0),
    v3(0.0, 10.0, 2.0),
  ]
  Array::makei(4, i => segment_of(c[i] + shift, c[(i + 1) % 4] + shift))
}

///|
/// The patch holds each edge of its loop, one a side.
fn holds_edges(p : FillPatch, edges : Array[Form]) -> Bool raise SurfacesError {
  for side, edge in edges {
    for i in 0..<=24 {
      let t = i.to_double() / 24.0
      let (uv, _, _) = station_on(side, t)
      let (q, _) = curve_at(edge.curve(), t)
      if !(p.eval(uv, 0, 0).dist(q) < 1.0e-10) {
        return false
      }
    }
  }
  true
}

///|
test "a patch without unknowns measures its points before it is accepted" {
  let edges = square_edges(v3(0.0, 0.0, 0.0))
  guard loop_sides(edges, PI / 180.0) is Some(sides) else { fail("no corners") }
  let patch = start_patch(edges, sides, ([], []), 1)
  assert_eq(patch.slots().1, 0)
  let guide = v3(5.0, 5.0, 3.0)
  let report = patch.solve([], plain_spec(points=[guide]))
  assert_true((report.points - 1.0).abs() < 1.0e-10)
  assert_true((patch.eval(v2(0.5, 0.5), 0, 0).z - 2.0).abs() < 1.0e-10)
  for guide in [guide, v3(5.7, 4.6, 3.0)] {
    let fill = iso_fill(edges, no_face, plain_spec(points=[guide]))
    let p = fill.patch
    assert_true(p.eval(p.nearest(guide), 0, 0).dist(guide) <= 1.0e-6)
    assert_true(p.basis.u.degree >= 2 && p.basis.v.degree >= 2)
    assert_false(p.folds())
    assert_true(holds_edges(p, edges))
  }
  let fill = iso_fill(edges, no_face, plain_spec(points=[guide]))
  assert_true(fill.patch.eval(v2(0.5, 0.5), 0, 0).dist(guide) <= 1.0e-6)
}

///|
test "a crowned fill cannot report its points as they were before the crown" {
  let edges = square_edges(v3(0.0, 0.0, -2.0))
  let spec = plain_spec(crown=0.05, points=[v3(5.0, 5.0, 3.0)])
  let why = try iso_fill(edges, no_face, spec) catch {
    e => e.to_string()
  } noraise {
    _ => ""
  }
  assert_true(why.contains("crowned fill"))
}

///|
test "a square g1 cap leaves incompatible corner conditions out and stays regular" {
  let edges = square_edges(v3(0.0, 0.0, 0.0))
  let normals = [-ey, ex, ey, -ex]
  let walls : AcrossAt = (k, _) => {
    Some({ normal: at(normals, k), leave: ez, jet: None, })
  }
  let tol = 0.05 * PI / 180.0
  for guide in [v3(5.0, 5.0, 7.0), v3(5.3, 4.8, 3.0)] {
    let p = iso_fill(edges, walls, plain_spec(points=[guide])).patch
    assert_true(p.eval(p.nearest(guide), 0, 0).dist(guide) <= 1.0e-6)
    assert_false(p.folds())
    for side, normal in normals {
      for i in 0..<37 {
        let t = CLASH_SHARE +
          (1.0 - 2.0 * CLASH_SHARE) * (i.to_double() + 0.37) / 37.0
        let (uv, _, _) = station_on(side, t)
        guard p.normal(uv) is Some(n) else { fail("no normal") }
        assert_true(@det.acos(fmin(n.dot(normal).abs(), 1.0)) <= tol)
      }
    }
    for c in unit_corners {
      let (angle, a, b) = corner_angle(p, v2(c.0, c.1))
      assert_true((angle - 90.0).abs() < 1.0e-6 && a > 1.0 && b > 1.0)
    }
    assert_true(holds_edges(p, edges))
  }
}

///|
test "a fill far from the origin is the fill near it moved" {
  let fill = (shift : @values.Vec3) => {
    let spec = plain_spec(points=[v3(5.7, 4.6, 3.0) + shift])
    iso_fill(square_edges(shift), no_face, spec).patch
  }
  let near = fill(v3(0.0, 0.0, 0.0))
  for d in [1.0e3, 1.0e6] {
    let shift = v3(d, -0.7 * d, 0.3 * d)
    let far = fill(shift)
    for i in 0..<=8 {
      for j in 0..<=8 {
        let uv = v2(i.to_double() / 8.0, j.to_double() / 8.0)
        let gap = (far.eval(uv, 0, 0) - shift).dist(near.eval(uv, 0, 0))
        assert_true(gap < 1.0e-4)
      }
    }
  }
}

///|
test "the targets are the height's taylor terms along the curve" {
  let jet : Jet = {
    order: 3,
    forms: [[2.0, 0.5, -1.0], [0.3, -0.2, 0.1, 0.7]],
  }
  let (x1, x2) = ((0.8, 0.4), (0.1, -0.5))
  let got = jet.linearised([x1, x2])
  let h2 = (a : (Double, Double), b : (Double, Double)) => {
    2.0 * a.0 * b.0 + 0.25 * (a.0 * b.1 + a.1 * b.0) - a.1 * b.1
  }
  assert_true((got[0].value - h2(x1, x1)).abs() < 1.0e-14)
  guard jet.form(3, x1) is Some(h3) else { fail("no form") }
  assert_true((got[1].value - (3.0 * h2(x1, x2) + h3)).abs() < 1.0e-14)
  assert_eq(jet.linearised([x1]).length(), 0)
  assert_true(jet.form(4, (1.0, 0.0)) is None)
}

///|
fn form_at(jet : Jet, m : Int32, a : (Double, Double)) -> Double raise {
  match jet.form(m, a) {
    Some(x) => x
    None => fail("no form of order \{m}")
  }
}

///|
test "a sphere is a height whose forms are its radius's" {
  let r = 7.0
  for uv in [(0.3, 0.2), (2.0, -0.9), (4.5, 1.1)] {
    let d = sphere_partials(r, uv.0, uv.1)
    let (su, sv) = (d[FILL_MAX_ORDER + 1], d[1])
    let n = unit_of(su.cross(sv))
    let w = unit_of(su + sv.scale(0.5))
    guard jet_of(d, n, w, 4) is Some(jet) else { fail("no jet") }
    for
      item in [
        ((1.0, 0.0), 1.0),
        ((0.0, 1.0), 1.0),
        ((1.0, 1.0), 2.0),
        ((0.6, -0.8), 1.0),
      ] {
      let (a, len2) = item
      assert_true((form_at(jet, 2, a) + len2 / r).abs() < 1.0e-12)
      assert_true(form_at(jet, 3, a).abs() < 1.0e-11)
      let h4 = form_at(jet, 4, a) + 3.0 * len2 * len2 / (r * r * r)
      assert_true(h4.abs() < 1.0e-11)
    }
  }
}

///|
test "a cylinder bends round its axis and not along it, on its spline form too" {
  let r = 4.0
  let frame : @brep.Frame = {
    origin: v3(1.0, -2.0, 0.5),
    x_axis: ex,
    y_axis: ey,
  }
  let own : @brep.Surface = Cylinder(frame~, radius=r)
  let (u, v) = (0.7, 3.0)
  let (p, su, sv) = surface_at(own, u, v)
  let n = unit_of(su.cross(sv))
  guard jet_of(fill_partials(own, v2(u, v), 4), n, sv, 4) is Some(jet) else {
    fail("no jet")
  }
  let round = (1.0, 0.0)
  assert_true((form_at(jet, 2, round).abs() - 1.0 / r).abs() < 1.0e-12)
  assert_true(
    (form_at(jet, 4, round).abs() - 3.0 / (r * r * r)).abs() < 1.0e-11,
  )
  for m in 2..<5 {
    assert_true(form_at(jet, m, (0.0, 1.0)).abs() < 1.0e-12)
  }
  // The same on a rational quadratic arc run along the axis.
  let arc = arc_of(frame.origin, ex, ey, r, 0.0, PI / 2.0)
  let form : @brep.Surface = RationalSpline(
    u_knots=arc.knots,
    v_knots=[-1.0, -1.0, 5.0, 5.0],
    homogeneous=arc.points.map(h => {
      [
        ({ ..h, z: h.z - h.w, } : @geom.HPoint),
        ({ ..h, z: h.z + 5.0 * h.w, } : @geom.HPoint),
      ]
    }),
  )
  // Where the quarter's quadratic is at the angle 0.7.
  let (from, to) = (@det.sin(u / 2.0), @det.sin((PI / 2.0 - u) / 2.0))
  let s = from / (from + to)
  let (q, _, _) = surface_at(form, s, v)
  assert_true(q.dist(p) < 1.0e-12)
  let w = unit_of(unit_of(su).scale(0.6) + sv.scale(0.8))
  guard jet_of(fill_partials(own, v2(u, v), 4), n, w, 4) is Some(a) &&
    jet_of(fill_partials(form, v2(s, v), 4), n, w, 4) is Some(b) else {
    fail("no jet")
  }
  for m in 2..<5 {
    for x in [(1.0, 0.0), (0.0, 1.0), (0.3, 0.7)] {
      let (fa, fb) = (form_at(a, m, x), form_at(b, m, x))
      assert_true((fa - fb).abs() < 1.0e-9 * fmax(fa.abs(), 1.0))
    }
  }
}

///|
test "orders past the linkage's and points without a tangent plane give no jet" {
  let d = sphere_partials(2.0, 0.0, 0.0)
  assert_true(jet_of(d, ex, ey, 5) is None)
  assert_true(jet_of(d, ex, ey, 1) is None)
  assert_true(jet_of(sphere_partials(2.0, 0.0, PI / 2.0), ez, ex, 2) is None)
  let bad = sphere_partials(2.0, @double.not_a_number, 0.0)
  assert_true(jet_of(bad, ez, ex, 2) is None)
}

///|
test "numbers as the refusals write them" {
  assert_eq(places(73.23810179450625, 4), "73.2381")
  assert_eq(places(2.0, 4), "2.0000")
  assert_eq(places(-12.5004, 3), "-12.500")
  assert_eq(places(-0.0301, 3), "-0.030")
  assert_eq(places(49.7, 0), "50")
  assert_eq(places(0.0, 0), "0")
  for x in [@double.not_a_number, @double.infinity, -1.0e300, 1.0e18] {
    places(x, 3) |> ignore
  }
  assert_eq(powers(0.0), "0.00e0")
  assert_eq(powers(0.001234), "1.23e-3")
  assert_eq(powers(9.999e-5), "1.00e-4")
}
