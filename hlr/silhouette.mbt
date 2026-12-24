// `solidcore-hlr/src/hlr/silhouette.rs`: silhouettes of a set of faces on one surface, where the line of sight
// touches it. Straight and circular where the surface is a cylinder, cone or ball, traced along the profile
// of a revolution, and on a grid of the chart otherwise. The strips that hide a silhouette between the two
// sides of a stepped section (`SilhouetteClip`) are not here.

///|
/// A silhouette: its curve, how true it is, and the parameter ranges that lie inside its faces.
priv struct Sil {
  curve : C3
  acc : CurveAccuracy
  ranges : Array[Pair]
}

///|
/// Axial extent of the faces' boundaries relative to `p` along `a`.
fn extent(parts : Array[(S3, Trim)], p : Vec3, a : Vec3) -> Pair {
  let mut lo = MAX
  let mut hi = -MAX
  let see = (q : Vec3) => {
    let t = (q - p).dot(a)
    lo = lo.fmin(t)
    hi = hi.fmax(t)
  }
  for part in parts {
    let trim = part.1
    trim.chord_starts().each(see)
    for c in trim.boundary_chords() {
      see(c.1)
    }
  }
  (lo, hi)
}

///|
/// Silhouettes of a set of faces on one surface (`parts`: each face's chart and trim, all recognised as `an`):
/// traced once and kept where they lie on any of the faces, so a silhouette along a seam between them is one
/// curve.
fn silhouettes(
  parts : Array[(S3, Trim)],
  an : AnalyticSurface,
  d : Vec3,
) -> Array[Sil] {
  let out = []
  guard parts.get(0) is Some((s, trim)) else { return out }
  let push = (curve : C3, acc : CurveAccuracy) => {
    // A traced curve's chords stand up to their deviation off the surface.
    let slack = if acc is Sampled(dev) { dev } else { 0.0 }
    let ranges = []
    let (t0, t1) = curve.domain()
    for part in parts {
      let inside = inside_ranges(curve, part.0, part.1, slack)
      if acc is Analytic && curve is Arc(..) {
        for along in ranges_along_boundary(curve, part.0, part.1) {
          ranges.append(gaps(along, inside, 0.01 * (t1 - t0)))
        }
      }
      ranges.append(inside)
    }
    let merged = merged_ranges(ranges, 1.0e-12 * (t1 - t0))
    if !merged.is_empty() {
      out.push({ curve, acc, ranges: merged, })
    }
  }
  match an {
    Plane => ()
    Cylinder(p~, a~, r~) => {
      guard a.cross(d).normalized() is Some(m) else { return out }
      let (t0, t1) = extent(parts, p, a)
      if !(t1 > t0) {
        return out
      }
      for side in [1.0, -1.0] {
        let base = p + m.scale(r * side)
        push(Line(a=base + a.scale(t0), b=base + a.scale(t1)), Analytic)
      }
    }
    Cone(apex~, a~, half~) => {
      let e1 = perp(a)
      let e2 = a.cross(e1)
      let da = d.dot(a)
      let d1 = d.dot(e1)
      let d2 = d.dot(e2)
      let rho = (d1 * d1 + d2 * d2).sqrt()
      if rho <= 1.0e-12 {
        return out
      }
      let c = @det.tan(half) * da / rho
      if c.abs() > 1.0 {
        return out
      }
      let phid = @det.atan2(d2, d1)
      let (h0, h1) = extent(parts, apex, a)
      let (sin, cos) = @det.sin_cos(half)
      let t0 = h0.fmax(0.0) / cos
      let t1 = h1.fmax(0.0) / cos
      if !(t1 > t0) {
        return out
      }
      for sign in [1.0, -1.0] {
        let (sp, cp) = @det.sin_cos(phid + sign * @det.acos(c))
        let g = a.scale(cos) + (e1.scale(cp) + e2.scale(sp)).scale(sin)
        push(Line(a=apex + g.scale(t0), b=apex + g.scale(t1)), Analytic)
      }
    }
    Sphere(c~, r~) => {
      let x = perp(d)
      push(Arc(o=c, x~, y=d.cross(x), r=(r, r), range=(0.0, TAU)), Analytic)
    }
    Torus(..) | Other => {
      // Several faces of one torus may each hold part of its silhouette: trace it on the whole torus then. One
      // face keeps its own chart (finer along a narrow strip).
      let whole = if parts.length() > 1 {
        S3::from_analytic(an, (0.0, 0.0), vec3_zero)
      } else {
        None
      }
      let s = whole.unwrap_or(s)
      let traced = if s is Rev(_) {
        s.rev_silhouette(d)
      } else {
        contour(s, trim, d)
      }
      for t in traced {
        // An exact curve: a circle, or a revolution's profile turned onto its outline.
        let (curve, dev) = t
        let exact = dev == 0.0 && !(curve is Polyline(_))
        push(curve, if exact { Analytic } else { Sampled(dev) })
      }
    }
  }
  out
}

