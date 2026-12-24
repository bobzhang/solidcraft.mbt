// One face through cross-sections given by a body's edges or by points: `chain` of
// crates/kernel-solidcore/src/bridge.rs, crates/kernel-solidcore/src/loft_blend.rs and
// solidcore/crates/solidcore-kernel/src/sweep/section_blend.rs, with `chain_gap` of
// solidcore/crates/solidcore-ops/src/pick.rs. Left out: the frames that leave a face straight
// across its edge (`section_frames_outward`), which only other steps use.

///|
/// Stations each section is read at.
const BLEND_STATIONS : Int32 = 41

///|
const MAX_BLEND_SECTIONS : Int32 = 50

///|
/// The least share of the leaving direction a face's tangent plane keeps for a blend to leave
/// through it.
const MIN_IN_PLANE : Double = 0.2

///|
/// A cross-section of a blend.
pub(all) enum BlendSection {
  /// Points in order, the polyline through them.
  Points(Array[@values.Vec3])
  /// The chain of a body's edges picked by a point on each.
  Edges(@brep.Brep, Array[@values.Vec3])
}

///|
/// A station of a section: its point, the direction the blend leaves in, the curvature vector
/// along it, and that vector's change by arc length.
priv struct BlendFrame {
  p : @values.Vec3
  leave : @values.Vec3
  bend : @values.Vec3
  change : @values.Vec3
}

///|
let nought : @values.Vec3 = { x: 0.0, y: 0.0, z: 0.0, }

///|
fn is_whole(v : @values.Vec3) -> Bool {
  v.x.is_finite() && v.y.is_finite() && v.z.is_finite()
}

///|
/// A number of millimetres for a message: to the thousandth, or in two figures below that.
fn mm_text(v : Double) -> String {
  if v >= 0.001 {
    let k = (v * 1000.0).round().to_int64()
    "\{k / 1000}.\{(k % 1000).to_string().pad_start(3, '0')}"
  } else {
    let mut m = v
    let mut e = 0
    while m > 0.0 && m < 1.0 && e < 400 {
      m = m * 10.0
      e = e + 1
    }
    let mut tenths = (m * 10.0).round().to_int()
    if tenths >= 100 {
      tenths = 10
      e = e - 1
    }
    "\{tenths / 10}.\{tenths % 10}e\{if e == 0 { "0" } else { "-\{e}" }}"
  }
}

///|
/// The edges picked by a point on each, in the order they run on from one another, each with
/// whether the chain runs along it.
fn open_chain(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
) -> Array[(Int32, Bool)] raise SurfacesError {
  if picks.is_empty() || picks.length() > 10_000 || picks.any(p => !is_whole(p)) {
    raise Refused("pick 1 to 10000 points on the edges of a chain")
  }
  let reach = placed_size(body) * 0.05 + 1.0e-6
  let picked : Array[Int32] = []
  // the number of each picked edge's first pick, from 1
  let number : Array[Int32] = []
  for k, p in picks {
    guard record_edge_near(body, p, reach) is Some(e) else {
      raise Refused("no edge near a picked point")
    }
    if !picked.contains(e) {
      picked.push(e)
      number.push(k + 1)
    }
  }
  let ends = (e : Int32) => at(body.edges, e).vertices
  let pool = picked.copy()
  let first = pool.remove(0)
  let chain = [(first, true)]
  let mut end = ends(first).1
  let touching = (v : Int32) => {
    pool.search_by(e => {
      match body.edges.get(e) {
        Some(x) => x.vertices.0 == v || x.vertices.1 == v
        None => false
      }
    })
  }
  while touching(end) is Some(k) {
    let e = pool.remove(k)
    let (a, z) = ends(e)
    let forward = a == end
    end = if forward { z } else { a }
    chain.push((e, forward))
  }
  let mut start = ends(first).0
  while touching(start) is Some(k) {
    let e = pool.remove(k)
    let (a, z) = ends(e)
    let forward = z == start
    start = if forward { a } else { z }
    chain.insert(0, (e, forward))
  }
  if pool.is_empty() {
    return chain
  }
  let plain = "the picked edges do not run on from one another"
  let numbered = (e : Int32) => {
    match picked.search_by(x => x == e) {
      Some(i) => at(number, i)
      None => 0
    }
  }
  let on_run : Array[Int32] = []
  for c in chain {
    let (a, z) = ends(c.0)
    on_run.push(a)
    on_run.push(z)
  }
  for e in pool {
    let (a, z) = ends(e)
    if on_run.contains(a) || on_run.contains(z) {
      raise Refused(
        "\{plain}: picked edge \{numbered(e)} (numbered from 1 in the order picked) forks off at a corner where two of the others already meet",
      )
    }
  }
  guard chain_gap(body, (start, end), pool, picked) is Some(gap) else {
    raise Refused(plain)
  }
  let near = if gap.0 {
    at(chain, 0).0
  } else {
    at(chain, chain.length() - 1).0
  }
  let (a, b) = (numbered(near), numbered(gap.1))
  let text = "\{plain}: picked edges \{a.min(b)} and \{a.max(b)} (numbered from 1 in the order picked) end \{mm_text(gap.2)} mm apart"
  raise Refused(
    match gap.3 {
      0 => text
      1 =>
        "\{text}; the body's edge between them is not picked: pick it too to join them"
      n =>
        "\{text}; the body's \{n} edges between them are not picked: pick them too to join them"
    },
  )
}

