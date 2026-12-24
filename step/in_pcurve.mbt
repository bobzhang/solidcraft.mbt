// New in this port: the curve of an edge in the parameters of its face. Exact where the edge
// runs along the surface's own lines (a line or a circle of a surface of revolution), or lies
// in a plane; else a curve of degree 5 through points of it, pieces halved until it is within
// rounding. The original has its kernel make those.

///|
/// How near a fitted curve comes to the points between those it goes through, as a fraction of
/// the face's size in parameters.
const FIT : Double = 1.0e-11

///|
/// The most times a piece is halved.
const MAX_HALVINGS : Int32 = 26

///|
/// The most pieces of one curve, before it is fitted less closely.
const MAX_PIECES : Int32 = 256

///|
/// Where on [0, 1] a piece of degree 5 goes through the edge.
let fit_nodes : Array[Double] = [
  0.0, 0.09549150281252627, 0.3454915028125263, 0.6545084971874737, 0.9045084971874737,
  1.0,
]

///|
/// From values at the nodes to Bézier control values.
let fit_matrix : Array[Array[Double]] = {
  // Gauss and Jordan's elimination of [B | 1], B the Bernstein values at the nodes.
  let n = 6
  let m = fit_nodes.mapi((i, x) => {
    Array::makei(2 * n, j => {
      if j < n {
        @nurbs.bernstein(5, j, x)
      } else if j - n == i {
        1.0
      } else {
        0.0
      }
    })
  })
  for c in 0..<n {
    let mut p = c
    for r in c..<n {
      if m[r][c].abs() > m[p][c].abs() {
        p = r
      }
    }
    let row = m[p]
    m[p] = m[c]
    let d = row[c]
    let row = row.map(x => x / d)
    m[c] = row
    for r in 0..<n {
      if r != c {
        let f = m[r][c]
        m[r] = m[r].mapi((j, x) => x - f * row[j])
      }
    }
  }
  m.map(r => r[n:].to_owned())
}

///|
/// A leg's points in the order of the edge's parameter.
fn Leg::rising(self : Leg) -> Array[Mark] {
  if self.use_.forward {
    self.marks
  } else {
    self.marks.rev()
  }
}

///|
/// How far the curves of a face's edges reach past the box its surface was made for, on each
/// side of it: an edge that bulges between the points it was followed at.
priv struct Past {
  mut left : Double
  mut right : Double
  mut below : Double
  mut above : Double
}

///|
/// Notes a point at `x`, `y` in the box, and gives the nearest one in it.
fn Past::bound(
  self : Past,
  x : Double,
  y : Double,
  domain : ((Double, Double), (Double, Double)),
) -> Vec2 {
  let ((u0, u1), (v0, v1)) = domain
  self.left = fmax(self.left, u0 - x)
  self.right = fmax(self.right, x - u1)
  self.below = fmax(self.below, v0 - y)
  self.above = fmax(self.above, y - v1)
  @values.vec2(fmax(u0, fmin(u1, x)), fmax(v0, fmin(v1, y)))
}

