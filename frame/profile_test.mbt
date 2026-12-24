// The tests of crates/doc/src/frame_tests.rs about the profile library itself. Expected values are
// worked out by hand: rectangles and circles, and composite rectangles by the parallel-axis theorem;
// each fillet adds or removes a spandrel of (1 − π/4) r². The tests of the records a design holds
// (expressions, saving), of a sketch's corners, end caps, mounting plates and joint plates belong to
// the features that use them.

///|
const SPANDREL : Double = 1.0 - PI / 4.0

///|
fn profile(
  kind : String,
  dims : Array[(String, Double)],
) -> @frame.Profile raise {
  @frame.Profile::of(kind, Map::from_array(dims))
}

///|
fn ccw(l : @values.Loop2) -> Bool {
  l.signed_area() > 0.0
}

///|
fn closed(l : @values.Loop2) -> Bool {
  let n = l.segs.length()
  Array::makei(n, k => {
    let a = @profile.Seg2Geom::end(l.segs[k])
    let b = @profile.Seg2Geom::start(l.segs[(k + 1) % n])
    (a - b).len2() <= 1.0e-9
  })
  .iter()
  .all(c => c)
}

///|
fn sec(p : @frame.Profile) -> @frame.Section raise {
  let r = p.region()
  assert_true(closed(r.outer) && ccw(r.outer))
  for h in r.holes {
    assert_true(closed(h) && !ccw(h))
  }
  let s = @frame.section(r)
  // The exact boundary integral agrees with the loops' own areas.
  close(
    s.area,
    r.holes.fold(init=r.outer.signed_area(), (a, h) => a + h.signed_area()),
    "area against the loops'",
  )
  s
}

///|
/// The section against rectangles given as (x0, y0, x1, y1), combined.
fn check_rects(
  s : @frame.Section,
  parts : Array[(Double, Double, Double, Double)],
) -> Unit raise {
  let sum = (f : ((Double, Double, Double, Double)) -> Double) => {
    parts.fold(init=0.0, (t, p) => t + f(p))
  }
  let area = (p : (Double, Double, Double, Double)) => (p.2 - p.0) * (p.3 - p.1)
  let a = sum(area)
  let cx = sum(p => area(p) * (p.0 + p.2) / 2.0) / a
  let cy = sum(p => area(p) * (p.1 + p.3) / 2.0) / a
  let sq = (x : Double) => x * x
  close(s.area, a, "area")
  close(s.centroid.x, cx, "centroid x")
  close(s.centroid.y, cy, "centroid y")
  close(
    s.ixx,
    sum(p => area(p) * (sq(p.3 - p.1) / 12.0 + sq((p.1 + p.3) / 2.0 - cy))),
    "Ixx",
  )
  close(
    s.iyy,
    sum(p => area(p) * (sq(p.2 - p.0) / 12.0 + sq((p.0 + p.2) / 2.0 - cx))),
    "Iyy",
  )
}

///|
fn cube(x : Double) -> Double {
  x * x * x
}

///|
test "a bar is a rectangle" {
  let s = sec(profile("bar", [("width", 40.0), ("height", 10.0)]))
  close(s.area, 400.0, "area")
  close(s.ixx, 40.0 * 1000.0 / 12.0, "Ixx = b h³ / 12")
  close(s.iyy, 10.0 * 64000.0 / 12.0, "Iyy = h b³ / 12")
  close(s.ixy, 0.0, "Ixy")
  close(s.width, 40.0, "width")
  close(s.height, 10.0, "height")
}

///|
test "a rounded bar loses four spandrels" {
  let s = sec(
    profile("bar", [("width", 30.0), ("height", 20.0), ("corner_radius", 4.0)]),
  )
  close(s.area, 600.0 - 4.0 * SPANDREL * 16.0, "area")
  // Fully rounded: a 20 × 20 bar with radius 10 is a circle.
  let s = sec(
    profile("bar", [("width", 20.0), ("height", 20.0), ("corner_radius", 10.0)]),
  )
  close(s.area, PI * 100.0, "fully rounded area")
  close(s.ixx, PI * 10000.0 / 4.0, "fully rounded Ixx")
}

