// The sheet laid flat, ported from crates/feature-sheet-metal/src/flat/layout.rs (`develop`,
// `add_zone`, `cut_by_rips`, `join`, `corner_cut`) and `pieces` and `sort_zones` of
// crates/doc/src/sheet_surface.rs. Ends that follow the panels' sides are in ends.mbt.

///|
const EDGE_TOL : Double = 1.0e-6

///|
/// How far past a side a bend's band runs.
const REACH_TOL : Double = 1.0e-3

///|
/// A joint in the flat: along it, and from its first panel toward its second.
priv struct JointFrame {
  origin : @values.Vec2
  along : @values.Vec2
  toward_b : @values.Vec2
}

///|
fn JointFrame::of(a : Anchor, place : @geom.Rigid2) -> JointFrame {
  let along = place.vector(a.dir)
  { origin: place.point(a.origin), along, toward_b: -along.left(), }
}

///|
fn JointFrame::at(self : JointFrame, u : Double, v : Double) -> @values.Vec2 {
  self.origin + self.along.scale(u) + self.toward_b.scale(v)
}

///|
fn JointFrame::coords(self : JointFrame, p : @values.Vec2) -> (Double, Double) {
  let q = p - self.origin
  (q.dot2(self.along), q.dot2(self.toward_b))
}

///|
/// A bend in the flat.
priv struct Zone {
  joint : Int32
  frame : JointFrame
  region : @values.Region2
  /// Its ends on the first panel's tangent line, and on the second's.
  near : (@values.Vec2, @values.Vec2)
  far : (@values.Vec2, @values.Vec2)
  panels : (Int32, Int32)
  /// What its panels' outlines leave out under it.
  cuts : Array[@values.Region2]
}

///|
priv struct Flat {
  places : Array[@geom.Rigid2]
  panels : Array[@values.Region2]
  zones : Array[Zone]
  trims : Array[(Int32, @values.Region2)]
  cuts : Array[@values.Region2]
  /// The edges rips made of panels' outlines: the panel, the edge and the rip's joint.
  ripped : Array[(Int32, @values.Seg2, Int32)]
  /// The corners' reliefs, by their two bends.
  reliefs : Array[(@values.Region2, (Int32, Int32))]
  /// The bend ends a panel overhangs with nothing of it past the bend's band to hold the overhang,
  /// so that it is trimmed: the joint, the side (0 its first panel, 1 its second) and the end.
  overhangs : Array[(Int32, Int32, Int32)]
  /// The bend ends that a panel runs on past with no relief between, the relief having no width:
  /// the joint, the panel, and where along the joint.
  unrelieved : Array[(Int32, Int32, Double)]
}

///|
/// What a piece of the flat is: a panel's, a bend's, or a tab a cut left on one side of a bend,
/// which lies flat with a panel.
#derive(Eq)
priv enum Piece {
  OfPanel(Int32)
  OfZone(Int32)
  TabOf(zone~ : Int32, panel~ : Int32)
}

///|
fn Sheet::flat(self : Sheet) -> Flat raise SheetError {
  let places = self.flat_places()
  let t = self.rule.thickness
  let panels : Array[@values.Region2] = []
  for i, p in self.panels {
    panels.push(carried(at(places, i), p.region))
  }
  let sides : Array[Array[RipSide]] = self.panels.map(_ => [])
  let bows : Array[Array[(Int32, BowedSide)]] = self.panels.map(_ => [])
  for n, j in self.joints {
    guard j.kind is Ripped(rip) else { continue }
    let (ca, cb) = rip.lap.cuts(rip.turn, t)
    let (ca, cb) = (
      ca * at(self.panels, j.a.panel).stretch(),
      cb * at(self.panels, j.b.panel).stretch(),
    )
    let (pa, pb) = (at(places, j.a.panel), at(places, j.b.panel))
    if rip.bowed is Some(bowed) {
      for x in [(j.a.panel, bowed.a, pa), (j.b.panel, bowed.b, pb)] {
        if !x.1.cut.is_empty() {
          at(bows, x.0).push((n, x.1.at(x.2)))
        }
      }
      continue
    }
    // each runs with its panel's material on the left
    let (a0, a1) = (pa.point(rip.a.0), pa.point(rip.a.1))
    let (b0, b1) = (pb.point(rip.b.1), pb.point(rip.b.0))
    if ca != 0.0 {
      at(sides, j.a.panel).push(
        RipSide::of(n, a0, a1, ca, at(self.panels, j.a.panel), pa),
      )
    }
    if cb != 0.0 {
      at(sides, j.b.panel).push(
        RipSide::of(n, b0, b1, cb, at(self.panels, j.b.panel), pb),
      )
    }
  }
  let ripped : Array[(Int32, @values.Seg2, Int32)] = []
  for i, s in sides {
    if !s.is_empty() || !at(bows, i).is_empty() {
      let made : Array[(@values.Seg2, Int32)] = []
      put(panels, i, cut_by_rips(at(panels, i), s, at(bows, i), made))
      ripped.append(made.map(m => (i, m.0, m.1)))
    }
  }
  let out : Flat = {
    places,
    panels,
    zones: [],
    trims: [],
    cuts: [],
    ripped,
    reliefs: [],
    overhangs: [],
    unrelieved: [],
  }
  for j, joint in self.joints {
    if joint.kind is Bent(bend) {
      self.add_zone(out, j, joint, bend)
    }
  }
  for c in self.corners {
    if self.corner_cut(out, c) is Some(r) {
      out.cuts.push(r)
      out.reliefs.push((r, c.joints))
    }
  }
  for c in self.cuts {
    out.cuts.push(carried(at(places, c.panel), c.region))
  }
  out
}

