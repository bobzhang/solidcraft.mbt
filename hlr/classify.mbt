// The visibility rays of `solidcore-hlr/src/hlr.rs`: whether a point of a curve is seen, behind a face,
// or not decided.

///|
/// Placed bodies' screen boxes on a grid, so each ray tests only the placements whose box reaches it.
priv struct PlacementIndex {
  grid : Grid2
  /// Placements that span many cells: always tested.
  large : Array[Int32]
}

///|
/// The grid when there are enough placements to beat testing them all.
fn PlacementIndex::new(
  boxes : Array[(Pair, Pair, Double)],
  pad : Double,
) -> PlacementIndex? {
  if boxes.length() <= 16 {
    return None
  }
  let all = Box2::empty()
  for b in boxes {
    all.add(b.0)
    all.add(b.1)
  }
  if !(finite(all.lo.0) &&
    finite(all.lo.1) &&
    finite(all.hi.0) &&
    finite(all.hi.1)) {
    return None
  }
  let n = grid_side(boxes.length(), 256)
  let grid = Grid2::new(all, n, 1.0e-12)
  let large = []
  // Twice the ray's own pad guards against rounding at a cell's side.
  let grow = 2.0 * pad
  let mut entries = 0
  for qi, b in boxes {
    let from = grid.cell_of((b.0.0 - grow, b.0.1 - grow))
    let to = grid.cell_of((b.1.0 + grow, b.1.1 + grow))
    let span = (to.0 - from.0 + 1) * (to.1 - from.1 + 1)
    if span > 64 || entries + span > 2_000_000 {
      large.push(qi)
      continue
    }
    entries += span
    for y in from.1..<=to.1 {
      for x in from.0..<=to.0 {
        grid.buckets[y * n + x].push(qi)
      }
    }
  }
  Some({ grid, large, })
}

///|
/// The ray's range inside an axis-aligned box.
fn slab(p : Vec3, d : Vec3, lo : Vec3, hi : Vec3) -> Pair? {
  let mut t0 = -infinity
  let mut t1 = infinity
  for
    axis in [
      (p.x, d.x, lo.x, hi.x),
      (p.y, d.y, lo.y, hi.y),
      (p.z, d.z, lo.z, hi.z),
    ] {
    let (o, dd, a, b) = axis
    if dd.abs() < 1.0e-300 {
      if o < a || o > b {
        return None
      }
    } else {
      let x = (a - o) / dd
      let y = (b - o) / dd
      t0 = t0.fmax(x.fmin(y))
      t1 = t1.fmin(x.fmax(y))
    }
  }
  if t1 >= t0.fmax(0.0) {
    Some((t0.fmax(0.0), t1))
  } else {
    None
  }
}

///|
/// What the parameter range `a b` of a track is, in parts: states at a few interior points, the changes
/// between them located by bisection.
fn classify_range(
  t : Track,
  a : Double,
  b : Double,
  ctx : Ctx,
) -> Array[(Pair, Visibility)] raise HlrError {
  let xs = [0.1, 0.3, 0.5, 0.7, 0.9].map(f => a + (b - a) * f)
  let states = []
  for x in xs {
    states.push(classify(t, x, ctx))
  }
  let out = []
  let mut start = a
  for k in 0..<xs.length() {
    let s = states[k]
    if k + 1 == xs.length() {
      out.push(((start, b), s))
    } else if states[k + 1] != s {
      ctx.transitions += 1
      let mut lo = xs[k]
      let mut hi = xs[k + 1]
      for _ in 0..<40 {
        let mid = 0.5 * (lo + hi)
        if classify(t, mid, ctx) == s {
          lo = mid
        } else {
          hi = mid
        }
      }
      let cut = 0.5 * (lo + hi)
      out.push(((start, cut), s))
      start = cut
    }
  }
  out
}

///|
fn classify(t : Track, x : Double, ctx : Ctx) -> Visibility raise HlrError {
  ctx.rays += 1
  if ctx.rays > ctx.max_rays {
    raise Budget("ray")
  }
  let own = ctx.scene[t.placement]
  ctx.classify_point(t.placement, t.own, t.own_eps, own.apply(t.curve.at(x)))
}

