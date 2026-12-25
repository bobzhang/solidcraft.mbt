// Where a line from a body's skin into the material comes out again, on the faces' own surfaces.
// What it answers is that of `query.ray` of the original, which asks its kernel.

///|
/// How near its outline a place of a face counts as on it, in mm.
const ON_OUTLINE : Double = 1.0e-5

///|
/// A body to send lines through.
priv struct Rays {
  skin : Skin
  tree : Tree
  /// For each triangle of the tree, where on its face to look from.
  starts : Array[(Double, Double)?]
  /// What has been done so far, in outline pieces and triangles gone through.
  mut work : Int64
}

///|
/// Where a place of a face's surface lies by the face.
priv enum Standing {
  Within
  OnOutline
  Beyond
}

///|
/// Where a line meets a face, or comes so near one that it can't be told.
priv struct Meeting {
  t : Double
  told : Bool
  leaves : Bool
  on_outline : Bool
}

///|
fn Rays::of(skin : Skin) -> Rays {
  let tree = skin.tree
  { skin, tree, starts: Array::make(tree.tris.length(), None), work: 0L, }
}

///|
fn Skin::kit(self : Skin, f : Int32) -> FaceKit? {
  self.kits.get_or_init(f, () => FaceKit::of(self.brep, f))
}

///|
/// The way square to the surface by its own parameters. At a pole of a turned surface the way
/// along its axis, at one of a spline what the places round it come to.
fn Surf::square(
  self : Surf,
  uv : (Double, Double),
  domain : ((Double, Double), (Double, Double)),
) -> @values.Vec3? {
  guard self.partials(uv.0, uv.1, 1) is Some(d) else { return None }
  let (su, sv) = (d[1][0], d[0][1])
  let n = su.cross(sv)
  let ((u0, u1), (v0, v1)) = domain
  let across = (su.len() * (u1 - u0), sv.len() * (v1 - v0))
  let least = 1.0e-9 * across.0.fmax(across.1)
  if across.0 > least && across.1 > least {
    return n.normalized()
  }
  if self is Turned(outline=Straight(..), ..) {
    return None
  }
  let mut sum = @values.vec3_zero
  let into = (x : Double, lo : Double, hi : Double) => {
    x + 1.0e-4 * (0.5 * (lo + hi) - x)
  }
  for k in 0..<16 {
    let part = (k.to_double() + 0.5) / 16.0
    let (u, v) = if across.0 <= least {
      (u0 + (u1 - u0) * part, into(uv.1, v0, v1))
    } else {
      (into(uv.0, u0, u1), v0 + (v1 - v0) * part)
    }
    if self.partials(u, v, 1) is Some(d) &&
      d[1][0].cross(d[0][1]).normalized() is Some(n) {
      sum = sum + n
    }
  }
  // Ways that go all round, as at the tip of a cone, are none.
  if sum.len() < 15.9 {
    None
  } else {
    sum.normalized()
  }
}

///|
/// Where the place `uv` of the surface is by the face.
fn FaceKit::standing(self : FaceKit, uv : (Double, Double)) -> Standing {
  guard self.surf.partials(uv.0, uv.1, 1) is Some(d) else { return Beyond }
  let step = (way : @values.Vec3) => {
    if way.len() > 1.0e-9 {
      ON_OUTLINE / way.len()
    } else {
      0.0
    }
  }
  let (a, b) = (step(d[1][0]), step(d[0][1]))
  let ((u0, u1), (v0, v1)) = self.trims.domain
  let (u, v) = ((uv.0 - a, uv.0 + a), (uv.1 - b, uv.1 + b))
  if self.trims.winds == (1, 1) &&
    u.0 > u0 &&
    u.1 < u1 &&
    v.0 > v0 &&
    v.1 < v1 &&
    self.trims.clear_of(u, v) {
    return if self.trims.contains(uv) { Within } else { Beyond }
  }
  let mut count = if self.trims.covers(uv) { 1 } else { 0 }
  for x in [-a, a] {
    for y in [-b, b] {
      if self.trims.covers((uv.0 + x, uv.1 + y)) {
        count += 1
      }
    }
  }
  match count {
    0 => Beyond
    5 => Within
    _ => OnOutline
  }
}

