// `profile.rs`: replacing the parts of a text's cubics that turn too tightly, or
// hook back, by straight pieces, each with a proof that nothing moves far or meets
// a neighbour.

///|
type Quad = (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2)

///|
fn all_finite(points : ArrayView[@values.Vec2]) -> Bool {
  points.all(p => p.is_finite())
}

///|
// The distance-to-segment neighborhood is convex. De Casteljau control hulls
// therefore certify a bound on the whole curve, not just sampled positions.
// Projection along the chord is continuous from one end to the other, so the
// same bound holds in both directions between the curve and the replacement.
fn cubic_near_chord(
  points : Quad,
  a : @values.Vec2,
  b : @values.Vec2,
  tolerance : Double,
  depth : Int32,
) -> Bool {
  let chord = b - a
  let length = chord.len()
  if length <= 1.0e-12 || tolerance <= 0.0 {
    return false
  }
  let near = (p : @values.Vec2) => {
    let along = (p - a).dot(chord) / length
    let across = (p - a).cross(chord).abs() / length
    // L1 bounds Euclidean distance, including beyond either end.
    across + (-along).fmax(0.0) + (along - length).fmax(0.0) <= tolerance
  }
  let (p0, p1, p2, p3) = points
  if near(p0) && near(p1) && near(p2) && near(p3) {
    return true
  }
  if depth == 0 {
    return false
  }
  let q0 = (p0 + p1).scale(0.5)
  let q1 = (p1 + p2).scale(0.5)
  let q2 = (p2 + p3).scale(0.5)
  let r0 = (q0 + q1).scale(0.5)
  let r1 = (q1 + q2).scale(0.5)
  let mid = (r0 + r1).scale(0.5)
  cubic_near_chord((p0, q0, r0, mid), a, b, tolerance, depth - 1) &&
  cubic_near_chord((mid, r1, q2, p3), a, b, tolerance, depth - 1)
}

///|
/// The box of a segment's control points, which holds the segment: `None` for a
/// kind with no such proof, or a point that is not finite.
fn control_box(seg : @values.Seg2) -> (Double, Double, Double, Double)? {
  let controls = match seg {
    Line(a~, b~) => [a, b]
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    Conic(a~, apex~, b~, w~) if w > 0.0 => [a, apex, b]
    _ => return None
  }
  if !all_finite(controls) {
    return None
  }
  let mut min_x = @double.infinity
  let mut max_x = @double.neg_infinity
  let mut min_y = @double.infinity
  let mut max_y = @double.neg_infinity
  for p in controls {
    min_x = min_x.fmin(p.x)
    max_x = max_x.fmax(p.x)
    min_y = min_y.fmin(p.y)
    max_y = max_y.fmax(p.y)
  }
  Some((min_x, max_x, min_y, max_y))
}

///|
/// Certify a short or reversing cubic's replacement by its chord, with clearance
/// from other contours. Control hull boxes enclose lines and polynomial Béziers;
/// unsupported segments conservatively prevent cleanup.
pub fn cubic_cleanup_chord(
  points : (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2),
  tolerance : Double,
  others : ArrayView[Array[@values.Seg2]],
) -> Bool {
  let (a, c1, c2, b) = points
  if !tolerance.is_finite() || !all_finite([a, c1, c2, b]) {
    return false
  }
  let chord = b - a
  let start = c1 - a
  let end = b - c2
  let middle = c2 - c1
  let suspect = start.dot(chord) < 0.0 ||
    end.dot(chord) < 0.0 ||
    start.dot(middle) < 0.0 ||
    end.dot(middle) < 0.0 ||
    (start.len() > 0.0 && start.len() < tolerance) ||
    (end.len() > 0.0 && end.len() < tolerance)
  if !suspect || !cubic_near_chord(points, a, b, tolerance, 10) {
    return false
  }
  others.all(contour => {
    contour.all(seg => {
      guard control_box(seg) is Some((min_x, max_x, min_y, max_y)) else {
        return false
      }
      // Disjoint expanded boxes prove Euclidean clearance greater than the
      // cleanup bound. Failure to prove clearance retains the original curve.
      max_x < a.x.fmin(b.x) - tolerance ||
      min_x > a.x.fmax(b.x) + tolerance ||
      max_y < a.y.fmin(b.y) - tolerance ||
      min_y > a.y.fmax(b.y) + tolerance
    })
  })
}

///|
/// A pair of outward-rounded coordinates. Every subdivision below encloses the
/// exact restriction of the input cubic, including de Casteljau rounding.
priv struct Hull {
  x : @geom.Interval
  y : @geom.Interval
}

///|
type HullQuad = (Hull, Hull, Hull, Hull)

