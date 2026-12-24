// Ported from solidcore-kernel/src/sweep/rotational_sweep_geometry.rs (`check_curve_sweep`),
// sweep/analytic_revolution.rs (`candidate`, for the free-form curves that are lines and
// circles) and crates/kernel-solidcore/src/smlib_sweeps.rs (`curves`): the free-form pieces of
// a profile and the faces they turn into.

///|
/// The pieces as the curves that are turned: one each, but one for each run of pieces of one
/// free-form curve, cut where it bends sharply.
fn drawn_curves(
  plane : Plane,
  pieces : Array[Piece],
) -> Array[Drawn] raise PrimitiveError {
  let out : Array[Drawn] = []
  let mut first = 0
  while pieces.get(first) is Some({ loop_, .. }) {
    let row = []
    while pieces.get(first + row.length()) is Some(p) && p.loop_ == loop_ {
      row.push(p)
    }
    first += row.length()
    let curves = @extrude.profile_curves(plane, row.map(p => p.seg), i => {
      row.get(i) is Some(p) && p.joins
    }) catch {
      Invalid(m) => raise Invalid(m)
      Failed(m) => raise Failed(m)
    }
    for item in curves {
      let (places, free) = item
      let segments = []
      for i in places {
        if row.get(i) is Some(p) {
          segments.append(p.numbers)
        }
      }
      segments.sort()
      segments.dedup()
      match free {
        None => {
          guard places is [i] && row.get(i) is Some(p) else { continue }
          let (curve, arc) = seg_curve(plane, p.seg)
          out.push({ curve, arc, loop_, segments, })
        }
        Some({ degree, knots, points, rational, }) => {
          let nurb : Nurb = { degree, knots, points, rational, }
          let curve = if nurb.as_line() is Some(line) {
            Straight(line)
          } else if places is [i] &&
            row.get(i) is Some(p) &&
            as_circle(p.seg) is Some(arc) {
            seg_curve(plane, arc).0
          } else {
            Free(nurb)
          }
          out.push({ curve, arc: None, loop_, segments, })
        }
      }
    }
  }
  out
}

///|
/// The line a free-form curve runs along, all its control points on it and one after another.
fn Nurb::as_line(self : Nurb) -> LineCurve? {
  let (a, b) = (self.first(), self.last())
  guard LineCurve::segment(a, b) is Some(line) else { return None }
  let v = line.vector
  let zero = EFF_ZERO *
    (1.0 + fmax(@geom.max_dimension(a), @geom.max_dimension(b)))
  let mut last = 0.0
  for p in self.control_polygon() {
    let t = (p - a).dot(v)
    if dist(p, a + times(v, t)) > zero || t < last - zero {
      return None
    }
    last = t
  }
  Some(line)
}

///|
/// The arc a conic is, to rounding.
fn as_circle(s : Seg2) -> Seg2? {
  guard s is Conic(a~, apex~, b~, w~) else { return None }
  let middle = (a + b).scale(0.5)
  let down = middle - apex
  let (side, half, height) = (a.dist(apex), a.dist(middle), down.len())
  let size = 1.0 + fmax(a.len(), b.len())
  if !(half > EFF_ZERO_SQRT && height > EFF_ZERO_SQRT) ||
    (b.dist(apex) - side).abs() > 1.0e-9 * size ||
    (w - half / side).abs() * side > 1.0e-9 * size {
    return None
  }
  let center = apex + down.scale(side * side / (height * height))
  let sweep = 2.0 * @det.atan2(height, half)
  let from = a - center
  Some(
    Arc(
      center~,
      radius=side * half / height,
      start=@det.atan2(from.y, from.x),
      sweep=if (apex - a).cross(b - apex) < 0.0 { -sweep } else { sweep },
    ),
  )
}

///|
/// The parameters the curve is looked at: `n` steps between each two of its knots.
fn Nurb::stations(self : Nurb, n : Int32) -> Array[Double] {
  let out = []
  for i in 1..<self.knots.length() {
    let span : Span = { lo: at(self.knots, i - 1), hi: at(self.knots, i), }
    if span.hi > span.lo {
      for k in 0..<n {
        out.push(span.at(k.to_double() / n.to_double()))
      }
    }
  }
  out.push(self.hi())
  out
}

