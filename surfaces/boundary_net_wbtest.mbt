// The original's tests of boundary surfaces (crates/kernel-solidcore/src/boundary_network.rs).
// SMLib's check of a result is left out; every body here has passed `validate_built`. Areas are
// this port's own measure of the face, where the original also meshes it. The kernel's own errors
// (a session's panic, a face the kernel refuses) have no counterpart here.

///|
fn on_sketch(
  label : String,
  plane : @values.Plane,
  segs : Array[@values.Seg2],
) -> BoundaryCurve {
  { label, source: Sketch(plane, segs), continuity: 0, strength: 1.0, }
}

///|
fn line3(label : String, a : @values.Vec3, b : @values.Vec3) -> BoundaryCurve {
  { label, source: Points([a, b]), continuity: 0, strength: 1.0, }
}

///|
fn on_edge(
  label : String,
  body : @brep.Brep,
  at : @values.Vec3,
  continuity~ : Int32 = 0,
  strength~ : Double = 1.0,
) -> BoundaryCurve {
  { label, source: Edges(body, [at]), continuity, strength, }
}

///|
fn at_point(label : String, p : @values.Vec3) -> BoundaryCurve {
  { label, source: Point(p), continuity: 0, strength: 1.0, }
}

///|
fn xy_at(z : Double) -> @values.Plane {
  { origin: v3(0, 0, z), x: v3(1, 0, 0), y: v3(0, 1, 0), }
}

///|
/// The plane `x` along the first axis, its own axes y and z.
fn yz_at(x : Double) -> @values.Plane {
  { origin: v3(x, 0, 0), x: v3(0, 1, 0), y: v3(0, 0, 1), }
}

///|
fn seg_line(a : (Double, Double), b : (Double, Double)) -> @values.Seg2 {
  Line(a=v2(a.0, a.1), b=v2(b.0, b.1))
}

///|
fn seg_arc(
  center : (Double, Double),
  radius : Double,
  start : Double,
  sweep : Double,
) -> @values.Seg2 {
  Arc(center=v2(center.0, center.1), radius~, start~, sweep~)
}

///|
fn full_circle(radius : Double, start : Double) -> @values.Seg2 {
  seg_arc((0.0, 0.0), radius, start, 2.0 * PI)
}

///|
fn polygon_patch(points : Array[(Double, Double)]) -> @brep.Brep raise {
  let n = points.length()
  patch(xy_at(0.0), {
    outer: {
      segs: Array::makei(n, i => seg_line(points[i], points[(i + 1) % n])),
    },
    holes: [],
  }).body
}

///|
/// The square [0, 10] x [-10, 0] in the plane z = 0.
fn flat_square() -> @brep.Brep raise {
  polygon_patch([(0.0, -10.0), (10.0, -10.0), (10.0, 0.0), (0.0, 0.0)])
}

///|
fn whole_area(body : @brep.Brep) -> Double raise {
  let mut sum = 0.0
  for i in 0..<body.faces.length() {
    sum += @tess.face_area(body, i)
  }
  sum
}

///|
fn widest(body : @brep.Brep) -> Double {
  body.edges.iter().fold(init=0.0, (t, e) => fmax(t, e.tolerance))
}

///|
fn open_edges(body : @brep.Brep) -> Int32 {
  body.edges.filter(e => e.uses.length() == 1).length()
}

///|
/// The face's points at even steps of its parameters.
fn grid_of(body : @brep.Brep, k : Int32) -> Array[@values.Vec3] raise {
  let s = body.faces[0].surface
  let ((u0, u1), (v0, v1)) = body.faces[0].domain
  let out = []
  for i in 0..<=k {
    for j in 0..<=k {
      let (x, y) = (
        i.to_double() / k.to_double(),
        j.to_double() / k.to_double(),
      )
      out.push(surface_at(s, u0 + (u1 - u0) * x, v0 + (v1 - v0) * y).0)
    }
  }
  out
}

///|
fn off_face(s : @brep.Surface, p : @values.Vec3) -> Double raise {
  guard Finder::of(s).nearest(p) is Some((_, d)) else { fail("no nearest") }
  d
}

///|
/// The angle between the normals of two surfaces at a point of both, in degrees.
fn normals_apart(
  a : @brep.Surface,
  b : @brep.Surface,
  p : @values.Vec3,
) -> Double raise {
  let normal = (s : @brep.Surface) => {
    guard Finder::of(s).nearest(p) is Some((uv, _)) else { fail("no nearest") }
    let (_, su, sv) = surface_at(s, uv.x, uv.y)
    unit_of(su.cross(sv))
  }
  let (m, n) = (normal(a), normal(b))
  @det.atan2(m.cross(n).len(), m.dot(n).abs()) * 180.0 / PI
}

///|
fn why_not(u : Array[BoundaryCurve], v : Array[BoundaryCurve]) -> String raise {
  try boundary_surface(u, v) catch {
    Refused(why) => why
    e => fail("\{e}")
  } noraise {
    _ => fail("built")
  }
}

///|
fn label_in(
  u : Array[String],
  v : Array[String],
) -> (@network.CurveId) -> String {
  id => (if id.family is U { u } else { v }).get(id.index).unwrap_or("a curve")
}

///|
fn u_id(index : Int32) -> @network.CurveId {
  { family: U, index, }
}

///|
fn v_id(index : Int32) -> @network.CurveId {
  { family: V, index, }
}

///|
fn words_of(
  r : @network.Refusal,
  label : (@network.CurveId) -> String,
) -> String {
  match bnet_refusal(r, label) {
    Refused(why) => why
    e => e.to_string()
  }
}

///|
test "a curve leaning off a face is described" {
  let label = label_in(["U1"], ["V1"])
  let lean = (strength : Double) => {
    words_of(
      LeansOffFace(curve=v_id(0), boundary=u_id(0), degrees=0.5, strength~),
      label,
    )
  }
  for strength in [1.0, 0.5] {
    assert_eq(
      lean(strength),
      "V1 leaves the face of U1 at 0.50° where it meets it: make V1 tangent to the face there, or set U1 to Position",
    )
  }
  assert_eq(
    lean(2.0),
    "V1 leaves the face of U1 at 0.50° where it meets it: make V1 tangent to the face there, lower the tangent strength of U1 from 2 toward 1, or set U1 to Position",
  )
}

