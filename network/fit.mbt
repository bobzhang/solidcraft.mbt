// The splines along a direction fitted together in one space, and the operator across it:
// `Across`, `EndFit`, `Mesh`, `fit_direction` and what they use of
// solidcore/crates/solidcore-kernel/src/nurbs/network.rs.

///|
/// The most a cubic's share of an end slope reaches inside a span: G1, and G2.
const LEAN_PEAK : Double = 0.2

///|
const G2_LEAN_PEAK : Double = 1.0 / 3.0

///|
/// What a kink of a radian leaves at a span's quarters, by the length of its sides.
const KINK_QUARTER : Double = 0.0766

///|
/// The shortest end span a G2 end is split to.
const G2_END_FLOOR : Double = 1.0e-4

///|
/// The same where the misses are a lean's.
const G2_LEAN_FLOOR : Double = 2.0e-5

///|
const MIN_SPANS : Int32 = 8

///|
const GRADE_PASSES : Int32 = 64

///|
/// What an operator across a direction reads for each of its conditions.
priv enum Datum {
  OfCurve(Int32)
  Der(end~ : Int32, order~ : Int32)
  Zero
}

///|
/// The spline across the curves of one direction, as an operator on what they carry.
priv struct Across {
  interp : @nurbs.Interpolant
  data : Array[Datum]
}

///|
fn Across::new(params : Array[Double], ders : (Int32, Int32)) -> Across raise {
  let conds : Array[@nurbs.Cond] = []
  let data = []
  for i, t in params {
    conds.push({ t, der: 0, })
    data.push(OfCurve(i))
  }
  for end, count in [ders.0, ders.1] {
    let t = if end == 0 { params.get(0) } else { params.last() }
    guard t is Some(t) else { raise internal("an operator across no curves") }
    for order in 1..<=count {
      conds.push({ t, der: order, })
      data.push(Der(end~, order~))
    }
  }
  let interp = @nurbs.Interpolant::lowest(conds, 0.0, 1.0)
  while data.length() < interp.conds().length() {
    data.push(Zero)
  }
  data.truncate(interp.conds().length())
  { interp, data, }
}

///|
/// The operator across curves on a ring, whose first and last places are one.
fn Across::periodic(params : Array[Double]) -> Across raise {
  let breaks = params.copy()
  breaks.push(1.0)
  let interp = @nurbs.Interpolant::periodic(
    @nurbs.Space::with_breaks(3, breaks),
    params,
  )
  { interp, data: Array::makei(params.length(), i => OfCurve(i)), }
}

///|
fn Across::fit(
  self : Across,
  datum : (Datum) -> @values.Vec3 raise,
) -> Array[@values.Vec3] raise {
  fit_points(
    self.interp,
    self.data.map(d => if d is Zero { nought } else { datum(d) }),
  )
}

///|
fn Across::fit_numbers(
  self : Across,
  datum : (Datum) -> Double raise,
) -> Array[Double] raise {
  self.interp.fit(self.data.map(d => if d is Zero { 0.0 } else { datum(d) }))
}

///|
fn Across::space(self : Across) -> @nurbs.Space {
  self.interp.space()
}

///|
/// Its knots inside its domain.
fn Across::knots(self : Across) -> Array[Double] {
  let (a, b) = self.space().domain()
  let out = []
  for k in self.space().knots() {
    if k > a && k < b {
      out.push(k)
    }
  }
  out
}

///|
/// A curve or a tangent field to fit: its value at a parameter, its derivatives at the ends, how
/// near it is to be met, and what a refusal says of it.
priv struct Target {
  what : Fitted
  value : (Double) -> @values.Vec3 raise
  ders : (Array[@values.Vec3], Array[@values.Vec3])
  tol : Double
  joint : (@values.Vec3, Double)?
  joints : Array[Double]
  lean : (Lean?, Lean?)
}

///|
/// How far a curve leans off the face it leaves.
priv struct Lean {
  boundary : CurveId
  slope : Double
  degrees : Double
  strength : Double
}

