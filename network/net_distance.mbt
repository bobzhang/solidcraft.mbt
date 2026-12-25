// solidcore/crates/solidcore-kernel/src/nurbs/srf_deviation.rs (`certified_distance`,
// `patch_points`, `certified_rational_distance`): a certified bound of how far apart two B-spline
// surfaces are at the same parameters. New in this port: the Bézier patches are read off the net
// by blossoms (de Boor's convex combinations) where the original inserts knots, so the rounding
// counted for the cutting is that of the blossoms. Left out: the kernel's cancel token.

///|
/// A clamped tensor B-spline surface by its net: `points[i][j]`, i along u, each `(w·x, w·y, w·z, w)`,
/// the weights all 1 where it isn't `rational`.
#derive(Eq, @debug.Debug)
pub(all) struct TensorNet {
  degree : (Int32, Int32)
  knots : (Array[Double], Array[Double])
  points : Array[Array[@geom.HPoint]]
  rational : Bool
}

///|
/// Why a refit or a bound was not made.
#derive(Eq, @debug.Debug)
pub(all) suberror RefitError {
  /// An argument it does not take, named.
  RefitInvalid(String)
  /// The bound is past the floating range, or weights can't be proved positive.
  BoundOverflows
}

///|
/// The most times a patch of a rational surface is quartered.
const RATIONAL_DEPTH : Int32 = 4

///|
/// The most quarterings of one bound.
const RATIONAL_SPLITS : Int32 = 4096

///|
const MIN_POSITIVE : Double = 2.2250738585072014e-308

///|
/// Whether the first and last `degree + 1` knots are each one value.
fn ends_clamped(knots : Array[Double], degree : Int32) -> Bool {
  let n = knots.length()
  if degree < 0 || n < degree + 1 {
    return false
  }
  for i in 1..<=degree {
    if knots[i] != knots[0] || knots[n - 1 - i] != knots[n - 1] {
      return false
    }
  }
  true
}

///|
fn check_net_as(s : TensorNet, rational : Bool) -> Unit raise {
  let (p, q) = s.degree
  let rows = s.points.length()
  let cols = match s.points {
    [first, ..] => first.length()
    [] => 0
  }
  let most = @nurbs.MAX_SPLINE_DEGREE
  if p < 1 ||
    p > most ||
    q < 1 ||
    q > most ||
    rows < 1 ||
    cols < 1 ||
    s.points.any(r => r.length() != cols) ||
    s.knots.0.length() != rows + p + 1 ||
    s.knots.1.length() != cols + q + 1 {
    raise RefitInvalid(
      "a degree of 0 or past the most, or knots that do not fit the net",
    )
  }
  if !s.points.all(r => {
      r.all(c => c.x.is_finite() && c.y.is_finite() && c.z.is_finite())
    }) ||
    !s.knots.0.all(k => k.is_finite()) ||
    !s.knots.1.all(k => k.is_finite()) {
    raise RefitInvalid("numbers not finite")
  }
  if rational {
    if !s.rational {
      raise RefitInvalid("a surface that is not rational")
    }
    if !s.points.all(r => r.all(c => c.w.is_finite() && c.w > 0.0)) {
      raise RefitInvalid("a weight that is not positive or not finite")
    }
  } else if s.rational {
    raise RefitInvalid("a rational surface")
  }
  if !ends_clamped(s.knots.0, p) || !ends_clamped(s.knots.1, q) {
    raise RefitInvalid("knots not clamped")
  }
}

///|
/// The breakpoints of two knot vectors on one domain, once each, rising.
fn joined_breaks(a : Array[Double], b : Array[Double]) -> Array[Double] {
  guard a is [lo, .., hi] else { return [] }
  let inner = [..a, ..b].filter(x => x > lo && x < hi)
  inner.sort_by(total_cmp)
  let out = [lo]
  for x in inner {
    if out[out.length() - 1] != x {
      out.push(x)
    }
  }
  out.push(hi)
  out
}

///|
/// The control points of the Bézier patches `certified_distance` cuts one surface into, for two
/// surfaces with knots `u` and `v` (each the pair's) at the higher of their degrees.
pub fn patch_points(
  u : (Array[Double], Array[Double]),
  v : (Array[Double], Array[Double]),
  degree : (Int32, Int32),
) -> Int64 {
  let spans = (k : (Array[Double], Array[Double])) => {
    (joined_breaks(k.0, k.1).length() - 1).to_int64()
  }
  spans(u) * (degree.0 + 1).to_int64() * spans(v) * (degree.1 + 1).to_int64()
}