///|
test "a strength that folds is described" {
  let label = label_in(["U1"], [])
  for
    c in [
      (3.0, 1.9998, "1.9"),
      (3.0, 2.0, "1.9"),
      (2.1, 2.0074, "2"),
      (3.0, 3.0, "2.9"),
      (2.0, 1.3611, "1.3"),
    ] {
    let (strength, largest, shown) = c
    assert_eq(
      words_of(StrengthFolds(curve=u_id(0), strength~, largest~), label),
      "U1: a tangent strength of \{strength} would fold the surface; try a lower strength, about \{shown}",
    )
  }
  for c in [(3.0, 1.0, "1"), (2.5, 2.4375, "2.4"), (3.0, 2.0, "2")] {
    let (strength, largest, shown) = c
    assert_eq(
      words_of(StrengthNotProved(curve=u_id(0), strength~, largest~), label),
      "U1: a tangent strength of \{strength} could not be shown to keep the surface from folding; try a lower strength, about \{shown}",
    )
  }
}

///|
test "closed curve refusals are described" {
  let label = label_in(["R1", "U2"], ["M1"])
  assert_eq(
    words_of(ClosedBothWays(u=u_id(0), v=v_id(0)), label),
    "not supported yet: R1 and M1 are both closed: closed curves in both directions (a surface closed both ways round, as a torus is)",
  )
  assert_eq(
    words_of(ClosedAndOpen(closed=u_id(0), open=u_id(1)), label),
    "R1 is closed and U2 is open: the curves of one direction are all closed (rings round a tube) or all open",
  )
}

///|
test "source refusals name the curve" {
  let text = (label, why, edges) => {
    match bnet_source_refusal(label, why, edges) {
      Refused(why) => why
      e => e.to_string()
    }
  }
  assert_eq(text("s", BnetSource::NotEvaluated, false), "s can't be evaluated")
  assert_eq(
    text("e", BnetSource::NotEvaluated, true),
    "e: an edge can't be evaluated",
  )
  assert_eq(text("e", BnetSource::Unreadable("why"), true), "e: why")
  assert_eq(
    text("p", BnetSource::NotFollowed("why"), false),
    "p can't be followed smoothly: why",
  )
}

///|
test "numbers are written as the original writes them" {
  assert_eq(bnet_fixed(1.23456, 4), "1.2346")
  assert_eq(bnet_fixed(-0.05, 1), "-0.1")
  assert_eq(bnet_fixed(12.0, 3), "12.000")
  assert_eq(bnet_scientific(1.234e-4), "1.23e-4")
  assert_eq(bnet_scientific(9.999e-5), "1.00e-4")
  assert_eq(bnet_scientific(25.0), "2.50e1")
  assert_eq(bnet_point(v3(-0.00001, 1.23456, 20.0)), "(0, 1.235, 20)")
}

///|
test "a Coons patch of lines is a hyperbolic paraboloid" {
  let p = (x : Double, y : Double) => v3(x, y, x * y / 10.0)
  let made = boundary_surface(
    [line3("u0", p(0, 0), p(10, 0)), line3("u1", p(0, 10), p(10, 10))],
    [line3("v0", p(0, 0), p(0, 10)), line3("v1", p(10, 0), p(10, 10))],
  )
  assert_eq(made.body.faces.length(), 1)
  assert_eq(open_edges(made.body), 4)
  for q in grid_of(made.body, 10) {
    assert_true((q.z - q.x * q.y / 10.0).abs() < 1.0e-9)
  }
}

///|
/// Two half circles of radius 5 facing away from each other, joined by lines.
fn stadium() -> (Array[@values.Seg2], Array[@values.Seg2]) {
  (
    [seg_arc((5.0, 0.0), 5.0, PI, PI), seg_arc((5.0, 8.0), 5.0, PI, -PI)],
    [seg_line((0.0, 0.0), (0.0, 8.0)), seg_line((10.0, 0.0), (10.0, 8.0))],
  )
}

///|
test "a stadium is its flat face" {
  let pl = xy_at(3.0)
  let (u, v) = stadium()
  let made = boundary_surface(
    [on_sketch("low", pl, [u[0]]), on_sketch("high", pl, [u[1]])],
    [on_sketch("left", pl, [v[0]]), on_sketch("right", pl, [v[1]])],
  )
  assert_eq(made.body.faces.length(), 1)
  for q in grid_of(made.body, 8) {
    assert_true((q.z - 3.0).abs() < 1.0e-9)
  }
  let area = whole_area(made.body)
  assert_true((area - (80.0 + 25.0 * PI)).abs() < 0.25)
}

///|
fn network_patch(
  pl : @values.Plane,
  u : Array[@values.Seg2],
  v : Array[@values.Seg2],
) -> (@brep.Brep, @network.NetSurface) raise {
  let net = (s : @values.Seg2) => on_sketch("", pl, [s]).input().curve
  let (s, _) = @network.network_surface(u.map(net), v.map(net), {
    cross: BNET_CROSS,
    fit: BNET_FIT,
  })
  (bnet_face(s, [], [], None).0.body, s)
}

///|
test "a circle of four tangent arcs is its flat disc" {
  let pl = xy_at(2.0)
  let q = (k : Double) => seg_arc((0.0, 0.0), 50.0, k * PI / 2.0, PI / 2.0)
  let disc = boundary_surface(
      [on_sketch("a1", pl, [q(0)]), on_sketch("a3", pl, [q(2)])],
      [on_sketch("a2", pl, [q(1)]), on_sketch("a4", pl, [q(3)])],
    ).body
  assert_eq(disc.edges.length(), 4)
  let area = whole_area(disc)
  assert_true((area - 2500.0 * PI).abs() < 2.2)
  for q in grid_of(disc, 4) {
    assert_true((q.z - 2.0).abs() < 1.0e-12)
  }
  // the same corners joined by lines: the network's own patch
  let (p, n) = (50.0, -50.0)
  let u = [seg_line((p, 0.0), (0.0, p)), seg_line((n, 0.0), (0.0, n))]
  let v = [seg_line((0.0, p), (n, 0.0)), seg_line((0.0, n), (p, 0.0))]
  let square = boundary_surface(
      u.map(s => on_sketch("u", pl, [s])),
      v.map(s => on_sketch("v", pl, [s])),
    ).body
  assert_true((whole_area(square) - 5000.0).abs() < 5.0e-3)
  assert_true(square.faces == network_patch(pl, u, v).0.faces)
}

