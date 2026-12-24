// The original's own tests of its height field (solidcore/crates/solidcore-nurbs/src/fill.rs) and
// of the plain patch and the crowned loop built on it (crates/kernel-solidcore/src/fill.rs).
// Its checks by mesh, history and SMLib are made on the record here.

///|
type Heights = (Double, Double) -> Double

///|
fn side_of(points : Array[@values.Vec3]) -> (Int32, Double) -> @values.Vec3? {
  (k, t) => {
    guard points.get(k) is Some(a) else { return None }
    let b = points[(k + 1) % points.length()]
    Some(a + (b - a).scale(t))
  }
}

///|
/// The polygon in the plane, lifted by `z` all along.
fn lifted(
  corners : Array[(Double, Double)],
  z : Heights,
) -> (Int32, Double) -> @values.Vec3? {
  (k, t) => {
    guard corners.get(k) is Some(a) else { return None }
    let b = corners[(k + 1) % corners.length()]
    let x = a.0 + (b.0 - a.0) * t
    let y = a.1 + (b.1 - a.1) * t
    Some(v3(x, y, z(x, y)))
  }
}

///|
fn ring_of(n : Int32, r : Double) -> Array[(Double, Double)] {
  Array::makei(n, k => {
    let a = k.to_double() * (2.0 * PI) / n.to_double()
    (r * @det.cos(a), r * @det.sin(a))
  })
}

///|
fn LoopFill::point_over(
  self : LoopFill,
  p : @values.Vec3,
) -> @values.Vec3 raise {
  let d = p - self.frame.o
  self.surface.eval(d.dot(self.frame.x), d.dot(self.frame.y))
}

///|
/// The farthest the surface is from `z` over the polygon's inside.
fn off_inside(
  f : LoopFill,
  corners : Array[(Double, Double)],
  z : Heights,
) -> Double raise {
  let flat = corners.map(c => v2(c.0, c.1))
  let (du, dv) = f.surface.domain()
  let mut worst = 0.0
  for i in 0..<=40 {
    for j in 0..<=40 {
      let u = fmin(du.0 + (du.1 - du.0) * i.to_double() / 40.0, du.1)
      let v = fmin(dv.0 + (dv.1 - dv.0) * j.to_double() / 40.0, dv.1)
      let p = f.surface.eval(u, v)
      if inside_loop(v2(p.x, p.y), flat) {
        worst = fmax(worst, (p.z - z(p.x, p.y)).abs())
      }
    }
  }
  worst
}

///|
fn no_fill(f : () -> LoopFill raise @nurbs.SplineError) -> String {
  let _ = f() catch { e => return e.to_string() }
  "filled"
}

///|
fn not_yet(f : () -> LoopFill raise @nurbs.SplineError) -> Bool {
  no_fill(f).has_prefix("not supported yet: ")
}

///|
fn on_cylinder(x : Double, _ : Double) -> Double {
  50.0 - (1600.0 - x * x).sqrt()
}

///|
let flat_height : Heights = (_, _) => 0.0

///|
let dome_height : Heights = (x, y) => 3.0 - 0.02 * (x * x + y * y)

///|
let arrow : Array[(Double, Double)] = [
  (0.0, 0.0),
  (10.0, -8.0),
  (10.0, -3.0),
  (20.0, 0.0),
  (10.0, 3.0),
]

///|
test "planes are reproduced and rims of quadrics are filled closely" {
  let hex = ring_of(6, 10.0)
  let plane : Heights = (x, y) => 0.3 * x - 0.2 * y + 1.0
  let f = fill_loop(6, lifted(hex, plane), 1.0e-6, 0.0)
  assert_true(f.deviation <= 1.0e-6 && off_inside(f, hex, plane) < 1.0e-9)
  let saddle : Heights = (x, y) => 0.05 * x * y
  for c in [(saddle, 0.1), (dome_height, 1.0)] {
    let (z, bound) = c
    let f = fill_loop(6, lifted(hex, z), 2.0e-5, 0.0)
    assert_true(f.deviation <= 2.0e-5 && off_inside(f, hex, z) < bound)
  }
}

