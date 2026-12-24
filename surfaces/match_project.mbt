// The parameters of the point of a surface nearest a given one: `project_with` of
// solidcore/crates/solidcore-kernel/src/eval/uv.rs, for planes and splines. Left out: hints, and
// parameters running on past the seam of a closed spline (they stop at its ends here).

///|
/// Most points of the surface the search measures.
const MAX_STARTS : Int32 = 16384

///|
/// Most of them it is refined from.
const NEWTON_STARTS : Int32 = 32

///|
/// A surface with the grid of its points the search starts from (empty for a plane).
priv struct Finder {
  surface : @brep.Surface
  box : ((Double, Double), (Double, Double))
  starts : Array[(@values.Vec3, @values.Vec2)]
  /// The box the control points lie in: the surface does not leave it.
  low : @values.Vec3
  high : @values.Vec3
}

///|
/// Even steps over the knots' interval, and each span's start and two points inside it.
fn starts_along(knots : Array[Double], a : Double, b : Double) -> Array[Double] {
  let all = Array::makei(17, k => a + (b - a) * k.to_double() / 16.0)
  let ends = [a, ..distinct(knots).filter(k => k > a && k < b), b]
  for i in 1..<ends.length() {
    let (p, q) = (ends[i - 1], ends[i])
    all.push(p + (q - p) * 0.25)
    all.push(p + (q - p) * 0.75)
    all.push(p)
  }
  all.sort()
  let out = []
  for x in all {
    if x.is_finite() && !(out.last() is Some(y) && y == x) {
      out.push(x)
    }
  }
  out
}

///|
fn thinned(items : Array[Double]) -> Array[Double] {
  let last = items.length() - 1
  let out = []
  for i, x in items {
    if i % 2 == 0 || i == last {
      out.push(x)
    }
  }
  out
}

///|
fn Finder::of(surface : @brep.Surface) -> Finder raise SurfacesError {
  let (u_knots, v_knots, nu, nv) = match surface {
    Plane(..) | PlaneThrough(..) => {
      let far = @double.infinity
      return {
        surface,
        box: ((-far, far), (-far, far)),
        starts: [],
        low: v3(-far, -far, -far),
        high: v3(far, far, far),
      }
    }
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.length(), at(points, 0).length())
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous.length(), at(homogeneous, 0).length())
    s => raise NotCovered("matching with \{kind_of(s)}")
  }
  let range = (knots : Array[Double], count : Int32) => {
    (at(knots, knots.length() - count - 1), at(knots, count))
  }
  let ((a, b), (c, d)) = (range(u_knots, nu), range(v_knots, nv))
  if !(a < b && c < d) {
    raise Broken("a surface over nothing")
  }
  let mut us = starts_along(u_knots, a, b)
  let mut vs = starts_along(v_knots, c, d)
  while us.length().to_double() * vs.length().to_double() >
        MAX_STARTS.to_double() {
    if us.length() >= vs.length() {
      us = thinned(us)
    } else {
      vs = thinned(vs)
    }
  }
  let starts = []
  for u in us {
    for v in vs {
      starts.push((surface_at(surface, u, v).0, v2(u, v)))
    }
  }
  let (low, high) = box_of(control_points(surface))
  { surface, box: ((a, b), (c, d)), starts, low, high, }
}

///|
/// The control points of a spline surface (none of another).
fn control_points(surface : @brep.Surface) -> Array[@values.Vec3] {
  match surface {
    Spline(points~, ..) => points.flatten()
    RationalSpline(homogeneous~, ..) => homogeneous.flatten().map(plain)
    _ => []
  }
}

