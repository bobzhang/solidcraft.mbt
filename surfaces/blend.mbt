// Blend Surface: crates/kernel-solidcore/src/bridge.rs (`blend_between`, `ChainLine`,
// `pair_with`, `section`, `bridge_round`) and `tensor_sheet` of surfaces.rs. One spline face from
// the edges of one body to those of another, each cross-section a Bézier that leaves both faces
// with the order asked, a cubic through them along.
//
// By other means here: what a face is like across its edge, read exactly from flat faces and
// from cylinders and cones left straight or round (the original samples the surface). Not
// covered: other faces, G4, sewing the blend to its bodies, corners of a chain that a station
// falls on, and closed chains whose blend depends on which way the first edge runs.

///|
/// How a blend is made.
pub(all) struct BlendSpec {
  /// Conditions met at each end: 1 (G0) to 4 (G3).
  conditions : (Int32, Int32)
  /// How full it leaves each end: 0 is plain.
  crown : (Double, Double)
  /// A point each side leaves towards, instead of square to its edges.
  align : (@values.Vec3, @values.Vec3)?
  /// A point on each chain that the blend starts from.
  seam : (@values.Vec3, @values.Vec3)?
}

///|
/// Points on each edge that measure a chain.
const PER_EDGE : Int32 = 64

///|
/// A point of a chain: where, how far along, on which of its edges and at what parameter.
priv struct ChainPoint {
  p : @values.Vec3
  s : Double
  edge : Int32
  t : Double
}

///|
/// A chain of edges measured by length.
priv struct ChainLine {
  curves : Array[(@brep.Curve, Double, Double)]
  samples : Array[ChainPoint]
  closed : Bool
}

///|
/// What a surface is like at a station, for a curve that leaves it there.
priv struct Leaving {
  p : @values.Vec3
  way : @values.Vec3
  bend : @values.Vec3
  bend_change : @values.Vec3
}

///|
/// The edge nearest a point, as the original finds it: within a twentieth of the body's size.
fn blend_edge_near(
  body : @brep.Brep,
  p : @values.Vec3,
) -> Int32 raise SurfacesError {
  let size = Net::of(body, 0).size()
  let reach = size * 0.05 + 1.0e-6
  if record_edge_near(body, p, reach * 0.9) is Some(e) {
    return e
  }
  if record_edge_near(body, p, reach * 1.1) is Some(_) {
    raise NotCovered("a pick about as far from its edge as a pick may be")
  }
  raise Refused("no edge near a picked point")
}

///|
/// The picked edges in a chain, each with whether it runs along it. `turned`: as if the first
/// edge ran the other way.
fn picked_chain(
  body : @brep.Brep,
  picks : Array[@values.Vec3],
  turned : Bool,
) -> Array[(Int32, Bool)] raise SurfacesError {
  guard !picks.is_empty() &&
    picks.length() <= 10_000 &&
    picks.iter().all(p => p.x.is_finite() && p.y.is_finite() && p.z.is_finite()) else {
    raise Refused("pick 1 to 10000 points on the edges of a chain")
  }
  let pool = []
  for p in picks {
    let e = blend_edge_near(body, p)
    if !pool.contains(e) {
      pool.push(e)
    }
  }
  let ends = (e : Int32) => at(body.edges, e).vertices
  let first = pool.remove(0)
  let chain = [(first, !turned)]
  let (a, z) = ends(first)
  let mut start = if turned { z } else { a }
  let mut end = if turned { a } else { z }
  let next = (v : Int32) => {
    for i, e in pool {
      let (a, z) = ends(e)
      if a == v || z == v {
        return Some(pool.remove(i))
      }
    }
    None
  }
  while next(end) is Some(e) {
    let (a, z) = ends(e)
    let forward = a == end
    end = if forward { z } else { a }
    chain.push((e, forward))
  }
  while next(start) is Some(e) {
    let (a, z) = ends(e)
    let forward = z == start
    start = if forward { a } else { z }
    chain.insert(0, (e, forward))
  }
  if !pool.is_empty() {
    raise Refused("the picked edges do not run on from one another")
  }
  chain
}

