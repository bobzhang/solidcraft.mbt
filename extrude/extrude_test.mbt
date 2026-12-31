// The hashes and numbers are those of bodies SolidCraft itself made of the same profiles.

///|
using @extrude {extrude_region, extrude_regions, type Extruded, type FaceOrigin}

///|
using @values {type Vec2, type Seg2, type Loop2, type Region2, type Plane}

///|
const TURN : Double = 6.283185307179586

///|
/// The order of two words in a dictionary.
fn by_letters(a : String, b : String) -> Int32 {
  for i in 0..<a.length() {
    guard b.get(i) is Some(q) && a.get(i) is Some(p) else { return 1 }
    if p != q {
      return p.compare(q)
    }
  }
  a.length().compare(b.length())
}

///|
/// One number for a whole record, its every bit counted.
fn hash(json : Json, seed : UInt64) -> UInt64 {
  let mix = (bits : UInt64) => (seed ^ bits) * 0x100000001b3UL
  match json {
    Null => seed
    True => mix(1)
    False => mix(2)
    Number(x, ..) => mix(x.reinterpret_as_uint64())
    String(s) => mix(s.length().to_uint64())
    Array(items) => items.fold(init=seed, (h, x) => hash(x, h))
    Object(map) => {
      let keys = map.keys().to_array()
      keys.sort_by(by_letters)
      keys.fold(init=seed, (h, k) => hash(map.get(k).unwrap_or(Json::null()), h))
    }
  }
}

///|
fn sum(body : Extruded) -> String raise {
  body.brep.validate()
  assert_eq(body.origins.length(), body.brep.faces.length())
  hash(body.brep.to_json(), 0xcbf29ce484222325UL).to_string(radix=16)
}

///|
fn v(x : Double, y : Double) -> Vec2 {
  { x, y, }
}

///|
fn polygon(points : Array[Vec2]) -> Loop2 {
  let n = points.length()
  { segs: Array::makei(n, i => Line(a=points[i], b=points[(i + 1) % n])), }
}

///|
fn hole(x : Double, y : Double, r : Double) -> Loop2 {
  { segs: [Arc(center=v(x, y), radius=r, start=TURN, sweep=-TURN)], }
}

///|
fn rectangle(a : Vec2, b : Vec2) -> Loop2 {
  polygon([a, v(b.x, a.y), b, v(a.x, b.y)])
}

///|
fn plate() -> Region2 {
  { outer: rectangle(v(0, 0), v(40, 30)), holes: [hole(15, 12, 5)], }
}

///|
let tilted : Plane = {
  origin: { x: 3, y: -7, z: 11, },
  x: { x: 0.6, y: 0.64, z: 0.48, },
  y: { x: -0.8, y: 0.48, z: 0.36, },
}

///|
test "a plate with a round hole" {
  let body = extrude_region(@values.plane_xy, plate(), 0, 10)
  assert_eq(sum(body), "761fe89e7a88aa55")
  let brep = body.brep
  guard brep.faces[0].surface is Plane(origin~, u_axis~, v_axis~) else {
    fail("the first face is not flat")
  }
  assert_eq(origin, { x: 47.5, y: -12.500000000000004, z: 10, })
  assert_eq(u_axis, { x: 0, y: 1, z: 0, })
  assert_eq(v_axis, { x: -1, y: 0, z: 0, })
  assert_true(brep.edges.all(e => e.tolerance == 2.0e-5))
  let side = (l : Int32, s : Int32) => FaceOrigin::Side(loop_=l, segments=[s])
  assert_eq(body.origins, [
    EndCap,
    side(1, 0),
    StartCap,
    side(0, 0),
    side(0, 1),
    side(0, 2),
    side(0, 3),
  ])
}

///|
test "a plate on a tilted plane, and below its plane" {
  let body = extrude_region(tilted, plate(), 0, 10)
  assert_eq(sum(body), "31ed22b9e7c0f2ed")
  let body = extrude_region(@values.plane_xy, plate(), -50, -40)
  assert_eq(sum(body), "b8202b3ceb6c7fe9")
  // the ends may come either way round
  let other = extrude_region(@values.plane_xy, plate(), -40, -50)
  assert_eq(sum(other), "b8202b3ceb6c7fe9")
}