///|
test "a three sided loop with a tangent corner is its flat face" {
  let pl = xy_at(0.0)
  let made = boundary_surface(
    [
      on_sketch("low", pl, [seg_arc((5.0, 0.0), 5.0, PI, PI)]),
      at_point("apex", v3(10, 8, 0)),
    ],
    [
      on_sketch("back", pl, [seg_line((10.0, 8.0), (0.0, 0.0))]),
      on_sketch("up", pl, [seg_line((10.0, 0.0), (10.0, 8.0))]),
    ],
  )
  assert_true((whole_area(made.body) - (40.0 + 12.5 * PI)).abs() < 0.25)
}

///|
test "a circle with a curve inside is refused at a corner" {
  let pl = xy_at(0.0)
  let q = (k : Double) => seg_arc((0.0, 0.0), 50.0, k * PI / 2.0, PI / 2.0)
  let h = 50.0 / 2.0.sqrt()
  let m = why_not(
    [
      on_sketch("a1", pl, [q(0)]),
      on_sketch("across", pl, [seg_line((-h, h), (h, -h))]),
      on_sketch("a3", pl, [q(2)]),
    ],
    [on_sketch("a2", pl, [q(1)]), on_sketch("a4", pl, [q(3)])],
  )
  let named = [
    ("a1", "a2", "(0.000, 50.000, 0.000)"),
    ("a2", "a3", "(-50.000, 0.000, 0.000)"),
    ("a3", "a4", "(0.000, -50.000, 0.000)"),
    ("a4", "a1", "(50.000, 0.000, 0.000)"),
  ]
  assert_true(
    named.any(c => m.contains(c.0) && m.contains(c.1) && m.contains(c.2)),
  )
}

///|
test "a loop out of plane with tangent corners is refused at a corner" {
  let rise = seg_arc((0.0, 8.0), 8.0, -PI / 2.0, PI / 2.0)
  let m = why_not(
    [
      on_sketch("low", xy_at(0.0), [seg_arc((5.0, 0.0), 5.0, PI, PI)]),
      line3("top", v3(0, 8, 8), v3(10, 8, 8)),
    ],
    [
      on_sketch("left", yz_at(0.0), [rise]),
      on_sketch("right", yz_at(10.0), [rise]),
    ],
  )
  assert_true(
    m.contains("meet tangent to each other at") && m.contains("Patch"),
  )
  let named = [
    ("low", "left", "(0.000, 0.000, 0.000)"),
    ("low", "right", "(10.000, 0.000, 0.000)"),
  ]
  assert_true(
    named.any(c => m.contains(c.0) && m.contains(c.1) && m.contains(c.2)),
  )
}

///|
test "a network patch with flat corners measures its own area" {
  let (u, v) = stadium()
  let (body, s) = network_patch(xy_at(3.0), u, v)
  assert_true(bnet_flat_corner(s) is Some(_))
  assert_true((whole_area(body) - (80.0 + 25.0 * PI)).abs() < 0.25)
}

///|
test "a three sided patch is one face with three edges" {
  let pl = xy_at(0.0)
  let arc = on_sketch("arc", pl, [seg_arc((0.0, 0.0), 10.0, 0.0, PI / 2.0)])
  let made = boundary_surface([arc, at_point("centre", v3(0, 0, 0))], [
    on_sketch("x", pl, [seg_line((0.0, 0.0), (10.0, 0.0))]),
    on_sketch("y", pl, [seg_line((0.0, 10.0), (0.0, 0.0))]),
  ])
  assert_eq(made.body.edges.length(), 3)
  assert_true((whole_area(made.body) - PI * 25.0).abs() < 0.2)
  assert_eq(
    why_not([arc, at_point("nan", v3(@double.not_a_number, 0, 0))], []),
    "nan is not a finite point",
  )
}

///|
test "two curves meeting at both ends are a lens" {
  let (r, half) = (10.0, 6.0)
  let h = (r * r - half * half).sqrt()
  let theta = @det.asin(half / r)
  let pl = xy_at(0.0)
  let made = boundary_surface(
    [
      on_sketch("up", pl, [
        seg_arc((0.0, -h), r, PI / 2.0 + theta, -2.0 * theta),
      ]),
      on_sketch("down", pl, [
        seg_arc((0.0, h), r, -PI / 2.0 - theta, 2.0 * theta),
      ]),
    ],
    [],
  )
  assert_eq(made.body.edges.length(), 2)
  let want = 2.0 * (r * r * theta - half * h)
  assert_true((whole_area(made.body) - want).abs() < 0.25)
}

///|
test "smooth spline sections with a tight bend loft" {
  let sections = [
    (
      0.0,
      [
        v2(40.0, 1200.0),
        v2(45.373332545769244, -62.868622627622926),
        v2(17.293450399707694, -155.24526595568008),
        v2(0.0, -160.0),
      ],
    ),
    (
      3000.0,
      [
        v2(0.0, -524.378317598476),
        v2(638.6560651833474, -421.88139234818084),
        v2(926.5359184238416, -145.54937416764426),
        v2(1187.1799350211795, 1200.0),
      ],
    ),
    (
      10000.0,
      [
        v2(0.0, 0.0),
        v2(1377.2647194380875, 394.8316231623623),
        v2(1500.0, 1200.0),
      ],
    ),
  ]
  let curves = sections.mapi((i, s) => {
    on_sketch("U\{i + 1}", yz_at(s.0), @fit.fit_beziers(s.1))
  })
  let made = boundary_surface(curves, [])
  assert_eq(made.body.faces.length(), 1)
  let finder = Finder::of(made.body.faces[0].surface)
  for c in curves {
    guard c.source is Sketch(pl, segs) else { continue }
    for seg in segs {
      guard seg is Cubic(p0~, p1~, p2~, p3~) else { fail("no cubic") }
      for k in 0..<=20 {
        let t = k.to_double() / 20.0
        let s = 1.0 - t
        let q = p0.scale(s * s * s) +
          p1.scale(3.0 * s * s * t) +
          p2.scale(3.0 * s * t * t) +
          p3.scale(t * t * t)
        guard finder.nearest(pl.to_world(q)) is Some((_, d)) else {
          fail("no nearest")
        }
        assert_true(d < 10.0 * BNET_FIT)
      }
    }
  }
}

