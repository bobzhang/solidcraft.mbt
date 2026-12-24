// What a flat region of lines and arcs passes over as it slides or turns in its plane: the
// sides that lead are where the motion ends, the others where it began, and between them run
// the ways of the points where the one meets the other (the envelope of
// `solidcore/crates/solidcore-sweep/src/sweep/swept_volume.rs`, here in the plane). How often
// that closed line winds about a point is how often the region comes over it, so the region
// passed over is where it winds at all.

///|
priv enum PlaneMotion {
  Slide(@values.Vec2)
  /// About a point, counter-clockwise by the angle.
  Turn(@values.Vec2, Double)
}

///|
fn PlaneMotion::pace(self : PlaneMotion, p : @values.Vec2) -> @values.Vec2 {
  match self {
    Slide(by) => by
    Turn(c, angle) => (p - c).perp().scale(if angle < 0.0 { -1.0 } else { 1.0 })
  }
}

///|
fn PlaneMotion::moved(self : PlaneMotion, s : @values.Seg2) -> @values.Seg2 {
  match (self, s) {
    (Slide(by), s) => moved_seg(s, by)
    (Turn(c, angle), Line(a~, b~)) =>
      Line(a=turned_in_plane(a, c, angle), b=turned_in_plane(b, c, angle))
    (Turn(c, angle), Arc(center~, radius~, start~, sweep~)) =>
      Arc(
        center=turned_in_plane(center, c, angle),
        radius~,
        start=start + angle,
        sweep~,
      )
    (_, s) => s
  }
}

///|
fn turned_in_plane(
  p : @values.Vec2,
  c : @values.Vec2,
  angle : Double,
) -> @values.Vec2 {
  let (cos, sin) = (@det.cos(angle), @det.sin(angle))
  let d = p - c
  c + @values.vec2(d.x * cos - d.y * sin, d.x * sin + d.y * cos)
}

///|
/// The way of a point, `None` for one that stays.
fn PlaneMotion::way(self : PlaneMotion, p : @values.Vec2) -> @values.Seg2? {
  match self {
    Slide(by) => Some(Line(a=p, b=p + by))
    Turn(c, angle) => {
      let d = p - c
      if d.len() <= 1.0e-9 {
        None
      } else {
        Some(
          Arc(center=c, radius=d.len(), start=@det.atan2(d.y, d.x), sweep=angle),
        )
      }
    }
  }
}

///|
/// The part of a line or an arc between two parameters.
fn seg_part(s : @values.Seg2, from : Double, to : Double) -> @values.Seg2 {
  match s {
    Line(a~, b~) =>
      Line(
        a=if from == 0.0 { a } else { a.lerp(b, from) },
        b=if to == 1.0 { b } else { a.lerp(b, to) },
      )
    Arc(center~, radius~, start~, sweep~) =>
      Arc(
        center~,
        radius~,
        start=start + sweep * from,
        sweep=sweep * (to - from),
      )
    s => s
  }
}

///|
/// Where an angle lies on an arc, as its parameter, `None` past its ends.
fn on_arc(start : Double, sweep : Double, angle : Double) -> Double? {
  let tau = @values.TAU
  let along = if sweep < 0.0 { start - angle } else { angle - start }
  let turn = along - (along / tau).floor() * tau
  let t = turn / sweep.abs()
  if t <= 1.0 {
    Some(t)
  } else {
    None
  }
}

///|
/// Where the region's side stops leading or trailing, between the segment's ends.
fn PlaneMotion::turns(self : PlaneMotion, s : @values.Seg2) -> Array[Double] {
  let found = []
  match (self, s) {
    (Turn(c, _), Line(a~, b~)) => {
      let d = b - a
      found.push((c - a).dot(d) / d.dot(d))
    }
    (_, Arc(center~, start~, sweep~, ..)) => {
      let toward = match self {
        Slide(by) => by.perp()
        Turn(c, _) => center - c
      }
      if toward.len() > 1.0e-9 {
        let angle = @det.atan2(toward.y, toward.x)
        for a in [angle, angle + HALF_TURN] {
          if on_arc(start, sweep, a) is Some(t) {
            found.push(t)
          }
        }
      }
    }
    _ => ()
  }
  cut_places(found)
}

///|
/// The parameters strictly between the ends, in order.
fn cut_places(found : Array[Double]) -> Array[Double] {
  let inside = found.filter(t => t > 1.0e-9 && t < 1.0 - 1.0e-9)
  inside.sort()
  let out = [0.0]
  for t in inside {
    if t - out[out.length() - 1] > 1.0e-9 {
      out.push(t)
    }
  }
  out.push(1.0)
  out
}

