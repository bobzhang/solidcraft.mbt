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
    (Cap(w), s) | (s, Cap(w)) => w.sections(s, region, known, eps)
    (Spun(w), s) | (s, Spun(w)) => w.sections(s, region, known, eps)
    (Plane(..), Sphere(_, ..)) => plane_sphere(a, b, eps)
    (Sphere(_, ..), Plane(..)) => plane_sphere(b, a, eps)
    (Plane(..), Wall(w)) => plane_wall(a, w, region, eps)
    (Wall(w), Plane(..)) => plane_wall(b, w, region, eps)
    (Wall(w), s) | (s, Wall(w)) => wall_other(w, s, region, known, eps)
    (Cylinder(_, ..), Cylinder(_, ..)) => cylinders(a, b, region, known, eps)
    (Sphere(p, r~), Sphere(q, r=s)) => {
      let v = q.o - p.o
      let d = v.len()
      // (2 d h)^2, each factor formed directly. A touch when the circle is no wider than the
      // tolerance, as in the original's `intersect_with_sphere`, or one dips no deeper into
      // the other than its bodies stay apart with
      let h2 = (d + r + s) * (r + s - d) * (d - r + s) * (d + r - s)
      if d <= eps ||
        d >= r + s ||
        d <= (r - s).abs() ||
        dmin(r + s - d, d - (r - s).abs()) <= touch_depth(a, b) ||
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
          if ball_in_ring(a, b) is Some(c) {
            [c]
          } else if elbows(a, b, eps) is Some(found) {
            found
          } else if a is Torus(_, ..) || b is Torus(_, ..) {
            searched(a, b, region, known, eps)
          } else {
            traced(a, b, region, known, eps).filter(s => !only_touches(a, b, s))
          }
      }
  }
}

