// det's results, bit for bit, for a spread of arguments: the original's
// `crates/cad-geom/tests/det_bits.rs`, whose table was produced on x86_64
// Linux with libm 0.2.16. A NaN result compares as NaN, not by its bits: wasm
// does not fix a NaN's payload.
//
// The tables were converted from the original by a script. Do not edit them.

///|
const FRAC_PI_4 : Double = 0.785398163397448309615660845819875721

///|
const FRAC_PI_2 : Double = 1.57079632679489661923132169163975144

///|
const PI : Double = 3.14159265358979323846264338327950288

///|
const E : Double = 2.71828182845904523536028747135266250

///|
/// The arguments of every one-argument function: zeros of both signs, the
/// smallest subnormal, tiny and small values, the angles where trig
/// reductions turn, the edge of `exp`'s range, large arguments that need the
/// long trig reduction, and negatives.
let args : Array[Double] = [
  0.0,
  -0.0,
  5.0e-324,
  1.0e-300,
  1.0e-8,
  0.1,
  0.5,
  FRAC_PI_4,
  1.0,
  FRAC_PI_2,
  2.0,
  PI,
  10.0,
  100.0,
  709.5,
  1.0e6,
  1.0e22,
  -0.3,
  -2.5,
  -1.0e3,
  @double.infinity,
  0.999_999_999_999,
]

///|
/// The argument pairs of `atan2`, `powf`, `hypot`, `log` and `powi`.
let pairs : Array[(Double, Double)] = [
  (1.0, 1.0),
  (-1.0, -1.0),
  (0.0, -1.0),
  (-0.0, -1.0),
  (3.0, 4.0),
  (1.0e-300, 1.0e300),
  (2.0, 0.5),
  (2.0, -3.0),
  (-2.0, 3.0),
  (-2.0, 0.5),
  (10.0, 308.0),
  (0.5, 1000.0),
  (1.0001, 100_000.0),
  (1.0e308, 1.0e308),
  (E, PI),
  (1.1, 100.0),
  (-3.0, 7.0),
  (0.7, -9.0),
]

///|
/// `f`'s result against `want`: the same bits, or both NaN.
fn same(got : Double, want : UInt64) -> Bool {
  if want.reinterpret_as_double().is_nan() {
    got.is_nan()
  } else {
    got.reinterpret_as_uint64() == want
  }
}

///|
fn hex(x : UInt64) -> String {
  "0x" + x.to_string(radix=16)
}

///|
test "unary results are pinned" {
  let bad : Array[String] = []
  let mut checked = 0
  for row in unary_table {
    let (name, f, want) = row
    assert_eq(want.length(), args.length())
    for i, x in args {
      let got = f(x)
      checked += 1
      if !same(got, want[i]) {
        bad.push(
          "\{name}(\{x}) = \{hex(got.reinterpret_as_uint64())}, pinned \{hex(want[i])}",
        )
      }
    }
  }
  assert_eq(bad, [])
  assert_eq(checked, 22 * 24)
}

///|
test "binary results are pinned" {
  let bad : Array[String] = []
  let mut checked = 0
  for row in binary_table {
    let (name, f, want) = row
    assert_eq(want.length(), pairs.length())
    for i, pair in pairs {
      let (a, b) = pair
      let got = f(a, b)
      checked += 1
      if !same(got, want[i]) {
        bad.push(
          "\{name}(\{a}, \{b}) = \{hex(got.reinterpret_as_uint64())}, pinned \{hex(want[i])}",
        )
      }
    }
  }
  assert_eq(bad, [])
  assert_eq(checked, 18 * 5)
}

///|
/// `sin_cos` is `sin` and `cos` with one argument reduction, bit for bit:
/// callers that need both call it instead of the two, and must get the same
/// points. Every argument the table checks, and a dense sweep over the angles
/// a curve or surface parameter takes, with the far reductions too.
test "sin_cos is sin and cos" {
  let check = (x : Double) => {
    let (s, c) = @det.sin_cos(x)
    if !same(s, @det.sin(x).reinterpret_as_uint64()) ||
      !same(c, @det.cos(x).reinterpret_as_uint64()) {
      fail("sin_cos(\{x}) is (\{s}, \{c})")
    }
  }
  for x in args {
    check(x)
  }
  for k in 0..<200000 {
    let x = (k - 100000).to_double() * 1.0001234567e-4
    check(x)
    check(x * 1.0e3)
    check(x * 1.0e9)
    check(FRAC_PI_4 * x)
  }
}

