///|
fn from_bits(x : UInt64) -> Double {
  x.reinterpret_as_double()
}

///|
fn bits(x : Double) -> UInt64 {
  x.reinterpret_as_uint64()
}

///|
/// The low 52 bits.
const FRACTION : UInt64 = 0xfffffffffffffUL

///|
const SIGN : UInt64 = 0x8000000000000000UL

///|
const LEAST_NORMAL : Double = 2.2250738585072014e-308

///|
/// The originals' xorshift generator.
fn xorshift(seed : UInt64) -> () -> UInt64 {
  let mut s = seed
  () => {
    s = s ^ (s << 13)
    s = s ^ (s >> 7)
    s = s ^ (s << 17)
    s
  }
}

///|
fn same_bits(a : Double, b : Double) -> Bool {
  bits(a) == bits(b) || (a.is_nan() && b.is_nan())
}

///|
test "rounding bounds keep the previous bits" {
  assert_eq(bits(UNIT_ROUNDOFF), bits(EPSILON / 2.0))
  let ns = Array::makei(4097, i => i.to_uint64())
  for bit in 0..<64 {
    let n = 1UL << bit
    ns.push(n - 1)
    ns.push(n)
    ns.push(n + 1)
  }
  ns.push(0xffffffffffffffffUL)
  for n in ns {
    let nu = n.to_double() * EPSILON / 2.0
    assert_eq(bits(gamma(n)), bits(nu / (1.0 - nu)))
  }
}

///|
/// The four end products of `a * b`, as the product took them before the point
/// shortcut: the reference the shortcut must match bit for bit.
fn four_products(a : Ivl, b : Ivl) -> Ivl {
  let p0 = product(a.lo, b.lo)
  let mut lo = p0
  let mut hi = p0
  for pi in [product(a.lo, b.hi), product(a.hi, b.lo), product(a.hi, b.hi)] {
    if pi.is_nan() {
      return Ivl::whole()
    }
    lo = cmin(lo, pi)
    hi = cmax(hi, pi)
  }
  Ivl::checked(lo, hi)
}

///|
/// A product with a point operand (either side) is the four-product one bit for
/// bit, signed zeros, infinities, NaN and subnormal products included.
test "a point operand gives the four product ends bit for bit" {
  let next = xorshift(0x2545f4914f6cdd1dUL)
  let specials = [
    0.0,
    -0.0,
    1.0,
    -1.0,
    1.0e-300,
    -1.0e-300,
    2.0e-8,
    LEAST_NORMAL,
    @double.infinity,
    @double.neg_infinity,
    @double.not_a_number,
    1.0e300,
  ]
  let values = specials.copy()
  for _ in 0..<400 {
    let x = from_bits(next())
    if x.is_finite() {
      values.push(x)
    }
  }
  let others = specials + values[:40].to_owned()
  let same = (x : Ivl, y : Ivl) => {
    bits(x.lo) == bits(y.lo) && bits(x.hi) == bits(y.hi)
  }
  for p in values {
    let point = Ivl::point(p)
    for a in values {
      for b in others {
        let other = Ivl::new(a.min(b), a.max(b))
        if !same(other * point, four_products(other, point)) ||
          !same(point * other, four_products(point, other)) {
          fail("\{other.lo}..\{other.hi} times \{p}")
        }
      }
    }
  }
}

///|
/// The scaled product is the floating one bit for bit, over every pair of
/// binades whose product can be subnormal (random significands and signs, a fixed
/// seed), on both sides of that window, and on the special values.
test "the product is the floating one bit for bit" {
  fn same(a : Double, b : Double) -> Unit raise {
    if !same_bits(product(a, b), a * b) {
      fail("\{a} * \{b}")
    }
  }

  let next = xorshift(0x9e3779b97f4a7c15UL)
  for ea = 1; ea < 1030; ea = ea + 7 {
    for d in 960..<1030 {
      let eb = d - ea
      if eb < 1 || eb >= 0x7ff {
        continue
      }
      let ea = ea.to_uint64() << 52
      let eb = eb.to_uint64() << 52
      for _ in 0..<40 {
        let a_sign = next() & SIGN
        let a = from_bits(a_sign | ea | (next() >> 12))
        let b_sign = next() & SIGN
        let b = from_bits(b_sign | eb | (next() >> 12))
        same(a, b)
      }
      // exact powers of two and all-ones significands: the ties and the edges
      same(from_bits(ea), from_bits(eb))
      same(from_bits(ea | FRACTION), from_bits(eb | FRACTION))
      same(from_bits(ea | (1UL << 51)), from_bits(eb | 1UL))
    }
  }
  for
    c in [
      (0.0, 1.0e-300),
      (-0.0, 3.0),
      (LEAST_NORMAL, 0.5),
      (LEAST_NORMAL / 8.0, 3.0),
      (1.0e-300, 1.0e-10),
      (-1.0e-300, 1.0e-300),
      (@double.infinity, 1.0e-300),
      (@double.not_a_number, 1.0),
      (1.0e-160, 1.0e-160),
    ] {
    same(c.0, c.1)
    same(c.1, c.0)
  }
}