///|
test "concave loops fill and the result does not depend on where the loop starts" {
  let dart = [(0.0, 0.0), (20.0, -10.0), (8.0, 0.0), (20.0, 10.0)]
  let plus = [
    (-3.0, -9.0),
    (3.0, -9.0),
    (3.0, -3.0),
    (9.0, -3.0),
    (9.0, 3.0),
    (3.0, 3.0),
    (3.0, 9.0),
    (-3.0, 9.0),
    (-3.0, 3.0),
    (-9.0, 3.0),
    (-9.0, -3.0),
    (-3.0, -3.0),
  ]
  let flat_corner = [
    (-10.0, -10.0),
    (0.0, -10.0),
    (10.0, -10.0),
    (10.0, 10.0),
    (-10.0, 10.0),
  ]
  for c in [dart, arrow, plus, flat_corner] {
    let n = c.length()
    let f = fill_loop(n, lifted(c, on_cylinder), 1.0e-4, 0.0)
    assert_true(f.deviation <= 1.0e-4 && off_inside(f, c, on_cylinder) < 0.2)
    // The same loop from another corner and the other way round.
    let back = Array::makei(n, i => c[(i + 2) % n]).rev()
    let g = fill_loop(n, lifted(back, on_cylinder), 1.0e-4, 0.0)
    assert_not_eq(f.frame.counter_clockwise, g.frame.counter_clockwise)
    for q in [(4.0, 0.0), (6.0, 1.0), (5.0, -1.0)] {
      let p = v3(q.0, q.1, on_cylinder(q.0, q.1))
      assert_true(f.point_over(p).dist(g.point_over(p)) < 1.0e-7)
    }
  }
}

///|
test "the fill is the same at any size and place" {
  let f = fill_loop(5, lifted(arrow, on_cylinder), 1.0e-4, 0.0)
  let axis = unit_of(v3(1.0, -2.0, 0.5))
  let shift = v3(30.0, -12.0, 7.0)
  for scale in [100.0, 0.01] {
    let place = (p : @values.Vec3) => {
      let p = p.scale(scale)
      let (c, s) = (@det.cos(0.9), @det.sin(0.9))
      p.scale(c) +
      axis.cross(p).scale(s) +
      axis.scale(axis.dot(p) * (1.0 - c)) +
      shift.scale(scale)
    }
    let side = lifted(arrow, on_cylinder)
    let g = fill_loop(5, (k, t) => side(k, t).map(place), 1.0e-4 * scale, 0.0)
    let mut worst = 0.0
    for q in [(4.0, 0.0), (6.0, 1.0), (5.0, -1.0), (9.0, -2.0), (12.0, 0.5)] {
      let p = v3(q.0, q.1, on_cylinder(q.0, q.1))
      worst = fmax(
        worst,
        g.point_over(place(p)).dist(place(f.point_over(p))) / scale,
      )
    }
    assert_true(worst < 1.0e-7)
  }
}

///|
test "a long narrow slot fills" {
  let z : Heights = (x, _) => {
    300.0 - (90_000.0 - (x - 100.0) * (x - 100.0)).sqrt()
  }
  let slot = [(0.0, 0.0), (200.0, 0.0), (200.0, 1.0), (0.0, 1.0)]
  let f = fill_loop(4, lifted(slot, z), 2.0e-4, 0.0)
  assert_true(f.deviation <= 2.0e-4 && off_inside(f, slot, z) < 1.0e-2)
}

///|
test "loops that do not bound a height field are refused" {
  let eight = [(0.0, 0.0), (10.0, 10.0), (10.0, 0.0), (0.0, 6.0)]
  assert_true(
    not_yet(() => fill_loop(4, lifted(eight, flat_height), 1.0e-4, 0.0)),
  )
  let spike = [
    v3(0.0, 0.0, 0.0),
    v3(10.0, 0.0, 0.0),
    v3(10.0, 10.0, 0.0),
    v3(5.0, 10.0, 0.0),
    v3(5.0, 10.0, 3.0),
    v3(5.0, 10.0, 0.0),
    v3(0.0, 10.0, 0.0),
  ]
  assert_true(not_yet(() => fill_loop(7, side_of(spike), 1.0e-4, 0.0)))
  let back = [(0.0, 0.0), (10.0, 0.0), (4.0, 0.0), (10.0, 10.0), (0.0, 10.0)]
  assert_true(
    not_yet(() => fill_loop(5, lifted(back, flat_height), 1.0e-4, 0.0)),
  )
  let wavy : Heights = (x, y) => @det.sin(x * 9.0) * @det.cos(y * 7.0)
  assert_true(
    not_yet(() => fill_loop(64, lifted(ring_of(64, 10.0), wavy), 1.0e-6, 0.0)),
  )
}

