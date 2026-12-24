// `crates/sketch/src/shape.rs`, the part on shapes themselves: a sketch's line,
// circle or arc on plain values, and where two of them meet. Offsets need them here;
// `regions` uses them too.

///|
/// A curve of the sketch as an analytic shape for splitting.
#derive(Eq, Debug)
pub(all) enum Shape {
  Line(a~ : @values.Vec2, b~ : @values.Vec2)
  /// Circle (full when `sweep` is 2π) from `start` angle sweeping
  /// counter-clockwise.
  Round(c~ : @values.Vec2, r~ : Double, start~ : Double, sweep~ : Double)
}

///|
/// Curve parameter of `p` if it lies on the curve's interior (line: t in (0,1);
/// round: angle offset from start in (0, sweep)).
pub fn Shape::param_on(self : Shape, p : @values.Vec2, tol : Double) -> Double? {
  match self {
    Line(a~, b~) => {
      let d = b - a
      let l2 = d.len2()
      if l2 < 1.0e-24 {
        return None
      }
      let t = (p - a).dot(d) / l2
      let q = a + d.scale(t)
      if q.dist(p) <= tol && t * l2.sqrt() > tol && (1.0 - t) * l2.sqrt() > tol {
        Some(t)
      } else {
        None
      }
    }
    Round(c~, r~, start~, sweep~) => {
      if (p.dist(c) - r).abs() > tol {
        return None
      }
      let off = rem_euclid((p - c).angle() - start, @values.TAU)
      let ang_tol = tol / fmax(r, 1.0e-12)
      if sweep >= @values.TAU - 1.0e-12 ||
        (off > ang_tol && off < sweep - ang_tol) {
        Some(off)
      } else {
        None
      }
    }
  }
}

///|
/// The point at parameter `t`.
pub fn Shape::point(self : Shape, t : Double) -> @values.Vec2 {
  match self {
    Line(a~, b~) => a.lerp(b, t)
    Round(c~, r~, start~, ..) => c + @geom.from_angle(start + t).scale(r)
  }
}

///|
/// Unbounded curve parameter of `p` (line: t along a→b; round: angle offset from
/// start in [0, 2π)).
pub fn Shape::param(self : Shape, p : @values.Vec2) -> Double {
  match self {
    Line(a~, b~) => {
      let d = b - a
      let l2 = d.len2()
      if l2 < 1.0e-24 {
        0.0
      } else {
        (p - a).dot(d) / l2
      }
    }
    Round(c~, start~, ..) => rem_euclid((p - c).angle() - start, @values.TAU)
  }
}

///|
/// Parameter range of the bounded curve.
pub fn Shape::range(self : Shape) -> (Double, Double) {
  match self {
    Line(..) => (0.0, 1.0)
    Round(sweep~, ..) => (0.0, sweep)
  }
}

///|
/// Whether it is a whole circle.
pub fn Shape::is_full(self : Shape) -> Bool {
  self is Round(sweep~, ..) && sweep >= @values.TAU - 1.0e-12
}

///|
/// Unit tangent at parameter `t` in the direction of increasing `t`.
pub fn Shape::tangent(self : Shape, t : Double) -> @values.Vec2 {
  match self {
    Line(a~, b~) => (b - a).normalized().unwrap_or(@values.vec2_x)
    Round(start~, ..) => @geom.from_angle(start + t).perp()
  }
}

///|
/// Closest point on the unbounded curve.
pub fn Shape::project(self : Shape, p : @values.Vec2) -> @values.Vec2 {
  match self {
    Line(a~, b~) => a.lerp(b, self.param(p))
    Round(c~, r~, ..) =>
      c + (p - c).normalized().unwrap_or(@values.vec2_x).scale(r)
  }
}

///|
/// Distance from `p` to the bounded curve.
pub fn Shape::dist(self : Shape, p : @values.Vec2) -> Double {
  let t = self.param(p)
  match self {
    Line(..) => p.dist(self.point(clamp(t, 0.0, 1.0)))
    Round(c~, r~, sweep~, ..) =>
      if sweep >= @values.TAU - 1.0e-12 || t <= sweep {
        (p.dist(c) - r).abs()
      } else {
        fmin(p.dist(self.point(0.0)), p.dist(self.point(sweep)))
      }
  }
}