///|
test "a disc and arcs both ways round" {
  let disc : Region2 = {
    outer: { segs: [Arc(center=v(0, 0), radius=8, start=0, sweep=TURN)], },
    holes: [],
  }
  let body = extrude_region(@values.plane_xy, disc, 0, 3)
  assert_eq(sum(body), "885d13af64b13b8d")
  assert_eq(body.origins, [Side(loop_=0, segments=[0]), EndCap, StartCap])
  let arcs : Region2 = {
    outer: {
      segs: [
        Arc(
          center=v(10, 5.333333333333333),
          radius=11.333333333333334,
          start=-2.651635327336065,
          sweep=2.1616780010823367,
        ),
        Line(a=v(20, 0), b=v(20, 15)),
        Arc(
          center=v(10, 20.333333333333332),
          radius=11.333333333333332,
          start=-0.489957326253728,
          sweep=-2.161678001082337,
        ),
        Line(a=v(0, 15), b=v(0, 0)),
      ],
    },
    holes: [],
  }
  let body = extrude_region(@values.plane_xy, arcs, 0, 11)
  assert_eq(sum(body), "7cd055732e27bfc0")
}

///|
test "a conic and a Bézier of degree 5" {
  let conic : Region2 = {
    outer: {
      segs: [
        Line(a=v(0, 0), b=v(30, 0)),
        Conic(a=v(30, 0), apex=v(12, 20), b=v(0, 0), w=0.6666666666666667),
      ],
    },
    holes: [],
  }
  let body = extrude_region(@values.plane_xy, conic, 0, 5)
  assert_eq(sum(body), "a816edace3cd85eb")
  let bezier : Region2 = {
    outer: {
      segs: [
        Line(a=v(0, 0), b=v(20, -25)),
        Line(a=v(20, -25), b=v(40, 0)),
        Bezier([v(40, 0), v(32, 5), v(24, 12), v(16, -9), v(8, 15), v(0, 0)]),
      ],
    },
    holes: [],
  }
  let body = extrude_region(@values.plane_xy, bezier, 0, 8)
  assert_eq(sum(body), "284a866c8f51ca1c")
}

///|
test "the pieces of one spline make one wall" {
  let r : Region2 = {
    outer: {
      segs: [
        Line(a=v(0, 0), b=v(0, -15)),
        Line(a=v(0, -15), b=v(40, -15)),
        Line(a=v(40, -15), b=v(40, 0)),
        Cubic(p0=v(40, 0), p1=v(30, 12), p2=v(26, 1.5), p3=v(21, 2.25)),
        Cubic(p0=v(21, 2.25), p1=v(16, 3), p2=v(10, 15), p3=v(0, 0)),
      ],
    },
    holes: [],
  }
  let body = extrude_region(tilted, r, 0, 4.5, one_curve=(_, _) => true)
  assert_eq(sum(body), "9a00185d48bf331a")
  assert_eq(body.origins[2], Side(loop_=0, segments=[3, 4]))
  let apart = extrude_region(tilted, r, 0, 4.5)
  apart.brep.validate()
  assert_eq(apart.brep.faces.length(), 7)
}

///|
test "an ellipse of four conics" {
  let conic = (a, apex, b) => Seg2::Conic(a~, apex~, b~, w=0.7071067811865476)
  let (a, b) = (v(16, 6), v(-0.545975903361994, 7.797409637607478))
  let (c, d) = (v(-14, -2), v(2.545975903361994, -3.797409637607478))
  let r : Region2 = {
    outer: {
      segs: [
        conic(a, v(14.454024096638006, 11.797409637607478), b),
        conic(b, v(-15.545975903361994, 3.797409637607478), c),
        conic(c, v(-12.454024096638006, -7.797409637607478), d),
        conic(d, v(17.545975903361995, 0.20259036239252204), a),
      ],
    },
    holes: [],
  }
  let body = extrude_region(@values.plane_xy, r, 0, 7, one_curve=(_, _) => true)
  assert_eq(sum(body), "6dd7aaa133c6b703")
}

///|
test "several holes" {
  let holes = [
    hole(10, 10, 3),
    hole(50, 10, 3),
    hole(50, 30, 3),
    hole(10, 30, 3),
  ]
  holes.push(polygon([v(22, 12), v(22, 28), v(38, 28), v(38, 12)]))
  let r : Region2 = { outer: rectangle(v(0, 0), v(60, 40)), holes, }
  let body = extrude_region(@values.plane_xy, r, 0, 6)
  assert_eq(sum(body), "d72a42738c107c03")
}

