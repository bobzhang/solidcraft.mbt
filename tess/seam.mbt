// `solidcore-tess/src/mesher/seam.rs`: faces on a closed surface whose boundary winds around
// it: a cylinder face bounded by two circles and no seam edge. It is cut along a parameter line
// (the seam it never had) into one period: every loop, and every copy of it a whole number of
// periods along, is clipped to the strip between the line and its next copy, and the parts of
// the two lines inside the face join the pieces into closed loops. Both lines are one curve on
// the surface, so their nodes are made once and shared.

///|
/// One loop of a face: parameters (unwrapped along the loop) and the 3D node each
/// stands for.
priv struct UvLoop {
  uv : Array[@values.Vec2]
  pts : Array[@values.Vec3]
}

///|
/// Most loop copies one face may be clipped into.
const MAX_COPIES : Double = 2048.0

///|
/// Most nodes a cut line may get between two crossings.
const MAX_SEAM_NODES : Int32 = 4096

///|
/// How far the loop drifts along `d` going once around it: zero unless it winds
/// around the surface.
fn UvLoop::drift(self : UvLoop, d : Int32, per : Double) -> Double {
  let n = self.uv.length()
  if n == 0 {
    return 0.0
  }
  let first = comp(self.uv[0], d)
  let last = comp(self.uv[n - 1], d)
  let close = unwrap_near(first, last, Some(per)) - last
  last - first + close
}

///|
/// Whether any loop winds around the closed direction `d`.
fn loops_wind(loops : Array[UvLoop], d : Int32, per : Double) -> Bool {
  loops.iter().any(l => l.drift(d, per).abs() > per * 0.5)
}

///|
/// Where the boundary crosses a cut line: its place along the line, its 3D point,
/// whether the face lies above it, the piece, and whether the piece starts there.
priv struct Crossing {
  mut y : Double
  mut p : @values.Vec3
  above : Bool
  piece : Int32
  start : Bool
}

///|
fn swapped(q : @values.Vec2) -> @values.Vec2 {
  { x: q.y, y: q.x, }
}

