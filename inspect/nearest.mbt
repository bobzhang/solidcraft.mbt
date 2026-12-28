// The nearest points of two bodies on their own surfaces and curves, for what between/ knows by
// its meshes only. New in this port; the original asks its kernel (`body_distance`).

///|
/// What a nearest point can be on, with where to look from.
priv enum Spot {
  OnFace(Surf, Trims, (Double, Double))
  OnEdge(@brep.Curve, (Double, Double), Double)
  /// A place that stays where it is.
  Fixed(@values.Vec3)
}

///|
priv struct FaceKit {
  surf : Surf
  trims : Trims
  seeds : Array[((Double, Double), @values.Vec3)]
  edges : Array[EdgeKit]
}

///|
priv struct EdgeKit {
  curve : @brep.Curve
  interval : (Double, Double)
  seeds : Array[(Double, @values.Vec3)]
}

///|
/// Places looked at along an edge, for each piece of its curve.
const ALONG : Int32 = 24

///|
fn EdgeKit::of(edge : @brep.Edge) -> EdgeKit? {
  let curve = edge.parameters()
  let interval = edge.interval
  let knots = match curve {
    Spline(knots~, ..) | RationalSpline(knots~, ..) =>
      knots_inside(knots, interval, None)
    _ => []
  }
  let ends = [interval.0, ..knots, interval.1]
  let seeds = []
  for i in 1..<ends.length() {
    for k in 0..<=ALONG {
      let t = ends[i - 1] +
        (ends[i] - ends[i - 1]) * k.to_double() / ALONG.to_double()
      match (curve_jet(curve, t) catch { _ => None }) {
        Some((p, _, _)) => seeds.push((t, p))
        None => return None
      }
    }
  }
  Some({ curve, interval, seeds, })
}

///|
/// `among`: the edges it has, where they are known.
fn FaceKit::of(body : @brep.Brep, i : Int32, among? : Array[Int32]) -> FaceKit? {
  let face = body.faces[i]
  let own = match among {
    Some(list) => list.map(e => body.edges[e])
    None =>
      body.edges.filter(edge => {
        edge.uses.filter(used => used.face == i).length() == 1
      })
  }
  let edges = []
  for edge in own {
    guard EdgeKit::of(edge) is Some(kit) else { return None }
    edges.push(kit)
  }
  let surf = Surf::of(face) catch { _ => return None }
  let trims = Trims::of(body, i) catch { _ => return None }
  let seeds = seeds(surf, face.domain)
  guard !seeds.is_empty() else { return None }
  Some({ surf, trims, seeds, edges, })
}

///|
/// Where the surface comes to a tip at `uv`, all of one parameter's range is one point: that point
/// as a place, and places round it.
fn FaceKit::beside_tip(
  self : FaceKit,
  uv : (Double, Double),
  d : Array[Array[@values.Vec3]],
  out : Array[Spot],
) -> Unit {
  let ((u0, u1), (v0, v1)) = self.trims.domain
  let across = (d[1][0].len() * (u1 - u0), d[0][1].len() * (v1 - v0))
  let least = 1.0e-6 * across.0.fmax(across.1)
  let round = across.0 <= least
  guard round || across.1 <= least else { return }
  if self.trims.covers(uv) {
    out.push(Fixed(d[0][0]))
  }
  // A little way in from the tip.
  let into = (x : Double, lo : Double, hi : Double) => {
    x + 1.0e-3 * (0.5 * (lo + hi) - x)
  }
  for k in 0..<8 {
    let part = (k.to_double() + 0.5) / 8.0
    let start = if round {
      (u0 + (u1 - u0) * part, into(uv.1, v0, v1))
    } else {
      (into(uv.0, u0, u1), v0 + (v1 - v0) * part)
    }
    out.push(OnFace(self.surf, self.trims, start))
  }
}