///|
test "hostile loops are refused" {
  let five = ring_of(5, 10.0)
  let flat = lifted(five, flat_height)
  assert_not_eq(no_fill(() => fill_loop(0, flat, 1.0e-4, 0.0)), "filled")
  assert_not_eq(
    no_fill(() => fill_loop(5, (_, _) => Some(v3(1.0, 0.0, 0.0)), 1.0e-4, 0.0)),
    "filled",
  )
  assert_not_eq(
    no_fill(() => fill_loop(5, (_, _) => None, 1.0e-4, 0.0)),
    "filled",
  )
  assert_not_eq(
    no_fill(() => {
      fill_loop(
        5,
        (k, t) => Some(v3(k.to_double(), t, @double.not_a_number)),
        1.0e-4,
        0.0,
      )
    }),
    "filled",
  )
  for tol in [0.0, @double.not_a_number] {
    assert_not_eq(no_fill(() => fill_loop(5, flat, tol, 0.0)), "filled")
  }
  assert_not_eq(no_fill(() => fill_loop(10_000, flat, 1.0e-4, 0.0)), "filled")
  no_fill(() => {
    fill_loop(5, lifted(five, (x, y) => x * y * 1.0e300), 1.0e-4, 0.0)
  })
  |> ignore
  for size in [1.0e-300, 1.0e300] {
    let far = five.map(p => (p.0 * size, p.1 * size))
    no_fill(() => fill_loop(5, lifted(far, flat_height), 1.0e-4, 0.0)) |> ignore
  }
}

///|
test "a crown fills the middle of a patch and leaves its loop alone" {
  let hex = ring_of(6, 10.0)
  let side = lifted(hex, dome_height)
  let plain_fill = fill_loop(6, side, 2.0e-5, 0.0)
  assert_eq(plain_fill.crowned, 0)
  assert_eq(plain_fill.crown_drift, 0.0)
  assert_eq(plain_fill.surface.count(), (19, 17))
  let crown = 0.25
  let full = fill_loop(6, side, 2.0e-5, crown)
  assert_true(full.crowned > 0)
  assert_eq(full.crown_drift, 0.0)
  assert_eq(full.deviation, plain_fill.deviation)
  let (du, dv) = plain_fill.surface.domain()
  let size = @det.hypot(du.1 - du.0, dv.1 - dv.0)
  let mid = (f : LoopFill) => {
    f.surface.eval((du.0 + du.1) / 2.0, (dv.0 + dv.1) / 2.0)
  }
  let n = plain_fill.frame.n
  let bump = (mid(full) - mid(plain_fill)).dot(n)
  assert_true((bump - crown * size).abs() < 1.0e-9 * size)
  let flat = fill_loop(6, side, 2.0e-5, -crown)
  let dip = (mid(flat) - mid(plain_fill)).dot(n)
  assert_true((dip + crown * size).abs() < 1.0e-9 * size)
  let off = (f : LoopFill) => {
    let mut worst = 0.0
    for p in hex {
      let z = dome_height(p.0, p.1)
      worst = fmax(worst, (f.point_over(v3(p.0, p.1, z)).z - z).abs())
    }
    worst
  }
  assert_true(off(full) <= off(plain_fill) + 1.0e-9)
}

///|
test "hostile crowns are refused" {
  let side = lifted(ring_of(6, 10.0), dome_height)
  for
    crown in [
      @double.not_a_number, @double.infinity, @double.neg_infinity, 3.01, -0.91,
      1.0e300,
    ] {
    assert_eq(
      no_fill(() => fill_loop(6, side, 2.0e-5, crown)),
      "invalid spline: the crown must be between -0.9 and 3",
    )
  }
  for crown in [MAX_CROWN, MIN_CROWN] {
    assert_eq(no_fill(() => fill_loop(6, side, 2.0e-5, crown)), "filled")
  }
}

///|
test "inside_loop classifies points against a square and an L shape" {
  let square = [v2(0.0, 0.0), v2(4.0, 0.0), v2(4.0, 4.0), v2(0.0, 4.0)]
  for
    c in [
      (2.0, 2.0, true),
      (6.0, 6.0, false),
      (2.0, 0.0, true),
      (2.0, 4.0, false),
      (0.0, 2.0, true),
      (4.0, 2.0, false),
      (0.0, 0.0, true),
      (4.0, 0.0, false),
      (4.0, 4.0, false),
      (0.0, 4.0, false),
    ] {
    assert_eq(inside_loop(v2(c.0, c.1), square), c.2)
  }
  let l = [
    v2(0.0, 0.0),
    v2(4.0, 0.0),
    v2(4.0, 2.0),
    v2(2.0, 2.0),
    v2(2.0, 4.0),
    v2(0.0, 4.0),
  ]
  assert_false(inside_loop(v2(3.0, 3.0), l))
  for p in [v2(1.0, 1.0), v2(3.0, 1.0), v2(1.0, 3.0)] {
    assert_true(inside_loop(p, l))
  }
}

