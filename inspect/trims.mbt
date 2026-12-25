// Ported from crates/kernel-solidcore/src/iso.rs (`FaceTrims`): the stretches of a line of a
// face's parameters that lie inside its loops.

///|
/// An edge of a loop in the face's parameters; the points are (u·w, v·w, w).
priv struct Trim {
  knots : Array[Double]
  degree : Int32
  points : Array[@values.Vec3]
}

///|
/// A piece of a loop that turns neither in u nor in v; without a trim it is the straight line
/// that closes the loop there, on a pole.
priv struct Reach {
  trim : Trim?
  start : (Double, (Double, Double))
  end : (Double, (Double, Double))
}

///|
/// A face's surface and its loops in the parameters.
priv struct Trims {
  surface : @brep.Surface
  surf : Surf
  domain : ((Double, Double), (Double, Double))
  reaches : Array[Reach]
  /// How often the surface goes round itself over its period in u and in v: a strip of a thread
  /// is cut from one that is wound many times.
  winds : (Int32, Int32)
}

///|
fn Trim::of(curve : @brep.Curve2) -> Trim raise Refused {
  let (knots, points) = match curve {
    Spline(knots~, points~) =>
      (knots, points.map(p => @values.vec3(p.x, p.y, 1.0)))
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous)
  }
  let n = points.length()
  let degree = knots.length() - n - 1
  if degree < 1 ||
    degree > @nurbs.MAX_SPLINE_DEGREE ||
    n <= degree ||
    !(knots[degree] < knots[n]) ||
    !knots.iter().all(k => k.is_finite()) ||
    !points.iter().all(p => p.is_finite() && p.z > 0.0) {
    raise Refused("the face's outline is not sound")
  }
  { knots, degree, points, }
}

///|
fn Trim::at(self : Trim, t : Double) -> (Double, Double) raise Refused {
  guard functions(self.knots, self.degree, self.points.length(), t, 0)
    is Some((first, b)) else {
    raise Refused("the face's outline is not sound")
  }
  let mut sum = @values.vec3(0.0, 0.0, 0.0)
  for k in 0..<=self.degree {
    sum = sum + self.points[first + k].scale(b[0][k])
  }
  (sum.x / sum.z, sum.y / sum.z)
}

///|
/// The Bézier points of the piece between the knots `span` and `span + 1`.
fn Trim::piece(self : Trim, span : Int32) -> Array[@values.Vec3] {
  let p = self.degree
  let knots = self.knots
  let (a, b) = (knots[span], knots[span + 1])
  Array::makei(p + 1, j => {
    let d = Array::makei(p + 1, k => self.points[span - p + k])
    for r in 1..<=p {
      let t = if r <= p - j { a } else { b }
      for k = p; k >= r; k = k - 1 {
        let lo = knots[span - p + k]
        let hi = knots[span + 1 + k - r]
        let f = (t - lo) / (hi - lo)
        d[k] = d[k - 1].scale(1.0 - f) + d[k].scale(f)
      }
    }
    d[p]
  })
}

///|
/// The places in 0…1 where a polynomial by its Bernstein numbers changes sign, in order.
fn sign_changes(
  numbers : Array[Double],
  lo : Double,
  hi : Double,
  small : Double,
  out : Array[Double],
) -> Unit {
  let mut changes = 0
  let mut last = 0.0
  for x in numbers {
    if x.abs() > small {
      if last * x < 0.0 {
        changes += 1
      }
      last = x
    }
  }
  if changes == 0 {
    return
  }
  let mid = 0.5 * (lo + hi)
  if hi - lo <= 1.0e-15 || mid == lo || mid == hi {
    out.push(mid)
    return
  }
  // Halved by de Casteljau.
  let n = numbers.length()
  let left = Array::make(n, 0.0)
  let work = numbers.copy()
  for r in 0..<n {
    left[r] = work[0]
    for k in 0..<(n - 1 - r) {
      work[k] = 0.5 * (work[k] + work[k + 1])
    }
  }
  let right = work
  let before = out.length()
  sign_changes(left, lo, mid, small, out)
  let found = out.length() > before
  let middle = left[n - 1].abs() <= small
  let after = out.length()
  sign_changes(right, mid, hi, small, out)
  // A change right at the cut shows in neither half.
  if middle && !found && out.length() == after {
    out.push(mid)
  }
}

