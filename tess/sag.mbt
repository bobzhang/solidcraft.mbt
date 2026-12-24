// `solidcore-tess/src/mesher/sag.rs`: the chord tolerance over a face's finished
// triangulation, whatever layout made it. Every triangle is checked against the surface (at its
// centroid and at the middle of each side inside the face) and the sides that leave it are split
// in two, both triangles on them together, so the face stays conforming. Sides on the face's
// boundary are never split: they are the edges' own nodes, which the neighbouring face shares.
// Only the display's use of it is here: no seam overlaps to split (the original's mesh path).

///|
/// The mean of parameter points on a surface, poles taken care of.
priv struct Poles {
  s : EvalSurface
  reach : Double
  any : Bool
}

///|
fn Poles::new(s : EvalSurface, reach : Double) -> Poles {
  { s, reach, any: s.may_have_pole(reach), }
}

///|
/// The mean of parameter points, as the surface point between them: at a pole the
/// parameter along the degenerate direction is free (the pole copy carries a
/// neighbour's), so there the mean takes it from the other points alone.
fn Poles::mean(self : Poles, qs : FixedArray[@values.Vec2]) -> @values.Vec2 {
  let n = qs.length().max(1).to_double()
  let mut all : @values.Vec2 = { x: 0.0, y: 0.0, }
  for q in qs {
    all = all + q
  }
  if !self.any {
    return { x: all.x / n, y: all.y / n, }
  }
  let one = (d : Int32) => {
    let mut sum = 0.0
    let mut count = 0
    for q in qs {
      if !self.s.pole(q, d, self.reach) {
        sum += comp(q, d)
        count += 1
      }
    }
    if count > 0 {
      sum / count.to_double()
    } else {
      comp(all, d) / n
    }
  }
  { x: one(0), y: one(1), }
}

///|
/// The sides of a triangulation with the triangles on them, by their two ends in
/// order.
type Sides = Map[Int64, Array[Int32]]

///|
/// The name of the side between `a` and `b`.
fn side_key(a : Int32, b : Int32) -> Int64 {
  let (a, b) = in_order(a, b)
  (a.to_int64() << 32) | b.to_int64()
}

///|
fn side_ends(key : Int64) -> (Int32, Int32) {
  ((key >> 32).to_int(), (key & 0xFFFFFFFFL).to_int())
}

///|
/// Triangle `t` started at its corner `k`.
fn turned_to(t : Triangle, k : Int32) -> Triangle {
  match k {
    0 => t
    1 => (t.1, t.2, t.0)
    _ => (t.2, t.0, t.1)
  }
}

///|
fn on_side(sides : Sides, key : Int64, t : Int32) -> Unit {
  match sides.get(key) {
    Some(list) => list.push(t)
    None => sides[key] = [t]
  }
}

///|
fn sides_of(tris : Array[Triangle]) -> Sides {
  let sides : Sides = Map([], capacity=tris.length() * 2)
  for ti, t in tris {
    on_side(sides, side_key(t.0, t.1), ti)
    on_side(sides, side_key(t.1, t.2), ti)
    on_side(sides, side_key(t.2, t.0), ti)
  }
  sides
}

///|
/// Whether two triangles lie on the side.
fn is_inner(sides : Sides, key : Int64) -> Bool {
  sides.get(key) is Some(list) && list.length() == 2
}

///|
/// How far the flat point `c` lies from the surface, measured along the normal at
/// the surface point of the parameters `q`. Where the normal is undefined (a pole), the
/// whole distance.
fn off_surface(s : EvalSurface, q : @values.Vec2, c : @values.Vec3) -> Double {
  match s.derivs(q.x, q.y) {
    Some((p, su, sv)) =>
      match su.cross(sv).normalized() {
        Some(n) => (p - c).dot(n).abs()
        None => p.dist(c)
      }
    None => c.len()
  }
}