///|
/// Where a pick of edges stops running on: whether at the run's start, the left-over edge
/// nearest it, how far that is, and how many unpicked edges join them inside the gap.
fn chain_gap(
  body : @brep.Brep,
  ends : (Int32, Int32),
  rest : Array[Int32],
  picked : Array[Int32],
) -> (Bool, Int32, Double, Int32)? raise SurfacesError {
  let point = (v : Int32) => at(body.vertices, v).point
  let mut best : (Bool, Int32, Int32, Double)? = None
  for end in [(true, ends.0), (false, ends.1)] {
    for e in rest {
      let (a, z) = at(body.edges, e).vertices
      for to in [a, z] {
        let d = point(end.1).dist(point(to))
        if best is Some(b) && !(d < b.3) {
          continue
        }
        best = Some((end.0, e, to, d))
      }
    }
  }
  guard best is Some((at_start, edge, to, far)) else { return None }
  let from = if at_start { ends.0 } else { ends.1 }
  let (a, b) = (point(from), point(to))
  let steps : Map[Int32, Int32] = Map([])
  steps[from] = 0
  let mut front = [from]
  while !front.is_empty() && !steps.contains(to) {
    let next = []
    for v in front {
      for k, e in body.edges {
        let (p, q) = e.vertices
        if p == q || (p != v && q != v) || picked.contains(k) {
          continue
        }
        let w = if p == v { q } else { p }
        let o = point(w)
        if steps.contains(w) || !(a.dist(o) <= far || b.dist(o) <= far) {
          continue
        }
        steps[w] = steps.get(v).unwrap_or(0) + 1
        next.push(w)
      }
    }
    front = next
  }
  Some((at_start, edge, far, steps.get(to).unwrap_or(0)))
}

///|
/// An edge of a chain measured by arc length: its curve, its interval's pieces between knots,
/// and the length before each.
priv struct Measured {
  curve : @brep.Curve
  interval : (Double, Double)
  marks : Array[Double]
  before : Array[Double]
  length : Double
}

///|
fn arc_between(
  curve : @brep.Curve,
  a : Double,
  b : Double,
) -> Double raise SurfacesError {
  let (m, h) = (0.5 * (a + b), 0.5 * (b - a))
  let mut sum = 0.0
  for g in @nurbs.gauss_8 {
    sum = sum + g.1 * curve_at(curve, m + h * g.0).1.len()
  }
  sum * h
}

///|
fn Measured::of(edge : @brep.Edge) -> Measured raise SurfacesError {
  let curve = edge.parameters()
  let (a, b) = edge.interval
  let inner = match curve {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => distinct(knots)
    Polyline(points~) => Array::makei(points.length(), i => i.to_double())
    _ => []
  }
  let ends = [a, ..inner.filter(k => k > a && k < b), b]
  let marks = [a]
  let before = [0.0]
  let mut length = 0.0
  for i in 1..<ends.length() {
    let steps = 16
    for k in 1..<=steps {
      let from = marks[marks.length() - 1]
      let to = if k == steps {
        ends[i]
      } else {
        ends[i - 1] +
        (ends[i] - ends[i - 1]) * (k.to_double() / steps.to_double())
      }
      length = length + arc_between(curve, from, to)
      marks.push(to)
      before.push(length)
    }
  }
  if !(length.is_finite() && length >= 0.0) {
    raise Refused("a chain edge whose length is not finite")
  }
  { curve, interval: (a, b), marks, before, length, }
}

