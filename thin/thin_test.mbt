// Thin walls against areas worked out by hand: a wall along a chain covers its length times the
// thickness, less what corners overlap and plus what mitres add. Ported from
// `crates/sketch/src/thin_tests.rs`.

///|
extend @values.Vec2 with @geom.Vec2Geom::{cross, dist, dot, normalized, perp}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  area_term,
  closest_param,
  derivative,
  end,
  end_tangent,
  length,
  point_at,
  reversed,
  start,
  start_tangent,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{polyline, signed_area}

///|
extend @values.Region2 with @profile.Region2Geom::{area, contains}

///|
const PI : Double = 3.141592653589793

///|
type Curves = Array[Array[@values.Seg2]]

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn line(a : (Double, Double), b : (Double, Double)) -> Array[@values.Seg2] {
  [Line(a=v(a.0, a.1), b=v(b.0, b.1))]
}

///|
fn from_to(a : @values.Vec2, b : @values.Vec2) -> Array[@values.Seg2] {
  [Line(a~, b~)]
}

///|
fn arc(
  center : @values.Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
) -> Array[@values.Seg2] {
  [Arc(center~, radius~, start~, sweep~)]
}

///|
fn ring(x : Double, y : Double, r : Double) -> Array[@values.Seg2] {
  @values.Loop2::circle(v(x, y), r).segs
}

///|
fn walls(
  curves : Curves,
  inside : Double,
  outside : Double,
) -> Array[@values.Region2] raise {
  @thin.thin_wall_regions(curves, inside, outside).map(r => r.region)
}

///|
fn area(curves : Curves, inside : Double, outside : Double) -> Double raise {
  sum(walls(curves, inside, outside).map(r => r.area()))
}

///|
fn sum(xs : Array[Double]) -> Double {
  xs.fold(init=0.0, (a, b) => a + b)
}

///|
fn within(a : Double, b : Double, tol : Double) -> Unit raise {
  if !((a - b).abs() < tol) {
    fail("\{a} is not \{b}")
  }
}

///|
fn close(a : Double, b : Double) -> Unit raise {
  within(a, b, 1.0e-6 * (1.0 + b.abs()))
}

///|
fn refused(curves : Curves, inside : Double, outside : Double) -> Bool {
  try {
    @thin.thin_wall_regions(curves, inside, outside) |> ignore
    false
  } catch {
    _ => true
  }
}

///|
fn length(curves : Curves) -> Double {
  sum(curves.flatten().map(s => s.length()))
}

///|
fn sq(x : Double) -> Double {
  x * x
}

///|
/// A 40 × 20 rectangle, its sides listed in any order and drawn either way.
fn rectangle() -> Curves {
  [
    line((0.0, 0.0), (40.0, 0.0)),
    line((40.0, 20.0), (0.0, 20.0)),
    line((40.0, 0.0), (40.0, 20.0)),
    line((0.0, 0.0), (0.0, 20.0)),
  ]
}

///|
/// How far `p` is from the nearest of `curves`.
fn distance(curves : Curves, p : @values.Vec2) -> Double {
  let mut least = 1.0e300
  for s in curves.flatten() {
    let d = s.point_at(s.closest_param(p)).dist(p)
    if d < least {
      least = d
    }
  }
  least
}

///|
/// The turn (radians, counter-clockwise positive) at each joint of a closed chain.
fn turns(curves : Curves) -> Array[Double] {
  let segs = curves.flatten()
  segs.mapi((i, s) => {
    let a = s.end_tangent()
    let b = segs[(i + 1) % segs.length()].start_tangent()
    @det.atan2(a.cross(b), a.dot(b))
  })
}

///|
fn bends(curves : Curves) -> Double {
  sum(
    curves
    .flatten()
    .map(s => {
      let a = s.start_tangent()
      let b = s.end_tangent()
      @det.atan2(a.cross(b), a.dot(b))
    }),
  )
}

///|
/// A wall that is one sound outline: one region, no tiny edge, closed loops, corners that don't
/// touch, and every point as far from the curves as a side of the wall is.
fn sound_wall(
  regions : Array[@values.Region2],
  curves : Curves,
  thickness : Double,
  far : Double,
) -> Unit raise {
  assert_eq(regions.length(), 1)
  for lp in regions[0].loops() {
    let n = lp.segs.length()
    let corners = lp.segs.map(s => s.start())
    let lengths = lp.segs.map(s => s.length())
    let total = sum(lengths)
    for i in 0..<n {
      assert_true(lengths[i] > 1.0e-3)
      assert_true(lp.segs[i].end().dist(corners[(i + 1) % n]) <= 1.0e-6)
      let mut run = 0.0
      for j in (i + 1)..<n {
        run += lengths[j - 1]
        let gap = corners[i].dist(corners[j])
        let apart = if run < total - run { run } else { total - run }
        if j > i + 1 && !(i == 0 && j == n - 1) {
          assert_true(gap > 1.0e-3)
        }
        assert_true(gap >= thickness / 10.0 || apart < thickness)
      }
    }
    for p in lp.polyline(1.0e-4).items {
      assert_true(distance(curves, p) < far + 1.0e-3)
    }
  }
}