///|
/// Split triangles whose curvature takes them farther than `tol` from the surface,
/// adding at most `points` nodes. Every node's position, whether the bound of points
/// stopped it, and the sides, where it needed them. `ranges`: the boundary's loops.
fn refine_curved(
  s : EvalSurface,
  tol : Double,
  poles : Poles,
  fixed : Array[@values.Vec3],
  uv : Array[@values.Vec2],
  tris : Array[Triangle],
  points : Int32,
  ranges : Array[(Int32, Int32)],
) -> (Array[@values.Vec3], Bool, Sides?) {
  let at = (q : @values.Vec2) => s.point(q).unwrap_or(@values.vec3_zero)
  let pos = uv.mapi((i, q) => if i < fixed.length() { fixed[i] } else { at(q) })
  if !(tol.is_finite() && tol > 0.0) || tris.is_empty() {
    return (pos, false, None)
  }
  // For the curvature comparison: the surface's own point at each boundary node.
  let surface_boundary = fixed.mapi((i, held) => {
    match s.point(uv[i]) {
      Some(p) if p.is_finite() => p
      _ => held
    }
  })
  let corner = (i : Int32) => {
    if i < surface_boundary.length() {
      surface_boundary[i]
    } else {
      pos[i]
    }
  }
  // No side is split below this length: a surface whose parameters bend sharply (at a
  // pole) is not chased to the last bit.
  let shortest = tol * 1.0e-3
  // Every side is split for its own sag, or for its triangle's middle where it sags by
  // a quarter of the tolerance: where no side inside the face does, there is nothing to
  // split. (A side inside the face is met once each way round.)
  let next = Array::makei(fixed.length(), i => i + 1)
  for r in ranges {
    if r.1 > r.0 {
      next[r.1 - 1] = r.0
    }
  }
  let on_boundary = (a : Int32, b : Int32) => {
    a < next.length() && b < next.length() && (next[a] == b || next[b] == a)
  }
  let even = (a : Int32, b : Int32) => {
    a > b ||
    on_boundary(a, b) ||
    off_surface(
      s,
      poles.mean([uv[a], uv[b]]),
      (corner(a) + corner(b)).scale(0.5),
    ) <=
    0.25 * tol
  }
  if tris.iter().all(t => even(t.0, t.1) && even(t.1, t.2) && even(t.2, t.0)) {
    return (pos, false, None)
  }
  let sides = sides_of(tris)
  let sag_of : Map[Int64, Double] = Map([])
  let limit = uv.length() + points
  let queue = Array::makei(tris.length(), i => tris.length() - 1 - i)
  while queue.pop() is Some(ti) {
    if uv.length() >= limit {
      return (pos, true, Some(sides))
    }
    let t = tris[ti]
    let (ia, ib, ic) = t
    let qa = uv[ia]
    let qb = uv[ib]
    let qc = uv[ic]
    // Of the sides inside the face (two triangles on them) and long enough to split,
    // the one that sags most (the last of equals, as Rust's `max_by` takes it).
    let mut worst : (Double, Int64)? = None
    for k in 0..<3 {
      let (a, b, _) = turned_to(t, k)
      let e = side_key(a, b)
      if !is_inner(sides, e) || pos[a].dist(pos[b]) <= shortest {
        continue
      }
      let sag = match sag_of.get(e) {
        Some(x) => x
        None => {
          let x = off_surface(
            s,
            poles.mean([uv[a], uv[b]]),
            (corner(a) + corner(b)).scale(0.5),
          )
          sag_of[e] = x
          x
        }
      }
      if worst is Some((w, _)) && total_cmp(w, sag) > 0 {
        continue
      }
      worst = Some((sag, e))
    }
    // A triangle whose corners lie on one line in (u, v) bounds no part of the face,
    // and its children would lie on it as well: it is not split.
    if flat_in_uv(qa, qb, qc) {
      continue
    }
    // The surface's departure from a flat triangle is about quadratic over it: at the
    // centroid it is 4/9 of the sum of the sags at the sides' middles, which splitting
    // a side inside the face divides by four. A triangle whose middle is off splits its
    // side inside the face that sags most, while that side still contributes.
    let mut split = match worst {
      Some((sag, e)) if sag > tol => e
      Some((sag, e)) if sag > 0.25 * tol => {
        let center = (corner(ia) + corner(ib) + corner(ic)).scale(1.0 / 3.0)
        if off_surface(s, poles.mean([qa, qb, qc]), center) > tol {
          e
        } else {
          continue
        }
      }
      _ => continue
    }
    // A triangle flattened onto its longest side splits that side, and a split never
    // goes across an obtuse triangle's shorter side: that triangle's longest side is
    // split first, and so on along the path (Rivara's longest-edge propagation).
    if flat_long_side(t, pos, sides, shortest, 150.0) is Some(long) {
      split = long
    }
    let mut from = ti
    while true {
      guard sides.get(split) is Some(list) else { break }
      let mut across = -1
      for o in list {
        if o != from {
          across = o
          break
        }
      }
      if across < 0 {
        break
      }
      match flat_long_side(tris[across], pos, sides, shortest, 90.0) {
        Some(long) if long != split => {
          split = long
          from = across
        }
        _ => break
      }
    }
    // The triangle is looked at again when the split was another's, on its way.
    if from != ti {
      queue.push(ti)
    }
    let (a, b) = side_ends(split)
    let m = poles.mean([uv[a], uv[b]])
    let mi = uv.length()
    uv.push(m)
    pos.push(at(m))
    sag_of.remove(split)
    split_side(tris, sides, split, mi, queue)
  }
  (pos, false, Some(sides))
}

