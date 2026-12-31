// The solve of a cable's shape: Newton's method on the ways of its pieces, with each span held to its
// anchors. Ported from `crates/feature-route/src/shape.rs`.

///|
/// A turn that counts for the bending: between two pieces, each a span and its place there.
priv struct Pair {
  a : (Int32, Int32)
  b : (Int32, Int32)
  /// One over the mean length of the two.
  inv_h : Double
}

///|
/// The unknowns are how each free piece turns, two for each; the constraints are that each span ends
/// at its anchor, three for each, and that a held point is on the wall, the last.
priv struct Problem {
  anchors : Array[@values.Vec3]
  chords : Array[@values.Vec3]
  lengths : Array[Double]
  /// The pieces of each span.
  n : Array[Int32]
  /// The ways of the first and last piece of each span where an anchor gives them.
  starts : Array[@values.Vec3?]
  ends : Array[@values.Vec3?]
  /// Spans pulled straight, whose pieces aren't unknowns.
  frozen : Array[Bool]
  /// The first of each piece's two unknowns, -1 for a piece that is fixed.
  cols : Array[Array[Int32]]
  pairs : Array[Pair]
  unknowns : Int32
  /// The first of each span's three constraints, -1 for one pulled straight.
  rows : Array[Int32]
  /// The wall, and the span and point that is held to it.
  wall : (Wall, (Int32, Int32))?
  constraints : Int32
  scale : Double
  taut : Bool
}

///|
priv struct State {
  mut t : Array[Array[@values.Vec3]]
  mut mu : Array[@values.Vec3]
  /// How the wall holds the cable: 0 without one.
  mut reaction : Double
}

///|
let nowhere : @values.Vec3 = { x: 0.0, y: 0.0, z: 0.0, }

///|
fn Problem::new(
  anchors : Array[Anchor],
  lengths : Array[Double],
  seed : Shape?,
  segments : Int32,
  max_steps : Int32,
  wall : (Wall, (Int32, Int32))?,
) -> Problem raise ShapeError {
  let count = anchors.length()
  let spans = count - 1
  if spans < 1 || lengths.length() != spans {
    raise Invalid("a route needs two anchors and one length a span")
  }
  if segments < 1 ||
    segments > MAX_SEGMENTS ||
    max_steps < 1 ||
    max_steps > 10_000 {
    raise Invalid("segments 1…1024 and iterations 1…10000")
  }
  if !anchors.all(a => a.point.is_finite()) ||
    !lengths.all(l => @values.is_finite(l) && l >= 0.0) {
    raise Invalid("anchors and lengths must be finite, lengths not below 0")
  }
  let ways = anchors.map(a => {
    match a.direction {
      None => None
      Some(d) =>
        match unit_way(d) {
          None => raise Invalid("an anchor direction has no length")
          way => way
        }
    }
  })
  let points = anchors.map(a => a.point)
  let chords = spans_of(points).map(s => s.0)
  if !chords.all(c => c.is_finite() && @values.is_finite(c.len())) {
    raise Invalid("anchors too far apart to measure")
  }
  let mut total = 0.0
  for l in lengths {
    total += l
  }
  let mut scale = most(total, 1.0)
  for p in points {
    scale = most(scale, p.len())
  }
  let frozen = Array::make(spans, false)
  let held = lengths.copy()
  let mut taut = false
  for s in 0..<spans {
    let reach = chords[s].len()
    if reach > lengths[s] + 1.0e-9 * most(lengths[s], reach) {
      raise TooShort(first=s, last=s, by=reach - lengths[s])
    }
    if lengths[s] - reach <= 1.0e-7 * most(lengths[s], 1.0e-9) {
      // Pulled straight: an anchor's direction must be along it, to about a thousandth.
      if chords[s].normalized() is Some(along) {
        for anchor in [s, s + 1] {
          if ways[anchor] is Some(d) && d.dot(along) < 1.0 - 5.0e-7 {
            raise Straightened(span=s, anchor~)
          }
        }
      }
      frozen[s] = true
      held[s] = reach
      taut = true
    }
  }
  // As many pieces as the seed has, or shared out by length, at least four for a span.
  let n = if seed is Some(sh) &&
    sh.spans.length() == spans &&
    sh.spans.all(s => s.ways.length() >= 4) {
    sh.spans.map(s => s.ways.length())
  } else {
    held.map(l => {
      let share = if total > 0.0 {
        (segments.to_double() * l / total).round()
      } else {
        4.0
      }
      if share >= 1.0e6 {
        1_000_000
      } else if share > 4.0 {
        share.to_int()
      } else {
        4
      }
    })
  }
  let mut pieces = 0L
  for k in n {
    pieces += k.to_int64()
  }
  if pieces > (MAX_SEGMENTS + spans).to_int64() {
    raise Invalid(
      "the route's spans take more than 1024 segments between them, at least 4 each",
    )
  }
  let starts = Array::makei(spans, s => ways[s])
  let ends = Array::makei(spans, s => ways[s + 1])
  let mut col = 0
  let cols = Array::makei(spans, s => {
    Array::makei(n[s], i => {
      if frozen[s] ||
        (i == 0 && starts[s] is Some(_)) ||
        (i + 1 == n[s] && ends[s] is Some(_)) {
        -1
      } else {
        col += 2
        col - 2
      }
    })
  })
  let mut row = 0
  let rows = frozen.map(f => {
    if f {
      -1
    } else {
      row += 3
      row - 3
    }
  })
  if wall is Some((_, (span, _))) {
    if frozen[span] {
      raise Invalid("the wall meets a span pulled straight")
    }
    row += 1
  }
  let floor = 1.0e-9 * scale
  let pairs = []
  // Past a span of no length, which has no way of its own, the cable goes on.
  let mut before : (Int32, Double)? = None
  for s in 0..<spans {
    if !(held[s] > 0.0) {
      continue
    }
    let h = most(held[s] / n[s].to_double(), floor)
    for i in 0..<(n[s] - 1) {
      pairs.push({ a: (s, i), b: (s, i + 1), inv_h: 1.0 / h, })
    }
    if before is Some((b, h_b)) {
      pairs.push({ a: (b, n[b] - 1), b: (s, 0), inv_h: 2.0 / (h_b + h), })
    }
    before = Some((s, h))
  }
  {
    anchors: points,
    chords,
    lengths: held,
    n,
    starts,
    ends,
    frozen,
    cols,
    pairs,
    unknowns: col,
    rows,
    wall,
    constraints: row,
    scale,
    taut,
  }
}

