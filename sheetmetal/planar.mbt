// New in this port: union and cut of flat regions bounded by lines and arcs. The original asks
// its kernel (`planar_boolean` in crates/doc/src/sheet_surface.rs, solidcore's planar booleans).

///|
/// How near two points of flat outlines are one.
const SAME : Double = 1.0e-7

///|
/// The corners of flat outlines, those nearer than `SAME` made one.
priv struct Corners {
  points : Array[@values.Vec2]
}

///|
fn Corners::of(self : Corners, p : @values.Vec2) -> Int32 {
  for i, q in self.points {
    if p.dist2(q) <= SAME {
      return i
    }
  }
  self.points.push(p)
  self.points.length() - 1
}

///|
/// A piece of an outline between two corners: `from` is the edge it is part of, `order` which of
/// that edge's pieces, from its start.
priv struct Bit {
  seg : @values.Seg2
  a : Int32
  b : Int32
  from : Int32
  order : Int32
}

///|
fn known_seg(s : @values.Seg2) -> Unit raise SheetError {
  guard s is (Line(..) | Arc(..)) else {
    raise NotCovered("a sheet's outline with a spline in it")
  }
}

///|
/// The outline's edges, its outer loop counter-clockwise and its holes clockwise.
fn edges_of(r : @values.Region2) -> Array[@values.Seg2] {
  let out = r.outer.ccw().segs.copy()
  for h in r.holes {
    out.append(h.ccw().run_back().segs)
  }
  out
}

///|
fn on_line(
  p : @values.Vec2,
  a : @values.Vec2,
  d : @values.Vec2,
  l : Double,
) -> Bool {
  let t = (p - a).dot2(d)
  t >= -SAME && t <= l + SAME
}

///|
/// Whether the direction `v` from an arc's centre lies within its sweep, `slack` radians over.
fn in_sweep(
  v : @values.Vec2,
  start : Double,
  sweep : Double,
  slack : Double,
) -> Bool {
  let at = @det.atan2(v.y, v.x)
  let turn = if sweep >= 0.0 { at - start } else { start - at }
  let turn = turn - TAU * (turn / TAU).floor()
  turn <= sweep.abs() + slack || turn >= TAU - slack
}

///|
/// The points where two edges meet or cross, but not the stretches they share.
fn meetings(
  s : @values.Seg2,
  t : @values.Seg2,
) -> Array[@values.Vec2] raise SheetError {
  let out = []
  match (s, t) {
    (Line(a~, b~), Line(a=c, b=d)) => {
      let (lu, lw) = (a.dist2(b), c.dist2(d))
      guard lu > 0.0 && lw > 0.0 else { return out }
      let u = (b - a).scale(1.0 / lu)
      let w = (d - c).scale(1.0 / lw)
      let cross = u.cross2(w)
      if cross.abs() > 1.0e-9 {
        let p = a + u.scale((c - a).cross2(w) / cross)
        if on_line(p, a, u, lu) && on_line(p, c, w, lw) {
          out.push(p)
        }
      }
    }
    (Line(a~, b~), Arc(center~, radius~, start~, sweep~))
    | (Arc(center~, radius~, start~, sweep~), Line(a~, b~)) => {
      let l = a.dist2(b)
      guard l > 0.0 && radius > 0.0 else { return out }
      let u = (b - a).scale(1.0 / l)
      let foot = (center - a).dot2(u)
      let h = (center - a).cross2(u)
      let k = radius * radius - h * h
      guard k > -2.0 * radius * SAME else { return out }
      let half = fmax(k, 0.0).sqrt()
      let slack = SAME / radius
      for sign in [-1.0, 1.0] {
        let p = a + u.scale(foot + sign * half)
        if on_line(p, a, u, l) && in_sweep(p - center, start, sweep, slack) {
          out.push(p)
        }
      }
    }
    (
      Arc(center=c, radius=r, start=s0, sweep=sw),
      Arc(center=e, radius=q, start=s1, sweep=sv),
    ) => {
      let d = c.dist2(e)
      guard d > SAME && r > 0.0 && q > 0.0 else { return out }
      let u = (e - c).scale(1.0 / d)
      let x = (d * d + r * r - q * q) / (2.0 * d)
      let k = r * r - x * x
      guard k > -2.0 * r * SAME else { return out }
      let y = fmax(k, 0.0).sqrt()
      for sign in [-1.0, 1.0] {
        let p = c + u.scale(x) + u.left().scale(sign * y)
        if in_sweep(p - c, s0, sw, SAME / r) &&
          in_sweep(p - e, s1, sv, SAME / q) {
          out.push(p)
        }
      }
    }
    _ => raise NotCovered("a sheet's outline with a spline in it")
  }
  out
}

