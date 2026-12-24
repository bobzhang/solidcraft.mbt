// `graph` against the scan of every pair it replaced: `graph_matches_the_every_pair_scan_bit_for_bit` and
// `graph_looks_at_far_fewer_pairs` of crates/doc/src/frame_layout_tests.rs, with the members of
// crates/doc/src/frame_corners_tests.rs. The original counts pairs with a probe; here the lists of pairs are
// counted.

///|
/// A small deterministic generator (splitmix64).
priv struct Rng {
  mut state : UInt64
}

///|
fn Rng::next(self : Rng) -> UInt64 {
  self.state += 0x9E3779B97F4A7C15UL
  let mut z = self.state
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
fn Rng::below(self : Rng, n : Int32) -> Int32 {
  (self.next() % n.to_int64().reinterpret_as_uint64()).to_int()
}

///|
fn bars(ends : Array[(@values.Vec3, @values.Vec3)]) -> Array[Member] {
  ends.mapi((k, e) => ({ id: "m\{k}", a: e.0, b: e.1, } : Member))
}

///|
fn truss(n : Int32, seed : UInt64) -> Array[Member] {
  let rng : Rng = { state: seed, }
  let at = (x : Int32, y : Int32) => {
    v3(x.to_double() * 50.0, y.to_double() * 50.0, 0.0)
  }
  let half = n.to_double().sqrt().to_int() * 2
  let side = if half > 8 { half } else { 8 }
  let out = []
  for _ in 0..<n {
    let x = rng.below(side)
    let y = rng.below(side)
    let dx = rng.below(7) - 3
    let dy = rng.below(7) - 3
    let up = (v : Int32) => if v > 0 { v } else { 0 }
    out.push((at(x, y), at(up(x + dx), up(y + dy))))
  }
  bars(out)
}

///|
fn grid3d(n : Int32, seed : UInt64) -> Array[Member] {
  let rng : Rng = { state: seed, }
  let mut k = 1
  while 3 * k * k * (k - 1) < n {
    k += 1
  }
  let p = (x : Int32, y : Int32, z : Int32) => {
    v3(x.to_double() * 100.0, y.to_double() * 100.0, z.to_double() * 100.0)
  }
  let out = []
  for x in 0..<k {
    for y in 0..<k {
      for z in 0..<k {
        if x + 1 < k {
          out.push((p(x, y, z), p(x + 1, y, z)))
        }
        if y + 1 < k {
          out.push((p(x, y, z), p(x, y + 1, z)))
        }
        if z + 1 < k {
          out.push((p(x, y, z), p(x, y, z + 1)))
        }
      }
    }
  }
  for i = out.length() - 1; i > 0; i = i - 1 {
    out.swap(i, rng.below(i + 1))
  }
  out.truncate(n)
  let middles = out.map(b => (b.0 + b.1).scale(0.5))
  for i in 0..<out.length() {
    if rng.below(10) == 0 {
      out[i] = (out[i].0, middles[rng.below(middles.length())])
    }
    if rng.below(10) == 0 {
      out[i] = (out[i].1, out[i].0)
    }
  }
  bars(out)
}

///|
/// Bars on one line: touching, overlapping, repeated, reversed.
fn collinear() -> Array[Member] {
  let x = (a : Double, b : Double) => (v3(a, 0.0, 0.0), v3(b, 0.0, 0.0))
  bars([
    x(0.0, 100.0),
    x(100.0, 200.0),
    x(50.0, 150.0),
    x(0.0, 100.0),
    x(200.0, 100.0),
    x(100.0, 100.0),
    x(300.0, 400.0),
  ])
}

///|
/// Ends and middles at, just inside and just outside `CORNER_TOL` of each other.
fn at_tolerance() -> Array[Member] {
  let t = CORNER_TOL
  let out = [(v3(0.0, 0.0, 0.0), v3(100.0, 0.0, 0.0))]
  for
    k, o in [
      0.0,
      t,
      t * (1.0 - 1.0e-12),
      t * (1.0 + 1.0e-12),
      t * 0.5,
      t * 2.0,
      -t,
      -t * (1.0 + 1.0e-12),
    ] {
    let n = k.to_double()
    let x = 10.0 + 10.0 * n
    out.push((v3(x, o, 0.0), v3(x, 40.0, 0.0)))
    out.push((v3(100.0 + o, 0.0, 0.0), v3(100.0 + o, -50.0 - n, 0.0)))
    out.push((v3(o, 0.0, 5.0 * n), v3(-40.0, 3.0, 5.0 * n)))
  }
  bars(out)
}

///|
/// Coordinates the index does not place: huge, not finite, negative zero, on the edge of the limit.
fn extreme() -> Array[Member] {
  let inf = @double.infinity
  let big = [
    1.0e6,
    1.0e6 + 1.0,
    -1.0e6,
    1.0e7,
    1.0e12,
    1.0e300,
    @double.max_value,
    @double.not_a_number,
    inf,
    -inf,
    -0.0,
    0.0,
    1.0e-300,
  ]
  let out = [
    (v3(0.0, 0.0, 0.0), v3(100.0, 0.0, 0.0)),
    (v3(50.0, 0.0, 0.0), v3(50.0, 80.0, 0.0)),
  ]
  for k, c in big {
    let d = big[(k * 5 + 3) % big.length()]
    out.push((v3(c, 0.0, 0.0), v3(100.0, d, 0.0)))
    out.push((v3(50.0, c, 0.0), v3(c, c, d)))
    out.push((v3(c, c, c), v3(c, c, c)))
    out.push((v3(c, 0.0, 0.0), v3(c + 100.0, 0.0, 0.0)))
    out.push((v3(c, 0.0, 0.0), v3(c, 50.0, 0.0)))
  }
  bars(out)
}

///|
fn every_pair(
  ends : Array[(Int32, @values.Vec3, @values.Vec3)],
) -> Array[(Int32, Int32)] {
  let out = []
  for i in 0..<ends.length() {
    for j in (i + 1)..<ends.length() {
      out.push((i, j))
    }
  }
  out
}

///|
fn points_of(p : @values.Vec3) -> (UInt64, UInt64, UInt64) {
  (
    p.x.reinterpret_as_uint64(),
    p.y.reinterpret_as_uint64(),
    p.z.reinterpret_as_uint64(),
  )
}

///|
fn same_graph(
  name : String,
  members : Array[Member],
  ms : Array[Int32],
) -> Unit raise {
  let p1 = Points::none()
  let p2 = Points::none()
  let a = graph_of(members, ms, p1, every_pair)
  let b = graph(members, ms, p2)
  assert_eq(b.length(), a.length(), msg=name)
  for i, l in a {
    let k = b[i]
    assert_eq(k.who, l.who, msg=name)
    assert_eq(k.nodes, l.nodes, msg=name)
    assert_true(points_of(k.dir) == points_of(l.dir), msg=name)
    assert_true(
      k.length.reinterpret_as_uint64() == l.length.reinterpret_as_uint64(),
      msg=name,
    )
  }
  assert_true(p1.at.map(points_of) == p2.at.map(points_of), msg=name)
}

///|
test "graph_matches_the_every_pair_scan_bit_for_bit" {
  let moved = (s : Array[Member], by : @values.Vec3) => {
    s.map(m => ({ ..m, a: m.a + by, b: m.b + by, } : Member))
  }
  let cases = [
    ("collinear", collinear()),
    ("tolerance", at_tolerance()),
    ("extreme", extreme()),
    ("empty", []),
    ("one", truss(1, 1UL)),
    ("duplicates", [..truss(40, 5UL), ..truss(40, 5UL)]),
    ("near_limit", moved(truss(60, 6UL), v3(999_950.0, -999_950.0, 999_990.0))),
    ("past_limit", moved(truss(60, 7UL), v3(1.0e6, 1.0e6, 1.0e6))),
    ("negative", moved(grid3d(80, 8UL), v3(-1.0e5, -1.0e5, -1.0e5))),
  ]
  for seed in 1UL..<7UL {
    let n = 30 + 20 * seed.to_int()
    cases.push(("truss_\{seed}", truss(n, seed)))
    cases.push(("grid3d_\{seed}", grid3d(n, seed)))
  }
  cases.push(("truss_max", truss(MAX_MEMBERS, 11UL)))
  cases.push(("grid3d_max", grid3d(MAX_MEMBERS, 12UL)))
  for c in cases {
    let (name, members) = c
    let n = members.length()
    same_graph(name, members, Array::makei(n, i => i))
    // A subset of the members, out of order, as a plane's group is.
    same_graph(name, members, Array::makei((n + 1) / 2, i => n - 1 - 2 * i))
  }
}

///|
test "graph_looks_at_far_fewer_pairs" {
  for members in [truss(MAX_MEMBERS, 41UL), grid3d(MAX_MEMBERS, 42UL)] {
    let ends = members.mapi((i, m) => (i, m.a, m.b))
    let all = ends.length() * (ends.length() - 1) / 2
    assert_true(all > 20 * candidate_pairs(ends).length())
  }
}
