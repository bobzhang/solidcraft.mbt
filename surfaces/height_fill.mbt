// A closed loop of curves filled with one bicubic height field over the loop's plane, and the
// crown that raises its middle. Ported from solidcore/crates/solidcore-nurbs/src/fill.rs
// (`fill_loop` and all it uses) and, of crates/kernel-solidcore/src/fill.rs, `crown_loop_sheet`,
// `fill_chain`, `Projection` and `keep_tolerances`. Of the original's report on a fill only the
// surface, its plane and what its tests read are kept.

///|
/// Most loop points a fill takes.
const MAX_LOOP_POINTS : Int32 = 8192

///|
/// Most spans of the height field in each direction.
const MAX_FILL_SPANS : Int32 = 64

///|
const MIN_FILL_SPANS : Int32 = 4

///|
const MIN_CROWN : Double = -0.9

///|
const MAX_CROWN : Double = 3.0

///|
/// The smoothness term's weight per fitted point.
const SMOOTHNESS : Double = 1.0e-7

///|
/// A loop step shorter than this fraction of its length in space, seen along the normal, runs
/// along the normal.
const MIN_STEP_SLOPE : Double = 0.05

///|
/// Consecutive steps closer to reversed than this cosine fold the loop back on itself.
const FOLD_COS : Double = -0.999

///|
/// The smoothness energy's terms: orders in u and v, and their weight.
let energy_terms : Array[(Int32, Int32, Double)] = [
  (2, 0, 1.0),
  (1, 1, 2.0),
  (0, 2, 1.0),
]

///|
/// Four-point Gauss-Legendre nodes and weights on `[-1, 1]`.
let gauss4 : Array[(Double, Double)] = [
  (-0.8611363115940526, 0.3478548451374538),
  (-0.3399810435848563, 0.6521451548625462),
  (0.3399810435848563, 0.6521451548625462),
  (0.8611363115940526, 0.3478548451374538),
]

///|
/// The plane a height field stands on, and whether the loop runs counter-clockwise about `n`.
priv struct LoopFrame {
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  n : @values.Vec3
  counter_clockwise : Bool
}

///|
/// A loop's fill: `S(u, v) = o + u x + v y + h(u, v) n`, raised by the crown. How far the fit
/// is from the loop, how many control points took the crown and how far that moved the loop
/// are read by tests only.
#warnings("-unused_field")
priv struct LoopFill {
  surface : @nurbs.NurbsSurface
  frame : LoopFrame
  deviation : Double
  crowned : Int32
  crown_drift : Double
  /// How far the net was refined for the crown hangs on the last bit of the loop's box.
  unsure : Bool
}

///|
/// What `Made::notes` says of a crown whose slope hangs on rounding: how far the net under it
/// is refined asks on which side of a knot the middle of the loop's box lies, and it lies on
/// that knot. (0.70.0 measures the loop's curves with the kernel's own arc length integrator
/// and evaluates them with its curve code, so its box differs from this port's in the last
/// bits. With both ported the sides could be told as it tells them.)
pub const CROWN_HANGS_ON_ROUNDING : String = "the slope of the crown hangs on rounding"

///|
/// What one round of `fill_loop` gave.
priv enum HeightFit {
  Done(LoopFill)
  /// Within tolerance only with cells finer than the points allow: sample denser.
  Denser(Double)
  /// The finest grid tried is not within tolerance.
  Exhausted(Double)
}

///|
fn unfilled(why : String) -> @nurbs.SplineError {
  Unsupported(why)
}

///|
/// The closed loop of `sides` curves, side `k` given by `point(k, t)` with `t` from 0 to 1,
/// filled with one surface passing within `tol` of it.
fn fill_loop(
  sides : Int32,
  point : (Int32, Double) -> @values.Vec3?,
  tol : Double,
  crown : Double,
) -> LoopFill raise @nurbs.SplineError {
  if sides <= 0 || sides > MAX_LOOP_POINTS / 32 {
    raise TooLarge("a loop of \{sides} sides (at most \{MAX_LOOP_POINTS / 32})")
  }
  if !(tol.is_finite() && tol > 0.0) {
    raise Invalid("the fill tolerance must be positive")
  }
  if !(crown >= MIN_CROWN && crown <= MAX_CROWN) {
    raise Invalid("the crown must be between -0.9 and 3")
  }
  let eval = (k : Int32, t : Double) => {
    match point(k, t) {
      Some(p) if p.is_finite() => p
      _ =>
        raise @nurbs.SplineError::Invalid(
          "side \{k} has no finite point at \{t}",
        )
    }
  }
  let mut per = 16
  let mut fit = []
  for k in 0..<sides {
    for i in 0..<per {
      fit.push(eval(k, i.to_double() / per.to_double()))
    }
  }
  let mut deviation = @double.infinity
  while true {
    let all = []
    for k in 0..<sides {
      for i in 0..<per {
        all.push(fit[k * per + i])
        all.push(eval(k, (i.to_double() + 0.5) / per.to_double()))
      }
    }
    match fit_once(fit, all, tol, crown) {
      Done(fill) => return fill
      Denser(dev) => deviation = fmin(deviation, dev)
      Exhausted(dev) => {
        deviation = fmin(deviation, dev)
        break
      }
    }
    if all.length() * 2 > MAX_LOOP_POINTS {
      break
    }
    fit = all
    per = per * 2
  }
  raise unfilled(
    "filling a loop this wavy with one surface (it stays \{as_exponent(deviation)} off the loop, tolerance \{as_exponent(tol)})",
  )
}