///|
/// Cut a face whose loops wind around direction `d` (period `per`) into one
/// period. The face lies left of its loops in (u, v). `None` when the loops
/// can't be cut cleanly.
fn cut_loops(
  s : EvalSurface,
  loops : Array[UvLoop],
  d : Int32,
  per : Double,
  rules : Rules,
  h : Double,
) -> Array[UvLoop]? {
  if !(per > 0.0 && per.is_finite()) || loops.is_empty() {
    return None
  }
  // Work in (x, y) with x along the closed direction; swapping (u, v) mirrors the
  // plane, so the loops are reversed to keep the face on their left.
  let swap = d == 1
  let turned : (UvLoop) -> UvLoop = l => {
    if swap {
      { uv: l.uv.map(swapped).rev(), pts: l.pts.rev(), }
    } else {
      l
    }
  }
  let flat = loops.map(turned)
  guard cut_position(flat, per) is Some(x0) else { return None }
  let x1 = x0 + per
  let closed : Array[UvLoop] = []
  let pieces : Array[UvLoop] = []
  let inside = (q : @values.Vec2) => q.x > x0 && q.x < x1
  for l in flat {
    let n = l.uv.length()
    if n < 2 || l.pts.length() != n {
      return None
    }
    let w = l.drift(0, per)
    let (lo, hi) = ParamBox::of(l.uv).u
    if !(lo.is_finite() && hi.is_finite()) {
      return None
    }
    if w.abs() <= per * 0.5 {
      // A closed loop: each copy along x that reaches into the strip.
      let k0 = ((x0 - hi) / per).floor()
      let k1 = ((x1 - lo) / per).ceil()
      if !(k1 - k0 <= MAX_COPIES) {
        return None
      }
      for k in k0.to_int()..<(k1.to_int() + 1) {
        let shift = per * k.to_double()
        let uv = l.uv.map(q => @values.Vec2::{ x: q.x + shift, y: q.y, })
        if uv.iter().all(inside) {
          closed.push({ uv, pts: l.pts.copy(), })
        } else if uv.iter().any(inside) || jumps_over(uv, x0, x1) {
          // Start at a node outside the strip, so every run inside is whole.
          guard uv.search_by(q => !inside(q)) is Some(start) else {
            return None
          }
          let path = Array::makei(n + 1, i => uv[(start + i) % n])
          let pts = Array::makei(n + 1, i => l.pts[(start + i) % n])
          clip_path(path, pts, x0, x1, pieces)
        }
      }
    } else {
      // A loop winding around: the endless path it repeats along, over enough
      // turns to start and end outside the strip.
      if round(w / per).abs() != 1.0 || !((hi - lo) / per <= MAX_COPIES - 3.0) {
        return None
      }
      let (ja, jb) = if w > 0.0 {
        (((x0 - hi) / w).floor() - 1.0, ((x1 - lo) / w).ceil() + 1.0)
      } else {
        (((x1 - lo) / w).floor() - 1.0, ((x0 - hi) / w).ceil() + 1.0)
      }
      if !(jb - ja <= MAX_COPIES) {
        return None
      }
      let path = []
      let pts = []
      for j in ja.to_int()..<(jb.to_int() + 1) {
        let shift = w * j.to_double()
        for i, q in l.uv {
          path.push(@values.Vec2::{ x: q.x + shift, y: q.y, })
          pts.push(l.pts[i])
        }
      }
      if path.is_empty() || inside(path[0]) || inside(path[path.length() - 1]) {
        return None
      }
      clip_path(path, pts, x0, x1, pieces)
    }
  }
  // The crossings on each line, sorted along it; both lines must see the same.
  let left : Array[Crossing] = []
  let right : Array[Crossing] = []
  for i, p in pieces {
    let last = p.uv.length() - 1
    if last < 1 {
      return None
    }
    let a = p.uv[0]
    let b = p.uv[last]
    // Entering through the left line (moving +x): the face is above; through the
    // right line: below. Leaving through the left: below; the right: above.
    let enter : Crossing = {
      y: a.y,
      p: p.pts[0],
      above: a.x == x0,
      piece: i,
      start: true,
    }
    let leave : Crossing = {
      y: b.y,
      p: p.pts[last],
      above: b.x == x1,
      piece: i,
      start: false,
    }
    (if a.x == x0 { left } else { right }).push(enter)
    (if b.x == x0 { left } else { right }).push(leave)
  }
  stable_sort(left, (a, b) => total_cmp(a.y, b.y))
  stable_sort(right, (a, b) => total_cmp(a.y, b.y))
  if left.length() != right.length() || left.length() % 2 != 0 {
    return None
  }
  let mut scale = 1.0
  for l in loops {
    for q in l.uv {
      scale = scale.fmax(q.x.abs()).fmax(q.y.abs())
    }
  }
  for i, a in left {
    let b = right[i]
    if a.above != b.above || (a.y - b.y).abs() > 1.0e-7 * scale {
      return None
    }
    // The same crossing on both lines is one point.
    b.y = a.y
    b.p = a.p
  }
  for line in [left, right] {
    for c in line {
      let p = pieces[c.piece]
      let k = if c.start { 0 } else { p.uv.length() - 1 }
      p.uv[k] = { x: p.uv[k].x, y: c.y, }
      p.pts[k] = c.p
    }
  }
  // Inside the face along each line: from a crossing with the face above to the
  // next one up. Each piece's next, and the nodes on the way there.
  let next : Array[(Int32, UvLoop)?] = Array::make(pieces.length(), None)
  for k in 0..<(left.length() / 2) {
    let la = left[2 * k]
    let lb = left[2 * k + 1]
    let ra = right[2 * k]
    let rb = right[2 * k + 1]
    if !(la.above && !lb.above) ||
      lb.start ||
      !la.start ||
      ra.start ||
      !rb.start {
      return None
    }
    // Nodes strictly between, made once for both lines.
    let inner = seam_nodes(s, swap, x0, la.y, lb.y, rules, h)
    let pts = inner.map(n => n.1)
    // Left line, downwards; right line, upwards.
    let down : UvLoop = {
      uv: inner.map(n => @values.Vec2::{ x: x0, y: n.0, }).rev(),
      pts: pts.rev(),
    }
    let up : UvLoop = {
      uv: inner.map(n => @values.Vec2::{ x: x1, y: n.0, }),
      pts,
    }
    if !(next[lb.piece] is None) {
      return None
    }
    next[lb.piece] = Some((la.piece, down))
    if !(next[ra.piece] is None) {
      return None
    }
    next[ra.piece] = Some((rb.piece, up))
  }
  // Chain pieces through the links into closed loops.
  let used = Array::make(pieces.length(), false)
  for start in 0..<pieces.length() {
    if used[start] {
      continue
    }
    let out : UvLoop = { uv: [], pts: [], }
    let mut at = start
    while !used[at] {
      used[at] = true
      out.uv.append(pieces[at].uv)
      out.pts.append(pieces[at].pts)
      guard next[at] is Some((to, via)) else { return None }
      out.uv.append(via.uv)
      out.pts.append(via.pts)
      at = to
    }
    if at != start {
      return None
    }
    closed.push(out)
  }
  // Back to (u, v). The face must come out with positive area.
  let out = closed.map(turned)
  let area = out.fold(init=0.0, (a, l) => a + polygon_area2(l.uv))
  if area > 0.0 {
    Some(out)
  } else {
    None
  }
}