///|
/// The length of a span's pieces.
fn Problem::step(self : Problem, s : Int32) -> Double {
  self.lengths[s] / self.n[s].to_double()
}

///|
/// Where the solve starts: the seed's ways, turned as its anchors were, or an arc for each span.
fn Problem::start(self : Problem, seed : Shape?) -> State {
  let spans = self.chords.length()
  let seed = match seed {
    Some(sh) if sh.spans.length() == spans => {
      let mut same = true
      for s in 0..<spans {
        if sh.spans[s].ways.length() != self.n[s] {
          same = false
        }
      }
      if same {
        Some(sh)
      } else {
        None
      }
    }
    _ => None
  }
  let t = Array::makei(spans, s => {
    let chord = self.chords[s]
    if self.frozen[s] {
      return Array::make(
        self.n[s],
        chord.normalized().unwrap_or(@values.vec3(1, 0, 0)),
      )
    }
    // A span that was pulled straight can't open into a slack one: it starts from an arc.
    let ways = if seed is Some(sh) && !sh.spans[s].pulled_straight() {
      let old = sh.spans[s]
      let before = old.points[old.points.length() - 1] - old.points[0]
      let turn = least_rotation(before, chord)
      old.ways.map(turn)
    } else {
      self.arc(s)
    }
    if self.starts[s] is Some(d) {
      ways[0] = d
    }
    if self.ends[s] is Some(d) {
      ways[ways.length() - 1] = d
    }
    ways
  })
  { t, mu: Array::make(spans, nowhere), reaction: 0.0, }
}

///|
/// Pieces on an arc of the span's length between its anchors, bowed the way that the cable came in.
fn Problem::arc(self : Problem, s : Int32) -> Array[@values.Vec3] {
  let n = self.n[s]
  let d = self.chords[s].len()
  let h = self.step(s)
  let mut incoming = self.starts[s]
  for k = s - 1; k >= 0 && incoming is None; k = k - 1 {
    incoming = self.chords[k].normalized()
  }
  let square = (v : @values.Vec3) => {
    v.any_perp().normalized().unwrap_or(@values.vec3(0, 0, 1))
  }
  let (c, b) = match self.chords[s].normalized() {
    Some(c) => {
      let bow = match incoming {
        Some(v) => (v - c.scale(v.dot(c))).normalized()
        None => None
      }
      (c, bow.unwrap_or(square(c)))
    }
    // Back to where it started: a circle.
    None => {
      let along = incoming.unwrap_or(@values.vec3(1, 0, 0))
      (-along, square(along))
    }
  }
  // Half the arc's angle: how far it reaches for each piece falls from n, straight, to 0, a circle.
  let count = n.to_double()
  let want = if h > 0.0 { d / h } else { 0.0 }
  let mut lo = 0.0
  let mut hi = PI
  for _ in 0..<80 {
    let mid = 0.5 * (lo + hi)
    let reach = if mid == 0.0 {
      count
    } else {
      @det.sin(mid) / @det.sin(mid / count)
    }
    if reach > want {
      lo = mid
    } else {
      hi = mid
    }
  }
  let theta = 0.5 * (lo + hi)
  Array::makei(n, i => {
    let angle = theta - (2 * i + 1).to_double() * theta / count
    c.scale(@det.cos(angle)) + b.scale(@det.sin(angle))
  })
}

