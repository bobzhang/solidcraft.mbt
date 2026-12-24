// A curve of a network by arc length, and where two curves cross: `Track`, `Piece`, `closest`,
// `refine` and `round_the_end` of solidcore/crates/solidcore-kernel/src/nurbs/network.rs.

///|
/// Cells the arc-length table of a curve starts with.
const TABLE : Int32 = 256

///|
const MAX_JOINTS : Int32 = 1024

///|
/// A curve read by the share `s` of its length, turned and (for a ring) started as the network
/// needs it.
priv struct Track {
  id : CurveId
  curve : (Double) -> @values.Vec3?
  s : Array[Double]
  pts : Array[@values.Vec3]
  pieces : Array[Piece]
  joints : Array[Double]
  length : Double
  mut flipped : Bool
  point : Bool
  /// The step its derivatives are taken with.
  step : Double
  joint : (@values.Vec3, Double)?
  condition : Condition?
  /// The strength the condition is held with now.
  mut strength : Double
  mut closed : Bool
  mut offset : Double
}

///|
/// The curve's own parameter over a stretch between two of its joints, as a spline of the share
/// of the length.
priv struct Piece {
  s : (Double, Double)
  t : (Double, Double)
  space : @nurbs.Space
  ctrl : Array[Double]
}

///|
fn Piece::new(
  nodes : Array[(Double, Double)],
  slopes : (Double?, Double?),
) -> Piece? raise {
  let kept : Array[(Double, Double)] = []
  for n in nodes {
    if kept.last() is Some(l) && !(n.0 > l.0) {
      continue
    }
    kept.push(n)
  }
  guard kept.length() >= 2 else { return None }
  let first = kept[0]
  let last = kept[kept.length() - 1]
  let conds = kept.map(n => @nurbs.Cond::{ t: n.0, der: 0, })
  let data = kept.map(n => n.1)
  for end in [(first.0, slopes.0), (last.0, slopes.1)] {
    if end.1 is Some(m) {
      conds.push({ t: end.0, der: 1, })
      data.push(m)
    }
  }
  let interp = @nurbs.Interpolant::lowest(conds, first.0, last.0)
  let ctrl = interp.fit(data)
  Some({
    s: (first.0, last.0),
    t: (first.1, last.1),
    space: interp.space(),
    ctrl,
  })
}

///|
fn Piece::param(self : Piece, s : Double) -> Double raise {
  let t : Double = self.space.eval(self.ctrl, clamp(s, self.s.0, self.s.1), 0)
  clamp(t, self.t.0, self.t.1)
}

