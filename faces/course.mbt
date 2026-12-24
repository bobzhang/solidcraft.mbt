// New in this port, not ported: what a split tool is made of, and the curves its pieces cross
// a face in. The original gives solidcore patches made the same way
// (crates/kernel-solidcore/src/splitface.rs, cutters and curve_patches).

///|
/// The part of its surface a piece of a tool covers.
priv enum Fence {
  All
  /// Beside a line from a point along a unit direction, for a length.
  Strip(@values.Vec3, @values.Vec3, Double)
  /// Round a centre, from one angle to another.
  Sector(@values.Vec3, @values.Vec3, @values.Vec3, Double, Double)
}

///|
/// How far inside the fence a point is, below nought outside.
fn Fence::depth(self : Fence, p : @values.Vec3) -> Double {
  match self {
    All => 1.0e300
    Strip(o, d, l) => {
      let t = (p - o).dot(d)
      fmin(t, l - t)
    }
    Sector(o, x, y, lo, hi) => {
      let v = p - o
      let a = v.dot(x)
      let b = v.dot(y)
      let half = 0.5 * (hi - lo)
      let t = near_angle(@det.atan2(b, a), lo + half) - lo - half
      (half - t.abs()) * @det.hypot(a, b)
    }
  }
}

///|
/// One surface of a tool.
priv struct Cutter {
  sup : Sup
  fence : Fence
  /// Whether the support's gradient points to the tool's positive side (1 or −1).
  side : Double
  /// The lines it ends on: a point and the direction.
  ends : Array[(@values.Vec3, @values.Vec3)]
}

///|
/// Side by which a point is off the tool's nearest piece.
fn side_of(group : Array[Cutter], p : @values.Vec3) -> Double {
  let mut best = 1.0e300
  let mut side = 0.0
  for c in group {
    let d = c.sup.dist(p)
    let out = fmin(c.fence.depth(p), 0.0)
    let far = @det.hypot(d, out)
    if far < best {
      best = far
      side = d * c.side
    }
  }
  side
}

///|
/// A whole curve a tool's surface meets a face's in.
priv enum Course {
  Straight(@values.Vec3, @values.Vec3)
  Round(Conic)
  /// Followed step by step, closed or not.
  Track(Array[@values.Vec3], Bool)
}

///|
/// Where along the course the point nearest `p` is, and how far off.
fn Course::place(self : Course, p : @values.Vec3) -> (Double, Double) {
  match self {
    Straight(o, d) => ((p - o).dot(d), across(p - o, d).len())
    Round(c) => {
      let t = c.angle(p)
      (if t < 0.0 { t + @values.TAU } else { t }, (c.at(t) - p).len())
    }
    Track(list, _) => {
      let mut best = 1.0e300
      let mut at = 0.0
      for i in 1..<list.length() {
        let a = list[i - 1]
        let d = list[i] - a
        let t = fmin(fmax((p - a).dot(d) / d.dot(d), 0.0), 1.0)
        let g = (a + d.scale(t) - p).len()
        if g < best {
          best = g
          at = (i - 1).to_double() + t
        }
      }
      (at, best)
    }
  }
}

///|
fn Course::period(self : Course) -> Double? {
  match self {
    Straight(_, _) => None
    Round(_) => Some(@values.TAU)
    Track(list, closed) =>
      if closed {
        Some((list.length() - 1).to_double())
      } else {
        None
      }
  }
}

///|
/// The points of a course on a surface, for a course of a line or conic; those of a followed
/// one are closed in on between its steps.
fn Course::on(
  self : Course,
  between : (Sup, Sup),
  target : Sup,
  size : Double,
) -> Array[@values.Vec3] {
  match self {
    Straight(o, d) =>
      line_hits(o, d, target, 4.0 * size).map(t => o + d.scale(t))
    Round(c) => {
      let first = target.dist(c.at(0.0)).abs()
      let mut most = first
      for i in 1..<12 {
        most = fmax(most, target.dist(c.at(0.55 * i.to_double())).abs())
      }
      if most <= slack_of(size) {
        // it lies on it
        return []
      }
      scanned(t => target.dist(c.at(t)), -0.0123, @values.TAU - 0.0123, 1440).map(t => {
          c.at(t)
        },
      )
    }
    Track(list, _) => {
      let out = []
      for i in 1..<list.length() {
        let a = target.dist(list[i - 1])
        let b = target.dist(list[i])
        if (a < 0.0) != (b < 0.0) {
          let m = list[i - 1] + (list[i] - list[i - 1]).scale(a / (a - b))
          if meeting([between.0, between.1, target], m, size) is Some(p) {
            out.push(p)
          }
        }
      }
      out
    }
  }
}