///|
test "segments_meet detects crossing, touching and overlapping segments" {
  let meet = (a, b, c, d) => segments_meet(a, b, c, d)
  let o = v2(0.0, 0.0)
  assert_true(meet(o, v2(4.0, 4.0), v2(0.0, 4.0), v2(4.0, 0.0)))
  assert_false(meet(o, v2(1.0, 0.0), v2(5.0, 1.0), v2(6.0, 2.0)))
  assert_true(meet(o, v2(2.0, 2.0), v2(2.0, 2.0), v2(4.0, 0.0)))
  assert_true(meet(o, v2(4.0, 0.0), v2(2.0, 0.0), v2(6.0, 0.0)))
  assert_false(meet(o, v2(2.0, 0.0), v2(3.0, 0.0), v2(5.0, 0.0)))
}

///|
/// Numbers as Rust's `{:e}` writes them.
test "a number with its power of ten" {
  for
    c in [
      (0.0, "0e0"),
      (2.0, "2e0"),
      (0.0015, "1.5e-3"),
      (-120.0, "-1.2e2"),
      (1.0e-5, "1e-5"),
      (2.5e30, "2.5e30"),
      (@double.neg_infinity, "-inf"),
    ] {
    assert_eq(as_exponent(c.0), c.1)
  }
}

///|
fn plain_patch_of(crown : Double) -> PatchSpec {
  { continuity: 0, edges: [], points: [], crown, }
}

///|
/// The body without its faces that are no planes.
fn without_curved(solid : @brep.Brep) -> @brep.Brep raise {
  let net = Net::new(solid.tolerance)
  net.add(solid, i => {
    if solid.faces[i].surface is Plane(..) {
      Some(same_face(0, i, Kept))
    } else {
      None
    }
  })
  |> ignore
  net.made().body
}

///|
/// A prism 20 high on `corners` with its top cut by the cylinder along y of radius 40 about
/// x = 0, z = 50; the same without its top, and a point on each edge of the rim.
fn cup(
  corners : Array[(Double, Double)],
) -> (@brep.Brep, @brep.Brep, Array[@values.Vec3]) raise {
  let n = corners.length()
  let prism = @extrude.extrude_region(
      xy_at(0.0),
      {
        outer: {
          segs: Array::makei(n, i => seg_line(corners[i], corners[(i + 1) % n])),
        },
        holes: [],
      },
      0.0,
      20.0,
    ).brep
  let sideways : @values.Plane = {
    origin: v3(0.0, -60.0, 50.0),
    x: v3(0.0, 0.0, 1.0),
    y: v3(1.0, 0.0, 0.0),
  }
  let tool = @extrude.extrude_region(
      sideways,
      { outer: { segs: [full_circle(40.0, 0.0)], }, holes: [], },
      0.0,
      120.0,
    ).brep
  guard @boolean.boolean(prism, tool, Difference).body is Some(solid) else {
    fail("a cut prism")
  }
  let open = without_curved(solid)
  let rim = Array::makei(n, k => {
    let (a, b) = (corners[k], corners[(k + 1) % n])
    let (x, y) = ((a.0 + b.0) / 2.0, (a.1 + b.1) / 2.0)
    v3(x, y, on_cylinder(x, y))
  })
  (solid, open, rim)
}

///|
fn regular_at(n : Int32, phase : Double) -> Array[(Double, Double)] {
  Array::makei(n, k => {
    let a = phase + k.to_double() * (2.0 * PI) / n.to_double()
    (20.0 * @det.cos(a), 20.0 * @det.sin(a))
  })
}

///|
fn edges_off(body : @brep.Brep) -> Double raise {
  let find = Finder::of(body.faces[0].surface)
  let mut worst = 0.0
  for e in body.edges {
    let (a, b) = e.interval
    for k in 0..<=24 {
      let p = curve_at(e.parameters(), a + (b - a) * k.to_double() / 24.0).0
      guard find.nearest(p) is Some((_, d)) else { fail("no nearest") }
      worst = fmax(worst, d)
    }
  }
  worst
}