///|
/// The edge `s` cut at the points of `cuts` that lie on it.
fn cut_at(
  s : @values.Seg2,
  cuts : Array[@values.Vec2],
  corners : Corners,
  from : Int32,
) -> Array[Bit] {
  let l = s.length()
  let ts = []
  for p in cuts {
    let t = s.closest_param(p)
    if t > 0.0 &&
      t < 1.0 &&
      t * l > SAME &&
      (1.0 - t) * l > SAME &&
      s.point_at(t).dist2(p) <= SAME * 2.0 {
      ts.push(t)
    }
  }
  ts.sort()
  let out = []
  let mut t0 = 0.0
  let mut a = corners.of(s.start())
  let last = corners.of(s.end())
  for i in 0..<=ts.length() {
    let (t, b) = match ts.get(i) {
      Some(t) => (t, corners.of(s.point_at(t)))
      None => (1.0, last)
    }
    if b != a || (t - t0) * l > SAME * 4.0 {
      let seg = if t0 == 0.0 && t == 1.0 { s } else { s.part(t0, t) }
      out.push({ seg, a, b, from, order: out.length(), })
      a = b
      t0 = t
    }
  }
  out
}

///|
priv enum Lie {
  In
  Out
  Along
  Against
}

///|
/// Where a piece lies against the regions whose own pieces are `others`.
fn lie(bit : Bit, others : Array[Bit], regions : Array[@values.Region2]) -> Lie {
  let m = bit.seg.point_at(0.5)
  for o in others {
    if ((o.a == bit.a && o.b == bit.b) || (o.a == bit.b && o.b == bit.a)) &&
      o.seg.point_at(o.seg.closest_param(m)).dist2(m) <= SAME * 4.0 {
      let same = bit.seg.start_tangent().dot2(o.seg.start_tangent()) > 0.0
      let same = if bit.a == bit.b || o.a == bit.a {
        bit.a != bit.b || same
      } else {
        false
      }
      return if same { Along } else { Against }
    }
  }
  if regions.any(r => r.holds(m)) {
    In
  } else {
    Out
  }
}

///|
/// The loops the pieces close, each turning as far left as it can at a corner.
fn chained(
  bits : Array[Bit],
  corners : Corners,
) -> Array[Array[Bit]] raise SheetError {
  let used = bits.map(_ => false)
  let leaving : Array[Array[Int32]] = corners.points.map(_ => [])
  for i, b in bits {
    at(leaving, b.a).push(i)
  }
  let out = []
  for first in 0..<bits.length() {
    if at(used, first) {
      continue
    }
    let mut now = first
    let run = []
    while true {
      used[now] = true
      let bit = at(bits, now)
      run.push(bit)
      let back = -bit.seg.end_tangent()
      let mut best : (Double, Int32)? = None
      for k in at(leaving, bit.b) {
        if at(used, k) && k != first {
          continue
        }
        let d = at(bits, k).seg.start_tangent()
        // clockwise from the way back: the first met is the leftmost turn
        let turn = -@det.atan2(back.cross2(d), back.dot2(d))
        let turn = if turn <= 1.0e-9 { turn + TAU } else { turn }
        if best is None || (best is Some((t, _)) && turn < t) {
          best = Some((turn, k))
        }
      }
      guard best is Some((_, next)) else {
        raise NotCovered("a flat outline that doesn't close")
      }
      if next == first {
        break
      }
      now = next
    }
    out.push(run)
  }
  out
}