///|
fn Hull::point(p : @values.Vec2) -> Hull {
  { x: @geom.Interval::point(p.x), y: @geom.Interval::point(p.y), }
}

///|
fn Hull::add(self : Hull, b : Hull) -> Hull {
  { x: self.x.add(b.x), y: self.y.add(b.y), }
}

///|
fn Hull::sub(self : Hull, b : Hull) -> Hull {
  { x: self.x.sub(b.x), y: self.y.sub(b.y), }
}

///|
fn Hull::scale(self : Hull, s : @geom.Interval) -> Hull {
  { x: self.x.mul(s), y: self.y.mul(s), }
}

///|
fn Hull::cross(self : Hull, b : Hull) -> @geom.Interval {
  self.x.mul(b.y).sub(self.y.mul(b.x))
}

///|
fn Hull::norm2(self : Hull) -> @geom.Interval {
  self.x.square().add(self.y.square())
}

///|
fn Hull::mid(self : Hull) -> @values.Vec2 {
  @values.vec2(
    self.x.lo * 0.5 + self.x.hi * 0.5,
    self.y.lo * 0.5 + self.y.hi * 0.5,
  )
}

///|
fn hull_split(p : HullQuad, t : @geom.Interval) -> (HullQuad, HullQuad) {
  let (a, b, c, d) = p
  let rest = @geom.Interval::point(1.0).sub(t)
  let mix = (a : Hull, b : Hull) => a.scale(rest).add(b.scale(t))
  let (ab, bc, cd) = (mix(a, b), mix(b, c), mix(c, d))
  let (abc, bcd) = (mix(ab, bc), mix(bc, cd))
  let m = mix(abc, bcd)
  ((a, ab, abc, m), (m, bcd, cd, d))
}

///|
fn hull_box(p : HullQuad) -> Hull {
  let (a, b, c, d) = p
  {
    x: a.x.hull(b.x).hull(c.x).hull(d.x),
    y: a.y.hull(b.y).hull(c.y).hull(d.y),
  }
}

///|
/// Enclose the true bounding-box diagonal, rather than sizing the radius by text
/// height or by a display polyline. Endpoints bound the box from inside; control
/// hulls bound it from outside. Eight dyadic subdivisions tighten both bounds.
fn radius_threshold(p : HullQuad) -> @geom.Interval {
  let half = @geom.Interval::point(0.5)
  let stack = [(p, 0)]
  let mut outer = hull_box(p)
  let mut inner = hull_box(p)
  let mut first = true
  while stack.pop() is Some((q, depth)) {
    if depth < 8 {
      let (l, r) = hull_split(q, half)
      stack.push((r, depth + 1))
      stack.push((l, depth + 1))
    } else {
      let (a, _, _, b) = q
      let h = hull_box(q)
      // Store minima of upper endpoint bounds and maxima of lower bounds
      // in an ordinary interval-shaped pair (it need not itself be ordered).
      let ends : Hull = {
        x: { lo: a.x.hi.fmin(b.x.hi), hi: a.x.lo.fmax(b.x.lo), },
        y: { lo: a.y.hi.fmin(b.y.hi), hi: a.y.lo.fmax(b.y.lo), },
      }
      if first {
        outer = h
        inner = ends
        first = false
      } else {
        outer = { x: outer.x.hull(h.x), y: outer.y.hull(h.y), }
        inner = { x: inner.x.hull(ends.x), y: inner.y.hull(ends.y), }
      }
    }
  }
  let width = (o : @geom.Interval, i : @geom.Interval) => {
    let point = @geom.Interval::point
    let span : @geom.Interval = {
      lo: point(i.hi).sub(point(i.lo)).lo.fmax(0.0),
      hi: point(o.hi).sub(point(o.lo)).hi,
    }
    span
  }
  let x = width(outer.x, inner.x)
  let y = width(outer.y, inner.y)
  x.square().add(y.square()).sqrt().div(@geom.Interval::point(10000.0))
}

///|
fn radius_terms(
  p : HullQuad,
  t : @geom.Interval,
) -> (@geom.Interval, @geom.Interval) {
  let point = @geom.Interval::point
  let (a, b, c, d) = p
  let v0 = b.sub(a).scale(point(3.0))
  let v1 = c.sub(b).scale(point(3.0))
  let v2 = d.sub(c).scale(point(3.0))
  let u = point(1.0).sub(t)
  let v = v0
    .scale(u.square())
    .add(v1.scale(u.mul(t).scale(2.0)))
    .add(v2.scale(t.square()))
  let w0 = v1.sub(v0).scale(point(2.0))
  let w1 = v2.sub(v1).scale(point(2.0))
  let w = w0.scale(u).add(w1.scale(t))
  let n = v.norm2()
  (n.mul(n).mul(n), v.cross(w).square())
}