///|
fn ChainLine::of(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
) -> ChainLine raise SurfacesError {
  let samples : Array[ChainPoint] = []
  let curves = []
  let push = (p : @values.Vec3, edge : Int32, t : Double) => {
    let s = match samples.last() {
      Some(last) => last.s + last.p.dist(p)
      None => 0.0
    }
    samples.push({ p, s, edge, t, })
  }
  for i, x in chain {
    let (e, forward) = x
    let edge = at(body.edges, e)
    let c = edge.parameters()
    let (t0, t1) = edge.interval
    let (a, z) = if forward { (t0, t1) } else { (t1, t0) }
    for k in 0..<=PER_EDGE {
      let t = a + (z - a) * k.to_double() / PER_EDGE.to_double()
      push(curve_at(c, t).0, i, t)
    }
    curves.push((c, a, z))
  }
  let end_of = (x : (Int32, Bool), head : Bool) => {
    let (a, z) = at(body.edges, x.0).vertices
    if x.1 == head {
      z
    } else {
      a
    }
  }
  let closed = end_of(at(chain, 0), false) ==
    end_of(at(chain, chain.length() - 1), true)
  if closed {
    let last = at(samples, samples.length() - 1)
    push(at(samples, 0).p, last.edge, last.t)
  }
  let line : ChainLine = { curves, samples, closed, }
  let total = line.length()
  guard total > 1.0e-9 && total.is_finite() else {
    raise Refused("the edge chain has no length")
  }
  line
}

///|
fn ChainLine::length(self : ChainLine) -> Double {
  match self.samples.last() {
    Some(x) => x.s
    None => 0.0
  }
}

///|
fn ChainLine::point(
  self : ChainLine,
  edge : Int32,
  t : Double,
) -> @values.Vec3 raise SurfacesError {
  curve_at(at(self.curves, edge).0, t).0
}

///|
/// The station at the length `s`: round a closed chain, held to the ends of an open one.
fn ChainLine::station(
  self : ChainLine,
  s : Double,
) -> ChainPoint raise SurfacesError {
  let total = self.length()
  let s = if self.closed {
    let r = s % total
    if r < 0.0 {
      r + total.abs()
    } else {
      r
    }
  } else {
    fmin(fmax(s, 0.0), total)
  }
  // the first sample not before s
  let mut lo = 0
  let mut hi = self.samples.length()
  while lo < hi {
    let m = (lo + hi) / 2
    if at(self.samples, m).s < s {
      lo = m + 1
    } else {
      hi = m
    }
  }
  let last = self.samples.length() - 1
  let hi = if lo < 1 { 1 } else if lo > last { last } else { lo }
  let (a, b) = (at(self.samples, hi - 1), at(self.samples, hi))
  let span = b.s - a.s
  let t = if span > 1.0e-12 && a.edge == b.edge {
    a.t + (b.t - a.t) * fmin(fmax((s - a.s) / span, 0.0), 1.0)
  } else {
    a.t
  }
  { p: self.point(a.edge, t), s, edge: a.edge, t, }
}

///|
/// Stations evenly along the chain from the length `start`, forwards or backwards.
fn ChainLine::stations(
  self : ChainLine,
  start : Double,
  backwards : Bool,
) -> Array[ChainPoint] raise SurfacesError {
  let total = self.length()
  let start = if self.closed { start } else if backwards { total } else { 0.0 }
  let sign = if backwards { -1.0 } else { 1.0 }
  let out = []
  for i in 0..<BLEND_STATIONS {
    out.push(
      self.station(
        start + sign * total * i.to_double() / (BLEND_STATIONS - 1).to_double(),
      ),
    )
  }
  out
}