///|
/// How far along the line from `o` the plane or round surface is met; none where the line only
/// touches it or lies in it, and none of a tube or spline.
fn Surf::met(self : Surf, o : @values.Vec3, d : @values.Vec3) -> Array[Double]? {
  // `a t² + 2 b t + c = 0`.
  let roots = (a : Double, b : Double, c : Double) => {
    if a.abs() <= 1.0e-14 {
      return if b.abs() <= 1.0e-12 { [] } else { [-0.5 * c / b] }
    }
    let within = b * b - a * c
    if !(within > 1.0e-13 * (b * b + (a * c).abs())) {
      return []
    }
    let q = -(b + (if b >= 0.0 { within.sqrt() } else { -within.sqrt() }))
    if q == 0.0 {
      []
    } else {
      [q / a, c / q]
    }
  }
  match self {
    Flat(p, x, y) => {
      guard x.cross(y).normalized() is Some(n) else { return Some([]) }
      let by = n.dot(d)
      if by.abs() <= 1.0e-9 {
        Some([])
      } else {
        Some([(p - o).dot(n) / by])
      }
    }
    Turned(o=from, x~, y~, z~, outline=Straight(at~, slope~)) => {
      let p = o - from
      let (px, py, pz) = (p.dot(x), p.dot(y), p.dot(z))
      let (dx, dy, dz) = (d.dot(x), d.dot(y), d.dot(z))
      let r = at + slope * pz
      let dr = slope * dz
      Some(
        roots(
          dx * dx + dy * dy - dr * dr,
          px * dx + py * dy - r * dr,
          px * px + py * py - r * r,
        ),
      )
    }
    Turned(o=from, outline=Round(out=0.0, radius~, ..), ..) => {
      let p = o - from
      Some(roots(d.dot(d), p.dot(d), p.dot(p) - radius * radius))
    }
    _ => None
  }
}

///|
/// Where the line and the triangle come nearest each other, by how far along the line in `span`,
/// and how near.
fn Tri::beside(
  self : Tri,
  o : @values.Vec3,
  d : @values.Vec3,
  span : (Double, Double),
) -> (Double, Double) {
  let mut t = 0.5 * (span.0 + span.1)
  let n = (self.b - self.a).cross(self.c - self.a)
  let by = n.dot(d)
  if by.abs() > 1.0e-3 * n.len() {
    t = ((self.a - o).dot(n) / by).fmax(span.0).fmin(span.1)
  }
  let mut gap = 1.0 / 0.0
  for _ in 0..<40 {
    let q = self.closest(o + d.scale(t))
    let next = (q - o).dot(d).fmax(span.0).fmin(span.1)
    gap = (q - (o + d.scale(next))).len()
    let still = (next - t).abs() <= 1.0e-3 * gap + 1.0e-9
    t = next
    if still {
      break
    }
  }
  (t, gap)
}

///|
/// The place where the line meets the surface near `t` and `uv`.
fn Surf::meet(
  self : Surf,
  o : @values.Vec3,
  d : @values.Vec3,
  t : Double,
  uv : (Double, Double),
  size : Double,
) -> (Double, (Double, Double))? {
  let mut t = t
  let mut uv = uv
  let periods = self.periods()
  let ranges = match self {
    Net(net) => Some((net.range(0), net.range(1)))
    _ => None
  }
  let clamp = (x : Double, range : (Double, Double)?, period : Double?) => {
    match (range, period) {
      (Some((lo, hi)), None) => x.fmax(lo).fmin(hi)
      _ => x
    }
  }
  for _ in 0..<30 {
    guard self.partials(uv.0, uv.1, 1) is Some(e) else { return None }
    let (su, sv) = (e[1][0], e[0][1])
    let off = e[0][0] - (o + d.scale(t))
    // `off + su a + sv b = d c`.
    let n = su.cross(sv)
    let by = n.dot(d)
    // Nor where it only runs along the surface.
    if by.abs() <= 1.0e-7 * n.len() || n.len() == 0.0 {
      return None
    }
    if off.len() <= 1.0e-12 * size {
      return Some((t, uv))
    }
    let c = off.dot(n) / by
    let r = d.scale(c) - off
    let nn = n.dot(n)
    let a = r.cross(sv).dot(n) / nn
    let b = su.cross(r).dot(n) / nn
    let next = (
      clamp(uv.0 + a, ranges.map(x => x.0), periods.0),
      clamp(uv.1 + b, ranges.map(x => x.1), periods.1),
    )
    let still = next == uv && c.abs() <= 1.0e-15 * size
    uv = next
    t += c
    if still {
      break
    }
  }
  match self.partials(uv.0, uv.1, 0) {
    Some(e) if (e[0][0] - (o + d.scale(t))).len() <= 1.0e-9 * size =>
      Some((t, uv))
    _ => None
  }
}

