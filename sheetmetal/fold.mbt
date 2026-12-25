// The fold: a flat panel bent along a line drawn across it. Ported from `add_fold`, `fold_side`,
// `fold_setup`, `held_beside`, `held_before`, `plan_fold`, `plan_fold_drawn`,
// `plan_fold_outline`, `apply_fold`, `fold_panel_at` and their helpers of
// crates/doc/src/sheet_surface_features.rs, `crossings_across` and `left_along` of
// crates/doc/src/sheet_surface_convert.rs, and `fold_cap_roles` of
// crates/doc/src/sheet_face_names.rs.

///|
/// Which side of a fold's line stays where it is: the left of the way along it, seen from the
/// sheet's surface, or the right.
#derive(Eq, @debug.Debug)
pub(all) enum FoldSide {
  Left
  Right
}

///|
/// What a fold works on, whichever side stays.
priv struct FoldSetup {
  panel : Int32
  places : Array[@geom.Rigid3]
  /// The line in the panel's chart, as drawn.
  line : (@values.Vec2, @values.Vec2)
  /// Across the line to its right seen from the sheet's surface.
  across : @values.Vec2
  bend : Bend
}

///|
fn FoldSetup::place(self : FoldSetup) -> @geom.Rigid3 raise SheetError {
  at(self.places, self.panel)
}

///|
/// A piece of a panel that a fold folds: its material, its bend, where its anchors start along
/// the line, and how far along the line it and its zone reach.
priv struct FoldPiece {
  region : @values.Region2
  bend : Bend
  start : Double
  span : (Double, Double)
}

///|
/// A fold worked out before anything of the sheet changes. Panels are named by their index: a
/// piece that folds has the one it will get.
priv struct FoldPlan {
  n : @values.Vec2
  u : @values.Vec2
  s0 : Double
  width : Double
  stays : @values.Region2
  moves : Array[FoldPiece]
  cuts : Array[@values.Region2]
  anchors : Array[(Int32, Bool, Int32)]
  rips : Array[(Int32, Joint, Joint)]
  moved_cuts : Array[(Int32, Int32)]
  pockets : Array[(Int32, Int32)]
  beads : Array[(Int32, Int32)]
  loose : Array[(Int32, Int32)]
}

///|
/// A plan, why this side can't be the one that moves (the other perhaps can), or why there is no
/// fold at all.
priv enum Planned {
  Good(FoldPlan)
  Cannot(String)
  Bad(String)
}

///|
const FOLD_FIXED_APART : String = "the fold cuts its panel into more than one piece on its fixed side: not supported yet"

///|
const FOLD_ZONE_OVER_FLAT_PANEL : String = "not supported yet: a fold whose bend zone crosses a cut-out where a part folded before lies in the flat pattern"

///|
const FOLD_ROUND_MATERIAL : String = "not supported yet: a fold whose folding piece runs round another piece that bends on the same line or stays"

///|
const FOLD_FIXED_ON_FREED : String = "the fold's fixed point lies on a piece the fold frees: put it on the material that stays"

///|
const FOLD_MOULD_HALF_TURN : String = "a fold of 180° has no mould line, as its outer faces never meet: use position centerline, start or end"

///|
const FOLD_THROUGH_BEND : String = "not supported yet: a fold through a flange's bend"

///|
const ZONE_ON_JOINT : String = "the fold's bend zone reaches or crosses another joint of its panel: not supported yet"

///|
const FOLD_INTO_NEIGHBOR : String = "not supported yet: a fold across a mitred corner that turns its wall into the next one, across the rip between them"

///|
const FOLD_ONE_SIDE : String = "not supported yet: material in the fold's bend zone that only one side of the bend holds"

///|
const FOLD_UNPARTED : String = "not supported yet: a fold line that doesn't part its panel"

///|
const FOLD_NOTHING_MOVES : String = "the fold leaves nothing on its moving side"

///|
/// How far past a half turn a fold's angle may come by rounding.
const HALF_TURN_ROUNDING : Double = 1.0e-9

///|
/// How many more chords are tried in every combination.
const MOST_CHORDS_TRIED : Int32 = 16

///|
/// How far (mm) a fold's zone reaches along its line past a curved end of the outline.
const CURVE_REACH : Double = 1.0e-3

///|
fn unit_offset(p : @values.Vec2, x : @values.Vec2, k : Double) -> @values.Vec2 {
  p + x.scale(k)
}

///|
/// The outline's box: how large it is and its corners.
fn loop_box(l : @values.Loop2) -> (@values.Vec2, @values.Vec2) {
  let ps = []
  for s in l.segs {
    let (lo, hi) = seg_box(s)
    ps.push(lo)
    ps.push(hi)
  }
  box_of(ps)
}

///|
fn far_out(region : @values.Region2) -> Double {
  let (lo, hi) = loop_box(region.outer)
  let o = v2(0.0, 0.0)
  (lo.dist2(hi) + lo.dist2(o) + hi.dist2(o) + 1.0) * 4.0
}