///|
let unary_table : Array[(String, (Double) -> Double, Array[UInt64])] = [
  (
    "sin",
    @det.sin,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb98eaecb8bcb2cUL, 0x3fdeaee8744b05f0UL, 0x3fe6a09e667f3bccUL,
      0x3feaed548f090ceeUL, 0x3ff0000000000000UL, 0x3fed18f6ead1b446UL, 0x3ca1a62633145c07UL,
      0xbfe1689ef5f34f52UL, 0xbfe03425b78c4db8UL, 0xbfdeae0a897be735UL, 0xbfd6664b2568d867UL,
      0xbfeb453ab76bf397UL, 0xbfd2e9cd95baba33UL, 0xbfe326af0dcfcab0UL, 0xbfea75cc150a206bUL,
      0xfff8000000000000UL, 0x3feaed548f08f9ecUL,
    ],
  ),
  (
    "cos",
    @det.cos,
    [
      0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL,
      0x3ff0000000000000UL, 0x3fefd712f9a817c1UL, 0x3fec1528065b7d50UL, 0x3fe6a09e667f3bcdUL,
      0x3fe14a280fb5068cUL, 0x3c91a62633145c07UL, 0xbfdaa22657537205UL, 0xbff0000000000000UL,
      0xbfead9ac890c6b1fUL, 0x3feb981dbf665fdfUL, 0x3fec1564a33055c3UL, 0x3fedf9df9906d32cUL,
      0x3fe0be2cef01c8f4UL, 0x3fee921dd42f09baUL, 0xbfe9a2f7ef858b7dUL, 0x3fe1ff026793f1bcUL,
      0xfff8000000000000UL, 0x3fe14a280fb52427UL,
    ],
  ),
  (
    "sin_cos.0",
    x => @det.sin_cos(x).0,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb98eaecb8bcb2cUL, 0x3fdeaee8744b05f0UL, 0x3fe6a09e667f3bccUL,
      0x3feaed548f090ceeUL, 0x3ff0000000000000UL, 0x3fed18f6ead1b446UL, 0x3ca1a62633145c07UL,
      0xbfe1689ef5f34f52UL, 0xbfe03425b78c4db8UL, 0xbfdeae0a897be735UL, 0xbfd6664b2568d867UL,
      0xbfeb453ab76bf397UL, 0xbfd2e9cd95baba33UL, 0xbfe326af0dcfcab0UL, 0xbfea75cc150a206bUL,
      0xfff8000000000000UL, 0x3feaed548f08f9ecUL,
    ],
  ),
  (
    "sin_cos.1",
    x => @det.sin_cos(x).1,
    [
      0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL,
      0x3ff0000000000000UL, 0x3fefd712f9a817c1UL, 0x3fec1528065b7d50UL, 0x3fe6a09e667f3bcdUL,
      0x3fe14a280fb5068cUL, 0x3c91a62633145c07UL, 0xbfdaa22657537205UL, 0xbff0000000000000UL,
      0xbfead9ac890c6b1fUL, 0x3feb981dbf665fdfUL, 0x3fec1564a33055c3UL, 0x3fedf9df9906d32cUL,
      0x3fe0be2cef01c8f4UL, 0x3fee921dd42f09baUL, 0xbfe9a2f7ef858b7dUL, 0x3fe1ff026793f1bcUL,
      0xfff8000000000000UL, 0x3fe14a280fb52427UL,
    ],
  ),
  (
    "tan",
    @det.tan,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb9af8877430b80UL, 0x3fe17b4f5bf3474aUL, 0x3fefffffffffffffUL,
      0x3ff8eb245cbee3a6UL, 0x434d02967c31cdb5UL, 0xc0017af62e0950f8UL, 0xbca1a62633145c07UL,
      0x3fe4bf5f34be3782UL, 0xbfe2ca74d62b5d38UL, 0xbfe17aab3230e456UL, 0xbfd7e9768ab734c0UL,
      0xbffa0f79c1b6b258UL, 0xbfd3cc2a44e29998UL, 0x3fe7e79b4e00bb15UL, 0xbff786729f34311aUL,
      0xfff8000000000000UL, 0x3ff8eb245cbea763UL,
    ],
  ),
  (
    "asin",
    @det.asin,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb9a49276037884UL, 0x3fe0c152382d7366UL, 0x3fece8276c3e139cUL,
      0x3ff921fb54442d18UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0xbfd380159e14f6ffUL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0x3ff921f9d8a53c2fUL,
    ],
  ),
  (
    "acos",
    @det.acos,
    [
      0x3ff921fb54442d18UL, 0x3ff921fb54442d18UL, 0x3ff921fb54442d18UL, 0x3ff921fb54442d18UL,
      0x3ff921fb5194fb3cUL, 0x3ff787b22ce3f590UL, 0x3ff0c152382d7366UL, 0x3fe55bcf3c4a4694UL,
      0x0000000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0x3ffe0200bbc96ad8UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0x3eb7b9ef0e8f28a8UL,
    ],
  ),
  (
    "atan",
    @det.atan,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb983e282e2cc4dUL, 0x3fddac670561bb4fUL, 0x3fe54e04c05d06a0UL,
      0x3fe921fb54442d18UL, 0x3ff00fe987ed02ffUL, 0x3ff1b6e192ebbe44UL, 0x3ff433b8a322ddd2UL,
      0x3ff789bd2c160054UL, 0x3ff8f905eb2def22UL, 0x3ff91c356bf85098UL, 0x3ff921fa47d4b30dUL,
      0x3ff921fb54442d18UL, 0xbfd2a73a661eaf06UL, 0xbff30b6d796a4da8UL, 0xbff91de2c0e658bdUL,
      0x3ff921fb54442d18UL, 0x3fe921fb54441b81UL,
    ],
  ),
  (
    "sinh",
    @det.sinh,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb9a487337b59b3UL, 0x3fe0acd00fe63b97UL, 0x3febcc270b522736UL,
      0x3ff2cd9fc44eb982UL, 0x4002690f661dd820UL, 0x400d03cf63b6e1a0UL, 0x402718f45d72e672UL,
      0x40c5829dced69992UL, 0x48e3494a9b171bf5UL, 0x7fd81e9b4b52d0c9UL, 0x7ff0000000000000UL,
      0x7ff0000000000000UL, 0xbfd37d42af54b926UL, 0xc0183368cdb0b6d3UL, 0xfff0000000000000UL,
      0x7ff0000000000000UL, 0x3ff2cd9fc44e9e5dUL,
    ],
  ),
  (
    "cosh",
    @det.cosh,
    [
      0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL,
      0x3ff0000000000000UL, 0x3ff0147f40224b38UL, 0x3ff20ac1862ae8d0UL, 0x3ff531994ce525b9UL,
      0x3ff8b07551d9f551UL, 0x400412cc2a8d4e9eUL, 0x400e18fa0df2d9bcUL, 0x40272f147fee4000UL,
      0x40c5829dd053712eUL, 0x48e3494a9b171bf5UL, 0x7fd81e9b4b52d0c9UL, 0x7ff0000000000000UL,
      0x7ff0000000000000UL, 0x3ff0b9b4e0b6ec4cUL, 0x40188776e4b30aa3UL, 0x7ff0000000000000UL,
      0x7ff0000000000000UL, 0x3ff8b07551d9e0a3UL,
    ],
  ),
  (
    "tanh",
    @det.tanh,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb983d7795f413aUL, 0x3fdd9353d7568af3UL, 0x3fe4fc441fa6d6d6UL,
      0x3fe85efab514f394UL, 0x3fed594fdae482baUL, 0x3feed9505e1bc3d4UL, 0x3fefe175fa292810UL,
      0x3feffffffdc96f35UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL,
      0x3ff0000000000000UL, 0xbfd2a4dda7d914f9UL, 0xbfef9258260a71c2UL, 0xbff0000000000000UL,
      0x3ff0000000000000UL, 0x3fe85efab514e4ceUL,
    ],
  ),
  (
    "asinh",
    @det.asinh,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3aUL, 0x3fb98eb9e7e5fc3fUL, 0x3fdecc2caec5160aUL, 0x3fe7144779e3f0bbUL,
      0x3fec34366179d427UL, 0x3ff3bc04e847ec05UL, 0x3ff719218313d087UL, 0x3ffdcbf69f10006dUL,
      0x4007fc5c506d2bdbUL, 0x40153180a93d3c2aUL, 0x401d07e4a6c96603UL, 0x402d046ec97fa3ccUL,
      0x4049accd6e153de6UL, 0xbfd2ec4ea565fcc1UL, 0xbffa5b0f0be9dcf6UL, 0xc01e67530a363e15UL,
      0x7ff0000000000000UL, 0x3fec34366179bb46UL,
    ],
  ),
  (
    "acosh",
    @det.acosh,
    [
      0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x0000000000000000UL, 0x3ff05f23c6cbaf31UL, 0x3ff5124271980434UL, 0x3ffcfc02f90106c1UL,
      0x4007f21ed1ce05d4UL, 0x401531738dcbc626UL, 0x401d07e464213b9eUL, 0x402d046ec97fa2b3UL,
      0x4049accd6e153de6UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x7ff0000000000000UL, 0xfff8000000000000UL,
    ],
  ),
  (
    "atanh",
    @det.atanh,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee2308c3bUL, 0x3fb9af93cd234412UL, 0x3fe193ea7aad030aUL, 0x3ff0f2eb07023069UL,
      0x7ff0000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0xbfd3cf2b50617c96UL, 0x7ff8000000000000UL, 0x7ff8000000000000UL,
      0xfff8000000000000UL, 0x402c52fe24acee6dUL,
    ],
  ),
  (
    "exp",
    @det.exp,
    [
      0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL,
      0x3ff0000002af31dcUL, 0x3ff1aec7b35a00d4UL, 0x3ffa61298e1e069cUL, 0x40018bd669471caaUL,
      0x4005bf0a8b14576aUL, 0x40133dedc855935fUL, 0x401d8e64b8d4ddaeUL, 0x403724046eb09339UL,
      0x40d5829dcf950560UL, 0x48f3494a9b171bf5UL, 0x7fe81e9b4b52d0c9UL, 0x7ff0000000000000UL,
      0x7ff0000000000000UL, 0x3fe7b4c869c37c05UL, 0x3fb50385c094f425UL, 0x0000000000000000UL,
      0x7ff0000000000000UL, 0x4005bf0a8b143f80UL,
    ],
  ),
  (
    "exp2",
    @det.exp2,
    [
      0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL, 0x3ff0000000000000UL,
      0x3ff0000001dc53beUL, 0x3ff125fbee250664UL, 0x3ff6a09e667f3bcdUL, 0x3ffb93bbf8582e13UL,
      0x4000000000000000UL, 0x4007c3f73e5e9df5UL, 0x4010000000000000UL, 0x4021a6637e666f83UL,
      0x4090000000000000UL, 0x4630000000000000UL, 0x6c46a09e667f3bcdUL, 0x7ff0000000000000UL,
      0x7ff0000000000000UL, 0x3fe9fdf8bcce533eUL, 0x3fc6a09e667f3bcdUL, 0x0170000000000000UL,
      0x7ff0000000000000UL, 0x3fffffffffffe79dUL,
    ],
  ),
  (
    "exp_m1",
    @det.exp_m1,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee3fdb764UL, 0x3fbaec7b35a00d3aUL, 0x3fe4c2531c3c0d38UL, 0x3ff317acd28e3955UL,
      0x3ffb7e151628aed2UL, 0x400e7bdb90ab26beUL, 0x40198e64b8d4ddaeUL, 0x403624046eb09339UL,
      0x40d5825dcf950560UL, 0x48f3494a9b171bf5UL, 0x7fe81e9b4b52d0c9UL, 0x7ff0000000000000UL,
      0x7ff0000000000000UL, 0xbfd0966f2c7907f6UL, 0xbfed5f8f47ed617cUL, 0xbff0000000000000UL,
      0x7ff0000000000000UL, 0x3ffb7e1516287f01UL,
    ],
  ),
  (
    "ln",
    @det.ln,
    [
      0xfff0000000000000UL, 0xfff0000000000000UL, 0xc0874385446d71c3UL, 0xc085963447f87fb5UL,
      0xc0326bb1bbb55516UL, 0xc0026bb1bbb55515UL, 0xbfe62e42fefa39efUL, 0xbfceeb95b094c193UL,
      0x0000000000000000UL, 0x3fdce6bb25aa1315UL, 0x3fe62e42fefa39efUL, 0x3ff250d048e7a1bdUL,
      0x40026bb1bbb55516UL, 0x40126bb1bbb55516UL, 0x401a421c25960b33UL, 0x402ba18a998fffa0UL,
      0x40495414621954feUL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x7ff0000000000000UL, 0xbd719780000009acUL,
    ],
  ),
  (
    "ln_1p",
    @det.ln_1p,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x0000000000000001UL, 0x01a56e1fc2f8f359UL,
      0x3e45798ee0636111UL, 0x3fb8663f793c46c7UL, 0x3fd9f323ecbf984cUL, 0x3fe28c6c3a79fe29UL,
      0x3fe62e42fefa39efUL, 0x3fee3703db0ab11aUL, 0x3ff193ea7aad030aUL, 0x3ff6bcbed09f00afUL,
      0x40032ee3b77f374cUL, 0x401275e2271bba31UL, 0x401a438d5d20e4fdUL, 0x402ba18abb1dedc8UL,
      0x40495414621954feUL, 0xbfd6d3c324e13f4eUL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x7ff0000000000000UL, 0x3fe62e42fefa2858UL,
    ],
  ),
  (
    "log2",
    @det.log2,
    [
      0xfff0000000000000UL, 0xfff0000000000000UL, 0xc090c80000000000UL, 0xc08f24a09f1a8b89UL,
      0xc03a934f0979a371UL, 0xc00a934f0979a371UL, 0xbff0000000000000UL, 0xbfd64de32d9c8824UL,
      0x0000000000000000UL, 0x3fe4d90e6931bbeeUL, 0x3ff0000000000000UL, 0x3ffa6c873498ddf7UL,
      0x400a934f0979a371UL, 0x401a934f0979a371UL, 0x4022f0fa332f5313UL, 0x4033ee7b471b3a95UL,
      0x405245465683a05eUL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x7ff0000000000000UL, 0xbd79612d57843d22UL,
    ],
  ),
  (
    "log10",
    @det.log10,
    [
      0xfff0000000000000UL, 0xfff0000000000000UL, 0xc07434e6420f4374UL, 0xc072c00000000000UL,
      0xc020000000000000UL, 0xbff0000000000000UL, 0xbfd34413509f79ffUL, 0xbfbadb63b88d410dUL,
      0x0000000000000000UL, 0x3fc91a74c4f85377UL, 0x3fd34413509f79ffUL, 0x3fdfd14db31ba3bbUL,
      0x3ff0000000000000UL, 0x4000000000000000UL, 0x4006cec021bc86b2UL, 0x4018000000000000UL,
      0x4036000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x7ff0000000000000UL, 0xbd5e8f617be9ac75UL,
    ],
  ),
  (
    "cbrt",
    @det.cbrt,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x2990000000000000UL, 0x2b2bff2ee48e0530UL,
      0x3f61a62d511f2b53UL, 0x3fddb4c7760bcff3UL, 0x3fe965fea53d6e3dUL, 0x3fed8639fdcb60eaUL,
      0x3ff0000000000000UL, 0x3ff2996264e0e3feUL, 0x3ff428a2f98d728bUL, 0x3ff76ef7e73104b7UL,
      0x40013c484138704fUL, 0x401290fca9c761f8UL, 0x4021d68aacae304aUL, 0x4059000000000000UL,
      0x41748bd9ae67b4baUL, 0xbfe56bfea66ef78dUL, 0xbff5b7209557b0eeUL, 0xc024000000000000UL,
      0x7ff0000000000000UL, 0x3feffffffffff446UL,
    ],
  ),
  (
    "sqrt",
    @det.sqrt,
    [
      0x0000000000000000UL, 0x8000000000000000UL, 0x1e60000000000000UL, 0x20ca2fe76a3f9475UL,
      0x3f1a36e2eb1c432dUL, 0x3fd43d136248490fUL, 0x3fe6a09e667f3bcdUL, 0x3fec5bf891b4ef6aUL,
      0x3ff0000000000000UL, 0x3ff40d931ff62705UL, 0x3ff6a09e667f3bcdUL, 0x3ffc5bf891b4ef6aUL,
      0x40094c583ada5b53UL, 0x4024000000000000UL, 0x403aa2edcf8bddbcUL, 0x408f400000000000UL,
      0x42374876e8000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x7ff0000000000000UL, 0x3fefffffffffee68UL,
    ],
  ),
  (
    "powi2",
    x => @det.powi(x, 2),
    [
      0x0000000000000000UL, 0x0000000000000000UL, 0x0000000000000000UL, 0x0000000000000000UL,
      0x3c9cd2b297d889bdUL, 0x3f847ae147ae147cUL, 0x3fd0000000000000UL, 0x3fe3bd3cc9be45deUL,
      0x3ff0000000000000UL, 0x4003bd3cc9be45deUL, 0x4010000000000000UL, 0x4023bd3cc9be45deUL,
      0x4059000000000000UL, 0x40c3880000000000UL, 0x411eb97900000000UL, 0x426d1a94a2000000UL,
      0x4911efc659cf7d4cUL, 0x3fb70a3d70a3d70aUL, 0x4019000000000000UL, 0x412e848000000000UL,
      0x7ff0000000000000UL, 0x3fefffffffffb9a2UL,
    ],
  ),
]

