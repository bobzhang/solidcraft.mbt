// Ported from crates/kernel-solidcore/src/{tests,smlib_sweeps_tests,face_source_tests,
// placement_tests,history_tests,issue_29879_tests}.rs, crates/kernel-solidcore/tests/
// revolve_on_axis.rs and solidcore's own sweep tests (solidcore-ops/tests/sweep.rs,
// solidcore/tests/{issue_1463_revolve_inside_out_cylinder,issue_1490_revolve_torus_inside_out,
// wr_590_revolve_splits_curve_on_axis}.rs), as far as they make primitives and revolves; volumes
// are the closed forms those tests use.

///|
let tau : Double = 2.0 * pi

///|
let z_axis : @values.Vec3 = { x: 0, y: 0, z: 1, }

///|
fn smaller(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn larger(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  at(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

///|
/// The plane whose x is the world's x and whose y is the world's z.
let upright : @values.Plane = {
  origin: at(0, 0, 0),
  x: at(1, 0, 0),
  y: at(0, 0, 1),
}

///|
fn line(a : (Double, Double), b : (Double, Double)) -> @values.Seg2 {
  Line(a={ x: a.0, y: a.1, }, b={ x: b.0, y: b.1, })
}

///|
fn arc(
  center : (Double, Double),
  radius : Double,
  start : Double,
  sweep : Double,
) -> @values.Seg2 {
  Arc(center={ x: center.0, y: center.1, }, radius~, start~, sweep~)
}

///|
/// Turns a loop about a line through the sketch's origin.
fn turn_about(
  plane : @values.Plane,
  segs : Array[@values.Seg2],
  axis : (Double, Double),
  angle : Double,
) -> @primitives.Solid raise @primitives.PrimitiveError {
  @primitives.revolve_region(
    plane,
    { outer: { segs, }, holes: [], },
    { x: 0, y: 0, },
    { x: axis.0, y: axis.1, },
    angle,
  )
}

///|
/// The body is sound and holds `want`, to one part in 10^9.
fn check_volume(
  name : String,
  solid : @primitives.Solid,
  want : Double,
  within~ : Double = 1.0e-9,
) -> Unit raise {
  solid.brep.validate_built()
  assert_eq(solid.origins.length(), solid.brep.faces.length(), msg=name)
  let got = @tess.measure(solid.brep).volume
  assert_true(
    (got - want).abs() <= within * want,
    msg="\{name}: \{got}, not \{want}",
  )
}

///|
fn refusal(
  make : () -> @primitives.Solid raise @primitives.PrimitiveError,
) -> String {
  try make() catch {
    e => e.message()
  } noraise {
    _ => "made"
  }
}

///|
fn walls(solid : @primitives.Solid) -> Array[Array[Int32]] {
  solid.origins.filter_map(o => {
    match o {
      Segment(segments~, ..) => Some(segments)
      _ => None
    }
  })
}

///|
fn surface_kinds(brep : @brep.Brep) -> Array[String] {
  brep.faces.map(f => {
    match f.surface {
      Plane(..) | PlaneThrough(..) => "plane"
      Cylinder(..) => "cylinder"
      Cone(..) => "cone"
      Sphere(..) => "sphere"
      Torus(..) => "torus"
      RationalSpline(..) | Spline(..) => "spline"
      _ => "other"
    }
  })
}

///|
fn near(a : @values.Vec3, b : @values.Vec3, within : Double) -> Bool {
  let d = a - b
  d.x.abs() <= within && d.y.abs() <= within && d.z.abs() <= within
}

///|
/// The faces' names as the app lists them for these designs (`l1` is segment 0).
test "faces are named in the app's order" {
  let named = (names : Array[String]) => {
    names.map(n => @primitives.FaceOrigin::Named(n))
  }
  let cube = @primitives.make_box(at(0, 0, 0), at(30, 20, 10))
  assert_true(cube.origins == named(["+z", "+y", "-x", "-y", "+x", "-z"]))
  let rod = @primitives.make_cylinder(at(0, 0, 0), z_axis, 5, 20)
  assert_true(rod.origins == named(["side", "top", "bottom"]))
  let cone = @primitives.make_cone(at(0, 0, 0), z_axis, 10, 0, 15)
  assert_true(cone.origins == named(["side", "bottom"]))
  let frustum = @primitives.make_cone(at(2, 3, 4), at(1, 0, 0), 10, 4, 15)
  assert_true(frustum.origins == named(["side", "bottom", "top"]))
  assert_true(
    @primitives.make_sphere(at(330, 60, 9), 9).origins == named(["side"]),
  )
  assert_true(
    @primitives.make_torus(at(1, 2, 3), 20, 5).origins == named(["face:0"]),
  )
  let l = (n : Int32) => {
    @primitives.FaceOrigin::Segment(loop_=0, segments=[n - 1])
  }
  let step = polygon([(0, 0), (8, 0), (8, 4), (5, 6), (5, 12), (0, 12)])
  assert_true(turned(xz, step, 360).origins == [l(4), l(3), l(2), l(1), l(5)])
  let tube = polygon([(5, 0), (9, 0), (9, 12), (5, 12)])
  assert_true(turned(xz, tube, 360).origins == [l(2), l(4), l(3), l(1)])
  assert_true(
    turned(xz, tube, 90).origins == [EndCap, l(3), l(2), l(1), l(4), StartCap],
  )
  let kink = polygon([(3, 0), (8, 0), (8, 4), (5, 6), (3, 6)])
  assert_true(
    turned(xz, kink, 120).origins ==
    [EndCap, l(4), l(3), l(2), l(1), l(5), StartCap],
  )
}

///|
test "a box between any two opposite corners" {
  let sizes = [
    (at(2, 3, 4), at(10, 20, 30)),
    (at(12, 23, 34), at(-10, -20, -30)),
    (at(2, -8, 4), at(20, 51, 50)),
    (at(500, -0.3, 1400), at(1000, 0.3, 400)),
    (at(0, 0, 0), at(10, 10, 1.0e-4)),
  ]
  for row in sizes {
    let (corner, size) = row
    let made = @primitives.make_box(corner, size)
    check_volume("\{size.x}", made, (size.x * size.y * size.z).abs())
    assert_eq(made.brep.vertices.length(), 8)
    for i, f in made.brep.faces {
      guard f.surface is Plane(origin~, u_axis~, v_axis~) else {
        fail("not flat")
      }
      let low = corner + size
      let (lo, hi) = (
        at(
          smaller(corner.x, low.x),
          smaller(corner.y, low.y),
          smaller(corner.z, low.z),
        ),
        at(
          larger(corner.x, low.x),
          larger(corner.y, low.y),
          larger(corner.z, low.z),
        ),
      )
      let normal = cross(u_axis, v_axis)
      let along = (v : @values.Vec3) => {
        v.x * normal.x + v.y * normal.y + v.z * normal.z
      }
      // the face lies in the side it is named after
      let bound = match made.origins[i] {
        Named("+x" | "+y" | "+z") => hi
        _ => lo
      }
      assert_true((along(origin) - along(bound)).abs() < 1.0e-9)
    }
  }
}

///|
test "cylinders stand on their base whichever way they go" {
  let cases = [
    (at(0, 0, 0), z_axis, 5.0, 12.0),
    (at(3, -4, 7), z_axis, 6.0, -15.0),
    (at(10, -20, 30), at(1, 2, 3), 4.5, 18.0),
    (at(-8, 12, -5), at(-2, 1, 0.5), 3.25, -9.5),
  ]
  for i, row in cases {
    let (base, axis, radius, height) = row
    let made = @primitives.make_cylinder(base, axis, radius, height)
    check_volume("cylinder \{i}", made, pi * radius * radius * height.abs())
    let { brep, .. } = made
    assert_eq(
      (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
      (3, 3, 2),
    )
    // the seam stands at the seam's angle of the plane square to the axis
    guard @geom.plane_from_normal(base, axis) is Some(plane) else {
      fail("no plane")
    }
    let angle = @primitives.SEAM_ANGLE
    let seam = plane.x.scale(@det.cos(angle)) + plane.y.scale(@det.sin(angle))
    let normal = cross(plane.x, plane.y)
    for h in [smaller(height, 0.0), larger(height, 0.0)] {
      let want = base + normal.scale(h) + seam.scale(radius)
      assert_true(brep.vertices.iter().any(v => near(v.point, want, 1.0e-7)))
    }
  }
}

///|
test "cylinders refuse what the original refuses" {
  let o = at(0, 0, 0)
  let nan = @double.not_a_number
  let inf = @double.infinity
  let make = (base, axis, r, h) => {
    refusal(() => @primitives.make_cylinder(base, axis, r, h))
  }
  assert_eq(make(o, o, 5, 10), "invalid input: cylinder axis")
  assert_true(make(o, at(nan, 0, 1), 5, 10) != "made")
  assert_true(make(at(inf, 0, 0), z_axis, 5, 10) != "made")
  for r in [0.0, -2, 1.0e-6, nan, inf, 1.0e7] {
    assert_true(make(o, z_axis, r, 10) != "made", msg="radius \{r}")
  }
  for h in [0.0, 5.0e-7, -5.0e-7, nan, inf, 1.0e7, -1.0e7] {
    assert_true(make(o, z_axis, 5, h) != "made", msg="height \{h}")
  }
  assert_eq(make(o, z_axis, -2, 10), "invalid input: radius must be positive")
  assert_eq(make(o, z_axis, nan, 10), "invalid input: radius = NaN")
  assert_eq(make(o, z_axis, inf, 10), "invalid input: radius = inf")
  assert_eq(
    make(o, z_axis, 5, -1.0e23),
    "invalid input: height = -100000000000000000000000",
  )
  assert_eq(make(o, z_axis, 5, 0), "invalid input: extrude distance is zero")
}

///|
test "the other primitives refuse what the original refuses" {
  let o = at(0, 0, 0)
  let nan = @double.not_a_number
  let inf = @double.infinity
  let ring = (c, major, minor) => {
    refusal(() => @primitives.make_torus(c, major, minor))
  }
  for row in [(10.0, 0.0), (10, -1), (5, 5), (4, 5)] {
    assert_eq(
      ring(o, row.0, row.1),
      "invalid input: torus needs major > minor > 0",
    )
  }
  assert_eq(ring(o, nan, 1), "invalid input: major radius = NaN")
  assert_eq(ring(o, 10, inf), "invalid input: minor radius = inf")
  assert_eq(
    ring(at(nan, 0, 0), 10, 2),
    "invalid input: torus center must be finite",
  )
  let cone = (axis, r, top, h) => {
    refusal(() => @primitives.make_cone(o, axis, r, top, h))
  }
  assert_eq(
    cone(z_axis, -1, 2, 3),
    "invalid input: the cone's radius must be positive",
  )
  assert_eq(
    cone(z_axis, 0, 0, 3),
    "invalid input: the cone's radius must be positive",
  )
  assert_eq(
    cone(z_axis, 2, -1, 3),
    "invalid input: the cone's top radius must be 0 or more",
  )
  assert_eq(
    cone(z_axis, 2, 1, 0),
    "invalid input: the cone's height must not be zero",
  )
  assert_eq(cone(o, 2, 1, 3), "invalid input: the cone's axis has no direction")
  assert_eq(
    cone(z_axis, 2, nan, 3),
    "invalid input: cone sizes must be finite and within 10000000 mm",
  )
  let ball = (c, r) => refusal(() => @primitives.make_sphere(c, r))
  assert_eq(ball(o, 0), "invalid input: radius must be positive")
  assert_eq(ball(at(0, inf, 0), 1), "invalid input: radius must be positive")
  let cube = size => refusal(() => @primitives.make_box(o, size))
  for
    size in [
      at(0, 1, 1),
      at(1, 1.0e-7, 1),
      at(1, 1, nan),
      at(inf, 1, 1),
      at(1.0e7, 1, 1),
    ] {
    assert_eq(
      cube(size),
      "invalid input: box needs a positive size in x, y and z",
    )
  }
}

///|
test "cones, spheres and tori hold their volume" {
  check_volume(
    "sphere",
    @primitives.make_sphere(at(1, 2, 3), 10),
    4.0 / 3.0 * pi * 1000.0,
  )
  let tori = [
    (at(0, 0, 0), 20.0, 4.0),
    (at(12.5, -7.25, 3.5), 15.0, 3.0),
    (at(-4, 2, 9), 30.0, 1.5),
  ]
  for row in tori {
    let (c, major, minor) = row
    let fast = @primitives.make_torus(c, major, minor)
    let volume = 2.0 * pi * pi * major * minor * minor
    check_volume("torus", fast, volume)
    assert_true(near(@tess.measure(fast.brep).centre, c, 1.0e-6))
    // the same ring turned from its circle
    let turned = turn_about(
      { ..upright, origin: c, },
      [arc((major, 0), minor, 0, tau)],
      (0, 1),
      tau,
    )
    check_volume("turned torus", turned, volume)
    assert_eq(walls(turned), [[0]])
  }
  // either end may be the apex, and a negative height turns the cone over
  for
    row in [
      (3.0, 0.0, 7.0),
      (0, 3, 7),
      (3, 5, 7),
      (3, 5, -7),
      (0, 3, -7),
      (4, 4, 6),
    ] {
    let (r, top, h) = row
    let made = @primitives.make_cone(at(1, 2, 3), at(1, 2, 2), r, top, h)
    check_volume(
      "cone \{r} \{top} \{h}",
      made,
      pi * h.abs() / 3.0 * (r * r + r * top + top * top),
    )
    let far = at(1, 2, 3) + at(1, 2, 2).scale(h / 3.0)
    let apex = made.brep.vertices
      .iter()
      .any(v => near(v.point, if r == 0.0 { at(1, 2, 3) } else { far }, 1.0e-9))
    assert_eq(apex, r == 0.0 || top == 0.0)
  }
}

///|
test "a canonical revolve axis does not hang on the axis' own sign" {
  let xy : @values.Plane = {
    origin: at(0, 0, 0),
    x: at(1, 0, 0),
    y: at(0, 1, 0),
  }
  for x in [-4.0, 4.0] {
    let region : @values.Region2 = {
      outer: polygon([(x - 1.0, 0), (x + 1.0, 0), (x + 1.0, 2), (x - 1.0, 2)]),
      holes: [],
    }
    let up = @primitives.canonical_revolve_axis(xy, region, { x: 0, y: 0, }, {
      x: 0,
      y: 1,
    })
    let down = @primitives.canonical_revolve_axis(xy, region, { x: 0, y: 0, }, {
      x: 0,
      y: -1,
    })
    assert_true(up == down)
    assert_true(up == at(0, if x < 0.0 { 1 } else { -1 }, 0))
  }
}

///|
test "a washer, whole and half" {
  let washer = polygon([(10, 0), (15, 0), (15, 5), (10, 5)]).segs
  let volume = pi * (225.0 - 100.0) * 5.0
  check_volume("whole", turn_about(xz, washer, (0, 1), tau), volume)
  check_volume("half", turn_about(xz, washer, (0, 1), pi), volume / 2.0)
}

///|
test "pieces of the axis make no face" {
  let two = polygon([(0, 0), (30, 0), (60, 0), (60, 20), (30, 20), (0, 20)]).segs
  let made = turn_about(xz, two, (1, 0), tau)
  check_volume("two rectangles", made, pi * 400.0 * 60.0)
  assert_true(
    walls(made).iter().all(s => s is [2] || s is [3] || s is [4] || s is [5]),
  )
  let pie = turn_about(
    upright,
    polygon([(0, 0), (20, 0), (20, 7.5), (0, 7.5)]).segs,
    (0, 1),
    pi / 2.0,
  )
  check_volume("pie", pie, pi * 400.0 / 4.0 * 7.5)
  assert_eq(pie.brep.faces.length(), 5)
}

///|
test "a corner a hair off the axis goes onto it" {
  let off = 1.19e-5
  let peg = polygon([(0, -9), (2.1, -9), (4.25, -6.85), (4.25, 6.5), (off, 6.5)]).segs
  let made = turn_about(xz, peg, (0, 1), tau)
  made.brep.validate_built()
  assert_eq(made.brep.faces.length(), 4)
  let across = polygon([(0, 0), (5, 0), (5, 5), (-off, 5)]).segs
  let rod = turn_about(xz, across, (0, 1), tau)
  check_volume("rod", rod, pi * 25.0 * 5.0)
  assert_eq(rod.brep.faces.length(), 3)
  // a part turn goes the way of the profile as it is once on the axis
  let xy : @values.Plane = {
    origin: at(0, 0, 0),
    x: at(1, 0, 0),
    y: at(0, 1, 0),
  }
  let quarter = (pts : Array[(Double, Double)]) => {
    turn_about(xy, polygon(pts).segs, (0, 1), pi / 2.0)
  }
  let a = quarter([(-9.0e-5, 0), (1.1e-4, 1), (-9.0e-5, 2)]).brep.vertices
  let b = quarter([(0, 0), (1.1e-4, 1), (0, 2)]).brep.vertices
  assert_eq(a.length(), b.length())
  for i, v in a {
    assert_true(near(v.point, b[i].point, 1.0e-9))
  }
}

///|
test "a joined run of arcs keeps every segment's name" {
  let half = [
    line((0, 5), (0, -5)),
    arc((0, 0), 5, -pi / 2.0, pi / 2.0),
    arc((0, 0), 5, 0, pi / 2.0),
  ]
  for angle in [tau, pi] {
    let made = turn_about(xz, half, (0, 1), angle)
    check_volume("ball", made, 4.0 / 3.0 * pi * 125.0 * angle / tau)
    assert_eq(walls(made), [[1, 2]])
    let part = angle < tau
    assert_eq(
      made.origins.filter(o => o is StartCap).length(),
      if part {
        1
      } else {
        0
      },
    )
    assert_eq(
      made.origins.filter(o => o is EndCap).length(),
      if part {
        1
      } else {
        0
      },
    )
  }
  let apart = @primitives.revolve_region(
    xz,
    { outer: { segs: half, }, holes: [], },
    { x: 0, y: 0, },
    { x: 0, y: 1, },
    tau,
    join_arcs=false,
  )
  check_volume("two halves", apart, 4.0 / 3.0 * pi * 125.0)
  assert_eq(walls(apart).length(), 2)
}

///|
test "profiles that end on the axis along a curve have their volume" {
  let r = 3.0
  let quarter = (c, start) => arc(c, r, start, pi / 2.0)
  let sphere = 4.0 / 3.0 * pi * r * r * r
  let rod = pi * r * r * 14.0
  let shapes = [
    (
      "half slot",
      [
        line((0, 0), (20, 0)),
        quarter((17, 0), 0),
        line((17, r), (3, r)),
        quarter((3, 0), pi / 2.0),
      ],
      rod + sphere,
    ),
    (
      "quarter disc",
      [line((-r, 0), (0, 0)), line((0, 0), (0, r)), quarter((0, 0), pi / 2.0)],
      sphere / 2.0,
    ),
    (
      "bullet",
      [
        line((0, 0), (17, 0)),
        line((17, 0), (17, r)),
        line((17, r), (3, r)),
        quarter((3, 0), pi / 2.0),
      ],
      rod + sphere / 2.0,
    ),
    (
      "drill point",
      [
        line((0, 0), (20, 0)),
        line((20, 0), (20, r)),
        line((20, r), (3, r)),
        line((3, r), (0, 0)),
      ],
      pi * r * r * 18.0,
    ),
  ]
  let planes : Array[@values.Plane] = [
    { origin: at(0, 0, 0), x: at(1, 0, 0), y: at(0, 1, 0), },
    { origin: at(5, 7, 10), x: at(0, 1, 0), y: at(0, 0, 1), },
  ]
  for shape in shapes {
    let (name, segs, full) = shape
    for plane in planes {
      for turn in [pi / 2.0, pi, -pi, tau] {
        check_volume(
          "\{name} \{turn}",
          turn_about(plane, segs, (1, 0), turn),
          full * turn.abs() / tau,
        )
      }
    }
  }
}

///|
test "a curved end a hair past the axis goes onto it" {
  let r = 3.0
  let half = 2.0 / 3.0 * pi * r * r * r
  let xy : @values.Plane = {
    origin: at(0, 0, 0),
    x: at(1, 0, 0),
    y: at(0, 1, 0),
  }
  let disc = (past : Double, along : Double) => {
    let over = @det.asin(past / r)
    let end = (along - r * @det.cos(over), -past)
    [
      line(end, (along, 0)),
      line((along, 0), (along, r)),
      arc((along, 0), r, pi / 2.0, pi / 2.0 + over),
    ]
  }
  for past in [1.0e-8, 1.0e-6, 1.0e-5, 5.0e-5, 9.0e-5] {
    for along in [0.0, 1.0e3, 1.0e5] {
      for turn in [pi, tau] {
        let made = turn_about(xy, disc(past, along), (1, 0), turn)
        check_volume(
          "\{past} \{along} \{turn}",
          made,
          half * turn / tau,
          within=1.0e-4,
        )
      }
    }
  }
  for past in [1.5e-4, 2.0e-4, 0.01] {
    let said = refusal(() => turn_about(xy, disc(past, 0), (1, 0), tau))
    assert_true(said.contains("crosses the revolve axis"), msg=said)
  }
}

///|
test "a profile past the axis is refused with how far and where" {
  let rect = (left : Double, right : Double) => {
    polygon([(left, 0), (right, 0), (right, 20), (left, 20)]).segs
  }
  let ring = (x : Double, start : Double) => [arc((x, 5), 5, start, tau)]
  let rows = [
    (rect(-3, 10), "it reaches 3 mm past it, near (-3, 0)"),
    (rect(-0.0002, 10), "it reaches 0.0002 mm past it, near (-0.0002, 0)"),
    (rect(-10, 3), "it reaches 3 mm past it, near (3, 0)"),
    (ring(2, 0.3), "it reaches 3 mm past it, near (-2.999"),
    (
      ring(5.0 - 3.0e-7, pi),
      "it reaches under 0.000001 mm past it, near (0, 5)",
    ),
  ]
  for row in rows {
    for down in [1.0, -1.0] {
      let said = refusal(() => turn_about(xz, row.0, (0, down), tau))
      let want = "invalid input: the profile crosses the revolve axis: \{row.1}"
      assert_true(said.has_prefix(want), msg=said)
    }
  }
  check_volume(
    "on it",
    turn_about(xz, rect(-0.00005, 10), (0, 1), tau),
    pi * 100.0 * 20.0,
  )
}

///|
test "a hole a ten-thousandth wide far from the origin" {
  let far = at(100000, -200000, 50000)
  let down = (at(1, 0, 0), at(0, 0, -1))
  let along = (at(0, 1, 0), at(1, 0, 0))
  let rows = [
    (at(0, 0, 0), down, 0.0001),
    (at(12345.6, -789, 4321), down, 0.0001),
    (at(50000, 50000, 0), down, 0.00012),
    (at(50000, 50000, 0), along, 0.00012),
    (far, down, 0.0001),
    (far, along, 0.0003),
    (at(-200000, 100000, 7), down, 0.0001),
    (at(-200000, 100000, 7), along, 0.00015),
    (far, down, 0.001),
    (far, down, 0.01),
  ]
  let shapes : Array[(Array[(Double, Double)], Double, Double)] = [
    ([(0, 0), (15, 0), (0, -20)], 150, 5),
    ([(0, 0), (6, 0), (6, -9), (0, -9)], 54, 3),
  ]
  for shape in shapes {
    let (points, area, centroid) = shape
    for i, row in rows {
      let (origin, (x, y), radius) = row
      let outer = polygon(points.map(p => (p.0 + radius, p.1))).segs
      let made = turn_about({ origin, x, y, }, outer, (0, 1), tau)
      made.brep.validate_built()
      // measured at the origin: `tess.measure` does not end on so narrow a hole so far out
      let home = @geom.Matrix::translation(at(0, 0, 0) - origin)
      check_volume(
        "row \{i}",
        @primitives.transform(made, home),
        tau * (radius + centroid) * area,
      )
    }
  }
}

///|
test "turns just short of whole" {
  for degrees in [359.99, 359.995, 359.998, 359.999, 359.9999, 360.0] {
    let part = degrees / 360.0
    let ring = turn_about(
      upright,
      [arc((30, 0), 8, 0, tau)],
      (0, 1),
      degrees * pi / 180.0,
    )
    check_volume(
      "ring \{degrees}",
      ring,
      2.0 * pi * pi * 30.0 * 64.0 * part,
      within=1.0e-7,
    )
    assert_eq(ring.brep.faces.length(), if degrees < 359.99999 { 3 } else { 1 })
    let square = polygon([(22, -8), (38, -8), (38, 8), (22, 8)]).segs
    let made = turn_about(upright, square, (0, 1), degrees * pi / 180.0)
    check_volume(
      "square \{degrees}",
      made,
      tau * 30.0 * 256.0 * part,
      within=1.0e-7,
    )
  }
}

///|
test "a circle that touches the axis, wherever it starts" {
  for start in [0.0, pi / 2.0, pi, 1.234] {
    for sweep in [tau, -tau] {
      for turn in [0.25, 0.5, 0.75, 1.0] {
        let made = turn_about(
          upright,
          [arc((5, 0), 5, start, sweep)],
          (0, 1),
          turn * tau,
        )
        check_volume("\{start} \{turn}", made, turn * tau * 5.0 * pi * 25.0)
        assert_eq(made.brep.faces.length(), if turn < 1.0 { 3 } else { 1 })
      }
    }
  }
}

///|
test "round walls face out however the profile runs" {
  let profile : Array[(Double, Double)] = [
    (8, 0),
    (30, 0),
    (30, 22),
    (18, 22),
    (18, 10),
    (8, 10),
  ]
  for row in [(360.0, 1.0), (180, 1), (90, 1.0e-3), (270, 1.0e3)] {
    let (degrees, scale) = row
    let points = profile.map(p => (p.0 * scale, p.1 * scale))
    for list in [points, points.rev()] {
      let made = turn_about(
        upright,
        polygon(list).segs,
        (0, 1),
        degrees * pi / 180.0,
      )
      let volume = degrees * pi / 180.0 * 7636.0 * scale * scale * scale
      check_volume("\{degrees} \{scale}", made, volume)
      let cylinders = made.brep.faces.filter(f => f.surface is Cylinder(..))
      assert_eq(cylinders.length(), 3)
    }
  }
  // a half disc and a quarter disc, wound either way, three quarters round
  let down = [arc((14, 0), 14, pi / 2.0, -pi), line((14, -14), (14, 14))]
  let up = [arc((14, 0), 14, -pi / 2.0, pi), line((14, 14), (14, -14))]
  for segs in [down, up] {
    let centroid = 14.0 + 56.0 / (3.0 * pi)
    let made = turn_about(upright, segs, (0, 1), 1.5 * pi)
    check_volume("torus", made, pi * 98.0 * centroid * 1.5 * pi)
    assert_true(surface_kinds(made.brep).contains("torus"))
  }
  let corner = [
    line((0, 0), (3, 0)),
    arc((0, 0), 3, 0, pi / 2.0),
    line((0, 3), (0, 0)),
  ]
  let ball = turn_about(upright, corner, (0, 1), 1.5 * pi)
  check_volume("sphere", ball, 2.0 / 3.0 * pi * 27.0 * 0.75)
  assert_true(surface_kinds(ball.brep).contains("sphere"))
}

///|
test "holes in a turned profile" {
  let outer = polygon([(5, 0), (15, 0), (15, 10), (5, 10)])
  let region : @values.Region2 = {
    outer,
    holes: [circle(7, 7, 1), circle(12, 4, 2.5)],
  }
  let area_by_radius = 1000.0 - 7.0 * pi - 12.0 * 6.25 * pi
  for angle in [tau, 1.0, -2.0] {
    let made = @primitives.revolve_region(
      upright,
      region,
      { x: 0, y: 0, },
      { x: 0, y: 1, },
      angle,
    )
    check_volume("\{angle}", made, area_by_radius * angle.abs())
    // a whole turn leaves the holes as hollows of their own
    assert_eq(made.brep.shells.length(), if angle == tau { 3 } else { 1 })
    for l in [1, 2] {
      let walls = made.origins.filter(o => {
        o is Segment(loop_~, segments=[0]) && loop_ == l
      })
      assert_eq(walls.length(), 1)
    }
  }
}

///|
/// A positive angle turns towards the plane's normal, from `start` on.
test "which way a part turn goes" {
  let xy : @values.Plane = {
    origin: at(0, 0, 0),
    x: at(1, 0, 0),
    y: at(0, 1, 0),
  }
  let region : @values.Region2 = {
    outer: polygon([(5, 0), (6, 0), (6, 1), (5, 1)]),
    holes: [],
  }
  for down in [1.0, -1.0] {
    let turn = (angle, start) => {
      let made = @primitives.revolve_region(
        xy,
        region,
        { x: 0, y: 0, },
        { x: 0, y: down, },
        angle,
        start~,
      )
      made.brep.vertices.map(v => v.point)
    }
    assert_true(
      turn(pi / 2.0, 0).iter().all(p => p.z >= -1.0e-9 && p.x >= -1.0e-9),
    )
    assert_true(
      turn(-pi / 2.0, 0).iter().all(p => p.z <= 1.0e-9 && p.x >= -1.0e-9),
    )
    assert_true(
      turn(pi / 2.0, pi / 2.0).iter().all(p => p.z >= -1.0e-9 && p.x <= 1.0e-9),
    )
  }
}

///|
test "revolves refuse what the original refuses" {
  let nan = @double.not_a_number
  let square = polygon([(5, 0), (9, 0), (9, 4), (5, 4)]).segs
  let say = (segs, axis, angle) => {
    refusal(() => turn_about(xz, segs, axis, angle))
  }
  assert_eq(say(square, (0, 1), 0), "invalid input: revolve angle is zero")
  assert_eq(say(square, (0, 1), nan), "invalid input: angle = NaN")
  assert_eq(
    say(square, (0, 0), 1),
    "invalid input: revolve axis has no direction",
  )
  assert_eq(say([], (0, 1), 1), "invalid input: profile has no area")
  assert_eq(
    say([line((0, 0), (1, 0)), line((1, 0), (0, 0))], (0, 1), 1),
    "invalid input: profile has no area",
  )
  assert_true(
    say([line((nan, 0), (1, 0)), line((1, 0), (0, 5))], (0, 1), 1) != "made",
  )
  let bent : @values.Seg2 = Cubic(
    p0={ x: 5, y: 0, },
    p1={ x: 7, y: 1, },
    p2={ x: 7, y: 3, },
    p3={ x: 5, y: 4, },
  )
  // no longer refused: half the integral of (5 + 6 t (1 - t))^2 - 25 along the axis
  check_volume(
    "bent",
    turn_about(xz, [bent, line((5, 4), (5, 0))], (0, 1), 1),
    1.5 * (10.0 + 156.0 / 30.0 + 72.0 / 140.0),
  )
  // open, tangled or bare profiles are refused or made, never a crash
  let odd = [
    [line((5, 0), (9, 0)), line((9, 0), (9, 4))],
    polygon([(5, 0), (9, 4), (9, 0), (5, 6)]).segs,
    [arc((9, 0), 2, 0, 3)],
    [arc((9, 0), 2, 0, 40)],
    [arc((9, 0), 1.0e300, 0, tau)],
    [arc((1.0e300, 0), 1, 0, tau)],
    polygon([(1.0e200, 0), (1.0e201, 0), (1.0e201, 1.0e200)]).segs,
  ]
  for segs in odd {
    for angle in [tau, 1.0, -3.0, 1.0e6] {
      ignore(say(segs, (0, 1), angle))
    }
  }
}

///|
fn scaled(x : Double, y : Double, z : Double) -> @geom.Matrix {
  @geom.Matrix::of_axes(at(x, 0, 0), at(0, y, 0), at(0, 0, z), at(1, 2, 3))
}

///|
test "a long box mirrored measures as its source" {
  let across = mirror(at(0, 0, 0), at(1, 0, 0))
  let rows = [
    (at(100, 0, 0), at(50, 500, 50)),
    (at(100, 0, 0), at(50, 900, 50)),
    (at(3000, -450, 0), at(50, 1100, 50)),
    (at(100, 0, 0), at(2000, 50, 50)),
    (at(100, 0, 0), at(50, 50, 2000)),
  ]
  for row in rows {
    let made = @primitives.transform(@primitives.make_box(row.0, row.1), across)
    assert_true(
      made.brep.edges.iter().all(e => e.curve is Line(..) && e.nurbs is None),
    )
    check_volume("mirrored", made, row.1.x * row.1.y * row.1.z)
    let (lo, hi) = (row.0, row.0 + row.1)
    for v in made.brep.vertices {
      let p = v.point
      assert_true(p.x >= -hi.x - 1.0e-9 && p.x <= -lo.x + 1.0e-9)
      assert_true(p.y >= lo.y - 1.0e-9 && p.y <= hi.y + 1.0e-9)
    }
  }
}

///|
test "a mirrored cylinder keeps its circles" {
  let body = @primitives.make_cylinder(at(50, 0, 0), z_axis, 10, 100)
  let made = @primitives.transform(body, mirror(at(0, 0, 0), at(1, 0, 0)))
  let mut circles = 0
  for e in made.brep.edges {
    match e.curve {
      Line(..) => ()
      Circle(frame~, radius~) => {
        circles += 1
        assert_true((radius - 10.0).abs() < 1.0e-12)
        assert_true(
          (frame.origin.x + 50.0).abs() < 1.0e-12 &&
          frame.origin.y.abs() < 1.0e-12,
        )
      }
      _ => fail("a curved edge of the mirrored cylinder is not a circle")
    }
  }
  assert_eq(circles, 2)
  check_volume("mirrored", made, pi * 100.0 * 100.0)
}

///|
test "a box scaled or sheared keeps its planes" {
  let cube = @primitives.make_box(at(0, 0, 0), at(10, 10, 10))
  let shear = @geom.Matrix::of_axes(
    at(1, 0, 0),
    at(0.5, 1, 0),
    at(0, 0, 2),
    at(0, 0, 0),
  )
  let rows = [
    (scaled(2, 3, 0.5), 3000.0),
    (scaled(1, 1, 1.0001), 1000.1),
    (shear, 2000.0),
    (scaled(-2, 1, 1), 2000.0),
  ]
  for row in rows {
    let made = @primitives.transform(cube, row.0)
    assert_true(surface_kinds(made.brep).iter().all(k => k == "plane"))
    check_volume("box", made, row.1)
  }
}

///|
/// Every round body under a mirror, an even scale and an uneven one: its volume, its centre and
/// its kinds of face.
test "round bodies moved every way" {
  let square : @values.Region2 = {
    outer: polygon([(5, 0), (15, 0), (15, 10), (5, 10)]),
    holes: [circle(10, 5, 2)],
  }
  let part = @primitives.revolve_region(
    upright,
    square,
    { x: 0, y: 0, },
    { x: 0, y: 1, },
    4,
  )
  let bodies = [
    @primitives.make_cylinder(at(1, 2, 3), at(0, 0.6, 0.8), 3, 7),
    @primitives.make_cone(at(1, 2, 3), at(1, 0, 0), 3, 0, 7),
    @primitives.make_cone(at(1, 2, 3), at(1, 2, 2), 3, 5, 7),
    @primitives.make_sphere(at(1, 2, 3), 4),
    @primitives.make_torus(at(1, 2, 3), 7, 2),
    part,
  ]
  let third = 1.0 / 3.0
  let maps = [
    (mirror(at(5, 0, 2), z_axis), 1.0, true),
    (mirror(at(5, 1, 0), at(third, 2.0 * third, -2.0 * third)), 1.0, true),
    (scaled(2.5, 2.5, 2.5), 15.625, true),
    (scaled(0.01, 0.01, 0.01), 1.0e-6, true),
    (scaled(2.5, -2.5, 2.5), 15.625, true),
    (scaled(2, 3, 0.5), 3.0, false),
    (scaled(-2, 1, 1), 2.0, false),
  ]
  for i, body in bodies {
    let own = @tess.measure(body.brep)
    for j, row in maps {
      let (map, factor, round) = row
      let made = @primitives.transform(body, map)
      check_volume("body \{i} map \{j}", made, own.volume * factor)
      let centre = @tess.measure(made.brep).centre
      assert_true(near(centre, map.apply_point(own.centre), 1.0e-9))
      let kinds = surface_kinds(made.brep)
      let before = surface_kinds(body.brep)
      for k in ["cylinder", "cone", "sphere", "torus"] {
        let count = (list : Array[String]) => list.filter(x => x == k).length()
        assert_eq(count(kinds), if round { count(before) } else { 0 })
      }
    }
  }
}

///|
/// A mirror image numbers the faces again; each keeps its own name.
test "faces keep their names in a mirror" {
  let cube = @primitives.make_box(at(1, 2, 3), at(3, 4, 5))
  let made = @primitives.transform(cube, mirror(at(0, 0, 0), at(1, 0, 0)))
  for i, f in made.brep.faces {
    guard f.surface is Plane(origin~, ..) else { fail("not flat") }
    match made.origins[i] {
      Named("+x") => assert_eq(origin.x, -4)
      Named("-x") => assert_eq(origin.x, -1)
      Named("+y") => assert_eq(origin.y, 6)
      Named("-y") => assert_eq(origin.y, 2)
      Named("+z") => assert_eq(origin.z, 8)
      Named("-z") => assert_eq(origin.z, 3)
      _ => fail("no side's name")
    }
  }
}

///|
test "matrices that are no placement are refused" {
  let cube = @primitives.make_box(at(1, 2, 3), at(3, 4, 5))
  let rod = @primitives.make_cylinder(at(1, 2, 3), z_axis, 3, 4)
  let nan = @double.not_a_number
  for body in [cube, rod] {
    let say = (m : @geom.Matrix) => {
      refusal(() => @primitives.transform(body, m))
    }
    assert_eq(say(scaled(nan, 1, 1)), "invalid input: non-finite transform")
    assert_eq(
      say(scaled(1, @double.infinity, 1)),
      "invalid input: non-finite transform",
    )
    assert_true(say(scaled(0, 1, 1)) != "made")
    assert_true(say(scaled(0, 0, 0)) != "made")
    assert_true(say(scaled(1.0e300, 1.0e300, 1.0e300)) != "made")
  }
  let still = try
    @primitives.motion(at(0, 0, 0), at(0, 0, 0), at(0, 0, 0), 1)
  catch {
    e => e.message()
  } noraise {
    _ => "made"
  }
  assert_eq(still, "invalid input: rotation axis")
}
