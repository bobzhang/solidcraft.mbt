// Ported from crates/engine/tests/unit/cmd/tolerance_stack_tests.rs.

///|
fn sized(
  name : String,
  nominal : Double,
  tolerance : Double,
  sign : Double,
) -> @inspect.StackedSize {
  {
    ..@inspect.StackedSize::plain(name, nominal),
    plus: tolerance,
    minus: -tolerance,
    sign,
  }
}

///|
/// The two agree to 1e-12.
fn exact(a : Double, b : Double) -> Unit raise {
  close(a, b, by=1.0e-12)
}

///|
test "a coated pin in a coated bore" {
  let coat = Some(
    @inspect.Coat::{
      thickness: 0.0125,
      tolerance: 0.0025,
      surfaces: 2,
      adds: false,
    },
  )
  let bore = {
    ..@inspect.StackedSize::plain("Bore", 10.05),
    plus: 0.03,
    coat,
  }
  let pin = {
    ..@inspect.StackedSize::plain("Pin", 10.0),
    minus: -0.024,
    sign: -1.0,
    coat,
  }
  let draw = () => {
    @inspect.tolerance_stack([bore, pin], trials=50000, seed=12345UL)
  }
  let r = draw()
  let again = draw().drawn
  assert_eq((again.mean, again.deviation, again.parts, again.bound), (
    r.drawn.mean,
    r.drawn.deviation,
    r.drawn.parts,
    r.drawn.bound,
  ))
  exact(r.bare, 0.05)
  exact(r.coats, -0.05)
  exact(r.nominal, 0.0)
  exact(r.mean, 0.027)
  exact(r.worst().0, 0.027 - 0.037)
  exact(r.worst().1, 0.027 + 0.037)
  let coated = 0.005 / 3.0 * (0.005 / 3.0)
  let of_bore = 0.005 * 0.005 + coated
  let of_pin = 0.004 * 0.004 + coated
  let deviation = (of_bore + of_pin).sqrt()
  exact(r.deviation, deviation)
  exact(r.limits().0, 0.027 - 3.0 * deviation)
  exact(r.limits().1, 0.027 + 3.0 * deviation)
  exact(r.shares[0].share + r.shares[1].share, 1.0)
  exact(r.shares[0].share, of_bore / (of_bore + of_pin))
  close(r.drawn.mean, 0.027, by=0.0005)
  close(r.drawn.deviation, deviation, by=0.0005)
}

///|
test "how probable it is that a tab binds" {
  // One standard deviation from 0.
  let r = @inspect.tolerance_stack(
    [sized("Slot", 20.05, 0.09, 1.0), sized("Tab", 20.0, 0.12, -1.0)],
    trials=100000,
    seed=99UL,
  )
  close(r.binding, 0.15865525393145707)
  close(r.drawn.bound.to_double() / 100000.0, 0.15865525393145707, by=0.005)
}

///|
test "even and triangular spreads" {
  let r = @inspect.tolerance_stack(
    [
      { ..sized("Housing", 25.2, 0.06, 1.0), spread: Uniform, },
      { ..sized("Bearing", 25.0, 0.06, -1.0), spread: Triangular, },
    ],
    least_gap=0.05,
    trials=40000,
    seed=11UL,
  )
  exact(r.nominal, 0.2)
  let (even, peaked) = (0.06 / 3.0.sqrt(), 0.06 / 6.0.sqrt())
  exact(r.shares[0].deviation, even)
  exact(r.shares[1].deviation, peaked)
  let both = (even * even + peaked * peaked).sqrt()
  exact(r.deviation, both)
  close(r.drawn.deviation, both, by=0.002)
}

///|
test "a coat that adds to a shim" {
  let shim = {
    ..@inspect.StackedSize::plain("Shim", 1.0),
    coat: Some({ thickness: 0.05, tolerance: 0.0, surfaces: 2, adds: true }),
  }
  let r = @inspect.tolerance_stack([shim], trials=100)
  exact(r.coats, 0.1)
  exact(r.nominal, 1.1)
  assert_eq(r.binding, 0.0)
}

///|
test "sizes without tolerances give plain noughts" {
  for
    sizes in [
      [sized("Slot", 2.0, 0.0, 1.0), sized("Pin", 0.0, 0.0, -1.0)],
      [sized("Slot", 2.0, 0.0, 1.0), sized("Pin", 2.0, 0.0, -1.0)],
    ] {
    let r = @inspect.tolerance_stack(sizes, trials=10)
    for
      x in [
        r.coats,
        r.nominal,
        r.mean,
        r.half,
        r.deviation,
        r.binding,
        ..r.shares.map(s => s.mean),
        ..r.shares.map(s => s.coat),
        ..r.shares.map(s => s.half),
      ] {
      assert_true(x != 0.0 || 1.0 / x > 0.0)
    }
  }
}

///|
test "stacks that are refused" {
  let one = @inspect.StackedSize::plain("A", 1.0)
  let coat = @inspect.Coat::{
    thickness: 0.01,
    tolerance: 0.0,
    surfaces: 1,
    adds: false,
  }
  let refused = (
    sizes : Array[@inspect.StackedSize],
    sigmas : Double,
    trials : Int32,
  ) => {
    try @inspect.tolerance_stack(sizes, sigmas~, trials~) |> ignore catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  assert_eq(refused([one], 3.0, 1), false)
  assert_true(refused([], 3.0, 1))
  assert_true(refused(Array::make(257, one), 3.0, 1))
  assert_true(refused([one], 0.0, 1))
  assert_true(refused([one], -3.0, 1))
  assert_true(refused([one], 3.0, 0))
  assert_true(refused([one], 3.0, 500001))
  for
    size in [
      { ..one, name: "   ", },
      { ..one, nominal: 0.0 / 0.0, },
      sized("A", 1.0, -0.1, 1.0),
      { ..one, plus: -0.05, minus: 0.05, },
      { ..one, sign: 0.0, },
      { ..one, coat: Some({ ..coat, thickness: -0.01, }), },
      { ..one, coat: Some({ ..coat, tolerance: 0.02, }), },
      { ..one, coat: Some({ ..coat, surfaces: 17, }), },
      { ..one, sigmas: 0.0, },
      { ..one, sigmas: 13.0, },
    ] {
    assert_true(refused([size], 3.0, 1))
  }
}