///|
/// The edge's curve in the chart's (u, v) for one use of it.
fn pcurve_on(
  rim : Rim,
  leg : Leg,
  locus : Locus,
  chart : Chart,
  shift : (Double, Double),
  surface : Int64,
  past : Past,
) -> @brep.Curve2 raise StepError {
  let (lo, hi) = rim.interval
  if locus.kind is Flat(at) {
    return flat_pcurve(rim, at)
  }
  let marks = leg
    .rising()
    .map(m => { ..m, a: m.a + shift.0, b: m.b + shift.1, })
  if locus.kind is Net(_, _) &&
    given_pcurve(rim, marks, locus, surface) is Some(c) &&
    bounded(c, chart.domain) is Some(c) {
    return c
  }
  let ((u0, u1), (v0, v1)) = chart.domain
  let size = @values.vec2(u1 - u0, v1 - v0)
  // The native parameters at t: near the line between the points either side of it.
  let mut at = 1
  let native = (t : Double) => {
    while at > 1 && t < marks[at - 1].t {
      at -= 1
    }
    while at + 1 < marks.length() && t > marks[at].t {
      at += 1
    }
    let (m, n) = (marks[at - 1], marks[at])
    if t == m.t {
      return m
    }
    if t == n.t {
      return n
    }
    let f = (t - m.t) / (n.t - m.t)
    let hint = (m.a + f * (n.a - m.a), m.b + f * (n.b - m.b))
    match locus.locate(rim.point(t), Some(hint)) {
      Some(s) => { t, a: s.a, b: s.b, }
      None => raise Refused("an edge that can't be found on its surface")
    }
  }
  let param = (m : Mark) => {
    past.bound(chart.u.param(m.a), chart.v.param(m.b), chart.domain)
  }
  // Pieces end where the edge's own do and where it passes from one piece of the surface to
  // the next.
  let breaks = rim.breaks()
  let ends = (joints : Array[Double], of : (Mark) -> Double) => {
    for x in joints {
      for i in 1..<marks.length() {
        let (m, n) = (marks[i - 1], marks[i])
        let (d0, d1) = (of(m) - x, of(n) - x)
        if d0 * d1 < 0.0 {
          let mut p = m.t
          let mut q = n.t
          for _ in 0..<60 {
            let mid = 0.5 * (p + q)
            if !(p < mid && mid < q) {
              break
            }
            if (of(native(mid)) - x) * d0 > 0.0 {
              p = mid
            } else {
              q = mid
            }
          }
          breaks.push(0.5 * (p + q))
        }
      }
    }
  }
  ends(chart.u.joints(), m => m.a)
  ends(chart.v.joints(), m => m.b)
  breaks.sort()
  let tiny = 1.0e-11 * (hi - lo)
  let pieces = [lo]
  for t in breaks {
    if t > pieces[pieces.length() - 1] + tiny && t < hi - tiny {
      pieces.push(t)
    }
  }
  pieces.push(hi)
  if steady(pieces, t => param(native(t)), size) is Some(c) {
    return c
  }
  // Degree 5. An edge off its surface is not followed closer than a part of how far it is off:
  // its nearest points turn sharply where the surface ends.
  let mut near = fmax(1.0e-10, 0.01 * leg.off)
  for _ in 0..<5 {
    let made = fitted(
      pieces,
      t => {
        let m = native(t)
        (m, param(m))
      },
      (m, du, dv) => {
        if du.abs() <= FIT * size.x && dv.abs() <= FIT * size.y {
          return true
        }
        match locus.derivs(m.a, m.b) {
          Some((_, su, sv)) => (su.scale(du) + sv.scale(dv)).len() <= near
          None => false
        }
      },
    )
    if made is Some((knots, points)) {
      return Spline(
        knots~,
        points=points.map(p => past.bound(p.x, p.y, chart.domain)),
      )
    }
    near = 30.0 * near
  }
  raise NotCovered(
    "not supported yet: an edge too wild to follow on its surface",
  )
}

///|
/// A curve of degree 5 through `f` over `pieces`, halved until it is `good` between the points
/// it goes through; `None` when that takes too many.
fn fitted(
  pieces : Array[Double],
  f : (Double) -> (Mark, Vec2) raise StepError,
  good : (Mark, Double, Double) -> Bool,
) -> (Array[Double], Array[Vec2])? raise StepError {
  let (lo, hi) = (pieces[0], pieces[pieces.length() - 1])
  let most = pieces.length() + MAX_PIECES
  let knots = [lo, lo, lo, lo, lo, lo]
  let points : Array[Vec2] = []
  let todo : Array[(Double, Double, Int32)] = []
  for i in 1..<pieces.length() {
    let k = pieces.length() - i
    todo.push((pieces[k - 1], pieces[k], 0))
  }
  let mut made = 0
  while todo.pop() is Some((p, q, depth)) {
    let values = fit_nodes.mapi((i, x) => {
      let t = if i == 0 { p } else if i == 5 { q } else { p + (q - p) * x }
      f(t).1
    })
    let bezier = fit_matrix.mapi((i, row) => {
      if i == 0 {
        values[0]
      } else if i == 5 {
        values[5]
      } else {
        let mut x = 0.0
        let mut y = 0.0
        for j, k in row {
          x += k * values[j].x
          y += k * values[j].y
        }
        @values.vec2(x, y)
      }
    })
    let mut fits = true
    if depth < MAX_HALVINGS && q - p > 1.0e-9 * (hi - lo) {
      for i in 0..<5 {
        let x = 0.5 * (fit_nodes[i] + fit_nodes[i + 1])
        let (m, want) = f(p + (q - p) * x)
        let mut u = 0.0
        let mut v = 0.0
        for j, c in bezier {
          let b = @nurbs.bernstein(5, j, x)
          u += b * c.x
          v += b * c.y
        }
        if !good(m, u - want.x, v - want.y) {
          fits = false
          break
        }
      }
    }
    if !fits {
      let mid = 0.5 * (p + q)
      todo.push((mid, q, depth + 1))
      todo.push((p, mid, depth + 1))
      continue
    }
    made += 1
    if made > most {
      return None
    }
    if points.is_empty() {
      points.push(bezier[0])
    }
    for i in 1..<6 {
      points.push(bezier[i])
    }
    for _ in 0..<(if q == hi { 6 } else { 5 }) {
      knots.push(q)
    }
  }
  Some((knots, points))
}