///|
/// Whether the curve comes back to the axis away from its ends.
fn Nurb::touches_axis(self : Nurb, base : Vec3, axis : Vec3) -> Bool {
  let far = self
    .stations(32)
    .map(t => axis_distance(base, axis, self.evaluate(t)))
  let n = far.length()
  // the ends' own stretches on the axis are theirs
  let mut lo = 0
  while lo < n && far[lo] < BODY_TOL {
    lo += 1
  }
  let mut hi = n - 1
  while hi > lo && far[hi] < BODY_TOL {
    hi -= 1
  }
  for i in (lo + 1)..<hi {
    if far[i] <= far[i - 1] && far[i] <= far[i + 1] {
      // the least distance between the neighbours, by thirds
      let t = self.stations(32)
      let mut a = t[i - 1]
      let mut b = t[i + 1]
      for _ in 0..<60 {
        let (p, q) = (a + (b - a) / 3.0, b - (b - a) / 3.0)
        let d = (t : Double) => axis_distance(base, axis, self.evaluate(t))
        if d(p) < d(q) {
          b = q
        } else {
          a = p
        }
      }
      if axis_distance(base, axis, self.evaluate(0.5 * (a + b))) < BODY_TOL {
        return true
      }
    }
  }
  false
}

///|
/// The parameters of the curve's nearest places to `p`: both ends for a point where it closes.
fn Nurb::feet(self : Nurb, p : Vec3) -> Array[Double] {
  let t = self.stations(16)
  let gap = (t : Double) => dist(self.evaluate(t), p)
  let gaps = t.map(gap)
  let n = t.length()
  let found = []
  let mut least = @double.infinity
  for i in 0..<n {
    let (before, after) = (
      if i > 0 {
        gaps[i - 1]
      } else {
        @double.infinity
      },
      if i < n - 1 {
        gaps[i + 1]
      } else {
        @double.infinity
      },
    )
    if gaps[i] > before || gaps[i] > after {
      continue
    }
    let range : Span = {
      lo: if i > 0 {
        t[i - 1]
      } else {
        t[i]
      },
      hi: if i < n - 1 {
        t[i + 1]
      } else {
        t[i]
      },
    }
    let mut at = t[i]
    let mut best = gaps[i]
    for _ in 0..<30 {
      let (c, d, e) = self.derivs2(at)
      let off = c - p
      let slope = off.dot(d)
      let bend = d.dot(d) + off.dot(e)
      let step = if bend > 0.0 { slope / bend } else { slope / d.dot(d) }
      if !finite(step) {
        break
      }
      let next = range.clamp(at - step)
      let g = gap(next)
      if !(g < best) {
        break
      }
      at = next
      best = g
    }
    least = fmin(least, best)
    found.push((at, best))
  }
  found
  .filter(f => f.1 <= least + EFF_ZERO * (1.0 + @geom.max_dimension(p)))
  .map(f => f.0)
}

///|
/// The (u, v) line of an edge that is one of the sides of a free-form curve's face.
fn Turned::drop_side(self : Turned, c : EdgeCurve) -> Nurb? {
  let (u, v) = (self.net.u(), self.net.v())
  let corner = (x, y) => ({ x, y, } : Vec2)
  let span = c.span()
  let mut best : (Double, Vec2, Vec2)? = None
  for
    side in [
      (corner(u.lo, v.lo), corner(u.hi, v.lo)),
      (corner(u.lo, v.hi), corner(u.hi, v.hi)),
      (corner(u.lo, v.lo), corner(u.lo, v.hi)),
      (corner(u.hi, v.lo), corner(u.hi, v.hi)),
    ] {
    for way in [side, (side.1, side.0)] {
      let (p, q) = way
      let mut off = 0.0
      for i in 0..<5 {
        let t = i.to_double() / 4.0
        let at = p.scale(1.0 - t) + q.scale(t)
        off = fmax(off, dist(self.point(at.x, at.y), c.eval(span.at(t))))
      }
      if off <= BODY_TOL &&
        (best is None || (best is Some((b, _, _)) && off < b)) {
        best = Some((off, p, q))
      }
    }
  }
  guard best is Some((_, p, q)) else { return None }
  uv_line(p, q, span)
}
