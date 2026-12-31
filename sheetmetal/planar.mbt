// New in this port: union and cut of flat regions bounded by lines and arcs. The original asks
// its kernel (`planar_boolean` in crates/doc/src/sheet_surface.rs, solidcore's planar booleans).

///|
/// How near two points of flat outlines are one.
const SAME : Double = 1.0e-7

///|
/// How far off the line through both the corner of two joined lines may lie (`ZONE_TOL_3D`).
const JOINED : Double = 1.0e-5

///|
/// The sine of the most they may turn there: `ANG_TOL_DEG`, half a degree.
const RUNS_ON : Double = 0.008726535498373935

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
  guard s is (Line(..) | Arc(..) | Cubic(..)) else {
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
    (Line(a~, b~), Cubic(..) | Conic(..) | Bezier(_) as c)
    | (Cubic(..) | Conic(..) | Bezier(_) as c, Line(a~, b~)) => {
      guard (b - a).unit2() is Some(u) else { return out }
      let l = a.dist2(b)
      for p in curve_on_line(c, a, u) {
        if on_line(p, a, u, l) {
          out.push(p)
        }
      }
    }
    _ => {
      // halved until each meeting is alone; those at common ends are left out
      if one_curve(s, t) {
        return out
      }
      let ends = []
      for p in [s.start(), s.end()] {
        if p.dist2(t.start()) <= SAME || p.dist2(t.end()) <= SAME {
          ends.push(p)
        } else if p.dist2(t.point_at(t.closest_param(p))) <= SAME {
          out.push(p)
        }
      }
      for p in [t.start(), t.end()] {
        if !ends.any(q => q.dist2(p) <= SAME) &&
          p.dist2(s.point_at(s.closest_param(p))) <= SAME {
          out.push(p)
        }
      }
      if shared_run(s, t, ends + out) {
        return out
      }
      let todo = [(s, t)]
      let mut looked = 0
      while todo.pop() is Some((x, y)) {
        looked += 1
        let (bx, by) = (seg_box(x), seg_box(y))
        if apart(bx, by) || beside(x, y) || beside(y, x) {
          continue
        }
        let (wx, wy) = (bx.0.dist2(bx.1), by.0.dist2(by.1))
        if fmax(wx, wy) <= 1.0e-5 &&
          ends.any(p => p.dist2(bx.0) <= 1.0e-4 && p.dist2(by.0) <= 1.0e-4) {
          continue
        }
        guard looked < 4096 else {
          raise NotCovered("a cut that runs along a bend's slanted end")
        }
        if fmax(wx, wy) <= SAME {
          // as good as straight here
          let p = match
            cross_lines(
              x.start(),
              x.end() - x.start(),
              y.start(),
              y.end() - y.start(),
            ) {
            Some(p) if p.dist2(bx.0) <= 2.0 * SAME &&
              p.dist2(by.0) <= 2.0 * SAME => p
            _ => (bx.0 + bx.1).scale(0.5)
          }
          if !out.any(q => q.dist2(p) <= 10.0 * SAME) {
            out.push(p)
          }
          continue
        }
        if wx > wy {
          todo.push((x.part(0.0, 0.5), y))
          todo.push((x.part(0.5, 1.0), y))
        } else {
          todo.push((x, y.part(0.0, 0.5)))
          todo.push((x, y.part(0.5, 1.0)))
        }
      }
    }
  }
  touches_met(s, t, out)
}

///|
/// How far apart two of the points round one touch may be, and how far the curves may turn from
/// each other there.
const TOUCH_REACH : Double = 1.0e-3

///|
const TOUCH_TURN : Double = 1.0e-2

