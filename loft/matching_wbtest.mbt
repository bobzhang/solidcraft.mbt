// Ported from solidcore-sweep: the tests of sweep/loft_sections.rs and loft_sections/folds.rs,
// without those of what this port leaves out: connectors, rails, open sections, the band past
// `MAX_CELLS` and the speed-ups of the search.

///|
fn line_of(a : (Double, Double), b : (Double, Double)) -> @values.Seg2 {
  Line(a=v2(a.0, a.1), b=v2(b.0, b.1))
}

///|
/// The closed polygon through `pts`.
fn poly(pts : Array[(Double, Double)]) -> Array[@values.Seg2] {
  let n = pts.length()
  Array::makei(n, i => line_of(pts[i], pts[(i + 1) % n]))
}

///|
/// A counter-clockwise arc about `c` from `a` to `b`.
fn arc_of(
  c : (Double, Double),
  a : (Double, Double),
  b : (Double, Double),
) -> @values.Seg2 {
  let start = @det.atan2(a.1 - c.1, a.0 - c.0)
  let sweep = rem_euclid(@det.atan2(b.1 - c.1, b.0 - c.0) - start, 2.0 * PI)
  Arc(
    center=v2(c.0, c.1),
    radius=len_of(v2(a.0 - c.0, a.1 - c.1)),
    start~,
    sweep~,
  )
}

///|
fn full_circle(center : @values.Vec2, radius : Double) -> Array[@values.Seg2] {
  [Arc(center~, radius~, start=0.0, sweep=2.0 * PI)]
}

///|
/// A section on the plane z = `z`, sketch axes along X and Y.
fn level(z : Double, segs : Array[@values.Seg2]) -> LoftSection {
  { origin: v3(0.0, 0.0, z), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 1.0, 0.0), segs, }
}

///|
fn starts_of(m : MatchedSection) -> Array[@values.Vec2] {
  m.segs.map(seg_start)
}

///|
fn near(a : @values.Vec2, b : (Double, Double)) -> Bool {
  dist(a, v2(b.0, b.1)) < 1.0e-9
}

///|
/// The number of the vertex of `m` at `q`.
fn vertex_at(m : MatchedSection, q : (Double, Double)) -> Int32 raise {
  for k, s in starts_of(m) {
    if near(s, q) {
      return k
    }
  }
  fail("no vertex at (\{q.0}, \{q.1})")
}

///|
/// The vertex of the second section that vertex `a` of the first runs to.
fn partner(
  m : Array[MatchedSection],
  a : (Double, Double),
) -> @values.Vec2 raise {
  starts_of(m[1])[vertex_at(m[0], a)]
}

///|
/// The match, whose every segment has length and runs over at least one given segment.
fn matched(
  sections : Array[LoftSection],
  most~ : Int32 = 100,
  joins~ : Array[Array[Bool]] = [],
) -> Array[MatchedSection] raise {
  let m = match_runs(sections, joins, most)
  for s in m {
    assert_eq(s.segs.length(), s.from.length())
    assert_eq(s.segs.length(), m[0].segs.length())
    assert_true(s.segs.iter().all(x => seg_length(x) > 0.0))
    assert_true(s.from.iter().all(f => !f.is_empty()))
  }
  m
}

///|
fn refused(sections : Array[LoftSection], most~ : Int32 = 100) -> Bool {
  let _ = match_runs(sections, [], most) catch {
    Invalid(_) => return true
    _ => return false
  }
  false
}

///|
/// Whether every vertex of the first runs straight up.
fn straight_up(m : Array[MatchedSection]) -> Unit raise {
  let b = starts_of(m[1])
  for k, a in starts_of(m[0]) {
    assert_true(dist(a, b[k]) < 1.0e-9)
  }
}

///|
/// The next numbers of a fixed sequence, in [0, 1).
fn sequence(seed : UInt64) -> () -> Double {
  let mut seed = seed
  () => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    (seed >> 11).to_double() / 9007199254740992.0
  }
}

///|
fn random_polygon(
  next : () -> Double,
  n : Int32,
  centre : @values.Vec2,
) -> Array[@values.Seg2] {
  poly(
    Array::makei(n, k => {
      let a = (k.to_double() + 0.8 * next()) * TAU / n.to_double()
      let q = centre + from_angle(a).scale(5.0 + 10.0 * next())
      (q.x, q.y)
    }),
  )
}

///|
fn grid_of(
  a : Array[@values.Seg2],
  b : Array[@values.Seg2],
) -> Grid raise LoftError {
  let side = (l : Array[@values.Seg2]) => {
    Side::new(l, [], Frame::new(v2(1.0, 0.0), v2(0.0, 1.0), l))
  }
  Grid::{ a: side(a), b: side(b), }
}

///|
fn gon(n : Int32, r : Double, phase~ : Double = 0.0) -> Array[@values.Seg2] {
  poly(
    Array::makei(n, k => {
      let q = from_angle(phase + k.to_double() * TAU / n.to_double()).scale(r)
      (q.x, q.y)
    }),
  )
}

///|
fn star(
  points : Int32,
  outer : Double,
  inner : Double,
  phase : Double,
) -> Array[@values.Seg2] {
  let n = points * 2
  poly(
    Array::makei(n, k => {
      let r = if k % 2 == 0 { outer } else { inner }
      let q = from_angle(phase + k.to_double() * TAU / n.to_double()).scale(r)
      (q.x, q.y)
    }),
  )
}

///|
/// The least-cost walk from every start over the whole grid.
fn slowest_best(g : Grid) -> Walk raise {
  let (m, n) = (g.a.count(), g.b.count())
  let mut best : Walk? = None
  for s in 0..<n {
    if walk(g, s, Array::make(m + 1, 0), Array::make(m + 1, 2 * n)) is Some(w) &&
      (best is None || (best is Some(b) && better(w, b))) {
      best = Some(w)
    }
  }
  guard best is Some(w) else { fail("no walk") }
  w
}