///|
fn widest_gap(l : @values.Loop2) -> Double {
  let mut widest = 0.0
  for i, s in l.segs {
    let gap = s.end().dist(l.segs[(i + 1) % l.segs.length()].start())
    if gap > widest {
      widest = gap
    }
  }
  widest
}

///|
fn counts(regions : Array[@values.Region2]) -> Array[(Int32, Array[Int32])] {
  regions.map(r => (r.outer.segs.length(), r.holes.map(h => h.segs.length())))
}

///|
test "a rectangle makes a ring on either side or centred" {
  // The mitred corners keep straight sides: four lines outside, four inside.
  assert_eq(counts(walls(rectangle(), 1.0, 1.0)), [(4, [4])])
  close(area(rectangle(), 1.0, 1.0), 42.0 * 22.0 - 38.0 * 18.0)
  close(area(rectangle(), 2.0, 0.0), 40.0 * 20.0 - 36.0 * 16.0)
  close(area(rectangle(), 0.0, 2.0), 44.0 * 24.0 - 40.0 * 20.0)
  close(area(rectangle(), 0.5, 1.5), 43.0 * 23.0 - 39.0 * 19.0)
}

///|
test "an open corner has its inside where it bends" {
  let l = [line((0.0, 0.0), (10.0, 0.0)), line((10.0, 10.0), (10.0, 0.0))]
  close(area(l, 1.0, 1.0), 40.0)
  close(area(l, 2.0, 0.0), 36.0)
  close(area(l, 0.0, 2.0), 44.0)
  let inside = walls(l, 2.0, 0.0)
  assert_true(
    inside[0].contains(v(5.0, 1.0)) && !inside[0].contains(v(5.0, -1.0)),
  )
}

///|
test "walls inside sharp corners stay inside the outline" {
  let triangle = [
    line((0.0, 0.0), (20.0, 0.0)),
    line((20.0, 0.0), (0.0, 10.0)),
    line((0.0, 10.0), (0.0, 0.0)),
  ]
  let regions = walls(triangle, 1.0, 0.0)
  for p in regions[0].outer.polyline(1.0e-4).items {
    assert_true(
      p.x >= -1.0e-9 &&
      p.y >= -1.0e-9 &&
      p.x / 20.0 + p.y / 10.0 <= 1.0 + 1.0e-9,
    )
  }
  let r = 200.0 / (30.0 + 500.0.sqrt())
  close(area(triangle, 1.0, 0.0), 100.0 * (1.0 - sq((r - 1.0) / r)))
  assert_eq(counts(regions), [(3, [3])])
  // A parallelogram with 80 degree corners.
  let a = 80.0 * PI / 180.0
  let (c, s) = (@det.cos(a), @det.sin(a))
  let p = [
    (0.0, 0.0),
    (20.0, 0.0),
    (20.0 + 10.0 * c, 10.0 * s),
    (10.0 * c, 10.0 * s),
  ]
  let sides = p.mapi((k, q) => line(q, p[(k + 1) % 4]))
  let (h1, h2) = (10.0 * s, 20.0 * s)
  close(area(sides, 1.0, 0.0), (h1 * h2 - (h1 - 2.0) * (h2 - 2.0)) / s)
  // A segment of a circle, chord and arc meeting at 60 degrees.
  let x = 75.0.sqrt()
  let cap = [
    arc(v(0.0, 0.0), 10.0, PI / 6.0, 2.0 * PI / 3.0),
    line((-x, 5.0), (x, 5.0)),
  ]
  let segment = (r : Double, d : Double) => {
    r * r * @det.acos(d / r) - d * (r * r - d * d).sqrt()
  }
  close(area(cap, 1.0, 0.0), segment(10.0, 5.0) - segment(9.0, 6.0))
}

///|
/// A closed curve of ten cubics that turns by 0.0165° to 13.5° where they meet.

///|
let eye_points : Array[(Double, Double)] = [
  (-54.790763141449986, -53.14733414819793),
  (-56.380451835902065, -52.643633155083336),
  (-58.29869570096665, -52.478519551531235),
  (-60.025909396858324, -52.95713999727084),
  (-61.07553030450207, -53.159456412762495),
  (-62.239267702702065, -53.24765633769792),
  (-63.07361391204374, -53.99463864035002),
  (-64.19555039795206, -54.59949784121045),
  (-64.52870366891665, -55.981017992450035),
  (-64.52452357768749, -57.16398381030419),
  (-64.55921833488956, -58.605697275243756),
  (-64.09731825406665, -60.09840785317917),
  (-63.05480350151248, -61.126292286431266),
  (-62.32454156377706, -62.00327542631041),
  (-61.442124305299984, -62.80794298792503),
  (-60.32394990149791, -63.135662140291686),
  (-59.225003917349994, -63.480937675820854),
  (-58.011523433522896, -63.30077574384376),
  (-56.991581173606235, -62.79749275985208),
  (-56.27762159166457, -62.53790909452084),
  (-55.473790048295825, -62.22273021584169),
  (-55.15652112400208, -61.46738773073125),
  (-54.291660248687506, -59.972587107181255),
  (-53.14965932487917, -58.48823671170416),
  (-53.10367832135833, -56.68703540105625),
  (-53.0280186701104, -56.00860659456251),
  (-53.06898356415624, -55.28461479367081),
  (-53.48782870531875, -54.716122386504196),
  (-53.84480849628957, -54.13425368740417),
  (-54.17001959391874, -53.34421644509166),
]

