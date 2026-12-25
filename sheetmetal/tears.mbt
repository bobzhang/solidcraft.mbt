// The torn ends of bends at a corner, ported from crates/doc/src/sheet_surface_convert.rs
// (`tear`, `anchor_plane`) and crates/feature-sheet-metal/src/flat/layout.rs (`torn`, `spline`,
// `clamped_rates`).

///|
/// How many turns round a bend a torn end is looked at.
const TEAR_SAMPLES : Int32 = 64

///|
/// The most cubics one run of a torn end is made of.
const MAX_TEAR_SPANS : Int32 = 16

///|
/// The torn ends of the two bends at a corner where a rip parts their other panels: along each
/// bend's anchors where it ends on its first and second panel, and the tear's plane. None at a
/// corner no rip closes. Fails with the reason a tear can't be made.
fn Sheet::tear(
  self : Sheet,
  bent : Array[BendEdge],
  places : Array[@geom.Rigid3],
  rips : Array[RipEdge],
  k : BendCorner,
  near : (@values.Vec3, @values.Vec3) -> Bool,
) -> Result[Array[(Double, Double, Relief)]?, String] raise SheetError {
  let t = self.rule.thickness
  let bends = [at(bent, k.ends.0.0), at(bent, k.ends.1.0)]
  let walls = bends.map(b => if b.a.panel == k.panel { b.b } else { b.a })
  let (w0, w1) = (at(walls, 0).panel, at(walls, 1).panel)
  let mut found = None
  let mut r = 0
  for joint in self.joints {
    guard joint.kind is Ripped(rip) else { continue }
    let edge = at(rips, r)
    r += 1
    let end = if near(edge.ends.0, k.v) {
      0
    } else if near(edge.ends.1, k.v) {
      1
    } else {
      continue
    }
    let pair = edge.panels
    if (pair == (w0, w1) || pair == (w1, w0)) &&
      (if end == 0 { edge.planes.0 } else { edge.planes.1 }) is Some(m) {
      found = Some((joint, rip, end, m))
      break
    }
  }
  guard found is Some((joint, rip, end, m)) else { return Ok(None) }
  let cut = rip.lap.cuts(rip.turn, t)
  let out = []
  for n, b in bends {
    let wall = at(walls, n)
    let corner_at = if n == 0 { k.at.0 } else { k.at.1 }
    let first = joint.a.panel == wall.panel
    let (edge, back) = if first { (rip.a, cut.0) } else { (rip.b, -cut.1) }
    let point = if end == 0 { edge.0 } else { edge.1 }
    guard (edge.1 - edge.0).unit2() is Some(way) else {
      return Err("a rip's edge has no length")
    }
    let side = if b.a.panel == wall.panel { 1.0 } else { -1.0 }
    let tangent = wall.origin + wall.dir.left().scale(side * b.setback)
    guard cross_lines(tangent, wall.dir, point + way.left().scale(back), way)
      is Some(q) else {
      return Err("a bend runs along the rip")
    }
    let wall_at = (q - wall.origin).dot2(wall.dir)
    let own = if first { m } else { -m }
    // the plane in the bend's frame: along the joint, toward the material, toward the second panel
    let place = at(places, b.a.panel)
    let o = placed(place, b.a.origin, 0.0)
    let x = place.vector(lifted(b.a.dir, 0.0))
    let y = place.z
    let normal = v3(own.dot(x), own.dot(y), own.dot(x.cross(y)))
    let relief = Torn(normal, (k.v - o).dot(own))
    out.push(
      if b.a.panel == k.panel {
        (corner_at, wall_at, relief)
      } else {
        (wall_at, corner_at, relief)
      },
    )
  }
  Ok(Some(out))
}