///|
/// `x` as Rust's `{:e}` writes it.
fn as_exponent(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  let sign = if x < 0.0 { "-" } else { "" }
  if x.is_inf() {
    return "\{sign}inf"
  }
  if x == 0.0 {
    return "\{sign}0e0"
  }
  // The digits, with where the point stands among them.
  let digits : Array[Char] = []
  let mut point : Int32? = None
  let mut power = 0
  let mut power_sign = 0
  for c in x.abs().to_string() {
    match c {
      '.' => point = Some(digits.length())
      'e' | 'E' => power_sign = 1
      '-' => power_sign = -1
      '+' => ()
      _ =>
        if power_sign == 0 {
          digits.push(c)
        } else {
          power = power * 10 + (c.to_int() - '0'.to_int())
        }
    }
  }
  let point = point.unwrap_or(digits.length())
  let lead = digits.search_by(c => c != '0').unwrap_or(0)
  while digits.last() is Some('0') {
    digits.pop() |> ignore
  }
  let out = StringBuilder()
  out.write_string(sign)
  for i in lead..<digits.length() {
    if i == lead + 1 {
      out.write_char('.')
    }
    out.write_char(digits[i])
  }
  out.write_string("e\{power_sign * power + point - 1 - lead}")
  out.to_string()
}

///|
/// The plane of the loop of points `fit`: through their centroid, its normal by Newell's
/// method with its largest component positive, its first axis towards the farthest of them.
fn loop_frame(fit : Array[@values.Vec3]) -> LoopFrame raise @nurbs.SplineError {
  let m = fit.length()
  if m < 3 {
    raise Invalid("a loop needs three points")
  }
  let mut sum = v3(0.0, 0.0, 0.0)
  for p in fit {
    sum = sum + p
  }
  let k = m.to_double()
  let o = v3(sum.x / k, sum.y / k, sum.z / k)
  let mut area = v3(0.0, 0.0, 0.0)
  for i, p in fit {
    area = area + (p - o).cross(fit[(i + 1) % m] - o)
  }
  guard @geom.Vec3Geom::normalized(area) is Some(normal) else {
    raise Invalid("the loop encloses no area")
  }
  let mut largest = 0.0
  for c in [normal.x, normal.y, normal.z] {
    if c.abs() > largest.abs() {
      largest = c
    }
  }
  let counter_clockwise = largest > 0.0
  let n = if counter_clockwise { normal } else { normal.scale(-1.0) }
  let flat = (p : @values.Vec3) => {
    let d = p - o
    d - n.scale(d.dot(n))
  }
  // Points as far as each other are told apart by their height, and points alike in both by
  // their coordinates.
  let keys = fit.map(p => (flat(p).len(), (p - o).dot(n)))
  let reach = keys.fold(init=0.0, (a, x) => fmax(a, x.0))
  let near = 1.0e-9 * reach
  let mut best = 0
  for i, p in fit {
    let (db, hb) = keys[best]
    let (dp, hp) = keys[i]
    let better = if (dp - db).abs() > near {
      dp > db
    } else if (hp - hb).abs() > near {
      hp > hb
    } else {
      let b = fit[best]
      p.x > b.x || (p.x == b.x && (p.y > b.y || (p.y == b.y && p.z > b.z)))
    }
    if better {
      best = i
    }
  }
  guard @geom.Vec3Geom::normalized(flat(fit[best])) is Some(x) else {
    raise Invalid("the loop has no extent in its plane")
  }
  { o, x, y: n.cross(x), n, counter_clockwise, }
}

