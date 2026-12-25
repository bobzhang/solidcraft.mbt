// The exact box of a body along the axes: its edges' extremes, and those a curved face reaches
// away from its edges. New for this port.

///|
/// Samples of a curve between two of its knots, looking for turning points.
const BOX_SAMPLES : Int32 = 12

///|
/// Adds an edge's own extremes along each axis.
fn edge_box(
  ei : Int32,
  edge : @brep.Edge,
  bounds : Bounds,
) -> Unit raise TessError {
  let curve = edge_curve(ei, edge)
  let (t0, t1) = edge.interval
  let at = (t : Double) => {
    match curve.derivs(t) {
      Some(r) => r
      None => raise edge_failed(ei, "its curve does not evaluate at t = \{t}")
    }
  }
  if curve is Line(_, _) {
    bounds.add(at(t0).0)
    bounds.add(at(t1).0)
    return
  }
  let spans = smooth_spans(curve, t0, t1)
  let mut a = t0
  let mut da = at(t0)
  bounds.add(da.0)
  for i in 1..<spans.length() {
    let width = spans[i] - spans[i - 1]
    // (a knot can be a corner: the slope just past it)
    a = spans[i - 1] + 1.0e-9 * width
    da = at(a)
    for k in 1..<(BOX_SAMPLES + 1) {
      let b = spans[i - 1] +
        width * (k.to_double() / BOX_SAMPLES.to_double()).fmin(1.0 - 1.0e-9)
      let db = at(b)
      for axis in 0..<3 {
        let slope = (d : @values.Vec3) => axis_of(d, axis)
        let rising = slope(da.1) > 0.0
        if rising != (slope(db.1) > 0.0) {
          let mut lo = a
          let mut hi = b
          for _ in 0..<60 {
            let mid = 0.5 * (lo + hi)
            if mid <= lo || mid >= hi {
              break
            }
            if (slope(at(mid).1) > 0.0) == rising {
              lo = mid
            } else {
              hi = mid
            }
          }
          bounds.add(at(lo).0)
        }
      }
      // (a turning point right on a sample)
      bounds.add(db.0)
      a = b
      da = db
    }
    bounds.add(at(spans[i]).0)
  }
}

///|
fn axis_of(v : @values.Vec3, axis : Int32) -> Double {
  match axis {
    0 => v.x
    1 => v.y
    _ => v.z
  }
}

///|
/// Samples of a surface each way between two of its knots, and most over all of it.
const FACE_SAMPLES : Int32 = 6

///|
const MAX_FACE_SAMPLES : Int32 = 96

///|
/// Adds the extremes the face reaches inside its boundary. A surface of straight lines
/// one way has none its edges don't.
fn Region::box(self : Region, bounds : Bounds) -> Unit raise TessError {
  guard self.s is Nurbs(n) else { return }
  if (n.degree.0 == 1 && n.count.0 == 2) || (n.degree.1 == 1 && n.count.1 == 2) {
    return
  }
  // Nothing past the control net.
  let hull = Bounds::new()
  for c in n.ctrl {
    if !(c.w > 0.0) {
      hull.add(@values.vec3(-1.0e300, -1.0e300, -1.0e300))
      hull.add(@values.vec3(1.0e300, 1.0e300, 1.0e300))
      break
    }
    if cartesian(c) is Some(p) {
      hull.add(p)
    }
  }
  let slack = 1.0e-12 * (1.0 + bounds.diagonal())
  let wanted : Array[(Int32, Double)] = []
  for axis in 0..<3 {
    if axis_of(hull.hi, axis) > axis_of(bounds.hi, axis) + slack {
      wanted.push((axis, 1.0))
    }
    if axis_of(hull.lo, axis) < axis_of(bounds.lo, axis) - slack {
      wanted.push((axis, -1.0))
    }
  }
  if wanted.is_empty() {
    return
  }
  let grid = (d : Int32) => {
    let breaks = surface_breaks(self.s, d)
    let spans = breaks.length() - 1
    let each = (MAX_FACE_SAMPLES / spans).clamp(min=1, max=FACE_SAMPLES)
    let out = []
    for i in 0..<spans {
      for k in 0..<each {
        out.push(
          breaks[i] +
          (breaks[i + 1] - breaks[i]) * (k.to_double() + 0.5) / each.to_double(),
        )
      }
    }
    out
  }
  let us = grid(0)
  let vs = grid(1)
  let outline = self.sorted_outline()
  let samples = []
  for u in us {
    for v in vs {
      let q : @values.Vec2 = { x: u, y: v, }
      if self.s.point(q) is Some(p) {
        samples.push((q, p))
      }
    }
  }
  // A small face can lie between all of those: as many over its own patch.
  let near = self.patch_grid(outline)
  for u in near.0 {
    for v in near.1 {
      let q : @values.Vec2 = { x: u, y: v, }
      if self.s.point(q) is Some(p) {
        samples.push((q, p))
      }
    }
  }
  for want in wanted {
    let (axis, sign) = want
    let height = (p : @values.Vec3) => sign * axis_of(p, axis)
    // The highest samples, on the face or a step from it.
    let best = samples.copy()
    best.sort_by((a, b) => total_cmp(height(b.1), height(a.1)))
    let mut tried = 0
    for seed in best {
      if tried >= 8 {
        break
      }
      if !self.covers(outline, seed.0) {
        continue
      }
      tried += 1
      if self.summit(seed.0, axis, sign) is Some((q, p)) &&
        self.covers(outline, q) {
        bounds.add(p)
      }
    }
  }
}