///|
/// What of `region` lies between the lines `x . n = from` and `x . n = to`.
fn band_of(
  region : @values.Region2,
  n : @values.Vec2,
  from : Double,
  to : Double,
) -> Array[@values.Region2] raise SheetError {
  let big = far_out(region)
  let d = n.left().scale(big)
  common(
    region,
    polygon([
      n.scale(from) - d,
      n.scale(from) + d,
      n.scale(to) + d,
      n.scale(to) - d,
    ]),
  )
}

///|
/// What of `region` lies along `n` from the line `x . n = from`.
fn half_of(
  region : @values.Region2,
  n : @values.Vec2,
  from : Double,
) -> Array[@values.Region2] raise SheetError {
  let big = far_out(region)
  let o = n.scale(from)
  let d = n.left().scale(big)
  let far = n.scale(big)
  common(region, polygon([o - d, o + d, o + d + far, o - d + far]))
}

///|
/// The least and the greatest of `x . w` over a loop.
fn loop_extent(l : @values.Loop2, w : @values.Vec2) -> (Double, Double) {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for s in l.segs {
    for q in extremes(s, [w]) {
      lo = fmin(lo, q.dot2(w))
      hi = fmax(hi, q.dot2(w))
    }
  }
  (lo, hi)
}

///|
fn extent_of(r : @values.Region2, w : @values.Vec2) -> (Double, Double) {
  loop_extent(r.outer, w)
}

///|
/// Where a region's outline crosses the line from `p` along `u`, as lengths along it, in order.
fn crossings_across(
  r : @values.Region2,
  p : @values.Vec2,
  u : @values.Vec2,
) -> Array[Double] raise SheetError {
  let n = u.left()
  let side = (q : @values.Vec2) => (q - p).dot2(n)
  let out = []
  let loops = [r.outer]
  loops.append(r.holes)
  for l in loops {
    for i, s in l.segs {
      let end = at(l.segs, (i + 1) % l.segs.length()).start()
      match s {
        Line(a~, ..) => {
          let (sa, sb) = (side(a), side(end))
          if (sa > 0.0) != (sb > 0.0) {
            out.push((unit_offset(a, end - a, sa / (sa - sb)) - p).dot2(u))
          }
        }
        Arc(center~, radius~, start~, sweep~) => {
          let toward = @det.atan2(n.y, n.x)
          let lo = fmin(start, start + sweep)
          let hi = fmax(start, start + sweep)
          let stops = [0.0]
          let mut turn = toward + PI * ((lo - toward) / PI).ceil()
          while turn < hi {
            if turn > lo {
              stops.push((turn - start) / sweep)
            }
            turn += PI
          }
          stops.push(1.0)
          stops.sort()
          let spot = (t : Double) => {
            if t <= 0.0 {
              s.start()
            } else if t >= 1.0 {
              end
            } else {
              let (sin, cos) = @det.sin_cos(start + sweep * t)
              center + v2(cos, sin).scale(radius)
            }
          }
          let h = side(center)
          let half = fmax(radius * radius - h * h, 0.0).sqrt()
          for k in 1..<stops.length() {
            let (t0, t1) = (stops[k - 1], stops[k])
            if (side(spot(t0)) > 0.0) != (side(spot(t1)) > 0.0) {
              let (sin, cos) = @det.sin_cos(start + sweep * 0.5 * (t0 + t1))
              let way = if v2(cos, sin).dot2(u) < 0.0 { -1.0 } else { 1.0 }
              out.push((center - p).dot2(u) + way * half)
            }
          }
        }
        _ => {
          // a crossing at an end is told as for a line, by the ends' sides
          let from = s.start()
          let mut odd = (side(from) > 0.0) != (side(end) > 0.0)
          for q in curve_on_line(s, p, u) {
            if q.dist2(from) > SAME && q.dist2(end) > SAME {
              out.push((q - p).dot2(u))
              odd = !odd
            }
          }
          if odd {
            let q = if side(from).abs() <= side(end).abs() { from } else { end }
            out.push((q - p).dot2(u))
          }
        }
      }
    }
  }
  out.sort()
  out
}

///|
fn extent_across(
  r : @values.Region2,
  p : @values.Vec2,
  u : @values.Vec2,
) -> (Double, Double)? raise SheetError {
  let all = crossings_across(r, p, u)
  match (all.get(0), all.last()) {
    (Some(lo), Some(hi)) => Some((lo, hi))
    _ => None
  }
}

///|
/// The stretches of an anchor, `length` long, that none of `cuts` takes.
fn left_along(
  an : Anchor,
  length : Double,
  cuts : Array[@values.Region2],
  tol : Double,
) -> Array[(Double, Double)] raise SheetError {
  let mut left = [(0.0, length)]
  for c in cuts {
    let inside = crossings_across(c, an.origin, an.dir)
    for k in 0..<(inside.length() / 2) {
      let (lo, hi) = (inside[2 * k], inside[2 * k + 1])
      let next = []
      for s in left {
        for x in [(s.0, fmin(s.1, lo)), (fmax(s.0, hi), s.1)] {
          if x.1 - x.0 > tol {
            next.push(x)
          }
        }
      }
      left = next
    }
  }
  left
}