///|
/// The length along the chain of its point nearest `p`, and how far `p` is from the chain.
fn ChainLine::nearest(
  self : ChainLine,
  p : @values.Vec3,
) -> (Double, Double) raise SurfacesError {
  let mut best = @double.infinity
  let mut s = 0.0
  let mut on = 0
  let mut between = (0.0, 0.0)
  let mut closing = false
  for i in 0..<(self.samples.length() - 1) {
    let (a, b) = (at(self.samples, i), at(self.samples, i + 1))
    let len = a.p.dist(b.p)
    let f = if len > 1.0e-12 {
      fmin(fmax((p - a.p).dot(b.p - a.p) / (len * len), 0.0), 1.0)
    } else {
      0.0
    }
    let d = p.dist(a.p + (b.p - a.p).scale(f))
    if d < best && a.edge == b.edge {
      best = d
      s = a.s + len * f
      on = a.edge
      between = (a.t, b.t)
      closing = self.closed && i == self.samples.length() - 2
    }
  }
  guard best.is_finite() else { raise Broken("no point of a chain") }
  let away = (t : Double) => self.point(on, t).dist(p)
  let mut lo = fmin(between.0, between.1)
  let mut hi = fmax(between.0, between.1)
  let ends = fmin(away(lo), away(hi))
  let g = 0.5 * (5.0.sqrt() - 1.0)
  for _ in 0..<80 {
    let x = hi - g * (hi - lo)
    let y = lo + g * (hi - lo)
    if away(x) < away(y) {
      hi = y
    } else {
      lo = x
    }
  }
  let mut d = fmin(ends, away(0.5 * (lo + hi)))
  if closing {
    d = fmin(d, at(self.samples, 0).p.dist(p))
  }
  (s, d)
}

///|
/// Where stations start from a picked point, and whether they run backwards.
fn ChainLine::start_at(
  self : ChainLine,
  seam : @values.Vec3,
) -> (Double, Bool) raise SurfacesError {
  let (s, _) = self.nearest(seam)
  if self.closed {
    (s, false)
  } else {
    (0.0, s > self.length() / 2.0)
  }
}

///|
/// The middle of a closed chain, or the point halfway along an open one.
fn ChainLine::middle(self : ChainLine) -> @values.Vec3 raise SurfacesError {
  if !self.closed {
    return self.station(self.length() / 2.0).p
  }
  let mut sum = v3(0.0, 0.0, 0.0)
  let mut weight = 0.0
  for i in 0..<(self.samples.length() - 1) {
    let (a, b) = (at(self.samples, i).p, at(self.samples, i + 1).p)
    let len = a.dist(b)
    sum = sum + (a + b).scale(0.5 * len)
    weight += len
  }
  sum.scale(1.0 / fmax(weight, 1.0e-300))
}

///|
/// The surface's normal at a point on it (either way), and for a curved one its axis and the
/// way out from it there.
fn normal_on(
  surface : @brep.Surface,
  p : @values.Vec3,
) -> (@values.Vec3, (@values.Vec3, @values.Vec3, Double)?) raise SurfacesError {
  match surface {
    Plane(u_axis~, v_axis~, ..) => (unit_of(u_axis.cross(v_axis)), None)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (unit_of((u_point - origin).cross(v_point - origin)), None)
    Cylinder(frame~, ..) | Cone(frame~, ..) => {
      let axis = unit_of(frame.x_axis.cross(frame.y_axis))
      let d = p - frame.origin
      let out = d - axis.scale(d.dot(axis))
      let radius = out.len()
      if radius < 1.0e-6 {
        raise NotCovered("a blend from the tip of a cone")
      }
      let out = out.scale(1.0 / radius)
      let slope = match surface {
        Cone(half_angle~, ..) => @det.sin(half_angle) / @det.cos(half_angle)
        _ => 0.0
      }
      (unit_of(out - axis.scale(slope)), Some((axis, out, radius)))
    }
    s => raise NotCovered("a blend from \{kind_of(s)}")
  }
}