///|
/// Where the line meets face `f`, whose triangles near the line are `near`.
fn Rays::meetings(
  self : Rays,
  f : Int32,
  near : Array[(Int32, (Double, Double))],
  o : @values.Vec3,
  d : @values.Vec3,
  out : Array[Meeting],
) -> Unit {
  let off = self.skin.off
  let untold = (t : Double) => {
    out.push({ t, told: false, leaves: false, on_outline: false, })
  }
  guard self.skin.kit(f) is Some(kit) else {
    for n in near {
      untold(n.1.0)
    }
    return
  }
  let found : Array[Double] = []
  let take = (t : Double, uv : (Double, Double)) => {
    if t <= TOUCHING || found.iter().any(x => (x - t).abs() <= 1.0e-7) {
      return
    }
    found.push(t)
    self.work += 5L * kit.trims.reaches.length().to_int64()
    let standing = kit.standing(uv)
    if standing is Beyond {
      return
    }
    match kit.surf.square(uv, kit.trims.domain) {
      // The line only touches the face.
      Some(n) if n.dot(d).abs() <= 1.0e-6 => ()
      Some(n) =>
        out.push({
          t,
          told: true,
          leaves: n.dot(d) * self.skin.outward[f] > 0.0,
          on_outline: standing is OnOutline,
        })
      None => untold(t)
    }
  }
  if kit.surf.met(o, d) is Some(ts) {
    for t in ts {
      let p = o + d.scale(t)
      let reached = near
        .iter()
        .any(n => t >= n.1.0 - 2.0 * off && t <= n.1.1 + 2.0 * off)
      // The other half of a cone is no part of it.
      if t > TOUCHING &&
        reached &&
        kit.surf.nearest(p, (0.0, 0.0)) is Some(uv) &&
        kit.surf.partials(uv.0, uv.1, 0) is Some(e) &&
        (e[0][0] - p).len() <= TOUCHING {
        take(t, uv)
      }
    }
    return
  }
  for n in near {
    let (i, span) = n
    self.work += 2L
    let (t, gap) = self.tree.tris[i].beside(o, d, span)
    if gap > 2.0 * off {
      continue
    }
    let p = o + d.scale(t)
    let start = match self.starts[i] {
      Some(uv) => uv
      None => {
        let mut best = kit.seeds[0]
        for s in kit.seeds {
          if (s.1 - p).len() < (best.1 - p).len() {
            best = s
          }
        }
        let uv = kit.surf.nearest(p, best.0).unwrap_or(best.0)
        self.starts[i] = Some(uv)
        uv
      }
    }
    match kit.surf.meet(o, d, t, start, self.skin.size) {
      Some((s, uv)) => take(s, uv)
      None =>
        // At a pole or beside the face: by where the two come nearest.
        if t > 4.0 * off &&
          kit.surf.nearest(p, start) is Some(uv) &&
          kit.surf.partials(uv.0, uv.1, 0) is Some(e) &&
          (e[0][0] - p).len() <= 2.0 * off {
          let line = Spot::OnEdge(
            Line(start=o, end=o + d),
            ((t - 4.0 * off).fmax(0.0), t + 4.0 * off),
            t,
          )
          match
            settle_free(line, OnFace(kit.surf, kit.trims, uv), self.skin.size) {
            Some((gap, _, q, _)) =>
              if gap <= 1.0e-9 * self.skin.size &&
                kit.surf.nearest(q, uv) is Some(uv) {
                take((q - o).dot(d), uv)
              }
            None => if !(kit.standing(uv) is Beyond) { untold(t) }
          }
        }
    }
  }
}

///|
/// How far the line from `o`, on the skin, goes through the material along `d` before it comes
/// out. None where it doesn't go into the material at once, or where it can't be told.
fn Rays::through(self : Rays, o : @values.Vec3, d : @values.Vec3) -> Double? {
  let by_face : Map[Int32, Array[(Int32, (Double, Double))]] = Map([])
  for n in self.tree.ahead(o, d, self.skin.off) {
    self.work += 1L
    let f = self.tree.faces[n.0]
    match by_face.get(f) {
      Some(list) => list.push(n)
      None => by_face[f] = [n]
    }
  }
  let all : Array[Meeting] = []
  for f, near in by_face {
    self.meetings(f, near, o, d, all)
  }
  all.sort_by((a, b) => a.t.compare(b.t))
  let skirted : Array[Double] = []
  for m in all {
    if !m.told {
      return None
    }
    if m.leaves {
      // Past a face touched at its outline the line may be out of the material.
      for i, t in skirted {
        let next = if i + 1 < skirted.length() { skirted[i + 1] } else { m.t }
        if next - t <= 4.0 * TOUCHING {
          continue
        }
        let p = o + d.scale(0.5 * (t + next))
        guard self.skin.nearest(p) is Some((gap, _, _, _, _)) else {
          return None
        }
        if gap > TOUCHING && !(self.skin.has(p) is Some(true)) {
          return None
        }
      }
      return Some(m.t)
    }
    // Along a wall that curves away from it the line starts on the skin.
    if m.t <= KNIFE_EDGE {
      continue
    }
    if !m.on_outline {
      return None
    }
    skirted.push(m.t)
  }
  None
}
