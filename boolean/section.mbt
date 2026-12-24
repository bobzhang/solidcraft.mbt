// Not a port (see error.mbt): where two surfaces meet, in closed form where there is one:
// lines, circles and ellipses. Which axis a circle or an ellipse starts on follows
// solidcore-kernel/src/surface/cone/p3.rs (`intersect_with_plane`, `intersect_with_cone`),
// since a closed section's start becomes a vertex. The rest is traced (trace.mbt).

///|
/// One branch of the intersection of two surfaces.
priv struct Section {
  crv : Crv
  t0 : Double
  t1 : Double
  closed : Bool
  /// The surfaces touch along it instead of crossing.
  tangent : Bool
  /// Whether it is a fit through traced points, not exact.
  traced : Bool
}

///|
/// Angles whose sine times the region's size is under this are zero.
const SQUARE : Double = 1.0e-9

///|
fn whole(crv : Crv, tangent : Bool) -> Section {
  { crv, t0: 0.0, t1: TAU, closed: true, tangent, traced: false, }
}

///|
/// The straight section through `p` along the unit `d`, over the region.
fn straight(
  p : @values.Vec3,
  d : @values.Vec3,
  region : Box,
  tangent : Bool,
) -> Section {
  let c = region.center()
  let half = 0.5 * region.diagonal() + 1.0
  let at = along(p, (c - p).dot(d), d)
  {
    crv: Line(at, d),
    t0: -half,
    t1: half,
    closed: false,
    tangent,
    traced: false,
  }
}

///|
/// The curves in which two surfaces that aren't one meet, over `region`; `known` are points
/// where they are known to.
fn sections(
  a : Srf,
  b : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  match (a, b) {
    (Plane(n=na, ..), Plane(n=nb, ..)) => {
      let d = na.cross(nb)
      let l = d.len()
      if l * region.diagonal() < SQUARE {
        return []
      }
      // the point of both planes nearest the region's middle
      let c = region.center()
      let (fa, fb) = (a.dist(c), b.dist(c))
      let k = na.dot(nb)
      let s = 1.0 / (l * l)
      let p = along(along(c, -(fa - k * fb) * s, na), -(fb - k * fa) * s, nb)
      [straight(p, d.scale(1.0 / l), region, false)]
    }
    (Plane(..), Cylinder(_, ..)) => plane_cylinder(a, b, region, eps)
    (Cylinder(_, ..), Plane(..)) => plane_cylinder(b, a, region, eps)
    (Plane(..), Cone(_, ..)) => plane_cone(a, b, region, known, eps)
    (Cone(_, ..), Plane(..)) => plane_cone(b, a, region, known, eps)
    (Plane(..), Sphere(_, ..)) => plane_sphere(a, b, eps)
    (Sphere(_, ..), Plane(..)) => plane_sphere(b, a, eps)
    (Plane(..), Wall(w)) => plane_wall(a, w, region, eps)
    (Wall(w), Plane(..)) => plane_wall(b, w, region, eps)
    (Wall(w), s) | (s, Wall(w)) => wall_other(w, s, region, known, eps)
    (Cylinder(_, ..), Cylinder(_, ..)) => cylinders(a, b, region, known, eps)
    (Sphere(p, r~), Sphere(q, r=s)) => {
      let v = q.o - p.o
      let d = v.len()
      // a touch only when the circle is no wider than the tolerance, as in the original's
      // `intersect_with_sphere`: (2 d h)^2, each factor formed directly
      let h2 = (d + r + s) * (r + s - d) * (d - r + s) * (d + r - s)
      if d <= eps ||
        d >= r + s ||
        d <= (r - s).abs() ||
        h2 <= 4.0 * eps * eps * d * d {
        return []
      }
      let x = (d * d + r * r - s * s) / (2.0 * d)
      let h = h2.sqrt() / (2.0 * d)
      let z = v.scale(1.0 / d)
      let ex = unit_or_z(z.any_perp())
      let o = along(p.o, x, z)
      [whole(Conic({ o, x: ex, y: z.cross(ex), a: h, b: h, }), false)]
    }
    (Plane(..), Net(w)) | (Net(w), Plane(..)) => {
      let p = if a is Plane(..) { a } else { b }
      match w.plane_lines(p, eps) {
        Some(found) => found
        None => searched(a, b, region, known, eps)
      }
    }
    (Net(_), _) | (_, Net(_)) => searched(a, b, region, known, eps)
    (Plane(..), Torus(_, ..)) => plane_torus(a, b, region, known, eps)
    (Torus(_, ..), Plane(..)) => plane_torus(b, a, region, known, eps)
    _ =>
      match coaxial(a, b, region, eps) {
        Some(found) => found
        None =>
          if a is Torus(_, ..) || b is Torus(_, ..) {
            searched(a, b, region, known, eps)
          } else {
            traced(a, b, region, known, eps)
          }
      }
  }
}

