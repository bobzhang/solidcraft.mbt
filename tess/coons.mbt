// `solidcore-tess/src/mesher/coons.rs`: structured meshing of a four-cornered face whose sides
// are not parameter lines (a fillet strip with mitred ends, the wall of a cross hole): a
// transfinite (Coons) blend of the four sides gives an interior grid in (u, v), joined to the
// shared edge nodes by zipped strips. A blend that folds (a strongly non-convex boundary) is
// refused, and the face goes to the constrained Delaunay path.

///|
/// Smallest turn (radians) of the boundary at a corner, in the tolerance metric.
const CORNER_TURN : Double = 0.6

///|
/// Most segments a patch's own level gives one direction.
const MAX_LEVEL : Int32 = 4096

///|
/// Most corner candidates `coons_best` chooses four from (8 choose 4 = 70 blends at
/// most).
const MAX_CANDIDATES : Int32 = 8

///|
/// The points a layout adds and its triangles.
type Layout = (Array[@values.Vec2], Array[Triangle])

///|
/// One side: boundary vertex indices from one corner to the next, with each node's
/// position along the side (0 to 1, by length in 3D).
priv struct CoonsSide {
  nodes : Array[Int32]
  at : Array[Double]
  /// Its length in 3D (mm).
  len : Double
}

///|
/// Every node where the loop turns more than `CORNER_TURN` in (u, v) scaled by `scale`
/// (or meets a pole copy), in loop order.
fn corner_candidates(
  uv : Array[@values.Vec2],
  scale : @values.Vec2,
) -> Array[Int32] {
  let n = uv.length()
  let found = []
  if n < 4 {
    return found
  }
  for i in 0..<n {
    let a = uv[(i + n - 1) % n]
    let b = uv[i]
    let c = uv[(i + 1) % n]
    let x0 = b.x * scale.x - a.x * scale.x
    let y0 = b.y * scale.y - a.y * scale.y
    let x1 = c.x * scale.x - b.x * scale.x
    let y1 = c.y * scale.y - b.y * scale.y
    // Two copies of a pole meet with no length between them: that is a corner.
    if @det.hypot(x0, y0) == 0.0 || @det.hypot(x1, y1) == 0.0 {
      found.push(i)
      continue
    }
    if @det.atan2(x0 * y1 - y0 * x1, x0 * x1 + y0 * y1).abs() > CORNER_TURN {
      found.push(i)
    }
  }
  found
}

///|
/// Like `coons` for a loop with more than four corners (a patch of a trimmed face with a
/// corner cut off, the wing of a butterfly around a hole): every choice of four of its
/// corners is blended, and the one whose smallest triangle angle (in the metric `scale`) is
/// largest wins. Its other corners lie on sides. `None` if no choice gives a blend that does
/// not fold.
fn coons_best(
  uv : Array[@values.Vec2],
  fixed : Array[@values.Vec3],
  scale : @values.Vec2,
  max_points : Int32,
  h : Double,
) -> Layout? {
  let c = corner_candidates(uv, scale)
  let k = c.length()
  if k < 4 || k > MAX_CANDIDATES {
    return None
  }
  let mut best : (Double, Layout)? = None
  for a in 0..<k {
    for b in (a + 1)..<k {
      for d in (b + 1)..<k {
        for e in (d + 1)..<k {
          let pick = (c[a], c[b], c[d], c[e])
          guard coons_at(uv, fixed, pick, max_points, h, None) is Some(r) else {
            continue
          }
          let q = min_angle(uv, r, scale)
          let better = match best {
            Some((most, _)) => q > most
            None => true
          }
          if better {
            best = Some((q, r))
          }
        }
      }
    }
  }
  match best {
    Some((_, r)) => Some(r)
    None => None
  }
}

///|
/// Smallest corner angle (radians) of the triangles, in the metric.
fn min_angle(
  uv : Array[@values.Vec2],
  r : Layout,
  scale : @values.Vec2,
) -> Double {
  let n = uv.length()
  let at = (i : Int32) => {
    let q = if i < n { uv[i] } else { r.0[i - n] }
    @values.Vec2::{ x: q.x * scale.x, y: q.y * scale.y, }
  }
  let mut worst = PI
  for t in r.1 {
    let a = at(t.0)
    let b = at(t.1)
    let c = at(t.2)
    for corner in [(a, b, c), (b, c, a), (c, a, b)] {
      let u = corner.1 - corner.0
      let v = corner.2 - corner.0
      worst = worst.fmin(@det.atan2(u.cross(v).abs(), u.dot(v)))
    }
  }
  worst
}