///|
/// Whether every edge of `made` is one of `of`'s own.
fn own_edges(made : @brep.Brep, of : @brep.Brep) -> Bool {
  made.edges.all(e => {
    of.edges.any(o => {
      o.curve == e.curve && o.nurbs == e.nurbs && o.interval == e.interval
    })
  })
}

///|
/// The volume the fill adds over the cylinder, by the midpoint rule.
fn gained(body : @brep.Brep, corners : Array[(Double, Double)]) -> Double raise {
  let flat = corners.map(c => v2(c.0, c.1))
  let s = body.faces[0].surface
  let ((u0, u1), (v0, v1)) = body.faces[0].domain
  let n = 100
  let h = 40.0 / n.to_double()
  let mut sum = 0.0
  for i in 0..<n {
    for j in 0..<n {
      let x = -20.0 + (i.to_double() + 0.5) * h
      let y = -20.0 + (j.to_double() + 0.5) * h
      if inside_loop(v2(x, y), flat) {
        let mut u = (u0 + u1) / 2.0
        let mut v = (v0 + v1) / 2.0
        for _ in 0..<30 {
          let (q, a, b) = surface_at(s, u, v)
          let (rx, ry) = (q.x - x, q.y - y)
          let det = a.x * b.y - a.y * b.x
          u = fmin(fmax(u - (b.y * rx - b.x * ry) / det, u0), u1)
          v = fmin(fmax(v - (a.x * ry - a.y * rx) / det, v0), v1)
        }
        sum += (surface_at(s, u, v).0.z - on_cylinder(x, y)) * h * h
      }
    }
  }
  sum
}

///|
fn check_rim(corners : Array[(Double, Double)]) -> @brep.Brep raise {
  let (solid, open, rim) = cup(corners)
  let made = patch_edges(open, rim, plain_patch_of(0.0))
  let lid = made.body
  lid.validate_built()
  assert_eq((lid.faces.length(), lid.edges.length()), (1, corners.length()))
  assert_true(lid.faces[0].surface is Spline(..))
  assert_true(own_edges(lid, open))
  assert_true(made.faces.all(f => f.origins.is_empty()))
  assert_true(edges_off(lid) <= fmax(placed_size(open) * 1.0e-6, 1.0e-5))
  let closed = stitch([open, lid], 0.0).body
  closed.validate_built()
  assert_eq(open_edges(closed), 0)
  let prism = @tess.measure(solid).volume
  let got = @tess.measure(closed).volume
  let extra = gained(lid, corners)
  assert_true(
    (got - prism - extra).abs() <=
    1.0e-3 * extra.abs() + 5.0e-5 * (prism + extra),
  )
  lid
}

///|
test "regular rims of three to eight sides fill with one face and close the cup" {
  for n in 3..<=8 {
    check_rim(regular_at(n, 0.3)) |> ignore
  }
}

///|
test "concave rims fill with one face" {
  let dart = [(-10.0, 0.0), (15.0, -12.0), (3.0, 0.0), (15.0, 12.0)]
  let head = [(-12.0, 0.0), (0.0, -10.0), (0.0, -4.0), (14.0, 0.0), (0.0, 4.0)]
  let plus = [
    (-4.0, -14.0),
    (4.0, -14.0),
    (4.0, -4.0),
    (14.0, -4.0),
    (14.0, 4.0),
    (4.0, 4.0),
    (4.0, 14.0),
    (-4.0, 14.0),
    (-4.0, 4.0),
    (-14.0, 4.0),
    (-14.0, -4.0),
    (-4.0, -4.0),
  ]
  for c in [dart, head, plus] {
    check_rim(c) |> ignore
  }
}

///|
test "the fill does not depend on the order of the picks" {
  let (_, open, rim) = cup(regular_at(5, 0.3))
  let a = patch_edges(open, rim, plain_patch_of(0.0)).body
  let turned = Array::makei(5, i => rim[(i + 3) % 5])
  turned.swap(0, 1)
  let b = patch_edges(open, turned, plain_patch_of(0.0)).body
  for i, p in grid_of(a, 5) {
    assert_true(p.dist(grid_of(b, 5)[i]) < 1.0e-7)
  }
}

