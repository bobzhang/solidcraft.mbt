// The tests of `solidcore/crates/solidcore-ops/src/wall_scan_tests.rs` on the same members, their
// sections drawn with their radii and swept instead of joined from boxes and rounded. Left out: the
// counts of rays, which are the original kernel's.

///|
/// A closed outline of lines, its square corners rounded by the third numbers.
fn ws_outline(corners : Array[(Double, Double, Double)]) -> @values.Loop2 {
  let n = corners.length()
  let at = (i : Int32) => {
    let c = corners[(i + n) % n]
    @values.vec2(c.0, c.1)
  }
  let unit = (v : @values.Vec2) => v.scale(1.0 / v.len2().sqrt())
  let segs : Array[@values.Seg2] = []
  let cut = (i : Int32, toward : Int32) => {
    at(i) + unit(at(toward) - at(i)).scale(corners[(i + n) % n].2)
  }
  for i in 0..<n {
    let r = corners[i].2
    let (from, to) = (cut(i, i - 1), cut(i, i + 1))
    if r > 0.0 {
      let center = from + (to - at(i))
      let a = @det.atan2(from.y - center.y, from.x - center.x)
      let b = @det.atan2(to.y - center.y, to.x - center.x)
      let mut sweep = b - a
      if sweep > @values.TAU / 2.0 {
        sweep -= @values.TAU
      } else if sweep < -@values.TAU / 2.0 {
        sweep += @values.TAU
      }
      segs.push(Arc(center~, radius=r, start=a, sweep~))
    }
    segs.push(Line(a=to, b=cut(i + 1, i)))
  }
  { segs, }
}

///|
/// A section in x and z swept along y from -150 to 150.
fn ws_along_y(
  outer : Array[(Double, Double, Double)],
  holes~ : Array[Array[(Double, Double, Double)]] = [],
) -> @brep.Brep raise Failure {
  let plane : @values.Plane = {
    origin: @values.vec3(0.0, 150.0, 0.0),
    x: @values.vec3(1.0, 0.0, 0.0),
    y: @values.vec3(0.0, 0.0, 1.0),
  }
  prism_of(
    plane,
    { outer: ws_outline(outer), holes: holes.map(ws_outline), },
    0.0,
    300.0,
  ).brep
}

///|
fn ws_box(
  corner : (Double, Double, Double),
  size : (Double, Double, Double),
) -> @brep.Brep raise Failure {
  let (x, y, z) = corner
  let (a, b, c) = size
  let region : @values.Region2 = {
    outer: ws_outline([
      (x, y, 0.0),
      (x + a, y, 0.0),
      (x + a, y + b, 0.0),
      (x, y + b, 0.0),
    ]),
    holes: [],
  }
  prism_of(@values.plane_xy, region, z, z + c).brep
}

///|
/// A cylinder up z from `base`.
fn ws_post(
  base : (Double, Double, Double),
  r : Double,
  h : Double,
) -> @brep.Brep raise Failure {
  prism_of(
    @values.plane_xy,
    {
      outer: @values.Loop2::circle(@values.vec2(base.0, base.1), r),
      holes: [],
    },
    base.2,
    base.2 + h,
  ).brep
}

///|
/// A cylinder along y from `y`, its axis at `x`, `z`.
fn ws_bar(
  x : Double,
  y : Double,
  z : Double,
  r : Double,
  h : Double,
) -> @brep.Brep raise Failure {
  let plane : @values.Plane = {
    origin: @values.vec3(x, y, z),
    x: @values.vec3(0.0, 0.0, 1.0),
    y: @values.vec3(1.0, 0.0, 0.0),
  }
  prism_of(
    plane,
    { outer: @values.Loop2::circle(@values.vec2(0.0, 0.0), r), holes: [], },
    0.0,
    h,
  ).brep
}

///|
fn ws_with(
  a : @brep.Brep,
  b : @brep.Brep,
  kind : BooleanKind,
) -> @brep.Brep raise {
  guard boolean_brep(a, b, kind) is Some((made, _)) else {
    fail("nothing left")
  }
  made
}

///|
/// An I-section along y: flanges `b` wide and `tf` thick from z = 0 and up to z = `h`, a web `tw` thick
/// centred on x = 0, root radii `r`.
fn ws_i_section(
  b : Double,
  h : Double,
  tw : Double,
  tf : Double,
  r : Double,
) -> @brep.Brep raise Failure {
  let (b, w) = (b / 2.0, tw / 2.0)
  ws_along_y([
    (-b, 0.0, 0.0),
    (b, 0.0, 0.0),
    (b, tf, 0.0),
    (w, tf, r),
    (w, h - tf, r),
    (b, h - tf, 0.0),
    (b, h, 0.0),
    (-b, h, 0.0),
    (-b, h - tf, 0.0),
    (-w, h - tf, r),
    (-w, tf, r),
    (-b, tf, 0.0),
  ])
}

