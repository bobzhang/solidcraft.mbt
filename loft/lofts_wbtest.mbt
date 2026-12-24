// Ported from crates/kernel-solidcore (loft_region_tests.rs and the lofts of tests.rs and
// smlib_sweeps_tests.rs) and solidcore-ops tests/sweep.rs: lofts whose volumes are known,
// without their booleans, meshes, STEP files, rails and sheets.

///|
fn up(z : Double) -> @values.Plane {
  { origin: v3(0.0, 0.0, z), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 1.0, 0.0), }
}

///|
/// The plane x = `x`, sketch x along Y and sketch y along Z.
fn across(x : Double) -> @values.Plane {
  { origin: v3(x, 0.0, 0.0), x: v3(0.0, 1.0, 0.0), y: v3(0.0, 0.0, 1.0), }
}

///|
fn profile_on(
  plane : @values.Plane,
  segs : Array[@values.Seg2],
  holes~ : Array[Array[@values.Seg2]] = [],
  smooth~ : Bool = false,
) -> Profile {
  Profile::new(
    plane,
    { outer: { segs, }, holes: holes.map(h => ({ segs: h, } : @values.Loop2)), },
    joins=if smooth { [segs.map(_ => true)] } else { [] },
  )
}

///|
/// The square of half side `h` about the origin.
fn sq(h : Double) -> Array[@values.Seg2] {
  poly([(-h, -h), (h, -h), (h, h), (-h, h)])
}

///|
fn ring_at(x : Double, y : Double, r : Double) -> Array[@values.Seg2] {
  full_circle(v2(x, y), r)
}

///|
fn close_to(
  got : Double,
  want : Double,
  tol : Double,
  what~ : String = "",
) -> Unit raise {
  guard (got - want).abs() <= tol * want.abs() else {
    fail("\{what} \{got}, want \{want}")
  }
}

///|
/// Each edge of a flat or free-form face lies where its curve on the face says, at one pace,
/// and ends in its vertices. A body can measure right and still have a curve too short.
fn edges_on_faces(b : @brep.Brep) -> Unit raise {
  let spline = (knots : Array[Double], points : Array[@geom.HPoint]) => {
    let c : SectionCurve = {
      degree: knots.length() - points.length() - 1,
      knots,
      points,
    }
    c
  }
  for i, f in b.faces {
    let place : (@values.Vec3) -> @values.Vec3 raise LoftError = match
      f.surface {
      Plane(origin~, u_axis~, v_axis~) =>
        q => origin + u_axis.scale(q.x) + v_axis.scale(q.y)
      Spline(u_knots~, v_knots~, points~) =>
        q => {
          let row = points.map(r => {
            h_at(spline(v_knots, r.map(p => h_at(p, 1.0))).eval(q.y), 1.0)
          })
          spline(u_knots, row).eval(q.x)
        }
      RationalSpline(u_knots~, v_knots~, homogeneous~) =>
        q => {
          let row = homogeneous.map(r => {
            // the weight on its own, then the point
            let w = spline(v_knots, r.map(h => hp(h.w, 0.0, 0.0, 1.0))).eval(
                q.y,
              ).x
            h_at(spline(v_knots, r).eval(q.y), w)
          })
          spline(u_knots, row).eval(q.x)
        }
      _ => continue
    }
    for l in f.loops {
      guard l is Edges(edges~) else { continue }
      for u in edges {
        let e = b.edges[u.edge]
        let own = edge_curve(e)
        let flat = match u.pcurve {
          Spline(knots~, points~) =>
            spline(knots, points.map(p => hp(p.x, p.y, 0.0, 1.0)))
          RationalSpline(knots~, homogeneous~) =>
            spline(knots, homogeneous.map(p => hp(p.x, p.y, 0.0, p.z)))
        }
        for k in 0..<=8 {
          let t = e.interval.0 +
            (e.interval.1 - e.interval.0) * k.to_double() / 8.0
          let p = own.eval(t)
          let off = distance(place(flat.eval(t)), p)
          guard off <= 2.0e-6 else {
            fail(
              "edge \{u.edge} is \{off} off its curve on face \{i} at \{k}/8",
            )
          }
          let end = match k {
            0 => Some(e.vertices.0)
            8 => Some(e.vertices.1)
            _ => None
          }
          if end is Some(v) {
            assert_true(distance(b.vertices[v].point, p) <= 2.0e-6)
          }
        }
      }
    }
  }
}

///|
/// The measures of a valid body.
fn sound(s : Solid) -> @tess.Measures raise {
  s.brep.validate_built()
  assert_eq(s.origins.length(), s.brep.faces.length())
  edges_on_faces(s.brep)
  @tess.measure(s.brep)
}

///|
fn faces_in(s : Solid) -> Int32 {
  s.brep.faces.length()
}

///|
fn flat_faces(s : Solid) -> Int32 {
  s.brep.faces.iter().filter(f => f.surface is Plane(..)).count()
}

///|
/// Checks that every segment of the first and the last section, by its number in its loop,
/// names a wall.
fn all_named(s : Solid, loops : Array[Int32]) -> Unit raise {
  for l, n in loops {
    for i in 0..<n {
      assert_true(
        s.origins
        .iter()
        .any(o => {
          o is Side(loop_~, segments~) &&
          loop_ == l &&
          segments.get(0) is Some(a) &&
          a.contains(i)
        }),
      )
    }
  }
}

///|
/// Whether an edge of `s` runs from `p` to `q`, either way.
fn joined(s : Solid, p : @values.Vec3, q : @values.Vec3) -> Bool {
  let v = (i : Int32) => s.brep.vertices[i].point
  s.brep.edges
  .iter()
  .any(e => {
    let (a, b) = (v(e.vertices.0), v(e.vertices.1))
    ((a - p).len() < 1.0e-6 && (b - q).len() < 1.0e-6) ||
    ((a - q).len() < 1.0e-6 && (b - p).len() < 1.0e-6)
  })
}