///|
fn plane_sphere(p : Srf, s : Srf, eps : Double) -> Array[Section] {
  guard p is Plane(x~, y~, n~, ..) && s is Sphere(a, r~) else { return [] }
  let d = p.dist(a.o)
  // (a touch when the circle is no wider than the tolerance, as in the original's
  // `intersect_with_plane`)
  let h2 = (r - d.abs()) * (r + d.abs())
  if d.abs() >= r || h2 <= eps * eps {
    return []
  }
  let h = h2.sqrt()
  [whole(Conic({ o: along(a.o, -d, n), x, y, a: h, b: h, }), false)]
}

///|
fn plane_cylinder(
  p : Srf,
  s : Srf,
  region : Box,
  eps : Double,
) -> Array[Section] {
  guard p is Plane(n~, ..) && s is Cylinder(a, r~) else { return [] }
  let c = n.dot(a.z)
  let size = region.diagonal() + r
  if c.abs() * size < SQUARE {
    let at = along(a.o, (region.center() - a.o).dot(a.z), a.z)
    let d = p.dist(at)
    if d.abs() > r + eps {
      return []
    }
    if d.abs() >= r - eps {
      // one line, midway
      let side = if d > 0.0 { -1.0 } else { 1.0 }
      let foot = along(at, side * 0.5 * (r + d.abs()), n)
      return [straight(foot, a.z, region, true)]
    }
    let v = unit_or_z(a.z.cross(n))
    let h = (r * r - d * d).sqrt()
    let foot = along(at, -d, n)
    return [
      straight(along(foot, h, v), a.z, region, false),
      straight(along(foot, -h, v), a.z, region, false),
    ]
  }
  let o = along(a.o, -p.dist(a.o) / c, a.z)
  if a.z.cross(n).len() * size < SQUARE {
    return [whole(Conic({ o, x: a.x, y: a.y, a: r, b: r, }), false)]
  }
  let n = if c < 0.0 { -n } else { n }
  let c = c.abs()
  // the long axis: where the plane is steepest along the axis
  let v = unit_or_z(a.z.cross(a.z.cross(n)))
  let steep = along(v, -v.dot(n) / c, a.z)
  let x = unit_or_z(steep)
  [
    whole(
      Conic({ o, x, y: unit_or_z(n.cross(x)), a: r * steep.len(), b: r, }),
      false,
    ),
  ]
}

///|
fn plane_cone(
  p : Srf,
  s : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  guard p is Plane(n~, ..) && s is Cone(a, r0~, k~, c=cb) else { return [] }
  let c = n.dot(a.z)
  let size = region.diagonal() + r0
  let sb = (k * cb).abs()
  if a.z.cross(n).len() * size < SQUARE {
    let z = -p.dist(a.o) / c
    let rho = r0 + k * z
    if rho * cb <= eps {
      return []
    }
    return [
      whole(
        Conic({ o: along(a.o, z, a.z), x: a.x, y: a.y, a: rho, b: rho, }),
        false,
      ),
    ]
  }
  let apex = along(a.o, -r0 / k, a.z)
  let h = p.dist(apex)
  // the unit direction from the apex into the cone
  let into = if k > 0.0 { a.z } else { -a.z }
  let across = unit_or_z(along(n, -c, a.z))
  let sine = (1.0 - c * c).sqrt()
  // the angle test: the generator nearest the plane has slope sin(α)·cos(β) - cos(α)·sin(β)
  let lean = sine * sb - c.abs() * cb
  if h.abs() <= eps {
    if lean * size <= -eps {
      return []
    }
    // the generators in the plane: into·cos β + spoke·sin β square to n
    let cs = -(n.dot(into) * cb) / (sine * sb)
    if cs.abs() >= 1.0 || lean * size <= eps {
      let side = if cs > 0.0 { 1.0 } else { -1.0 }
      let g = along(into.scale(cb), side * sb, across)
      return [ray(apex, g, region, true)]
    }
    let sn = (1.0 - cs * cs).sqrt()
    let third = a.z.cross(across)
    return [1.0, -1.0].map(side => {
      let spoke = along(across.scale(cs), side * sn, third)
      ray(apex, along(into.scale(cb), sb, spoke), region, false)
    })
  }
  if lean * size < -1.0e-6 {
    // an ellipse, between the generators nearest and farthest from the plane
    let ends = [1.0, -1.0].map(side => {
      let g = along(into.scale(cb), side * sb, across)
      (g, -h / n.dot(g))
    })
    if ends[0].1 <= 0.0 || ends[1].1 <= 0.0 {
      // it cuts the other nappe
      return []
    }
    let e0 = along(apex, ends[0].1, ends[0].0)
    let e1 = along(apex, ends[1].1, ends[1].0)
    let n = if c < 0.0 { -n } else { n }
    // (as the original: from the end on -v to the one on +v, v = z x (z x n))
    let v = a.z.cross(a.z.cross(n))
    let (e0, e1) = if (e1 - e0).dot(v) < 0.0 { (e1, e0) } else { (e0, e1) }
    let o = (e0 + e1).scale(0.5)
    let major = 0.5 * e0.dist(e1)
    let w = o - a.o
    let z = w.dot(a.z)
    let rho = r0 + k * z
    let off = along(w, -z, a.z).len()
    let minor = ((rho - off) * (rho + off)).sqrt()
    let x = unit_or_z(e1 - e0)
    return [
      whole(
        Conic({ o, x, y: unit_or_z(n.cross(x)), a: major, b: minor, }),
        false,
      ),
    ]
  }
  traced(p, s, region, known, eps)
}