///|
/// The points where two curves meet, those round one place where they only touch made one: the
/// curves lie within `SAME` of each other for a way there, which gives many.
fn touches_met(
  s : @values.Seg2,
  t : @values.Seg2,
  points : Array[@values.Vec2],
) -> Array[@values.Vec2] {
  if points.length() < 2 {
    return points
  }
  let way = (c : @values.Seg2, x : Double) => {
    if x <= 0.0 {
      c.start_tangent()
    } else if x < 1.0 {
      c.part(x, 1.0).start_tangent()
    } else {
      c.end_tangent()
    }
  }
  // how far the two turn from each other at `x` of `s`
  let turned = (x : Double) => {
    let y = t.closest_param(s.point_at(x))
    let (u, v) = (way(s, x), way(t, y))
    if u.dot2(v) < 0.0 {
      -u.cross2(v)
    } else {
      u.cross2(v)
    }
  }
  let places = points.map(p => (s.closest_param(p), p))
  places.sort_by((a, b) => a.0.compare(b.0))
  let out = []
  let mut i = 0
  while i < places.length() {
    let mut k = i
    while k + 1 < places.length() &&
          places[k].1.dist2(places[k + 1].1) <= TOUCH_REACH &&
          turned(places[k].0).abs() <= TOUCH_TURN &&
          turned(places[k + 1].0).abs() <= TOUCH_TURN {
      k += 1
    }
    if k == i {
      out.push(places[i].1)
      i += 1
      continue
    }
    let mut x0 = places[i].0
    let mut x1 = places[k].0
    let (first, last) = (turned(x0), turned(x1))
    let x = if (first < 0.0) != (last < 0.0) {
      for _ in 0..<50 {
        let m = (x0 + x1) / 2.0
        if (turned(m) < 0.0) == (first < 0.0) {
          x0 = m
        } else {
          x1 = m
        }
      }
      (x0 + x1) / 2.0
    } else if first.abs() <= last.abs() {
      x0
    } else {
      x1
    }
    let p = s.point_at(x)
    if p.dist2(t.point_at(t.closest_param(p))) <= 1.0e-9 {
      // an end of one of the two there is the place itself
      let end = [s.start(), s.end(), t.start(), t.end()]
        .iter()
        .find_first(e => {
          e.dist2(p) <= 1.0e-6 && points.any(q => q.dist2(e) <= SAME)
        })
      out.push(end.unwrap_or(p))
    } else {
      for j in i..<=k {
        out.push(places[j].1)
      }
    }
    i = k + 1
  }
  out
}

///|
/// Whether two curves are one, either way round, in whichever form.
fn one_curve(s : @values.Seg2, t : @values.Seg2) -> Bool {
  let (p, q) = match (s, t) {
    (Conic(a~, apex~, b~, w=u), Conic(a=c, apex=other, b=d, w=v)) if (u - v).abs() <=
      SAME => ([a, apex, b], [c, other, d])
    _ =>
      match (bezier_of(s), bezier_of(t)) {
        (Some(p), Some(q)) => {
          let mut p = p
          let mut q = q
          while p.length() < q.length() {
            p = raised(p)
          }
          while q.length() < p.length() {
            q = raised(q)
          }
          (p, q)
        }
        _ => return false
      }
  }
  let same = (q : Array[@values.Vec2]) => {
    p.iter().zip(q.iter()).all(x => x.0.dist2(x.1) <= SAME)
  }
  same(q) || same(q.rev())
}

///|
/// Whether `s` and `t` are parts of one curve with a stretch in common, which then ends at two of
/// `ends`. Curves of degree m and n that aren't one meet at most m n times.
fn shared_run(
  s : @values.Seg2,
  t : @values.Seg2,
  ends : Array[@values.Vec2],
) -> Bool {
  let degree = (s : @values.Seg2) => {
    match s {
      Line(..) => 1
      Arc(..) | Conic(..) => 2
      Cubic(..) => 3
      Bezier(ps) => ps.length() - 1
    }
  }
  let mut lo = 1.0
  let mut hi = 0.0
  for p in ends {
    let x = s.closest_param(p)
    lo = fmin(lo, x)
    hi = fmax(hi, x)
  }
  if !(s.point_at(lo).dist2(s.point_at(hi)) > 4.0 * SAME) || lo >= hi {
    return false
  }
  let n = degree(s) * degree(t) + 1
  for k in 1..<=n {
    let x = lo + (hi - lo) * k.to_double() / (n + 1).to_double()
    let p = s.point_at(x)
    if !(p.dist2(t.point_at(t.closest_param(p))) <= SAME) {
      return false
    }
  }
  true
}

///|
/// The points whose hull holds an edge. None for an arc of a quarter turn or more.
fn hull_of(s : @values.Seg2) -> Array[@values.Vec2]? {
  match s {
    Line(a~, b~) => Some([a, b])
    Cubic(p0~, p1~, p2~, p3~) => Some([p0, p1, p2, p3])
    Conic(a~, apex~, b~, ..) => Some([a, apex, b])
    Bezier(ps) => Some(ps)
    Arc(center~, radius~, start~, sweep~) if sweep.abs() < 1.5 => {
      let (sin, cos) = @det.sin_cos(start + sweep / 2.0)
      let far = radius / @det.cos(sweep / 2.0)
      Some([s.start(), center + v2(cos, sin).scale(far), s.end()])
    }
    _ => None
  }
}