///|
/// The face the blend goes on from along each edge: the one that holds most of the way to go.
fn support_faces(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
  way : @values.Vec3,
) -> Array[@brep.Surface] raise SurfacesError {
  let out = []
  for x in chain {
    let edge = at(body.edges, x.0)
    let (a, b) = edge.interval
    let (mid, _) = curve_at(edge.parameters(), 0.5 * (a + b))
    let mut best : (Double, @brep.Surface, @values.Vec3)? = None
    let mut second = false
    for u in edge.uses {
      let surface = at(body.faces, u.face).surface
      let (n, _) = normal_on(surface, mid)
      let score = (way - n.scale(way.dot(n))).len()
      match best {
        Some((s, _, m)) if (score - s).abs() <= 1.0e-9 => {
          if m.cross(n).len() > 1.0e-9 {
            second = true
          }
          continue
        }
        Some((s, _, _)) if score < s => continue
        _ => {
          best = Some((score, surface, n))
          second = false
        }
      }
    }
    guard best is Some((score, surface, _)) else {
      raise Refused("no face of the body holds a picked edge")
    }
    if second {
      raise NotCovered("a blend that could leave along either of two faces")
    }
    if score < 0.2 {
      raise Refused(
        "the direction towards the other boundary lies in no face at the picked edges: give `align` points to leave by",
      )
    }
    out.push(surface)
  }
  out
}

///|
/// How a face is left at each station: along `way`, or square to the chain on that side
/// (`across`). `order`: the conditions asked.
fn ChainLine::leaving(
  self : ChainLine,
  stations : Array[ChainPoint],
  faces : Array[@brep.Surface],
  way : @values.Vec3,
  across : Bool,
  order : Int32,
) -> Array[Leaving] raise SurfacesError {
  let on = (p : @values.Vec3, edge : Int32, t : Double) => {
    let (n, round) = normal_on(at(faces, edge), p)
    let towards = way - n.scale(way.dot(n))
    guard towards.len() > 1.0e-12 else {
      raise Refused(
        "the leave direction is normal to the support surface: it has no tangent plane there",
      )
    }
    let towards = unit_of(towards)
    let leave = if across {
      let side = n.cross(curve_at(at(self.curves, edge).0, t).1)
      guard side.len() > 1.0e-12 else {
        raise Refused(
          "the chain runs along the support surface's normal: it has no direction across",
        )
      }
      let side = unit_of(side)
      if side.dot(towards) < 0.0 {
        side.scale(-1.0)
      } else {
        side
      }
    } else {
      towards
    }
    let none = v3(0.0, 0.0, 0.0)
    let (bend, bend_change) = match round {
      Some((axis, out, radius)) if order >= 3 =>
        if leave.dot(axis).abs() <= 1.0e-9 {
          // round the axis
          (out.scale(-1.0 / radius), leave.scale(-1.0 / (radius * radius)))
        } else if leave.dot(axis.cross(out)).abs() <= 1.0e-9 {
          (none, none)
        } else {
          raise NotCovered("a blend that leaves a curved face at a slant")
        }
      _ => (none, none)
    }
    ({ p, way: leave, bend, bend_change, } : Leaving)
  }
  let count = self.curves.length()
  let tol = self.length() * 1.0e-7 + 1.0e-9
  stations.map(x => {
    let here = on(x.p, x.edge, x.t)
    // at a corner of the chain rounding decides whose edge a station is on
    let (_, a, z) = at(self.curves, x.edge)
    for side in [(a, x.edge - 1, false), (z, x.edge + 1, true)] {
      let (end, other, after) = side
      if self.point(x.edge, end).dist(x.p) > tol {
        continue
      }
      let other = if other < 0 {
        count - 1
      } else if other >= count {
        0
      } else {
        other
      }
      if count == 1 ||
        (
          !self.closed &&
          ((x.edge == 0 && !after) || (x.edge == count - 1 && after))
        ) {
        continue
      }
      let (_, oa, oz) = at(self.curves, other)
      let there = on(x.p, other, if after { oa } else { oz })
      if there.way.dist(here.way) > 1.0e-6 ||
        there.bend.dist(here.bend) > 1.0e-6 ||
        there.bend_change.dist(here.bend_change) > 1.0e-6 {
        raise NotCovered("a blend with a station on a corner of its edges")
      }
    }
    here
  })
}