///|
/// The parameter `s` along the edge's own way.
fn Measured::at_length(
  self : Measured,
  s : Double,
) -> Double raise SurfacesError {
  let (a, b) = self.interval
  if !(s > 0.0) {
    return a
  }
  if s >= self.length {
    return b
  }
  let mut i = 1
  while i + 1 < self.before.length() && self.before[i] < s {
    i = i + 1
  }
  let mut lo = self.marks[i - 1]
  let mut hi = self.marks[i]
  let start = lo
  let want = s - self.before[i - 1]
  let whole = self.before[i] - self.before[i - 1]
  let mut t = if whole > 0.0 { lo + (hi - lo) * (want / whole) } else { lo }
  for _ in 0..<60 {
    let off = arc_between(self.curve, start, t) - want
    if off > 0.0 {
      hi = t
    } else {
      lo = t
    }
    let speed = curve_at(self.curve, t).1.len()
    let step = if speed > 0.0 { t - off / speed } else { 0.5 * (lo + hi) }
    let next = if step >= lo && step <= hi { step } else { 0.5 * (lo + hi) }
    if (next - t).abs() <= 1.0e-15 * (1.0 + t.abs()) {
      return next
    }
    t = next
  }
  t
}

///|
/// The points of a chain at even arc length, its ends included, each with its edge and that
/// edge's parameter.
fn chain_stations(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
  count : Int32,
) -> Array[(@values.Vec3, Int32, Double)] raise SurfacesError {
  let runs = chain.map(c => Measured::of(at(body.edges, c.0)))
  let mut total = 0.0
  for r in runs {
    total = total + r.length
  }
  if !(total.is_finite() && total > 0.0) {
    raise Refused("a chain of no length")
  }
  let out = []
  for i in 0..<count {
    let mut left = total * i.to_double() / (count - 1).to_double()
    let mut pick = 0
    while pick + 1 < runs.length() && left > runs[pick].length {
      left = left - runs[pick].length
      pick = pick + 1
    }
    let run = runs[pick]
    let t = run.at_length(if chain[pick].1 { left } else { run.length - left })
    out.push((curve_at(run.curve, t).0, pick, t))
  }
  out
}

///|
/// A face beside a chain of edges: its surface, and its trim along each edge of the chain.
priv struct Backing {
  surface : @brep.Surface
  trims : Array[@brep.Curve2]
}

///|
/// The faces every edge of the chain bounds.
fn supports_of(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
) -> Array[Backing] raise SurfacesError {
  let out = []
  let faces : Array[Int32] = []
  for u in at(body.edges, at(chain, 0).0).uses {
    if !faces.contains(u.face) {
      faces.push(u.face)
    }
  }
  for f in faces {
    let face = at(body.faces, f)
    let trims = []
    for c in chain {
      guard at(body.edges, c.0).uses.iter().find_first(u => u.face == f)
        is Some(u) &&
        at(face.loops, u.loop_) is Edges(edges~) else {
        break
      }
      trims.push(at(edges, u.position).pcurve)
    }
    if trims.length() == chain.length() {
      out.push({ surface: face.nurbs.unwrap_or(face.surface), trims, })
    }
  }
  out
}

///|
/// Where the point `p` of the chain's edge `k`, at its parameter `t`, lies on the face.
fn Backing::foot(
  self : Backing,
  k : Int32,
  t : Double,
  p : @values.Vec3,
) -> @values.Vec2 raise SurfacesError {
  let mut here = pcurve_at(at(self.trims, k), t).0
  let mut uv = here
  let mut best = @double.infinity
  for _ in 0..<12 {
    let (q, su, sv) = surface_at(self.surface, here.x, here.y)
    let r = p - q
    let far = r.len()
    if !(far < best) {
      break
    }
    best = far
    uv = here
    let (e, f, g) = (su.dot(su), su.dot(sv), sv.dot(sv))
    let det = e * g - f * f
    if !(det > 0.0) {
      break
    }
    let (bu, bv) = (r.dot(su), r.dot(sv))
    here = v2(
      here.x + (g * bu - f * bv) / det,
      here.y + (e * bv - f * bu) / det,
    )
  }
  if !(best <= 1.0e-4 * (1.0 + p.len())) {
    raise Broken("an edge that is not on the face beside it")
  }
  uv
}