///|
test "a tangent strength reaches the network" {
  let base = flat_square()
  let edge = (continuity, strength) => {
    on_edge("edge", base, v3(5, 0, 0), continuity~, strength~)
  }
  let far = line3("far", v3(0, 10, 5), v3(10, 10, 5))
  for strength in [0.5, 2.0] {
    let s = boundary_surface([edge(1, strength), far], []).body.faces[0].surface
    let (mid, _, _) = surface_at(s, 0.5, 0.5)
    let want = strength * 125.0.sqrt() / 4.0 + 2.5
    assert_true((mid.y - want).abs() < 1.0e-9 && (mid.z - 1.25).abs() < 1.0e-9)
    for k in 0..<=10 {
      assert_true(
        normals_apart(base.faces[0].surface, s, v3(k.to_double(), 0, 0)) < 0.1,
      )
    }
  }
  assert_eq(
    why_not([edge(1, 5.0), far], []),
    "edge: the tangent strength must be a number from 0.1 to 3, not 5",
  )
  assert_eq(
    why_not([edge(0, 0.5), far], []),
    "edge: a tangent strength applies only to a curve with G1 or G2",
  )
  let flat = line3("flat", v3(0, 10, 0), v3(10, 10, 0))
  assert_eq(
    why_not([edge(1, 3.0), flat], []),
    "edge: a tangent strength of 3 would fold the surface; try a lower strength, about 1.9",
  )
  boundary_surface([edge(1, 1.9), flat], []) |> ignore
}

///|
test "g1 meets the sheet tangent" {
  let base = flat_square()
  let sb = base.faces[0].surface
  let edge = continuity => on_edge("edge", base, v3(5, 0, 0), continuity~)
  let far = line3("far", v3(0, 10, 5), v3(10, 10, 5))
  let loft = boundary_surface([edge(1), far], []).body.faces[0].surface
  let plain = boundary_surface([edge(0), far], []).body.faces[0].surface
  for k in 0..<=10 {
    assert_true(normals_apart(sb, loft, v3(k.to_double(), 0, 0)) < 0.1)
  }
  assert_true(normals_apart(sb, plain, v3(5, 0, 0)) > 10.0)
  // arcs from the edge, tangent to the sheet, up to the far line
  let arc = seg_arc((0.0, 12.5), 12.5, -PI / 2.0, 0.9272952180016122)
  let patch = boundary_surface([edge(1), far], [
      on_sketch("left", yz_at(0.0), [arc]),
      on_sketch("right", yz_at(10.0), [arc]),
    ]).body
  for k in 0..<=10 {
    assert_true(
      normals_apart(sb, patch.faces[0].surface, v3(k.to_double(), 0, 0)) < 0.1,
    )
  }
  let joined = boundary_join(base, patch).body
  assert_eq(joined.faces.length(), 2)
  let apart = boundary_surface(
      [far, line3("other", v3(0, 20, 5), v3(10, 20, 5))],
      [],
    ).body
  let refused = try boundary_join(base, apart) catch {
    Refused(why) => why
    e => e.to_string()
  } noraise {
    _ => "joined"
  }
  assert_eq(refused, "the surface shares no edge with the body it joins")
}

///|
test "tangent on a curve and a cross curve that meet at a corner" {
  let sheet = polygon_patch([
    (0.0, 0.0),
    (40.0, 0.0),
    (40.0, 20.0),
    (20.0, 20.0),
    (20.0, 40.0),
    (0.0, 40.0),
  ])
  let body = boundary_surface(
      [
        on_edge("notch", sheet, v3(30, 20, 0), continuity=1),
        line3("top", v3(20, 40, 0), v3(40, 40, 0)),
      ],
      [
        on_edge("notch", sheet, v3(20, 30, 0), continuity=1),
        line3("side", v3(40, 20, 0), v3(40, 40, 0)),
      ],
    ).body
  let mut lo = (@double.infinity, @double.infinity)
  let mut hi = (0.0, 0.0)
  for q in grid_of(body, 10) {
    assert_true(q.z.abs() < 1.0e-9)
    lo = (fmin(lo.0, q.x), fmin(lo.1, q.y))
    hi = (fmax(hi.0, q.x), fmax(hi.1, q.y))
  }
  assert_true((lo.0 - 20.0).abs() < 1.0e-6 && (lo.1 - 20.0).abs() < 1.0e-6)
  assert_true((hi.0 - 40.0).abs() < 1.0e-6 && (hi.1 - 40.0).abs() < 1.0e-6)
  for k in 0..<=10 {
    let t = 20.0 + 2.0 * k.to_double()
    for p in [v3(t, 20, 0), v3(20, t, 0)] {
      assert_true(
        normals_apart(sheet.faces[0].surface, body.faces[0].surface, p) < 0.01,
      )
    }
  }
}

///|
/// The normal curvature of the surface at `p` along `w`, about the normal `n`.
fn bend_along(
  s : @brep.Surface,
  uv : @values.Vec2,
  w : @values.Vec3,
  n : @values.Vec3,
) -> Double raise {
  let d = fill_partials(s, uv, 2)
  let size = FILL_MAX_ORDER + 1
  let (su, sv) = (d[size], d[1])
  let (e, f, g) = (su.dot(su), su.dot(sv), sv.dot(sv))
  let (l, m, k) = (d[2 * size].dot(n), d[size + 1].dot(n), d[2].dot(n))
  let (p, q) = (w.dot(su), w.dot(sv))
  let det = e * g - f * f
  let (a, b) = ((p * g - q * f) / det, (q * e - p * f) / det)
  (l * a * a + 2.0 * m * a * b + k * b * b) /
  (e * a * a + 2.0 * f * a * b + g * b * b)
}

///|
test "g2 matches a cylinder across its edge" {
  let r = 10.0
  let cyl = extrude_sheet(
      yz_at(0.0),
      [[seg_arc((0.0, 0.0), r, -PI / 2.0, PI / 2.0)]],
      0.0,
      10.0,
    ).body
  let made = (continuity, shear) => {
    boundary_surface(
      [
        on_edge("rim", cyl, v3(5, r, 0), continuity~),
        line3("top", v3(shear, 3, 12), v3(10.0 + shear, 3, 12)),
      ],
      [],
    ).body.faces[0].surface
  }
  let bend = (s, p, w) => {
    guard Finder::of(s).nearest(p) is Some((uv, d)) else { fail("no nearest") }
    assert_true(d < 1.0e-3)
    bend_along(s, uv, w, v3(0, 1, 0))
  }
  let kc = -1.0 / r
  for shear in [0.0, 5.0] {
    let s = made(2, shear)
    for k in 1..<=9 {
      let p = v3(k.to_double(), r, 0)
      assert_true((bend(s, p, v3(0, 0, 1)) - kc).abs() < 1.0e-3 / r)
      assert_true(bend(s, p, v3(1, 0, 0)).abs() < 1.0e-6)
    }
  }
  let g1 = bend(made(1, 0.0), v3(5, r, 0), v3(0, 0, 1))
  assert_true((g1 - kc).abs() > 0.1 / r)
}