///|
/// The scaled widening is the floating expression bit for bit: over every binade
/// from the least normal number to past the threshold (random significands, a
/// fixed seed), at the ends, and on the special values.
test "the widening is the expression bit for bit" {
  fn same(x : Double) -> Unit raise {
    if !same_bits(widening(x), x.abs() * WIDEN_REL + WIDEN_ABS) {
      fail("\{x}")
    }
  }

  let next = xorshift(0x2545f4914f6cdd1dUL)
  // biased exponents 1 (the least normal binade) to 60 (about 1e-290)
  for e in 1..<=60 {
    let e = e.to_uint64() << 52
    for _ in 0..<20000 {
      let x = from_bits(e | (next() & FRACTION))
      same(x)
      same(-x)
    }
    same(from_bits(e))
    same(from_bits(e | FRACTION))
  }
  for
    x in [
      0.0,
      -0.0,
      LEAST_NORMAL,
      LEAST_NORMAL / 4.0,
      from_bits(1UL),
      from_bits(FRACTION),
      1.0e-310,
      -3.0e-320,
      WIDEN_TINY,
      from_bits(bits(WIDEN_TINY) - 1),
      1.0e-300,
      -1.0e-300,
      1.0,
      @double.infinity,
      @double.not_a_number,
    ] {
    same(x)
  }
}

///|
/// The significand and the biased exponent of a positive finite `x`:
/// `x = m 2^(e - 1075)`.
fn significand_exponent(x : Double) -> (UInt64, Int32) {
  let e = ((bits(x) >> 52) & 0x7ffUL).to_int()
  let f = bits(x) & FRACTION
  if e == 0 {
    (f, 1)
  } else {
    (f | (1UL << 52), e)
  }
}

///|
/// The inverse of an odd `m` modulo `2^64` (Newton's iteration, each step
/// doubling the bits that are right, from 3).
fn inverse_odd(m : UInt64) -> UInt64 {
  let mut x = m
  for _ in 0..<6 {
    x = x * (2UL - m * x)
  }
  x
}

///|
/// The low `n` bits, `n < 64`.
fn mask(n : Int32) -> UInt64 {
  (1UL << n) - 1UL
}