///|
/// Intersection points of two shapes (as circles/infinite lines; callers filter
/// by range).
pub fn intersections(x : Shape, y : Shape) -> Array[@values.Vec2] {
  match (x, y) {
    (Line(a~, b~), Line(a=c, b=d)) => {
      let r = b - a
      let s = d - c
      let den = r.cross(s)
      if den.abs() < 1.0e-12 * r.len() * s.len() {
        return []
      }
      let t = (c - a).cross(s) / den
      [a + r.scale(t)]
    }
    (Line(a~, b~), Round(c~, r~, ..)) | (Round(c~, r~, ..), Line(a~, b~)) => {
      let d = b - a
      let f = a - c
      let qa = d.len2()
      let qb = 2.0 * f.dot(d)
      let qc = f.len2() - r * r
      let disc = qb * qb - 4.0 * qa * qc
      if qa < 1.0e-24 || disc < 0.0 {
        return []
      }
      let sq = disc.sqrt()
      [
        a + d.scale((-qb - sq) / (2.0 * qa)),
        a + d.scale((-qb + sq) / (2.0 * qa)),
      ]
    }
    (Round(c=c1, r=r1, ..), Round(c=c2, r=r2, ..)) => {
      let dv = c2 - c1
      let d = dv.len()
      if d < 1.0e-12 || d > r1 + r2 || d < (r1 - r2).abs() {
        return []
      }
      let a = (r1 * r1 - r2 * r2 + d * d) / (2.0 * d)
      let h = fmax(r1 * r1 - a * a, 0.0).sqrt()
      let m = c1 + dv.scale(a / d)
      let n = dv.perp().over(d)
      [m + n.scale(h), m - n.scale(h)]
    }
  }
}

///|
/// Where two unbounded curves meet, missing by no more than `tol`: a line or
/// circle that touches a circle within `tol` (outside or inside) meets it where it
/// comes closest, as a double root. `intersections` takes the roots of the
/// quadratic as they come, and at a tangency these are rounding noise: a line made
/// tangent to a circle by the solver misses it whenever the noise falls outside, so
/// the regions it closes off are never found (#588). Here the root's square root is
/// clamped instead, and the touch comes back as two equal points (which profile
/// detection merges). Circles nearly on one another still cross where they cross.
/// Computed in the circle's own frame (no cancellation on long lines or small
/// circles).
pub fn intersections_within(
  x : Shape,
  y : Shape,
  tol : Double,
) -> Array[@values.Vec2] {
  match (x, y) {
    (Line(a~, b~), Round(c~, r~, ..)) | (Round(c~, r~, ..), Line(a~, b~)) => {
      guard (b - a).normalized() is Some(direction) else { return [] }
      let foot = a + direction.scale((c - a).dot(direction))
      let distance = foot.dist(c)
      if distance > r + tol {
        return []
      }
      let half = (fmax(r - distance, 0.0) * (r + distance)).sqrt()
      [foot - direction.scale(half), foot + direction.scale(half)]
    }
    (Round(c=c1, r=r1, ..), Round(c=c2, r=r2, ..)) => {
      let (small, r, large, radius) = if r1 <= r2 {
        (c1, r1, c2, r2)
      } else {
        (c2, r2, c1, r1)
      }
      let delta = small - large
      let distance = delta.len()
      if distance < 1.0e-12 ||
        distance > radius + r + tol ||
        distance < radius - r - tol {
        return []
      }
      let u = delta.over(distance)
      // Along the line of centres from the large circle; factoring d² - r² avoids
      // the cancellation of R² - a² for a small circle crossing a huge one.
      let along = ((distance - r) * (distance + r) + radius * radius) /
        (2.0 * distance)
      let height = (fmax(radius - along, 0.0) * fmax(radius + along, 0.0)).sqrt()
      let foot = large + u.scale(clamp(along, -radius, radius))
      [foot - u.perp().scale(height), foot + u.perp().scale(height)]
    }
    _ => intersections(x, y)
  }
}

///|
/// The one segment of a line or an arc of `sk` (`Sketch::line_or_arc_seg` of
/// `model.rs`); `None` for any other curve.
pub fn line_or_arc_seg(sk : Sketch, ci : Int32) -> @values.Seg2? {
  guard sk.curves.get(ci) is Some(cu) else { return None }
  match cu.kind {
    Line(a~, b~) =>
      if (sk.point(a), sk.point(b)) is (Some(a), Some(b)) {
        Some(Line(a~, b~))
      } else {
        None
      }
    Arc(c~, a~, b~) =>
      if (sk.point(c), sk.point(a), sk.point(b)) is (Some(c), Some(a), Some(b)) {
        Some(arc_seg(c, a, b))
      } else {
        None
      }
    _ => None
  }
}

///|
/// The arc about `c` counter-clockwise from `a` to the direction of `b`.
pub fn arc_seg(
  c : @values.Vec2,
  a : @values.Vec2,
  b : @values.Vec2,
) -> @values.Seg2 {
  let start = (a - c).angle()
  let mut sweep = (b - c).angle() - start
  while sweep <= 1.0e-12 {
    sweep += @values.TAU
  }
  Arc(center=c, radius=c.dist(a), start~, sweep~)
}

///|
/// The analytic shape of a curve of `sk` (arcs counter-clockwise from their stored
/// start); `None` for a curve that is no line, circle or arc.
pub fn shape_of(sk : Sketch, ci : Int32) -> Shape? {
  guard sk.curves.get(ci) is Some(cu) else { return None }
  if cu.kind is Circle(c~, r~) {
    guard sk.point(c) is Some(c) else { return None }
    return Some(Round(c~, r~, start=0.0, sweep=@values.TAU))
  }
  match line_or_arc_seg(sk, ci) {
    Some(Line(a~, b~)) => Some(Line(a~, b~))
    Some(Arc(center~, radius~, start~, sweep~)) =>
      Some(Round(c=center, r=radius, start~, sweep~))
    _ => None
  }
}