///|
fn refusal(sections : Array[Profile]) -> String raise {
  let _ = loft(sections) catch { e => return "\{e}" }
  fail("built")
}

///|
test "a tapered round passage" {
  let ring = (z, r, h) => {
    profile_on(up(z), ring_at(0.0, 0.0, r), holes=[ring_at(0.0, 0.0, h)])
  }
  let a = ring(0.0, 20.0, 12.0)
  let b = ring(30.0, 14.0, 8.0)
  let want = PI * 10.0 * (400.0 + 280.0 + 196.0 - (144.0 + 96.0 + 64.0))
  for given in [[a, b], [b, a]] {
    let s = loft(given)
    close_to(sound(s).volume, want, 1.0e-9)
    assert_eq(faces_in(s), 4)
    all_named(s, [1, 1])
  }
}

///|
test "inner and outer walls are smooth together" {
  let ring = (z, r) => profile_on(up(z), sq(r), holes=[sq(0.5 * r)])
  let given = [ring(0.0, 20.0), ring(20.0, 10.0), ring(40.0, 20.0)]
  for given in [given, given.rev()] {
    let s = loft(given)
    close_to(sound(s).volume, 22400.0, 1.0e-9)
    assert_eq(faces_in(s), 10)
  }
}

///|
test "holes in opposite curve orders and facing planes pair" {
  let a = profile_on(up(0.0), sq(20.0), holes=[
    ring_at(-8.0, 0.0, 3.0),
    ring_at(8.0, 0.0, 5.0),
  ])
  let b = profile_on({ ..up(20.0), x: v3(-1.0, 0.0, 0.0), }, sq(20.0), holes=[
    ring_at(-8.0, 0.0, 5.0),
    ring_at(8.0, 0.0, 3.0),
  ])
  for given in [[a, b], [b, a]] {
    let s = loft(given)
    close_to(sound(s).volume, (1600.0 - PI * 34.0) * 20.0, 1.0e-9)
    all_named(s, [4, 1, 1])
  }
}

///|
test "missing holes and hostile sections are refused" {
  let a = profile_on(up(0.0), sq(20.0), holes=[sq(10.0)])
  assert_eq(refusal([]), "a loft needs 2…50 sections")
  assert_eq(refusal([a]), "a loft needs 2…50 sections")
  assert_eq(refusal(Array::make(51, a)), "a loft needs 2…50 sections")
  assert_eq(
    refusal([a, profile_on(up(20.0), sq(20.0))]),
    "every loft section must have the same number of holes",
  )
  let many = Array::make(129, sq(1.0))
  assert_eq(
    refusal([
      profile_on(up(0.0), sq(20.0), holes=many),
      profile_on(up(20.0), sq(20.0), holes=many),
    ]),
    "too many loops or segments in a loft section",
  )
  assert_eq(
    refusal([
      a,
      profile_on(up(20.0), sq(20.0), holes=[
        ring_at(0.0, 0.0, @double.not_a_number),
      ]),
    ]),
    "non-finite profile",
  )
  assert_eq(
    refusal([
      profile_on(up(0.0), sq(5.0)),
      profile_on(up(0.0), sq(5.0).map(s => seg_moved(s, 20.0))),
    ]),
    "loft sections 1 and 2 lie in the same plane (no volume between them)",
  )
}

///|
fn seg_moved(s : @values.Seg2, by : Double) -> @values.Seg2 {
  match s {
    Line(a~, b~) => Line(a=v2(a.x + by, a.y), b=v2(b.x + by, b.y))
    s => s
  }
}

///|
test "holes without a unique nearest match are refused in any order" {
  let holed = (z, c : Array[(Double, Double)]) => {
    profile_on(up(z), sq(20.0), holes=c.map(c => ring_at(c.0, c.1, 1.0)))
  }
  let a = holed(0.0, [(-5.0, 0.0), (5.0, 0.0)])
  for c in [[(0.0, -5.0), (0.0, 5.0)], [(4.0, 0.0), (10.0, 0.0)]] {
    for c in [c, c.rev()] {
      let b = holed(20.0, c)
      for given in [[a, b], [b, a]] {
        assert_eq(
          refusal(given),
          "loft hole correspondence is ambiguous; each hole needs a unique nearest match",
        )
      }
    }
  }
}

///|
test "a loft between parallel squares has planar sides" {
  for top in [100.0, 55.0] {
    let s = loft([profile_on(up(0.0), sq(55.0)), profile_on(up(120.0), sq(top))])
    let (a, b) = (12100.0, 4.0 * top * top)
    close_to(sound(s).volume, 40.0 * (a + b + (a * b).sqrt()), 1.0e-9)
    assert_eq((faces_in(s), flat_faces(s)), (6, 6))
  }
  let s = loft([
    profile_on(
      up(0.0),
      poly([(0.0, 0.0), (20.0, 0.0), (20.0, 20.0), (0.0, 20.0)]),
    ),
    profile_on(
      up(10.0),
      poly([(5.0, 5.0), (15.0, 5.0), (15.0, 15.0), (5.0, 15.0)]),
    ),
  ])
  close_to(sound(s).volume, 7000.0 / 3.0, 1.0e-9)
  assert_eq(flat_faces(s), 6)
}

///|
test "three squares in line have planar walls and out of line curved ones" {
  let through_middle = (h : Double) => {
    loft([
      profile_on(up(0.0), sq(55.0)),
      profile_on(up(60.0), sq(h)),
      profile_on(up(120.0), sq(100.0)),
    ])
  }
  let s = through_middle(77.5)
  close_to(sound(s).volume, 40.0 * (12100.0 + 40000.0 + 22000.0), 1.0e-9)
  assert_eq((faces_in(s), flat_faces(s)), (6, 6))
  let s = through_middle(80.0)
  let _ = sound(s)
  assert_eq((faces_in(s), flat_faces(s)), (6, 2))
}