///|
priv struct Worst {
  ratio : Double
  what : Fitted
  off : Double
  joint : (@values.Vec3, Double)?
  lean : Lean?
}

///|
fn[T] of_end(pair : (T, T), end : Int32) -> T {
  if end == 0 {
    pair.0
  } else {
    pair.1
  }
}

///|
/// The interpolation of targets with `given` derivatives at the ends, in a space with room for
/// `ders`.
priv struct EndFit {
  given : (Int32, Int32)
  interp : @nurbs.Interpolant
  kinds : Array[(Int32, Int32)]
}

///|
fn EndFit::new(
  space : @nurbs.Space,
  breaks : Array[Double],
  ders : (Int32, Int32),
  given : (Int32, Int32),
  periodic : Bool,
) -> EndFit raise {
  let spans = (breaks.length() - 1).max(0)
  if periodic {
    let nodes = breaks.iter().take(spans).to_array()
    return {
      given,
      kinds: nodes.map(_ => (0, 0)),
      interp: @nurbs.Interpolant::periodic(space, nodes),
    }
  }
  let br = (k : Int32) => breaks.get(k).unwrap_or(0.0)
  let mid = (k : Int32) => (br(k) + br(k + 1)) / 2.0
  let conds : Array[@nurbs.Cond] = breaks.map(t => { t, der: 0, })
  let kinds = breaks.map(_ => (0, 0))
  for end in 0..<2 {
    let count = of_end(ders, end)
    let have = of_end(given, end)
    let t = if end == 0 { 0.0 } else { 1.0 }
    for order in 1..<=have {
      conds.push({ t, der: order, })
      kinds.push((end, order))
    }
    let room = (count.max(1) - have).max(0)
    let k = if end == 0 { 0 } else { (spans - 1).max(0) }
    for j in 1..<=room {
      let t = if room == 1 {
        mid(k)
      } else {
        br(k) + (br(k + 1) - br(k)) * j.to_double() / (room + 1).to_double()
      }
      conds.push({ t, der: 0, })
      kinds.push((0, 0))
    }
  }
  { given, interp: @nurbs.Interpolant::new(space, conds), kinds, }
}

///|
/// A span of the mesh: the `index`-th of the pieces its base interval is cut into at `level`.
priv struct Span {
  interval : Int32
  level : Int32
  index : Int64
}

///|
/// The spans one direction is fitted on, by halving those of its base breaks.
priv struct Mesh {
  base : Array[Double]
  m0 : Int64
  mut spans : Array[Span]
}

///|
fn Mesh::parts(self : Mesh, level : Int32) -> Int64 raise {
  // (a count of 2^53 or more has no exact number)
  guard level < 53 && (1L << level) * self.m0 < 1L << 53 else {
    raise internal("a span past the mesh's levels")
  }
  (1L << level) * self.m0
}

///|
fn Mesh::interval(self : Mesh, i : Int32) -> (Double, Double) raise {
  (
    at(self.base, i, "a base interval index"),
    at(self.base, i + 1, "a base interval index"),
  )
}

///|
fn Mesh::at(
  self : Mesh,
  interval : Int32,
  level : Int32,
  i : Int64,
) -> Double raise {
  let (a, b) = self.interval(interval)
  let n = self.parts(level)
  if i == 0L {
    a
  } else if i >= n {
    b
  } else {
    a + (b - a) * i.to_double() / n.to_double()
  }
}

///|
fn Mesh::breaks(self : Mesh) -> Array[Double] raise {
  let out = []
  for s in self.spans {
    out.push(self.at(s.interval, s.level, s.index))
  }
  if self.spans.last() is Some(s) {
    out.push(self.at(s.interval, s.level, s.index + 1L))
  }
  out
}

///|
fn Mesh::width(self : Mesh, s : Span) -> Double raise {
  let (a, b) = self.interval(s.interval)
  (b - a) / self.parts(s.level).to_double()
}