///|
/// The curve of straight pieces, each run along as a ratio of linear functions, that goes
/// through `f` over `pieces`: exact for a circle about the axis of a surface of revolution or a
/// line along it, whose arcs and the surface's are quarter turns each run along in such a way.
fn steady(
  pieces : Array[Double],
  f : (Double) -> Vec2 raise StepError,
  size : Vec2,
) -> @brep.Curve2? raise StepError {
  let n = pieces.length() - 1
  if n > 64 {
    return None
  }
  let ends = pieces.map(f)
  let near = (p : Vec2, q : Vec2) => {
    (p.x - q.x).abs() <= 1.0e-12 * size.x + 4.0e-16 * p.x.abs() &&
    (p.y - q.y).abs() <= 1.0e-12 * size.y + 4.0e-16 * p.y.abs()
  }
  let weights = [1.0]
  let mut even = true
  for i in 0..<n {
    let (a, z) = (ends[i], ends[i + 1])
    let (p, q) = (pieces[i], pieces[i + 1])
    let mid = f(0.5 * (p + q))
    let (du, dv) = ((z.x - a.x) / size.x, (z.y - a.y) / size.y)
    // Where the middle is between the ends says the ratio of their weights.
    let at = if du.abs() >= dv.abs() {
      if du == 0.0 {
        return None
      }
      (mid.x - a.x) / (z.x - a.x)
    } else {
      (mid.y - a.y) / (z.y - a.y)
    }
    if !(at > 1.0e-3 && at < 0.999) {
      return None
    }
    let w = at / (1.0 - at)
    let w = if (w - 1.0).abs() < 1.0e-11 { 1.0 } else { w }
    if w != 1.0 {
      even = false
    }
    for x in [0.125, 0.3, 0.7, 0.875] {
      let g = w * x / (1.0 - x + w * x)
      let on = @values.vec2(a.x + g * (z.x - a.x), a.y + g * (z.y - a.y))
      if !near(f(p + (q - p) * x), on) {
        return None
      }
    }
    weights.push(weights[i] * w)
  }
  let (lo, hi) = (pieces[0], pieces[n])
  if even {
    // One straight line where the pieces run on.
    let (a, z) = (ends[0], ends[n])
    let mut straight = true
    for i in 1..<n {
      let g = (pieces[i] - lo) / (hi - lo)
      if !near(
          ends[i],
          @values.vec2(a.x + g * (z.x - a.x), a.y + g * (z.y - a.y)),
        ) {
        straight = false
      }
    }
    if straight {
      return Some(Spline(knots=[lo, lo, hi, hi], points=[a, z]))
    }
  }
  let knots = [lo, ..pieces, hi]
  if even {
    Some(Spline(knots~, points=ends))
  } else {
    Some(
      RationalSpline(
        knots~,
        homogeneous=ends.mapi((i, p) => {
          let w = weights[i]
          @values.vec3(p.x * w, p.y * w, w)
        }),
      ),
    )
  }
}

///|
/// The curve in a plane's own axes: exact.
fn flat_pcurve(rim : Rim, at : Placement) -> @brep.Curve2 raise StepError {
  let y = at.y()
  let flat = (p : Vec3) => {
    let d = p - at.origin
    @values.vec2(d.dot(at.x), d.dot(y))
  }
  let (lo, hi) = rim.interval
  match rim.eval {
    Line(o, d) =>
      Spline(knots=[lo, lo, hi, hi], points=[
        flat(o + d.scale(lo)),
        flat(o + d.scale(hi)),
      ])
    Spline(knots, points) => {
      let p = knots.length() - points.length() - 1
      let (knots, points) = if knots[0] == lo && knots[knots.length() - 1] == hi {
        (knots, points)
      } else {
        @nurbs.segment(p, knots, points, lo, hi) catch {
          e =>
            raise Refused("an edge's curve that can't be cut: \{e.message()}")
        }
      }
      if points.iter().all(p => p.w == 1.0) {
        Spline(knots~, points=points.map(p => flat(p.xyz())))
      } else {
        RationalSpline(
          knots~,
          homogeneous=points.map(p => {
            let q = flat(p.xyz().scale(1.0 / p.w))
            @values.vec3(q.x * p.w, q.y * p.w, p.w)
          }),
        )
      }
    }
    _ => raise Refused("an edge's curve that is no line and no B-spline")
  }
}