///|
fn steps_counted(w : Walk) -> (Int32, Int32) {
  let mut a = 0
  let mut b = 0
  for s in w.steps {
    match s {
      Pair => {
        a = a + 1
        b = b + 1
      }
      A => a = a + 1
      B => b = b + 1
    }
  }
  (a, b)
}

///|
test "the search over starts is as good as trying every start" {
  let next = sequence(11UL)
  for _ in 0..<80 {
    let m = 3 + (next() * 10.0).to_int()
    let n = 3 + (next() * 10.0).to_int()
    let a = random_polygon(next, m, v2(0.0, 0.0))
    let x = next() * 4.0
    let y = next() * 4.0
    let g = grid_of(a, random_polygon(next, n, v2(x, y)))
    let fast = best_walk(g)
    let slow = slowest_best(g)
    assert_true((fast.cost - slow.cost).abs() <= 1.0e-9 * fmax(slow.cost, 1.0))
    assert_eq(steps_counted(fast), (m, n))
  }
}

///|
test "cyclic pairing matches brute force on convex concave rotated unequal" {
  let next = sequence(42UL)
  for
    c in [
      (gon(24, 10.0), gon(24, 18.0)),
      (gon(24, 10.0), rotated(gon(24, 15.0, phase=0.37), 9)),
      (star(14, 12.0, 6.0, 0.0), rotated(star(14, 20.0, 10.0, 0.0), 11)),
      (star(14, 12.0, 6.0, 0.0), star(14, 16.0, 8.0, 0.41)),
      (gon(24, 10.0), gon(37, 14.0)),
      (star(12, 12.0, 6.5, 0.0), star(18, 15.0, 8.0, 0.2)),
      (
        random_polygon(next, 22, v2(0.0, 0.0)),
        random_polygon(next, 29, v2(1.5, -0.8)),
      ),
    ] {
    let g = grid_of(c.0, c.1)
    let fast = best_walk(g)
    let brute = slowest_best(g)
    assert_true(
      (fast.cost - brute.cost).abs() <= 1.0e-10 * fmax(brute.cost, 1.0),
    )
    assert_eq(fast.start, brute.start)
    assert_eq(steps_counted(fast), (c.0.length(), c.1.length()))
  }
}

///|
test "a point pairs with the middle of a round end" {
  let tip = (37.0, 7.5)
  let point = [
    line_of((0.0, 0.0), (25.0, 0.0)),
    arc_of((25.0, 13.35), (25.0, 0.0), tip),
    arc_of((25.0, 1.65), tip, (25.0, 15.0)),
    line_of((25.0, 15.0), (0.0, 15.0)),
    line_of((0.0, 15.0), (0.0, 0.0)),
  ]
  let x = 35.4
  let slot = [
    line_of((-5.0, 20.0), (-5.0, -5.0)),
    line_of((-5.0, -5.0), (x, -5.0)),
    arc_of((x, 7.5), (x, -5.0), (x, 20.0)),
    line_of((x, 20.0), (-5.0, 20.0)),
  ]
  let m = matched([level(0.0, point), level(15.0, slot)])
  assert_eq(m[0].segs.length(), 5)
  assert_true(near(partner(m, tip), (x + 12.5, 7.5)))
  for
    p in [
      ((0.0, 0.0), (-5.0, -5.0)),
      ((25.0, 0.0), (x, -5.0)),
      ((25.0, 15.0), (x, 20.0)),
      ((0.0, 15.0), (-5.0, 20.0)),
    ] {
    assert_true(near(partner(m, p.0), p.1))
  }
}

///|
/// Two hood profiles (a thin band with a hooked lip at each end), each with a vertex the other
/// lacks on a straight side or nearly so.
let hood_a : Array[(Double, Double)] = [
  (22.275732672046672, 42.4194875370215),
  (24.15373450104431, 42.5852135407361),
  (24.15373450104431, 46.40321410660799),
  (13.601185077757782, 48.265425651573544),
  (-7.956143139645345, 49.24551439515723),
  (-11.252079715296125, 48.4718337596306),
  (-18.555464567800477, 45.80523471830436),
  (-18.50202907367915, 43.007831671402265),
  (-17.2, 42.906809746055835),
  (-17.2, 41.46),
  (-18.723959594727756, 41.251188115959096),
  (-22.8, 41.251188115959096),
  (-22.8, 52.6),
  (27.600000000000005, 52.6),
  (27.600000000000005, 40.800000000000004),
  (24.1, 40.800000000000004),
  (22.31070331305888, 40.957898711557526),
]

///|
let hood_b : Array[(Double, Double)] = [
  (-22.8, 41.251188115959096),
  (-22.8, 52.6),
  (27.600000000000005, 52.6),
  (27.600000000000005, 40.800000000000004),
  (27.600000000000005, 38.0),
  (24.0, 38.0),
  (22.405477280919964, 38.20705014188878),
  (22.405477280919964, 39.550000000000004),
  (24.924192673472707, 39.772267172447684),
  (24.924192673472707, 42.84813511542108),
  (15.250770475114546, 45.97354789328374),
  (-9.315605172301247, 47.10818298471791),
  (-19.42968353817282, 42.3110290048853),
  (-19.42968353817282, 40.25972628736644),
  (-17.525020629683333, 40.10220901755372),
  (-17.525020629683333, 38.64960388282376),
  (-19.327507117348198, 38.51668382378396),
  (-22.398563727493077, 38.51668382378396),
]