///|
test "a loft of lines and an arc has planar walls on the lines" {
  let d = (k : Double) => {
    let (w, h) = (30.0 * k, 20.0 * k)
    [
      line_of((-w, -h), (w, -h)),
      Arc(center=v2(w, 0.0), radius=h, start=-PI / 2.0, sweep=PI),
      line_of((w, h), (-w, h)),
      line_of((-w, h), (-w, -h)),
    ]
  }
  let s = loft([profile_on(up(0.0), d(1.0)), profile_on(up(50.0), d(0.6))])
  let a = 2400.0 + PI * 200.0
  close_to(sound(s).volume, 50.0 / 3.0 * a * (1.0 + 0.36 + 0.6), 1.0e-9)
  assert_eq((faces_in(s), flat_faces(s)), (6, 5))
  all_named(s, [4])
}

///|
test "a square to a circle" {
  let s = loft([
    profile_on(up(0.0), sq(20.0)),
    profile_on(up(40.0), ring_at(0.0, 0.0, 10.0)),
  ])
  close_to(sound(s).volume, 35080.725116, 1.0e-6)
}

///|
test "a smooth loft through three sections" {
  let s = loft([
    profile_on(up(0.0), sq(20.0)),
    profile_on(up(20.0), sq(10.0)),
    profile_on(up(40.0), sq(20.0)),
  ])
  let v = sound(s).volume
  assert_true(v < 40.0 * 2800.0 / 3.0 && v > 16000.0)
  assert_eq((faces_in(s), s.brep.edges.length()), (6, 12))
  let v = sound(
      loft([
        profile_on(up(0.0), ring_at(0.0, 0.0, 10.0)),
        profile_on(up(15.0), sq(12.0)),
        profile_on(up(30.0), ring_at(0.0, 0.0, 8.0)),
      ]),
    ).volume
  assert_true(v > PI * 64.0 * 30.0 && v < 576.0 * 30.0)
}

///|
fn rect(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Array[@values.Seg2] {
  poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])
}

///|
test "the sections' order gives the same body" {
  let a = profile_on(up(10.0), rect(0.0, 0.0, 100.0, 60.0))
  let b = profile_on(up(1.0), rect(80.0, 40.0, 90.0, 50.0))
  let v = sound(loft([a, b])).volume
  close_to(sound(loft([b, a])).volume, v, 1.0e-12)
  let down = (z : Double) => {
    (
      { origin: v3(0.0, 0.0, z), x: v3(0.0, 1.0, 0.0), y: v3(1.0, 0.0, 0.0), } :
      @values.Plane)
  }
  let whole = profile_on(up(0.0), rect(0.0, 0.0, 100.0, 60.0))
  for
    given in [
      [whole, profile_on(up(20.0), rect(40.0, 20.0, 60.0, 40.0))],
      [profile_on(down(20.0), rect(20.0, 40.0, 40.0, 60.0)), whole],
    ] {
    let want = 20.0 / 6.0 * (6000.0 + 9600.0 + 400.0)
    close_to(sound(loft(given)).volume, want, 1.0e-9)
    close_to(sound(loft(given.rev())).volume, want, 1.0e-9)
  }
}

///|
test "matching non-convex sections pair their vertices" {
  let bottom = [
    (-26.0, 3.0),
    (-24.76384, 3.0),
    (-16.0568, 14.97217),
    (-8.0, 4.90117),
    (0.0, 14.90117),
    (8.0, 4.90117),
    (16.0568, 14.97217),
    (24.76384, 3.0),
    (26.0, 3.0),
    (26.0, 0.0),
    (23.23616, 0.0),
    (15.9432, 10.02783),
    (8.0, 0.09883),
    (0.0, 10.09883),
    (-8.0, 0.09883),
    (-15.9432, 10.02783),
    (-23.23616, 0.0),
    (-26.0, 0.0),
  ]
  let top = [
    (-26.0, 3.0),
    (-24.02812, 3.0),
    (-16.0, 3.30105),
    (-8.0, 3.00105),
    (0.0, 3.30105),
    (8.0, 3.00105),
    (16.0, 3.30105),
    (24.02812, 3.0),
    (26.0, 3.0),
    (26.0, 0.0),
    (23.97188, 0.0),
    (16.0, 0.29895),
    (8.0, -0.00105),
    (0.0, 0.29895),
    (-8.0, -0.00105),
    (-16.0, 0.29895),
    (-23.97188, 0.0),
    (-26.0, 0.0),
  ]
  let mid = bottom.mapi((i, p) => {
    ((p.0 + top[i].0) * 0.5, (p.1 + top[i].1) * 0.5)
  })
  let area = (p : Array[(Double, Double)]) => loop_area(poly(p)).abs()
  let want = 15.0 * (area(bottom) + 4.0 * area(mid) + area(top))
  let m = sound(
    loft([profile_on(up(0.0), poly(bottom)), profile_on(up(90.0), poly(top))]),
  )
  close_to(m.volume, want, 5.0e-3)
  assert_true(m.centre.x.abs() < 0.05)
}

///|
test "a loft pairs a point with the middle of a round end" {
  let tip = (37.0, 7.5)
  let x = 35.4
  let point = profile_on(up(0.0), [
    line_of((0.0, 0.0), (25.0, 0.0)),
    arc_of((25.0, 13.35), (25.0, 0.0), tip),
    arc_of((25.0, 1.65), tip, (25.0, 15.0)),
    line_of((25.0, 15.0), (0.0, 15.0)),
    line_of((0.0, 15.0), (0.0, 0.0)),
  ])
  let slot = profile_on(up(15.0), [
    line_of((-5.0, 20.0), (-5.0, -5.0)),
    line_of((-5.0, -5.0), (x, -5.0)),
    arc_of((x, 7.5), (x, -5.0), (x, 20.0)),
    line_of((x, 20.0), (-5.0, 20.0)),
  ])
  for given in [[point, slot], [slot, point]] {
    let s = loft(given)
    assert_true((sound(s).centre.y - 7.5).abs() < 1.0e-6)
    assert_eq(s.brep.vertices.length(), 10)
    let at_middle = v3(x + 12.5, 7.5, 15.0)
    assert_true(
      s.brep.vertices.iter().any(v => (v.point - at_middle).len() < 1.0e-6),
    )
  }
}