///|
/// The area vector of a closed polygon (`plane_fit::loop_area`).
fn chain_area(points : Array[ChainPoint]) -> @values.Vec3 raise SurfacesError {
  let count = points.length() - 1
  let mut n = v3(0.0, 0.0, 0.0)
  for i in 0..<count {
    let p = at(points, i).p
    let q = at(points, (i + 1) % count).p
    n = n +
      v3(
        (p.y - q.y) * (p.z + q.z),
        (p.z - q.z) * (p.x + q.x),
        (p.x - q.x) * (p.y + q.y),
      )
  }
  n.scale(0.5)
}

///|
/// The second chain's stations, paired with the first's.
fn ChainLine::paired_with(
  self : ChainLine,
  a : Array[ChainPoint],
  seam : @values.Vec3?,
) -> Array[ChainPoint] raise SurfacesError {
  let cost = (start : Double, backwards : Bool) => {
    let mut sum = 0.0
    for i, q in self.stations(start, backwards) {
      sum += at(a, i).p.dist(q.p)
    }
    sum
  }
  if !self.closed {
    let backwards = match seam {
      Some(p) => self.start_at(p).1
      None => {
        let (back, on) = (cost(0.0, true), cost(0.0, false))
        if (back - on).abs() <= 1.0e-9 * (1.0 + on) {
          raise NotCovered("a blend that pairs its ends either way round")
        }
        back < on
      }
    }
    return self.stations(0.0, backwards)
  }
  let area_a = chain_area(a)
  let area_b = chain_area(self.stations(0.0, false))
  let agree = area_a.dot(area_b)
  if agree.abs() <= 0.2 * area_a.len() * area_b.len() {
    raise NotCovered("a blend between loops almost square to each other")
  }
  let backwards = agree < 0.0
  if seam is Some(p) {
    return self.stations(self.start_at(p).0, backwards)
  }
  let spacing = self.length() / (BLEND_STATIONS - 1).to_double()
  let mut start = 0.0
  let mut least = @double.infinity
  for k in 0..<(4 * (BLEND_STATIONS - 1)) {
    let s = k.to_double() * spacing / 4.0
    let c = cost(s, backwards)
    if c < least {
      start = s
      least = c
    }
  }
  let mut lo = start - spacing / 4.0
  let mut hi = start + spacing / 4.0
  while hi - lo > spacing * 1.4901161193847656e-8 {
    let m1 = lo + (hi - lo) / 3.0
    let m2 = hi - (hi - lo) / 3.0
    let c1 = cost(m1, backwards)
    let c2 = cost(m2, backwards)
    if c1 < c2 {
      hi = m2
    } else if c1 > c2 {
      lo = m1
    } else {
      lo = m1
      hi = m2
    }
    start = 0.5 * (lo + hi)
  }
  self.stations(start, backwards)
}

///|
/// The control points one end of a cross-section of degree `n` holds, from the end inwards.
fn Leaving::controls(
  self : Leaving,
  conditions : Int32,
  n : Int32,
  speed : Double,
) -> Array[@values.Vec3] raise SurfacesError {
  let k = n.to_double()
  let p = self.p
  let out = [p]
  if conditions < 2 {
    return out
  }
  let p1 = p + self.way.scale(speed / k)
  out.push(p1)
  if conditions < 3 {
    return out
  }
  let p2 = self.bend.scale(speed * speed / (k * (k - 1.0))) + p1.scale(2.0) - p
  out.push(p2)
  if conditions < 4 {
    return out
  }
  let d1 = (p1 - p).scale(k)
  let d2 = (p - p1.scale(2.0) + p2).scale(k * (k - 1.0))
  let d3 = third_derivative(d1, d2, self.bend_change)
  out.push(
    d3.scale(1.0 / (k * (k - 1.0) * (k - 2.0))) +
    p2.scale(3.0) -
    p1.scale(3.0) +
    p,
  )
  out
}

