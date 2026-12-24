// The tests of solidcore/crates/solidcore-kernel/src/offset/construction/bernstein.rs, without
// those of the parts left out (`values_on_a_grid_are_de_casteljau_s`,
// `pole_factoring_helpers_are_exact_with_counted_rounding`). The exact sums are in whole numbers
// times a power of two here, where the kernel has its expansions.

///|
/// m times 2^e, exactly.
priv struct Exact {
  m : @bigint.BigInt
  e : Int32
}

///|
fn exact(x : Double) -> Exact {
  let bits = x.reinterpret_as_uint64()
  let raw = ((bits >> 52) & 0x7FFUL).to_int()
  let low = (bits & 0xFFFFFFFFFFFFFUL).reinterpret_as_int64()
  let m = if raw == 0 { low } else { low + (1L << 52) }
  let m = @bigint.BigInt::from_int64(if x < 0.0 { -m } else { m })
  { m, e: raw.max(1) - 1075, }
}

///|
fn Exact::times(self : Exact, o : Exact) -> Exact {
  { m: self.m * o.m, e: self.e + o.e, }
}

///|
fn Exact::plus(self : Exact, o : Exact) -> Exact {
  let e = self.e.min(o.e)
  { m: (self.m << (self.e - e)) + (o.m << (o.e - e)), e, }
}

///|
fn Exact::less(self : Exact, o : Exact) -> Exact {
  self.plus({ ..o, m: -o.m, })
}

///|
/// Whether `c` is within `err` of `sum / den`.
fn within_exactly(c : Double, sum : Exact, den : Double, err : Double) -> Bool {
  let diff = exact(c).times(exact(den)).less(sum)
  let room = exact(err).times(exact(den))
  let zero = @bigint.BigInt::from_int(0)
  room.less(diff).m >= zero && room.plus(diff).m >= zero
}

///|
fn poly(
  du : Int32,
  dv : Int32,
  f : (Int32, Int32) -> Double,
) -> Bernstein2 raise {
  let c = []
  for i in 0..<=du {
    for j in 0..<=dv {
      c.push(f(i, j))
    }
  }
  Bernstein2::new(du, dv, c)
}

///|
fn exactly(f : Bernstein2) -> Bounded {
  { f, err: 0.0, }
}

///|
fn mixed(du : Int32, dv : Int32, seed : Double) -> Bernstein2 raise {
  poly(du, dv, (i, j) => {
    let k = (i * (dv + 1) + j).to_double()
    @det.sin((k + seed) * 0.7) * @det.powi(10.0, (i + 2 * j) % 5 - 2) +
    1.0 / 3.0
  })
}

///|
fn mul_reference(
  a : Bernstein2,
  o : Bernstein2,
  b : Binomials,
) -> Array[Double] {
  let du = a.du + o.du
  let dv = a.dv + o.dv
  let out = Array::make((du + 1) * (dv + 1), 0.0)
  for ia in 0..<=a.du {
    for ja in 0..<=a.dv {
      let x = a.c[ia * (a.dv + 1) + ja] * b.get(a.du, ia) * b.get(a.dv, ja)
      for ib in 0..<=o.du {
        for jb in 0..<=o.dv {
          let y = o.c[ib * (o.dv + 1) + jb] * b.get(o.du, ib) * b.get(o.dv, jb)
          let at = (ia + ib) * (dv + 1) + ja + jb
          out[at] = out[at] + x * y
        }
      }
    }
  }
  for i, y in out {
    out[i] = y / (b.get(du, i / (dv + 1)) * b.get(dv, i % (dv + 1)))
  }
  out
}

///|
test "the_product_keeps_its_bits" {
  let b = Binomials::new()
  let wobble = (seed : Double) => {
    (i : Int32, j : Int32) => {
      let x = i.to_double()
      let y = j.to_double()
      @det.sin(seed * (x + 1.3) * (y + 0.7)) *
      @det.powi(10.0, (i + 2 * j) % 5 - 2) +
      seed
    }
  }
  for
    it in [
      ((0, 0), (0, 0)),
      ((0, 0), (2, 3)),
      ((1, 0), (1, 1)),
      ((3, 5), (4, 2)),
      ((2, 2), (2, 2)),
      ((6, 1), (0, 7)),
    ] {
    let (da, db) = it
    for seed in [0.37, -1.9, 12.25] {
      let a = poly(da.0, da.1, wobble(seed))
      let o = poly(db.0, db.1, wobble(seed * 0.5 + 0.1))
      let ones = poly(db.0, db.1, (_, _) => 1.0)
      for other in [o, ones] {
        let bits = (v : Array[Double]) => v.map(x => x.reinterpret_as_uint64())
        assert_eq(bits(a.mul(other, b).c), bits(mul_reference(a, other, b)))
      }
    }
  }
}

///|
let shares : Array[Double] = [0.0, 0.2, 0.5, 0.7, 1.0]

