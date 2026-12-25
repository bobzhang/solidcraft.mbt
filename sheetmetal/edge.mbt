// The free edges of a sheet: what a flange or a hem is put on, and how the outline beside it runs.
// Ported from crates/doc/src/sheet_surface_features.rs (`free_edge_at`, `joint_along`,
// `edge_slants`, `moved_ends`, `round_ends`, `move_stretch`, `to_line`, `crossed`).

///|
/// A free edge of a panel, its material on the left of the way from `a` to `b`. `far_face`:
/// picked nearer the face a thickness in.
priv struct FreeEdge {
  panel : Int32
  a : @values.Vec2
  b : @values.Vec2
  far_face : Bool
}

///|
/// The band a mitre takes off one of its panels.
priv struct LapBand {
  start : @values.Vec2
  way : @values.Vec2
  length : Double
  into : @values.Vec2
  cut : Double
}

///|
/// How near an edge's end lies to a line of a mitre's band to be on it.
const ON_LAP : Double = 1.0e-6

///|
fn lap_band(rip : Rip, on_a : Bool, t : Double) -> LapBand? {
  let (start, end) = if on_a { rip.a } else { rip.b }
  let (a, b) = rip.lap.cuts(rip.turn, t)
  guard (end - start).unit2() is Some(way) else { return None }
  Some({
    start,
    way,
    length: start.dist2(end),
    into: if on_a {
      way.left()
    } else {
      -way.left()
    },
    cut: if on_a {
      a
    } else {
      b
    },
  })
}

///|
fn LapBand::holds(self : LapBand, a : @values.Vec2, b : @values.Vec2) -> Bool {
  [a, b].all(p => {
    let v = p - self.start
    let (s, n) = (v.dot2(self.way), v.dot2(self.into))
    s >= -ON_LAP &&
    s <= self.length + ON_LAP &&
    n >= -ON_LAP &&
    n <= self.cut + ON_LAP
  })
}