///|
test "hood profiles loft corner to corner" {
  let given = [
    profile_on(across(29.0), poly(hood_a)),
    profile_on(across(50.0), poly(hood_b)),
  ]
  let s = loft(given)
  let m = sound(s)
  for
    p in [
      (0, 7),
      (1, 8),
      (2, 9),
      (3, 10),
      (4, 11),
      (6, 12),
      (7, 13),
      (8, 14),
      (9, 15),
      (10, 16),
      (11, 17),
      (12, 1),
      (13, 2),
      (14, 4),
      (15, 5),
      (16, 6),
    ] {
    let (a, b) = (hood_a[p.0], hood_b[p.1])
    assert_true(joined(s, v3(29.0, a.0, a.1), v3(50.0, b.0, b.1)))
  }
  close_to(sound(loft(given.rev())).volume, m.volume, 1.0e-9)
  // the loft through a third one is symmetric about the middle one's plane
  let m = sound(loft([..given, profile_on(across(71.0), poly(hood_a))]))
  assert_true((m.centre.x - 50.0).abs() < 1.0e-6)
}

///|
test "a straight side splits at a point only the other section has" {
  let s = loft([
    profile_on(up(0.0), poly(left_point)),
    profile_on(up(30.0), poly(right_point)),
  ])
  close_to(sound(s).volume, 24000.0, 1.0e-9)
  for p in [(0.0, 0.0), (40.0, 0.0), (40.0, 20.0), (0.0, 20.0)] {
    assert_true(joined(s, v3(p.0, p.1, 0.0), v3(p.0, p.1, 30.0)))
  }
}

///|
test "a rounded rectangle lofts to its corners evenly" {
  let (w, h, r) = (40.0, 20.0, 4.0)
  let corner = (x : Double, y : Double, start : Double) => {
    @values.Seg2::Arc(center=v2(x, y), radius=r, start~, sweep=PI / 2.0)
  }
  let round = [
    line_of((r, 0.0), (w - r, 0.0)),
    corner(w - r, r, -PI / 2.0),
    line_of((w, r), (w, h - r)),
    corner(w - r, h - r, 0.0),
    line_of((w - r, h), (r, h)),
    corner(r, h - r, PI / 2.0),
    line_of((0.0, h - r), (0.0, r)),
    corner(r, r, PI),
  ]
  let square = rect(0.0, 0.0, w, h)
  for given in [(square, round), (round, square)] {
    let m = sound(
      loft([profile_on(up(0.0), given.0), profile_on(up(20.0), given.1)]),
    )
    assert_true(
      (m.centre.x - 20.0).abs() < 1.0e-9 && (m.centre.y - 10.0).abs() < 1.0e-9,
    )
  }
}

///|
test "a rectangle to a circle pairs each span on its own parameter" {
  let r = 55.76
  let s = loft(
    [
      profile_on(
        up(0.0),
        poly([
          (56.12, -74.17),
          (56.12, 74.17),
          (-56.12, 74.17),
          (-56.12, -74.17),
        ]),
      ),
      profile_on(up(100.0), ring_at(0.0, 0.0, r)),
    ],
    measured=true,
    by_segment=true,
  )
  assert_eq(faces_in(s), 8)
  close_to(sound(s).volume, 1312579.2213408770, 1.0e-9)
  let (cx, cy) = (33.64466629354883, 44.4658748929529)
  for
    p in [
      (56.12, -74.17, cx, -cy),
      (56.12, 74.17, cx, cy),
      (-56.12, 74.17, -cx, cy),
      (-56.12, -74.17, -cx, -cy),
      (56.12, 0.0, r, 0.0),
      (-56.12, 0.0, -r, 0.0),
    ] {
    assert_true(joined(s, v3(p.0, p.1, 0.0), v3(p.2, p.3, 100.0)))
  }
}

///|
/// The cubic arch at `scale` with its middle control points moved by `lean`, divided at `cuts`
/// (each the fraction of what is left), then the line back.
fn arch(
  plane : @values.Plane,
  scale : Double,
  cuts : Array[Double],
  lean~ : Double = 0.0,
) -> Profile raise {
  let p = (x : Double, y : Double) => v2(x * scale, y * scale)
  let (a, b) = (p(20.0, 0.0), p(-20.0, 0.0))
  let mut rest : @values.Seg2 = Cubic(
    p0=a,
    p1=p(20.0 + lean, 30.0 - lean),
    p2=p(-20.0 + lean, 30.0),
    p3=b,
  )
  let segs = []
  for t in cuts {
    guard seg_split(rest, t) is Some((head, tail)) else { fail("no split") }
    segs.push(head)
    rest = tail
  }
  segs.push(rest)
  let spans = segs.length()
  segs.push(Line(a=b, b=a))
  Profile::new(plane, { outer: { segs, }, holes: [], }, joins=[
    Array::makei(spans + 1, i => i > 0 && i < spans),
  ])
}

///|
test "a wall over a spline is one however the spline is divided" {
  for cuts in [[], [0.5], [0.5, 0.5], [0.5, 0.5, 0.5], [0.25], [0.45], [0.4]] {
    let s = loft([arch(up(0.0), 1.0, cuts), arch(up(30.0), 0.6, cuts)])
    assert_eq(faces_in(s), 4)
    close_to(sound(s).volume, 14112.0, 1.0e-9)
  }
}