///|
test "g3 is not supported" {
  let base = flat_square()
  for g in [3, 4] {
    let why = why_not(
      [
        on_edge("edge", base, v3(5, 0, 0), continuity=g),
        line3("far", v3(0, 10, 5), v3(10, 10, 5)),
      ],
      [],
    )
    assert_eq(
      why,
      "edge: not supported yet: a curve network is built with g0, g1 or g2 by solidcore, not g\{g}",
    )
  }
}

///|
test "bad boundaries are refused" {
  let cube = @primitives.make_box(v3(0, 0, 0), v3(10, 10, 10)).brep
  let far = line3("far", v3(0, 10, 15), v3(10, 10, 15))
  assert_true(
    why_not([on_edge("edge", cube, v3(5, 0, 0), continuity=1), far], []).contains(
      "open edge",
    ),
  )
  let b = line3("b", v3(0, 1, 0), v3(1, 1, 0))
  assert_true(
    why_not([{ ..line3("t", v3(0, 0, 0), v3(1, 0, 0)), continuity: 1, }, b], []).contains(
      "apply only to a body's edges",
    ),
  )
  assert_true(
    why_not(
      [
        line3("a", v3(0, 0, 0), v3(10, 0, 0)),
        line3("b", v3(0, 10, 0), v3(10, 10, 0)),
      ],
      [
        line3("c", v3(0, 0, 0), v3(0, 10, 0)),
        line3("d", v3(10, 0, 2), v3(10, 10, 2)),
      ],
    ).contains("don't meet"),
  )
  let points = p => {
    (
      { label: "p", source: Points(p), continuity: 0, strength: 1.0, } :
      BoundaryCurve)
  }
  let o = v3(0, 0, 0)
  assert_eq(why_not([points([o, o, o]), b], []), "p has no length")
  assert_eq(
    why_not([points([o, v3(@double.not_a_number, 0, 0)]), b], []),
    "p has a point that is not a finite number",
  )
}

///|
test "sketch segments of no length are left out" {
  let pl = xy_at(0.0)
  let far = line3("far", v3(0, 10, 5), v3(10, 10, 5))
  let near = line3("near", v3(0, -10, -5), v3(10, -10, -5))
  let dotted = [
    seg_line((0.0, 0.0), (5.0, 0.0)),
    seg_line((5.0, 0.0), (5.0, 0.0)),
    seg_line((5.0, 0.0), (10.0, 0.0)),
    seg_line((10.0, 0.0), (10.0, 0.0)),
  ]
  boundary_surface([near, on_sketch("dotted", pl, dotted), far], []) |> ignore
  boundary_surface([on_sketch("dotted", pl, dotted), far], []) |> ignore
  let square = first => {
    boundary_surface(
      [
        on_sketch("u1", pl, first),
        on_sketch("u2", pl, [seg_line((0.0, 10.0), (10.0, 10.0))]),
      ],
      [
        on_sketch("v1", pl, [seg_line((0.0, 0.0), (0.0, 10.0))]),
        on_sketch("v2", pl, [seg_line((10.0, 0.0), (10.0, 10.0))]),
      ],
    ).body
  }
  let whole = seg_line((0.0, 0.0), (10.0, 0.0))
  let dot = seg_line((10.0, 0.0), (10.0, 0.0))
  assert_true(square([whole, dot]) == square([whole]))
  assert_eq(
    why_not([on_sketch("dot", pl, [seg_line((1.0, 1.0), (1.0, 1.0))]), far], []),
    "dot has no length",
  )
  let spin = seg_arc((0.0, 0.0), 5.0, 0.0, 3.0 * PI)
  assert_true(
    why_not([on_sketch("spin", pl, [spin]), far], []).has_prefix("spin: "),
  )
}

///|
test "arcs past a quarter turn build on their circle" {
  let r = 300.0
  let arc = sweep => seg_arc((0.0, 0.0), r, 0.0, sweep)
  let (low, high) = (xy_at(0.0), xy_at(200.0))
  let place = (a : Double, z : Double) => {
    v3(r * @det.cos(a), r * @det.sin(a), z)
  }
  let on_face = (body : @brep.Brep, sweep : Double, z : Double) => {
    let finder = Finder::of(body.faces[0].surface)
    for k in 0..<=90 {
      guard finder.nearest(place(sweep * k.to_double() / 90.0, z))
        is Some((_, d)) else {
        fail("no nearest")
      }
      assert_true(d < 10.0 * BNET_FIT)
    }
  }
  let on_cylinder = (body : @brep.Brep) => {
    for q in grid_of(body, 40) {
      assert_true(((q.x * q.x + q.y * q.y).sqrt() - r).abs() < 10.0 * BNET_FIT)
    }
  }
  let loft = boundary_surface(
      [
        on_sketch("half", low, [arc(PI)]),
        on_sketch("three", high, [arc(1.5 * PI)]),
      ],
      [],
    ).body
  on_face(loft, PI, 0.0)
  on_face(loft, 1.5 * PI, 200.0)
  for sweep in [PI, 1.5 * PI] {
    let patch = boundary_surface(
        [
          on_sketch("low", low, [arc(sweep)]),
          on_sketch("high", high, [arc(sweep)]),
        ],
        [
          line3("start", v3(r, 0, 0), v3(r, 0, 200)),
          line3("end", place(sweep, 0.0), place(sweep, 200.0)),
        ],
      ).body
    on_face(patch, sweep, 0.0)
    on_face(patch, sweep, 200.0)
    on_cylinder(patch)
  }
  let wall = extrude_sheet(low, [[arc(1.5 * PI)]], 0.0, 200.0).body
  let rim = (label, z) => on_edge(label, wall, place(0.75 * PI, z))
  let edged = boundary_surface([rim("bottom", 0.0), rim("top", 200.0)], []).body
  on_face(edged, 1.5 * PI, 0.0)
  on_face(edged, 1.5 * PI, 200.0)
  on_cylinder(edged)
}

