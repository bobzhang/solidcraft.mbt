// Ported from solidcore-kernel: sweep/skin_ends.rs (`end_tangents_of`, `skin_with_end_tangents`
// without drafts, `skin_through_hermite`, `skin_leaving`, `turned_field`, `AngleFrame`,
// `plane_of`), and crates/kernel-solidcore/src/loft_shape.rs (`ends`, `leaves`): how a loft
// leaves its first section and arrives at its last. The proof that a conditioned wall does not
// fold (`leave_regular`) is this port's own: the same condition, tried on fewer pieces.

///|
/// How smoothly a loft meets the straight extrusion of an end section square to its plane.
#derive(Eq, @debug.Debug)
pub(all) enum Continuity {
  /// Only through the section.
  G0
  /// Tangent to it.
  G1
  /// With no bend across the section.
  G2
  /// With no change of that bend.
  G3
}

///|
/// How a loft leaves an end section, measured against the loft without it.
#derive(Eq, @debug.Debug)
pub(all) struct Leave {
  /// Degrees the walls turn about the section's outline, outward when positive; within 85.
  angle : Double
  /// How far they go before turning towards the next section: above 0 and below 3.
  strength : Double
}

///|
pub fn Leave::default() -> Leave {
  { angle: 0.0, strength: 1.0, }
}

///|
fn Leave::is_default(self : Leave) -> Bool {
  self.angle == 0.0 && self.strength == 1.0
}

///|
fn Continuity::order(self : Continuity) -> Int32 {
  match self {
    G0 => 0
    G1 => 1
    G2 => 2
    G3 => 3
  }
}

///|
/// The ends of a loft in the order it is built.
priv enum Ends {
  Free
  /// Square to the sections' planes with so many derivatives fixed (0: free).
  Square(Int32, Int32)
  Leaving(Leave, Leave)
}

///|
fn Ends::of(
  continuity : (Continuity, Continuity),
  leave : (Leave, Leave),
  reversed : Bool,
) -> Ends raise LoftError {
  for end, l in [leave.0, leave.1] {
    if !(l.angle.abs() <= 85.0 && l.strength > 0.0 && l.strength < 3.0) {
      let which = if end == 0 { "first" } else { "last" }
      raise Invalid(
        "the loft's \{which} section takes an angle within 85 degrees either way and a strength above 0 and below 3",
      )
    }
  }
  let plain = leave.0.is_default() && leave.1.is_default()
  let (a, b) = (continuity.0.order(), continuity.1.order())
  if a == 0 && b == 0 {
    return if plain {
      Free
    } else if reversed {
      Leaving(leave.1, leave.0)
    } else {
      Leaving(leave.0, leave.1)
    }
  }
  if !plain {
    raise Invalid(
      "an end angle or strength needs both ends of the loft at g0: set the continuity to g0, or set both ends back to angle 0 and strength 1",
    )
  }
  if reversed {
    Square(b, a)
  } else {
    Square(a, b)
  }
}