///|
/// `x`, or where it is at a knot inside the surface a hair to the side `way` leads to: the
/// derivatives are those of the span the blend runs into.
fn off_knot(
  knots : Array[Double],
  count : Int32,
  x : Double,
  way : Double,
) -> Double {
  let degree = knots.length() - count - 1
  guard degree >= 0 &&
    knots.get(degree) is Some(lo) &&
    knots.get(count) is Some(hi) else {
    return x
  }
  let near = 1.0e-9 * (1.0 + (hi - lo).abs())
  if (x - lo).abs() <= near || (x - hi).abs() <= near {
    return x
  }
  for k in knots {
    if (k - x).abs() <= near {
      return if way < 0.0 { k - near } else { k + near }
    }
  }
  x
}

///|
/// The frame at `p`, at `uv` on `surface`, of a blend leaving along `leave`'s part in the
/// tangent plane: the shape of the surface's straight parameter line that way.
fn frame_on(
  surface : @brep.Surface,
  uv : @values.Vec2,
  p : @values.Vec3,
  leave : @values.Vec3,
  curved : Bool,
  settled~ : Bool = false,
) -> BlendFrame raise SurfacesError {
  let d = fill_partials(surface, uv, 3)
  let (su, sv) = (d[FILL_MAX_ORDER + 1], d[1])
  let normal = su.cross(sv)
  guard normal.len() > 0.0 else {
    raise Refused("a support surface singular at a station")
  }
  let n = normal.scale(1.0 / normal.len())
  let w = leave - n.scale(leave.dot(n))
  guard w.len() > 0.0 else {
    raise Refused("a leave direction normal to the support face at a station")
  }
  let w = w.scale(1.0 / w.len())
  if !curved || surface is (Plane(..) | PlaneThrough(..)) {
    return { p, leave: w, bend: nought, change: nought, }
  }
  let (a, b, c) = (su.dot(su), su.dot(sv), sv.dot(sv))
  let det = a * c - b * b
  guard det > 0.0 else {
    raise Refused("a support surface singular at a station")
  }
  let du = (c * w.dot(su) - b * w.dot(sv)) / det
  let dv = (a * w.dot(sv) - b * w.dot(su)) / det
  let (u_knots, v_knots, nu, nv) = match surface {
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.length(), at(points, 0).length())
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous.length(), at(homogeneous, 0).length())
    _ => ([], [], 0, 0)
  }
  if !settled {
    let at = v2(
      off_knot(u_knots, nu, uv.x, du),
      off_knot(v_knots, nv, uv.y, dv),
    )
    if at.x != uv.x || at.y != uv.y {
      return frame_on(surface, at, p, leave, curved, settled=true)
    }
  }
  guard composed(d, [0.0, du, 0.0, 0.0], [0.0, dv, 0.0, 0.0], 3)
    is Some([_, c1, c2, c3]) else {
    raise Broken("a surface's derivatives")
  }
  let (c2, c3) = (c2.scale(2.0), c3.scale(6.0))
  let sigma = c1.len()
  guard sigma > 0.0 && sigma.is_finite() else {
    raise Refused("a parameter line that does not move at a station")
  }
  let t = c1.scale(1.0 / sigma)
  let a2 = t.dot(c2)
  let across = c2 - t.scale(a2)
  let bend = across.scale(1.0 / (sigma * sigma))
  let dt = across.scale(1.0 / sigma)
  let da2 = dt.dot(c2) + t.dot(c3)
  let turned = c3 - dt.scale(a2) - t.scale(da2)
  let change = turned.scale(1.0 / (sigma * sigma)) -
    across.scale(2.0 * a2 / (sigma * sigma * sigma))
  let change = change.scale(1.0 / sigma)
  guard is_whole(bend) && is_whole(change) else {
    raise Refused("a station's shape is not finite")
  }
  { p, leave: w, bend, change, }
}