///|
/// Halves the spans marked.
fn Mesh::split(self : Mesh, cut : Array[Bool]) -> Unit raise {
  let out = []
  for i, s in self.spans {
    if cut.get(i) is Some(true) {
      let level = s.level + 1
      let _ = self.parts(level)
      let index = s.index * 2L
      out.push({ ..s, level, index, })
      out.push({ ..s, level, index: index + 1L, })
    } else {
      out.push(s)
    }
  }
  self.spans = out
}

///|
/// Halves spans more than twice as wide as a neighbour, but across the curves' corners.
fn Mesh::grade(
  self : Mesh,
  corners : Array[Double],
  floor : (Bool, Bool),
) -> Unit raise {
  for _ in 0..<GRADE_PASSES {
    let widths = self.spans.map(s => self.width(s))
    let breaks = self.breaks()
    let corner = (i : Int32) => {
      match breaks.get(i + 1) {
        Some(x) => corners.any(c => (c - x).abs() <= BREAK_GAP)
        None => false
      }
    }
    let last = widths.length() - 1
    let finer = (w : Double, j : Int32) => {
      j >= 0 && j <= last && self.spans[j].level > 0 && w > 2.0 * widths[j]
    }
    let cut = widths.mapi((i, w) => {
      let kept = w / 4.0 < G2_END_FLOOR &&
        ((i == 0 && floor.0) || (i == last && floor.1))
      !kept &&
      (
        (i > 0 && !corner(i - 1) && finer(w, i - 1)) ||
        (!corner(i) && finer(w, i + 1))
      )
    })
    if !cut.contains(true) {
      return
    }
    self.split(cut)
  }
}

///|
/// Whether the target has a corner at its joint `j`, by points as far off as `reach`.
fn breaks_at(tg : Target, j : Double, reach : (Double, Double)) -> Bool raise {
  let mut below = 0.0
  let mut above = 1.0
  for x in tg.joints {
    if x < j - BREAK_GAP {
      below = fmax(below, x)
    } else if x > j + BREAK_GAP {
      above = fmin(above, x)
    }
  }
  let gl = j - below
  let gr = above - j
  if !(gt(gl, BREAK_GAP) && gt(gr, BREAK_GAP)) {
    return false
  }
  let a = fmin(reach.0, gl) / 64.0
  let b = fmin(reach.1, gr) / 64.0
  let f = tg.value
  let m2 = f(j - 2.0 * a)
  let m1 = f(j - a)
  let c = f(j)
  let p1 = f(j + b)
  let p2 = f(j + 2.0 * b)
  match tg.what {
    Curve(_) => {
      let left = c.scale(3.0) - m1.scale(4.0) + m2
      let right = p1.scale(4.0) - c.scale(3.0) - p2
      let angle = @det.atan2(left.cross(right).len(), left.dot(right))
      angle.is_nan() || gt(angle, TANGENT_TOL)
    }
    CrossTangent(_) => {
      let jump = (m1.scale(2.0) - m2).dist(p1.scale(2.0) - p2)
      jump.is_nan() || gt(jump, tg.tol)
    }
  }
}

///|
fn breaks_at_joint(tg : Target, lo : Double, hi : Double) -> Bool raise {
  let h = hi - lo
  for j in tg.joints {
    if ((j - lo).abs() <= BREAK_GAP || (j - hi).abs() <= BREAK_GAP) &&
      breaks_at(tg, j, (h, h)) {
      return true
    }
  }
  false
}

///|
fn named(joint : (@values.Vec3, Double)?) -> (@values.Vec3, Double)? {
  match joint {
    Some((_, angle)) if angle > TANGENT_TOL => joint
    _ => None
  }
}

///|
fn not_fitted(w : Worst) -> Refusal {
  match (w.what, w.lean) {
    (Curve(curve), Some(l)) =>
      LeansOffFace(
        curve~,
        boundary=l.boundary,
        degrees=l.degrees,
        strength=l.strength,
      )
    _ => NotFitted(what=w.what, off=w.off, joint=named(w.joint))
  }
}

///|
/// A span a target is missed on, and by how much.
priv struct Missed {
  span : Int32
  target : Int32
  off : Double
  ratio : Double
  quarter : Double
  leaned : Bool
  leaned_all : Bool
}

