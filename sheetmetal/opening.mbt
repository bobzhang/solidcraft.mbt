// Walls round an opening of a panel, cut on the diagonal where two meet at its corners, as their
// flat needs. Ported from `cut_opening_corners` of crates/doc/src/sheet_surface_convert.rs and
// crates/feature-sheet-metal/src/flat/slit.rs.

///|
/// The least sine of the angle between two lines that cross.
const IN_LINE : Double = 1.0e-9

///|
/// The least sine of half a corner's angle a slit is reckoned with.
const MIN_HALF_SINE : Double = 1.0e-3

///|
/// The slit that parts two walls at an inside corner of `r`, whose edges run from `corner` to `a`
/// and `b`: along the corner's bisector into the panel, `gap` wide and as much wider as takes up
/// `spread`, reaching `depth` square to either edge. Its four corners in turn; none where the
/// panel's material fills the angle or there is no corner.
fn inside_corner_slit(
  r : @values.Region2,
  corner : @values.Vec2,
  a : @values.Vec2,
  b : @values.Vec2,
  gap~ : Double,
  spread~ : Double,
  depth~ : Double,
) -> Array[@values.Vec2]? {
  guard gap > 0.0 &&
    gap.is_finite() &&
    depth >= 0.0 &&
    depth.is_finite() &&
    spread.is_finite() &&
    (a - corner).unit2() is Some(u) &&
    (b - corner).unit2() is Some(w) &&
    u.cross2(w).abs() > IN_LINE &&
    (u + w).unit2() is Some(between) else {
    return None
  }
  // just inside the angle, a millionth of the shorter edge in from the corner
  let probe = corner +
    between.scale(fmin(corner.dist2(a), corner.dist2(b)) * 1.0e-6)
  if r.holds(probe) {
    return None
  }
  let into = -between
  let sin = fmax(u.dist2(w) / 2.0, MIN_HALF_SINE)
  let cos = u.dist2(-w) / 2.0
  let wide = gap + 2.0 * fmax(spread, 0.0) * cos
  let long = depth / sin + gap
  let clear = wide / 2.0 * cos / sin + gap
  let side = into.left().scale(wide / 2.0)
  Some([
    corner - into.scale(clear) - side,
    corner + into.scale(long) - side,
    corner + into.scale(long) + side,
    corner - into.scale(clear) + side,
  ])
}

///|
/// A corner of a panel's opening two walls stand at.
priv struct OpeningCorner {
  corner : @values.Vec2
  slit : Array[@values.Vec2]
  /// For each wall, whether the corner lies at its line's end, else at its origin.
  at_end : (Bool, Bool)
  /// Where the walls stand apart: the square of the panel between their ends, and how far short
  /// of the corner each line stops.
  apart : (Array[@values.Vec2], (Double, Double))?
}

///|
/// How much wider and how deep the slit between two walls is.
fn slit_size(rule : Rule, a : Bend, b : Bend) -> (Double, Double) {
  let t = rule.thickness
  let out = (x : Bend) => x.allowance(rule) - 2.0 * x.setback(rule)
  (fmax(fmax(0.0, out(a)), out(b)), fmax(a.setback(rule), b.setback(rule)) + t)
}

///|
/// Where the lines of two walls end at one point, a corner the panel doesn't fill.
fn opening_corner(
  r : @values.Region2,
  a : (Anchor, Bend),
  b : (Anchor, Bend),
  rule : Rule,
  near : Double,
) -> OpeningCorner? {
  let ends = (x : (Anchor, Bend)) => {
    let far = x.0.point(x.1.length)
    [(x.0.origin, far, false), (far, x.0.origin, true)]
  }
  for p in ends(a) {
    for q in ends(b) {
      if p.0.dist2(q.0) <= near {
        let (spread, depth) = slit_size(rule, a.1, b.1)
        return inside_corner_slit(
          r,
          p.0,
          p.1,
          q.1,
          gap=rule.gap,
          spread~,
          depth~,
        ).map(slit => { corner: p.0, slit, at_end: (p.2, q.2), apart: None, })
      }
    }
  }
  None
}

