// Ported in reduced form from solidcore-kernel's sweep of a section along a spline path:
// nurbs/srf_adv/p6.rs (`sweep_scale`), p5.rs (`skin_boundary_fit`), p4.rs
// (`create_b_vectors`, `rotation_rate_of_change`, `sweep_cross_tangent_crv`),
// crv_geom.rs (`approx_with_polyline`), crv_nurb.rs (`linear_segs`), srf_tool/p2.rs
// (`remove_one_knot`), p3.rs (`remove_knots_kept`), basis_basic.rs (`find_all_span_maxima`).
// Only what a closed section on an open path of degree 3 or more needs: no rails, no scale,
// cubic across the sections.

///|
/// How far the wall's stations may leave the path's chords; the original's `E`.
const SKIN_E : Double = 1.0e-5

///|
const SKIN_MAXPTS : Int32 = 1000

///|
const SKIN_KEPT : Double = 1.0e25

///|
/// One Bézier span of a path over `[from, to]`.
priv struct Span {
  from : Double
  to : Double
  net : Array[@geom.HPoint]
}

///|
fn mix(
  a : Double,
  p : @geom.HPoint,
  b : Double,
  q : @geom.HPoint,
) -> @geom.HPoint {
  {
    x: a * p.x + b * q.x,
    y: a * p.y + b * q.y,
    z: a * p.z + b * q.z,
    w: a * p.w + b * q.w,
  }
}

///|
/// The polynomial of control points `net` at `s` in [0, 1].
fn bezier_point(
  net : Array[@geom.HPoint],
  s : Double,
) -> @geom.HPoint raise DressError {
  let row = net.copy()
  for left = net.length() - 1; left > 0; left = left - 1 {
    for i in 0..<left {
      row[i] = mix(1.0 - s, row[i], s, row[i + 1])
    }
  }
  at(row, 0)
}

///|
/// The control points of the polynomial's derivative by `s`.
fn bezier_slope(net : Array[@geom.HPoint]) -> Array[@geom.HPoint] {
  let p = net.length() - 1
  Array::makei(if p > 0 { p } else { 0 }, i => {
    mix(p.to_double(), net[i + 1], -p.to_double(), net[i])
  })
}

///|
/// The point at `t`, and the first and second derivatives by `t`.
fn Span::derivs(
  self : Span,
  t : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let h = self.to - self.from
  let s = (t - self.from) / h
  let slope = bezier_slope(self.net)
  let bend = bezier_slope(slope)
  let a = bezier_point(self.net, s)
  let b = bezier_point(slope, s)
  let none : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
  let c = if bend.is_empty() { none } else { bezier_point(bend, s) }
  guard a.w > 0.0 else { raise Broken("a path weight of zero") }
  let p = v3(a.x / a.w, a.y / a.w, a.z / a.w)
  let d = (v3(b.x, b.y, b.z) - p.scale(b.w)).scale(1.0 / a.w)
  let e = (v3(c.x, c.y, c.z) - d.scale(2.0 * b.w) - p.scale(c.w)).scale(
    1.0 / a.w,
  )
  (p, d.scale(1.0 / h), e.scale(1.0 / (h * h)))
}

///|
/// The span holding `t`; at a joint the one that ends there.
fn span_of(spans : Array[Span], t : Double) -> Span raise DressError {
  let mut lo = 0
  let mut hi = spans.length() - 1
  while lo < hi {
    let m = (lo + hi) / 2
    if at(spans, m).to >= t {
      hi = m
    } else {
      lo = m + 1
    }
  }
  at(spans, lo)
}

