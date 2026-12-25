// Conics and Beziers as chains of arcs and lines within a tolerance, for programs that read
// nothing else. Ported from crates/geom/src/arcfit.rs: each span of the curve gets two arcs that
// meet with one tangent, checked at samples and, where asked for, proved.

///|
/// The most pieces one curve is fitted with.
const MAX_FIT_PIECES : Int32 = 2048

///|
/// How often a curve is halved.
const MAX_FIT_DEPTH : Int32 = 30

///|
/// The samples inside a span that have to lie within the tolerance.
const FIT_SAMPLES : Int32 = 12

///|
/// How often a span is halved while its pieces are proved.
const MAX_CELL_DEPTH : Int32 = 12

///|
/// The distance from `p` to a line or an arc.
fn dist_to(s : Seg2, p : Vec2) -> Double {
  match s {
    Line(a~, b~) => {
      let d = b - a
      let l2 = d.dot(d)
      let t = if l2 > 1.0e-300 {
        fmin(fmax((p - a).dot(d) / l2, 0.0), 1.0)
      } else {
        0.0
      }
      (a + d.scale(t)).dist(p)
    }
    Arc(center~, radius~, start~, sweep~) => {
      let angle = (p - center).angle()
      let delta = if sweep >= 0.0 {
        rem_euclid(angle - start, TAU)
      } else {
        rem_euclid(start - angle, TAU)
      }
      if delta <= sweep.abs() {
        (p.dist(center) - radius).abs()
      } else {
        fmin(p.dist(s.start()), p.dist(s.end()))
      }
    }
    _ => s.distance_to(p)
  }
}

///|
/// Two arcs or lines from `p0`, left along the unit vector `d0`, to `p1`, reached along `d1`.
fn biarc(p0 : Vec2, d0 : Vec2, p1 : Vec2, d1 : Vec2) -> Array[Seg2]? {
  let v = p1 - p0
  let vv = v.dot(v)
  if vv < 1.0e-24 {
    return None
  }
  let len = vv.sqrt()
  let chord = v.over(len)
  if d0.cross(chord).abs() < 1.0e-12 &&
    d1.cross(chord).abs() < 1.0e-12 &&
    d0.dot(chord) > 0.0 &&
    d1.dot(chord) > 0.0 {
    return Some([Line(a=p0, b=p1)])
  }
  // The tangents are cut at one length `d`: |v - d (d0 + d1)| = 2 d.
  let t = d0 + d1
  let vt = v.dot(t)
  let a = 2.0 * (1.0 - d0.dot(d1))
  let d = if a < 1.0e-12 {
    if vt <= 1.0e-12 * len {
      return None
    }
    vv / (2.0 * vt)
  } else {
    (-vt + fmax(vt * vt + a * vv, 0.0).sqrt()) / a
  }
  if !(finite(d) && d > 0.0) {
    return None
  }
  let j = (p0 + d0.scale(d) + (p1 - d1.scale(d))).scale(0.5)
  let out : Array[Seg2] = []
  if j.dist(p0) > 1.0e-12 {
    guard arc_from(p0, d0, j) is Some(s) else { return None }
    out.push(s)
  }
  if j.dist(p1) > 1.0e-12 {
    guard arc_from(p1, -d1, j) is Some(s) else { return None }
    out.push(s.reversed())
  }
  if out.is_empty() {
    None
  } else {
    Some(out)
  }
}

///|
/// The arc that leaves `p` along the unit vector `d` and ends at `q`, a line when that lies
/// straight ahead.
fn arc_from(p : Vec2, d : Vec2, q : Vec2) -> Seg2? {
  let c = q - p
  let cc = c.dot(c)
  let n = d.perp()
  let h = n.dot(c)
  if h.abs() * cc.sqrt() < 1.0e-12 * cc || (cc / (2.0 * h)).abs() > 1.0e7 {
    return if d.dot(c) > 0.0 { Some(Line(a=p, b=q)) } else { None }
  }
  let r = cc / (2.0 * h)
  let center = p + n.scale(r)
  let start = (p - center).angle()
  let mut sweep = (q - center).angle() - start
  if !finite(sweep) {
    return None
  }
  if r > 0.0 {
    while sweep <= 0.0 {
      sweep += TAU
    }
  } else {
    while sweep >= 0.0 {
      sweep -= TAU
    }
  }
  if sweep.abs() <= TAU {
    Some(Arc(center~, radius=r.abs(), start~, sweep~))
  } else {
    None
  }
}