///|
/// Where two walls stand apart at a corner of the opening, each ending on the other's inner face:
/// their lines stop short of the corner by no more than the sheet's thickness, and the panel
/// fills the square between their ends.
fn opening_corner_apart(
  r : @values.Region2,
  a : (Anchor, Bend),
  b : (Anchor, Bend),
  rule : Rule,
  near : Double,
) -> OpeningCorner? {
  let den = a.0.dir.cross2(b.0.dir)
  if den.abs() <= IN_LINE {
    return None
  }
  let from = b.0.origin - a.0.origin
  let (s, u) = (from.cross2(b.0.dir) / den, from.cross2(a.0.dir) / den)
  let corner = a.0.point(s)
  let ends = (x : (Anchor, Bend), at : Double) => {
    let far = x.0.point(x.1.length)
    if at < 0.0 {
      (x.0.origin, far, false, -at)
    } else {
      (far, x.0.origin, true, at - x.1.length)
    }
  }
  let (next_a, far_a, end_a, short_a) = ends(a, s)
  let (next_b, far_b, end_b, short_b) = ends(b, u)
  let short = (x : Double) => x > near && x <= rule.thickness + near
  guard short(short_a) && short(short_b) else { return None }
  let far = next_a + (next_b - corner)
  let square = [corner, next_a, far, next_b]
  guard r.holds(corner.lerp2(far, 0.5)) else { return None }
  let closes = (end : @values.Vec2) => {
    edge_through(r, end, far, near) is Some((from, to)) &&
    from.dist2(end) <= near &&
    to.dist2(far) <= near
  }
  guard closes(next_a) && closes(next_b) else { return None }
  let without : @values.Region2 = {
    ..r,
    holes: r.holes + [polygon(square).outer.ccw()],
  }
  let (spread, depth) = slit_size(rule, a.1, b.1)
  inside_corner_slit(
    without,
    corner,
    far_a,
    far_b,
    gap=rule.gap,
    spread~,
    depth~,
  ).map(slit => {
    corner,
    slit,
    at_end: (end_a, end_b),
    apart: Some((square, (short_a, short_b))),
  })
}

///|
/// The strip a wall standing apart takes on to run to the corner: `wall_to_corner`.
fn wall_to_corner(
  outer : @values.Loop2,
  an : Anchor,
  side : Double,
  length : Double,
  short : Double,
  at_end : Bool,
) -> Array[@values.Vec2]? {
  let (from, to) = if at_end { (length, length + short) } else { (-short, 0.0) }
  let up = an.dir.left().scale(side)
  let mut reach = @double.neg_infinity
  for s in outer.segs {
    for p in extremes(s, [up]) {
      reach = fmax(reach, (p - an.origin).dot2(up))
    }
  }
  guard reach > 0.0 && reach.is_finite() && short > 0.0 else { return None }
  let (p, q) = (an.point(from), an.point(to))
  Some([p, q, q + up.scale(reach), p + up.scale(reach)])
}

///|
/// Where the side of a slit that faces a wall crosses the line the wall bends along, and how far
/// along that line the side runs for each millimetre out past it: `slit_side_across`.
fn slit_side_across(
  slit : Array[@values.Vec2],
  an : Anchor,
  side : Double,
  at_end : Bool,
) -> (Double, Double)? {
  guard slit is [p0, p1, p2, p3] else { return None }
  let cross = (from : @values.Vec2, to : @values.Vec2) => {
    guard (to - from).unit2() is Some(v) else { return None }
    let den = an.dir.cross2(v)
    if den.abs() <= IN_LINE {
      return None
    }
    Some(((from - an.origin).cross2(v) / den, v))
  }
  guard cross(p0, p1) is Some(a) && cross(p3, p2) is Some(b) else {
    return None
  }
  let (along, v) = if (a.0 < b.0) == at_end { a } else { b }
  let u = -v
  let away = u.dot2(an.dir.left().scale(-side))
  if away <= IN_LINE {
    return None
  }
  Some((along, u.dot2(an.dir) / away))
}