///|
/// A curve with its control points in the domain, if they are but for rounding.
fn bounded(
  c : @brep.Curve2,
  domain : ((Double, Double), (Double, Double)),
) -> @brep.Curve2? {
  let ((u0, u1), (v0, v1)) = domain
  let (du, dv) = (1.0e-9 * (u1 - u0), 1.0e-9 * (v1 - v0))
  let fits = (u : Double, v : Double) => {
    u >= u0 - du && u <= u1 + du && v >= v0 - dv && v <= v1 + dv
  }
  let clamp = (x : Double, lo : Double, hi : Double) => fmax(lo, fmin(hi, x))
  match c {
    Spline(knots~, points~) => {
      guard points.iter().all(p => fits(p.x, p.y)) else { return None }
      Some(
        Spline(
          knots~,
          points=points.map(p => {
            @values.vec2(clamp(p.x, u0, u1), clamp(p.y, v0, v1))
          }),
        ),
      )
    }
    RationalSpline(knots~, homogeneous~) => {
      guard homogeneous.iter().all(p => fits(p.x / p.z, p.y / p.z)) else {
        return None
      }
      Some(
        RationalSpline(
          knots~,
          homogeneous=homogeneous.map(p => {
            @values.vec3(
              clamp(p.x, u0 * p.z, u1 * p.z),
              clamp(p.y, v0 * p.z, v1 * p.z),
              p.z,
            )
          }),
        ),
      )
    }
  }
}

///|
/// The file's own curve in the surface's parameters, where it gives one that runs with the
/// edge.
fn given_pcurve(
  rim : Rim,
  marks : Array[Mark],
  locus : Locus,
  surface : Int64,
) -> @brep.Curve2? {
  let (lo, hi) = rim.interval
  let (pa, pb) = locus.period
  for
    g in [
      ..rim.given.map(g => (g.0, g.1, false)),
      ..rim.given.map(g => (g.0, g.1, true)),
    ] {
    let (of, c, turned) = g
    guard of == surface else { continue }
    let points = c.homogeneous()
    guard clamped_spline(c.knots, points) is Some((knots, points)) &&
      knots[0] == lo &&
      knots[knots.length() - 1] == hi else {
      continue
    }
    // (a net closed along v was turned over)
    let points = if turned {
      points.map(p => { ..p, x: p.y, y: p.x, })
    } else {
      points
    }
    guard spline_point(knots, points, marks[0].t) is Some(p) else { continue }
    let shift = @values.vec3(
      towards(p.x, marks[0].a, pa) - p.x,
      towards(p.y, marks[0].b, pb) - p.y,
      0.0,
    )
    let close = marks
      .iter()
      .all(m => {
        spline_point(knots, points, m.t) is Some(q) &&
        locus.point(q.x, q.y) is Some(on) &&
        rim.eval.point(m.t) is Some(at) &&
        on.dist(at) <= fmax(rim.tolerance, 1.0e-9) &&
        ((q.x + shift.x - m.a).abs() <= 0.05 * fmax(pa, 1.0e-300) || pa == 0.0) &&
        ((q.y + shift.y - m.b).abs() <= 0.05 * fmax(pb, 1.0e-300) || pb == 0.0)
      })
    if !close {
      continue
    }
    let moved = (p : HPoint) => p.xyz().scale(1.0 / p.w) + shift
    return Some(
      if points.iter().all(p => p.w == 1.0) {
        Spline(
          knots~,
          points=points.map(p => {
            let q = moved(p)
            @values.vec2(q.x, q.y)
          }),
        )
      } else {
        RationalSpline(
          knots~,
          homogeneous=points.map(p => {
            let q = moved(p)
            @values.vec3(q.x * p.w, q.y * p.w, p.w)
          }),
        )
      },
    )
  }
  None
}