///|
test "a loft through joined spans is the body its whole curves give" {
  let families : Array[(Double, Double)] = [(0.2, 0.0), (0.0, 4.0)]
  for f in families {
    for count in 2..<=4 {
      let made = (cuts : Array[Double]) => {
        let given = []
        for k in 0..<count {
          let k = k.to_double()
          given.push(arch(up(30.0 * k), 1.0 - f.0 * k, cuts, lean=f.1 * k))
        }
        sound(loft(given))
      }
      let (a, b) = (made([0.25]), made([]))
      close_to(a.volume, b.volume, 1.0e-9)
      close_to(a.area, b.area, 1.0e-9)
      assert_true((a.centre - b.centre).len() < 3.0e-8)
    }
  }
}

///|
test "a segment of no length makes no wall" {
  let twice = rect(0.0, 0.0, 40.0, 20.0)
  twice.insert(1, line_of((40.0, 0.0), (40.0, 0.0)))
  let s = loft([
    profile_on(up(0.0), twice),
    profile_on(up(10.0), rect(0.0, 0.0, 40.0, 20.0)),
  ])
  let m = sound(s)
  close_to(m.volume, 8000.0, 1.0e-9)
  assert_eq(faces_in(s), 6)
  assert_true(
    m.min.len() < 1.0e-9 && (m.max - v3(40.0, 20.0, 10.0)).len() < 1.0e-9,
  )
}

///|
let round_points : Array[(Double, Double)] = [
  (0.0, 5.0),
  (7.5, 7.009618943),
  (12.990381057, 12.5),
  (15.0, 20.0),
  (12.990381057, 27.5),
  (7.5, 32.990381057),
  (0.0, 35.0),
  (-7.5, 32.990381057),
  (-12.990381057, 27.5),
  (-15.0, 20.0),
  (-12.990381057, 12.5),
  (-7.5, 7.009618943),
]

///|
let oval_points : Array[(Double, Double)] = [
  (0.0, 2.0),
  (10.0, 4.411542732),
  (17.320508076, 11.0),
  (20.0, 20.0),
  (17.320508076, 29.0),
  (10.0, 35.588457268),
  (0.0, 38.0),
  (-10.0, 35.588457268),
  (-17.320508076, 29.0),
  (-20.0, 20.0),
  (-17.320508076, 11.0),
  (-10.0, 4.411542732),
]

///|
/// The closed fit point spline through `points` from the one at `start` on.
fn fitted(
  plane : @values.Plane,
  points : Array[(Double, Double)],
  start~ : Int32 = 0,
) -> Profile raise {
  let n = points.length()
  let q = Array::makei(n + 1, i => {
    let p = points[(i + start) % n]
    v2(p.0, p.1)
  })
  profile_on(plane, @fit.fit_beziers(q, periodic=true), smooth=true)
}

///|
test "a spline circle to a spline ellipse is one face from any start" {
  for start in [0, 1, 3, 7] {
    let s = loft([
      fitted(across(-30.0), round_points),
      fitted(across(30.0), oval_points, start~),
    ])
    assert_eq(faces_in(s), 3)
    close_to(sound(s).volume, 54635.92, 1.0e-6, what="start \{start}")
  }
}

///|
/// A closed spline of 8 points, a blob with one dent.
let blob : Array[(Double, Double)] = [
  (178.0, 89.0),
  (178.0, -5.0),
  (324.0, -18.0),
  (404.0, 53.0),
  (328.0, 62.0),
  (363.0, 137.0),
  (280.0, 160.0),
  (188.0, 118.0),
]

///|
/// A closed spline of 25 points, folded deeply in and out.
let folded : Array[(Double, Double)] = [
  (244.0, 236.0),
  (172.0, 168.0),
  (230.0, 76.0),
  (186.0, 14.0),
  (156.0, -44.0),
  (264.0, -112.0),
  (426.0, -62.0),
  (464.0, 28.0),
  (394.0, 44.0),
  (354.0, 28.0),
  (324.0, 44.0),
  (390.0, 72.0),
  (438.0, 96.0),
  (468.0, 158.0),
  (426.0, 214.0),
  (386.0, 206.0),
  (386.0, 164.0),
  (364.0, 108.0),
  (332.0, 108.0),
  (326.0, 172.0),
  (356.0, 226.0),
  (356.0, 274.0),
  (294.0, 258.0),
  (264.0, 244.0),
  (250.0, 232.0),
]

///|
/// How many pairs of edges of the closed polygon `p` cross.
fn self_crossings(p : Array[@values.Vec2]) -> Int32 {
  let n = p.length()
  let side = (a, b, c) => cross2(b - a, c - a)
  let mut count = 0
  for i in 0..<n {
    for j in (i + 2)..<n {
      let (a, b, c, d) = (p[i], p[(i + 1) % n], p[j], p[(j + 1) % n])
      if (j + 1) % n != i &&
        side(c, d, a) * side(c, d, b) < 0.0 &&
        side(a, b, c) * side(a, b, d) < 0.0 {
        count = count + 1
      }
    }
  }
  count
}

///|
test "a blob to a folded outline does not pass through itself" {
  let given = [fitted(up(0.0), blob), fitted(up(250.0), folded)]
  let s = loft(given)
  let _ = sound(s)
  assert_eq(faces_in(s), 3)
  // the wall is ruled between the matched sections, so its section at any height is the points
  // of the two at one parameter, that share of the way between
  let (_, m, _) = matched_loops(given)
  let ring = (s : MatchedSection) => {
    s.segs
    .map(g => Array::makei(12, i => seg_point(g, i.to_double() / 12.0)))
    .flatten()
  }
  let (a, b) = (ring(m[0][0]), ring(m[0][1]))
  assert_eq(a.length(), b.length())
  for k in [5, 12, 16, 18, 20, 25, 35, 45] {
    let u = k.to_double() / 50.0
    let p = a.mapi((i, q) => q.scale(1.0 - u) + b[i].scale(u))
    assert_eq(self_crossings(p), 0)
  }
}

