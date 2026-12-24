// Tests of `crates/sketch/src/profiles3d_tests.rs`. Those that draw splines are not here: the
// 3D curves are given by their points, as a saved sketch holds them.

///|
fn wire_of(id : String, pts : Array[(Double, Double, Double)]) -> String {
  let pts = pts.map(p => "[\{p.0},\{p.1},\{p.2}]").join(",")
  "{\"id\":\"\{id}\",\"space\":\"component\",\"pts\":[\{pts}]}"
}

///|
/// A sketch of these closed points, with 3D curves.
fn drawn_3d(
  square : Array[(Double, Double)],
  lines : Array[(Int32, Int32)],
  wires : Array[String],
) -> @sketch.Sketch raise {
  let points = square.mapi((i, p) => {
    "{\"id\":\"p\{i}\",\"pos\":[\{p.0},\{p.1}]}"
  })
  let curves = lines.mapi((i, l) => {
    "{\"a\":\{l.0},\"b\":\{l.1},\"id\":\"l\{i + 1}\",\"type\":\"line\"}"
  })
  @sketch.Sketch::from_json(
    @json.parse(
      "{\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[],\"view\":{\"three_d\":true},\"wires\":[\{wires.join(",")}]}",
    ),
  )
}

///|
let base : Array[(Double, Double)] = [
  (-10.0, -10.0),
  (10.0, -10.0),
  (10.0, 10.0),
  (-10.0, 10.0),
]

///|
let round_base : Array[(Int32, Int32)] = [(0, 1), (1, 2), (2, 3), (3, 0)]

///|
fn space_areas(sk : @sketch.Sketch) -> Array[Double] {
  space_profiles(sk, @values.plane_xy).map(p => {
    @profile.Region2Geom::area(p.region)
  })
}

///|
fn near_all(
  got : Array[Double],
  want : Array[Double],
  within : Double,
) -> Unit raise {
  assert_eq(got.length(), want.length())
  for i, g in got {
    assert_true((g - want[i]).abs() < within)
  }
}

///|
/// Base 20, the apex 15 above the centre.
const TRI_AREA : Double = 180.27756377319946

///|
test "pyramid sides are four planar profiles in their own planes" {
  let legs = base.mapi((k, c) => {
    wire_of("w\{k}", [(c.0, c.1, 0.0), (0.0, 0.0, 15.0)])
  })
  let sk = drawn_3d(base, round_base, legs)
  near_all(space_areas(sk), Array::make(4, TRI_AREA), 1.0e-6)
  for p in space_profiles(sk, @values.plane_xy) {
    assert_eq(p.region.outer.segs.length(), 3)
    assert_true(p.region.holes.is_empty())
    assert_true(p.plane.height(@values.vec3(0.0, 0.0, 15.0)).abs() < 1.0e-6)
  }
  // Two legs: one triangle.
  near_all(
    space_areas(drawn_3d(base, round_base, legs[:2].to_owned())),
    [TRI_AREA],
    1.0e-6,
  )
  // A bent leg takes away the two sides that use it.
  let bent = legs.copy()
  bent[2] = wire_of("w2b", [
    (10.0, 10.0, 0.0),
    (10.0, 8.0, 7.0),
    (0.0, 0.0, 15.0),
  ])
  near_all(
    space_areas(drawn_3d(base, round_base, bent)),
    [TRI_AREA, TRI_AREA],
    1.0e-6,
  )
}

///|
fn ring_of(
  id : String,
  corners : Array[(Double, Double, Double)],
) -> Array[String] {
  corners.mapi((k, c) => {
    wire_of("\{id}\{k}", [c, corners[(k + 1) % corners.length()]])
  })
}

///|
test "a skew quadrilateral is not a profile but a planar one is" {
  let four = (lift : Double) => {
    ring_of("w", [
      (0.0, 0.0, 0.0),
      (10.0, 0.0, 0.0),
      (10.0, 10.0, 0.0),
      (0.0, 10.0, lift),
    ])
  }
  near_all(space_areas(drawn_3d([], [], four(1.0))), [], 1.0e-6)
  near_all(space_areas(drawn_3d([], [], four(0.0))), [100.0], 1.0e-6)
}

///|
test "a tilted loop with a hole nests" {
  let ring = (id : String, half : Double) => {
    ring_of(id, [
      (-half, -half, -half),
      (half, -half, half),
      (half, half, half),
      (-half, half, -half),
    ])
  }
  let sk = drawn_3d([], [], [..ring("o", 10.0), ..ring("i", 4.0)])
  let root = 2.0.sqrt()
  near_all(space_areas(sk), [336.0 * root, 64.0 * root], 1.0e-6)
  let found = space_profiles(sk, @values.plane_xy)
  assert_eq(found.map(p => p.region.holes.length()), [1, 0])
}