///|
/// A hood profile on the plane x = `x` (sketch x along Y, sketch y along Z).
fn hood(x : Double, pts : Array[(Double, Double)]) -> LoftSection {
  {
    origin: v3(x, 0.0, 0.0),
    x: v3(0.0, 1.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
    segs: poly(pts),
  }
}

///|
test "corners pair when each profile has a vertex the other lacks" {
  let m = matched([hood(29.0, hood_a), hood(50.0, hood_b)])
  assert_eq(m[0].segs.length(), 19)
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
    assert_true(near(partner(m, hood_a[p.0]), hood_b[p.1]))
  }
  let q = starts_of(m[0])[vertex_at(m[1], hood_b[0])]
  assert_true((q.x + 22.8).abs() < 1.0e-9 && q.y > 41.25 && q.y < 52.6)
  let q = starts_of(m[0])[vertex_at(m[1], hood_b[3])]
  assert_true((q.x - 27.6).abs() < 1.0e-9 && q.y > 40.8 && q.y < 52.6)
  let r = partner(m, hood_a[5])
  let a = v2(hood_b[11].0, hood_b[11].1)
  let b = v2(hood_b[12].0, hood_b[12].1)
  let along = dot2(r - a, b - a) / len2(b - a)
  assert_true(
    cross2(r - a, b - a).abs() < 1.0e-9 * len2(b - a) &&
    along > 0.0 &&
    along < 1.0,
  )
  // the sections given the other way round pair the same points
  let r = matched([hood(50.0, hood_b), hood(29.0, hood_a)])
  assert_eq(r[0].segs.length(), 19)
  let there = starts_of(m[1])
  for k, a in starts_of(m[0]) {
    let j = vertex_at(r[1], (a.x, a.y))
    assert_true(dist(starts_of(r[0])[j], there[k]) < 1.0e-9)
  }
}

///|
test "three sections pair each with the next" {
  let m = matched([hood(29.0, hood_a), hood(50.0, hood_b), hood(71.0, hood_a)])
  assert_eq(m.map(s => s.segs.length()), [19, 19, 19])
  let last = starts_of(m[2])
  for k, a in starts_of(m[0]) {
    assert_true(dist(a, last[k]) < 1.0e-9)
  }
  for p in [(15, 5), (10, 16), (14, 4)] {
    assert_true(near(partner(m, hood_a[p.0]), hood_b[p.1]))
  }
}

///|
let left_point : Array[(Double, Double)] = [
  (0.0, 0.0),
  (40.0, 0.0),
  (40.0, 20.0),
  (0.0, 20.0),
  (0.0, 10.0),
]

///|
let right_point : Array[(Double, Double)] = [
  (0.0, 0.0),
  (40.0, 0.0),
  (40.0, 10.0),
  (40.0, 20.0),
  (0.0, 20.0),
]

///|
test "a point only the other section has splits a straight side" {
  let m = matched([level(0.0, poly(left_point)), level(30.0, poly(right_point))])
  assert_eq(m[0].segs.length(), 6)
  straight_up(m)
}

///|
test "tilted and turned planes pair the same points" {
  let (c, s) = (@det.cos(PI / 6.0), @det.sin(PI / 6.0))
  let tilted : LoftSection = {
    origin: v3(0.0, 0.0, 30.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, c, s),
    segs: poly(right_point),
  }
  let turned : LoftSection = {
    origin: v3(0.0, 0.0, 30.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, -1.0, 0.0),
    segs: poly(right_point.map(p => (p.0, -p.1))),
  }
  for t in [(tilted, 1.0), (turned, -1.0)] {
    let m = matched([level(0.0, poly(left_point)), t.0])
    assert_eq(m[0].segs.length(), 6)
    let there = starts_of(m[1])
    for k, a in starts_of(m[0]) {
      assert_true(dist(a, v2(there[k].x, t.1 * there[k].y)) < 1.0e-9)
    }
  }
}

///|
/// The 20 x 10 rectangle capped by a conic of weight `w`, shifted by `by`.
fn conic_capped(w : Double, by : Double) -> Array[@values.Seg2] {
  let q = (x : Double, y : Double) => v2(x + by, y + by)
  [
    Conic(a=q(0.0, 0.0), apex=q(10.0, 20.0), b=q(20.0, 0.0), w~),
    Line(a=q(20.0, 0.0), b=q(20.0, -10.0)),
    Line(a=q(20.0, -10.0), b=q(0.0, -10.0)),
    Line(a=q(0.0, -10.0), b=q(0.0, 0.0)),
  ]
}

///|
test "a high weight conic keeps its area centre" {
  for p in [(999.0, 0.833273297235), (1.5, -0.785126169625), (1.0, -1.4)] {
    let c = loop_centroid(conic_capped(p.0, 0.0))
    assert_true((c.x - 10.0).abs() < 1.0e-9 && (c.y - p.1).abs() < 1.0e-9)
  }
  // past the closed form's weights the loop has no area: the vertices' mean
  let c = loop_centroid(conic_capped(1.0e200, 0.0))
  assert_true((c.x - 10.0).abs() < 1.0e-9 && (c.y + 5.0).abs() < 1.0e-9)
  // far from the origin, the same centre moved
  let c = loop_centroid(conic_capped(999.0, 1.0e6))
  assert_true(
    (c.x - 1000010.0).abs() < 1.0e-6 &&
    (c.y - (1.0e6 + 0.833273297235)).abs() < 1.0e-6,
  )
}

///|
test "a corner runs to the middle of a rounded corner" {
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
  let square = poly([(0.0, 0.0), (w, 0.0), (w, h), (0.0, h)])
  for flip in [false, true] {
    let m = matched(
      if flip {
        [level(0.0, round), level(20.0, square)]
      } else {
        [level(0.0, square), level(20.0, round)]
      },
    )
    assert_eq(m[0].segs.length(), 12)
    let (sq, ro) = if flip { (m[1], m[0]) } else { (m[0], m[1]) }
    for
      p in [
        (0.0, 0.0, r, r),
        (w, 0.0, w - r, r),
        (w, h, w - r, h - r),
        (0.0, h, r, h - r),
      ] {
      let c = v2(p.2, p.3)
      let diagonal = v2(p.0 - p.2, p.1 - p.3)
      let d = starts_of(ro)[vertex_at(sq, (p.0, p.1))] - c
      assert_true(
        (len_of(d) - r).abs() < 1.0e-9 &&
        dot2(d, diagonal) / (len_of(d) * len_of(diagonal)) > @det.cos(PI / 18.0),
      )
    }
  }
}