///|
/// A bend relief whose end inside the panel is a half round as wide as the slot, reaching `l.0`.
fn obround(
  frame : JointFrame,
  s : (Double, Double),
  l : (Double, Double),
  sign : Double,
) -> @values.Region2 {
  let r = (s.1 - s.0).abs() / 2.0
  let mid = l.0 + sign * r
  let (a1, b1) = (frame.at(s.0, l.1), frame.at(s.1, l.1))
  if !(r > 0.0 && (l.1 - mid) * sign > EDGE_TOL) {
    return polygon([frame.at(s.0, l.0), frame.at(s.1, l.0), b1, a1])
  }
  let along = (s.0 + s.1) / 2.0
  let center = frame.at(along, mid)
  let (a, b) = (frame.at(s.0, mid), frame.at(s.1, mid))
  let deep = frame.at(along, l.0) - center
  let start = @det.atan2(b.y - center.y, b.x - center.x)
  // the half turn from `b` to `a` through the slot's deepest point
  let sweep = if (b - center).cross2(deep) > 0.0 { PI } else { -PI }
  let outer : @values.Loop2 = {
    segs: [
      Arc(center~, radius=r, start~, sweep~),
      Line(a~, b=a1),
      Line(a=a1, b=b1),
      Line(a=b1, b~),
    ],
  }
  { outer: outer.ccw(), holes: [], }
}

///|
/// Where along a cubic, a conic or a curve of a higher degree its way runs square to `way`.
fn square_to(s : @values.Seg2, way : @values.Vec2) -> Array[Double] {
  let steps = (ps : Array[@values.Vec2]) => {
    Array::makei(ps.length() - 1, i => (ps[i + 1] - ps[i]).dot2(way))
  }
  // its rate along `way`, or what has that one's sign, on the Bernstein basis
  let rate = match s {
    Cubic(p0~, p1~, p2~, p3~) => steps([p0, p1, p2, p3])
    Bezier(ps) if ps.length() > 1 => steps(ps)
    Conic(a~, apex~, b~, w~) => {
      let (q1, q2) = ((apex - a).dot2(way), (b - a).dot2(way))
      [w * q1, 0.5 * q2, w * (q2 - q1)]
    }
    _ => return []
  }
  let out = []
  let todo = [(rate, 0.0, 1.0)]
  while todo.pop() is Some((q, t0, t1)) {
    if q.all(x => x > 0.0) || q.all(x => x < 0.0) || q.all(x => x == 0.0) {
      continue
    }
    let tm = (t0 + t1) / 2.0
    if t1 - t0 <= 1.0e-10 {
      out.push(tm)
      continue
    }
    let (near, far) = split_in_two(q)
    todo.push((far, tm, t1))
    todo.push((near, t0, tm))
  }
  out
}

///|
/// Where along a bend a panel's outline lies between two lines along it: the least and the
/// greatest.
fn band_extent(
  region : @values.Region2,
  frame : JointFrame,
  line : Double,
  depth : Double,
) -> (Double, Double)? raise SheetError {
  let lo = fmin(line, line + depth) - EDGE_TOL
  let hi = fmax(line, line + depth) + EDGE_TOL
  let mut extent : (Double, Double)? = None
  let take = (u : Double) => {
    extent = match extent {
      None => Some((u, u))
      Some((a, b)) => Some((fmin(a, u), fmax(b, u)))
    }
  }
  for s in region.outer.segs {
    // its points furthest along the bend and against it; a free curve's control points lie off it
    let points = if s is (Line(..) | Arc(..)) {
      extremes(s, [frame.along])
    } else {
      [s.start(), ..square_to(s, frame.along).map(t => s.point_at(t)), s.end()]
    }
    for p in points {
      let (u, v) = frame.coords(p)
      if v >= lo && v <= hi {
        take(u)
      }
    }
    match s {
      Line(a~, b~) => {
        let (ua, va) = frame.coords(a)
        let (ub, vb) = frame.coords(b)
        let on = (v : Double) => {
          if (vb - va).abs() > 1.0e-15 {
            ua + (ub - ua) * (v - va) / (vb - va)
          } else {
            ua
          }
        }
        let t0 = fmax(fmin(va, vb), lo)
        let t1 = fmin(fmax(va, vb), hi)
        if t0 <= t1 {
          take(on(t0))
          take(on(t1))
        }
      }
      Arc(center~, radius~, start~, sweep~) => {
        let (uc, vc) = frame.coords(center)
        for level in [lo, hi] {
          let off = level - vc
          if off.abs() > radius {
            continue
          }
          let half = (radius * radius - off * off).sqrt()
          for k in [-1.0, 1.0] {
            let v = frame.toward_b.scale(off) + frame.along.scale(half * k)
            if in_sweep(v, start, sweep, 0.0) {
              take(uc + half * k)
            }
          }
        }
      }
      _ =>
        for level in [lo, hi] {
          for p in curve_on_line(s, frame.at(0.0, level), frame.along) {
            take(frame.coords(p).0)
          }
        }
    }
  }
  extent
}