///|
/// Twice the signed area of a parameter polygon.
fn polygon_area2(uv : Array[@values.Vec2]) -> Double {
  let n = uv.length()
  let mut sum = 0.0
  for k in 0..<n {
    let a = uv[k]
    let b = uv[(k + 1) % n]
    sum += a.x * b.y - b.x * a.y
  }
  sum
}

///|
/// Where to cut: the middle of the widest gap between the loops' nodes around the
/// period.
fn cut_position(loops : Array[UvLoop], per : Double) -> Double? {
  let xs = []
  for l in loops {
    for q in l.uv {
      let r = q.x % per
      xs.push(if r < 0.0 { r + per } else { r })
    }
  }
  if xs.is_empty() {
    return None
  }
  xs.sort_by(total_cmp)
  let mut best = 0.0
  let mut widest = 0.0
  for i, x in xs {
    let next = if i + 1 < xs.length() { xs[i + 1] } else { xs[0] + per }
    if next - x > widest {
      best = 0.5 * (x + next)
      widest = next - x
    }
  }
  if widest > 0.0 {
    Some(best)
  } else {
    None
  }
}

///|
/// Whether a path jumps over the strip in one segment.
fn jumps_over(uv : Array[@values.Vec2], x0 : Double, x1 : Double) -> Bool {
  for i in 0..<(uv.length() - 1) {
    let a = uv[i].x
    let b = uv[i + 1].x
    if (a <= x0 && b >= x1) || (b <= x0 && a >= x1) {
      return true
    }
  }
  false
}

///|
/// The runs of an open path (starting and ending outside the strip) inside the
/// strip, each from the point where it enters to the one where it leaves. The
/// crossing points lie on the boundary's own straight 3D segments.
fn clip_path(
  path : Array[@values.Vec2],
  pts : Array[@values.Vec3],
  x0 : Double,
  x1 : Double,
  out : Array[UvLoop],
) -> Unit {
  let mut cur : UvLoop? = None
  for i in 0..<(path.length() - 1) {
    let a = path[i]
    let b = path[i + 1]
    let pa = pts[i]
    let pb = pts[i + 1]
    // Lines crossed by this segment, in order along it.
    let hits = [x0, x1].filter(x => (a.x - x) * (b.x - x) < 0.0)
    if b.x < a.x {
      hits.rev_in_place()
    }
    for x in hits {
      let t = ((x - a.x) / (b.x - a.x)).within(0.0, 1.0)
      let q : @values.Vec2 = { x, y: a.y + (b.y - a.y) * t, }
      let p = pa + (pb - pa).scale(t)
      match cur {
        Some(piece) => {
          piece.uv.push(q)
          piece.pts.push(p)
          out.push(piece)
          cur = None
        }
        None => cur = Some({ uv: [q], pts: [p], })
      }
    }
    if b.x > x0 && b.x < x1 && cur is Some(piece) {
      piece.uv.push(b)
      piece.pts.push(pb)
    }
  }
}

///|
/// Nodes along the cut line between two crossings (`y0` < `y1`, ends excluded):
/// within the tolerance, the side length and the facet angle of the surface along
/// the line.
fn seam_nodes(
  s : EvalSurface,
  swap : Bool,
  x : Double,
  y0 : Double,
  y1 : Double,
  rules : Rules,
  h : Double,
) -> Array[(Double, @values.Vec3)] {
  let uv = (y : Double) => {
    let q : @values.Vec2 = { x, y, }
    if swap {
      swapped(q)
    } else {
      q
    }
  }
  let ys = [y0, y1]
  let mut i = 0
  while i + 1 < ys.length() {
    let a = ys[i]
    let b = ys[i + 1]
    if ys.length() < MAX_SEAM_NODES &&
      !fine_between(s, rules, h, uv(a), uv(b)) &&
      b - a > 1.0e-12 * (1.0 + a.abs()) {
      ys.insert(i + 1, 0.5 * (a + b))
    } else {
      i += 1
    }
  }
  let out = []
  for k in 1..<(ys.length() - 1) {
    if s.point(uv(ys[k])) is Some(p) {
      out.push((ys[k], p))
    }
  }
  out
}