///|
/// The widening is the expression bit for bit where its rounding is hardest:
/// products `a WIDEN_REL` that lie on a half unit of the subnormal grid, or a few
/// units of their last place beside one, and subnormal products whose sum with
/// `WIDEN_ABS` lies on a half unit of its last place, or beside one.
test "the widening rounds its ties as the expression does" {
  fn same(a : Double) -> Unit raise {
    if bits(widening(a)) != bits(a * WIDEN_REL + WIDEN_ABS) {
      fail("\{a}")
    }
  }

  let next = xorshift(0x51f15eed0badcafeUL)
  let (mc, ec) = significand_exponent(WIDEN_REL)
  let twos = mc.ctz()
  let inv = inverse_odd(mc >> twos)
  let mut met = 0
  // first rounding: a ma mc 2^(ea + ec - 1076) units, a tie where the last
  // sh = 1076 - ea - ec bits of ma mc are 1 then 0s (ma below 2^53 reaches
  // sh <= 52)
  for ea in 1..<60 {
    let sh = 1076 - (ea + ec)
    if sh <= twos + 1 || sh > 52 {
      continue
    }
    let sh_odd = sh - twos
    for delta in [-2L, -1L, 0L, 1L, 2L] {
      for _ in 0..<200 {
        let half = 1UL << (sh - 1)
        let want = (half + (delta << twos).reinterpret_as_uint64()) >> twos
        let low = (want * inv) & mask(sh_odd)
        let high = next() & FRACTION & mask(sh_odd).lnot()
        let ma = (1UL << 52) | high | low
        let a = from_bits((ea.to_uint64() << 52) | (ma & FRACTION))
        // `sh <= 52`, so the product modulo 2^64 has the bits looked at.
        if ((ma * mc) & mask(sh)) == half {
          met += 1
        }
        same(a)
      }
    }
  }
  assert_true(met > 0, msg="no product met a tie of the first rounding")
  // second rounding: n units of 2^-1074 against WIDEN_ABS's last place,
  // 2^(ef - 1075), a tie where the last ef - 1 bits of n are 1 then 0s
  let (_, ef) = significand_exponent(WIDEN_ABS)
  let sh2 = ef - 1
  let mut met = 0
  for delta in [-1L, 0L, 1L] {
    for _ in 0..<2000 {
      let above = next() % (1UL << (51 - sh2))
      let n = ((above << sh2) | (1UL << (sh2 - 1))) +
        delta.reinterpret_as_uint64()
      // a with a WIDEN_REL closest to n units, worked out on scaled numbers
      let a = n.to_double() * pow2(-474) / WIDEN_REL * pow2(-600)
      for a in [a, from_bits(bits(a) + 1), from_bits(bits(a) - 1)] {
        if (bits(a * WIDEN_REL) & mask(sh2)) == 1UL << (sh2 - 1) {
          met += 1
        }
        same(a)
      }
    }
  }
  assert_true(met > 0, msg="no product met a tie of the second rounding")
}

///|
/// `a b` in 128 bits, high and low half.
fn wide_product(a : UInt64, b : UInt64) -> (UInt64, UInt64) {
  let (a1, a0) = (a >> 32, a & 0xffffffffUL)
  let (b1, b0) = (b >> 32, b & 0xffffffffUL)
  let low = a0 * b0
  let mid = a1 * b0 + (low >> 32)
  let mid2 = a0 * b1 + (mid & 0xffffffffUL)
  (a1 * b1 + (mid >> 32) + (mid2 >> 32), a * b)
}

///|
/// The product is the floating one bit for bit where its rounding to the
/// subnormal grid is hardest: exact products on a half unit of the grid, and the
/// nearest products on either side of one that the factors' significands can make,
/// with every sign.
test "the product rounds its ties as the floating one does" {
  let next = xorshift(0x7e57ab1ed00df00dUL)
  let mut met = 0
  // ma mb 2^(ea + eb - 1076) units of 2^-1074: sh = 1076 - ea - eb from 53
  // (ea + eb = 1023) up; ma = 2^v oa with v = sh - 50 so that mb's last 50 bits
  // are solved for
  for sh in 53..<=101 {
    let v = sh - 50
    for delta in [-1L, 0L, 1L] {
      for _ in 0..<100 {
        let above_v = next() & FRACTION & mask(v + 1).lnot()
        let ma = (1UL << 52) | above_v | (1UL << v)
        let oa = ma >> v
        // (2^(sh - 1) + delta 2^v) / 2^v, with sh - 1 - v = 49
        let want = ((1UL << 49) + delta.reinterpret_as_uint64()) & mask(50)
        let low = (want * inverse_odd(oa)) & mask(50)
        let high = next() & FRACTION & mask(50).lnot()
        let mb = (1UL << 52) | high | low
        let (p_high, p_low) = wide_product(ma, mb)
        let tie = if sh <= 64 {
          (p_low & (mask(sh - 1) * 2 + 1)) == 1UL << (sh - 1)
        } else {
          p_low == 0 && (p_high & mask(sh - 64)) == 1UL << (sh - 65)
        }
        if tie {
          met += 1
        }
        let sum = 1076 - sh
        let ea = 1UL + next() % (sum - 1).to_uint64()
        let eb = sum.to_uint64() - ea
        for signs in 0UL..<4UL {
          let a = from_bits(((signs & 1) << 63) | (ea << 52) | (ma & FRACTION))
          let b = from_bits((signs >> 1 << 63) | (eb << 52) | (mb & FRACTION))
          if bits(product(a, b)) != bits(a * b) {
            fail("\{a} * \{b}")
          }
        }
      }
    }
  }
  assert_true(met > 0, msg="no product met a tie")
}

