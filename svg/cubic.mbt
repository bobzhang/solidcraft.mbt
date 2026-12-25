// Ported from solidcore-kernel/src/curve/hermite_curve.rs (`cubic_pieces`) and what
// nurbs/b_spline_curve/p3.rs (`assert_valid`) refuses of one cubic. The kernel finds the lowest speed and
// the smallest radius of curvature with its global solver, here they are roots of polynomials.

///|
/// The kernel's absolute tolerance (mm).
const ZONE : Double = 1.0e-5

///|
const NEAR_ZERO : Double = 1.0e-12

///|
/// The furthest a coordinate of the kernel may be.
const MAX_COORD : Double = 1.0e9

///|
#derive(Eq)
priv enum Standing {
  /// The model can't tell the curve from the line between its ends.
  Chord
  Curve
  /// The kernel's curve check refuses it.
  Refused
}

///|
type Cubic = (Vec2, Vec2, Vec2, Vec2)

///|
fn dot(a : Vec2, b : Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn cross(a : Vec2, b : Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
fn segment_distance(a : Vec2, b : Vec2, p : Vec2) -> Double {
  let chord = b - a
  let size = dot(chord, chord)
  let t = if size < NEAR_ZERO * NEAR_ZERO {
    0.0
  } else {
    dot(p - a, chord) / size
  }
  let t = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
  (a + chord.scale(t)).dist(p)
}

///|
/// A polynomial's value, its constant first.
fn value(poly : ArrayView[Double], t : Double) -> Double {
  let mut out = 0.0
  for i = poly.length() - 1; i >= 0; i = i - 1 {
    out = out * t + poly[i]
  }
  out
}

///|
/// Where a polynomial is 0 between 0 and 1, and where it only comes near: its turns too.
fn zeros(poly : ArrayView[Double]) -> Array[Double] {
  if poly.length() < 2 {
    return []
  }
  let slope = Array::makei(poly.length() - 1, i => {
    poly[i + 1] * (i + 1).to_double()
  })
  let turns = zeros(slope)
  let ends = [0.0, ..turns, 1.0]
  ends.sort()
  let out = turns.copy()
  for i in 1..<ends.length() {
    let mut lo = ends[i - 1]
    let mut hi = ends[i]
    let at_lo = value(poly, lo)
    if at_lo * value(poly, hi) < 0.0 {
      for _ in 0..<60 {
        let middle = (lo + hi) / 2.0
        if value(poly, middle) * at_lo > 0.0 {
          lo = middle
        } else {
          hi = middle
        }
      }
      out.push((lo + hi) / 2.0)
    }
  }
  out
}

///|
fn larger(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn smaller(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// The size of the box round the control points of the curve's two halves, or round its ends
/// when it is a line.
fn size_of(cubic : Cubic) -> Double {
  let (a, b, c, d) = cubic
  let near = NEAR_ZERO * (1.0 + larger(a.x.abs(), a.y.abs()))
  let chord = d - a
  let line = [1.0 / 3.0, 2.0 / 3.0]
    .iter()
    .all(t => {
      let s = 1.0 - t
      let p = a.scale(s * s * s) +
        b.scale(3.0 * s * s * t) +
        c.scale(3.0 * s * t * t) +
        d.scale(t * t * t)
      cross(p - a, chord).abs() <= near * chord.len()
    })
  if line && chord.len() > near {
    return chord.len()
  }
  let ((_, ab, abc, _), (_, bcd, cd, _)) = halves(cubic)
  let mut lo = a
  let mut hi = a
  for p in [ab, abc, bcd, cd, d] {
    lo = vec2(smaller(lo.x, p.x), smaller(lo.y, p.y))
    hi = vec2(larger(hi.x, p.x), larger(hi.y, p.y))
  }
  hi.dist(lo)
}

///|
fn standing(cubic : Cubic) -> Standing {
  let (a, b, c, d) = cubic
  if segment_distance(a, d, b) <= ZONE && segment_distance(a, d, c) <= ZONE {
    return Chord
  }
  let stops = (p : Vec2, q : Vec2) => {
    p.dist(q) <= NEAR_ZERO * (1.0 + larger(p.x.abs(), p.y.abs()))
  }
  if stops(a, b) || stops(d, c) {
    return Refused
  }
  let tolerance = size_of(cubic) / 10000.0
  // The derivative is e + f t + g t².
  let e = (b - a).scale(3.0)
  let f = (c - b - (b - a)).scale(6.0)
  let g = (d - c - (c - b).scale(2.0) + (b - a)).scale(3.0)
  // Its square, and its cross product with the second derivative.
  let speed = [
    dot(e, e),
    2.0 * dot(e, f),
    2.0 * dot(e, g) + dot(f, f),
    2.0 * dot(f, g),
    dot(g, g),
  ]
  let turn = [cross(e, f), 2.0 * cross(e, g), cross(f, g)]
  let slope = Array::makei(4, i => speed[i + 1] * (i + 1).to_double())
  let slowest = zeros(slope)
  for t in slowest {
    if t > 2.0 * NEAR_ZERO &&
      t < 1.0 - 2.0 * NEAR_ZERO &&
      value(speed, t) < tolerance * tolerance {
      return Refused
    }
  }
  // speed³ / turn is least where 3 speed²' turn = 2 speed² turn'.
  let least = Array::make(6, 0.0)
  for i, s in slope {
    for j, k in turn {
      least[i + j] += 3.0 * s * k
    }
  }
  for i, s in speed {
    least[i] -= 2.0 * s * turn[1]
    least[i + 1] -= 4.0 * s * turn[2]
  }
  for t in [0.0, 1.0, ..slowest, ..zeros(least)] {
    let v = larger(value(speed, t), 0.0).sqrt()
    if v < NEAR_ZERO || v * v * v < tolerance * value(turn, t).abs() {
      return Refused
    }
  }
  Curve
}

///|
fn halves(cubic : Cubic) -> (Cubic, Cubic) {
  let (a, b, c, d) = cubic
  let half = (p : Vec2, q : Vec2) => (p + q).scale(0.5)
  let (ab, bc, cd) = (half(a, b), half(b, c), half(c, d))
  let (abc, bcd) = (half(ab, bc), half(bc, cd))
  let middle = half(abc, bcd)
  ((a, ab, abc, middle), (middle, bcd, cd, d))
}

///|
/// Whether the curve runs forward along its chord all the way.
fn runs_forward(cubic : Cubic) -> Bool {
  let (a, b, c, d) = cubic
  let along = d - a
  let (b, c, d) = (dot(b - a, along), dot(c - a, along), dot(d - a, along))
  0.0 < b && b < c && c < d
}

///|
/// The curve as pieces the kernel keeps, in order: itself, or halved until each piece passes its
/// check or is a line. Itself, refused, when halving doesn't help.
fn pieces(cubic : Cubic) -> Array[(Cubic, Standing)] {
  let whole = standing(cubic)
  if whole != Refused {
    return [(cubic, whole)]
  }
  let out = []
  let (first, second) = halves(cubic)
  let left = [(second, 1), (first, 1)]
  while left.pop() is Some((piece, depth)) {
    let stands = standing(piece)
    match stands {
      Refused => {
        if depth >= 53 {
          return [(cubic, Refused)]
        }
        let (first, second) = halves(piece)
        left.push((second, depth + 1))
        left.push((first, depth + 1))
      }
      Chord if piece.0.dist(piece.3) <= ZONE || !runs_forward(piece) =>
        return [(cubic, Refused)]
      _ => out.push((piece, stands))
    }
  }
  out
}