///|
test "walls that fold for every start are refused" {
  let turn = (degrees : Double) => degrees * PI / 180.0
  let circle = Array::makei(24, k => {
    let q = from_angle(k.to_double() * TAU / 24.0).scale(100.0)
    (q.x, q.y)
  })
  let spiral = Array::makei(29, k => {
    let q = from_angle(turn((k + 4).to_double() * 10.0)).scale(100.0)
    (q.x, q.y)
  })
  let wall = (i : Int32, side : Double) => {
    let s = i.to_double() / 46.0
    let q = from_angle(turn(360.0 - 450.0 * s)).scale(80.0 - 55.0 * s + side)
    (q.x, q.y)
  }
  for i in 0..<47 {
    spiral.push(wall(i, 7.0))
  }
  for i in 0..<47 {
    spiral.push(wall(46 - i, -7.0))
  }
  let why = refusal([fitted(up(0.0), circle), fitted(up(100.0), spiral)])
  assert_true(
    why.contains("would fold through themselves between sections 1 and 2"),
  )
}

///|
test "a smooth section against a square has edges at the corners only" {
  let square = rect(-15.0, 5.0, 15.0, 35.0)
  let volumes = []
  for
    given in [
      [
        profile_on(across(-30.0), square),
        fitted(across(30.0), oval_points, start=3),
      ],
      [
        fitted(across(-30.0), oval_points, start=3),
        profile_on(across(30.0), square),
      ],
    ] {
    let s = loft(given)
    volumes.push(sound(s).volume)
    assert_eq(faces_in(s), 6)
  }
  close_to(volumes[0], volumes[1], 1.0e-9)
}

///|
/// The ellipse about (`x`, `y`) in four conic quarters.
fn ellipse(
  x : Double,
  y : Double,
  rx : Double,
  ry : Double,
) -> Array[@values.Seg2] {
  let q = [v2(x, y - ry), v2(x + rx, y), v2(x, y + ry), v2(x - rx, y)]
  let c = v2(x, y)
  Array::makei(4, i => {
    let (a, b) = (q[i], q[(i + 1) % 4])
    Conic(a~, apex=a + b - c, b~, w=0.5.sqrt())
  })
}

///|
test "a spline, an ellipse and a spline make one smooth face" {
  let s = loft([
    fitted(across(-30.0), round_points),
    profile_on(across(0.0), ellipse(0.0, 20.0, 18.0, 14.0), smooth=true),
    fitted(across(30.0), oval_points),
  ])
  assert_eq(faces_in(s), 3)
  let _ = sound(s)
}

///|
test "a circle, upright ellipses and a flat slot" {
  let slot = [
    line_of((-50.0, -35.0), (50.0, -35.0)),
    arc_of((50.0, 0.0), (50.0, -35.0), (50.0, 35.0)),
    line_of((50.0, 35.0), (-50.0, 35.0)),
    arc_of((-50.0, 0.0), (-50.0, 35.0), (-50.0, -35.0)),
  ]
  let s = loft(
    [
      profile_on(across(0.0), ring_at(0.0, 0.0, 40.0)),
      profile_on(across(100.0), ellipse(0.0, 0.0, 25.0, 80.0)),
      profile_on(across(200.0), slot),
      profile_on(across(300.0), ellipse(0.0, 0.0, 10.0, 30.0)),
    ],
    measured=true,
    by_segment=true,
  )
  let _ = sound(s)
  assert_eq(
    (faces_in(s), s.brep.edges.length(), s.brep.vertices.length()),
    (8, 18, 12),
  )
}

///|
test "sections of uneven widths loft" {
  let given = []
  for
    p in [
      (0.0, 12.354),
      (6.182971801232, 16.0),
      (9.715335, 25.4),
      (12.617678882943, 25.4),
    ] {
    let w = p.1
    let (a, b, c) = (v2(w, 2.4), v2(0.0, 3.4), v2(-w, 2.4))
    // the quadratic over the top, raised to a cubic
    given.push(
      profile_on(across(p.0), [
        line_of((-w, -2.4), (w, -2.4)),
        line_of((w, -2.4), (w, 2.4)),
        Cubic(
          p0=a,
          p1=a + (b - a).scale(2.0 / 3.0),
          p2=c + (b - c).scale(2.0 / 3.0),
          p3=c,
        ),
        line_of((-w, 2.4), (-w, -2.4)),
      ]),
    )
  }
  let _ = sound(loft(given))
}

///|
test "sections that share an edge on their planes' common line are a wedge" {
  let c = @det.cos(PI / 4.0)
  let low = profile_on(up(0.0), rect(0.0, 0.0, 20.0, 10.0))
  let tilted = profile_on(
    { ..up(0.0), y: v3(0.0, c, @det.sin(PI / 4.0)), },
    rect(0.0, 0.0, 20.0, 10.0),
  )
  let s = loft([low, tilted])
  let m = sound(s)
  assert_eq((faces_in(s), flat_faces(s)), (5, 5))
  close_to(m.volume, 1000.0 * c, 1.0e-9)
  close_to(m.area, 400.0 + 400.0 * @det.sin(PI / 8.0) + 100.0 * c, 1.0e-9)
}

///|
test "sections that share only part of a line are not supported" {
  // the original leaves the wall of no width out
  let _ = loft([
    profile_on(up(10.0), rect(0.0, 0.0, 10.0, 6.0)),
    profile_on(
      { origin: v3(0.0, 0.0, 0.0), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 0.0, 1.0), },
      rect(1.0, 0.0, 9.0, 10.0),
    ),
  ]) catch {
    Unsupported(_) => return
    e => fail("\{e}")
  }
  fail("built")
}

///|
test "a bore stays straight wherever its circles start" {
  let holed = (z, start) => {
    profile_on(up(z), sq(20.0), holes=[
      [Arc(center=v2(0.0, 0.0), radius=5.0, start~, sweep=TAU)],
    ])
  }
  for start in [0.0, PI / 2.0, 2.2] {
    close_to(
      sound(loft([holed(0.0, 0.0), holed(20.0, start)])).volume,
      32000.0 - 500.0 * PI,
      1.0e-9,
    )
  }
}

