// New in this port, not ported: whether a free-form face comes within a distance of another face. The original asks
// its kernel for the least distance of the exact faces (`touches_within` of crates/kernel-solidcore/src/distance.rs).
// Here the surface is taken apart into Bézier patches, each inside the hull of its control points: where the hull is
// further off than asked, so is the patch, and the rest is halved until a point answers. It never says "no" on the
// word of a mesh but for where a face ends (`NearBody.slack`), and "can't tell" where neither is shown.

///|
/// The most patches looked at for one pair of faces.
const FREE_CONTACT_WORK : Int32 = 200_000

///|
/// A Bézier patch: `net[i][j]`, homogeneous, i along u.
priv struct FreePatch {
  net : Array[Array[@geom.HPoint]]
  hull : Array[@values.Vec3]
  middle : @values.Vec3
  /// No point of the patch is further from `middle`.
  radius : Double
}

///|
fn place_of(h : @geom.HPoint) -> @values.Vec3 {
  @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)
}

///|
fn FreePatch::of(net : Array[Array[@geom.HPoint]]) -> FreePatch? {
  let hull = []
  for row in net {
    for h in row {
      guard h.w > 0.0 && h.is_finite() else { return None }
      hull.push(place_of(h))
    }
  }
  guard !hull.is_empty() else { return None }
  let box = box_of(hull.iter())
  let middle = (box.lo + box.hi).scale(0.5)
  let radius = hull.fold(init=0.0, (r, p) => fmax(r, (p - middle).len()))
  guard radius < @double.infinity else { return None }
  Some({ net, hull, middle, radius, })
}

///|
/// The point at the middle of its parameters.
fn FreePatch::point(self : FreePatch) -> @values.Vec3 {
  let row = self.net.map(row => @geom.bezier_point(row, 0.5))
  place_of(@geom.bezier_point(row, 0.5))
}

///|
fn turned_net(net : Array[Array[@geom.HPoint]]) -> Array[Array[@geom.HPoint]] {
  guard net.get(0) is Some(first) else { return [] }
  Array::makei(first.length(), j => net.map(row => row[j]))
}

///|
/// The length of the longest row.
fn longest_row(rows : Array[Array[@geom.HPoint]]) -> Double {
  let mut most = 0.0
  for row in rows {
    let mut sum = 0.0
    for j in 1..<row.length() {
      sum += (place_of(row[j]) - place_of(row[j - 1])).len()
    }
    most = fmax(most, sum)
  }
  most
}

///|
/// Its two halves, across the longer way.
fn FreePatch::halves(self : FreePatch) -> (FreePatch, FreePatch)? {
  let turned = turned_net(self.net)
  let (one, two) = if longest_row(self.net) >= longest_row(turned) {
    let both = self.net.map(row => @geom.bezier_split(row, 0.5))
    (both.map(b => b.0), both.map(b => b.1))
  } else {
    let both = turned.map(row => @geom.bezier_split(row, 0.5))
    (turned_net(both.map(b => b.0)), turned_net(both.map(b => b.1)))
  }
  guard (FreePatch::of(one), FreePatch::of(two)) is (Some(a), Some(b)) else {
    return None
  }
  Some((a, b))
}

///|
/// The Bézier rows of splines over the same knots, span by span; `None` for knots that aren't clamped.
fn bezier_rows(
  knots : Array[Double],
  rows : Array[Array[@geom.HPoint]],
) -> Array[Array[Array[@geom.HPoint]]]? {
  guard rows.get(0) is Some(first) else { return None }
  let n = first.length()
  let degree = knots.length() - n - 1
  guard degree >= 1 &&
    n > degree &&
    rows.all(row => row.length() == n) &&
    knots[0] == knots[degree] &&
    knots[n] == knots[knots.length() - 1] else {
    return None
  }
  let inner = []
  for k in knots {
    if k > knots[0] && k < knots[n] && inner.last() != Some(k) {
      inner.push(k)
    }
  }
  let out = Array::makei(inner.length() + 1, _ => [])
  for row in rows {
    let (_, all) = @nurbs.insert_to_multiplicity(
      degree, knots, row, inner, degree,
    ) catch {
      _ => return None
    }
    guard all.length() == (inner.length() + 1) * degree + 1 else { return None }
    for s, span in out {
      span.push(all[s * degree:(s + 1) * degree + 1].to_owned())
    }
  }
  Some(out)
}