///|
test "a circle between two sections splits at their corners" {
  let square = poly([(-10.0, -10.0), (10.0, -10.0), (10.0, 10.0), (-10.0, 10.0)])
  let m = matched([
    level(0.0, square),
    level(20.0, full_circle(v2(0.0, 0.0), 10.0)),
    level(40.0, square),
  ])
  assert_eq(m[0].segs.length(), 4)
  let there = starts_of(m[1])
  for k, q in starts_of(m[0]) {
    assert_true(dist(q.scale(10.0 / len_of(q)), there[k]) < 1.0e-9)
  }
  assert_true(m[1].from.iter().all(f => f == [0]))
}

///|
test "a small section far from the origin matches as at the origin" {
  let run = (o : @values.Vec2) => {
    let tri = poly([
      (o.x - 0.2, o.y - 0.06),
      (o.x + 0.24, o.y - 0.1),
      (o.x + 0.02, o.y + 0.2),
    ])
    let circle : Array[@values.Seg2] = [
      Arc(center=o, radius=0.15, start=0.3, sweep=2.0 * PI),
    ]
    matched([level(0.0, tri), level(1.0, circle)]).map(s => {
      starts_of(s).map(q => q - o)
    })
  }
  let here = run(v2(0.0, 0.0))
  for far in [1.0e3, 1.0e5, 1.0e6, 1.0e7] {
    let got = run(v2(far, -0.7 * far))
    for s, row in here {
      assert_eq(got[s].length(), row.length())
      for k, a in row {
        assert_true(dist(a, got[s][k]) < 1.0e-6)
      }
    }
  }
}

///|
test "a segment of no length is left out" {
  let plain = poly([(0.0, 0.0), (40.0, 0.0), (40.0, 20.0), (0.0, 20.0)])
  let twice = plain.copy()
  twice.insert(1, line_of((40.0, 0.0), (40.0, 0.0)))
  for first in [true, false] {
    let m = matched(
      if first {
        [level(0.0, twice), level(10.0, plain)]
      } else {
        [level(0.0, plain), level(10.0, twice)]
      },
    )
    assert_eq(m[0].segs.length(), 4)
    let with_it = if first { m[0] } else { m[1] }
    assert_true(with_it.from.contains([0, 1]))
    straight_up(m)
  }
}

///|
test "a section with no area pairs" {
  let slit = [
    line_of((-10.0, 0.0), (10.0, 0.0)),
    line_of((10.0, 0.0), (-10.0, 0.0)),
  ]
  let square = poly([(-10.0, -5.0), (10.0, -5.0), (10.0, 5.0), (-10.0, 5.0)])
  let m = matched([level(0.0, slit), level(10.0, square)])
  assert_eq(m[0].segs.length(), m[1].segs.length())
}

///|
fn shortest(segs : Array[@values.Seg2]) -> Double {
  let mut least = @double.infinity
  for s in segs {
    least = fmin(least, seg_length(s))
  }
  least
}

///|
test "lone vertices landing on one point are spread apart" {
  let close = poly([
    (0.0, 0.0),
    (40.0 - 2.0e-10, 0.0),
    (40.0 - 1.0e-10, 0.0),
    (40.0, 0.0),
    (40.0, 20.0),
    (0.0, 20.0),
  ])
  let plain = poly([(0.0, 0.0), (40.0, 0.0), (40.0, 20.0), (0.0, 20.0)])
  let m = matched([level(0.0, close), level(10.0, plain)])
  assert_eq(m[0].segs.length(), 6)
  let there = starts_of(m[1])
  for k, a in starts_of(m[0]) {
    assert_true(dist(a, there[k]) < 2.0 * MIN_EDGE + 1.0e-9)
  }
  assert_true(shortest(m[1].segs) >= MIN_EDGE * (1.0 - 1.0e-9))
}

///|
test "sections too large for the whole grid are not supported" {
  // the original pairs them through a band of the grid
  let _ = match_runs(
    [level(0.0, gon(5000, 10.0)), level(10.0, gon(5000, 20.0))],
    [],
    20000,
  ) catch {
    Unsupported(_) => return
    e => fail("\{e}")
  }
  fail("matched")
}

///|
test "a square to a diamond runs its corners straight up" {
  let r = 2.0.sqrt()
  let h = r / 2.0
  let square = poly([(1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)])
  let diamond = poly([
    (r, 0.0),
    (h, h),
    (0.0, r),
    (-h, h),
    (-r, 0.0),
    (-h, -h),
    (0.0, -r),
    (h, -h),
  ])
  let m = matched([level(0.0, square), level(10.0, diamond)])
  for c in [(1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)] {
    assert_true(near(partner(m, c), (c.0 * h, c.1 * h)))
  }
}

///|
test "a half circle and its reverse is not a circle" {
  let half = (start : Double, sweep : Double) => {
    @values.Seg2::Arc(center=v2(0.0, 0.0), radius=5.0, start~, sweep~)
  }
  let back = [half(0.0, PI), half(PI, -PI)]
  assert_false(is_circle(back))
  assert_true(is_circle([half(0.0, PI), half(PI, PI)]))
  let m = match_runs([level(0.0, gon(4, 10.0)), level(10.0, back)], [], 100)
  for s in m[1].segs {
    for t in [0.0, 0.25, 0.5, 0.75, 1.0] {
      assert_true(seg_point(s, t).y > -1.0e-9)
    }
  }
}

