// Bend ends that follow their panels' sides, and cut-outs that reach under a bend, laid out as
// the bend lays them: `outline_end`, `carried`, `follow`, `laid_under` and `side_reach` of
// crates/feature-sheet-metal/src/flat/layout.rs, and the parts of solidcore-develop's hermite.rs
// they use.

///|
/// How far a laid-out end or cut may lie from the curve it follows.
const TEAR_TOL : Double = 1.0e-3

///|
/// How near a kept arc must start to the end of the piece before it.
const CUT_CLOSE : Double = 9.8e-8

///|
/// The part of a reading its last places may be off by.
const ROUNDING : Double = 1.4210854715202004e-14

///|
const MAX_PIECES : Int32 = 16384

///|
/// How a bend lays its panels' surfaces out under it: along the bend as they are, across it by the
/// angle at which a ray from the bend's axis meets them.
priv struct BendMap {
  setback : Double
  radius : Double
  neutral : Double
  width : Double
}

///|
/// None for a bend whose panels run on to no sharp.
fn BendMap::of(bend : Bend, rule : Rule) -> BendMap? {
  let setback = bend.setback(rule)
  let radius = bend.surface_radius(rule)
  if bend.datum is Sharp && setback > 0.0 && radius > 0.0 {
    Some({
      setback,
      radius,
      neutral: bend.neutral(rule),
      width: bend.allowance(rule),
    })
  } else {
    None
  }
}

///|
/// A panel's tangent line across the joint, and the way from it toward the sharp.
fn BendMap::side(self : BendMap, on_b : Bool) -> (Double, Double) {
  if on_b {
    (self.width - self.setback, -1.0)
  } else {
    (-self.setback, 1.0)
  }
}

///|
/// Bounds on the map's first four derivatives.
fn BendMap::bounds(self : BendMap) -> FixedArray[Double] {
  let k = self.neutral / self.radius
  let r = self.radius
  let x2 = 1.0 - 2.0 / 5.0.sqrt()
  let d = 1.0 + x2
  let fourth = 24.0 * x2.sqrt() * (1.0 - x2) / (d * d * (d * d))
  let out : FixedArray[Double] = [
    fmax(k, 1.0),
    k / r * 3.0 * 3.0.sqrt() / 8.0,
    k / (r * r) * 2.0,
    k / (r * r * r) * fourth,
  ]
  out.map(g => g * (1.0 + ROUNDING))
}

///|
/// Where a point of a panel under the bend lands, and how a curve's rate `d` there is stretched.
fn BendMap::carry_rate(
  self : BendMap,
  frame : JointFrame,
  on_b : Bool,
  q : @values.Vec2,
  d : @values.Vec2,
) -> (@values.Vec2, @values.Vec2) {
  let (tangent, way) = self.side(on_b)
  let (u, v) = frame.coords(q)
  let x = (v - tangent) * way / self.radius
  let stretch = self.neutral / self.radius / (1.0 + x * x)
  (
    frame.at(u, tangent + way * (self.neutral * @det.atan(x))),
    frame.along.scale(d.dot2(frame.along)) +
    frame.toward_b.scale(d.dot2(frame.toward_b) * stretch),
  )
}

///|
fn BendMap::carry(
  self : BendMap,
  frame : JointFrame,
  on_b : Bool,
  q : @values.Vec2,
) -> @values.Vec2 {
  self.carry_rate(frame, on_b, q, v2(0.0, 0.0)).0
}

///|
fn norm(v : @values.Vec2) -> Double {
  v.dot2(v).sqrt()
}

///|
/// The control points of a cubic, a conic or a curve of a higher degree, each times its weight.
fn weighted_points(s : @values.Seg2) -> Array[(@values.Vec2, Double)] {
  match s {
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3].map(p => (p, 1.0))
    Conic(a~, apex~, b~, w~) => [(a, 1.0), (apex.scale(w), w), (b, 1.0)]
    Bezier(ps) => ps.map(p => (p, 1.0))
    _ => [(s.start(), 1.0), (s.end(), 1.0)]
  }
}