///|
test "a round bar and tube" {
  let s = sec(RoundBar(diameter=20.0))
  close(s.area, PI * 100.0, "bar area")
  close(s.ixx, PI * 160000.0 / 64.0, "bar Ixx = π d⁴ / 64")
  close(s.iyy, s.ixx, "bar Iyy")
  let s = sec(RoundTube(diameter=42.4, wall=3.2))
  let d = 42.4 - 6.4
  close(s.area, PI / 4.0 * (42.4 * 42.4 - d * d), "tube area")
  close(
    s.ixx,
    PI / 64.0 * (42.4 * cube(42.4) - d * cube(d)),
    "tube Ixx = π (D⁴ − d⁴) / 64",
  )
}

///|
test "a rect tube, sharp and rounded" {
  let s = sec(
    profile("rect_tube", [
      ("width", 60.0),
      ("height", 40.0),
      ("wall", 3.0),
      ("outer_radius", 0.0),
    ]),
  )
  close(s.area, 60.0 * 40.0 - 54.0 * 34.0, "sharp area")
  close(s.ixx, (60.0 * cube(40.0) - 54.0 * cube(34.0)) / 12.0, "sharp Ixx")
  close(s.iyy, (40.0 * cube(60.0) - 34.0 * cube(54.0)) / 12.0, "sharp Iyy")
  // Defaults: outer radius 2 t = 6, inner radius 3.
  let p = profile("rect_tube", [
    ("width", 40.0),
    ("height", 40.0),
    ("wall", 3.0),
  ])
  assert_true(
    p.filled() ==
    RectTube(
      width=40.0,
      height=40.0,
      wall=3.0,
      outer_radius=Some(6.0),
      inner_radius=Some(3.0),
    ),
  )
  let s = sec(p)
  let outer = 1600.0 - 4.0 * SPANDREL * 36.0
  let inner = 34.0 * 34.0 - 4.0 * SPANDREL * 9.0
  close(s.area, outer - inner, "rounded area")
  close(s.centroid.x, 0.0, "centroid x")
  close(s.ixy, 0.0, "Ixy")
}

///|
fn angle(
  a : Double,
  b : Double,
  t : Double,
  root? : Double,
  toe? : Double,
) -> @frame.Profile {
  Angle(width=a, height=b, thickness=t, root_radius=root, toe_radius=toe)
}

///|
test "a sharp angle matches two rectangles" {
  let (a, b, t) = (60.0, 40.0, 5.0)
  let s = sec(angle(a, b, t, root=0.0, toe=0.0))
  let (x, y) = (-a / 2.0, -b / 2.0)
  check_rects(s, [(x, y, x + a, y + t), (x, y + t, x + t, y + b)])
  assert_true(
    s.ixy.abs() > 1.0,
    msg="an unequal angle has a product of inertia",
  )
}

///|
test "an angle's root adds and its toes remove spandrels" {
  let t = 5.0
  let s = sec(angle(50.0, 50.0, t))
  // Defaults: root radius t, toe radius t / 2.
  close(
    s.area,
    t * (100.0 - t) + SPANDREL * t * t - 2.0 * SPANDREL * (t / 2.0) * (t / 2.0),
    "area",
  )
  // An equal angle is symmetric about its diagonal.
  close(s.centroid.x, s.centroid.y, "centroid on the diagonal")
  close(s.ixx, s.iyy, "Ixx = Iyy")
}

///|
fn channel(
  h : Double,
  b : Double,
  tw : Double,
  tf : Double,
  root? : Double,
  toe? : Double,
  slope? : Double,
) -> @frame.Profile {
  Channel(
    height=h,
    width=b,
    web=tw,
    flange=tf,
    root_radius=root,
    toe_radius=toe,
    flange_slope=slope,
  )
}

///|
fn beam(
  h : Double,
  b : Double,
  tw : Double,
  tf : Double,
  root? : Double,
) -> @frame.Profile {
  IBeam(height=h, width=b, web=tw, flange=tf, root_radius=root)
}