///|
test "what is not finite or not square is refused" {
  let square = gon(4, 10.0)
  let bad = square.copy()
  bad[1] = line_of((0.0, 10.0), (@double.not_a_number, 0.0))
  assert_true(refused([level(0.0, bad), level(10.0, square)]))
  let long = { ..level(10.0, square), x: v3(2.0, 0.0, 0.0), }
  assert_true(refused([level(0.0, square), long]))
  let skew = {
    ..level(10.0, square),
    y: v3(@det.sin(0.01), @det.cos(0.01), 0.0),
  }
  assert_true(refused([level(0.0, square), skew]))
  for
    c in [
      full_circle(v2(@double.not_a_number, 0.0), 5.0),
      full_circle(v2(0.0, 0.0), @double.not_a_number),
      full_circle(v2(0.0, 0.0), 0.0),
    ] {
    assert_true(refused([level(0.0, square), level(10.0, c)]))
  }
  assert_true(refused([level(0.0, square), level(10.0, [])]))
}

///|
test "a circle on a plane facing back splits at the corners" {
  let rect = poly([(-20.0, -10.0), (20.0, -10.0), (20.0, 10.0), (-20.0, 10.0)])
  for flip in [1.0, -1.0] {
    let c = {
      ..level(10.0, full_circle(v2(0.0, 0.0), 5.0)),
      y: v3(0.0, flip, 0.0),
    }
    let m = matched([level(0.0, rect), c])
    assert_eq(m[1].segs.length(), 4)
    let there = starts_of(m[1])
    for k, a in starts_of(m[0]) {
      let world = v2(there[k].x, flip * there[k].y)
      assert_true(
        dist(a.scale(1.0 / len_of(a)), world.scale(1.0 / len_of(world))) <
        1.0e-9,
      )
    }
  }
}

///|
/// A 40 x 20 rectangle with the bottom `bottom`.
fn on_bottom(bottom : @values.Seg2) -> Array[@values.Seg2] {
  [
    bottom,
    line_of((40.0, 0.0), (40.0, 20.0)),
    line_of((40.0, 20.0), (0.0, 20.0)),
    line_of((0.0, 20.0), (0.0, 0.0)),
  ]
}

///|
let halves : Array[(Double, Double)] = [
  (0.0, 0.0),
  (20.0, 0.0),
  (40.0, 0.0),
  (40.0, 20.0),
  (0.0, 20.0),
]

///|
/// Along the x axis, its length from the start to a point that point's x.
fn uneven() -> @values.Seg2 {
  Cubic(p0=v2(0.0, 0.0), p1=v2(0.0, 0.0), p2=v2(0.0, 0.0), p3=v2(40.0, 0.0))
}

///|
test "a lone vertex lands at its share of a curve's length" {
  let m = matched([level(0.0, on_bottom(uneven())), level(10.0, poly(halves))])
  assert_eq(m[0].segs.length(), 5)
  let q = starts_of(m[0])[vertex_at(m[1], (20.0, 0.0))]
  assert_true(q.y.abs() < 1.0e-12 && (q.x - 20.0).abs() < 1.0e-9)
}

///|
test "a cut carried to an earlier section lands at its share of the length" {
  let plain = on_bottom(line_of((0.0, 0.0), (40.0, 0.0)))
  let m = matched([
    level(0.0, on_bottom(uneven())),
    level(10.0, plain),
    level(20.0, poly(halves)),
  ])
  let k = vertex_at(m[2], (20.0, 0.0))
  for s in m {
    assert_eq(s.segs.length(), 5)
    let q = starts_of(s)[k]
    assert_true(q.y.abs() < 1.0e-12 && (q.x - 20.0).abs() < 1.0e-9)
  }
  let bottoms : Array[@values.Seg2] = [
    Cubic(
      p0=v2(0.0, 0.0),
      p1=v2(5.0, -8.0),
      p2=v2(12.0, -3.0),
      p3=v2(40.0, 0.0),
    ),
    Conic(a=v2(0.0, 0.0), apex=v2(8.0, -10.0), b=v2(40.0, 0.0), w=2.0),
  ]
  for bottom in bottoms {
    let m = matched([
      level(0.0, on_bottom(bottom)),
      level(10.0, plain),
      level(20.0, poly(halves)),
    ])
    let k = vertex_at(m[2], (20.0, 0.0))
    let before = m[0].segs[(k + 4) % 5]
    let after = m[0].segs[k]
    assert_true(
      dist(seg_start(before), v2(0.0, 0.0)) < 1.0e-12 &&
      dist(seg_end(after), v2(40.0, 0.0)) < 1.0e-12,
    )
    let whole = seg_length(bottom)
    assert_true((seg_length(before) / whole - 0.5).abs() < 1.0e-9)
    assert_true(
      (seg_length(before) + seg_length(after) - whole).abs() < 1.0e-9 * whole,
    )
    assert_true(dist(seg_start(after), seg_point(bottom, 0.5)) > 1.0e-3)
  }
}

///|
test "a curve with repeated end control points has its limiting tangent" {
  let up = v2(0.0, 1.0)
  let leaving : Array[@values.Seg2] = [
    Cubic(p0=v2(0.0, 0.0), p1=v2(0.0, 0.0), p2=v2(0.0, 10.0), p3=v2(10.0, 10.0)),
    Bezier([
      v2(0.0, 0.0),
      v2(0.0, 0.0),
      v2(0.0, 10.0),
      v2(10.0, 10.0),
      v2(20.0, 10.0),
    ]),
  ]
  for s in leaving {
    assert_true(dist(seg_tangent(s, 0.0), up) < 1.0e-12)
  }
  let arriving : Array[@values.Seg2] = [
    Cubic(
      p0=v2(0.0, 0.0),
      p1=v2(10.0, 0.0),
      p2=v2(10.0, 10.0),
      p3=v2(10.0, 10.0),
    ),
    Bezier([v2(0.0, 0.0), v2(10.0, 0.0), v2(10.0, 10.0), v2(10.0, 10.0)]),
  ]
  for s in arriving {
    assert_true(dist(seg_tangent(s, 1.0), up) < 1.0e-12)
  }
  let one = v2(1.0, 1.0)
  assert_true(
    seg_tangent(Cubic(p0=one, p1=one, p2=one, p3=one), 0.0) == v2(1.0, 0.0),
  )
}