///|
fn cubics(p : Array[(Double, Double)], n : Int32) -> Curves {
  let q = (i : Int32) => {
    let (x, y) = p[i % p.length()]
    v(x, y)
  }
  Array::makei(n, k => {
    [Cubic(p0=q(3 * k), p1=q(3 * k + 1), p2=q(3 * k + 2), p3=q(3 * k + 3))]
  })
}

///|
test "a closed curve with slight kinks makes one ring" {
  let eye = cubics(eye_points, 10)
  let length = length(eye)
  within(length, 35.19818, 1.0e-5)
  let turns = turns(eye)
  let sharpest = turns.fold(init=0.0, (m, t) => {
    if t.abs() > m {
      t.abs()
    } else {
      m
    }
  })
  within(sharpest * 180.0 / PI, 13.51, 0.01)
  // Between straight neighbours a mitre adds tan(a/2) - a/2 at a joint that turns left by a, and
  // the cut takes as much at one that turns right.
  let kinks = sum(turns.map(a => @det.tan(a / 2.0) - a / 2.0))
  let far = 1.0 / @det.cos(sharpest / 2.0)
  for t in [0.2, 0.5, 0.8, 1.2] {
    for side in 0..<3 {
      if side == 1 && t == 1.2 {
        continue
      }
      let round = (PI + kinks) * t * t
      let (inside, outside, expected) = match side {
        0 => (0.0, t, length * t + round)
        1 => (t, 0.0, length * t - round)
        _ => (t / 2.0, t / 2.0, length * t)
      }
      let regions = walls(eye, inside, outside)
      let most = if inside > outside { inside } else { outside }
      sound_wall(regions, eye, t, most * far)
      assert_eq(regions[0].holes.length(), 1)
      // The side that is the curve itself keeps its ten curves.
      if outside == 0.0 {
        assert_eq(regions[0].outer.segs.length(), 10)
      }
      if inside == 0.0 {
        assert_eq(regions[0].holes[0].segs.length(), 10)
      }
      within(regions[0].area(), expected, 2.0 * length * 1.0e-4 + 1.0e-3)
    }
  }
  // An inside wall thicker than the tightest bend is refused.
  assert_true(refused(eye, 1.2, 0.0))
}

///|
/// A straight start and twelve cubics, tangent at every joint, left open.

///|
let wave_points : Array[(Double, Double)] = [
  (-0.8778204654058828, -23.710139435634414),
  (-1.8162523145349536, -22.377106366122984),
  (-1.3798501493613389, -20.85973101439335),
  (0.022572525920700144, -20.1273779511747),
  (1.126492615194089, -19.55090462884669),
  (2.2509824460142207, -18.153535962308396),
  (0.7273369463588092, -17.33841697067937),
  (-0.510250962558102, -16.67633290414501),
  (-2.4140062443336423, -15.276374926842248),
  (-1.0755390591784448, -13.85597783275405),
  (-0.10558249300372756, -12.826648534832872),
  (1.0558926014198926, -11.887569970498797),
  (1.317984707948103, -10.47218899329855),
  (1.634794098371709, -8.761317229384082),
  (-1.8074741126556608, -8.32863505027034),
  (-1.308788493658302, -6.542479434339541),
  (-0.9171531089866247, -5.139748505112084),
  (0.5220941643600251, -4.457028845067183),
  (1.196761883557061, -3.2510707472459317),
  (2.146639147391175, -1.5531798512350958),
  (-1.0441883287200948, -0.8454246976926642),
  (-1.6093374962259321, 0.7116615811233109),
  (-2.2194107512823606, 2.39252169583126),
  (0.8876060674870478, 2.897871800080932),
  (1.1528708608951825, 4.519312296226006),
  (1.4463136979247118, 6.3129920874650765),
  (-1.4801724867885615, 6.942932764562143),
  (-1.66409677207152, 8.78593770504525),
  (-1.854673436599864, 10.695602509375867),
  (2.1498240891316764, 11.75506088316096),
  (0.7749900565846538, 13.503595622522191),
  (-0.3164743887899918, 14.891736630335025),
  (-1.6632795911791503, 15.740602089987103),
  (-0.527528290970701, 17.83208647279194),
  (-0.38247891144073853, 18.099194696191525),
  (-0.23784754165003377, 18.365884909851808),
  (-0.09321617185935117, 18.63299313325137),
]

///|
test "a wall along tangent curves has no corner pieces" {
  let wave = cubics(wave_points, 12)
  wave.push(line(wave_points[0], (-0.014351731459775863, -24.936688148689672)))
  let length = length(wave)
  for t in [0.8, 1.599981] {
    let regions = walls(wave, t / 2.0, t / 2.0)
    assert_eq(regions[0].holes.length(), 0)
    assert_eq(regions[0].outer.segs.filter(s => s is Line(..)).length(), 4)
    sound_wall(regions, wave, t, t / 2.0)
    within(regions[0].area(), length * t, 2.0 * length * 1.0e-4)
  }
}