///|
test "a closed wire whose quarter points line up is a profile" {
  let pts = [
    (0.0, 0.0),
    (5.0, -3.0),
    (10.0, 0.0),
    (15.0, -3.0),
    (20.0, 0.0),
    (25.0, -3.0),
    (30.0, 0.0),
    (15.0, 20.0),
    (0.0, 0.0),
  ].map(p => (p.0, 0.0, p.1))
  near_all(space_areas(drawn_3d([], [], [wire_of("w", pts)])), [345.0], 1.0e-6)
}

///|
test "every tooth of a zigzag wire is a profile" {
  let lean = [5.0, -5.0, 8.0, -8.0]
  let square = Array::makei(5, k => (10.0 * k.to_double(), 0.0))
  let pts = []
  for k in 0..<5 {
    let x = 10.0 * k.to_double()
    pts.push((x, 0.0, 0.0))
    if lean.get(k) is Some(y) {
      pts.push((x + 5.0, y, 10.0))
    }
  }
  let sk = drawn_3d(square, [(0, 1), (1, 2), (2, 3), (3, 4)], [
    wire_of("w", pts),
  ])
  let got = space_areas(sk)
  got.sort()
  let want = lean.map(y => 5.0 * (y * y + 100.0).sqrt())
  want.sort()
  near_all(got, want, 1.0e-6)
}

///|
test "a planar loop of over two thousand segments is a profile" {
  let steps = 11 * 8 * 24
  let at = (k : Int32) => {
    let t = 2.0 * (TAU / 2.0) * (k % steps).to_double() / steps.to_double()
    (50.0 * @det.cos(t), 0.0, 50.0 * @det.sin(t))
  }
  let wires = Array::makei(11, c => {
    wire_of("w\{c}", Array::makei(8 * 24 + 1, s => at(c * 8 * 24 + s)))
  })
  let area = TAU / 2.0 * 2500.0
  near_all(space_areas(drawn_3d([], [], wires)), [area], 0.01 * area)
}

///|
test "a loop is found beside many other wires" {
  let tri = wire_of("tri", [
    (0.0, 0.0, 0.0),
    (1.0, 0.0, 0.0),
    (0.0, 1.0, 0.0),
    (0.0, 0.0, 0.0),
  ])
  let apart = Array::makei(100, i => {
    let x = 10.0 + 3.0 * i.to_double()
    wire_of("s\{i}", [(x, 0.0, 100.0), (x + 1.0, 0.0, 100.0)])
  })
  near_all(space_areas(drawn_3d([], [], [tri, ..apart])), [0.5], 1.0e-9)
  let joined = Array::makei(100, i => {
    wire_of("s\{i}", [(0.0, 0.0, 0.0), (10.0 + 3.0 * i.to_double(), 0.0, 100.0)])
  })
  near_all(space_areas(drawn_3d([], [], [tri, ..joined])), [0.5], 1.0e-9)
  let helix = Array::makei(40, i => {
    let t = i.to_double() * 0.3
    (10.0 * @det.cos(t), 10.0 * @det.sin(t), 2.0 * t)
  })
  let a = (50.0, 0.0, 30.0)
  let far = wire_of("tri", [a, (60.0, 0.0, 30.0), (55.0, 8.0, 30.0), a])
  assert_true(
    space_areas(drawn_3d([], [], [wire_of("helix", helix), far])).any(area => {
      (area - 40.0).abs() < 1.0e-6
    }),
  )
}

///|
test "nothing without 3D wires" {
  assert_true(space_areas(drawn_3d(base, round_base, [])).is_empty())
}

///|
/// A half circle about the z axis as a saved sketch holds it: the arc and samples of it.
fn half_circle(id : String, radius : Double, from : Double) -> String {
  let at = (t : Double) => (radius * @det.cos(t), radius * @det.sin(t), 0.0)
  let pts = Array::makei(25, i => at(from + TAU / 2.0 * i.to_double() / 24.0))
  let (a, b) = (at(from), at(from + TAU / 2.0))
  let wire = wire_of(id, pts)
  let arc = "\"arc\":{\"center\":[0,0,0],\"normal\":[0,0,1],\"radius\":\{radius},\"start\":[\{a.0},\{a.1},0],\"end\":[\{b.0},\{b.1},0]}}"
  "\{wire[:wire.length() - 1]},\{arc}"
}

///|
test "loops of exact arcs are listed in drawing order" {
  let square = ring_of("q", [
    (-20.0, -20.0, 0.0),
    (20.0, -20.0, 0.0),
    (20.0, 20.0, 0.0),
    (-20.0, 20.0, 0.0),
  ])
  let circle = [half_circle("c1", 5.0, 0.0), half_circle("c2", 5.0, TAU / 2.0)]
  let disc = 25.0 * (TAU / 2.0)
  near_all(
    space_areas(drawn_3d([], [], [..square, ..circle])),
    [1600.0 - disc, disc],
    1.0e-6,
  )
  near_all(
    space_areas(drawn_3d([], [], [..circle, ..square])),
    [disc, 1600.0 - disc],
    1.0e-6,
  )
}