///|
/// Whether `t` lies past the band that `s` takes up along its chord, on one side of it.
fn beside(s : @values.Seg2, t : @values.Seg2) -> Bool {
  guard hull_of(s) is Some(p) && hull_of(t) is Some(q) else { return false }
  let a = s.start()
  guard (s.end() - a).unit2() is Some(u) else { return false }
  let mut lo = 0.0
  let mut hi = 0.0
  for x in p {
    let h = u.cross2(x - a)
    lo = fmin(lo, h)
    hi = fmax(hi, h)
  }
  let margin = 1.0e-12
  q.all(x => u.cross2(x - a) > hi + margin) ||
  q.all(x => u.cross2(x - a) < lo - margin)
}

///|
/// The two halves of a polynomial on the Bernstein basis.
fn split_in_two(q : Array[Double]) -> (Array[Double], Array[Double]) {
  let mut row = q
  let near = []
  let far = []
  while row.length() > 0 {
    let from = row
    near.push(from[0])
    far.push(from[from.length() - 1])
    row = from[1:].to_owned().mapi((i, x) => (from[i] + x) / 2.0)
  }
  (near, far.rev())
}

///|
/// A polynomial on the Bernstein basis at `t`.
fn bernstein(q : Array[Double], t : Double) -> Double {
  let row = q.copy()
  for n = row.length() - 1; n > 0; n = n - 1 {
    for i in 0..<n {
      row[i] = row[i] * (1.0 - t) + row[i + 1] * t
    }
  }
  row.get(0).unwrap_or(0.0)
}

///|
/// Where such a polynomial changes its sign: between the turning points it only rises or falls.
fn sign_changes(q : Array[Double]) -> Array[Double] {
  if q.length() < 2 {
    return []
  }
  let steps = q[1:].to_owned().mapi((i, x) => x - q[i])
  let turns = [0.0, ..sign_changes(steps), 1.0]
  let out = []
  for i in 1..<turns.length() {
    let mut x0 = turns[i - 1]
    let mut x1 = turns[i]
    let below = bernstein(q, x0) < 0.0
    if below == (bernstein(q, x1) < 0.0) {
      continue
    }
    for _ in 0..<60 {
      let m = (x0 + x1) / 2.0
      if (bernstein(q, m) < 0.0) == below {
        x0 = m
      } else {
        x1 = m
      }
    }
    out.push((x0 + x1) / 2.0)
  }
  out
}

///|
/// How far off a line a curve may turn back and still only touch it.
const TOUCHES : Double = 1.0e-11

///|
/// The crossings of a curve that touches the line without crossing it there, each touch once;
/// `None` where it touches it nowhere. `off` is its way off the line.
fn touching(off : Array[Double]) -> Array[Double]? {
  let steps = off[1:].to_owned().mapi((i, x) => x - off[i])
  let turns = [0.0, ..sign_changes(steps), 1.0]
  let ways = turns.map(t => bernstein(off, t))
  let touch = (i : Int32) => ways[i].abs() <= TOUCHES
  if off.all(x => x.abs() <= TOUCHES) ||
    !turns
    .iter()
    .take(turns.length() - 1)
    .drop(1)
    .any(t => bernstein(off, t).abs() <= TOUCHES) {
    return None
  }
  let out = []
  for i, t in turns {
    if touch(i) {
      // an end that is as good as the turning point next to it is that one
      if !(out.last() is Some(last) && t - last <= 1.0e-6) {
        out.push(t)
      }
    } else if ways[i].abs() <= SAME && (i == 0 || i == turns.length() - 1) {
      out.push(t)
    }
    if i + 1 < turns.length() &&
      !touch(i) &&
      !touch(i + 1) &&
      (ways[i] < 0.0) != (ways[i + 1] < 0.0) {
      let mut x0 = t
      let mut x1 = turns[i + 1]
      let below = ways[i] < 0.0
      for _ in 0..<60 {
        let m = (x0 + x1) / 2.0
        if (bernstein(off, m) < 0.0) == below {
          x0 = m
        } else {
          x1 = m
        }
      }
      out.push((x0 + x1) / 2.0)
    }
  }
  Some(out)
}

