///|
fn close_to(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-10
}

///|
let xs : Array[Double] = [0.0, 0.1, 0.5, 1.0]

///|
/// Uneven data: a steep middle makes the slope beside each end large against its
/// secant.
let ys : Array[Double] = [0.0, 0.02, 0.95, 1.0]

///|
/// End factors (#24168): each end slope is the factor times the end secant, the slope
/// stays positive for every factor in `(0, 3]` (through four points the end intervals'
/// change of speed, positive for factors below 5), factor 1 is `Monotone::new` itself,
/// and a factor out of range or not a number is refused. Through two points both ends are
/// ends: the slope is positive for any two factors in range but 3 and 3, where it is `3
/// (1 − 2t)²` secants, 0 at the midpoint (`Monotone::with_end_factors`).
test "monotone end factors scale the end slopes and keep it increasing" {
  let d0 = 0.02 / 0.1
  let d2 = 0.05 / 0.5
  for a in [0.1, 0.25, 0.5, 1.0, 2.0, 3.0] {
    for b in [0.1, 1.0, 3.0] {
      let m = @nurbs.Monotone::with_end_factors(xs, ys, (a, b))
      assert_true(
        close_to(m.eval(0.0).1, a * d0) && close_to(m.eval(1.0).1, b * d2),
      )
      for i, xk in xs {
        assert_true(close_to(m.eval(xk).0, ys[i]))
      }
      for k in 0..<2001 {
        let d = m.eval(k.to_double() / 2000.0).1
        assert_true(d > 0.0, msg="factors \{a}, \{b}: slope \{d} at \{k}")
      }
    }
    // two points: both ends are ends; positive but at the corner of the square
    let two = @nurbs.Monotone::with_end_factors(
      [0.0, 1.0],
      [0.0, 1.0],
      (a, 3.0),
    )
    for k in 0..<201 {
      let t = k.to_double() / 200.0
      let d = two.eval(t).1
      if a < 3.0 || k != 100 {
        assert_true(d > 0.0, msg="\{a}: slope \{d} at \{t}")
      } else {
        assert_true(d.abs() < 1.0e-12)
      }
      if a == 3.0 {
        let want = 3.0 * (1.0 - 2.0 * t) * (1.0 - 2.0 * t)
        assert_true((d - want).abs() < 1.0e-12)
      }
    }
  }
  let plain = @nurbs.Monotone::new(xs, ys)
  assert_true(@nurbs.Monotone::with_end_factors(xs, ys, (1.0, 1.0)) == plain)
  for bad in [0.0, -1.0, 3.0 + 1.0e-9, 0.0 / 0.0, 1.0 / 0.0] {
    for factors in [(bad, 1.0), (1.0, bad)] {
      let refused = try {
        @nurbs.Monotone::with_end_factors(xs, ys, factors) |> ignore
        false
      } catch {
        _ => true
      }
      assert_true(refused)
    }
  }
}

///|
/// End factors through four points (#24168 review): the end intervals change speed, so
/// beside each inner node next to an end the value, slope and second derivative are the
/// strength-1 function's (`τ(1) = 1`, `τ'(1) = 1`, `τ''(1) = 0`), and the interval between
/// the inner nodes is the strength-1 cubic itself. Read at `ε = 1e-9` inside the end
/// interval, where `τ − s`, `τ' − 1` and `τ''` are of order `(ε/h)³`, `(ε/h)²` and `ε/h` (`h
/// = 0.1` and `0.5`): the second derivatives agree within 1e-5 per unit², where scaling the
/// end slope alone moves the one beside `x₁` by `2 (σ − 1) m₀ / h₀`, 8 at `σ = 3`.
test "monotone end factors keep the inner nodes as smooth as strength one" {
  let one = @nurbs.Monotone::new(xs, ys)
  let eps = 1.0e-9
  for a in [0.1, 0.5, 2.0, 3.0] {
    for b in [0.1, 1.0, 3.0] {
      let m = @nurbs.Monotone::with_end_factors(xs, ys, (a, b))
      for t in [0.1 - eps, 0.5 + eps] {
        let f = m.eval(t)
        let g = one.eval(t)
        assert_true(
          (f.0 - g.0).abs() < 1.0e-12 &&
          (f.1 - g.1).abs() < 1.0e-9 &&
          (f.2 - g.2).abs() < 1.0e-5,
          msg="factors \{a}, \{b} at \{t}",
        )
      }
      for k in 0..<101 {
        let t = 0.1 + 0.4 * k.to_double() / 100.0
        assert_eq(m.eval(t), one.eval(t))
      }
    }
  }
}
