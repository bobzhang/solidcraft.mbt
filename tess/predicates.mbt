// The exact sign of the two predicates a Delaunay triangulation decides by (the original takes
// them from the crate `robust`): a floating-point filter, then exact expansion arithmetic.
// Method: J. R. Shewchuk, "Adaptive Precision Floating-Point Arithmetic and Fast Robust Geometric
// Predicates" (1997).

///|
/// Half a unit in the last place of 1.
const ULP : Double = 1.1102230246251565e-16

///|
/// 2²⁷ + 1, which splits a double into two halves.
const SPLITTER : Double = 134217729.0

///|
/// `a + b` as its rounding and what the rounding lost.
#inline
fn two_sum(a : Double, b : Double) -> (Double, Double) {
  let x = a + b
  let bv = x - a
  let av = x - bv
  (x, a - av + (b - bv))
}

///|
/// `a · b` as its rounding and what the rounding lost.
fn two_product(a : Double, b : Double) -> (Double, Double) {
  let x = a * b
  let c = SPLITTER * a
  let ah = c - (c - a)
  let al = a - ah
  let d = SPLITTER * b
  let bh = d - (d - b)
  let bl = b - bh
  (x, al * bl - (x - ah * bh - al * bh - ah * bl))
}

///|
/// A sum of doubles that do not overlap, least first, with no zeros: an exact
/// number. Its sign is its last term's.
type Expansion = Array[Double]

///|
fn exact_diff(a : Double, b : Double) -> Expansion {
  let (x, e) = two_sum(a, -b)
  let out = []
  if e != 0.0 {
    out.push(e)
  }
  if x != 0.0 {
    out.push(x)
  }
  out
}

///|
fn exact_sum(e : Expansion, f : Expansion) -> Expansion {
  if e.is_empty() {
    return f
  }
  if f.is_empty() {
    return e
  }
  // Merged by magnitude, then summed.
  let out = []
  let mut i = 0
  let mut j = 0
  let take = () => {
    if j >= f.length() || (i < e.length() && e[i].abs() < f[j].abs()) {
      i += 1
      e[i - 1]
    } else {
      j += 1
      f[j - 1]
    }
  }
  let mut q = take()
  for _ in 1..<(e.length() + f.length()) {
    let (s, t) = two_sum(q, take())
    if t != 0.0 {
      out.push(t)
    }
    q = s
  }
  if q != 0.0 {
    out.push(q)
  }
  out
}

///|
fn exact_scale(e : Expansion, b : Double) -> Expansion {
  let out = []
  if e.is_empty() || b == 0.0 {
    return out
  }
  let (first, t) = two_product(e[0], b)
  let mut q = first
  if t != 0.0 {
    out.push(t)
  }
  for i in 1..<e.length() {
    let (h, l) = two_product(e[i], b)
    let (s, t) = two_sum(q, l)
    if t != 0.0 {
      out.push(t)
    }
    let (s, t) = two_sum(h, s)
    if t != 0.0 {
      out.push(t)
    }
    q = s
  }
  if q != 0.0 {
    out.push(q)
  }
  out
}

///|
fn exact_product(e : Expansion, f : Expansion) -> Expansion {
  f.fold(init=[], (sum, b) => exact_sum(sum, exact_scale(e, b)))
}

///|
/// `a·d − b·c`.
fn exact_det2(
  a : Expansion,
  b : Expansion,
  c : Expansion,
  d : Expansion,
) -> Expansion {
  exact_sum(exact_product(a, d), exact_product(b, c).map(x => -x))
}

///|
fn exact_sign(e : Expansion) -> Double {
  match e.last() {
    Some(x) => x
    None => 0.0
  }
}

///|
/// Positive where `c` lies left of the line from `a` to `b`, negative where right,
/// zero on it.
fn orient(
  ax : Double,
  ay : Double,
  bx : Double,
  by : Double,
  cx : Double,
  cy : Double,
) -> Double {
  let left = (ax - cx) * (by - cy)
  let right = (ay - cy) * (bx - cx)
  let det = left - right
  let bound = (3.0 + 16.0 * ULP) * ULP * (left.abs() + right.abs())
  if det > bound || -det > bound {
    return det
  }
  if left == 0.0 &&
    right == 0.0 &&
    (ax == cx || by == cy) &&
    (ay == cy || bx == cx) {
    return 0.0
  }
  exact_sign(
    exact_det2(
      exact_diff(ax, cx),
      exact_diff(ay, cy),
      exact_diff(bx, cx),
      exact_diff(by, cy),
    ),
  )
}

///|
/// A number as two doubles that do not overlap.
#valtype
priv struct Twice {
  hi : Double
  lo : Double
}

