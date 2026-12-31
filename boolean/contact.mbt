// Not a port (see error.mbt): every branch in which a rational patch crosses a surface that
// has an equation. The equation over the patch is a polynomial in Bernstein form; the patch is
// halved until each cell is certainly clear of the surface, or certainly holds no closed
// branch, so that every branch in it runs out over the cell's sides, where it is found. What
// stays undecided holds a point where the two touch.

///|
/// A point of `a` where its normal is `b`'s too, `b`'s distance there, and how that distance
/// grows about it: `½ (q0 x² + 2 q1 x y + q2 y²)` along the unit tangents `x` and `y`.
priv struct Contact {
  p : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  off : Double
  q0 : Double
  q1 : Double
  q2 : Double
}

///|
/// How the distance from `b` grows along the unit tangents of `a` at a point of both.
fn growth(
  a : Srf,
  b : Srf,
  p : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> (Double, Double, Double) {
  let k = a.grad(p).dot(b.grad(p))
  let by = (d : @values.Vec3) => b.bend(p, d) - k * a.bend(p, d)
  let (q0, q2) = (by(x), by(y))
  (q0, 0.5 * (by(x + y) - q0 - q2), q2)
}

///|
/// The contact Newton's method finds from `p`; `None` where it doesn't settle within `reach`.
fn contact_from(
  a : Srf,
  b : Srf,
  start : @values.Vec3,
  reach : Double,
) -> Contact? {
  let mut p = start
  for _ in 0..<40 {
    for _ in 0..<2 {
      p = along(p, -a.dist(p), a.grad(p))
    }
    let n = a.grad(p)
    let x = unit_or_z(n.any_perp())
    let y = n.cross(x)
    let g = b.grad(p)
    let (gx, gy) = (g.dot(x), g.dot(y))
    let (q0, q1, q2) = growth(a, b, p, x, y)
    let det = q0 * q2 - q1 * q1
    let size = q0.abs() + q1.abs() + q2.abs()
    if gx.abs() + gy.abs() < 1.0e-11 {
      return Some({ p, x, y, off: b.dist(p), q0, q1, q2, })
    }
    if !(det.abs() > 1.0e-14 * size * size) {
      return None
    }
    let u = -(gx * q2 - gy * q1) / det
    let v = -(q0 * gy - q1 * gx) / det
    let step = @det.hypot(u, v)
    let f = if step > 0.5 * reach { 0.5 * reach / step } else { 1.0 }
    p = along(along(p, u * f, x), v * f, y)
    if !(p.dist(start) <= reach) {
      return None
    }
    if step < 1.0e-13 * (1.0 + p.len()) {
      return Some({ p, x, y, off: b.dist(p), q0, q1, q2, })
    }
  }
  None
}

///|
/// Whether the distance grows one way and falls another there (1), or the same every way
/// (-1), or stays along some line (0).
fn Contact::kind(self : Contact) -> Int32 {
  let disc = self.q1 * self.q1 - self.q0 * self.q2
  let size = dmax(self.q0.abs(), dmax(self.q1.abs(), self.q2.abs()))
  if disc > 1.0e-7 * size * size {
    1
  } else if disc < -1.0e-7 * size * size {
    -1
  } else {
    0
  }
}

///|
/// Whether the crossing about a contact is as good as one that crosses itself: its two
/// branches come so near each other that the surfaces' normals are one there. Else they are
/// two, each of which can be traced.
fn Contact::crosses(self : Contact) -> Bool {
  if self.kind() != 1 {
    return false
  }
  let mean = 0.5 * (self.q0 + self.q2)
  let r = @det.hypot(0.5 * (self.q0 - self.q2), self.q1)
  let least = dmin((mean + r).abs(), (mean - r).abs())
  (2.0 * self.off.abs() * least).sqrt() < 2.0e-4
}

///|
/// The point where the intersection crosses itself, with the ways it leaves by.
fn Contact::node(self : Contact) -> Node {
  // q = mean + r cos(2(t - t0))
  let mean = 0.5 * (self.q0 + self.q2)
  let half = 0.5 * (self.q0 - self.q2)
  let r = @det.hypot(half, self.q1)
  let t0 = 0.5 * @det.atan2(self.q1, half)
  let dt = 0.5 * @det.acos(clamp(-mean / r, -1.0, 1.0))
  {
    p: self.p,
    ways: [t0 + dt, t0 - dt, t0 + dt + PI, t0 - dt + PI].map(t => {
      let (s, c) = @det.sin_cos(t)
      along(self.x.scale(c), s, self.y)
    }),
    stub: None,
  }
}

///|
/// A cell of a patch, with the other surface's equation over it.
priv struct Cell {
  at : Coords
  f : Bern
}

///|
fn Coords::halves(self : Coords, second : Bool) -> (Coords, Coords) {
  let (x, y) = (self.x.halves(second), self.y.halves(second))
  let (z, w) = (self.z.halves(second), self.w.halves(second))
  ({ x: x.0, y: y.0, z: z.0, w: w.0, }, { x: x.1, y: y.1, z: z.1, w: w.1, })
}

///|
fn Coords::point(self : Coords, i : Int32) -> @values.Vec3 {
  let w = self.w.c[i]
  @values.vec3(self.x.c[i] / w, self.y.c[i] / w, self.z.c[i] / w)
}

///|
fn Coords::box(self : Coords) -> Box {
  let b = Box::new()
  for i in 0..<self.w.c.length() {
    b.add(self.point(i))
  }
  b
}

///|
/// The length of the net each way, at most.
fn Coords::spans(self : Coords) -> (Double, Double) {
  let n = self.x.dv + 1
  let mut u = 0.0
  let mut v = 0.0
  for j in 0..<n {
    let mut l = 0.0
    for i in 0..<self.x.du {
      l += self.point(i * n + j).dist(self.point((i + 1) * n + j))
    }
    u = dmax(l, u)
  }
  for i in 0..<(self.x.du + 1) {
    let mut l = 0.0
    for j in 0..<self.x.dv {
      l += self.point(i * n + j).dist(self.point(i * n + j + 1))
    }
    v = dmax(l, v)
  }
  (u, v)
}

///|
/// The point at parameter `t` of a side.
fn Coords::on_side(
  self : Coords,
  second : Bool,
  high : Bool,
  t : Double,
) -> @values.Vec3 {
  let at = (b : Bern) => b.side(second, high).value(t)
  let w = at(self.w)
  @values.vec3(at(self.x) / w, at(self.y) / w, at(self.z) / w)
}

///|
/// What a search found: points on every branch, points where the crossing crosses itself,
/// and how far past the region the points may lie.
priv struct Found {
  seeds : Array[@values.Vec3]
  nodes : Array[Node]
  past : Double
  /// Where a net touches the other surface along lines between its patches.
  rims : Array[Rim]
  /// The balls about points where two curves run side by side, which the nodes tell in full.
  forks : Array[(@values.Vec3, Double)]
}

///|
/// A stretch of a line of a net, at `at` in its first parameter (or its second), along which
/// another surface touches it, and the side that surface is left on.
priv struct Rim {
  second : Bool
  at : Double
  lo : Double
  hi : Double
  sign : Int32
}

///|
/// The least the surface's equation (`Srf::equation`) grows by for a length off it, at
/// weights of at least `w`; `None` for those not asked.
fn Srf::steep(self : Srf, w : Double) -> Double? {
  match self {
    Plane(..) => Some(w)
    Cylinder(_, r~) | Sphere(_, r~) => Some(r * w * w)
    Torus(_, big~, r~) => Some(4.0 * big * (big - r) * r * w * w * w * w)
    _ => None
  }
}

///|
/// The stretches joined, one for each line; a line is refused from whose two sides the other
/// surface is left to different ones.
fn joined_rims(rims : Array[Rim], w : Net) -> Array[Rim] raise BooleanError {
  let (du, dv) = (w.hi.x - w.lo.x, w.hi.y - w.lo.y)
  let rims = rims.map(r => {
    // (a closed net's seam is one line)
    let (turn, lo, hi) = if r.second {
      (w.turn.y, w.lo.y, w.hi.y)
    } else {
      (w.turn.x, w.lo.x, w.hi.x)
    }
    if turn > 4.0 && r.at >= hi - 1.0e-9 * (hi - lo) {
      { ..r, at: lo, }
    } else {
      r
    }
  })
  stable_sort(rims, (a, b) => {
    if a.second != b.second {
      if a.second {
        1
      } else {
        -1
      }
    } else if (a.at - b.at).abs() > 1.0e-9 * (if a.second { dv } else { du }) {
      a.at.compare(b.at)
    } else {
      a.lo.compare(b.lo)
    }
  })
  let out : Array[Rim] = []
  for r in rims {
    let slack = 1.0e-9 * dmax(du, dv)
    match out.last() {
      Some(o) if o.second == r.second &&
        (o.at - r.at).abs() <= slack &&
        r.lo <= o.hi + slack => {
        if o.sign != r.sign {
          raise NotCovered(
            "a spline surface that another touches along a line where it goes through it",
          )
        }
        out[out.length() - 1] = { ..o, hi: dmax(o.hi, r.hi), }
      }
      _ => out.push(r)
    }
  }
  out
}

///|
/// Whether nothing is left to find in a small cell that couldn't be decided: it is at a
/// place where the surfaces touch, which joins the nodes when the crossing goes through it.
fn settled(
  a : Srf,
  b : Srf,
  mid : @values.Vec3,
  size : Double,
  small : Double,
  nodes : Array[Node],
  dots : Array[(@values.Vec3, Double)],
  forks : Array[(@values.Vec3, Double)],
  eps : Double,
) -> Bool raise BooleanError {
  // (all of the crossing in such a ball is known)
  if forks.iter().any(f => f.0.dist(mid) + size <= f.1) {
    return true
  }
  if dots.iter().any(d => d.0.dist(mid) <= 1.5 * size) {
    return true
  }
  if nodes.iter().any(n => n.stub is None && n.p.dist(mid) <= 1.5 * size) {
    return true
  }
  if contact_from(a, b, mid, 4.0 * small) is Some(c) &&
    c.off.abs() <= eps &&
    c.p.dist(mid) <= 1.5 * size {
    match c.kind() {
      1 if !c.crosses() => return false
      1 => {
        if !nodes.iter().any(n => n.p.dist(c.p) <= 1.0e-6) {
          nodes.push(c.node())
        }
        return true
      }
      0 => {
        if forks.iter().any(f => f.0.dist(c.p) < 1.0e-6) {
          return false
        }
        guard c.fork(a, b, small, FIT * eps) is Some((l, far)) else {
          raise NotCovered(
            "the \{a.name()} and the \{b.name()} touch along a curve near \{show_point(c.p)}",
          )
        }
        for n in l {
          nodes.push(n)
        }
        forks.push((c.p, far))
        return c.p.dist(mid) + size <= far
      }
      _ =>
        // one point, and the gap grows every way from it: nothing else is near
        if c.off.abs() <= 1.0e-9 {
          let mean = 0.5 * (c.q0 + c.q2)
          let r = @det.hypot(0.5 * (c.q0 - c.q2), c.q1)
          let least = dmax(mean.abs() - r, 1.0e-6)
          dots.push(
            (c.p, 2.0 * (2.0 * dmax(c.off.abs(), 1.0e-13) / least).sqrt()),
          )
          return true
        }
    }
  }
  // (else they touch at a point, or nearly)
  size < 1.0e-6
}

///|
/// Cells a search may look at.
const CELLS : Int32 = 100000

///|
/// Points on every branch of the crossing of `a`, given by its patches, with `b` in the
/// region. `small` is a length over which neither surface turns much. At the points `still`
/// they touch in a way that is known already, out to a distance.
fn search(
  a : Srf,
  patches : Array[Coords],
  b : Srf,
  region : Box,
  small : Double,
  eps : Double,
  still~ : Array[(@values.Vec3, Double)] = [],
) -> Found raise BooleanError {
  let seeds = []
  let nodes : Array[Node] = []
  let dots = []
  let forks = []
  let rims : Array[Rim] = []
  let mut past = 0.0
  let wide = dmax(0.125 * region.diagonal(), 1.0e-3)
  // (a cap's as those of its patches)
  let skin = match a {
    Net(w) => Some(w)
    Cap(w) => Some(w.skin)
    _ => None
  }
  // they touch along a side of the cell and are apart but there
  let rim_of = (cell : Cell) => {
    guard skin is Some(w) &&
      b.steep(cell.at.w.c.fold(init=inf, (m, x) => dmin(x, m))) is Some(k) else {
      return None
    }
    let by = k * FIT * eps
    let side = match cell.f.rim(by) {
      Some(r) => Some(r)
      None => cell.f.rim_to_an_end(1.0e-6 * by)
    }
    guard side is Some((second, high, sign)) else { return None }
    let (f, g) = (
      w.foot(cell.at.on_side(second, high, 0.0)),
      w.foot(cell.at.on_side(second, high, 1.0)),
    )
    if a is Cap(_) && !(second && f.v < 1.0e-9) {
      // (a cap's only on the rim)
      None
    } else if second {
      Some(
        (
          { second, at: f.v, lo: dmin(f.u, g.u), hi: dmax(f.u, g.u), sign, } :
          Rim),
      )
    } else {
      Some({ second, at: f.u, lo: dmin(f.v, g.v), hi: dmax(f.v, g.v), sign, })
    }
  }
  let todo : Array[Cell] = []
  for p in patches {
    if p.box().meets(region, eps) {
      guard b.equation(p) is Some(f) else {
        raise NotCovered("the \{a.name()} meets the \{b.name()}")
      }
      let cell : Cell = { at: p, f, }
      if a is Cap(_) {
        // (past the ends of what they share of the rim they may part at no angle: a crossing
        // that goes on from there is found further off)
        let mut low = cell
        for _ in 0..<8 {
          if rim_of(low) is Some(_) {
            for t in [0.0, 1.0] {
              dots.push((p.on_side(true, false, t), 1.0e-3))
            }
            break
          }
          low = { at: low.at.halves(true).0, f: low.f.halves(true).0, }
        }
      }
      todo.push(cell)
    }
  }
  let mut seen = 0
  while todo.pop() is Some(cell) {
    seen += 1
    if seen > CELLS {
      raise NotCovered(
        "the \{a.name()} and the \{b.name()} touch along a curve, or nearly",
      )
    }
    let most = cell.f.c.fold(init=0.0, (m, x) => dmax(x.abs(), m))
    let tiny = 1.0e-15 * most
    if cell.f.sign(tiny) != 0 {
      continue
    }
    let box = cell.at.box()
    if !box.meets(region, eps) {
      continue
    }
    if rim_of(cell) is Some(r) {
      rims.push(r)
      continue
    }
    let size = box.diagonal()
    if size <= wide {
      let one = (second : Bool) => {
        let s = cell.f.slope(second)
        let mut lo = inf
        let mut hi = -inf
        for x in s.c {
          lo = dmin(x, lo)
          hi = dmax(x, hi)
        }
        // (not nearly: a contact at a corner has a slope of 0 there)
        let least = dmax(tiny, 1.0e-9 * dmax(hi, -lo))
        lo > least || hi < -least
      }
      if one(false) || one(true) {
        past = dmax(size, past)
        for second in [false, true] {
          for high in [false, true] {
            for t in cell.f.side(second, high).roots(1.0e-9) {
              seeds.push(cell.at.on_side(second, high, t))
            }
          }
        }
        continue
      }
      if size < small {
        let mid = {
          let (l, _) = cell.at.halves(false)
          l.on_side(false, true, 0.5)
        }
        if still.any(p => p.0.dist(mid) <= 1.5 * size) {
          continue
        }
        if settled(a, b, mid, size, small, nodes, dots, forks, eps) {
          continue
        }
      }
    }
    let (u, v) = cell.at.spans()
    let second = v > u
    let (g, h) = cell.at.halves(second)
    let (f, e) = cell.f.halves(second)
    todo.push({ at: h, f: e, })
    todo.push({ at: g, f, })
  }
  seeds.retain(p => !dots.iter().any(d => d.0.dist(p) <= d.1))
  let rims = if skin is Some(w) { joined_rims(rims, w) } else { rims }
  { seeds, nodes, past, rims, forks, }
}

///|
/// A part of a surface in the search of a pair, with what is known of it.
priv struct Leaf {
  at : Coords
  box : Box
  size : Double
  /// The cone its normals lie in.
  mut axis : @values.Vec3
  mut wide : Double
  /// Whether that is as narrow as it gets.
  mut sharp : Bool
  mut kids : (Leaf, Leaf)?
  /// Where its sides meet the other surface.
  mut sides : Array[@values.Vec3]?
}

///|
fn Leaf::new(at : Coords) -> Leaf {
  let box = at.box()
  let (du, dv) = at.hodographs()
  let ((a, x), (b, y)) = (cone_of(du), cone_of(dv))
  // the cone of the cross products of two cones' vectors (Sederberg and Meyers)
  let n = a.cross(b)
  let s = n.len()
  let (si, sj) = (@det.sin(dmin(x, FRAC_PI_2)), @det.sin(dmin(y, FRAC_PI_2)))
  let up = (si * si + sj * sj + 2.0 * si * sj * a.dot(b).abs()).sqrt()
  let wide = if x + y < 1.2 && up < 0.95 * s {
    @det.atan2(up / s, (1.0 - up / s * (up / s)).sqrt())
  } else {
    PI
  }
  {
    at,
    box,
    size: box.diagonal(),
    axis: unit_or_z(n),
    wide,
    sharp: false,
    kids: None,
    sides: None,
  }
}

///|
/// The normals' cone from the normals' own coefficients: near a pole the lines of a patch turn
/// about its normal without the normal turning with them, which their cones can't tell.
fn Leaf::sharpen(self : Leaf) -> Unit {
  if self.sharp {
    return
  }
  self.sharp = true
  let at = self.at
  let by = (second : Bool) => {
    let dw = at.w.slope(second)
    let one = (x : Bern) => x.slope(second).mul(at.w).mix(1.0, x.mul(dw), -1.0)
    (one(at.x), one(at.y), one(at.z))
  }
  let ((ux, uy, uz), (vx, vy, vz)) = (by(false), by(true))
  let x = uy.mul(vz).mix(1.0, uz.mul(vy), -1.0)
  let y = uz.mul(vx).mix(1.0, ux.mul(vz), -1.0)
  let z = ux.mul(vy).mix(1.0, uy.mul(vx), -1.0)
  let (axis, wide) = cone_of(
    Array::makei(x.c.length(), i => @values.vec3(x.c[i], y.c[i], z.c[i])),
  )
  if wide < self.wide {
    self.axis = axis
    self.wide = wide
  }
}

///|
fn Leaf::split(self : Leaf) -> (Leaf, Leaf) {
  if self.kids is Some(k) {
    return k
  }
  let (u, v) = self.at.spans()
  let (g, h) = self.at.halves(v > u)
  let k = (Leaf::new(g), Leaf::new(h))
  self.kids = Some(k)
  k
}

///|
/// Whether two parts lie on different sides of a slab across `n`.
fn Leaf::apart(self : Leaf, o : Leaf, n : @values.Vec3, eps : Double) -> Bool {
  let over = (l : Leaf) => {
    let mut lo = inf
    let mut hi = -inf
    for i in 0..<l.at.w.c.length() {
      let d = l.at.point(i).dot(n)
      lo = dmin(d, lo)
      hi = dmax(d, hi)
    }
    (lo, hi)
  }
  let ((a, b), (c, d)) = (over(self), over(o))
  a > d + eps || c > b + eps
}

///|
/// Where the sides of a part meet the other surface.
fn Leaf::ends(
  self : Leaf,
  o : Srf,
  eps : Double,
) -> Array[@values.Vec3] raise BooleanError {
  if self.sides is Some(s) {
    return s
  }
  let out = []
  for second in [false, true] {
    for high in [false, true] {
      let side = (b : Bern) => b.side(second, high)
      let (x, y) = (side(self.at.x), side(self.at.y))
      let (z, w) = (side(self.at.z), side(self.at.w))
      let n = x.du
      let ctrl : Array[@geom.HPoint] = Array::makei(n + 1, i => {
        x: x.c[i],
        y: y.c[i],
        z: z.c[i],
        w: w.c[i],
      })
      let knots = Array::makei(2 * n + 2, i => if i <= n { 0.0 } else { 1.0 })
      // (a pole's side is a point, and meets nothing that the others don't)
      let p = vec3_of(ctrl[0])
      if ctrl.all(h => vec3_of(h).dist(p) < 1.0e-9) {
        continue
      }
      guard SplineCrv::new(knots, ctrl, true) is Some(c) else { continue }
      match curve_surface(Spline(c), 0.0, 1.0, o, eps) {
        Along => out.push(c.at(0.5).0)
        At(ts) =>
          for t in ts {
            out.push(c.at(t).0)
          }
      }
    }
  }
  self.sides = Some(out)
  out
}

///|
/// Points on every branch of the crossing of two surfaces held as patches. A pair of parts
/// whose normals have no direction in common holds no closed branch (Sinha, Klassen and
/// Wang), so every branch in it runs out over a side of one of them.
fn paired(
  a : Srf,
  pa : Array[Coords],
  b : Srf,
  pb : Array[Coords],
  region : Box,
  small : Double,
  eps : Double,
  still~ : Array[(@values.Vec3, Double)] = [],
) -> Found raise BooleanError {
  let seeds = []
  let nodes : Array[Node] = []
  let dots = []
  let forks = []
  let mut past = 0.0
  let wide = dmax(0.125 * region.diagonal(), 1.0e-3)
  let poles = a is Cap(_) || b is Cap(_)
  let near = (p : Array[Coords]) => {
    p.map(Leaf::new).filter(l => l.box.meets(region, eps))
  }
  let (la, lb) = (near(pa), near(pb))
  let todo = meeting(la, lb, eps)
  // (nets of many patches have many neighbours)
  let most = CELLS + 20 * (la.length() + lb.length())
  let mut seen = 0
  while todo.pop() is Some((x, y)) {
    if !x.box.meets(y.box, eps) ||
      !x.box.meets(region, eps) ||
      !y.box.meets(region, eps) ||
      (x.wide < 1.0 && x.apart(y, x.axis, eps)) ||
      (y.wide < 1.0 && x.apart(y, y.axis, eps)) {
      continue
    }
    seen += 1
    if seen > most {
      raise NotCovered(
        "the \{a.name()} and the \{b.name()} touch along a curve, or nearly",
      )
    }
    let size = dmax(x.size, y.size)
    if size <= wide {
      let differ = () => {
        let turn = @det.atan2(x.axis.cross(y.axis).len(), x.axis.dot(y.axis))
        let both = x.wide + y.wide + 1.0e-6
        turn > both && PI - turn > both
      }
      let clear = differ() ||
        (
          poles &&
          size < 0.1 * wide &&
          !(x.sharp && y.sharp) &&
          ({
            x.sharpen()
            y.sharpen()
            differ()
          })
        )
      if clear {
        past = dmax(size, past)
        for l in [(x, b), (y, a)] {
          for p in l.0.ends(l.1, eps) {
            if region.holds(p, size) {
              seeds.push(p)
            }
          }
        }
        continue
      }
      if size < small {
        let (l, _) = x.at.halves(false)
        let mid = l.on_side(false, true, 0.5)
        if still.any(p => p.0.dist(mid) <= 1.5 * size) {
          continue
        }
        if settled(a, b, mid, size, small, nodes, dots, forks, eps) {
          continue
        }
      }
    }
    if x.size >= y.size {
      let (g, h) = x.split()
      todo.push((g, y))
      todo.push((h, y))
    } else {
      let (g, h) = y.split()
      todo.push((x, g))
      todo.push((x, h))
    }
  }
  let seeds = once(seeds)
  seeds.retain(p => !dots.iter().any(d => d.0.dist(p) <= d.1))
  { seeds, nodes, past, rims: [], forks, }
}

///|
/// The pairs whose boxes meet, by a sweep along x, in the order of the first and the second.
fn meeting(
  la : Array[Leaf],
  lb : Array[Leaf],
  eps : Double,
) -> Array[(Leaf, Leaf)] {
  let order = Array::makei(lb.length(), i => i)
  stable_sort(order, (i, j) => lb[i].box.x0.compare(lb[j].box.x0))
  let wide = lb.fold(init=0.0, (m, y) => dmax(y.box.x1 - y.box.x0, m))
  let out = []
  for x in la {
    // the first that may reach as far as this one
    let mut lo = 0
    let mut hi = order.length()
    while lo < hi {
      let m = (lo + hi) / 2
      if lb[order[m]].box.x0 + wide < x.box.x0 - eps {
        lo = m + 1
      } else {
        hi = m
      }
    }
    let with_ = []
    for k in lo..<order.length() {
      let y = lb[order[k]]
      if y.box.x0 > x.box.x1 + eps {
        break
      }
      if x.box.meets(y.box, eps) {
        with_.push(order[k])
      }
    }
    with_.sort()
    for j in with_ {
      out.push((x, lb[j]))
    }
  }
  out
}

///|
/// The points without those that lie on an earlier one: neighbours share their sides.
fn once(ps : Array[@values.Vec3]) -> Array[@values.Vec3] {
  // (along a line askew to everything)
  let key = ps.map(p => 0.61 * p.x + 0.53 * p.y + 0.58 * p.z)
  let order = Array::makei(ps.length(), i => i)
  order.sort_by((i, j) => {
    let c = key[i].compare(key[j])
    if c != 0 {
      c
    } else {
      i.compare(j)
    }
  })
  let extra = Array::make(ps.length(), false)
  for k, i in order {
    for l in (k + 1)..<order.length() {
      let j = order[l]
      if !(key[j] - key[i] <= 1.0e-9) {
        break
      }
      if !extra[i] && !extra[j] && ps[i].dist(ps[j]) <= 1.0e-9 {
        if i < j {
          extra[j] = true
        } else {
          extra[i] = true
        }
      }
    }
  }
  let out = []
  for i, p in ps {
    if !extra[i] {
      out.push(p)
    }
  }
  out
}

///|
/// A torus as sixteen rational patches, each a quarter of a turn both ways.
fn torus_patches(a : Axis, big : Double, r : Double) -> Array[Coords] {
  let half = 0.7071067811865476
  let dirs = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)]
  let arc = (i : Int32) => {
    let (p, q) = (dirs[i % 4], dirs[(i + 1) % 4])
    [(p.0, p.1, 1.0), (p.0 + q.0, p.1 + q.1, half), (q.0, q.1, 1.0)]
  }
  let out = []
  for i in 0..<4 {
    for j in 0..<4 {
      let h = []
      for p in arc(i) {
        for q in arc(j) {
          let w = p.2 * q.2
          let rho = big + r * q.0
          let c = along(
            along(along(a.o, rho * p.0, a.x), rho * p.1, a.y),
            r * q.1,
            a.z,
          ).scale(w)
          h.push(({ x: c.x, y: c.y, z: c.z, w, } : @geom.HPoint))
        }
      }
      out.push(Coords::new(2, 2, h))
    }
  }
  out
}