///|
test "a sharp channel and I beam match rectangles" {
  let (h, b, tw, tf) = (100.0, 50.0, 6.0, 8.0)
  let s = sec(channel(h, b, tw, tf, root=0.0))
  let (x, y) = (-b / 2.0, -h / 2.0)
  check_rects(s, [
    (x, y, x + b, y + tf),
    (x, y + tf, x + tw, y + h - tf),
    (x, y + h - tf, x + b, y + h),
  ])
  close(s.ixy, 0.0, "channel Ixy")
  let (tw, tf) = (4.5, 7.0)
  let s = sec(beam(h, b, tw, tf, root=0.0))
  let web = h - 2.0 * tf
  close(s.area, 2.0 * b * tf + web * tw, "I area")
  close(s.ixx, (b * cube(h) - (b - tw) * cube(web)) / 12.0, "I Ixx")
  close(s.iyy, (2.0 * tf * cube(b) + web * cube(tw)) / 12.0, "I Iyy")
  let s = sec(beam(h, b, tw, tf, root=7.0))
  close(
    s.area,
    2.0 * b * tf + web * tw + 4.0 * SPANDREL * 49.0,
    "root radii add four spandrels",
  )
  close(s.centroid.x, 0.0, "centroid x")
  close(s.centroid.y, 0.0, "centroid y")
}

///|
test "profiles name the point they were drawn about" {
  assert_true(angle(20.0, 20.0, 3.0).origin() == v2(-10.0, -10.0))
  assert_true(channel(100.0, 50.0, 6.0, 8.0).origin() == v2(-25.0, 0.0))
  let tube = profile("rect_tube", [
    ("width", 40.0),
    ("height", 40.0),
    ("wall", 3.0),
  ])
  assert_true(tube.origin() == v2(0.0, 0.0))
  // A member placed at a profile point keeps it on its line when the section is made larger.
  for size in [(50.0, 100.0), (75.0, 150.0)] {
    let p = channel(size.1, size.0, 6.0, 8.0)
    ignore(p.region())
    let at = p.origin() + v2(3.0, -4.0)
    close(at.x, -size.0 / 2.0 + 3.0, "point on the line, x")
    close(at.y, -4.0, "point on the line, y")
  }
}

///|
test "dimensions that do not fit are refused" {
  let bad : Array[@frame.Profile] = [
    Bar(width=1.7976931348623157e308, height=1.0, corner_radius=None),
    Bar(width=-1.0, height=1.0, corner_radius=None),
    Bar(width=0.0, height=1.0, corner_radius=None),
    Bar(width=10.0, height=10.0, corner_radius=Some(6.0)),
    RoundBar(diameter=1.0e300),
    RectTube(
      width=10.0,
      height=10.0,
      wall=5.0,
      outer_radius=None,
      inner_radius=None,
    ),
    RectTube(
      width=10.0,
      height=10.0,
      wall=1.0,
      outer_radius=Some(-1.0),
      inner_radius=None,
    ),
    RoundTube(diameter=10.0, wall=5.0),
    angle(10.0, 10.0, 10.0),
    angle(10.0, 10.0, 2.0, root=9.0),
    angle(10.0, 10.0, 2.0, toe=3.0),
    channel(10.0, 10.0, 2.0, 5.0),
    channel(10.0, 10.0, 10.0, 2.0),
    beam(100.0, 50.0, 5.0, 7.0, root=30.0),
  ]
  for v in [0.0 / 0.0, 1.0 / 0.0, -1.0 / 0.0] {
    bad.push(RoundBar(diameter=v))
    bad.push(
      RectTube(
        width=40.0,
        height=40.0,
        wall=3.0,
        outer_radius=Some(v),
        inner_radius=None,
      ),
    )
  }
  for p in bad {
    assert_true(message(() => ignore(p.region())) != "no error")
  }
  assert_eq(
    message(() => ignore(profile("bar", [("width", 1.0)]))),
    "a bar profile needs `height`",
  )
  assert_eq(
    message(() => {
      ignore(profile("bar", [("width", 1.0), ("height", 1.0), ("colour", 2.0)]))
    }),
    "a bar profile has no dimension `colour`",
  )
  assert_true(
    message(() => ignore(profile("hexagon", []))).contains(
      "unknown profile kind",
    ),
  )
}

