// det.rs's own tests, special values, and digests of a few thousand random
// arguments a function, which every backend must reproduce.

///|
fn bits(x : UInt64) -> Double {
  x.reinterpret_as_double()
}

///|
/// The original's expected bits come from `f64::powi` on x86_64 Linux.
test "powi is the same bits on every target" {
  let cases = [
    (0x3fb9_fb71_fbc5_de9dUL, 7, 0x3e7d_c71d_726e_dab6UL),
    (0x3fb9_fb71_fbc5_de9dUL, 17, 0x3c6d_aa38_9047_851aUL),
    (0x3fba_5ea1_87a2_ecc3UL, -7, 0x415f_00dd_63c4_adb6UL),
  ]
  for case in cases {
    let (x, n, want) = case
    assert_eq(@det.powi(bits(x), n).reinterpret_as_uint64(), want)
  }
  assert_eq(@det.powi(-3.0, 0), 1.0)
  assert_eq(@det.powi(2.0, -1023), bits(1UL << 51))
  // 2^1074 overflows, so its reciprocal is zero
  assert_eq(@det.powi(2.0, -1074), 0.0)
}

///|
/// compiler-rt's `__powidf2`, which the original compares `powi` with.
fn powidf2(a : Double, b : Int32) -> Double {
  let mut a = a
  let mut n = b
  let mut r = 1.0
  while true {
    if n % 2 != 0 {
      r *= a
    }
    n = n / 2
    if n == 0 {
      break
    }
    a *= a
  }
  if b < 0 {
    1.0 / r
  } else {
    r
  }
}

///|
test "powi is __powidf2" {
  let mut x = 0.1
  for _ in 0..<1000 {
    x = x * 1.0137 + 0.000123
    for n in -20..<41 {
      let want = powidf2(x, n).reinterpret_as_uint64()
      assert_eq(@det.powi(x, n).reinterpret_as_uint64(), want)
    }
  }
}

///|
test "special values" {
  let inf = @double.infinity
  let nan = @double.not_a_number
  let expect = (got : Double, want : Double) => {
    if !same(got, want.reinterpret_as_uint64()) {
      fail("got \{got}, want \{want}")
    }
  }
  let unary : Array[(Double) -> Double] = [
    @det.sin, @det.cos, @det.tan, @det.asin, @det.acos, @det.atan, @det.sinh, @det.cosh,
    @det.tanh, @det.asinh, @det.acosh, @det.atanh, @det.exp, @det.exp2, @det.exp_m1,
    @det.ln, @det.ln_1p, @det.log2, @det.log10, @det.cbrt, @det.sqrt,
  ]
  for f in unary {
    expect(f(nan), nan)
    expect(f(-nan), nan)
  }
  expect(@det.sin(-inf), nan)
  expect(@det.cos(-inf), nan)
  expect(@det.tan(-inf), nan)
  expect(@det.atan(-inf), -1.5707963267948966)
  expect(@det.asin(-1.0), -1.5707963267948966)
  expect(@det.acos(-1.0), 3.141592653589793)
  expect(@det.asin(1.0000000000000002), nan)
  expect(@det.acos(-1.0000000000000002), nan)
  expect(@det.exp(-inf), 0.0)
  expect(@det.exp2(-inf), 0.0)
  expect(@det.exp_m1(-inf), -1.0)
  expect(@det.sinh(-inf), -inf)
  expect(@det.cosh(-inf), inf)
  expect(@det.tanh(-inf), -1.0)
  expect(@det.asinh(-inf), -inf)
  expect(@det.acosh(-inf), nan)
  expect(@det.atanh(1.0), inf)
  expect(@det.atanh(-1.0), -inf)
  expect(@det.ln(-0.0), -inf)
  expect(@det.ln_1p(-1.0), -inf)
  expect(@det.ln_1p(-inf), nan)
  expect(@det.cbrt(-inf), -inf)
  expect(@det.cbrt(-27.0), -3.0)
  expect(@det.exp2(-1074.0), 5.0e-324)
  expect(@det.exp2(1023.0), 0x1.0p1023)
  expect(@det.exp2(1024.0), inf)
  expect(@det.powf(nan, 0.0), 1.0)
  expect(@det.powf(1.0, nan), 1.0)
  expect(@det.powf(-1.0, inf), 1.0)
  expect(@det.powf(0.5, -inf), inf)
  expect(@det.powf(-0.0, -3.0), -inf)
  expect(@det.powf(-0.0, 3.0), -0.0)
  expect(@det.powf(-inf, 2.5), inf)
  expect(@det.powf(-1.0, 0.5), nan)
  expect(@det.powf(2.0, -1074.0), 5.0e-324)
  expect(@det.powf(-8.0, 1.0 / 3.0), nan)
  expect(@det.hypot(-inf, nan), inf)
  expect(@det.hypot(nan, 1.0), nan)
  expect(@det.hypot(-0x3.0p600, 0x4.0p600), 0x5.0p600)
  expect(@det.hypot(0x3.0p-600, -0x4.0p-600), 0x5.0p-600)
  expect(@det.atan2(-0.0, 1.0), -0.0)
  expect(@det.atan2(-0.0, 0.0), -0.0)
  expect(@det.atan2(0.0, -0.0), PI)
  expect(@det.atan2(-1.0, 0.0), -FRAC_PI_2)
  expect(@det.atan2(inf, -inf), 2.356194490192345)
  expect(@det.atan2(-1.0, inf), -0.0)
  expect(@det.atan2(-1.0, -inf), -PI)
  expect(@det.atan2(1.0e-300, -1.0e300), PI)
  expect(@det.atan2(-1.0e300, 1.0e-300), -FRAC_PI_2)
  expect(@det.atan2(nan, 1.0), nan)
}

