// Ported from untessellator-rs v0.4.0 (commit 5934bc11), fit.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// The plane, cylinder, cone, sphere or torus nearest a set of facets. Each has a direct fit, which
// is then refined on the facets' corners, for these lie on the surface that was meshed, with
// points that are far off counted less.

///|
priv struct Fit {
  surface : Surface
  /// The weighted root mean square of the corners' distances.
  residual : Double
  /// A cone's misfit in place and direction together; infinite for the others.
  score : Double
  /// How much the normals' angle to a cone's axis varies; infinite for the others.
  axis_cost : Double
  /// Only a place to start from, never a result.
  start_only : Bool
  /// The residual as a part of the facets' extent.
  rel_residual : Double
}

///|
fn Fit::new(surface : Surface, residual : Double) -> Fit {
  {
    surface,
    residual,
    score: @double.infinity,
    axis_cost: @double.infinity,
    start_only: false,
    rel_residual: @double.infinity,
  }
}

///|
fn Fit::start(surface : Surface) -> Fit {
  { ..Fit::new(surface, @double.infinity), start_only: true, }
}

///|
fn Fit::kind(self : Fit) -> Kind {
  self.surface.kind()
}

///|
/// Points with their weights.
priv struct Cloud {
  p : Array[Vec3]
  w : Array[Double]
  sum : Double
}

///|
fn Cloud::mean(self : Cloud) -> Vec3 {
  mean_of(i => self.p[i], self.w, self.sum)
}

///|
/// What a cone's fit needs whatever its axis is.
priv struct ConeBase {
  /// The point nearest all the facets' planes.
  apex : Vec3?
  /// How near they pass, as a part of the extent.
  concur : Double
  scale : Double
}

///|
/// The facets to fit: their centres, normals and areas, and their corners, each with a third of
/// the areas of the facets about it.
priv struct Gather {
  n : Int32
  p : Array[Vec3]
  normals : Array[Vec3]
  w : Array[Double]
  sum : Double
  pos : Cloud
  /// The mean of the corners.
  mean : Vec3
  /// The median of the facets' stronger curvature, a hint at a torus's smaller radius.
  bend : Double?
  mut cone : ConeBase?
}

///|
fn gather(tris : Array[Int32], mesh : Mesh) -> Gather {
  let p = tris.map(t => mesh.centroids[t])
  let normals = tris.map(t => mesh.normals[t])
  let w = tris.map(t => mesh.areas[t])
  let mut sum = 0.0
  for x in w {
    sum += x
  }
  let index : Map[Int32, Int32] = Map([])
  let corners = []
  let weights = []
  for i, t in tris {
    for k in 0..<3 {
      let id = mesh.points[t * 3 + k]
      match index.get(id) {
        Some(j) => weights[j] += w[i] / 3.0
        None => {
          index[id] = corners.length()
          corners.push(mesh.corner(t, k))
          weights.push(w[i] / 3.0)
        }
      }
    }
  }
  let mut weight = 0.0
  for x in weights {
    weight += x
  }
  let bends = tris.filter(t => mesh.curved[t]).map(t => mesh.k1[t].abs())
  let bend = if bends.length() >= 3 {
    Some(nth(FixedArray::from_array(bends), bends.length() / 2))
  } else {
    None
  }
  let pos = { p: corners, w: weights, sum: weight, }
  {
    n: tris.length(),
    p,
    normals,
    w,
    sum,
    pos,
    mean: pos.mean(),
    bend,
    cone: None,
  }
}

///|
fn Gather::mean_normal(self : Gather) -> Vec3 {
  mean_of(i => self.normals[i], self.w, self.sum)
}

///|
fn fit_plane(g : Gather) -> Fit {
  let pos = g.pos
  let origin = g.mean
  let (_, vectors) = eigen3(spread_of(i => pos.p[i], pos.w, pos.sum, origin))
  let mut normal = vectors[0]
  if dot(normal, g.mean_normal()) < 0.0 {
    normal = -normal
  }
  let mut e = 0.0
  for i, q in pos.p {
    let d = dot(q - origin, normal)
    e += pos.w[i] * d * d
  }
  Fit::new(Plane(origin~, normal~), (e / pos.sum).sqrt())
}

///|
/// `n` rows of `m` zeros.
fn zeros(n : Int32, m : Int32) -> FixedArray[FixedArray[Double]] {
  FixedArray::makei(n, _ => FixedArray::make(m, 0.0))
}

///|
/// The circle through the points along the axis.
fn fit_cylinder(g : Gather, axis : Vec3) -> Fit? {
  let pos = g.pos
  let origin = g.mean
  let xh = perp(axis)
  let yh = normalize(cross(axis, xh))
  let a = zeros(3, 3)
  let b = FixedArray::make(3, 0.0)
  let n = pos.p.length()
  let us = FixedArray::make(n, 0.0)
  let vs = FixedArray::make(n, 0.0)
  let row = FixedArray::make(3, 1.0)
  for i, q in pos.p {
    let w = pos.w[i]
    let d = q - origin
    let z = dot(d, axis)
    let r = d - axis.scale(z)
    let u = dot(r, xh)
    let v = dot(r, yh)
    us[i] = u
    vs[i] = v
    row[0] = 2.0 * u
    row[1] = 2.0 * v
    let rhs = u * u + v * v
    for j in 0..<3 {
      b[j] += w * rhs * row[j]
      for k in 0..<3 {
        a[j][k] += w * row[j] * row[k]
      }
    }
  }
  guard solve3(a, b) is Some(sol) else { return None }
  let r2 = sol.z + sol.x * sol.x + sol.y * sol.y
  if !(r2 > 0.0) || !@values.is_finite(r2) {
    return None
  }
  let radius = r2.sqrt()
  let point = origin + (xh.scale(sol.x) + yh.scale(sol.y))
  let mut e = 0.0
  for i in 0..<n {
    let d = (squared(us[i] - sol.x) + squared(vs[i] - sol.y)).sqrt() - radius
    e += pos.w[i] * d * d
  }
  Some(Fit::new(Cylinder(axis~, point~, radius~), (e / pos.sum).sqrt()))
}