///|
test "placing moves the anchor onto the point" {
  let r = angle(60.0, 40.0, 5.0).region()
  let s0 = @frame.section(r)
  let anchor = @frame.anchor_point([r], BottomLeft)
  close(anchor.x, -30.0, "bottom left x")
  close(anchor.y, -20.0, "bottom left y")
  let at = v2(100.0, 50.0)
  let s1 = @frame.section(@frame.placed(r, anchor, at, PI / 2.0))
  close(s1.area, s0.area, "area is kept")
  // Turned a quarter: the heel stays on `at`, the 60 mm leg now runs up and the 40 mm one left.
  close(s1.width, 40.0, "turned width")
  close(s1.height, 60.0, "turned height")
  close(s1.centroid.x, at.x - (s0.centroid.y + 20.0), "centroid x")
  close(s1.centroid.y, at.y + (s0.centroid.x + 30.0), "centroid y")
  close(s1.ixx, s0.iyy, "Ixx after a quarter turn")
  let centre = @frame.anchor_point([r], Centroid)
  let s2 = @frame.section(@frame.placed(r, centre, v2(0.0, 0.0), 0.0))
  close(s2.centroid.x, 0.0, "centroid anchor x")
  close(s2.centroid.y, 0.0, "centroid anchor y")
}

///|
let x3 : @values.Vec3 = @values.vec3_x

///|
let y3 : @values.Vec3 = @values.vec3_y

///|
let z3 : @values.Vec3 = @values.vec3_z

///|
test "member axes are square to the line and keep up" {
  for
    d in [
      x3,
      v3(0.0, -3.0, 0.0),
      v3(1.0, 2.0, 3.0),
      z3,
      v3(0.0, 0.0, -2.0),
      v3(1.0e-12, 0.0, 1.0),
    ] {
    for turn in [0.0, 0.3, -PI / 2.0] {
      let (x, y) = @frame.member_axes(d, turn, Z).unwrap()
      close(x.len(), 1.0, "|x|")
      close(y.len(), 1.0, "|y|")
      close(x.dot(y), 0.0, "x ⟂ y")
      close(
        x.cross(y).dist(d.normalized().unwrap()),
        0.0,
        "x × y runs along the line",
      )
    }
  }
  // Unturned: a horizontal member's y is world up; a vertical one's x is world X.
  let (_, y) = @frame.member_axes(v3(1.0, 1.0, 0.0), 0.0, Z).unwrap()
  close(y.dist(z3), 0.0, "horizontal y")
  let (x, _) = @frame.member_axes(z3, 0.0, Z).unwrap()
  close(x.dist(x3), 0.0, "vertical x")
  let (x, _) = @frame.member_axes(-z3, 0.0, Z).unwrap()
  close(x.dist(x3), 0.0, "downward x")
  // A quarter turn takes x to where y was.
  let (_, y0) = @frame.member_axes(x3, 0.0, Z).unwrap()
  let (x1, _) = @frame.member_axes(x3, PI / 2.0, Z).unwrap()
  close(x1.dist(y0), 0.0, "quarter turn")
  assert_true(@frame.member_axes(v3(0.0, 0.0, 0.0), 0.0, Z) is None)
}

///|
test "member axes follow the up axis" {
  let (x, y) = @frame.member_axes(x3, 0.0, Y).unwrap()
  close(y.dist(y3), 0.0, "along X: y up")
  close(x.dist(-z3), 0.0, "along X: x = y × d")
  let (x, y) = @frame.member_axes(-z3, 0.0, Y).unwrap()
  close(y.dist(y3), 0.0, "along -Z: y up")
  close(x.dist(-x3), 0.0, "along -Z: x = y × d")
  let (x, y) = @frame.member_axes(y3, 0.0, Y).unwrap()
  close(x.dist(x3), 0.0, "post along Y: x is world X")
  close(y.dist(-z3), 0.0, "post along Y: y = d × x")
  for name in ["X", "-X", "Y", "-Y", "Z", "-Z"] {
    let up = @frame.UpAxis::named(name).unwrap()
    for d in [x3, y3, z3, v3(1.0, 2.0, 3.0), v3(0.0, -1.0, 1.0e-12)] {
      let (x, y) = @frame.member_axes(d, 0.4, up).unwrap()
      close(x.dot(y), 0.0, "x ⟂ y")
      close(
        x.cross(y).dist(d.normalized().unwrap()),
        0.0,
        "x × y runs along the line",
      )
    }
    // Unturned, a line square to up has its y exactly up.
    let flat = up.across().cross(up.up())
    let (_, y) = @frame.member_axes(flat, 0.0, up).unwrap()
    close(y.dist(up.up()), 0.0, "square to up: y up")
  }
}