///|
/// How small a triangle's area in (u, v) may be, against the square of its longest
/// side there, before its corners count as on one line.
const FLAT_IN_UV : Double = 1.0e-9

///|
fn flat_in_uv(a : @values.Vec2, b : @values.Vec2, c : @values.Vec2) -> Bool {
  let twice = (b - a).cross(c - a).abs()
  let side = (x : @values.Vec2, y : @values.Vec2) => (x - y).dot(x - y)
  let longest = side(a, b).fmax(side(b, c)).fmax(side(c, a))
  !(twice > 2.0 * FLAT_IN_UV * longest)
}

///|
/// The longest side of triangle `t` when the angle opposite it is past `degrees` and
/// the side lies inside the face and is long enough to split.
fn flat_long_side(
  t : Triangle,
  pos : Array[@values.Vec3],
  sides : Sides,
  shortest : Double,
  degrees : Double,
) -> Int64? {
  let len = (i : Int32, j : Int32) => pos[i].dist(pos[j])
  let lengths = [len(t.0, t.1), len(t.1, t.2), len(t.2, t.0)]
  let mut k = 0
  for i in 1..<3 {
    if total_cmp(lengths[i], lengths[k]) >= 0 {
      k = i
    }
  }
  let l = lengths[k]
  let a = lengths[(k + 1) % 3]
  let b = lengths[(k + 2) % 3]
  if !(a > 0.0 && b > 0.0 && l > shortest) ||
    !((a * a + b * b - l * l) / (2.0 * a * b) < @det.cos(degrees * (PI / 180.0))) {
    return None
  }
  let (ta, tb, _) = turned_to(t, k)
  let side = side_key(ta, tb)
  if is_inner(sides, side) {
    Some(side)
  } else {
    None
  }
}

///|
/// Move triangle `from` to `to` in the list of side `(a, b)`.
fn retag(sides : Sides, a : Int32, b : Int32, from : Int32, to : Int32) -> Unit {
  if sides.get(side_key(a, b)) is Some(list) {
    for i in 0..<list.length() {
      if list[i] == from {
        list[i] = to
      }
    }
  }
}

