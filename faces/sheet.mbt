// New in this port, not ported: a face laid flat, to tell what lies inside it.

///|
/// A flat or turned face's loops in millimetres on its unrolled surface, seen from outside.
priv struct Sheet {
  f : MFace
  chart : Chart
  /// The plane's origin and axes, for a flat one.
  flat : (@values.Vec3, @values.Vec3, @values.Vec3)?
  /// Millimetres to a radian, about the axis and round the tube.
  wide : Double
  tall : Double
  loops : Array[Array[@values.Vec2]]
}

///|
/// Points to a curved edge.
const FINE : Int32 = 256

///|
fn Model::sheet(self : Model, f : MFace) -> Sheet raise FacesError {
  let chart = Chart::of(f.sup, f.surface)
  let flat = match f.sup {
    Plane(o, n) => {
      let n = n.scale(f.outward())
      let x = square_to(n)
      Some((o, x, n.cross(x)))
    }
    Other(s) => raise Unsupported("splitting \{s}")
    _ => None
  }
  let mut wide = 1.0
  let mut tall = 1.0
  match f.sup {
    Cyl(_, _, r) => wide = r
    Cone(a, z, k) => {
      wide = 0.0
      for l in f.loops {
        for u in l {
          let p = self.edge(u.edge).path.at(0.0).0
          wide = fmax(wide, k * (p - a).dot(z))
        }
      }
    }
    Ball(_, r) => {
      wide = r
      tall = r
    }
    Ring(_, _, a, r) => {
      wide = a + r
      tall = r
    }
    _ => ()
  }
  let s : Sheet = { f, chart, flat, wide, tall, loops: [], }
  for l in f.loops {
    s.loops.push(self.outline(s, l))
  }
  // the openings in the outer loop's turn
  if s.flat is None && s.loops.length() > 1 {
    let mid = (l : Array[@values.Vec2]) => {
      let mut lo = 1.0e300
      let mut hi = -1.0e300
      for q in l {
        lo = fmin(lo, q.x)
        hi = fmax(hi, q.x)
      }
      0.5 * (lo + hi)
    }
    let period = @values.TAU * s.wide
    let first = mid(s.loops[0])
    for i in 1..<s.loops.length() {
      let k = ((first - mid(s.loops[i])) / period).round() * period
      s.loops[i] = s.loops[i].map(q => v2(q.x + k, q.y))
    }
  }
  s
}

///|
/// A point on the sheet, its angles near those of `near`, which is on the sheet too.
fn Sheet::spot(
  self : Sheet,
  p : @values.Vec3,
  near : @values.Vec2,
) -> (@values.Vec2, Bool) {
  match self.flat {
    Some((o, x, y)) => (v2((p - o).dot(x), (p - o).dot(y)), true)
    None => {
      let side = self.f.outward()
      let tall = if self.chart.curls() { self.tall } else { 1.0 }
      let (q, whole) = self.chart.at(
        p,
        v2(near.x * side / self.wide, near.y / tall),
      )
      (v2(q.x * side * self.wide, q.y * tall), whole)
    }
  }
}

///|
/// A loop laid flat, the material on its left. A loop that doesn't close there is refused.
fn Model::outline(
  self : Model,
  s : Sheet,
  l : Array[MUse],
) -> Array[@values.Vec2] raise FacesError {
  let out : Array[@values.Vec2] = []
  let n = l.length()
  let mut near = v2(0.0, 0.0)
  let mut first : @values.Vec2? = None
  let mut last = near
  // where the way last left the axis: angles after it may be off by a turn
  let mut pole : Int32? = None
  for j in 0..<n {
    let u = at(l, if s.f.out { j } else { n - 1 - j })
    let forward = u.forward == s.f.out
    let path = self.edge(u.edge).path
    let m = if path.shape is Line(_, _) {
      if s.flat is Some(_) {
        1
      } else {
        16
      }
    } else {
      FINE
    }
    for i in 0..<=m {
      let t = i.to_double() / m.to_double()
      let (q, whole) = s.spot(
        path.at(if forward { t } else { 1.0 - t }).0,
        near,
      )
      if !whole {
        if first is Some(_) && i == m {
          out.push(q)
        }
        pole = Some(out.length())
        continue
      }
      if first is None {
        first = Some(q)
      }
      near = q
      last = q
      if i < m {
        out.push(q)
      }
    }
  }
  guard first is Some(a) else { raise Unsupported("an edge along an axis") }
  if s.flat is None {
    let period = @values.TAU * s.wide
    let turns = ((last.x - a.x) / period).round()
    if turns != 0.0 && pole is Some(k) {
      for i in k..<out.length() {
        out[i] = v2(out[i].x - turns * period, out[i].y)
      }
    } else if turns != 0.0 ||
      (s.chart.curls() && (last.y - a.y).abs() > PI * s.tall) {
      raise Unsupported("a face all round an axis without a seam")
    }
  }
  out
}

///|
/// Twice the area in a loop on its left.
fn turned_area(l : Array[@values.Vec2]) -> Double {
  let mut sum = 0.0
  guard l.get(0) is Some(o) else { return 0.0 }
  for i in 0..<l.length() {
    let a = l[i] - o
    let b = l[(i + 1) % l.length()] - o
    sum = sum + a.x * b.y - a.y * b.x
  }
  sum
}

///|
/// How often a loop goes round a point, and how near it comes.
fn winding(l : Array[@values.Vec2], p : @values.Vec2) -> (Double, Double) {
  let mut turns = 0
  let mut near = 1.0e300
  let n = l.length()
  for i in 0..<n {
    let a = l[i] - p
    let b = l[if i + 1 < n { i + 1 } else { 0 }] - p
    let c = a.x * b.y - a.y * b.x
    if a.y <= 0.0 {
      if b.y > 0.0 && c > 0.0 {
        turns = turns + 1
      }
    } else if b.y <= 0.0 && c < 0.0 {
      turns = turns - 1
    }
    let d = b - a
    let q = d.x * d.x + d.y * d.y
    let t = if q > 0.0 {
      fmin(fmax(-(a.x * d.x + a.y * d.y) / q, 0.0), 1.0)
    } else {
      0.0
    }
    near = fmin(near, @det.hypot(a.x + d.x * t, a.y + d.y * t))
  }
  (turns.to_double(), near)
}

///|
/// How deep inside some loops, one round the others, a point on the sheet lies; below nought
/// outside.
fn Sheet::depth_in(
  self : Sheet,
  loops : Array[Array[@values.Vec2]],
  p : @values.Vec3,
) -> Double {
  let (q, _) = self.spot(p, v2(0.0, 0.0))
  let turns = if self.flat is Some(_) {
    [0.0]
  } else {
    [-2.0, -1.0, 0.0, 1.0, 2.0]
  }
  let mut inside = false
  let mut near = 1.0e300
  let lifts = if self.f.sup is Ring(_, _, _, _) {
    [-1.0, 0.0, 1.0]
  } else {
    [0.0]
  }
  for k in turns {
    for j in lifts {
      let q = v2(
        q.x + k * @values.TAU * self.wide,
        q.y + j * @values.TAU * self.tall,
      )
      let mut sum = 0.0
      for l in loops {
        let (w, d) = winding(l, q)
        sum = sum + w
        near = fmin(near, d)
      }
      if sum > 0.5 {
        inside = true
      }
    }
  }
  if inside {
    near
  } else {
    -near
  }
}