///|
test "square ends keep a straight loft at every order" {
  let squares = [profile_on(up(0.0), sq(5.0)), profile_on(up(7.0), sq(5.0))]
  let rings = [0.0, 5.0, 12.0].map(z => {
    profile_on(up(z), ring_at(0.0, 0.0, 5.0))
  })
  let frames = [0.0, 7.0].map(z => profile_on(up(z), sq(5.0), holes=[sq(2.0)]))
  let ends : Array[(Continuity, Continuity)] = [
    (G1, G1),
    (G2, G2),
    (G3, G3),
    (G2, G0),
    (G1, G3),
    (G0, G3),
    (G1, G0),
  ]
  for continuity in ends {
    let s = loft(squares, continuity~)
    let m = sound(s)
    close_to(m.volume, 700.0, 1.0e-9)
    close_to(m.area, 480.0, 1.0e-9)
    assert_eq(faces_in(s), 6)
    close_to(sound(loft(rings, continuity~)).volume, 300.0 * PI, 1.0e-9)
    let s = loft(frames, continuity~)
    close_to(sound(s).volume, 588.0, 1.0e-9)
    assert_eq(faces_in(s), 10)
  }
}

///|
test "square ends between a small and a large square have the closed form" {
  let flare = [profile_on(up(0.0), sq(5.0)), profile_on(up(12.0), sq(10.0))]
  let c = 194.0.sqrt()
  let (z1, z2) = (c / 3.0, 12.0 - c / 3.0)
  // Simpson's rule on (2 half side)^2 z' along a corner's row
  let n = 4000
  let mut sum = 0.0
  for i in 0..<=n {
    let v = i.to_double() / n.to_double()
    let half = 5.0 + 5.0 * (3.0 * v * v - 2.0 * v * v * v)
    let dz = 3.0 *
      (
        (1.0 - v) * (1.0 - v) * z1 +
        2.0 * (1.0 - v) * v * (z2 - z1) +
        v * v * (12.0 - z2)
      )
    let w = if i == 0 || i == n { 1.0 } else if i % 2 == 1 { 4.0 } else { 2.0 }
    sum = sum + w * 4.0 * half * half * dz
  }
  let orders : Array[Continuity] = [G1, G2, G3]
  let v = []
  for o in orders {
    v.push(sound(loft(flare, continuity=(o, o))).volume)
  }
  close_to(v[0], sum / (3.0 * n.to_double()), 1.0e-9)
  assert_true((v[0] - v[1]).abs() > 1.0e-6 && (v[1] - v[2]).abs() > 1.0e-6)
}

///|
test "square ends between shifted squares have the closed form's centre" {
  let given = [
    profile_on(up(0.0), rect(0.0, 0.0, 10.0, 10.0)),
    profile_on(up(8.0), rect(6.0, 0.0, 16.0, 10.0)),
  ]
  let s = loft(given, continuity=(G1, G1))
  let m = sound(s)
  close_to(m.volume, 800.0, 1.0e-9)
  assert_true((m.centre - v3(8.0, 5.0, 4.0)).len() < 1.0e-7)
  assert_eq(faces_in(s), 6)
  // one square end: x = 6 v^2, z = 2 v (1 - v) c / 2 + 8 v^2 with c = 10, whose integral of
  // x z' over v is 6 (10 / 3 - 1)
  let m = sound(loft(given, continuity=(G1, G0)))
  close_to(m.volume, 800.0, 1.0e-9)
  assert_true((m.centre.x - (5.0 + 14.0 / 8.0)).abs() < 1.0e-7)
}

///|
test "end conditions the loft can't take are refused" {
  let given = [profile_on(up(0.0), sq(5.0)), profile_on(up(12.0), sq(10.0))]
  let why = (
    given : Array[Profile],
    c : (Continuity, Continuity),
    leave : Leave,
  ) => {
    let _ = loft(given, continuity=c, leave=(leave, Leave::default())) catch {
      e => return "\{e}"
    }
    "built"
  }
  for
    l in [
      ({ angle: 86.0, strength: 1.0, } : Leave),
      { angle: @double.not_a_number, strength: 1.0, },
      { angle: 0.0, strength: 0.0, },
      { angle: 0.0, strength: 3.0, },
    ] {
    assert_eq(
      why(given, (G0, G0), l),
      "the loft's first section takes an angle within 85 degrees either way and a strength above 0 and below 3",
    )
  }
  let some : Leave = { angle: 10.0, strength: 1.0, }
  assert_eq(
    why(given, (G0, G1), some),
    "an end angle or strength needs both ends of the loft at g0: set the continuity to g0, or set both ends back to angle 0 and strength 1",
  )
  let holed = [0.0, 7.0].map(z => profile_on(up(z), sq(5.0), holes=[sq(2.0)]))
  assert_true(
    why(holed, (G0, G0), some).contains(
      "an end angle on a loft whose sections have holes",
    ),
  )
}

///|
fn counted(s : Solid) -> (Int32, Int32, Int32) {
  (faces_in(s), s.brep.edges.length(), s.brep.vertices.length())
}

