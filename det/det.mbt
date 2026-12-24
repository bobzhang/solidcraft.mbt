// The transcendental functions, called through one package.
//
// The rest of the kernel calls these instead of `@math`, whose js backend
// uses the engine's `Math.*` and whose other backends are free to change
// variant: two machines must build the same design to the same bits. The
// original calls the Rust `libm` crate (0.2.16), a port of musl's libm, most
// of it FreeBSD's msun; these are the same algorithms, in plain IEEE 754
// `Double` arithmetic and integer operations only. `cbrt` is correctly
// rounded, as the crate's is, and `atan2` is the original's own (atan2.mbt).
//
// `det_bits_test.mbt` checks the original's pinned table of results, bit for
// bit. NaN results compare as NaN, not by payload: wasm does not fix those.
//
// `sqrt`, `abs`, `floor`, `ceil`, `round`, `trunc`, `min`, `max` stay core's:
// they are exact or correctly rounded everywhere.

///|
/// The correctly rounded IEEE 754 square root.
pub fn sqrt(x : Double) -> Double {
  x.sqrt()
}

///|
/// `x^n` for an integer `n`: see `@numerics.powi`.
pub fn powi(x : Double, n : Int32) -> Double {
  @numerics.powi(x, n)
}

///|
/// The logarithm of `x` to `base`: `ln x / ln base`.
pub fn log(x : Double, base : Double) -> Double {
  ln(x) / ln(base)
}