///|
fn Problem::energy(self : Problem, st : State) -> Double {
  let mut sum = 0.0
  for p in self.pairs {
    let d = st.t[p.a.0][p.a.1] - st.t[p.b.0][p.b.1]
    sum += d.dot(d) * p.inv_h
  }
  sum
}

///|
/// How far each span misses its anchor, and the held point its wall.
fn Problem::residual(self : Problem, st : State) -> FixedArray[Double] {
  let c = FixedArray::make(self.constraints, 0.0)
  for s in 0..<self.chords.length() {
    let r = self.rows[s]
    if r < 0 {
      continue
    }
    let mut x = 0.0
    let mut y = 0.0
    let mut z = 0.0
    for v in st.t[s] {
      x += v.x
      y += v.y
      z += v.z
    }
    let h = self.step(s)
    c[r] = x * h - self.chords[s].x
    c[r + 1] = y * h - self.chords[s].y
    c[r + 2] = z * h - self.chords[s].z
  }
  if self.wall is Some((wall, on)) {
    c[self.constraints - 1] = wall.clearance(self.held_at(st, on))
  }
  c
}

///|
/// Where the held point is.
fn Problem::held_at(
  self : Problem,
  st : State,
  on : (Int32, Int32),
) -> @values.Vec3 {
  let h = self.step(on.0)
  let mut p = self.anchors[on.0]
  for i in 0..<on.1 {
    p = p + st.t[on.0][i].scale(h)
  }
  p
}

///|
/// The wall's normal there.
fn Problem::held_normal(self : Problem, st : State) -> @values.Vec3? {
  match self.wall {
    Some((wall, on)) => wall.outward(self.held_at(st, on))
    None => None
  }
}

///|
/// The curvature of the energy with the constraints' pull, its slope, and the constraints' slopes, by
/// rows.
fn Problem::model(
  self : Problem,
  st : State,
) -> (FixedArray[Double], FixedArray[Double], FixedArray[Double]) {
  let nx = self.unknowns
  let spans = self.chords.length()
  let h = FixedArray::make(nx * nx, 0.0)
  let g = FixedArray::make(nx, 0.0)
  let a = FixedArray::make(self.constraints * nx, 0.0)
  let slopes = Array::makei(spans, s => Array::make(self.n[s], nowhere))
  let bases = st.t.map(ts => ts.map(square_pair))
  for p in self.pairs {
    let (a0, a1) = p.a
    let (b0, b1) = p.b
    let d = (st.t[a0][a1] - st.t[b0][b1]).scale(2.0 * p.inv_h)
    slopes[a0][a1] = slopes[a0][a1] + d
    slopes[b0][b1] = slopes[b0][b1] - d
    let ends = [
      (self.cols[a0][a1], bases[a0][a1], 1.0),
      (self.cols[b0][b1], bases[b0][b1], -1.0),
    ]
    for i in ends {
      if i.0 < 0 {
        continue
      }
      for j in ends {
        if j.0 < 0 {
          continue
        }
        let w = 2.0 * p.inv_h * i.2 * j.2
        let at = i.0 * nx + j.0
        h[at] += w * i.1.0.dot(j.1.0)
        h[at + 1] += w * i.1.0.dot(j.1.1)
        h[at + nx] += w * i.1.1.dot(j.1.0)
        h[at + nx + 1] += w * i.1.1.dot(j.1.1)
      }
    }
  }
  let normal = self.held_normal(st)
  let on = match self.wall {
    Some((_, on)) => on
    None => (-1, 0)
  }
  for s in 0..<spans {
    let step = self.step(s)
    for i in 0..<self.n[s] {
      let c = self.cols[s][i]
      if c < 0 {
        continue
      }
      let t = st.t[s][i]
      let slope = slopes[s][i]
      let hold = match normal {
        Some(normal) if on.0 == s && i < on.1 =>
          normal.scale(st.reaction * step)
        _ => nowhere
      }
      let pull = t.dot(slope + st.mu[s].scale(step) + hold)
      h[c * nx + c] -= pull
      h[(c + 1) * nx + c + 1] -= pull
      let (u, v) = bases[s][i]
      g[c] = slope.dot(u)
      g[c + 1] = slope.dot(v)
      let r = self.rows[s]
      if r >= 0 {
        a[r * nx + c] = step * u.x
        a[(r + 1) * nx + c] = step * u.y
        a[(r + 2) * nx + c] = step * u.z
        a[r * nx + c + 1] = step * v.x
        a[(r + 1) * nx + c + 1] = step * v.y
        a[(r + 2) * nx + c + 1] = step * v.z
      }
      if normal is Some(normal) && on.0 == s && i < on.1 {
        let row = (self.constraints - 1) * nx
        a[row + c] = step * u.dot(normal)
        a[row + c + 1] = step * v.dot(normal)
      }
    }
  }
  (h, g, a)
}

