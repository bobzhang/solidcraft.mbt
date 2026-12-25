///|
/// Two triangles worked out edge by edge, with nothing left out.
fn plainly(a : Piece, b : Piece) -> Pair {
  let (p, q) = (a.at, b.at)
  let mut best = segment_triangle(p[0], p[1], q)
  for i in 0..<3 {
    best = nearer(best, segment_triangle(p[i], p[(i + 1) % 3], q))
    best = nearer(best, segment_triangle(q[i], q[(i + 1) % 3], p).turned())
  }
  best
}

///|
/// Pairs of triangles where rounding counts: one beside, on, through or level with the other, thin
/// ones, ones without an area, and far from the origin.
fn hard_pair(next : () -> Double, kind : Int32) -> (Piece, Piece) {
  let size = @det.exp(next() * 7.0)
  let away = if kind % 2 == 0 { 0.0 } else { size * 1.0e4 }
  let origin = @values.vec3(next() * away, next() * away, next() * away)
  let vec = (r : Double) => @values.vec3(next() * r, next() * r, next() * r)
  let tiny = size * @det.exp(-16.0 + next() * 14.0)
  let p0 = origin + vec(size)
  let p1 = p0 + vec(size)
  let p2 = match kind / 2 % 3 {
    0 => p0 + vec(size)
    // Thin, down to no area at all.
    1 => p0 + (p1 - p0).scale(next()) + vec(tiny)
    _ => p0 + (p1 - p0).scale(next())
  }
  let on = () => p0 + (p1 - p0).scale(next()) + (p2 - p0).scale(next())
  let n = cross(p1 - p0, p2 - p0)
  let long = dot(n, n).sqrt()
  let up = if long > 0.0 { n.scale(1.0 / long) } else { vec(1.0) }
  let q = match kind / 6 % 6 {
    // Anywhere.
    0 => [origin + vec(size), origin + vec(size), origin + vec(size)]
    // Nearly level, a little or a lot above.
    1 => {
      let h = up.scale(size * next())
      [on() + h + vec(tiny), on() + h + vec(tiny), on() + h + vec(tiny)]
    }
    2 => {
      let h = up.scale(tiny)
      [on() + h, on() + h, on() + h]
    }
    // In one plane.
    3 => [on(), on(), on()]
    // Sharing a corner or a side.
    4 => [p0, if next() > 0.0 { p1 } else { on() }, p0 + vec(size)]
    // Through it.
    _ => {
      let c = on()
      [c + vec(size), c - vec(size), c + vec(tiny)]
    }
  }
  (Piece::of([p0, p1, p2]), Piece::of(q))
}

///|
test "what is left out changes no distance and no point" {
  let mut seed = 20260521UL
  let next = () => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    (seed >> 11).to_double() / 9007199254740992.0 * 2.0 - 1.0
  }
  let mut beyond = 0
  for k in 0..<7200 {
    let (a, b) = hard_pair(next, k % 36)
    let whole = plainly(a, b)
    let short = pieces(a, b)
    guard whole.d == short.d && whole.p == short.p && whole.q == short.q else {
      fail("\{k}: \{whole.d} \{short.d}")
    }
    // A reach that the pair is within, by however little, doesn't leave it out.
    for
      reach in [
        whole.d,
        whole.d * (1.0 + 1.0e-12),
        whole.d * 1.001,
        whole.d * 2.0,
        1.0 / 0.0,
      ] {
      guard !surely_beyond(a, b, reach) && !surely_beyond(b, a, reach) else {
        fail("\{k}: left out at \{reach}, \{whole.d} away")
      }
    }
    if surely_beyond(a, b, whole.d * 0.5) {
      beyond += 1
    }
  }
  assert_true(beyond * 8 > 7200)
}