///|
/// Seven lines and four rounded shoulder curves, with two notches and a sharp tip.
let arrow : Curves = [
  line(
    (56.94098536856046, -69.28875642962501),
    (56.94098536856046, -76.04461987420416),
  ),
  line(
    (56.94098536856046, -76.04461987420416),
    (82.27610029941673, -76.04461987420416),
  ),
  line(
    (82.27610029941673, -76.04461987420416),
    (80.7980200407834, -80.84754469651665),
  ),
  [
    Conic(
      a=v(80.7980200407834, -80.84754469651665),
      apex=v(80.80261814113547, -81.52848155774791),
      b=v(81.06679990681883, -81.84533247291876),
      w=1.0,
    ),
  ],
  [
    Conic(
      a=v(81.06679990681883, -81.84533247291876),
      apex=v(81.33056366337922, -82.16218338808955),
      b=v(82.38185660751464, -81.85034858239376),
      w=1.0,
    ),
  ],
  line(
    (82.38185660751464, -81.85034858239376),
    (96.4219470280396, -72.66627014279166),
  ),
  line(
    (96.4219470280396, -72.66627014279166),
    (82.48761291561252, -62.95508219919168),
  ),
  [
    Conic(
      a=v(82.48761291561252, -62.95508219919168),
      apex=v(81.48480902973543, -62.84890788197083),
      b=v(81.00995066610216, -63.16575879714168),
      w=1.0,
    ),
  ],
  [
    Conic(
      a=v(81.00995066610216, -63.16575879714168),
      apex=v(80.53467429334592, -63.482609712312524),
      b=v(80.5873434428334, -64.22123183250625),
      w=1.0,
    ),
  ],
  line(
    (80.5873434428334, -64.22123183250625),
    (82.27651830853966, -69.28875642962501),
  ),
  line(
    (82.27651830853966, -69.28875642962501),
    (56.94098536856046, -69.28875642962501),
  ),
]

///|
test "an outline with sharp and rounded corners is one ring" {
  let t = 0.8
  let regions = walls(arrow, 0.0, t)
  // The hole is the arrow itself, curve for curve.
  assert_eq(regions[0].holes.map(h => h.segs.length()), [11])
  let turns = turns(arrow)
  let sharpest = turns.fold(init=0.0, (m, a) => if a > m { a } else { m })
  within(sharpest * 180.0 / PI, 112.0, 1.0)
  sound_wall(regions, arrow, t, t / @det.cos(sharpest / 2.0))
  for p in regions[0].outer.polyline(1.0e-4).items {
    assert_true(distance(arrow, p) > t - 1.0e-3)
  }
  let corners = sum(turns.map(a => @det.tan(a / 2.0)))
  let length = length(arrow)
  within(
    regions[0].area(),
    length * t + t * t * (corners + bends(arrow) / 2.0),
    length * 1.0e-4 + 1.0e-3,
  )
}

///|
test "a kinked polyline wall has one corner per kink" {
  let curves = []
  let mut at = v(0.0, 0.0)
  let mut heading = 0.0
  let mut tans = 0.0
  for k, turn in [0.0, 0.01, 1.0, 13.5, -5.0, 60.0] {
    let turn = turn * PI / 180.0
    heading += turn
    tans += @det.tan(turn / 2.0)
    let next = at + @geom.from_angle(heading).scale(4.0 + k.to_double())
    curves.push(from_to(at, next))
    at = next
  }
  let length = length(curves)
  for sides in [(0.5, 0.5), (0.3, 0.0), (0.0, 0.3), (0.2, 0.7)] {
    let (inside, outside) = sides
    let regions = walls(curves, inside, outside)
    assert_eq(counts(regions), [(14, [])])
    close(
      regions[0].area(),
      length * (inside + outside) + tans * (sq(outside) - sq(inside)),
    )
  }
}

///|
test "walls that run into each other or themselves are still one region" {
  // Two rings whose walls overlap.
  let regions = walls([ring(0.0, 0.0, 10.0), ring(0.0, 0.0, 10.4)], 0.25, 0.25)
  assert_eq(regions.map(r => r.holes.length()), [1])
  close(regions[0].area(), PI * (sq(10.65) - sq(9.75)))
  // Two rings that stay apart are two rings.
  let apart = [ring(0.0, 0.0, 10.0), ring(0.0, 0.0, 11.0)]
  assert_eq(walls(apart, 0.25, 0.25).length(), 2)
  close(
    area(apart, 0.25, 0.25),
    PI * (sq(10.25) - sq(9.75) + sq(11.25) - sq(10.75)),
  )
  // A U whose arms are closer together than the wall is thick: a solid block.
  let u = [
    line((0.0, 10.0), (0.0, 0.0)),
    line((0.0, 0.0), (1.0, 0.0)),
    line((1.0, 0.0), (1.0, 10.0)),
  ]
  let regions = walls(u, 1.0, 1.0)
  assert_eq(regions.map(r => r.holes.length()), [0])
  close(regions[0].area(), 33.0)
}