///|
fn largest(list : FixedArray[Double]) -> Double {
  let mut out = 0.0
  for v in list {
    out = most(out, v.abs())
  }
  out
}

///|
/// The most that a step turns a piece.
fn Problem::turn_of(self : Problem, dx : FixedArray[Double]) -> Double {
  let mut out = 0.0
  for cols in self.cols {
    for c in cols {
      if c >= 0 {
        out = most(out, @det.hypot(dx[c], dx[c + 1]))
      }
    }
  }
  out
}

///|
/// Newton's method, each step taken back onto the constraints. It can settle between two shapes, on a
/// saddle: that is looked for, and left downhill. Gives the steps it took.
fn Problem::solve(
  self : Problem,
  st : State,
  max_steps : Int32,
) -> Int32 raise ShapeError {
  if self.unknowns == 0 {
    return 0
  }
  let nx = self.unknowns
  let m = self.constraints
  let size = nx + m
  let mut damping = 0.0
  let mut escapes = 0
  let mut stiffness = 1.0e-12
  for p in self.pairs {
    stiffness = most(stiffness, 2.0 * p.inv_h)
  }
  let take = (to : State) => {
    st.t = to.t
    st.mu = to.mu
    st.reaction = to.reaction
  }
  if self.project(st) is Some(on) {
    take(on)
  }
  for step in 1..<=max_steps {
    let c = self.residual(st)
    let energy = self.energy(st)
    let (h, g, a) = self.model(st)
    let k = FixedArray::make(size * size, 0.0)
    let rhs = FixedArray::make(size, 0.0)
    for i in 0..<nx {
      for j in 0..<nx {
        k[i * size + j] = h[i * nx + j]
      }
      k[i * size + i] += damping
      rhs[i] = -g[i]
    }
    for r in 0..<m {
      for i in 0..<nx {
        let v = a[r * nx + i]
        k[(nx + r) * size + i] = v
        k[i * size + nx + r] = v
      }
      rhs[nx + r] = -c[r]
    }
    guard lu_solve(k, size, rhs, tail=m) is Some(dx) else {
      damping = most(damping * 10.0, 1.0e-9 * stiffness)
      continue
    }
    // No piece turns by more than half a radian in a step.
    let full_turn = self.turn_of(dx)
    let alpha = if full_turn > 0.5 { 0.5 / full_turn } else { 1.0 }
    // Near the shape, a step that only closes a span under great tension costs more bending than
    // rounding allows: there it is taken too when the energy with the misses at their price falls.
    let priced = (s : State) => {
      let mut sum = self.energy(s)
      for r, v in self.residual(s) {
        sum += v * dx[nx + r]
      }
      sum
    }
    let at = if full_turn < 1.0e-3 { Some(priced(st)) } else { None }
    let mut accepted : State? = None
    let mut part = alpha
    for _ in 0..<30 {
      if self.moved(st, dx, part) is Some(trial) &&
        self.project(trial) is Some(trial) &&
        (
          self.energy(trial) <= energy + 1.0e-13 * (energy.abs() + 1.0) ||
          (at is Some(at) && priced(trial) <= at + 1.0e-13 * (at.abs() + 1.0))
        ) {
        accepted = Some(trial)
        break
      }
      part *= 0.5
    }
    guard accepted is Some(next) else {
      damping = most(damping * 10.0, 1.0e-6 * stiffness)
      if damping > 1.0e8 * stiffness {
        break
      }
      continue
    }
    next.mu = Array::makei(self.chords.length(), s => {
      let r = self.rows[s]
      if r < 0 {
        next.mu[s]
      } else {
        { x: dx[nx + r], y: dx[nx + r + 1], z: dx[nx + r + 2], }
      }
    })
    if self.wall is Some(_) {
      next.reaction = dx[size - 1]
    }
    take(next)
    // A step cut to a sliver was longer than the model holds: the next is damped.
    damping = if part < 0.1 * alpha {
      most(damping * 4.0, 1.0e-4 * stiffness)
    } else {
      damping * 0.25
    }
    if damping < 1.0e-14 * stiffness {
      damping = 0.0
    }
    if part == 1.0 &&
      full_turn < 1.0e-10 &&
      largest(self.residual(st)) < 1.0e-9 * self.scale {
      if escapes < 6 && self.downhill(st, stiffness) is Some(away) {
        escapes += 1
        damping = 0.0
        if self.left(st, away) is Some(next) {
          take(next)
        }
        continue
      }
      return step
    }
  }
  raise Unsettled(steps=max_steps, miss=largest(self.residual(st)))
}

