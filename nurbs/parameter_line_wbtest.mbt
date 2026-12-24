///|
test "single function knot insertion is exact" {
  let rng = Lcg::{ state: 7UL, }
  for _ in 0..<200 {
    let kn = Array::makei(5, _ => (rng.unit() * 8.0).round() / 8.0)
    kn.sort_by(total_cmp)
    if kn[0] == kn[4] {
      continue
    }
    let k = kn[0] + (kn[4] - kn[0]) * (rng.unit() * 8.0).round() / 8.0
    guard! split_basis(kn, k) is Some((c1, c2))
    let merged = kn.copy()
    merged.insert(merged.search_by(x => x > k).unwrap_or(5), k)
    for u in samples() {
      let u = kn[0] - 0.1 + u * (kn[4] - kn[0] + 0.2)
      let f = (k : ArrayView[Double]) => local_basis(k, u, Right, 0)[0]
      let lhs = f(kn)
      let rhs = c1 * f(merged[:5]) + c2 * f(merged[1:])
      assert_true((lhs - rhs).abs() < 1.0e-14, msg="insert \{k} at \{u}")
    }
  }
}

///|
test "basis bezier coefficients reproduce the function" {
  let p = 3
  for i in 0..<(test_knots.length() - p - 1) {
    let own = test_knots[i:i + p + 2]
    for s in 0..<(test_knots.length() - 1) {
      let a = test_knots[s]
      let b = test_knots[s + 1]
      if !(a < b) {
        continue
      }
      let c = basis_bezier(own, a, b)
      for k in 0..<21 {
        let x = k.to_double() / 20.0
        let u = a + (b - a) * x
        let side = if x >= 1.0 { Left } else { Right }
        let want = local_basis(own, u, side, 0)[0]
        let mut got = -0.0
        for j, cj in c {
          got += cj * bernstein(p, j, x)
        }
        assert_true(
          (want - got).abs() < 1.0e-14,
          msg="N\{i} on [\{a}, \{b}] at \{u}: \{want} vs \{got}",
        )
      }
    }
  }
  assert_true(refused(() => basis_bezier(test_knots[:5], 0.0, 0.5)))
  assert_true(refused(() => basis_bezier(test_knots[:5], 0.0 / 0.0, 0.5)))
}