///|
test "product_derivative_split_and_elevation_agree_with_values" {
  let b = Binomials::new()
  let p = poly(2, 1, (i, j) => i.to_double() * 1.5 - j.to_double() + 0.25)
  let q = poly(1, 3, (i, j) => @det.sin((i + 2 * j).to_double()))
  let pq = p.mul(q, b)
  let e = p.elevate(4, 3, b)
  let du = pq.deriv_u()
  let (l, r) = pq.split_u(0.3)
  let s = pq.restrict(0.1, 0.6, 0.2, 0.9)
  let h = 1.0e-6
  for u in shares {
    for v in shares {
      let want = p.eval(u, v) * q.eval(u, v)
      assert_true((pq.eval(u, v) - want).abs() < 1.0e-12)
      assert_true((e.eval(u, v) - p.eval(u, v)).abs() < 1.0e-12)
      let hi = fmin(u + h, 1.0)
      let lo = fmax(u - h, 0.0)
      let fd = (pq.eval(hi, v) - pq.eval(lo, v)) / (hi - lo)
      assert_true((du.eval(u, v) - fd).abs() < 1.0e-5)
      assert_true((l.eval(u, v) - pq.eval(0.3 * u, v)).abs() < 1.0e-12)
      assert_true((r.eval(u, v) - pq.eval(0.3 + 0.7 * u, v)).abs() < 1.0e-12)
      assert_true(
        (s.eval(u, v) - pq.eval(0.1 + 0.5 * u, 0.2 + 0.7 * v)).abs() < 1.0e-12,
      )
      assert_true(pq.min_coefficient() <= want && want <= pq.max_coefficient())
    }
  }
}