///|
/// A curve's point and its rate at `t`, by de Casteljau's levels.
fn bezier_rate(
  ctrl : Array[(@values.Vec2, Double)],
  t : Double,
) -> (@values.Vec2, @values.Vec2) {
  let degree = (ctrl.length() - 1).to_double()
  let mut level = ctrl
  let mut rate = (v2(0.0, 0.0), 0.0)
  while level.length() > 1 {
    let from = level
    rate = (
      (from[1].0 - from[0].0).scale(degree),
      (from[1].1 - from[0].1) * degree,
    )
    level = Array::makei(from.length() - 1, i => {
      let (a, b) = (from[i], from[i + 1])
      (a.0.scale(1.0 - t) + b.0.scale(t), a.1 * (1.0 - t) + b.1 * t)
    })
  }
  let (p, w) = level.get(0).unwrap_or((v2(0.0, 0.0), 1.0))
  (p.scale(1.0 / w), (rate.0.scale(w) - p.scale(rate.1)).scale(1.0 / (w * w)))
}

///|
/// Bounds on a curve's first four derivatives, its least weight and the furthest of its control
/// points. None where a weight is not above 0.
fn bezier_rates(
  ctrl : Array[(@values.Vec2, Double)],
) -> ((Double, Double, Double, Double), Double, Double)? {
  guard ctrl.length() >= 2 && ctrl.all(h => h.1 > 2.2250738585072014e-308) else {
    return None
  }
  let points = ctrl.map(h => h.0.scale(1.0 / h.1))
  let c = points[0]
  let most = (xs : Array[Double]) => xs.fold(init=0.0, fmax)
  let size = most(ctrl.map(h => norm(h.0) + norm(c) * h.1))
  let heavy = most(ctrl.map(h => h.1))
  let light = ctrl.fold(init=@double.infinity, (m, h) => fmin(m, h.1)) -
    ROUNDING * heavy
  let far = most(points.map(norm))
  let reach = most(points.map(q => q.dist2(c))) + ROUNDING * (norm(c) + far)
  guard light > 0.0 else { return None }
  let mut da = ctrl.map(h => h.0 - c.scale(h.1))
  let mut dw = ctrl.map(h => h.1)
  let rate_a = [0.0, 0.0, 0.0, 0.0]
  let rate_w = [0.0, 0.0, 0.0, 0.0]
  let mut falling = 1.0
  let mut spread = ROUNDING
  for k in 0..<4 {
    if da.length() < 2 {
      break
    }
    let (a, w) = (da, dw)
    da = Array::makei(a.length() - 1, i => a[i + 1] - a[i])
    dw = Array::makei(w.length() - 1, i => w[i + 1] - w[i])
    falling *= (ctrl.length() - 1 - k).to_double()
    spread *= 2.0
    rate_a[k] = falling * (most(da.map(norm)) + spread * size)
    rate_w[k] = falling * (most(dw.map(x => x.abs())) + spread * heavy)
  }
  let d = [reach]
  for k in 1..<5 {
    let mut sum = rate_a[k - 1]
    let mut choose = 1.0
    for j in 1..<(k + 1) {
      choose = choose * (k - j + 1).to_double() / j.to_double()
      sum += choose * rate_w[j - 1] * d[k - j]
    }
    d.push(sum / light * (1.0 + ROUNDING))
  }
  guard d.all(x => x.is_finite()) else { return None }
  Some(((d[1], d[2], d[3], d[4]), light, far))
}