///|
/// One round of `fill_loop`: the points `fit` fitted, every point of `all` (the loop in order,
/// `fit` among them) checked.
fn fit_once(
  fit : Array[@values.Vec3],
  all : Array[@values.Vec3],
  tol : Double,
  crown : Double,
) -> HeightFit raise @nurbs.SplineError {
  let m = fit.length()
  let frame = loop_frame(fit)
  let { o, x, y, n, .. } = frame
  let flat = (p : @values.Vec3) => v2((p - o).dot(x), (p - o).dot(y))
  let over = (p : @values.Vec3) => (p - o).dot(n)
  let uv = all.map(flat)
  let h = all.map(over)
  check_projectable(all, uv)
  let fuv = fit.map(flat)
  let fh = fit.map(over)
  let box = (of : (@values.Vec2) -> Double) => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for q in uv {
      lo = fmin(lo, of(q))
      hi = fmax(hi, of(q))
    }
    let pad = 0.01 * (hi - lo)
    (lo - pad, hi + pad)
  }
  let (lo_u, hi_u) = box(q => q.x)
  let (lo_v, hi_v) = box(q => q.y)
  let extent = (hi_u - lo_u, hi_v - lo_v)
  if !(lo_u < hi_u &&
    lo_v < hi_v &&
    extent.0.is_finite() &&
    extent.1.is_finite()) {
    raise Invalid("the loop's extent is not finite")
  }
  let mut step_u = 0.0
  let mut step_v = 0.0
  for k, p in fuv {
    let q = fuv[(k + 1) % m]
    step_u = fmax(step_u, (q.x - p.x).abs())
    step_v = fmax(step_v, (q.y - p.y).abs())
  }
  let longer = fmax(extent.0, extent.1)
  let mut deviation = @double.infinity
  let mut level = MIN_FILL_SPANS
  while level <= MAX_FILL_SPANS {
    let spans = (e : Double) => {
      (e / longer * level.to_double()).ceil().to_int().max(1).min(level)
    }
    let (su, sv) = (spans(extent.0), spans(extent.1))
    let holds = extent.0 / su.to_double() >= 2.0 * step_u &&
      extent.1 / sv.to_double() >= 2.0 * step_v
    if !holds && level > MIN_FILL_SPANS {
      return Denser(deviation)
    }
    let grid = HeightGrid::new((su, sv), (lo_u, hi_u), (lo_v, hi_v))
    let heights = grid.fit(fuv, fh)
    let mut dev = 0.0
    for k, q in uv {
      dev = fmax(dev, (grid.height(heights, q) - h[k]).abs())
    }
    if !dev.is_finite() {
      raise Invalid("the fit is not finite")
    }
    deviation = fmin(deviation, dev)
    if dev <= tol && holds {
      let (surface, crowned, crown_drift, unsure) = crown_fill(
        grid.surface(heights, frame),
        uv,
        crown,
        n,
      )
      return Done({
        surface,
        frame,
        deviation: dev,
        crowned,
        crown_drift,
        unsure,
      })
    }
    if !holds {
      return Denser(deviation)
    }
    level = level * 2
  }
  Exhausted(deviation)
}

///|
/// The fitted surface with the crown's bump, how many control points took it and how far it
/// moved the surface at a point of the loop (0). A net too coarse to hold the bump inside the
/// loop is refined first, which leaves the surface as it is. The last tells whether rounding
/// decides how far. New in this port: a net that can't be refined further is taken where only
/// rounding says that its middle is not held. The original refuses there by the last bits of
/// its box, which here are others: two loops of arcs that 0.70.0 builds would be refused, and
/// taken they give its areas to the last digit (`CROWN_HANGS_ON_ROUNDING` goes with them).
fn crown_fill(
  surface : @nurbs.NurbsSurface,
  uv : Array[@values.Vec2],
  crown : Double,
  normal : @values.Vec3,
) -> (@nurbs.NurbsSurface, Int32, Double, Bool) raise @nurbs.SplineError {
  if crown == 0.0 {
    return (surface, 0, 0.0, false)
  }
  if !normal.is_finite() {
    raise Invalid("the loop's extent is not finite")
  }
  let gap = loop_gap(uv)
  let mut base = surface
  let mut unsure = false
  while true {
    let count = base.count()
    let (su, sv) = (count.0 - 3, count.1 - 3)
    let finest = su >= MAX_FILL_SPANS && sv >= MAX_FILL_SPANS
    let net = crown_net(base, uv, gap, crown, normal)
    if net is Some({ held, may_hold, sure_to_hold, .. }) &&
      (held || may_hold) &&
      !sure_to_hold {
      unsure = true
    }
    if net is Some({ surface: crowned, points, held, may_hold, .. }) &&
      (held || (finest && may_hold)) {
      let mut drift = 0.0
      for q in uv {
        let moved = Some(base.eval(q.x, q.y).dist(crowned.eval(q.x, q.y))) catch {
          _ => None
        }
        if moved is Some(d) {
          drift = fmax(drift, d)
        }
      }
      if drift > 0.0 {
        raise unfilled("crowning a patch whose loop the fill cannot keep clear")
      }
      return (crowned, points, drift, unsure)
    }
    if finest {
      raise unfilled("crowning a patch whose loop leaves no room inside it")
    }
    if su < MAX_FILL_SPANS {
      base = subdivided(base, true)
    }
    if sv < MAX_FILL_SPANS {
      base = subdivided(base, false)
    }
  } nobreak {
    raise unfilled("crowning a patch whose loop leaves no room inside it")
  }
}

