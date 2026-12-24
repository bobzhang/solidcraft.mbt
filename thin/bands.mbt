// A wall along one segment, and a segment's offset. Ported from `Band`, `offset_shape`,
// `band_contains`, `offset_seg` and `offset_freeform` of `crates/sketch/src/thin.rs`.

///|
/// The wall along one segment: `left` thick to its left, `right` to its right.
priv struct Band {
  seg : @values.Seg2
  left : Double
  right : Double
  /// Where the band ends at a corner on a line other than its square end.
  cuts : Array[CornerCut]
}

///|
/// A line a band ends on: from `vertex` along `dir` on the corner's inner side as far as
/// `reach`; the band keeps the side of it whose cross product has the sign `keep`. Only its part
/// within that reach is cut.
priv struct CornerCut {
  vertex : @values.Vec2
  dir : @values.Vec2
  keep : Double
  reach : Double
}

///|
fn Band::contains(self : Band, q : @values.Vec2) -> Bool {
  band_contains(self.seg, self.left, self.right, q) &&
  self.cuts.all(c => {
    let rel = q - c.vertex
    rel.dot(c.dir) <= 1.0e-12 ||
    rel.len() > c.reach + 1.0e-9 ||
    c.dir.cross(rel) * c.keep >= -1.0e-12
  })
}

///|
/// `s` moved `d` to its left as an unbounded line or circle, for finding where walls cross.
fn offset_shape(s : @values.Seg2, d : Double) -> @sketch.Shape? {
  match s {
    Line(a~, b~) => {
      guard (b - a).normalized() is Some(way) else { return None }
      let n = way.perp().scale(d)
      Some(Line(a=a + n, b=b + n))
    }
    Arc(center~, radius~, start~, sweep~) => {
      let r = if sweep > 0.0 { radius - d } else { radius + d }
      if r > 1.0e-9 {
        Some(Round(c=center, r~, start~, sweep=sweep.abs()))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// Whether `q` lies in the band `left` thick to the left of `s` and `right` thick to its right,
/// between the lines square to `s` at its ends.
fn band_contains(
  s : @values.Seg2,
  left : Double,
  right : Double,
  q : @values.Vec2,
) -> Bool {
  let within = (d : Double) => d >= -right - 1.0e-9 && d <= left + 1.0e-9
  match s {
    Line(a~, b~) => {
      let d = b - a
      let t = (q - a).dot(d) / d.len2()
      t > 1.0e-12 &&
      t < 1.0 - 1.0e-12 &&
      within((q - a).dot(d.perp()) / d.len())
    }
    Arc(center~, radius~, start~, sweep~) => {
      let angle = (q - center).angle()
      let along = if sweep > 0.0 {
        rem_euclid(angle - start, TAU)
      } else {
        rem_euclid(start - angle, TAU)
      }
      let rho = q.dist(center)
      along > 1.0e-12 &&
      along < sweep.abs() - 1.0e-12 &&
      within(if sweep > 0.0 { radius - rho } else { rho - radius })
    }
    _ => {
      let t = s.closest_param(q)
      if t <= 1.0e-9 || t >= 1.0 - 1.0e-9 {
        return false
      }
      s.derivative(t).normalized() is Some(tangent) &&
      within((q - s.point_at(t)).dot(tangent.perp()))
    }
  }
}

///|
/// `s` moved `d` to its left (to its right when `d` is negative): exact for lines and arcs,
/// cubics within `FIT_TOL` for free-form segments.
fn offset_seg(
  s : @values.Seg2,
  d : Double,
) -> Array[@values.Seg2] raise @sketch.SketchError {
  match s {
    Line(a~, b~) => {
      guard (b - a).normalized() is Some(way) else {
        raise bad("a wall curve has no length")
      }
      let n = way.perp().scale(d)
      [Line(a=a + n, b=b + n)]
    }
    Arc(center~, radius~, start~, sweep~) => {
      // The centre is on the left of a counter-clockwise arc.
      let r = if sweep > 0.0 { radius - d } else { radius + d }
      // The wall reaches the arc's centre or past it: that side has no outline of its own.
      if r <= 1.0e-6 {
        []
      } else {
        [Arc(center~, radius=r, start~, sweep~)]
      }
    }
    _ => offset_freeform(s, d)
  }
}

///|
/// A free-form segment's offset as Hermite cubics through exact offset points and tangents,
/// halved until each is within `FIT_TOL` of the exact offset.
fn offset_freeform(
  s : @values.Seg2,
  d : Double,
) -> Array[@values.Seg2] raise @sketch.SketchError {
  if d == 0.0 && s is Cubic(..) {
    return [s]
  }
  // The exact offset and its derivative at `t`. Along a curve of signed curvature k the
  // offset's derivative is the curve's scaled by 1 - dk; it turns back where that reaches 0.
  let at = (t : Double) => {
    let d1 = s.derivative(t)
    let speed = d1.len()
    guard d1.normalized() is Some(tangent) else {
      raise bad("a wall curve has a point without a direction")
    }
    let h = 1.0e-6
    let above = fmin(t + h, 1.0)
    let below = fmax(t - h, 0.0)
    let d2 = (s.derivative(above) - s.derivative(below)).over(above - below)
    let kappa = d1.cross(d2) / (speed * speed * speed)
    let scale = 1.0 - d * kappa
    if !(scale > 0.05) || kappa.is_nan() || kappa.is_inf() {
      raise bad("the wall is thicker than the radius of a curve it follows")
    }
    let p = s.point_at(t) + tangent.perp().scale(d)
    if !p.is_finite() {
      raise bad("a wall offset is not finite")
    }
    (p, d1.scale(scale))
  }
  for k in 0..<=64 {
    at(k.to_double() / 64.0) |> ignore
  }
  let out = []
  let stack = [(0.0, 1.0)]
  while stack.pop() is Some((t0, t1)) {
    let (q0, v0) = at(t0)
    let (q1, v1) = at(t1)
    let h = (t1 - t0) / 3.0
    let cubic : @values.Seg2 = Cubic(
      p0=q0,
      p1=q0 + v0.scale(h),
      p2=q1 - v1.scale(h),
      p3=q1,
    )
    let mut error = 0.0
    for k in 1..<8 {
      let u = k.to_double() / 8.0
      error = fmax(error, cubic.point_at(u).dist(at(t0 + (t1 - t0) * u).0))
    }
    if error <= FIT_TOL || out.length() + stack.length() >= MAX_FIT_PIECES {
      if error > FIT_TOL * 10.0 {
        raise bad("could not follow a free-form wall curve closely enough")
      }
      out.push((t0, cubic))
    } else {
      let mid = 0.5 * (t0 + t1)
      stack.push((mid, t1))
      stack.push((t0, mid))
    }
  }
  stable_sort(out, (a, b) => total_cmp(a.0, b.0))
  out.map(o => o.1)
}