///|
/// The point nearest the planes of all facets.
fn apex_from_planes(g : Gather) -> Vec3? {
  let a = zeros(3, 3)
  let b = FixedArray::make(3, 0.0)
  for i in 0..<g.n {
    let w = g.w[i]
    let r = g.normals[i]
    let d = dot(r, g.p[i])
    let row : FixedArray[Double] = [r.x, r.y, r.z]
    for j in 0..<3 {
      b[j] += w * d * row[j]
      for k in 0..<3 {
        a[j][k] += w * row[j] * row[k]
      }
    }
  }
  match solve3(a, b) {
    Some(x) if x.is_finite() => Some(x)
    _ => None
  }
}

///|
/// 89 degrees: the widest half angle of a cone.
const MAX_HALF : Double = 1.5533

///|
/// How much the normals' angle to an axis varies: the variance of its cosine, from 8 facets on
/// without the fifth that is farthest from the mean.
fn axis_spread(g : Gather, axis : Vec3) -> Double {
  let along = FixedArray::makei(g.n, i => dot(g.normals[i], axis))
  let mut sd = 0.0
  let mut sdd = 0.0
  for i, a in along {
    sd += g.w[i] * a
    sdd += g.w[i] * a * a
  }
  let all = most(sdd / g.sum - squared(sd / g.sum), 0.0)
  if g.n < 8 {
    return all
  }
  let mean = sd / g.sum
  let kept = (g.n.to_double() * 0.8).floor().to_int()
  let keep = if kept > 4 { kept } else { 4 }
  let last = nth(along.map(a => (a - mean).abs()), keep - 1)
  // Of those just as far as the last one kept, the first ones are kept.
  let mut ties = keep
  for a in along {
    if (a - mean).abs() < last {
      ties -= 1
    }
  }
  let mut tw = 0.0
  let mut ts = 0.0
  let mut tss = 0.0
  for i, a in along {
    let off = (a - mean).abs()
    if off > last || (off == last && ties <= 0) {
      continue
    }
    if off == last {
      ties -= 1
    }
    tw += g.w[i]
    ts += g.w[i] * a
    tss += g.w[i] * a * a
  }
  if tw > 0.0 {
    most(tss / tw - squared(ts / tw), 0.0)
  } else {
    all
  }
}

///|
fn Gather::cone_base(self : Gather) -> ConeBase {
  if self.cone is Some(base) {
    return base
  }
  let pos = self.pos
  let origin = self.mean
  let apex = apex_from_planes(self)
  let mut concur = @double.infinity
  if apex is Some(at) {
    let mut acc = 0.0
    let mut sum = 0.0
    let mut extent = 0.0
    for i in 0..<self.n {
      acc += self.w[i] * dot(self.normals[i], at - self.p[i]).abs()
      sum += self.w[i]
      extent = most(extent, norm(self.p[i] - origin))
    }
    if sum > 0.0 && extent > 0.0 {
      concur = acc / sum / extent
    }
  }
  let mut s2 = 0.0
  for i, p in pos.p {
    let d = p - origin
    s2 += pos.w[i] * dot(d, d)
  }
  let s = (s2 / pos.sum).sqrt()
  let base = { apex, concur, scale: if s > 0.0 { s } else { 1.0 }, }
  self.cone = Some(base)
  base
}

///|
/// How far `q` is along an axis and from it.
fn axial(q : Vec3, axis : Vec3, origin : Vec3) -> (Double, Double) {
  let d = q - origin
  let z = dot(d, axis)
  (z, norm(d - axis.scale(z)))
}

///|
/// `spread` is the axis's `axis_spread`, where it is known.
fn fit_cone(g : Gather, axis : Vec3, spread : Double?) -> Fit? {
  let pos = g.pos
  let origin = g.mean
  let base = g.cone_base()
  let mut s_abs = 0.0
  for i in 0..<g.n {
    s_abs += g.w[i] * dot(g.normals[i], axis).abs()
  }
  let angles = [@det.asin(within(s_abs / g.sum, 0.0, 1.0))]
  let planes_apex = base.apex
  if planes_apex is Some(at) && pos.p.length() >= 3 && base.concur < 1.0e-4 {
    for sign in [1.0, -1.0] {
      let mut acc = 0.0
      let mut sum = 0.0
      for i, p in pos.p {
        let d = p - at
        let l = norm(d)
        if !(l > 1.0e-14) {
          continue
        }
        let c = sign * dot(d, axis) / l
        acc += pos.w[i] * @det.acos(within(c, -1.0, 1.0))
        sum += pos.w[i]
      }
      if sum > 0.0 {
        let a = acc / sum
        if a > 1.0e-4 && a < MAX_HALF {
          angles.push(a)
          break
        }
      }
    }
  }
  let mut best : (Vec3, Vec3, Double)? = None
  let mut best_cost = @double.infinity
  for half in angles {
    if !(half > 1.0e-4) || half > MAX_HALF {
      continue
    }
    let tan = @det.tan(half)
    let (sin, cos) = @det.sin_cos(half)
    for sign in [1.0, -1.0] {
      let along = axis.scale(sign)
      let mut z0 = 0.0
      for i, p in pos.p {
        let (z, r) = axial(p, along, origin)
        z0 += pos.w[i] * (z - r / tan)
      }
      z0 /= pos.sum
      let on_axis = origin + along.scale(z0)
      let tried = match planes_apex {
        Some(at) => [at, on_axis]
        None => [on_axis]
      }
      for at in tried {
        let mut e = 0.0
        for i, p in pos.p {
          let (z, r) = axial(p, along, at)
          let d = r * cos - z * sin
          e += pos.w[i] * d * d
        }
        if e < best_cost {
          best_cost = e
          best = Some((along, at, half))
        }
      }
    }
  }
  guard best is Some((axis, apex, half_angle)) && apex.is_finite() else {
    return None
  }
  let (sin, cos) = @det.sin_cos(half_angle)
  let mut en = 0.0
  for i in 0..<g.n {
    let d = g.p[i] - apex
    let z = dot(d, axis)
    let mut r = d - axis.scale(z)
    let rn = norm(r)
    if rn > 1.0e-12 {
      r = r.scale(1.0 / rn)
    }
    let c = dot(g.normals[i], r.scale(cos) - axis.scale(sin))
    en += g.w[i] * most(1.0 - c * c, 0.0)
  }
  let axis_cost = match spread {
    Some(x) => x
    None => axis_spread(g, axis)
  }
  Some({
    ..Fit::new(Cone(axis~, apex~, half_angle~), (best_cost / g.sum).sqrt()),
    score: (best_cost / pos.sum + base.scale * base.scale * (en / g.sum)).sqrt(),
    axis_cost,
  })
}