///|
/// The parameters of a polyline within `tol` of the spans: each span halved until its control
/// points lie that near its chord.
fn chord_params(
  spans : Array[Span],
  tol : Double,
) -> Array[Double] raise DressError {
  let stack = spans.rev()
  let first = at(spans, 0)
  let params = [first.from]
  let mut last = point_of(at(first.net, 0))
  let mut splits = 0
  while stack.pop() is Some(span) {
    let bottom = stack.is_empty()
    let p = span.net.length() - 1
    let a = point_of(at(span.net, 0))
    let b = point_of(at(span.net, p))
    let along = b - a
    let length = along.len()
    let mut near = true
    if length > 1.0e-300 {
      let u = along.scale(1.0 / length)
      for i in 1..<p {
        let q = point_of(at(span.net, i)) - a
        let off = q - u.scale(u.dot(q))
        if off.dot(off) > tol * tol {
          near = false
          break
        }
      }
    } else {
      let q = point_of(at(span.net, (p + 1) / 2)) - a
      near = q.dot(q) < tol * tol
    }
    if near {
      let mut gap = (b - last).len()
      if bottom {
        if params.length() == 1 {
          gap = tol
        } else if gap <= 0.01 * tol {
          ignore(params.pop())
          gap = tol
        }
      }
      if gap > 0.01 * tol {
        params.push(span.to)
        last = b
      }
    } else {
      splits += 1
      guard splits <= 200000 else {
        raise NotCovered("a path of too many turns")
      }
      let row = span.net.copy()
      let left = [at(row, 0)]
      for k in 1..<=p {
        for i in 0..<=(p - k) {
          row[i] = mix(0.5, row[i], 0.5, row[i + 1])
        }
        left.push(row[0])
      }
      let m = 0.5 * (span.from + span.to)
      stack.push({ from: m, to: span.to, net: row, })
      stack.push({ from: span.from, to: m, net: left, })
    }
  }
  params
}

///|
/// Whether a span is a straight line, as the original splits a path into straight and curved
/// stretches: its control polygon turns by less than a degree at each point and keeps within
/// 1e-7 of its chord.
fn Span::is_straight(self : Span) -> Bool raise DressError {
  let points = self.net.map(point_of)
  let n = points.length()
  for i in 1..<(n - 1) {
    let a = at(points, i) - at(points, i - 1)
    let b = at(points, i + 1) - at(points, i)
    let size = a.len() * b.len()
    if size > 0.0 && a.dot(b) / size < 0.99985 {
      return false
    }
  }
  let from = at(points, 0)
  let along = at(points, n - 1) - from
  let length = along.len()
  guard length > 1.0e-7 else { return false }
  let u = along.scale(1.0 / length)
  points
  .iter()
  .all(p => {
    let q = p - from
    let s = q.dot(u)
    s >= -1.0e-7 && s <= length + 1.0e-7 && (q - u.scale(s)).len() <= 1.0e-7
  })
}

///|
/// One stretch of the path with the parameters of its stations.
priv struct Stretch {
  spans : Array[Span]
  straight : Bool
  params : Array[Double]
}

///|
fn Stretch::from(self : Stretch) -> Double raise DressError {
  at(self.spans, 0).from
}

///|
fn Stretch::to(self : Stretch) -> Double raise DressError {
  at(self.spans, self.spans.length() - 1).to
}

///|
/// The path cut where straight spans meet curved ones, with the stations of each stretch.
fn stretches(path : Array[Span]) -> Array[Stretch] raise DressError {
  let runs : Array[(Array[Span], Bool)] = []
  for s in path {
    let straight = s.is_straight()
    let mut goes_on = false
    if runs.last() is Some((list, before)) && before == straight {
      goes_on = !straight ||
        ({
          let a = at(list, 0)
          let whole : Span = {
            from: a.from,
            to: s.to,
            net: [at(a.net, 0), at(s.net, 0), at(s.net, s.net.length() - 1)],
          }
          whole.is_straight()
        })
    }
    if goes_on && runs.last() is Some((list, _)) {
      list.push(s)
    } else {
      runs.push(([s], straight))
    }
  }
  runs.map(run => {
    let (spans, straight) = run
    let mut tol = 0.5 * SKIN_E
    let mut found = chord_params(spans, tol)
    while found.length() > SKIN_MAXPTS + 1 {
      tol *= 10.0
      found = chord_params(spans, tol)
    }
    let kk = found.length() - 1
    let params = if kk >= 3 {
      found
    } else {
      guard kk > 0 else { raise NotCovered("a path of no length") }
      let nn = (3 - kk) / kk + 1
      let out = [at(found, 0)]
      for j in 1..<=kk {
        let t0 = at(found, j - 1)
        let t1 = at(found, j)
        let du = (t1 - t0) / (nn.to_double() + 1.0)
        for k in 1..<=nn {
          out.push(t0 + k.to_double() * du)
        }
        out.push(t1)
      }
      out
    }
    { spans, straight, params, }
  })
}

///|
/// A section's place on the path.
priv struct Station {
  t : Double
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
}

///|
/// The local point `c` carried to the station.
fn Station::carry(self : Station, c : @values.Vec3) -> @values.Vec3 {
  self.o + self.x.scale(c.x) + self.y.scale(c.y) + self.z.scale(c.z)
}