///|
/// Off a saddle, whichever way of the two bends less.
fn Problem::left(
  self : Problem,
  st : State,
  away : FixedArray[Double],
) -> State? {
  let turn = self.turn_of(away)
  if !(turn > 0.0) {
    return None
  }
  let mut best : State? = None
  for by in [0.05 / turn, -0.05 / turn] {
    if self.moved(st, away, by) is Some(trial) &&
      self.project(trial) is Some(trial) &&
      !(best is Some(old) && self.energy(old) <= self.energy(trial)) {
      best = Some(trial)
    }
  }
  best
}

///|
/// Which way the energy curves down while the constraints hold; `None` where the shape is a least.
fn Problem::downhill(
  self : Problem,
  st : State,
  stiffness : Double,
) -> FixedArray[Double]? {
  let nx = self.unknowns
  let m = self.constraints
  let (b, _, a) = self.model(st)
  let flat = 1.0e-8 * stiffness
  if surely_least(b, a, nx, m, flat, stiffness) {
    return None
  }
  guard mirrors(a, m, nx) is Some(mirrors) else { return None }
  let free = nx - m
  for k, mirror in mirrors {
    let (v, vv) = mirror
    for j in 0..<nx {
      let mut dot = 0.0
      for r, vr in v {
        dot += vr * b[(k + r) * nx + j]
      }
      if dot != 0.0 {
        for r, vr in v {
          b[(k + r) * nx + j] -= 2.0 * dot / vv * vr
        }
      }
    }
    for i in 0..<nx {
      let mut dot = 0.0
      for c, vc in v {
        dot += vc * b[i * nx + k + c]
      }
      if dot != 0.0 {
        for c, vc in v {
          b[i * nx + k + c] -= 2.0 * dot / vv * vc
        }
      }
    }
  }
  let reduced = (shift : Double) => {
    let out = FixedArray::make(free * free, 0.0)
    for p in 0..<free {
      for q in 0..<free {
        out[p * free + q] = 0.5 *
          (b[(m + p) * nx + m + q] + b[(m + q) * nx + m + p])
      }
      out[p * free + p] += shift
    }
    out
  }
  if is_positive(reduced(flat), free) {
    return None
  }
  let mut shift = 2.0 * flat
  while !is_positive(reduced(shift), free) {
    shift *= 4.0
    if shift > 1.0e12 * stiffness {
      return None
    }
  }
  // The lowest curvature, by solving again and again just below it.
  let mut x = FixedArray::makei(free, i => 1.0 + 0.1 * (i % 7).to_double())
  for _ in 0..<12 {
    guard lu_solve(reduced(0.999 * shift), free, x) is Some(next) else {
      return None
    }
    let mut sum = 0.0
    for v in next {
      sum += v * v
    }
    let norm = sum.sqrt()
    if !(norm > 0.0) {
      return None
    }
    x = FixedArray::makei(free, i => next[i] / norm)
  }
  let dx = FixedArray::makei(nx, i => if i < m { 0.0 } else { x[i - m] })
  for k = mirrors.length() - 1; k >= 0; k = k - 1 {
    let (v, vv) = mirrors[k]
    let mut dot = 0.0
    for r, vr in v {
      dot += vr * dx[k + r]
    }
    for r, vr in v {
      dx[k + r] -= 2.0 * dot / vv * vr
    }
  }
  Some(dx)
}

