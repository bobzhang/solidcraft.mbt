// The curves of a board's outline, with exact distances to them: whether a hole is in the board
// is never decided on a polygon. Ported from `Edge` of `crates/engine/src/cmd/board_import.rs`.

///|
using @values {type Vec2, vec2}

///|
using @dxf {type Geom}

///|
extend Vec2 with @geom.Vec2Geom::{dot, cross, len, len2, dist, perp, normalized}

///|
const WHOLE : Double = 6.283185307179586

///|
/// One curve of an outline, as drawn.
priv enum Edge {
  Line(Vec2, Vec2)
  /// Counter-clockwise about `c` from `a`, at the angle `from`, to `b`.
  Arc(
    c~ : Vec2,
    r~ : Double,
    a~ : Vec2,
    b~ : Vec2,
    from~ : Double,
    sweep~ : Double,
  )
  Circle(Vec2, Double)
}

///|
fn angle(v : Vec2) -> Double {
  @det.atan2(v.y, v.x)
}

///|
/// An angle from 0 up to a whole turn.
fn turned(a : Double) -> Double {
  let r = a % WHOLE
  if r < 0.0 {
    r + WHOLE
  } else {
    r
  }
}

///|
fn towards(angle : Double) -> Vec2 {
  let (sin, cos) = @det.sin_cos(angle)
  vec2(cos, sin)
}

///|
fn Edge::geom(self : Edge) -> Geom {
  match self {
    Line(a, b) => Line(a, b)
    Arc(c~, a~, b~, ..) => Arc(c~, a~, b~)
    Circle(c, r) => Circle(c, r)
  }
}

///|
fn Edge::ends(self : Edge) -> (Vec2, Vec2)? {
  match self {
    Line(a, b) | Arc(a~, b~, ..) => Some((a, b))
    Circle(_, _) => None
  }
}

///|
/// Whether the direction `d` from the centre points at the curve.
fn Edge::spans(self : Edge, d : Vec2) -> Bool {
  match self {
    Arc(from~, sweep~, ..) => turned(angle(d) - from) <= sweep
    _ => true
  }
}

///|
fn Edge::from_point(self : Edge, p : Vec2) -> Double {
  match self {
    Line(a, b) => p.dist(on_segment(p, a, b))
    Arc(c~, r~, ..) | Circle(c, r) => self.round_from_point(p, c, r)
  }
}

///|
fn Edge::round_from_point(
  self : Edge,
  p : Vec2,
  c : Vec2,
  r : Double,
) -> Double {
  let d = p - c
  let l = d.len()
  if l > 1.0e-12 && self.spans(d) {
    return (l - r).abs()
  }
  match self.ends() {
    Some((a, b)) => Double::min(p.dist(a), p.dist(b))
    None => r
  }
}

///|
/// The distance from the segment `u`–`v`: the least one between points of both, among which the
/// nearest pair is.
fn Edge::from_segment(self : Edge, u : Vec2, v : Vec2) -> Double {
  match self {
    Line(a, b) => between_segments(u, v, a, b)
    Arc(c~, r~, ..) | Circle(c, r) => {
      let mut best = Double::min(
        self.round_from_point(u, c, r),
        self.round_from_point(v, c, r),
      )
      if self.ends() is Some((a, b)) {
        best = Double::min(best, a.dist(on_segment(a, u, v)))
        best = Double::min(best, b.dist(on_segment(b, u, v)))
      }
      let d = on_segment(c, u, v) - c
      let l = d.len()
      if l > 1.0e-12 && self.spans(d) {
        best = Double::min(best, (l - r).abs())
      }
      // Where the segment crosses the curve.
      let w = v - u
      let qa = w.len2()
      let qb = 2.0 * (u - c).dot(w)
      let qc = (u - c).len2() - r * r
      let disc = qb * qb - 4.0 * qa * qc
      if qa > 1.0e-24 && disc >= 0.0 {
        let root = disc.sqrt()
        for t in [(-qb - root) / (2.0 * qa), (-qb + root) / (2.0 * qa)] {
          if t >= 0.0 && t <= 1.0 && self.spans(u + w.scale(t) - c) {
            return 0.0
          }
        }
      }
      best
    }
  }
}

///|
fn Edge::round(self : Edge) -> (Vec2, Double)? {
  match self {
    Arc(c~, r~, ..) | Circle(c, r) => Some((c, r))
    Line(_, _) => None
  }
}