///|
let binary_table : Array[(String, (Double, Double) -> Double, Array[UInt64])] = [
  (
    "atan2",
    @det.atan2,
    [
      0x3fe921fb54442d18UL, 0xc002d97c7f3321d2UL, 0x400921fb54442d18UL, 0xc00921fb54442d18UL,
      0x3fe4978fa3269ee1UL, 0x0000000000000000UL, 0x3ff5368c951e9cfdUL, 0x40046dc09ec29433UL,
      0xbfe2d0ead6066395UL, 0xbff5368c951e9cfdUL, 0x3fa09e170c5ddc6fUL, 0x3f40624dbc099a55UL,
      0x3ee4f93ef93fa94fUL, 0x3fe921fb54442d18UL, 0x3fe6d33a19bdb315UL, 0x3f8686ef76e2510cUL,
      0xbfd9e9bf3d20dc71UL, 0x400883034db83adaUL,
    ],
  ),
  (
    "powf",
    @det.powf,
    [
      0x3ff0000000000000UL, 0xbff0000000000000UL, 0x7ff0000000000000UL, 0xfff0000000000000UL,
      0x4054400000000000UL, 0x0000000000000000UL, 0x3ff6a09e667f3bcdUL, 0x3fc0000000000000UL,
      0xc020000000000000UL, 0xfff8000000000000UL, 0x7fe1ccf385ebc8a0UL, 0x0170000000000000UL,
      0x40d57fdd2fe62a3dUL, 0x7ff0000000000000UL, 0x403724046eb09338UL, 0x40caea4e6126bb95UL,
      0xc0a1160000000000UL, 0x4038c7eb2c93fcc8UL,
    ],
  ),
  (
    "hypot",
    @det.hypot,
    [
      0x3ff6a09e667f3bcdUL, 0x3ff6a09e667f3bcdUL, 0x3ff0000000000000UL, 0x3ff0000000000000UL,
      0x4014000000000000UL, 0x7e37e43c8800759cUL, 0x40007e0f66afed07UL, 0x400cd82b446159f3UL,
      0x400cd82b446159f3UL, 0x40007e0f66afed07UL, 0x40734298c28a5811UL, 0x408f400041893707UL,
      0x40f86a0000053e72UL, 0x7fe92c80954c51f5UL, 0x40109e0f1497b79cUL, 0x405900631ec589f6UL,
      0x401e768d399dc470UL, 0x40220deab0f36e03UL,
    ],
  ),
  (
    "log",
    @det.log,
    [
      0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL, 0xfff8000000000000UL,
      0x3fe95c01a39fbd68UL, 0xbff0000000000000UL, 0xbff0000000000000UL, 0xfff8000000000000UL,
      0xfff8000000000000UL, 0xfff8000000000000UL, 0x3fd9b7c06f23da99UL, 0xbfb9b019c0d4a2a9UL,
      0x3ee236f7e59690acUL, 0x3ff0000000000000UL, 0x3febf445fbb19fb3UL, 0x3f95316c0a18add6UL,
      0xfff8000000000000UL, 0xfff8000000000000UL,
    ],
  ),
  (
    "powi",
    (a, b) => @det.powi(a, b.to_int()),
    [
      0x3ff0000000000000UL, 0xbff0000000000000UL, 0x7ff0000000000000UL, 0xfff0000000000000UL,
      0x4054400000000000UL, 0x0000000000000000UL, 0x3ff0000000000000UL, 0x3fc0000000000000UL,
      0xc020000000000000UL, 0x3ff0000000000000UL, 0x7fe1ccf385ebc8a3UL, 0x0170000000000000UL,
      0x40d57fdd2fe5f8bdUL, 0x7ff0000000000000UL, 0x403415e5bf6fb105UL, 0x40caea4e6126bb8cUL,
      0xc0a1160000000000UL, 0x4038c7eb2c93fcc8UL,
    ],
  ),
]