///|
/// Split side `e` at the new point `m`: each triangle on it becomes two, in its own
/// winding. The triangles touched, old and new, are queued.
fn split_side(
  tris : Array[Triangle],
  sides : Sides,
  e : Int64,
  m : Int32,
  queue : Array[Int32],
) -> Unit {
  guard sides.get(e) is Some(on) else { return }
  sides.remove(e)
  for ti in on {
    guard side_first(tris[ti], e) is Some((a, b, c)) else { continue }
    let new = tris.length()
    tris[ti] = (a, m, c)
    tris.push((m, b, c))
    retag(sides, b, c, ti, new)
    on_side(sides, side_key(a, m), ti)
    on_side(sides, side_key(m, b), new)
    on_side(sides, side_key(m, c), ti)
    on_side(sides, side_key(m, c), new)
    queue.push(ti)
    queue.push(new)
  }
}

///|
/// The triangle turned so the side `e` comes first, as it winds.
fn side_first(t : Triangle, e : Int64) -> Triangle? {
  for k in 0..<3 {
    let r = turned_to(t, k)
    if side_key(r.0, r.1) == e {
      return Some(r)
    }
  }
  None
}

///|
/// The sharpest corner (radians) a flip may make.
const MIN_FLIP_ANGLE : Double = 1.0e-3

///|
/// At a triangle's centroid: how far its facet turns from the surface's normal, on
/// which side of it the facet faces, and how far the surface lies from it.
priv struct Facet {
  dev : Double
  dot : Double?
  off : Double
}