///|
fn seg_parts(s : @values.Seg2, cuts : Array[Double]) -> Array[@values.Seg2] {
  Array::makei(cuts.length() - 1, i => seg_part(s, cuts[i], cuts[i + 1]))
}

///|
/// The closed line about what the region passes over.
fn passing_line(
  region : @values.Region2,
  motion : PlaneMotion,
) -> Array[@values.Seg2] {
  let line = []
  for k, l in [region.outer, ..region.holes] {
    let l = if l.is_ccw() == (k == 0) { l } else { l.reversed() }
    let pieces = l.segs
      .iter()
      .flat_map(s => seg_parts(s, motion.turns(s)).iter())
      .collect()
    let leads = pieces.map(s => {
      let p = s.point_at(0.5)
      let along = s.point_at(0.5 + 1.0e-4) - s.point_at(0.5 - 1.0e-4)
      let pace = motion.pace(p)
      pace.cross(along) > 1.0e-7 * pace.len() * along.len()
    })
    for i, s in pieces {
      line.push(if leads[i] { motion.moved(s) } else { s })
      let next = (i + 1) % pieces.length()
      if leads[i] != leads[next] && motion.way(s.end()) is Some(way) {
        line.push(if leads[i] { way.reversed() } else { way })
      }
    }
  }
  line
}

///|
/// The angle rays are cast at: along no side a design has.
const RAY_ANGLE : Double = 0.73912846

///|
/// How often the closed line winds about the point.
fn winds(line : Array[@values.Seg2], p : @values.Vec2) -> Int32 {
  let e = @values.vec2(@det.cos(RAY_ANGLE), @det.sin(RAY_ANGLE))
  let mut turns = 0
  for s in line {
    match s {
      Line(a~, b~) => {
        let (a, b) = (a - p, b - p)
        let (ya, yb) = (e.cross(a), e.cross(b))
        let up = ya <= 0.0 && yb > 0.0
        let down = yb <= 0.0 && ya > 0.0
        if up || down {
          let (xa, xb) = (e.dot(a), e.dot(b))
          if xa + (xb - xa) * (ya / (ya - yb)) > 0.0 {
            turns += if up { 1 } else { -1 }
          }
        }
      }
      Arc(center~, radius~, start~, sweep~) => {
        let c = center - p
        let (cx, cy) = (e.dot(c), e.cross(c))
        if cy.abs() < radius {
          let half = (radius * radius - cy * cy).sqrt()
          for side in [-half, half] {
            if cx + side > 0.0 {
              let angle = @det.atan2(-cy, side) + RAY_ANGLE
              if on_arc(start, sweep, angle) is Some(_) {
                turns += if (side > 0.0) == (sweep > 0.0) { 1 } else { -1 }
              }
            }
          }
        }
      }
      _ => ()
    }
  }
  turns
}

