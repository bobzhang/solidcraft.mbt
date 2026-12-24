// A patch on a loop of three or four sides, meeting the faces beside it with G1 … G4 and passing
// through points: the inside of the Coons patch fitted by least squares. Ported from
// crates/geom/src/fill_iso.rs (`iso_fill` for `Layout::One`, `solve`, `least_squares`,
// `linkage_rows`, `knot_line_rows`, `energy`, `measure`, `corner_orders`, `corner_agreement`,
// `folds`, `crowned`), whose module comment derives each condition.

///|
/// Most spans of the fill's space each way.
const MAX_ISO_SPANS : Int32 = 64

///|
/// Most free control points of one solve.
const MAX_FREE_POINTS : Int32 = 6000

///|
/// Most a patch may move by rounding alone, as a part of its loop's size. Patches that agree with
/// the original's move by under 1e-8, those it doesn't give twice by over 2e-6.
const MAX_SHAKE : Double = 1.0e-7

///|
/// Weight of the weak rows in the tangent plane against the G1 rows.
const HERMITE_WEIGHT : Double = 0.05

///|
/// The share of a side, from a corner whose neighbours clash, whose stations are not held to the
/// angle tolerance.
const CLASH_SHARE : Double = 0.15

///|
/// The share of a side, from either corner, whose mismatches of order two and up don't count.
const CORNER_SHARE : Double = 0.1

///|
/// How many steps each way the check for folds samples.
const FOLD_SAMPLES : Int32 = 24

///|
let gauss_6 : ReadOnlyArray[(Double, Double)] = [
  (-0.932469514203152, 0.171324492379170),
  (-0.661209386466265, 0.360761573048139),
  (-0.238619186083197, 0.467913934572691),
  (0.238619186083197, 0.467913934572691),
  (0.661209386466265, 0.360761573048139),
  (0.932469514203152, 0.171324492379170),
]

///|
/// The face beside an edge at a point of it: its outward normal, the direction it would go on in
/// past the edge, and its jet where G2 or more is asked.
priv struct Across {
  normal : @values.Vec3
  leave : @values.Vec3
  jet : Jet?
}

///|
fn Across::order(self : Across) -> Int32 {
  match self.jet {
    Some(j) => j.order
    None => 1
  }
}

///|
/// The face's conditions at a parameter of an edge of the loop, `None` for G0.
type AcrossAt = (Int32, Double) -> Across? raise SurfacesError

///|
/// What a fill is asked for besides its boundary; angles in radians.
priv struct FillSpec {
  tol : Double
  angle_tol : Double
  crown : Double
  corner_turn : Double
  points : Array[@values.Vec3]
}

///|
/// A fill: its patch, the loop's sides (side k from corner k of the unit square on, round it
/// counter-clockwise).
priv struct Filled {
  patch : FillPatch
  sides : Array[Array[SidePiece]]
}

///|
priv struct Achieved {
  /// The largest angle by which the normal at a station held misses the neighbour's beyond the
  /// edge's own lean out of the neighbour's tangent plane.
  mut excess : Double
  /// By order 2 … 4: the largest jump across the edges.
  jumps : Array[Double]
  /// The farthest point from the fill.
  mut points : Double
  /// The same by the sides along u and along v.
  angle_by : Array[Double]
  jumps_by : Array[Array[Double]]
}

///|
/// One condition: `Σ along · P = value` over its terms' control points, and its weight.
priv struct FillRow {
  terms : Array[(Int32, @values.Vec3)]
  value : Double
  weight : Double
}

///|
priv struct Station {
  side : Int32
  t : Double
  across : Across
  /// The order asked here, those above `full` at `fade` of their weight.
  order : Int32
  full : Int32
  fade : Double
  /// How far the edge itself leans out of the neighbour's tangent plane.
  tilt : Double
  held : Bool
  clear : Bool
  /// What the weak rows ask of the derivative across: `w · c' = speed`, `t · c' = slide`.
  speed : Double
  slide : Double
}

///|
/// Where side `s` runs on the unit square.
fn side_uv(s : Int32) -> (@values.Vec2, @values.Vec2) {
  match s {
    0 => (v2(0.0, 0.0), v2(1.0, 0.0))
    1 => (v2(1.0, 0.0), v2(1.0, 1.0))
    2 => (v2(1.0, 1.0), v2(0.0, 1.0))
    _ => (v2(0.0, 1.0), v2(0.0, 0.0))
  }
}

///|
/// At fraction `t` of side `s`: the parameters, and the derivative across into the patch as its
/// orders along u and v and its sign.
fn station_on(s : Int32, t : Double) -> (@values.Vec2, (Int32, Int32), Double) {
  let (a, b) = side_uv(s)
  let uv = v2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
  let (across, sign) = match s {
    0 => ((0, 1), 1.0)
    1 => ((1, 0), -1.0)
    2 => ((0, 1), -1.0)
    _ => ((1, 0), 1.0)
  }
  (uv, across, sign)
}