///|
/// The pieces of one edge that follow each other made one again, and edges in one line. Two arcs
/// round one circle stay two, and a whole circle stays parted where it starts, as the original's
/// kernel leaves them.
fn rejoined(run : Array[Bit]) -> Array[@values.Seg2] {
  let joins = (x : @values.Seg2, y : @values.Seg2) => {
    match (x, y) {
      (Line(a~, b~), Line(a=c, b=d)) => {
        let whole = d - a
        let l = whole.len2()
        l > 0.0 &&
        (b - a).dot2(d - c) > 0.0 &&
        (b - a).cross2(whole).abs() <= 2.0e-8 * l
      }
      (
        Arc(center~, radius~, sweep~, ..),
        Arc(center=c, radius=r, sweep=more, ..),
      ) =>
        center.dist2(c) <= 1.0e-8 &&
        (radius - r).abs() <= 1.0e-8 &&
        sweep * more > 0.0 &&
        (sweep + more).abs() < TAU - 1.0e-6
      _ => false
    }
  }
  let one = (x : @values.Seg2, y : @values.Seg2) => {
    match (x, y) {
      (Line(a~, ..), Line(b~, ..)) => (Line(a~, b~) : @values.Seg2)
      (Arc(center~, radius~, start~, sweep~), Arc(sweep=more, ..)) =>
        Arc(center~, radius~, start~, sweep=sweep + more)
      _ => x
    }
  }
  let joins = (x : Bit, y : Bit) => {
    (x.seg is Line(..) || (x.from == y.from && (x.order - y.order).abs() == 1)) &&
    joins(x.seg, y.seg)
  }
  let one = (x : Bit, y : Bit) => {
    ({ ..y, seg: one(x.seg, y.seg), a: x.a, } : Bit)
  }
  let out : Array[Bit] = []
  for b in run {
    match out.last() {
      Some(l) if joins(l, b) => out[out.length() - 1] = one(l, b)
      _ => out.push(b)
    }
  }
  if out.length() > 2 &&
    out.last() is Some(x) &&
    out.get(0) is Some(y) &&
    joins(x, y) {
    ignore(out.pop())
    out[0] = one(x, y)
  }
  out.map(b => b.seg)
}

///|
/// The loops as regions: each hole in the smallest outline that holds it.
fn nested(
  loops : Array[Array[@values.Seg2]],
) -> Array[@values.Region2] raise SheetError {
  let outers : Array[(@values.Loop2, Double, Array[@values.Loop2])] = []
  let holes = []
  for segs in loops {
    let l : @values.Loop2 = { segs, }
    let area = l.signed_area()
    let around = segs.fold(init=0.0, (s, g) => s + g.length())
    if area.abs() <= around * SAME {
      continue
    }
    if area > 0.0 {
      outers.push((l, area, []))
    } else {
      holes.push(l)
    }
  }
  for h in holes {
    guard h.segs.get(0) is Some(s) else { continue }
    // a point just inside the material beside the hole
    let m = s.point_at(0.5)
    guard (s.point_at(0.51) - s.point_at(0.49)).unit2() is Some(d) else {
      raise NotCovered("a hole too small to place")
    }
    let p = m + d.left().scale(SAME * 10.0)
    let mut best : (Double, Array[@values.Loop2])? = None
    for o in outers {
      if o.0.holds(p) && (best is None || (best is Some((a, _)) && o.1 < a)) {
        best = Some((o.1, o.2))
      }
    }
    guard best is Some((_, list)) else {
      raise NotCovered("a hole in the flat outside its outline")
    }
    list.push(h)
  }
  outers.map(o => ({ outer: o.0, holes: o.2, } : @values.Region2))
}

///|
/// `a` with `b` added (`union`) or taken away.
fn combine(
  a : Array[@values.Region2],
  b : Array[@values.Region2],
  union : Bool,
) -> Array[@values.Region2] raise SheetError {
  if b.is_empty() {
    return a
  }
  if a.is_empty() {
    return if union { b } else { a }
  }
  let sides = [a, b].map(rs => rs.fold(init=[], (all, r) => all + edges_of(r)))
  let (ea, eb) = (at(sides, 0), at(sides, 1))
  for s in ea + eb {
    known_seg(s)
  }
  let boxes = (es : Array[@values.Seg2]) => es.map(seg_box)
  let (ba, bb) = (boxes(ea), boxes(eb))
  let cuts_a : Array[Array[@values.Vec2]] = ea.map(_ => [])
  let cuts_b : Array[Array[@values.Vec2]] = eb.map(_ => [])
  for i, s in ea {
    for j, t in eb {
      if apart(at(ba, i), at(bb, j)) {
        continue
      }
      let ps = meetings(s, t)
      ps.append([s.start(), s.end(), t.start(), t.end()])
      at(cuts_a, i).append(ps)
      at(cuts_b, j).append(ps)
    }
  }
  let corners : Corners = { points: [], }
  let bits = (es : Array[@values.Seg2], cuts : Array[Array[@values.Vec2]], n) => {
    let out = []
    for i, s in es {
      out.append(cut_at(s, at(cuts, i), corners, n + i))
    }
    out
  }
  let pa = bits(ea, cuts_a, 0)
  let pb = bits(eb, cuts_b, ea.length())
  let kept = []
  for x in pa {
    let keep = match lie(x, pb, b) {
      Out => true
      In => false
      Along => union
      Against => !union
    }
    if keep {
      kept.push(x)
    }
  }
  for x in pb {
    match lie(x, pa, a) {
      Out if union => kept.push(x)
      In if !union =>
        kept.push({ ..x, seg: x.seg.turned_back(), a: x.b, b: x.a, })
      _ => ()
    }
  }
  if kept.is_empty() {
    return []
  }
  nested(chained(kept, corners).map(rejoined))
}