///|
/// What the point `p`, `reach` or less off the face, can stand for: the face and the edges
/// beside it.
fn FaceKit::places(
  self : FaceKit,
  p : @values.Vec3,
  reach : Double,
) -> Array[Spot] {
  let out = []
  let mut start = self.seeds[0]
  for s in self.seeds {
    if (s.1 - p).len() < (start.1 - p).len() {
      start = s
    }
  }
  if self.surf.nearest(p, start.0) is Some(uv) &&
    self.surf.partials(uv.0, uv.1, 1) is Some(d) &&
    (d[0][0] - p).len() <= reach {
    out.push(Spot::OnFace(self.surf, self.trims, uv))
    self.beside_tip(uv, d, out)
  }
  for edge in self.edges {
    let mut start = edge.seeds[0]
    let mut step = 0.0
    for i, s in edge.seeds {
      if i > 0 {
        step = step.fmax((s.1 - edge.seeds[i - 1].1).len())
      }
      if (s.1 - p).len() < (start.1 - p).len() {
        start = s
      }
    }
    if (start.1 - p).len() <= reach + step {
      out.push(OnEdge(edge.curve, edge.interval, start.0))
    }
  }
  out
}

///|
/// A point with its derivatives, first and second, by the one or two parameters it has.
priv struct Jet {
  p : @values.Vec3
  d : Array[@values.Vec3]
  dd : Array[Array[@values.Vec3]]
}

///|
fn Spot::start(self : Spot) -> Array[Double] {
  match self {
    OnFace(_, _, uv) => [uv.0, uv.1]
    OnEdge(_, _, t) => [t]
    Fixed(_) => []
  }
}

///|
/// The range each parameter stays in; none for one that comes round.
fn Spot::ranges(self : Spot) -> Array[(Double, Double)?] {
  match self {
    OnFace(surf, trims, _) => {
      let periods = surf.periods()
      let of = (range : (Double, Double), period : Double?) => {
        match period {
          Some(_) => None
          None => Some(range)
        }
      }
      [of(trims.domain.0, periods.0), of(trims.domain.1, periods.1)]
    }
    OnEdge(_, interval, _) => [Some(interval)]
    Fixed(_) => []
  }
}

///|
fn Spot::jet(self : Spot, at : Array[Double]) -> Jet? {
  match self {
    OnFace(surf, _, _) =>
      match surf.partials(at[0], at[1], 2) {
        Some(d) =>
          Some({
            p: d[0][0],
            d: [d[1][0], d[0][1]],
            dd: [[d[2][0], d[1][1]], [d[1][1], d[0][2]]],
          })
        None => None
      }
    OnEdge(curve, _, _) =>
      match (curve_jet(curve, at[0]) catch { _ => None }) {
        Some((p, d, dd)) => Some({ p, d: [d], dd: [[dd]], })
        None => None
      }
    Fixed(p) => Some({ p, d: [], dd: [], })
  }
}

///|
/// Whether the place is on the body: in the face's outline.
fn Spot::holds(self : Spot, at : Array[Double]) -> Bool {
  match self {
    OnFace(_, trims, _) => trims.covers((at[0], at[1]))
    OnEdge(_, _, _) | Fixed(_) => true
  }
}

///|
/// Solves the symmetric `h x = -g`; none where `h` isn't positive.
fn downhill(h : Array[Array[Double]], g : Array[Double]) -> Array[Double]? {
  let n = g.length()
  let l = Array::makei(n, _ => Array::make(n, 0.0))
  for i in 0..<n {
    for j in 0..<=i {
      let mut sum = h[i][j]
      for k in 0..<j {
        sum -= l[i][k] * l[j][k]
      }
      if i == j {
        if !(sum > 1.0e-15 * h[i][i].abs()) {
          return None
        }
        l[i][i] = sum.sqrt()
      } else {
        l[i][j] = sum / l[j][j]
      }
    }
  }
  let x = g.map(v => -v)
  for i in 0..<n {
    for k in 0..<i {
      x[i] -= l[i][k] * x[k]
    }
    x[i] /= l[i][i]
  }
  for i = n - 1; i >= 0; i = i - 1 {
    for k in (i + 1)..<n {
      x[i] -= l[k][i] * x[k]
    }
    x[i] /= l[i][i]
  }
  Some(x)
}