///|
fn Track::new(id : CurveId, c : NetworkCurve) -> Track raise {
  let curve = c.curve
  let condition = c.condition
  if condition is Some(c) &&
    !(c.strength >= MIN_STRENGTH && c.strength <= MAX_STRENGTH) {
    refuse(StrengthOutOfRange(curve=id, strength=c.strength))
  }
  if curve.joints.length() > MAX_JOINTS {
    refuse(TooManyPieces(curve=id))
  }
  let joints = curve.joints.filter(j => j.is_finite() && j > 0.0 && j < 1.0)
  joints.sort_by(total_cmp)
  joints.dedup()
  let table = TABLE.to_double()
  let half = 0.5 / table
  let mut cells : Array[(Double, Bool)] = []
  for k in 0..<=TABLE {
    let tk = k.to_double() / table
    let near = if k == 0 || k == TABLE { 1.0e-9 } else { half }
    if !joints.any(j => (j - tk).abs() <= near) {
      cells.push((tk, false))
    }
  }
  for j in joints {
    cells.push((j, true))
  }
  cells = stable_sort(cells, (a, b) => total_cmp(a.0, b.0))
  let t = cells.map(c => c.0)
  let is_joint = cells.map(c => c.1)
  let read = (tk : Double) => {
    match (curve.point)(tk) {
      Some(p) if p.is_finite() => p
      _ => refuse(NotEvaluated(curve=id))
    }
  }
  let pts = t.map(tk => read(tk))
  let s = [0.0]
  let mut acc = 0.0
  for i in 1..<pts.length() {
    acc = acc + pts[i - 1].dist(pts[i])
    s.push(acc)
  }
  if curve.is_point {
    if acc > 1.0e-9 || !acc.is_finite() {
      refuse(PointMoves(curve=id))
    }
    if condition is Some(c) && c.continuity != G0 {
      refuse(PointConditioned(curve=id))
    }
    return {
      id,
      curve: curve.point,
      s: t,
      pts,
      pieces: [],
      joints: [],
      length: 0.0,
      flipped: false,
      point: true,
      step: step_of(t),
      joint: None,
      condition: None,
      strength: 1.0,
      closed: false,
      offset: 0.0,
    }
  }
  if !(acc > 1.0e-9 && acc.is_finite()) {
    refuse(NoLength(curve=id))
  }
  for i, x in s {
    s[i] = x / acc
  }
  let slope = (t0 : Double, h : Double) => {
    let a = read(t0)
    let b = read(t0 + h)
    let c = read(t0 + 2.0 * h)
    let speed = ((b - a).scale(4.0) - (c - a)).len() / (2.0 * h.abs())
    if speed.is_finite() && speed > 1.0e-9 * acc {
      Some(acc / speed)
    } else {
      None
    }
  }
  let pieces = []
  let mut from = 0
  let n = t.length()
  for k in 1..<n {
    if !(is_joint[k] || k + 1 == n) {
      continue
    }
    let nodes = []
    for i in from..<=k {
      nodes.push((s[i], t[i]))
    }
    let slopes = (
      slope(t[from], (t[from + 1] - t[from]) / 64.0),
      slope(t[k], -(t[k] - t[k - 1]) / 64.0),
    )
    let piece = Piece::new(nodes, slopes) catch {
      e => raise fit_failed(e, Some(Curve(id)))
    }
    if piece is Some(piece) {
      pieces.push(piece)
    }
    from = k
  }
  let at_joints = []
  let even = []
  for i, x in s {
    if is_joint[i] {
      at_joints.push(x)
    } else {
      even.push(x)
    }
  }
  let condition = match condition {
    Some({ continuity: G0, .. }) | None => None
    Some(c) => Some(c)
  }
  {
    id,
    curve: curve.point,
    s,
    pts,
    pieces,
    joints: at_joints,
    length: acc,
    flipped: false,
    point: false,
    step: step_of(even),
    joint: curve.sharpest_joint,
    condition,
    strength: match condition {
      Some(c) => c.strength
      None => 1.0
    },
    closed: false,
    offset: 0.0,
  }
}

///|
fn Track::s_of_raw(self : Track, raw : Double) -> Double {
  let r = if self.closed { wrap1(raw - self.offset) } else { raw }
  if self.flipped {
    1.0 - r
  } else {
    r
  }
}

///|
fn Track::continuity(self : Track) -> Continuity {
  match self.condition {
    Some(c) => c.continuity
    None => G0
  }
}

///|
/// The curve's point at the share `s` of its length.
fn Track::at(self : Track, s : Double) -> @values.Vec3 raise {
  let s = if self.flipped { 1.0 - s } else { s }
  let s = if self.closed { wrap1(s + self.offset) } else { clamp(s, 0.0, 1.0) }
  let n = self.pieces.length()
  let k = partition_point(self.pieces, p => p.s.1 < s).min(
    if n == 0 {
      0
    } else {
      n - 1
    },
  )
  let t = match self.pieces.get(k) {
    Some(piece) => piece.param(s)
    None => s
  }
  match (self.curve)(t) {
    Some(p) if p.is_finite() => p
    _ => refuse(NotEvaluated(curve=self.id))
  }
}