///|
/// The frames' z along the whole path by the projection normal method, at every station and at
/// points between them.
fn frame_chain(
  path : Array[Span],
  runs : Array[Stretch],
  z0 : @values.Vec3,
) -> (Array[Double], Array[@values.Vec3]) raise DressError {
  let tt = [at(at(runs, 0).params, 0)]
  for run in runs {
    let np = run.params.length() - 1
    let sub = if run.straight || np > SKIN_MAXPTS / 2 {
      0
    } else if np > SKIN_MAXPTS / 5 {
      1
    } else if np > SKIN_MAXPTS / 10 {
      2
    } else if np > SKIN_MAXPTS / 20 {
      3
    } else {
      4
    }
    for j in 1..<=np {
      let t0 = at(run.params, j - 1)
      let t1 = at(run.params, j)
      let du = (t1 - t0) / (sub.to_double() + 1.0)
      for k in 1..<=sub {
        tt.push(t0 + k.to_double() * du)
      }
      tt.push(t1)
    }
  }
  let zs = [unit_of(z0)]
  for i in 1..<tt.length() {
    let t = at(tt, i)
    let (_, d, _) = span_of(path, t).derivs(t)
    let tangent = unit_of(d)
    let before = at(zs, i - 1)
    zs.push(unit_of(before - tangent.scale(before.dot(tangent))))
  }
  (tt, zs)
}

///|
/// A closed section as one curve of Bézier spans of one degree: span `i` is over `[i, i + 1]`
/// split evenly among the spans of its segment.
priv struct Section {
  degree : Int32
  knots : Array[Double]
  net : Array[@geom.HPoint]
}

///|
/// The rate at which the frame turns with the path's parameter at a station: the derivatives of
/// its x, y and z.
fn frame_rate(
  span : Span,
  s : Station,
  dz : @values.Vec3?,
) -> (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let (_, t1, t2) = span.derivs(s.t)
  let mag = t1.len()
  guard mag > 0.0 else { raise NotCovered("a path that stands still") }
  let mag3 = mag * mag * mag
  let d12 = t1.dot(t2)
  let x = t1.scale(1.0 / mag)
  let dx = t2.scale(1.0 / mag) - t1.scale(d12 / mag3)
  let dz = match dz {
    Some(d) => d
    None => x.scale(-s.z.dot(dx))
  }
  (t1, dx, dz.cross(x) + s.z.cross(dx), dz)
}

///|
/// The control points of the wall's derivative along the path at a station, one per control
/// point of the section: the derivative sampled at the section's even parameters and carried by
/// one polynomial of the section's degree on each span.
fn cross_slopes(
  section : Section,
  rate : (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3),
) -> Array[@values.Vec3] raise DressError {
  let p = section.degree
  let spans = (section.net.length() - 1) / p
  // samples i / p of the Bernstein polynomials, inverted
  let rows : Array[Array[Double]] = []
  for i in 0..<=p {
    let s = i.to_double() / p.to_double()
    let row : Array[Double] = []
    let mut b = 1.0
    for j in 0..<=p {
      let mut v = b
      for _ in 0..<j {
        v *= s
      }
      for _ in 0..<(p - j) {
        v *= 1.0 - s
      }
      row.push(v)
      b = b * (p - j).to_double() / (j + 1).to_double()
    }
    rows.push(row)
  }
  let out : Array[@values.Vec3] = []
  for k in 0..<spans {
    let net = Array::makei(p + 1, i => section.net[k * p + i])
    let samples : Array[@values.Vec3] = []
    for i in 0..<=p {
      let c = point_of(bezier_point(net, i.to_double() / p.to_double()))
      samples.push(
        rate.0 + rate.1.scale(c.x) + rate.2.scale(c.y) + rate.3.scale(c.z),
      )
    }
    let solved = solve_dense(rows, samples)
    for i, q in solved {
      if i > 0 || k == 0 {
        out.push(q)
      }
    }
  }
  out
}