///|
/// Whether an action is refused.
fn is_refused(f : () -> Unit raise) -> Bool {
  try f() catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
test "degrees_past_the_bound_are_refused" {
  let b = Binomials::new()
  let p = poly(MAX_DEGREE, 0, (_, _) => 1.0)
  assert_true(is_refused(() => p.mul(poly(1, 0, (_, _) => 1.0), b) |> ignore))
  assert_true(
    is_refused(() => Bernstein2::new(1, 1, [0.0, 0.0, 0.0]) |> ignore),
  )
}

///|
test "extreme_degrees_neither_panic_nor_change_values" {
  let most = 2147483647
  assert_true(is_refused(() => Bernstein2::new(most, most, []) |> ignore))
  assert_true(
    is_refused(() => {
      Bernstein2::new(0, MAX_DEGREE + 1, Array::make(MAX_DEGREE + 2, 0.0))
      |> ignore
    }),
  )
  let k = poly(0, 0, (_, _) => 2.5)
  let wide = poly(0, MAX_DEGREE, (_, j) => 1.0 + j.to_double() * 0.01)
  let tall = poly(MAX_DEGREE, 0, (i, _) => 1.0 - i.to_double() * 0.01)
  for p in [k, wide, tall] {
    let (lu, ru) = p.split_u(0.4)
    let (lv, rv) = p.split_v(0.4)
    let s = p.restrict(0.1, 0.9, 0.2, 0.8)
    let same = (a : Double, b : Double) => (a - b).abs() < 1.0e-9
    for u in shares {
      for v in shares {
        assert_true(same(lu.eval(u, v), p.eval(0.4 * u, v)))
        assert_true(same(ru.eval(u, v), p.eval(0.4 + 0.6 * u, v)))
        assert_true(same(lv.eval(u, v), p.eval(u, 0.4 * v)))
        assert_true(same(rv.eval(u, v), p.eval(u, 0.4 + 0.6 * v)))
        assert_true(same(s.eval(u, v), p.eval(0.1 + 0.8 * u, 0.2 + 0.6 * v)))
      }
    }
    assert_true((lu.du, lu.dv) == (p.du, p.dv))
    assert_true((rv.du, rv.dv) == (p.du, p.dv))
  }
}

///|
/// The weight of coefficient `j` in the `i`-th one of the lower (`left`) or upper half.
fn half_weight(
  b : Binomials,
  n : Int32,
  i : Int32,
  j : Int32,
  left : Bool,
) -> Double {
  let (k, m) = if left { (i, j) } else { (n - i, j - i) }
  if m > k || m < 0 {
    0.0
  } else {
    b.get(k, m) * @det.powi(0.5, k)
  }
}

///|
fn exact_product(
  b : Binomials,
  fa : Bernstein2,
  fb : Bernstein2,
) -> Array[(Exact, Double)] {
  let du = fa.du + fb.du
  let dv = fa.dv + fb.dv
  let out = []
  for i in 0..<=du {
    for j in 0..<=dv {
      let mut sum = exact(0.0)
      for ia in 0..<=fa.du {
        for ja in 0..<=fa.dv {
          let ib = i - ia
          let jb = j - ja
          if ib < 0 || ib > fb.du || jb < 0 || jb > fb.dv {
            continue
          }
          let w = b.get(fa.du, ia) *
            b.get(fa.dv, ja) *
            b.get(fb.du, ib) *
            b.get(fb.dv, jb)
          let x = fa.c[ia * (fa.dv + 1) + ja]
          let y = fb.c[ib * (fb.dv + 1) + jb]
          sum = sum.plus(exact(x).times(exact(y)).times(exact(w)))
        }
      }
      out.push((sum, b.get(du, i) * b.get(dv, j)))
    }
  }
  out
}

///|
test "the_counted_rounding_holds_the_exact_coefficients" {
  let b = Binomials::new()
  let fa = mixed(3, 2, 0.1)
  let fb = mixed(4, 3, 0.9)
  let p = exactly(fa).mul(exactly(fb), b)
  let { du, dv, c, } = p.f
  let mut rounded = 0
  for k, it in exact_product(b, fa, fb) {
    assert_true(within_exactly(c[k], it.0, it.1, p.err), msg="product \{k}")
    if !within_exactly(c[k], it.0, it.1, 0.0) {
      rounded = rounded + 1
    }
  }
  assert_true(rounded > 0)
  for way in [(false, true), (true, false)] {
    let q = exactly(p.f).quarter(way.0, way.1)
    let mut rounded = 0
    for i in 0..<=du {
      for j in 0..<=dv {
        let mut sum = exact(0.0)
        for k in 0..<=du {
          for l in 0..<=dv {
            let w = half_weight(b, du, i, k, !way.0) *
              half_weight(b, dv, j, l, !way.1)
            sum = sum.plus(exact(c[k * (dv + 1) + l]).times(exact(w)))
          }
        }
        let got = q.f.c[i * (dv + 1) + j]
        assert_true(within_exactly(got, sum, 1.0, q.err), msg="\{i} \{j}")
        if !within_exactly(got, sum, 1.0, 0.0) {
          rounded = rounded + 1
        }
      }
    }
    assert_true(rounded > 0)
  }
}

///|
test "a_rounding_below_the_normal_range_is_counted" {
  let t = 1UL.reinterpret_as_double()
  let f = exactly(Bernstein2::new(1, 0, [t, t]))
  let q = f.quarter(false, false)
  assert_eq(q.f.c, [t, 0.0])
  for c in q.f.c {
    assert_true((c - t).abs() <= q.err)
  }
  let a = 3.0 * t
  let b = (1.0 + 2.220446049250313e-16) * @det.powi(2.0, 1023)
  let one = (x : Double) => exactly(poly(0, 0, (_, _) => x))
  let p = one(a).mul(one(b), Binomials::new())
  let want = exact(a).times(exact(b))
  assert_true(!within_exactly(p.f.c[0], want, 1.0, 0.0))
  assert_true(within_exactly(p.f.c[0], want, 1.0, p.err))
}

///|
test "the_counted_rounding_carries_through_sums_scalings_and_derivatives" {
  let b = Binomials::new()
  let g = mixed(3, 2, 0.1)
  let h = mixed(3, 2, 0.9)
  let e = 8.0 * 2.220446049250313e-16 * g.max_abs_coefficient()
  let off = poly(3, 2, (i, j) => {
    let c = g.c[i * 3 + j]
    if (i + j) % 2 == 0 {
      c + 0.5 * e
    } else {
      c - 0.25 * e
    }
  })
  let a : Bounded = { f: off, err: e, }
  let x = -0.7
  let s = a.add_scaled(exactly(h), x, b)
  for k, c in s.f.c {
    let want = exact(g.c[k]).plus(exact(x).times(exact(h.c[k])))
    assert_true(within_exactly(c, want, 1.0, s.err), msg="sum \{k}")
  }
  let t = a.scale(x)
  for k, c in t.f.c {
    assert_true(
      within_exactly(c, exact(x).times(exact(g.c[k])), 1.0, t.err),
      msg="scale \{k}",
    )
  }
  let step = (hi : Int32, lo : Int32, n : Double) => {
    exact(g.c[hi]).less(exact(g.c[lo])).times(exact(n))
  }
  let du = a.deriv(true)
  for i in 0..<3 {
    for j in 0..<3 {
      let want = step((i + 1) * 3 + j, i * 3 + j, 3.0)
      assert_true(
        within_exactly(du.f.c[i * 3 + j], want, 1.0, du.err),
        msg="u \{i} \{j}",
      )
    }
  }
  let dv = a.deriv(false)
  for i in 0..<4 {
    for j in 0..<2 {
      let want = step(i * 3 + j + 1, i * 3 + j, 2.0)
      assert_true(
        within_exactly(dv.f.c[i * 2 + j], want, 1.0, dv.err),
        msg="v \{i} \{j}",
      )
    }
  }
  let p = a.mul(exactly(h), b)
  for k, it in exact_product(b, g, h) {
    assert_true(within_exactly(p.f.c[k], it.0, it.1, p.err), msg="product \{k}")
  }
}
