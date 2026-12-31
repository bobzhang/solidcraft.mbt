// New in this port, not ported: walls drafted under a rim of rounds that meet over the edges
// between the walls. Cut level, the body is a rectangle at every height, so its volume is one
// integral over the height.

///|
/// How far a wall drafted by the slope `t` from its foot, with a round of radius `r` to the top at
/// `high`, comes in at height `z`; and where the round begins.
fn comes_in(
  t : Double,
  r : Double,
  high : Double,
) -> ((Double) -> Double, Double) {
  let low = high - r
  let q = (1.0 + t * t).sqrt()
  let start = low + r * t / q
  (
    z => {
      if z <= start {
        t * z
      } else {
        let h = r * r - (z - low) * (z - low)
        t * low + r * q - (if h > 0.0 { h.sqrt() } else { 0.0 })
      }
    },
    start,
  )
}

///|
/// The integral of `f` from `a` to `b`, near which it may go like a root.
fn up_to(a : Double, b : Double, f : (Double) -> Double) -> Double {
  let n = 400
  let mut sum = 0.0
  for i in 0..<=n {
    let u = i.to_double() / n.to_double()
    let k = if i == 0 || i == n { 1.0 } else if i % 2 == 1 { 4.0 } else { 2.0 }
    sum += k * f(b - (b - a) * u * u) * 2.0 * u * (b - a)
  }
  sum / (3.0 * n.to_double())
}

///|
test "a wall drafted under a rim of rounds" {
  let (long, wide, high, r) = (54.0, 35.0, 23.0, 3.8)
  let b = block((0.0, 0.0, 0.0), (long, wide, high))
  let b = rounded(
    b,
    [
      at3(27.0, 0.0, high),
      at3(long, 17.5, high),
      at3(27.0, wide, high),
      at3(0.0, 17.5, high),
    ],
    r,
  )
  let (still, low) = comes_in(0.0, r, high)
  for degrees in [5.0, -4.0] {
    let a = degrees * PI / 180.0
    let (lean, start) = comes_in(@det.tan(a), r, high)
    let level = (z : Double) => {
      (long - still(z) - lean(z)) * (wide - 2.0 * still(z))
    }
    let (first, second) = if low < start { (low, start) } else { (start, low) }
    let v = up_to(0.0, first, level) +
      up_to(first, second, level) +
      up_to(second, high, level)
    check(leaned(b, [(long, 17.5, 11.0)], 0.0, a), v, counts=(10, 22, 14))
  }
}