///|
/// Where a fold's bend zone starts across its line, the line at `l` along `n`.
fn zone_start(
  position : String,
  l : Double,
  n : @values.Vec2,
  ba : Double,
  bend : Bend,
  t : Double,
  region : @values.Region2,
) -> Double? raise SheetError {
  match position {
    "centerline" | "center" | "centre" => Some(l - ba / 2.0)
    "start" => Some(l)
    "end" => Some(l - ba)
    "mould" | "mold" => {
      guard bend.angle < PI - 1.0e-6 else {
        raise Refused(FOLD_MOULD_HALF_TURN)
      }
      let back = (bend.radius + t) * @det.tan(bend.angle / 2.0)
      if l - back < extent_of(region, n).0 - fmax(fmax(ba, t) * 1.0e-6, 1.0e-9) {
        raise Refused(
          "at its mould line the fold's bend starts \{decimals(back, 3)} mm from the line, past the panel's edge on the side that stays: use position centerline, start or end",
        )
      }
      Some(l - back)
    }
    _ => None
  }
}

///|
/// Where the straight edges of `loops` run along the line `x . n = level`: their stretches
/// along `u`.
fn edges_on(
  loops : Array[@values.Loop2],
  n : @values.Vec2,
  u : @values.Vec2,
  level : Double,
  tol : Double,
) -> Array[(Double, Double)] {
  let out = []
  for l in loops {
    for s in l.segs {
      if s is Line(a~, b~) &&
        (a.dot2(n) - level).abs() <= tol &&
        (b.dot2(n) - level).abs() <= tol &&
        a.dist2(b) > tol {
        out.push((fmin(a.dot2(u), b.dot2(u)), fmax(a.dot2(u), b.dot2(u))))
      }
    }
  }
  out
}

///|
fn stretches_meet(
  a : Array[(Double, Double)],
  b : Array[(Double, Double)],
  tol : Double,
) -> Bool {
  a.any(x => b.any(y => fmin(x.1, y.1) - fmax(x.0, y.0) > tol))
}

///|
fn all_loops(r : @values.Region2) -> Array[@values.Loop2] {
  let out = [r.outer]
  out.append(r.holes)
  out
}

///|
/// Whether a region reaches its ends along `u` only on curves.
fn curved_ends(
  r : @values.Region2,
  u : @values.Vec2,
  lo : Double,
  hi : Double,
  tol : Double,
) -> (Bool, Bool) {
  let straight = (x : Double) => {
    all_loops(r).any(l => {
      l.segs.any(s => {
        s is Line(a~, b~) &&
        ((a.dot2(u) - x).abs() <= tol || (b.dot2(u) - x).abs() <= tol)
      })
    })
  }
  (!straight(lo), !straight(hi))
}

///|
/// Where two edges of an outline meet at a corner.
fn outline_corners(l : @values.Loop2) -> Array[@values.Vec2] raise SheetError {
  let out = []
  let n = l.segs.length()
  for i, next in l.segs {
    let prev = at(l.segs, (i + n - 1) % n)
    let (t0, t1) = (prev.end_tangent(), next.start_tangent())
    if t0.cross2(t1).abs() > 1.0e-6 || t0.dot2(t1) < 0.0 {
      out.push(next.start())
    }
  }
  out
}

///|
/// Whether the straight run `a`-`b` lies along a straight edge of a region.
fn runs_along(r : @values.Region2, a : @values.Vec2, b : @values.Vec2) -> Bool {
  let mid = a.lerp2(b, 0.5)
  all_loops(r).any(l => {
    l.segs.any(s => {
      guard s is Line(a=p, b=q) else { return false }
      let len = p.dist2(q)
      if !(len > 0.0) {
        return false
      }
      let d = q - p
      let off = (x : @values.Vec2) => d.cross2(x - p).abs() / len
      let along = (mid - p).dot2(d) / len
      off(a) <= ON_LAP &&
      off(b) <= ON_LAP &&
      along >= -ON_LAP &&
      along <= len + ON_LAP
    })
  })
}

///|
/// The corners of the convex hull of `pts`, as indices into it, in increasing order.
fn hull_corners(pts : Array[@values.Vec2]) -> Array[Int32] raise SheetError {
  let order = Array::makei(pts.length(), i => i)
  let key = (i : Int32) => pts.get(i).unwrap_or(v2(0.0, 0.0))
  stable_sort(order, (i, j) => {
    let c = key(i).x.compare(key(j).x)
    if c != 0 {
      c
    } else {
      key(i).y.compare(key(j).y)
    }
  })
  let hull : Array[Int32] = []
  let turns_left = (i : Int32) => {
    let n = hull.length()
    if n < 2 {
      return true
    }
    let (o, a) = (key(hull[n - 2]), key(hull[n - 1]))
    (a - o).cross2(key(i) - o) > 0.0
  }
  for i in order {
    while hull.length() >= 2 && !turns_left(i) {
      ignore(hull.pop())
    }
    hull.push(i)
  }
  let lower = hull.length() + 1
  for k in 1..<order.length() {
    let i = at(order, order.length() - 1 - k)
    while hull.length() >= lower && !turns_left(i) {
      ignore(hull.pop())
    }
    hull.push(i)
  }
  ignore(hull.pop())
  hull.sort()
  hull.dedup()
  hull
}