///|
/// The rational Bezier pieces of `[t0, t1]` of a curve, each with its ends and the map from
/// its own parameter in [0, 1].
fn Crv::pieces(
  self : Crv,
  t0 : Double,
  t1 : Double,
) -> Array[(Coords, (Double) -> Double)] raise BooleanError {
  match self {
    Line(_, _) =>
      [
        (
          Coords::new(1, 0, [hom(self.at(t0)), hom(self.at(t1))]),
          q => t0 + q * (t1 - t0),
        ),
      ]
    Conic(c) => {
      let n = ((t1 - t0) / FRAC_PI_2 - 1.0e-9).ceil().to_int().max(1)
      Array::makei(n, i => {
        let a = t0 + (t1 - t0) * i.to_double() / n.to_double()
        let b = t0 + (t1 - t0) * (i + 1).to_double() / n.to_double()
        let al = 0.5 * (b - a)
        let (sa, ca) = @det.sin_cos(al)
        let (s, k) = @det.sin_cos(a + al)
        let m = along(along(c.o.scale(ca), c.a * k, c.x), c.b * s, c.y)
        (
          Coords::new(2, 0, [
            hom(self.at(a)),
            { x: m.x, y: m.y, z: m.z, w: ca, },
            hom(self.at(b)),
          ]),
          (q : Double) => a + 2.0 * @det.atan2(q * sa, 1.0 - q + q * ca),
        )
      })
    }
    Spline(s) => {
      let out = []
      let marks = [t0]
      for k in s.knots {
        if k > marks[marks.length() - 1] && k < t1 {
          marks.push(k)
        }
      }
      marks.push(t1)
      for i in 1..<marks.length() {
        let (a, b) = (marks[i - 1], marks[i])
        if b - a <= 1.0e-12 * (1.0 + b.abs()) {
          continue
        }
        let (_, h) = restricted(s.p, s.knots, s.ctrl, a, b)
        if h.length() != s.p + 1 {
          raise Failed("a span of a curve isn't one")
        }
        out.push((Coords::new(s.p, 0, h), q => a + q * (b - a)))
      }
      out
    }
  }
}