///|
/// The ranges in order, those that meet within `tol` joined.
fn merged_ranges(ranges : Array[Pair], tol : Double) -> Array[Pair] {
  stable_sort(ranges, (a, b) => total_cmp(a.0, b.0))
  let merged : Array[Pair] = []
  for r in ranges {
    match merged.last() {
      Some(last) if r.0 <= last.1 + tol =>
        merged[merged.length() - 1] = (last.0, last.1.fmax(r.1))
      _ => merged.push(r)
    }
  }
  merged
}

///|
/// How far a face's surface may lie from the surface its silhouette set is traced on: rounding, 1e-13 of the
/// face's boundary size plus its coordinates. Only that close does a ray along the set's silhouette leave the
/// face within the own-face margin (1e-6 of the size): a surface `e` away is crossed about `sqrt(2 R e)` along
/// the ray.
fn join_tol(trim : Trim) -> Double {
  1.0e-13 * (1.0 + (trim.hi - trim.lo).len()) +
  1.0e-15 * trim.lo.len().fmax(trim.hi.len())
}

///|
/// Parameter ranges of `c` whose points are inside the face, transitions found by bisection. `slack` is how far
/// the curve itself may stand off the surface (a traced curve's chords).
fn inside_ranges(c : C3, s : S3, trim : Trim, slack : Double) -> Array[Pair] {
  let (t0, t1) = c.domain()
  let n = 256
  let size = (trim.hi - trim.lo).len()
  // The face is closed: a silhouette along its boundary (a seam between two faces of one surface, which is not
  // drawn as an edge) is inside. Off the patch is outside: the inversion clamps to the chart's domain.
  let tol = 2.0 * trim.chord_error + 1.0e-9 * (1.0 + size)
  let on_patch = tol + 2.0 * join_tol(trim) + 2.0 * slack
  let state = (t : Double, hint : Pair?) => {
    let p = c.at(t)
    let uv = s.inverse(p, hint)
    let inside = match uv {
      None => false
      Some(at) =>
        if s.point(at).dist(p) > on_patch {
          false
        } else {
          match trim.contains(at) {
            Some(true) => true
            Some(false) => trim.near(p, tol)
            None => false
          }
        }
    }
    (inside, uv)
  }
  // Uniform samples, plus the parameters nearest to the face's boundary points: an in-face interval is bounded by
  // boundary crossings, so a narrow one between two uniform samples still gets samples on both of its sides.
  let mut ts = Array::makei(n + 1, i => {
    t0 + (t1 - t0) * i.to_double() / n.to_double()
  })
  let near = 0.02 * size
  let closest = Closest::new(c)
  let starts = trim.chord_starts()
  for i = 0; i < starts.length(); i = i + 4 {
    let q = starts[i]
    if closest.param(q) is Some(t) && c.at(t).dist(q) <= near {
      ts.push(t)
    }
  }
  ts = ts.filter(t => t >= t0 && t <= t1)
  ts.sort_by(total_cmp)
  ts = dedup_by(ts, (a, b) => (a - b).abs() <= 1.0e-12 * (t1 - t0))
  let mut hint : Pair? = None
  let states = ts.map(t => {
    let st = state(t, hint)
    hint = st.1
    st
  })
  let out = []
  let mut start : Double? = None
  for i, t in ts {
    let (inside, near) = states[i]
    if i > 0 && states[i - 1].0 != inside {
      let mut lo = ts[i - 1]
      let mut hi = t
      for _ in 0..<50 {
        let mid = 0.5 * (lo + hi)
        if state(mid, near).0 == inside {
          hi = mid
        } else {
          lo = mid
        }
      }
      let edge = 0.5 * (lo + hi)
      if inside {
        start = Some(edge)
      } else if start is Some(s0) {
        out.push((s0, edge))
        start = None
      }
    } else if i == 0 && inside {
      start = Some(t)
    }
  }
  if start is Some(s0) {
    out.push((s0, t1))
  }
  out.filter(r => r.1 - r.0 > 1.0e-12 * (t1 - t0))
}

