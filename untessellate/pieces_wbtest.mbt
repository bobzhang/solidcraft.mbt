// Ported from untessellator-rs v0.4.0 (commit 5934bc11), supergroup_pieces_tests.rs, as it is in
// SolidCraft's crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this
// folder.
//
// `touching_pieces` against a scan of all pairs.

///|
type Steepest = Map[(Int32, Int32), Double]

///|
fn all_pairs(
  n : Int32,
  members : Array[Int32],
  steepest : Steepest,
  crease : Double,
  class_of : Array[Int32],
) -> (Array[Array[Int32]], Int32) {
  if members.length() < 2 {
    return ([], 0)
  }
  let mut pairs = 0
  let rep = FixedArray::makei(n, i => i)
  for i, a in members {
    for j in (i + 1)..<members.length() {
      let b = members[j]
      pairs += 1
      if steepest.get((a, b)) is Some(angle) &&
        angle < crease &&
        class_of[a] == class_of[b] {
        unite(rep, a, b)
      }
    }
  }
  let by_root : Map[Int32, Array[Int32]] = Map([])
  for g in members {
    let r = root(rep, g)
    let list = by_root.get(r).unwrap_or([])
    list.push(g)
    by_root[r] = list
  }
  let keys = by_root.keys().to_array()
  keys.sort()
  (keys.map(k => by_root[k]).filter(p => p.length() >= 2), pairs)
}

///|
priv struct Rng {
  mut state : UInt64
}

///|
fn Rng::below(self : Rng, m : Int32) -> Int32 {
  self.state = self.state ^ (self.state << 13)
  self.state = self.state ^ (self.state >> 7)
  self.state = self.state ^ (self.state << 17)
  (self.state % m.to_uint64()).to_int()
}

///|
/// Runs both; how many pairs the scan looked at, and how many edges the other.
fn check_pieces(
  n : Int32,
  members : Array[Int32],
  steepest : Steepest,
  crease : Double,
  class_of : Array[Int32],
) -> (Int32, Int32) raise {
  let adjacent : FixedArray[Array[(Int32, Double)]] = FixedArray::makei(n, _ => {
    []
  })
  let keys = steepest.keys().to_array()
  keys.sort()
  for key in keys {
    adjacent[key.0].push((key.1, steepest[key]))
  }
  let bufs = PieceBufs::new(n)
  let (want, pairs) = all_pairs(n, members, steepest, crease, class_of)
  let found = () => {
    touching_pieces(members, adjacent, crease, g => class_of[g], bufs)
  }
  assert_eq(found(), want)
  // Each member's list is gone through once.
  let mut probes = 0
  for a in members {
    probes += adjacent[a].length()
  }
  assert_true(bufs.class_of.all(c => c == -1))
  assert_eq(found(), want)
  (pairs, probes)
}

///|
test "random groups" {
  let rng = { state: 0x9E3779B97F4A7C15, }
  for _ in 0..<3000 {
    let n = 2 + rng.below(40)
    let members = Array::makei(n, i => i).filter(_ => rng.below(3) != 0)
    let crease = 0.5
    let steepest : Steepest = Map([])
    for _ in 0..<rng.below(4 * n) {
      let a = rng.below(n)
      let b = rng.below(n)
      if a != b {
        let angle = match rng.below(8) {
          0 => crease
          1 => @double.not_a_number
          2 => @double.infinity
          3 => @double.neg_infinity
          4 => crease - 2.220446049250313e-16
          _ => rng.below(1000).to_double() / 1000.0
        }
        steepest[if a < b { (a, b) } else { (b, a) }] = angle
      }
    }
    let class_of = Array::makei(n, _ => rng.below(3))
    check_pieces(n, members, steepest, crease, class_of) |> ignore
  }
}

///|
test "angles at the crease and without end" {
  let steepest : Steepest = Map([
    ((0, 1), 0.5),
    ((1, 2), 0.5 - 2.220446049250313e-16),
    ((2, 3), @double.not_a_number),
    ((3, 4), @double.neg_infinity),
    ((4, 5), @double.infinity),
    ((0, 5), 1.0e300),
    ((5, 6), -1.0e300),
  ])
  for
    crease in [
      0.5, @double.not_a_number, @double.infinity, @double.neg_infinity, 0.0, 1.0e300,
    ] {
    check_pieces(
      7,
      Array::makei(7, i => i),
      steepest,
      crease,
      Array::make(7, 0),
    )
    |> ignore
  }
}

///|
test "few groups" {
  let steepest : Steepest = Map([((0, 1), 0.1), ((1, 2), 0.1)])
  for members in [[], [1], [0, 2], [0, 1], [0, 1, 2]] {
    check_pieces(3, members, steepest, 0.5, [0, 0, 0]) |> ignore
  }
  check_pieces(3, [0, 1, 2], steepest, 0.5, [0, 1, 0]) |> ignore
  check_pieces(3, [0, 1, 2], steepest, 0.5, [2, 2, 2]) |> ignore
  check_pieces(5, [0, 1, 2, 3, 4], Map([]), 0.5, Array::make(5, 0)) |> ignore
  let chain : Steepest = Map([])
  for i in 0..<9 {
    chain[(i, i + 1)] = 0.1
  }
  let same = Array::make(10, 0)
  check_pieces(10, Array::makei(10, i => i), chain, 0.5, same) |> ignore
  check_pieces(10, [0, 1, 3, 4, 5, 8, 9], chain, 0.5, same) |> ignore
}

///|
test "only neighbours are looked at" {
  let m = 1500
  let rng = { state: 0xDEADBEEF12345678, }
  let steepest : Steepest = Map([])
  for a in 0..<m {
    for _ in 0..<3 {
      let b = (a + 1 + rng.below(20)) % m
      if a != b {
        let angle = rng.below(100).to_double() / 100.0
        steepest[if a < b { (a, b) } else { (b, a) }] = angle
      }
    }
  }
  let (pairs, probes) = check_pieces(
    m,
    Array::makei(m, i => i),
    steepest,
    0.5,
    Array::make(m, 0),
  )
  assert_eq(pairs, m * (m - 1) / 2)
  assert_true(probes <= steepest.length())
  assert_true(pairs >= 100 * probes)
}