///|
/// The nearest points of the two places near where they start.
fn settle(
  a : Spot,
  b : Spot,
  size : Double,
) -> (Double, @values.Vec3, @values.Vec3)? {
  match settle_free(a, b, size) {
    Some((d, p, q, true)) => Some((d, p, q))
    _ => None
  }
}

///|
/// The same on the whole surfaces, and whether both points lie on the faces themselves.
fn settle_free(
  a : Spot,
  b : Spot,
  size : Double,
) -> (Double, @values.Vec3, @values.Vec3, Bool)? {
  settle_from(a, b, size, [..a.start(), ..b.start()], 4)
}

///|
/// The same from the parameters `start`, turning at poles at most `hops` times.
fn settle_from(
  a : Spot,
  b : Spot,
  size : Double,
  start : Array[Double],
  hops : Int32,
) -> (Double, @values.Vec3, @values.Vec3, Bool)? {
  let split = a.start().length()
  let ranges = [..a.ranges(), ..b.ranges()]
  let n = ranges.length()
  let jets = (at : Array[Double]) => {
    match (a.jet(at[:split].to_owned()), b.jet(at[split:].to_owned())) {
      (Some(x), Some(y)) => Some((x, y))
      _ => None
    }
  }
  let mut at = start
  guard jets(at) is Some(first) else { return None }
  let mut here = first
  let mut damp = 0.0
  let mut rests = false
  let gaps = [(here.0.p - here.1.p).len()]
  for _ in 0..<200 {
    let (x, y) = here
    let r = x.p - y.p
    // Along each parameter: how the difference changes, and changes again.
    let way = [..x.d, ..y.d.map(d => -d)]
    let g = way.map(d => r.dot(d))
    let held = Array::makei(n, i => {
      if way[i].len() <= 1.0e-12 * size {
        return true
      }
      match ranges[i] {
        Some((lo, hi)) =>
          (at[i] <= lo && g[i] >= 0.0) || (at[i] >= hi && g[i] <= 0.0)
        None => false
      }
    })
    let h = Array::makei(n, i => {
      Array::makei(n, j => {
        if held[i] || held[j] {
          return if i == j { 1.0 } else { 0.0 }
        }
        let bend = if i < split && j < split {
          r.dot(x.dd[i][j])
        } else if i >= split && j >= split {
          -r.dot(y.dd[i - split][j - split])
        } else {
          0.0
        }
        let own = way[i].dot(way[j])
        own + bend + (if i == j { damp * own } else { 0.0 })
      })
    })
    let pull = Array::makei(n, i => if held[i] { 0.0 } else { g[i] })
    let next = match downhill(h, pull) {
      Some(step) =>
        Some(
          Array::makei(n, i => {
            let to = at[i] + step[i]
            match ranges[i] {
              Some((lo, hi)) => to.fmax(lo).fmin(hi)
              None => to
            }
          }),
        )
      None => None
    }
    if next is Some(next) && jets(next) is Some(there) {
      let moved = Array::makei(n, i => way[i].len() * (next[i] - at[i]).abs())
        .iter()
        .fold(init=0.0, (m, d) => m.fmax(d))
      let gap = there.0.p - there.1.p
      if gap.dot(gap) <= r.dot(r) {
        at = next
        here = there
        damp = if damp < 1.0e-9 { 0.0 } else { damp * 0.1 }
        // From near the middle of a ball every way is about as near, and the steps go on.
        gaps.push(gap.len())
        let slowed = (steps : Int32, by : Double) => {
          let k = gaps.length() - 1 - steps
          k >= 0 && gaps[k] - gap.len() <= by * size
        }
        if moved <= 1.0e-12 * size ||
          slowed(8, 1.0e-11) ||
          (gaps.length() > 50 && slowed(25, 1.0e-8)) {
          rests = true
          break
        }
        continue
      }
      if moved <= 1.0e-10 * size {
        rests = true
        break
      }
    }
    damp = if damp == 0.0 { 1.0e-6 } else { damp * 10.0 }
    if damp > 1.0e12 {
      break
    }
  }
  if !rests {
    return None
  }
  let (x, y) = here
  // At a pole one parameter does nothing, and another value of it can lead nearer.
  let r = x.p - y.p
  for k, jet in [x, y] {
    guard jet.d is [du, dv] else { continue }
    let (still, other) = if du.len() <= 1.0e-12 * size {
      (0, 1)
    } else if dv.len() <= 1.0e-12 * size {
      (1, 0)
    } else {
      continue
    }
    let (spot, from, away) = if k == 0 { (a, 0, r) } else { (b, split, -r) }
    guard spot.ranges()[other] is Some((lo, hi)) else { return None }
    let into = if at[from + other] - lo <= hi - at[from + other] {
      1.0
    } else {
      -1.0
    }
    let all = match spot.ranges()[still] {
      Some(range) => range
      None => (0.0, 2.0 * PI)
    }
    let mut most = 1.0e-8 * size
    let mut turned = None
    for i in 0..<16 {
      let to = at[from:from + 2].to_owned()
      to[still] = all.0 + (all.1 - all.0) * i.to_double() / 16.0
      guard spot.jet(to) is Some(there) else { continue }
      let way = there.d[other]
      let gain = -into * away.dot(way) / way.len()
      if gain > most {
        most = gain
        turned = Some(to[still])
      }
    }
    if turned is Some(to) {
      guard hops > 0 else { return None }
      let next = at.copy()
      next[from + still] = to
      return settle_from(a, b, size, next, hops - 1)
    }
  }
  let held = a.holds(at[:split].to_owned()) && b.holds(at[split:].to_owned())
  Some(((x.p - y.p).len(), x.p, y.p, held))
}