///|
/// A bend's zone, and what each panel loses to it: `add_zone` of flat/layout.rs.
fn Sheet::add_zone(
  self : Sheet,
  out : Flat,
  j : Int32,
  joint : Joint,
  bend : Bend,
) -> Unit raise SheetError {
  let rule = self.rule
  let t = rule.thickness
  let (pa, pb) = (joint.a.panel, joint.b.panel)
  let frame = JointFrame::of(joint.a, at(out.places, pa))
  let width = bend.allowance(rule)
  let setback = bend.setback(rule)
  let near_line = -setback
  let far_line = width - setback
  guard width > 0.0 && width.is_finite() else {
    raise NotCovered("a bend of no width")
  }
  let (near, far) = (bend.near, bend.far)
  guard near.1 > near.0 || far.1 > far.0 else {
    raise Broken("a bend of no length")
  }
  let regions = [at(self.panels, pa), at(self.panels, pb)].mapi((k, p) => {
    carried(at(out.places, if k == 0 { pa } else { pb }), p.region)
  })
  let n0 = frame.at(near.0, near_line)
  let n1 = frame.at(near.1, near_line)
  let f0 = frame.at(far.0, far_line)
  let f1 = frame.at(far.1, far_line)
  // each end straight across, or along the panels' sides
  let map = BendMap::of(bend, rule)
  let end = (r : Relief, u : (Double, Double)) => {
    match (r, map) {
      (Outlined, Some(m)) =>
        m.outline_end((at(regions, 0), at(regions, 1)), frame, u)
      (Torn(normal, offset), _) => frame.torn(bend, rule, normal, offset, u)
      _ => [Line(a=frame.at(u.0, near_line), b=frame.at(u.1, far_line))]
    }
  }
  let segs : Array[@values.Seg2] = [Line(a=n0, b=n1)]
  segs.append(end(bend.relief.1, (near.1, far.1)))
  segs.push(Line(a=f1, b=f0))
  segs.append(
    end(bend.relief.0, (near.0, far.0)).rev().map(s => s.turned_back()),
  )
  let cuts = []
  if map is Some(m) {
    let mut span = (@double.infinity, @double.neg_infinity)
    for s in segs {
      for q in extremes(s, [frame.along]) {
        let u = frame.coords(q).0
        span = (fmin(span.0, u), fmax(span.1, u))
      }
    }
    cuts.append(under(m, at(regions, 0), frame, false, span))
    cuts.append(under(m, at(regions, 1), frame, true, span))
  }
  let outer : @values.Loop2 = { segs, }
  out.zones.push({
    joint: j,
    frame,
    region: { outer: outer.ccw(), holes: [], },
    near: (n0, n1),
    far: (f0, f1),
    panels: (pa, pb),
    cuts,
  })
  // where an end lies across the joint, on the line between its places on both tangent lines
  let end_at = (e : Int32, across : Double) => {
    let (n, f) = if e == 0 { (near.0, far.0) } else { (near.1, far.1) }
    if far_line - near_line > 1.0e-12 {
      n + (f - n) * (across - near_line) / (far_line - near_line)
    } else {
      n
    }
  }
  let depth = setback + fmax(t, REACH_TOL)
  for side in 0..<2 {
    let (panel, line, depth, (u0, u1)) = if side == 0 {
      (pa, near_line, depth, near)
    } else {
      (pb, far_line, -depth, far)
    }
    let sign = if depth > 0.0 { 1.0 } else { -1.0 }
    let region = at(out.panels, panel)
    let reach = size_of(at(self.panels, panel).region)
    guard band_extent(region, frame, line, depth) is Some((lo, hi)) else {
      continue
    }
    let far_outside = band_extent(
      region,
      frame,
      line + depth + sign * 2.0 * EDGE_TOL,
      0.0,
    )
    let supported = (r : Relief, u : Double, out_dir : Double) => {
      let (w, d) = match r {
        Slot(width~, depth~, ..) if width > 0.0 => (width, fmax(depth, 0.0))
        _ => (0.0, 0.0)
      }
      let kept = band_extent(
        region,
        frame,
        line - sign * (d + 2.0 * EDGE_TOL),
        0.0,
      )
      let outside = match (kept, far_outside) {
        (Some((a0, a1)), Some((b0, b1))) => Some((fmin(a0, b0), fmax(a1, b1)))
        (Some(x), None) | (None, Some(x)) => Some(x)
        (None, None) => None
      }
      if bend.keeps.contains((side, if out_dir < 0.0 { 0 } else { 1 })) {
        return true
      }
      match outside {
        Some((klo, khi)) =>
          if out_dir < 0.0 {
            klo < u - w - EDGE_TOL
          } else {
            khi > u + w + EDGE_TOL
          }
        None => false
      }
    }
    let narrow = (r : Relief, run_on : Double) => {
      match r {
        Slot(width~, ..) => width > 0.0 && run_on < width + EDGE_TOL
        _ => false
      }
    }
    let relieved = (r : Relief) => r is (Notched | Outlined | Torn(_, _))
    let trimmed = (r : Relief, run_on : Double, u : Double, out_dir : Double) => {
      run_on > EDGE_TOL &&
      !relieved(r) &&
      !narrow(r, run_on) &&
      !supported(r, u, out_dir)
    }
    if trimmed(bend.relief.0, u0 - lo, u0, -1.0) {
      out.overhangs.push((j, side, 0))
    }
    if trimmed(bend.relief.1, hi - u1, u1, 1.0) {
      out.overhangs.push((j, side, 1))
    }
    // a side the end follows bounds the band just past it
    let bound = (r : Relief, u : Double, way : Double) => {
      if r is Outlined &&
        side_reach(at(regions, side), frame, line, depth, u, way)
        is Some((x, y)) {
        Some((x + way * REACH_TOL, y + way * REACH_TOL))
      } else {
        None
      }
    }
    let sides = (bound(bend.relief.0, u0, -1.0), bound(bend.relief.1, u1, 1.0))
    let s0 = match sides.0 {
      Some((x, y)) => fmin(x, y)
      None => {
        let r = bend.relief.0
        if lo >= u0 - EDGE_TOL ||
          relieved(r) ||
          narrow(r, u0 - lo) ||
          !supported(r, u0, -1.0) {
          u0 - reach
        } else {
          u0
        }
      }
    }
    let s1 = match sides.1 {
      Some((x, y)) => fmax(x, y)
      None => {
        let r = bend.relief.1
        if hi <= u1 + EDGE_TOL ||
          relieved(r) ||
          narrow(r, hi - u1) ||
          !supported(r, u1, 1.0) {
          u1 + reach
        } else {
          u1
        }
      }
    }
    if s1 > s0 {
      let corner = (e : Int32, far : Bool) => {
        let across = if far { line + depth } else { line }
        let u = match (e, sides.0, sides.1) {
          (0, Some((x, y)), _) | (1, _, Some((x, y))) => if far { y } else { x }
          (0, _, _) => end_at(0, across) + (s0 - u0)
          _ => end_at(1, across) + (s1 - u1)
        }
        frame.at(u, across)
      }
      out.trims.push(
        (
          panel,
          polygon([
            corner(0, false),
            corner(1, false),
            corner(1, true),
            corner(0, true),
          ]),
        ),
      )
    }
    // a slot where the panel runs on past an end
    guard band_extent(
        region,
        frame,
        line + sign * 2.0 * EDGE_TOL,
        depth - sign * 2.0 * EDGE_TOL,
      )
      is Some((lo, hi)) else {
      continue
    }
    let (other, beyond) = if depth > 0.0 {
      (joint.b, far_line)
    } else {
      (joint.a, near_line)
    }
    let across = panel_across(at(self.panels, other.panel).region, other)
    for e in 0..<2 {
      let (relief, u, out_dir) = if e == 0 {
        (bend.relief.0, u0, -1.0)
      } else {
        (bend.relief.1, u1, 1.0)
      }
      guard relief is Slot(width=w, depth=d, round~) else { continue }
      let runs_on = supported(relief, u, out_dir) &&
        (if out_dir < 0.0 {
          lo < u - w - EDGE_TOL
        } else {
          hi > u + w + EDGE_TOL
        })
      if !runs_on {
        continue
      }
      guard w > 0.0 else {
        out.unrelieved.push((j, panel, u))
        continue
      }
      let (s0, s1) = if out_dir < 0.0 { (u - w, u) } else { (u, u + w) }
      let past = beyond + sign * (across - setback + w)
      let l0 = line - sign * fmax(d, 0.0)
      let l1 = if depth > 0.0 {
        fmax(line + depth, past)
      } else {
        fmin(line + depth, past)
      }
      let slot = if round {
        obround(frame, (s0, s1), (l0, l1), sign)
      } else {
        polygon([
          frame.at(s0, l0),
          frame.at(s1, l0),
          frame.at(s1, l1),
          frame.at(s0, l1),
        ])
      }
      out.trims.push((panel, slot))
    }
  }
}