///|
/// Where a cubic, a conic or a curve of a higher degree crosses the line through `a` along `u`:
/// its way off the line is a polynomial (for a conic, once its weight is taken out) whose control
/// values hold it, halved until each crossing is alone.
fn curve_crossings(
  c : @values.Seg2,
  a : @values.Vec2,
  u : @values.Vec2,
) -> Array[Double] raise SheetError {
  let away = (p : @values.Vec2) => (p - a).cross2(u)
  let off = match c {
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3].map(away)
    Conic(a=p, apex~, b=q, w~) => [away(p), away(apex) * w, away(q)]
    Bezier(ps) => ps.map(away)
    _ => return []
  }
  if touching(off) is Some(ts) {
    return ts
  }
  let out = []
  let todo = [(off, 0.0, 1.0)]
  let mut looked = 0
  while todo.pop() is Some((q, t0, t1)) {
    looked += 1
    guard looked < 4096 else {
      raise NotCovered("a cut that runs along a bend's slanted end")
    }
    guard (q.get(0), q.last()) is (Some(first), Some(last)) else { return out }
    let lo = q.fold(init=first, fmin)
    let hi = q.fold(init=first, fmax)
    if lo > SAME || hi < -SAME {
      continue
    }
    if t1 - t0 <= 1.0e-13 || (lo >= -1.0e-12 && hi <= 1.0e-12) {
      out.push((t0 + t1) / 2.0)
      continue
    }
    // one crossing and no turning back: straight to it
    let steps = q[1:].to_owned().mapi((i, x) => x - q[i])
    let rises = steps.all(d => d > 0.0)
    if rises || steps.all(d => d < 0.0) {
      if (first < 0.0) == (last < 0.0) {
        // only an end within reach of the line
        if first.abs() <= SAME {
          out.push(t0)
        } else if last.abs() <= SAME {
          out.push(t1)
        }
        continue
      }
      let mut x0 = t0
      let mut x1 = t1
      for _ in 0..<60 {
        let m = (x0 + x1) / 2.0
        if (away(c.point_at(m)) < 0.0) == rises {
          x0 = m
        } else {
          x1 = m
        }
      }
      out.push((x0 + x1) / 2.0)
      continue
    }
    let (near, far) = split_in_two(q)
    let tm = (t0 + t1) / 2.0
    todo.push((far, tm, t1))
    todo.push((near, t0, tm))
  }
  out
}