///|
/// A net with the crown's bump.
priv struct CrownNet {
  surface : @nurbs.NurbsSurface
  /// The control points that took it.
  points : Int32
  /// Whether every point that carries the box's middle did.
  held : Bool
  /// The same were the middle on the knot it is nearest to, and for either side of it.
  may_hold : Bool
  sure_to_hold : Bool
}

///|
/// The crown's bump in the net `base`, on the control points whose support keeps clear of the
/// loop, with their number and whether every point that carries the box's middle took it.
fn crown_net(
  base : @nurbs.NurbsSurface,
  uv : Array[@values.Vec2],
  gap : (Double, Double),
  crown : Double,
  normal : @values.Vec3,
) -> CrownNet? raise @nurbs.SplineError {
  let (cu, cv) = base.count()
  let degree = base.degree()
  let (knots_u, knots_v) = base.knots()
  let (du, dv) = base.domain()
  let size = @det.hypot(du.1 - du.0, dv.1 - dv.0)
  if !(size > 0.0 && size.is_finite()) {
    raise Invalid("the loop's extent is not finite")
  }
  // The bubble `4 s (1 - s)` in one direction, as a quadratic in the plane's coordinate.
  let quad = (d : (Double, Double)) => {
    let (lo, hi) = d
    let w = hi - lo
    (-4.0 * lo * hi / (w * w), 4.0 * (lo + hi) / (w * w), -4.0 / (w * w))
  }
  let qu = quad(du)
  let qv = quad(dv)
  let ctrl = base.homogeneous().to_owned()
  let mut points = 0
  let middle = v2(0.5 * (du.0 + du.1), 0.5 * (dv.0 + dv.1))
  let mut at_middle = 0
  let mut raised_middle = 0
  let holds = (span : (Double, Double), x : Double) => span.0 < x && x < span.1
  // The same with the middle well inside a span, and with it anywhere in a closed one.
  let round = 1.0e-12 * size
  let inner = (span : (Double, Double), x : Double) => {
    span.0 < x - round && x + round < span.1
  }
  let near = (span : (Double, Double), x : Double) => {
    span.0 <= x + round && x - round <= span.1
  }
  let mut may_hold = true
  let mut sure_to_hold = true
  for j in 0..<cv {
    guard knot_support(knots_v, degree.1, j) is Some((v_span, v_knots)) else {
      continue
    }
    for i in 0..<cu {
      guard knot_support(knots_u, degree.0, i) is Some((u_span, u_knots)) else {
        continue
      }
      let supports = holds(u_span, middle.x) && holds(v_span, middle.y)
      if supports {
        at_middle += 1
      }
      if !clear_of_loop(u_span, v_span, uv, gap) {
        if near(u_span, middle.x) && near(v_span, middle.y) {
          sure_to_hold = false
          if inner(u_span, middle.x) && inner(v_span, middle.y) {
            may_hold = false
          }
        }
        continue
      }
      let bump = crown * size * blossom3(qu, u_knots) * blossom3(qv, v_knots)
      guard ctrl.get(j * cu + i) is Some(h) else { continue }
      let p = plain(h)
      guard h.w != 0.0 && p.is_finite() else { continue }
      ctrl[j * cu + i] = hp(p + normal.scale(bump), h.w)
      points += 1
      if supports {
        raised_middle += 1
      }
    }
  }
  if points == 0 {
    return None
  }
  let outside = !inside_loop(middle, uv)
  Some({
    surface: @nurbs.NurbsSurface::from_homogeneous(
      degree,
      (knots_u, knots_v),
      ctrl,
    ),
    points,
    held: raised_middle == at_middle || outside,
    may_hold: may_hold || outside,
    sure_to_hold: sure_to_hold || outside,
  })
}

///|
/// The same surface with a knot in the middle of every span along u, or along v.
fn subdivided(
  surface : @nurbs.NurbsSurface,
  along_u : Bool,
) -> @nurbs.NurbsSurface raise @nurbs.SplineError {
  let pick = (p : (Int32, Int32)) => if along_u { p.0 } else { p.1 }
  let knots = if along_u { surface.knots().0 } else { surface.knots().1 }
  let mids = []
  for i in pick(surface.degree())..<pick(surface.count()) {
    let a = knots.get(i).unwrap_or(0.0)
    let b = knots.get(i + 1).unwrap_or(0.0)
    if b > a {
      mids.push(0.5 * (a + b))
    }
  }
  let mut out = surface
  for m in mids {
    out = out.insert_knot(if along_u { S } else { T }, m)
  }
  out
}