///|
/// How far a panel reaches from an anchor, square to it.
fn panel_across(region : @values.Region2, a : Anchor) -> Double {
  let mut far = 0.0
  for s in region.outer.segs {
    for p in extremes(s, [a.dir.left()]) {
      far = fmax(far, (p - a.origin).cross2(a.dir).abs())
    }
  }
  far
}

///|
/// What a panel's outline leaves out under a bend, laid out as the bend lays the panel's surface
/// out: holes and notches that reach past the panel's tangent line toward the sharp. `under` of
/// flat/layout.rs.
fn under(
  map : BendMap,
  region : @values.Region2,
  frame : JointFrame,
  on_b : Bool,
  span : (Double, Double),
) -> Array[@values.Region2] raise SheetError {
  let (tangent, way) = map.side(on_b)
  let into = (p : @values.Vec2) => (frame.coords(p).1 - tangent) * way
  let reaches = (l : Array[@values.Seg2]) => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    let mut deep = false
    for s in l {
      for p in extremes(s, [frame.along, frame.toward_b]) {
        let u = frame.coords(p).0
        lo = fmin(lo, u)
        hi = fmax(hi, u)
        deep = deep || into(p) > EDGE_TOL
      }
    }
    deep && hi > span.0 + EDGE_TOL && lo < span.1 - EDGE_TOL
  }
  let past = (l : Array[@values.Seg2]) => {
    l.any(s => {
      extremes(s, [frame.toward_b]).any(p => into(p) - map.setback > EDGE_TOL)
    })
  }
  let gaps = []
  for h in region.holes {
    if reaches(h.segs) && !past(h.segs) {
      gaps.push(h.segs)
    }
  }
  for n in notches(region.outer.ccw().segs, frame, p => into(p) - map.setback) {
    if reaches(n) {
      gaps.push(n)
    }
  }
  gaps.map(g => {
    let l : @values.Loop2 = { segs: map.laid_under(frame, on_b, g), }
    ({ outer: l.ccw(), holes: [], } : @values.Region2)
  })
}