///|
/// The stretch of a course from one of its points to another, `a` to `b` in place.
fn Course::stretch(
  self : Course,
  between : (Sup, Sup),
  p : (@values.Vec3, Double),
  q : (@values.Vec3, Double),
  size : Double,
) -> Curved raise FacesError {
  match self {
    Straight(_, _) => line_path(p.0, q.0)
    Round(c) => turned_arc(c, p.1, q.1)
    Track(list, closed) => {
      let n = list.length() - 1
      let get = (i : Int32) => at(list, if i > n { i - n } else { i })
      // the coarse way there
      let way = [p.0]
      let mut i = p.1.floor().to_int() + 1
      while i.to_double() < q.1 && i <= 2 * n {
        if (get(i) - p.0).len() > 1.0e-9 * size &&
          (get(i) - q.0).len() > 1.0e-9 * size {
          way.push(get(i))
        }
        i = i + 1
      }
      way.push(q.0)
      let mut length = 0.0
      for k in 1..<way.length() {
        length = length + (way[k] - way[k - 1]).len()
      }
      let d = unit_of(way[1] - way[0])
      let whole = closed && (p.0 - q.0).len() <= slack_of(size)
      guard traced(
          between.0,
          between.1,
          p.0,
          if whole {
            p.0
          } else {
            q.0
          },
          whole,
          line_path(p.0, p.0 + d.scale(length)),
          size,
        )
        is Some(path) else {
        raise Unsupported("a split line that can't be followed")
      }
      // the same way round as the steps
      let step = length / (way.length() - 1).to_double()
      for f in [0.25, 0.5, 0.75] {
        if self.place(path.at(f).0).1 > 0.2 * step {
          raise Unsupported("a split line that can't be followed")
        }
      }
      path
    }
  }
}

///|
/// Steps along the curve two surfaces meet in from `p`, both ways, until it closes or is
/// farther than `far` from `middle`.
fn track_from(
  s : Sup,
  t : Sup,
  p : @values.Vec3,
  middle : @values.Vec3,
  far : Double,
  size : Double,
) -> Course raise FacesError {
  let way = (q : @values.Vec3) => {
    let g = s.grad(q).cross(t.grad(q))
    if g.len() < 1.0e-5 {
      raise Unsupported("a split where the tool only touches the face")
    }
    unit_or(g)
  }
  let most = size / 64.0
  fn run(sign : Double) -> (Array[@values.Vec3], Bool) raise FacesError {
    let out = [p]
    let mut q = p
    let first = way(p).scale(sign)
    let mut d = first
    let mut h = most / 8.0
    for _ in 0..<20000 {
      let mut next = q
      let mut e = d
      let mut tries = 0
      while true {
        let to = q + d.scale(h)
        if meeting([s, t, Plane(to, d)], to, size) is Some(m) {
          let g = way(m)
          let g = if g.dot(d) >= 0.0 { g } else { -g }
          if g.dot(d) > 0.985 && (m - q).len() < 1.2 * h {
            next = m
            e = g
            break
          }
        }
        h = h / 2.0
        tries = tries + 1
        if tries > 30 {
          raise Unsupported("a split line that can't be followed")
        }
      }
      // past the start again?
      if out.length() > 3 {
        let v = p - q
        let w = next - q
        let f = v.dot(w) / w.dot(w)
        if f > 0.0 &&
          f <= 1.0 &&
          (v - w.scale(f)).len() < 0.3 * w.len() &&
          e.dot(first) > 0.8 {
          if (p - q).len() < 0.1 * w.len() {
            ignore(out.pop())
          }
          out.push(p)
          return (out, true)
        }
      }
      out.push(next)
      if (next - middle).len() > far {
        return (out, false)
      }
      q = next
      d = e
      h = fmin(1.4 * h, most)
    }
    raise Unsupported("a split line too long to follow")
  }

  let (ahead, closed) = run(1.0)
  if closed {
    return Track(ahead, true)
  }
  let (behind, _) = run(-1.0)
  behind.rev_in_place()
  ignore(behind.pop())
  behind.append(ahead)
  Track(behind, false)
}

///|
/// Straight lines all over a cylinder or cone.
fn Sup::rulings(self : Sup, n : Int32) -> Array[(@values.Vec3, @values.Vec3)] {
  let out = []
  guard self.axis() is Some((o, z)) else { return out }
  let x = square_to(z)
  let y = z.cross(x)
  for i in 0..<n {
    let (s, c) = @det.sin_cos(
      @values.TAU * (i.to_double() + 0.31) / n.to_double(),
    )
    let r = x.scale(c) + y.scale(s)
    match self {
      Cyl(_, _, radius) => out.push((o + r.scale(radius), z))
      Cone(a, _, k) => out.push((a, unit_or(z + r.scale(k))))
      _ => ()
    }
  }
  out
}