///|
/// Samples each way over the box of the region's outline, within the surface's own.
fn Region::patch_grid(
  self : Region,
  outline : Outline,
) -> (Array[Double], Array[Double]) {
  let inf = @double.infinity
  let mut lo : @values.Vec2 = { x: inf, y: inf, }
  let mut hi : @values.Vec2 = { x: -inf, y: -inf, }
  for band in outline.bands {
    for side in band {
      for p in [side.0, side.1] {
        lo = { x: lo.x.fmin(p.x), y: lo.y.fmin(p.y), }
        hi = { x: hi.x.fmax(p.x), y: hi.y.fmax(p.y), }
      }
    }
  }
  let dom = self.s.domain()
  let along = (
    a : Double,
    b : Double,
    range : (Double, Double)?,
    period : Double?,
  ) => {
    let out = []
    guard range is Some((from, to)) && b - a < inf else { return out }
    let each = 2 * FACE_SAMPLES
    for k in 0..<each {
      let mut t = a + (b - a) * (k.to_double() + 0.5) / each.to_double()
      if period is Some(per) && per > 0.0 {
        t -= per * ((t - from) / per).floor()
      }
      if t >= from && t <= to {
        out.push(t)
      }
    }
    out
  }
  (
    along(lo.x, hi.x, dom.range.0, dom.period.0),
    along(lo.y, hi.y, dom.range.1, dom.period.1),
  )
}

///|
/// The point near `q` where the surface is highest along `sign` times `axis`: Newton's
/// steps on its slopes, held to the surface's box and to steps that climb.
fn Region::summit(
  self : Region,
  q : @values.Vec2,
  axis : Int32,
  sign : Double,
) -> (@values.Vec2, @values.Vec3)? {
  let dom = self.s.domain()
  guard dom.range is (Some(ru), Some(rv)) else { return None }
  let slopes = (q : @values.Vec2) => {
    match self.s.derivs(q.x, q.y) {
      Some((p, su, sv)) =>
        Some((p, sign * axis_of(su, axis), sign * axis_of(sv, axis)))
      None => None
    }
  }
  let hold = (q : @values.Vec2) => {
    let x = if dom.period.0 is None { q.x.within(ru.0, ru.1) } else { q.x }
    let y = if dom.period.1 is None { q.y.within(rv.0, rv.1) } else { q.y }
    @values.Vec2::{ x, y, }
  }
  let mut q = q
  guard slopes(q) is Some(first) else { return None }
  let mut at = first
  let hu = 1.0e-5 * (ru.1 - ru.0)
  let hv = 1.0e-5 * (rv.1 - rv.0)
  for _ in 0..<60 {
    let (p, fu, fv) = at
    guard slopes({ x: q.x + hu, y: q.y, }) is Some((_, a0, b0)) &&
      slopes({ x: q.x - hu, y: q.y, }) is Some((_, a1, b1)) &&
      slopes({ x: q.x, y: q.y + hv, }) is Some((_, a2, b2)) &&
      slopes({ x: q.x, y: q.y - hv, }) is Some((_, a3, b3)) else {
      break
    }
    let fuu = (a0 - a1) / (2.0 * hu)
    let fvv = (b2 - b3) / (2.0 * hv)
    let fuv = 0.5 * ((b0 - b1) / (2.0 * hu) + (a2 - a3) / (2.0 * hv))
    let det = fuu * fvv - fuv * fuv
    let mut step : @values.Vec2 = if fuu < 0.0 && det > 0.0 {
      { x: (fuv * fv - fvv * fu) / det, y: (fuv * fu - fuu * fv) / det, }
    } else {
      // Not yet a hilltop: along each slope, a tenth of the surface at most.
      let w = (fu.abs() * (ru.1 - ru.0)).fmax(fv.abs() * (rv.1 - rv.0))
      if !(w > 0.0) {
        break
      }
      {
        x: 0.1 * fu * (ru.1 - ru.0) * (ru.1 - ru.0) / w,
        y: 0.1 * fv * (rv.1 - rv.0) * (rv.1 - rv.0) / w,
      }
    }
    let mut moved = false
    for _ in 0..<30 {
      let next = hold(q + step)
      if next == q {
        break
      }
      if slopes(next) is Some(up) &&
        sign * axis_of(up.0, axis) >= sign * axis_of(p, axis) {
        moved = up.0 != p
        q = next
        at = up
        break
      }
      step = step.scale(0.5)
    }
    if !moved {
      break
    }
  }
  Some((q, at.0))
}

