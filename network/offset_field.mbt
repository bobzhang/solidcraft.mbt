// solidcore/crates/solidcore-kernel/src/nurbs/offset_field.rs: a displacement over a spline surface's
// parameter box, kept apart from the surface it was made on, so that an edit made once is applied
// again to the surface after it changed. New in this port: a net is raised and refined in one step,
// read off its blossoms (the original raises it, then inserts knots: the same net but for
// rounding), and a lock is the number of rows it holds.

///|
/// How far, relative to the coordinates, a point of a still side may read off where it was.
const SIDE_ROUNDING : Double = 1.0e-12

///|
/// Two knots this close on one box are one knot.
const FIELD_KNOT_TOL : Double = 1.0e-12

///|
/// Why a field is not made or not applied, in the kernel's words.
#derive(Eq, @debug.Debug)
pub(all) suberror FieldError {
  FieldInvalid(String)
  /// What this port does not take, though the kernel may.
  FieldUncovered(String)
}

///|
/// The rows held still along each side of a net's box: none, 1 to keep the side's curve (G0), 2 its
/// tangent planes too (G1), 3 its curvature (G2).
#derive(Eq, @debug.Debug)
pub(all) struct Locks {
  u_min : Int32
  u_max : Int32
  v_min : Int32
  v_max : Int32
}

///|
pub fn Locks::none() -> Locks {
  { u_min: 0, u_max: 0, v_min: 0, v_max: 0, }
}

///|
/// Whether point `at` of a net of `count` points lies in a held row.
pub fn Locks::holds(
  self : Locks,
  at : (Int32, Int32),
  count : (Int32, Int32),
) -> Bool {
  at.0 < self.u_min ||
  at.0 + self.u_max >= count.0 ||
  at.1 < self.v_min ||
  at.1 + self.v_max >= count.1
}

///|
/// A spline of displacements over `[0, 1] x [0, 1]`: `vectors[i][j]` for net point `(i, j)`.
#derive(Eq, @debug.Debug)
pub(all) struct OffsetField {
  degree : (Int32, Int32)
  knots : (Array[Double], Array[Double])
  vectors : Array[Array[@values.Vec3]]
}

///|
/// The knots mapped onto `[0, 1]`, the ends exactly 0 and 1.
fn normalised_knots(knots : Array[Double]) -> Array[Double]? {
  guard knots is [a, .., b] else { return None }
  let span = b - a
  if !(span.is_finite() && span > 0.0) {
    return None
  }
  Some(
    knots.map(k => {
      if k <= a {
        0.0
      } else if k >= b {
        1.0
      } else {
        (k - a) / span
      }
    }),
  )
}

///|
/// Knots on `[0, 1]` mapped onto `[a, b]`.
fn knots_over(knots : Array[Double], a : Double, b : Double) -> Array[Double] {
  knots.map(k => {
    if k <= 0.0 {
      a
    } else if k >= 1.0 {
      b
    } else {
      a + k * (b - a)
    }
  })
}

///|
/// The distinct knots with their multiplicities, those within `tol` of the one before counted as it.
fn knot_runs(knots : Array[Double], tol : Double) -> Array[(Double, Int32)] {
  let out : Array[(Double, Int32)] = []
  for k in knots {
    match out {
      [.., (value, count)] if (k - value).abs() <= tol =>
        out[out.length() - 1] = (value, count + 1)
      _ => out.push((k, 1))
    }
  }
  out
}