///|
test "fma rounds once" {
  let fma = @det.fma
  // (1 + 2^-52)^2 - (1 + 2^-51) = 2^-104
  let x = 0x1.0000000000001p0
  assert_eq(fma(x, x, -0x1.0000000000002p0), 0x1.0p-104)
  assert_eq(fma(2.0, 3.0, 4.0), 10.0)
  assert_eq(fma(2.0, 3.0, -6.0).reinterpret_as_uint64(), 0UL)
  assert_eq(fma(-0.0, 3.0, -0.0).reinterpret_as_uint64(), 1UL << 63)
  // a tie the third operand breaks, far below it
  assert_eq(fma(0x1.0p53, 1.0, 1.0), 0x1.0p53)
  assert_eq(fma(0x1.0p-1000, 1.0, 1.0), 1.0)
  assert_eq(fma(x, 0x1.8p0, 0x1.0p-1000), 0x1.8000000000002p0)
  assert_eq(fma(x, 0x1.8p0, -0x1.0p-1000), 0x1.8000000000001p0)
  // the overflow and underflow of the product alone do not matter
  assert_eq(fma(1.0e200, 1.0e200, -@double.infinity), -@double.infinity)
  assert_eq(fma(0x1.0p1023, 2.0, -0x1.0p1023), 0x1.0p1023)
  assert_eq(fma(0x1.0p-1074, 0x1.0p-1, 0x1.0p-1074), 0x1.0p-1073)
  assert_eq(fma(0x1.0p-1074, 0x1.0p-2, 0x1.0p-1074), 0x1.0p-1074)
  assert_eq(fma(0x1.0p1023, 2.0, 0.0), @double.infinity)
  assert_true(fma(@double.infinity, 0.0, 1.0).is_nan())
  assert_true(fma(1.0, 1.0, @double.not_a_number).is_nan())
}

///|
/// `x * y + z` in exact integers, rounded by the comparison of distances:
/// slow, but nothing in common with `fma`'s arithmetic.
fn fma_reference(x : Double, y : Double, z : Double) -> Double {
  let parts = (v : Double) => {
    let b = v.reinterpret_as_uint64()
    let e = ((b >> 52) & 0x7ffUL).to_int()
    let m = b & 0x000F_FFFF_FFFF_FFFFUL
    let (m, e) = if e == 0 { (m, -1074) } else { (m | (1UL << 52), e - 1075) }
    let n = @bigint.BigInt::from_uint64(m)
    (if b >> 63 != 0UL { -n } else { n }, e)
  }
  let (mx, ex) = parts(x)
  let (my, ey) = parts(y)
  let (mz, ez) = parts(z)
  let e = if ex + ey < ez { ex + ey } else { ez }
  let sum = ((mx * my) << (ex + ey - e)) + (mz << (ez - e))
  let zero = @bigint.BigInt::from_int(0)
  if sum == zero {
    return 0.0
  }
  let magnitude = if sum < zero { -sum } else { sum }
  // drop all but 53 bits, or down to the subnormals' last place
  let mut drop = magnitude.bit_length() - 53
  if drop + e < -1074 {
    drop = -1074 - e
  }
  let (kept, exponent) = if drop <= 0 {
    (magnitude, e)
  } else {
    let one = @bigint.BigInt::from_int(1)
    let q = magnitude >> drop
    let twice_rest = (magnitude - (q << drop)) << 1
    let unit = one << drop
    let odd = q % @bigint.BigInt::from_int(2) == one
    (
      if twice_rest > unit || (twice_rest == unit && odd) {
        q + one
      } else {
        q
      },
      e + drop,
    )
  }
  // kept <= 2^53, so both steps of the scaling are exact or overflow
  let half = exponent / 2
  let r = kept.to_uint64().to_double() *
    @det.powi(2.0, half) *
    @det.powi(2.0, exponent - half)
  if sum < zero {
    -r
  } else {
    r
  }
}

///|
/// Xorshift64*: the same stream on every backend.
struct Rng {
  mut state : UInt64
}

///|
fn Rng::next(self : Rng) -> UInt64 {
  let mut s = self.state
  s = s ^ (s >> 12)
  s = s ^ (s << 25)
  s = s ^ (s >> 27)
  self.state = s
  s * 0x2545F4914F6CDD1DUL
}