///|
/// The parameters between which u and v each only rise or only fall, the ends included.
fn Trim::turns(self : Trim) -> Array[Double] {
  let n = self.points.length()
  let out = [self.knots[self.degree]]
  for span in self.degree..<n {
    let (a, b) = (self.knots[span], self.knots[span + 1])
    if !(b > a) {
      continue
    }
    let points = self.piece(span)
    let found : Array[Double] = []
    for axis in 0..<2 {
      let x = points.map(q => if axis == 0 { q.x } else { q.y })
      let w = points.map(q => q.z)
      // The numerator of the derivative of x/w, of degree 2p − 1 without the factor p.
      let p = self.degree
      let numbers = Array::make(2 * p, 0.0)
      let mut size = 0.0
      for i in 0..<p {
        for j in 0..<=p {
          let part = choose(p - 1, i) * choose(p, j) / choose(2 * p - 1, i + j)
          numbers[i + j] += part *
            ((x[i + 1] - x[i]) * w[j] - x[j] * (w[i + 1] - w[i]))
          size = size.fmax((x[j] * w[i]).abs())
        }
      }
      sign_changes(numbers, 0.0, 1.0, 1.0e-15 * size, found)
    }
    found.sort()
    for f in found {
      let t = a + (b - a) * f
      if t > out[out.length() - 1] && t < b {
        out.push(t)
      }
    }
    out.push(b)
  }
  out
}

///|
/// The coordinate held along a line, and the one that runs.
fn along(p : (Double, Double), axis : Int32) -> Double {
  if axis == 0 {
    p.0
  } else {
    p.1
  }
}

///|
/// Whether the whole piece lies on the line where the coordinate `held` is `fixed`: by its
/// control points, since a point that only touches it has no length.
fn Reach::lies_on(self : Reach, held : Int32, fixed : Double) -> Bool {
  if along(self.start.1, held) != fixed || along(self.end.1, held) != fixed {
    return false
  }
  guard self.trim is Some(trim) else { return true }
  let t = self.start.0.fmin(self.end.0)
  let span = @nurbs.span_of(trim.knots, trim.degree, trim.points.length(), t)
  for k in (span - trim.degree)..<=span {
    let p = trim.points[k]
    if along((p.x / p.z, p.y / p.z), held) != fixed {
      return false
    }
  }
  true
}

///|
/// Where the piece crosses the line, by the coordinate that runs. A corner two pieces share
/// counts once where the loop crosses there, and twice or not at all where it only touches.
fn Reach::crossing(
  self : Reach,
  held : Int32,
  fixed : Double,
) -> Double? raise Refused {
  let mut a = self.start.0
  let mut b = self.end.0
  let (p, q) = (self.start.1, self.end.1)
  let (ph, qh) = (along(p, held), along(q, held))
  if (ph > fixed) == (qh > fixed) {
    return None
  }
  let run = 1 - held
  if ph == fixed {
    return Some(along(p, run))
  }
  if qh == fixed {
    return Some(along(q, run))
  }
  guard self.trim is Some(trim) else {
    let f = (fixed - ph) / (qh - ph)
    return Some(along(p, run) + f * (along(q, run) - along(p, run)))
  }
  for _ in 0..<80 {
    let m = 0.5 * a + 0.5 * b
    if m == a || m == b {
      break
    }
    let point = trim.at(m)
    let x = along(point, held)
    if x == fixed {
      return Some(along(point, run))
    }
    if (x > fixed) == (ph > fixed) {
      a = m
    } else {
      b = m
    }
  }
  Some(along(trim.at(0.5 * a + 0.5 * b), run))
}

///|
fn Trims::of(body : @brep.Brep, face : Int32) -> Trims raise Refused {
  guard body.faces.get(face) is Some(f) else {
    raise Refused("the body has no face \{face}")
  }
  let reaches : Array[Reach] = []
  for wire in f.loops {
    guard wire is Edges(edges~) else { continue }
    let mut first : (Double, Double)? = None
    let mut last : (Double, Double)? = None
    for edge in edges {
      let trim = Trim::of(edge.pcurve)
      let stations = trim.turns()
      if !edge.forward {
        stations.rev_in_place()
      }
      let mut previous : (Double, (Double, Double))? = None
      for t in stations {
        let uv = trim.at(t)
        let end = (t, uv)
        match previous {
          Some(start) => reaches.push({ trim: Some(trim), start, end, })
          None =>
            if last is Some(from) && from != uv {
              reaches.push({ trim: None, start: (0.0, from), end, })
            }
        }
        if first is None {
          first = Some(uv)
        }
        previous = Some(end)
        last = Some(uv)
      }
    }
    if last is Some(p) && first is Some(q) && p != q {
      reaches.push({ trim: None, start: (0.0, p), end: (1.0, q), })
    }
  }
  let surf = Surf::of(f)
  {
    surface: f.parameters(),
    surf,
    domain: f.domain,
    reaches,
    winds: surf.winds(f.domain),
  }
}