///|
/// The clamped knots of degree `to` that hold the splines of `a` (of degree `p`) and of `b` (of degree
/// `q`): each inner knot as often as either needs it once raised, by `a`'s value where both have it.
fn joined_knots(
  a : Array[Double],
  p : Int32,
  b : Array[Double],
  q : Int32,
  to : Int32,
  tol : Double,
) -> Array[Double] {
  let (first, last) = (a[0], a[a.length() - 1])
  let inner = (knots : Array[Double], degree : Int32) => {
    knot_runs(knots, tol)
    .filter(r => !((r.0 - first).abs() <= tol) && !((r.0 - last).abs() <= tol))
    .map(r => (r.0, r.1 + (to - degree)))
  }
  let runs = inner(a, p)
  for r in inner(b, q) {
    let mut own = false
    for k, o in runs {
      if (o.0 - r.0).abs() <= tol {
        runs[k] = (o.0, Int32::max(o.1, r.1))
        own = true
      }
    }
    if !own {
      runs.push(r)
    }
  }
  runs.sort_by((x, y) => x.0.compare(y.0))
  let out = Array::make(to + 1, first)
  for r in runs {
    for _ in 0..<r.1 {
      out.push(r.0)
    }
  }
  for _ in 0..<=to {
    out.push(last)
  }
  out
}

///|
/// How each control point of the clamped knots `to_knots` of degree `to` is made of those of `knots` of
/// degree `p` (`to` or one less), whose splines it holds: the first it takes and its weights.
fn raising(
  knots : Array[Double],
  p : Int32,
  to_knots : Array[Double],
  to : Int32,
) -> Array[(Int32, Array[Double])] {
  // the blossom of the span k at `args`, as weights of the points k - p ..= k
  let blossom = (k : Int32, args : Array[Double]) => {
    let d = Array::makei(p + 1, j => {
      Array::makei(p + 1, h => if h == j { 1.0 } else { 0.0 })
    })
    for r in 1..<=p {
      let x = args[r - 1]
      for j = p; j >= r; j = j - 1 {
        let t0 = knots[k - p + j]
        let t1 = knots[k + 1 + j - r]
        let f = (x - t0) / (t1 - t0)
        for h in 0..<=p {
          d[j][h] = (1.0 - f) * d[j - 1][h] + f * d[j][h]
        }
      }
    }
    d[p]
  }
  Array::makei(to_knots.length() - to - 1, i => {
    let args = Array::makei(to, r => to_knots[i + 1 + r])
    // a span the point bears on: the one nearest the middle of its own
    let spans = Array::makei(to + 1, r => i + r).filter(s => {
      to_knots[s] < to_knots[s + 1]
    })
    let s = spans[spans.length() / 2]
    let middle = to_knots[s] + 0.5 * (to_knots[s + 1] - to_knots[s])
    let mut k = p
    while k < knots.length() - p - 2 && knots[k + 1] <= middle {
      k += 1
    }
    if to == p {
      return (k - p, blossom(k, args))
    }
    // the raised blossom: the mean of the first's with each argument left out
    let sum = Array::make(p + 1, 0.0)
    for r in 0..<to {
      let rest = args.copy()
      rest.remove(r) |> ignore
      for h, w in blossom(k, rest) {
        sum[h] += w
      }
    }
    (k - p, sum.map(w => w / to.to_double()))
  })
}

///|
/// `raising` from one spline space to another that holds it: a degree at a time, then the knots.
fn raising_steps(
  from : Array[Double],
  p : Int32,
  to_knots : Array[Double],
  to : Int32,
) -> Array[Array[(Int32, Array[Double])]] {
  let out = []
  let mut have = from
  let mut degree = p
  while degree < to {
    let raised = []
    for r in knot_runs(have, 0.0) {
      for _ in 0..<=r.1 {
        raised.push(r.0)
      }
    }
    out.push(raising(have, degree, raised, degree + 1))
    have = raised
    degree += 1
  }
  if have != to_knots {
    out.push(raising(have, degree, to_knots, degree))
  }
  out
}