///|
test "a rim cut by a seam is taken whole from a pick on one piece" {
  let (r, h) = (300.0, 200.0)
  let part = (start : Double) => {
    extrude_sheet(
      xy_at(0.0),
      [[seg_arc((0.0, 0.0), r, start, 0.5 * PI)]],
      0.0,
      h,
    ).body
  }
  let wall = stitch([part(0.0), part(0.5 * PI)], 1.0e-6).body
  let place = (a : Double, z : Double) => {
    v3(r * @det.cos(a), r * @det.sin(a), z)
  }
  assert_true(
    record_edge_near(wall, place(0.25 * PI, 0.0), 1.0) !=
    record_edge_near(wall, place(0.75 * PI, 0.0), 1.0),
  )
  for picked in [0.25 * PI, 0.75 * PI] {
    let made = boundary_surface(
        [
          on_edge("bottom", wall, place(picked, 0.0)),
          on_edge("top", wall, place(picked, h)),
        ],
        [],
      ).body
    let want = PI * r * h
    assert_true((whole_area(made) - want).abs() < 1.0e-3 * want)
    for z in [0.0, h] {
      for k in 0..<=90 {
        let p = place(PI * k.to_double() / 90.0, z)
        assert_true(off_face(made.faces[0].surface, p) < 10.0 * BNET_FIT)
      }
    }
  }
}

///|
/// The point of the cylinder of radius `r` about z at `deg` degrees and height `z`.
fn round_at(r : Double, deg : Double, z : Double) -> @values.Vec3 {
  let a = deg * PI / 180.0
  v3(r * @det.cos(a), r * @det.sin(a), z)
}

///|
fn lines_up(
  r : Double,
  h : Double,
  across : Array[Double],
) -> Array[BoundaryCurve] {
  across.mapi((k, d) => {
    line3("w\{k + 1}", round_at(r, d, 0.0), round_at(r, d, h))
  })
}

///|
fn rings_at(r : Double, heights : Array[Double]) -> Array[BoundaryCurve] {
  heights.map(z => on_sketch("R\{z}", xy_at(z), [full_circle(r, 0.0)]))
}

///|
/// One face of two rings and a seam, on the cylinder of radius `r`.
fn is_tube(
  body : @brep.Brep,
  r : Double,
  h : Double,
  grid~ : Int32 = 24,
) -> Unit raise {
  assert_eq(body.faces.length(), 1)
  assert_eq(body.edges.length(), 3)
  assert_eq(body.vertices.length(), 2)
  for p in grid_of(body, grid) {
    assert_true(((p.x * p.x + p.y * p.y).sqrt() - r).abs() < BNET_FIT)
    assert_true(p.z > -BNET_FIT && p.z < h + BNET_FIT)
  }
}

///|
test "a tube of two circles and four lines is the cylinder" {
  let body = boundary_surface(
      rings_at(10.0, [0.0, 20.0]),
      lines_up(10.0, 20.0, [0.0, 90.0, 180.0, 270.0]),
    ).body
  is_tube(body, 10.0, 20.0, grid=48)
  let want = 2.0 * PI * 200.0
  let area = whole_area(body)
  assert_true((area - want).abs() <= 0.043)
  // the seam is the first line
  let seam = body.edges.any(e => {
    let a = body.vertices[e.vertices.0].point
    let b = body.vertices[e.vertices.1].point
    a.dist(round_at(10.0, 0.0, 0.0)) < BNET_CROSS &&
    b.dist(round_at(10.0, 0.0, 20.0)) < BNET_CROSS
  })
  assert_true(seam)
}

///|
test "a tube between two pipe rims is the cylinder" {
  let pipe = (a, b) => {
    extrude_sheet(xy_at(0.0), [[full_circle(10.0, 0.0)]], a, b).body
  }
  let (low, high) = (pipe(-10.0, 0.0), pipe(20.0, 30.0))
  let rim = (label, body, z : Double, continuity) => {
    on_edge(label, body, v3(0, 10, z), continuity~)
  }
  let body = boundary_surface(
      [rim("low", low, 0.0, 0), rim("high", high, 20.0, 0)],
      [],
    ).body
  is_tube(body, 10.0, 20.0, grid=48)
  assert_true((whole_area(body) - 400.0 * PI).abs() <= 0.043)
  assert_eq(
    why_not([rim("low", low, 0.0, 1), rim("high", high, 20.0, 0)], []),
    "not supported yet: low is closed: Tangent or Curvature continuity on a closed curve; set it to Position",
  )
}

///|
test "a tube on a pipe rim joins the pipe" {
  let pipe = extrude_sheet(xy_at(0.0), [[full_circle(10.0, 0.0)]], -10.0, 0.0).body
  assert_eq(pipe.edges.length(), 3)
  let tube = boundary_surface(
      [
        on_edge("rim", pipe, v3(-10, 0, 0)),
        on_sketch("top", xy_at(20.0), [full_circle(10.0, 0.0)]),
      ],
      [line3("across", v3(0, 10, 0), v3(0, 10, 20))],
    ).body
  assert_eq((tube.edges.length(), tube.vertices.length()), (4, 3))
  let joined = boundary_join(pipe, tube).body
  assert_eq(joined.faces.length(), 2)
  assert_eq(joined.edges.length(), 6)
  assert_eq(open_edges(joined), 2)
  assert_true((whole_area(joined) - 600.0 * PI).abs() <= 0.064)
}

///|
test "a tube whose seam is a hair from a rim's vertex joins the pipe" {
  for start in [0.0, 37.0] {
    for size in [0.001, 0.01, 0.07, 0.18, 0.5, 0.7, 2.0] {
      for d in [size, -size] {
        let turned = start * PI / 180.0
        let pipe = extrude_sheet(
            xy_at(0.0),
            [[full_circle(10.0, turned)]],
            -10.0,
            0.0,
          ).body
        let tube = boundary_surface(
            [
              on_edge("rim", pipe, round_at(10.0, start + 180.0, 0.0)),
              on_sketch("top", xy_at(20.0), [full_circle(10.0, 0.0)]),
            ],
            [
              line3(
                "across",
                round_at(10.0, start + d, 0.0),
                round_at(10.0, start + d, 20.0),
              ),
            ],
          ).body
        let split = 10.0 * size * PI / 180.0 > widest(tube)
        assert_true(split || size < 0.002)
        assert_eq(
          (tube.edges.length(), tube.vertices.length()),
          if split {
            (4, 3)
          } else {
            (3, 2)
          },
        )
        let wanted = [
          round_at(10.0, start + d, 0.0),
          round_at(10.0, start + d, 20.0),
        ]
        if split {
          wanted.push(round_at(10.0, start, 0.0))
        }
        for p in wanted {
          assert_true(tube.vertices.any(v => v.point.dist(p) <= 2.0 * BNET_FIT))
        }
        let joined = boundary_join(pipe, tube).body
        assert_eq(joined.faces.length(), 2)
        assert_eq(joined.edges.length(), if size < 0.05 { 5 } else { 6 })
        assert_eq(open_edges(joined), 2)
      }
    }
  }
}