///|
/// An edge carried by the map as cubic pieces proved to lie within three quarters of
/// `TEAR_TOL` of its image. None where there are none.
fn BendMap::follow(
  self : BendMap,
  frame : JointFrame,
  on_b : Bool,
  s : @values.Seg2,
) -> Array[@values.Seg2]? {
  let g = self.bounds()
  let size_of = (s : @values.Seg2) => {
    extremes(s, [v2(1.0, 0.0), v2(0.0, 1.0)]).fold(init=0.0, (far, p) => {
      fmax(far, norm(p))
    })
  }
  let inputs = size_of(s) + norm(frame.origin)
  // the segment by a parameter it runs evenly along, bounds on its first four derivatives, and
  // how far a reading of it may lie off it
  let (from, to, at_, rates, slack) = match s {
    Line(a~, b~) => {
      let d = b - a
      let far = norm(d)
      (
        0.0,
        1.0,
        (t : Double) => (a + d.scale(t), d),
        (far * (1.0 + ROUNDING), 0.0, 0.0, 0.0),
        ROUNDING * (norm(a) + far),
      )
    }
    Arc(center~, radius~, start~, sweep~) => {
      // a clockwise arc runs forward round a frame whose second axis is turned over
      let y = if sweep >= 0.0 { radius } else { -radius }
      let from = if sweep >= 0.0 { start } else { -start }
      let r = (radius * radius).sqrt() * (1.0 + ROUNDING)
      (
        from,
        from + sweep.abs(),
        t => {
          let (sin, cos) = @det.sin_cos(t)
          (center + v2(radius * cos, y * sin), v2(-(radius * sin), y * cos))
        },
        (r, r, r, r),
        ROUNDING * (norm(center) + r),
      )
    }
    _ => {
      let ctrl = weighted_points(s)
      guard bezier_rates(ctrl) is Some((rates, light, far)) else { return None }
      let long = ctrl.fold(init=0.0, (m, h) => fmax(m, norm(h.0)))
      let heavy = ctrl.fold(init=0.0, (m, h) => fmax(m, h.1.abs()))
      let levels = 5.0 * (ctrl.length() - 1).to_double() * ROUNDING
      (
        0.0,
        1.0,
        t => bezier_rate(ctrl, t),
        rates,
        levels * (long + far * heavy) / light * (1.0 + ROUNDING),
      )
    }
  }
  guard from < to else { return None }
  let (c1, c2, c3, c4) = rates
  let fourth = (
      g[0] * c4 +
      g[1] * (4.0 * c1 * c3 + 3.0 * c2 * c2) +
      6.0 * g[2] * c1 * c1 * c2 +
      g[3] * (c1 * c1 * (c1 * c1))
    ) *
    (1.0 + ROUNDING)
  let slack = slack * g[0]
  let nodes = [from]
  let todo = [(from, to)]
  while todo.pop() is Some((t0, t1)) {
    let h = t1 - t0
    let off = h * h * (h * h) / 384.0 * fourth * (1.0 + ROUNDING) + slack
    if off <= TEAR_TOL / 2.0 {
      nodes.push(t1)
      continue
    }
    let m = 0.5 * (t0 + t1)
    if !(t0 < m && m < t1) || nodes.length() + todo.length() >= MAX_PIECES {
      return None
    }
    todo.push((m, t1))
    todo.push((t0, m))
  }
  let carried = (t : Double) => {
    let (p, d) = at_(t)
    self.carry_rate(frame, on_b, p, d)
  }
  let out : Array[@values.Seg2] = []
  for i in 1..<nodes.length() {
    let (t0, t1) = (nodes[i - 1], nodes[i])
    let (p0, d0) = carried(t0)
    let (p3, d3) = carried(t1)
    let third = (t1 - t0) / 3.0
    let cubic : @values.Seg2 = Cubic(
      p0~,
      p1=p0 + d0.scale(third),
      p2=p3 - d3.scale(third),
      p3~,
    )
    if !(ROUNDING * (inputs + size_of(cubic)) <= TEAR_TOL / 4.0) {
      return None
    }
    out.push(cubic)
  }
  if out.is_empty() {
    None
  } else {
    Some(out)
  }
}