///|
/// The frames of a section on a body's edges. With `order` over 0 the blend leaves through the
/// face beside them that keeps most of `leave`; else they are held by position alone.
fn edge_frames(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
  leave : @values.Vec3,
  order : Int32,
) -> Array[BlendFrame] raise SurfacesError {
  let chain = open_chain(body, picks)
  let length = leave.len()
  guard length > 0.0 && length.is_finite() else {
    raise Refused("the leave direction must be a finite vector")
  }
  let leave = leave.scale(1.0 / length)
  // the first edge runs into the second, or its own way
  let stations = chain_stations(body, chain, BLEND_STATIONS)
  if order == 0 {
    return stations.map(s => { p: s.0, leave, bend: nought, change: nought, })
  }
  let first = at(body.edges, at(chain, 0).0)
  let middle_at = 0.5 * (first.interval.0 + first.interval.1)
  let middle = curve_at(first.parameters(), middle_at).0
  let mut best : (Double, Backing)? = None
  for s in supports_of(body, chain) {
    let uv = s.foot(0, middle_at, middle)
    let (_, su, sv) = surface_at(s.surface, uv.x, uv.y)
    let n = su.cross(sv)
    guard n.len() > 0.0 else { continue }
    let n = n.scale(1.0 / n.len())
    let keeps = (leave - n.scale(leave.dot(n))).len()
    if best is Some(b) && !(keeps > b.0) {
      continue
    }
    best = Some((keeps, s))
  }
  guard best is Some((keeps, support)) else {
    raise Refused(
      "loft blend: sweep::section_blend::section_frames: no face bounds the whole chain",
    )
  }
  if keeps < MIN_IN_PLANE {
    raise Refused(
      "the direction towards the next section lies in no face at the picked edges",
    )
  }
  stations.map(s => {
    let uv = support.foot(s.1, s.2, s.0)
    frame_on(support.surface, uv, s.0, leave, order > 1)
  })
}

///|
/// The frames of a section given by its points.
fn point_frames(
  points : Array[@values.Vec3],
  leave : @values.Vec3,
) -> Array[BlendFrame] raise SurfacesError {
  if points.any(p => !is_whole(p)) || !is_whole(leave) {
    raise Refused("a point that is not finite")
  }
  let lengths = []
  let mut total = 0.0
  for i in 1..<points.length() {
    let l = points[i - 1].dist(points[i])
    lengths.push(l)
    total = total + l
  }
  guard total.is_finite() && total > 0.0 else {
    raise Refused("a chain of no length")
  }
  let last = BLEND_STATIONS - 1
  let mut walked = 0.0
  let mut seg = 0
  let out = []
  for i in 0..<=last {
    let p = if i == 0 {
      points[0]
    } else if i == last {
      points[points.length() - 1]
    } else {
      let want = total * i.to_double() / last.to_double()
      while seg + 1 < lengths.length() && walked + lengths[seg] < want {
        walked = walked + lengths[seg]
        seg = seg + 1
      }
      let l = lengths[seg]
      let t = if l > 0.0 {
        fmin(fmax((want - walked) / l, 0.0), 1.0)
      } else {
        0.0
      }
      points[seg] + (points[seg + 1] - points[seg]).scale(t)
    }
    out.push({ p, leave, bend: nought, change: nought, })
  }
  out
}

///|
/// Which open sections to turn round so that each runs as the one before it; `None` where one
/// closes.
fn section_turns(sections : Array[Array[BlendFrame]]) -> Array[Bool]? {
  let out = []
  let mut before : (@values.Vec3, @values.Vec3)? = None
  for frames in sections {
    guard frames is [first, .., last] else { return None }
    let (s, e) = (first.p, last.p)
    if s.dist(e) <= 1.0e-6 {
      return None
    }
    let turn = before is Some((p, q)) &&
      s.dist(p) + e.dist(q) > s.dist(q) + e.dist(p)
    before = Some(if turn { (e, s) } else { (s, e) })
    out.push(turn)
  }
  Some(out)
}