///|
/// The outline without the notches that reach into the zone between `s0` and `s0 + ba` along
/// `n`, each closed by the straight line across its mouth, and those notches.
fn notches_across(
  outline : @values.Loop2,
  n : @values.Vec2,
  s0 : Double,
  ba : Double,
) -> (@values.Loop2, Array[@values.Loop2])? raise SheetError {
  let on_line = 1.0e-6
  let m = outline.segs.length()
  if m < 3 || m > 100000 || !s0.is_finite() || !(ba > 0.0) {
    return None
  }
  let outline = outline.ccw()
  let corners = hull_corners(outline.segs.map(s => s.start()))
  guard corners.get(0) is Some(first) else { return None }
  let segs = []
  for k in 0..<m {
    segs.push(at(outline.segs, (first + k) % m))
  }
  let ends = corners.map(c => c - first)
  ends.push(m)
  let in_zone = (s : @values.Seg2) => {
    let (lo, hi) = loop_extent({ segs: [s], }, n)
    hi > s0 + on_line && lo < s0 + ba - on_line
  }
  let closed : Array[@values.Seg2] = []
  let found = []
  for k in 1..<ends.length() {
    let (i, j) = (ends[k - 1], ends[k])
    let p = at(segs, i).start()
    let q = at(segs, j % m).start()
    guard (q - p).unit2() is Some(along) else {
      for x in i..<j {
        closed.push(at(segs, x))
      }
      continue
    }
    let inside = (v : @values.Vec2) => along.cross2(v - p)
    let on_edge = (s : @values.Seg2) => {
      s is Line(..) &&
      inside(s.start()).abs() <= on_line &&
      inside(s.end()).abs() <= on_line
    }
    let mut run : Array[@values.Seg2] = []
    for x in i..<j {
      let s = at(segs, x)
      run.push(s)
      if x + 1 < j && inside(s.end()).abs() > on_line {
        continue
      }
      let notch = run
      run = []
      let mouth0 = at(notch, 0).start()
      let mouth1 = at(notch, notch.length() - 1).end()
      if notch.all(on_edge) ||
        mouth0.dist2(mouth1) <= on_line ||
        !notch.any(in_zone) {
        closed.append(notch)
        continue
      }
      if notch.any(s => {
          extremes(s, [along.left()]).any(v => inside(v) < -on_line)
        }) {
        return None
      }
      closed.push(Line(a=mouth0, b=mouth1))
      notch.push(Line(a=mouth1, b=mouth0))
      let l : @values.Loop2 = { segs: notch, }
      if l.signed_area() >= 0.0 {
        return None
      }
      found.push(l.run_back())
    }
  }
  if found.is_empty() {
    None
  } else {
    Some(({ segs: closed, }, found))
  }
}

///|
/// Where the second panel of a bend lies in the chart of its first, folded.
fn step_across(j : Joint, bend : Bend, rule : Rule) -> @geom.Rigid3 {
  // the bend turns its second panel about the first
  let o = lifted(j.a.origin, 0.0)
  let x = lifted(j.a.dir, 0.0)
  let y = v3(0.0, 0.0, 1.0)
  let z = lifted(-j.a.dir.left(), 0.0)
  let turn = if bend.toward { 1.0 } else { -1.0 }
  let (sin, cos) = @det.sin_cos(bend.angle)
  let into = z.scale(cos) + y.scale(sin * turn)
  let up = y.scale(cos) - z.scale(sin * turn)
  let w = bend.wrap(rule, bend.angle, 0.0)
  let foot = o + y.scale(w.x) + z.scale(w.y) - into.scale(bend.setback(rule))
  // the second chart's axes: its anchor runs along x, its material on the anchor's right
  let bd = j.b.dir
  let left = -into
  let cx = x.scale(bd.x) - left.scale(bd.y)
  let cy = x.scale(bd.y) + left.scale(bd.x)
  let shift = foot - cx.scale(j.b.origin.x) - cy.scale(j.b.origin.y)
  { x: cx, y: cy, z: up, shift, }
}

///|
/// A fold's bend in space: where a point of the flat, in its first panel's chart, goes.
priv struct Folded {
  joint : Joint
  bend : Bend
  rule : Rule
  at : @geom.Rigid3
}

///|
fn Folded::wrapped(self : Folded, p : @values.Vec2) -> (Double, Double) {
  let v = p - self.joint.a.origin
  let dir = self.joint.a.dir
  (
    v.dot2(dir),
    -v.dot2(dir.left()) / self.bend.allowance(self.rule) * self.bend.angle,
  )
}

///|
fn Folded::point(
  self : Folded,
  along : Double,
  phi : Double,
  depth : Double,
) -> @values.Vec3 {
  let w = self.bend.wrap(self.rule, phi, depth)
  let dir = self.joint.a.dir
  self.at.point(
    lifted(self.joint.a.origin + dir.scale(along) - dir.left().scale(w.y), w.x),
  )
}