///|
/// The state with the least change of ways that brings each span back to its anchor and the held
/// point to its wall. `None` when that can't be.
fn Problem::project(self : Problem, from : State) -> State? {
  let st : State = {
    t: from.t.map(ts => ts.copy()),
    mu: from.mu,
    reaction: from.reaction,
  }
  // The wall's part and the spans' move each other, so that one takes turns.
  let rounds = if self.wall is Some(_) { 300 } else { 30 }
  for _ in 0..<rounds {
    let c = self.residual(st)
    if largest(c) <= 1.0e-12 * self.scale {
      return Some(st)
    }
    for s in 0..<self.chords.length() {
      let r = self.rows[s]
      if r < 0 {
        continue
      }
      let h = self.step(s)
      let ts = st.t[s]
      // h² Σ (1 − t tᵀ), by its six different numbers.
      let mut xx = 0.0
      let mut xy = 0.0
      let mut xz = 0.0
      let mut yy = 0.0
      let mut yz = 0.0
      let mut zz = 0.0
      for i, t in ts {
        if self.cols[s][i] < 0 {
          continue
        }
        xx += h * h * (1.0 - t.x * t.x)
        xy += h * h * (0.0 - t.x * t.y)
        xz += h * h * (0.0 - t.x * t.z)
        yy += h * h * (1.0 - t.y * t.y)
        yz += h * h * (0.0 - t.y * t.z)
        zz += h * h * (1.0 - t.z * t.z)
      }
      guard solve3(
          { x: xx, y: xy, z: xz, },
          { x: xy, y: yy, z: yz, },
          { x: xz, y: yz, z: zz, },
          { x: c[r], y: c[r + 1], z: c[r + 2], },
        )
        is Some(y) else {
        return None
      }
      for i, t in ts {
        if self.cols[s][i] < 0 {
          continue
        }
        let along = y - t.scale(t.dot(y))
        guard (t - along.scale(h)).normalized() is Some(t) else { return None }
        ts[i] = t
      }
    }
    if self.wall is Some((wall, on)) {
      let miss = wall.clearance(self.held_at(st, on))
      if miss.abs() > 0.0 && self.held_normal(st) is Some(normal) {
        let (s, node) = on
        let h = self.step(s)
        let ts = st.t[s]
        let mut sum = 0.0
        for i in 0..<node {
          if self.cols[s][i] >= 0 {
            let along = ts[i].dot(normal)
            sum += h * h * (1.0 - along * along)
          }
        }
        if sum > 1.0e-18 * self.scale * self.scale {
          let y = miss / sum
          for i in 0..<node {
            if self.cols[s][i] >= 0 {
              let along = normal - ts[i].scale(ts[i].dot(normal))
              guard (ts[i] - along.scale(y * h)).normalized() is Some(t) else {
                return None
              }
              ts[i] = t
            }
          }
        }
      }
    }
  }
  if largest(self.residual(st)) <= 1.0e-9 * self.scale {
    Some(st)
  } else {
    None
  }
}

///|
/// The state a part of a step on.
fn Problem::moved(
  self : Problem,
  st : State,
  dx : FixedArray[Double],
  part : Double,
) -> State? {
  let t = st.t.map(ts => ts.copy())
  for s, ts in t {
    for i, v in ts {
      let c = self.cols[s][i]
      if c < 0 {
        continue
      }
      let (u, w) = square_pair(v)
      guard (v + u.scale(part * dx[c]) + w.scale(part * dx[c + 1])).normalized()
        is Some(v) else {
        return None
      }
      ts[i] = v
    }
  }
  Some({ t, mu: st.mu, reaction: st.reaction, })
}

///|
fn Problem::shape(self : Problem, st : State, steps : Int32) -> Shape {
  let ways = st.t.map(ts => ts.copy())
  let spans = self.chords.length()
  // A span of no length goes the way that the cable does there.
  for s in 0..<spans {
    if self.lengths[s] > 0.0 {
      continue
    }
    let mut along : @values.Vec3? = None
    for k = s - 1; k >= 0 && along is None; k = k - 1 {
      if self.lengths[k] > 0.0 {
        along = Some(st.t[k][self.n[k] - 1])
      }
    }
    for k = s + 1; k < spans && along is None; k = k + 1 {
      if self.lengths[k] > 0.0 {
        along = Some(st.t[k][0])
      }
    }
    if along is Some(along) {
      ways[s] = Array::make(self.n[s], along)
    }
  }
  let list = Array::makei(spans, s => {
    let h = self.step(s)
    let mut p = self.anchors[s]
    let points = [p]
    for v in st.t[s] {
      p = p + v.scale(h)
      points.push(p)
    }
    points[points.length() - 1] = self.anchors[s + 1]
    ({ length: self.lengths[s], points, ways: ways[s], } : SpanShape)
  })
  { spans: list, energy: self.energy(st), steps, taut: self.taut, }
}