///|
/// The centre of the circle, across `axis`, of the facets' centres moved in by `s`.
fn spine_centre(g : Gather, s : Double, axis : Vec3, about : Vec3) -> Vec3? {
  let e1 = perp(axis)
  let e2 = cross(axis, e1)
  let a = zeros(3, 3)
  let b = FixedArray::make(3, 0.0)
  let row = FixedArray::make(3, 1.0)
  for i in 0..<g.n {
    let d = g.p[i] - g.normals[i].scale(s) - about
    let u = dot(d, e1)
    let v = dot(d, e2)
    let w = g.w[i]
    row[0] = u
    row[1] = v
    let rhs = -(u * u + v * v)
    for r in 0..<3 {
      for c in 0..<3 {
        a[r][c] += w * row[r] * row[c]
      }
      b[r] += w * row[r] * rhs
    }
  }
  guard solve3(a, b) is Some(x) && x.is_finite() else { return None }
  Some(about + (e1.scale(-x.x / 2.0) + e2.scale(-x.y / 2.0)))
}

///|
/// The facets' centres moved in by `r`, on the side of `sign`: how flat they are, and across what.
priv struct Probe {
  planar : Double
  axis : Vec3
  centre : Vec3
  r : Double
  sign : Double
}

///|
fn Probe::of(g : Gather, r : Double, sign : Double) -> Probe {
  let q = i => g.p[i] - g.normals[i].scale(sign * r)
  let centre = mean_of(q, g.w, g.sum)
  let (values, vectors) = eigen3(spread_of(q, g.w, g.sum, centre))
  { planar: most(values[0], 0.0).sqrt(), axis: vectors[0], centre, r, sign, }
}

///|
/// The centre of the ring this flat a cloud lies on.
fn Probe::ring(self : Probe, g : Gather, axis : Vec3) -> Vec3 {
  match spine_centre(g, self.sign * self.r, axis, self.centre) {
    Some(c) => c
    None => self.centre
  }
}

///|
/// Where `f` is least, by the golden section.
fn golden(
  lo : Double,
  hi : Double,
  tol : Double,
  steps : Int32,
  f : (Double) -> Double,
) -> Double {
  let phi = 0.6180339887
  let mut a = lo
  let mut b = hi
  let mut c1 = b - phi * (b - a)
  let mut c2 = a + phi * (b - a)
  let mut f1 = f(c1)
  let mut f2 = f(c2)
  for _ in 0..<steps {
    if !(b - a > tol) {
      break
    }
    if f1 < f2 {
      b = c2
      c2 = c1
      f2 = f1
      c1 = b - phi * (b - a)
      f1 = f(c1)
    } else {
      a = c1
      c1 = c2
      f1 = f2
      c2 = a + phi * (b - a)
      f2 = f(c2)
    }
  }
  0.5 * (a + b)
}