///|
fn Part::kit(self : Part, i : Int32) -> FaceKit? {
  self.kits.get_or_init(i, () => FaceKit::of(self.brep, i))
}

///|
/// How near two bodies come that don't overlap, the nearest points, and whether they are exact.
/// None for further than `within`.
fn Part::nearest(
  self : Part,
  other : Part,
  within : Double,
) -> (Double, @values.Vec3, @values.Vec3, Bool)? {
  let slack = self.solid().slack(other.solid())
  guard self.solid().nearest(other.solid(), within + slack) is Some(near) else {
    return None
  }
  let keep = (near : (Double, @values.Vec3, @values.Vec3, Bool)) => {
    if near.0 <= within {
      Some(near)
    } else {
      None
    }
  }
  if near.3 {
    return keep(near)
  }
  let size = self.size.fmax(other.size)
  let mut best : (Double, @values.Vec3, @values.Vec3)? = None
  let mut unsettled = 1.0 / 0.0
  for k, n in self.solid().near_faces(other.solid(), within + slack) {
    // Neither mesh is further off its body than half of this.
    if best is Some((d, _, _)) && n.distance - 0.5 * slack > d {
      break
    }
    let mut found = false
    if k < @between.MAX_NEAR &&
      self.kit(n.faces.0) is Some(a) &&
      other.kit(n.faces.1) is Some(b) {
      let reach = slack
      for x in a.places(n.from, reach) {
        for y in b.places(n.to, reach) {
          guard settle(x, y, size) is Some(pair) else { continue }
          if pair.0 < n.distance - slack || pair.0 > n.distance + slack {
            continue
          }
          found = true
          if !(best is Some(old) && old.0 <= pair.0) {
            best = Some(pair)
          }
        }
      }
    }
    if !found {
      unsettled = unsettled.fmin(n.distance)
    }
  }
  match best {
    Some((d, p, q)) if unsettled - 0.5 * slack >= d => keep((d, p, q, true))
    _ => keep(near)
  }
}