///|
test "a crowned patch fills its middle and keeps its edges" {
  let (_, open, rim) = cup(regular_at(5, 0.3))
  let middle = (body : @brep.Brep) => {
    let s = body.faces[0].surface
    guard s is Spline(u_knots~, v_knots~, ..) else { fail("a height field") }
    let (u0, u1) = (u_knots[0], u_knots[u_knots.length() - 1])
    let (v0, v1) = (v_knots[0], v_knots[v_knots.length() - 1])
    (
      surface_at(s, (u0 + u1) / 2.0, (v0 + v1) / 2.0).0,
      @det.hypot(u1 - u0, v1 - v0),
    )
  }
  let plain = patch_edges(open, rim, plain_patch_of(0.0)).body
  for crown in [0.25, -0.25] {
    let full = patch_edges(open, rim, plain_patch_of(crown)).body
    full.validate_built()
    assert_eq(full.faces.length(), 1)
    assert_true(own_edges(full, open))
    assert_true(edges_off(full) <= fmax(placed_size(open) * 1.0e-6, 1.0e-5))
    let (p, size) = middle(plain)
    let bump = p.dist(middle(full).0)
    assert_true((bump - (crown * size).abs()).abs() < 1.0e-6 * size)
  }
  for crown in [@double.not_a_number, @double.infinity, 3.01, -0.91, 1.0e300] {
    let why = {
      let _ = patch_edges(open, rim, plain_patch_of(crown)) catch {
        e => {
          assert_true(
            e.to_string().contains("crown must be between -0.9 and 3"),
          )
          continue
        }
      }
      "built"
    }
    fail(why)
  }
}

///|
/// The flat patch of three or four sides, as a boundary surface makes it.
fn sides_sheet(sides : Array[@values.Seg2]) -> @brep.Brep raise {
  let side = (k : Int32) => on_sketch("side \{k}", xy_at(0.0), [sides[k]])
  let made = if sides.length() == 4 {
    boundary_surface([side(0), side(2)], [side(1), side(3)])
  } else {
    let p = sides[2].start()
    boundary_surface([side(0), at_point("apex", v3(p.x, p.y, 0.0))], [
      side(1),
      side(2),
    ])
  }
  assert_eq(made.body.faces.length(), 1)
  made.body
}

///|
fn flat_corners(corners : Array[(Double, Double)]) -> @brep.Brep raise {
  let n = corners.length()
  sides_sheet(Array::makei(n, k => seg_line(corners[k], corners[(k + 1) % n])))
}

///|
fn facing_z(sheet : @brep.Brep) -> Double raise {
  let ((u0, u1), (v0, v1)) = sheet.faces[0].domain
  let (_, su, sv) = surface_at(
    sheet.faces[0].parameters(),
    (u0 + u1) / 2.0,
    (v0 + v1) / 2.0,
  )
  let forward = sheet.shells.any(s => s is Faces(faces=[f, ..], ..) && f.forward)
  let z = su.cross(sv).z
  if forward {
    z
  } else {
    -z
  }
}

///|
fn crowned_middle(sheet : @brep.Brep) -> (@values.Vec3, Double) raise {
  let s = sheet.faces[0].parameters()
  guard s is Spline(u_knots~, v_knots~, ..) else { fail("a height field") }
  let (u0, u1) = (u_knots[0], u_knots[u_knots.length() - 1])
  let (v0, v1) = (v_knots[0], v_knots[v_knots.length() - 1])
  (
    surface_at(s, (u0 + u1) / 2.0, (v0 + v1) / 2.0).0,
    @det.hypot(u1 - u0, v1 - v0),
  )
}

///|
fn sheet_tolerance(sheet : @brep.Brep) -> Double {
  fmax(placed_size(sheet) * 1.0e-6, 1.0e-5)
}

///|
test "a crowned loop sheet raises its middle and keeps its edges" {
  let square = flat_corners([(0.0, 0.0), (20.0, 0.0), (20.0, 20.0), (0.0, 20.0)])
  assert_true((whole_area(square) - 400.0).abs() < 1.0e-9)
  for crown in [0.5, -0.5] {
    let full = crowned_sheet(square, crown).body
    full.validate_built()
    assert_eq(full.edges.length(), square.edges.length())
    assert_true(own_edges(full, square))
    assert_true(edges_off(full) <= sheet_tolerance(square))
    let (middle, size) = crowned_middle(full)
    assert_true((size - 40.8).abs() < 1.0e-12 * 40.8)
    assert_true(middle.dist(v3(10.0, 10.0, crown * 40.8)) < 1.0e-9 * size)
    assert_true(whole_area(full) > 400.0)
  }
  let side = 20.0
  let triangle = flat_corners([
    (0.0, 0.0),
    (side, 0.0),
    (side / 2.0, side / 2.0 * 3.0.sqrt()),
  ])
  let full = crowned_sheet(triangle, 0.5).body
  assert_true(own_edges(full, triangle))
  assert_true(edges_off(full) <= sheet_tolerance(triangle))
  let (middle, size) = crowned_middle(full)
  let want = 10.2 * 7.0.sqrt()
  assert_true((size - want).abs() < 1.0e-9 * want)
  assert_true((middle.z - 0.5 * want).abs() < 1.0e-9 * want)
  for crown in [@double.not_a_number, @double.infinity, 3.01, -0.91, 1.0e300] {
    let _ = crowned_sheet(square, crown) catch {
      e => {
        assert_true(e.to_string().contains("crown must be between -0.9 and 3"))
        continue
      }
    }
    fail("a hostile crown")
  }
}