///|
/// What one body does to the ray of a point.
priv enum Seen {
  Hides
  Unsure
  Clear
}

///|
/// Visibility of a world point on placement `placement`, lying on its faces `own`.
fn Ctx::classify_point(
  self : Ctx,
  placement : Int32,
  own : Array[Int32],
  own_eps : Double,
  world : Vec3,
) -> Visibility {
  let screen = self.view.screen(world)
  let depth = world.dot(self.view.d)
  let toward = -self.view.d
  let mut uncertain = false
  let mut hidden = false
  // Whether to stop.
  let check = (qi : Int32) => {
    let own : ArrayView[Int32] = if qi == placement { own[:] } else { [] }
    match self.occludes(qi, own, own_eps, world, screen, depth, toward) {
      Hides => hidden = true
      Unsure => uncertain = true
      Clear => ()
    }
    hidden
  }
  match self.index {
    Some(index) if finite(screen.0) && finite(screen.1) => {
      let pad = self.eps_other
      let g = index.grid
      if screen.0 >= g.lo.0 - pad &&
        screen.0 <= g.hi.0 + pad &&
        screen.1 >= g.lo.1 - pad &&
        screen.1 <= g.hi.1 + pad {
        let (x, y) = g.cell_of(screen)
        if !g.buckets[y * g.n + x].any(check) {
          index.large.any(check) |> ignore
        }
      }
    }
    _ =>
      for qi in 0..<self.scene.length() {
        if check(qi) {
          break
        }
      }
  }
  // A point the rays left uncertain is still hidden where its ray runs inside its own body.
  if hidden ||
    (uncertain && self.runs_inside_its_body(placement, world, toward)) {
    Hidden
  } else if uncertain {
    Uncertain
  } else {
    Visible
  }
}

///|
/// What placement `qi` does to the ray from `world` toward the viewer; `own` are the faces of it the
/// point lies on.
fn Ctx::occludes(
  self : Ctx,
  qi : Int32,
  own : ArrayView[Int32],
  own_eps : Double,
  world : Vec3,
  screen : Pair,
  depth : Double,
  toward : Vec3,
) -> Seen {
  let q = self.scene[qi]
  let (slo, shi, dmin) = self.boxes[qi]
  let pad = self.eps_other
  if screen.0 < slo.0 - pad ||
    screen.0 > shi.0 + pad ||
    screen.1 < slo.1 - pad ||
    screen.1 > shi.1 + pad ||
    dmin > depth {
    return Clear
  }
  let p0 = q.local_point(world)
  let dl = q.local_dir(toward)
  let mut uncertain = false
  let hits : Array[Hit] = []
  for fi, f in self.defs[q.body].faces {
    guard slab(p0, dl, f.lo, f.hi) is Some((l0, l1)) else { continue }
    let is_own = own.contains(fi)
    let eps = if is_own { own_eps } else { self.eps_other }
    let range = (l0.fmax(eps), l1)
    if !(range.1 >= range.0) {
      continue
    }
    hits.clear()
    f.surface.ray_as(f.analytic, p0, dl, range, hits)
    // Hits nearer the point than `start` are its own surface or rounding.
    let start = if is_own { own_eps } else { self.eps_own }
    for h in hits {
      let p = f.surface.point(h.uv)
      // A face drawn from a surface within a bound of what it is crosses the ray within the bound over
      // |n · d| of a hit on that surface. Closer than that to the face's boundary, or to `start`, the
      // hit decides nothing.
      let margin = if !(f.bound > 0.0) {
        0.0
      } else {
        match f.surface.normal(h.uv) {
          Some(n) if n.dot(dl).abs() > 0.0 => f.bound / n.dot(dl).abs()
          _ => {
            uncertain = true
            continue
          }
        }
      }
      if margin > 0.0 {
        // The face crosses the ray between two of its points only where those lie more than the bound
        // from the surface on its two sides.
        let side = (lam : Double) => {
          let q = p0 + dl.scale(lam)
          match f.surface.inverse(q, Some(h.uv)) {
            Some(uv) =>
              f.surface.normal(uv).map(n => (q - f.surface.point(uv)).dot(n))
            None => None
          }
        }
        let crosses = match
          (side((h.lam - 2.0 * margin).fmax(start)), side(h.lam + 2.0 * margin)) {
          (Some(a), Some(b)) =>
            a.abs() > f.bound && b.abs() > f.bound && (a < 0.0) != (b < 0.0)
          _ => false
        }
        if !crosses {
          uncertain = true
          continue
        }
      }
      let tol = 2.0 * f.trim.chord_error + 1.0e-7 * (f.hi - f.lo).len() + margin
      if f.trim.near(p, tol) {
        uncertain = true
        continue
      }
      match f.trim.contains(h.uv) {
        None => uncertain = true
        Some(true) => {
          // A freeform face left out never hides anything for certain.
          let unsure = f.freeform && !self.freeform
          if unsure || h.grazing || h.lam < start + margin {
            uncertain = true
          } else {
            return Hides
          }
        }
        Some(false) => ()
      }
    }
  }
  if uncertain {
    Unsure
  } else {
    Clear
  }
}

