// Ported from the tests of crates/kernel-solidcore/src/sweep_path.rs. Its paths of 60 short
// lines are arcs here: `sweep_path_with` takes points, `sweep_controlled` a path. The numbers
// with twelve digits are the original's app's (0.70.0) for the same profiles and paths.

///|
fn plain_loop(segs : Array[@values.Seg2]) -> @values.Region2 {
  { outer: { segs, }, holes: [], }
}

///|
fn box_loop(w : Double, h : Double) -> @values.Region2 {
  let (x, y) = (0.5 * w, 0.5 * h)
  plain_loop(poly([(-x, -y), (x, -y), (x, y), (-x, y)]))
}

///|
fn ring_loop(x : Double, r : Double) -> @values.Region2 {
  plain_loop([Arc(center=v2(x, 0.0), radius=r, start=0.0, sweep=TAU)])
}

///|
fn rising(h : Double) -> Array[@geom.PathSpan] {
  [Line(a=v3(0.0, 0.0, 0.0), b=v3(0.0, 0.0, h))]
}

///|
/// From `z` on up along an arc of 20 that leans toward +x by 45 degrees.
fn leaning(z : Double) -> @geom.PathSpan {
  Arc(
    a=v3(0.0, 0.0, z),
    center=v3(20.0, 0.0, z),
    axis=v3(0.0, 1.0, 0.0),
    angle=PI / 4.0,
  )
}

///|
fn made(
  region : @values.Region2,
  path : Array[@geom.PathSpan],
  control : SweepControl,
) -> Solid raise LoftError {
  sweep_controlled(up(0.0), region, path, control)
}

///|
/// Closed, of this volume and area, with these faces, edges and vertices.
fn assert_is(
  solid : Solid,
  volume : Double,
  area : Double,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  let b = solid.brep
  edges_on_faces(b)
  let m = @tess.measure(b)
  assert_true((m.volume - volume).abs() <= 1.0e-8 * volume)
  assert_true((m.area - area).abs() <= 1.0e-8 * area)
  assert_eq((b.faces.length(), b.edges.length(), b.vertices.length()), counts)
  assert_true(b.edges.iter().all(e => e.uses.length() == 2))
  assert_eq(solid.origins.length(), b.faces.length())
}

///|
fn words_of(make : () -> Solid raise LoftError) -> String {
  try make() catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
}

///|
let still : SweepControl = SweepControl::default()

///|
test "scaled_sweep_is_a_frustum" {
  let (big, h, small) = (10.0, 40.0, 5.0)
  let volume = PI * h * (big * big + big * small + small * small) / 3.0
  let slant = (h * h + (big - small) * (big - small)).sqrt()
  let area = PI * (big + small) * slant + PI * (big * big + small * small)
  let solid = made(ring_loop(0.0, big), rising(h), { ..still, scale: 0.5, })
  assert_is(solid, volume, area, (3, 3, 2))
}

///|
test "twisted_sweep_turns_in_proportion" {
  let (h, twist) = (40.0, PI / 2.0)
  let solid = made(box_loop(10.0, 10.0), rising(h), { ..still, twist, })
  assert_is(solid, 3999.99999922, 1810.22218757, (6, 12, 8))
  // each seam starts at an odd multiple of 45 degrees and turns by the twist so far
  let mut seams = 0
  for e in solid.brep.edges {
    let (a, b) = e.vertices
    let (p, q) = (solid.brep.vertices[a].point, solid.brep.vertices[b].point)
    if (p.z - q.z).abs() < 1.0 {
      continue
    }
    seams = seams + 1
    let c = edge_curve(e)
    for i in 0..<=8 {
      let r = c.eval(
        e.interval.0 + (e.interval.1 - e.interval.0) * i.to_double() / 8.0,
      )
      let turned = @det.atan2(r.y, r.x) - twist * r.z / h - PI / 4.0
      let off = turned / (PI / 2.0)
      assert_true((off - off.round()).abs() < 1.0e-6)
    }
  }
  assert_eq(seams, 4)
}