///|
/// The parameter of the point on the segment, `None` where it isn't on it.
fn place_on(s : @values.Seg2, p : @values.Vec2, within : Double) -> Double? {
  match s {
    Line(a~, b~) => {
      let d = b - a
      let t = (p - a).dot(d) / d.dot(d)
      if t >= 0.0 && t <= 1.0 && a.lerp(b, t).dist(p) <= within {
        Some(t)
      } else {
        None
      }
    }
    Arc(center~, radius~, start~, sweep~) => {
      let d = p - center
      if (d.len() - radius).abs() <= within {
        on_arc(start, sweep, @det.atan2(d.y, d.x))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// Points where the carriers of two segments cross.
fn carriers_meet(s : @values.Seg2, t : @values.Seg2) -> Array[@values.Vec2] {
  match (s, t) {
    (Line(a~, b~), Line(a=c, b=d)) => {
      let (u, v) = (b - a, d - c)
      let turn = u.cross(v)
      if turn.abs() <= 1.0e-12 * u.len() * v.len() {
        []
      } else {
        [a + u.scale((c - a).cross(v) / turn)]
      }
    }
    (Line(a~, b~), Arc(center~, radius~, ..))
    | (Arc(center~, radius~, ..), Line(a~, b~)) => {
      guard (b - a).normalized() is Some(u) else { return [] }
      let foot = a + u.scale((center - a).dot(u))
      let left = radius * radius - (foot - center).dot(foot - center)
      if left < -1.0e-9 * radius {
        []
      } else {
        let half = fmax(left, 0.0).sqrt()
        [foot + u.scale(half), foot - u.scale(half)]
      }
    }
    (Arc(center=c, radius=r, ..), Arc(center=d, radius=q, ..)) => {
      let apart = d - c
      let l = apart.len()
      if l <= 1.0e-9 {
        return []
      }
      let u = apart.over(l)
      let x = (l * l + r * r - q * q) / (2.0 * l)
      let left = r * r - x * x
      if left < -1.0e-9 * r {
        []
      } else {
        let half = fmax(left, 0.0).sqrt()
        let foot = c + u.scale(x)
        [foot + u.perp().scale(half), foot - u.perp().scale(half)]
      }
    }
    _ => []
  }
}

///|
/// The region of lines and arcs the motion carries `region` over, `None` where it can't be
/// told (parts that all but touch, or more than one outline).
fn passed_over(
  region : @values.Region2,
  motion : PlaneMotion,
) -> @values.Region2? {
  let line = passing_line(region, motion)
  let mut size = 1.0
  for s in line {
    size = fmax(size, fmax(s.start().len(), s.point_at(0.5).len()))
  }
  let within = 1.0e-9 * size
  let cuts = line.map(_ => [])
  for i, s in line {
    for j, t in line {
      if i == j {
        continue
      }
      for p in [t.start(), t.end(), ..carriers_meet(s, t)] {
        if place_on(s, p, 10.0 * within) is Some(at) &&
          place_on(t, p, 10.0 * within) is Some(_) {
          cuts[i].push(at)
        }
      }
    }
  }
  let beside = 1.0e-6 * size
  let kept : Array[@values.Seg2] = []
  for i, s in line {
    for part in seg_parts(s, cut_places(cuts[i])) {
      if part.start().dist(part.end()) <= 100.0 * within &&
        part.point_at(0.5).dist(part.start()) <= 100.0 * within {
        continue
      }
      let p = part.point_at(0.5)
      let along = part.point_at(0.5 + 1.0e-4) - part.point_at(0.5 - 1.0e-4)
      guard along.normalized() is Some(u) else { continue }
      let left = winds(line, p + u.perp().scale(beside)) != 0
      let right = winds(line, p - u.perp().scale(beside)) != 0
      if left == right || kept.any(k => k.point_at(0.5).dist(p) <= beside) {
        continue
      }
      kept.push(if left { part } else { part.reversed() })
    }
  }
  let loops = []
  while kept.pop() is Some(first) {
    let segs = [first]
    while segs[segs.length() - 1].end().dist(first.start()) > beside {
      let at = segs[segs.length() - 1].end()
      let next = []
      for k, s in kept {
        if s.start().dist(at) <= beside {
          next.push(k)
        }
      }
      guard next is [k] else { return None }
      segs.push(kept.remove(k))
    }
    loops.push(({ segs: runs_joined(segs), } : @values.Loop2))
  }
  let outer = loops.filter(l => l.is_ccw())
  guard outer is [outer] else { return None }
  Some({ outer, holes: loops.filter(l => !l.is_ccw()), })
}

///|
/// The closed run with its ends exactly on each other, and pieces of one line or circle that
/// go on from each other as one.
fn runs_joined(segs : Array[@values.Seg2]) -> Array[@values.Seg2] {
  let out : Array[@values.Seg2] = []
  let one = (a : @values.Seg2, b : @values.Seg2) => {
    match (a, b) {
      (Line(a=p, b=q), Line(a=r, b=s)) => {
        let (u, v) = (q - p, s - r)
        if u.cross(v).abs() <= 1.0e-9 * u.len() * v.len() && u.dot(v) > 0.0 {
          Some(@values.Seg2::Line(a=p, b=s))
        } else {
          None
        }
      }
      (
        Arc(center=c, radius=r, start=s, sweep=w),
        Arc(center=d, radius=q, sweep=v, ..),
      ) =>
        if c.dist(d) <= 1.0e-8 &&
          (r - q).abs() <= 1.0e-8 &&
          (w > 0.0) == (v > 0.0) {
          Some(Arc(center=c, radius=r, start=s, sweep=w + v))
        } else {
          None
        }
      _ => None
    }
  }
  for s in segs {
    if out.last() is Some(before) && one(before, s) is Some(both) {
      out[out.length() - 1] = both
    } else {
      out.push(s)
    }
  }
  if out.length() > 1 && one(out[out.length() - 1], out[0]) is Some(both) {
    ignore(out.pop())
    out[0] = both
  }
  // A line's ends go to those of the arcs beside it.
  let n = out.length()
  for i in 0..<n {
    if out[i] is Line(a~, b~) {
      let before = out[(i + n - 1) % n]
      let after = out[(i + 1) % n]
      out[i] = Line(
        a=if before is Arc(_) { before.end() } else { a },
        b=if after is Arc(_) || n > 1 { after.start() } else { b },
      )
      if before is Line(a=p, ..) && n > 1 {
        out[(i + n - 1) % n] = Line(
          a=p,
          b=if out[i] is Line(a~, ..) { a } else { a },
        )
      }
    }
  }
  out
}