///|
test "a wall that overlaps a huge ring by a few micrometres joins it" {
  let r = 10000.0
  let whole = PI * (sq(r + 1.0) - r * r)
  for at in [(r + 0.997, false), (r + 1.01, true)] {
    let (y, apart) = at
    let curves = [
      arc(v(0.0, 0.0), r, 0.0, PI),
      arc(v(0.0, 0.0), r, PI, PI),
      line((1.0, y), (-1.0, y)),
    ]
    let regions = walls(curves, 0.0, 1.0)
    let shared = if apart {
      0.0
    } else {
      2.0 * (r + 1.0 - y) - 1.0 / (3.0 * (r + 1.0))
    }
    assert_eq(regions.length(), if apart { 2 } else { 1 })
    within(sum(regions.map(w => w.area())), whole + 2.0 - shared, 1.0e-4)
  }
}

///|
test "a segment shorter than the cuts at its ends is left out of the inner side" {
  let d = 0.5
  let turn = 2.0 * PI / 180.0
  let p0 = v(-10.0, 0.0)
  let p1 = v(0.0, 0.0)
  let p2 = p1 + @geom.from_angle(turn).scale(0.01)
  let p3 = p2 + @geom.from_angle(2.0 * turn).scale(10.0)
  let curves = [from_to(p0, p1), from_to(p1, p2), from_to(p2, p3)]
  let regions = walls(curves, d, 0.0)
  assert_eq(counts(regions), [(7, [])])
  let x = v(
    p2.x + ((d - p2.y) * @det.cos(2.0 * turn) - d) / @det.sin(2.0 * turn),
    d,
  )
  let outline = [
    p0,
    p1,
    p2,
    p3,
    p3 + @geom.from_angle(2.0 * turn).perp().scale(d),
    x,
    p0 + v(0.0, d),
  ]
  close(regions[0].area(), @values.Loop2::polygon(outline).signed_area())
  let regions = walls(curves, 0.0, d)
  assert_eq(counts(regions), [(8, [])])
  close(regions[0].area(), 20.01 * d + 2.0 * d * d * @det.tan(turn / 2.0))
}

///|
test "a fillet smaller than the wall leaves a sharp corner inside" {
  let (w, h, r) = (40.0, 20.0, 0.5)
  let curves = rounded(w, h, r, 0.0)
  let whole = w * h - (4.0 - PI) * r * r
  let around = 2.0 * (w + h) - 8.0 * r + 2.0 * PI * r
  let regions = walls(curves, 2.0, 0.0)
  assert_eq(counts(regions), [(8, [4])])
  close(regions[0].area(), whole - 36.0 * 16.0)
  close(area(curves, 0.25, 0.0), around * 0.25 - PI * 0.0625)
  close(area(curves, 0.0, 2.0), around * 2.0 + PI * 4.0)
  close(area(curves, 2.0, 2.0), around * 2.0 + PI * 4.0 + whole - 36.0 * 16.0)
}

///|
test "a step shorter than the wall keeps its mitre" {
  let step = [
    line((-10.0, 0.0), (0.0, 0.0)),
    line((0.0, 0.0), (0.0, 0.3)),
    line((0.0, 0.3), (10.0, 0.3)),
  ]
  for sides in [(1.0, 0.0), (0.0, 1.0), (0.5, 0.5)] {
    let regions = walls(step, sides.0, sides.1)
    assert_eq(counts(regions), [(8, [])])
    close(regions[0].area(), 20.3)
  }
  let left = walls(step, 1.0, 0.0)[0]
  assert_true(left.contains(v(-0.5, 1.2)))
  assert_true(!left.contains(v(-1.5, 1.2)) && !left.contains(v(0.5, 0.2)))
}

///|
test "a straight wall takes its side from the drawn direction, however far out" {
  assert_true(
    walls([line((0.0, 0.0), (10.0, 0.0))], 2.0, 0.0)[0].contains(v(5.0, 1.0)),
  )
  assert_true(
    walls([line((10.0, 0.0), (0.0, 0.0))], 2.0, 0.0)[0].contains(v(5.0, -1.0)),
  )
  close(area([line((0.0, 0.0), (10.0, 0.0))], 1.5, 0.5), 20.0)
  let u = v(0.6, 0.8)
  for far in [0.0, 1.0e4, 1.0e5, 1.0e6] {
    let o = v(far, -0.7 * far)
    for chain in [(2, 1.0), (3, 0.3)] {
      let (n, len) = chain
      let at = (i : Double) => o + u.scale(len * i)
      let curves = Array::makei(n, i => {
        from_to(at(i.to_double()), at((i + 1).to_double()))
      })
      let regions = walls(curves, 0.5 * len, 0.0)
      let mid = at(n.to_double() * 0.5)
      let left = v(-u.y, u.x).scale(0.25 * len)
      assert_true(regions.any(r => r.contains(mid + left)))
      assert_true(!regions.any(r => r.contains(mid - left)))
    }
  }
}

///|
test "a circle makes an exact ring" {
  let circle = ring(3.0, 4.0, 10.0)
  let regions = walls([circle], 1.0, 1.0)
  assert_eq(regions.map(r => r.holes.length()), [1])
  for l in regions[0].loops() {
    assert_true(l.segs.all(s => s is Arc(..)))
  }
  close(regions[0].area(), PI * 40.0)
  close(area([circle], 3.0, 0.0), PI * 51.0)
  // A clockwise circle still has its inside inside.
  let back = circle.map(s => s.reversed())
  back.rev_in_place()
  close(area([back], 3.0, 0.0), PI * 51.0)
}