///|
/// A small linear system, by elimination with the largest pivot.
fn solve_dense(
  matrix : Array[Array[Double]],
  right : Array[@values.Vec3],
) -> Array[@values.Vec3] raise DressError {
  let a = matrix.map(r => r.copy())
  let b = right.copy()
  let n = b.length()
  for c in 0..<n {
    let mut best = c
    for r in c..<n {
      if at(at(a, r), c).abs() > at(at(a, best), c).abs() {
        best = r
      }
    }
    a.swap(c, best)
    b.swap(c, best)
    let pivot = at(at(a, c), c)
    guard pivot.abs() > 1.0e-14 else { raise Broken("a singular fit") }
    for r in (c + 1)..<n {
      let f = at(at(a, r), c) / pivot
      for k in c..<n {
        a[r][k] = a[r][k] - f * a[c][k]
      }
      b[r] = b[r] - b[c].scale(f)
    }
  }
  for c = n - 1; c >= 0; c = c - 1 {
    let mut s = b[c]
    for k in (c + 1)..<n {
      s = s - b[k].scale(a[c][k])
    }
    b[c] = s.scale(1.0 / a[c][c])
  }
  b
}

///|
/// A cubic net through sections: `net[i][j]` is point `i` along the path, `j` round the
/// section.
priv struct Skin {
  knots : Array[Double]
  net : Array[Array[@geom.HPoint]]
}

///|
/// The cubic wall through the sections with the derivatives `starts` and `ends` across the
/// first and the last, its knots thinned within the tolerance.
fn skin(
  rows : Array[Array[@geom.HPoint]],
  starts : Array[@geom.HPoint],
  ends : Array[@geom.HPoint],
) -> Skin raise DressError {
  let k = rows.length() - 1
  guard k >= 2 else { raise Broken("a wall of too few sections") }
  let across = at(rows, 0).length()
  // chord-length parameters, the mean over all columns
  let tl = Array::make(k + 1, 0.0)
  let mut count = 0
  let points = rows.map(r => r.map(point_of))
  for j in 0..<across {
    let steps : Array[Double] = []
    let mut sum = 0.0
    for i in 1..<=k {
      let d = (at(at(points, i - 1), j) - at(at(points, i), j)).len()
      steps.push(d)
      sum += d
    }
    if sum > 1.0e-7 {
      count += 1
      let mut d = 0.0
      for i in 1..<k {
        d += steps[i - 1]
        tl[i] = tl[i] + d / sum
      }
    }
  }
  guard count > 0 else { raise Broken("a wall of no length") }
  for i in 1..<k {
    tl[i] = tl[i] / count.to_double()
  }
  tl[k] = 1.0
  for i in 1..<=k {
    guard tl[i] > tl[i - 1] else { raise NotCovered("stations that coincide") }
  }
  // knots: each inner one the mean of three parameters
  let n = k + 2
  let knots = [0.0, 0.0, 0.0, 0.0]
  for i in 0..<(k - 1) {
    let mut sum = 0.0
    for j in i..<(i + 3) {
      sum += tl[j]
    }
    knots.push(sum / 3.0)
  }
  knots.append([1.0, 1.0, 1.0, 1.0])
  // the banded system: row i holds columns i - 3 ..= i + 3
  let band = Array::makei(n + 1, _ => Array::make(7, 0.0))
  band[0][3] = 1.0
  band[1][2] = -1.0
  band[1][3] = 1.0
  band[n - 1][3] = -1.0
  band[n - 1][4] = 1.0
  band[n][3] = 1.0
  for i in 2..<=k {
    let (first, values, _) = basis(knots, n + 1, tl[i - 1])
    for j, v in values {
      let c = first + j - i + 3
      guard c >= 0 && c < 7 else {
        guard v == 0.0 else { raise Broken("a section off its knots") }
        continue
      }
      band[i][c] = v
    }
  }
  let right : Array[Array[@geom.HPoint]] = []
  let f0 = (at(knots, 4) - at(knots, 1)) / 3.0
  let f1 = (at(knots, n + 3) - at(knots, n)) / 3.0
  let zero : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
  right.push(at(rows, 0).copy())
  right.push(starts.map(h => mix(f0, h, 0.0, zero)))
  for i in 1..<k {
    right.push(at(rows, i).copy())
  }
  right.push(ends.map(h => mix(f1, h, 0.0, zero)))
  right.push(at(rows, k).copy())
  for r in right {
    guard r.length() == across else { raise Broken("sections of unlike size") }
  }
  for c in 0..<=n {
    let pivot = band[c][3]
    guard pivot.abs() > 1.0e-14 else { raise Broken("a singular wall fit") }
    for r in (c + 1)..<(c + 4) {
      if r > n {
        break
      }
      let f = band[r][c - r + 3] / pivot
      if f == 0.0 {
        continue
      }
      for j in c..<(c + 4) {
        if j - r + 3 < 7 {
          band[r][j - r + 3] = band[r][j - r + 3] - f * band[c][j - c + 3]
        }
      }
      for j in 0..<across {
        right[r][j] = mix(1.0, right[r][j], -f, right[c][j])
      }
    }
  }
  for c = n; c >= 0; c = c - 1 {
    for j in 0..<across {
      let mut s = right[c][j]
      for m in (c + 1)..<(c + 4) {
        if m <= n && band[c][m - c + 3] != 0.0 {
          s = mix(1.0, s, -band[c][m - c + 3], right[m][j])
        }
      }
      right[c][j] = mix(1.0 / band[c][3], s, 0.0, zero)
    }
  }
  thinned({ knots, net: right, }, SKIN_E)
}