///|
/// The control points of the Bézier piece on `[a, b]`, which lies in one span, raised to degree `to`:
/// how much each of the `p + 1` control points from `first` counts for each of them.
priv struct BezierPiece {
  first : Int32
  weights : Array[Array[Double]]
}

///|
fn BezierPiece::of(
  knots : Array[Double],
  p : Int32,
  a : Double,
  b : Double,
  to : Int32,
) -> BezierPiece raise {
  // the span that holds [a, b]
  let mut k = p
  let last = knots.length() - p - 2
  while k < last && knots[k + 1] <= a {
    k += 1
  }
  if !(knots[k] <= a && b <= knots[k + 1] && a < b) {
    raise internal("a piece past its span")
  }
  let mut rows = []
  for i in 0..<=p {
    // the blossom at `a` taken p - i times and `b` taken i times
    let d = Array::makei(p + 1, j => {
      Array::makei(p + 1, h => if h == j { 1.0 } else { 0.0 })
    })
    for r in 1..<=p {
      let x = if r <= p - i { a } else { b }
      for j = p; j >= r; j = j - 1 {
        let t0 = knots[k - p + j]
        let t1 = knots[k + 1 + j - r]
        let f = (x - t0) / (t1 - t0)
        for h in 0..<=p {
          d[j][h] = (1.0 - f) * d[j - 1][h] + f * d[j][h]
        }
      }
    }
    rows.push(d[p])
  }
  for q in p..<to {
    let n = (q + 1).to_double()
    let low = rows
    rows = Array::makei(q + 2, i => {
      let f = i.to_double() / n
      Array::makei(p + 1, h => {
        let below = if i > 0 { f * low[i - 1][h] } else { 0.0 }
        let above = if i <= q { (1.0 - f) * low[i][h] } else { 0.0 }
        below + above
      })
    })
  }
  { first: k - p, weights: rows, }
}

///|
/// The net's patch over a piece along u and one along v, one row of u after another.
fn TensorNet::patch(
  self : TensorNet,
  along_u : BezierPiece,
  along_v : BezierPiece,
) -> Array[@geom.HPoint] {
  let (p, q) = self.degree
  let part = Array::makei(p + 1, i => {
    let row = self.points[along_u.first + i]
    along_v.weights.map(w => {
      let mut sum : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
      for h in 0..<=q {
        sum = sum + row[along_v.first + h].scale(w[h])
      }
      sum
    })
  })
  let out = []
  for w in along_u.weights {
    for j in 0..<along_v.weights.length() {
      let mut sum : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
      for i in 0..<=p {
        sum = sum + part[i][j].scale(w[i])
      }
      out.push(sum)
    }
  }
  out
}

///|
/// How far a patch's numbers may be from the exact ones, for a net of `degree` whose largest number is
/// `size`, raised to `to`. A level of a blossom is `(1 - f) a + f b`: `f` is off by three roundings of
/// itself, which moves the point by at most that part of `2 size`, and three more round the sum, so
/// `γ_12` of `size` covers it; `degree` levels each way. The weights so made are applied as sums of
/// `degree + 1` products, and each raising is a level with five roundings.
fn cutting_error(
  degree : (Int32, Int32),
  to : (Int32, Int32),
  size : Double,
) -> Double {
  let p = degree.0 + degree.1
  gamma(12 * p + (p + 4) + 6 * (to.0 + to.1 - p) + 4) * size
}

///|
fn largest_coordinate(points : Array[Array[@geom.HPoint]]) -> Double {
  points.fold(init=0.0, (m, r) => {
    r.fold(init=m, (m, p) => {
      fmax(fmax(fmax(m, p.x.abs()), p.y.abs()), p.z.abs())
    })
  })
}

///|
/// An upper bound of the length of `(x, y, z)`, each one subtraction: `norm_up`.
fn norm_up(x : Double, y : Double, z : Double) -> Double raise {
  let s = fmax(fmax(x.abs(), y.abs()), z.abs())
  if !s.is_finite() || x.is_nan() || y.is_nan() || z.is_nan() {
    raise BoundOverflows
  }
  if s == 0.0 {
    return 0.0
  }
  let (a, b, c) = (x / s, y / s, z / s)
  let bound = s * (a * a + b * b + c * c).sqrt() * (1.0 + gamma(8)) + 2.0e-323
  if !bound.is_finite() {
    raise BoundOverflows
  }
  bound
}