///|
test "walls that cross or meet are one region" {
  let crossing = [
    line((-10.0, 0.0), (10.0, 0.0)),
    line((0.0, -10.0), (0.0, 10.0)),
  ]
  let meeting = [(10.0, 0.0), (0.0, 10.0), (-10.0, 0.0), (0.0, -10.0)].map(p => {
    line((0.0, 0.0), p)
  })
  for curves in [crossing, meeting] {
    let regions = walls(curves, 1.0, 1.0)
    assert_eq(regions.length(), 1)
    close(regions[0].area(), 76.0)
  }
  let barred = [ring(0.0, 0.0, 10.0), line((-10.0, 0.0), (10.0, 0.0))]
  assert_eq(walls(barred, 1.0, 1.0).map(r => r.holes.length()), [2])
  let apart = [line((0.0, 0.0), (10.0, 0.0)), line((0.0, 5.0), (10.0, 5.0))]
  assert_eq(walls(apart, 1.0, 1.0).length(), 2)
}

///|
test "a spline wall is its length times its thickness" {
  let s : @values.Seg2 = Cubic(
    p0=v(0.0, 0.0),
    p1=v(10.0, 8.0),
    p2=v(20.0, -8.0),
    p3=v(30.0, 0.0),
  )
  let regions = walls([[s]], 0.5, 0.5)
  within(regions[0].area(), s.length(), 2.0 * s.length() * 1.0e-4)
  for q in [0.25, 0.5, 0.75] {
    let p = s.point_at(q)
    guard! s.derivative(q).normalized() is Some(way)
    let n = way.perp()
    for side in [1.0, -1.0] {
      assert_true(regions[0].contains(p + n.scale(0.4 * side)))
      assert_true(!regions[0].contains(p + n.scale(0.6 * side)))
    }
  }
  // Each fitted piece knows the curve and the side it is an offset of.
  let owners = @thin.offset_owners([[s]], regions[0], 0.5, 0.5)
  for o in owners {
    match o {
      (Line(..), owner) => assert_eq(owner, None)
      (piece, owner) => {
        let left = piece.point_at(0.5).y >
          s.point_at(s.closest_param(piece.point_at(0.5))).y
        assert_eq(owner, Some((0, left)))
      }
    }
  }
}

///|
test "a wall thicker than an arc's radius covers the arc's whole sector" {
  let r = 2.0
  let path = [
    line((-10.0, 0.0), (0.0, 0.0)),
    arc(v(0.0, 2.0), r, -PI / 2.0, PI / 2.0),
    line((2.0, 2.0), (2.0, 12.0)),
  ]
  for half in [1.9, 2.0, 2.1, 3.0] {
    assert_eq(walls(path, half, half).map(r => r.holes.length()), [0])
  }
  let half = [arc(v(0.0, 0.0), r, 0.0, PI)]
  close(area(half, 3.0, 0.0), 0.5 * PI * r * r)
  close(area(half, 2.5, 2.5), 0.5 * PI * sq(4.5))
}

///|
test "walls without thickness, curves or finite numbers are refused" {
  let nan = 0.0 / 0.0
  let l = [line((0.0, 0.0), (10.0, 0.0))]
  assert_true(refused(l, 0.0, 0.0))
  assert_true(refused(l, -1.0, 2.0))
  assert_true(refused(l, nan, 1.0))
  assert_true(refused(l, 1.0, 1.0 / 0.0))
  assert_true(refused(l, 1.0, 1.0e10))
  assert_true(refused([], 1.0, 1.0))
  assert_true(refused([line((nan, 0.0), (1.0, 0.0))], 1.0, 1.0))
  let many = Array::makei(@thin.MAX_THIN_SEGMENTS + 1, k => {
    let x = k.to_double()
    line((x, 0.0), (x + 1.0, 0.0))
  })
  assert_true(refused(many, 1.0, 1.0))
}

///|
test "a honeycomb is one region with a hole per cell" {
  let a = 5.0
  let w = a * 3.0.sqrt()
  let seen : Set[(Double, Double, Double, Double)] = Set([])
  let cells = []
  let key = (p : @values.Vec2) => {
    ((p.x * 1.0e4).round() + 0.0, (p.y * 1.0e4).round() + 0.0)
  }
  for i in 0..<4 {
    for j in 0..<4 {
      let c = v(
        i.to_double() * w + (if j % 2 == 1 { w / 2.0 } else { 0.0 }),
        j.to_double() * 1.5 * a,
      )
      let corners = Array::makei(6, k => {
        c + @geom.from_angle(PI / 6.0 + k.to_double() * PI / 3.0).scale(a)
      })
      for k in 0..<6 {
        let (p, q) = (corners[k], corners[(k + 1) % 6])
        let (kp, kq) = (key(p), key(q))
        let edge = if kp < kq {
          (kp.0, kp.1, kq.0, kq.1)
        } else {
          (kq.0, kq.1, kp.0, kp.1)
        }
        if !seen.contains(edge) {
          seen.insert(edge)
          cells.push(from_to(p, q))
        }
      }
    }
  }
  assert_eq(walls(cells, 0.4, 0.4).map(r => r.holes.length()), [16])
}