///|
test "a tiny tube on a pipe rim has no edge shorter than its tolerance" {
  for c in [(0.05, 0.001), (0.05, -0.001), (0.5, 0.001), (0.5, -0.001)] {
    let (r, d) = c
    let pipe = extrude_sheet(xy_at(0.0), [[full_circle(r, 0.0)]], -10.0, 0.0).body
    let tube = boundary_surface(
        [
          on_edge("rim", pipe, round_at(r, 180.0, 0.0)),
          on_sketch("top", xy_at(20.0), [full_circle(r, 0.0)]),
        ],
        [line3("across", round_at(r, d, 0.0), round_at(r, d, 20.0))],
      ).body
    let joined = boundary_join(pipe, tube).body
    for look in [(tube, 3), (joined, 5)] {
      let (body, edges) = look
      assert_eq(body.edges.length(), edges)
      for e in body.edges {
        let piece : BnetPiece = { curve: e.parameters(), interval: e.interval, }
        assert_true(piece.length(e.interval) > e.tolerance)
      }
    }
  }
}

///|
test "rings given out of order are the cylinder" {
  let body = boundary_surface(
      rings_at(10.0, [0.0, 20.0, 10.0]),
      lines_up(10.0, 20.0, [0.0, 90.0, 180.0, 270.0]),
    ).body
  is_tube(body, 10.0, 20.0, grid=48)
  assert_true((whole_area(body) - 400.0 * PI).abs() <= 0.043)
}

///|
test "a tube whose seam misses the ring starts is the cylinder" {
  let lines = lines_up(10.0, 20.0, [45.0, 135.0, 225.0, 315.0])
  let body = boundary_surface(rings_at(10.0, [0.0, 20.0, 10.0]), lines).body
  is_tube(body, 10.0, 20.0, grid=48)
  let in_order = boundary_surface(rings_at(10.0, [0.0, 10.0, 20.0]), lines).body
  assert_eq(widest(body), widest(in_order))
  assert_true(widest(body) <= 20.0 * BNET_FIT)
}

///|
test "a seam a hair from the ring starts is the cylinder" {
  let body = boundary_surface(
      rings_at(10.0, [0.0, 20.0]),
      lines_up(10.0, 20.0, [1.0e-4, 90.0, 180.0, 270.0]),
    ).body
  is_tube(body, 10.0, 20.0, grid=48)
  assert_true(widest(body) <= 20.0 * BNET_FIT)
}

///|
test "rings whose starts are a hair apart build a tight cylinder" {
  let offsets = [
    1.0e-9, 1.0e-8, 1.0e-7, 1.0e-6, 1.0e-5, 3.0e-5, 9.0e-5, 1.0e-4, 1.5e-4, 2.1e-4,
    6.0e-4, 1.0e-3, 6.0e-3, 1.0e-2, 2.1e-2, 0.1, 1.0,
  ]
  for across in ([[], [0.0], [0.0, 90.0, 180.0, 270.0]] : Array[Array[Double]]) {
    for d in offsets {
      let body = boundary_surface(
          [
            on_sketch("R0", xy_at(0.0), [full_circle(10.0, 0.0)]),
            on_sketch("R20", xy_at(20.0), [full_circle(10.0, d / 10.0)]),
          ],
          lines_up(10.0, 20.0, across),
        ).body
      assert_eq(body.faces.length(), 1)
      for p in grid_of(body, 24) {
        assert_true(((p.x * p.x + p.y * p.y).sqrt() - 10.0).abs() < BNET_FIT)
      }
      assert_true(widest(body) <= 3.0 * BNET_FIT)
    }
  }
}

///|
fn check_tube(r : Double, h : Double, across : Array[Double]) -> Unit raise {
  let body = boundary_surface(rings_at(r, [0.0, h]), lines_up(r, h, across)).body
  is_tube(body, r, h)
  let want = 2.0 * PI * r * h
  assert_true(
    (whole_area(body) - want).abs() <= 4.0 * PI * h * BNET_FIT + 1.0e-6 * want,
  )
  assert_true(widest(body) <= fmax(3.0 * BNET_FIT, 1.000001e-6 * h))
}

///|
test "tubes of every size are the cylinder" {
  let around = [0.0, 90.0, 180.0, 270.0]
  for r in [1000.0, 2000.0] {
    for across in ([[], [0.0], around] : Array[Array[Double]]) {
      check_tube(r, 20.0, across)
      check_tube(r, 2.0 * r, across)
    }
  }
  for c in [(950.0, 20.0), (1250.0, 20.0), (500.0, 5.0), (5000.0, 20.0)] {
    check_tube(c.0, c.1, [])
  }
  check_tube(5000.0, 10000.0, [])
  for r in [0.05, 10.0, 900.0] {
    check_tube(r, 20.0, [])
    check_tube(r, 20.0, around)
  }
}

///|
test "a rounded rectangle builds until its corners turn too sharply" {
  let rounded = (r : Double) => {
    let (x, y) = (15.0 - r, 10.0 - r)
    let segs = []
    let mut from = v2(-x, -10.0)
    for k, center in [(x, -y), (x, y), (-x, y), (-x, -y)] {
      let arc = seg_arc(center, r, PI / 2.0 * (k.to_double() - 1.0), PI / 2.0)
      segs.push(@values.Seg2::Line(a=from, b=arc.start()))
      segs.push(arc)
      from = arc.end()
    }
    segs
  }
  let lines = [
    line3("w1", v3(0, -10, 0), v3(0, -10, 20)),
    line3("w2", v3(0, 10, 0), v3(0, 10, 20)),
  ]
  let rings = r => {
    [0.0, 20.0].map(z => on_sketch("R\{z}", xy_at(z), rounded(r)))
  }
  for c in [(5.0, []), (5.0, lines), (3.0, [])] {
    let (r, across) = c
    let body = boundary_surface(rings(r), across).body
    let want = 20.0 * (100.0 - 8.0 * r + 2.0 * PI * r)
    assert_true((whole_area(body) - want).abs() < 0.047)
    assert_true(widest(body) <= 4.0 * BNET_FIT)
  }
  for c in [(3.0, lines), (0.5, [])] {
    assert_true(
      why_not(rings(c.0), c.1).contains(
        "can't be fitted closely enough: a curve that turns very sharply",
      ),
    )
  }
}

