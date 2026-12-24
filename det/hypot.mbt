// origin: musl src/math/hypot.c, as the Rust libm crate has it. See bits.mbt
// for musl's copyright notice.

///|
/// `x * x` as the rounded square and its error (Dekker).
fn square(x : Double) -> (Double, Double) {
  let (xh, xl) = split(x)
  let hi = x * x
  (hi, xh * xh - hi + 2.0 * xh * xl + xl * xl)
}

///|
/// `sqrt(x^2 + y^2)` without overflow or underflow in the squares.
pub fn hypot(x : Double, y : Double) -> Double {
  // arrange |x| >= |y| by their bits: a NaN is above infinity
  let ux = x.reinterpret_as_uint64() & 0x7FFF_FFFF_FFFF_FFFFUL
  let uy = y.reinterpret_as_uint64() & 0x7FFF_FFFF_FFFF_FFFFUL
  let (ux, uy) = if ux < uy { (uy, ux) } else { (ux, uy) }
  let ex = (ux >> 52).to_int()
  let ey = (uy >> 52).to_int()
  let x = ux.reinterpret_as_double()
  let y = uy.reinterpret_as_double()
  // hypot(inf, nan) == inf
  if ey == 0x7ff {
    return y
  }
  if ex == 0x7ff || uy == 0UL {
    return x
  }
  if ex - ey > 64 {
    return x + y
  }
  let (x, y, z) = if ex > 0x3ff + 510 {
    (x * 0x1.0p-700, y * 0x1.0p-700, 0x1.0p700)
  } else if ey < 0x3ff - 450 {
    (x * 0x1.0p700, y * 0x1.0p700, 0x1.0p-700)
  } else {
    (x, y, 1.0)
  }
  let (hx, lx) = square(x)
  let (hy, ly) = square(y)
  z * (ly + lx + hy + hx).sqrt()
}