///|
/// The region's boundary as chords, close enough to tell inside from outside.
fn Region::outline(
  self : Region,
) -> Array[(@values.Vec2, @values.Vec2)] raise TessError {
  let out = []
  for p in self.pieces {
    let (t0, t1) = p.curve.interval()
    let spans = smooth_spans(Spline(p.curve), t0, t1)
    let each = if p.curve.degree == 1 { 1 } else { 32 }
    let mut a = p.at(t0)
    for i in 1..<spans.length() {
      for k in 1..<(each + 1) {
        let t = spans[i - 1] +
          (spans[i] - spans[i - 1]) * k.to_double() / each.to_double()
        let b = p.at(t.fmin(t1))
        out.push(if p.from <= p.to { (a, b) } else { (b, a) })
        a = b
      }
    }
  }
  out
}

///|
/// The region's outline, its sides sorted into even bands across the inner parameter, so
/// that a line along that parameter meets few of them.
priv struct Outline {
  from : Double
  scale : Double
  bands : Array[Array[(@values.Vec2, @values.Vec2)]]
}

///|
fn Region::sorted_outline(self : Region) -> Outline raise TessError {
  let sides = self.outline()
  let other = 1 - self.inner
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for side in sides {
    for p in [side.0, side.1] {
      lo = lo.fmin(comp(p, other))
      hi = hi.fmax(comp(p, other))
    }
  }
  let count = sides.length().clamp(min=1, max=4096)
  let scale = count.to_double() / (hi - lo)
  let out : Outline = {
    from: lo,
    // All in one band where the sides have no height.
    scale: if scale > 0.0 && scale.is_finite() {
      scale
    } else {
      0.0
    },
    bands: Array::makei(count, _ => []),
  }
  for side in sides {
    let a = out.band(comp(side.0, other))
    let b = out.band(comp(side.1, other))
    for k in a.min(b)..<=a.max(b) {
      out.bands[k].push(side)
    }
  }
  out
}

///|
/// The band of a height; heights beyond the outline fall to the first or last.
fn Outline::band(self : Outline, y : Double) -> Int32 {
  let at = (y - self.from) * self.scale
  let last = self.bands.length() - 1
  if at >= last.to_double() {
    last
  } else if at > 0.0 {
    at.to_int()
  } else {
    0
  }
}

///|
/// Whether the region covers `q`, by the same count its integrals are taken by: the
/// boundary's crossings of the line through it, each weighed by its side of `q` as seen
/// from the anchor.
fn Region::covers(self : Region, outline : Outline, q : @values.Vec2) -> Bool {
  let d = self.inner
  let dom = self.s.domain()
  let mut count = 0
  let images = (d : Int32) => {
    match dom.period_of(d) {
      Some(per) => [-per, 0.0, per]
      None => [0.0]
    }
  }
  for su in images(d) {
    for sv in images(1 - d) {
      let x = comp(q, d) + su
      let y = comp(q, 1 - d) + sv
      for side in outline.bands[outline.band(y)] {
        let ya = comp(side.0, 1 - d)
        let yb = comp(side.1, 1 - d)
        if (ya <= y) == (yb <= y) {
          continue
        }
        let xa = comp(side.0, d)
        let xb = comp(side.1, d)
        let at = xa + (xb - xa) * (y - ya) / (yb - ya)
        let way = if yb > ya { 1 } else { -1 }
        if x >= self.anchor && x < at {
          count += way
        } else if x < self.anchor && x >= at {
          count -= way
        }
      }
    }
  }
  count != 0
}