///|
test "mirroring keeps the section and flips x" {
  let r = angle(60.0, 40.0, 5.0).region()
  let m = @frame.mirrored(r)
  assert_true(ccw(m.outer) && closed(m.outer))
  let a = @frame.section(r)
  let b = @frame.section(m)
  close(b.area, a.area, "area")
  close(b.centroid.x, -a.centroid.x, "centroid x")
  close(b.centroid.y, a.centroid.y, "centroid y")
  close(b.ixy, -a.ixy, "Ixy changes sign")
  let tube = profile("rect_tube", [
    ("width", 40.0),
    ("height", 20.0),
    ("wall", 2.0),
  ])
  for h in @frame.mirrored(tube.region()).holes {
    assert_false(ccw(h), msg="holes still run clockwise")
  }
}

///|
test "anchors of an off-centre region" {
  // A sketch profile need not be centred: a 10 × 20 box from (5, 5).
  let r : @values.Region2 = {
    outer: @values.Loop2::polygon([
      v2(5.0, 5.0),
      v2(15.0, 5.0),
      v2(15.0, 25.0),
      v2(5.0, 25.0),
    ]),
    holes: [],
  }
  let at = (name : String) => {
    @frame.anchor_point([r], @frame.Anchor::named(name).unwrap())
  }
  assert_true(at("origin") == v2(0.0, 0.0))
  assert_true(at("center") == v2(10.0, 15.0))
  assert_true(at("bottom_left") == v2(5.0, 5.0))
  assert_true(at("top_right") == v2(15.0, 25.0))
  assert_true(at("left") == v2(5.0, 15.0))
  close(at("centroid").x, 10.0, "centroid x")
  close(at("centroid").y, 15.0, "centroid y")
}

///|
test "default radii shrink to fit thick sections" {
  // Each of these failed with the defaults at their usual size.
  for
    p in [
      angle(20.0, 20.0, 10.0),
      channel(50.0, 10.0, 6.0, 2.0),
      channel(20.0, 40.0, 5.0, 8.0),
      beam(100.0, 10.0, 6.0, 5.0),
    ] {
    assert_true(sec(p).area > 0.0)
  }
  // A 20 × 20 × 10 angle has 10 mm of leg inside: root and toe keep their 2 : 1 ratio.
  guard angle(20.0, 20.0, 10.0).filled()
    is Angle(root_radius=Some(r1), toe_radius=Some(r2), ..) else {
    fail("an angle")
  }
  close(r1, 20.0 / 3.0, "root")
  close(r2, 10.0 / 3.0, "toe")
  // One given, the other default takes what is left.
  guard angle(20.0, 20.0, 10.0, root=8.0).filled()
    is Angle(toe_radius=Some(r2), ..) else {
    fail("an angle")
  }
  close(r2, 2.0, "toe after an 8 mm root")
  // A channel 20 tall with 8 mm flanges has 4 mm of web inside: two roots of 2.
  guard channel(20.0, 40.0, 5.0, 8.0).filled()
    is Channel(root_radius=Some(r1), ..) else {
    fail("a channel")
  }
  close(r1, 2.0, "channel root")
  // Defaults that fit are left as they are.
  assert_true(
    angle(50.0, 50.0, 5.0).filled() == angle(50.0, 50.0, 5.0, root=5.0, toe=2.5),
  )
}

///|
test "default radii too small to round leave sharp corners" {
  for
    p in [
      beam(40.0, 50.0, 6.0, 19.995),
      channel(100.0, 10.0, 9.995, 10.0),
      angle(50.0, 2.505, 2.5),
      angle(50.0, 10.005, 10.0, root=0.0),
    ] {
    assert_true(@frame.section(p.region()).area > 0.0)
    let radii = match p.filled() {
      IBeam(root_radius~, ..) | Channel(root_radius~, ..) => [root_radius]
      Angle(root_radius~, toe_radius~, ..) => [root_radius, toe_radius]
      _ => fail("another profile")
    }
    assert_true(radii.iter().all(r => r == Some(0.0)))
  }
}