///|
fn coons_side(
  fixed : Array[@values.Vec3],
  n : Int32,
  from : Int32,
  to : Int32,
) -> CoonsSide? {
  let len = (to + n - from) % n
  if len == 0 {
    return None
  }
  let nodes = Array::makei(len + 1, k => (from + k) % n)
  let at = [0.0]
  let mut total = 0.0
  for k in 0..<len {
    total += fixed[nodes[k]].dist(fixed[nodes[k + 1]])
    at.push(total)
  }
  if !(total > 0.0) {
    // A pole side: evenly along it.
    let m = len.to_double()
    return Some({
      nodes,
      at: Array::makei(len + 1, k => k.to_double() / m),
      len: 0.0,
    })
  }
  Some({ nodes, at: at.map(x => x / total), len: total, })
}

///|
/// The point of a side at position `s` (0 to 1), linear between its nodes.
fn CoonsSide::along(
  self : CoonsSide,
  uv : Array[@values.Vec2],
  s : Double,
) -> @values.Vec2 {
  let k = count_below(self.at, s).max(1).min((self.at.length() - 1).max(1))
  let a0 = self.at[k - 1]
  let a1 = self.at[k]
  let p = uv[self.nodes[k - 1]]
  let q = uv[self.nodes[k]]
  let f = if a1 > a0 { ((s - a0) / (a1 - a0)).within(0.0, 1.0) } else { 0.0 }
  { x: p.x + (q.x - p.x) * f, y: p.y + (q.y - p.y) * f, }
}

///|
/// The side run the other way.
fn CoonsSide::reversed(self : CoonsSide) -> CoonsSide {
  {
    nodes: self.nodes.rev(),
    at: self.at.rev().map(x => 1.0 - x),
    len: self.len,
  }
}

///|
/// Interior line positions for a pair of opposite sides: the sides' own when they have
/// as many nodes as each other (so the grid meets both node for node); else evenly at the
/// inner level a GPU tessellator takes, the larger of the two sides' (outer) levels, and
/// never coarser than the size rules ask (the sides' mean length over the target side `h`).
/// The denser side then meets the grid node for node and the sparser one steps down to it
/// through its ring.
fn coons_lines(a : CoonsSide, b : CoonsSide, h : Double) -> Array[Double] {
  if a.at.length() == b.at.length() && a.at.length() > 2 {
    return Array::makei(a.at.length() - 2, i => {
      0.5 * (a.at[i + 1] + b.at[i + 1])
    })
  }
  let size = if h > 0.0 { (0.5 * (a.len + b.len) / h).ceil() } else { 1.0 }
  let outer = a.at.length().max(b.at.length()) - 1
  let n = if size.is_finite() {
    size.fmin(MAX_LEVEL.to_double()).to_int().max(outer)
  } else {
    outer.max(1)
  }
  let n = n.max(2).min(MAX_LEVEL)
  Array::makei(n - 1, i => (i + 1).to_double() / n.to_double())
}

///|
/// Triangulate the loop `uv` (with its fixed 3D nodes) as a Coons patch: boundary
/// vertices keep their indices, the interior grid follows. Triangles counter-clockwise in
/// (u, v). `None` unless the loop has exactly four corners.
///
/// `fine(a, b)`: whether the surface between two parameter points needs no point between
/// them. Given for a whole face, whose sides are its edges' nodes: where its grid converges
/// (towards a pole) the interior can need more lines than the sides carry, and the lines are
/// split there. A motorcycle patch passes `None`: its sides are cuts seeded at the face's
/// global seed.
fn coons(
  uv : Array[@values.Vec2],
  fixed : Array[@values.Vec3],
  scale : @values.Vec2,
  max_points : Int32,
  h : Double,
  fine : ((@values.Vec2, @values.Vec2) -> Bool)?,
) -> Layout? {
  guard corner_candidates(uv, scale) is [a, b, c, d] else { return None }
  coons_at(uv, fixed, (a, b, c, d), max_points, h, fine)
}