///|
fn plane_sphere(p : Srf, s : Srf, eps : Double) -> Array[Section] {
  guard p is Plane(x~, y~, n~, ..) && s is Sphere(a, r~) else { return [] }
  let d = p.dist(a.o)
  // (a touch when the circle is no wider than the tolerance, as in the original's
  // `intersect_with_plane`, or the ball dips no deeper than its body stays apart with)
  let h2 = (r - d.abs()) * (r + d.abs())
  if r - d.abs() <= touch_depth(p, s) || h2 <= eps * eps {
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
) -> Array[Section] raise BooleanError {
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
  // aslant by so little that somewhere along it the side is within the tolerance of only
  // touching: the original has a strip there that narrows to nothing, and not a touch
  if c.abs() * size < 1.0e-3 {
    let at = along(a.o, (region.center() - a.o).dot(a.z), a.z)
    if (p.dist(at).abs() - r).abs() <= eps + 0.5 * c.abs() * size {
      raise NotCovered("a cylinder that touches a plane a hair aslant")
    }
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
  if (r - s).abs() + gap <= 2.0e-6 {
    // (as near to both as a traced curve)
    let o = (pa + pb).scale(0.5)
    let r = 0.5 * (r + s)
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
/// Where the middle lines of two pipes of one radius (cylinders or tori) touch each other,
/// and their direction there: the pipes touch along the circle about it. `None` when they
/// don't.
fn joint(a : Srf, b : Srf) -> (@values.Vec3, @values.Vec3)? {
  // a torus' middle line at a point: how far off that is, and its direction
  let at = (s : Srf, p : @values.Vec3) => {
    match s {
      Torus(a, big~, ..) => {
        let v = p - a.o
        let h = v.dot(a.z)
        match unit(along(v, -h, a.z)) {
          Some(e) => Some((along(a.o, big, e).dist(p), a.z.cross(e)))
          None => None
        }
      }
      Cylinder(a, ..) => {
        let v = p - a.o
        Some((along(v, -v.dot(a.z), a.z).len(), a.z))
      }
      _ => None
    }
  }
  let near = 1.0e-7
  let points = match (a, b) {
    (Torus(p, big~, r~), Cylinder(q, r=s))
    | (Cylinder(q, r=s), Torus(p, big~, r~)) => {
      if (r - s).abs() > near {
        return None
      }
      let c = along(q.o, (p.o - q.o).dot(q.z), q.z)
      if (c.dist(p.o) - big).abs() > near {
        return None
      }
      [c]
    }
    (Torus(p, big~, r~), Torus(q, big=big2, r=s)) => {
      if (r - s).abs() > near {
        return None
      }
      let w = p.z.cross(q.z)
      let v = q.o - p.o
      if w.len() < 1.0e-9 {
        match unit(v) {
          Some(u) => [along(p.o, big, u), along(p.o, -big, u)]
          None => return None
        }
      } else {
        // the points of the first's middle circle in the second's plane
        let u = unit_or_z(w)
        let e = u.cross(p.z)
        let x = v.dot(q.z) / e.dot(q.z)
        let h2 = (big - x) * (big + x)
        if !(h2 > -near) {
          return None
        }
        let h = dmax(h2, 0.0).sqrt()
        ignore(big2)
        [h, -h].map(h => along(along(p.o, x, e), h, u))
      }
    }
    _ => return None
  }
  for c in points {
    if at(a, c) is Some((d, t)) &&
      at(b, c) is Some((e, s)) &&
      d <= near &&
      e <= near &&
      t.cross(s).len() <= 1.0e-8 {
      return Some((c, t))
    }
  }
  None
}

///|
/// The circle along which a ball touches the tube of a ring it is as thick as and sits in the
/// middle of. No point of the ball is farther from the ring's middle line than from the
/// ball's centre, so it is in the tube, and on it where that centre is the nearest.
fn ball_in_ring(a : Srf, b : Srf) -> Section? {
  guard (a, b)
    is ((Torus(p, big~, r~), Sphere(q, r=s))
    | (Sphere(q, r=s), Torus(p, big~, r~))) else {
    return None
  }
  let v = q.o - p.o
  let h = v.dot(p.z)
  let flat = along(v, -h, p.z)
  guard (r - s).abs() <= 1.0e-7 && unit(flat) is Some(e) else { return None }
  if @det.hypot(flat.len() - big, h) > 1.0e-7 {
    return None
  }
  Some(whole(Conic({ o: q.o, x: e, y: p.z, a: r, b: r, }), true))
}

///|
/// Two pipes of one radius `r` whose middle lines touch at `c`, running along `t` there. `one`
/// and `two` are how those bend: towards the middle of the bend, one over its radius.
priv struct Bends {
  c : @values.Vec3
  t : @values.Vec3
  r : Double
  one : @values.Vec3
  two : @values.Vec3
  /// Half the length of the difference of the two, and the unit vector square to it and `t`.
  /// The pipes cross each other where they touch at `r` along it, to both sides.
  half : Double
  e : @values.Vec3
}

///|
fn bends(a : Srf, b : Srf) -> Bends? {
  guard a is (Torus(_, r~, ..) | Cylinder(_, r~)) && joint(a, b) is Some((c, t)) else {
    return None
  }
  let bend = (s : Srf) => {
    match s {
      Torus(a, big~, ..) => (a.o - c).scale(1.0 / (big * big))
      _ => @values.vec3_zero
    }
  }
  let (one, two) = (bend(a), bend(b))
  let half = 0.5 * (two - one).len()
  if half * r < 1.0e-6 {
    return None
  }
  Some({ c, t, r, one, two, half, e: unit_or_z(t.cross(two - one)), })
}

///|
/// Where two such pipes meet: along the circle about the joint, where they touch, and in one
/// closed curve that crosses it twice. A point `h` along `t` from the joint and `v` square to
/// it is on a pipe of bend `k` when `|v - q k| = r`, where `q = (h^2 + v^2 - r^2) / 2`; so for
/// each `q`, `v` is where two circles of radius `r` meet, and `h` follows.
fn elbows(a : Srf, b : Srf, eps : Double) -> Array[Section]? {
  guard bends(a, b) is Some({ c, t, r, one, two, half, e, }) else {
    return None
  }
  let most = r / half
  let mid = (one + two).scale(0.5)
  let (k, m) = (one.dot(two), mid.dot(e))
  // (else they may meet again elsewhere)
  if 2.0 - most * k.abs() - 2.0 * r * m.abs() < 0.2 {
    return None
  }
  let at = (th : Double) => {
    let (s, x) = @det.sin_cos(th)
    let f = (1.0 + s * s).sqrt()
    // `q`, how far `v` is along `e` from the middle of the circles', and `h` over the sine
    let (q, w) = (most * s * s, r * x * f)
    let (dq, dw) = (2.0 * most * s * x, r * s * (x * x / f - f))
    let g = (most * (2.0 - q * k - 2.0 * w * m)).sqrt()
    let dg = 0.5 * most * (-dq * k - 2.0 * dw * m) / g
    (
      along(along(along(c, s * g, t), q, mid), w, e),
      along(along(t.scale(x * g + s * dg), dq, mid), dw, e),
    )
  }
  let mut steps = 32
  while steps <= 4096 {
    let run : Run = { p: [], d: [], t: [], }
    let h = TAU / steps.to_double()
    let mut far = 0.0
    for i in 0..<=steps {
      // (its start again at the end)
      let (p, d) = at(if i == steps { 0.0 } else { i.to_double() * h })
      if run.p.last() is Some(last) {
        // Simpson's rule for the length
        let th = (i.to_double() - 1.0) * h
        let (_, d0) = at(th)
        let (m, dm) = at(th + 0.5 * h)
        let l = h / 6.0 * (d0.len() + 4.0 * dm.len() + d.len())
        let bez = hermite(last, unit_or_z(d0), p, unit_or_z(d), l)
        let mid = (bez[0] + bez[3] + (bez[1] + bez[2]).scale(3.0)).scale(0.125)
        // (from the curve, not along it)
        let v = mid - m
        let e = unit_or_z(dm)
        far = dmax(far, along(v, -v.dot(e), e).len())
        run.t.push(run.t[run.t.length() - 1] + l)
      } else {
        run.t.push(0.0)
      }
      run.p.push(p)
      run.d.push(unit_or_z(d))
    }
    if far <= 0.2 * FIT * eps {
      let crv = run.spline()
      return Some([
        {
          crv,
          t0: 0.0,
          t1: run.t[steps],
          closed: true,
          tangent: false,
          traced: true,
        },
        whole(Conic({ o: c, x: e, y: t.cross(e), a: r, b: r, }), true),
      ])
    }
    steps *= 2
  }
  None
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
    Spun(w) => Some(w.skin.patches.map(p => p.at))
    Cap(w) => Some(w.skin.patches.map(p => p.at))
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
    Spun(w) => w.round
    Cap(w) => w.round
    Wall(_) => {
      let mut round = inf
      for at in patches.unwrap_or([]) {
        let p : NetPatch = {
          u0: 0.0,
          u1: 1.0,
          v0: 0.0,
          v1: 1.0,
          at,
          whole: None,
        }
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
/// How far a surface reaches along the unit direction `d`, when that has an end.
fn Srf::extent(self : Srf, d : @values.Vec3) -> (Double, Double)? {
  match self {
    Sphere(a, r~) => Some((a.o.dot(d) - r, a.o.dot(d) + r))
    Torus(a, big~, r~) => {
      let l = big * a.z.cross(d).len() + r
      Some((a.o.dot(d) - l, a.o.dot(d) + l))
    }
    Cylinder(a, r~) if a.z.dot(d).abs() < 1.0e-15 =>
      Some((a.o.dot(d) - r, a.o.dot(d) + r))
    _ => None
  }
}

///|
/// Whether a plane across a ring's axis parts the two: then they cross nowhere, and touch in
/// points of it at the most, where the ring's top circle meets a circle or a line.
fn parted(a : Srf, b : Srf) -> Bool {
  if joint(a, b) is Some(_) {
    return false
  }
  for s in [a, b] {
    guard s is Torus(f, ..) else { continue }
    if a.extent(f.z) is Some((a0, a1)) && b.extent(f.z) is Some((b0, b1)) {
      let least = 1.0e-13 * (1.0 + dmax(a1.abs(), b1.abs()))
      if a1 <= b0 + least || b1 <= a0 + least {
        return true
      }
    }
  }
  false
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
  tips~ : Array[Node] = [],
  still~ : Array[(@values.Vec3, Double)] = [],
) -> Array[Section] raise BooleanError {
  if parted(a, b) {
    return []
  }
  let (tips, still) = (tips.copy(), still.copy())
  tips_on(a, b, region, eps, tips, still)
  let (pa, pb) = (a.patches(region), b.patches(region))
  let (ra, rb) = (a.roundness(pa), b.roundness(pb))
  let round = dmin(ra, rb)
  // (a spike's end is thinner than all else)
  let small = clamp(0.1 * round, if round < 1.0e-2 { eps } else { 1.0e-3 }, 1.0)
  // (the thinner of two tori gives the patches)
  let ringed = (s : Srf) => s is Torus(_, ..)
  let bent = (s : Srf) => s is (Wall(_) | Net(_) | Spun(_) | Cap(_))
  let found = match (pa, pb) {
    (Some(p), Some(q)) if bent(a) && bent(b) =>
      paired(a, p, b, q, region, small, eps, still~)
    // (one without an equation has to give the patches)
    (_, Some(q)) if bent(b) ||
      (ringed(b) && !bent(a) && !(ringed(a) && ra <= rb)) =>
      search(b, q, a, region, small, eps, still~)
    (Some(p), _) => search(a, p, b, region, small, eps, still~)
    _ => raise NotCovered("the \{a.name()} meets the \{b.name()}")
  }
  // the lines between a net's patches along which they touch. (An open net's outer ones are
  // edges, and met as such.)
  let touches = []
  match (a, b) {
    (Net(w), _) | (_, Net(w)) =>
      for r in found.rims {
        let (turn, lo, hi) = if r.second {
          (w.turn.y, w.lo.y, w.hi.y)
        } else {
          (w.turn.x, w.lo.x, w.hi.x)
        }
        guard w.line(!r.second, r.at) is Some(c) else { continue }
        let (t0, t1) = c.domain()
        let round = if r.second { w.turn.x } else { w.turn.y }
        touches.push(
          (
            {
              crv: Spline(c),
              t0: r.lo,
              t1: r.hi,
              closed: round > 4.0 && r.hi - r.lo >= (1.0 - 1.0e-9) * (t1 - t0),
              tangent: true,
              traced: false,
            },
            turn > 4.0 ||
            (r.at > lo + 1.0e-9 * (hi - lo) && r.at < hi - 1.0e-9 * (hi - lo)),
          ),
        )
      }
    (Cap(w), _) | (_, Cap(w)) =>
      // (a cap's are on its outline, an edge)
      if !found.rims.is_empty() && w.outline(1.0, w.a.o) is Some(c) {
        for r in found.rims {
          touches.push(
            (
              {
                crv: Spline(c),
                t0: r.lo,
                t1: r.hi,
                closed: false,
                tangent: true,
                traced: false,
              },
              false,
            ),
          )
        }
      }
    _ => ()
  }
  // (from a point where they only touch leads no crossing)
  let known = known.filter(p => {
    a.grad(p).cross(b.grad(p)).len() > 5.0e-2 ||
    !touches.iter().any(s => s.0.crv.nearest(p, s.0.t0, s.0.t1).1 < 5.0e-2)
  })
  let seeds = known.filter(p => region.holds(p, eps))
  let n = seeds.length()
  // (a cone's equation holds past its tip as well, where the cone is not)
  still.append(found.forks)
  let past = (s : Srf, p : @values.Vec3) => {
    s is Cone(f, r0~, k~, ..) && r0 + k * f.in_frame(p).2 < -eps
  }
  for p in found.seeds {
    if !past(a, p) && !past(b, p) {
      seeds.push(p)
    }
  }
  // a point found all but where the surfaces touch (a corner of a face, often) can't be
  // traced from: where the crossing crosses itself there, it leaves by that node's ways
  let nodes = tips +
    found.nodes.filter(n => {
      !past(a, n.p) &&
      !past(b, n.p) &&
      !tips.iter().any(t => t.p.dist(n.p) < 1.0e-3)
    })
  for p in seeds {
    if a.grad(p).cross(b.grad(p)).len() < 1.0e-3 &&
      !nodes.iter().any(n => n.p.dist(p) < 1.0e-3) &&
      contact_from(a, b, p, 1.0e-2) is Some(c) &&
      c.off.abs() <= eps &&
      c.p.dist(p) < 1.0e-3 &&
      c.crosses() {
      nodes.push(c.node())
    }
  }
  let traced = trace_all(
    a,
    b,
    region.common(region, found.past + eps),
    region,
    seeds[:n].to_owned(),
    seeds,
    nodes,
    eps,
    still~,
  )
  traced.filter(s => !only_touches(a, b, s)) +
  touches.filter(s => s.1).map(s => s.0)
}

///|
/// Whether both have equations and one of them bulges against the other, so that they meet in
/// small rings where they all but touch.
fn bulging(a : Srf, b : Srf) -> Bool {
  let plain = (s : Srf) => {
    s
    is (Plane(..)
    | Cylinder(_, ..)
    | Cone(_, ..)
    | Sphere(_, ..)
    | Torus(_, ..))
  }
  let bulges = (s : Srf) => s is (Cone(_, ..) | Sphere(_, ..) | Torus(_, ..))
  plain(a) && plain(b) && (bulges(a) || bulges(b))
}

///|
/// Whether a small ring where a ball, a ring or a cone dips into the other surface is so
/// shallow that they only touch there.
fn only_touches(a : Srf, b : Srf, s : Section) -> Bool {
  guard s.closed && !s.tangent && bulging(a, b) else { return false }
  let mut sum = @values.vec3(0.0, 0.0, 0.0)
  let at = []
  for k in 0..<16 {
    let p = s.crv.at(s.t0 + (s.t1 - s.t0) * k.to_double() / 16.0)
    at.push(p)
    sum = sum + p
  }
  let mid = sum.scale(1.0 / 16.0)
  // (how deep: from one surface's nearest point to the other surface)
  let foot = along(mid, -a.dist(mid), unit_or_z(a.grad(mid)))
  at.iter().all(p => p.dist(mid) < 0.1) &&
  b.dist(foot).abs() <= touch_depth(a, b)
}

///|
/// Whether two surfaces only touch beside `p`, in one point (as deep as `touch_depth` at most)
/// from which they part every way: no crossing starts there.
fn touch_beside(a : Srf, b : Srf, p : @values.Vec3) -> Bool {
  bulging(a, b) &&
  unit_or_z(a.grad(p)).cross(unit_or_z(b.grad(p))).len() < 0.02 &&
  contact_from(a, b, p, 2.0e-2) is Some(c) &&
  c.p.dist(p) < 2.0e-2 &&
  c.off.abs() <= touch_depth(a, b) &&
  c.kind() == -1
}

///|
/// Whether two surfaces come nearest beside `p` in one point, from which they part every way.
fn bulges_beside(a : Srf, b : Srf, p : @values.Vec3) -> Bool {
  bulging(a, b) &&
  unit_or_z(a.grad(p)).cross(unit_or_z(b.grad(p))).len() < 0.02 &&
  contact_from(a, b, p, 2.0e-2) is Some(c) &&
  c.p.dist(p) < 2.0e-2 &&
  c.kind() == -1
}