///|
/// The skins of a loft's loops with its ends square to their planes.
fn square_skins(
  layers : Array[Array[SectionCurve]],
  planes : Array[(@values.Vec3, @values.Vec3)],
  orders : (Int32, Int32),
  tol : Double,
  measured : Bool,
  weights~ : (Double, Double) = (1.0, 1.0),
) -> Array[Skin] raise LoftError {
  let last = planes.length() - 1
  // the end section's normal on the side the skin runs to
  let side = (i : Int32, run : @values.Vec3) => {
    let normal = planes[i].1
    let h = normal.dot(run)
    if h > tol {
      normal
    } else if h < -tol {
      normal.scale(-1.0)
    } else {
      raise Failed(
        "the next section's centre lies in the end section's plane: no side to leave to",
      )
    }
  }
  let first = if orders.0 > 0 {
    Some(side(0, planes[1].0 - planes[0].0))
  } else {
    None
  }
  let ending = if orders.1 > 0 {
    Some(side(last, planes[last].0 - planes[last - 1].0))
  } else {
    None
  }
  let out : Array[Skin] = []
  for sections in layers {
    let curves = compatible(sections)
    let ts = chord_params(curves, measured)
    let field = (at_ : Int32, beside : Int32, unit : @values.Vec3) => {
      let dt = (ts[beside] - ts[at_]).abs()
      guard dt > 0.0 else {
        raise Failed("no parameter step between an end section and the next")
      }
      let unit = unit.scale(1.0 / unit.len())
      curves[at_].points.mapi((j, p) => {
        let length = (if at_ == 0 { weights.0 } else { weights.1 }) *
          distance(h_point(p), h_point(curves[beside].points[j])) /
          dt
        let d = unit.scale(length)
        hp(d.x * p.w, d.y * p.w, d.z * p.w, 0.0)
      })
    }
    let start = match first {
      Some(u) => Some(field(0, 1, u))
      None => None
    }
    let end = match ending {
      Some(u) => Some(field(last, last - 1, u))
      None => None
    }
    out.push(
      if orders.0 <= 1 && orders.1 <= 1 {
        skin_through(curves, 3, ts, start, end)
      } else {
        skin_hermite(curves, ts, start, orders.0, end, orders.1)
      },
    )
  }
  out
}

///|
/// The skin through the sections whose ends fix so many derivatives: the first one as given,
/// those past it 0.
fn skin_hermite(
  curves : Array[SectionCurve],
  ts : Array[Double],
  start : Array[@geom.HPoint]?,
  rs : Int32,
  end : Array[@geom.HPoint]?,
  re : Int32,
) -> Skin raise LoftError {
  let k = ts.length() - 1
  let most = if rs > re { rs } else { re }
  let p = if most + 1 > 3 { most + 1 } else { 3 }
  let n = k + rs + re
  for i in 1..<=k {
    guard ts[i] > ts[i - 1] else {
      raise Failed("two of the loft's sections have one parameter")
    }
  }
  // the parameters with each end repeated once for each derivative, averaged
  let s = Array::make(rs + 1, ts[0])
  for i in 1..<k {
    s.push(ts[i])
  }
  for _ in 0..<=re {
    s.push(ts[k])
  }
  let knots = Array::make(p + 1, ts[0])
  for j in 1..<=(n - p) {
    let mut sum = 0.0
    for i in j..<(j + p) {
      sum = sum + s[i]
    }
    knots.push(sum * (1.0 / p.to_double()))
  }
  for _ in 0..<=p {
    knots.push(ts[k])
  }
  let a : Array[Array[Double]] = []
  let b : Array[Array[@geom.HPoint]] = []
  let zeros = Array::make(curves[0].points.length(), hp(0.0, 0.0, 0.0, 0.0))
  // the derivative of order `d` at an end in the control points there: differences of the
  // rows of the derivative's own control points
  let end_row = (d : Int32, at_end : Bool) => {
    let mut rows = Array::makei(n + 1, i => {
      Array::makei(n + 1, j => if i == j { 1.0 } else { 0.0 })
    })
    let mut u = knots
    let mut q = p
    for _ in 0..<d {
      let next : Array[Array[Double]] = []
      for i in 0..<(rows.length() - 1) {
        let f = q.to_double() / (u[i + q + 1] - u[i + 1])
        next.push(Array::makei(n + 1, j => f * (rows[i + 1][j] - rows[i][j])))
      }
      rows = next
      u = u[1:u.length() - 1].to_owned()
      q = q - 1
    }
    if at_end {
      rows[rows.length() - 1]
    } else {
      rows[0]
    }
  }
  a.push(end_row(0, false))
  b.push(curves[0].points.copy())
  for d in 1..<=rs {
    a.push(end_row(d, false))
    b.push(if d == 1 && start is Some(f) { f.copy() } else { zeros.copy() })
  }
  for i in 1..<k {
    let (span, values) = basis_at(knots, p, ts[i])
    let row = Array::make(n + 1, 0.0)
    for j, v in values {
      row[span - p + j] = v
    }
    a.push(row)
    b.push(curves[i].points.copy())
  }
  for d in 1..<=re {
    a.push(end_row(d, true))
    b.push(if d == 1 && end is Some(f) { f.copy() } else { zeros.copy() })
  }
  a.push(end_row(0, true))
  b.push(curves[k].points.copy())
  let rational = curves.iter().any(c => c.is_rational())
  let rows = solved(a, b).map(r => {
    r.map(h => if rational { h } else { { ..h, w: 1.0, } })
  })
  for r in rows {
    for h in r {
      guard h_finite(h) && h.w > 0.0 else {
        raise Failed(
          "the skin through the sections has a weight of zero or less",
        )
      }
    }
  }
  {
    u_degree: p,
    v_degree: curves[0].degree,
    u_knots: knots,
    v_knots: curves[0].knots,
    rows,
  }
}