///|
/// The turn by the least angle that takes one way to another.
fn least_rotation(
  from : @values.Vec3,
  to : @values.Vec3,
) -> (@values.Vec3) -> @values.Vec3 {
  let up : @values.Vec3 = { x: 0.0, y: 0.0, z: 1.0, }
  let (axis, sin, cos) = match (from.normalized(), to.normalized()) {
    (Some(a), Some(b)) => {
      let cross = a.cross(b)
      let cos = a.dot(b)
      match cross.normalized() {
        Some(axis) => (axis, cross.len(), cos)
        // Opposite: half a turn about anything square to it.
        None if cos < 0.0 =>
          (a.any_perp().normalized().unwrap_or(up), 0.0, -1.0)
        None => (up, 0.0, 1.0)
      }
    }
    _ => (up, 0.0, 1.0)
  }
  v => {
    v.scale(cos) +
    axis.cross(v).scale(sin) +
    axis.scale(axis.dot(v) * (1.0 - cos))
  }
}

///|
/// Two ways of length 1 square to `v` and to each other.
fn square_pair(v : @values.Vec3) -> (@values.Vec3, @values.Vec3) {
  let u = v.any_perp().normalized().unwrap_or({ x: 1.0, y: 0.0, z: 0.0, })
  (u, v.cross(u))
}

///|
/// The reflections, one after the other, that take the `m` rows of `a` to the first `m` axes: the
/// k-th acts from the k-th number on. `None` when the rows depend on each other.
fn mirrors(
  a : FixedArray[Double],
  m : Int32,
  nx : Int32,
) -> Array[(Array[Double], Double)]? {
  if m > nx {
    return None
  }
  let w = FixedArray::make(nx * m, 0.0)
  for k in 0..<m {
    for i in 0..<nx {
      w[i * m + k] = a[k * nx + i]
    }
  }
  let out = []
  let mut largest = 0.0
  for k in 0..<m {
    let v = Array::makei(nx - k, i => w[(k + i) * m + k])
    let mut sum = 0.0
    for x in v {
      sum += x * x
    }
    let norm = sum.sqrt()
    largest = most(largest, norm)
    if !(norm > 1.0e-13 * largest) {
      return None
    }
    v[0] -= if v[0] > 0.0 { -norm } else { norm }
    let mut vv = 0.0
    for x in v {
      vv += x * x
    }
    if !(vv > 0.0) {
      return None
    }
    for j in k..<m {
      let mut dot = 0.0
      for r, vr in v {
        dot += vr * w[(k + r) * m + j]
      }
      for r, vr in v {
        w[(k + r) * m + j] -= 2.0 * dot / vv * vr
      }
    }
    out.push((v, vv))
  }
  Some(out)
}

///|
/// The pivots of a symmetric matrix that is 0 but for `wide` places beside its diagonal, and its
/// factor below them, `wide` numbers a row. `None` where a pivot is next to nothing.
fn banded_factor(
  at : (Int32, Int32) -> Double,
  n : Int32,
  wide : Int32,
  tiny : Double,
) -> (FixedArray[Double], FixedArray[Double])? {
  let d = FixedArray::make(n, 0.0)
  // The place (i, j) is at i · wide + j - i + wide.
  let l = FixedArray::make(n * wide, 0.0)
  for i in 0..<n {
    let first = if i > wide { i - wide } else { 0 }
    for j in first..<=i {
      let mut v = at(i, j)
      let from = if j > wide && j - wide > first { j - wide } else { first }
      for k in from..<j {
        v -= l[i * wide + k - i + wide] * l[j * wide + k - j + wide] * d[k]
      }
      if j < i {
        l[i * wide + j - i + wide] = v / d[j]
      } else if v.abs() > tiny {
        d[i] = v
      } else {
        return None
      }
    }
  }
  Some((d, l))
}

///|
/// Whether the energy surely curves up wherever the constraints hold: the matrix of the energy
/// `b`, with `flat` more on its diagonal, and the constraints `a` beside it have together as many
/// negative pivots as there are constraints. False also where the pivots don't tell.
fn surely_least(
  b : FixedArray[Double],
  a : FixedArray[Double],
  nx : Int32,
  m : Int32,
  flat : Double,
  stiffness : Double,
) -> Bool {
  // Only neighbours have to do with each other.
  let mut wide = 1
  for i in 0..<nx {
    for j in 0..<(i - wide) {
      if b[i * nx + j] != 0.0 || b[j * nx + i] != 0.0 {
        wide = i - j
        break
      }
    }
  }
  if wide > 16 {
    return false
  }
  let energy = (i : Int32, j : Int32) => {
    0.5 * (b[i * nx + j] + b[j * nx + i]) + (if i == j { flat } else { 0.0 })
  }
  guard banded_factor(energy, nx, wide, 1.0e-10 * stiffness) is Some((d, l)) else {
    return false
  }
  let y = FixedArray::make(m * nx, 0.0)
  for r in 0..<m {
    for i in 0..<nx {
      let mut v = a[r * nx + i]
      for k in (if i > wide { i - wide } else { 0 })..<i {
        v -= l[i * wide + k - i + wide] * y[r * nx + k]
      }
      y[r * nx + i] = v
    }
  }
  let mut size = 0.0
  let rest = FixedArray::make(m * m, 0.0)
  for r in 0..<m {
    for q in 0..<=r {
      let mut sum = 0.0
      for i in 0..<nx {
        sum -= y[r * nx + i] * y[q * nx + i] / d[i]
      }
      rest[r * m + q] = sum
    }
    size = most(size, rest[r * m + r].abs())
  }
  guard banded_factor((i, j) => rest[i * m + j], m, m, 1.0e-10 * size)
    is Some((e, _)) else {
    return false
  }
  let below = (list : FixedArray[Double]) => {
    list.iter().filter(v => v < 0.0).count()
  }
  below(d) + below(e) == m
}