///|
/// The third derivative that gives a curve with the first two the change of curvature `target`.
fn third_derivative(
  d1 : @values.Vec3,
  d2 : @values.Vec3,
  target : @values.Vec3,
) -> @values.Vec3 raise SurfacesError {
  let sigma = d1.len()
  guard sigma.is_finite() && sigma > 0.0 else {
    raise Refused(
      "\{BLEND_OP} no room for the change of curvature: the tangent has no length",
    )
  }
  let t = d1.scale(1.0 / sigma)
  let tp = d2.scale(1.0 / sigma) -
    d1.scale(d1.dot(d2) / (sigma * sigma * sigma))
  let nn = d2 - t.scale(d2.dot(t))
  let r = tp.scale(-d2.dot(t)) - t.scale(d2.dot(tp))
  let x = (target.scale(@det.powi(sigma, 5)) -
  r.scale(sigma * sigma) +
  nn.scale(2.0 * d1.dot(d2))).scale(1.0 / (sigma * sigma))
  if !is_whole(x) {
    raise Refused("\{BLEND_OP} the change of curvature is not finite")
  }
  x - t.scale(x.dot(t))
}

///|
const BLEND_OP : String = "loft blend: sweep::section_blend:"

///|
/// The control points of one end of a Bézier of degree `m` over `delta` from its derivatives
/// there, from the end inwards.
fn end_rows(
  p : @values.Vec3,
  d : Array[@values.Vec3],
  conditions : Int32,
  m : Int32,
  delta : Double,
  backward : Bool,
) -> Array[@values.Vec3] {
  let k = m.to_double()
  let sign = if backward { -1.0 } else { 1.0 }
  let one = delta / k
  let two = if m >= 2 { delta * delta / (k * (k - 1.0)) } else { 0.0 }
  let three = if m >= 3 {
    delta * delta * delta / (k * (k - 1.0) * (k - 2.0))
  } else {
    0.0
  }
  let rows = [p]
  if conditions >= 2 {
    let q1 = p + d[0].scale(sign * one)
    rows.push(q1)
    if conditions >= 3 {
      let q2 = d[1].scale(two) + q1.scale(2.0) - p
      rows.push(q2)
      if conditions >= 4 {
        rows.push(d[2].scale(sign * three) + q2.scale(3.0) - q1.scale(3.0) + p)
      }
    }
  }
  rows
}