///|
/// Moved in by the smaller radius a torus's points lie on a circle: the radius at which they are
/// flattest gives the axis, and the circle the larger radius. The best of several starts is taken.
fn fit_torus(g : Gather) -> Fit? {
  let pos = g.pos
  let origin = mean_of(i => g.p[i], g.w, g.sum)
  let mut ext = 0.0
  for q in g.p {
    ext = most(ext, norm(q - origin))
  }
  if !(ext > 0.0) {
    return None
  }
  let hint = match g.bend {
    Some(k) if k > 1.0e-12 => Some(1.0 / k)
    _ => None
  }
  let mut best : Probe? = None
  let minima : Array[Probe] = []
  for sign in [1.0, -1.0] {
    let (lo, hi) = match hint {
      Some(h) => (most(0.02 * ext, 0.5 * h), least(4.0 * ext, 2.0 * h))
      None => (0.02 * ext, 2.0 * ext)
    }
    if !(hi > lo) {
      continue
    }
    let steps = 48
    let scan = Array::makei(steps + 1, i => {
      Probe::of(g, lo + (hi - lo) * (i.to_double() / steps.to_double()), sign)
    })
    let mut flat = scan[0]
    for probe in scan {
      if probe.planar < flat.planar {
        flat = probe
      }
    }
    for i in 1..<steps {
      if scan[i].planar <= scan[i - 1].planar &&
        scan[i].planar <= scan[i + 1].planar {
        minima.push(scan[i])
      }
    }
    let span = (hi - lo) / steps.to_double()
    let r = golden(
      most(lo, flat.r - span),
      least(hi, flat.r + span),
      1.0e-9 * ext,
      40,
      x => Probe::of(g, x, sign).planar,
    )
    let probe = Probe::of(g, r, sign)
    match best {
      Some(b) if !(probe.planar < b.planar) => ()
      _ => best = Some(probe)
    }
  }
  guard best is Some(best) && best.r > 0.0 else { return None }
  let axis = normalize(best.axis)
  let center = best.ring(g, axis)
  let np = pos.p.length()
  let rho = FixedArray::make(np, 0.0)
  let zz = FixedArray::make(np, 0.0)
  let mut w_all = 0.0
  for i, p in pos.p {
    let d = p - center
    let z = dot(d, axis)
    rho[i] = norm(d - axis.scale(z))
    zz[i] = z
    w_all += pos.w[i]
  }
  let tube = (rr : Double, i : Int32) => {
    (squared(rho[i] - rr) + zz[i] * zz[i]).sqrt()
  }
  let spread = rr => {
    let mut sd = 0.0
    let mut sdd = 0.0
    for i in 0..<np {
      let d = tube(rr, i)
      sd += pos.w[i] * d
      sdd += pos.w[i] * d * d
    }
    let mean = sd / w_all
    (mean, most(sdd / w_all - mean * mean, 0.0))
  }
  let misfit = (rr, r) => {
    let mut e = 0.0
    for i in 0..<np {
      let d = tube(rr, i) - r
      e += pos.w[i] * d * d
    }
    e / w_all
  }
  let mut r0 = 0.0
  for i in 0..<np {
    r0 += pos.w[i] * rho[i]
  }
  r0 /= w_all
  let sizes : Array[(Double, Double)] = []
  let major = golden(
    most(r0 - 2.0 * best.r, 1.0e-12),
    r0 + 2.0 * best.r,
    1.0e-12 * ext,
    60,
    x => spread(x).1,
  )
  sizes.push((major, spread(major).0))
  if hint is Some(h) {
    let major = golden(
      most(r0 - 2.0 * h, 1.0e-12),
      r0 + 2.0 * h,
      1.0e-12 * ext,
      60,
      x => misfit(x, h),
    )
    sizes.push((major, h))
  }
  let real = (major : Double, minor : Double) => {
    major > 0.0 &&
    minor > 0.0 &&
    @values.is_finite(major) &&
    @values.is_finite(minor)
  }
  let mut chosen : (Double, Double)? = None
  let mut best_e = @double.infinity
  for size in sizes {
    let (major, minor) = size
    if !real(major, minor) || minor >= major {
      continue
    }
    let e = misfit(major, minor)
    if e < best_e {
      best_e = e
      chosen = Some(size)
    }
  }
  let starts : Array[Fit] = []
  let direct = match chosen {
    Some((major, minor)) =>
      Some(
        Fit::new(
          Torus(axis~, center~, major~, minor~),
          misfit(major, minor).sqrt(),
        ),
      )
    None => None
  }
  if direct is Some(fit) {
    starts.push(fit)
  }
  minima.sort_by((a, b) => compare_numbers(a.planar, b.planar))
  let tubes = []
  for i, m in minima {
    if i < 4 {
      tubes.push(m)
    }
  }
  if hint is Some(h) {
    tubes.push(Probe::of(g, h, 1.0))
    tubes.push(Probe::of(g, h, -1.0))
  }
  for m in tubes {
    let axis = normalize(m.axis)
    let center = m.ring(g, axis)
    let mut major = 0.0
    for i in 0..<g.n {
      let d = g.p[i] - g.normals[i].scale(m.sign * m.r) - center
      let z = dot(d, axis)
      major += g.w[i] * most(dot(d, d) - z * z, 0.0).sqrt()
    }
    major /= g.sum
    if major > 0.0 && @values.is_finite(major) {
      starts.push(Fit::start(Torus(axis~, center~, major~, minor=m.r)))
    }
  }
  for size in sizes {
    let (major, minor) = size
    if real(major, minor) {
      starts.push(Fit::start(Torus(axis~, center~, major~, minor~)))
    }
  }
  match refine_best(g, starts, dedupe=false) {
    Some(fit) => Some(fit)
    None => direct
  }
}

///|
/// The point nearest all facets' normal lines, and then the sphere through the corners.
fn fit_sphere(g : Gather) -> Fit? {
  let a = zeros(3, 3)
  let b = FixedArray::make(3, 0.0)
  for i in 0..<g.n {
    let w = g.w[i]
    let n = g.normals[i]
    let p = g.p[i]
    let at : FixedArray[Double] = [p.x, p.y, p.z]
    let pm : FixedArray[FixedArray[Double]] = [
      [1.0 - n.x * n.x, -n.x * n.y, -n.x * n.z],
      [-n.y * n.x, 1.0 - n.y * n.y, -n.y * n.z],
      [-n.z * n.x, -n.z * n.y, 1.0 - n.z * n.z],
    ]
    for r in 0..<3 {
      for c in 0..<3 {
        a[r][c] += w * pm[r][c]
        b[r] += w * pm[r][c] * at[c]
      }
    }
  }
  guard solve3(a, b) is Some(near) else { return None }
  let mut center = near
  let pos = g.pos
  if pos.p.length() >= 4 {
    let m = zeros(4, 5)
    let row = FixedArray::make(4, 1.0)
    for i, q in pos.p {
      let w = pos.w[i]
      row[0] = 2.0 * q.x
      row[1] = 2.0 * q.y
      row[2] = 2.0 * q.z
      let value = dot(q, q)
      for r in 0..<4 {
        m[r][4] += w * value * row[r]
        for c in 0..<4 {
          m[r][c] += w * row[r] * row[c]
        }
      }
    }
    if solve_scaled(m, 4) is Some(sol) {
      let r2 = sol[3] + sol[0] * sol[0] + sol[1] * sol[1] + sol[2] * sol[2]
      if r2 > 0.0 && @values.is_finite(r2) {
        center = vec3(sol[0], sol[1], sol[2])
      }
    }
  }
  let mut radius = 0.0
  let mut weight = 0.0
  for i, p in pos.p {
    radius += pos.w[i] * norm(p - center)
    weight += pos.w[i]
  }
  radius = if weight > 0.0 { radius / weight } else { 0.0 }
  if !(radius > 1.0e-9) || !@values.is_finite(radius) {
    return None
  }
  let mut e = 0.0
  for i, p in pos.p {
    let d = norm(p - center) - radius
    e += pos.w[i] * d * d
  }
  Some(Fit::new(Sphere(center~, radius~), (e / most(weight, 1.0e-30)).sqrt()))
}