///|
test "a loft to a point is a pyramid or a cone" {
  let s = loft_to_point([profile_on(up(0.0), sq(10.0))], v3(0.0, 0.0, 15.0))
  close_to(sound(s).volume, 2000.0, 1.0e-9)
  assert_eq(counted(s), (5, 8, 5))
  assert_eq(s.origins.iter().filter(o => o is StartCap).count(), 1)
  all_named(s, [4])
  let half = [
    line_of((-20.0, 0.0), (20.0, 0.0)),
    arc_of((0.0, 0.0), (20.0, 0.0), (-20.0, 0.0)),
  ]
  for z in [0.0, 60.0] {
    // from above and from below
    let s = loft_to_point(
      [profile_on(up(z), ring_at(0.0, 0.0, 15.0))],
      v3(0.0, 0.0, 30.0),
    )
    let m = sound(s)
    close_to(m.volume, PI * 2250.0, 1.0e-9)
    close_to(m.area, PI * 225.0 + PI * 15.0 * 1125.0.sqrt(), 1.0e-9)
    assert_eq(counted(s), (2, 2, 2))
  }
  let s = loft_to_point([profile_on(up(0.0), half)], v3(0.0, 0.0, 5.5))
  close_to(sound(s).volume, PI * 200.0 * 5.5 / 3.0, 1.0e-9)
  assert_eq(counted(s), (3, 4, 3))
}

///|
test "a loft to a point with a tangent tip is a dome" {
  for apex in [(0.0, 0.0, 15.0), (4.0, -7.0, -15.0), (14.0, 5.0, 15.0)] {
    let s = loft_to_point(
      [profile_on(up(0.0), sq(10.0))],
      v3(apex.0, apex.1, apex.2),
      tangent=true,
    )
    close_to(sound(s).volume, 4000.0, 1.0e-9)
    assert_eq(counted(s), (5, 8, 5))
    all_named(s, [4])
  }
  let s = loft_to_point(
    [profile_on(up(0.0), ring_at(0.0, 0.0, 10.0))],
    v3(0.0, 0.0, 10.0),
    tangent=true,
  )
  let m = sound(s)
  close_to(m.volume, 2000.0 * PI / 3.0, 1.0e-9)
  close_to(m.area, 300.0 * PI, 1.0e-9)
  assert_eq(counted(s), (2, 2, 2))
}

///|
test "sections to a point are placed by their drawn curves" {
  let made = (cuts : Array[Double]) => {
    let given = []
    for k in 0..<3 {
      let k = k.to_double()
      given.push(arch(up(30.0 * k), 1.0 - 0.2 * k, cuts))
    }
    let s = loft_to_point(given, v3(0.0, 5.0, 100.0))
    (sound(s), faces_in(s))
  }
  let (a, b) = (made([]), made([0.25]))
  assert_eq(a.1, b.1)
  close_to(b.0.volume, a.0.volume, 1.0e-9)
  close_to(b.0.area, a.0.area, 1.0e-9)
  assert_true((a.0.centre - b.0.centre).len() < 1.0e-7)
}

///|
test "a loft to a point through a bulge" {
  let s = loft_to_point(
    [profile_on(up(0.0), sq(5.0)), profile_on(up(3.0), sq(5.0))],
    v3(0.0, 0.0, 6.0),
  )
  let v = sound(s).volume
  assert_true(v > 200.0 && v < 600.0)
}

///|
test "points a loft can't reach are refused" {
  let why = (
    given : Array[Profile],
    apex : (Double, Double, Double),
    tangent : Bool,
  ) => {
    let _ = loft_to_point(given, v3(apex.0, apex.1, apex.2), tangent~) catch {
      e => return "\{e}"
    }
    "built"
  }
  let base = profile_on(up(0.0), sq(5.0))
  let mid = profile_on(up(3.0), sq(4.0))
  assert_eq(
    why([], (0.0, 0.0, 5.0), false),
    "a loft to a point needs a profile",
  )
  for tangent in [false, true] {
    assert_eq(
      why([base], (1.0, 1.0, 0.0), tangent),
      "the apex lies in the section's plane",
    )
    assert_eq(
      why([base], (1.0, 1.0, @double.not_a_number), tangent),
      "loft to a point: bad section or apex",
    )
  }
  assert_true(why([base, mid], (0.0, 0.0, 2.0), false) != "built")
  assert_true(why([base, mid], (0.0, 0.0, 9.0), true) != "built")
  let holed = profile_on(up(0.0), sq(5.0), holes=[sq(1.0)])
  assert_eq(
    why([holed], (0.0, 0.0, 5.0), false),
    "not supported yet: lofting a section with holes to a point",
  )
}

///|
test "a loft keeps its shape wherever it lies" {
  let at_shift = (x : Double, y : Double, z : Double) => {
    let plane = (h : Double) => { ..up(z + h), origin: v3(x, y, z + h), }
    let quarters = Array::makei(4, i => {
      @values.Seg2::Arc(
        center=v2(0.0, 0.0),
        radius=2.0,
        start=i.to_double() * PI / 2.0,
        sweep=PI / 2.0,
      )
    })
    [
      profile_on(plane(0.0), sq(2.0)),
      profile_on(plane(10.0), quarters),
      profile_on(plane(16.0), sq(6.0)),
    ]
  }
  let plain = (Leave::default(), Leave::default())
  for leave in [plain, ({ angle: 0.0, strength: 1.2, }, Leave::default())] {
    let first = sound(loft(at_shift(0.0, 0.0, 0.0), measured=true, leave~))
    for
      d in [
        (0.0, 0.0, 60.0),
        (0.0, 0.0, -8.0),
        (0.0, 0.0, -16.0),
        (0.0, 0.0, 1000.0),
        (500.0, -300.0, 1000.0),
      ] {
      let m = sound(loft(at_shift(d.0, d.1, d.2), measured=true, leave~))
      close_to(m.volume, first.volume, 1.0e-7)
      close_to(m.area, first.area, 1.0e-7)
    }
  }
}

///|
test "ends that fold the walls are refused" {
  let rings = [0.0, 2.0].map(z => profile_on(up(z), ring_at(0.0, 0.0, 0.8)))
  let leaving = (angle : Double, strength : Double) => {
    let l : Leave = { angle, strength, }
    loft(rings, leave=(l, l))
  }
  let _ = leaving(-80.0, 2.9) catch {
    e => {
      assert_true("\{e}".contains("fold") && "\{e}".contains("both"))
      let _ = sound(leaving(-20.0, 1.2))
      return
    }
  }
  fail("built")
}