///|
/// Stations along a side running in `space`.
fn station_count(space : @nurbs.Space) -> Int32 {
  ((breaks_of(space).length() - 1) * 6).max(3 * space.count()).max(12)
}

///|
/// How far a jump of order `k` turns the normal over half of `size`.
fn turn(jump : Double, k : Int32, size : Double) -> Double {
  jump * @det.powi(0.5 * size, k - 1) / fill_factorial(k - 1)
}

///|
/// To what order the neighbours before and after a corner of the loop agree there: 0 when no
/// surface is within `angle_tol` of both tangent planes, or their twists between the two edges
/// (run along `d0` and `d1`) differ.
fn corner_agreement(
  before : Across,
  after : Across,
  d0 : @values.Vec3,
  d1 : @values.Vec3,
  size : Double,
  angle_tol : Double,
) -> Int32 {
  let cos = before.normal.dot(after.normal)
  let n = d0.cross(d1)
  let l = n.len()
  let tangent = if l > 1.0e-12 && d0.dot(d1) < @det.cos(2.0 * angle_tol) {
    let corner = n.scale(1.0 / l)
    let least = @det.cos(angle_tol)
    before.normal.dot(corner).abs() >= least &&
    after.normal.dot(corner).abs() >= least
  } else {
    cos.abs() >= @det.cos(2.0 * angle_tol)
  }
  if !tangent {
    return 0
  }
  guard (before.jet, after.jet) is (Some(a), Some(b)) else { return 1 }
  // Heights along each one's own normal; along the other's they change sign with the order.
  let sign = if cos < 0.0 { -1.0 } else { 1.0 }
  let form = (x : Across, jet : Jet, m : Int32, d : @values.Vec3) => {
    let t = x.normal.cross(x.leave)
    jet.form(m, (d.dot(t), d.dot(x.leave)))
  }
  let twist = (x : Across, jet : Jet) => {
    match (form(x, jet, 2, d0 + d1), form(x, jet, 2, d0 - d1)) {
      (Some(p), Some(q)) => Some(0.25 * (p - q))
      _ => None
    }
  }
  match (twist(before, a), twist(after, b)) {
    (Some(x), Some(y)) if turn((x - sign * y).abs(), 2, size) <= angle_tol => ()
    _ => return 0
  }
  let mut agreed = 1
  for m in 2..<=a.order.min(b.order) {
    for d in [d0, d1] {
      match (form(before, a, m, d), form(after, b, m, d)) {
        (Some(x), Some(y)) if turn((x - sign * y).abs(), m, size) <= angle_tol =>
          ()
        _ => return agreed
      }
    }
    agreed = m
  }
  agreed
}

///|
/// To what order the neighbours agree at each corner (`k`: where side k starts), `None` for no
/// cap.
fn corner_orders(
  edges : Array[Form],
  sides : Array[Array[SidePiece]],
  across : AcrossAt,
  size : Double,
  angle_tol : Double,
) -> Array[Int32?] raise SurfacesError {
  let n = sides.length()
  let out = []
  for k in 0..<n {
    let before = at(sides, (k + n - 1) % n)
    let last = at(before, before.length() - 1)
    let first = at(at(sides, k), 0)
    let (end, start) = (last.range.1, first.range.0)
    let found = (
      across(last.edge, end),
      across(first.edge, start),
      at(edges, last.edge).tangent(end),
      at(edges, first.edge).tangent(start),
    )
    out.push(
      match found {
        (Some(x), Some(y), Some(d0), Some(d1)) =>
          Some(corner_agreement(x, y, d0, d1, size, angle_tol))
        _ => None
      },
    )
  }
  out
}