///|
/// What a wall at a slit's corner gives up: what lies toward the corner of the slit's side
/// carried on into the wall, `wall_beyond_slit`.
fn wall_beyond_slit(
  outer : @values.Loop2,
  an : Anchor,
  side : Double,
  along : Double,
  slant : Double,
  at_end : Bool,
) -> Array[@values.Vec2]? {
  let from = an.point(along)
  let m = an.dir.scale(slant) + an.dir.left().scale(side)
  let toward = if at_end { 1.0 } else { -1.0 }
  let across = if side * toward < 0.0 { m.left() } else { -m.left() }
  let (lo, hi) = box_of(
    outer.segs.fold(init=[], (all, s) => {
      let b = seg_box(s)
      all + [b.0, b.1]
    }),
  )
  let reach = lo.dist2(hi) + from.dist2(lo) + 1.0
  guard reach.is_finite() else { return None }
  let (m, across) = (m.scale(reach), across.scale(reach))
  Some([from - m, from + m, from + m + across, from - m + across])
}

///|
/// The straight edge of a region that runs along the way from `a` to `b`, lines of one loop that
/// carry each other on taken as one.
fn edge_through(
  r : @values.Region2,
  a : @values.Vec2,
  b : @values.Vec2,
  near : Double,
) -> (@values.Vec2, @values.Vec2)? {
  guard (b - a).unit2() is Some(d) else { return None }
  let along = (p : @values.Vec2) => (p - a).dot2(d)
  let length = along(b)
  for l in r.loops() {
    let lines = []
    for s in l.segs {
      if s is Line(a=p, b=q) &&
        d.cross2(p - a).abs() <= near &&
        d.cross2(q - a).abs() <= near {
        lines.push(if along(p) <= along(q) { (p, q) } else { (q, p) })
      }
    }
    let over = (l : (@values.Vec2, @values.Vec2)) => {
      fmin(along(l.1), length) - fmax(along(l.0), 0.0)
    }
    let mut best : (@values.Vec2, @values.Vec2)? = None
    for l in lines {
      if over(l) > 0.0 && !(best is Some(b) && over(b) > over(l)) {
        best = Some(l)
      }
    }
    guard best is Some((from, to)) else { continue }
    let mut from = from
    let mut to = to
    while true {
      if lines
        .iter()
        .find_first(l => l.0.dist2(to) <= near && along(l.1) > along(to))
        is Some(l) {
        to = l.1
      } else if lines
        .iter()
        .find_first(l => l.1.dist2(from) <= near && along(l.0) < along(from))
        is Some(l) {
        from = l.0
      } else {
        break
      }
    }
    return Some((from, to))
  }
  None
}

///|
fn quad(ps : Array[@values.Vec2]) -> @values.Region2 {
  let r = polygon(ps)
  { ..r, outer: r.outer.ccw(), }
}