///|
test "parallel_sweep_keeps_the_profile_square_to_its_normal" {
  let r = 30.0
  let eighth : Array[@geom.PathSpan] = [
    Arc(
      a=v3(0.0, 0.0, 0.0),
      center=v3(r, 0.0, 0.0),
      axis=v3(0.0, 1.0, 0.0),
      angle=PI / 4.0,
    ),
  ]
  let rise = r * @det.sin(PI / 4.0)
  let solid = made(box_loop(6.0, 6.0), eighth, {
    ..still,
    orientation: Parallel,
  })
  assert_true(
    (@tess.measure(solid.brep).volume - 36.0 * rise).abs() <
    1.0e-9 * 36.0 * rise,
  )
  // the end is still level
  let top = solid.brep.vertices.filter(v => (v.point.z - rise).abs() < 1.0e-9)
  assert_eq(top.length(), 4)
  // a path that comes to run along the profile's plane is refused
  let quarter : Array[@geom.PathSpan] = [
    Arc(
      a=v3(0.0, 0.0, 0.0),
      center=v3(r, 0.0, 0.0),
      axis=v3(0.0, 1.0, 0.0),
      angle=PI / 2.0,
    ),
  ]
  assert_true(
    words_of(() => {
      made(box_loop(6.0, 6.0), quarter, { ..still, orientation: Parallel, })
    }).contains("kept parallel, the profile would lie along the sweep path"),
  )
}

///|
test "direction_orientation_follows_the_vector" {
  let r = 30.0
  let quarter : Array[@geom.PathSpan] = [
    Arc(
      a=v3(0.0, 0.0, 0.0),
      center=v3(r, 0.0, 0.0),
      axis=v3(0.0, 1.0, 0.0),
      angle=PI / 2.0,
    ),
  ]
  let toward = d => { ..still, orientation: Direction(d), }
  let solid = made(box_loop(6.0, 6.0), quarter, toward(v3(0.0, 1.0, 0.0)))
  let due = 36.0 * r * PI / 2.0
  assert_true((@tess.measure(solid.brep).volume - due).abs() < 1.0e-6 * due)
  assert_true(
    solid.brep.vertices.iter().all(v => (v.point.y.abs() - 3.0).abs() < 1.0e-9),
  )
  assert_true(
    words_of(() => {
      made(box_loop(6.0, 6.0), rising(10.0), toward(v3(0.0, 0.0, 1.0)))
    }).contains("the sweep path runs along the orientation direction"),
  )
}

///|
test "sweep_options_refuse_hostile_values" {
  let nan = @double.not_a_number
  let bad = [
    { ..still, twist: nan, },
    { ..still, twist: 1.0e9, },
    { ..still, twist: 8.0 * PI * 1.01, },
    { ..still, scale: 0.0, },
    { ..still, scale: -1.0, },
    { ..still, scale: @double.infinity, },
    { ..still, scale: 1.0e6, },
    { ..still, orientation: Direction(v3(0.0, 0.0, 0.0)), },
    { ..still, orientation: Direction(v3(nan, 0.0, 1.0)), },
    { ..still, rails: [[v3(1.0, 0.0, 0.0)]], },
    { ..still, rails: [[v3(1.0, 0.0, 0.0), v3(nan, 0.0, 1.0)]], },
    { ..still, rails: [[v3(1.0, 0.0, 0.0), v3(1.0, 0.0, 10.0)]], twist: 1.0, },
  ]
  for control in bad {
    assert_true(
      words_of(() => made(ring_loop(0.0, 2.0), rising(10.0), control)) != "made",
    )
  }
  // the largest twist still builds
  let holed : @values.Region2 = {
    outer: box_loop(6.0, 6.0).outer,
    holes: [
      { segs: [Arc(center=v2(0.0, 0.0), radius=1.0, start=TAU, sweep=-TAU)], },
    ],
  }
  let most = { ..still, twist: 8.0 * PI, scale: 0.5, }
  assert_true(words_of(() => made(holed, rising(10.0), most)) == "made")
}

///|
test "parallel along lines, arcs and corners" {
  let kept = { ..still, orientation: Parallel, }
  let r = box_loop(8.0, 5.0)
  assert_is(
    made(r, [leaning(0.0)], kept),
    565.685424949,
    463.353802659,
    (6, 12, 8),
  )
  let bend : Array[@geom.PathSpan] = [
    Line(a=v3(0.0, 0.0, 0.0), b=v3(0.0, 0.0, 30.0)),
    Line(a=v3(0.0, 0.0, 30.0), b=v3(20.0, 0.0, 50.0)),
  ]
  assert_is(made(r, bend, kept), 2000.0, 1462.84271247, (8, 18, 12))
  // drawn up the path, it is moved to the start
  assert_is(
    sweep_controlled(up(10.0), r, bend, kept),
    2000.0,
    1462.84271247,
    (8, 18, 12),
  )
  // over a smooth joint the flat walls stay two, each with a surface of its own
  let on : Array[@geom.PathSpan] = [..rising(20.0), leaning(20.0)]
  let solid = made(r, on, kept)
  assert_is(solid, 1365.68542495, 983.353802659, (10, 20, 12))
  let planes = solid.brep.faces.filter(f => f.surface is Plane(..))
  assert_eq(planes.length(), 2)
  assert_is(
    made(ring_loop(0.0, 3.0), on, kept),
    965.34614208,
    715.236693662,
    (4, 5, 3),
  )
  // sized or twisted besides
  assert_is(
    made(r, bend, { ..kept, scale: 0.5, }),
    1230.41849324,
    1107.26304144,
    (10, 20, 12),
  )
}