///|
fn polygon(pts : Array[@values.Vec2]) -> Curves {
  pts.mapi((i, p) => from_to(p, pts[(i + 1) % pts.length()]))
}

///|
/// The area of a wall along the convex polygon `curves` whose short sides are corners of `whole`
/// cut off, thick enough inside that the short sides' offsets are cut away.
fn chamfered_wall_area(
  curves : Curves,
  whole : Array[@values.Vec2],
  inside : Double,
  outside : Double,
) -> Double {
  let grown = (curves : Curves, d : Double) => {
    sum(curves.flatten().map(s => s.area_term())) +
    length(curves) * d +
    d * d * sum(turns(curves).map(a => @det.tan(a / 2.0)))
  }
  grown(curves, outside) - grown(polygon(whole), -inside)
}

///|
test "a sharp corner cut by a short segment keeps its whole wall" {
  let whole = [v(0.0, 0.0), v(20.0, 0.0), v(10.0, 10.0 * 3.0.sqrt())]
  for
    row in [
      (1.0e-3, 0.4, 0.4),
      (0.05, 0.8, 0.0),
      (1.0e-3, 0.8, 0.0),
      (0.05, 0.4, 0.4),
    ] {
    let (cut, inside, outside) = row
    let corners = []
    for i, p in whole {
      guard! (whole[(i + 2) % 3] - p).normalized() is Some(da)
      guard! (whole[(i + 1) % 3] - p).normalized() is Some(db)
      // The corner is 60 degrees.
      let along = cut / 2.0 / @det.sin(@det.acos(da.dot(db)) / 2.0)
      corners.push(p + da.scale(along))
      corners.push(p + db.scale(along))
    }
    let curves = polygon(corners)
    let regions = walls(curves, inside, outside)
    assert_eq(regions.map(r => r.holes.map(h => h.segs.length())), [[3]])
    close(
      regions[0].area(),
      chamfered_wall_area(curves, whole, inside, outside),
    )
    for p in regions[0].holes[0].polyline(1.0e-3).items {
      within(distance(polygon(whole), p), inside, 1.0e-6)
    }
    for p in regions[0].outer.polyline(1.0e-3).items {
      let d = distance(curves, p)
      assert_true(d < outside / @det.cos(PI / 6.0) + 1.0e-6)
    }
  }
}

///|
/// A rectangle with corners rounded at radius `r`, where every arc leaves and meets its lines
/// turned by `kink` (radians) instead of tangent.
fn rounded(w : Double, h : Double, r : Double, kink : Double) -> Curves {
  let corners = [
    (v(w - r, r), -PI / 2.0),
    (v(w - r, h - r), 0.0),
    (v(r, h - r), PI / 2.0),
    (v(r, r), PI),
  ]
  let arcs = corners.map(c => arc(c.0, r, c.1 + kink, PI / 2.0 - 2.0 * kink))
  let out = []
  for k in 0..<4 {
    out.push(from_to(arcs[(k + 3) % 4][0].end(), arcs[k][0].start()))
    out.push(arcs[k])
  }
  out
}

///|
test "a rounded rectangle with slightly kinked fillets is one ring" {
  let kink = 1.0e-4
  let curves = rounded(26.837, 37.454, 2.5388, kink)
  let joints = turns(curves)
  assert_true(joints.all(a => (a.abs() - kink).abs() < 1.0e-9))
  let corners = sum(joints.map(a => @det.tan(a / 2.0)))
  for sides in [(0.2266, 0.0), (0.1133, 0.1133), (0.2266, 0.0199)] {
    let (inside, outside) = sides
    let regions = walls(curves, inside, outside)
    sound_wall(regions, curves, inside + outside, inside * (1.0 + kink * kink))
    assert_eq(counts(regions), [(8, [8])])
    close(
      regions[0].area(),
      length(curves) * (inside + outside) +
      (sq(outside) - sq(inside)) * (corners + bends(curves) / 2.0),
    )
    if outside == 0.0 {
      within(regions[0].area(), 27.9877, 2.0e-4)
    }
  }
}

///|
test "joints too slight for a corner leave no gap in the outline" {
  let o = v(0.0, 0.0)
  for kink in [1.0e-9, 1.0e-7, 5.0e-7, 9.0e-7] {
    let on = @geom.from_angle(kink)
    let straight = line((-10.0, 0.0), (0.0, 0.0))
    let bent = arc(
      @geom.from_angle(PI / 2.0 + kink).scale(10.0),
      10.0,
      -PI / 2.0 + kink,
      1.0,
    )
    let back = arc(v(0.0, 10.0), 10.0, -PI / 2.0 - 1.0, 1.0)
    let second = arc(on.perp().scale(4.0), 4.0, -PI / 2.0 + kink, 1.0)
    let away = from_to(o, on.scale(10.0))
    for
      curves in [
        [straight, bent],
        [back, away],
        [straight, away],
        [back, second],
      ] {
      for sides in [(0.0, 1.0), (1.0, 0.0), (0.5, 0.5), (0.2, 0.9)] {
        let (inside, outside) = sides
        let regions = walls(curves, inside, outside)
        // Two sides of two pieces each, and two square ends.
        assert_eq(counts(regions), [(6, [])])
        assert_true(widest_gap(regions[0].outer) <= 1.0e-12)
        within(
          regions[0].area(),
          length(curves) * (inside + outside) +
          (sq(outside) - sq(inside)) * bends(curves) / 2.0,
          1.0e-5,
        )
      }
    }
    for sides in [(0.0, 1.0), (1.0, 0.0), (0.5, 0.5)] {
      let regions = walls(rounded(20.0, 10.0, 2.0, kink), sides.0, sides.1)
      assert_eq(counts(regions), [(8, [8])])
      for l in regions[0].loops() {
        assert_true(widest_gap(l) <= 1.0e-12)
      }
    }
  }
}