///|
/// The greatest of the linear `f` over a straight edge of the flat of a bend, folded.
fn Folded::greatest(
  self : Folded,
  f : (@values.Vec3) -> Double,
  p : @values.Vec2,
  q : @values.Vec2,
  depth : Double,
) -> Double {
  let g = (along : Double, phi : Double) => f(self.point(along, phi, depth))
  let f0 = g(0.0, 0.0)
  let f_half = g(0.0, PI / 2.0)
  let f_pi = g(0.0, PI)
  let k = (f0 + f_pi) / 2.0
  let a = (f0 - f_pi) / 2.0
  let b = f_half - k
  let c = g(1.0, 0.0) - f0
  let (l0, p0) = self.wrapped(p)
  let (l1, p1) = self.wrapped(q)
  let value = (s : Double) => {
    let along = l0 + (l1 - l0) * s
    let phi = p0 + (p1 - p0) * s
    let (sin, cos) = @det.sin_cos(phi)
    k + c * along + a * cos + b * sin
  }
  let mut most = fmax(value(0.0), value(1.0))
  let (dl, dp, m) = (l1 - l0, p1 - p0, @det.hypot(a, b))
  if dp.abs() > 0.0 && m > 0.0 {
    let r = -c * dl / (dp * m)
    if r.abs() <= 1.0 {
      let delta = @det.atan2(a, b)
      for root in [@det.acos(r), -@det.acos(r)] {
        for turns in [-2.0, -1.0, 0.0, 1.0, 2.0] {
          let s = (root - delta + turns * TAU - p0) / dp
          if s > 0.0 && s < 1.0 {
            most = fmax(most, value(s))
          }
        }
      }
    }
  }
  most
}

///|
fn straight_edges(r : @values.Region2) -> Array[(@values.Vec2, @values.Vec2)]? {
  let out = []
  for s in r.outer.segs {
    guard s is Line(a~, b~) else { return None }
    out.push((a, b))
  }
  Some(out)
}

///|
/// Whether what a fold turns keeps clear of the panel beyond a rip the fold parts. False too
/// where an edge isn't straight, so that it can't be told.
fn keeps_clear(
  zone : Array[@values.Region2],
  piece : @values.Region2,
  bent : Folded,
  moved : @geom.Rigid3,
  here : @geom.Rigid3,
  other : @values.Region2,
  there : @geom.Rigid3,
) -> Bool {
  let t = bent.rule.thickness
  let back = there.inverse()
  let past = (x : @values.Vec3) => back.point(x).z
  let mut most = @double.neg_infinity
  guard straight_edges(piece) is Some(edges) else { return false }
  for e in edges {
    for depth in [0.0, t] {
      most = fmax(most, past(moved.point(lifted(e.0, depth))))
    }
  }
  for r in zone {
    guard straight_edges(r) is Some(edges) else { return false }
    for e in edges {
      for depth in [0.0, t] {
        most = fmax(most, bent.greatest(past, e.0, e.1, depth))
      }
    }
  }
  if most <= 0.0 {
    return true
  }
  if !bent.bend.toward {
    return false
  }
  let up = here.inverse()
  guard straight_edges(other) is Some(edges) else { return false }
  edges.all(e => {
    [0.0, t].all(d => up.point(there.point(lifted(e.0, d))).z <= 0.0)
  })
}

///|
/// A rip a fold's zone crosses, parted where the zone's lines cross it: its stretch on the side
/// that stays, the one on the panel `folds`, what the rip's cut takes from the zone, and the
/// panel's cut edge there. None where the rip has an end in the zone or runs nearly along it.
fn part_rip(
  joint : Joint,
  rip : Rip,
  on_a : Bool,
  folds : Int32,
  n : @values.Vec2,
  s0 : Double,
  ba : Double,
  t : Double,
  tol : Double,
) -> (Joint, Joint, @values.Region2?, (@values.Vec2, @values.Vec2))? {
  let ((e0, e1), (o0, o1)) = if on_a { (rip.a, rip.b) } else { (rip.b, rip.a) }
  let (ca, cb) = rip.lap.cuts(rip.turn, t)
  let c = if on_a { ca } else { cb }
  let side = (q : @values.Vec2) => q.dot2(n) - s0
  let (se0, se1) = (side(e0), side(e1))
  guard (e1 - e0).unit2() is Some(dir) else { return None }
  if !(fmin(se0, se1) < -tol && fmax(se0, se1) > ba + tol) ||
    dir.dot2(n).abs() < 0.5 {
    return None
  }
  let level = (x : Double) => (x - se0) / (se1 - se0)
  let (tn, tf) = (level(0.0), level(ba))
  let (pn, pf, qf) = (e0.lerp2(e1, tn), e0.lerp2(e1, tf), o0.lerp2(o1, tf))
  let (stay, fold) = if se0 < se1 {
    (((e0, pn), (o0, qf)), ((pf, e1), (qf, o1)))
  } else {
    (((pn, e1), (qf, o1)), ((e0, pf), (o0, qf)))
  }
  let part = (
    x : ((@values.Vec2, @values.Vec2), (@values.Vec2, @values.Vec2)),
    panel : Int32?,
  ) => {
    let (ea, eb) = if on_a { x } else { (x.1, x.0) }
    let mut a : Anchor = { ..joint.a, origin: ea.0, }
    let mut b : Anchor = { ..joint.b, origin: eb.0, }
    if panel is Some(p) {
      if on_a {
        a = { ..a, panel: p, }
      } else {
        b = { ..b, panel: p, }
      }
    }
    ({ a, b, kind: Ripped({ ..rip, a: ea, b: eb, }), } : Joint)
  }
  let into = if on_a { dir.left() } else { -dir.left() }
  let from = e0 + into.scale(c)
  let lap = if c > 1.0e-9 {
    let x = (l : Double) => from + dir.scale((l - side(from)) / dir.dot2(n))
    Some(polygon([pn, pf, x(ba), x(0.0)]))
  } else {
    None
  }
  Some((part(stay, None), part(fold, Some(folds)), lap, (from, into)))
}