///|
fn box_of(points : Array[@values.Vec3]) -> (@values.Vec3, @values.Vec3) {
  let inf = @double.infinity
  let mut lo = v3(inf, inf, inf)
  let mut hi = -lo
  for p in points {
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  (lo, hi)
}

///|
/// How far `p` is outside the surface's box.
fn Finder::outside(self : Finder, p : @values.Vec3) -> Double {
  let gap = (x : Double, a : Double, b : Double) => {
    fmax(fmax(a - x, x - b), 0.0)
  }
  v3(
    gap(p.x, self.low.x, self.high.x),
    gap(p.y, self.low.y, self.high.y),
    gap(p.z, self.low.z, self.high.z),
  ).len()
}

///|
/// The surface at `q`, running straight on past its sides: a curve that only touches a side is
/// then followed in one go.
fn Finder::run_on(
  self : Finder,
  q : @values.Vec2,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise SurfacesError {
  let ((a, b), (c, d)) = self.box
  let u = fmin(fmax(q.x, a), b)
  let v = fmin(fmax(q.y, c), d)
  let (p, su, sv) = surface_at(self.surface, u, v)
  (p + su.scale(q.x - u) + sv.scale(q.y - v), su, sv)
}

///|
/// Damped Gauss-Newton from `start`, kept within the box.
fn Finder::refined(
  self : Finder,
  p : @values.Vec3,
  start : @values.Vec2,
) -> (@values.Vec2, Double) raise SurfacesError {
  let ((a, b), (c, d)) = self.box
  let held = (x : Double, y : Double) => {
    v2(fmin(fmax(x, a), b), fmin(fmax(y, c), d))
  }
  let mut uv = held(start.x, start.y)
  let mut here = surface_at(self.surface, uv.x, uv.y)
  let mut dist = here.0.dist(p)
  let mut lambda = 1.0e-6
  for _ in 0..<60 {
    let (q, su, sv) = here
    let r = p - q
    let (e, f, g) = (su.dot(su), su.dot(sv), sv.dot(sv))
    let (g0, g1) = (su.dot(r), sv.dot(r))
    let scale = e + g
    if !(scale > 0.0 && scale.is_finite()) {
      break
    }
    let (e, g) = (e + lambda * scale, g + lambda * scale)
    let det = e * g - f * f
    if !(det.abs() > 0.0) {
      break
    }
    let next = held(
      uv.x + (g * g0 - f * g1) / det,
      uv.y + (e * g1 - f * g0) / det,
    )
    let there = surface_at(self.surface, next.x, next.y)
    let far = there.0.dist(p)
    if far <= dist {
      let moved = (next.x - uv.x).abs() + (next.y - uv.y).abs()
      uv = next
      here = there
      dist = far
      lambda = fmax(lambda * 0.1, 1.0e-12)
      if moved <= 1.0e-15 * (1.0 + uv.x.abs() + uv.y.abs()) {
        break
      }
    } else {
      lambda = lambda * 10.0
      if lambda > 1.0e8 {
        break
      }
    }
  }
  (uv, dist)
}

///|
/// The parameters of the point nearest `p`, and how far that is.
fn Finder::nearest(
  self : Finder,
  p : @values.Vec3,
) -> (@values.Vec2, Double)? raise SurfacesError {
  if !is_whole(p) {
    return None
  }
  if self.starts.is_empty() {
    let (o, x, y) = surface_at(self.surface, 0.0, 0.0)
    let r = p - o
    let (e, f, g) = (x.dot(x), x.dot(y), y.dot(y))
    let det = e * g - f * f
    if !(det.abs() > 0.0) {
      return None
    }
    let (g0, g1) = (x.dot(r), y.dot(r))
    let uv = v2((g * g0 - f * g1) / det, (e * g1 - f * g0) / det)
    let q = o + x.scale(uv.x) + y.scale(uv.y)
    return if is_whole(q) { Some((uv, q.dist(p))) } else { None }
  }
  // the nearest starts, nearest first
  let near : Array[(Double, @values.Vec2)] = []
  for s in self.starts {
    let r = s.0 - p
    let d = r.dot(r)
    if near.length() == NEWTON_STARTS && !(d < near[NEWTON_STARTS - 1].0) {
      continue
    }
    if near.length() == NEWTON_STARTS {
      ignore(near.pop())
    }
    let mut k = near.length()
    while k > 0 && near[k - 1].0 > d {
      k = k - 1
    }
    near.insert(k, (d, s.1))
  }
  let mut best : (@values.Vec2, Double)? = None
  for s in near {
    let (uv, d) = self.refined(p, s.1)
    if !(best is Some((_, b)) && !(d < b)) {
      best = Some((uv, d))
    }
  }
  best
}