///|
/// Where an edge crosses the line along the joint at `level` across it: its parameters
/// there.
fn JointFrame::crossings(
  self : JointFrame,
  s : @values.Seg2,
  level : Double,
) -> Array[Double] raise SheetError {
  let out = []
  match s {
    Line(a~, b~) => {
      let va = self.coords(a).1 - level
      let vb = self.coords(b).1 - level
      let d = va - vb
      if d.abs() > 1.0e-12 {
        let t = va / d
        let slack = SAME / a.dist2(b)
        if t >= -slack && t <= 1.0 + slack {
          out.push(fmax(0.0, fmin(1.0, t)))
        }
      }
    }
    Arc(center~, radius~, start~, sweep~) => {
      let off = level - self.coords(center).1
      guard off.abs() <= radius + SAME && radius > 0.0 && sweep != 0.0 else {
        return out
      }
      let half = fmax(radius * radius - off * off, 0.0).sqrt()
      let slack = SAME / radius
      for k in [-1.0, 1.0] {
        let v = self.toward_b.scale(off) + self.along.scale(half * k)
        let turn = (@det.atan2(v.y, v.x) - start) *
          (if sweep > 0.0 { 1.0 } else { -1.0 })
        let turn = turn - TAU * (turn / TAU).floor()
        if turn <= sweep.abs() + slack {
          out.push(fmin(turn / sweep.abs(), 1.0))
        } else if turn >= TAU - slack {
          out.push(0.0)
        }
      }
    }
    _ => out.append(curve_crossings(s, self.at(0.0, level), self.along))
  }
  out
}

///|
/// Where a segment, past its start, first meets one of the lines along the joint at `levels`.
fn JointFrame::first_meeting(
  self : JointFrame,
  s : @values.Seg2,
  levels : Array[Double],
) -> (Double, Int32)? raise SheetError {
  let mut first : (Double, Int32)? = None
  for k, level in levels {
    for t in self.crossings(s, level) {
      if s.point_at(t).dist2(s.start()) > EDGE_TOL &&
        (first is None || (first is Some((f, _)) && t < f)) {
        first = Some((t, k))
      }
    }
  }
  first
}

///|
/// What a loop is from a point on it, the way into a band.
priv enum Walk {
  NotOn
  /// It runs along the band's edge there.
  Beside
  /// From there round to where it started.
  Ring(Array[@values.Seg2])
}

///|
/// The loop of `region` that `from` lies on, walked from there the way `into` grows.
fn walk_region(
  region : @values.Region2,
  from : @values.Vec2,
  into : (@values.Vec2) -> Double,
) -> Walk raise SheetError {
  for l in region.loops() {
    let segs = l.segs
    let n = segs.length()
    let mut best : (Double, Double)? = None
    for k, s in segs {
      let t = s.closest_param(from)
      let d = s.point_at(t).dist2(from)
      if d <= EDGE_TOL && (best is None || (best is Some((_, b)) && d < b)) {
        best = Some((k.to_double() + t, d))
      }
    }
    guard best is Some((start, _)) else { continue }
    let total = n.to_double()
    let point = (x : Double) => {
      let x = x - total * (x / total).floor()
      let k = fmin(x.floor(), total - 1.0).to_int()
      at(segs, k).point_at(x - k.to_double())
    }
    let probe = 1.0e-4
    let ahead = into(point(start + probe))
    let behind = into(point(start - probe))
    if (ahead - behind).abs() <= EDGE_TOL * probe {
      return Beside
    }
    let hair = probe * 1.0e-3
    return Ring(
      if ahead > behind {
        portion(segs, start, start + total - hair, n)
      } else {
        portion(segs, start + hair, start + total, n)
        .rev()
        .map(s => s.turned_back())
      },
    )
  }
  NotOn
}

///|
/// What a panel's side at a bend's end is, laid out under the bend from its tangent line to the
/// sharp.
priv enum SideRun {
  Laid(Array[@values.Seg2])
  /// The end is on no loop of the panel.
  OffSide
  /// The side turns back before the sharp, or runs along the tangent line.
  Astray
  /// It is followed by no cubics.
  Unfit
}

///|
fn BendMap::carried_side(
  self : BendMap,
  region : @values.Region2,
  frame : JointFrame,
  on_b : Bool,
  u : Double,
) -> SideRun raise SheetError {
  let (tangent, way) = self.side(on_b)
  let sharp = tangent + way * self.setback
  let walk = match
    walk_region(region, frame.at(u, tangent), q => {
      (frame.coords(q).1 - tangent) * way
    }) {
    Ring(walk) => walk
    NotOn => return OffSide
    Beside => return Astray
  }
  let pieces = []
  let mut reached = false
  for s in walk {
    match frame.first_meeting(s, [tangent, sharp]) {
      Some((_, 0)) => return Astray
      Some((t, _)) => {
        pieces.push(s.part(0.0, t))
        reached = true
        break
      }
      None => pieces.push(s)
    }
  }
  if !reached {
    return Astray
  }
  let out = []
  for s in pieces {
    match s {
      Line(a~, b~) if (frame.coords(a).0 - frame.coords(b).0).abs() <= EDGE_TOL =>
        out.push(
          (
            Line(a=self.carry(frame, on_b, a), b=self.carry(frame, on_b, b)) :
            @values.Seg2),
        )
      _ =>
        match self.follow(frame, on_b, s) {
          Some(cubics) => out.append(cubics)
          None => return Unfit
        }
    }
  }
  Laid(out)
}

