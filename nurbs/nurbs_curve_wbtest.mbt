///|
/// A double-double number: `hi + lo` with `|lo|` at most half an ulp of `hi`,
/// about 106 bits. The reference the curves are checked against, independent of
/// the intervals.
priv struct Dd {
  hi : Double
  lo : Double
}

///|
fn two_sum(a : Double, b : Double) -> (Double, Double) {
  let s = a + b
  let v = s - a
  (s, a - (s - v) + (b - v))
}

///|
fn Dd::fast(a : Double, b : Double) -> Dd {
  let s = a + b
  { hi: s, lo: b - (s - a), }
}

///|
fn Dd::of(x : Double) -> Dd {
  { hi: x, lo: 0.0, }
}

///|
fn Dd::plus(self : Dd, o : Dd) -> Dd {
  let (s, e) = two_sum(self.hi, o.hi)
  let (t, f) = two_sum(self.lo, o.lo)
  let r = Dd::fast(s, e + t)
  Dd::fast(r.hi, r.lo + f)
}

///|
fn Dd::less(self : Dd, o : Dd) -> Dd {
  self.plus({ hi: -o.hi, lo: -o.lo, })
}

///|
fn Dd::times(self : Dd, o : Dd) -> Dd {
  let p = self.hi * o.hi
  let e = @det.fma(self.hi, o.hi, -p)
  Dd::fast(p, e + (self.hi * o.lo + self.lo * o.hi))
}

///|
fn Dd::over(self : Dd, o : Dd) -> Dd {
  let q1 = self.hi / o.hi
  let r = self.less(o.times(Dd::of(q1)))
  let q2 = r.hi / o.hi
  let r = r.less(o.times(Dd::of(q2)))
  Dd::fast(q1, q2).plus(Dd::of(r.hi / o.hi))
}

///|
fn Dd::val(self : Dd) -> Double {
  self.hi + self.lo
}

///|
/// A curve as given: degree, knots and exact homogeneous control points in
/// double-double.
priv struct Def {
  p : Int32
  knots : Array[Double]
  h : Array[Array[Dd]]
}

///|
/// The homogeneous points over Cartesian `pts` and, when given, their weights.
fn weighted(
  pts : Array[@values.Vec3],
  w : Array[Double]?,
) -> Array[@geom.HPoint] {
  pts.mapi((i, q) => {
    @geom.HPoint::weighted(
      q,
      match w {
        Some(w) => w[i]
        None => 1.0
      },
    )
  })
}

///|
fn Def::of(p : Int32, knots : Array[Double], ctrl : Array[@geom.HPoint]) -> Def {
  { p, knots, h: ctrl.map(q => [q.x, q.y, q.z, q.w].map(Dd::of)), }
}

///|
/// A curve over homogeneous points and its definition.
fn homogeneous(
  p : Int32,
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
) -> (NurbsCurve, Def) raise {
  (NurbsCurve::from_homogeneous(p, knots, ctrl), Def::of(p, knots, ctrl))
}

///|
/// A curve over Cartesian points and its definition.
fn cartesian(
  p : Int32,
  knots : Array[Double],
  pts : Array[@values.Vec3],
  w : Array[Double]?,
) -> (NurbsCurve, Def) raise {
  homogeneous(p, knots, weighted(pts, w))
}

///|
/// A piece's point at `t ∈ [0, 1]`, from its floating-point control points.
fn point(piece : CurvePiece, t : Double) -> @values.Vec3 {
  @geom.bezier_point(piece.ctrl(), t).project().unwrap()
}

///|
/// The exact curve's point at fraction `s` of `span`, by de Boor on its own knot
/// interval in double-double (knots taken relative to the first, which
/// double-double does exactly), both factors of each step from knot differences.
fn truth(def : Def, span : (Double, Double), s : Double) -> Array[Dd] {
  let p = def.p
  let kn = def.knots
  let mut at = def.h.length() - 1
  while !(kn[at] <= span.0 && kn[at] < kn[at + 1]) {
    at -= 1
  }
  let from = (x : Double) => Dd::of(x).less(Dd::of(kn[0]))
  let a = from(span.0)
  let b = from(span.1)
  let u = a.plus(Dd::of(s).times(b.less(a)))
  let d = Array::makei(p + 1, j => def.h[j + at - p])
  for r in 1..<(p + 1) {
    for j = p; j >= r; j = j - 1 {
      let i = j + at - p
      let lo = from(kn[i])
      let hi = from(kn[i + p + 1 - r])
      let den = hi.less(lo)
      let f = hi.less(u).over(den)
      let g = u.less(lo).over(den)
      let before = d[j - 1]
      d[j] = d[j].mapi((c, x) => before[c].times(f).plus(x.times(g)))
    }
  }
  let w = d[p][3]
  Array::makei(3, c => d[p][c].over(w))
}