///|
/// A torn end of a bend's zone in the flat, from `u.0` along the joint on the first panel's
/// tangent line to `u.1` on the second's: where the bend's metal keeps off the tear's plane by as
/// much as the ends give in proportion.
fn JointFrame::torn(
  self : JointFrame,
  bend : Bend,
  rule : Rule,
  normal : @values.Vec3,
  offset : Double,
  u : (Double, Double),
) -> Array[@values.Seg2] raise SheetError {
  let t = rule.thickness
  let theta = bend.angle
  let neutral = bend.neutral(rule)
  let setback = bend.setback(rule)
  let (from, to) = u
  if !(normal.x.abs() > 1.0e-9 && neutral > 0.0 && theta > 0.0) {
    return [
      Line(a=self.at(from, -setback), b=self.at(to, theta * neutral - setback)),
    ]
  }
  let off = (along : Double, phi : Double, depth : Double) => {
    let p = bend.wrap(rule, phi, depth)
    v3(along, p.x, p.y).dot(normal) - offset
  }
  let least = (along : Double, phi : Double) => {
    fmin(off(along, phi, 0.0), off(along, phi, t))
  }
  let (c0, c1) = (least(from, 0.0), least(to, theta))
  let need = (phi : Double) => {
    let clear = c0 + (c1 - c0) * phi / theta
    let one = (depth : Double) => {
      from + (clear - off(from, phi, depth)) / normal.x
    }
    (one(0.0), one(t))
  }
  let deep = (phi : Double) => {
    let (sheet, deep) = need(phi)
    if normal.x > 0.0 {
      deep > sheet
    } else {
      deep < sheet
    }
  }
  let place = (phi : Double) => {
    let (sheet, deep) = need(phi)
    let along = if normal.x > 0.0 {
      fmax(sheet, deep)
    } else {
      fmin(sheet, deep)
    }
    self.at(along, phi * neutral - setback)
  }
  // it turns a corner where the face nearer the plane changes
  let breaks = [0.0]
  let mid = (k : Int32) => {
    theta * (k.to_double() + 0.5) / TEAR_SAMPLES.to_double()
  }
  for k in 1..<TEAR_SAMPLES {
    let mut lo = mid(k - 1)
    let mut hi = mid(k)
    let side = deep(lo)
    if side == deep(hi) {
      continue
    }
    for _ in 0..<60 {
      let m = (lo + hi) / 2.0
      if deep(m) == side {
        lo = m
      } else {
        hi = m
      }
    }
    breaks.push((lo + hi) / 2.0)
  }
  breaks.push(theta)
  let out = []
  for i in 1..<breaks.length() {
    guard spline(place, at(breaks, i - 1), at(breaks, i)) is Some(run) else {
      raise Refused(
        "a torn end of the zone strays further from the curve it follows than its tolerance",
      )
    }
    out.append(run)
  }
  out
}

///|
/// Cubics joined with no change of curvature, within `TEAR_TOL` of the curve `place` from `a` to
/// `b`. None where `MAX_TEAR_SPANS` of them don't do.
fn spline(
  place : (Double) -> @values.Vec2,
  a : Double,
  b : Double,
) -> Array[@values.Seg2]? raise SheetError {
  let rate = (x : Double, h : Double) => {
    (place(x).scale(-3.0) + place(x + h).scale(4.0) - place(x + 2.0 * h)).scale(
      1.0 / (2.0 * h),
    )
  }
  let step = (b - a) * 1.0e-5
  let (start, end) = (rate(a, step), rate(b, -step))
  for spans in 1..<=MAX_TEAR_SPANS {
    let h = (b - a) / spans.to_double()
    let points = []
    for i in 0..<=spans {
      points.push(place(a + h * i.to_double()))
    }
    let rates = clamped_rates(points, h, start, end)
    let segs : Array[@values.Seg2] = []
    for i in 0..<spans {
      let (p, q) = (at(points, i), at(points, i + 1))
      segs.push(
        Cubic(
          p0=p,
          p1=p + at(rates, i).scale(h / 3.0),
          p2=q - at(rates, i + 1).scale(h / 3.0),
          p3=q,
        ),
      )
    }
    let mut strays = false
    for k in 0..<=TEAR_SAMPLES {
      let x = k.to_double() / TEAR_SAMPLES.to_double() * spans.to_double()
      let i = Int32::min(x.floor().to_int(), spans - 1)
      if !(at(segs, i).point_at(x - i.to_double()).dist2(place(a + h * x)) <=
        TEAR_TOL) {
        strays = true
        break
      }
    }
    if !strays {
      return Some(segs)
    }
  }
  None
}

///|
/// The rates at evenly spaced points of a cubic spline through them, `start` and `end` at its ends.
fn clamped_rates(
  points : Array[@values.Vec2],
  h : Double,
  start : @values.Vec2,
  end : @values.Vec2,
) -> Array[@values.Vec2] raise SheetError {
  let n = points.length() - 1
  let m = Array::make(n + 1, start)
  put(m, n, end)
  if n < 2 {
    return m
  }
  let diag = Array::make(n + 1, 4.0)
  let rhs = Array::make(n + 1, v2(0.0, 0.0))
  for i in 1..<n {
    put(rhs, i, (at(points, i + 1) - at(points, i - 1)).scale(3.0 / h))
  }
  put(rhs, 1, at(rhs, 1) - start)
  put(rhs, n - 1, at(rhs, n - 1) - end)
  for i in 2..<n {
    let f = 1.0 / at(diag, i - 1)
    put(diag, i, at(diag, i) - f)
    put(rhs, i, at(rhs, i) - at(rhs, i - 1).scale(f))
  }
  for i = n - 1; i >= 1; i = i - 1 {
    let next = if i + 1 < n { at(m, i + 1) } else { v2(0.0, 0.0) }
    put(m, i, (at(rhs, i) - next).scale(1.0 / at(diag, i)))
  }
  m
}
