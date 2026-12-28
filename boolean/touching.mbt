// Not a port (see error.mbt): whether the pieces of a body touch. The app makes a piece that
// only touches a body, in a line or a point, a body of its own; one with a gap between stays
// a piece of it.

///|
/// Whether two of the body's lumps touch anywhere: in a corner, along an edge, or in a line
/// or a point that is on no edge of either. Raises `Ambiguous` where they come so near that
/// it can't be told.
pub fn touching(b : @brep.Brep) -> Bool raise BooleanError {
  if material_regions(b).length() < 2 {
    return false
  }
  let all = lumps(b)
  for i in 0..<all.length() {
    for j in (i + 1)..<all.length() {
      if touch(all[i].brep, all[j].brep) {
        return true
      }
    }
  }
  false
}

///|
fn touch(a : @brep.Brep, b : @brep.Brep) -> Bool raise BooleanError {
  // (as in `boolean`)
  let eps = dmax(a.tolerance, b.tolerance)
  let eps = if eps > 2.0e-5 { eps } else { FINE }
  let work = Work::new(eps, a.faces.length())
  work.read(a, 0)
  work.read(b, 1)
  if !work.boxes[0].meets(work.boxes[1], eps) {
    return false
  }
  work.cut_edges()
  // a corner or an edge of one on the other
  let seen : Map[Int32, Int32] = Map([])
  for e in work.edges {
    for v in [e.v0, e.v1, ..e.cuts.map(c => c.1)] {
      if seen.get(v) is Some(op) && op != e.op {
        return true
      }
      seen[v] = e.op
    }
  }
  let region = work.boxes[0].common(work.boxes[1], eps)
  for f in work.faces {
    if f.inside.iter().any(v => seen.get(v) is Some(op) && op != f.op) {
      return true
    }
  }
  // the insides of two faces
  for f in work.faces {
    if f.op != 0 || !f.box.meets(region, eps) {
      continue
    }
    for j in work.split..<work.faces.length() {
      let g = work.faces[j]
      if !f.box.meets(g.box, eps) || (f.srf is Plane(..) && g.srf is Plane(..)) {
        continue
      }
      if f.srf is Other(_) || g.srf is Other(_) {
        if work.apart(f, g) {
          continue
        }
        raise NotCovered(
          "telling whether a \{f.srf.name()} and a \{g.srf.name()} touch",
        )
      }
      if work.near(f, g, f.box.common(g.box, 2.0 * eps)) {
        return true
      }
    }
  }
  false
}

///|
/// How near two faces may come and it still isn't told whether they touch.
const CLOSE : Double = 1.0e-4

///|
/// Whether two faces that don't cross come within the tolerance of each other in their
/// insides: along a curve that is known, or at a point where the gap between their surfaces
/// is level, found from points about by Newton's steps.
fn Work::near(
  self : Work,
  f : Fac,
  g : Fac,
  region : Box,
) -> Bool raise BooleanError {
  let known = sections(f.srf, g.srf, region, [], self.eps) catch { _ => [] }
  for s in known {
    if s.tangent {
      for k in 0..<65 {
        let p = s.crv.at(s.t0 + (s.t1 - s.t0) * k.to_double() / 64.0)
        if !(self.place(f, p) is Out) && !(self.place(g, p) is Out) {
          return true
        }
      }
    }
  }
  let reach = region.diagonal()
  let mut close = None
  let steps = [0.5, 0.05, 0.95]
  for x in steps {
    for y in steps {
      for z in steps {
        let p = level(
          f.srf,
          g.srf,
          @values.vec3(
            region.x0 + x * (region.x1 - region.x0),
            region.y0 + y * (region.y1 - region.y0),
            region.z0 + z * (region.z1 - region.z0),
          ),
          reach,
        )
        let d = g.srf.dist(p).abs()
        if !(d <= CLOSE) || self.place(f, p) is Out || self.place(g, p) is Out {
          continue
        }
        if d <= self.eps {
          return true
        }
        close = Some(p)
      }
    }
  }
  if close is Some(p) {
    raise Ambiguous("whether two pieces touch near \{show_point(p)}")
  }
  false
}