///|
test "operations enclose their exact results" {
  let a = Ivl::new(1.0, 2.0)
  let b = Ivl::new(-3.0, 0.5)
  let s = a + b
  assert_true(s.lo < -2.0 && s.hi > 2.5)
  let d = a - b
  assert_true(d.lo < 0.5 && d.hi > 5.0)
  let m = a * b
  assert_true(m.lo < -6.0 && m.hi > 1.0)
  assert_true(m.lo > -6.0 - 1.0e-14 && m.hi < 1.0 + 1.0e-14)
  // 1 / 3 is not a double: the quotient's interval straddles it
  let q = Ivl::point(1.0) / Ivl::point(3.0)
  assert_true(q.lo < 1.0 / 3.0 && q.hi > 1.0 / 3.0)
  assert_true(q.is_positive())
}

///|
test "undefined results are the whole line" {
  let whole = Ivl::whole()
  let nan = @double.not_a_number
  assert_eq(Ivl::point(1.0) / Ivl::new(-1.0, 1.0), whole)
  assert_eq(Ivl::new(-2.0, -1.0).sqrt(), whole)
  assert_eq(whole * Ivl::point(0.0), whole)
  assert_eq(Ivl::point(nan) + Ivl::point(1.0), whole)
  // a NaN in the first product is kept by `cmin` and caught by `checked`
  assert_eq(Ivl::new(nan, 1.0) * Ivl::point(2.0), whole)
}

///|
test "ulp operations enclose one ulp outward and keep exact identities" {
  let p = Ivl::point
  let whole = Ivl::whole()
  // 0.1 + 0.2 rounds to 0.30000000000000004; the exact sum of the two doubles is
  // within one ulp of it
  let s = p(0.1).add_ulp(p(0.2))
  let r = 0.1 + 0.2
  assert_eq(s.hi, from_bits(bits(r) + 1))
  assert_eq(s.lo, from_bits(bits(r) - 1))
  let q = p(1.0).div_ulp(p(3.0))
  assert_true(q.lo < 1.0 / 3.0 && q.hi > 1.0 / 3.0)
  assert_eq(p(1.0).div_ulp(Ivl::new(-1.0, 1.0)), whole)
  let m = Ivl::new(1.0, 2.0).mul_ulp(Ivl::new(-3.0, 0.5))
  assert_true(
    m.lo < -6.0 && m.hi > 1.0 && m.lo > -6.0 - 1.0e-14 && m.hi < 1.0 + 1.0e-14,
  )
  // exact identities stay exact
  let x = Ivl::new(0.3, 0.7)
  assert_eq(x.add_ulp(p(0.0)), x)
  assert_eq(x.mul_ulp(p(1.0)), x)
  assert_eq(x.mul_ulp(p(0.0)), p(0.0))
  assert_eq(x.div_ulp(p(1.0)), x)
  assert_eq(p(0.3).sub_ulp(p(0.3)), p(0.0))
  assert_eq(p(0.3).div_ulp(p(0.3)), p(1.0))
  // a wide interval minus itself holds every difference of its numbers
  let d = x.sub_ulp(x)
  assert_true(d.lo < 0.3 - 0.7 && d.hi > 0.7 - 0.3)
  // not finite: the whole line, even times an exact 0
  assert_eq(whole.mul_ulp(p(0.0)), whole)
  let most = @double.max_value
  assert_eq(p(most).add_ulp(p(most)), whole)
  assert_eq(@numerics.next_up(-0.0), from_bits(1))
  assert_eq(@numerics.next_up(-from_bits(1)), -0.0)
  assert_eq(@numerics.next_up(most), @double.infinity)
}

///|
test "certified tangent refuses intervals outside its local range" {
  assert_eq(tan_certified(Ivl::new(0.0, 2.0)), Ivl::whole())
  let zero = tan_certified(Ivl::point(0.0))
  assert_true(zero.is_finite() && zero.lo <= 0.0 && zero.hi >= 0.0)
}

///|
test "square leaves undefined bounds unbounded" {
  assert_eq(Ivl::new(1.0, @double.not_a_number).square(), Ivl::whole())
  assert_eq(Ivl::new(2.0, 1.0).square(), Ivl::whole())
}