///|
/// How the fit answers the slopes by which a curve leans off the faces at its ends.
fn lean_responses(
  fit : EndFit,
  tg : Target,
) -> Array[Array[@values.Vec3]] raise {
  let responses = []
  for e in 0..<2 {
    guard of_end(tg.lean, e) is Some(l) else { continue }
    if of_end(fit.given, e) == 0 {
      continue
    }
    let data = fit.kinds.map(kind => {
      v3(if kind.0 == e && kind.1 == 1 { l.slope } else { 0.0 }, 0.0, 0.0)
    })
    responses.push(fit_points(fit.interp, data))
  }
  responses
}

///|
/// The end (0 or 1) of the direction span `s` of `spans` is at.
fn end_of(s : Int32, spans : Int32) -> Int32? {
  if s == 0 {
    Some(0)
  } else if s + 1 == spans {
    Some(1)
  } else {
    None
  }
}

///|
/// Cubic splines through every target, in one space refined until each is met.
fn fit_direction(
  base : Array[Double],
  ders : (Int32, Int32),
  targets : Array[Target],
  periodic : Bool,
) -> (@nurbs.Space, Array[Array[@values.Vec3]]) raise {
  let intervals = (base.length() - 1).max(1)
  let m0 = (MIN_SPANS + intervals - 1) / intervals
  let mut last = 0
  for level in 0..<32 {
    last = level
    let spans = intervals.to_int64() * m0.to_int64() * (1L << level) * 2L
    if spans > MAX_SPANS.to_int64() {
      break
    }
  }
  let mesh : Mesh = { base, m0: m0.to_int64(), spans: [], }
  for interval in 0..<(base.length() - 1) {
    for index in 0..<m0 {
      mesh.spans.push({ interval, level: 0, index: index.to_int64(), })
    }
  }
  let kink = 2.0 * KINK_QUARTER * @det.sin(TANGENT_TOL / 2.0)
  let corners : Array[Double] = []
  let level_k = mesh.parts(last).to_double()
  for tg in targets {
    for j in tg.joints {
      guard base.search_by(b => (b - j).abs() <= BREAK_GAP) is Some(i) &&
        i > 0 &&
        base.get(i + 1) is Some(next) else {
        continue
      }
      let l = (base[i - 1] - base[i]).abs()
      let r = (next - base[i]).abs()
      if breaks_at(tg, j, (l / level_k, r / level_k)) {
        corners.push(j)
      }
    }
  }
  let mut worst_seen : Worst? = None
  for _ in 0..<=MAX_SPANS {
    let breaks = mesh.breaks()
    let spans = (breaks.length() - 1).max(0)
    let br = (k : Int32) => breaks.get(k).unwrap_or(0.0)
    let mid = (k : Int32) => (br(k) + br(k + 1)) / 2.0
    let extra = []
    if ders.0 >= 2 {
      extra.push(mid(0))
    }
    if ders.1 >= 2 {
      extra.push(mid((spans - 1).max(0)))
    }
    let space = @nurbs.Space::with_breaks(3, breaks).refined(extra)
    let fits : Array[EndFit] = []
    let ctrls = []
    let mut worst : Worst? = None
    let misses : Array[Missed] = []
    let mut g2 = (false, false)
    for ti, tg in targets {
      let given = (
        tg.ders.0.length().min(ders.0),
        tg.ders.1.length().min(ders.1),
      )
      g2 = (g2.0 || given.0 >= 2, g2.1 || given.1 >= 2)
      let fit = match fits.search_by(f => f.given == given) {
        Some(i) => fits[i]
        None => {
          let fit = EndFit::new(space, breaks, ders, given, periodic)
          fits.push(fit)
          fit
        }
      }
      let conds = fit.interp.conds()
      let data = fit.kinds.mapi((i, kind) => {
        let (end, order) = kind
        if order == 0 {
          (tg.value)(conds[i].t)
        } else {
          at(of_end(tg.ders, end), order - 1, "a derivative is missing")
        }
      })
      let what = Some(tg.what)
      let ctrl = fit_points(fit.interp, data) catch {
        e => raise fit_failed(e, what)
      }
      let responses = lean_responses(fit, tg) catch {
        e => raise fit_failed(e, what)
      }
      for s in 0..<spans {
        let h = br(s + 1) - br(s)
        let end = end_of(s, spans)
        let lean = match end {
          Some(e) => of_end(tg.lean, e)
          None => None
        }
        let two = end is Some(e) && of_end(given, e) >= 2
        let peak = if two { G2_LEAN_PEAK } else { LEAN_PEAK }
        let mut miss = 0.0
        let mut quarter = 0.0
        let mut leaned = !responses.is_empty()
        let mut leaned_all = leaned
        for q in sample_at {
          let t = br(s) + h * q
          let off = eval_points(space, ctrl, t, 0).dist((tg.value)(t))
          if !(off > tg.tol) {
            continue
          }
          miss = fmax(miss, off)
          let mut carried = 0.0
          for e in responses {
            carried = carried + eval_points(space, e, t, 0).len()
          }
          let accounted = off - tg.tol <= carried
          leaned_all = leaned_all && accounted
          if q != 0.5 {
            quarter = fmax(quarter, off)
            leaned = leaned && accounted
          }
          if !(worst is Some(w) && !(off / tg.tol > w.ratio)) {
            let lean = match lean {
              Some(l) if peak * h * l.slope >= off - tg.tol => lean
              _ => None
            }
            worst = Some({
              ratio: off / tg.tol,
              what: tg.what,
              off,
              joint: tg.joint,
              lean,
            })
          }
        }
        if miss > 0.0 {
          misses.push({
            span: s,
            target: ti,
            off: miss,
            ratio: miss / tg.tol,
            quarter,
            leaned,
            leaned_all,
          })
        }
      }
      ctrls.push(ctrl)
    }
    guard worst is Some(worst) else { return (space, ctrls) }
    let late = stable_sort(
      misses.filter(m => mesh.spans[m.span].level >= last),
      (a, b) => total_cmp(b.ratio, a.ratio),
    )
    let cut = Array::make(mesh.spans.length(), false)
    for m in misses {
      cut[m.span] = true
    }
    for m in late {
      let s = m.span
      let tg = targets[m.target]
      let lo = br(s)
      let hi = br(s + 1)
      let h = hi - lo
      let two = end_of(s, spans) is Some(e) && of_end(g2, e)
      let g2_floor = if m.leaned_all { G2_LEAN_FLOOR } else { G2_END_FLOOR }
      let floor = (two && h / 2.0 < g2_floor) || h / 2.0 < 2.0 * BREAK_GAP
      if m.quarter <= 0.0 {
        if floor {
          refuse(NotFitted(what=tg.what, off=m.off, joint=named(tg.joint)))
        }
        continue
      }
      let refusal = NotFitted(
        what=tg.what,
        off=m.quarter,
        joint=named(tg.joint),
      )
      if breaks_at_joint(tg, lo, hi) {
        refuse(refusal)
      }
      let mut coarse = false
      for j in [s - 1, s + 1] {
        if mesh.spans.get(j) is Some(sp) && sp.level < last {
          coarse = true
          cut[j] = true
        }
      }
      if coarse || (m.leaned && !floor) {
        continue
      }
      let mut length = 0.0
      let mut prev : @values.Vec3? = None
      for t in [lo, lo + h * 0.25, lo + h * 0.75, hi] {
        let p = (tg.value)(t)
        if prev is Some(q) {
          length = length + p.dist(q)
        }
        prev = Some(p)
      }
      if !gt(length / 2.0 * kink, tg.tol) || floor {
        refuse(refusal)
      }
    }
    mesh.split(cut)
    mesh.grade(corners, g2)
    if mesh.spans.length() > MAX_SPANS {
      refuse(not_fitted(worst))
    }
    worst_seen = Some(worst)
  }
  match worst_seen {
    Some(w) => refuse(not_fitted(w))
    None => raise internal("a fit that neither fits nor misses")
  }
}