///|
/// The spline surface through the cross-sections between paired stations: its knots along, and
/// its control points, along and then across. Along it a cubic runs through the stations, or
/// what fewer than four of them fix.
fn bridged(
  a : Array[Leaving],
  b : Array[Leaving],
  spec : BlendSpec,
  closed : Bool,
) -> (Array[Double], Array[Array[@values.Vec3]]) raise SurfacesError {
  let (ka, kb) = spec.conditions
  let n = ka + kb - 1
  let layers : Array[Array[Array[Double]]] = []
  for _ in 0..<=n {
    layers.push([])
  }
  for i, fa in a {
    let fb = at(b, i)
    let chord = fa.p.dist(fb.p)
    guard chord > 1.0e-9 else {
      raise Refused("the two boundaries meet: there is no room for a bridge")
    }
    let from = fa.controls(ka, n, chord / 3.0 * (1.0 + spec.crown.0))
    let to = fb.controls(kb, n, chord / 3.0 * (1.0 + spec.crown.1))
    for j, layer in layers {
      let c = if j < ka { at(from, j) } else { at(to, n - j) }
      if !c.is_finite() {
        raise Broken("bridge: the cross-section is not finite")
      }
      layer.push([c.x, c.y, c.z])
    }
  }
  let last = a.length() - 1
  let params = Array::makei(a.length(), i => i.to_double() / last.to_double())
  let degree = if closed { 3 } else { last.min(3) }
  let mut knots = []
  let rows = []
  for layer in layers {
    let curve = try {
      if closed {
        @nurbs.interpolate_closed_curve(params, layer[:last], 3)
      } else {
        @nurbs.interpolate_curve(params, layer, degree)
      }
    } catch {
      e => raise Broken("bridge: \{e.to_string()}")
    }
    knots = curve.knots
    rows.push(curve.controls.map(c => v3(at(c, 0), at(c, 1), at(c, 2))))
  }
  let net = []
  for i in 0..<at(rows, 0).length() {
    net.push(rows.map(r => at(r, i)))
  }
  (knots, net)
}