///|
/// The notches an outline makes in from a bend's sharp (`off` its points' way past it).
fn notches(
  segs : Array[@values.Seg2],
  frame : JointFrame,
  off : (@values.Vec2) -> Double,
) -> Array[Array[@values.Seg2]] {
  let on_sharp = (s : @values.Seg2) => {
    extremes(s, [frame.toward_b]).all(p => off(p).abs() <= EDGE_TOL)
  }
  let out = []
  let n = segs.length()
  guard segs.search_by(on_sharp) is Some(first) else { return out }
  let mut run : Array[@values.Seg2] = []
  for k in 1..<(n + 1) {
    let s = segs[(first + k) % n]
    if !on_sharp(s) {
      run.push(s)
      continue
    }
    let stretch = run
    run = []
    guard (stretch.get(0), stretch.last()) is (Some(a), Some(b)) else {
      continue
    }
    if stretch.any(s => {
        extremes(s, [frame.toward_b]).any(p => off(p) > EDGE_TOL)
      }) {
      continue
    }
    stretch.push(Line(a=b.end(), b=a.start()))
    if ({ segs: stretch, } : @values.Loop2).signed_area() < 0.0 {
      out.push(stretch)
    }
  }
  out
}

///|
/// The middle line of a bend's zone.
fn Zone::middle(self : Zone) -> (@values.Vec2, @values.Vec2) raise SheetError {
  let a = self.near.0.lerp2(self.far.0, 0.5)
  let b = self.near.1.lerp2(self.far.1, 0.5)
  (a, way2(a, b))
}

///|
fn Flat::zone_of(self : Flat, j : Int32) -> Zone? {
  for z in self.zones {
    if z.joint == j {
      return Some(z)
    }
  }
  None
}

///|
/// The relief a corner cuts from the flat, centred where its two bends' middle lines cross.
fn Sheet::corner_cut(
  self : Sheet,
  flat : Flat,
  corner : Corner,
) -> @values.Region2? raise SheetError {
  ignore(self)
  guard corner.relief is (Round | Rectangular) else { return None }
  guard (flat.zone_of(corner.joints.0), flat.zone_of(corner.joints.1))
    is (Some(za), Some(zb)) else {
    return None
  }
  let (p, u) = za.middle()
  let (q, w) = zb.middle()
  let cross = u.cross2(w)
  let r = corner.size / 2.0
  guard cross.abs() > 1.0e-9 && r > 0.0 else { return None }
  let c = p + u.scale((q - p).cross2(w) / cross)
  if corner.relief is Rectangular {
    let k = r / cross.abs()
    return Some(
      polygon([
        c + (u + w).scale(k),
        c + (w - u).scale(k),
        c - (u + w).scale(k),
        c + (u - w).scale(k),
      ]),
    )
  }
  let (s1, s2) = match gap_span(za, zb, c, r) {
    Some((lo, hi)) => {
      let by = (hi - lo) / 4.0
      (lo + by, hi - by)
    }
    None => (0.0, PI)
  }
  let segs : Array[@values.Seg2] = [
    Arc(center=c, radius=r, start=s1, sweep=s2 - s1),
    Arc(center=c, radius=r, start=s2, sweep=TAU - (s2 - s1)),
  ]
  Some({ outer: { segs, }, holes: [], })
}

///|
/// The angles at which a corner's round relief lies past both bends.
fn gap_span(
  a : Zone,
  b : Zone,
  c : @values.Vec2,
  r : Double,
) -> (Double, Double)? {
  let shared = if a.panels.0 == b.panels.0 || a.panels.0 == b.panels.1 {
    a.panels.0
  } else if a.panels.1 == b.panels.0 || a.panels.1 == b.panels.1 {
    a.panels.1
  } else {
    return None
  }
  let past = (z : Zone) => {
    let near = z.near.0.lerp2(z.near.1, 0.5)
    let far = z.far.0.lerp2(z.far.1, 0.5)
    let way = if z.panels.0 == shared { far - near } else { near - far }
    match way.unit2() {
      Some(out) => {
        let d = (far - c).dot2(out)
        if d < r {
          Some((@det.atan2(out.y, out.x), @det.acos(fmax(d / r, -1.0))))
        } else {
          None
        }
      }
      None => None
    }
  }
  guard (past(a), past(b)) is (Some((ta, wa)), Some((tb, wb))) else {
    return None
  }
  let turn = tb - ta + PI
  let tb = ta + (turn - TAU * (turn / TAU).floor()) - PI
  let lo = fmax(ta - wa, tb - wb)
  let hi = fmin(ta + wa, tb + wb)
  if hi > lo {
    Some((lo, hi))
  } else {
    None
  }
}

///|
/// One side of a rip in the flat: the panel's edge with its material on the left, and the line
/// it is cut back to.
priv struct RipSide {
  joint : Int32
  start : @values.Vec2
  way : @values.Vec2
  length : Double
  /// The line's ends, beside the edge's.
  cut : (@values.Vec2, @values.Vec2)
}

///|
fn RipSide::of(
  joint : Int32,
  a : @values.Vec2,
  b : @values.Vec2,
  cut : Double,
  panel : Panel,
  place : @geom.Rigid2,
) -> RipSide raise SheetError {
  let way = way2(a, b)
  let ends = match panel.wound {
    Some({ form: Cone(c), .. }) =>
      { ..c, back: place.inverse(), }.cut_back((a, b), cut)
    _ => {
      let off = way.left().scale(cut)
      (a + off, b + off)
    }
  }
  { joint, start: a, way, length: a.dist2(b), cut: ends, }
}