///|
/// Cuts the corners of openings that two walls meet at on their diagonals: the panel is slit
/// there, both walls and their bends are cut back to the slit, and a rip between them goes. The
/// rips gone, in order; each corner with its panel; and the area given up.
fn Sheet::cut_opening_corners(
  self : Sheet,
  tol : Double,
) -> (Array[Int32], Array[(Int32, @values.Vec2)], Double) raise SheetError {
  let rule = self.rule
  let sides = []
  for j, joint in self.joints {
    if joint.kind is Bent(b) {
      sides.push((j, joint.a, 1.0, joint.b, -1.0, b))
      sides.push((j, joint.b, -1.0, joint.a, 1.0, b))
    }
  }
  let spans : Map[Int32, (Double, Double)] = Map([])
  let gone = []
  let cut = []
  let mut given_up = 0.0
  let used = []
  for i, x in sides {
    for y in sides.iter().drop(i + 1).to_array() {
      let (j1, on1, _, an1, _, bend1) = x
      let (j2, on2, _, an2, _, bend2) = y
      let (p, w1, w2) = (on1.panel, an1.panel, an2.panel)
      if j1 == j2 || p != on2.panel || w1 == w2 || w1 == p || w2 == p {
        continue
      }
      let region = at(self.panels, p).region
      let near = tol * 100.0
      let found = match
        opening_corner(region, (on1, bend1), (on2, bend2), rule, near) {
        Some(c) => c
        None =>
          match
            opening_corner_apart(region, (on1, bend1), (on2, bend2), rule, near) {
            Some(c) => c
            None => continue
          }
      }
      let (end1, end2) = found.at_end
      if used.contains((j1, end1)) || used.contains((j2, end2)) {
        continue
      }
      let cutters = [quad(found.slit)]
      if found.apart is Some((square, _)) {
        let square = quad(square)
        given_up += square.area().abs()
        cutters.push(square)
      }
      guard minus([region], cutters) is [kept] else {
        raise Refused(
          "the slit that parts two walls at a corner of an opening would cut the sheet apart: the corner lies too near another edge",
        )
      }
      self.set_region(p, kept)
      let shorts = match found.apart {
        Some((_, (a, b))) => (Some(a), Some(b))
        None => (None, None)
      }
      for z in [(x, end1, shorts.0), (y, end2, shorts.1)] {
        let ((j, on, side, an, wside, bend), at_end, short) = z
        guard slit_side_across(found.slit, on, side, at_end)
          is Some((along, slant)) else {
          raise Refused(
            "not supported yet: a wall at a corner of an opening whose bend meets the slit there nowhere",
          )
        }
        let inside = if at_end {
          along > tol
        } else {
          along < bend.length - tol
        }
        if !inside {
          raise Refused(
            "not supported yet: a wall at a corner of an opening too short for the slit there",
          )
        }
        let wall = at(self.panels, an.panel).region
        let grown = match short {
          Some(short) => {
            guard wall_to_corner(
                wall.outer,
                an,
                wside,
                bend.length,
                short,
                at_end,
              )
              is Some(strip) &&
              combine([wall], [quad(strip)], true) is [grown] else {
              raise Refused(
                "not supported yet: a wall standing apart at a corner of an opening that cannot run on to it",
              )
            }
            grown
          }
          None => wall
        }
        guard wall_beyond_slit(grown.outer, an, wside, along, slant, at_end)
          is Some(beyond) else {
          continue
        }
        guard minus([grown], [quad(beyond)]) is [trimmed] else {
          raise Refused(
            "not supported yet: a wall at a corner of an opening that cutting it on the corner's diagonal leaves in pieces",
          )
        }
        given_up += wall.area().abs() - trimmed.area().abs()
        self.set_region(an.panel, trimmed)
        let (from, to) = spans.get(j).unwrap_or((0.0, bend.length))
        spans[j] = if at_end { (from, along) } else { (along, to) }
      }
      for r, joint in self.joints {
        let (a, b) = (joint.a.panel, joint.b.panel)
        if joint.kind is Ripped(_) &&
          ((a == w1 && b == w2) || (a == w2 && b == w1)) &&
          !gone.contains(r) {
          gone.push(r)
        }
      }
      used.push((j1, end1))
      used.push((j2, end2))
      cut.push((p, found.corner))
    }
  }
  for j, span in spans {
    let (from, to) = span
    if !(to - from > tol) {
      raise Refused(
        "not supported yet: a wall between two corners of an opening too short for the slits at them",
      )
    }
    guard self.bend(j) is Some((_, bend)) else { continue }
    self.to_corner(j, to, bend.length)
    self.to_corner(j, from, 0.0)
  }
  gone.sort()
  for r in gone.rev() {
    ignore(self.joints.remove(r))
  }
  (gone, cut, given_up)
}