///|
test "a crowned loop sheet faces as its flat sheet" {
  let seen = []
  for
    corners in [
      [(0.0, 0.0), (20.0, 0.0), (20.0, 20.0), (0.0, 20.0)],
      [(0.0, 0.0), (0.0, 20.0), (20.0, 20.0), (20.0, 0.0)],
    ] {
    let flat = flat_corners(corners)
    let full = crowned_sheet(flat, 0.5).body
    let (was, is_) = (facing_z(flat), facing_z(full))
    assert_true(was.abs() > 1.0e-9 && is_.abs() > 1.0e-9)
    assert_eq(was > 0.0, is_ > 0.0)
    assert_true(own_edges(full, flat))
    let (middle, _) = crowned_middle(full)
    assert_true(middle.dist(v3(10.0, 10.0, 20.4)) < 1.0e-9 * 40.8)
    seen.push(was > 0.0)
  }
  assert_not_eq(seen[0], seen[1])
}

///|
test "a crowned loop sheet with an arc side keeps its edge and tolerance" {
  let quarter = PI / 4.0
  let bowed = sides_sheet([
    seg_line((0.0, 0.0), (20.0, 0.0)),
    seg_line((20.0, 0.0), (20.0, 20.0)),
    seg_arc((10.0, 10.0), 200.0.sqrt(), quarter, 2.0 * quarter),
    seg_line((0.0, 20.0), (0.0, 0.0)),
  ])
  let d = sides_sheet([
    seg_line((0.0, 0.0), (20.0, 0.0)),
    seg_line((20.0, 0.0), (20.0, 10.0)),
    seg_arc((10.0, 10.0), 10.0, 0.0, PI),
    seg_line((0.0, 10.0), (0.0, 0.0)),
  ])
  for flat in [bowed, d] {
    let full = crowned_sheet(flat, 0.25).body
    assert_true(own_edges(full, flat))
    for e in full.edges {
      let src = flat.edges.filter(o => {
          o.curve == e.curve && o.interval == e.interval
        })[0]
      assert_true(e.tolerance >= src.tolerance)
      let ends = fmax(
        src.tolerance,
        fmax(
          flat.vertices[src.vertices.0].tolerance,
          flat.vertices[src.vertices.1].tolerance,
        ),
      )
      for v in [e.vertices.0, e.vertices.1] {
        assert_true(full.vertices[v].tolerance >= ends)
      }
    }
    let (middle, size) = crowned_middle(full)
    assert_true((middle.z - 0.25 * size).abs() < 1.0e-9 * size)
  }
}

///|
/// An open sheet of walls hanging from the closed loop `top`, each wall swept straight along
/// `drop`: a ruled spline each.
fn walls(
  corners : Array[@values.Vec3],
  top : Array[Form],
  drop : @values.Vec3,
) -> @brep.Brep raise {
  let n = corners.length()
  let net = Net::new(1.0e-6)
  let corner = point => net.vertices.push({ point, tolerance: 1.0e-6, })
  corners.each(corner)
  corners.each(p => corner(p + drop))
  let push = (curve : @brep.Curve, interval, ends) => {
    net.edges.push({ curve, nurbs: None, interval, ends, tolerance: 1.0e-6, })
  }
  for k in 0..<n {
    let c = top[k]
    let next = (k + 1) % n
    push(c.curve(), c.domain(), (k, next))
    push(c.moved(drop).curve(), c.domain(), (n + k, n + next))
    push(Line(start=corners[k], end=corners[k] + drop), (0.0, 1.0), (k, n + k))
  }
  for k in 0..<n {
    let c = top[k]
    let (a, z) = c.domain()
    let across = v => uv_line(v2(a, v), v2(z, v), (a, z))
    let down = u => uv_line(v2(u, 0.0), v2(u, 1.0), (0.0, 1.0))
    net.faces.push({
      surface: Spline(
        u_knots=c.knots,
        v_knots=[0.0, 0.0, 1.0, 1.0],
        points=c.points.map(h => [plain(h), plain(h) + drop]),
      ),
      nurbs: None,
      domain: ((a, z), (0.0, 1.0)),
      loops: [
        [
          { edge: 3 * k, forward: true, pcurve: across(0.0), },
          { edge: 3 * ((k + 1) % n) + 2, forward: true, pcurve: down(z), },
          { edge: 3 * k + 1, forward: false, pcurve: across(1.0), },
          { edge: 3 * k + 2, forward: false, pcurve: down(a), },
        ],
      ],
      forward: true,
      from: { origins: [], change: Generated, },
    })
  }
  let body = net.made().body
  body.validate_built()
  body
}