///|
fn tube(
  w : Double,
  h : Double,
  t : Double,
  outer? : Double,
  inner? : Double,
) -> @frame.Profile {
  RectTube(width=w, height=h, wall=t, outer_radius=outer, inner_radius=inner)
}

///|
test "radii given too large or too small are refused by name" {
  let rows : Array[(@frame.Profile, String)] = [
    (angle(20.0, 20.0, 10.0, toe=11.0), "toe_radius"),
    (angle(20.0, 20.0, 10.0, root=9.0, toe=2.0), "root_radius"),
    (channel(20.0, 40.0, 5.0, 8.0, root=3.0), "root_radius"),
    (beam(100.0, 10.0, 6.0, 5.0, root=3.0), "root_radius"),
    (tube(40.0, 40.0, 3.0, outer=1.0e-12), "outer_radius"),
    (Bar(width=40.0, height=10.0, corner_radius=Some(0.001)), "corner_radius"),
    (tube(40.0, 40.0, 3.0, inner=18.0), "inner_radius"),
    (tube(40.0, 40.0, 3.0, inner=-2.0), "inner_radius"),
    (tube(40.0, 40.0, 3.0, inner=0.001), "inner_radius"),
  ]
  for row in rows {
    let why = message(() => ignore(row.0.region()))
    assert_true(why.contains(row.1), msg=why)
  }
  // The value named is the one given, not twice it.
  assert_eq(
    message(() => ignore(tube(10.0, 10.0, 5.0).region())),
    "profile `wall` (5) must be less than half the smaller side (5)",
  )
  assert_true(
    message(() => ignore(channel(10.0, 10.0, 2.0, 5.0).region())).contains(
      "`flange` (5)",
    ),
  )
}

///|
test "descriptions round to a tenth of a micron" {
  assert_eq(
    tube(25.4, 25.4, 0.125 * 25.4).description(),
    "Rect Tube 25.4x25.4x3.175",
  )
  assert_eq(
    @frame.Profile::RoundBar(diameter=1.0 / 3.0).description(),
    "Round Bar 0.3333",
  )
  // As Rust's `{:.4}` rounds: from the exact value, a true tie to even.
  assert_eq(@frame.short(0.00005), "0.0001")
  assert_eq(@frame.short(0.03125), "0.0312")
  assert_eq(@frame.short(0.09375), "0.0938")
  assert_eq(@frame.short(1.00005), "1.0001")
  assert_eq(@frame.short(-0.00001), "0")
}

///|
test "a line a hair off vertical is vertical" {
  // Rounding noise must not turn a post a quarter turn.
  let (x0, _) = @frame.member_axes(z3, 0.0, Z).unwrap()
  for lean in [1.0e-8, -1.0e-8, 1.0e-12] {
    for d in [v3(lean, 0.0, 1.0), v3(0.0, lean, 1.0)] {
      let (x, _) = @frame.member_axes(d, 0.0, Z).unwrap()
      close(x.dist(x0), 0.0, "near-vertical x")
    }
  }
  // A lean you can see is a lean: its y tips toward up.
  let (_, y) = @frame.member_axes(v3(1.0e-3, 0.0, 1.0), 0.0, Z).unwrap()
  assert_true(y.z > 0.0 && y.x < 0.0)
}