///|
/// `coons` with the four corners given (loop indices, in loop order).
fn coons_at(
  uv : Array[@values.Vec2],
  fixed : Array[@values.Vec3],
  pick : (Int32, Int32, Int32, Int32),
  max_points : Int32,
  h : Double,
  fine : ((@values.Vec2, @values.Vec2) -> Bool)?,
) -> Layout? {
  let n = uv.length()
  let (c0, c1, c2, c3) = pick
  // Sides in loop order; the bottom (0) and right (1) run with the loop, the top (2) and
  // left (3) against it, so s and t both run from corner c0.
  guard coons_side(fixed, n, c0, c1) is Some(bottom) &&
    coons_side(fixed, n, c1, c2) is Some(right) &&
    coons_side(fixed, n, c2, c3) is Some(top) &&
    coons_side(fixed, n, c3, c0) is Some(left) else {
    return None
  }
  let top = top.reversed()
  let left = left.reversed()
  let p00 = uv[c0]
  let p10 = uv[c1]
  let p11 = uv[c2]
  let p01 = uv[c3]
  // The blend at (s, t): the sides' points, less the corners counted twice.
  let at = (s : Double, t : Double) => {
    let b = bottom.along(uv, s)
    let tp = top.along(uv, s)
    let l = left.along(uv, t)
    let r = right.along(uv, t)
    let blend = (d : Int32) => {
      (1.0 - t) * comp(b, d) +
      t * comp(tp, d) +
      (1.0 - s) * comp(l, d) +
      s * comp(r, d) -
      (
        (1.0 - s) * (1.0 - t) * comp(p00, d) +
        s * (1.0 - t) * comp(p10, d) +
        (1.0 - s) * t * comp(p01, d) +
        s * t * comp(p11, d)
      )
    }
    @values.Vec2::{ x: blend(0), y: blend(1), }
  }
  // The lines come from the sides' seeds (see `coons_lines`): every side is seeded at the
  // face's global seed, which the size rules set for the whole surface, so the interior
  // needs no finer spacing than its sides.
  let mut ss = coons_lines(bottom, top, h)
  let mut ts = coons_lines(left, right, h)
  if fine is Some(fine) {
    ss = split_lines(ss, max_points, (a, b, x) => fine(at(a, x), at(b, x)))
    ts = split_lines(ts, max_points, (a, b, x) => fine(at(x, a), at(x, b)))
  }
  let ns = ss.length()
  let nt = ts.length()
  if ns == 0 || nt == 0 || ns.to_int64() * nt.to_int64() > max_points.to_int64() {
    return None
  }
  let out = uv.copy()
  for t in ts {
    for s in ss {
      out.push(at(s, t))
    }
  }
  let g = (i : Int32, j : Int32) => n + j * ns + i
  let tris : Array[Triangle] = []
  for j in 0..<(nt - 1) {
    for i in 0..<(ns - 1) {
      tris.push((g(i, j), g(i + 1, j), g(i + 1, j + 1)))
      tris.push((g(i, j), g(i + 1, j + 1), g(i, j + 1)))
    }
  }
  // Strips: each side against its grid row or column, by position along the side. In
  // (s, t) the bottom and right strips come out counter-clockwise, the top and left
  // clockwise. Where a side's segments and its grid row's differ, a transition row steps
  // between them halfway to the first grid line (its segments the two counts' geometric
  // mean), each zipped to it, with one triangle at each end closing it against the corner.
  let s_first = ss[0]
  let s_last = ss[ns - 1]
  let t_first = ts[0]
  let t_last = ts[nt - 1]
  for k in 0..<4 {
    // Each side: its grid row, the row's positions, the orientation, where the transition
    // row runs, and the point at a position along it. The row lies halfway between the
    // side and the grid row; its ends lie halfway between the diagonal from the corner to
    // the grid row's end and that end, so they are strictly inside the side's own ring.
    let flip = k >= 2
    let side = [bottom, right, top, left][k]
    let across = k % 2 == 0
    let inner = match k {
      0 => Array::makei(ns, i => g(i, 0))
      1 => Array::makei(nt, j => g(ns - 1, j))
      2 => Array::makei(ns, i => g(i, nt - 1))
      _ => Array::makei(nt, j => g(0, j))
    }
    let inner_at = if across { ss } else { ts }
    let (first, last) = if across {
      (s_first, s_last)
    } else {
      (t_first, t_last)
    }
    let x0 = 0.75 * first
    let x1 = 1.0 - 0.75 * (1.0 - last)
    let outer_segs = side.nodes.length() - 1
    let inner_segs = inner.length() + 1
    let mean = round((outer_segs.to_double() * inner_segs.to_double()).sqrt()).to_int()
    if mean == outer_segs || mean == inner_segs || mean < 2 {
      zip_side(side.nodes, side.at, inner, inner_at, flip, tris)
      continue
    }
    let count = mean - 1
    let at_t = Array::makei(count, j => {
      if count > 1 {
        x0 + (x1 - x0) * j.to_double() / (count - 1).to_double()
      } else {
        0.5 * (x0 + x1)
      }
    })
    let mid = []
    for x in at_t {
      let (sx, tx) = match k {
        0 => (x, 0.5 * t_first)
        1 => (0.5 * (1.0 + s_last), x)
        2 => (x, 0.5 * (1.0 + t_last))
        _ => (0.5 * s_first, x)
      }
      mid.push(out.length())
      out.push(at(sx, tx))
    }
    zip_side(side.nodes, side.at, mid, at_t, flip, tris)
    zip_side(mid, at_t, inner, inner_at, flip, tris)
    // The two end triangles: corner, transition end, grid end, turned like the zips' (in
    // (s, t) the first runs with them and the last against). Never turned to fit the
    // blend: a blend that folds there leaves one inverted, and the patch is refused below.
    for
      t in [
        (side.nodes[0], mid[0], inner[0]),
        (side.nodes[outer_segs], inner[inner.length() - 1], mid[count - 1]),
      ] {
      tris.push(if flip { (t.0, t.2, t.1) } else { t })
    }
  }
  // The (s, t) square maps to (u, v) keeping or reversing orientation, with the loop: all
  // triangles must share one sign, which is then made counter-clockwise.
  let sign = if twice_area(out, tris[0]) > 0.0 { 1.0 } else { -1.0 }
  for t in tris {
    if !(twice_area(out, t) * sign > 0.0) {
      return None
    }
  }
  let tris = if sign < 0.0 { tris.map(t => (t.0, t.2, t.1)) } else { tris }
  Some((out[n:].to_owned(), tris))
}

