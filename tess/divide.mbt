// `solidcore-tess/src/mesher/uv.rs` and `division.rs`: the tolerance-driven divisions of a
// face's parameter box.

///|
/// Most lines a curved face's grid gets in one direction.
const MAX_LINES : Int32 = 8192

///|
/// An iso-line's extent below which it is a point, as a fraction of the chord
/// tolerance.
const POINT : Double = 1.0e-6

///|
/// How many points of each line the limits are checked at, its ends included.
const ACROSS : Int32 = 5

///|
/// A line of the division at parameter `x`, with the surface's point and
/// derivatives at its points across, each evaluated when it is first read.
priv struct Line {
  x : Double
  at : FixedArray[(@values.Vec3, @values.Vec3, @values.Vec3)?]
  known : FixedArray[Bool]
}

///|
fn Line::new(x : Double) -> Line {
  {
    x,
    at: FixedArray::make(ACROSS, None),
    known: FixedArray::make(ACROSS, false),
  }
}

///|
/// What every interval between two lines of direction `d` is held to: the
/// tolerance, the side length `h`, the facet angle and a quarter turn, checked at
/// `ACROSS` positions across.
priv struct Limits {
  s : EvalSurface
  d : Int32
  rules : Rules
  h : Double
  ys : FixedArray[Double]
}

///|
fn Limits::new(
  s : EvalSurface,
  d : Int32,
  across : (Double, Double),
  rules : Rules,
  h : Double,
) -> Limits {
  let ys = FixedArray::makei(ACROSS, k => {
    across.0 + (across.1 - across.0) * k.to_double() / (ACROSS - 1).to_double()
  })
  { s, d, rules, h, ys, }
}

///|
/// The surface's point and derivatives at `x` along the division's direction and
/// `y` across.
fn Limits::derivs(
  self : Limits,
  x : Double,
  y : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  if self.d == 0 {
    self.s.derivs(x, y)
  } else {
    self.s.derivs(y, x)
  }
}

///|
/// `line`'s surface point `k` across, evaluated once.
fn Limits::on(
  self : Limits,
  line : Line,
  k : Int32,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  if !line.known[k] {
    line.at[k] = self.derivs(line.x, self.ys[k])
    line.known[k] = true
  }
  line.at[k]
}

///|
/// The unit normal at `x`, `y`.
fn Limits::normal(self : Limits, x : Double, y : Double) -> @values.Vec3? {
  match self.derivs(x, y) {
    Some((_, su, sv)) => su.cross(sv).normalized()
    None => None
  }
}

///|
/// Whether the surface between the iso-lines `from` and `to` is within the
/// tolerance, the side length `h` and the facet angle, and spans at most a quarter
/// turn of each iso-line.
fn Limits::hold(self : Limits, from : Line, to : Line) -> Bool {
  let a = from.x
  let b = to.x
  let tol = self.rules.tol
  for k in 0..<ACROSS {
    let y = self.ys[k]
    guard self.on(from, k) is Some((pa, sua, sva)) &&
      self.on(to, k) is Some((pb, sub, svb)) else {
      continue
    }
    if pa.dist(pb) > self.h * (1.0 + 1.0e-9) {
      return false
    }
    // At the middle, then the quarters; the first point off the chord settles
    // it.
    let mut middle = None
    let mut sag = 0.0
    for f in [0.5, 0.25, 0.75] {
      guard self.derivs(a + (b - a) * f, y) is Some((q, _, _)) else { continue }
      if f == 0.5 {
        middle = Some(q)
      }
      sag = sag.fmax(q.dist_to_segment(pa, pb))
      if sag > tol {
        return false
      }
    }
    // The two half chords of an arc turning θ differ by θ/2; a closed iso-line's
    // by π. An iso-line that is a point turns no amount.
    if middle is Some(pm) &&
      pa.dist(pm).fmax(pm.dist(pb)) > POINT * tol &&
      2.0 * turn(pm - pa, pb - pm) > QUARTER_TURN {
      return false
    }
    guard self.rules.turn is Some(t) else { continue }
    // At a pole the normal is undefined: take it from just inside the segment.
    let na = match sua.cross(sva).normalized() {
      None => self.normal(a + 1.0e-4 * (b - a), y)
      n => n
    }
    let nb = match sub.cross(svb).normalized() {
      None => self.normal(b - 1.0e-4 * (b - a), y)
      n => n
    }
    if na is Some(na) &&
      nb is Some(nb) &&
      t.exceeds(@det.acos(na.dot(nb).within(-1.0, 1.0)), sag) {
      return false
    }
  }
  true
}

///|
/// Division of `range` along direction `d` so that between neighbouring lines
/// the surface sags at most the tolerance from its chord, the chord is at most
/// `h` long and the normal turns within the rules' facet angle, checked along
/// iso-lines across `across`; about `max_lines` lines at most, ends included.
fn divide(
  s : EvalSurface,
  d : Int32,
  range : (Double, Double),
  across : (Double, Double),
  rules : Rules,
  h : Double,
  max_lines : Int32,
) -> Array[Double] {
  let starts = [range.0, range.1]
  if !(range.1 > range.0) {
    return starts
  }
  refine_lines(s, d, starts, across, rules, h, max_lines)
}