///|
fn same_domain(a : TensorNet, b : TensorNet) -> Unit raise {
  let ends = (k : Array[Double]) => (k[0], k[k.length() - 1])
  if ends(a.knots.0) != ends(b.knots.0) || ends(a.knots.1) != ends(b.knots.1) {
    raise RefitInvalid("the surfaces are not on one domain")
  }
}

///|
/// The pieces of `s` along u and v over the breakpoints it shares with `o`, raised to `to`.
fn TensorNet::pieces(
  self : TensorNet,
  other : TensorNet,
  to : (Int32, Int32),
) -> (Array[BezierPiece], Array[BezierPiece]) raise {
  let along = (own : Array[Double], more : Array[Double], p : Int32, q : Int32) => {
    let breaks = joined_breaks(own, more)
    let out = []
    for i in 1..<breaks.length() {
      out.push(BezierPiece::of(own, p, breaks[i - 1], breaks[i], q))
    }
    out
  }
  (
    along(self.knots.0, other.knots.0, self.degree.0, to.0),
    along(self.knots.1, other.knots.1, self.degree.1, to.1),
  )
}

///|
fn[T] only_refit(make : () -> T raise) -> T raise RefitError {
  make() catch {
    RefitInvalid(why) => raise RefitInvalid(why)
    BoundOverflows => raise BoundOverflows
    Stop::Failed(why) => raise RefitInvalid(why)
    _ => raise RefitInvalid("the bound was not made")
  }
}

///|
/// A bound `d` with `|a(u, v) - b(u, v)| <= d` at every parameter of the surfaces' common domain, the
/// rounding of computing it included: the largest distance between the control points of their
/// Bézier patches of one pair of degrees.
pub fn certified_distance(
  a : TensorNet,
  b : TensorNet,
) -> Double raise RefitError {
  only_refit(() => {
    check_net_as(a, false)
    check_net_as(b, false)
    same_domain(a, b)
    // In the surfaces' own frame, so the rounding counted follows their size.
    let c = a.points[0][0]
    let moved_net = (s : TensorNet) => {
      ..s,
      points: s.points.map(r => {
        r.map(p => {
          let q : @geom.HPoint = {
            x: p.x - c.x,
            y: p.y - c.y,
            z: p.z - c.z,
            w: 1.0,
          }
          q
        })
      }),
    }
    let (a, b) = (moved_net(a), moved_net(b))
    let to = (a.degree.0.max(b.degree.0), a.degree.1.max(b.degree.1))
    let size = fmax(largest_coordinate(a.points), largest_coordinate(b.points))
    let moved = gamma(2) * size
    let err = cutting_error(a.degree, to, size) +
      cutting_error(b.degree, to, size)
    let (au, av) = a.pieces(b, to)
    let (bu, bv) = b.pieces(a, to)
    let mut largest = 0.0
    for i, pu in au {
      for j, pv in av {
        let x = a.patch(pu, pv)
        let y = b.patch(bu[i], bv[j])
        for k, p in x {
          let q = y[k]
          largest = fmax(largest, norm_up(p.x - q.x, p.y - q.y, p.z - q.z))
        }
      }
    }
    let bound = (largest + 2.0 * (err + 2.0 * moved)) * (1.0 + gamma(2))
    if !bound.is_finite() {
      raise BoundOverflows
    }
    bound
  })
}

///|
/// The longest point `N / W` of a piece, the rounding of both counted; `None` where a weight is not
/// proved positive.
fn hull_bound(n : Array[Bounded], w : Bounded) -> Double? raise {
  if !n.all(x => x.is_finite()) || !w.is_finite() {
    raise BoundOverflows
  }
  let e_n = n.fold(init=0.0, (m, x) => fmax(m, x.err))
  let mut largest = 0.0
  for i, pw in w.f.c {
    let least = pw - w.err
    if !gt(least, 0.0) {
      return None
    }
    let length = norm_up(n[0].f.c[i], n[1].f.c[i], n[2].f.c[i])
    largest = fmax(largest, (length + 2.0 * e_n) / least)
  }
  let bound = largest * (1.0 + gamma(4))
  if !bound.is_finite() {
    raise BoundOverflows
  }
  Some(bound)
}