///|
fn truth_point(def : Def, span : (Double, Double), s : Double) -> @values.Vec3 {
  let v = truth(def, span, s)
  @values.vec3(v[0].val(), v[1].val(), v[2].val())
}

///|
/// Whether the exact curve's point at fraction `t` of the piece lies in the
/// piece's enclosure there, evaluated in intervals.
fn encloses(def : Def, piece : CurvePiece, t : Double) -> Bool {
  let tt = Interval::point(t)
  let s = Interval::point(1.0).less(tt)
  let mut pts = piece.exact.copy()
  while pts.length() > 1 {
    let last = pts
    pts = Array::makei(last.length() - 1, i => last[i].blend(s, last[i + 1], tt))
  }
  let h = pts[0]
  let want = truth(def, piece.span(), t)
  for c, x in [h.x, h.y, h.z] {
    let held = x.over(h.w)
    let v = want[c].val()
    if !(@numerics.next_down(held.lo) <= v && v <= @numerics.next_up(held.hi)) {
      return false
    }
  }
  true
}

///|
/// The pieces' spans are the domain's in order, each piece holds the curve, and
/// its control points are close to the exact ones.
fn assert_pieces_trace(
  curve : NurbsCurve,
  def : Def,
  want : Int32,
) -> Array[CurvePiece] raise {
  let p = def.p
  let kn = def.knots
  let pieces = curve.pieces()
  let spans = []
  for i in p..<def.h.length() {
    if kn[i] < kn[i + 1] {
      spans.push((kn[i], kn[i + 1]))
    }
  }
  assert_eq(pieces.length(), want)
  assert_eq(pieces.map(b => b.span()), spans)
  for b in pieces {
    assert_eq(b.ctrl().length(), p + 1)
    for t in [0.0, 0.17, 0.5, 0.83, 1.0] {
      assert_true(encloses(def, b, t), msg="span from \{b.span().0} at \{t}")
      assert_true(
        point(b, t).dist(truth_point(def, b.span(), t)) < 1.0e-9,
        msg="span from \{b.span().0} at \{t}",
      )
    }
  }
  pieces
}

///|
fn plain(xy : Array[(Double, Double)]) -> Array[@values.Vec3] {
  xy.map(q => @values.vec3(q.0, q.1, 0.0))
}

///|
test "a curve splits into the bezier pieces of its own knots" {
  let ctrl = plain([
    (0.0, 0.0),
    (10.0, 6.0),
    (18.0, -4.0),
    (30.0, 9.0),
    (36.0, 1.0),
    (48.0, 5.0),
    (52.0, -2.0),
  ])
  // Uneven gaps, as a DXF from another program has them; a double inner knot; an
  // inner knot repeated `degree` times, where the points are already Bézier
  // points.
  for
    case in [
      ([0.0, 0.0, 0.0, 0.0, 0.1, 0.15, 0.6, 1.0, 1.0, 1.0, 1.0], 4),
      ([0.0, 0.0, 0.0, 0.0, 0.3, 0.3, 0.7, 1.0, 1.0, 1.0, 1.0], 3),
      ([0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.5, 1.0, 1.0, 1.0, 1.0], 2),
    ] {
    let (curve, def) = cartesian(3, case.0, ctrl, None)
    assert_pieces_trace(curve, def, case.1) |> ignore
  }
  // Rational, in space, at random.
  let rng = Lcg::{ state: 9355UL, }
  let rational = Array::makei(8, _ => {
    let q = rng.vec3(10.0)
    @geom.HPoint::weighted(q, 0.5 + rng.unit())
  })
  let (curve, def) = homogeneous(3, test_knots, rational)
  assert_pieces_trace(curve, def, 4) |> ignore
  // A long one: 5000 points, uneven knots, one piece per span.
  let long = plain(
    Array::makei(5000, i => (i.to_double(), @det.sin(i.to_double() / 7.0))),
  )
  let knots = Array::makei(5004, i => {
    @det.powf((i.max(3).min(5000) - 3).to_double(), 1.3)
  })
  assert_eq(cartesian(3, knots, long, None).0.pieces().length(), 4997)
}