///|
/// How far a net moves when its knot `r` goes, at least `so_far`.
fn Skin::removal(
  self : Skin,
  r : Int32,
  so_far : Double,
) -> Double raise DressError {
  let k = self.knots
  let kr = at(k, r)
  let ki = at(k, r - 3)
  let al = (at(k, r + 1) - ki) / (kr - ki)
  let oma = 1.0 - al
  let kj = at(k, r + 3)
  let be = (kj - at(k, r - 1)) / (kj - kr)
  let omb = 1.0 - be
  let km = at(k, r - 2)
  let del = (kr - km) / (at(k, r + 2) - km)
  let omd = 1.0 - del
  let mut worst = so_far
  let (a, b, c, d, e) = (
    at(self.net, r - 4),
    at(self.net, r - 3),
    at(self.net, r - 2),
    at(self.net, r - 1),
    at(self.net, r),
  )
  for j in 0..<a.length() {
    let p = mix(al, at(b, j), oma, at(a, j))
    let q = mix(be, at(d, j), omb, at(e, j))
    let m = mix(del, q, omd, p)
    let g = at(c, j)
    let x = g.x - m.x
    let y = g.y - m.y
    let z = g.z - m.z
    let w = g.w - m.w
    let off = (x * x + y * y + z * z + w * w).sqrt()
    if off > worst {
      worst = off
    }
  }
  worst
}

///|
/// The wall without the knots whose going moves it less than `tol` in all, the least first.
fn thinned(skin : Skin, tol : Double) -> Skin raise DressError {
  let mut least = 1.0
  let mut reach = 0.0
  for i, row in skin.net {
    for j, h in row {
      least = if i == 0 && j == 0 { h.w } else { fmin(least, h.w) }
      reach = fmax(reach, point_of(h).len())
    }
  }
  guard least > 0.0 else { raise Broken("a wall weight of zero") }
  let tol = tol * least / (1.0 + reach)
  let knots = skin.knots.copy()
  let net = skin.net.map(r => r.copy())
  let work : Skin = { knots, net, }
  let bounds = Array::make(knots.length(), 0.0)
  for r in 4..<net.length() {
    bounds[r] = work.removal(r, -1.0)
  }
  let moved = Array::make(knots.length(), 0.0)
  let room = CubicBasis::new()
  while net.length() > 4 {
    let mut rd = 4
    for i in 5..<net.length() {
      if bounds[i] < bounds[rd] {
        rd = i
      }
    }
    let bound = bounds[rd]
    if bound >= SKIN_KEPT {
      break
    }
    let peak = span_maxima(knots, rd - 2, room)
    let mut goes = true
    for i in 0..<4 {
      if at(moved, rd - 2 + i) + at(peak, i) * bound > tol {
        goes = false
        break
      }
    }
    if !goes {
      bounds[rd] = SKIN_KEPT
      continue
    }
    for i in 0..<4 {
      moved[rd - 2 + i] = moved[rd - 2 + i] + peak[i] * bound
    }
    let kr = at(knots, rd)
    let ki = at(knots, rd - 3)
    let al = (at(knots, rd + 1) - ki) / (kr - ki)
    let kj = at(knots, rd + 3)
    let be = (kj - at(knots, rd - 1)) / (kj - kr)
    for j in 0..<at(net, 0).length() {
      net[rd - 3][j] = mix(al, net[rd - 3][j], 1.0 - al, net[rd - 4][j])
      net[rd - 1][j] = mix(be, net[rd - 1][j], 1.0 - be, net[rd][j])
    }
    ignore(net.remove(rd - 2))
    moved[rd - 1] = fmax(moved[rd - 1], moved[rd])
    ignore(moved.remove(rd))
    ignore(knots.remove(rd))
    ignore(bounds.remove(rd))
    if net.length() <= 4 {
      break
    }
    let low = if rd - 3 > 4 { rd - 3 } else { 4 }
    let high = if net.length() - 1 < rd + 2 { net.length() - 1 } else { rd + 2 }
    for i in low..<=high {
      if bounds[i] != SKIN_KEPT {
        bounds[i] = work.removal(i, bounds[i])
      }
    }
  }
  work
}