///|
test "arcs whose ends are a hair apart keep their wall whole and exact" {
  for off in [1.0e-9, 1.0e-8, 1.0e-7, 9.0e-7] {
    let o = v(0.0, 0.0)
    let curves = [[..arc(o, 10.0, 0.0, PI), ..arc(o, 10.0 - off, PI, PI)]]
    for sides in [(1.0, 0.0), (0.5, 0.5), (0.0, 1.0)] {
      let (inside, outside) = sides
      let regions = walls(curves, inside, outside)
      assert_eq(counts(regions), [(2, [2])])
      if inside > 0.0 && outside > 0.0 {
        for l in regions[0].loops() {
          assert_true(widest_gap(l) <= 1.0e-12)
        }
      }
      let half = (r : Double) => PI / 2.0 * (sq(r + outside) - sq(r - inside))
      close(regions[0].area(), half(10.0) + half(10.0 - off))
    }
  }
}

///|
test "a chain far from the origin gets the wall it gets near it" {
  let arcs = (at : @values.Vec2) => {
    [
      arc(
        at + v(0.0, 6.86770749382),
        6.867707493810349,
        -PI / 2.0,
        1.8276404161779332,
      ),
      arc(
        at + v(5.35313224417, 8.27368154783),
        1.333017993567737,
        0.25684408938303654,
        0.499158527618886,
      ),
      arc(
        at + v(5.44087547035, 8.35573364276),
        1.2128882629998334,
        0.7564096432108918,
        1.1442290389303746,
      ),
    ]
  }
  let (inside, outside) = (0.05122559924362529, 0.08709485627801528)
  let near = walls(arcs(v(0.0, 0.0)), inside, outside)
  for at in [v(0.0, 0.0), v(1.0e5, 1.0e5), v(-7.0e4, 3.0e4)] {
    let regions = walls(arcs(at), inside, outside)
    // Three arcs a side and two square ends.
    assert_eq(counts(regions), [(8, [])])
    let segs : Array[@values.Seg2] = regions[0].outer.segs.map(s => {
      match s {
        Line(a~, b~) => Line(a=a - at, b=b - at)
        Arc(center~, radius~, start~, sweep~) =>
          Arc(center=center - at, radius~, start~, sweep~)
        other => other
      }
    })
    let moved : @values.Region2 = { outer: { segs, }, holes: [], }
    within(moved.area(), near[0].area(), 1.0e-9)
  }
}

///|
test "walls come in the order the union alone gives them" {
  let curves = [
    ring(0.0, 0.0, 20.0),
    line((-20.0, 0.0), (20.0, 0.0)),
    ring(60.0, 0.0, 5.0),
    line((-60.0, -5.0), (-40.0, -5.0)),
    line((-40.0, -5.0), (-40.0, 5.0)),
    line((-40.0, 5.0), (-60.0, 5.0)),
    line((-60.0, 5.0), (-60.0, -5.0)),
  ]
  let regions = walls(curves, 0.5, 0.5)
  assert_eq(regions.map(r => r.holes.length()), [2, 1, 1])
  close(regions[1].area(), PI * (sq(5.5) - sq(4.5)))
  close(regions[2].area(), 60.0)
  // A curve in the lens of two overlapping rings is walked before every ring, but no part of it
  // is on the outline of the region they make: that stands after the ring alone.
  let lens : @values.Seg2 = Cubic(
    p0=v(40.36, 4.28),
    p1=v(41.88, 2.98),
    p2=v(43.4, 1.9),
    p3=v(44.93, 3.3),
  )
  let regions = walls(
    [
      ring(41.44, 32.99, 8.15),
      [lens],
      ring(32.59, 4.01, 9.96),
      ring(48.09, 1.92, 7.53),
    ],
    0.0,
    0.561,
  )
  assert_eq(regions.length(), 2)
  assert_true(regions[0].contains(v(41.44, 41.39)))
}

///|
test "only a closed chain alone is told as a closed wall" {
  let flags = (curves : Curves) => {
    @thin.thin_wall_regions(curves, 1.0, 1.0).map(r => r.closed)
  }
  let halves = (x : Double) => {
    [arc(v(x, 0.0), 20.0, 0.0, PI), arc(v(x, 0.0), 20.0, PI, PI)]
  }
  assert_eq(flags(halves(0.0)), [true])
  assert_eq(flags(rectangle()), [true])
  assert_eq(flags([arc(v(0.0, 0.0), 20.0, 0.0, PI)]), [false])
  let divided = rectangle()
  divided.push(line((20.0, 0.0), (20.0, 20.0)))
  assert_true(flags(divided).all(closed => !closed))
  assert_eq(flags([..rectangle(), ..halves(100.0)]), [true, true])
}