///|
/// The parts of `whole` longer than `least` that `held`, ranges in order, leave free. The ends of what is held
/// stay where they are.
fn gaps(whole : Pair, held : Array[Pair], least : Double) -> Array[Pair] {
  let out = []
  let mut from = whole.0
  for r in held {
    let to = r.0.fmin(whole.1)
    if to - from > least {
      out.push((from, to))
    }
    from = from.fmax(r.1)
  }
  if whole.1 - from > least {
    out.push((from, whole.1))
  }
  out
}

///|
/// Parameter ranges of the circle or ellipse `c` that run along the face's boundary, within 1e-6 of the face's
/// size of it. An outline on a smooth joint whose faces meet a rounding askew lies that far beside them both,
/// and the joint itself is not drawn. Where `c` only crosses the boundary, it is near it for too short a way.
fn ranges_along_boundary(c : C3, s : S3, trim : Trim) -> Array[Pair] {
  let (t0, t1) = c.domain()
  let n = 256
  let tol = 1.0e-6 * (1.0 + (trim.hi - trim.lo).len())
  let along = (t : Double) => {
    let p = c.at(t)
    trim.near(p, tol) &&
    s.inverse(p, None) is Some(uv) &&
    s.point(uv).dist(p) <= 2.0 * tol
  }
  let at = (i : Int32) => t0 + (t1 - t0) * i.to_double() / n.to_double()
  let states = Array::makei(n + 1, i => along(at(i)))
  // Where the state changes between a sample that is near and one that is not.
  let change = (near : Double, far : Double) => {
    let mut a = near
    let mut b = far
    for _ in 0..<50 {
      let mid = 0.5 * (a + b)
      if along(mid) {
        a = mid
      } else {
        b = mid
      }
    }
    a
  }
  let out = []
  let mut first = 0
  while first <= n {
    if !states[first] {
      first += 1
      continue
    }
    let mut last = first
    while last < n && states[last + 1] {
      last += 1
    }
    // Several samples in a row: far longer than any crossing's stay within `tol`.
    if last - first >= 3 {
      let from = if first == 0 { t0 } else { change(at(first), at(first - 1)) }
      let to = if last == n { t1 } else { change(at(last), at(last + 1)) }
      out.push((from, to))
    }
    first = last + 1
  }
  out
}

///|
/// Chords of a polyline per block of `Closest`.
const BLOCK : Int32 = 16

///|
/// `closest_param` for many points on one curve, with the same answers: a polyline's chords are boxed in blocks,
/// and a block whose box lies further from the point than the nearest chord found so far is passed over. Of chords
/// equally near, the first is kept.
priv struct Closest {
  c : C3
  /// Each block's box, padded for rounding; none for any other curve and for a polyline with a point that is not
  /// finite.
  blocks : Array[(Vec3, Vec3)]
}

///|
fn Closest::new(c : C3) -> Closest {
  let blocks = []
  if c is Polyline(pts) && pts.all(p => p.is_finite()) {
    for i = 0; i + 1 < pts.length(); i = i + BLOCK {
      let end = (i + BLOCK + 1).min(pts.length())
      let mut lo = pts[i]
      let mut hi = lo
      for p in pts[i:end] {
        lo = lo.min(p)
        hi = hi.max(p)
      }
      // A chord's nearest point is computed with rounding: it may sit a hair outside the box of its ends.
      let big = (v : Vec3) => v.x.abs().fmax(v.y.abs()).fmax(v.z.abs())
      let pad = 1.0e-9 * (1.0 + big(lo).fmax(big(hi)))
      let pad = vec3(pad, pad, pad)
      blocks.push((lo - pad, hi + pad))
    }
  }
  { c, blocks, }
}