///|
/// A point of `a` where its distance from `b` is level, looked for from `p`.
fn level(a : Srf, b : Srf, p : @values.Vec3, reach : Double) -> @values.Vec3 {
  let onto = (p : @values.Vec3) => {
    let mut q = p
    for _ in 0..<4 {
      q = along(q, -a.dist(q), a.grad(q))
    }
    q
  }
  let mut p = onto(p)
  for _ in 0..<40 {
    let (n, m) = (a.grad(p), b.grad(p))
    let side = n.dot(m)
    let x = unit_or_z(n.any_perp())
    let y = n.cross(x)
    // the distance's slope along the surface, and how that grows
    let gap = (d : @values.Vec3) => b.bend(p, d) - side * a.bend(p, d)
    let (q0, q2) = (gap(x), gap(y))
    let q1 = 0.5 * (gap(x + y) - q0 - q2)
    let mean = 0.5 * (q0 + q2)
    let half = 0.5 * (q0 - q2)
    let r = @det.hypot(half, q1)
    let (s, c) = @det.sin_cos(0.5 * @det.atan2(q1, half))
    let mut step = @values.vec3(0.0, 0.0, 0.0)
    for
      way in [
        (along(x.scale(c), s, y), mean + r),
        (along(x.scale(-s), c, y), mean - r),
      ] {
      let slope = m.dot(way.0)
      // (level all along a line that both hold)
      if slope.abs() > 1.0e-12 && way.1.abs() > 1.0e-9 {
        step = along(step, -slope / way.1, way.0)
      }
    }
    let l = step.len()
    if !(l > 1.0e-10) {
      break
    }
    p = onto(along(p, dmin(1.0, 0.3 * reach / l), step))
  }
  p
}

///|
/// Whether the bodies meet nowhere but where two round faces dip into each other by about as
/// much as the original lets them touch with. Of 32 such pairs 2.2e-6 to 4.6e-6 deep it joined
/// some and kept others apart, with no rule to be seen in the kinds of face, their sizes or
/// their order.
fn Work::hangs_by_a_hair(self : Work, parts : Array[Part]) -> Bool {
  let close = (
    f : Fac,
    g : Fac,
    start : @values.Vec3,
    reach : Double,
    most : Double,
  ) => {
    bulging(f.srf, g.srf) &&
    touch_depth(f.srf, g.srf) < 5.0e-6 &&
    contact_from(f.srf, g.srf, start, reach) is Some(c) &&
    c.kind() == -1 &&
    c.off.abs() > 1.9e-6 &&
    c.off.abs() < most &&
    f.box.holds(c.p, self.eps) &&
    g.box.holds(c.p, self.eps)
  }
  let inside = parts.filter(p => p.side is Inside)
  if !inside.is_empty() {
    return inside
      .iter()
      .all(p => {
        let f = self.faces[p.face]
        let at = self.arcs[p.loops[0][0].arc].middle()
        self.faces
        .iter()
        .any(g => {
          g.op != f.op &&
          g.box.holds(at, self.eps) &&
          close(f, g, at, 2.0e-2, 5.0e-6)
        })
      })
  }
  if parts.iter().any(p => p.side is (Same | Opposite)) {
    return false
  }
  for f in self.faces[0:self.split] {
    for g in self.faces[self.split:] {
      if f.box.meets(g.box, self.eps) {
        let both = f.box.common(g.box, self.eps)
        let start = both.center()
        if close(f, g, start, both.diagonal(), touch_depth(f.srf, g.srf)) {
          return true
        }
      }
    }
  }
  false
}

///|
/// Whether two round walls taken for one are further apart than by rounding, though within the
/// tolerance: what they share or leave between them is then left out.
fn Work::nearly_one(self : Work, same : Array[(Int32, Int32, Bool)]) -> Bool {
  same
  .iter()
  .any(x => {
    let (f, g) = (self.faces[x.0], self.faces[x.1])
    guard f.srf is Cylinder(p, r~) &&
      g.srf is Cylinder(q, r=s) &&
      (p.z.cross(q.z).len() > 0.0 || r != s || p.off(q.o) > 0.0) else {
      return false
    }
    // the ends of what they have in common, along the first's axis
    let b = f.box.common(g.box, 0.0)
    let mut lo = inf
    let mut hi = -inf
    for x in [b.x0, b.x1] {
      for y in [b.y0, b.y1] {
        for z in [b.z0, b.z1] {
          let h = (@values.vec3(x, y, z) - p.o).dot(p.z)
          lo = dmin(h, lo)
          hi = dmax(h, hi)
        }
      }
    }
    lo < hi &&
    [lo, hi].iter().any(h => q.off(along(p.o, h, p.z)) + (r - s).abs() > 1.0e-6)
  })
}

///|
/// Whether two faces taken to touch along a curve are off that by more than rounding, though
/// within the tolerance. (The curve runs midway between them.)
fn Work::nearly_touches(self : Work) -> Bool {
  self.touches
  .iter()
  .any(x => {
    let (f, g) = (self.faces[x.first], self.faces[x.second])
    let c = x.along
    (0)
    .until(24)
    .any(k => {
      let p = c.crv.at(c.t0 + (k.to_double() + 0.5) / 24.0 * (c.t1 - c.t0))
      f.box.holds(p, self.eps) &&
      g.box.holds(p, self.eps) &&
      f.srf.dist(p).abs() + g.srf.dist(p).abs() > 1.0e-6 &&
      !(self.place(f, p) is Out) &&
      !(self.place(g, p) is Out)
    })
  })
}