///|
/// Whether the ray toward the viewer from `world`, a point on placement `placement`'s body, certainly
/// runs inside that body for a while: a point of it a short way along is inside, by the parity of the
/// faces a ray from there crosses. It says no wherever anything is unsure: a body that is not closed, a
/// face within a bound of its surface or one that is not a plane, quadric or torus, or, in each of
/// three directions, a crossing that grazes, lies near a face's boundary or cannot be placed in or out.
fn Ctx::runs_inside_its_body(
  self : Ctx,
  placement : Int32,
  world : Vec3,
  toward : Vec3,
) -> Bool {
  let q = self.scene[placement]
  let def = self.defs[q.body]
  let exact = (f : FaceData) => {
    match f.analytic {
      Other => false
      Plane => f.surface is Plane(..)
      _ => true
    }
  }
  if !def.closed || def.faces.any(f => f.bound > 0.0 || !exact(f)) {
    return false
  }
  // Far past the hits left out as the point's own, and small beside the body.
  let size = (def.hi - def.lo).len()
  let step = (1.0e3 * self.eps_own)
    .fmin(1.0e-3 * size)
    .fmax(10.0 * self.eps_own)
  let inside = q.local_point(world + toward.scale(step))
  // Directions no face of a modelled body is likely to run along.
  for
    d in [
      vec3(0.5377, 0.3291, 0.7761),
      vec3(-0.6123, 0.7019, -0.3638),
      vec3(0.2436, -0.8572, 0.4539),
    ] {
    guard d.normalized() is Some(d) else { continue }
    if crossings_of(def, inside, d, step) is Some(n) {
      return n % 2 == 1
    }
  }
  false
}

///|
/// How often the ray from `p` along `d` crosses the body; `None` when a crossing is not clear.
fn crossings_of(def : Prepared, p : Vec3, d : Vec3, step : Double) -> Int32? {
  let mut crossings = 0
  let pad = vec3(step, step, step)
  let hits : Array[Hit] = []
  for f in def.faces {
    guard slab(p, d, f.lo - pad, f.hi + pad) is Some((l0, l1)) else { continue }
    // From a step behind the point: a surface it lies on is crossed near it, and is seen.
    let range = (l0.fmin(-step), l1)
    if !(range.1 >= range.0) {
      continue
    }
    hits.clear()
    f.surface.ray_as(f.analytic, p, d, range, hits)
    for h in hits {
      // Nearer than half the step, the point may be on either side of the surface.
      if h.grazing || h.lam.abs() <= 0.5 * step {
        return None
      }
      if h.lam < 0.0 {
        continue
      }
      let tol = 2.0 * f.trim.chord_error + 1.0e-7 * (f.hi - f.lo).len()
      if f.trim.near(f.surface.point(h.uv), tol) {
        return None
      }
      match f.trim.contains(h.uv) {
        None => return None
        Some(true) => crossings += 1
        Some(false) => ()
      }
    }
  }
  Some(crossings)
}