///|
test "a flat corner between two edges is kept" {
  let c = [
    v3(-14.0, -14.0, 12.0),
    v3(0.0, -14.0, 12.0),
    v3(14.0, -14.0, 12.0),
    v3(14.0, 14.0, 15.0),
    v3(-14.0, 14.0, 10.0),
  ]
  let top = Array::makei(5, k => segment_of(c[k], c[(k + 1) % 5]))
  let body = walls(c, top, v3(0.0, 0.0, -10.0))
  let rim = Array::makei(5, k => (c[k] + c[(k + 1) % 5]).scale(0.5))
  let lid = patch_edges(body, rim, plain_patch_of(0.0)).body
  lid.validate_built()
  assert_eq((lid.faces.length(), lid.edges.length()), (1, 5))
  assert_true(edges_off(lid) <= sheet_tolerance(body))
  let area = whole_area(lid)
  assert_true(area > 28.0 * 28.0 * 0.99 && area < 28.0 * 28.0 * 1.05)
}

///|
test "a spline edge bulging out of plane is never given a flat face" {
  for c in [(1, 1, true), (64, 30, false)] {
    let (spans, raised, must_fill) = c
    let count = spans + 3
    let knots = Array::make(4, 0.0)
    for i in 1..<spans {
      knots.push(i.to_double() / spans.to_double())
    }
    knots.append(Array::make(4, 1.0))
    let spline : Form = {
      knots,
      points: Array::makei(count, i => {
        let x = 20.0 * i.to_double() / (count - 1).to_double()
        hp(v3(x, 0.0, if i == raised { 1.5 } else { 0.0 }), 1.0)
      }),
    }
    let corners = [
      v3(0.0, 0.0, 0.0),
      v3(20.0, 0.0, 0.0),
      v3(20.0, 10.0, 0.0),
      v3(0.0, 10.0, 0.0),
    ]
    let top = [
      spline,
      segment_of(corners[1], corners[2]),
      segment_of(corners[2], corners[3]),
      segment_of(corners[3], corners[0]),
    ]
    let body = walls(corners, top, v3(0.0, 0.0, -5.0))
    let on = (t : Double) => curve_at(spline.curve(), t).0
    let peak = on((raised.to_double() + 1.0) / (count + 1).to_double())
    let rim = [
      on(0.5),
      v3(20.0, 5.0, 0.0),
      v3(10.0, 10.0, 0.0),
      v3(0.0, 5.0, 0.0),
    ]
    let lid = patch_edges(body, rim, plain_patch_of(0.0)).body catch {
        e => {
          assert_false(must_fill)
          assert_true(e.to_string().contains("not supported yet"))
          continue
        }
      }
    assert_false(lid.faces[0].surface is Plane(..))
    let tol = sheet_tolerance(body)
    assert_true(edges_off(lid) <= tol)
    assert_true(off_face(lid.faces[0].surface, peak) <= tol)
  }
}

///|
test "imported edges whose vertices are off their curves fill" {
  let corners = regular_at(5, 0.3)
  let (_, open, rim) = cup(corners)
  let moved = {
    ..open,
    vertices: open.vertices.map(v => {
      (
        {
          point: v.point + v3(2.0e-5, 0.0, 0.0),
          tolerance: fmax(v.tolerance, 1.0e-4),
        } : @brep.Vertex)
    }),
  }
  let lid = patch_edges(moved, rim, plain_patch_of(0.0)).body
  lid.validate_built()
  assert_eq(lid.faces.length(), 1)
  assert_true(edges_off(lid) <= sheet_tolerance(open))
  assert_eq(open_edges(stitch([moved, lid], 0.0).body), 0)
}