///|
test "weighted quadratics trace circles exactly" {
  let h = 0.7071067811865476
  let c = [
    (1.0, 0.0),
    (1.0, 1.0),
    (0.0, 1.0),
    (-1.0, 1.0),
    (-1.0, 0.0),
    (-1.0, -1.0),
    (0.0, -1.0),
    (1.0, -1.0),
    (1.0, 0.0),
  ]
  let pts = plain(c.map(q => (10.0 * q.0, 10.0 * q.1)))
  let knots = [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0]
  let (curve, def) = cartesian(
    2,
    knots,
    pts,
    Some([1.0, h, 1.0, h, 1.0, h, 1.0, h, 1.0]),
  )
  for b in assert_pieces_trace(curve, def, 4) {
    for t in [0.0, 0.3, 0.6, 1.0] {
      assert_true((length3(point(b, t)) - 10.0).abs() < 1.0e-12)
    }
  }
}

///|
test "an unclamped curve is cut to its domain" {
  // A closed (periodic) cubic as DXF writes one: unclamped even knots; it doesn't
  // start or end on a control point, and ends where it starts.
  let ctrl = plain([
    (0.0, 0.0),
    (20.0, 0.0),
    (20.0, 20.0),
    (0.0, 20.0),
    (0.0, 0.0),
    (20.0, 0.0),
    (20.0, 20.0),
  ])
  let knots = Array::makei(11, i => i.to_double())
  let (curve, def) = cartesian(3, knots, ctrl, None)
  let pieces = assert_pieces_trace(curve, def, 4)
  let first = point(pieces[0], 0.0)
  let last = point(pieces[3], 1.0)
  assert_true(first.dist(last) < 1.0e-9 && ctrl.all(q => q.dist(first) > 1.0))
  // Degree 9 (a G4 blend's) unclamped: eight insertions at each end.
  let rng = Lcg::{ state: 9UL, }
  let nine = Array::makei(12, _ => {
    let x = rng.unit()
    let y = rng.unit()
    @values.vec3(x, y, 0.0).scale(10.0)
  })
  let knots = Array::makei(22, i => i.to_double())
  let (curve, def) = cartesian(9, knots, nine, None)
  assert_pieces_trace(curve, def, 3) |> ignore
}

///|
test "a curve that isnt one is not made" {
  let three = plain([(0.0, 0.0), (1.0, 1.0), (2.0, 0.0)])
  let clamped = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let nan = 0.0 / 0.0
  fn made(p, knots : Array[Double], pts, w) raise {
    NurbsCurve::from_homogeneous(p, knots, weighted(pts, w))
  }

  made(2, clamped, three, None) |> ignore
  for
    case in [
      (2, [0.0, 0.0, 0.0, 1.0, 1.0]),
      (2, [0.0, 0.0, 1.0, 0.5, 1.0, 1.0]),
      (2, [0.0, 0.0, 0.0, nan, 1.0, 1.0]),
      (2, Array::make(6, 0.0)),
      (0, clamped[:4].to_owned()),
      (3, [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0]),
      (MAX_SPLINE_DEGREE + 1, Array::make(21, 0.0)),
    ] {
    assert_true(refused(() => made(case.0, case.1, three, None)))
  }
  for
    w in [
      [1.0, 0.0, 1.0],
      [1.0, -1.0, 1.0],
      [1.0, @double.infinity, 1.0],
      [1.0, 1.0e-310, 1.0],
    ] {
    assert_true(refused(() => made(2, clamped, three, Some(w))))
  }
  assert_true(
    refused(() => {
      made(2, clamped, plain([(nan, 0.0), (1.0, 1.0), (2.0, 0.0)]), None)
    }),
  )
  assert_true(
    refused(() => {
      made(2, clamped, plain([(2.0e12, 0.0), (1.0, 1.0), (2.0, 0.0)]), None)
    }),
  )
  // A point times its weight past the largest number.
  assert_true(
    refused(() => {
      made(
        2,
        clamped,
        plain([(1.0e12, 0.0), (1.0, 1.0), (2.0, 0.0)]),
        Some([1.0e300, 1.0, 1.0]),
      )
    }),
  )
  // Weights all scaled alike are the same curve.
  let small = made(2, clamped, three, Some([1.0e-200, 3.0e-200, 1.0e-200]))
  let same = made(2, clamped, three, Some([1.0, 3.0, 1.0]))
  let a = small.pieces()[0]
  let b = same.pieces()[0]
  assert_true(point(a, 0.3).dist(point(b, 0.3)) < 1.0e-15)
  // A line through three points breaks at an inner knot repeated twice (past degree
  // 1), which is refused when the curve is made, not first when it is split.
  let four = plain([(0.0, 0.0), (1.0, 1.0), (2.0, 0.0), (3.0, 1.0)])
  made(1, [0.0, 0.0, 0.5, 1.0, 1.0], four[:3].to_owned(), None).pieces()
  |> ignore
  assert_true(
    refused(() => made(1, [0.0, 0.0, 0.5, 0.5, 1.0, 1.0], four, None)),
  )
  // A curve made has room to be clamped and split: knots just under the limit,
  // unclamped.
  let p = 3
  for len in [MAX_KNOTS - 2 * p, MAX_KNOTS - 2 * p + 1] {
    let knots = Array::makei(len, i => i.to_double())
    let pts = plain(Array::make(len - p - 1, (0.0, 0.0)))
    if len == MAX_KNOTS - 2 * p {
      made(p, knots, pts, None).pieces() |> ignore
    } else {
      assert_true(refused(() => made(p, knots, pts, None)))
    }
  }
}