///|
/// The half line from `p` along the unit `d`, over the region.
fn ray(
  p : @values.Vec3,
  d : @values.Vec3,
  region : Box,
  tangent : Bool,
) -> Section {
  let reach = region.center().dist(p) + region.diagonal() + 1.0
  {
    crv: Line(p, d),
    t0: 0.0,
    t1: reach,
    closed: false,
    tangent,
    traced: false,
  }
}

///|
fn cylinders(
  a : Srf,
  b : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  guard a is Cylinder(p, r~) && b is Cylinder(q, r=s) else { return [] }
  let w = p.z.cross(q.z)
  let size = region.diagonal() + r + s
  if w.len() * size < 1.0e-7 {
    let at = along(p.o, (region.center() - p.o).dot(p.z), p.z)
    let v = at - q.o
    let v = -along(v, -v.dot(q.z), q.z)
    let d = v.len()
    if d > r + s + eps || d < (r - s).abs() - eps || d <= eps {
      return []
    }
    let u = v.scale(1.0 / d)
    if d >= r + s - eps {
      return [straight(along(at, 0.5 * (r + d - s), u), p.z, region, true)]
    }
    if d <= (r - s).abs() + eps {
      let foot = if r > s { 0.5 * (r + d + s) } else { -0.5 * (r + s - d) }
      return [straight(along(at, foot, u), p.z, region, true)]
    }
    let x = (d * d + r * r - s * s) / (2.0 * d)
    let h = ((r - x) * (r + x)).sqrt()
    let e = p.z.cross(u)
    let foot = along(at, x, u)
    return [
      straight(along(foot, h, e), p.z, region, false),
      straight(along(foot, -h, e), p.z, region, false),
    ]
  }
  // the common perpendicular
  let ww = w.dot(w)
  let v = q.o - p.o
  let pa = along(p.o, v.cross(q.z).dot(w) / ww, p.z)
  let pb = along(q.o, v.cross(p.z).dot(w) / ww, q.z)
  let gap = pa.dist(pb)
  if gap >= r + s - eps {
    return []
  }
  if (r - s).abs() <= 1.0e-8 && gap <= 1.0e-8 {
    let o = (pa + pb).scale(0.5)
    let x = unit_or_z(w)
    let out = []
    // the axes' bisectors: each square to one ellipse's plane
    let z = if p.z.dot(q.z) >= 0.0 { q.z } else { -q.z }
    for y in [p.z + z, p.z - z] {
      let y = unit_or_z(y)
      let long = r / (1.0 - y.dot(p.z) * y.dot(p.z)).sqrt()
      for y in [y, -y] {
        out.push({
          crv: Conic({ o, x, y, a: r, b: long, }),
          t0: 0.0,
          t1: PI,
          closed: false,
          tangent: false,
          traced: false,
        })
      }
    }
    return out
  }
  traced(a, b, region, known, eps)
}