///|
/// The curve as lines and arcs within `tol` mm, in order, from its start to its end; `None` when
/// it isn't finite or takes more than `most` pieces. `certify` proves each span, else its samples
/// decide.
fn fit_arcs(
  seg : Seg2,
  tol : Double,
  certify~ : Bool,
  most~ : Int32 = MAX_FIT_PIECES,
) -> Array[Seg2]? {
  if seg is (Line(..) | Arc(..)) {
    return Some([seg])
  }
  if !(finite(tol) && tol > 0.0) {
    return None
  }
  let tol = fmax(tol, 1.0e-9)
  let out : Array[Seg2] = []
  // The last is fitted first.
  let todo = [(0.0, 1.0, 0)]
  let mut steps = 0
  while todo.pop() is Some((t0, t1, depth)) {
    steps += 1
    if steps > most * 4 {
      return None
    }
    let (p0, p1) = (seg.point_at(t0), seg.point_at(t1))
    if !(p0.is_finite() && p1.is_finite()) {
      return None
    }
    if p0.dist(p1) < 1.0e-12 && span_extent(seg, t0, t1) < tol {
      continue
    }
    let fit = if tangent_out(seg, t0, t1) is Some(d0) &&
      tangent_in(seg, t0, t1) is Some(d1) &&
      biarc(p0, d0, p1, d1) is Some(arcs) &&
      follows(seg, arcs, t0, t1, tol, certify) {
      Some(arcs)
    } else {
      None
    }
    match fit {
      Some(arcs) => {
        out.append(arcs)
        if out.length() > most {
          return None
        }
      }
      None if depth < MAX_FIT_DEPTH => {
        let tm = 0.5 * (t0 + t1)
        todo.push((tm, t1, depth + 1))
        todo.push((t0, tm, depth + 1))
      }
      None => {
        // A cusp.
        let chord : Array[Seg2] = [Line(a=p0, b=p1)]
        if !follows(seg, chord, t0, t1, tol, certify) {
          return None
        }
        out.append(chord)
      }
    }
  }
  if out.get(0) is Some(Line(b~, ..)) {
    out[0] = Line(a=seg.start(), b~)
  }
  let last = out.length() - 1
  if out.get(last) is Some(Line(a~, ..)) {
    out[last] = Line(a~, b=seg.end())
  }
  Some(out)
}

///|
/// The direction in which `seg` leaves `t` towards `t1`.
fn tangent_out(seg : Seg2, t : Double, t1 : Double) -> Vec2? {
  match seg.derivative(t).normalized() {
    Some(d) => Some(d)
    None => (seg.point_at(t + (t1 - t) * 1.0e-4) - seg.point_at(t)).normalized()
  }
}

///|
/// The direction in which `seg` reaches `t1` from `t0`.
fn tangent_in(seg : Seg2, t0 : Double, t1 : Double) -> Vec2? {
  match seg.derivative(t1).normalized() {
    Some(d) => Some(d)
    None =>
      (seg.point_at(t1) - seg.point_at(t1 - (t1 - t0) * 1.0e-4)).normalized()
  }
}

///|
/// How far the samples of a span get from its start.
fn span_extent(seg : Seg2, t0 : Double, t1 : Double) -> Double {
  let p0 = seg.point_at(t0)
  let mut most = 0.0
  for i in 1..<=FIT_SAMPLES {
    let t = t0 + (t1 - t0) * i.to_double() / (FIT_SAMPLES + 1).to_double()
    most = fmax(most, seg.point_at(t).dist(p0))
  }
  most
}

///|
/// Whether `pieces` follow the span from `t0` to `t1` within `tol`, both ways.
fn follows(
  seg : Seg2,
  pieces : Array[Seg2],
  t0 : Double,
  t1 : Double,
  tol : Double,
  certify : Bool,
) -> Bool {
  if pieces.any(p => p is Arc(sweep~, ..) && sweep.abs() > PI) {
    return false
  }
  let samples = Array::makei(FIT_SAMPLES + 2, i => {
    seg.point_at(t0 + (t1 - t0) * i.to_double() / (FIT_SAMPLES + 1).to_double())
  })
  for p in samples {
    let near = pieces.fold(init=@double.infinity, (m, s) => {
      fmin(m, dist_to(s, p))
    })
    if near > tol {
      return false
    }
  }
  for s in pieces {
    for f in [0.25, 0.5, 0.75] {
      if !(dist_on_span(seg, s.point_at(f), t0, t1, samples).0 <= tol) {
        return false
      }
    }
  }
  if !certify {
    return true
  }
  // Cut first where the curve meets the joint.
  let cut = match pieces {
    [first, _] =>
      Some((dist_on_span(seg, first.end(), t0, t1, samples).1 - t0) / (t1 - t0))
    _ => None
  }
  match homogeneous(seg) {
    Some(c) => proved(restricted(c, t0, t1), pieces, tol, cut)
    None => false
  }
}

