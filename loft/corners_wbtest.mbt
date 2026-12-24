// Sweeps along paths with corners. The paths, profiles and closed forms are those of
// crates/kernel-solidcore/src/smlib_sweeps_tests.rs, tests.rs and issue_12126_tests.rs, whose
// tolerances are kept or made tighter; the others are new.

///|
/// Straight lines through the points, on the plane z = 0 or any other.
fn lines(points : Array[(Double, Double, Double)]) -> Array[@dress.PathPiece] {
  let out : Array[@dress.PathPiece] = []
  for i in 1..<points.length() {
    let (a, b) = (points[i - 1], points[i])
    let (a, b) = (v3(a.0, a.1, a.2), v3(b.0, b.1, b.2))
    let x = unit3(b - a).unwrap_or(axis_z)
    let y = unit3(
      x.cross(if x.z.abs() < 0.9 { axis_z } else { v3(1.0, 0.0, 0.0) }),
    ).unwrap_or(axis_z)
    let plane : @values.Plane = { origin: a, x, y, }
    out.push({ plane, seg: line_of((0.0, 0.0), (distance(a, b), 0.0)), })
  }
  out
}

///|
/// Merged counts: what the app shows.
fn shown(s : Solid) -> (Int32, Int32, Int32) raise {
  let c = @counts.merged(s.brep)
  (c.faces, c.edges, c.vertices)
}

///|
test "a sweep round a corner meets in a mitre" {
  // a 2 x 2 square along an L of two 10 mm lines
  let l = lines([(0.0, 0.0, 0.0), (0.0, 0.0, 10.0), (10.0, 0.0, 10.0)])
  let s = sweep(up(0.0), region_of(sq(1.0)), l)
  close_to(sound(s).volume, 80.0, 1.0e-12)
  // 30 up then 40 across: each leg's four walls, those in the bend's plane one round the corner
  let l = lines([(0.0, 0.0, 0.0), (0.0, 0.0, 30.0), (40.0, 0.0, 30.0)])
  let s = sweep(up(0.0), region_of(rect(-4.0, -2.5, 4.0, 2.5)), l)
  let m = sound(s)
  close_to(m.volume, 2800.0, 1.0e-12)
  close_to(m.area, 80.0 + 2.0 * (8.0 * 70.0) + 2.0 * (5.0 * 70.0), 1.0e-12)
  assert_eq(counted(s), (8, 18, 12))
  assert_eq(shown(s), (8, 18, 12))
  assert_eq(s.origins.iter().filter(o => o is StartCap).count(), 1)
  assert_eq(s.origins.iter().filter(o => o is EndCap).count(), 1)
  let seen = s.origins
    .iter()
    .filter_map(o => {
      if o is Side(segments~, ..) {
        Some(segments)
      } else {
        None
      }
    })
    .to_array()
  assert_eq(seen.length(), 6)
  for k in 0..<4 {
    assert_true(seen.contains([[k]]))
  }
  assert_true(s.brep.faces.iter().all(f => f.surface is Plane(..)))
}