///|
/// The plane of the wall over the line from `a` to `b`: a point and its two axes.
fn wall(
  body : Extruded,
  segment : Int32,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise {
  let at = body.origins.search(Side(loop_=0, segments=[segment]))
  guard at is Some(i) &&
    body.brep.faces[i].surface is Plane(origin~, u_axis~, v_axis~) else {
    fail("no flat wall")
  }
  (origin, u_axis, v_axis)
}

///|
// crates/kernel-solidcore/src/face_source_tests.rs, the wall's own plane
test "a wall stands square to its line, whatever its ends and depth" {
  let cases : Array[(Double, Double, Double, Double)] = [
    (3, 23, 0, 7),
    (-9, 43, -3, 19),
  ]
  for x in cases {
    let (lo, hi, start, end) = x
    let r : Region2 = { outer: rectangle(v(2, lo), v(12, hi)), holes: [], }
    let body = extrude_region(@values.plane_xy, r, start, end)
    let (origin, x, y) = wall(body, 3)
    assert_eq(origin.x, 2)
    assert_eq((x.x, y.x), (0, 0))
  }
}

///|
test "a turned arc of most of a circle is one wall either way round" {
  let sweep = TURN * 5.0 / 6.0
  let end = v(10.0 * @det.cos(sweep), 10.0 * @det.sin(sweep))
  let there : Array[Seg2] = [
    Arc(center=v(0, 0), radius=10, start=0, sweep~),
    Line(a=end, b=v(10, 0)),
  ]
  let back : Array[Seg2] = [
    Line(a=v(10, 0), b=end),
    Arc(center=v(0, 0), radius=10, start=sweep, sweep=-sweep),
  ]
  for segs in [there, back] {
    let r : Region2 = { outer: { segs, }, holes: [], }
    let body = extrude_region(@values.plane_xy, r, 0, 7)
    body.brep.validate()
    assert_eq(body.brep.faces.length(), 4)
  }
}

///|
test "a ring" {
  let r : Region2 = {
    outer: { segs: [Arc(center=v(0, 0), radius=10, start=0, sweep=TURN)], },
    holes: [hole(0, 0, 9)],
  }
  for ends in ([(0, 7), (-7, 0), (-7, 7)] : Array[(Double, Double)]) {
    let body = extrude_region(@values.plane_xy, r, ends.0, ends.1)
    body.brep.validate()
    assert_eq(body.brep.faces.length(), 4)
    for loop_ in 0..<2 {
      assert_true(body.origins.contains(Side(loop_~, segments=[0])))
    }
  }
}

///|
// solidcore-ops/tests/sweep.rs, a_run_of_collinear_profile_lines_sweeps_as_one_line
test "lines that carry on one another make one wall" {
  let points = [v(0, 0), v(3.14, 0), v(3.39, 0), v(4.8, 0), v(4.8, 5), v(0, 5)]
  let r : Region2 = { outer: polygon(points), holes: [], }
  let body = extrude_region(@values.plane_xy, r, 0, 2)
  body.brep.validate()
  assert_eq(body.brep.faces.length(), 6)
  assert_true(body.origins.contains(Side(loop_=0, segments=[0, 1, 2])))
  let whole : Region2 = { outer: rectangle(v(0, 0), v(4.8, 5)), holes: [], }
  assert_true(extrude_region(@values.plane_xy, whole, 0, 2).brep == body.brep)
}

///|
// solidcore-ops/tests/sweep.rs, the profiles of #22184
test "a Bézier that turns sharply at an end gets walls of its own there" {
  let a = 225.0 * (TURN / 360.0)
  let profile = (leg : Vec2) => {
    (
      {
        outer: {
          segs: [
            Cubic(p0=v(-30, -20), p1=v(-10, 20), p2=leg, p3=v(30, 15)),
            Line(a=v(30, 15), b=v(30, -20)),
            Line(a=v(30, -20), b=v(-30, -20)),
          ],
        },
        holes: [],
      } : Region2)
  }
  let sharp = v(30.0 + 0.05 * @det.cos(a), 15.0 + 0.05 * @det.sin(a))
  let body = extrude_region(@values.plane_yz, profile(sharp), 2, 12)
  body.brep.validate()
  assert_true(body.brep.faces.length() >= 6)
  let body = extrude_region(@values.plane_yz, profile(v(18, 12)), 2, 12)
  body.brep.validate()
  assert_eq(body.brep.faces.length(), 5)
}

///|
test "regions are extruded each on its own" {
  let a : Region2 = { outer: rectangle(v(0, 0), v(10, 10)), holes: [], }
  let b : Region2 = { outer: rectangle(v(20, 0), v(30, 10)), holes: [], }
  let bodies = extrude_regions(@values.plane_xy, [a, b], 0, 2)
  assert_eq(bodies.length(), 2)
  assert_true(bodies[0] == extrude_region(@values.plane_xy, a, 0, 2))
  assert_true(bodies[1] == extrude_region(@values.plane_xy, b, 0, 2))
}

///|
fn refusal(
  plane : Plane,
  regions : Array[Region2],
  start : Double,
  end : Double,
) -> String {
  try extrude_regions(plane, regions, start, end) catch {
    Invalid(s) => "Invalid: \{s}"
    Failed(s) => "Failed: \{s}"
  } noraise {
    _ => "none"
  }
}

///|
test "what is refused, and how" {
  let xy = @values.plane_xy
  let nan = @double.not_a_number
  let r = plate()
  assert_eq(refusal(xy, [r], 1, 1), "Invalid: extrude distance is zero")
  assert_eq(refusal(xy, [], 0, 1), "Invalid: no profile selected")
  assert_eq(refusal(xy, [r], nan, 1), "Invalid: start = NaN")
  assert_eq(refusal(xy, [r], 0, 1.0e7), "Invalid: end = 10000000")
  let bent = { ..xy, x: { x: 2, y: 0, z: 0, }, }
  assert_eq(
    refusal(bent, [r], 0, 1),
    "Invalid: extrude frame is not finite and orthonormal",
  )
  let flat : Region2 = { outer: polygon([v(0, 0), v(1, 0)]), holes: [], }
  assert_eq(refusal(xy, [flat], 0, 1), "Invalid: profile has no area")
  let bad : Region2 = { ..r, holes: [hole(nan, 0, 1)], }
  assert_eq(refusal(xy, [bad], 0, 1), "Invalid: non-finite profile")
  // a loop that does not close bounds no solid
  let open : Region2 = {
    outer: { segs: polygon([v(0, 0), v(9, 0), v(9, 9)]).segs[:2].to_owned(), },
    holes: [],
  }
  assert_true(refusal(xy, [open], 0, 1).has_prefix("Failed: "))
}

///|
test "hostile numbers and loops never stop the program" {
  let xy = @values.plane_xy
  let odd = [
    0.0, 1.0, -1.0, 1.0e-12, 1.0e-6, 1.0e12, 1.0e200, 1.7e308, -1.7e308, 5.0e-324,
    @double.infinity, @double.not_a_number,
  ]
  let mut refused = 0
  let try_it = (r : Region2) => {
    if refusal(xy, [r], -1, 2) != "none" {
      refused += 1
    }
    ignore(
      extrude_region(xy, r, -1, 2, one_curve=(_, _) => true) catch {
        _ => return
      },
    )
    ignore(@extrude.extrude_on_frame(xy, r, -1, 2) catch { _ => return })
  }
  for a in odd {
    for b in odd {
      let segs : Array[Seg2] = [
        Line(a=v(0, 0), b=v(a, b)),
        Arc(center=v(0, 0), radius=a, start=b, sweep=TURN),
        Arc(center=v(b, 0), radius=5, start=0, sweep=a),
        Cubic(p0=v(0, 0), p1=v(a, b), p2=v(b, a), p3=v(a, a)),
        Conic(a=v(0, 0), apex=v(9, b), b=v(3, 1), w=a),
        Bezier([v(0, 0), v(a, b), v(b, a), v(1, a), v(b, b)]),
        Bezier([v(a, b)]),
        Bezier([]),
      ]
      for s in segs {
        try_it({ outer: { segs: [s], }, holes: [], })
        try_it({ outer: { segs: [s, s], }, holes: [{ segs: [], }], })
        try_it({ outer: rectangle(v(0, 0), v(9, 9)), holes: [{ segs: [s], }], })
        let closed = polygon([v(0, 0), v(9, 0), v(9, 9)]).segs
        closed.push(s)
        try_it({ outer: { segs: closed, }, holes: [], })
      }
    }
  }
  try_it({ outer: { segs: [], }, holes: [], })
  assert_true(refused > 4000)
}

///|
/// A side shorter than corners are told apart by shrinks to a point, and its wall to a line: no solid. At
/// 9.3e-6 mm the app says "SMLib's result is not a closed solid"; from 1.07e-5 mm it builds the wall.
test "a side too short to have a wall" {
  let region = (s : Double) => {
    let loop_ = @values.Loop2::polygon([
      @values.vec2(0.0, 0.0),
      @values.vec2(s, 0.0),
      @values.vec2(12.0 + s, 20.784609690826528),
      @values.vec2(-15.0, 25.0),
      @values.vec2(-20.0, 3.0),
    ])
    ({ outer: loop_, holes: [], } : @values.Region2)
  }
  let made = s => {
    let _ = @extrude.extrude_region(@values.plane_xy, region(s), 0.0, 12.0) catch {
      _ => return false
    }
    true
  }
  assert_eq([1.24e-6, 9.3e-6, 1.07e-5, 1.0e-4].map(made), [
    false, false, true, true,
  ])
}