///|
/// Where the basis function of a control point is not zero, and its three inner knots.
fn knot_support(
  knots : ArrayView[Double],
  degree : Int32,
  i : Int32,
) -> ((Double, Double), (Double, Double, Double))? {
  guard knots.get(i) is Some(a) &&
    knots.get(i + degree + 1) is Some(b) &&
    knots.get(i + 1) is Some(r) &&
    knots.get(i + 2) is Some(s) &&
    knots.get(i + 3) is Some(t) &&
    b >= a else {
    return None
  }
  Some(((a, b), (r, s, t)))
}

///|
/// The blossom of the quadratic `a + b x + c x^2` at three knots.
fn blossom3(
  quad : (Double, Double, Double),
  t : (Double, Double, Double),
) -> Double {
  let (a, b, c) = quad
  let mean = (t.0 + t.1 + t.2) / 3.0
  let pair = (t.0 * t.1 + t.1 * t.2 + t.0 * t.2) / 3.0
  a + b * mean + c * pair
}

///|
/// Whether the rectangle `u` by `v` lies inside the sampled loop, no segment of it within `gap`.
fn clear_of_loop(
  u : (Double, Double),
  v : (Double, Double),
  uv : Array[@values.Vec2],
  gap : (Double, Double),
) -> Bool {
  if !inside_loop(v2((u.0 + u.1) / 2.0, (v.0 + v.1) / 2.0), uv) {
    return false
  }
  let lo = v2(u.0 - gap.0, v.0 - gap.1)
  let hi = v2(u.1 + gap.0, v.1 + gap.1)
  for k, a in uv {
    if segment_meets_rect(a, uv[(k + 1) % uv.length()], lo, hi) {
      return false
    }
  }
  true
}

///|
/// The largest step between neighbouring samples of the loop, in each direction.
fn loop_gap(uv : Array[@values.Vec2]) -> (Double, Double) {
  let mut u = 0.0
  let mut v = 0.0
  for k, a in uv {
    let b = uv[(k + 1) % uv.length()]
    u = fmax(u, (b.x - a.x).abs())
    v = fmax(v, (b.y - a.y).abs())
  }
  (u, v)
}

///|
/// Whether `p` is inside the closed loop `uv` (ray casting).
fn inside_loop(p : @values.Vec2, uv : Array[@values.Vec2]) -> Bool {
  let mut inside = false
  for k, a in uv {
    let b = uv[(k + 1) % uv.length()]
    if (a.y > p.y) != (b.y > p.y) &&
      p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) {
      inside = !inside
    }
  }
  inside
}

///|
/// Whether the segment from `p` to `q` meets the rectangle from `lo` to `hi` (Liang-Barsky).
fn segment_meets_rect(
  p : @values.Vec2,
  q : @values.Vec2,
  lo : @values.Vec2,
  hi : @values.Vec2,
) -> Bool {
  let mut t0 = 0.0
  let mut t1 = 1.0
  for d in [(p.x, q.x, lo.x, hi.x), (p.y, q.y, lo.y, hi.y)] {
    let (p, q, lo, hi) = d
    let delta = q - p
    if delta == 0.0 {
      if p < lo || p > hi {
        return false
      }
      continue
    }
    let a = (lo - p) / delta
    let b = (hi - p) / delta
    let (a, b) = if a > b { (b, a) } else { (a, b) }
    t0 = fmax(t0, a)
    t1 = fmin(t1, b)
    if t0 > t1 {
      return false
    }
  }
  true
}

///|
/// Refuses a loop that does not bound a height field over its plane.
fn check_projectable(
  points : Array[@values.Vec3],
  uv : Array[@values.Vec2],
) -> Unit raise @nurbs.SplineError {
  let m = uv.length()
  let q = (k : Int32) => uv[k % m]
  for k in 0..<m {
    let d = q(k + 1) - q(k)
    let flat = @det.hypot(d.x, d.y)
    let space = points[k].dist(points[(k + 1) % m])
    if space > 0.0 && flat < MIN_STEP_SLOPE * space {
      raise unfilled("filling a loop that runs along its plane's normal")
    }
    let e = q(k + 2) - q(k + 1)
    let fe = @det.hypot(e.x, e.y)
    if flat > 0.0 && fe > 0.0 && d.x * e.x + d.y * e.y < FOLD_COS * flat * fe {
      raise unfilled("filling a loop that folds back on itself")
    }
  }
  // Segments that are not neighbours must not meet: a sweep over their u extents.
  let segs = Array::makei(m, k => {
    let (a, b) = (q(k), q(k + 1))
    (fmin(a.x, b.x), fmax(a.x, b.x), k)
  })
  segs.sort_by((a, b) => {
    let c = a.0.compare(b.0)
    if c == 0 {
      a.2.compare(b.2)
    } else {
      c
    }
  })
  for i, s in segs {
    let (_, hi, k) = s
    for j in (i + 1)..<m {
      let (lo2, _, l) = segs[j]
      if lo2 > hi {
        break
      }
      let adjacent = (k + 1) % m == l || (l + 1) % m == k
      if !adjacent && segments_meet(q(k), q(k + 1), q(l), q(l + 1)) {
        raise unfilled(
          "filling a loop that crosses itself seen along its plane's normal",
        )
      }
    }
  }
}