///|
/// `starts` (increasing, ends included) with every interval that fails the limits
/// split until it passes. Breadth first, so reaching `max_lines` refines every
/// part of the range evenly.
fn refine_lines(
  s : EvalSurface,
  d : Int32,
  starts : Array[Double],
  across : (Double, Double),
  rules : Rules,
  h : Double,
  max_lines : Int32,
) -> Array[Double] {
  if starts.length() < 2 {
    return starts.copy()
  }
  let limits = Limits::new(s, d, across, rules, h)
  let limit = max_lines.max(2) + 1
  let lines = starts.map(Line::new)
  let queue = []
  for i in 0..<(lines.length() - 1) {
    queue.push((i, i + 1, 0))
  }
  let mut head = 0
  while head < queue.length() {
    let (ia, ib, depth) = queue[head]
    head += 1
    let a = lines[ia]
    let b = lines[ib]
    if depth >= 20 || lines.length() >= limit || limits.hold(a, b) {
      continue
    }
    let im = lines.length()
    lines.push(Line::new(0.5 * (a.x + b.x)))
    queue.push((ia, im, depth + 1))
    queue.push((im, ib, depth + 1))
  }
  let out = lines.map(l => l.x)
  out.sort_by(total_cmp)
  out
}

///|
/// Whether the surface between the parameter points `a` and `b` is within the
/// tolerance (at their middle), the side length `h` and the facet angle.
fn fine_between(
  s : EvalSurface,
  rules : Rules,
  h : Double,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Bool {
  guard s.derivs(a.x, a.y) is Some((pa, sua, sva)) &&
    s.derivs(b.x, b.y) is Some((pb, sub, svb)) else {
    return true
  }
  if pa.dist(pb) > h * (1.0 + 1.0e-9) {
    return false
  }
  let sag = match s.point({ x: 0.5 * (a.x + b.x), y: 0.5 * (a.y + b.y), }) {
    Some(m) => m.dist((pa + pb).scale(0.5))
    None => 0.0
  }
  if sag > rules.tol {
    return false
  }
  guard rules.turn is Some(t) else { return true }
  // At a pole the normal is undefined: take it from just inside the segment.
  let normal = (
    q : @values.Vec2,
    toward : @values.Vec2,
    su : @values.Vec3,
    sv : @values.Vec3,
  ) => {
    match su.cross(sv).normalized() {
      Some(n) => Some(n)
      None => {
        let q = q + (toward - q).scale(1.0e-4)
        match s.derivs(q.x, q.y) {
          Some((_, su, sv)) => su.cross(sv).normalized()
          None => None
        }
      }
    }
  }
  match (normal(a, b, sua, sva), normal(b, a, sub, svb)) {
    (Some(na), Some(nb)) =>
      !t.exceeds(@det.acos(na.dot(nb).within(-1.0, 1.0)), sag)
    _ => true
  }
}

///|
/// The box of a face's parameters: `(u0, u1)` and `(v0, v1)`.
priv struct ParamBox {
  u : (Double, Double)
  v : (Double, Double)
}

///|
fn ParamBox::of(points : Array[@values.Vec2]) -> ParamBox {
  let mut u0 = inf
  let mut u1 = -inf
  let mut v0 = inf
  let mut v1 = -inf
  for p in points {
    u0 = u0.fmin(p.x)
    u1 = u1.fmax(p.x)
    v0 = v0.fmin(p.y)
    v1 = v1.fmax(p.y)
  }
  { u: (u0, u1), v: (v0, v1), }
}

///|
fn ParamBox::range(self : ParamBox, d : Int32) -> (Double, Double) {
  if d == 0 {
    self.u
  } else {
    self.v
  }
}

///|
/// The lines along u and v of one face's grid. Each direction is divided when its
/// lines are first read.
priv struct Division {
  s : EvalSurface
  bbox : ParamBox
  rules : Rules
  h : Double
  lines : FixedArray[Array[Double]?]
}

///|
fn Division::new(
  s : EvalSurface,
  bbox : ParamBox,
  rules : Rules,
  h : Double,
) -> Division {
  { s, bbox, rules, h, lines: [None, None], }
}

///|
/// The lines along direction `d`, ends included.
fn Division::along(self : Division, d : Int32) -> Array[Double] {
  match self.lines[d] {
    Some(l) => l
    None => {
      let l = divide(
        self.s,
        d,
        self.bbox.range(d),
        self.bbox.range(1 - d),
        self.rules,
        self.h,
        MAX_LINES,
      )
      self.lines[d] = Some(l)
      l
    }
  }
}

///|
/// Thin the grid of the two directions' lines to `cap` points, where it has
/// more; whether it had. `boundary`: the face's nodes, which say which direction to
/// divide first.
fn Division::thin_to(
  self : Division,
  boundary : Array[@values.Vec2],
  cap : Int32,
) -> Bool {
  let never_thinned = cap / (MAX_LINES + 1)
  if self.along(self.coarser(boundary)).length() <= never_thinned {
    return false
  }
  let us = self.along(0)
  let vs = self.along(1)
  let (nu, nv) = thin_grid(us, vs, cap)
  if nu.length() == us.length() && nv.length() == vs.length() {
    return false
  }
  self.lines[0] = Some(nu)
  self.lines[1] = Some(nv)
  true
}

///|
/// The direction fewer of the boundary's segments run along, so the one likely
/// to have fewer lines.
fn Division::coarser(self : Division, boundary : Array[@values.Vec2]) -> Int32 {
  let (u0, u1) = self.bbox.u
  let (v0, v1) = self.bbox.v
  let mut along_u = 0
  let mut along_v = 0
  for i in 0..<(boundary.length() - 1) {
    let p = boundary[i]
    let q = boundary[i + 1]
    if (q.x - p.x).abs() * (v1 - v0) > (q.y - p.y).abs() * (u1 - u0) {
      along_u += 1
    } else {
      along_v += 1
    }
  }
  if along_v < along_u {
    1
  } else {
    0
  }
}