///|
/// A knot inserted just short of the next, beside a weight of 10¹² and one of 1:
/// `1 − α`, α = (1.5 − 2⁻⁵²)/1.5, rounds 2⁻⁵²/1.5 to 2⁻⁵³, 25 % off, which moved the
/// piece's end by 8·10⁻⁴ mm. Both factors from knot differences, in intervals,
/// keep it on the curve.
test "a knot inserted beside a heavy weight keeps the piece on the curve" {
  let ub = 1.5 - @det.powi(2.0, -52)
  let pts = plain([(0.0, 0.0), (10.0, 20.0), (20.0, 0.0), (30.0, 10.0)])
  let (curve, def) = cartesian(
    2,
    [0.0, 0.0, 0.0, ub, 1.5, 1.5, 1.5],
    pts,
    Some([1.0, 1.0e12, 1.0, 1.0]),
  )
  let first = curve.pieces()[0]
  assert_eq(first.span(), (0.0, ub))
  for t in [0.5, 0.9, 1.0] {
    assert_true(encloses(def, first, t), msg="at \{t}")
    let off = point(first, t).dist(truth_point(def, first.span(), t))
    assert_true(off < 1.0e-9, msg="\{off} off the curve at \{t}")
  }
}

///|
/// A random curve, valid or not: degree 1 to 9 (now and then 16), clamped or not,
/// inner knots repeated up to and past the degree, knots offset far from zero with
/// tiny spans, weights up to 10⁸ apart, sizes from a micrometre to 100 km.
fn random_curve(rng : Lcg) -> (Int32, Array[Double], Array[@geom.HPoint]) {
  let p = if rng.unit() < 0.05 { 16 } else { 1 + (rng.unit() * 9.0).to_int() }
  let n = p + 1 + (rng.unit() * 12.0).to_int()
  let scale = @det.powf(10.0, -3.0 + rng.unit() * 11.0)
  let spread = @det.powf(10.0, rng.unit() * 8.0)
  let offset = if rng.unit() < 0.2 { 1.0e9 } else { 0.0 }
  let gap = if rng.unit() < 0.2 { 1.0e-6 } else { 1.0 }
  let knots = []
  let mut u = offset
  let clamped = rng.unit() < 0.6
  for i in 0..<(n + p + 1) {
    let inner = i > p && i < n
    let repeat = inner && rng.unit() < 0.25
    if !(clamped && (i <= p || i > n)) && !repeat && i > 0 {
      u += gap * (0.05 + rng.unit())
    }
    knots.push(u)
  }
  let ctrl = Array::makei(n, _ => {
    let w = @det.powf(spread, rng.unit() - 0.5)
    let x = rng.unit() - 0.5
    let y = rng.unit() - 0.5
    let z = if rng.unit() < 0.3 { rng.unit() } else { 0.0 }
    @geom.HPoint::weighted(@values.vec3(x, y, z).scale(scale), w)
  })
  (p, knots, ctrl)
}

///|
/// Thousands of random curves, valid and not: never a panic; a curve is either
/// refused with a reason or split into pieces that hold it, checked in
/// double-double. Enough of each happens for the test to mean something.
test "random curves are split into pieces that hold them or refused" {
  let rng = Lcg::{ state: 0x9355UL, }
  let mut made = 0
  let mut refused = 0
  for _ in 0..<3000 {
    let (p, knots, ctrl) = random_curve(rng)
    let pieces = NurbsCurve::from_homogeneous(p, knots, ctrl).pieces() catch {
      e => {
        assert_true(e.to_string() != "")
        refused += 1
        continue
      }
    }
    made += 1
    let def = Def::of(p, knots, ctrl)
    for piece in pieces {
      for t in [0.0, 0.5, 1.0] {
        assert_true(
          encloses(def, piece, t),
          msg="degree \{p}, span from \{piece.span().0}, at \{t}",
        )
      }
    }
  }
  assert_true(
    made > 1000 && refused > 100,
    msg="made \{made}, refused \{refused}",
  )
}