///|
test "two cuts of one conic land at their parameters" {
  let t : Traced = {
    segs: [Conic(a=v2(0.0, 0.0), apex=v2(1.0, 2.0), b=v2(2.0, 0.0), w=7.0)],
    from: [[0]],
    hard: [],
  }
  let c = t.cut([[0.5, 0.75]], [])
  assert_eq(c.segs.length(), 3)
  assert_true(dist(seg_start(c.segs[1]), v2(1.0, 1.75)) < 1.0e-12)
  assert_true(
    dist(seg_start(c.segs[2]), v2(15.0 / 13.0, 21.0 / 13.0)) < 1.0e-12,
  )
  assert_true(dist(seg_end(c.segs[2]), v2(2.0, 0.0)) < 1.0e-12)
}

///|
test "lone vertices whose shares nearly agree pair" {
  let a = poly([
    (0.0, 0.0),
    (20.0 + 8.0e-8, 0.0),
    (40.0, 0.0),
    (40.0, 20.0),
    (0.0, 20.0),
  ])
  let b = poly([
    (0.0, 0.0),
    (20.0, -10.0),
    (40.0, 0.0),
    (40.0, 20.0),
    (0.0, 20.0),
  ])
  let m = matched([level(0.0, a), level(10.0, b)])
  assert_eq(m[0].segs.length(), 5)
  assert_true(
    shortest(m[0].segs) >= MIN_EDGE && shortest(m[1].segs) >= MIN_EDGE,
  )
  let q = starts_of(m[0])[vertex_at(m[1], (20.0, -10.0))]
  assert_true(dist(q, v2(20.0 + 8.0e-8, 0.0)) < 1.0e-12)
}

///|
test "the share placement pairs lone vertices closer than an edge" {
  let a = poly([
    (0.0, 0.0),
    (20.0 + 8.0e-8, 0.0),
    (40.0, 0.0),
    (40.0, 20.0),
    (0.0, 20.0),
  ])
  let g = grid_of(a, poly(halves))
  let out = by_share(
    g,
    [
      (Vertex(0), Vertex(0)),
      (Vertex(1), On(1, 0.5)),
      (On(0, 0.5), Vertex(1)),
      (Vertex(2), Vertex(2)),
      (Vertex(3), Vertex(3)),
      (Vertex(4), Vertex(4)),
    ],
    [0, 3, 4, 5],
  )
  assert_true(out.iter().any(e => e is (Vertex(1), Vertex(1))))
  assert_eq(out.length(), 5)
}

///|
test "a lone vertex landing beside a corner keeps an edge away" {
  let a = poly([
    (0.0, 0.0),
    (0.004, 0.0),
    (4000.0, 0.0),
    (4000.0, 20.0),
    (0.0, 20.0),
  ])
  let b = poly([(0.0, 0.0), (4.0, 0.0), (4.0, 20.0), (0.0, 20.0)])
  let m = matched([level(0.0, a), level(10.0, b)])
  assert_eq(m[0].segs.length(), 5)
  for s in m {
    assert_true(shortest(s.segs) >= MIN_EDGE * (1.0 - 1.0e-9))
  }
}

///|
test "max segments bounds every section" {
  let quarters : Array[@values.Seg2] = Array::makei(4, k => {
    Arc(
      center=v2(0.0, 0.0),
      radius=5.0,
      start=k.to_double() * PI / 2.0,
      sweep=PI / 2.0,
    )
  })
  for
    given in [
      [level(0.0, gon(5, 10.0))],
      [level(0.0, quarters), level(10.0, quarters)],
    ] {
    let _ = match_runs(given, [], 3) catch {
      Unsupported(_) => continue
      e => fail("\{e}")
    }
    fail("matched")
  }
}

///|
test "plane axes are refused by how far they move the points" {
  for p in [(1000.0, 1.0e-8), (0.01, 1.0e-3)] {
    let (r, line) = p
    for turned in [false, true] {
      let skewed = (s : Double) => {
        let y = if turned {
          v3(@det.sin(@det.asin(s)), @det.cos(@det.asin(s)), 0.0)
        } else {
          v3(0.0, 1.0 + s, 0.0)
        }
        [level(0.0, gon(4, r)), { ..level(10.0, gon(4, r)), y, }]
      }
      assert_eq(match_runs(skewed(0.9 * line), [], 100).length(), 2)
      assert_true(refused(skewed(1.1 * line)))
    }
  }
  let parallel = { ..level(10.0, gon(4, 1.0e-9)), y: v3(1.0, 0.0, 0.0), }
  assert_true(refused([level(0.0, gon(4, 1.0e-9)), parallel]))
}