///|
/// Two curves of one box made compatible, exactly: the degree and the knots both have, and the control
/// points of each on them. Each is its degree, its clamped knots and its points.
pub fn compatible_rows(
  a : (Int32, Array[Double], Array[@values.Vec3]),
  b : (Int32, Array[Double], Array[@values.Vec3]),
) -> (Int32, Array[Double], Array[@values.Vec3], Array[@values.Vec3]) raise FieldError {
  for c in [a, b] {
    let runs = knot_runs(c.1, 0.0)
    if c.0 < 1 ||
      c.1.length() != c.2.length() + c.0 + 1 ||
      !ends_clamped(c.1, c.0) ||
      runs.length() < 2 ||
      runs[1:runs.length() - 1].any(r => r.1 > c.0) {
      raise FieldUncovered("a side on knots of another kind")
    }
  }
  let to = Int32::max(a.0, b.0)
  let knots = joined_knots(a.1, a.0, b.1, b.0, to, FIELD_KNOT_TOL)
  let onto = (c : (Int32, Array[Double], Array[@values.Vec3])) => {
    let mut points = c.2
    for parts in raising_steps(c.1, c.0, knots, to) {
      let was = points
      points = parts.map(part => {
        let mut q = v3(0.0, 0.0, 0.0)
        for h, w in part.1 {
          if w != 0.0 {
            q = q + was[part.0 + h].scale(w)
          }
        }
        q
      })
    }
    points
  }
  (to, knots, onto(a), onto(b))
}

///|
/// The net on other knots that hold it, of the degree `to` each way.
fn TensorNet::onto(
  self : TensorNet,
  to : (Int32, Int32),
  knots : (Array[Double], Array[Double]),
) -> TensorNet {
  let sum = (row : (Int32) -> @geom.HPoint, part : (Int32, Array[Double])) => {
    let mut q : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
    for h, w in part.1 {
      if w != 0.0 {
        q = q + row(part.0 + h).scale(w)
      }
    }
    q
  }
  let mut points = self.points
  for parts in raising_steps(self.knots.0, self.degree.0, knots.0, to.0) {
    let was = points
    points = parts.map(part => {
      Array::makei(was[0].length(), j => sum(h => was[h][j], part))
    })
  }
  for parts in raising_steps(self.knots.1, self.degree.1, knots.1, to.1) {
    points = points.map(row => parts.map(part => sum(h => row[h], part)))
  }
  { degree: to, knots, points, rational: self.rational, }
}

///|
/// The point of the net at `(u, v)`, read from the spans that end there at the far ends.
pub fn TensorNet::point_at(
  self : TensorNet,
  u : Double,
  v : Double,
) -> @values.Vec3? {
  let line = (k : Array[Double], p : Int32, t : Double) => {
    let count = k.length() - p - 1
    let (lo, hi) = (k[p], k[count])
    // a station summed up from the knot before may be a rounding past the end
    let slack = 1.0e-14 * (lo.abs() + hi.abs())
    if !(t >= lo - slack && t <= hi + slack) {
      return None
    }
    let t = if t < lo { lo } else if t > hi { hi } else { t }
    let mut s = p
    while s < count - 1 && k[s + 1] <= t {
      s += 1
    }
    let n = [1.0]
    for j in 1..<=p {
      let mut saved = 0.0
      for r in 0..<j {
        let (right, left) = (k[s + 1 + r] - t, t - k[s + 1 - j + r])
        let part = n[r] / (right + left)
        n[r] = saved + right * part
        saved = left * part
      }
      n.push(saved)
    }
    Some((s - p, n))
  }
  guard line(self.knots.0, self.degree.0, u) is Some((iu, bu)) &&
    line(self.knots.1, self.degree.1, v) is Some((iv, bv)) else {
    return None
  }
  let mut q : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
  for i, a in bu {
    for j, b in bv {
      q = q + self.points[iu + i][iv + j].scale(a * b)
    }
  }
  q.project()
}

///|
/// The parameters that decide whether two curves along one direction are one: the degree's number and
/// one more, evenly spread on each span.
fn deciding_stations(knots : Array[Double], degree : Int32) -> Array[Double] {
  let out = []
  for k in degree..<(knots.length() - degree - 1) {
    let (a, b) = (knots[k], knots[k + 1])
    if b > a {
      for s in 0..<=degree {
        out.push(a + (b - a) * s.to_double() / degree.to_double())
      }
    }
  }
  out
}