///|
/// The bound of one piece: its hull's, or the largest of its quarters' where that is above `want` and
/// the caps allow.
fn piece_bound(
  n : Array[Bounded],
  w : Bounded,
  want : Double,
  depth : Int32,
  splits : Ref[Int32],
) -> Double raise {
  let here = hull_bound(n, w)
  let may_split = depth < RATIONAL_DEPTH && splits.val > 0
  match here {
    Some(b) if b <= want || !may_split => return b
    None if !may_split => raise BoundOverflows
    _ => ()
  }
  splits.val -= 1
  let mut worst = 0.0
  for way in [(false, false), (false, true), (true, false), (true, true)] {
    let quarter = n.map(x => x.quarter(way.0, way.1))
    let found = piece_bound(
      quarter,
      w.quarter(way.0, way.1),
      want,
      depth + 1,
      splits,
    ) catch {
      e =>
        match here {
          Some(b) => return b
          None => raise e
        }
    }
    worst = fmax(worst, found)
  }
  match here {
    Some(b) => fmin(b, worst)
    None => worst
  }
}

///|
/// As `certified_distance`, of a rational surface `r` from a polynomial one `p`: a patch whose bound is
/// above `want` is quartered while the caps allow.
pub fn certified_rational_distance(
  r : TensorNet,
  p : TensorNet,
  want : Double,
) -> Double raise RefitError {
  only_refit(() => {
    if want.is_nan() || want < 0.0 {
      raise RefitInvalid("a want negative or not a number")
    }
    check_net_as(r, true)
    check_net_as(p, false)
    same_domain(r, p)
    let c0 = r.points[0][0]
    let (cx, cy, cz) = (c0.x / c0.w, c0.y / c0.w, c0.z / c0.w)
    if !(cx.is_finite() && cy.is_finite() && cz.is_finite()) {
      raise BoundOverflows
    }
    let rm = {
      ..r,
      points: r.points.map(row => {
        row.map(q => {
          let m : @geom.HPoint = {
            x: @det.fma(-cx, q.w, q.x),
            y: @det.fma(-cy, q.w, q.y),
            z: @det.fma(-cz, q.w, q.z),
            w: q.w,
          }
          m
        })
      }),
    }
    let pm = {
      ..p,
      points: p.points.map(row => {
        row.map(q => {
          let m : @geom.HPoint = {
            x: q.x - cx,
            y: q.y - cy,
            z: q.z - cz,
            w: 1.0,
          }
          m
        })
      }),
    }
    let reach = largest_coordinate(rm.points)
    let span = largest_coordinate(pm.points)
    if !(reach.is_finite() && span.is_finite()) {
      raise BoundOverflows
    }
    let weight = rm.points.fold(init=0.0, (m, row) => {
      row.fold(init=m, (m, q) => fmax(m, q.w))
    })
    let r_cut = cutting_error(r.degree, r.degree, fmax(reach, weight))
    let p_cut = cutting_error(p.degree, p.degree, span)
    let e_a = gamma(1) * reach + r_cut + MIN_POSITIVE
    let e_w = r_cut + MIN_POSITIVE
    let e_q = gamma(1) * span + p_cut + MIN_POSITIVE
    let b = Binomials::new()
    let (pu, pv) = p.degree
    let ones : Bounded = {
      f: Bernstein2::new(pu, pv, Array::make((pu + 1) * (pv + 1), 1.0)),
      err: 0.0,
    }
    let splits = Ref(RATIONAL_SPLITS)
    let mut largest = 0.0
    let (ru, rv) = rm.pieces(pm, r.degree)
    let (qu, qv) = pm.pieces(rm, p.degree)
    for i, along_u in ru {
      for j, along_v in rv {
        let x = rm.patch(along_u, along_v)
        let y = pm.patch(qu[i], qv[j])
        let of_r = (c : Array[Double], err : Double) => {
          let f : Bounded = {
            f: Bernstein2::new(r.degree.0, r.degree.1, c),
            err,
          }
          f
        }
        let of_p = (c : Array[Double]) => {
          let f : Bounded = { f: Bernstein2::new(pu, pv, c), err: e_q, }
          f
        }
        let w = of_r(x.map(q => q.w), e_w)
        let n = [
          of_r(x.map(q => q.x), e_a).sub(of_p(y.map(q => q.x)).mul(w, b), b),
          of_r(x.map(q => q.y), e_a).sub(of_p(y.map(q => q.y)).mul(w, b), b),
          of_r(x.map(q => q.z), e_a).sub(of_p(y.map(q => q.z)).mul(w, b), b),
        ]
        largest = fmax(largest, piece_bound(n, w.mul(ones, b), want, 0, splits))
      }
    }
    if !largest.is_finite() {
      raise BoundOverflows
    }
    largest
  })
}