///|
/// The face through `sections`, holding `orders` at the first and the last.
fn blend_net(
  sections : Array[Array[BlendFrame]],
  orders : (Int32, Int32),
  crown : (Double, Double),
) -> (Array[Double], Array[Double], Array[Array[@values.Vec3]]) raise SurfacesError {
  let run = sections.length()
  if run < 2 || run > MAX_BLEND_SECTIONS {
    raise Refused("\{BLEND_OP} a blend runs through 2 to 50 cross-sections")
  }
  let samples = sections[0].length()
  for c in [crown.0, crown.1] {
    if !(c >= -0.9 && c <= 3.0) {
      raise Refused("\{BLEND_OP} a blend's crown is between -0.9 and 3")
    }
  }
  for i in 1..<run {
    for s in 0..<samples {
      if !(sections[i][s].p.dist(sections[i - 1][s].p) > 0.0) {
        raise Refused(
          "\{BLEND_OP} two neighbouring cross-sections meet at a station: there is no room for a blend",
        )
      }
    }
  }
  let conditions = Array::makei(run, i => {
    if i == 0 {
      orders.0 + 1
    } else if i + 1 == run {
      orders.1 + 1
    } else if i >= 2 || i + 2 < run {
      4
    } else {
      3
    }
  })
  let mut degree = 1
  for i in 1..<run {
    degree = degree.max(conditions[i - 1] + conditions[i] - 1)
  }
  let step = 1.0 / (run - 1).to_double()
  let held = []
  for i, c in conditions {
    held.push(
      Array::makei(samples, s => s).map(s => {
        let point = (k : Int32) => sections[k][s].p
        let here = point(i)
        if i == 0 || i + 1 == run {
          let f = sections[i][s]
          let (other, own, sign) = if i == 0 {
            (point(1), crown.0, 1.0)
          } else {
            (point(i - 1), crown.1, -1.0)
          }
          let length = f.leave.len()
          if c >= 2 && !(length.is_finite() && length > 0.0) {
            raise Refused("\{BLEND_OP} a blend's leave direction has no length")
          }
          let leave = if length > 0.0 {
            f.leave.scale(1.0 / length)
          } else {
            f.leave
          }
          let speed = here.dist(other) / 3.0 * (1.0 + own) / step
          let d1 = leave.scale(sign * speed)
          let d2 = f.bend.scale(speed * speed)
          let d3 = if c < 4 {
            nought
          } else if i == 0 {
            third_derivative(d1, d2, f.change)
          } else {
            third_derivative(-d1, d2, f.change).scale(-1.0)
          }
          return [d1, d2, d3]
        }
        let (before, after) = (point(i - 1), point(i + 1))
        let d1 = (after - before).scale(1.0 / (2.0 * step))
        let d2 = (after - here.scale(2.0) + before).scale(1.0 / (step * step))
        let cube = step * step * step
        let d3 = if c < 4 {
          nought
        } else if i >= 2 && i + 2 < run {
          (point(i + 2) -
          point(i + 1).scale(2.0) +
          point(i - 1).scale(2.0) -
          point(i - 2)).scale(1.0 / (2.0 * cube))
        } else if i + 2 < run {
          (point(i + 2) - after.scale(3.0) + here.scale(3.0) - before).scale(
            1.0 / cube,
          )
        } else {
          (after - here.scale(3.0) + before.scale(3.0) - point(i - 2)).scale(
            1.0 / cube,
          )
        }
        [d1, d2, d3]
      }),
    )
  }
  let rows : Array[Array[@values.Vec3]] = []
  for j in 0..<(run - 1) {
    let (kl, kr) = (conditions[j], conditions[j + 1])
    let m = kl + kr - 1
    let mut span = Array::makei(m + 1, _ => Array::make(samples, nought))
    for s in 0..<samples {
      for k, q in end_rows(sections[j][s].p, held[j][s], kl, m, step, false) {
        span[k][s] = q
      }
      for
        k, q in end_rows(
          sections[j + 1][s].p,
          held[j + 1][s],
          kr,
          m,
          step,
          true,
        ) {
        span[m - k][s] = q
      }
    }
    while span.length() < degree + 1 {
      let low = span
      let up = low.length().to_double()
      span = Array::makei(low.length() + 1, i => {
        if i == 0 {
          low[0]
        } else if i == low.length() {
          low[i - 1]
        } else {
          let a = i.to_double() / up
          Array::makei(samples, s => {
            low[i - 1][s].scale(a) + low[i][s].scale(1.0 - a)
          })
        }
      })
    }
    for i, row in span {
      if i > 0 || j == 0 {
        rows.push(row)
      }
    }
  }
  // every row through its stations
  let across = @nurbs.interpolate_curve(
    Array::makei(samples, s => s.to_double() / (samples - 1).to_double()),
    Array::makei(samples, s => {
      let line = []
      for row in rows {
        line.push(row[s].x)
        line.push(row[s].y)
        line.push(row[s].z)
      }
      line
    }),
    (samples - 1).min(3),
  ) catch {
    e => raise Broken(e.to_string())
  }
  let net = Array::makei(rows.length(), i => {
    across.controls.map(c => v3(c[3 * i], c[3 * i + 1], c[3 * i + 2]))
  })
  if net.any(row => row.any(p => !is_whole(p))) {
    raise Refused("\{BLEND_OP} a blend's frame is not finite")
  }
  let u_knots = Array::make(degree + 1, 0.0)
  for i in 1..<(run - 1) {
    u_knots.append(Array::make(degree, i.to_double() * step))
  }
  u_knots.append(Array::make(degree + 1, 1.0))
  (u_knots, across.knots, net)
}