///|
/// The stations of every edge of the loop with a condition (`stations`, `Asked::near`).
fn FillPatch::stations(
  self : FillPatch,
  edges : Array[Form],
  sides : Array[Array[SidePiece]],
  across : AcrossAt,
  corners : Array[Int32?],
) -> Array[Station] raise SurfacesError {
  let out = []
  let n = sides.length()
  for side, pieces in sides {
    let whole = station_count(self.space(side % 2)).to_double()
    for sp in pieces {
      let (from, to) = sp.at
      let count = fmax((whole * (to - from)).ceil(), 2.0).to_int()
      for i in 0..<count {
        let x = (i.to_double() + 0.5) / count.to_double()
        let param = sp.range.0 + (sp.range.1 - sp.range.0) * x
        guard across(sp.edge, param) is Some(c) else { continue }
        let t = from + (to - from) * x
        let asked = c.order()
        // Near a corner whose neighbours agree to less than is asked, the orders above that are
        // not asked, then come back smoothly; where their tangent planes disagree the station is
        // not held to the angle tolerance either.
        let mut full = asked
        let mut fade = 1.0
        let mut held = true
        for
          end in [
            (at(corners, side), t),
            (at(corners, (side + 1) % n), 1.0 - t),
          ] {
          guard end.0 is Some(agreed) && agreed < asked else { continue }
          if end.1 >= 2.0 * CLASH_SHARE {
            continue
          }
          full = full.min(agreed)
          let y = fmin(fmax((end.1 - CLASH_SHARE) / CLASH_SHARE, 0.0), 1.0)
          fade = fmin(fade, y * y * (3.0 - 2.0 * y))
          if agreed == 0 && end.1 < CLASH_SHARE {
            held = false
          }
        }
        let order = if fade > 0.0 { asked } else { full }
        let order = if held && asked >= 1 { order.max(1) } else { order }
        let clear = t > CORNER_SHARE && t < 1.0 - CORNER_SHARE && full == asked
        // The Coons start's derivative across, turned about the edge into the neighbour's
        // tangent plane.
        let (uv, (du, dv), sign) = station_on(side, t)
        let d = self.eval(uv, du, dv).scale(sign)
        let slide = d.dot(c.normal.cross(c.leave))
        let speed = fmax(d.dot(d) - slide * slide, 0.0).sqrt()
        let tilt = match at(edges, sp.edge).tangent(param) {
          Some(d) => @det.asin(fmin(d.dot(c.normal).abs(), 1.0))
          None => 0.0
        }
        out.push({
          side,
          t,
          across: c,
          order,
          full,
          fade,
          tilt,
          held,
          clear,
          speed,
          slide,
        })
      }
    }
  }
  out
}

///|
/// The derivatives `c' … c⁽ⁿ⁾` of the patch's curve leaving a station across its edge.
fn FillPatch::linkage(
  self : FillPatch,
  s : Station,
  order : Int32,
) -> Array[@values.Vec3] raise SurfacesError {
  let (uv, (du, dv), sign) = station_on(s.side, s.t)
  let out = []
  for k in 1..<=order {
    out.push(self.eval(uv, k * du, k * dv).scale(@det.powi(sign, k)))
  }
  out
}

///|
fn FillPatch::terms(
  self : FillPatch,
  row : Array[FillTerm],
  dir : @values.Vec3,
) -> Array[(Int32, @values.Vec3)] {
  let cu = self.basis.u.count
  row.map(t => (t.i + cu * t.j, dir.scale(t.c)))
}

///|
/// The three rows `Σ terms · P = value`, one a coordinate.
fn FillPatch::each_axis(
  self : FillPatch,
  rows : Array[FillRow],
  row : Array[FillTerm],
  value : @values.Vec3,
) -> Unit {
  for
    axis in [
      (v3(1.0, 0.0, 0.0), value.x),
      (v3(0.0, 1.0, 0.0), value.y),
      (v3(0.0, 0.0, 1.0), value.z),
    ] {
    rows.push({ terms: self.terms(row, axis.0), value: axis.1, weight: 1.0, })
  }
}

///|
/// A station's rows, linearised about the patch as it stands.
fn FillPatch::linkage_rows(
  self : FillPatch,
  rows : Array[FillRow],
  s : Station,
  span : Double,
) -> Unit raise SurfacesError {
  let (uv, (du, dv), sign) = station_on(s.side, s.t)
  let n = s.across.normal
  let w = s.across.leave
  let t = n.cross(w)
  if s.order == 0 {
    return
  }
  let derivatives = []
  for k in 1..<=s.order {
    let sign = @det.powi(sign, k)
    derivatives.push(
      self.basis.row(uv, (k * du, k * dv)).map(x => { ..x, c: x.c * sign, }),
    )
  }
  let first = derivatives[0]
  rows.push({ terms: self.terms(first, n), value: 0.0, weight: 1.0, })
  rows.push({
    terms: self.terms(first, w),
    value: s.speed,
    weight: HERMITE_WEIGHT,
  })
  rows.push({
    terms: self.terms(first, t),
    value: s.slide,
    weight: HERMITE_WEIGHT,
  })
  guard s.across.jet is Some(jet) else { return }
  let x0 = self.linkage(s, jet.order).map(d => (d.dot(t), d.dot(w)))
  let targets = jet.linearised(x0)
  for k in 2..<=s.order {
    guard targets.get(k - 2) is Some(target) else { break }
    let terms = self.terms(derivatives[k - 1], n)
    let mut value = target.value
    for j in 0..<(k - 1) {
      let (gt, gw) = (target.grad[2 * j], target.grad[2 * j + 1])
      terms.append(
        self.terms(derivatives[j], (t.scale(gt) + w.scale(gw)).scale(-1.0)),
      )
      value -= gt * x0[j].0 + gw * x0[j].1
    }
    let fade = if k <= s.full { 1.0 } else { s.fade }
    rows.push({ terms, value, weight: fade * @det.powi(span, k - 1), })
  }
}