///|
/// Whether the closed segments `ab` and `cd` share a point.
fn segments_meet(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Bool {
  let orient = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
  }
  let within = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    r.x >= fmin(p.x, q.x) &&
    r.x <= fmax(p.x, q.x) &&
    r.y >= fmin(p.y, q.y) &&
    r.y <= fmax(p.y, q.y)
  }
  let d1 = orient(c, d, a)
  let d2 = orient(c, d, b)
  let d3 = orient(a, b, c)
  let d4 = orient(a, b, d)
  if ((d1 > 0.0 && d2 < 0.0) || (d1 < 0.0 && d2 > 0.0)) &&
    ((d3 > 0.0 && d4 < 0.0) || (d3 < 0.0 && d4 > 0.0)) {
    return true
  }
  (d1 == 0.0 && within(c, d, a)) ||
  (d2 == 0.0 && within(c, d, b)) ||
  (d3 == 0.0 && within(a, b, c)) ||
  (d4 == 0.0 && within(a, b, d))
}

///|
/// A bicubic height field's grid: uniform clamped knots each way, `count` control points.
priv struct HeightGrid {
  knots : (Array[Double], Array[Double])
  count : (Int32, Int32)
}

///|
fn HeightGrid::new(
  spans : (Int32, Int32),
  u : (Double, Double),
  v : (Double, Double),
) -> HeightGrid {
  let knots = (s : Int32, r : (Double, Double)) => {
    let (a, b) = r
    let k = Array::make(4, a)
    for i in 1..<s {
      k.push(a + (b - a) * i.to_double() / s.to_double())
    }
    k.append(Array::make(4, b))
    k
  }
  {
    knots: (knots(spans.0, u), knots(spans.1, v)),
    count: (spans.0 + 3, spans.1 + 3),
  }
}

///|
/// The length of one of the spans that `count` control points on `knots` make.
fn span_length(knots : Array[Double], count : Int32) -> Double {
  (knots[knots.length() - 1] - knots[0]) / (count - 3).to_double()
}

///|
/// The average of the three inner knots of control point `i`.
fn knot_average(knots : Array[Double], i : Int32) -> Double {
  (knots[i + 1] + knots[i + 2] + knots[i + 3]) / 3.0
}

///|
/// The `r`-th derivatives of the four basis functions that are not zero at `x`, and the first
/// one's number.
fn height_basis(
  knots : Array[Double],
  count : Int32,
  x : Double,
  r : Int32,
) -> (Int32, FixedArray[Double])? {
  let last = knots[knots.length() - 1]
  let x = if x < knots[0] { knots[0] } else if x > last { last } else { x }
  guard @nurbs.find_span(knots, 3, count, x) is Some(span) && span >= 3 else {
    return None
  }
  let side : @nurbs.Side = if x >= last { Left } else { Right }
  let first = span - 3
  Some(
    (
      first,
      FixedArray::makei(4, a => {
        if first + a + 5 <= knots.length() {
          @nurbs.local_basis_array(knots[first + a:first + a + 5], x, side, r)[r]
        } else {
          0.0
        }
      }),
    ),
  )
}

///|
/// The height at `q` of the net `heights` (i fastest).
fn HeightGrid::height(
  self : HeightGrid,
  heights : Array[Double],
  q : @values.Vec2,
) -> Double {
  guard height_basis(self.knots.0, self.count.0, q.x, 0) is Some((i0, bu)) &&
    height_basis(self.knots.1, self.count.1, q.y, 0) is Some((j0, bv)) else {
    return @double.not_a_number
  }
  let mut s = 0.0
  for b, wv in bv {
    for a, wu in bu {
      s += wu *
        wv *
        heights
        .get((j0 + b) * self.count.0 + i0 + a)
        .unwrap_or(@double.not_a_number)
    }
  }
  s
}