///|
test "a rim whose ends nearly meet is a ring" {
  let arc = seg_arc((0.0, 0.0), 10.0, 0.0, 2.0 * PI - 2.0e-6)
  let wall = extrude_sheet(xy_at(0.0), [[arc]], 0.0, 20.0).body
  assert_eq((wall.edges.length(), wall.vertices.length()), (4, 4))
  let body = boundary_surface(
      [
        on_edge("bottom", wall, v3(-10, 0, 0)),
        on_edge("top", wall, v3(-10, 0, 20)),
      ],
      [],
    ).body
  is_tube(body, 10.0, 20.0, grid=48)
  assert_true(widest(body) <= 20.0 * BNET_FIT)
}

///|
/// A spline drawn through points: its spans, and the points it is shown through.
fn drawn_spline(fit : Array[@values.Vec3]) -> BoundarySource raise {
  let n = fit.length()
  let slope = (i : Int32) => {
    if i == 0 {
      fit[1] - fit[0]
    } else if i == n - 1 {
      fit[n - 1] - fit[n - 2]
    } else {
      (fit[i + 1] - fit[i - 1]).scale(0.5)
    }
  }
  let spans : Array[@geom.PathSpan] = []
  let points = [fit[0]]
  for i in 1..<n {
    let (a, b) = (fit[i - 1], fit[i])
    guard @geom.SpaceBezier::cubic(
        a,
        a + slope(i - 1).scale(1.0 / 3.0),
        b - slope(i).scale(1.0 / 3.0),
        b,
      )
      is Some(span) else {
      fail("no span")
    }
    let span : @geom.PathSpan = Bezier(span)
    spans.push(span)
    for k in 1..<=24 {
      guard span.along(k.to_double() / 24.0) is Some((p, _)) else {
        fail("no point")
      }
      points.push(p)
    }
  }
  Path(points, spans)
}

///|
fn by_points(source : BoundarySource) -> BoundarySource {
  if source is Path(points, _) {
    Points(points)
  } else {
    source
  }
}

///|
test "a drawn spline side is measured on its spans" {
  let arch = (z : Double) => {
    drawn_spline(
      Array::makei(5, i => {
        let x = 25.0 * i.to_double()
        v3(x, 12.0 * @det.sin(PI * x / 100.0), z)
      }),
    )
  }
  let curve = (label, source) => {
    ({ label, source, continuity: 0, strength: 1.0, } : BoundaryCurve)
  }
  let (near, far) = (arch(0.0), arch(40.0))
  assert_true(curve("U1", near).exact() is Some(c) && c.length() == 4)
  assert_true(
    curve("U1", by_points(near)).exact() is Some(c) && c.length() == 96,
  )
  let spans = boundary_surface([curve("U1", near), curve("U2", far)], []).body
  let lines = boundary_surface(
      [curve("U1", by_points(near)), curve("U2", by_points(far))],
      [],
    ).body
  assert_eq((spans.faces.length(), spans.edges.length()), (1, 4))
  assert_true(spans.faces[0].surface == lines.faces[0].surface)
  let step = 25.0 / 24.0
  let sag = step * step * 12.0 * (PI / 100.0) * (PI / 100.0) / 8.0
  assert_true(widest(lines) > 1.8 * sag && widest(spans) < sag)
}

///|
test "a path of an arc, a line and a spline is measured on each" {
  let side = (z : Double) => {
    let arc : @geom.PathSpan = Arc(
      a=v3(10, 0, z),
      center=v3(0, 0, z),
      axis=v3(0, 0, 1),
      angle=PI / 2.0,
    )
    let line : @geom.PathSpan = Line(a=v3(0, 10, z), b=v3(-10, 10, z))
    let still : @geom.PathSpan = Arc(
      a=v3(10, 0, z),
      center=v3(0, 0, z),
      axis=v3(0, 0, 1),
      angle=0.0,
    )
    guard drawn_spline([v3(-10, 10, z), v3(-20, 8, z), v3(-30, 2, z)])
      is Path(points, spans) else {
      fail("no path")
    }
    let shown = []
    for k in 0..<=24 {
      guard arc.along(k.to_double() / 24.0) is Some((p, _)) else {
        fail("no point")
      }
      shown.push(p)
    }
    (
      {
        label: "U",
        source: Path([..shown, ..points], [still, arc, line, ..spans]),
        continuity: 0,
        strength: 1.0,
      } : BoundaryCurve)
  }
  let low = side(0.0)
  guard low.exact() is Some(pieces) else { fail("no pieces") }
  assert_eq(pieces.length(), 4)
  let ends = low.free_ends(pieces)
  assert_eq(ends.length(), 2)
  for p in [v3(10, 0, 0), v3(-30, 2, 0)] {
    assert_true(ends.any(e => e.dist(p) < 1.0e-9))
  }
  let body = boundary_surface([low, side(30.0)], []).body
  assert_eq((body.faces.length(), body.edges.length()), (1, 4))
}

///|
test "a small drawn spline side keeps its ends" {
  let side = (y : Double) => {
    let source = drawn_spline(
      Array::makei(12, k => {
        let x = 100.0 * k.to_double() / 11.0
        let z = 8.0 * @det.sin(PI * x / 100.0) * @det.cos(PI * y / 160.0) +
          0.05 * x
        v3(0.02 * x, 0.02 * y, 0.02 * z)
      }),
    )
    ({ label: "U", source, continuity: 0, strength: 1.0, } : BoundaryCurve)
  }
  let (near, far) = (side(0.0), side(60.0))
  let lines = { ..near, source: by_points(near.source), }
  guard (near.exact(), lines.exact()) is (Some(spans), Some(chords)) else {
    fail("no curves")
  }
  assert_true(lines.free_ends(chords).length() != 2)
  assert_eq(near.free_ends(spans).length(), 2)
  let body = boundary_surface([near, far], []).body
  assert_eq((body.faces.length(), body.edges.length()), (1, 4))
}