///|
/// The box round the face's loops in the parameters.
fn Trims::extent(self : Trims) -> ((Double, Double), (Double, Double)) {
  let inf = 1.0 / 0.0
  let mut u0 = inf
  let mut u1 = -inf
  let mut v0 = inf
  let mut v1 = -inf
  for r in self.reaches {
    for p in [r.start.1, r.end.1] {
      u0 = u0.fmin(p.0)
      u1 = u1.fmax(p.0)
      v0 = v0.fmin(p.1)
      v1 = v1.fmax(p.1)
    }
  }
  let ((a0, a1), (b0, b1)) = self.domain
  ((u0.fmax(a0), u1.fmin(a1)), (v0.fmax(b0), v1.fmin(b1)))
}

///|
/// The stretches inside the face of the line along u (or along v) where the other parameter is
/// `fixed`, in order.
fn Trims::ranges(
  self : Trims,
  along_u : Bool,
  fixed : Double,
) -> Array[(Double, Double)] raise Refused {
  let held = if along_u { 1 } else { 0 }
  let run = 1 - held
  let (lo, hi) = if along_u { self.domain.0 } else { self.domain.1 }
  let cuts : Array[Double] = []
  let stretches : Array[(Double, Double)] = []
  for r in self.reaches {
    if r.crossing(held, fixed) is Some(at) {
      cuts.push(at)
    } else if r.lies_on(held, fixed) {
      let (a, b) = (along(r.start.1, run), along(r.end.1, run))
      stretches.push((a.fmin(b), a.fmax(b)))
    }
  }
  cuts.sort()
  if cuts.length() % 2 != 0 {
    raise Refused("the face's outline does not close")
  }
  for k = 0; k < cuts.length(); k = k + 2 {
    stretches.push((cuts[k], cuts[k + 1]))
  }
  stretches.sort_by((a, b) => a.0.compare(b.0))
  let out : Array[(Double, Double)] = []
  for s in stretches {
    let (a, b) = (s.0.fmax(lo), s.1.fmin(hi))
    if a < b {
      // The two trims at one corner can differ by a rounding or two.
      if out.last() is Some(last) &&
        a - last.1 <= 1.8e-15 * a.abs().fmax(last.1.abs()) {
        out[out.length() - 1] = (last.0, last.1.fmax(b))
      } else {
        out.push((a, b))
      }
    }
  }
  out
}

///|
/// Whether the point lies in the face, its outline included, on the line along u through it or
/// on the one along v.
fn Trims::contains(self : Trims, uv : (Double, Double)) -> Bool {
  let periods = self.surf.periods()
  let wrap = (x : Double, range : (Double, Double), period : Double?) => {
    match period {
      Some(p) => {
        let x = range.0 + (x - range.0 - ((x - range.0) / p).floor() * p)
        if x > range.1 + 1.0e-12 {
          x - p
        } else {
          x
        }
      }
      None => x
    }
  }
  let u = wrap(uv.0, self.domain.0, periods.0)
  let v = wrap(uv.1, self.domain.1, periods.1)
  if u < self.domain.0.0 ||
    u > self.domain.0.1 ||
    v < self.domain.1.0 ||
    v > self.domain.1.1 {
    return false
  }
  for line in [(true, v, u), (false, u, v)] {
    let ranges = self.ranges(line.0, line.1) catch { _ => continue }
    if ranges.iter().any(r => line.2 >= r.0 && line.2 <= r.1) {
      return true
    }
  }
  false
}

///|
/// Whether the place of the surface at these parameters lies in the face, by whichever of its
/// parameters.
fn Trims::covers(self : Trims, uv : (Double, Double)) -> Bool {
  let periods = self.surf.periods()
  let step = (period : Double?, winds : Int32) => {
    period.unwrap_or(0.0) / winds.to_double()
  }
  let u = step(periods.0, self.winds.0)
  let v = step(periods.1, self.winds.1)
  for i in 0..<self.winds.0 {
    for j in 0..<self.winds.1 {
      if self.contains((uv.0 + u * i.to_double(), uv.1 + v * j.to_double())) {
        return true
      }
    }
  }
  false
}

///|
/// Whether no loop runs through the box or along it.
fn Trims::clear_of(
  self : Trims,
  u : (Double, Double),
  v : (Double, Double),
) -> Bool {
  self.reaches
  .iter()
  .all(r => {
    let (p, q) = (r.start.1, r.end.1)
    p.0.fmax(q.0) < u.0 ||
    p.0.fmin(q.0) > u.1 ||
    p.1.fmax(q.1) < v.0 ||
    p.1.fmin(q.1) > v.1
  })
}