///|
/// Where the curve's pieces meet, by its share of the length as the network runs it.
fn Track::joint_params(self : Track) -> Array[Double] {
  let out = self.joints.map(s => self.s_of_raw(s))
  if self.closed {
    let start = self.s_of_raw(0.0)
    if start > BREAK_GAP && start < 1.0 - BREAK_GAP {
      out.push(start)
    }
  }
  out
}

///|
fn Track::sample_s(self : Track, i : Int32) -> Double {
  let n = self.s.length()
  if self.flipped {
    1.0 - self.s.get((n - (1 + i)).max(0)).unwrap_or(0.0)
  } else {
    self.s.get(i).unwrap_or(1.0)
  }
}

///|
fn Track::polyline(self : Track) -> Array[@values.Vec3] {
  if self.flipped {
    self.pts.rev()
  } else {
    self.pts
  }
}

///|
/// The first and second derivatives at `s` by the share of the length, from points within
/// `(lo, hi)`.
fn Track::ders(
  self : Track,
  s : Double,
  within : (Double, Double),
) -> (@values.Vec3, @values.Vec3) raise {
  let (lo, hi) = within
  let span = hi - lo
  let h = if span > 0.0 { fmin(self.step, span / 5.0) } else { self.step }
  if s - 2.0 * h < lo {
    let f0 = self.at(s)
    let f1 = self.at(s + h)
    let f2 = self.at(s + 2.0 * h)
    let f3 = self.at(s + 3.0 * h)
    (
      (f0.scale(-3.0) + f1.scale(4.0) - f2).over(2.0 * h),
      (f0.scale(2.0) - f1.scale(5.0) + f2.scale(4.0) - f3).over(h * h),
    )
  } else if s + 2.0 * h > hi {
    let f0 = self.at(s)
    let f1 = self.at(s - h)
    let f2 = self.at(s - 2.0 * h)
    let f3 = self.at(s - 3.0 * h)
    (
      (f0.scale(3.0) - f1.scale(4.0) + f2).over(2.0 * h),
      (f0.scale(2.0) - f1.scale(5.0) + f2.scale(4.0) - f3).over(h * h),
    )
  } else {
    let a = self.at(s - h)
    let b = self.at(s)
    let c = self.at(s + h)
    ((c - a).over(2.0 * h), (a - b.scale(2.0) + c).over(h * h))
  }
}

///|
fn step_of(s : Array[Double]) -> Double {
  let mut cell = @double.infinity
  for i in 1..<s.length() {
    let d = s[i] - s[i - 1]
    if d > 0.0 {
      cell = fmin(cell, d)
    }
  }
  fmin(cell / 4.0, 1.0e-3)
}

///|
/// Where two curves cross: the share of each one's length, and the point.
priv struct Crossing {
  s : Double
  r : Double
  at : @values.Vec3
}

///|
fn longest_step(p : Array[@values.Vec3]) -> Double {
  let mut most = 0.0
  for i in 1..<p.length() {
    most = fmax(most, p[i - 1].dist(p[i]))
  }
  most
}