///|
/// The sheet of one face over the whole of a net; one whose v closes has a seam.
fn net_sheet(
  u_knots : Array[Double],
  v_knots : Array[Double],
  points : Array[Array[@values.Vec3]],
  forward~ : Bool = true,
  from~ : @brep.FaceHistory = { origins: [], change: Generated, },
) -> Made raise SurfacesError {
  let last = points.length() - 1
  let width = at(points, 0).length() - 1
  let closes = points.all(row => {
    row is [a, .., b] && a.dist(b) <= 1.0e-9 * (1.0 + a.len())
  })
  let column = (j : Int32) => {
    ({ knots: u_knots, points: points.map(r => hp(r[j], 1.0)), } : Form)
  }
  let row = (i : Int32) => {
    ({ knots: v_knots, points: points[i].map(p => hp(p, 1.0)), } : Form)
  }
  let net = Net::new(1.0e-7)
  let vertex = (p : @values.Vec3) => {
    net.vertices.push({ point: p, tolerance: 1.0e-7, })
  }
  vertex(points[0][0])
  vertex(points[last][0])
  if closes {
    net.edges.push(edge_along(column(0), (0, 1), 1.0e-7))
    net.edges.push(edge_along(row(last), (1, 1), 1.0e-7))
    net.edges.push(edge_along(row(0), (0, 0), 1.0e-7))
  } else {
    vertex(points[last][width])
    vertex(points[0][width])
    net.edges.push(edge_along(column(0), (0, 1), 1.0e-7))
    net.edges.push(edge_along(row(last), (1, 2), 1.0e-7))
    net.edges.push(edge_along(row(0), (0, 3), 1.0e-7))
    net.edges.push(edge_along(column(width), (3, 2), 1.0e-7))
  }
  let ends = (k : Array[Double]) => (at(k, 0), at(k, k.length() - 1))
  let ((a, b), (c, d)) = (ends(u_knots), ends(v_knots))
  net.faces.push({
    surface: Spline(u_knots~, v_knots~, points~),
    nurbs: None,
    domain: ((a, b), (c, d)),
    loops: [
      [
        { edge: 0, forward: true, pcurve: uv_line(v2(a, c), v2(b, c), (a, b)), },
        { edge: 1, forward: true, pcurve: uv_line(v2(b, c), v2(b, d), (c, d)), },
        {
          edge: if closes {
            0
          } else {
            3
          },
          forward: false,
          pcurve: uv_line(v2(a, d), v2(b, d), (a, b)),
        },
        {
          edge: 2,
          forward: false,
          pcurve: uv_line(v2(a, c), v2(a, d), (c, d)),
        },
      ],
    ],
    forward,
    from,
  })
  net.made()
}

///|
/// One face through `sections` in order, leaving the first and the last with the continuity
/// `orders` (0 … 3 for G0 … G3) and as fast as `crown` says. A section of edges held past G0
/// leaves through the face beside them; one of points leaves straight towards the next. Closed
/// sections are refused where `in_space` says that some were drawn in a 3D sketch.
pub fn loft_blend(
  sections : Array[BlendSection],
  orders : (Int32, Int32),
  crown : (Double, Double),
  in_space~ : Bool = false,
) -> Made raise SurfacesError {
  let mean = (points : Array[@values.Vec3]) => {
    let mut sum = nought
    for p in points {
      sum = sum + p
    }
    sum.scale(1.0 / points.length().max(1).to_double())
  }
  let centres = sections.map(s => {
    match s {
      Points(points) => mean(points)
      Edges(_, picks) => mean(picks)
    }
  })
  let last = sections.length() - 1
  if last < 1 {
    raise Refused("\{BLEND_OP} a blend runs through 2 to 50 cross-sections")
  }
  let frames = []
  for i, s in sections {
    let leave = if i < last {
      centres[i + 1] - centres[i]
    } else {
      centres[i - 1] - centres[i]
    }
    frames.push(
      match s {
        Points(points) => point_frames(points, leave)
        Edges(body, picks) =>
          edge_frames(
            body,
            picks,
            leave,
            if i == 0 {
              orders.0
            } else if i == last {
              orders.1
            } else {
              0
            },
          )
      },
    )
  }
  match section_turns(frames) {
    Some(turns) =>
      for i, turn in turns {
        if turn {
          frames[i] = frames[i].rev()
        }
      }
    None =>
      if in_space {
        raise NotCovered("a closed section in a loft through 3D sketch curves")
      }
  }
  for g in [orders.0, orders.1] {
    if g > 3 {
      raise Refused(
        "not supported yet: a blend, boundary or match surface, or a surface loft through edges is built with g0, g1, g2 or g3 by solidcore, not g\{g}",
      )
    }
  }
  if frames.any(s => s.any(f => f.leave == nought)) {
    raise Refused("a cross-section's frame leaves in no direction")
  }
  let (u, v, net) = blend_net(frames, orders, crown)
  net_sheet(u, v, net)
}