///|
/// The stretches of a loop that lie along a rip's edge: from which edge and how far along the
/// rip, to which. A cut out to the rip's line leaves the edge in several.
fn RipSide::stretches(
  self : RipSide,
  segs : Array[@values.Seg2],
) -> Array[(Int32, Double, Int32, Double)] raise SheetError {
  let off = (p : @values.Vec2) => (p - self.start).cross2(self.way).abs()
  let along = (p : @values.Vec2) => (p - self.start).dot2(self.way)
  let runs : Array[(Int32, Double, Int32, Double)] = []
  for k0, s in segs {
    guard s is Line(a~, b~) else { continue }
    if off(a) > EDGE_TOL || off(b) > EDGE_TOL || (b - a).dot2(self.way) <= 0.0 {
      continue
    }
    let lo = fmax(along(a), 0.0)
    let hi = fmin(along(b), self.length)
    if hi - lo <= EDGE_TOL {
      continue
    }
    match runs.last() {
      Some((k, s0, last, s1)) if last == k0 - 1 && (s1 - lo).abs() <= EDGE_TOL => {
        ignore(runs.pop())
        runs.push((k, s0, k0, hi))
      }
      _ => runs.push((k0, lo, k0, hi))
    }
  }
  // the loop may start within a stretch
  if runs.length() > 1 &&
    (runs.get(0), runs.last())
    is (Some((0, s0, last, s1)), Some((k, lo, end, hi))) &&
    end == segs.length() - 1 &&
    (s0 - hi).abs() <= EDGE_TOL {
    ignore(runs.pop())
    put(runs, 0, (k, lo, last, s1))
  }
  runs
}

///|
/// A panel cut back by the rips along its edges, those of its holes too: `cut_by_rips` of
/// flat/layout.rs. `bows`: the rips along curves, with their joints. `made` gets the edges the rips made, each with its joint.
fn cut_by_rips(
  region : @values.Region2,
  sides : Array[RipSide],
  bows : Array[(Int32, BowedSide)],
  made : Array[(@values.Seg2, Int32)],
) -> @values.Region2 raise SheetError {
  let mut far = 1.0
  for s in region.outer.segs {
    far += s.length()
  }
  let loops = [region.outer.ccw().segs] +
    region.holes.map(h => h.ccw().segs.rev().map(s => s.turned_back()))
  let on : Array[Array[(Double, Double, Array[@values.Seg2], Int32)]] = loops.map(_ => {
      []
    },
  )
  for b in bows {
    let (joint, side) = b
    let lost = () => NotCovered("a rip that lies on no edge of its panel")
    let mut found = None
    for l, segs in loops {
      if found is None &&
        place_on(segs, side.ends.0, EDGE_TOL) is Some(s) &&
        place_on(segs, side.ends.1, EDGE_TOL) is Some(e) &&
        place_on(segs, side.middle, MIDDLE_TOL) is Some(m) {
        found = Some((l, s, e, m))
      }
    }
    guard found is Some((l, s, e, m)) else { raise lost() }
    let n = at(loops, l).length().to_double()
    let past = (x : Double) => {
      let x = x - n * (x / n).floor()
      if n - x < 1.0e-9 {
        0.0
      } else {
        x
      }
    }
    if past(e - s) > 0.0 && past(m - s) > past(e - s) {
      raise lost()
    }
    at(on, l).push((s, e, side.cut, joint))
  }
  for side in sides {
    let mut any = false
    let inner = (s : Double) => side.cut.0.lerp2(side.cut.1, s / side.length)
    for l, segs in loops {
      for run in side.stretches(segs) {
        any = true
        let (k, s0, m, s1) = run
        let place = (k : Int32, s : Double) => {
          let g = at(segs, k)
          let d = (g.start() - side.start).dot2(side.way)
          k.to_double() + (s - d) / g.length()
        }
        at(on, l).push(
          (
            place(k, s0),
            place(m, s1),
            [Line(a=inner(s0), b=inner(s1))],
            side.joint,
          ),
        )
      }
    }
    guard any else {
      raise NotCovered("a rip that lies on no edge of its panel")
    }
  }
  let mut out = region
  for l, rips in on {
    if rips.is_empty() {
      continue
    }
    let edges = cut_loop(at(loops, l), rips, far)
    made.append(edges.filter(e => e.1 >= 0))
    let new : @values.Loop2 = { segs: edges.map(e => e.0), }
    out = if l == 0 {
      { ..out, outer: new, }
    } else {
      let holes = out.holes.copy()
      put(holes, l - 1, new)
      { ..out, holes, }
    }
  }
  out
}

///|
/// A loop with stretches of it replaced by the edges it is cut back to, joined to what lies
/// between them. Each edge comes with the joint of the rip that made it, -1 where none did.
fn cut_loop(
  segs : Array[@values.Seg2],
  rips : Array[(Double, Double, Array[@values.Seg2], Int32)],
  far : Double,
) -> Array[(@values.Seg2, Int32)] raise SheetError {
  let n = segs.length()
  rips.sort_by((x, y) => x.0.compare(y.0))
  let stretches : Array[Array[(@values.Seg2, Int32)]] = []
  for i, r in rips {
    stretches.push(r.2.map(s => (s, r.3)))
    let next = at(rips, (i + 1) % rips.length()).0
    let rest = portion(segs, r.1, next, n)
    if !rest.is_empty() {
      stretches.push(rest.map(s => (s, -1)))
    }
  }
  let count = stretches.length()
  if count > 1 {
    for i in 0..<count {
      let next = (i + 1) % count
      join(at(stretches, i), at(stretches, next), far, count == 2)
    }
  }
  let hair = 1.0e-8
  let all = stretches
    .fold(init=[], (all : Array[(@values.Seg2, Int32)], s) => all + s)
    .filter(s => s.0.length() > hair)
  let m = all.length()
  for i in 0..<m {
    let end = at(all, i).0.end()
    let k = (i + 1) % m
    if at(all, k) is (Line(a~, b~), from) && a.dist2(end) <= hair {
      put(all, k, (Line(a=end, b~), from))
    }
  }
  all
}