///|
/// The circles of two surfaces turning about one axis; `None` when they don't.
fn coaxial(a : Srf, b : Srf, region : Box, eps : Double) -> Array[Section]? {
  // the axis is a cylinder's or a cone's, else a torus'
  let last = (s : Srf) => {
    match s {
      Sphere(_, ..) => 2
      Torus(_, ..) => 1
      _ => 0
    }
  }
  let (a, b) = if last(a) > last(b) { (b, a) } else { (a, b) }
  guard a.axis() is Some(p) && b.axis() is Some(q) else { return None }
  let size = region.diagonal() + p.o.dist(q.o)
  if !(b is Sphere(_, ..)) && p.z.cross(q.z).len() * size > 1.0e-8 {
    return None
  }
  let v = q.o - p.o
  if along(v, -v.dot(p.z), p.z).len() > 1.0e-8 {
    return None
  }
  // each as radius against height on p's axis: r0 + k z, or the sphere
  let lined = (s : Srf) => {
    match s {
      Cylinder(_, r~) => Some((r, 0.0))
      Cone(c, r0~, k~, ..) => {
        let up = if c.z.dot(p.z) > 0.0 { 1.0 } else { -1.0 }
        Some((r0 - k * up * (c.o - p.o).dot(p.z), k * up))
      }
      _ => None
    }
  }
  if b is Torus(_, ..) || a is Torus(_, ..) {
    return Some(rounds(a, b, p, v, lined(a), eps))
  }
  guard lined(a) is Some((r, k)) else { return None }
  let circle = (z : Double, tangent : Bool) => {
    let rho = r + k * z
    whole(
      Conic({ o: along(p.o, z, p.z), x: p.x, y: p.y, a: rho, b: rho, }),
      tangent,
    )
  }
  match lined(b) {
    Some((s, l)) => {
      if (k - l).abs() * size < SQUARE {
        return Some([])
      }
      let z = (s - r) / (k - l)
      if r + k * z <= eps {
        return Some([])
      }
      Some([circle(z, false)])
    }
    None => {
      guard b is Sphere(_, r=s) else { return None }
      // (r + k z)^2 + (z - m)^2 = s^2
      let m = v.dot(p.z)
      let c = 1.0 / (1.0 + k * k).sqrt()
      // the distance of the line from the centre
      let d = (r + k * m).abs() * c
      let foot = m - (r + k * m) * k * c * c
      if d > s + eps {
        return Some([])
      }
      if d >= s - eps {
        return Some(if r + k * foot > eps { [circle(foot, true)] } else { [] })
      }
      let h = ((s - d) * (s + d)).sqrt() * c
      Some(
        [foot - h, foot + h]
        .filter(z => r + k * z > eps)
        .map(z => circle(z, false)),
      )
    }
  }
}

///|
/// The circles in which a torus meets another surface turning about its axis, from where
/// their outlines meet in the half plane of radius and height. `p` is the first's axis, `v`
/// goes from its origin to the second's, `line` is the first's radius against height when it
/// has one.
fn rounds(
  a : Srf,
  b : Srf,
  p : Axis,
  v : @values.Vec3,
  line : (Double, Double)?,
  eps : Double,
) -> Array[Section] {
  // the circle of an outline: its middle's radius and height, and its own radius
  let ring = (s : Srf, z : Double) => {
    match s {
      Torus(_, big~, r~) => (big, z, r)
      Sphere(_, r~) => (0.0, z, r)
      _ => (0.0, z, 0.0)
    }
  }
  let (big, m, r) = ring(b, v.dot(p.z))
  let circle = (rho : Double, z : Double, tangent : Bool) => {
    whole(
      Conic({ o: along(p.o, z, p.z), x: p.x, y: p.y, a: rho, b: rho, }),
      tangent,
    )
  }
  // the unit vector from the ring's middle towards the other outline, how far that is, and
  // how far along it they meet
  let (ex, ez, d, x) = match line {
    Some((r0, k)) => {
      let c = 1.0 / (1.0 + k * k).sqrt()
      let d = (r0 + k * m - big) * c
      (c, -k * c, d, d)
    }
    None => {
      let (big2, m2, r2) = ring(a, 0.0)
      let (dx, dz) = (big2 - big, m2 - m)
      let d = @det.hypot(dx, dz)
      if d <= eps {
        return []
      }
      let x = (d * d + r * r - r2 * r2) / (2.0 * d)
      if d > r + r2 + eps || d < (r - r2).abs() - eps {
        return []
      }
      if d >= r + r2 - eps || d <= (r - r2).abs() + eps {
        // they touch
        let x = if x > 0.0 { r } else { -r }
        return [circle(big + x * dx / d, m + x * dz / d, true)].filter(s => {
          s.crv is Conic(c) && c.a > eps
        })
      }
      (dx / d, dz / d, d, x)
    }
  }
  if line is Some(_) {
    if d.abs() > r + eps {
      return []
    }
    if d.abs() >= r - eps {
      let x = if d > 0.0 { r } else { -r }
      let rho = big + x * ex
      return if rho > eps { [circle(rho, m + x * ez, true)] } else { [] }
    }
  }
  let h = ((r - x) * (r + x)).sqrt()
  [-h, h]
  .map(h => (big + x * ex - h * ez, m + x * ez + h * ex))
  .filter(q => q.0 > eps)
  .map(q => circle(q.0, q.1, false))
}