///|
/// A line or a cubic with its start and its end moved.
fn with_ends(
  s : @values.Seg2,
  a : @values.Vec2?,
  b : @values.Vec2?,
) -> @values.Seg2 {
  match s {
    Line(a=p, b=q) => Line(a=a.unwrap_or(p), b=b.unwrap_or(q))
    Cubic(p0~, p1~, p2~, p3~) =>
      Cubic(p0=a.unwrap_or(p0), p1~, p2~, p3=b.unwrap_or(p3))
    Conic(a=p, apex~, b=q, w~) =>
      Conic(a=a.unwrap_or(p), apex~, b=b.unwrap_or(q), w~)
    Bezier(ps) =>
      Bezier(
        ps.mapi((i, p) => {
          if i == 0 {
            a.unwrap_or(p)
          } else if i == ps.length() - 1 {
            b.unwrap_or(p)
          } else {
            p
          }
        }),
      )
    other => other
  }
}

///|
/// The end of a bend's zone that follows its panels' sides, from `u.0` along the joint on the
/// first panel's tangent line to `u.1` on the second's.
fn BendMap::outline_end(
  self : BendMap,
  regions : (@values.Region2, @values.Region2),
  frame : JointFrame,
  u : (Double, Double),
) -> Array[@values.Seg2] raise SheetError {
  let start = frame.at(u.0, -self.setback)
  let end = frame.at(u.1, self.width - self.setback)
  let runs = (
    self.carried_side(regions.0, frame, false, u.0),
    self.carried_side(regions.1, frame, true, u.1),
  )
  let (out, back) = match runs {
    (Laid(a), Laid(b)) => (a, b.rev().map(s => s.turned_back()))
    (OffSide, _) | (_, OffSide) => return [Line(a=start, b=end)]
    (Unfit, _) | (_, Unfit) =>
      raise NotCovered("a bend's end along a side no curve is proved to follow")
    _ => raise NotCovered("a bend's end along a side that turns back under it")
  }
  let n = out.length()
  let m = back.length()
  guard n > 0 && m > 0 else {
    raise NotCovered("a bend's end along a side that turns back under it")
  }
  if !(out[0].start().dist2(start) <= TEAR_TOL / 4.0 &&
    back[m - 1].end().dist2(end) <= TEAR_TOL / 4.0) {
    raise NotCovered("a bend's end along a side no curve is proved to follow")
  }
  let (x, y) = (out[n - 1].end(), back[0].start())
  if x.dist2(y) > EDGE_TOL {
    out.push(Line(a=x, b=y))
  } else {
    back[0] = with_ends(back[0], Some(x), None)
  }
  out.append(back)
  out[0] = with_ends(out[0], Some(start), None)
  let last = out.length() - 1
  out[last] = with_ends(out[last], None, Some(end))
  let joined : Array[@values.Seg2] = []
  for s in out {
    if joined.last() is Some(Line(a~, b=m)) && s is Line(a=m2, b~) {
      let (u, v) = (m - a, b - m2)
      if m.dist2(m2) <= EDGE_TOL &&
        u.dot2(v) > 0.0 &&
        u.cross2(v).abs() <= EDGE_TOL * fmax(norm(u), norm(v)) {
        joined[joined.length() - 1] = Line(a~, b~)
        continue
      }
    }
    joined.push(s)
  }
  joined
}

