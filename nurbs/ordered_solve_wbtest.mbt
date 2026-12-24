///|
/// A symmetric positive definite band of `n` rows and half-bandwidth `bw`: entries from a
/// fixed sequence, about a third of them zero (so the factor meets zero multipliers), the
/// diagonal large enough to keep it definite.
fn definite_band(
  n : Int32,
  bw : Int32,
  seed : UInt64,
) -> Band raise LinearSolveFailure {
  let rng = Lcg::{ state: seed, }
  let m = Band::new(n, bw)
  for r in 0..<n {
    m.add(r, r, 2.0 * bw.to_double() + 1.0 + rng.unit())
    for s in (r + 1)..<(r + bw + 1).min(n) {
      let v = rng.unit()
      if v > 0.33 {
        m.add(r, s, v - 0.66)
      }
    }
  }
  m
}

///|
fn same_bits(a : Array[Double], b : Array[Double]) -> Bool {
  a.length() == b.length() &&
  a
  .mapi((i, x) => x.reinterpret_as_int64() == b[i].reinterpret_as_int64())
  .all(x => x)
}

///|
/// (`a_band_factored_over_threads_is_the_one_factored_alone_bit_for_bit`: the blocks are
/// taken one after another here.)
test "a band factored by blocks is the one factored alone bit for bit" {
  for
    size in [(203, 37), (64, 8), (9, 3), (50, 60), (1, 0), (300, 7), (129, 16)] {
    let (n, bw) = size
    let alone = definite_band(n, bw, 7UL)
    let blocks = definite_band(n, bw, 7UL)
    assert_true(same_bits(alone.a, blocks.a))
    alone.factor_alone()
    blocks.factor_blocks()
    assert_true(
      same_bits(alone.a, blocks.a),
      msg="\{n} rows, half-bandwidth \{bw}",
    )
  }
}

///|
/// (`a_band_big_enough_to_share_solves_as_the_one_factored_alone`)
test "a band big enough to take by blocks solves as the one factored alone" {
  // (2100 rows, half-bandwidth 253: just over the work at which factor_rows does)
  let n = 2100
  let bw = 253
  assert_true(n.to_int64() * (bw * bw).to_int64() >= SHARED_WORK)
  let rhs = Array::makei(n, i => (i * 37 % 101).to_double() - 50.0)
  let alone = definite_band(n, bw, 11UL)
  let rows = alone.factor_rows()
  alone.factor_alone()
  assert_true(same_bits(rows.a, alone.a))
  assert_true(same_bits(rows.substitute(rhs), alone.substitute(rhs)))
}

///|
/// The failure `f` raises.
fn[T] failure(f : () -> T raise LinearSolveFailure) -> LinearSolveFailure? {
  try {
    f() |> ignore
    None
  } catch {
    e => Some(e)
  }
}

///|
test "a band that is not definite is refused by blocks as alone" {
  for bad in [0, 5, 100, 202] {
    let m = definite_band(203, 37, 3UL)
    // (a diagonal entry made negative: that row's pivot is not positive)
    m.add(bad, bad, -1.0e6)
    let again = definite_band(203, 37, 3UL)
    again.add(bad, bad, -1.0e6)
    assert_true(failure(() => m.factor_alone()) is Some(FitSingular))
    assert_true(
      failure(() => again.factor_blocks()) is Some(FitSingular),
      msg="row \{bad}",
    )
  }
}

///|
/// Not the original's (it has no test of `Normal` here): one definite matrix solved as a
/// band, dense and by the blocks of three patches gives one solution, which meets the
/// equations, and solving leaves the matrix to be solved again.
test "the three ways to hold a matrix solve it alike" {
  let n = 60
  let rng = Lcg::{ state: 21UL, }
  // Patches 0, 1 and 2 hold 18 coordinates each, the last 6 are shared; a patch's are
  // coupled along a band of 4 and to the shared ones, and one of patch 0's to one of patch
  // 1's (so both are shared too).
  let owner = Array::makei(n, x => if x < 54 { Some(x / 18) } else { None })
  let full = Array::make(n * n, 0.0)
  for r in 0..<n {
    full[r * n + r] = 40.0 + rng.unit()
    for s in (r + 1)..<n {
      let together = if s >= 54 {
        (r + s) % 3 == 0
      } else {
        r / 18 == s / 18 && s - r <= 4
      }
      if together || (r == 17 && s == 18) {
        let v = rng.unit() - 0.5
        full[r * n + s] = v
        full[s * n + r] = v
      }
    }
  }
  let b = Array::makei(n, _ => rng.unit() * 10.0 - 5.0)
  let band = Band::new(n, n - 1)
  let dense = Normal::new(n, n)
  let blocks = Normal::blocks(owner)
  for r in 0..<n {
    for s in 0..<n {
      let v = full[r * n + s]
      band.add(r, s, v)
      dense.add(r, s, v)
      blocks.add(r, s, v)
    }
  }
  for x in [band.solve(b), dense.solve(b), blocks.solve(b)] {
    for r in 0..<n {
      let mut sum = 0.0
      for s in 0..<n {
        sum += full[r * n + s] * x[s]
      }
      assert_true((sum - b[r]).abs() < 1.0e-12, msg="row \{r}")
    }
  }
  assert_true(same_bits(band.solve(b), band.solve(b)))
  assert_true(same_bits(dense.solve(b), dense.solve(b)))
  assert_true(same_bits(blocks.solve(b), blocks.solve(b)))
}

///|
/// Not the original's: dimensions out of bounds and right-hand sides of another length are
/// refused, in a spline's words too.
test "malformed solves are refused" {
  for n in [-1, -0x7fff_ffff - 1] {
    assert_true(failure(() => Band::new(n, 1)) is Some(InvalidShape))
    assert_true(failure(() => Band::new(1, n)) is Some(InvalidShape))
    assert_true(failure(() => Normal::new(n, 1)) is Some(InvalidShape))
    assert_true(failure(() => Normal::blocks([Some(n)])) is Some(InvalidShape))
  }
  assert_true(
    failure(() => Normal::new(MAX_COORDINATES + 1, 1)) is Some(TooLarge),
  )
  assert_true(
    failure(() => Band::new(2, 1).substitute([1.0])) is Some(InvalidShape),
  )
  assert_true(
    failure(() => Normal::new(2, 2).solve([1.0])) is Some(InvalidShape),
  )
  assert_true(
    failure(() => Normal::new(2, 2).solve([1.0, 1.0])) is Some(PatchSingular),
  )
  let m = Normal::blocks([None, Some(0)])
  m.add(0, 2, 1.0)
  assert_true(failure(() => m.solve([1.0, 1.0])) is Some(InvalidShape))
  let shared = MAX_SHARED_UNKNOWNS + 1
  guard! failure(() => {
      Normal::blocks(Array::make(shared, None)).solve(Array::make(shared, 0.0))
    })
    is Some(e)
  assert_eq(
    SplineError::from_linear_solve(e).to_string(),
    "spline too large: 4001 unknowns shared by the patches about the centre (at most 4000)",
  )
  assert_eq(
    SplineError::from_linear_solve(FitSingular).to_string(),
    "invalid spline: the fit's equations are singular",
  )
}