///|
/// The distance from `q` to a span and where on the curve that is: from the nearest sample on by
/// Newton's steps.
fn dist_on_span(
  seg : Seg2,
  q : Vec2,
  t0 : Double,
  t1 : Double,
  samples : Array[Vec2],
) -> (Double, Double) {
  let mut k = 0
  let mut best = @double.infinity
  for i, p in samples {
    let d = p.dist(q)
    if d < best {
      best = d
      k = i
    }
  }
  let mut t = t0 +
    (t1 - t0) * k.to_double() / (samples.length() - 1).to_double()
  let mut best_t = t
  for _ in 0..<12 {
    let (p, d) = (seg.point_at(t), seg.derivative(t))
    let dd = d.dot(d)
    if !(dd > 1.0e-300) {
      break
    }
    let next = fmin(fmax(t - (p - q).dot(d) / dd, t0), t1)
    let dist = seg.point_at(next).dist(q)
    if dist < best {
      best = dist
      best_t = next
    }
    if (next - t).abs() < 1.0e-15 {
      break
    }
    t = next
  }
  (best, best_t)
}

///|
/// A homogeneous control point: x w, y w and w.
priv struct Hom {
  x : Double
  y : Double
  w : Double
}

///|
/// The homogeneous controls of a curve that is no line and no arc.
fn homogeneous(seg : Seg2) -> Array[Hom]? {
  let one = (p : Vec2) => ({ x: p.x, y: p.y, w: 1.0, } : Hom)
  match seg {
    Cubic(p0~, p1~, p2~, p3~) => Some([p0, p1, p2, p3].map(one))
    Conic(a~, apex~, b~, w~) =>
      Some([one(a), { x: apex.x * w, y: apex.y * w, w, }, one(b)])
    Bezier(p) => if p.length() >= 2 { Some(p.map(one)) } else { None }
    Line(..) | Arc(..) => None
  }
}

///|
/// The controls of the parts before and after `t`.
fn split_controls(c : Array[Hom], t : Double) -> (Array[Hom], Array[Hom]) {
  let w = c.copy()
  let left = c.copy()
  let right = c.copy()
  let mix = (a : Double, b : Double) => a + (b - a) * t
  for i in 0..<w.length() {
    let last = w.length() - 1 - i
    left[i] = w[0]
    right[last] = w[last]
    for j in 0..<last {
      let (a, b) = (w[j], w[j + 1])
      w[j] = { x: mix(a.x, b.x), y: mix(a.y, b.y), w: mix(a.w, b.w), }
    }
  }
  (left, right)
}

///|
/// The controls of the part from `t0` to `t1`.
fn restricted(c : Array[Hom], t0 : Double, t1 : Double) -> Array[Hom] {
  let head = if t1 < 1.0 { split_controls(c, t1).0 } else { c }
  if t0 > 0.0 {
    split_controls(head, t0 / t1).1
  } else {
    head
  }
}

///|
/// `n` choose `k`.
fn choose(n : Int32, k : Int32) -> Double {
  let mut out = 1.0
  for i in 0..<k {
    out = out * (n - i).to_double() / (i + 1).to_double()
  }
  out
}

///|
/// The Bernstein coefficients of a product.
fn bernstein_product(a : Array[Double], b : Array[Double]) -> Array[Double] {
  let (m, k) = (a.length() - 1, b.length() - 1)
  let ca = a.mapi((i, v) => choose(m, i) * v)
  let cb = b.mapi((j, v) => choose(k, j) * v)
  let out = Array::make(m + k + 1, 0.0)
  for i, x in ca {
    for j, y in cb {
      out[i + j] += x * y
    }
  }
  out.mapi((l, v) => v / choose(m + k, l))
}

///|
fn greatest(c : Array[Double]) -> Double {
  c.fold(init=0.0, (m, v) => fmax(m, v.abs()))
}

///|
fn least(c : Array[Double]) -> Double {
  c.fold(init=@double.infinity, fmin)
}