///|
/// The points of those crossings.
fn curve_on_line(
  c : @values.Seg2,
  a : @values.Vec2,
  u : @values.Vec2,
) -> Array[@values.Vec2] raise SheetError {
  curve_crossings(c, a, u).map(t => c.point_at(t))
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
/// Whether `p` lies to the left of the way from `a` to `b`: always the other answer from `b` to `a`.
/// A point on the line counts as one a little above it (on an upright line: to its right).
fn left_of(a : @values.Vec2, b : @values.Vec2, p : @values.Vec2) -> Bool {
  if a.x > b.x || (a.x == b.x && a.y > b.y) {
    return !left_of(b, a, p)
  }
  let side = (b - a).cross2(p - a)
  side > 0.0 || (side == 0.0 && a.x < b.x)
}

///|
/// Whether the loop goes round `p`, told by its lines, arcs and conics themselves: `holds` takes a curve for
/// a run of chords, which is too coarse beside a hole that only just crosses a line.
fn @values.Loop2::has(self : @values.Loop2, p : @values.Vec2) -> Bool {
  let mut inside = false
  for i, s in self.segs {
    // Each edge goes on to where the next starts, which may lie a rounding away from its end.
    let next = self.segs.get(i + 1).unwrap_or(self.segs[0])
    let (a, b) = (s.start(), next.start())
    let left = left_of(a, b, p)
    if (a.y > p.y) != (b.y > p.y) && left == (b.y > a.y) {
      inside = !inside
    }
    match s {
      Line(..) => ()
      Arc(center~, radius~, sweep~, ..) =>
        // Between the arc and its chord the chord tells the wrong side.
        if p.dist2(center) < radius {
          let whole = a.dist2(b) <= SAME && sweep.abs() > PI
          if whole || left == (sweep < 0.0) {
            inside = !inside
          }
        }
      Conic(a=from, apex~, b=to, w~) => {
        // The same: in the triangle of its points, the conic's side of the chord is where
        // the share of the apex squared is under 4 w^2 times the shares of the ends.
        let whole = (to - from).cross2(apex - from)
        if whole != 0.0 && left == (whole > 0.0) {
          let of_apex = (to - from).cross2(p - from) / whole
          let of_to = (p - from).cross2(apex - from) / whole
          let of_from = 1.0 - of_apex - of_to
          if of_to > 0.0 &&
            of_from > 0.0 &&
            of_apex * of_apex < 4.0 * w * w * of_from * of_to {
            inside = !inside
          }
        }
      }
      _ => return self.holds(p)
    }
  }
  inside
}

///|
fn @values.Region2::has(self : @values.Region2, p : @values.Vec2) -> Bool {
  self.outer.has(p) && !self.holes.any(h => h.has(p))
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
  if regions.any(r => r.has(m)) {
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
/// kernel leaves them. `sides` is how many edges the first of the two sides had: where one of its
/// lines meets one of the other's, they are one as `prepare_vertex_join` of
/// solidcore-kernel/src/topology/brep/p5.rs takes them to be.
fn rejoined(run : Array[Bit], sides : Int32) -> Array[@values.Seg2] {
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
  let runs_on = (x : Bit, y : Bit) => {
    guard (x.from < sides) != (y.from < sides) &&
      x.seg is Line(a~, b~) &&
      y.seg is Line(a=c, b=d) &&
      (d - a).unit2() is Some(whole) &&
      (b - a).unit2() is Some(u) &&
      (d - c).unit2() is Some(v) else {
      return false
    }
    u.dot2(v) > 0.0 &&
    u.cross2(v).abs() <= RUNS_ON &&
    (b - a).cross2(whole).abs() <= JOINED
  }
  let joins = (x : Bit, y : Bit) => {
    if runs_on(x, y) {
      return true
    }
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
    let mut best : (Double, Array[@values.Loop2])? = None
    // A point just inside the material beside the hole; where the hole all but touches the outline
    // there is no room for it, and the next place is tried.
    for s in h.segs {
      for t in [0.5, 0.25, 0.75] {
        guard best is None else { break }
        guard (s.point_at(t + 0.01) - s.point_at(t - 0.01)).unit2() is Some(d) else {
          raise NotCovered("a hole too small to place")
        }
        let p = s.point_at(t) + d.left().scale(SAME * 10.0)
        for o in outers {
          if o.0.has(p) && (best is None || (best is Some((a, _)) && o.1 < a)) {
            best = Some((o.1, o.2))
          }
        }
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
/// Whether a loop has an edge that ends where it starts, as a curve through two points in one
/// place has: such a loop can't be cut and chained again by its corners.
fn curled(l : @values.Loop2) -> Bool {
  l.segs.length() > 1 && l.segs.any(s => s.start().dist2(s.end()) <= SAME)
}

///|
/// The holes of `a` and `b` that are curled and come out of `combine` whole, and `a` and `b`
/// without them. One that meets another edge is refused.
fn curled_apart(
  a : Array[@values.Region2],
  b : Array[@values.Region2],
  union : Bool,
) -> (
  Array[@values.Region2],
  Array[@values.Region2],
  Array[Array[@values.Seg2]],
) raise SheetError {
  if ![a, b].any(rs => rs.any(r => r.loops().any(curled))) {
    return (a, b, [])
  }
  let curls = (rs : Array[@values.Region2]) => {
    let out : Array[@values.Loop2] = []
    for r in rs {
      if curled(r.outer) {
        out.push(r.outer.ccw())
      }
      for h in r.holes {
        if curled(h) {
          out.push(h.ccw().run_back())
        }
      }
    }
    out
  }
  // the regions without them: a region bounded by one is left out
  let rest = (rs : Array[@values.Region2]) => {
    rs
    .filter(r => !curled(r.outer))
    .map(r => {
      ({ ..r, holes: r.holes.filter(h => !curled(h)), } : @values.Region2)
    })
  }
  guard [a, b].all(rs => rs.all(r => !curled(r.outer) || r.holes.is_empty())) else {
    raise NotCovered("a hole with a curl in its outline round another part")
  }
  let (la, lb) = (curls(a), curls(b))
  let same = (l : @values.Loop2, m : @values.Loop2) => {
    l.segs.length() == m.segs.length() &&
    l.segs.all(s => {
      m.segs.any(t => t.point_at(0.5).dist2(s.point_at(0.5)) <= 10.0 * SAME)
    })
  }
  let clear = (l : @values.Loop2, rs : Array[@values.Region2]) => {
    rs.all(r => {
      edges_of(r).all(e => l.segs.all(s => apart(seg_box(e), seg_box(s))))
    })
  }
  let within = (l : @values.Loop2, rs : Array[@values.Region2]) => {
    rs.any(r => r.holds(at(l.segs, 0).start()))
  }
  let whole = []
  for l in la {
    match lb.search_by(m => same(l, m)) {
      Some(i) => {
        let m = lb.remove(i)
        // side by side they go on; back to back they cancel
        if ((l.signed_area() > 0.0) == (m.signed_area() > 0.0)) == union {
          whole.push(l.segs)
        }
      }
      None => {
        guard clear(l, b) else {
          raise NotCovered("a cut that meets the curled edge of a hole")
        }
        if !within(l, b) {
          whole.push(l.segs)
        }
      }
    }
  }
  for l in lb {
    guard clear(l, a) else {
      raise NotCovered("a cut that meets the curled edge of a hole")
    }
    if within(l, a) != union {
      whole.push(if union { l.segs } else { l.run_back().segs })
    }
  }
  (rest(a), rest(b), whole)
}

///|
/// What the line `x . n = from` leaves of a loop of lines along `n`, from the crossing or corner
/// that comes first; `None` for a loop with curves, or one the line meets more than twice.
fn beyond_line(
  l : @values.Loop2,
  n : @values.Vec2,
  from : Double,
) -> Array[@values.Vec2]? {
  let out = []
  let mut crossed = 0
  for s in l.segs {
    guard s is Line(a~, b~) else { return None }
    let (da, db) = (a.dot2(n) - from, b.dot2(n) - from)
    if da > 0.0 {
      out.push(a)
    }
    if (da > 0.0 && db < 0.0) || (da < 0.0 && db > 0.0) {
      crossed += 1
      let t = da / (da - db)
      // Along an axis the crossing lies on the line to the last digit.
      let x = if n.y == 0.0 { from / n.x } else { a.x + (b.x - a.x) * t }
      let y = if n.x == 0.0 { from / n.y } else { a.y + (b.y - a.y) * t }
      out.push(v2(x, y))
    }
  }
  if crossed == 2 {
    Some(out)
  } else {
    None
  }
}

///|
/// Whether two edges lie in one line or on one circle.
fn along_one(s : @values.Seg2, t : @values.Seg2) -> Bool {
  match (s, t) {
    (Line(a~, b~), Line(a=c, b=d)) => {
      guard (b - a).unit2() is Some(u) else { return false }
      [c, d].all(p => (p - a).cross2(u).abs() <= SAME)
    }
    (Arc(center=c, radius=r, ..), Arc(center=e, radius=q, ..)) =>
      c.dist2(e) <= SAME && (r - q).abs() <= SAME
    _ => false
  }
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
  let (a, b, whole) = curled_apart(a, b, union)
  let sides = [a, b].map(rs => rs.fold(init=[], (all, r) => all + edges_of(r)))
  let (ea, eb) = (at(sides, 0), at(sides, 1))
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
  // Edges that run along each other are cut at the same places, wherever another edge of either
  // side touches one of them.
  for i, s in ea {
    for j, t in eb {
      if !apart(at(ba, i), at(bb, j)) && along_one(s, t) {
        let more = at(cuts_a, i).copy()
        at(cuts_a, i).append(at(cuts_b, j))
        at(cuts_b, j).append(more)
      }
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
  if kept.is_empty() && whole.is_empty() {
    return []
  }
  nested(
    [..chained(kept, corners).map(run => rejoined(run, ea.length())), ..whole],
  )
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
  match s {
    Cubic(p1~, p2~, ..) => out.append([p1, p2])
    Conic(apex~, ..) => out.push(apex)
    Bezier(ps) => out.append(ps)
    _ => ()
  }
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
        Cubic(p0~, p1~, p2~, p3~) =>
          Cubic(p0=v(p0), p1=v(p1), p2=v(p2), p3=v(p3))
        Conic(a~, apex~, b~, w~) => Conic(a=v(a), apex=v(apex), b=v(b), w~)
        Bezier(ps) => Bezier(ps.map(v))
      }
    })
    ({ segs, } : @values.Loop2)
  }
  { outer: l(r.outer), holes: r.holes.map(l), }
}