///|
/// The one place `a` and `b` pass within `tol` of each other.
fn closest(a : Track, b : Track, tol : Double) -> Crossing raise {
  let pa = a.polyline()
  let pb = b.polyline()
  let near = tol + longest_step(pa) + longest_step(pb)
  let d : Array[(Double, Int32)] = pa.map(p => {
    let mut best = (@double.infinity, 0)
    for k in 1..<pb.length() {
      let to = dist_to_segment(p, pb[k - 1], pb[k])
      if to < best.0 {
        best = (to, k - 1)
      }
    }
    best
  })
  let n = d.length()
  let starts = []
  let mut k = 0
  while k < n {
    if d[k].0 > near {
      k = k + 1
      continue
    }
    let mut m = k
    while k < n && d[k].0 <= near {
      if d[k].0 < d[m].0 {
        m = k
      }
      k = k + 1
    }
    starts.push(m)
  }
  if starts.is_empty() {
    starts.push(least_index(n, i => d[i].0).unwrap_or(0))
  }
  let found : Array[Crossing] = []
  let mut miss : (Double, @values.Vec3)? = None
  for m in starts {
    let seg = match d.get(m) {
      Some(x) => x.1
      None => 0
    }
    let sa = a.sample_s(m)
    let rb = (b.sample_s(seg) + b.sample_s(seg + 1)) / 2.0
    let c = round_the_end(a, b, refine(a, b, sa, rb))
    let gap = a.at(c.s).dist(b.at(c.r))
    if gap <= tol {
      let apart = (x : Double, y : Double, closed : Bool) => {
        let d = (x - y).abs()
        if closed {
          fmin(d, 1.0 - d)
        } else {
          d
        }
      }
      if !found.any(f => {
          apart(f.s, c.s, a.closed) < 1.0e-6 &&
          apart(f.r, c.r, b.closed) < 1.0e-6
        }) {
        found.push(c)
      }
    } else if !(miss is Some((g, _)) && !(gap < g)) {
      miss = Some((gap, c.at))
    }
  }
  match found {
    [c] => c
    [] => {
      let (gap, at) = miss.unwrap_or((@double.infinity, nought))
      refuse(Miss(a=a.id, b=b.id, gap~, at~, tol~))
    }
    _ => refuse(CrossTwice(a=a.id, b=b.id))
  }
}

///|
/// On a ring a search held at its start may have its crossing just round the other way.
fn round_the_end(a : Track, b : Track, c : Crossing) -> Crossing raise {
  let held = (x : Double) => x <= 0.0 || x >= 1.0
  let gap = (c : Crossing) => a.at(c.s).dist(b.at(c.r))
  let apart = (x : Double, y : Double) => {
    let d = (x - y).abs()
    fmin(d, 1.0 - d)
  }
  let mut c = c
  if a.closed && held(c.s) {
    let round = refine(a, b, 1.0 - c.s, c.r)
    if apart(round.s, c.s) > BREAK_GAP && gap(round) < gap(c) {
      c = round
    }
  }
  if b.closed && held(c.r) {
    let round = refine(a, b, c.s, 1.0 - c.r)
    if apart(round.r, c.r) > BREAK_GAP && gap(round) < gap(c) {
      c = round
    }
  }
  c
}

///|
/// The nearest places of two curves by Gauss and Newton's steps from `(s, r)`.
fn refine(a : Track, b : Track, s : Double, r : Double) -> Crossing raise {
  let h = 1.0e-7
  let slope = (t : Track, x : Double) => {
    let x0 = fmax(x - h, 0.0)
    let x1 = fmin(x + h, 1.0)
    (t.at(x1) - t.at(x0)).over(x1 - x0)
  }
  let mut s = s
  let mut r = r
  for _ in 0..<40 {
    let pa = a.at(s)
    let pb = b.at(r)
    let da = slope(a, s)
    let db = slope(b, r)
    let e = pa - pb
    let m11 = da.dot(da)
    let m12 = -da.dot(db)
    let m22 = db.dot(db)
    let g1 = -da.dot(e)
    let g2 = db.dot(e)
    let det = m11 * m22 - m12 * m12
    let (ds, dr) = if det.abs() > 1.0e-14 * fmax(m11 * m22, 1.0e-300) {
      ((g1 * m22 - m12 * g2) / det, (m11 * g2 - m12 * g1) / det)
    } else {
      (g1 / fmax(m11, 1.0e-300), g2 / fmax(m22, 1.0e-300))
    }
    let ns = clamp(s + ds, 0.0, 1.0)
    let nr = clamp(r + dr, 0.0, 1.0)
    let done = (ns - s).abs() < 1.0e-13 && (nr - r).abs() < 1.0e-13
    s = ns
    r = nr
    if done {
      break
    }
  }
  { s, r, at: (a.at(s) + b.at(r)).scale(0.5), }
}