///|
fn ws_v(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
/// The query on `face` with the plane through `origin` along `x` and `y`, the member along world y,
/// looking 500 deep and 5 in front.
fn ws_query(
  face : Int32,
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  points~ : Array[(Double, Double)] = [],
  lines~ : Array[((Double, Double), (Double, Double))] = [],
  front~ : Double = 5.0,
) -> WallQuery {
  let p = (q : (Double, Double)) => @values.vec2(q.0, q.1)
  {
    faces: [face],
    origin,
    x,
    y,
    section_axis: ws_v(0.0, 1.0, 0.0),
    reach: 500.0,
    front,
    points: points.map(p),
    lines: lines.map(l => (p(l.0), p(l.1))),
  }
}

///|
/// The query on the face met from below at `at`, in the plane z = 0.
fn ws_below(
  b : @brep.Brep,
  at : (Double, Double),
  points~ : Array[(Double, Double)] = [],
  lines~ : Array[((Double, Double), (Double, Double))] = [],
  front~ : Double = 5.0,
) -> WallQuery raise {
  ws_query(
    ws_hit(b, ws_v(at.0, at.1, -1.0), ws_v(0.0, 0.0, 1.0)),
    ws_v(0.0, 0.0, 0.0),
    ws_v(1.0, 0.0, 0.0),
    ws_v(0.0, 1.0, 0.0),
    points~,
    lines~,
    front~,
  )
}

///|
/// The face the ray from `from` along `dir` meets first.
fn ws_hit(
  b : @brep.Brep,
  from : @values.Vec3,
  dir : @values.Vec3,
) -> Int32 raise {
  let hits = @boolean.Caster::new(b).hits(from, dir)
  guard !hits.is_empty() else { fail("the ray meets nothing") }
  let mut best = hits[0]
  for h in hits {
    if h.distance < best.distance {
      best = h
    }
  }
  best.face
}

///|
fn ws_tol(b : @brep.Brep) -> Double raise Failure {
  zone_of_size(box_size(exact_box(b)))
}

///|
fn ws_scan(b : @brep.Brep, q : WallQuery) -> WallScan raise {
  guard wall_scan(b, q, ws_tol(b)) is Some(s) else { fail("no scan") }
  s
}

///|
fn ws_word(v : WallVerdict) -> String {
  match v {
    Flat => "flat"
    RootRadius => "root"
    CornerRadius => "corner"
    Behind => "behind"
    Off => "off"
    Open => "open"
    Proud => "proud"
  }
}

///|
fn ws_words(vs : Array[WallVerdict]) -> String {
  vs.map(ws_word).join(" ")
}

///|
fn ws_runs(runs : Array[WallRun]) -> String {
  ws_words(runs.map(r => r.verdict))
}

///|
fn ws_close(a : Double, b : Double, within~ : Double = 1.0e-6) -> Unit raise {
  if !((a - b).abs() < within) {
    fail("\{a} is not \{b}")
  }
}

///|
/// The flange's outside face of a UC-like section, in the plane z = 0.
fn ws_uc_flange(points : Array[(Double, Double)]) -> WallScan raise {
  let b = ws_i_section(200.0, 200.0, 8.0, 12.0, 10.0)
  ws_scan(b, ws_below(b, (50.0, 0.0), points~))
}

///|
test "the taper limit is a fourteen percent slope" {
  ws_close(TAPER_COS, 1.0 / (1.0 + 0.14 * 0.14).sqrt(), within=1.0e-15)
}

///|
test "an i section flange is behind over the web and flat beside it" {
  let s = ws_uc_flange([(0.0, 0.0), (50.0, 0.0), (120.0, 0.0)])
  assert_eq(ws_words(s.points), "behind flat off")
  ws_close(s.thickness, 12.0)
  assert_true(!s.tube && !s.taper)
}

///|
test "a query only over the web still reads behind" {
  // the wall comes from the body's back faces, not from the query's other points
  let s = ws_uc_flange([(0.0, 0.0)])
  assert_eq(ws_words(s.points), "behind")
  ws_close(s.thickness, 12.0)
}

///|
test "an i section web has root radii and flanges" {
  let b = ws_i_section(200.0, 400.0, 8.0, 12.0, 10.0)
  // the web's side at x = 4, the plane's y up the section's height, z = -x into the web
  let q = ws_query(
    ws_hit(b, ws_v(10.0, 0.0, 200.0), ws_v(-1.0, 0.0, 0.0)),
    ws_v(4.0, 0.0, 200.0),
    ws_v(0.0, -1.0, 0.0),
    ws_v(0.0, 0.0, 1.0),
    points=[(0.0, 170.0), (0.0, 182.0), (0.0, 195.0)],
  )
  let s = ws_scan(b, q)
  assert_eq(ws_words(s.points), "flat root proud")
  ws_close(s.thickness, 8.0)
}

///|
test "a box section face has corner radii and a far wall" {
  let b = ws_along_y(
    [
      (-100.0, 0.0, 25.0),
      (100.0, 0.0, 25.0),
      (100.0, 200.0, 25.0),
      (-100.0, 200.0, 25.0),
    ],
    holes=[
      [
        (-90.0, 10.0, 0.0),
        (-90.0, 190.0, 0.0),
        (90.0, 190.0, 0.0),
        (90.0, 10.0, 0.0),
      ],
    ],
  )
  let s = ws_scan(b, ws_below(b, (0.0, 0.0), points=[(0.0, 0.0), (90.0, 0.0)]))
  assert_eq(ws_words(s.points), "flat corner")
  assert_true(s.tube)
  // a flat ray leaves the tube by the far wall's outside, 200 deep; a radius gives no exit
  ws_close(s.exits[0], 200.0)
  assert_eq(s.exits[1], 0.0)
  ws_close(s.thickness, 10.0)
}

///|
test "between an i section's flanges is open not a tube" {
  // beside the web the ray passes the near flange, the open space and the far flange
  let s = ws_uc_flange([(50.0, 0.0)])
  assert_eq(ws_words(s.points), "flat")
  assert_true(!s.tube)
  ws_close(s.thickness, 12.0)
  // the hole stops at the near flange: it leaves the member 12 deep
  ws_close(s.exits[0], 12.0)
}

///|
/// The two flange toes of an I-section 300 wide and deep at x = 150, coplanar faces of one body, as one
/// mating face: a point on either toe is flat through the flange's 300, a point between them is off.
test "both flange toes as one face are flat and off between" {
  let b = ws_i_section(300.0, 300.0, 8.0, 10.0, 10.0)
  let low = ws_hit(b, ws_v(151.0, 0.0, 5.0), ws_v(-1.0, 0.0, 0.0))
  let high = ws_hit(b, ws_v(151.0, 0.0, 295.0), ws_v(-1.0, 0.0, 0.0))
  assert_true(low != high)
  // the plane's x up world z from z = 150, z = x × y into the member (−X)
  let q = ws_query(
    high,
    ws_v(150.0, 0.0, 150.0),
    ws_v(0.0, 0.0, 1.0),
    ws_v(0.0, 1.0, 0.0),
    points=[(-145.0, 0.0), (145.0, 0.0), (0.0, 0.0)],
  )
  assert_eq(ws_words(ws_scan(b, q).points), "off flat off")
  let s = ws_scan(b, { ..q, faces: [high, low], })
  assert_eq(ws_words(s.points), "flat flat off")
  ws_close(s.thickness, 300.0)
  ws_close(s.exits[0], 300.0)
  ws_close(s.exits[1], 300.0)
}

///|
test "a stiffener welded behind is behind" {
  let plate = ws_box((-100.0, -100.0, 0.0), (200.0, 200.0, 20.0))
  let rib = ws_box((-5.0, -100.0, 20.0), (10.0, 200.0, 50.0))
  let b = ws_with(plate, rib, Join)
  let s = ws_scan(b, ws_below(b, (40.0, 0.0), points=[(0.0, 0.0), (40.0, 0.0)]))
  assert_eq(ws_words(s.points), "behind flat")
  ws_close(s.thickness, 20.0)
}

///|
test "a tapered flange is flat with taper" {
  // 20 thick at the origin; a 20% slope is no back face, so no wall
  for row in [(0.08, "flat", true, 20.0), (0.2, "behind", false, 0.0)] {
    let (slope, want, taper, thick) = row
    // a plate 100 x 100 from z = 0 whose back face rises `slope` along x through z = 20
    let plane : @values.Plane = {
      origin: ws_v(0.0, 50.0, 0.0),
      x: ws_v(1.0, 0.0, 0.0),
      y: ws_v(0.0, 0.0, 1.0),
    }
    let outer = ws_outline([
      (-50.0, 0.0, 0.0),
      (50.0, 0.0, 0.0),
      (50.0, 20.0 + 50.0 * slope, 0.0),
      (-50.0, 20.0 - 50.0 * slope, 0.0),
    ])
    let b = prism_of(plane, { outer, holes: [], }, 0.0, 100.0).brep
    let s = ws_scan(b, ws_below(b, (0.0, 0.0), points=[(0.0, 0.0)]))
    assert_eq(ws_words(s.points), want)
    assert_eq(s.taper, taper)
    ws_close(s.thickness, thick)
  }
}

///|
test "a round bar lying on the face is proud" {
  // a bar R 10 along y on the plate's face, its axis 8 in front of it: near its side the ray enters the
  // bar's convex face within its radius of the plane, which is no corner radius
  let plate = ws_box((-100.0, -100.0, 0.0), (200.0, 200.0, 20.0))
  let b = ws_with(plate, ws_bar(50.0, -100.0, -8.0, 10.0, 200.0), Join)
  let q = ws_below(
    b,
    (0.0, 0.0),
    points=[(59.9, 0.0), (50.0, 0.0), (0.0, 0.0)],
    front=20.0,
  )
  assert_eq(ws_words(ws_scan(b, q).points), "proud proud flat")
}

///|
test "an existing hole reads open" {
  let plate = ws_box((-100.0, -100.0, 0.0), (200.0, 200.0, 20.0))
  let b = ws_with(plate, ws_post((50.0, 0.0, -1.0), 11.0, 22.0), Cut)
  let q = ws_below(b, (0.0, 0.0), points=[(50.0, 0.0), (0.0, 0.0), (150.0, 0.0)])
  assert_eq(ws_words(ws_scan(b, q).points), "open flat off")
}

///|
test "scan line runs change where the verdict does" {
  let b = ws_i_section(200.0, 200.0, 8.0, 12.0, 10.0)
  let tol = ws_tol(b)
  let s = ws_scan(
    b,
    ws_below(b, (50.0, 0.0), lines=[((-150.0, 0.0), (150.0, 0.0))]),
  )
  assert_eq(s.lines.length(), 1)
  let runs = s.lines[0]
  assert_eq(ws_runs(runs), "off flat behind flat off")
  assert_eq(runs[0].from, 0.0)
  for
    row in [
      (1, -100.0, 2.0),
      (2, -14.0, 10.0),
      (3, 14.0, 10.0),
      (4, 100.0, 2.0),
    ] {
    let (run, x, within) = row
    let at = -150.0 + 300.0 * runs[run].from
    ws_close(at, x, within=WALL_LINE_TOLERANCE + within * tol + 1.0e-12)
  }
}

///|
test "a query the kernel refuses is none" {
  let b = ws_box((0.0, 0.0, 0.0), (10.0, 10.0, 10.0))
  let good = ws_query(
    0,
    ws_v(0.0, 0.0, 0.0),
    ws_v(1.0, 0.0, 0.0),
    ws_v(0.0, 1.0, 0.0),
  )
  let o = @values.vec2(0.0, 0.0)
  for
    q in [
      { ..good, faces: [0, 99], },
      { ..good, faces: [], },
      { ..good, faces: Array::make(65, 0), },
      { ..good, points: [@values.vec2(@double.not_a_number, 0.0)], },
      { ..good, reach: 2001.0, },
      { ..good, lines: Array::make(257, (o, @values.vec2(1.0, 0.0))), },
    ] {
    assert_true(wall_scan(b, q, 1.0e-5) is None)
  }
}

///|
test "a channel web's scan lines" {
  // 10 lines up the web's inside face, 230 long, 2 apart along the channel: off, the flange proud, the
  // root radius, the flat web and back again. The channel: 200 deep and 75 wide, its web 8 thick from
  // x = 0, its flanges 12 thick reaching to x = 75, root radii 8.
  let b = ws_along_y([
    (0.0, -100.0, 0.0),
    (75.0, -100.0, 0.0),
    (75.0, -88.0, 0.0),
    (8.0, -88.0, 8.0),
    (8.0, 88.0, 8.0),
    (75.0, 88.0, 0.0),
    (75.0, 100.0, 0.0),
    (0.0, 100.0, 0.0),
  ])
  let q = ws_query(
    ws_hit(b, ws_v(20.0, 0.0, 0.0), ws_v(-1.0, 0.0, 0.0)),
    ws_v(8.0, 0.0, 0.0),
    ws_v(0.0, 0.0, 1.0),
    ws_v(0.0, 1.0, 0.0),
    front=170.0,
    lines=Array::makei(10, i => {
      let y = -60.0 + 2.0 * i.to_double()
      ((-115.0, y), (115.0, y))
    }),
  )
  for runs in ws_scan(b, q).lines {
    assert_eq(ws_runs(runs), "off proud root flat root proud off")
    // the flanges' tips at ±100 and inner faces at ±88 within 0.01
    for row in [(1, -100.0), (2, -88.0), (5, 88.0), (6, 100.0)] {
      ws_close(
        -115.0 + 230.0 * runs[row.0].from,
        row.1,
        within=WALL_LINE_TOLERANCE + 1.0e-12,
      )
    }
  }
}

///|
test "a point over a chamfered edge of the face is off" {
  // a 45° chamfer 5 on the face's edge at x = 100: at x = 97.5 the ray enters the chamfer 2.5 behind
  // the plane, and must not start its off rays inside the material
  let b = ws_along_y([
    (-100.0, 0.0, 0.0),
    (95.0, 0.0, 0.0),
    (100.0, 5.0, 0.0),
    (100.0, 20.0, 0.0),
    (-100.0, 20.0, 0.0),
  ])
  let s = ws_scan(b, ws_below(b, (0.0, 0.0), points=[(97.5, 0.0), (0.0, 0.0)]))
  assert_eq(ws_words(s.points), "off flat")
}

///|
test "a holed face's open and off" {
  // a 200 square plate 20 thick with two Ø22 holes at x = ±50: each hole's centre and 16 rim points 9
  // out, and 4 lines across both holes and past the plate's edges
  let mut b = ws_box((-100.0, -100.0, 0.0), (200.0, 200.0, 20.0))
  let points = []
  for cx in [-50.0, 50.0] {
    b = ws_with(b, ws_post((cx, 0.0, -1.0), 11.0, 22.0), Cut)
    points.push((cx, 0.0))
    for i in 0..<16 {
      let a = i.to_double() * @values.TAU / 16.0
      points.push((cx + 9.0 * @det.cos(a), 9.0 * @det.sin(a)))
    }
  }
  points.push((150.0, 0.0))
  let lines = [-6.0, -2.0, 2.0, 6.0].map(y => ((-150.0, y), (150.0, y)))
  let s = ws_scan(b, ws_below(b, (0.0, 0.0), points~, lines~))
  let last = s.points.length() - 1
  for i, v in s.points {
    assert_eq(ws_word(v), if i == last { "off" } else { "open" })
  }
  for runs in s.lines {
    assert_eq(ws_runs(runs), "off flat open flat open flat off")
  }
}

///|
test "each scan line reads the same alone or after others" {
  // A box tube along y (200 × 200, wall 10) with a round pad R 15 along the far wall's inside at x 40,
  // and a window through the +x side wall for y < 0. Over the pad a ray crosses the hollow between the
  // near wall and the pad: open through the window for y < 0, enclosed for y > 0 (a tube, whose far wall
  // is the curved pad there: behind).
  let tube = ws_along_y(
    [
      (-100.0, 0.0, 0.0),
      (100.0, 0.0, 0.0),
      (100.0, 200.0, 0.0),
      (-100.0, 200.0, 0.0),
    ],
    holes=[
      [
        (-90.0, 10.0, 0.0),
        (-90.0, 190.0, 0.0),
        (90.0, 190.0, 0.0),
        (90.0, 10.0, 0.0),
      ],
    ],
  )
  let padded = ws_with(tube, ws_bar(40.0, -150.0, 190.0, 15.0, 300.0), Join)
  let window = ws_box((85.0, -151.0, 50.0), (20.0, 151.0, 100.0))
  let b = ws_with(padded, window, Cut)
  let open = ((-80.0, -75.0), (80.0, -75.0))
  let closed = ((-80.0, 75.0), (80.0, 75.0))
  let alone = ws_scan(b, ws_below(b, (0.0, 0.0), lines=[closed]))
  assert_eq(ws_runs(alone.lines[0]), "flat behind flat")
  let both = ws_scan(b, ws_below(b, (0.0, 0.0), lines=[open, closed]))
  assert_eq(ws_runs(both.lines[0]), "flat")
  assert_eq(ws_runs(both.lines[1]), "flat behind flat")
  for i, r in both.lines[1] {
    assert_eq(r.from, alone.lines[0][i].from)
  }
}
