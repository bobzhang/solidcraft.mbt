///|
/// Four rows at a time or one, a band's factor is the same to the last bit: bands narrower
/// and wider than a block, sizes that four doesn't divide, and rows with zeros in them.
test "a band's factor by blocks has the same bits as row by row" {
  for shape in [(1, 0), (7, 3), (23, 5), (41, 9), (64, 17), (97, 30), (130, 61)] {
    let (n, bw) = shape
    let w = bw + 1
    let mut seed : UInt32 = 12345U + n.reinterpret_as_uint()
    let next = () => {
      seed = seed * 1664525U + 1013904223U
      (seed >> 8).to_double() / 16777216.0 - 0.5
    }
    let a = Array::make(n * w, 0.0)
    for r in 0..<n {
      for k in 0..<w {
        a[r * w + k] = if k == 0 {
          2.0 * w.to_double() + next()
        } else if r + k >= n || (r * 7 + k * 3) % 5 == 0 {
          0.0
        } else {
          next()
        }
      }
    }
    let one : Band = { n, bw, a: a.copy(), }
    let blocks : Band = { n, bw, a: a.copy(), }
    one.factor_alone()
    blocks.factor_blocks()
    for i, x in one.a {
      assert_eq(blocks.a[i].reinterpret_as_uint64(), x.reinterpret_as_uint64())
    }
  }
}