///|
/// Whether a joint of the sheet lies along the edge `a`-`b` of panel `i`: `Some(true)` for a
/// bend, `Some(false)` for a rip.
fn Sheet::joint_along(
  self : Sheet,
  i : Int32,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Bool? {
  for j in self.joints {
    let (band, length) = match j.kind {
      Bent(bend) => (self.rule.thickness, bend.length)
      RunsOn(length, _) => (0.0, length)
      Ripped(_) => (0.0, @double.infinity)
    }
    for x in [(j.a, 1.0), (j.b, -1.0)] {
      let (an, side) = x
      let off = (p : @values.Vec2) => -side * an.dir.cross2(p - an.origin)
      let (oa, ob) = (off(a), off(b))
      let along = (a.lerp2(b, 0.5) - an.origin).dot2(an.dir)
      let beside = length == @double.infinity ||
        (along >= -1.0e-6 && along <= length + 1.0e-6)
      if an.panel == i &&
        (oa - ob).abs() <= 1.0e-6 &&
        oa >= -1.0e-6 &&
        oa <= band + 1.0e-6 &&
        beside {
        return Some(j.kind is Bent(_))
      }
    }
  }
  None
}

///|
/// The free edge nearest `p`, a point on the folded sheet; none where none lies near.
fn Sheet::free_edge_at(
  self : Sheet,
  p : @values.Vec3,
) -> FreeEdge? raise SheetError {
  let t = self.rule.thickness
  let reach = t * 2.0 + 1.0e-3
  let places = self.places()
  let mut best : (Double, FreeEdge)? = None
  let mut bent = @double.infinity
  // whether another edge is as near as the nearest
  let mut tied = false
  for i, panel in self.panels {
    let q = at(places, i).inverse().point(p)
    if !(q.z >= -t - 1.0e-6 && q.z <= 2.0 * t + 1.0e-6) {
      continue
    }
    let pick = v2(q.x, q.y)
    let off = (fmax(0.0, fmin(t, q.z)) - q.z).abs()
    let loops = [panel.region.outer]
    loops.append(panel.region.holes)
    for l in loops {
      for s in l.segs {
        guard s is Line(a~, b~) else { continue }
        let d = from_stretch(pick, a, b)
        let dist = (d * d + off * off).sqrt()
        if self.joint_along(i, a, b) is Some(bend) {
          if bend {
            bent = fmin(bent, dist)
          }
          continue
        }
        let lapped = self.joints.any(j => {
          j.kind is Ripped(rip) &&
          [(j.a.panel, true), (j.b.panel, false)].any(x => {
            x.0 == i && lap_band(rip, x.1, t) is Some(band) && band.holds(a, b)
          })
        })
        if lapped {
          continue
        }
        if best is Some((x, _)) && dist <= reach && (dist - x).abs() <= 1.0e-9 {
          tied = true
        } else if dist <= reach &&
          (best is None || (best is Some((x, _)) && dist < x)) {
          tied = false
          best = Some((dist, { panel: i, a, b, far_face: q.z > t / 2.0, }))
        }
      }
    }
  }
  if bent <= reach && (best is None || (best is Some((x, _)) && bent < x)) {
    raise Refused(
      "that edge is the bend line of a flange; pick a free edge of the sheet",
    )
  }
  // which of the two the original takes hangs on where its outline starts
  if tied {
    raise NotCovered("an edge picked where two of the sheet's edges meet")
  }
  match best {
    Some((_, e)) => Some(e)
    None => None
  }
}

///|
/// The loop of `region` with the line `a`-`b` in it, else its outline.
fn edge_loop(
  region : @values.Region2,
  a : @values.Vec2,
  b : @values.Vec2,
) -> (Array[@values.Seg2], Int32?, Bool) {
  let find = (segs : Array[@values.Seg2]) => {
    segs.search_by(s => {
      s is Line(a=x, b=y) && x.dist2(a) <= 1.0e-9 && y.dist2(b) <= 1.0e-9
    })
  }
  for h in region.holes {
    if find(h.segs) is Some(k) {
      return (h.segs, Some(k), true)
    }
  }
  (region.outer.segs, find(region.outer.segs), false)
}

///|
/// How the outline beside each end of an edge runs, along the edge for each mm out from it.
fn Sheet::edge_slants(
  self : Sheet,
  e : FreeEdge,
  d : @values.Vec2,
) -> (Double, Double) raise SheetError {
  let out = -d.left()
  let (segs, k, _) = edge_loop(at(self.panels, e.panel).region, e.a, e.b)
  let slant = (s : @values.Seg2) => {
    guard s is Line(a=x, b=y) && (y - x).unit2() is Some(w) else { return 0.0 }
    let across = w.dot2(out)
    if across.abs() < 0.1 {
      0.0
    } else {
      w.dot2(d) / across
    }
  }
  let n = segs.length()
  match k {
    Some(k) => (slant(segs[(k + n - 1) % n]), slant(segs[(k + 1) % n]))
    None => {
      let through = (p : @values.Vec2) => {
        for s in segs {
          if s is Line(a~, b~) && from_stretch(p, a, b) <= 1.0e-9 {
            let k = slant(s)
            if k != 0.0 {
              return k
            }
          }
        }
        0.0
      }
      (through(e.a), through(e.b))
    }
  }
}

///|
/// At each end of an edge where the outline beside it is round, how far along the edge from that
/// end the outline, followed from the end, first crosses the line `start` inside the edge, where
/// the edge's bend starts. None beside a straight edge, or where it never crosses.
fn Sheet::round_ends(
  self : Sheet,
  e : FreeEdge,
  d : @values.Vec2,
  start : Double,
) -> (Double?, Double?) raise SheetError {
  let (segs, k, _) = edge_loop(at(self.panels, e.panel).region, e.a, e.b)
  guard k is Some(k) && start > 1.0e-9 else { return (None, None) }
  let n = segs.length()
  let inward = d.left()
  let depth = (p : @values.Vec2) => (p - e.a).dot2(inward)
  // where a segment meets the line: its parameters there, and the points
  let meets = (s : @values.Seg2) => {
    let out : Array[(Double, @values.Vec2)] = []
    match s {
      Line(a~, b~) => {
        let (da, db) = (depth(a), depth(b))
        if (db - da).abs() > 1.0e-12 {
          let t = (start - da) / (db - da)
          if t >= 0.0 && t <= 1.0 {
            out.push((t, a.lerp2(b, t)))
          }
        }
      }
      Arc(center~, radius~, start=from, sweep~) => {
        let c = (start - depth(center)) / radius
        if c >= -1.0 && c <= 1.0 {
          let phi = @det.atan2(inward.y, inward.x)
          let half = @det.acos(c)
          for th in [phi + half, phi - half] {
            let v = v2(@det.cos(th), @det.sin(th))
            let turn = @det.atan2(v.y, v.x) - from
            let turn = if sweep < 0.0 { -turn } else { turn }
            let turn = turn - TAU * (turn / TAU).floor()
            if sweep.abs() >= TAU || turn <= sweep.abs() {
              out.push(
                (fmin(turn / sweep.abs(), 1.0), center + v.scale(radius)),
              )
            }
          }
        }
      }
      _ => ()
    }
    out
  }
  // from the end round the outline, back or on: the first crossing as walked
  let walk = (end : @values.Vec2, back : Bool) => {
    for m in 1..<n {
      let s = segs[if back { (k + n - m) % n } else { (k + m) % n }]
      if m == 1 && s is Line(..) {
        return None
      }
      guard s is (Line(..) | Arc(..)) else { return None }
      let mut hit : (Double, @values.Vec2)? = None
      for x in meets(s) {
        if hit is None ||
          (hit is Some(h) && (if back { x.0 > h.0 } else { x.0 < h.0 })) {
          hit = Some(x)
        }
      }
      if hit is Some((_, p)) {
        return Some((p - end).dot2(d))
      }
    }
    None
  }
  (walk(e.a, true), walk(e.b, false))
}

///|
/// Moves the stretch `a`-`b` of a panel's edge out to `p`-`q` (`by` > 0) or in.
fn Sheet::move_stretch(
  self : Sheet,
  i : Int32,
  strip : (@values.Vec2, @values.Vec2),
  to : (@values.Vec2, @values.Vec2),
  by : Double,
) -> Unit raise SheetError {
  if by.abs() <= 1.0e-9 {
    return
  }
  let r = polygon([strip.0, strip.1, to.1, to.0])
  let out = combine([at(self.panels, i).region], [r], by > 0.0)
  guard out.length() == 1 && out.get(0) is Some(region) else {
    raise Refused("the flange's bend would cut its panel apart")
  }
  self.set_region(i, region)
}

///|
/// A panel's outline with its side at a bend's end moved: see `to_line`.
priv struct MovedSide {
  region : @values.Region2
  rise : Double
  base : @values.Vec2
  base_ext : Double
  /// The next edge, where the side now ends on that edge's far end and it is gone.
  gone : (@values.Vec2, @values.Vec2)?
}

///|
/// The side of a panel at the end `end` of the anchor `an` (its material on the left where
/// `side` is 1) moved onto the line from `at` along the anchor in the direction `m`. None where
/// it is no straight edge from the bend, or the outline would cross itself.
fn to_line(
  region : @values.Region2,
  an : Anchor,
  side : Double,
  end : Double,
  at_ : Double,
  m : @values.Vec2,
  band : Double,
) -> MovedSide? raise SheetError {
  let o = an.origin
  let d = an.dir
  let n = d.left().scale(side)
  let offset = (p : @values.Vec2) => (p - o).dot2(n)
  let segs = region.outer.segs
  let count = segs.length()
  let tol = fmax(size_of(region), 1.0) * 1.0e-9
  let on_anchor = (s : @values.Seg2) => {
    s is Line(a~, b~) && offset(a).abs() <= tol && offset(b).abs() <= tol
  }
  let in_band = (s : @values.Seg2) => {
    band > 0.0 &&
    s is Line(a~, b~) &&
    (offset(a) - offset(b)).abs() <= tol &&
    offset(a) <= tol &&
    offset(a) >= -(band + tol)
  }
  let corner = o + d.scale(end)
  let pick = (is_anchor : (@values.Seg2) -> Bool) => {
    let mut k : Int32? = None
    for i in 0..<count {
      if segs[i].end().dist2(corner) <= tol &&
        is_anchor(segs[i]) != is_anchor(segs[(i + 1) % count]) {
        k = Some(i)
        break
      }
    }
    if k is None {
      let mut best = @double.infinity
      for i in 0..<count {
        if !is_anchor(segs[i]) {
          continue
        }
        for
          x in [((i + count - 1) % count, segs[i].start()), (i, segs[i].end())] {
          let far = x.1.dist2(corner)
          if far < best {
            best = far
            k = Some(x.0)
          }
        }
      }
    }
    guard k is Some(k) else { return None }
    let after = (k + 1) % count
    match (is_anchor(segs[k]), is_anchor(segs[after])) {
      (true, false) => Some((k, after, (after + 1) % count, true))
      (false, true) => Some((after, k, (k + count - 1) % count, false))
      _ => None
    }
  }
  guard count >= 3 else { return None }
  let ((anchor_at, side_at, past_at, side_first), exact) = match
    pick(on_anchor) {
    Some(x) => (x, true)
    None =>
      if band > 0.0 && pick(in_band) is Some(x) {
        (x, false)
      } else {
        return None
      }
  }
  guard segs[anchor_at] is Line(a=anchor_a, ..) && segs[side_at] is Line(..) else {
    return None
  }
  let past = segs[past_at]
  let from = o + d.scale(at_)
  guard m.unit2() is Some(m) else {
    raise Broken("the corner's line has no way")
  }
  let my = offset(from + m)
  guard my > (if exact { 0.0 } else { 1.0e-12 }) else { return None }
  let (base, base_ext) = if exact {
    (from, 0.0)
  } else {
    let ext = -offset(anchor_a) / my
    (from - m.scale(ext), ext)
  }
  guard past is Line(a=pa, b=pb) else {
    raise NotCovered("a mitre up to a rounded edge of a flange")
  }
  let w = pb - pa
  let cross = m.cross2(w)
  guard cross.abs() > 1.0e-12 else { return None }
  let top = from + m.scale((pa - from).cross2(w) / cross)
  let far = if side_first { pb } else { pa }
  let (base, top, rise, gone) = if count >= 4 && top.dist2(far) <= tol {
    let rise = offset(far) / my
    (far - m.scale(rise + base_ext), far, rise, Some((pa, pb)))
  } else {
    (base, top, (top - from).dot2(m), None)
  }
  guard rise > tol else { return None }
  let out = segs.copy()
  if segs[anchor_at] is Line(a~, b~) {
    out[anchor_at] = if side_first {
      Line(a~, b=base)
    } else {
      Line(a=base, b~)
    }
  }
  out[side_at] = if side_first {
    Line(a=base, b=top)
  } else {
    Line(a=top, b=base)
  }
  if gone is None {
    out[past_at] = if side_first {
      Line(a=top, b=pb)
    } else {
      Line(a=pa, b=top)
    }
  }
  let kept = (i : Int32) => {
    guard (out[i], segs[i]) is (Line(a~, b~), Line(a=p, b=q)) else {
      return true
    }
    (b - a).dot2(q - p) > tol * tol
  }
  if !kept(anchor_at) || (gone is None && !kept(past_at)) {
    return None
  }
  if gone is Some(_) {
    ignore(out.remove(past_at))
  }
  if crossed(out) {
    return None
  }
  Some({
    region: { outer: { segs: out, }, holes: region.holes, },
    rise,
    base,
    base_ext,
    gone,
  })
}

///|
/// Whether two edges of a loop that don't follow each other cross.
fn crossed(segs : Array[@values.Seg2]) -> Bool {
  let n = segs.length()
  let points = (s : @values.Seg2) => {
    match s {
      Line(a~, b~) => [a, b]
      _ => Array::makei(33, i => s.point_at(i.to_double() / 32.0))
    }
  }
  let runs = segs.map(points)
  let side = (o : @values.Vec2, x : @values.Vec2, y : @values.Vec2) => {
    (x - o).cross2(y - o)
  }
  for i in 0..<n {
    for j in (i + 2)..<n {
      if i == 0 && j == n - 1 {
        continue
      }
      let (p, q) = (runs[i], runs[j])
      for k in 1..<p.length() {
        for l in 1..<q.length() {
          let (a0, a1, b0, b1) = (p[k - 1], p[k], q[l - 1], q[l])
          if side(a0, a1, b0) * side(a0, a1, b1) < 0.0 &&
            side(b0, b1, a0) * side(b0, b1, a1) < 0.0 {
            return true
          }
        }
      }
    }
  }
  false
}

///|
/// A taller flange's side set back past the end of its mitre, so that the gap runs on up:
/// `set_back_past_to_line` of flat/corner_tail.rs. None where it can't be.
fn set_back_past(
  moved : MovedSide,
  m : @values.Vec2,
  h : Double,
  into : @values.Vec2,
  by : Double,
) -> @values.Region2? {
  let segs = moved.region.outer.segs
  let n = segs.length()
  let from = moved.base
  let rise = moved.rise + moved.base_ext
  let top = from + m.scale(rise)
  let tol = fmax(rise, 1.0) * 1.0e-9
  let same = (p : @values.Vec2, q : @values.Vec2) => p.dist2(q) <= tol
  guard segs.search_by(g => {
      g is Line(a~, b~) &&
      ((same(a, from) && same(b, top)) || (same(a, top) && same(b, from)))
    })
    is Some(k) else {
    return None
  }
  let up = same(segs[k].start(), from)
  let past_at = if up { (k + 1) % n } else { (k + n - 1) % n }
  let (pa, pb) = match moved.gone {
    Some(x) => x
    None =>
      match segs[past_at] {
        Line(a~, b~) => (a, b)
        _ => return None
      }
  }
  let p = from + m.scale(h)
  let q = p + into.scale(by)
  let w = pb - pa
  let cross = m.cross2(w)
  guard cross.abs() > 1.0e-12 else { return None }
  let ahead = (pa - q).cross2(w) / cross
  let pts = if ahead > 0.0 {
    [from, p, q, q + m.scale(ahead)]
  } else {
    let across = into.cross2(w)
    guard across.abs() > 1.0e-12 else { return None }
    [from, p, p + into.scale((pa - p).cross2(w) / across)]
  }
  guard pts.last() is Some(end) else { return None }
  if moved.gone is None {
    let kept = if up { pb - end } else { end - pa }
    guard kept.dot2(w) > 0.0 else { return None }
  } else if end.dist2(top) > tol {
    pts.push(top)
  } else {
    pts[pts.length() - 1] = top
  }
  let pts = if up { pts } else { pts.rev() }
  let line : Array[@values.Seg2] = []
  for i in 1..<pts.length() {
    line.push(Line(a=pts[i - 1], b=pts[i]))
  }
  let out = segs.copy()
  if moved.gone is None {
    out[past_at] = if up { Line(a=end, b=pb) } else { Line(a=pa, b=end) }
  }
  let all = out[:k].to_owned() + line + out[k + 1:].to_owned()
  if crossed(all) {
    return None
  }
  Some({ outer: { segs: all, }, holes: moved.region.holes, })
}