///|
/// Rows that keep the patch tangent continuous across its own knot lines where a side is only
/// continuous in its parameter.
fn FillPatch::knot_line_rows(
  self : FillPatch,
  angle_tol : Double,
) -> Array[FillRow] raise SurfacesError {
  let rows = []
  for d in 0..<2 {
    let space = self.space(d)
    let count = station_count(self.space(1 - d))
    for item in interior_knots(space) {
      let (x, m) = item
      if m < space.degree() {
        continue
      }
      let across = (t : Double, left : Bool) => {
        if d == 0 {
          self.basis.row(v2(x, t), (1, 0), left=(left, false))
        } else {
          self.basis.row(v2(t, x), (0, 1), left=(false, left))
        }
      }
      // How the two sides' speeds compare there, `None` where the side turns a corner.
      let ratio = (t : Double) => {
        let a = self.basis.apply(self.net, across(t, true))
        let b = self.basis.apply(self.net, across(t, false))
        let (la, lb) = (a.len(), b.len())
        if la > 0.0 && lb > 0.0 && a.dot(b) / (la * lb) >= @det.cos(angle_tol) {
          Some(lb / la)
        } else {
          None
        }
      }
      let (r0, r1) = match (ratio(0.0), ratio(1.0)) {
        (Some(a), Some(b)) => (a, b)
        (Some(a), None) | (None, Some(a)) if self.pole && d == 1 => (a, a)
        _ => continue
      }
      for i in 0..<count {
        let t = (i.to_double() + 0.5) / count.to_double()
        let r = r0 * (1.0 - t) + r1 * t
        let terms = across(t, false)
        for term in across(t, true) {
          terms.push({ ..term, c: -r * term.c, })
        }
        self.each_axis(rows, terms, v3(0.0, 0.0, 0.0))
      }
    }
  }
  rows
}

///|
/// The Gram matrices of a space's basis' derivatives of order 0 … `m`, each a dense `n × n`.
fn gram(s : FillAxis, m : Int32) -> Array[Array[Double]] raise SurfacesError {
  let n = s.count
  let g = Array::makei(m + 1, _ => Array::make(n * n, 0.0))
  let breaks = distinct(s.knots)
  for i in 1..<breaks.length() {
    let (lo, hi) = (breaks[i - 1], breaks[i])
    for node in gauss_6 {
      let t = 0.5 * (lo + hi) + 0.5 * (hi - lo) * node.0
      let weight = 0.5 * (hi - lo) * node.1
      for r in 0..<=m {
        let (first, values) = s.basis(t, r, false)
        for a, va in values {
          for c, vc in values {
            g[r][(first + a) * n + first + c] += weight * va * vc
          }
        }
      }
    }
  }
  g
}

///|
/// The fairing energy of order `m` between control points:
/// `∫∫ Σ_r C(m, r) |∂u^r ∂v^(m-r) S|²`.
fn FillPatch::energy_of(
  self : FillPatch,
  m : Int32,
) -> Array[(Int32, Int32, Double)] raise SurfacesError {
  let gu = gram(self.basis.u, m)
  let gv = gram(self.basis.v, m)
  let (cu, cv) = self.counts()
  let (pu, pv) = (self.basis.u.degree, self.basis.v.degree)
  let choose = Array::makei(m + 1, r => @nurbs.binomial(m, r))
  let out = []
  for j in 0..<cv {
    for l in (j - pv).max(0)..<(j + pv + 1).min(cv) {
      for i in 0..<cu {
        for k in (i - pu).max(0)..<(i + pu + 1).min(cu) {
          let mut e = 0.0
          for r in 0..<=m {
            e += choose[r] * gu[r][i * cu + k] * gv[m - r][j * cv + l]
          }
          if e != 0.0 {
            out.push((i + cu * j, k + cu * l, e))
          }
        }
      }
    }
  }
  out
}

///|
/// The patch's fairing energy for a fill asked G^(m-1): the thin plate and, past G1, that of
/// order `m`, each scaled to unit trace.
fn FillPatch::energy(
  self : FillPatch,
  m : Int32,
) -> Array[(Int32, Int32, Double)] raise SurfacesError {
  let thin = self.energy_of(2)
  if m <= 2 {
    return thin
  }
  let high = self.energy_of(m)
  let trace = (e : Array[(Int32, Int32, Double)]) => {
    let mut sum = 0.0
    for x in e {
      if x.0 == x.1 {
        sum += x.2
      }
    }
    sum
  }
  let (t2, tm) = (trace(thin), trace(high))
  if !(t2 > 0.0 && tm > 0.0) {
    return thin
  }
  let out = thin.map(x => (x.0, x.1, x.2 / t2))
  for x in high {
    out.push((x.0, x.1, x.2 / tm))
  }
  out
}

///|
/// Which unknown each control point is, `None` on the loop: numbered with the shorter way
/// fastest, which keeps the equations' band narrow.
fn FillPatch::slots(self : FillPatch) -> (Array[Int32?], Int32) {
  let (cu, cv) = self.counts()
  let slots : Array[Int32?] = Array::make(cu * cv, None)
  let (iu, iv) = ((cu - 2).max(0), (cv - 2).max(0))
  for j in 1..<(cv - 1) {
    for i in 1..<(cu - 1) {
      slots[i + cu * j] = Some(
        if iu <= iv {
          i - 1 + iu * (j - 1)
        } else {
          j - 1 + iv * (i - 1)
        },
      )
    }
  }
  (slots, iu * iv)
}