///|
fn union_all(
  regions : Array[@values.Region2],
) -> Array[@values.Region2] raise SheetError {
  let mut out = []
  for r in regions {
    out = combine(out, [r], true)
  }
  out
}

///|
fn apart(
  a : (@values.Vec2, @values.Vec2),
  b : (@values.Vec2, @values.Vec2),
) -> Bool {
  a.0.x > b.1.x + SAME ||
  b.0.x > a.1.x + SAME ||
  a.0.y > b.1.y + SAME ||
  b.0.y > a.1.y + SAME
}

///|
/// The points of an edge that reach furthest along and against each of `ways`, ends included.
fn extremes(
  s : @values.Seg2,
  ways : Array[@values.Vec2],
) -> Array[@values.Vec2] {
  let out = [s.start(), s.end()]
  if s is Arc(center~, radius~, start~, sweep~) {
    for w in ways {
      for v in [w, -w] {
        if in_sweep(v, start, sweep, 0.0) {
          out.push(center + v.scale(radius))
        }
      }
    }
  }
  out
}

///|
fn seg_box(s : @values.Seg2) -> (@values.Vec2, @values.Vec2) {
  box_of(extremes(s, [v2(1.0, 0.0), v2(0.0, 1.0)]))
}

///|
fn box_of(ps : Array[@values.Vec2]) -> (@values.Vec2, @values.Vec2) {
  let mut lo = v2(@double.infinity, @double.infinity)
  let mut hi = v2(@double.neg_infinity, @double.neg_infinity)
  for p in ps {
    lo = v2(fmin(lo.x, p.x), fmin(lo.y, p.y))
    hi = v2(fmax(hi.x, p.x), fmax(hi.y, p.y))
  }
  (lo, hi)
}

///|
/// The diagonal of the box round a region's outline.
fn size_of(r : @values.Region2) -> Double {
  let ps = r.outer.segs.fold(init=[], (all, s) => {
    let (lo, hi) = seg_box(s)
    all + [lo, hi]
  })
  if ps.is_empty() {
    return 0.0
  }
  let (lo, hi) = box_of(ps)
  lo.dist2(hi)
}

///|
fn polygon(ps : Array[@values.Vec2]) -> @values.Region2 {
  { outer: @values.Loop2::polygon(ps).ccw(), holes: [], }
}

///|
/// `r` carried by the shift-and-turn `m`.
fn carried(m : @geom.Rigid2, r : @values.Region2) -> @values.Region2 {
  m.region(r)
}

///|
/// Points rounded to a billionth, as the original rounds the flat before its booleans.
fn on_grid(r : @values.Region2) -> @values.Region2 {
  let g = (x : Double) => (x * 1.0e9).round() / 1.0e9
  let v = (p : @values.Vec2) => v2(g(p.x), g(p.y))
  let l = (l : @values.Loop2) => {
    let segs : Array[@values.Seg2] = l.segs.map(s => {
      match s {
        Line(a~, b~) => Line(a=v(a), b=v(b))
        Arc(center~, radius~, start~, sweep~) =>
          Arc(center=v(center), radius~, start~, sweep~)
        other => other
      }
    })
    ({ segs, } : @values.Loop2)
  }
  { outer: l(r.outer), holes: r.holes.map(l), }
}