///|
/// Room to work out one cubic basis function in, used again and again.
priv struct CubicBasis {
  k : FixedArray[Double]
  n : FixedArray[Double]
  d : FixedArray[Double]
  e : FixedArray[Double]
}

///|
fn CubicBasis::new() -> CubicBasis {
  {
    k: FixedArray::make(5, 0.0),
    n: FixedArray::make(4, 0.0),
    d: FixedArray::make(4, 0.0),
    e: FixedArray::make(4, 0.0),
  }
}

///|
/// Takes the basis function over `knots[i ..= i + 4]`.
fn CubicBasis::over(
  self : CubicBasis,
  knots : Array[Double],
  i : Int32,
) -> Unit raise DressError {
  for j in 0..<5 {
    self.k[j] = at(knots, i + j)
  }
}

///|
fn ratio(a : Double, b : Double) -> Double {
  if b == 0.0 {
    0.0
  } else {
    a / b
  }
}

///|
/// The function at `t`; its first and second derivatives are left in `d` and `e`.
fn CubicBasis::at(self : CubicBasis, t : Double) -> Double {
  let { k, n, d, e, } = self
  for j in 0..<4 {
    n[j] = if (t >= k[j] && t < k[j + 1]) ||
      (t == k[4] && k[j] < t && k[j + 1] == t) {
      1.0
    } else {
      0.0
    }
    d[j] = 0.0
    e[j] = 0.0
  }
  for p in 1..<=3 {
    let q = p.to_double()
    // in place: entry j + 1 is still the last degree's when j is worked out
    for j in 0..<(4 - p) {
      let l = k[j + p] - k[j]
      let r = k[j + p + 1] - k[j + 1]
      let nn = ratio(t - k[j], l) * n[j] + ratio(k[j + p + 1] - t, r) * n[j + 1]
      let dd = q * (ratio(n[j], l) - ratio(n[j + 1], r))
      let ee = q * (ratio(d[j], l) - ratio(d[j + 1], r))
      n[j] = nn
      d[j] = dd
      e[j] = ee
    }
  }
  n[0]
}

///|
/// The largest value of the cubic B-spline `i` over each of its four spans, found to the
/// tolerance the original finds it to; 1 on each where it finds none.
fn span_maxima(
  knots : Array[Double],
  i : Int32,
  room : CubicBasis,
) -> Array[Double] raise DressError {
  let tol = 1.0e-5
  let none = [1.0, 1.0, 1.0, 1.0]
  room.over(knots, i)
  let ui = at(knots, i)
  let ue = at(knots, i + 4)
  let mut du = (ue - ui) / 30.0
  let mut ur = ui
  let mut ul = ui
  while ur < ue {
    ul = ur
    ur += du
    if ur > ue {
      ur = ue
    }
    ignore(room.at(ur))
    let d = room.d[0]
    if d < 0.0 {
      break
    }
    if ur == ul {
      return none
    }
  }
  let mut top : (Double, Double)? = None
  for _ in 0..<20 {
    let mut u0 = 0.5 * (ul + ur)
    for _ in 0..<20 {
      let n = room.at(u0)
      let d = room.d[0]
      let e = room.e[0]
      if d.abs() < tol && n > tol {
        top = Some((n, u0))
        break
      }
      if e == 0.0 {
        return none
      }
      u0 -= d / e
      if u0 <= ui || u0 >= ue {
        break
      }
    }
    if top is Some(_) {
      break
    }
    du = (ur - ul) / 10.0
    ur = ul
    for _ in 0..<10 {
      ul = ur
      ur += du
      ignore(room.at(ur))
      let d = room.d[0]
      if d < 0.0 {
        break
      }
    }
  }
  guard top is Some((most, u)) else { return none }
  let mut place = -1
  for k in 0..<4 {
    if u >= at(knots, i + k) && u < at(knots, i + k + 1) {
      place = k
      break
    }
  }
  if place < 0 {
    return none
  }
  let out : Array[Double] = []
  for k in 0..<4 {
    if k == place {
      out.push(most)
    } else {
      out.push(room.at(at(knots, if k < place { i + k + 1 } else { i + k })))
    }
  }
  out
}