///|
/// Which sides of the box of `base` moved in `displaced`, the net `apply` made of it: at u's start, u's
/// end, v's start and v's end.
pub fn moved_sides(
  base : TensorNet,
  displaced : TensorNet,
) -> (Bool, Bool, Bool, Bool) raise FieldError {
  let su = deciding_stations(displaced.knots.0, displaced.degree.0)
  let sv = deciding_stations(displaced.knots.1, displaced.degree.1)
  guard su is [u0, .., u1] && sv is [v0, .., v1] else {
    raise FieldInvalid("a surface with an empty box")
  }
  let moved = (uvs : Array[(Double, Double)]) => {
    for uv in uvs {
      guard base.point_at(uv.0, uv.1) is Some(p) &&
        displaced.point_at(uv.0, uv.1) is Some(q) else {
        raise FieldInvalid("the surfaces are not on one box")
      }
      let scale = [p.x, p.y, p.z, q.x, q.y, q.z].fold(init=1.0, (m, c) => {
        fmax(m, c.abs())
      })
      let d = p - q
      if fmax(fmax(d.x.abs(), d.y.abs()), d.z.abs()) > SIDE_ROUNDING * scale {
        return true
      }
    }
    false
  }
  let a = moved(sv.map(v => (u0, v)))
  let b = moved(sv.map(v => (u1, v)))
  let c = moved(su.map(u => (u, v0)))
  let d = moved(su.map(u => (u, v1)))
  (a, b, c, d)
}

///|
/// The field of control points of `base` moved by `moves` (net index, displacement), every other still.
pub fn OffsetField::from_moves(
  base : TensorNet,
  moves : ArrayView[((Int32, Int32), @values.Vec3)],
  locks : Locks,
) -> OffsetField raise FieldError {
  let (rows, cols) = base.count()
  let vectors = Array::makei(rows, _ => Array::make(cols, v3(0.0, 0.0, 0.0)))
  for m in moves {
    let ((i, j), by) = m
    if !(by.x.is_finite() && by.y.is_finite() && by.z.is_finite()) {
      raise FieldInvalid("a move is not finite")
    }
    if i < 0 || j < 0 || i >= rows || j >= cols {
      raise FieldInvalid("a moved point is outside the net")
    }
    if locks.holds((i, j), (rows, cols)) {
      raise FieldInvalid("a moved point is held by a locked side")
    }
    vectors[i][j] = vectors[i][j] + by
  }
  guard normalised_knots(base.knots.0) is Some(u) else {
    raise FieldInvalid("the u knots span nothing")
  }
  guard normalised_knots(base.knots.1) is Some(v) else {
    raise FieldInvalid("the v knots span nothing")
  }
  { degree: base.degree, knots: (u, v), vectors, }
}

///|
/// Whether the field moves nothing.
pub fn OffsetField::is_zero(self : OffsetField) -> Bool {
  self.vectors.all(row => row.all(v => v.x == 0.0 && v.y == 0.0 && v.z == 0.0))
}

///|
/// The field's points along u and along v.
pub fn OffsetField::count(self : OffsetField) -> (Int32, Int32) {
  match self.vectors {
    [] => (0, 0)
    [first, ..] => (self.vectors.length(), first.length())
  }
}

///|
/// Whether the field is on `base`'s own net: its degrees, its counts and its knots.
pub fn OffsetField::on_net(self : OffsetField, base : TensorNet) -> Bool {
  let same = (a : Array[Double], b : Array[Double]) => {
    guard normalised_knots(b) is Some(b) else { return false }
    a.length() == b.length() &&
    Array::makei(a.length(), i => i).all(i => {
      (a[i] - b[i]).abs() <= FIELD_KNOT_TOL
    })
  }
  let (_, cols) = base.count()
  self.degree == base.degree &&
  self.vectors.length() == base.points.length() &&
  self.vectors.all(row => row.length() == cols) &&
  same(self.knots.0, base.knots.0) &&
  same(self.knots.1, base.knots.1)
}