///|
/// How near the middle of a curved rip's edge lies to the outline: `MIDDLE_TOL`.
const MIDDLE_TOL : Double = 1.0e-3

///|
/// Where `p` lies on a loop, within `tol`: an edge's number and how far along it.
fn place_on(
  segs : Array[@values.Seg2],
  p : @values.Vec2,
  tol : Double,
) -> Double? {
  let mut best : (Double, Double)? = None
  for k, s in segs {
    let t = s.closest_param(p)
    let d = s.point_at(t).dist2(p)
    if d <= tol && !(best is Some(b) && d >= b.1) {
      best = Some((k.to_double() + t, d))
    }
  }
  best.map(b => b.0)
}

///|
fn BowedSide::at(self : BowedSide, place : @geom.Rigid2) -> BowedSide {
  {
    ends: (place.point(self.ends.0), place.point(self.ends.1)),
    middle: place.point(self.middle),
    cut: self.cut.map(s => carried_seg(place, s)),
  }
}

///|
/// The loop from `from` round to `to`, each an edge's number and how far along it.
fn portion(
  segs : Array[@values.Seg2],
  from : Double,
  to : Double,
  n : Int32,
) -> Array[@values.Seg2] raise SheetError {
  let total = n.to_double()
  let turn = to - from
  let turn = turn - total * (turn / total).floor()
  let hair = 1.0e-9
  let turn = if turn <= hair || turn >= total - hair { 0.0 } else { turn }
  let out = []
  let mut x = from - total * (from / total).floor()
  let end = x + turn
  while x < end - hair {
    let k = (x + hair).floor()
    let t0 = fmax(x - k, 0.0)
    let t1 = fmin(end - k, 1.0)
    let s = at(segs, k.to_int() % n)
    if t1 - t0 > hair {
      out.push(if t0 <= hair && t1 >= 1.0 - hair { s } else { s.part(t0, t1) })
    }
    x = k + t1
  }
  out
}

///|
/// Makes the end of `a` and the start of `b` meet: cut where they cross, else run on until they
/// do: `join` of flat/layout.rs.
fn join(
  a : Array[(@values.Seg2, Int32)],
  b : Array[(@values.Seg2, Int32)],
  far : Double,
  twice : Bool,
) -> Unit raise SheetError {
  guard (a.last(), b.get(0), a.get(0), b.last())
    is (
      Some((last, from_a)),
      Some((first, from_b)),
      Some((head, _)),
      Some((tail, _)),
    ) else {
    return
  }
  let (pa, pb) = (last.end(), first.start())
  let gap = pa.dist2(pb)
  if gap <= EDGE_TOL {
    return
  }
  // An edge the join adds is the rip's that made the corner.
  let made = (x : Int32, y : Int32) => if x >= 0 { x } else { y }
  let (a_far, b_far) = (head.start(), tail.end())
  let sum = (x : @values.Vec2) => x.dist2(pa) + x.dist2(pb)
  let near = (x : @values.Vec2, limit : Double) => {
    x.dist2(pa) <= limit * gap &&
    x.dist2(pb) <= limit * gap &&
    x.dist2(a_far) > EDGE_TOL &&
    x.dist2(b_far) > EDGE_TOL
  }
  let mut best : (Int32, Int32, @values.Vec2)? = None
  for i, s in a {
    for k, t in b {
      for x in meetings(s.0, t.0) {
        if near(x, 50.0) &&
          (!twice || sum(x) <= x.dist2(a_far) + x.dist2(b_far)) &&
          (best is None || (best is Some((_, _, y)) && sum(x) < sum(y))) {
          best = Some((i, k, x))
        }
      }
    }
  }
  let end_at = (s : @values.Seg2, x : @values.Vec2) => {
    match s {
      Line(a~, ..) => (Line(a~, b=x) : @values.Seg2)
      s => s.part(0.0, s.closest_param(x))
    }
  }
  let start_at = (s : @values.Seg2, x : @values.Vec2) => {
    match s {
      Line(b~, ..) => (Line(a=x, b~) : @values.Seg2)
      s => s.part(s.closest_param(x), 1.0)
    }
  }
  if best is Some((i, k, x)) {
    a.truncate(i + 1)
    a[i] = (end_at(a[i].0, x), a[i].1)
    let rest = b[k:].to_owned()
    b.clear()
    b.append(rest)
    b[0] = (start_at(b[0].0, x), b[0].1)
    return
  }
  let link = () => a.push((Line(a=pa, b=pb), made(from_a, from_b)))
  guard (last.end_tangent().unit2(), first.start_tangent().unit2())
    is (Some(ta), Some(tb)) else {
    link()
    return
  }
  let nearest = (xs : Array[@values.Vec2]) => {
    let mut out : @values.Vec2? = None
    for x in xs {
      if near(x, 4.0) && (out is None || (out is Some(y) && sum(x) < sum(y))) {
        out = Some(x)
      }
    }
    out
  }
  if nearest(meetings(Line(a=pa, b=pa + ta.scale(far)), first)) is Some(x) {
    a.push((Line(a=pa, b=x), made(from_a, from_b)))
    b[0] = (start_at(first, x), from_b)
    return
  }
  if nearest(meetings(last, Line(a=pb - tb.scale(far), b=pb))) is Some(x) {
    a[a.length() - 1] = (end_at(last, x), from_a)
    b.insert(0, (Line(a=x, b=pb), made(from_b, from_a)))
    return
  }
  let across = ta.cross2(tb)
  if across.abs() > 1.0e-12 {
    let u = (pb - pa).cross2(tb) / across
    let v = (pb - pa).cross2(ta) / across
    if u > 0.0 && v > 0.0 && u <= 4.0 * gap && v <= 4.0 * gap {
      let x = pa + ta.scale(u)
      a.push((Line(a=pa, b=x), made(from_a, from_b)))
      b.insert(0, (Line(a=x, b=pb), made(from_b, from_a)))
      return
    }
  }
  link()
}