///|
/// The loft without conditions, made again with both ends conditioned against it.
fn leaving_skins(
  layers : Array[Array[SectionCurve]],
  leaves : (Leave, Leave),
  tol : Double,
  measured : Bool,
  planes : Array[(@values.Vec3, @values.Vec3)],
  degree : Int32,
) -> Array[Skin] raise LoftError {
  if layers.length() > 1 && (leaves.0.angle != 0.0 || leaves.1.angle != 0.0) {
    raise Invalid(
      "not supported yet: an end angle on a loft whose sections have holes",
    )
  }
  let (natural, params) = unconditioned(layers, degree, planes, tol, measured)
  let out : Array[Skin] = []
  for l, sections in layers {
    let curves = compatible(sections)
    let ts = match params {
      Some(p) => p
      None => chord_params(curves, measured)
    }
    let last = curves.length() - 1
    let today = natural[l]
    let p = today.u_degree
    let k = today.u_knots
    let n = today.rows.length() - 1
    let step = (i : Int32) => {
      let f = p.to_double() / (at(k, i + p + 1) - at(k, i + 1))
      today.rows[i + 1].mapi((j, q) => combine2(f, q, -f, today.rows[i][j]))
    }
    let field = (
      d : Array[@geom.HPoint],
      section : SectionCurve,
      leave : Leave,
      end : Int32,
    ) => {
      let sign = if end == 0 { 1.0 } else { -1.0 }
      let into = d.map(q => h_scaled(q, sign))
      let turned = if leave.angle == 0.0 {
        into
      } else {
        turned_field(section, into, leave.angle * PI / 180.0, end)
      }
      turned.map(q => h_scaled(q, leave.strength * sign))
    }
    let start = field(step(0), curves[0], leaves.0, 0)
    let end = field(step(n - 1), curves[last], leaves.1, 1)
    let skin = skin_through(curves, 3, ts, Some(start), Some(end))
    if !skin.is_regular() {
      let which = match (leaves.0.is_default(), leaves.1.is_default()) {
        (false, false) => "at both ends"
        (false, true) => "at the first section"
        _ => "at the last section"
      }
      raise Unsupported(
        "the loft's walls may fold with the angle and strength \{which}: lower the strength or the angle",
      )
    }
    out.push(skin)
  }
  out
}

///|
/// The unit normal of the plane the points lie in within `MODEL_TOL`, either way round.
fn plane_of(points : Array[@values.Vec3]) -> @values.Vec3? {
  let n = points.length()
  if n < 3 {
    return None
  }
  let mut mean = v3(0.0, 0.0, 0.0)
  for p in points {
    mean = mean + p
  }
  let mean = mean.scale(1.0 / n.to_double())
  let farthest = (items : Array[@values.Vec3]) => {
    let mut best = items[0]
    for x in items {
      if x.len() >= best.len() {
        best = x
      }
    }
    best
  }
  let far = farthest(points.map(p => p - mean))
  guard @geom.vector_unit(farthest(points.map(p => far.cross(p - mean))))
    is Some(normal) else {
    return None
  }
  if points.iter().all(p => (p - mean).dot(normal).abs() <= MODEL_TOL) {
    Some(normal)
  } else {
    None
  }
}