///|
#inline
fn two_diff(a : Double, b : Double) -> Twice {
  let x = a - b
  let bv = a - x
  let av = x + bv
  { hi: x, lo: a - av + (bv - b), }
}

///|
#inline
fn Twice::plus(self : Twice, other : Twice, sign : Double) -> Twice {
  let b = sign * other.hi
  let x = self.hi + b
  let bv = x - self.hi
  let av = x - bv
  let e = self.hi - av + (b - bv) + (self.lo + sign * other.lo)
  let hi = x + e
  { hi, lo: e - (hi - x), }
}

///|
#inline
fn Twice::times(self : Twice, other : Twice) -> Twice {
  let a = self.hi
  let b = other.hi
  let x = a * b
  let c = SPLITTER * a
  let ah = c - (c - a)
  let al = a - ah
  let d = SPLITTER * b
  let bh = d - (d - b)
  let bl = b - bh
  let e = al * bl -
    (x - ah * bh - al * bh - ah * bl) +
    (a * other.lo + self.lo * b)
  let hi = x + e
  { hi, lo: e - (hi - x), }
}

///|
/// The share of the predicate's permanent within which `in_circle_twice` may have the
/// wrong sign: each of its two dozen operations rounds by some 2⁻¹⁰² of its terms, and
/// this is 2⁻⁹⁰.
const TWICE_BOUND : Double = 8.077935669463161e-28

///|
/// The predicate's determinant in twice the digits.
fn in_circle_twice(
  ax : Twice,
  ay : Twice,
  bx : Twice,
  by : Twice,
  cx : Twice,
  cy : Twice,
) -> Double {
  let lift = (x : Twice, y : Twice) => x.times(x).plus(y.times(y), 1.0)
  let det2 = (a : Twice, b : Twice, c : Twice, d : Twice) => {
    a.times(d).plus(b.times(c), -1.0)
  }
  det2(bx, by, cx, cy)
  .times(lift(ax, ay))
  .plus(det2(cx, cy, ax, ay).times(lift(bx, by)), 1.0)
  .plus(det2(ax, ay, bx, by).times(lift(cx, cy)), 1.0).hi
}

///|
/// Positive where `d` lies strictly inside the circle through `a`, `b`, `c`
/// (counter-clockwise), negative outside, zero on it.
fn in_circle(
  ax : Double,
  ay : Double,
  bx : Double,
  by : Double,
  cx : Double,
  cy : Double,
  dx : Double,
  dy : Double,
) -> Double {
  let adx = ax - dx
  let bdx = bx - dx
  let cdx = cx - dx
  let ady = ay - dy
  let bdy = by - dy
  let cdy = cy - dy
  let bc = bdx * cdy
  let cb = cdx * bdy
  let ca = cdx * ady
  let ac = adx * cdy
  let ab = adx * bdy
  let ba = bdx * ady
  let al = adx * adx + ady * ady
  let bl = bdx * bdx + bdy * bdy
  let cl = cdx * cdx + cdy * cdy
  let det = al * (bc - cb) + bl * (ca - ac) + cl * (ab - ba)
  let permanent = (bc.abs() + cb.abs()) * al +
    (ca.abs() + ac.abs()) * bl +
    (ab.abs() + ba.abs()) * cl
  let bound = (10.0 + 96.0 * ULP) * ULP * permanent
  if det > bound || -det > bound {
    return det
  }
  if permanent == 0.0 {
    return 0.0
  }
  // The corners of a rectangle along the axes.
  if (ax == bx && cx == dx && ay == dy && by == cy) ||
    (ax == dx && bx == cx && ay == by && cy == dy) {
    return 0.0
  }
  // Points on one circle but for their rounding: twice the digits tell most.
  let det = in_circle_twice(
    two_diff(ax, dx),
    two_diff(ay, dy),
    two_diff(bx, dx),
    two_diff(by, dy),
    two_diff(cx, dx),
    two_diff(cy, dy),
  )
  if det.abs() > TWICE_BOUND * permanent {
    return det
  }
  let ax = exact_diff(ax, dx)
  let ay = exact_diff(ay, dy)
  let bx = exact_diff(bx, dx)
  let by = exact_diff(by, dy)
  let cx = exact_diff(cx, dx)
  let cy = exact_diff(cy, dy)
  let lift = (x : Expansion, y : Expansion) => {
    exact_sum(exact_product(x, x), exact_product(y, y))
  }
  let a = exact_product(exact_det2(bx, by, cx, cy), lift(ax, ay))
  let b = exact_product(exact_det2(cx, cy, ax, ay), lift(bx, by))
  let c = exact_product(exact_det2(ax, ay, bx, by), lift(cx, cy))
  exact_sign(exact_sum(exact_sum(a, b), c))
}