///|
test "a taper flange channel keeps its area and moves material to the web" {
  // Sharp corners: each flange's inside face runs from `tf + c` at the web to `tf − c` at the toe,
  // so its area is still (b − tw) · tf, and its first moment about the heel is
  // ∫ x (tf + (xm − x) s) dx over [tw, b], xm the middle of the inside length and s = tan 5°.
  let (h, b, tw, tf) = (200.0, 90.0, 8.0, 12.0)
  let p = channel(h, b, tw, tf, root=0.0, slope=5.0)
  let s = sec(p)
  close(s.area, h * tw + 2.0 * (b - tw) * tf, "area")
  let t = @det.tan(5.0 * (PI / 180.0))
  let xm = (tw + b) / 2.0
  let sq = b * b - tw * tw
  let moment = tf * sq / 2.0 + t * (xm * sq / 2.0 - (cube(b) - cube(tw)) / 3.0)
  let cx = (h * tw * tw / 2.0 + 2.0 * moment) / s.area
  close(s.centroid.x, cx - b / 2.0, "centroid x")
  close(s.centroid.y, 0.0, "centroid y")
  close(s.width, b, "width")
  close(s.height, h, "height")
  // The flange is `tf ∓ c` at the toe and at the web, c = (b − tw) / 2 · tan 5°.
  let c = (b - tw) / 2.0 * t
  let corners = p.region().outer.segs.map(g => @profile.Seg2Geom::start(g))
  for
    want in [
      v2(b / 2.0, -h / 2.0 + tf - c),
      v2(-b / 2.0 + tw, -h / 2.0 + tf + c),
      v2(b / 2.0, h / 2.0 - tf + c),
    ] {
    assert_true(corners.iter().any(p => (p - want).len2() < 1.0e-9))
  }
  // No slope is the parallel flange channel.
  assert_true(
    @frame.section(channel(h, b, tw, tf, root=0.0).region()) ==
    @frame.section(channel(h, b, tw, tf, root=0.0, slope=0.0).region()),
  )
}

///|
test "flange slopes that do not fit are refused" {
  let c = (slope : Double) => channel(200.0, 90.0, 8.0, 12.0, slope~)
  let rows : Array[(@frame.Profile, String)] = [
    (c(25.0), "flange_slope"),
    (c(-1.0), "flange_slope"),
    (c(1.7976931348623157e308), "flange_slope"),
    // 41 mm of flange each side of the middle at 20° takes 14.9 mm off a 2 mm flange.
    (channel(200.0, 90.0, 8.0, 2.0, slope=20.0), "at its toe"),
    // 12 + 3.6 mm at the web is more than half of 30.
    (channel(30.0, 90.0, 8.0, 12.0, slope=5.0), "flanges at the web"),
    (channel(200.0, 90.0, 8.0, 12.0, slope=5.0, toe=11.0), "toe_radius"),
  ]
  for row in rows {
    let why = message(() => ignore(row.0.region()))
    assert_true(why.contains(row.1), msg=why)
  }
  // Leaving the root radius out fits it inside the sloped flanges.
  ignore(channel(40.0, 90.0, 8.0, 12.0, slope=8.0).region())
}

///|
test "a rect tube takes its inner radius apart from the outer" {
  // BS EN 10210-2 corners: 1.5 t outside, 1.0 t inside.
  let s = sec(tube(100.0, 100.0, 5.0, outer=7.5, inner=5.0))
  close(
    s.area,
    10000.0 - 4.0 * SPANDREL * 56.25 - (8100.0 - 4.0 * SPANDREL * 25.0),
    "area",
  )
  // A default inner radius under the smallest radius is a sharp corner, and the filled profile
  // builds the same section as the request.
  let asked = tube(40.0, 40.0, 3.0, outer=3.005)
  let filled = asked.filled()
  assert_true(filled == tube(40.0, 40.0, 3.0, outer=3.005, inner=0.0))
  close(sec(filled).area, sec(asked).area, "filled area")
}

///|
test "a rect tube's hole stays inside its outline" {
  // A round outline (radius 20 on 40 x 40) round a sharp 34 x 34 hole: the hole's corners at
  // (±17, ±17) are 24.04 from the middle, outside the circle.
  for
    row in [
      (40.0, 20.0, 0.0),
      (60.0, 20.0, 0.0),
      (40.0, 12.0, 0.0),
      (40.0, 20.0, 8.0),
    ] {
    let p = tube(row.0, 40.0, 3.0, outer=row.1, inner=row.2)
    let why = message(() => ignore(p.region()))
    assert_true(why.contains("`inner_radius`") && why.contains("outer corners"))
  }
  // Pairs that keep a wall at every corner still build.
  for
    row in [
      (0.0, 0.0),
      (6.0, 3.0),
      (4.5, 3.0),
      (6.0, 5.0),
      (20.0, 17.0),
      (6.0, 0.0),
      (10.0, 0.0),
    ] {
    ignore(tube(40.0, 40.0, 3.0, outer=row.0, inner=row.1).region())
  }
}