///|
test "twist and end scale along smooth paths" {
  let q = box_loop(10.0, 10.0)
  let line = rising(40.0)
  assert_is(
    made(q, line, { ..still, scale: 0.5, }),
    2333.33333333,
    1327.34146564,
    (6, 12, 8),
  )
  let both = { ..still, twist: PI / 2.0, scale: 0.5, }
  assert_is(made(q, line, both), 2333.33333281, 1332.11375271, (6, 12, 8))
  let half = { ..still, twist: PI, }
  assert_is(
    made(ring_loop(6.0, 3.0), line, half),
    1130.97335504,
    850.790559778,
    (3, 3, 2),
  )
  let on : Array[@geom.PathSpan] = [..rising(20.0), leaning(20.0)]
  let eighth = { ..still, twist: PI / 4.0, }
  assert_is(made(q, on, eighth), 3570.79622258, 1631.2609432, (6, 12, 8))
  let twice = { ..still, scale: 2.0, }
  assert_is(
    made(ring_loop(0.0, 3.0), on, twice),
    2355.80096388,
    1154.62243519,
    (3, 3, 2),
  )
}

///|
test "a twist round a circle lands on its profile or is refused" {
  let plane : @values.Plane = {
    origin: v3(20.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let round : Array[@geom.PathSpan] = [
    Arc(a=v3(20.0, 0.0, 0.0), center=v3(0.0, 0.0, 0.0), axis=axis_z, angle=TAU),
  ]
  let twisted = (region, twist) => {
    sweep_controlled(plane, region, round, { ..still, twist, })
  }
  assert_is(
    twisted(box_loop(6.0, 6.0), PI / 2.0),
    4523.89342063,
    3016.64872562,
    (4, 8, 4),
  )
  assert_is(
    twisted(box_loop(6.0, 3.0), PI),
    2261.94671039,
    2263.55189705,
    (4, 8, 4),
  )
  let back = "a sweep along a closed path must return to its starting profile"
  assert_true(
    words_of(() => twisted(box_loop(6.0, 3.0), PI / 2.0)).contains(back),
  )
  assert_true(
    words_of(() => twisted(ring_loop(0.0, 3.0), PI / 2.0)).contains(back),
  )
}

///|
test "guide rails" {
  let q = box_loop(10.0, 10.0)
  let line = rising(40.0)
  let straight = [v3(5.0, 0.0, 0.0), v3(8.0, 0.0, 40.0)]
  // the same as an end scale of 1.6
  let due = 4000.0 * (1.0 + 1.6 + 2.56) / 3.0
  let solid = made(q, line, { ..still, rails: [straight], })
  assert_true((@tess.measure(solid.brep).volume - due).abs() < 1.0e-9 * due)
  let short = [v3(5.0, 0.0, 0.0), v3(8.0, 1.0, 20.0), v3(6.0, 0.0, 36.0)]
  assert_true(
    words_of(() => made(q, line, { ..still, rails: [short], })).contains(
      "a guide rail stops 4 mm short of the path's end (it reaches the path's plane 90.0% of the way along it): the rail has to run the whole length of the path",
    ),
  )
}

///|
test "what a controlled sweep refuses" {
  let q = box_loop(10.0, 10.0)
  let bend : Array[@geom.PathSpan] = [
    Line(a=v3(0.0, 0.0, 0.0), b=v3(0.0, 0.0, 30.0)),
    Line(a=v3(0.0, 0.0, 30.0), b=v3(20.0, 0.0, 50.0)),
  ]
  let twist = { ..still, twist: 1.0, }
  assert_true(
    words_of(() => made(q, bend, twist)).contains("along a path with corners"),
  )
  // growing past the middle of its bend
  let wide = { ..still, scale: 5.0, }
  assert_true(
    words_of(() => made(q, [leaning(0.0)], wide)).contains("may meet itself"),
  )
}