///|
/// `base` displaced by the field over its own box: exactly `S(u, v) + D(u, v)`, on the knots of both at
/// the higher degree of both. A rational net takes the field only on the net it was made on, each
/// point moved and its weight kept.
pub fn OffsetField::apply(
  self : OffsetField,
  base : TensorNet,
) -> TensorNet raise FieldError {
  let on_net = self.on_net(base)
  if base.rational && !on_net {
    raise FieldInvalid(
      "a rational surface takes the field only on the net it was made on",
    )
  }
  let moved = (net : TensorNet, by : (Int32, Int32) -> @values.Vec3) => {
    ..net,
    points: net.points.mapi((i, row) => {
      row.mapi((j, c) => {
        let d = by(i, j)
        if c.w == 1.0 {
          ({ x: c.x + d.x, y: c.y + d.y, z: c.z + d.z, w: 1.0, } : @geom.HPoint)
        } else {
          let p = v3(c.x / c.w, c.y / c.w, c.z / c.w)
          @geom.HPoint::weighted(p + d, c.w)
        }
      })
    }),
  }
  if on_net {
    return moved(base, (i, j) => self.vectors[i][j])
  }
  let (rows, cols) = self.count()
  let fits = (k : Array[Double], n : Int32, p : Int32) => {
    n > p &&
    p >= 1 &&
    k.length() == n + p + 1 &&
    Array::makei(k.length() - 1, i => i).all(i => k[i] <= k[i + 1])
  }
  if rows == 0 ||
    cols == 0 ||
    self.vectors.any(row => row.length() != cols) ||
    !fits(self.knots.0, rows, self.degree.0) ||
    !fits(self.knots.1, cols, self.degree.1) {
    raise FieldInvalid("the field's net does not match its knots")
  }
  if !ends_clamped(self.knots.0, self.degree.0) ||
    !ends_clamped(self.knots.1, self.degree.1) {
    raise FieldUncovered("a field on knots that are not clamped")
  }
  let over = (k : Array[Double], own : Array[Double]) => {
    knots_over(k, own[0], own[own.length() - 1])
  }
  let field : TensorNet = {
    degree: self.degree,
    knots: (over(self.knots.0, base.knots.0), over(self.knots.1, base.knots.1)),
    points: self.vectors.map(r => r.map(d => @geom.HPoint::weighted(d, 1.0))),
    rational: false,
  }
  let to = (
    Int32::max(base.degree.0, field.degree.0),
    Int32::max(base.degree.1, field.degree.1),
  )
  let join = (
    a : Array[Double],
    p : Int32,
    b : Array[Double],
    q : Int32,
    to : Int32,
  ) => {
    let span = fmax((a[a.length() - 1] - a[0]).abs(), 1.0)
    joined_knots(a, p, b, q, to, FIELD_KNOT_TOL * span)
  }
  let knots = (
    join(base.knots.0, base.degree.0, field.knots.0, field.degree.0, to.0),
    join(base.knots.1, base.degree.1, field.knots.1, field.degree.1, to.1),
  )
  // an inner knot may repeat up to the degree: more would leave the surface in two
  let whole = (k : Array[Double], p : Int32) => {
    let runs = knot_runs(k, 0.0)
    runs.length() >= 2 && runs[1:runs.length() - 1].all(r => r.1 <= p)
  }
  if !(whole(field.knots.0, field.degree.0) &&
    whole(field.knots.1, field.degree.1) &&
    whole(base.knots.0, base.degree.0) &&
    whole(base.knots.1, base.degree.1) &&
    whole(knots.0, to.0) &&
    whole(knots.1, to.1)) {
    raise FieldUncovered("a field that tears at a knot")
  }
  let by = field.onto(to, knots)
  moved(base.onto(to, knots), (i, j) => by.points[i][j].xyz())
}