///|
/// Interior lines (strictly between 0 and 1) with every interval, ends included, split
/// while `fine(a, b, x)` fails at some position `x` across (or the lines reach `max`).
fn split_lines(
  lines : Array[Double],
  max : Int32,
  fine : (Double, Double, Double) -> Bool,
) -> Array[Double] {
  let across = [0.0, 0.25, 0.5, 0.75, 1.0]
  let all = [0.0, ..lines, 1.0]
  let out = [0.0]
  let stack = []
  for i = all.length() - 1; i > 0; i = i - 1 {
    stack.push((all[i - 1], all[i], 0))
  }
  while stack.pop() is Some((a, b, depth)) {
    if depth >= 16 ||
      out.length() + stack.length() >= max ||
      across.all(x => fine(a, b, x)) {
      out.push(b)
    } else {
      let m = 0.5 * (a + b)
      stack.push((m, b, depth + 1))
      stack.push((a, m, depth + 1))
    }
  }
  out.filter(x => x > 0.0 && x < 1.0)
}

///|
/// Join a side (its nodes at positions `oat`) to a grid row at positions `inner_at`.
fn zip_side(
  outer : Array[Int32],
  oat : Array[Double],
  inner : Array[Int32],
  inner_at : Array[Double],
  flip : Bool,
  tris : Array[Triangle],
) -> Unit {
  let push = (a : Int32, b : Int32, c : Int32) => {
    tris.push(if flip { (a, c, b) } else { (a, b, c) })
  }
  let mut a = 0
  let mut b = 0
  while a + 1 < outer.length() || b + 1 < inner.length() {
    let advance_outer = if a + 1 >= outer.length() {
      false
    } else if b + 1 >= inner.length() {
      true
    } else {
      oat[a + 1] <= inner_at[b + 1]
    }
    if advance_outer {
      push(outer[a], outer[a + 1], inner[b])
      a += 1
    } else {
      push(outer[a], inner[b + 1], inner[b])
      b += 1
    }
  }
}