///|
fn sum_of_squares(v : FixedArray[Double]) -> Double {
  let mut sum = 0.0
  for x in v {
    sum += x * x
  }
  sum
}

///|
/// The numbers at which the sum of the squares of `m` residuals is least, from `x0` on (the
/// method of Levenberg and Marquardt, with slopes by differences).
fn least_squares(
  x0 : FixedArray[Double],
  m : Int32,
  residuals : (FixedArray[Double], FixedArray[Double]) -> Unit,
  step : Double,
  max_steps : Int32,
) -> FixedArray[Double]? {
  let k = x0.length()
  let mut x = x0
  let mut f = FixedArray::make(m, 0.0)
  residuals(x, f)
  let mut cost = sum_of_squares(f)
  if !@values.is_finite(cost) {
    return None
  }
  let slopes = FixedArray::make(m * k, 0.0)
  let moved = FixedArray::make(m, 0.0)
  let mut tried = FixedArray::make(m, 0.0)
  let mut lambda = 1.0e-3
  let mut count = 0
  while count < max_steps && cost > 0.0 {
    count += 1
    for j in 0..<k {
      let xp = x.copy()
      xp[j] += step
      residuals(xp, moved)
      for i in 0..<m {
        slopes[i * k + j] = (moved[i] - f[i]) / step
      }
    }
    let a = zeros(k, k)
    let g = FixedArray::make(k, 0.0)
    for i in 0..<m {
      let at = i * k
      let fi = f[i]
      for p in 0..<k {
        let ja = slopes[at + p]
        if ja == 0.0 {
          continue
        }
        g[p] += ja * fi
        let row = a[p]
        for q in p..<k {
          row[q] += ja * slopes[at + q]
        }
      }
    }
    let mut largest = 0.0
    for p in 0..<k {
      for q in 0..<p {
        a[p][q] = a[q][p]
      }
      largest = most(largest, a[p][p])
    }
    if !(largest > 0.0) {
      break
    }
    let mut go_on = false
    while lambda < 1.0e10 {
      let rows = FixedArray::makei(k, p => {
        let row = FixedArray::make(k + 1, 0.0)
        for q in 0..<k {
          row[q] = a[p][q]
        }
        row[p] += lambda * most(a[p][p], 1.0e-12 * largest)
        row[k] = -g[p]
        row
      })
      if solve_rows(rows, k) is Some(dx) {
        let xn = FixedArray::makei(k, p => x[p] + dx[p])
        residuals(xn, tried)
        let next = sum_of_squares(tried)
        if next < cost {
          let gain = cost - next
          x = xn
          let old = f
          f = tried
          tried = old
          cost = next
          lambda = most(lambda * 0.3, 1.0e-12)
          go_on = gain > 1.0e-14 * cost
          break
        }
      }
      lambda *= 10.0
    }
    if !go_on {
      break
    }
  }
  Some(x)
}

///|
fn tangent_frame(axis : Vec3) -> (Vec3, Vec3) {
  let t1 = perp(axis)
  (t1, normalize(cross(axis, t1)))
}

///|
/// The points' mean and the farthest one's distance from it.
fn Cloud::extent(self : Cloud) -> (Vec3, Double) {
  let c = self.mean()
  let mut ext = 0.0
  for q in self.p {
    ext = most(ext, norm(q - c))
  }
  (c, if ext > 0.0 { ext } else { 1.0 })
}

///|
/// A residual this small, as a part of the extent, is the surface itself.
const EXACT_REL : Double = 1.0e-6

///|
priv struct Refined {
  /// The points' distances, and those from the surface started with.
  d : FixedArray[Double]
  d0 : FixedArray[Double]
  fit : Fit?
}

///|
/// Refines by least squares again and again, each time with the points that are far off in terms
/// of the median distance counted less; the numbers, their distances' mean and the distances.
fn robust_fit(
  pos : Cloud,
  x0 : FixedArray[Double],
  distances : (FixedArray[Double], FixedArray[Double]) -> Unit,
  ext : Double,
) -> (FixedArray[Double], Double, FixedArray[Double], FixedArray[Double])? {
  let n = pos.p.length()
  let wn = FixedArray::makei(n, i => pos.w[i] / pos.sum)
  let d = FixedArray::make(n, 0.0)
  let floor = 1.0e-12 * ext
  distances(x0, d)
  if !d.all(x => @values.is_finite(x)) {
    return None
  }
  let d0 = d.copy()
  let mut x = x0
  let mut sigma = most(typical(d), floor)
  let sw = FixedArray::make(n, 0.0)
  for _ in 0..<8 {
    for i in 0..<n {
      sw[i] = (wn[i] / (1.0 + squared(d[i] / sigma))).sqrt()
    }
    let residuals = (at, out : FixedArray[Double]) => {
      distances(at, out)
      for i in 0..<n {
        out[i] *= sw[i]
      }
    }
    guard least_squares(x, n, residuals, 1.0e-7, 100) is Some(next) else {
      break
    }
    x = next
    distances(x, d)
    let scale = most(typical(d), floor)
    let settled = (scale - sigma).abs() <= 0.01 * sigma
    sigma = scale
    if settled {
      break
    }
  }
  let mut e = 0.0
  for i in 0..<n {
    e += wn[i] * d[i] * d[i]
  }
  Some((x, e.sqrt(), d, d0))
}