///|
/// Whether a symmetric matrix is positive: its Cholesky factors exist. Overwrites it.
fn is_positive(a : FixedArray[Double], n : Int32) -> Bool {
  for j in 0..<n {
    let mut d = a[j * n + j]
    for k in 0..<j {
      d -= a[j * n + k] * a[j * n + k]
    }
    if !(d > 0.0) {
      return false
    }
    let d = d.sqrt()
    a[j * n + j] = d
    for i in (j + 1)..<n {
      let mut s = a[i * n + j]
      for k in 0..<j {
        s -= a[i * n + k] * a[j * n + k]
      }
      a[i * n + j] = s / d
    }
  }
  true
}

///|
/// `m y = b` for a matrix given by its columns. `None` when it has no inverse at its size.
fn solve3(
  c0 : @values.Vec3,
  c1 : @values.Vec3,
  c2 : @values.Vec3,
  b : @values.Vec3,
) -> @values.Vec3? {
  let det = c0.dot(c1.cross(c2))
  let mut size = 0.0
  for c in [c0, c1, c2] {
    size = most(size, most(c.x.abs(), most(c.y.abs(), c.z.abs())))
  }
  if !(det.abs() > 1.0e-14 * size * size * size) {
    return None
  }
  let k = 1.0 / det
  Some({
    x: b.dot(c1.cross(c2)) * k,
    y: c0.dot(b.cross(c2)) * k,
    z: c0.dot(c1.cross(b)) * k,
  })
}

///|
/// `a x = b` by elimination, with the largest number of each column first. Overwrites `a`. `None`
/// where that is as good as 0. What is 0 at the right of a row is passed over, but for the last
/// `tail` columns.
fn lu_solve(
  a : FixedArray[Double],
  n : Int32,
  b : FixedArray[Double],
  tail~ : Int32 = 0,
) -> FixedArray[Double]? {
  let b = FixedArray::makei(n, i => b[i])
  let tiny = 1.0e-15 * most(largest(a), 1.0e-300)
  let side = n - tail
  // Where the numbers of each row end, before the tail.
  let ends = FixedArray::makei(n, r => {
    let mut end = side
    while end > 0 && a[r * n + end - 1] == 0.0 {
      end -= 1
    }
    end
  })
  for col in 0..<n {
    let mut pivot = col
    for r in (col + 1)..<n {
      if a[r * n + col].abs() >= a[pivot * n + col].abs() {
        pivot = r
      }
    }
    if !(a[pivot * n + col].abs() > tiny) {
      return None
    }
    if pivot != col {
      for k in 0..<n {
        let v = a[col * n + k]
        a[col * n + k] = a[pivot * n + k]
        a[pivot * n + k] = v
      }
      let v = b[col]
      b[col] = b[pivot]
      b[pivot] = v
      let end = ends[col]
      ends[col] = ends[pivot]
      ends[pivot] = end
    }
    let end = ends[col]
    let p = a[col * n + col]
    for r in (col + 1)..<n {
      let factor = a[r * n + col] / p
      if factor == 0.0 {
        continue
      }
      let from = col * n
      let to = r * n
      for k in (col + 1)..<end {
        a[to + k] -= factor * a[from + k]
      }
      for k in (if col < side { side } else { col + 1 })..<n {
        a[to + k] -= factor * a[from + k]
      }
      if ends[r] < end {
        ends[r] = end
      }
      b[r] -= factor * b[col]
    }
  }
  for i = n - 1; i >= 0; i = i - 1 {
    let mut s = b[i]
    for k in (i + 1)..<n {
      s -= a[i * n + k] * b[k]
    }
    b[i] = s / a[i * n + i]
  }
  for v in b {
    if !@values.is_finite(v) {
      return None
    }
  }
  Some(b)
}