///|
/// A region whose holes may cross its outline or one another, as where a strip between two rips
/// is narrower than they cut it back: what is left of it.
fn whole_loops(r : @values.Region2) -> Array[@values.Region2] raise SheetError {
  let loops = r.loops().map(l => (l.segs, l.segs.map(seg_box)))
  let boxes = r.loops().map(loop_box)
  let cross = (a : Int32, b : Int32) => {
    let (one, two) = (at(loops, a), at(loops, b))
    if apart(at(boxes, a), at(boxes, b)) {
      return false
    }
    for i, s in one.0 {
      for j, t in two.0 {
        if !apart(at(one.1, i), at(two.1, j)) && !meetings(s, t).is_empty() {
          return true
        }
      }
    }
    false
  }
  let outer : @values.Region2 = { ..r, holes: [], }
  let mut clear = true
  for h in 0..<r.holes.length() {
    if !outer.holds(at(at(loops, h + 1).0, 0).start()) {
      clear = false
    }
    for k in 0..<(h + 1) {
      if clear && cross(h + 1, k) {
        clear = false
      }
    }
  }
  if clear {
    return [r]
  }
  let holes = r.holes.map(h => {
    ({ outer: h.ccw(), holes: [], } : @values.Region2)
  })
  combine([outer], union_all(holes), false)
}

///|
/// The pieces the flat is made of: each panel less what its bends take, each bend less what its
/// panels leave out, all less the cuts.
fn Flat::pieces(
  self : Flat,
) -> Array[(Piece, @values.Region2)] raise SheetError {
  let mut out : Array[(Piece, @values.Region2)] = []
  let mut sorted = !self.cuts.is_empty()
  for i, r in self.panels {
    let trims = self.trims.filter(t => t.0 == i).map(t => on_grid(t.1))
    let left = combine(whole_loops(on_grid(r)), union_all(trims), false)
    out.append(left.map(r => (OfPanel(i), r)))
  }
  for z, zone in self.zones {
    let mut left = [on_grid(zone.region)]
    if !zone.cuts.is_empty() {
      sorted = true
      left = combine(left, union_all(zone.cuts.map(on_grid)), false)
    }
    out.append(left.map(r => (OfZone(z), r)))
  }
  for c in self.cuts {
    let next = []
    for p in out {
      next.append(combine([p.1], [on_grid(c)], false).map(r => (p.0, r)))
    }
    out = next
  }
  if sorted {
    self.sort_zones(out)
  } else {
    out
  }
}

///|
/// Whether an edge of `r` lies along `line`.
fn lies_along(
  r : @values.Region2,
  line : (@values.Vec2, @values.Vec2),
) -> Bool raise SheetError {
  let d = way2(line.0, line.1)
  edges_of(r).any(s => {
    s is Line(a~, b~) &&
    a.dist2(b) > EDGE_TOL &&
    (a - line.0).cross2(d).abs() <= EDGE_TOL &&
    (b - line.0).cross2(d).abs() <= EDGE_TOL
  })
}

///|
/// What each piece of a bend is once cuts have parted it: a bend still, or a tab flat with the
/// one panel it is still joined to.
fn Flat::sort_zones(
  self : Flat,
  pieces : Array[(Piece, @values.Region2)],
) -> Array[(Piece, @values.Region2)] raise SheetError {
  pieces.map(p => {
    guard p.0 is OfZone(z) else { return p }
    let zone = at(self.zones, z)
    let tab = (panel : Int32) => {
      let beside = pieces.any(q => q.0 == OfPanel(panel) && share_edge(p.1, q.1))
      guard beside else {
        raise NotCovered("a cut that leaves part of a bend beside no panel")
      }
      (TabOf(zone=z, panel~), p.1)
    }
    match (lies_along(p.1, zone.near), lies_along(p.1, zone.far)) {
      (true, true) => p
      (true, false) => tab(zone.panels.0)
      (false, true) => tab(zone.panels.1)
      (false, false) =>
        raise Refused(
          "a cut leaves a piece of bend \{z + 1} joined to neither of its panels: not supported yet",
        )
    }
  })
}

///|
/// Whether two regions lie against each other along some length of a straight edge.
fn share_edge(a : @values.Region2, b : @values.Region2) -> Bool {
  let eb = edges_of(b)
  edges_of(a).any(s => {
    guard s is Line(a=p, b=q) else { return false }
    guard (q - p).unit2() is Some(d) else { return false }
    let l = p.dist2(q)
    eb.any(t => {
      guard t is Line(a=x, b=y) else { return false }
      let (sx, sy) = ((x - p).dot2(d), (y - p).dot2(d))
      (x - p).cross2(d).abs() <= EDGE_TOL &&
      (y - p).cross2(d).abs() <= EDGE_TOL &&
      fmin(fmax(sx, sy), l) - fmax(fmin(sx, sy), 0.0) > EDGE_TOL
    })
  })
}