///|
/// The nearest surface of `start`'s kind; its fit is none when what comes out is no surface.
fn refine_surface(pos : Cloud, start : Surface) -> Refined? {
  let (c, ext) = pos.extent()
  let points = pos.p
  let done = (
    result : (
      FixedArray[Double],
      Double,
      FixedArray[Double],
      FixedArray[Double],
    )?,
    make : (FixedArray[Double]) -> Surface?,
  ) => {
    match result {
      None => None
      Some((x, rms, d, d0)) => {
        let fit = if @values.is_finite(rms) {
          make(x).map(s => Fit::new(s, rms))
        } else {
          None
        }
        Some({ d, d0, fit, })
      }
    }
  }
  match start {
    Plane(origin~, normal~) => {
      let n0 = normalize(normal)
      let (t1, t2) = tangent_frame(n0)
      let unpack = (x : FixedArray[Double]) => {
        (
          normalize(n0 + (t1.scale(x[0]) + t2.scale(x[1]))),
          origin + n0.scale(x[2] * ext),
        )
      }
      let result = robust_fit(
        pos,
        [0.0, 0.0, 0.0],
        (x, out) => {
          let (n, o) = unpack(x)
          for i, q in points {
            out[i] = dot(q - o, n)
          }
        },
        ext,
      )
      done(result, x => {
        let (n, o) = unpack(x)
        if n.is_finite() {
          Some(Plane(origin=c - n.scale(dot(c - o, n)), normal=n))
        } else {
          None
        }
      })
    }
    Cylinder(axis~, point~, radius~) => {
      let ax0 = normalize(axis)
      let (t1, t2) = tangent_frame(ax0)
      let c0 = point + ax0.scale(dot(c - point, ax0))
      let unpack = (x : FixedArray[Double]) => {
        (
          c0 + (t1.scale(x[0]) + t2.scale(x[1])).scale(ext),
          normalize(ax0 + (t1.scale(x[2]) + t2.scale(x[3]))),
          x[4] * ext,
        )
      }
      let result = robust_fit(
        pos,
        [0.0, 0.0, 0.0, 0.0, radius / ext],
        (x, out) => {
          let (p, a, r) = unpack(x)
          for i, q in points {
            let d = q - p
            let z = dot(d, a)
            out[i] = most(dot(d, d) - z * z, 0.0).sqrt() - r
          }
        },
        ext,
      )
      done(result, x => {
        let (point, axis, radius) = unpack(x)
        if radius > 0.0 && point.is_finite() {
          Some(Cylinder(axis~, point~, radius~))
        } else {
          None
        }
      })
    }
    Cone(axis~, apex~, half_angle~) => {
      let ax0 = normalize(axis)
      let (t1, t2) = tangent_frame(ax0)
      let zc = dot(c - apex, ax0)
      let c0 = apex + ax0.scale(zc)
      let unpack = (x : FixedArray[Double]) => {
        (
          c0 + (t1.scale(x[0]) + t2.scale(x[1])).scale(ext),
          normalize(ax0 + (t1.scale(x[2]) + t2.scale(x[3]))),
          x[4] * ext,
          x[5],
        )
      }
      let result = robust_fit(
        pos,
        [0.0, 0.0, 0.0, 0.0, zc * @det.tan(half_angle) / ext, half_angle],
        (x, out) => {
          let (p, a, r0, angle) = unpack(x)
          let cos = @det.cos(angle)
          let tan = @det.tan(angle)
          for i, q in points {
            let d = q - p
            let z = dot(d, a)
            let rho = most(dot(d, d) - z * z, 0.0).sqrt()
            out[i] = (rho - r0 - z * tan) * cos
          }
        },
        ext,
      )
      done(result, x => {
        let (p, a, r0, angle) = unpack(x)
        let (axis, half_angle) = if angle < 0.0 {
          (-a, -angle)
        } else {
          (a, angle)
        }
        if !(half_angle > 1.0e-4) || !(half_angle < MAX_HALF) {
          return None
        }
        let apex = p - axis.scale(r0 / @det.tan(half_angle))
        if apex.is_finite() {
          Some(Cone(axis~, apex~, half_angle~))
        } else {
          None
        }
      })
    }
    Sphere(center~, radius~) => {
      let unpack = (x : FixedArray[Double]) => {
        (center + vec3(x[0], x[1], x[2]).scale(ext), x[3] * ext)
      }
      let result = robust_fit(
        pos,
        [0.0, 0.0, 0.0, radius / ext],
        (x, out) => {
          let (at, r) = unpack(x)
          for i, q in points {
            out[i] = norm(q - at) - r
          }
        },
        ext,
      )
      done(result, x => {
        let (center, radius) = unpack(x)
        if radius > 0.0 && center.is_finite() {
          Some(Sphere(center~, radius~))
        } else {
          None
        }
      })
    }
    Torus(axis~, center~, major~, minor~) => {
      let ax0 = normalize(axis)
      let (t1, t2) = tangent_frame(ax0)
      let unpack = (x : FixedArray[Double]) => {
        (
          center +
          (t1.scale(x[0]) + t2.scale(x[1]) + ax0.scale(x[2])).scale(ext),
          normalize(ax0 + (t1.scale(x[3]) + t2.scale(x[4]))),
          x[5] * ext,
          x[6] * ext,
        )
      }
      let result = robust_fit(
        pos,
        [0.0, 0.0, 0.0, 0.0, 0.0, major / ext, minor / ext],
        (x, out) => {
          let (at, a, rr, r) = unpack(x)
          for i, q in points {
            let d = q - at
            let z = dot(d, a)
            let rho = most(dot(d, d) - z * z, 0.0).sqrt()
            out[i] = (squared(rho - rr) + z * z).sqrt() - r
          }
        },
        ext,
      )
      done(result, x => {
        let (center, axis, major, minor) = unpack(x)
        if major > 0.0 && minor > 0.0 && center.is_finite() {
          Some(Torus(axis~, center~, major~, minor~))
        } else {
          None
        }
      })
    }
  }
}

///|
/// Planes across the normals of a few facets, spread over the region.
fn plane_starts(g : Gather, most : Int32) -> Array[Fit] {
  let mean = g.mean_normal()
  let out = []
  let stride = if g.n / most > 1 { g.n / most } else { 1 }
  let mut i = 0
  while i < g.n && out.length() < most {
    let n = g.normals[i]
    if norm(n) > 0.5 {
      let normal = if dot(n, mean) < 0.0 { -n } else { n }
      out.push(Fit::start(Plane(origin=g.p[i], normal~)))
    }
    i += stride
  }
  out
}