///|
/// The parameter of the point of the curve nearest to `p`; `closest_param`.
fn Closest::param(self : Closest, p : Vec3) -> Double? {
  guard self.c is Polyline(pts) && !self.blocks.is_empty() && p.is_finite() else {
    return closest_param(self.c, p)
  }
  // A near block first, so that most boxes are passed over.
  let gaps = self.blocks.map(b => box_dist(p, b.0, b.1))
  let mut first = 0
  for k, g in gaps {
    if g < gaps[first] {
      first = k
    }
  }
  let mut at = -1
  let mut t = 0.0
  let mut d = infinity
  let scan = (k : Int32) => {
    let end = ((k + 1) * BLOCK).min(pts.length() - 1)
    for i in (k * BLOCK)..<end {
      let (ti, di) = chord_param(i, pts[i], pts[i + 1], p)
      if at < 0 || di < d || (di == d && i < at) {
        at = i
        t = ti
        d = di
      }
    }
  }
  scan(first)
  for k, g in gaps {
    if k != first && !(g > d) {
      scan(k)
    }
  }
  if at < 0 {
    None
  } else {
    Some(t)
  }
}

///|
/// How far `p` is from the box `lo`..`hi`.
fn box_dist(p : Vec3, lo : Vec3, hi : Vec3) -> Double {
  (lo - p).max(p - hi).max(vec3_zero).len()
}

///|
/// The parameter of the point of chord `i` from `a` to `b` nearest `p`, and how far it is.
fn chord_param(i : Int32, a : Vec3, b : Vec3, p : Vec3) -> Pair {
  let e = b - a
  let l2 = e.len2()
  let f = if l2 > 0.0 { clamp_to((p - a).dot(e) / l2, 0.0, 1.0) } else { 0.0 }
  (i.to_double() + f, (a + e.scale(f)).dist(p))
}

///|
/// The parameter of the point of `c` nearest to `p` (lines and arcs exactly, polylines on their chords), when
/// `p` projects inside the curve's domain; none for a spline.
fn closest_param(c : C3, p : Vec3) -> Double? {
  match c {
    Line(a~, b~) => {
      let e = b - a
      let l2 = e.len2()
      if l2 > 0.0 {
        Some(clamp_to((p - a).dot(e) / l2, 0.0, 1.0))
      } else {
        None
      }
    }
    Arc(o~, x~, y~, r~, range~) => {
      let w = p - o
      let t = @det.atan2(w.dot(y) / r.1, w.dot(x) / r.0)
      // The turn of t that falls in the range, if any.
      let t = t + ((range.0 - t) / TAU).ceil() * TAU
      if t <= range.1 {
        Some(t)
      } else {
        None
      }
    }
    // The nearest point on any chord, not just the nearest vertex: a face narrower than the chords still gets
    // parameters inside it.
    Polyline(pts) => {
      let mut best : Pair? = None
      for i in 0..<(pts.length() - 1) {
        let (t, d) = chord_param(i, pts[i], pts[i + 1], p)
        match best {
          Some((_, b)) if total_cmp(d, b) >= 0 => ()
          _ => best = Some((t, d))
        }
      }
      match best {
        Some((t, _)) => Some(t)
        None => None
      }
    }
    Spline(..) => None
  }
}

