// The tests of `bezier.rs`.

///|
fn space_spans() -> Array[@geom.SpaceBezier] {
  let v = @values.vec3
  let h = (x, y, z, w) => @geom.HPoint::weighted(v(x, y, z), w)
  [
    @geom.SpaceBezier::cubic(
      v(0.0, 0.0, 0.0),
      v(1.0, 2.0, 0.5),
      v(3.0, -1.0, 1.5),
      v(4.0, 0.25, -2.0),
    ).unwrap(),
    @geom.SpaceBezier::new([
      h(5.0, 0.0, 0.0, 1.0),
      h(5.0, 5.0, 1.0, 0.7071067811865476),
      h(0.0, 5.0, 2.0, 1.0),
    ]).unwrap(),
    @geom.SpaceBezier::new([
      h(0.0, 0.0, 0.0, 1.0),
      h(1.0, 3.0, 0.0, 2.5),
      h(2.0, -1.0, 4.0, 0.4),
      h(3.5, 2.0, 1.0, 1.3),
      h(5.0, 0.5, -1.0, 0.9),
      h(7.0, 1.0, 0.0, 1.0),
    ]).unwrap(),
  ]
}

///|
fn bits3(v : @values.Vec3) -> (UInt64, UInt64, UInt64) {
  (
    v.x.reinterpret_as_uint64(),
    v.y.reinterpret_as_uint64(),
    v.z.reinterpret_as_uint64(),
  )
}

///|
priv struct BezierPin {
  point : (UInt64, UInt64, UInt64)
  derivative : (UInt64, UInt64, UInt64)
  length : UInt64
  along : ((UInt64, UInt64, UInt64), (UInt64, UInt64, UInt64))
  polyline : (Int32, (UInt64, UInt64, UInt64))
  reversed : UInt64
  mapped : UInt64
}

///|
/// The results the original's adapter gave before its `SpaceBezier` moved, to the
/// bit: a cubic, a rational quarter-turn quadratic and a rational quintic (point,
/// derivative, length, the point and direction 0.4 of the way along, the polyline
/// within 0.01, the reversed and the mapped span's length).
test "results are the adapters to the bit" {
  let pins : Array[BezierPin] = [
    {
      point: (0x3ff1db22d0e56041, 0x3fe6645a1cac0830, 0x3fdccccccccccccb),
      derivative: (0x40110a3d70a3d70a, 0xbff670a3d70a3d72, 0xc00dfffffffffffd),
      length: 0x4017b81435d924ad,
      along: (
        (0x3fff1ca0b21c709c, 0x3fdb9dc9a3e22891, 0x3fe044646dca6369),
        (0x3fecf372ebaeefa3, 0xbfda21d7a54711ce, 0xbfbf1b14897b3d13),
      ),
      polyline: (
        22,
        (0x4047000000000000, 0x401bf745d1745d18, 0xbff0ba2e8ba2e8ba),
      ),
      reversed: 0x4017b81435d924ac,
      mapped: 0x40209baf609e473e,
    },
    {
      point: (0x4011f2903643232a, 0x4001a69415f77ee9, 0x3fe1678fbac0fa10),
      derivative: (0xc01cf120febef083, 0x400c7698c463fa2b, 0x400144f88d2d2bd7),
      length: 0x402036b51be673d0,
      along: (
        (0x40102b1b108af6eb, 0x40078b56c821e95c, 0x3fe8f74d526ffc6c),
        (0xbfe224013ec41747, 0x3fe8ea479d5b8bcf, 0x3fd138e9f1a6413c),
      ),
      polyline: (
        11,
        (0x4040260bfc78a2a1, 0x4042a60bfc78a2a0, 0x4028000000000000),
      ),
      reversed: 0x402036b51be673d0,
      mapped: 0x4021a449ff4a8caf,
    },
    {
      point: (0x3ff5c55f1f8575f5, 0x4000e1431f456cc7, 0x3fdd7247ea4fb6b8),
      derivative: (0x40206baa5c00c69a, 0xc000ff89da00061f, 0xc008dde69c46c2b6),
      length: 0x402193487af59ec3,
      along: (
        (0x4000244b301cef52, 0x3fff13318dfca0cf, 0x3fe4b222b65df636),
        (0x3fee41d5cd869fac, 0xbfd289ecda161905, 0x3fc30220becd32d3),
      ),
      polyline: (
        101,
        (0x4073257a94e9b557, 0x40632a1d05e37a7b, 0x403b56b9feae3faf),
      ),
      reversed: 0x402193487af59ec2,
      mapped: 0x4022fddef16ef2f4,
    },
  ]
  let spans = space_spans()
  assert_eq(spans.length(), pins.length())
  for i, s in spans {
    let pin = pins[i]
    let (ap, ad) = s.along(0.4).unwrap()
    let pl = s.polyline(0.01)
    let sum = pl.iter().fold(init=@values.vec3_zero, (a, p) => a + p)
    let m = s.mapped(p => @values.vec3(p.y + 1.0, -p.x, p.z * 2.0)).unwrap()
    assert_eq(bits3(s.point(0.3).unwrap()), pin.point)
    assert_eq(bits3(s.derivative(0.7).unwrap()), pin.derivative)
    assert_eq(s.length().unwrap().reinterpret_as_uint64(), pin.length)
    assert_eq((bits3(ap), bits3(ad)), pin.along)
    assert_eq((pl.length(), bits3(sum)), pin.polyline)
    assert_eq(
      s.reversed().length().unwrap().reinterpret_as_uint64(),
      pin.reversed,
    )
    assert_eq(m.length().unwrap().reinterpret_as_uint64(), pin.mapped)
  }
}

///|
/// New: what `new` refuses, and what a bad parameter gives (no panic).
test "a span refuses hostile control points and parameters" {
  let h = (x, w) => @geom.HPoint::weighted(@values.vec3(x, 0.0, 0.0), w)
  assert_eq(@geom.SpaceBezier::new([]), None)
  assert_eq(@geom.SpaceBezier::new([h(0.0, 1.0)]), None)
  assert_eq(@geom.SpaceBezier::new(Array::make(11, h(0.0, 1.0))), None)
  assert_eq(@geom.SpaceBezier::new([h(0.0, 1.0), h(1.0, 0.0)]), None)
  assert_eq(@geom.SpaceBezier::new([h(0.0, 1.0), h(nan, 1.0)]), None)
  assert_eq(@geom.bezier_point([], 0.5), @geom.hpoint_zero)
  let line = @geom.SpaceBezier::new([h(0.0, 1.0), h(2.0, 1.0)]).unwrap()
  assert_eq(line.point(nan), None)
  assert_eq(line.polyline(nan).length(), 1)
  assert_true((line.along(0.25).unwrap().0.x - 0.5).abs() < 1.0e-12)
  // A share that is not a number is never reached, so the bisection ends at 0.
  assert_true(line.along(nan).unwrap().0.x < 1.0e-12)
}