///|
/// The sine of the angle between each facet's normal and the surface's there.
fn normal_misfit(s : Surface, g : Gather) -> FixedArray[Double] {
  let across_axis = (q, o, a : Vec3) => {
    let r = radial(q, o, a)
    let rn = norm(r)
    if rn > 0.0 {
      r.scale(1.0 / rn)
    } else {
      r
    }
  }
  let normal : (Vec3) -> Vec3 = match s {
    Plane(normal~, ..) => _ => normal
    Sphere(center~, ..) => q => q - center
    Cylinder(axis~, point~, ..) => {
      let a = normalize(axis)
      q => across_axis(q, point, a)
    }
    Cone(axis~, apex~, half_angle~) => {
      let a = normalize(axis)
      let (sin, cos) = @det.sin_cos(half_angle)
      q => across_axis(q, apex, a).scale(cos) - a.scale(sin)
    }
    Torus(axis~, center~, major~, ..) => {
      let a = normalize(axis)
      q => q - center - across_axis(q, center, a).scale(major)
    }
  }
  FixedArray::makei(g.n, i => {
    let v = normal(g.p[i])
    let l = norm(v)
    let c = if l > 0.0 { dot(g.normals[i], v).abs() / l } else { 0.0 }
    most(1.0 - least(c * c, 1.0), 0.0).sqrt()
  })
}

///|
fn largest_coordinate(p : Array[Vec3]) -> Double {
  let mut m = 0.0
  for q in p {
    m = most(m, most(q.x.abs(), most(q.y.abs(), q.z.abs())))
  }
  m
}

///|
/// The spread that the median of the sizes stands for, were they spread as errors usually are.
fn typical(a : FixedArray[Double]) -> Double {
  if a.is_empty() {
    @double.infinity
  } else {
    1.4826 * nth(a.map(x => x.abs()), a.length() / 2)
  }
}

///|
/// Refines the starts, the likeliest first and with `dedupe` one for each axis, and takes the one
/// that explains the corners' places and the facets' normals best.
fn refine_best(g : Gather, starts : Array[Fit], dedupe~ : Bool) -> Fit? {
  let pos = g.pos
  let (_, ext) = pos.extent()
  let ordered = starts.mapi((i, s) => {
    (typical(normal_misfit(s.surface, g)), i, s)
  })
  ordered.sort_by((a, b) => {
    let by_misfit = compare_numbers(a.0, b.0)
    if by_misfit != 0 {
      by_misfit
    } else {
      a.1.compare(b.1)
    }
  })
  let found : Array[(Fit, FixedArray[Double])] = []
  let axes : Array[Vec3] = []
  for item in ordered {
    let start = item.2
    if dedupe && start.surface.direction() is Some(along) {
      let a = normalize(along)
      if axes.any(b => dot(a, b).abs() > 0.9998) {
        continue
      }
      axes.push(a)
    }
    guard refine_surface(pos, start.surface) is Some(refined) else { continue }
    if !start.start_only {
      found.push((start, refined.d0))
    }
    if refined.fit is Some(fit) {
      found.push((fit, refined.d))
      if fit.residual <= EXACT_REL * ext {
        break
      }
    }
  }
  if found.length() <= 1 {
    return found.get(0).map(c => c.0)
  }
  // Differences this small come from how the coordinates were rounded.
  let quantum = 6.0e-8 * largest_coordinate(pos.p)
  let edge = (2.0 * g.sum / g.n.to_double()).sqrt()
  let mut sp = @double.infinity
  let mut sn = @double.infinity
  let turns = found.map(c => normal_misfit(c.0.surface, g))
  for i, c in found {
    sp = least(sp, typical(c.1))
    sn = least(sn, typical(turns[i]))
  }
  sp = most(most(sp, quantum), 1.0e-12 * ext)
  sn = most(most(sn, if edge > 0.0 { quantum / edge } else { 0.0 }), 1.0e-12)
  let mut best : Fit? = None
  let mut best_cost = @double.infinity
  for i, c in found {
    let mut cost = 0.0
    for j, d in c.1 {
      cost += pos.w[j] * @det.ln_1p(squared(d / sp))
    }
    for j, e in turns[i] {
      cost += g.w[j] * @det.ln_1p(squared(e / sn))
    }
    if cost < best_cost {
      best_cost = cost
      best = Some(c.0)
    }
  }
  best
}

///|
fn axis_seeds(g : Gather) -> Array[Vec3] {
  let mean = g.mean_normal()
  let (_, gv) = eigen3(spread_of(i => g.normals[i], g.w, g.sum, mean))
  let centre = mean_of(i => g.p[i], g.w, g.sum)
  let (_, pv) = eigen3(spread_of(i => g.p[i], g.w, g.sum, centre))
  [gv[0], gv[1], gv[2], pv[2], pv[1], perp(normalize(mean))].map(v => {
    normalize(v)
  })
}

///|
fn axis_cost(fit : Fit?) -> Double {
  match fit {
    None => @double.infinity
    Some(f) =>
      if @values.is_finite(f.axis_cost) {
        f.axis_cost
      } else if @values.is_finite(f.score) {
        f.score
      } else {
        f.residual
      }
  }
}