///|
/// The distance between two arcs or circles: from the ends of each to the other, or between their
/// points on the line through both centres, or none where they cross.
fn Edge::from_round(self : Edge, other : Edge) -> Double {
  guard self.round() is Some((c1, r1)) && other.round() is Some((c2, r2)) else {
    return @double.infinity
  }
  let mut best = @double.infinity
  for pair in [(self, other), (other, self)] {
    if pair.0.ends() is Some((a, b)) {
      best = Double::min(best, pair.1.from_point(a))
      best = Double::min(best, pair.1.from_point(b))
    }
  }
  let w = c2 - c1
  let d = w.len()
  if d > 1.0e-12 {
    let u = w.scale(1.0 / d)
    for s in [(1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0)] {
      let (d1, d2) = (u.scale(s.0), u.scale(s.1))
      if self.spans(d1) && other.spans(d2) {
        best = Double::min(best, (c1 + d1.scale(r1)).dist(c2 + d2.scale(r2)))
      }
    }
    if d <= r1 + r2 && d >= (r1 - r2).abs() {
      let x = (d * d + r1 * r1 - r2 * r2) / (2.0 * d)
      let h = Double::max(r1 * r1 - x * x, 0.0).sqrt()
      let base = c1 + u.scale(x)
      let n = u.perp().scale(h)
      for p in [base + n, base - n] {
        if self.spans(p - c1) && other.spans(p - c2) {
          return 0.0
        }
      }
    }
  }
  best
}

///|
/// The curve counter-clockwise about `c` from `a` to `b`, a whole circle when they meet.
fn round_edge(c : Vec2, a : Vec2, b : Vec2) -> Edge {
  let r = c.dist(a)
  let from = angle(a - c)
  let sweep = turned(angle(b - c) - from)
  if a.dist(b) <= JOIN || sweep <= 0.0 {
    Circle(c, r)
  } else {
    Arc(c~, r~, a~, b~, from~, sweep~)
  }
}

///|
/// How often the ray from `p` towards +x crosses the curve. An end on the ray's line counts as
/// below it, for every curve, so a corner is crossed once or not at all.
fn Edge::crossings(self : Edge, p : Vec2) -> Int32 {
  match self {
    Line(a, b) =>
      if crosses(p, a, b, () => a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)) {
        1
      } else {
        0
      }
    Circle(c, r) => {
      let dy = p.y - c.y
      if dy.abs() >= r {
        return 0
      }
      let h = (r * r - dy * dy).sqrt()
      (if c.x - h > p.x { 1 } else { 0 }) + (if c.x + h > p.x { 1 } else { 0 })
    }
    Arc(c~, r~, a~, b~, from~, sweep~) => {
      // Pieces that rise or fall all the way, each on one side of the centre.
      let quarter = 1.5707963267948966
      let cuts = [quarter, 3.0 * quarter]
        .map(k => turned(k - from))
        .filter(t => t > 0.0 && t < sweep)
      cuts.sort()
      let stops = [0.0, ..cuts, sweep]
      let point = (t : Double) => {
        if t <= 0.0 {
          a
        } else if t >= sweep {
          b
        } else {
          c + towards(from + t).scale(r)
        }
      }
      let mut n = 0
      for k in 0..<(stops.length() - 1) {
        let right = @det.cos(from + (stops[k] + stops[k + 1]) / 2.0) > 0.0
        if crosses(p, point(stops[k]), point(stops[k + 1]), () => {
            let dy = p.y - c.y
            let h = Double::max(r * r - dy * dy, 0.0).sqrt()
            if right {
              c.x + h
            } else {
              c.x - h
            }
          }) {
          n += 1
        }
      }
      n
    }
  }
}

///|
/// Whether a piece that rises or falls all the way crosses the ray from `p` towards +x, whose
/// line it meets at `x`.
fn crosses(p : Vec2, s : Vec2, e : Vec2, x : () -> Double) -> Bool {
  (s.y > p.y) != (e.y > p.y) && x() > p.x
}

///|
/// The point of the segment nearest to `p`.
fn on_segment(p : Vec2, a : Vec2, b : Vec2) -> Vec2 {
  let w = b - a
  let l2 = w.len2()
  if l2 <= 1.0e-24 {
    return a
  }
  a + w.scale(((p - a).dot(w) / l2).clamp(min=0.0, max=1.0))
}

///|
fn between_segments(u : Vec2, v : Vec2, a : Vec2, b : Vec2) -> Double {
  let d1 = (v - u).cross(a - u)
  let d2 = (v - u).cross(b - u)
  let d3 = (b - a).cross(u - a)
  let d4 = (b - a).cross(v - a)
  if d1 * d2 < 0.0 && d3 * d4 < 0.0 {
    return 0.0
  }
  Double::min(
    Double::min(u.dist(on_segment(u, a, b)), v.dist(on_segment(v, a, b))),
    Double::min(a.dist(on_segment(a, u, v)), b.dist(on_segment(b, u, v))),
  )
}