///|
/// The control heights fitting the points, by the banded normal equations with the bending
/// energy added.
fn HeightGrid::fit(
  self : HeightGrid,
  uv : Array[@values.Vec2],
  h : Array[Double],
) -> Array[Double] raise @nurbs.SplineError {
  let (cu, cv) = self.count
  let n = cu * cv
  let band = @nurbs.Band::new(n, 3 * cu + 3) catch {
    e => raise @nurbs.SplineError::from_linear_solve(e)
  }
  let rhs = Array::make(n, 0.0)
  for k, q in uv {
    guard height_basis(self.knots.0, cu, q.x, 0) is Some((i0, bu)) &&
      height_basis(self.knots.1, cv, q.y, 0) is Some((j0, bv)) else {
      raise Invalid("a loop point is off the grid")
    }
    let terms = Array::makei(16, t => {
      let (a, b) = (t % 4, t / 4)
      ((j0 + b) * cu + i0 + a, bu[a] * bv[b])
    })
    for r in terms {
      rhs[r.0] += r.1 * h[k]
      for s in terms {
        band.add(r.0, s.0, r.1 * s.1)
      }
    }
  }
  let lambda = SMOOTHNESS *
    uv.length().to_double() /
    n.to_double() *
    span_length(self.knots.0, cu) *
    span_length(self.knots.1, cv)
  self.add_energy(band, lambda)
  band.solve(rhs) catch {
    e => raise @nurbs.SplineError::from_linear_solve(e)
  }
}

///|
/// Adds `lambda` times the thin-plate energy over the grid's box to the normal equations: each
/// term is a product of one-direction Gram matrices of the basis functions' derivatives.
fn HeightGrid::add_energy(
  self : HeightGrid,
  band : @nurbs.Band,
  lambda : Double,
) -> Unit {
  let (cu, cv) = self.count
  let gram = (k : Array[Double], c : Int32, r : Int32) => {
    let g = Array::make(c * c, 0.0)
    for w in 1..<k.length() {
      let (a, b) = (k[w - 1], k[w])
      if !(b > a) {
        continue
      }
      for node in gauss4 {
        let (gx, gw) = node
        let x = 0.5 * (a + b) + 0.5 * (b - a) * gx
        guard height_basis(k, c, x, r) is Some((first, vals)) else { continue }
        for i, vi in vals {
          for j, vj in vals {
            g[(first + i) * c + first + j] += 0.5 * (b - a) * gw * vi * vj
          }
        }
      }
    }
    g
  }
  let along_u = Array::makei(3, r => gram(self.knots.0, cu, r))
  let along_v = Array::makei(3, r => gram(self.knots.1, cv, r))
  for j in 0..<cv {
    for i in 0..<cu {
      for l in (j - 3).max(0)..<(j + 4).min(cv) {
        for k in (i - 3).max(0)..<(i + 4).min(cu) {
          let mut e = 0.0
          for term in energy_terms {
            let (ru, rv, w) = term
            e += w * along_u[ru][i * cu + k] * along_v[rv][j * cv + l]
          }
          band.add(j * cu + i, l * cu + k, lambda * e)
        }
      }
    }
  }
}

///|
/// The surface of the net `heights` over the plane.
fn HeightGrid::surface(
  self : HeightGrid,
  heights : Array[Double],
  f : LoopFrame,
) -> @nurbs.NurbsSurface raise @nurbs.SplineError {
  let (cu, cv) = self.count
  let ctrl = []
  for j in 0..<cv {
    for i in 0..<cu {
      let p = f.o +
        f.x.scale(knot_average(self.knots.0, i)) +
        f.y.scale(knot_average(self.knots.1, j)) +
        f.n.scale(heights[j * cu + i])
      ctrl.push(hp(p, 1.0))
    }
  }
  @nurbs.NurbsSurface::from_homogeneous(
    (3, 3),
    (self.knots.0, self.knots.1),
    ctrl,
  )
}

///|
/// An edge's exact pcurve on the height field over `f`: its curve seen along the normal, which
/// keeps a spline's knots and weights. None for a curve kept as a conic.
fn LoopFrame::pcurve(
  self : LoopFrame,
  curve : @brep.Curve,
  interval : (Double, Double),
) -> @brep.Curve2? raise SurfacesError {
  let uv = (p : @values.Vec3) => {
    v2((p - self.o).dot(self.x), (p - self.o).dot(self.y))
  }
  match curve {
    Line(start~, end~) => {
      let (a, z) = interval
      let p = start + (end - start).scale(a)
      let q = start + (end - start).scale(z)
      Some(uv_line(uv(p), uv(q), interval))
    }
    Polyline(..) | Spline(..) | RationalSpline(..) => {
      let form = form_of(curve, interval)
      Some(
        RationalSpline(
          knots=form.knots,
          homogeneous=form.points.map(h => {
            let p = uv(plain(h))
            v3(p.x * h.w, p.y * h.w, h.w)
          }),
        ),
      )
    }
    _ => None
  }
}