///|
/// Where a plane cuts a torus: circles when it holds the axis or is square to it.
fn plane_torus(
  p : Srf,
  s : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  guard p is Plane(n~, ..) && s is Torus(a, big~, r~) else { return [] }
  let size = region.diagonal() + big + r
  let d = p.dist(a.o)
  let c = n.dot(a.z)
  if a.z.cross(n).len() * size < SQUARE {
    let z = -d / c
    if z.abs() > r + eps {
      return []
    }
    let circle = (rho : Double, z : Double, tangent : Bool) => {
      whole(
        Conic({ o: along(a.o, z, a.z), x: a.x, y: a.y, a: rho, b: rho, }),
        tangent,
      )
    }
    if z.abs() >= r - eps {
      return [circle(big, if z > 0.0 { r } else { -r }, true)]
    }
    let h = ((r - z) * (r + z)).sqrt()
    return [circle(big - h, z, false), circle(big + h, z, false)]
  }
  if c.abs() * size < SQUARE && d.abs() < SQUARE {
    let e = unit_or_z(n.cross(a.z))
    return [e, -e].map(e => {
      whole(Conic({ o: along(a.o, big, e), x: e, y: a.z, a: r, b: r, }), false)
    })
  }
  searched(p, s, region, known, eps)
}

///|
/// A surface over the region as rational patches; `None` for those that have an equation
/// and no patches made here.
fn Srf::patches(self : Srf, region : Box) -> Array[Coords]? raise BooleanError {
  match self {
    Torus(a, big~, r~) => Some(torus_patches(a, big, r))
    Wall(w) => Some(w.patches(region))
    Net(w) => Some(w.patches.map(p => p.at))
    _ => None
  }
}

///|
/// The least radius a surface bends with.
fn Srf::roundness(self : Srf, patches : Array[Coords]?) -> Double {
  match self {
    Cylinder(_, r~) | Sphere(_, r~) => r
    Torus(_, big~, r~) => dmin(r, big - r)
    Net(w) => w.round
    Wall(_) => {
      let mut round = inf
      for at in patches.unwrap_or([]) {
        let p : NetPatch = { u0: 0.0, u1: 1.0, v0: 0.0, v1: 1.0, at, }
        for s in [0.0, 0.25, 0.5, 0.75, 1.0] {
          round = dmin(round, 1.0 / dmax(p.jet(s, 0.5).bent(), 1.0e-300))
        }
      }
      round
    }
    _ => inf
  }
}

///|
/// The crossing of two surfaces, one of them at least held as patches, traced from the
/// points a search finds.
fn searched(
  a : Srf,
  b : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  let (pa, pb) = (a.patches(region), b.patches(region))
  let (ra, rb) = (a.roundness(pa), b.roundness(pb))
  let small = clamp(0.1 * dmin(ra, rb), 1.0e-3, 1.0)
  // (the thinner of two tori gives the patches)
  let ringed = (s : Srf) => s is Torus(_, ..)
  let bent = (s : Srf) => s is (Wall(_) | Net(_))
  let found = match (pa, pb) {
    (Some(p), Some(q)) if bent(a) && bent(b) =>
      paired(a, p, b, q, region, small, eps)
    // (one without an equation has to give the patches)
    (_, Some(q)) if bent(b) ||
      (ringed(b) && !bent(a) && !(ringed(a) && ra <= rb)) =>
      search(b, q, a, region, small, eps)
    (Some(p), _) => search(a, p, b, region, small, eps)
    _ => raise NotCovered("the \{a.name()} meets the \{b.name()}")
  }
  let seeds = known.filter(p => region.holds(p, eps))
  let n = seeds.length()
  for p in found.seeds {
    seeds.push(p)
  }
  trace_all(
    a,
    b,
    region.common(region, found.past + eps),
    region,
    seeds[:n].to_owned(),
    seeds,
    found.nodes,
    eps,
  )
}