///|
/// Flip the sides inside a face's triangulation where the two triangles on a side
/// lie closer along the surface the other way: their facets turn less from the surface
/// normal. A side is flipped only when both new triangles keep the orientation of the
/// old ones in (u, v) and against the surface normal (nothing folds), and the new side
/// and the new triangles' middles stay within `tol` of the surface, or no farther than
/// the old side's middle. `sides`: the triangulation's, where they are known.
fn flip_curved(
  s : EvalSurface,
  tol : Double,
  poles : Poles,
  pos : Array[@values.Vec3],
  uv : Array[@values.Vec2],
  tris : Array[Triangle],
  sides : Sides?,
) -> Unit {
  if !(tol.is_finite() && tol > 0.0) || tris.length() < 2 {
    return
  }
  let min_angle = (t : Triangle) => {
    let a = pos[t.0]
    let b = pos[t.1]
    let c = pos[t.2]
    let angle = (o : @values.Vec3, x : @values.Vec3, y : @values.Vec3) => {
      match ((x - o).normalized(), (y - o).normalized()) {
        (Some(u), Some(v)) => @det.acos(u.dot(v).within(-1.0, 1.0))
        _ => 0.0
      }
    }
    angle(a, b, c).fmin(angle(b, c, a)).fmin(angle(c, a, b))
  }
  let facet = (t : Triangle) => {
    let a = pos[t.0]
    let b = pos[t.1]
    let c = pos[t.2]
    let m = poles.mean([uv[t.0], uv[t.1], uv[t.2]])
    let cross = (b - a).cross(c - a)
    let center = (a + b + c).scale(1.0 / 3.0)
    match s.derivs(m.x, m.y) {
      Some((x, su, sv)) => {
        let sn = su.cross(sv)
        let dot = Some(cross.dot(sn))
        match sn.normalized() {
          Some(n) => {
            let dev = match cross.normalized() {
              Some(f) => @det.acos(f.dot(n).abs().within(0.0, 1.0))
              None => 0.0
            }
            Facet::{ dev, dot, off: (x - center).dot(n).abs(), }
          }
          None => { dev: 0.0, dot, off: x.dist(center), }
        }
      }
      None => { dev: 0.0, dot: None, off: center.len(), }
    }
  }
  // Each triangle's facet, until it is flipped.
  let known : Array[Facet?] = Array::make(tris.length(), None)
  let cached = (ti : Int32) => {
    match known[ti] {
      Some(f) => f
      None => {
        let f = facet(tris[ti])
        known[ti] = Some(f)
        f
      }
    }
  }
  let sign_of = (x : Double) => {
    if x > 0.0 {
      1.0
    } else if x < 0.0 {
      -1.0
    } else {
      0.0
    }
  }
  let degree = PI / 180.0
  // The pair the other way must lie closer by more than a degree: where every facet
  // turns less, and none faces against the surface, there is nothing to flip.
  let settled = (ti : Int32) => {
    let f = cached(ti)
    f.dev < degree &&
    !(f.dot is Some(v) && v * sign_of(twice_area(uv, tris[ti])) < 0.0)
  }
  let mut all = true
  for ti in 0..<tris.length() {
    if !settled(ti) {
      all = false
      break
    }
  }
  if all {
    return
  }
  let sides = match sides {
    Some(known) => known
    None => sides_of(tris)
  }
  let queue = []
  for e, on in sides {
    if on.length() == 2 {
      queue.push(e)
    }
  }
  queue.sort()
  let mut budget = tris.length() * 8
  while queue.pop() is Some(e) {
    if budget == 0 {
      break
    }
    guard sides.get(e) is Some([t1, t2]) else { continue }
    let ta = tris[t1]
    let tb = tris[t2]
    // [a, b, c] on one side of a -> b, [b, a, d] on the other.
    guard side_first(ta, e) is Some((a, b, c)) else { continue }
    let d = if tb.0 != a && tb.0 != b {
      tb.0
    } else if tb.1 != a && tb.1 != b {
      tb.1
    } else if tb.2 != a && tb.2 != b {
      tb.2
    } else {
      continue
    }
    if c == d || sides.contains(side_key(c, d)) {
      continue
    }
    let n1 = (a, d, c)
    let n2 = (d, b, c)
    let sign = sign_of(twice_area(uv, ta))
    if sign == 0.0 ||
      sign_of(twice_area(uv, tb)) != sign ||
      twice_area(uv, n1) * sign <= 0.0 ||
      twice_area(uv, n2) * sign <= 0.0 {
      continue
    }
    // The pair the other way must lie closer along the surface by more than a
    // degree.
    let ma = cached(t1)
    let mb = cached(t2)
    // A triangle facing against the surface has folded onto its neighbour: any flip
    // that turns both new triangles the surface's way is better.
    let folded = (m : Facet) => m.dot is Some(v) && v * sign < 0.0
    let worse = if folded(ma) || folded(mb) { inf } else { ma.dev.fmax(mb.dev) }
    if worse < degree {
      continue
    }
    let m1 = facet(n1)
    if m1.dev >= worse - degree {
      continue
    }
    let m2 = facet(n2)
    if m2.dev >= worse - degree {
      continue
    }
    // ... and have area in 3D.
    if min_angle(n1).fmin(min_angle(n2)) < MIN_FLIP_ANGLE {
      continue
    }
    let upright = (m : Facet) => {
      match m.dot {
        Some(v) => v * sign > 0.0
        None => true
      }
    }
    if !(upright(m1) && upright(m2)) {
      continue
    }
    let middle_off = (i : Int32, j : Int32) => {
      off_surface(s, poles.mean([uv[i], uv[j]]), (pos[i] + pos[j]).scale(0.5))
    }
    let allowed = tol.fmax(middle_off(a, b)).fmax(ma.off).fmax(mb.off)
    if middle_off(c, d) > allowed || m1.off > allowed || m2.off > allowed {
      continue
    }
    budget -= 1
    known[t1] = Some(m1)
    known[t2] = Some(m2)
    tris[t1] = n1
    tris[t2] = n2
    sides.remove(e)
    sides[side_key(c, d)] = [t1, t2]
    // a-d moves from t2 to t1, b-c from t1 to t2.
    retag(sides, a, d, t2, t1)
    retag(sides, b, c, t1, t2)
    for next in [(a, d), (d, b), (b, c), (c, a)] {
      let key = side_key(next.0, next.1)
      if is_inner(sides, key) {
        queue.push(key)
      }
    }
  }
}
