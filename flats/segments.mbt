// Lines and arcs against each other (`segments.rs` of `crates/feature-contact`).

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  lerp,
  normalized,
  perp,
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dist, dot, len, normalized}

///|
extend @values.Plane with @geom.PlaneGeom::{
  dir_to_local,
  height,
  normal,
  to_local,
  to_world,
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  area_term,
  bounds,
  closest_param,
  derivative,
  distance_to,
  end,
  length,
  mapped,
  point_at,
  reversed,
  start,
}

///|
/// How near a point is to count as on a segment, where two meet (mm).
const MEET : Double = 1.0e-9

///|
const TAU : Double = 6.283185307179586

///|
fn least(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn most(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// A segment with its box.
priv struct Side {
  seg : @values.Seg2
  box : @geom.Aabb2
}

///|
fn Side::of(seg : @values.Seg2) -> Side {
  { seg, box: seg.bounds(), }
}

///|
/// The distance between two boxes, 0 where they meet.
fn box_gap(a : @geom.Aabb2, b : @geom.Aabb2) -> Double {
  let apart = (a0 : Double, a1 : Double, b0 : Double, b1 : Double) => {
    most(most(a0 - b1, b0 - a1), 0.0)
  }
  @values.vec2(
    apart(a.min.x, a.max.x, b.min.x, b.max.x),
    apart(a.min.y, a.max.y, b.min.y, b.max.y),
  ).len()
}

///|
/// How far `p` is from the nearest of the sides.
fn clearance(p : @values.Vec2, sides : Array[Side]) -> Double {
  let mut best = @double.infinity
  for s in sides {
    if s.box.distance_to(p) < best {
      best = least(best, s.seg.distance_to(p))
    }
  }
  best
}

///|
/// Where the line or circle of `s` meets that of `t`, or nearly does; one point is given twice.
/// None where they are apart, or on the same line or about the same centre.
fn carriers_meet(s : @values.Seg2, t : @values.Seg2) -> Array[@values.Vec2] {
  match (s, t) {
    (Line(a~, b~), Line(a=c, b=d)) => {
      let (x, y) = ((b - a).cross(c - a), (b - a).cross(d - a))
      if x == y {
        return []
      }
      let p = c.lerp(d, x / (x - y))
      [p, p]
    }
    (Line(a~, b~), Arc(center~, radius~, ..))
    | (Arc(center~, radius~, ..), Line(a~, b~)) => {
      guard (b - a).normalized() is Some(along) else { return [] }
      let (foot, off) = (along.dot(center - a), along.cross(center - a))
      let half = most(radius * radius - off * off, 0.0).sqrt()
      [a + along.scale(foot - half), a + along.scale(foot + half)]
    }
    (Arc(center=c0, radius=r0, ..), Arc(center=c1, radius=r1, ..)) => {
      let apart = c0.dist(c1)
      guard (c1 - c0).normalized() is Some(along) else { return [] }
      let x = (apart * apart + r0 * r0 - r1 * r1) / (2.0 * apart)
      let half = most(r0 * r0 - x * x, 0.0).sqrt()
      let foot = c0 + along.scale(x)
      [foot + along.perp().scale(half), foot - along.perp().scale(half)]
    }
    // Never kept in an outline.
    _ => []
  }
}

///|
/// Each point where two segments cross, touch, or begin or stop running along each other.
fn meetings(s : @values.Seg2, t : @values.Seg2) -> Array[@values.Vec2] {
  [..carriers_meet(s, t), s.start(), s.end(), t.start(), t.end()].filter(p => {
    s.distance_to(p) <= MEET && t.distance_to(p) <= MEET
  })
}

///|
/// How far apart two segments are, 0 where they meet. The nearest points of two that don't are an
/// end of one and the point of the other nearest it, or both on the line through an arc's centre.
fn distance(s : @values.Seg2, t : @values.Seg2) -> Double {
  if !meetings(s, t).is_empty() {
    return 0.0
  }
  let mut best = @double.infinity
  for p in [s.start(), s.end()] {
    best = least(best, t.distance_to(p))
  }
  for p in [t.start(), t.end()] {
    best = least(best, s.distance_to(p))
  }
  match (s, t) {
    (Line(..) as line, Arc(center~, ..) as arc)
    | (Arc(center~, ..) as arc, Line(..) as line) =>
      least(best, arc.distance_to(line.point_at(line.closest_param(center))))
    (Arc(center=c0, radius~, ..), Arc(center=c1, ..)) => {
      guard (c1 - c0).normalized() is Some(along) else { return best }
      for side in [1.0, -1.0] {
        let p = c0 + along.scale(radius * side)
        if s.distance_to(p) <= MEET {
          best = least(best, t.distance_to(p))
        }
      }
      best
    }
    _ => best
  }
}

///|
/// Whether `p`, which is on none of the sides, is in the material they bound: how often they wind
/// round it. An arc winds as its chord does, and once more round a point between the two.
fn inside(p : @values.Vec2, sides : Array[Side]) -> Bool {
  let mut wound = 0.0
  for side in sides {
    let (a, b) = (side.seg.start() - p, side.seg.end() - p)
    let chord = @det.atan2(a.cross(b), a.dot(b))
    wound += match side.seg {
      Arc(center~, radius~, sweep~, ..) if p.dist(center) < radius => {
        // The side of the chord `p` is on.
        let right = chord < 0.0
        if sweep.abs() >= TAU {
          if sweep > 0.0 {
            TAU
          } else {
            -TAU
          }
        } else if sweep > 0.0 && right {
          chord + TAU
        } else if sweep < 0.0 && !right {
          chord - TAU
        } else {
          chord
        }
      }
      _ => chord
    }
  }
  (wound / TAU).abs() > 0.5
}