///|
test "a circle at a right angle splits at the carried directions" {
  let rounded = [
    arc_of((-37.0, -37.0), (-50.0, -37.0), (-37.0, -50.0)),
    line_of((-37.0, -50.0), (37.0, -50.0)),
    arc_of((37.0, -37.0), (37.0, -50.0), (50.0, -37.0)),
    line_of((50.0, -37.0), (50.0, 37.0)),
    arc_of((37.0, 37.0), (50.0, 37.0), (37.0, 50.0)),
    line_of((37.0, 50.0), (-37.0, 50.0)),
    arc_of((-37.0, 37.0), (-37.0, 50.0), (-50.0, 37.0)),
    line_of((-50.0, 37.0), (-50.0, -37.0)),
  ]
  let circle : LoftSection = {
    origin: v3(0.0, 99.698, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
    segs: full_circle(v2(0.0, 32.822), 10.3646),
  }
  let m = matched([level(19.0, rounded), circle])
  assert_eq(m[1].segs.length(), 8)
  let corner = @det.atan2(50.0, 37.0) - @det.atan2(37.0, 50.0)
  for k, s in m[0].segs {
    guard m[1].segs[k] is Arc(start~, sweep~, ..) else { fail("not an arc") }
    let want = if s is Arc(..) { corner } else { PI / 2.0 - corner }
    assert_true((sweep.abs() - want).abs() < 1.0e-9)
    if s is Line(..) {
      let off = rem_euclid(start + 0.5 * sweep, PI / 2.0)
      assert_true(fmin(off, PI / 2.0 - off) < 1.0e-9)
    }
  }
}

///|
/// Cubic spans with tangent joins through `fit`: closed, or open with its end slopes along the
/// end chords.
fn catmull_rom(fit : Array[@values.Vec2], closed : Bool) -> Array[@values.Seg2] {
  let n = fit.length()
  let at_fit = (i : Int32) => {
    if closed {
      fit[(i + n) % n]
    } else if i < 0 {
      fit[0]
    } else if i >= n {
      fit[n - 1]
    } else {
      fit[i]
    }
  }
  let slope = (i : Int32) => (at_fit(i + 1) - at_fit(i - 1)).scale(0.5)
  Array::makei(if closed { n } else { n - 1 }, i => {
    Cubic(
      p0=at_fit(i),
      p1=at_fit(i) + slope(i).scale(1.0 / 3.0),
      p2=at_fit(i + 1) - slope(i + 1).scale(1.0 / 3.0),
      p3=at_fit(i + 1),
    )
  })
}

///|
/// How far `q` is from `s`: the nearest of 256 samples, refined by a ternary search.
fn off_curve(s : @values.Seg2, q : @values.Vec2) -> Double {
  let d = (t : Double) => dist(seg_point(s, t), q)
  let mut k = 0
  for i in 1..<257 {
    if d(i.to_double() / 256.0) < d(k.to_double() / 256.0) {
      k = i
    }
  }
  let mut lo = fmax(k.to_double() - 1.0, 0.0) / 256.0
  let mut hi = fmin(k.to_double() + 1.0, 256.0) / 256.0
  for _ in 0..<100 {
    let a = lo + (hi - lo) / 3.0
    let b = hi - (hi - lo) / 3.0
    if d(a) < d(b) {
      hi = b
    } else {
      lo = a
    }
  }
  d(0.5 * (lo + hi))
}

///|
/// The matching keeps every section's shape: each segment on the given ones it runs over, end
/// to end, the given length, and every vertex between two runs still one.
fn traces_the_given(
  given : Array[LoftSection],
  joins : Array[Array[Bool]],
  m : Array[MatchedSection],
) -> Unit raise {
  for s, g in given {
    let n = m[s].segs.length()
    for k, seg in m[s].segs {
      for t in [0.0, 0.25, 0.5, 0.75, 1.0] {
        let q = seg_point(seg, t)
        assert_true(
          m[s].from[k].iter().any(f => off_curve(g.segs[f], q) < 1.0e-9),
        )
      }
      assert_true(
        dist(seg_end(seg), seg_start(m[s].segs[(k + 1) % n])) < 1.0e-9,
      )
    }
    let have = sum_of(m[s].segs.map(seg_length))
    let want = sum_of(g.segs.map(seg_length))
    assert_true((have - want).abs() < 1.0e-9 * want)
    for i, seg in g.segs {
      if !joins[s][i] {
        let v = seg_start(seg)
        assert_true(starts_of(m[s]).iter().any(x => dist(x, v) < 1.0e-9))
      }
    }
  }
}

///|
/// The runs of each section, each counted by its first segment.
fn runs_in(s : MatchedSection) -> Int32 {
  s.joins.iter().filter(j => !j).count()
}

///|
test "smooth sections keep the spans of the one with most" {
  let given = Array::makei(8, s => {
    let n = if s % 2 == 0 { 9 } else { 6 }
    let s = s.to_double()
    let fit = Array::makei(n, i => {
      let a = 0.07 * s + TAU * i.to_double() / n.to_double()
      v2((20.0 + s) * @det.cos(a), (10.0 + 0.5 * s) * @det.sin(a))
    })
    level(10.0 * s, catmull_rom(fit, true))
  })
  let joins = given.map(g => g.segs.map(_ => true))
  let m = matched(given, joins~, most=1000)
  traces_the_given(given, joins, m)
  for s in m {
    assert_true(s.segs.length() <= 10)
    assert_eq(runs_in(s), 1)
  }
}

///|
/// The three straight sides below a dome from (r, -1) to (-r, -1).
fn below(r : Double) -> Array[@values.Seg2] {
  let l = poly([(-r, -1.0), (-r, -20.0), (r, -20.0), (r, -1.0)])
  [l[0], l[1], l[2]]
}

///|
test "spline domes keep their spans between the corners" {
  let given = Array::makei(10, s => {
    let n = if s % 2 == 0 { 12 } else { 8 }
    let s = s.to_double()
    let (r, h) = (19.0 + s, 5.0 + 0.4 * s)
    let fit = Array::makei(n + 1, i => {
      let x = r - 2.0 * r * i.to_double() / n.to_double()
      v2(x, -1.0 + (h + 1.0) * (1.0 - x / r * (x / r)))
    })
    level(13.0 * s, [..catmull_rom(fit, false), ..below(r)])
  })
  let joins = given.map(g => {
    let spans = g.segs.length() - 3
    Array::makei(g.segs.length(), i => i > 0 && i < spans)
  })
  let m = matched(given, joins~, most=1000)
  traces_the_given(given, joins, m)
  for s in m {
    assert_eq(s.segs.length(), 15)
    assert_eq(runs_in(s), 4)
  }
}

///|
test "domes of uneven fit points keep their shape and their corners" {
  let counts = [13, 7, 21, 5, 13, 9, 17, 4, 11, 21, 6, 13]
  let next = sequence(7UL)
  let given = counts.mapi((s, n) => {
    let s = s.to_double()
    let (r, h) = (19.0 + 3.0 * s, 5.0 + 1.5 * s)
    let gaps = Array::makei(n, _ => 0.5 + next())
    let all = sum_of(gaps)
    let mut u = 0.0
    let fit = [v2(r, -1.0)]
    for g in gaps {
      u = u + g / all
      let x = r - 2.0 * r * fmin(u, 1.0)
      fit.push(v2(x, -1.0 + (h + 1.0) * (1.0 - x / r * (x / r))))
    }
    level(13.0 * s, [..catmull_rom(fit, false), ..below(r)])
  })
  let joins = given.map(g => {
    let spans = g.segs.length() - 3
    Array::makei(g.segs.length(), i => i > 0 && i < spans)
  })
  let m = matched(given, joins~, most=1000)
  traces_the_given(given, joins, m)
  for s in m {
    assert_eq(s.segs.length(), 24)
    assert_eq(runs_in(s), 4)
  }
  // the corners run straight up in columns
  for c in [(1.0, -1.0), (-1.0, -1.0), (-1.0, -20.0), (1.0, -20.0)] {
    let k = vertex_at(m[0], (c.0 * 19.0, c.1))
    for s, section in m {
      assert_true(
        near(starts_of(section)[k], (c.0 * (19.0 + 3.0 * s.to_double()), c.1)),
      )
    }
  }
}

///|
test "sections of several curves keep each curve and every corner" {
  let given = Array::makei(8, s => {
    let even = s % 2 == 0
    let n = if even { 10 } else { 6 }
    let s = s.to_double()
    let (r, h) = (20.0 + s, 6.0 + 0.5 * s)
    let crown = Array::makei(n + 1, i => {
      let x = r - 2.0 * r * i.to_double() / n.to_double()
      v2(x, -1.0 + (h + 1.0) * (1.0 - x / r * (x / r)))
    })
    let left = [v2(-r, -1.0), v2(-r - 2.0, -10.0), v2(-r, -20.0)]
    let right = [v2(r, -20.0), v2(r + 2.0, -10.0), v2(r, -1.0)]
    let floor = if even {
      [line_of((-r, -20.0), (r, -20.0))]
    } else {
      [line_of((-r, -20.0), (0.0, -20.0)), line_of((0.0, -20.0), (r, -20.0))]
    }
    level(
      10.0 * s,
      [
        ..catmull_rom(crown, false),
        ..catmull_rom(left, false),
        ..floor,
        ..catmull_rom(right, false),
      ],
    )
  })
  let joins = given.map(g => {
    let n = g.segs.length()
    let c = n - (if n % 2 == 0 { 6 } else { 5 })
    Array::makei(n, i => (i > 0 && i < c) || i == c + 1 || i == n - 1)
  })
  let m = matched(given, joins~, most=1000)
  traces_the_given(given, joins, m)
  for s in m {
    assert_eq(s.segs.length(), 16)
    assert_eq(runs_in(s), 5)
  }
}

///|
test "reversed winding matches identical vertex pairs across profiles" {
  for
    c in [
      (gon(32, 10.0), rotated(gon(32, 18.0, phase=0.53), 13)),
      (star(14, 12.0, 6.0, 0.0), rotated(star(14, 18.0, 9.0, 0.19), 7)),
      (gon(24, 10.0), gon(37, 15.0)),
      (star(12, 12.0, 6.5, 0.0), gon(30, 15.0, phase=0.31)),
    ] {
    let ccw = matched([level(0.0, c.0), level(10.0, c.1)], most=500)
    let cw = matched(
      [level(0.0, c.0), level(10.0, c.1.rev().map(seg_reversed))],
      most=500,
    )
    for s in 0..<2 {
      let there = starts_of(cw[s])
      assert_eq(there.length(), ccw[s].segs.length())
      for k, a in starts_of(ccw[s]) {
        assert_true(dist(a, there[k]) < 1.0e-9)
      }
    }
  }
}

///|
/// A circle about the origin as four quarter arcs, clockwise when `back`.
fn quarters(r : Double, back : Bool) -> Array[@values.Seg2] {
  let sweep = if back { -PI / 2.0 } else { PI / 2.0 }
  Array::makei(4, k => {
    Arc(center=v2(0.0, 0.0), radius=r, start=k.to_double() * sweep, sweep~)
  })
}

///|
fn placed(z : Double) -> Placed {
  { origin: v3(0.0, 0.0, z), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 1.0, 0.0), }
}

///|
test "circles wound alike do not fold and wound apart fold from every start" {
  let joins = [false, true, true, true]
  let (a, b) = (quarters(10.0, false), quarters(20.0, false))
  let (low, high) = (placed(0.0), placed(30.0))
  assert_false(walls_fold(a, low, b, high, joins))
  assert_true(unfolded_start(a, low, b, high, (0, 0.0)) is None)
  let turned = quarters(20.0, true)
  assert_true(walls_fold(a, low, turned, high, joins))
  assert_true(unfolded_start(a, low, turned, high, (0, 0.0)) is None)
}

///|
test "a start half way round folds and the start that pairs like points does not" {
  let a = quarters(10.0, false)
  let b = rotated(quarters(20.0, false), 2)
  let (low, high) = (placed(0.0), placed(30.0))
  assert_true(walls_fold(a, low, b, high, [false, true, true, true]))
  guard unfolded_start(a, low, b, high, (0, 0.0)) is Some((e, t)) else {
    fail("no start")
  }
  assert_true(e == 2 && t.abs() < 1.0e-9)
}