///|
/// Zero set of `normal . d` on a chart grid over the face's chart box.
fn contour(s : S3, trim : Trim, d : Vec3) -> Array[(C3, Double)] {
  guard trim.uv_bounds() is Some((lo, hi)) else { return [] }
  let dom = s.domain()
  let lo = (lo.0.fmax(dom.0.0), lo.1.fmax(dom.1.0))
  let hi = (hi.0.fmin(dom.0.1), hi.1.fmin(dom.1.1))
  if !(hi.0 > lo.0 && hi.1 > lo.1) {
    return []
  }
  let g = 128
  let uv = (i : Int32, j : Int32) => {
    (
      lo.0 + (hi.0 - lo.0) * i.to_double() / g.to_double(),
      lo.1 + (hi.1 - lo.1) * j.to_double() / g.to_double(),
    )
  }
  let f = (p : Pair) => {
    match s.normal(p) {
      Some(n) => n.dot(d)
      None => @double.not_a_number
    }
  }
  let at = (i : Int32, j : Int32) => j * (g + 1) + i
  let vals = Array::makei((g + 1) * (g + 1), k => {
    f(uv(k % (g + 1), k / (g + 1)))
  })
  let zero = (a : Pair, b : Pair, fa : Double) => {
    let mut lo = a
    let mut hi = b
    let mut flo = fa
    for _ in 0..<50 {
      let m = (0.5 * (lo.0 + hi.0), 0.5 * (lo.1 + hi.1))
      let fm = f(m)
      if fm.is_nan() {
        break
      }
      if (fm > 0.0) == (flo > 0.0) {
        lo = m
        flo = fm
      } else {
        hi = m
      }
    }
    (0.5 * (lo.0 + hi.0), 0.5 * (lo.1 + hi.1))
  }
  // Edge ids: horizontal (i,j)-(i+1,j) = 2k, vertical (i,j)-(i,j+1) = 2k+1, k = j*(g+1)+i.
  let points : Map[Int32, Pair] = Map([])
  let links : Map[Int32, Array[Int32]] = Map([])
  let link = (a : Int32, b : Int32) => {
    match links.get(a) {
      Some(l) => l.push(b)
      None => links[a] = [b]
    }
  }
  for j in 0..<g {
    for i in 0..<g {
      let sides = [
        (2 * at(i, j), (i, j), (i + 1, j)),
        (2 * at(i + 1, j) + 1, (i + 1, j), (i + 1, j + 1)),
        (2 * at(i, j + 1), (i, j + 1), (i + 1, j + 1)),
        (2 * at(i, j) + 1, (i, j), (i, j + 1)),
      ]
      let found = []
      for side in sides {
        let (id, a, b) = side
        let fa = vals[at(a.0, a.1)]
        let fb = vals[at(b.0, b.1)]
        if fa.is_nan() || fb.is_nan() || (fa > 0.0) == (fb > 0.0) {
          continue
        }
        if !points.contains(id) {
          points[id] = zero(uv(a.0, a.1), uv(b.0, b.1), fa)
        }
        found.push(id)
      }
      let pairs = match found {
        [a, b] => [(a, b)]
        [a, b, c, e] => {
          let p = uv(i, j)
          let q = uv(i + 1, j + 1)
          let centre = f((0.5 * (p.0 + q.0), 0.5 * (p.1 + q.1)))
          if (centre > 0.0) == (vals[at(i, j)] > 0.0) {
            [(a, b), (c, e)]
          } else {
            [(a, e), (b, c)]
          }
        }
        _ => []
      }
      for p in pairs {
        link(p.0, p.1)
        link(p.1, p.0)
      }
    }
  }
  // Chain the links into polylines, the open ends first.
  let ids = links.keys().to_array()
  ids.sort()
  let starts = ids.filter(k => links.get(k) is Some([_]))
  starts.append(ids)
  let used : Map[Int32, Bool] = Map([])
  let out = []
  for s0 in starts {
    if used.contains(s0) {
      continue
    }
    let chain = [s0]
    used[s0] = true
    let mut cur = s0
    while links.get(cur) is Some(next) {
      let mut found = -1
      for n in next {
        if !used.contains(n) {
          found = n
          break
        }
      }
      if found < 0 {
        // Close loops back to their start.
        if chain.length() > 2 && next.contains(s0) {
          chain.push(s0)
        }
        break
      }
      used[found] = true
      chain.push(found)
      cur = found
    }
    if chain.length() < 2 {
      continue
    }
    let uvs = chain.filter_map(id => points.get(id))
    let pts = uvs.map(p => s.point(p))
    // Deviation: refine each chord's midpoint onto the curve across the chord.
    let mut dev = 0.0
    for i in 0..<(uvs.length() - 1) {
      let a = uvs[i]
      let b = uvs[i + 1]
      let m = (0.5 * (a.0 + b.0), 0.5 * (a.1 + b.1))
      let n = (-(b.1 - a.1), b.0 - a.0)
      let x = (m.0 - n.0, m.1 - n.1)
      let y = (m.0 + n.0, m.1 + n.1)
      let fx = f(x)
      let fy = f(y)
      if fx.is_nan() || fy.is_nan() || (fx > 0.0) == (fy > 0.0) {
        continue
      }
      dev = dev.fmax(
        s.point(zero(x, y, fx)).dist_to_segment(pts[i], pts[i + 1]),
      )
    }
    out.push((Polyline(pts), dev))
  }
  out
}
