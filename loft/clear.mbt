// New in this port: the proof that a sweep's walls don't run into each other. (The original
// builds such a sweep and checks or joins the body.)

///|
/// The hull of points, with a ball about them.
priv struct Hull {
  points : Array[@values.Vec3]
  middle : @values.Vec3
  reach : Double
}

///|
fn Hull::of(points : Array[@values.Vec3]) -> Hull {
  let mut sum = v3(0.0, 0.0, 0.0)
  for p in points {
    sum = sum + p
  }
  let middle = sum.scale(1.0 / points.length().to_double())
  let mut reach = 0.0
  for p in points {
    reach = fmax(reach, distance(p, middle))
  }
  { points, middle, reach, }
}

///|
/// A stretch of a sweep held by the hull of its points.
priv struct Stretch {
  hull : Hull
  /// The longest way a point of the profile goes through it.
  length : Double
  /// Its two halves.
  halves : () -> (Stretch, Stretch)
}

///|
/// The part between `t` and `s` of the straight walls from the points `from` to those `to`.
fn straight_part(
  from : Array[@values.Vec3],
  to : Array[@values.Vec3],
  t : Double,
  s : Double,
) -> Stretch {
  let points = []
  let mut length = 0.0
  for i, p in from {
    let v = to[i] - p
    length = fmax(length, v.len() * (s - t))
    points.push(p + v.scale(t))
    points.push(p + v.scale(s))
  }
  let m = 0.5 * (t + s)
  {
    hull: Hull::of(points),
    length,
    halves: () => (straight_part(from, to, t, m), straight_part(from, to, m, s)),
  }
}

///|
/// The part between the angles `a` and `b` of the points turned about the axis through `o`.
fn turned_part(
  from : Array[@values.Vec3],
  o : @values.Vec3,
  axis : @values.Vec3,
  a : Double,
  b : Double,
) -> Stretch {
  let points = []
  let mut length = 0.0
  let m = 0.5 * (a + b)
  let out = 1.0 / @det.cos(0.5 * (b - a))
  for p in from {
    let v = p - o
    let along = axis.scale(v.dot(axis))
    let arm = v - along
    length = fmax(length, arm.len() * (b - a))
    points.push(o + along + turned_about(arm, axis, a))
    points.push(o + along + turned_about(arm, axis, b))
    // where the tangents at its two ends meet
    points.push(o + along + turned_about(arm, axis, m).scale(out))
  }
  {
    hull: Hull::of(points),
    length,
    halves: () => {
      (turned_part(from, o, axis, a, m), turned_part(from, o, axis, m, b))
    },
  }
}

///|
/// Whether a plane is found between the hulls of the two, with `margin` to spare (Gilbert's
/// iteration for the least distance).
fn Hull::clear_of(self : Hull, other : Hull, margin : Double) -> Bool {
  let mut v = self.middle - other.middle
  if v.len() - self.reach - other.reach > margin {
    return true
  }
  for _ in 0..<120 {
    let len = v.len()
    if !(len > margin) {
      return false
    }
    let mut p = self.middle
    let mut least = @double.infinity
    for q in self.points {
      let h = q.dot(v)
      if h < least {
        least = h
        p = q
      }
    }
    let mut q = other.middle
    let mut most = @double.neg_infinity
    for r in other.points {
      let h = r.dot(v)
      if h > most {
        most = h
        q = r
      }
    }
    if least - most > margin * len {
      return true
    }
    // the point nearest the origin on the way to the new corner of the difference
    let w = p - q - v
    let ww = w.dot(w)
    if !(ww > 0.0) {
      return false
    }
    let t = clamp(-v.dot(w) / ww, 0.0, 1.0)
    if t <= 0.0 {
      return false
    }
    v = v + w.scale(t)
  }
  false
}

///|
/// The points of `region`'s outer loop whose hull holds it.
fn hull_of(region : @values.Region2) -> Array[@values.Vec2] {
  let out = []
  for s in region.outer.segs {
    match s {
      Arc(center~, radius~, start~, sweep~) => {
        let n = fmax((sweep.abs() / (PI / 12.0)).ceil(), 1.0).to_int()
        let step = sweep / n.to_double()
        out.push(seg_start(s))
        for i in 0..<n {
          let a = start + step * (i.to_double() + 0.5)
          out.push(center + from_angle(a).scale(radius / @det.cos(step * 0.5)))
        }
        out.push(seg_end(s))
      }
      _ => out.append(controls(s))
    }
  }
  out
}

///|
/// How many pairs of stretches are looked at to prove a sweep clear of itself.
const MOST_PAIRS : Int32 = 600000

///|
/// Refuses a sweep that isn't proved clear of itself: a line too short for the mitres at its
/// ends, or stretches of the path other than neighbours whose walls may meet. Neighbours lie
/// on either side of the plane of the joint between them.
fn refuse_near_itself(
  region : @values.Region2,
  route : Route,
) -> Unit raise LoftError {
  let hull = hull_of(region)
  let margin = 2.0 * BODY_TOL
  let all : Array[Stretch] = []
  for i, g in route.legs {
    let from = hull.map(q => route.planes[i].to_world(q))
    match g.arc {
      None => {
        let d = g.leaving
        let (before, after) = (route.joints[i], route.joints[i + 1])
        let (a, b) = ([], [])
        for p in from {
          let q = p + d.scale(g.length)
          let (s, t) = (ahead(before, p, d), ahead(after, q, d))
          if !(g.length + t - s > margin) {
            raise Unsupported(
              "a line of the path too short for the mitres at its ends",
            )
          }
          a.push(p + d.scale(s))
          b.push(q + d.scale(t))
        }
        all.push(straight_part(a, b, 0.0, 1.0))
      }
      Some((o, axis, _, turn)) => {
        let n = fmax((turn / (PI / 4.0) - 1.0e-9).ceil(), 1.0).to_int()
        let step = turn / n.to_double()
        for k in 0..<n {
          let k = k.to_double()
          all.push(turned_part(from, o, axis, step * k, step * (k + 1.0)))
        }
      }
    }
  }
  let n = all.length()
  let work = []
  let mut count = 0
  for i in 0..<n {
    for j in (i + 2)..<n {
      if route.closed && i == 0 && j == n - 1 {
        continue
      }
      work.push((all[i], all[j]))
      while work.pop() is Some((a, b)) {
        count = count + 1
        if a.hull.clear_of(b.hull, margin) {
          continue
        }
        if count > MOST_PAIRS ||
          fmax(a.length, b.length) <= 1.0e-3 * fmin(a.hull.reach, b.hull.reach) {
          raise Unsupported(
            "a sweep whose path comes back so near itself that its walls may cross",
          )
        }
        if a.length >= b.length {
          let (x, y) = (a.halves)()
          work.push((x, b))
          work.push((y, b))
        } else {
          let (x, y) = (b.halves)()
          work.push((a, x))
          work.push((a, y))
        }
      }
    }
  }
}