///|
/// The free points minimising the weighted rows' squares plus a vanishing multiple of the
/// energy, the loop's rows held. The points are taken as offsets from `origin`, a point of the
/// fill, so a fill far from the world's origin is the one near it moved.
fn FillPatch::least_squares(
  self : FillPatch,
  slots : Array[Int32?],
  unknowns : Int32,
  rows : Array[FillRow],
  energy : Array[(Int32, Int32, Double)],
  regularization : Double,
  origin : @values.Vec3,
) -> Unit raise SurfacesError {
  let mut wide = 0
  for r in rows {
    let mut lo = unknowns
    let mut hi = -1
    for t in r.terms {
      if at(slots, t.0) is Some(id) {
        lo = lo.min(id)
        hi = hi.max(id)
      }
    }
    if lo <= hi {
      wide = wide.max(3 * (hi - lo) + 2)
    }
  }
  for x in energy {
    if (at(slots, x.0), at(slots, x.1)) is (Some(a), Some(b)) {
      wide = wide.max(3 * (a - b).abs() + 2)
    }
  }
  let dim = 3 * unknowns
  let a = @nurbs.Normal::new(dim, wide) catch {
    e => raise NotCovered(e.to_string())
  }
  let b = Array::make(dim, 0.0)
  let mut condition_trace = 0.0
  for r in rows {
    let ids = []
    let mut known = 0.0
    for t in r.terms {
      let (flat, f) = t
      match slots[flat] {
        Some(id) => {
          if f.x != 0.0 {
            ids.push((3 * id, f.x))
          }
          if f.y != 0.0 {
            ids.push((3 * id + 1, f.y))
          }
          if f.z != 0.0 {
            ids.push((3 * id + 2, f.z))
          }
        }
        None => {
          let v = self.net[flat] - origin
          known += f.x * v.x
          known += f.y * v.y
          known += f.z * v.z
        }
      }
    }
    let rhs = r.value - known
    let w2 = r.weight * r.weight
    for x in ids {
      for y in ids {
        a.add(x.0, y.0, w2 * x.1 * y.1)
      }
      b[x.0] += w2 * x.1 * rhs
      condition_trace += w2 * x.1 * x.1
    }
  }
  // The energy decides what the rows leave free; with no rows it is all there is.
  let mut energy_trace = 0.0
  for x in energy {
    if x.0 == x.1 && slots[x.0] is Some(_) {
      energy_trace += 3.0 * x.2
    }
  }
  let lambda = if condition_trace > 0.0 && energy_trace > 0.0 {
    regularization * condition_trace / energy_trace
  } else {
    1.0
  }
  for item in energy {
    let (f, g, e) = item
    guard slots[f] is Some(x) else { continue }
    match slots[g] {
      Some(y) =>
        for k in 0..<3 {
          a.add(3 * x + k, 3 * y + k, lambda * e)
        }
      None => {
        let v = self.net[g] - origin
        b[3 * x] -= lambda * e * v.x
        b[3 * x + 1] -= lambda * e * v.y
        b[3 * x + 2] -= lambda * e * v.z
      }
    }
  }
  let x = a.solve(b) catch { e => raise NotCovered(e.to_string()) }
  for flat, slot in slots {
    if slot is Some(id) {
      self.net[flat] = origin +
        v3(at(x, 3 * id), at(x, 3 * id + 1), at(x, 3 * id + 2))
    }
  }
}

///|
/// The parameters of the patch's point nearest `p`: the nearest of a grid, then Gauss–Newton
/// inside the square.
fn FillPatch::nearest(
  self : FillPatch,
  p : @values.Vec3,
) -> @values.Vec2 raise SurfacesError {
  let mut best = @double.infinity
  let mut uv = v2(0.5, 0.5)
  for i in 0..<=24 {
    for j in 0..<=24 {
      let here = v2(i.to_double() / 24.0, j.to_double() / 24.0)
      let d = self.eval(here, 0, 0).dist(p)
      if d < best {
        best = d
        uv = here
      }
    }
  }
  for _ in 0..<30 {
    let r = self.eval(uv, 0, 0) - p
    let a = self.eval(uv, 1, 0)
    let b = self.eval(uv, 0, 1)
    let (aa, ab, bb) = (a.dot(a), a.dot(b), b.dot(b))
    let det = aa * bb - ab * ab
    if !(det.abs() > 1.0e-300) {
      break
    }
    let (ga, gb) = (a.dot(r), b.dot(r))
    uv = v2(
      fmin(fmax(uv.x - (bb * ga - ab * gb) / det, 0.0), 1.0),
      fmin(fmax(uv.y - (aa * gb - ab * ga) / det, 0.0), 1.0),
    )
  }
  uv
}