///|
/// One face on the whole of a spline surface, bounded by its four boundary curves
/// (`tensor_sheet`): along the start of v, up the end of u, and back.
fn spline_sheet(
  u_knots : Array[Double],
  v_knots : Array[Double],
  points : Array[Array[@values.Vec3]],
) -> Made raise SurfacesError {
  let nu = points.length()
  let nv = at(points, 0).length()
  let u = (at(u_knots, 0), at(u_knots, u_knots.length() - 1))
  let v = (at(v_knots, 0), at(v_knots, v_knots.length() - 1))
  let corners = [
    at(at(points, 0), 0),
    at(at(points, nu - 1), 0),
    at(at(points, nu - 1), nv - 1),
    at(at(points, 0), nv - 1),
  ]
  // a millionth of its size, at least the kernel's working tolerance (`tolerance_of`)
  let mut lo = at(corners, 0)
  let mut hi = lo
  for p in corners {
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  let tolerance = fmax(lo.dist(hi) * 1.0e-6, 1.0e-5)
  let net = Net::new(tolerance)
  for point in corners {
    net.vertices.push({ point, tolerance, })
  }
  let sides = [
    (
      points.map(r => at(r, 0)),
      u_knots,
      u,
      (0, 1),
      v2(u.0, v.0),
      v2(u.1, v.0),
      true,
    ),
    (at(points, nu - 1), v_knots, v, (1, 2), v2(u.1, v.0), v2(u.1, v.1), true),
    (
      points.map(r => at(r, nv - 1)),
      u_knots,
      u,
      (3, 2),
      v2(u.0, v.1),
      v2(u.1, v.1),
      false,
    ),
    (at(points, 0), v_knots, v, (0, 3), v2(u.0, v.0), v2(u.0, v.1), false),
  ]
  let uses = []
  for i, side in sides {
    let (points, knots, interval, ends, from, to, forward) = side
    net.edges.push({
      curve: Spline(knots=knots.copy(), points=points.copy()),
      nurbs: None,
      interval,
      ends,
      tolerance,
    })
    let (t0, t1) = interval
    uses.push({
      edge: i,
      forward,
      pcurve: Spline(knots=[t0, t0, t1, t1], points=[from, to]),
    })
  }
  net.faces.push({
    surface: Spline(u_knots~, v_knots~, points~),
    nurbs: None,
    domain: (u, v),
    loops: [uses],
    forward: true,
    from: { origins: [], change: Generated, },
  })
  net.made()
}

///|
/// A flat four-sided net with straight sides as the plain flat face it is.
fn flat_sheet(points : Array[Array[@values.Vec3]]) -> Made? raise SurfacesError {
  let nu = points.length()
  let nv = at(points, 0).length()
  let a = at(at(points, 0), 0)
  let b = at(at(points, nu - 1), 0)
  let c = at(at(points, nu - 1), nv - 1)
  let d = at(at(points, 0), nv - 1)
  let size = a.dist(c) + b.dist(d)
  let n = (c - a).cross(d - b)
  if n.len() <= 1.0e-6 * size * size {
    return None
  }
  let n = unit_of(n)
  let tol = 1.0e-10 * size
  let straight = (row : Array[@values.Vec3]) => {
    let (p, q) = (at(row, 0), at(row, row.length() - 1))
    if p.dist(q) <= 1.0e-6 * size {
      return false
    }
    let w = unit_of(q - p)
    row.iter().all(x => (x - p).cross(w).len() <= tol)
  }
  if points.iter().any(r => r.iter().any(p => (p - a).dot(n).abs() > tol)) ||
    ![
      points.map(r => at(r, 0)),
      points.map(r => at(r, nv - 1)),
      at(points, 0),
      at(points, nu - 1),
    ]
    .iter()
    .all(straight) {
    return None
  }
  let x = unit_of(b - a)
  let plane : @values.Plane = { origin: a, x, y: n.cross(x), }
  let outline = [a, b, c, d].map(p => in_plane(plane, p))
  // a corner that points inwards: the net folds
  for i in 0..<4 {
    let (p, q, r) = (
      at(outline, i),
      at(outline, (i + 1) % 4),
      at(outline, (i + 2) % 4),
    )
    if (q - p).cross2(r - q) <= 1.0e-9 * size * size {
      return None
    }
  }
  Some(patch(plane, { outer: @values.Loop2::polygon(outline), holes: [], }))
}

///|
fn area_made(made : Made) -> Double raise SurfacesError {
  @tess.measure(made.body).area catch {
    e => raise Broken("a blend that can't be measured: \{e.message()}")
  }
}

///|
/// A surface from the picked edges of `a` to those of `b`, leaving each body's face as `spec`
/// asks: one face that comes from no other.
pub fn blend_between(
  a : @brep.Brep,
  picks_a : Array[@values.Vec3],
  b : @brep.Brep,
  picks_b : Array[@values.Vec3],
  spec : BlendSpec,
) -> Made raise SurfacesError {
  for k in [spec.conditions.0, spec.conditions.1] {
    if k < 1 || k > 4 {
      raise NotCovered("a blend of this continuity")
    }
  }
  for c in [spec.crown.0, spec.crown.1] {
    guard c.is_finite() && c >= -0.9 && c <= 3.0 else {
      raise Refused("a bridge's crown must be between -0.9 and 3")
    }
  }
  for pair in [spec.align, spec.seam] {
    if pair is Some((p, q)) &&
      ![p.x, p.y, p.z, q.x, q.y, q.z].iter().all(x => x.is_finite()) {
      raise Refused("`align` and `seam` points must be finite")
    }
  }
  let (made, gap, closed) = blended(
    a,
    picks_a,
    b,
    picks_b,
    spec,
    (false, false),
  )
  if closed && spec.seam is None {
    // which way an edge runs is not the same here and there
    let area = area_made(made)
    for turned in [(true, false), (false, true), (true, true)] {
      let (other, g, _) = blended(a, picks_a, b, picks_b, spec, turned)
      let there = area_made(other)
      if (there - area).abs() > 1.0e-7 * area ||
        (g - gap).abs() > 1.0e-3 * gap + 1.0e-7 {
        raise NotCovered(
          "a blend that depends on which way its first edge runs",
        )
      }
    }
  }
  made
}

///|
fn blended(
  a : @brep.Brep,
  picks_a : Array[@values.Vec3],
  b : @brep.Brep,
  picks_b : Array[@values.Vec3],
  spec : BlendSpec,
  turned : (Bool, Bool),
) -> (Made, Double, Bool) raise SurfacesError {
  let chain_a = picked_chain(a, picks_a, turned.0)
  let chain_b = picked_chain(b, picks_b, turned.1)
  let line_a = ChainLine::of(a, chain_a)
  let line_b = ChainLine::of(b, chain_b)
  if line_a.closed != line_b.closed {
    raise Refused(
      "a closed chain blends only to a closed chain, and an open one only to an open one",
    )
  }
  let mid_a = line_a.middle()
  let mid_b = line_b.middle()
  let way = (v : @values.Vec3, why : String) => {
    guard v.len() > 1.0e-12 else { raise Refused(why) }
    unit_of(v)
  }
  let (way_a, way_b) = match spec.align {
    Some((p, q)) => {
      let why = "`align` must not sit on the boundary"
      (way(p - mid_a, why), way(q - mid_b, why))
    }
    None => {
      let why = "the two boundaries coincide: there is nothing to blend"
      (way(mid_b - mid_a, why), way(mid_a - mid_b, why))
    }
  }
  let faces_a = support_faces(a, chain_a, way_a)
  let faces_b = support_faces(b, chain_b, way_b)
  let (start, backwards) = match spec.seam {
    Some((p, _)) => line_a.start_at(p)
    None => (0.0, false)
  }
  let stations_a = line_a.stations(start, backwards)
  let stations_b = line_b.paired_with(stations_a, spec.seam.map(s => s.1))
  let across = spec.align is None
  let from = line_a.leaving(
    stations_a,
    faces_a,
    way_a,
    across,
    spec.conditions.0,
  )
  let to = line_b.leaving(stations_b, faces_b, way_b, across, spec.conditions.1)
  let (u_knots, net) = bridged(from, to, spec, line_a.closed)
  let n = at(net, 0).length() - 1
  let v_knots = [..Array::make(n + 1, 0.0), ..Array::make(n + 1, 1.0)]
  let mut gap = 0.0
  for side in [(line_a, 0), (line_b, n)] {
    let (line, j) = side
    let edge : @brep.Curve = Spline(
      knots=u_knots,
      points=net.map(r => at(r, j)),
    )
    for i in 0..<=256 {
      let (q, _) = curve_at(edge, i.to_double() / 256.0)
      gap = fmax(gap, line.nearest(q).1)
    }
  }
  let made = match flat_sheet(net) {
    Some(made) if !line_a.closed => made
    _ => spline_sheet(u_knots, v_knots, net)
  }
  let notes = if gap > 1.0e-9 {
    [
      "the blend's boundary lies up to \{places(gap, 4)} mm from the edges it was built on",
    ]
  } else {
    []
  }
  ({ ..made, notes, }, gap, line_a.closed)
}