///|
/// Whether the line from `a` to `b` lies on a flat panel of the sheet, crossing its material.
pub fn Sheet::takes_fold(
  self : Sheet,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Bool raise SheetError {
  if a == b {
    return false
  }
  self.panels_under(a, b).any(x => x.3)
}

///|
/// Which side of the line from `a` to `b` stays where it is when the sheet is folded there: the
/// one `fixed` lies on, else the one a fold decides on (`fold_side` of
/// crates/doc/src/sheet_surface.rs). A jog asks with `position` "start".
pub fn Sheet::side_kept(
  self : Sheet,
  a : @values.Vec3,
  b : @values.Vec3,
  angle~ : Double,
  radius~ : Double,
  position~ : String,
  flip~ : Bool = false,
  fixed? : @values.Vec3,
  as_before~ : Bool = false,
  pockets~ : Array[Footprint] = [],
) -> FoldSide raise SheetError {
  guard angle.is_finite() &&
    radius.is_finite() &&
    a.is_finite() &&
    b.is_finite() else {
    raise Broken("a fold's length that is no number")
  }
  self.fold_side_of(
    self.fold_setup(a, b, angle, radius, flip),
    position,
    fixed,
    as_before,
    pockets,
  )
}

///|
/// Whether a point lies on the material of a flat panel, or within `near` of it (`touches`).
pub fn Sheet::touches(
  self : Sheet,
  p : @values.Vec3,
  near : Double,
) -> Bool raise SheetError {
  for i, place in self.places() {
    let q = place.inverse().point(p)
    if !(q.z >= -near && q.z <= self.rule.thickness + near) {
      continue
    }
    let q = v2(q.x, q.y)
    let region = at(self.panels, i).region
    if region.holds(q) ||
      [region.outer, ..region.holes].any(ring => {
        ring.segs.any(s => {
          s.point_at(fmin(fmax(s.closest_param(q), 0.0), 1.0)).dist2(q) <= near
        })
      }) {
      return true
    }
  }
  false
}

///|
/// The panels in whose plane the line lies, on either face, and across whose material it runs:
/// the panel, the line in its chart, and whether the stretch drawn meets the panel's.
fn Sheet::panels_under(
  self : Sheet,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Array[(Int32, (@values.Vec2, @values.Vec2), @values.Vec2, Bool)] raise SheetError {
  let t = self.rule.thickness
  let on_face = (z : Double) => z.abs() < 1.0e-4 || (z - t).abs() < 1.0e-4
  let out = []
  for i, place in self.places() {
    let back = place.inverse()
    let (qa, qb) = (back.point(a), back.point(b))
    if !(on_face(qa.z) && on_face(qb.z) && (qa.z - qb.z).abs() < 1.0e-4) {
      continue
    }
    let (a2, b2) = (v2(qa.x, qa.y), v2(qb.x, qb.y))
    guard (b2 - a2).unit2() is Some(d) else {
      raise Refused("the fold line has no length")
    }
    if extent_across(at(self.panels, i).region, a2, d) is Some((lo, hi)) {
      let across = hi >= -1.0e-9 && lo <= a2.dist2(b2) + 1.0e-9
      out.push((i, (a2, b2), d, across))
    }
  }
  out
}

///|
fn Sheet::fold_setup(
  self : Sheet,
  a : @values.Vec3,
  b : @values.Vec3,
  angle : Double,
  radius : Double,
  flip : Bool,
) -> FoldSetup raise SheetError {
  guard angle > 1.0e-6 && angle <= PI + HALF_TURN_ROUNDING else {
    raise Refused("the fold angle must be more than 0° and at most 180°")
  }
  let angle = fmin(angle, PI)
  guard radius >= 0.0 else {
    raise Refused("the bend radius must not be negative")
  }
  guard radius != 0.0 else { raise Refused(KNIFE_EDGE) }
  let mut found = self.panels_under(a, b)
  if found.length() > 1 {
    found = found.filter(x => x.3)
  }
  guard !found.is_empty() else {
    raise Refused("the fold line must lie on a flat face of the sheet")
  }
  guard found.length() == 1 else {
    raise Refused(
      "not supported yet: a fold line drawn across more than one panel",
    )
  }
  let (panel, line, d, _) = at(found, 0)
  {
    panel,
    places: self.places(),
    line,
    across: d.left(),
    bend: {
      angle,
      radius,
      toward: flip,
      datum: AtTangents,
      length: 0.0,
      near: (0.0, 0.0),
      far: (0.0, 0.0),
      relief: (Bare, Bare),
      k_factor: None,
      keeps: [],
    },
  }
}

///|
/// How much of the sheet lies on either side of a fold's line, along `across` first: the
/// panel's own material there and every panel that hangs from it there.
fn Sheet::held_beside(
  self : Sheet,
  f : FoldSetup,
  from : Double,
  as_before : Bool,
) -> (Double, Double) raise SheetError {
  let n = f.across
  let flat = self.settle().0.flat()
  let joined = [1.0, -1.0].map(sign => {
    let queue = []
    for j in self.joints {
      guard j.kind is Bent(bend) else { continue }
      for x in [(j.a, j.b.panel), (j.b, j.a.panel)] {
        let mid = x.0.point(bend.length / 2.0)
        if x.0.panel == f.panel &&
          x.1 != f.panel &&
          sign * (mid.dot2(n) - from) > 0.0 {
          queue.push(x.1)
        }
      }
    }
    self.beyond_joints(queue, f.panel)
  })
  let region = at(self.panels, f.panel).region
  let (ahead, behind) = (at(joined, 0), at(joined, 1))
  if as_before {
    let outline : @values.Region2 = { outer: region.outer, holes: [], }
    let own = (
      area_of(half_of(outline, n, from)),
      area_of(half_of(outline, -n, -from)),
    )
    if f.panel == 0 {
      return own
    }
    return match (ahead.contains(0), behind.contains(0)) {
      (true, false) => (1.0, 0.0)
      (false, true) => (0.0, 1.0)
      _ => own
    }
  }
  let own = match
    (beyond_line(region.outer, n, from), beyond_line(region.outer, -n, -from)) {
    (Some(a), Some(b)) if region.holes.is_empty() =>
      (polygon(a).area(), polygon(b).area())
    _ => {
      let one = area_of(half_of(region, n, from))
      let other = area_of(half_of(region, -n, -from))
      // Subtracted twice, halves that are equal are so but for rounding.
      if nearly_equal(one, other) {
        (one, one)
      } else {
        (one, other)
      }
    }
  }
  let beyond = (ps : Array[Int32]) => {
    ps.fold(init=0.0, (sum : Double, p) => sum + at(flat.panels, p).area())
  }
  (own.0 + beyond(ahead), own.1 + beyond(behind))
}

///|
/// What a fold says where rounding decides which side of its line stays.
const ALIKE_SIDES : String = "the sheet is the same size on both sides of the line to within rounding: which side stays in place can differ from SolidCraft; choose it with a fixed point"

///|
/// The note of a fold no fixed point or saved side decides, where its line halves the sheet and
/// the last digit of the halves isn't known: it is where the line lies along an axis of a panel
/// alone, between edges square to it.
fn Sheet::side_notes(
  self : Sheet,
  f : FoldSetup,
  fixed : @values.Vec3?,
  stays : FoldSide?,
  as_before : Bool,
) -> Array[String] raise SheetError {
  if !(fixed is None && stays is None) {
    return []
  }
  let n = f.across
  let from = f.line.0.dot2(n)
  let (along, against) = self.held_beside(f, from, as_before)
  let region = at(self.panels, f.panel).region
  let known = self.panels.length() == 1 &&
    region.holes.is_empty() &&
    (n.x == 0.0 || n.y == 0.0) &&
    region.outer.segs.all(s => {
      let (p, q) = (s.start(), s.end())
      let square = if n.x == 0.0 { p.x == q.x } else { p.y == q.y }
      s is Line(..) && (square || (p.dot2(n) - from) * (q.dot2(n) - from) > 0.0)
    })
  if known || !(along == against || nearly_equal(along, against)) {
    []
  } else {
    [ALIKE_SIDES]
  }
}

///|
/// The panels bends join to those of `queue`, them included, never through `not`.
fn Sheet::beyond_joints(
  self : Sheet,
  queue : Array[Int32],
  not_ : Int32,
) -> Array[Int32] {
  let out : Array[Int32] = []
  while queue.pop() is Some(p) {
    if p == not_ || out.contains(p) {
      continue
    }
    out.push(p)
    for j in self.joints {
      guard j.kind is Bent(_) else { continue }
      if j.a.panel == p {
        queue.push(j.b.panel)
      } else if j.b.panel == p {
        queue.push(j.a.panel)
      }
    }
  }
  out.sort()
  out
}

///|
/// Which side of the line stays, decided once, when a fold is made: the one `fixed` lies on, else
/// the one with more of the sheet; where that would fall apart, the other.
fn Sheet::fold_side_of(
  self : Sheet,
  f : FoldSetup,
  position : String,
  fixed : @values.Vec3?,
  as_before : Bool,
  pockets : Array[Footprint],
) -> FoldSide raise SheetError {
  let from = f.line.0.dot2(f.across)
  let fixed = match fixed {
    Some(p) => {
      let q = f.place().inverse().point(p)
      Some(v2(q.x, q.y))
    }
    None => None
  }
  let moves_across = match fixed {
    Some(q) => q.dot2(f.across) < from
    None => {
      let (along, against) = self.held_beside(f, from, as_before)
      along <= against
    }
  }
  let n = if moves_across { f.across } else { -f.across }
  let turns = (plan : FoldPlan, q : @values.Vec2) => {
    let s = q.dot2(plan.n) - plan.s0
    plan.moves.any(m => {
      let t = q.dot2(plan.u) - m.start
      m.region.holds(q) ||
      (
        s > -1.0e-9 &&
        s < plan.width + 1.0e-9 &&
        t > -1.0e-9 &&
        t < m.bend.length + 1.0e-9
      )
    })
  }
  let way = match self.plan_fold(f, n, position, pockets) {
    Good(_) => n
    Bad(why) => raise Refused(why)
    Cannot(why) =>
      match self.plan_fold(f, -n, position, pockets) {
        Good(plan) if !(fixed is Some(q) && turns(plan, q)) => -n
        Good(_) => raise Refused(FOLD_FIXED_ON_FREED)
        Bad(why) => raise Refused(why)
        Cannot(_) => raise Refused(why)
      }
  }
  if way.dot2(f.across) > 0.0 {
    Left
  } else {
    Right
  }
}

///|
fn Sheet::plan_fold(
  self : Sheet,
  f : FoldSetup,
  n : @values.Vec2,
  position : String,
  pockets : Array[Footprint],
) -> Planned raise SheetError {
  let region = at(self.panels, f.panel).region
  let planned = self.plan_drawn(f, region, n, position, pockets)
  guard planned is Bad(why) && why.has_prefix(FOLD_ROUND_MATERIAL) else {
    return planned
  }
  // a round-ended notch joins the zone while parting the material beyond it: close its mouth
  // for the panel, and cut it from the flat
  let t = self.rule.thickness
  let ba = f.bend.allowance(self.rule)
  guard zone_start(position, f.line.0.dot2(n), n, ba, f.bend, t, region)
    is Some(s0) else {
    return planned
  }
  guard notches_across(region.outer, n, s0, ba) is Some((outer, notches)) else {
    return planned
  }
  let parts = band_of({ outer: region.outer, holes: [], }, n, s0, s0 + ba)
  let u = n.left()
  let (a, b) = (f.line.0.dot2(u), f.line.1.dot2(u))
  if parts.length() > 1 &&
    parts.any(p => {
      let (lo, hi) = extent_of(p, u)
      fmin(hi, fmax(a, b)) - fmax(lo, fmin(a, b)) <= 1.0e-6
    }) {
    return planned
  }
  match
    self.plan_outline(
      f,
      { outer, holes: region.holes, },
      f.line,
      n,
      position,
      pockets,
    ) {
    Good(plan) => {
      let cuts = plan.cuts.copy()
      for l in notches {
        cuts.push({ outer: l, holes: [], })
      }
      Good({ ..plan, cuts, })
    }
    Cannot(_) => planned
    Bad(why) => Bad(why)
  }
}

///|
/// The fold planned for the line as drawn, or where that can't be made, pulled in from each end by
/// a hair.
fn Sheet::plan_drawn(
  self : Sheet,
  f : FoldSetup,
  region : @values.Region2,
  n : @values.Vec2,
  position : String,
  pockets : Array[Footprint],
) -> Planned raise SheetError {
  let planned = self.plan_outline(f, region, f.line, n, position, pockets)
  if planned is Good(_) {
    return planned
  }
  let ba = f.bend.allowance(self.rule)
  let hair = fmax(fmax(ba, self.rule.thickness) * 1.0e-4, 1.0e-6)
  let length = f.line.0.dist2(f.line.1)
  if length > 4.0 * hair {
    let d = (f.line.1 - f.line.0).scale(hair / length)
    let inner = (f.line.0 + d, f.line.1 - d)
    let pulled = self.plan_outline(f, region, inner, n, position, pockets)
    if pulled is Good(_) {
      return pulled
    }
  }
  planned
}

///|
/// `plan_fold_outline`: its refusals are values, for the plans tried after them.
fn Sheet::plan_outline(
  self : Sheet,
  f : FoldSetup,
  region : @values.Region2,
  line : (@values.Vec2, @values.Vec2),
  n : @values.Vec2,
  position : String,
  pockets : Array[Footprint],
) -> Planned raise SheetError {
  self.plan_within(f, region, line, n, position, pockets) catch {
    Refused(why) => Bad(why)
    e => raise e
  }
}

///|
/// Where a pocket or a countersink of a panel reaches in the panel's chart: its points, how far
/// along any way; and what the original calls it.
pub(all) struct Footprint {
  panel : Int32
  edges : Array[@values.Seg2]
  what : String
}