///|
/// What the patch achieves at the stations and the points.
fn FillPatch::measure(
  self : FillPatch,
  stations : Array[Station],
  points : Array[@values.Vec3],
  located : Array[@values.Vec2],
) -> Achieved raise SurfacesError {
  let none = () => Array::make(MAX_CONTINUITY + 1, 0.0)
  let r : Achieved = {
    excess: 0.0,
    jumps: none(),
    points: 0.0,
    angle_by: [0.0, 0.0],
    jumps_by: [none(), none()],
  }
  for s in stations {
    let (uv, _, _) = station_on(s.side, s.t)
    guard self.normal(uv) is Some(normal) else { continue }
    let n = s.across.normal
    let a = @det.acos(fmin(normal.dot(n).abs(), 1.0))
    let d = s.side % 2
    if s.held {
      r.excess = fmax(r.excess, a - s.tilt)
      r.angle_by[d] = fmax(r.angle_by[d], a - s.tilt)
    }
    guard s.order >= 2 && s.clear && s.across.jet is Some(jet) else { continue }
    // The curve's height above the neighbour, per unit length along its foot.
    let c = self.linkage(s, jet.order)
    let t = n.cross(s.across.leave)
    let targets = jet.linearised(c.map(d => (d.dot(t), d.dot(s.across.leave))))
    let foot = fmax((c[0] - n.scale(c[0].dot(n))).len(), 1.0e-300)
    for k in 2..<=s.order {
      guard targets.get(k - 2) is Some(want) && c.get(k - 1) is Some(ck) else {
        break
      }
      let here = ((n.dot(ck) - want.value) / @det.powi(foot, k)).abs()
      r.jumps[k] = fmax(r.jumps[k], here)
      r.jumps_by[d][k] = fmax(r.jumps_by[d][k], here)
    }
  }
  for i, p in points {
    r.points = fmax(r.points, self.eval(at(located, i), 0, 0).dist(p))
  }
  r
}