///|
/// Turns a cylinder's or cone's axis step by step to where it fits best, with steps halved when
/// none helps. A cone is only fitted at an axis whose spread is better than the best one's.
fn refine_axis(g : Gather, axis0 : Vec3, kind : Kind) -> Fit? {
  let fit_at = (axis, spread) => {
    if kind == Cone {
      fit_cone(g, axis, spread)
    } else {
      fit_cylinder(g, axis)
    }
  }
  let mut axis = normalize(axis0)
  let mut best = fit_at(axis, None)
  let mut step = 0.2
  let mut count = 0
  while count < 80 && step > 1.0e-7 {
    count += 1
    let (t1, t2) = tangent_frame(axis)
    let mut improved = false
    for turn in turns {
      let (du, dv) = turn
      let to = normalize(axis + (t1.scale(du) + t2.scale(dv)).scale(step))
      let mut spread = None
      if kind == Cone {
        let cost = axis_spread(g, to)
        if @values.is_finite(cost) {
          if !(cost < axis_cost(best)) {
            continue
          }
          spread = Some(cost)
        }
      }
      if fit_at(to, spread) is Some(fit) &&
        @values.is_finite(fit.residual) &&
        axis_cost(Some(fit)) < axis_cost(best) {
        best = Some(fit)
        axis = to
        improved = true
      }
    }
    if !improved {
      step *= 0.5
    }
  }
  best
}

///|
let turns : FixedArray[(Double, Double)] = [
  (1.0, 0.0),
  (-1.0, 0.0),
  (0.0, 1.0),
  (0.0, -1.0),
  (1.0, 1.0),
  (1.0, -1.0),
  (-1.0, 1.0),
  (-1.0, -1.0),
]

///|
fn Gather::extent(self : Gather) -> Double {
  let mean = mean_of(i => self.p[i], self.w, self.sum)
  let mut e = 0.0
  for q in self.p {
    e = most(e, norm(q - mean))
  }
  if e > 0.0 {
    e
  } else {
    1.0
  }
}

///|
/// The surface of a kind nearest the facets; none where they can't be fitted as one.
fn Mesh::fit_as(self : Mesh, kind : Kind, tris : Array[Int32]) -> Fit? {
  let key = (kind, tris)
  match self.fits.get(key) {
    Some(fit) => fit
    None => {
      let fit = fit_kind(kind, tris, self)
      self.fits[(kind, tris.copy())] = fit
      fit
    }
  }
}

///|
fn fit_kind(kind : Kind, tris : Array[Int32], mesh : Mesh) -> Fit? {
  let g = gather(tris, mesh)
  if g.n < (if kind == Plane { 1 } else { 3 }) || !(g.sum > 0.0) {
    return None
  }
  let or_else = (fit : Fit?, other : Fit) => {
    match fit {
      Some(_) => fit
      None => Some(other)
    }
  }
  let fit = match kind {
    Plane => {
      let base = fit_plane(g)
      or_else(refine_best(g, [base, ..plane_starts(g, 8)], dedupe=true), base)
    }
    Sphere =>
      match fit_sphere(g) {
        Some(base) => or_else(refine_best(g, [base], dedupe=false), base)
        None => None
      }
    Torus => fit_torus(g)
    Cylinder | Cone => {
      let mut best : Fit? = None
      let found : Array[Fit] = []
      for seed in axis_seeds(g) {
        guard refine_axis(g, seed, kind) is Some(fit) &&
          @values.is_finite(fit.residual) else {
          continue
        }
        found.push(fit)
        if axis_cost(Some(fit)) < axis_cost(best) {
          best = Some(fit)
        }
      }
      match best {
        Some(best) => {
          found.sort_by((a, b) => {
            compare_numbers(axis_cost(Some(a)), axis_cost(Some(b)))
          })
          or_else(refine_best(g, [best, ..found], dedupe=true), best)
        }
        None => None
      }
    }
  }
  let ext = g.extent()
  fit.map(fit => { ..fit, rel_residual: fit.residual / ext, })
}

///|
/// The simplest surface that explains the facets: plane, cylinder, cone, sphere, torus in this
/// order, the first within a hundredth of their extent whose residual is at most four times the
/// best one's; none where nothing comes within a twentieth.
fn Mesh::classify(self : Mesh, tris : Array[Int32]) -> Fit? {
  match self.classes.get(tris) {
    Some(fit) => fit
    None => {
      let fit = classify_facets(tris, self)
      self.classes[tris.copy()] = fit
      fit
    }
  }
}

///|
const GOOD_REL : Double = 0.01

///|
const MOST_REL : Double = 0.05

///|
fn classify_facets(tris : Array[Int32], mesh : Mesh) -> Fit? {
  let g = gather(tris, mesh)
  if g.n < 3 || !(g.sum > 0.0) {
    return None
  }
  let ext = g.extent()
  let (values, vectors) = eigen3(
    spread_of(i => g.normals[i], g.w, g.sum, g.mean_normal()),
  )
  let axes = [vectors[0]]
  if values[1] > 0.0 && values[0] / values[1] > 0.1 {
    axes.push(vectors[1])
  }
  let found : Array[Fit] = []
  let add = (fit : Fit?) => {
    if fit is Some(fit) && @values.is_finite(fit.residual) {
      found.push({ ..fit, rel_residual: fit.residual / ext, })
    }
  }
  add(mesh.fit_as(Plane, tris))
  add(refine_best(g, axes.filter_map(a => fit_cylinder(g, a)), dedupe=true))
  add(refine_best(g, axes.filter_map(a => fit_cone(g, a, None)), dedupe=true))
  add(mesh.fit_as(Sphere, tris))
  // The torus takes longest and comes last: it is only needed where none of the others is
  // exact.
  let floor = 6.0e-8 * largest_coordinate(g.pos.p)
  if !found.any(f => f.residual <= floor && f.residual / ext <= GOOD_REL) {
    add(mesh.fit_as(Torus, tris))
  }
  let mut least_residual = @double.infinity
  for f in found {
    least_residual = least(least_residual, f.residual)
  }
  least_residual = most(least_residual, floor)
  let good = found.filter(f => {
    f.rel_residual <= GOOD_REL && f.residual <= 4.0 * least_residual
  })
  // They are in the order of their kinds; else the nearest one.
  let best = match good.get(0) {
    Some(f) => f
    None => {
      guard found.get(0) is Some(first) else { return None }
      let mut best = first
      for f in found {
        if f.rel_residual < best.rel_residual {
          best = f
        }
      }
      best
    }
  }
  if best.rel_residual <= MOST_REL {
    Some(best)
  } else {
    None
  }
}