///|
/// 2^-40, the share of its terms that a bound allows for rounding.
const SLACK : Double = 9.094947017729282e-13

///|
/// A bound on how far the points of a cell with the controls `c` lie from `piece`: from its
/// circle or line, and past its ends. `None` when a weight isn't positive.
fn bound(c : Array[Hom], piece : Seg2) -> Double? {
  let w = c.map(h => h.w)
  let w_min = least(w)
  if !finite(w_min) || w_min <= 0.0 {
    return None
  }
  let size_of = (p : Array[Double], q : Array[Double]) => {
    greatest(p.mapi((i, x) => x.abs() + q[i].abs()))
  }
  match piece {
    Arc(center~, radius~, start~, sweep~) => {
      let p = c.map(h => h.x - center.x * h.w)
      let q = c.map(h => h.y - center.y * h.w)
      let rw = w.map(v => v * radius)
      let pp = bernstein_product(p, p)
      let qq = bernstein_product(q, q)
      let rr = bernstein_product(rw, rw)
      let f = pp.mapi((i, a) => a + qq[i] - rr[i])
      let size = greatest(pp) + greatest(qq) + greatest(rr)
      let gap = (greatest(f) + SLACK * size) / (w_min * w_min)
      let radial = gap / (radius + fmax(radius * radius - gap, 0.0).sqrt())
      let turn = signum(sweep)
      let size = size_of(p, q)
      let side = (u : Vec2, s : Double) => {
        let g = p.mapi((i, x) => s * turn * (u.x * q[i] - u.y * x))
        (fmax(-least(g), 0.0) + SLACK * size) / w_min
      }
      let stray = fmax(
        side(from_angle(start), 1.0),
        side(from_angle(start + sweep), -1.0),
      )
      let left = fmax(radius - radial, radius * 0.5)
      Some(radial + stray + stray * stray / left)
    }
    Line(a~, b~) => {
      let d = b - a
      let len = d.dot(d).sqrt()
      if len.is_nan() || len <= 0.0 {
        return None
      }
      let u = d.over(len)
      let from = (o : Vec2) => {
        (c.map(h => h.x - o.x * h.w), c.map(h => h.y - o.y * h.w))
      }
      let (pa, qa) = from(a)
      let (pb, qb) = from(b)
      let size = fmax(size_of(pa, qa), size_of(pb, qb))
      let across = pa.mapi((i, x) => u.x * qa[i] - u.y * x)
      let past_a = pa.mapi((i, x) => u.x * x + u.y * qa[i])
      let past_b = pb.mapi((i, x) => -(u.x * x + u.y * qb[i]))
      let stray = fmax(fmax(-least(past_a), -least(past_b)), 0.0)
      Some((greatest(across) + stray + SLACK * size) / w_min)
    }
    _ => None
  }
}

///|
/// Whether `pieces` follow the curve with the controls `c` within `tol`, both ways: they start and
/// end where it does, and it falls into cells, in order, each within `tol` of its piece. `cut` is
/// where it is parted first.
fn proved(
  c : Array[Hom],
  pieces : Array[Seg2],
  tol : Double,
  cut : Double?,
) -> Bool {
  guard !c.is_empty() && !pieces.is_empty() else { return false }
  let at = (h : Hom) => vec2(h.x / h.w, h.y / h.w)
  if pieces[0].start().dist(at(c[0])) > tol * 1.0e-3 ||
    pieces[pieces.length() - 1].end().dist(at(c[c.length() - 1])) > tol * 1.0e-3 {
    return false
  }
  let mut k = 0
  fn walk(c : Array[Hom], depth : Int32) -> Bool {
    let fits = (i : Int32) => {
      pieces.get(i) is Some(piece) && bound(c, piece) is Some(b) && b <= tol
    }
    if fits(k) {
      return true
    }
    if fits(k + 1) {
      k += 1
      return true
    }
    if depth >= MAX_CELL_DEPTH {
      return false
    }
    let (left, right) = split_controls(c, 0.5)
    walk(left, depth + 1) && walk(right, depth + 1)
  }

  let walked = match cut {
    Some(t) if t > 0.0 && t < 1.0 => {
      let (left, right) = split_controls(c, t)
      if walk(left, 1) {
        // Past the joint the second piece is tried first.
        k = Int32::max(k, 1)
        walk(right, 1)
      } else {
        false
      }
    }
    _ => walk(c, 0)
  }
  walked && k + 1 == pieces.length()
}