///|
fn hull_restrict(p : HullQuad, lo : Double, hi : Double) -> HullQuad {
  let point = @geom.Interval::point
  let (left, _) = hull_split(p, point(hi))
  if lo == 0.0 {
    left
  } else {
    hull_split(left, point(lo).div(point(hi))).1
  }
}

///|
fn retained_cubic(
  p : HullQuad,
  start : @values.Vec2,
  end : @values.Vec2,
  tolerance : Double,
) -> @values.Seg2? {
  let (a, b, c, d) = p
  let (p1, p2) = (b.mid(), c.mid())
  // Matching Bernstein coefficients bound the pointwise rounding error of
  // the retained restriction by the largest control-point error.
  let limit = @geom.Interval::point(tolerance).square()
  for pair in [(a, start), (b, p1), (c, p2), (d, end)] {
    let (exact, rounded) = pair
    let error = exact.sub(Hull::point(rounded)).norm2()
    if !error.is_finite() || error.hi > limit.lo {
      return None
    }
  }
  Some(Cubic(p0=start, p1~, p2~, p3=end))
}

///|
/// How `cubic_cleanup_corners` replaces a stretch that is too tight.
#derive(Eq, Debug)
pub(all) enum TextCorner {
  /// The two tangents at its ends carried on to where they meet.
  Pointed
  /// Its chord. A curve that hooks back at its end can pass the segment after it,
  /// and tangents carried on pass it too; the chord stays on the near side.
  Flat
}