///|
/// Twice the area a closed curve sweeps about `n`.
fn swept_about(c : SectionCurve, n : @values.Vec3) -> Double raise LoftError {
  let origin = c.first()
  let mut area = 0.0
  for span in beziers(c).0 {
    let start = h_point(span[0])
    let end = h_point(span[span.length() - 1])
    let one : SectionCurve = {
      degree: c.degree,
      knots: Array::makei(2 * c.degree + 2, i => {
        if i <= c.degree {
          0.0
        } else {
          1.0
        }
      }),
      points: span,
    }
    let mut bulge = 0.0
    for x in @nurbs.gauss_8 {
      let t = 0.5 + 0.5 * x.0
      let (left, _) = split_span(one.points, t)
      let (p, d, _) = span_end_derivs(left, t, true)
      bulge = bulge + x.1 * 0.5 * (p - start).cross(d).dot(n)
    }
    area = area + (start - origin).cross(end - start).dot(n) + bulge
  }
  area
}

///|
/// The leaving derivatives `field` (homogeneous, one for each control point, into the loft)
/// turned by `angle` radians about the section's tangent.
fn turned_field(
  section : SectionCurve,
  field : Array[@geom.HPoint],
  angle : Double,
  end : Int32,
) -> Array[@geom.HPoint] raise LoftError {
  let which = if end == 0 { "first" } else { "last" }
  let flat = () => {
    Invalid(
      "loft: the \{which} section's angle turns the loft into the section's plane",
    )
  }
  let off = () => {
    Invalid(
      "loft: an angle at the \{which} section needs a section that lies in a plane",
    )
  }
  let points = section.points.map(h_point)
  let euclid = field.mapi((j, l) => {
    (v3(l.x, l.y, l.z) - points[j].scale(l.w)).scale(1.0 / section.points[j].w)
  })
  guard plane_of(points) is Some(plane) else { raise off() }
  let mut height = 0.0
  for l in euclid {
    height = height + l.dot(plane)
  }
  let n = if height > 0.0 {
    plane
  } else if height < 0.0 {
    plane.scale(-1.0)
  } else {
    raise flat()
  }
  let winding = swept_about(section, n)
  if winding == 0.0 || !winding.is_finite() {
    raise off()
  }
  let outward = (t : @values.Vec3) => {
    if winding > 0.0 {
      t.cross(n)
    } else {
      n.cross(t)
    }
  }
  let (cos, sin) = (@det.cos(angle), @det.sin(angle))
  let inside = (l : @values.Vec3, t : @values.Vec3) => {
    let nn = outward(t)
    let (al, h) = (l.dot(nn), l.dot(n))
    t.scale(l.dot(t)) +
    nn.scale(al * cos + h * sin) +
    n.scale(h * cos - al * sin)
  }
  // the tangents in the plane where each span starts and ends
  let p = section.degree
  let (spans, _) = beziers(section)
  let in_plane = (d : @values.Vec3) => {
    match @geom.vector_unit(d) {
      Some(t) => @geom.vector_unit(t - n.scale(t.dot(n)))
      None => None
    }
  }
  let breaks : Array[Double] = [at(section.knots, 0)]
  for e in interior(p, section.knots) {
    breaks.push(e.0)
  }
  breaks.push(at(section.knots, section.knots.length() - 1))
  let count = spans.length()
  let last = points.length() - 1
  let out : Array[@geom.HPoint] = []
  for j, ll in euclid {
    let mut sum = 0.0
    for i in (j + 1)..<=(j + p) {
      sum = sum + section.knots[i]
    }
    let greville = sum / p.to_double()
    let turned = if section.knots[j + 1] == section.knots[j + p] {
      let b = breaks.search(section.knots[j + 1]).unwrap_or(0)
      let before = in_plane(
        span_end_derivs(
          spans[if j == 0 { count - 1 } else { b - 1 }],
          1.0,
          true,
        ).1,
      )
      let after = in_plane(
        span_end_derivs(spans[if j == last { 0 } else { b }], 1.0, false).1,
      )
      match (before, after) {
        (Some(a), Some(b)) if !smooth(a, b) => {
          let (n1, n2) = (outward(a), outward(b))
          let m = n.cross(n1)
          let across = m.dot(n2)
          if across.abs() < 1.0e-9 {
            inside(ll, b)
          } else {
            let h = ll.dot(n)
            let (a1, a2) = (ll.dot(n1), ll.dot(n2))
            let (h1, h2) = (h * cos - a1 * sin, h * cos - a2 * sin)
            if !(h1 * h2 > 0.0) {
              raise flat()
            }
            let mean = 0.5 * (h1 + h2)
            let r1 = mean * (a1 * cos + h * sin) / h1
            let r2 = mean * (a2 * cos + h * sin) / h2
            let beta = (r2 - r1 * n1.dot(n2)) / across
            n.scale(mean) + n1.scale(r1) + m.scale(beta)
          }
        }
        (_, Some(t)) | (Some(t), None) => inside(ll, t)
        _ => raise off()
      }
    } else {
      let mut b = 0
      while b < count - 1 && breaks[b + 1] <= greville {
        b = b + 1
      }
      let w = breaks[b + 1] - breaks[b]
      let t = (greville - breaks[b]) / w
      let d = if t <= 0.0 {
        span_end_derivs(spans[b], w, false).1
      } else {
        span_end_derivs(split_span(spans[b], t).0, w * t, true).1
      }
      guard in_plane(d) is Some(t) else { raise off() }
      inside(ll, t)
    }
    if !(turned.dot(n) > 0.0) {
      raise flat()
    }
    let w = section.points[j].w
    let l = field[j].w
    let xyz = turned.scale(w) + points[j].scale(l)
    let back = hp(xyz.x, xyz.y, xyz.z, l)
    if !h_finite(back) {
      raise flat()
    }
    out.push(back)
  }
  out
}