///|
test "tight root and norm keep extreme magnitudes" {
  assert_eq(Ivl::point(0.0).sqrt_ulp(), Ivl::point(0.0))
  assert_eq(Ivl::new(-2.0, -1.0).sqrt_ulp(), Ivl::whole())
  let min = from_bits(1)
  let root = Ivl::point(min).sqrt_ulp()
  let exact = from_bits(486UL << 52) // 2^-537
  assert_true(root.lo <= exact && exact <= root.hi)
  for e in [423UL, 1023UL, 1623UL] {
    let x = from_bits(e << 52)
    let len = norm3_upper({ x: 3.0 * x, y: 4.0 * x, z: 0.0, })
    assert_true(5.0 * x <= len && len < (5.0 + 1.0e-13) * x)
  }
  assert_true(norm3_upper({ x: min, y: 0.0, z: 0.0, }) >= min)
  assert_eq(norm3_upper(@values.vec3_zero), 0.0)
  assert_eq(
    norm3_upper({ x: @double.not_a_number, y: 1.0, z: 1.0, }),
    @double.infinity,
  )
}

///|
test "sqrt mag mid hull" {
  let r = Ivl::new(-1.0, 4.0).sqrt()
  assert_true(
    r.lo < 0.0 && r.lo > -1.0e-299 && r.hi > 2.0 && r.hi < 2.0 + 1.0e-15,
  )
  assert_eq(Ivl::new(-3.0, 2.0).mag(), 3.0)
  assert_eq(Ivl::new(-3.0, 2.0).mid(), -0.5)
  assert_eq(Ivl::new(0.0, 1.0).hull(Ivl::new(-1.0, 0.5)), Ivl::new(-1.0, 1.0))
}

///|
/// `sin_cos_local` with each step a division.
fn sin_cos_divided(x : Ivl) -> (Ivl, Ivl) {
  let square = x * x
  let mut sine = x
  let mut cosine = Ivl::point(1.0)
  let mut st = x
  let mut ct = Ivl::point(1.0)
  for n in 1..<=20 {
    st = st * square / Ivl::point((2 * n * (2 * n + 1)).to_double())
    ct = ct * square / Ivl::point(((2 * n - 1) * 2 * n).to_double())
    if n % 2 == 0 {
      sine = sine + st
      cosine = cosine + ct
    } else {
      sine = sine - st
      cosine = cosine - ct
    }
  }
  let sr = (st * square / Ivl::point(42.0 * 43.0)).mag()
  let cr = (ct * square / Ivl::point(41.0 * 42.0)).mag()
  (sine + Ivl::new(-sr, sr), cosine + Ivl::new(-cr, cr))
}

///|
/// The Taylor steps by kept reciprocals are the steps by division, bit for bit, at
/// points and on intervals across the local range.
test "kept taylor steps are the divisions" {
  fn same(x : Ivl) -> Unit raise {
    let (s, c) = sin_cos_local(x)
    let (t, d) = sin_cos_divided(x)
    assert_true(
      bits(s.lo) == bits(t.lo) &&
      bits(s.hi) == bits(t.hi) &&
      bits(c.lo) == bits(d.lo) &&
      bits(c.hi) == bits(d.hi),
    )
  }

  for i in -1500..<=1500 {
    let x = i.to_double() * 1.0e-3 + 1.0e-7
    for x in [Ivl::point(x), Ivl::new(x, x + 1.0e-9), Ivl::new(x - 0.2, x)] {
      if x.mag() <= 1.5 {
        same(x)
      }
    }
  }
  for x in [0.0, -0.0, 1.0e-300, -1.0e-200, 1.5, -1.5] {
    same(Ivl::point(x))
  }
}

///|
/// Not in the original: every quadrant of the certified sine and cosine holds
/// `@det`'s value and is narrow, and an angle past 2^52 quarter turns is refused.
test "certified sine and cosine hold the values in every quadrant" {
  for i in -40..<=40 {
    let a = i.to_double() * 0.37
    let (s, c) = sin_cos_certified(Ivl::point(a))
    let near = (x : Ivl, v : Double) => {
      x.lo <= v && v <= x.hi && x.hi - x.lo < 1.0e-13
    }
    assert_true(near(s, @det.sin(a)) && near(c, @det.cos(a)))
  }
  assert_eq(sin_cos_certified(Ivl::point(1.0e17)), (Ivl::whole(), Ivl::whole()))
}