///|
/// A random double of either sign with its exponent in `lo..<hi`.
fn Rng::double(self : Rng, lo : Int32, hi : Int32) -> Double {
  let r = self.next()
  let e = lo + (self.next() >> 33).to_int() % (hi - lo)
  bits((r & 0x800F_FFFF_FFFF_FFFFUL) | ((e + 1023).to_uint64() << 52))
}

///|
test "fma against exact integers" {
  let rng = { state: 0x9E3779B97F4A7C15UL, }
  for i in 0..<20000 {
    let (x, y, z) = match i % 4 {
      0 => (rng.double(-4, 4), rng.double(-4, 4), rng.double(-60, 60))
      1 => {
        // heavy cancellation
        let x = rng.double(-4, 4)
        let y = rng.double(-4, 4)
        (x, y, -(x * y))
      }
      2 =>
        // around the subnormals
        (
          rng.double(-540, -500),
          rng.double(-540, -500),
          rng.double(-1022, -1000),
        )
      _ => {
        // few bits, so ties are common
        let short = (v : Double, keep : Int32) => {
          bits(v.reinterpret_as_uint64() >> (52 - keep) << (52 - keep))
        }
        (
          short(rng.double(-3, 3), 26),
          short(rng.double(-3, 3), 27),
          short(rng.double(48, 56), 52),
        )
      }
    }
    let got = @det.fma(x, y, z)
    let want = fma_reference(x, y, z)
    if got.reinterpret_as_uint64() != want.reinterpret_as_uint64() {
      fail("fma(\{x}, \{y}, \{z}) = \{got}, want \{want}")
    }
  }
}

///|
/// FNV-1a over the bits of the results, every NaN counted as one.
fn digest(hash : UInt64, x : Double) -> UInt64 {
  let b = if x.is_nan() {
    0x7FF8_0000_0000_0000UL
  } else {
    x.reinterpret_as_uint64()
  }
  let mut h = hash
  for i in 0..<8 {
    h = (h ^ ((b >> (8 * i)) & 0xffUL)) * 0x100000001B3UL
  }
  h
}

///|
/// Digests of the bits over 6000 arguments a function: near 1, over a wide
/// range, and over every finite double. These pin this port's own results,
/// not the original's, so that a backend or a compiler that rounds one
/// differently is found; only the tables in det_bits_test.mbt are the
/// original's.
test "random arguments give the same bits on every backend" {
  let lines = StringBuilder()
  for row in unary_table {
    let (name, f, _) = row
    let rng = { state: 0x2545F4914F6CDD1DUL, }
    let mut h = 0xCBF29CE484222325UL
    for i in 0..<6000 {
      let x = match i % 3 {
        0 => rng.double(-6, 1)
        1 => rng.double(-30, 12)
        _ => rng.double(-1023, 1024)
      }
      h = digest(h, f(x))
    }
    lines.write_string("\{name} \{hex(h)}\n")
  }
  for row in binary_table {
    let (name, f, _) = row
    let rng = { state: 0x2545F4914F6CDD1DUL, }
    let mut h = 0xCBF29CE484222325UL
    for i in 0..<6000 {
      let (a, b) = match i % 3 {
        0 => (rng.double(-3, 3), rng.double(-3, 3))
        1 => (rng.double(-30, 30).abs(), rng.double(-6, 6))
        _ => (rng.double(-1023, 1024), rng.double(-1023, 1024))
      }
      h = digest(h, f(a, b))
    }
    lines.write_string("\{name} \{hex(h)}\n")
  }
  inspect(
    lines.to_string(),
    content=(
      #|sin 0x1002bdcfeae34677
      #|cos 0x71fa7e6cbb443e1b
      #|sin_cos.0 0x1002bdcfeae34677
      #|sin_cos.1 0x71fa7e6cbb443e1b
      #|tan 0x4747f907a4eba15f
      #|asin 0x44ca9fbffb21ccf1
      #|acos 0x988451c84113f582
      #|atan 0xaf5e6f6a586842a0
      #|sinh 0xa760418fc94edac0
      #|cosh 0x7215d5d386dc641
      #|tanh 0x7fbdb9d63555c65c
      #|asinh 0xdf22b206d0146d89
      #|acosh 0xd76a59b04aca324e
      #|atanh 0xc44c3efd0cc887d6
      #|exp 0x1b75495116f529dd
      #|exp2 0xab8b8e1fa0a129d6
      #|exp_m1 0x5350f815c8f79ba4
      #|ln 0xb38f8b40eddce10c
      #|ln_1p 0x52717e15bce5cb50
      #|log2 0xbad7bed248df5388
      #|log10 0xbca363002dadc9cb
      #|cbrt 0x700238c8054e8e1b
      #|sqrt 0x8f371de2474641df
      #|powi2 0xb91c716dfb4888c7
      #|atan2 0x57e130754a2afd08
      #|powf 0x3ef3dafc5e22216e
      #|hypot 0x11c20c83bfb2f062
      #|log 0xb7d143c4ac4fe5d
      #|powi 0x404e953329b4c119
      #|
    ),
  )
}