///|
/// A gap in a panel's outline that reaches under a bend, as the bend lays it out.
fn BendMap::laid_under(
  self : BendMap,
  frame : JointFrame,
  on_b : Bool,
  segs : Array[@values.Seg2],
) -> Array[@values.Seg2] raise SheetError {
  let unfit = "a cut under a bend that no curve is proved to follow"
  let (tangent, way) = self.side(on_b)
  let out : Array[@values.Seg2] = []
  for s in segs {
    let breaks = frame
      .crossings(s, tangent)
      .filter(t => {
        let p = s.point_at(t)
        p.dist2(s.start()) > EDGE_TOL && p.dist2(s.end()) > EDGE_TOL
      })
    breaks.sort()
    breaks.push(1.0)
    let mut t0 = 0.0
    for t1 in breaks {
      let piece = if t0 == 0.0 && t1 == 1.0 { s } else { s.part(t0, t1) }
      t0 = t1
      if (frame.coords(piece.point_at(0.5)).1 - tangent) * way <= 0.0 {
        out.push(piece)
        continue
      }
      if piece is Line(a~, b~) {
        let (ua, va) = frame.coords(a)
        let (ub, vb) = frame.coords(b)
        if (ua - ub).abs() <= EDGE_TOL || (va - vb).abs() <= EDGE_TOL {
          out.push(
            Line(a=self.carry(frame, on_b, a), b=self.carry(frame, on_b, b)),
          )
          continue
        }
      }
      guard self.follow(frame, on_b, piece) is Some(cubics) else {
        raise NotCovered(unfit)
      }
      out.append(cubics)
    }
  }
  let n = out.length()
  for k in 0..<n {
    let before = out[(k + n - 1) % n].end()
    let s = out[k]
    let reach = if s is (Line(..) | Cubic(..)) {
      TEAR_TOL / 4.0
    } else {
      CUT_CLOSE
    }
    guard before.dist2(s.start()) <= reach else { raise NotCovered(unfit) }
    out[k] = with_ends(s, Some(before), None)
  }
  out
}

///|
/// Where along the joint a panel's side at a bend's end bounds its band: on `line` and on
/// `line + depth`. None where the end is on no loop of the panel.
fn side_reach(
  region : @values.Region2,
  frame : JointFrame,
  line : Double,
  depth : Double,
  u : Double,
  way : Double,
) -> (Double, Double)? raise SheetError {
  let sign = if depth > 0.0 { 1.0 } else { -1.0 }
  let walk = match
    walk_region(region, frame.at(u, line), q => {
      (frame.coords(q).1 - line) * sign
    }) {
    Ring(walk) => straight_start(walk)
    Beside => []
    NotOn => return None
  }
  let along = (q : @values.Vec2) => frame.coords(q).0
  let far = line + depth
  let mut reach = 0.0
  for k, s in walk {
    let met = frame.first_meeting(s, [line, far])
    if k == 0 && s is Line(b~, ..) {
      match met {
        Some((t, 1)) => return Some((u, along(s.point_at(t))))
        None if (frame.coords(b).1 - far).abs() <= EDGE_TOL =>
          return Some((u, along(b)))
        _ => ()
      }
    }
    let inside = match met {
      Some((t, _)) => s.part(0.0, t)
      None => s
    }
    for q in extremes(inside, [frame.along]) {
      reach = fmax(reach, (along(q) - u) * way)
    }
    if met is Some(_) {
      break
    }
  }
  let x = u + way * reach
  Some((x, x))
}

///|
/// A walk with the lines it starts with made one where they run on in line.
fn straight_start(walk : Array[@values.Seg2]) -> Array[@values.Seg2] {
  guard walk.get(0) is Some(Line(a~, b~)) else { return walk }
  let mut end = b
  let mut k = 1
  while walk.get(k) is Some(Line(a=p, b=q)) {
    guard (end - a).unit2() is Some(dir) else { break }
    if p.dist2(end) > EDGE_TOL ||
      dir.cross2(q - a).abs() > EDGE_TOL ||
      (q - end).dot2(dir) <= EDGE_TOL {
      break
    }
    end = q
    k += 1
  }
  if k == 1 {
    return walk
  }
  [Line(a~, b=end), ..walk[k:]]
}