///|
/// The Bézier patches of a free-form face and how far they may be from it: a screw-swept wall is held with a net and
/// a bound of that. `None` for another face, or one that can't be taken apart.
fn free_patches(face : @brep.Face) -> (Array[FreePatch], Double)? {
  let (surface, bound) = match (face.surface, face.nurbs) {
    (Spline(..) | RationalSpline(..) as own, _) => (own, 0.0)
    (PlacedRevolution(..), Some(net)) => (net, 1.0e-9)
    (Sweep(definition~), Some(net)) => {
      guard definition is Object({ "bound": Number(bound, ..), .. }) &&
        bound >= 0.0 else {
        return None
      }
      (net, bound)
    }
    _ => return None
  }
  let (us, vs, net) : (Array[Double], Array[Double], Array[Array[@geom.HPoint]]) = match
    surface {
    Spline(u_knots~, v_knots~, points~) =>
      (
        u_knots,
        v_knots,
        points.map(row => {
          row.map(p => @geom.HPoint::{ x: p.x, y: p.y, z: p.z, w: 1.0, })
        }),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    _ => return None
  }
  guard bezier_rows(vs, net) is Some(strips) else { return None }
  let out = []
  for strip in strips {
    guard bezier_rows(us, turned_net(strip)) is Some(parts) else { return None }
    for part in parts {
      guard FreePatch::of(turned_net(part)) is Some(patch) else { return None }
      out.push(patch)
    }
  }
  Some((out, bound))
}

///|
/// A distance the patch is at least from the unbounded surface: its hull lies on one side of a plane, of a plane that
/// touches a cylinder or a ball, or inside those; of others by the hull's middle.
fn FreePatch::off(self : FreePatch, surface : Analytic) -> Double {
  let round = (radius : Double, out : (@values.Vec3) -> @values.Vec3) => {
    let mut most = 0.0
    for p in self.hull {
      most = fmax(most, out(p).len())
    }
    let inside = radius - most
    match out(self.middle).normalized() {
      Some(n) => {
        let mut least = @double.infinity
        for p in self.hull {
          least = fmin(least, out(p).dot(n))
        }
        fmax(inside, least - radius)
      }
      None => inside
    }
  }
  match surface {
    Flat(origin, normal) => {
      let mut lo = @double.infinity
      let mut hi = -@double.infinity
      for p in self.hull {
        let d = (p - origin).dot(normal)
        lo = fmin(lo, d)
        hi = fmax(hi, d)
      }
      fmax(lo, -hi)
    }
    Round(origin, axis, radius) =>
      round(radius, p => {
        let r = p - origin
        r - axis.scale(r.dot(axis))
      })
    Ball(center, radius) => round(radius, p => p - center)
    _ =>
      match surface.nearest(self.middle) {
        Some((_, d)) => d - self.radius
        None => -1.0
      }
  }
}

///|
/// Across the patch, by its corners.
fn FreePatch::normal(self : FreePatch) -> @values.Vec3 {
  let (first, last) = (self.net[0], self.net[self.net.length() - 1])
  let end = first.length() - 1
  (place_of(last[end]) - place_of(first[0])).cross(
    place_of(last[0]) - place_of(first[end]),
  )
}

///|
/// A distance two patches are at least from each other: by their middles, and between planes across the line of those
/// or along either patch.
fn FreePatch::apart(self : FreePatch, other : FreePatch) -> Double {
  let between = other.middle - self.middle
  let mut best = between.len() - self.radius - other.radius
  for n in [between, self.normal(), other.normal()] {
    guard n.normalized() is Some(n) else { continue }
    let ends = (hull : Array[@values.Vec3]) => {
      let mut lo = @double.infinity
      let mut hi = -@double.infinity
      for p in hull {
        let d = p.dot(n)
        lo = fmin(lo, d)
        hi = fmax(hi, d)
      }
      (lo, hi)
    }
    let (a, b) = (ends(self.hull), ends(other.hull))
    best = fmax(best, fmax(b.0 - a.1, a.0 - b.1))
  }
  best
}

///|
/// Whether `p`, on the face's surface, is on the face for certain: its mesh is there, and no edge near it but one the
/// face meets itself at.
fn NearFace::surely_holds(
  self : NearFace,
  p : @values.Vec3,
  slack : Double,
) -> Bool {
  self.holds(p, slack) &&
  self.rim.all(edge => {
    (edge.uses is [a, b] && a.face == b.face) ||
    edge_distance(edge, p) > 2.0 * slack
  })
}

///|
/// Whether the faces come within `reach` of each other: `Some(true)` where a point shows it, `Some(false)` where no
/// part of the one is that near the other, `None` where this can't be told. One of them at least is free-form.
fn free_faces_reach(
  a : (@brep.Face, NearFace),
  b : (@brep.Face, NearFace),
  slack : Double,
  reach : Double,
) -> Bool? {
  let ((stack, bound), near, other) = match
    (free_patches(a.0), free_patches(b.0)) {
    (Some((one, e)), Some((two, f))) =>
      return free_pair_reaches((one, a.1), (two, b.1), slack, reach, e + f)
    (Some(one), None) => (one, a.1, b.1)
    (None, Some(two)) => (two, b.1, a.1)
    (None, None) => return None
  }
  guard other.surface is Some(surface) else { return None }
  // The mesh of a flat face with straight edges is the face.
  let exact = surface is Flat(_, _) && other.rim.all(e => e.curve is Line(..))
  let ends = if exact { slack * 1.0e-6 } else { slack }
  let mut work = 0
  let mut unsure = false
  while stack.pop() is Some(patch) {
    work += 1
    if work > FREE_CONTACT_WORK {
      return None
    }
    if patch.off(surface) > reach + bound ||
      !near.holds(patch.middle, patch.radius + bound + slack) ||
      !other.holds(patch.middle, patch.radius + bound + reach + ends) {
      continue
    }
    if patch.radius < 40.0 * reach {
      let p = patch.point()
      let on_other = if exact {
        reach > bound && other.holds(p, reach - bound)
      } else {
        surface.nearest(p) is Some((q, d)) &&
        d <= reach - bound &&
        other.surely_holds(q, slack)
      }
      if on_other && near.surely_holds(p, slack) {
        return Some(true)
      }
    }
    if patch.radius < 0.1 * reach {
      unsure = true
      continue
    }
    guard patch.halves() is Some((x, y)) else { return None }
    stack.push(y)
    stack.push(x)
  }
  if unsure {
    None
  } else {
    Some(false)
  }
}

///|
/// `free_faces_reach` of two free-form faces.
fn free_pair_reaches(
  a : (Array[FreePatch], NearFace),
  b : (Array[FreePatch], NearFace),
  slack : Double,
  reach : Double,
  bound : Double,
) -> Bool? {
  let stack = []
  for x in a.0 {
    for y in b.0 {
      stack.push((x, y))
    }
  }
  let mut work = 0
  let mut unsure = false
  while stack.pop() is Some((x, y)) {
    work += 1
    if work > FREE_CONTACT_WORK {
      return None
    }
    if x.apart(y) > reach + bound ||
      !a.1.holds(x.middle, x.radius + bound + slack) ||
      !b.1.holds(y.middle, y.radius + bound + slack) {
      continue
    }
    if x.radius + y.radius < 40.0 * reach {
      let (p, q) = (x.point(), y.point())
      if (p - q).len() <= reach - bound &&
        a.1.surely_holds(p, slack) &&
        b.1.surely_holds(q, slack) {
        return Some(true)
      }
    }
    if x.radius + y.radius < 0.1 * reach {
      unsure = true
      continue
    }
    if x.radius >= y.radius {
      guard x.halves() is Some((l, r)) else { return None }
      stack.push((r, y))
      stack.push((l, y))
    } else {
      guard y.halves() is Some((l, r)) else { return None }
      stack.push((x, r))
      stack.push((x, l))
    }
  }
  if unsure {
    None
  } else {
    Some(false)
  }
}