///|
test "a sweep round a closed path with corners has no caps" {
  // a square of side 40, begun half way along a side, the section square to it there
  let path = lines([
    (20.0, 0.0, 0.0),
    (20.0, 20.0, 0.0),
    (-20.0, 20.0, 0.0),
    (-20.0, -20.0, 0.0),
    (20.0, -20.0, 0.0),
    (20.0, 0.0, 0.0),
  ])
  let plane : @values.Plane = {
    origin: v3(20.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let s = sweep(plane, region_of(rect(-2.0, -1.0, 2.0, 1.0)), path)
  let m = sound(s)
  close_to(m.volume, 8.0 * 160.0, 1.0e-12)
  close_to(m.area, 2.0 * (44.0 * 44.0 - 36.0 * 36.0) + 8.0 * 80.0, 1.0e-12)
  // a picture frame: the flat rings at its front and back, four sides out and four in
  assert_eq(counted(s), (10, 24, 16))
  assert_eq(shown(s), (10, 24, 16))
  assert_true(s.origins.iter().all(o => o is Side(..)))
  // begun at a corner
  let path = lines([
    (20.0, 20.0, 0.0),
    (-20.0, 20.0, 0.0),
    (-20.0, -20.0, 0.0),
    (20.0, -20.0, 0.0),
    (20.0, 20.0, 0.0),
  ])
  let plane : @values.Plane = {
    origin: v3(20.0, 20.0, 0.0),
    x: v3(0.0, 1.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let s = sweep(plane, region_of(rect(-2.0, -1.0, 2.0, 1.0)), path)
  close_to(sound(s).volume, 8.0 * 160.0, 1.0e-12)
  assert_eq(counted(s), (10, 24, 16))
  // a round one: four tubes that meet in ellipses
  let s = pipe(path, 4.0)
  close_to(sound(s).volume, 4.0 * PI * 160.0, 1.0e-10)
  assert_eq(counted(s), (4, 8, 4))
  assert_eq(shown(s), (4, 8, 4))
}

///|
test "a mitred pipe" {
  let l = lines([(0.0, 0.0, 0.0), (30.0, 0.0, 0.0), (30.0, 30.0, 0.0)])
  let s = pipe(l, 4.0)
  let m = sound(s)
  close_to(m.volume, 4.0 * PI * 60.0, 1.0e-10)
  close_to(m.area, 4.0 * PI * 60.0 + 8.0 * PI, 1.0e-10)
  assert_eq(counted(s), (4, 5, 3))
  assert_eq(shown(s), (4, 5, 3))
  let s = pipe(l, 4.0, wall=0.5)
  close_to(sound(s).volume, 1.75 * PI * 60.0, 1.0e-10)
  assert_eq(shown(s), (6, 10, 6))
  // corners in different planes, and far from square
  let l = lines([
    (0.0, 0.0, 0.0),
    (30.0, 0.0, 0.0),
    (45.0, 40.0, 0.0),
    (45.0, 40.0, 25.0),
    (10.0, 60.0, 30.0),
  ])
  let mut length = 0.0
  for p in l {
    length = length + seg_length(p.seg)
  }
  let s = pipe(l, 4.0)
  close_to(sound(s).volume, 4.0 * PI * length, 1.0e-10)
  assert_eq(shown(s), (6, 9, 5))
}

///|
/// #13543: up 9, right 12, up 9, then half a turn of radius 10 back over the start.
test "a run that curls back behind its mitre keeps its end" {
  let path = [
    ..lines([
      (0.0, 0.0, 0.0),
      (0.0, 9.0, 0.0),
      (12.0, 9.0, 0.0),
      (12.0, 18.0, 0.0),
    ]),
    ..on_flat([Arc(center=v2(2.0, 18.0), radius=10.0, start=0.0, sweep=PI)]),
  ]
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(0.0, 0.0, 1.0),
    y: v3(1.0, 0.0, 0.0),
  }
  let s = sweep(plane, region_of(sq(0.75)), path)
  let m = sound(s)
  close_to(m.volume, 2.25 * (30.0 + 10.0 * PI), 1.0e-9)
  assert_true(distance(m.min, v3(-8.75, 0.0, -0.75)) < 1.0e-6)
  assert_true(distance(m.max, v3(12.75, 28.75, 0.75)) < 1.0e-6)
}

///|
/// #23185: arcs and corners round one closed path, the profile far out of its plane.
test "a closed path with arcs and corners" {
  let line = (a, b) => {
    ({ plane: up(0.0), seg: line_of(a, b), } : @dress.PathPiece)
  }
  let round = (c : (Double, Double), radius : Double, start : Double) => {
    (
      {
        plane: up(0.0),
        seg: Arc(center=v2(c.0, c.1), radius~, start~, sweep=half),
      } : @dress.PathPiece)
  }
  let across : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let path = [
    line((169.5, 0.0), (169.5, 165.0)),
    round((165.0, 165.0), 4.5, 0.0),
    line((165.0, 169.5), (-165.0, 169.5)),
    round((-165.0, 165.0), 4.5, half),
    line((-169.5, 165.0), (-169.5, -141.5)),
    line((-169.5, -141.5), (169.5, -141.5)),
    line((169.5, -141.5), (169.5, 0.0)),
  ]
  let profile = region_of(
    poly([(169.5, -488.5), (169.5, -489.0), (176.0, -489.0), (176.0, -482.0)]),
  )
  let area = 24.375
  let first = 0.25 * 6.5 * 6.5 + 6.5 * 6.5 * 6.5 / 3.0
  let straight = 165.0 + 330.0 + 306.5 + 339.0 + 141.5
  let want = area * straight + PI * (4.5 * area + first) + 4.0 * first
  let m = sound(sweep(across, profile, path))
  close_to(m.volume, want, 1.0e-9)
  assert_true(m.centre.x.abs() < 1.0e-9)
  close_to(m.min.x, -176.0, 1.0e-9)
  close_to(m.max.x, 176.0, 1.0e-9)
  close_to(m.min.y, -148.0, 1.0e-9)
  close_to(m.max.y, 176.0, 1.0e-9)
  // inside the path, 200 above it
  let path = [
    line((30.0, 0.0), (30.0, 20.0)),
    round((20.0, 20.0), 10.0, 0.0),
    line((20.0, 30.0), (-20.0, 30.0)),
    round((-20.0, 20.0), 10.0, half),
    line((-30.0, 20.0), (-30.0, -30.0)),
    line((-30.0, -30.0), (30.0, -30.0)),
    line((30.0, -30.0), (30.0, 0.0)),
  ]
  let s = sweep(across, region_of(rect(26.0, 200.0, 30.0, 204.0)), path)
  let m = sound(s)
  close_to(m.volume, 16.0 * (200.0 + PI * 8.0 - 8.0), 1.0e-9)
  assert_true(m.centre.x.abs() < 1.0e-9)
}

///|
/// #19621: six lobes and six valleys round (60, 60), turning both ways, from either start.
test "a closed path of arcs that turn both ways" {
  let centre = v2(60.0, 60.0)
  let at = (r : Double, deg : Double) => {
    centre + from_angle(deg * PI / 180.0).scale(r)
  }
  let d = (2500.0 - 1200.0 * 3.0.sqrt()).sqrt()
  let alpha = @det.acos((900.0 + d * d - 1600.0) / (60.0 * d))
  let beta = @det.acos((1600.0 + d * d - 900.0) / (80.0 * d))
  let length = 6.0 * (12.0 * (TAU - 2.0 * alpha) + 2.0 * (d - 12.0) * beta)
  close_to(length, 277.22588372877, 1.0e-12)
  let lobe = (k : Int32) => at(30.0, 60.0 * k.to_double())
  let valley = (k : Int32) => at(40.0, 30.0 + 60.0 * k.to_double())
  let touch = (k : Int32, j : Int32) => {
    let (p, q) = (lobe(k), valley(j))
    p + (q - p).scale(12.0 / d)
  }
  let arc = (a : @values.Vec2, center : @values.Vec2, sweep : Double) => {
    let r = a - center
    let seg : @values.Seg2 = Arc(
      center~,
      radius=len_of(r),
      start=@det.atan2(r.y, r.x),
      sweep~,
    )
    seg
  }
  let path = []
  for k in 0..<6 {
    path.push(arc(touch(k, (k + 5) % 6), lobe(k), TAU - 2.0 * alpha))
    path.push(arc(touch(k, k), valley(k), -2.0 * beta))
  }
  let (a, c) = (touch(0, 5), lobe(0))
  let along = v3(c.y - a.y, a.x - c.x, 0.0).scale(1.0 / 12.0)
  let plane : @values.Plane = {
    origin: v3(a.x, a.y, 0.0),
    x: axis_z.cross(along),
    y: axis_z,
  }
  let s = sweep(plane, region_of(rect(-4.0, -12.5, 4.0, 12.5)), on_flat(path))
  close_to(sound(s).volume, 200.0 * length, 1.0e-9)
}

///|
/// A triangle drawn at the start of the path, half way up its line, half way round its arc:
/// the same body.
test "a profile drawn part way along its path" {
  let path = on_flat([
    line_of((-20.0, -15.0), (-20.0, 15.0)),
    Arc(center=v2(-15.0, 15.0), radius=5.0, start=PI, sweep=-half),
  ])
  let tri = region_of(poly([(-22.0, 0.0), (-18.0, 0.0), (-22.0, 4.0)]))
  let at = (y : Double) => {
    ({ ..up(0.0), origin: v3(0.0, y, 0.0), y: axis_z, } : @values.Plane)
  }
  let round = {
    let (c, k, a) = (v3(-15.0, 15.0, 0.0), v3(0.0, 0.0, -1.0), PI / 4.0)
    let p = at(15.0)
    (
      {
        origin: c + turned_about(p.origin - c, k, a),
        x: turned_about(p.x, k, a),
        y: turned_about(p.y, k, a),
      } : @values.Plane)
  }
  let want = sound(sweep(at(-15.0), tri, path))
  for plane in [at(0.0), round] {
    let got = sound(sweep(plane, tri, path))
    close_to(got.volume, want.volume, 1.0e-9)
    assert_true(distance(got.min, want.min) < 1.0e-6)
    assert_true(distance(got.max, want.max) < 1.0e-6)
  }
  let beside : @values.Plane = {
    origin: v3(-10.0, 0.0, 0.0),
    x: v3(0.0, -1.0, 0.0),
    y: axis_z,
  }
  // past the path's end: the original carries it along ahead of the path
  assert_eq(
    why_not(() => sweep(beside, tri, path)),
    Unsupported("a profile drawn ahead of its path or behind it"),
  )
}

///|
test "corners that are refused" {
  let flat = (points : Array[(Double, Double)]) => {
    lines(points.map(p => (p.0, p.1, 0.0)))
  }
  // back on itself
  assert_eq(
    why_not(() => {
      pipe(
        on_flat([
          line_of((0.0, 0.0), (30.0, 0.0)),
          line_of((30.0, 0.0), (0.0, 0.0)),
        ]),
        4.0,
      )
    }),
    Invalid("the path turns back on itself at a corner"),
  )
  // a step too short for its mitres
  let step = flat([(0.0, 0.0), (30.0, 0.0), (30.0, 1.0), (60.0, 1.0)])
  let _ = sound(pipe(step, 0.9))
  let back = flat([(0.0, 0.0), (30.0, 0.0), (30.0, 1.0), (0.0, 1.0)])
  assert_eq(
    why_not(() => pipe(back, 1.1)),
    Unsupported("a line of the path too short for the mitres at its ends"),
  )
  // the sides of a square meet across it
  let square = flat([
    (0.0, 0.0),
    (40.0, 0.0),
    (40.0, 40.0),
    (0.0, 40.0),
    (0.0, 0.0),
  ])
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(0.0, 1.0, 0.0),
    y: axis_z,
  }
  let bar = region_of(rect(-1.0, -1.0, 25.0, 1.0))
  assert_true(why_not(() => sweep(plane, bar, square)) is Unsupported(_))
  // crossing a leg before the last
  let loop_ = flat([
    (0.0, 0.0),
    (30.0, 0.0),
    (30.0, 20.0),
    (10.0, 20.0),
    (10.0, -20.0),
  ])
  assert_true(why_not(() => pipe(loop_, 2.0)) is Unsupported(_))
  // a corner beside a bend
  let bend = on_flat([
    line_of((0.0, 0.0), (30.0, 0.0)),
    Arc(center=v2(30.0, 10.0), radius=10.0, start=-half, sweep=half),
    line_of((40.0, 10.0), (70.0, 10.0)),
  ])
  assert_eq(
    why_not(() => pipe(bend, 2.0)),
    Unsupported("a path with a corner at the end of a bend"),
  )
}

///|
test "a profile aslant to a straight path leans along it" {
  // the tunnel of tunnel-rim-round-0.69.0.sc: an arched section on x = 0, its path climbing
  let arch = region_of([
    line_of((0.0, -1.0), (0.0, 1.2)),
    Arc(center=v2(-3.0, 1.2), radius=3.0, start=0.0, sweep=PI / 2.0),
    line_of((-3.0, 4.2), (-6.0, 4.2)),
    line_of((-6.0, 4.2), (-6.0, -1.0)),
    line_of((-6.0, -1.0), (0.0, -1.0)),
  ])
  let side : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(0.0, 1.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let area = 6.0 * 5.2 - 9.0 + 9.0 * PI / 4.0
  let s = sweep(side, arch, lines([(0.0, 0.0, 0.0), (3.0, 0.0, -0.692604573)]))
  close_to(sound(s).volume, area * 3.0, 1.0e-12)
  assert_eq(counted(s), (7, 15, 10))
  assert_eq(shown(s), (7, 15, 10))
  assert_eq(s.brep.faces.iter().filter(f => f.surface is Plane(..)).count(), 6)
  for k in 0..<5 {
    assert_true(s.origins.contains(Side(loop_=0, segments=[[k]])))
  }
  // in two lines, against the plane's normal, and with a round hole
  let holed : @values.Region2 = {
    outer: { segs: rect(-5.0, -5.0, 5.0, 5.0), },
    holes: [
      { segs: [Arc(center=v2(1.0, 0.0), radius=2.0, start=0.3, sweep=-TAU)], },
    ],
  }
  let l = lines([(0.0, 0.0, 0.0), (-3.0, 0.0, 1.0), (-9.0, 0.0, 3.0)])
  let s = sweep(side, holed, l)
  let m = sound(s)
  close_to(m.volume, (100.0 - 4.0 * PI) * 9.0, 1.0e-12)
  assert_eq(shown(s), (7, 15, 10))
  // the start cap is where the path starts
  for i, o in s.origins {
    if o is StartCap && s.brep.faces[i].surface is Plane(origin~, ..) {
      assert_true(origin.x.abs() < 1.0e-9)
    }
  }
  assert_true(
    why_not(() => sweep({ ..side, origin: v3(1.0, 0.0, 0.0), }, arch, l))
    is Unsupported(_),
  )
}