///|
/// Replace certified enclosures of sub-minimum-radius portions of a text cubic
/// by sharp corners. `tolerance` is the caller's text height / 500, in model
/// units. Points within `join` of each other are one point to the caller: every
/// piece made here has its ends farther apart than that, a stretch being widened
/// until it has, or the cubic is kept. The radius minimum remains the kernel's
/// true box diagonal / 10000 (unit span). The segments in `others` (other
/// contours, and the rest of this one that does not meet the cubic) must have
/// disjoint control boxes at every changed stretch.
///
/// No change, including subdivision, is returned without a proved bad interval.
/// Unresolved arithmetic, exhausted subdivision or an unproved deviation retains
/// the original cubic. Work is bounded by 8192 nodes, depth 24 and 256 expansion
/// steps per range.
pub fn cubic_cleanup_corners(
  points : (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2),
  tolerance : Double,
  join : Double,
  others : ArrayView[Array[@values.Seg2]],
  corner : TextCorner,
) -> Array[@values.Seg2]? {
  let point = @geom.Interval::point
  let (first_point, second_point, third_point, last_point) = points
  if !tolerance.is_finite() ||
    tolerance <= 0.0 ||
    !join.is_finite() ||
    join < 0.0 ||
    !all_finite([first_point, second_point, third_point, last_point]) {
    return None
  }
  let original = (
    Hull::point(first_point),
    Hull::point(second_point),
    Hull::point(third_point),
    Hull::point(last_point),
  )
  let threshold = radius_threshold(original).square()
  if !threshold.is_finite() || threshold.lo <= 0.0 {
    return None
  }
  let stack = [(0.0, 1.0, 0)]
  let ranges : Array[(Double, Double, Bool)] = []
  let mut visits = 0
  while stack.pop() is Some((lo, hi, depth)) {
    visits += 1
    if visits > 8192 {
      return None
    }
    let (speed6, cross2) = radius_terms(original, { lo, hi, })
    let limit = threshold.mul(cross2)
    // Compare R² without division: zero curvature has infinite radius,
    // whereas a stationary point remains unresolved and is subdivided.
    if speed6.is_finite() && limit.is_finite() && speed6.lo > limit.hi {
      continue
    }
    let bad = speed6.is_finite() && limit.is_finite() && speed6.hi < limit.lo
    if bad || depth == 24 {
      let k = ranges.length() - 1
      if k >= 0 && ranges[k].1 == lo {
        ranges[k] = (ranges[k].0, hi, ranges[k].2 || bad)
      } else {
        ranges.push((lo, hi, bad))
      }
    } else {
      let mid = lo * 0.5 + hi * 0.5
      stack.push((mid, hi, depth + 1))
      stack.push((lo, mid, depth + 1))
    }
  }
  if ranges.is_empty() || ranges.any(r => !r.2) {
    return None
  }
  let join2 = point(join).square().hi
  let apart = (a : Hull, b : Hull) => a.sub(b).norm2().lo > join2
  // A certified bad interval can be much narrower than the modelling scale:
  // its two shoulders would then collapse into one profile vertex. Enclose
  // it in a stretch whose endpoint separation is at least the radius minimum
  // and more than the joining distance.
  // The deviation and contour-clearance certificates below still apply to
  // the entire expanded stretch, not just to its bad-radius subset.
  let expanded : Array[(Double, Double)] = []
  for range in ranges {
    let (range_lo, range_hi, _) = range
    let mut lo = range_lo
    let mut hi = range_hi
    let mut separated = false
    for _ in 0..<256 {
      let (a, _, _, d) = hull_restrict(original, lo, hi)
      if d.sub(a).norm2().lo >= threshold.hi && apart(a, d) {
        separated = true
        break
      }
      let padding = (hi - lo) / 16.0
      lo = (lo - padding).fmax(0.0)
      hi = (hi + padding).fmin(1.0)
    }
    if !separated {
      return None
    }
    // What would be left of the cubic beside the stretch goes with it when its own
    // ends would join.
    let (a, _, _, d) = hull_restrict(original, lo, hi)
    if !apart(Hull::point(first_point), a) {
      lo = 0.0
    }
    if !apart(d, Hull::point(last_point)) {
      hi = 1.0
    }
    let k = expanded.length() - 1
    if k >= 0 &&
      (
        lo <= expanded[k].1 ||
        ({
          let (_, _, _, before) = hull_restrict(
            original,
            expanded[k].0,
            expanded[k].1,
          )
          !apart(before, a)
        })
      ) {
      expanded[k] = (expanded[k].0, expanded[k].1.fmax(hi))
    } else {
      expanded.push((lo, hi))
    }
  }
  let out : Array[@values.Seg2] = []
  let mut cursor = 0.0
  let mut end = first_point
  for stretch in expanded {
    let (lo, hi) = stretch
    let (a, b, c, d) = hull_restrict(original, lo, hi)
    let (v, w) = (b.sub(a), d.sub(c))
    let determinant = v.cross(w)
    let start = if lo == cursor { end } else { a.mid() }
    // The cubic's own end stays exactly where it is: the midpoint of its enclosure
    // can be the next double, and the next segment starts at the original.
    let finish = if hi >= 1.0 { last_point } else { d.mid() }
    // Widened stretches that ran into each other can come round to where they
    // began.
    let from = Hull::point(start)
    let to = Hull::point(finish)
    if !apart(from, to) {
      return None
    }
    // Parallel tangents never meet, and a corner that would join one of its
    // shoulders is none: both leave the chord.
    let mut pointed = false
    let mut corner_point = finish
    if corner is Pointed && !determinant.contains_zero() {
      let at = a.add(v.scale(d.sub(a).cross(w).div(determinant))).mid()
      let c = Hull::point(at)
      if apart(from, c) && apart(c, to) {
        pointed = true
        corner_point = at
      }
    }
    if !all_finite([start, corner_point, finish]) {
      return None
    }
    // All points of the original stretch lie in its Bezier control box.
    // Both replacement segments lie in the convex hull of their three
    // vertices. If the union box's diagonal <= tolerance, any point of
    // either set is within tolerance of every point of the other set.
    // This proves the Hausdorff bound in BOTH directions, and includes
    // interval subdivision error and rounding of the emitted vertices.
    let hull = hull_box((a, b, c, d))
    let vertices = hull_box((from, Hull::point(corner_point), to, to))
    let x = hull.x.hull(vertices.x)
    let y = hull.y.hull(vertices.y)
    let diagonal2 = point(x.hi)
      .sub(point(x.lo))
      .square()
      .add(point(y.hi).sub(point(y.lo)).square())
    if !diagonal2.is_finite() || diagonal2.hi > point(tolerance).square().lo {
      return None
    }
    // Match hook cleanup's contour-clearance rule: no other contour's
    // control hull may meet the box enclosing the old and new stretch.
    for contour in others {
      for segment in contour {
        guard control_box(segment) is Some((min_x, max_x, min_y, max_y)) else {
          return None
        }
        if !(max_x < x.lo || min_x > x.hi || max_y < y.lo || min_y > y.hi) {
          return None
        }
      }
    }
    if lo > cursor {
      guard retained_cubic(
          hull_restrict(original, cursor, lo),
          end,
          start,
          tolerance,
        )
        is Some(kept) else {
        return None
      }
      out.push(kept)
    }
    out.push(Line(a=start, b=corner_point))
    if pointed {
      out.push(Line(a=corner_point, b=finish))
    }
    cursor = hi
    end = finish
  }
  if cursor < 1.0 {
    guard retained_cubic(
        hull_restrict(original, cursor, 1.0),
        end,
        last_point,
        tolerance,
      )
      is Some(kept) else {
      return None
    }
    out.push(kept)
  }
  Some(out)
}