///|
/// Where a curve meets a surface that has an equation: between the places where the equation
/// turns along the curve it is monotone, so its signs there tell everything. `None` for a
/// surface without one.
fn curve_equation(
  c : Crv,
  t0 : Double,
  t1 : Double,
  s : Srf,
  eps : Double,
  wide : Double,
  shallow : (@values.Vec3) -> Double,
) -> Meets? raise BooleanError {
  let marks = [t0]
  for piece in c.pieces(t0, t1) {
    let (p, at) = piece
    guard s.equation(p) is Some(f) else { return None }
    // (f / w^n)' = 0
    let n = (f.du / p.w.du.max(1)).to_double()
    let slope = f.slope(false).mul(p.w).mix(1.0, f.mul(p.w.slope(false)), -n)
    for q in slope.roots(1.0e-7) {
      marks.push(at(q))
    }
    marks.push(at(1.0))
  }
  marks.sort()
  marks[marks.length() - 1] = t1
  if along_field(c, t0, t1, p => s.dist(p), eps) {
    return Some(Along)
  }
  let value = (t : Double) => s.dist(c.at(t))
  let off = marks.map(value)
  let n = marks.length()
  let flat = (i : Int32) => off[i].abs() <= TINY
  let crosses = (i : Int32) => {
    // between marks i and i + 1
    i >= 0 &&
    i + 1 < n &&
    !flat(i) &&
    !flat(i + 1) &&
    (off[i] > 0.0) != (off[i + 1] > 0.0)
  }
  // (a mark that is only the end of an arc may lie beside the place where the curve touches:
  // the touch is the nearer of the two)
  let nearer = (i : Int32, j : Int32) => {
    j > 0 && j < n - 1 && off[j].abs() < off[i].abs()
  }
  let out = []
  for i in 0..<n {
    let end = i == 0 || i == n - 1
    if flat(i) ||
      (
        !end &&
        off[i].abs() <= eps &&
        !crosses(i - 1) &&
        !crosses(i) &&
        !nearer(i, i - 1) &&
        !nearer(i, i + 1)
      ) {
      if !(out.length() > 0 && marks[i] <= out[out.length() - 1]) {
        out.push(marks[i])
      }
    }
    if crosses(i) {
      let slope = (t : Double) => {
        let (p, d, _) = c.ders(t)
        (s.dist(p), s.grad(p).dot(d))
      }
      out.push(bracket(slope, marks[i], off[i], marks[i + 1], off[i + 1]))
    }
  }
  let slope = (t : Double) => {
    let (p, d, _) = c.ders(t)
    s.grad(p).dot(d)
  }
  let found = one_touch(c, out, value, slope, eps, wide, shallow)
  // (Where the curve touches the surface to the fourth order it stays within the tolerance for
  // tenths of a millimetre. The touch is where it comes nearest all the same: the original's
  // kernel leaves an edge there from one place within the tolerance to another.)
  Some(At(found))
}