///|
/// How often a piece of a wall is quartered to prove it regular, and how many pieces in all.
const MOST_QUARTERINGS : Int32 = 9

///|
const MOST_PIECES : Int32 = 200000

///|
/// Whether the skin is proved to have a normal everywhere: on each Bézier patch, quartered as
/// needed, the normal's homogeneous coefficients all lie on one side.
fn Skin::is_regular(self : Skin) -> Bool raise LoftError {
  // the patches' nets, u first
  let patches : Array[(Array[Array[@geom.HPoint]], Int32)] = []
  let rows = self.rows.map(r => {
    beziers({ degree: self.v_degree, knots: self.v_knots, points: r, }).0
  })
  for j in 0..<at(rows, 0).length() {
    // columns across the sections for this span
    let columns : Array[Array[Array[@geom.HPoint]]] = []
    for c in 0..<=self.v_degree {
      columns.push(
        beziers({
          degree: self.u_degree,
          knots: self.u_knots,
          points: rows.map(r => r[j][c]),
        }).0,
      )
    }
    for i in 0..<columns[0].length() {
      patches.push(
        (Array::makei(self.u_degree + 1, a => columns.map(c => c[i][a])), 0),
      )
    }
  }
  let mut work = patches.length()
  while patches.pop() is Some((net, depth)) {
    if patch_is_regular(net) {
      continue
    }
    work = work + 4
    if depth >= MOST_QUARTERINGS || work > MOST_PIECES {
      return false
    }
    let halves = (net : Array[Array[@geom.HPoint]]) => {
      let a : Array[Array[@geom.HPoint]] = []
      let b : Array[Array[@geom.HPoint]] = []
      for r in net {
        let (x, y) = split_span(r, 0.5)
        a.push(x)
        b.push(y)
      }
      (a, b)
    }
    let (a, b) = halves(net)
    for half in [a, b] {
      let (c, d) = halves(flipped(half))
      patches.push((flipped(c), depth + 1))
      patches.push((flipped(d), depth + 1))
    }
  }
  true
}