///|
/// How much of the energy is mixed in: less where points are to be met closely.
fn FillPatch::guide_regularization(self : FillPatch, spec : FillSpec) -> Double {
  guard spec.points.get(0) is Some(first) else { return 1.0e-7 }
  let mut lo = first
  let mut hi = first
  for list in [self.net, spec.points] {
    for p in list {
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
  }
  fmin(1.0e-7, 0.01 * spec.tol / fmax(lo.dist(hi), spec.tol))
}

///|
/// The free control points by least squares, in place, and what they achieve.
fn FillPatch::solve(
  self : FillPatch,
  stations : Array[Station],
  spec : FillSpec,
) -> Achieved raise SurfacesError {
  let (slots, unknowns) = self.slots()
  if unknowns == 0 {
    return self.measure(
      stations,
      spec.points,
      spec.points.map(p => self.nearest(p)),
    )
  }
  if unknowns > MAX_FREE_POINTS {
    raise Refused(
      "not supported yet: \{unknowns} free control points (at most \{MAX_FREE_POINTS})",
    )
  }
  let mut top = 0
  for s in stations {
    top = top.max(s.order)
  }
  let energy = self.energy(top.max(1) + 1)
  // Each order's right-hand side reads the lower derivatives of the last solution.
  let rounds = if top >= 2 { 2 * top } else { 3 }
  let smooth = self.knot_line_rows(spec.angle_tol)
  let regularization = self.guide_regularization(spec)
  let origin = at(self.net, 0)
  // The mean span across the sides along u and along v.
  let spans = [self.v, self.u].map(s => {
    1.0 / (breaks_of(s).length() - 1).max(1).to_double()
  })
  let mut located = []
  for round in 0..<rounds {
    let rows = smooth.copy()
    for s in stations {
      self.linkage_rows(rows, s, spans[s.side % 2])
    }
    for i, uv in located {
      self.each_axis(rows, self.basis.row(uv, (0, 0)), spec.points[i] - origin)
    }
    self.least_squares(slots, unknowns, rows, energy, regularization, origin)
    located = spec.points.map(p => self.nearest(p))
    if round == 0 && top < 2 && spec.points.is_empty() {
      break
    }
  }
  self.measure(stations, spec.points, located)
}

///|
/// Whether the patch folds back on itself: its normal reverses between neighbouring points of a
/// grid, or vanishes elsewhere than at a corner or a three-sided patch's pole.
fn FillPatch::folds(self : FillPatch) -> Bool raise SurfacesError {
  let n = FOLD_SAMPLES
  if self.normal(v2(0.5, 0.5)) is None {
    return true
  }
  let grid = []
  for i in 0..<=n {
    for j in 0..<=n {
      let normal = self.normal(
        v2(i.to_double() / n.to_double(), j.to_double() / n.to_double()),
      )
      let excused = (self.pole && i == 0) ||
        ((i == 0 || i == n) && (j == 0 || j == n))
      if normal is None && !excused {
        return true
      }
      grid.push(normal)
    }
  }
  for i in 0..<=n {
    for j in 0..<=n {
      guard grid[i * (n + 1) + j] is Some(a) else { continue }
      if i < n && grid[(i + 1) * (n + 1) + j] is Some(b) && a.dot(b) <= 0.0 {
        return true
      }
      if j < n && grid[i * (n + 1) + j + 1] is Some(b) && a.dot(b) <= 0.0 {
        return true
      }
    }
  }
  false
}

///|
/// The patch's middle filled out by `crown` times the loop's `size` along its normals, to the
/// side the neighbours' normals face, on control points clear of the rows the conditions hold.
fn FillPatch::crown(
  self : FillPatch,
  stations : Array[Station],
  crown : Double,
  size : Double,
) -> Unit raise SurfacesError {
  let mut held = 0
  let mut facing = 0.0
  for s in stations {
    held = held.max(s.order)
    let (uv, _, _) = station_on(s.side, s.t)
    if self.normal(uv) is Some(n) {
      facing += n.dot(s.across.normal)
    }
  }
  held += 1
  let out = if facing < 0.0 { -1.0 } else { 1.0 }
  let (cu, cv) = self.counts()
  let gu = greville_of(self.u)
  let gv = greville_of(self.v)
  let moved = []
  for j in held..<(cv - held) {
    for i in held..<(cu - held) {
      let (x, y) = (gu[i], gv[j])
      guard self.normal(v2(x, y)) is Some(n) else { continue }
      let bump = 16.0 * x * (1.0 - x) * y * (1.0 - y)
      let flat = i + cu * j
      moved.push((flat, self.net[flat] + n.scale(out * crown * size * bump)))
    }
  }
  if moved.is_empty() {
    raise Refused(
      "not supported yet: a crown on a fill with no room inside its held rows",
    )
  }
  for m in moved {
    self.net[m.0] = m.1
  }
}

///|
/// The fill's spaces so far: the breaks added along u and along v, and the spans they make.
priv struct Grid {
  extra : Array[Array[Double]]
  spans : Array[Int32]
}

///|
/// Whether the spans may be halved the ways `wanted`, within what one solve takes.
fn Grid::refinable(self : Grid, wanted : Array[Bool], unknowns : Int32) -> Bool {
  let mut most = unknowns
  for d in 0..<2 {
    if wanted[d] {
      if self.spans[d] * 2 > MAX_ISO_SPANS {
        return false
      }
      most *= 2
    }
  }
  most <= MAX_FREE_POINTS
}

///|
fn Grid::halve(self : Grid, wanted : Array[Bool], patch : FillPatch) -> Unit {
  for d in 0..<2 {
    if wanted[d] {
      let b = breaks_of(patch.space(d))
      for i in 1..<b.length() {
        self.extra[d].push(0.5 * (b[i - 1] + b[i]))
      }
      self.spans[d] *= 2
    }
  }
}

///|
/// Fills the loop `edges`, each ending where the next starts, with one patch on its three or
/// four sides.
fn iso_fill(
  edges : Array[Form],
  across : AcrossAt,
  spec : FillSpec,
) -> Filled raise SurfacesError {
  let n = edges.length()
  let mut lo = plain(at(at(edges, 0).points, 0))
  let mut hi = lo
  for e in edges {
    for h in e.points {
      let p = plain(h)
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
  }
  let size = lo.dist(hi)
  guard size.is_finite() else { raise Broken("a loop that is not finite") }
  for k, e in edges {
    let end = plain(at(e.points, e.points.length() - 1))
    let next = plain(at(at(edges, (k + 1) % n).points, 0))
    if !(end.dist(next) <= 1.0e-9 * fmax(size, 1.0)) {
      raise NotCovered("a loop whose edges don't meet at their ends")
    }
  }
  // The highest continuity asked anywhere, from the conditions at each edge's middle.
  let mut order = 0
  for k, e in edges {
    let (a, b) = e.domain()
    if across(k, 0.5 * (a + b)) is Some(c) {
      order = order.max(c.order())
    }
  }
  let degree = (order + 1).max(if spec.points.is_empty() { 1 } else { 2 })
  guard loop_sides(edges, spec.corner_turn) is Some(sides) else {
    raise NotCovered("a loop with fewer than three corners")
  }
  if sides.length() > 4 {
    raise NotCovered("a loop with more than four corners")
  }
  let corners = corner_orders(edges, sides, across, size, spec.angle_tol)
  let grid : Grid = { extra: [[], []], spans: [1, 1], }
  for ;; {
    let patch = start_patch(
      edges,
      sides,
      (grid.extra[0], grid.extra[1]),
      degree,
    )
    let stations = patch.stations(edges, sides, across, corners)
    let (_, unknowns) = patch.slots()
    // Rows enough for the conditions from opposite sides not to share control points.
    let (cu, cv) = patch.counts()
    let cramped = [cu < 2 * (order + 1), cv < 2 * (order + 1)]
    if (cramped[0] || cramped[1]) && grid.refinable(cramped, unknowns) {
      grid.halve(cramped, patch)
      continue
    }
    let report = patch.solve(stations, spec)
    let folded = patch.folds()
    let wanted = [true, true]
    if !folded && report.points <= spec.tol {
      for d in 0..<2 {
        let mut short = !(report.angle_by[d] <= spec.angle_tol)
        for k in 2..<=order {
          if !(turn(report.jumps_by[d][k], k, size) <= spec.angle_tol) {
            short = true
          }
        }
        wanted[d] = short
      }
    }
    // The tangent plane, the points and an unfolded fill are what a patch must have; the orders
    // above G1 are held as tightly as the finest space allows.
    let must = !folded &&
      report.points <= spec.tol &&
      report.angle_by.all(a => a <= spec.angle_tol)
    let finer = grid.refinable(wanted, unknowns)
    if !(wanted[0] || wanted[1]) || (must && !finer) {
      // New in this port. Where rounding alone moves the surface, the original's own answer
      // changes with it (measured: a point moved by 1e-11 mm moved its area by 1e-3), so there
      // is no one patch to give.
      let apart = patch.shaken(
        edges, sides, across, spec, corners, grid, degree, size,
      )
      if !(apart <= MAX_SHAKE * size) {
        raise NotCovered("a loop whose patch rounding alone changes")
      }
      if spec.crown == 0.0 {
        return { patch, sides, }
      }
      patch.crown(stations, spec.crown, size)
      let after = patch.measure(
        stations,
        spec.points,
        spec.points.map(p => patch.nearest(p)),
      )
      if !(after.points <= spec.tol) {
        raise Refused(
          "cannot fill the loop: the crowned fill does not meet the guide tolerance",
        )
      }
      return { patch, sides, }
    }
    if !finer {
      let fold = if folded { ", and it folds" } else { "" }
      let jumps = if order >= 2 {
        ", jumps of orders 2 to \{order} [\{report.jumps[2:order + 1].to_owned().map(x => x.to_string()).join(", ")}]"
      } else {
        ""
      }
      raise Refused(
        "not supported yet: a patch on these edges within the tolerances: normals within \{places(report.excess * 180.0 / PI, 4)}° of the neighbours' beyond the edges' own lean\{jumps}, points within \{powers(report.points)}\{fold}",
      )
    }
    grid.halve(wanted, patch)
  }
}

///|
/// `x`, nought or more, written with `n` places.
fn places(x : Double, n : Int32) -> String {
  let scale = @det.powi(10.0, n)
  guard (x * scale).abs() < 9.0e15 else { return x.to_string() }
  if x < 0.0 {
    return "-\{places(-x, n)}"
  }
  let whole = (x * scale).round().to_int64()
  if n <= 0 {
    return whole.to_string()
  }
  let k = scale.to_int64()
  let rest = (whole % k).to_string()
  "\{whole / k}.\{"0".repeat(n - rest.length())}\{rest}"
}

///|
/// `x`, nought or more, written with two places and a power of ten.
fn powers(x : Double) -> String {
  if !(x > 0.0) || !x.is_finite() {
    return "0.00e0"
  }
  let mut e = @det.log10(x).floor().to_int()
  let mut m = x / @det.powi(10.0, e)
  if m >= 9.995 {
    m = m / 10.0
    e = e + 1
  }
  "\{places(m, 2)}e\{e}"
}

///|
/// New in this port: how far the patch moves off itself when the same loop, elsewhere in space, is filled on the same grid:
/// the two are one surface but for rounding.
fn FillPatch::shaken(
  self : FillPatch,
  edges : Array[Form],
  sides : Array[Array[SidePiece]],
  across : AcrossAt,
  spec : FillSpec,
  corners : Array[Int32?],
  grid : Grid,
  degree : Int32,
  size : Double,
) -> Double raise SurfacesError {
  let d = v3(0.3719, -0.2113, 0.5347).scale(size)
  let moved = edges.map(e => {
    ..e,
    points: e.points.map(h => hp(plain(h) + d, h.w)),
  })
  let again = start_patch(moved, sides, (grid.extra[0], grid.extra[1]), degree)
  let stations = again.stations(moved, sides, across, corners)
  let points = spec.points.map(p => p + d)
  again.solve(stations, { ..spec, points, }) |> ignore
  let mut apart = 0.0
  let n = 24
  for i in 0..<=n {
    for j in 0..<=n {
      let uv = v2(i.to_double() / n.to_double(), j.to_double() / n.to_double())
      guard self.normal(uv) is Some(normal) else { continue }
      let gap = self.eval(uv, 0, 0) - (again.eval(uv, 0, 0) - d)
      apart = fmax(apart, gap.dot(normal).abs())
    }
  }
  apart
}
