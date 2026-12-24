///|
/// A small deterministic generator (no dependency): xorshift64*.
fn xorshift(seed : UInt64) -> () -> Double {
  let mut s = seed
  () => {
    s = s ^ (s >> 12)
    s = s ^ (s << 25)
    s = s ^ (s >> 27)
    ((s * 0x2545_f491_4f6c_dd1dUL) >> 11).to_double() / (1UL << 53).to_double()
  }
}

///|
/// NURBS Book A2.3 (`basis_derivatives_array`) against each function from its own
/// local knots (`local_basis_array`, Cox–de Boor and eq. 2.9): the same
/// polynomials by two recurrences, so they agree to rounding. Each step of either
/// recurrence is a convex combination or a difference quotient over one run of
/// knots, adding a few units in the last place relative to the size of that
/// order's derivatives; over p degrees and k derivative steps that is a few times
/// p·ε of the largest k-th derivative there. The bound below is 1e-12 of it
/// (p <= 16: p·ε ≈ 3.6e-15, so 250 times that) and the test asserts the values
/// sum to 1 and each derivative row to 0 as closely. 1000 random clamped knot
/// vectors with repeated knots, degrees 1 to 16, orders 0 to 4, interior points,
/// knots and both ends.
test "a span's derivatives agree with each function's own" {
  let next = xorshift(0x9e37_79b9_7f4a_7c15UL)
  for case in 0..<1000 {
    let p = 1 + case % @nurbs.MAX_SPLINE_DEGREE
    let inner = (next() * 6.0).to_int()
    let k : Array[Double] = Array::make(p + 1, 0.0)
    let mut x = 0.0
    for _ in 0..<inner {
      if next() < 0.7 || k.length() == p + 1 {
        x += 0.05 + next() * 3.0
      }
      k.push(x)
    }
    x += 0.05 + next() * 3.0
    k.append(Array::make(p + 1, x))
    let n = k.length() - p - 1
    // Interior knots may repeat up to p times here (a run of p + 1 cuts the
    // spline).
    let ts = [0.0, x, next() * x]
    ts.append(k)
    for t in ts {
      for order in 0..<5 {
        guard @nurbs.basis_derivatives_array(k, p, n, t, order, 5)
          is Some((first, ders)) else {
          continue
        }
        let side : @nurbs.Side = if t >= k[n] { Left } else { Right }
        let each = Array::makei(p + 1, j => {
          @nurbs.local_basis_array(
            k[first + j:first + j + p + 2],
            t,
            side,
            order,
          )
        })
        for kk in 0..<(order + 1) {
          let old = each.map(d => d[kk])
          let size = old.fold(init=1.0, (m, v) => {
            if v.abs() > m {
              v.abs()
            } else {
              m
            }
          })
          let mut sum = 0.0
          for j, o in old {
            let e = (ders[kk][j] - o).abs() / size
            assert_true(
              e <= 1.0e-12,
              msg="p \{p} order \{order} k \{kk} t \{t} j \{j}: \{ders[kk][j]} vs \{o}",
            )
            sum += ders[kk][j]
          }
          let want = if kk == 0 { 1.0 } else { 0.0 }
          assert_true(
            (sum - want).abs() / size <= 1.0e-12,
            msg="p \{p} k \{kk} t \{t}: sum \{sum}",
          )
        }
      }
    }
  }
}

///|
/// Outside the domain each function still comes from its own knots: an unclamped
/// spline's partial basis there is kept, bit for bit.
test "outside the domain each function keeps its own knots" {
  let k = [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
  let (p, n) = (2, 4)
  for t in [0.5, 1.5, 5.5] {
    guard! @nurbs.basis_derivatives_array(k, p, n, t, 2, 3)
      is Some((first, ders))
    let side : @nurbs.Side = if t >= k[n] { Left } else { Right }
    for j in 0..<(p + 1) {
      let old = @nurbs.local_basis_array(
        k[first + j:first + j + p + 2],
        t,
        side,
        2,
      )
      for kk in 0..<3 {
        assert_eq(
          ders[kk][j].reinterpret_as_uint64(),
          old[kk].reinterpret_as_uint64(),
        )
      }
    }
  }
}

///|
/// Not the original's: the table form and the list form read alike, whichever
/// table the order takes, and numbers no index can be are refused or zero.
test "the basis takes any integers" {
  let k = [0.0, 0.0, 0.0, 0.4, 1.0, 1.0, 1.0]
  for order in [0, 2, 4, 5, 20] {
    guard! @nurbs.basis_derivatives(k, 2, 4, 0.3, order) is Some((first, list))
    guard! @nurbs.basis_derivatives_array(k, 2, 4, 0.3, 2, 3)
      is Some((want, ders))
    assert_eq(first, want)
    assert_eq(list.length(), 3)
    for j, of in list {
      assert_eq(of.length(), order + 1)
      for d, v in of {
        assert_eq(v, if d < 3 { ders[d][j] } else { 0.0 })
      }
    }
  }
  let top = 0x7fff_ffff
  for bad in [-1, -top - 1, top] {
    assert_true(@nurbs.basis_derivatives(k, bad, 4, 0.3, 1) is None)
    assert_true(@nurbs.basis_derivatives(k, 2, bad, 0.3, 1) is None)
    assert_true(@nurbs.find_span(k, bad, 4, 0.3) is None)
    assert_true(@nurbs.find_span(k, 2, bad, 0.3) is None)
    assert_true(@nurbs.basis_ders(k, bad, 2, 0.3) is None)
    assert_true(@nurbs.basis_ders(k, 3, bad, 0.3) is None)
    assert_eq(@nurbs.binomial(3, bad), 0.0)
  }
  assert_true(@nurbs.basis_derivatives(k, 2, 4, 0.3, -1) is None)
  assert_eq(@nurbs.span_of(k, -3, 4, 0.3), -3)
  assert_eq(@nurbs.span_of([], 0, 4, 0.3), 0)
  assert_eq(@nurbs.local_basis([], 0.5, Right, -4), [0.0])
}