///|
fn flipped(net : Array[Array[@geom.HPoint]]) -> Array[Array[@geom.HPoint]] {
  Array::makei(net[0].length(), j => net.map(r => r[j]))
}

///|
/// Whether the patch's normal, seen from a control point of it, has all its coefficients on
/// one side of a plane.
fn patch_is_regular(net : Array[Array[@geom.HPoint]]) -> Bool {
  let p = net.length() - 1
  let q = net[0].length() - 1
  // about a point of the patch, so that its place in space costs no digits
  let o = h_point(net[p / 2][q / 2])
  let net = net.map(r => {
    r.map(h => hp(h.x - o.x * h.w, h.y - o.y * h.w, h.z - o.z * h.w, h.w))
  })
  let plain = net.iter().all(r => r.iter().all(h => h.w == net[0][0].w))
  let du = Array::makei(p, i => {
    Array::makei(q + 1, j => combine2(1.0, net[i + 1][j], -1.0, net[i][j]))
  })
  let dv = Array::makei(p + 1, i => {
    Array::makei(q, j => combine2(1.0, net[i][j + 1], -1.0, net[i][j]))
  })
  let vector = (n : Array[Array[@geom.HPoint]]) => {
    n.map(r => r.map(h => v3(h.x, h.y, h.z)))
  }
  // w X' - X w', or X' where the weight is constant
  let part = (d : Array[Array[@geom.HPoint]]) => {
    if plain {
      vector(d)
    } else {
      let a = net_product(d, net, (x, y) => v3(x.x, x.y, x.z).scale(y.w))
      let b = net_product(d, net, (x, y) => v3(y.x, y.y, y.z).scale(x.w))
      a.mapi((i, r) => r.mapi((j, v) => v - b[i][j]))
    }
  }
  let normal = net_product(part(du), part(dv), (a, b) => a.cross(b))
  let mut mean = v3(0.0, 0.0, 0.0)
  let mut most = 0.0
  for r in normal {
    for v in r {
      mean = mean + v
      most = fmax(most, v.len())
    }
  }
  guard @geom.vector_unit(mean) is Some(axis) else { return false }
  // a coefficient has to clear the rounding of the products
  let clear = 4096.0 * EPSILON * most
  normal.iter().all(r => r.iter().all(v => v.dot(axis) > clear))
}

///|
/// The product of two Bézier nets by `f`.
fn[A, B] net_product(
  a : Array[Array[A]],
  b : Array[Array[B]],
  f : (A, B) -> @values.Vec3,
) -> Array[Array[@values.Vec3]] {
  let (m, n) = (a.length() - 1, a[0].length() - 1)
  let (p, q) = (b.length() - 1, b[0].length() - 1)
  let c = (n : Int32, k : Int32) => @nurbs.binomial(n, k)
  let out = Array::makei(m + p + 1, _ => {
    Array::make(n + q + 1, v3(0.0, 0.0, 0.0))
  })
  for i in 0..<=m {
    for j in 0..<=n {
      for k in 0..<=p {
        for l in 0..<=q {
          let s = c(m, i) *
            c(p, k) /
            c(m + p, i + k) *
            (c(n, j) * c(q, l) / c(n + q, j + l))
          out[i + k][j + l] = out[i + k][j + l] + f(a[i][j], b[k][l]).scale(s)
        }
      }
    }
  }
  out
}