///|
/// The closed loop `chain` of `body`'s edges filled with the height field over its plane,
/// crowned. The loop of a sheet's one face (`sheet`: whether the body faces along that face's
/// surface's normal) gives a face that faces the way the sheet's did, its edges at least as
/// loose as they were. None where the loop is no height field over its plane and no crown
/// asks for one: the general fill's.
fn height_patch(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
  crown : Double,
  tol : Double,
  sheet : Bool?,
) -> Made? raise SurfacesError {
  let edges = chain.map(c => at(body.edges, c.0))
  let starts = chain.mapi((k, c) => {
    at(
      body.vertices,
      if c.1 {
        edges[k].vertices.0
      } else {
        edges[k].vertices.1
      },
    ).point
  })
  let point = (k : Int32, t : Double) => {
    if t <= 0.0 {
      return Some(starts[k])
    }
    let (a, z) = edges[k].interval
    let s = fmin(t, 1.0)
    let x = if chain[k].1 { a + (z - a) * s } else { z - (z - a) * s }
    Some(curve_at(edges[k].parameters(), x).0) catch {
      _ => None
    }
  }
  let fill = fill_loop(chain.length(), point, tol, crown) catch {
    Unsupported(_) if crown == 0.0 && sheet is None => return None
    Unsupported(why) => raise Refused("not supported yet: \{why}")
    e => raise Refused("cannot fill the loop: \{e.to_string()}")
  }
  let trims = []
  for e in edges {
    guard fill.frame.pcurve(e.parameters(), e.interval) is Some(trim) else {
      raise Refused(
        "not supported yet: a fitted patch on a circular, elliptic or traced edge (it has no exact pcurve on the fit)",
      )
    }
    trims.push(trim)
  }
  let (ku, kv) = fill.surface.knots()
  let (cu, cv) = fill.surface.count()
  let surface = @brep.Surface::Spline(
    u_knots=ku.to_owned(),
    v_knots=kv.to_owned(),
    points=Array::makei(cu, i => {
      Array::makei(cv, j => plain(fill.surface.point(i, j)))
    }),
  )
  // The face's normal: the surface's own, or for a sheet the way its face pointed. Its loop
  // runs counter-clockwise about the surface's own normal.
  let ccw = fill.frame.counter_clockwise
  let forward = match sheet {
    Some(sheet) => sheet == ccw
    None => true
  }
  let net = Net::new(tol)
  let loose = sheet is Some(_)
  let vertex : Map[Int32, Int32] = Map([])
  let vertex_of = (v : Int32, least : Double) => {
    let own = at(body.vertices, v)
    let n = match vertex.get(v) {
      Some(n) => n
      None => {
        let n = net.vertices.length()
        net.vertices.push({ ..own, tolerance: 4.0 * tol, })
        vertex[v] = n
        n
      }
    }
    if least > net.vertices[n].tolerance {
      net.vertices[n] = { ..net.vertices[n], tolerance: least, }
    }
    n
  }
  let uses = []
  for k, c in chain {
    let (e, along) = c
    let own = at(body.edges, e)
    let of = (v : Int32) => at(body.vertices, v).tolerance
    let least = if loose {
      fmax(own.tolerance, fmax(of(own.vertices.0), of(own.vertices.1)))
    } else {
      0.0
    }
    let ends = (
      vertex_of(own.vertices.0, least),
      vertex_of(own.vertices.1, least),
    )
    uses.push({ edge: k, forward: along == ccw, pcurve: trims[k], })
    net.edges.push({
      curve: own.curve,
      nurbs: own.nurbs,
      interval: own.interval,
      ends,
      tolerance: if loose {
        fmax(own.tolerance, 2.0 * tol)
      } else {
        2.0 * tol
      },
    })
  }
  if !ccw {
    uses.rev_in_place()
  }
  net.faces.push({
    surface,
    nurbs: None,
    domain: fill.surface.domain(),
    loops: [uses],
    forward,
    from: { origins: [], change: Generated, },
  })
  Some(net.made(notes=if fill.unsure { [CROWN_HANGS_ON_ROUNDING] } else { [] }))
}

///|
/// A one-face sheet (the flat patch of a loop of sketch curves) with its middle raised by
/// `crown` times the loop's size along the loop's plane, its edges kept: `crown_loop_sheet`.
/// The face has no origins.
pub fn crowned_sheet(
  sheet : @brep.Brep,
  crown : Double,
) -> Made raise SurfacesError {
  if !(crown >= MIN_CROWN && crown <= MAX_CROWN) {
    raise Refused("a patch's crown must be between -0.9 and 3")
  }
  let not_a_loop = SurfacesError::Refused(
    "not supported yet: a crown on a sheet that is not one face inside one loop",
  )
  guard sheet.faces is [{ loops: [Edges(edges~)], .. }] &&
    sheet.shells.search_by(s => s is Faces(..)) is Some(s) &&
    sheet.shells[s] is Faces(faces=[side, ..], ..) else {
    raise not_a_loop
  }
  let chain = edges.map(u => (u.edge, u.forward))
  let tol = fmax(placed_size(sheet) * 1.0e-6, 1.0e-5)
  guard height_patch(sheet, chain, crown, tol, Some(side.forward)) is Some(made) else {
    raise not_a_loop
  }
  made
}
