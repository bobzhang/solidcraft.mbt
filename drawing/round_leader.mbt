// The leader of a rounded edge's radius: from
// `crates/engine/src/drawing_dimension_paper.rs` (`point_at_round`, `RoundHead`).

///|
/// A placed text as a leader keeps clear of it.
priv struct Label {
  box : (Vec2, Vec2, Vec2, Vec2)
  bounds : Aabb2
  centre : Vec2
  /// Its glyphs' outlines on the sheet, with how a point of the leader lands there; None without a text.
  glyphs : (Array[Seg2], Turn)?
}

///|
/// Whether a round cap at `p` misses every glyph: asked where the text's box can't tell.
fn Label::clears(self : Label, p : Vec2, radius : Double) -> Bool {
  guard self.glyphs is Some((outlines, turn)) else { return false }
  let centre = turn.on(p)
  outlines.all(seg => {
    seg.bounds().distance_to(centre) > radius ||
    seg.distance_to(centre) > radius
  })
}

///|
/// The line through `at` straight out from `centre`, reaching `half` either side of `at`.
fn radial_through(centre : Vec2, at : Vec2, half : Double) -> (Vec2, Vec2)? {
  let out = at - centre
  let len = out.len()
  guard at.is_finite() && half.is_finite() && len.is_finite() && len > 0.0 else {
    return None
  }
  let reach = out.scale(1.0 / len).scale(half)
  Some((at - reach, at + reach))
}

///|
/// How far `p` reaches across the line from `first` through `edge`, positive to its left.
fn width_across(first : Vec2, edge : Vec2, p : Vec2) -> Double {
  let along = (edge - first).normalized().unwrap_or(vec2(1.0, 0.0))
  along.perp().dot(p - first)
}

///|
/// Whether the way from `start` to `end` runs as the line from `a` to `b` does.
fn runs_with(start : Vec2, end : Vec2, a : Vec2, b : Vec2) -> Bool {
  (b - a).normalized() is Some(dir) && (end - start).dot(dir) > EPS
}

///|
/// An arrowhead on a round: the same one sets the leader for every end style.
priv struct RoundHead {
  tip : Vec2
  base : Vec2
  /// The two corners of its base.
  back : (Vec2, Vec2)
}

///|
fn RoundHead::place(tip : Vec2, from : Vec2) -> RoundHead? {
  guard (tip - from).normalized() is Some(along) else { return None }
  let base = tip - along.scale(ARROW_MM)
  let side = along.perp().scale(ARROW_MM * @det.tan(PI / 9.0 / 2.0))
  Some({ tip, base, back: (base + side, base - side), })
}

///|
fn RoundHead::covers(self : RoundHead, text : Aabb2) -> Bool {
  Aabb2::from_iter([self.tip, self.back.0, self.back.1].iter()).meets(text)
}

///|
fn RoundHead::axis(self : RoundHead) -> Vec2 {
  Seg2::Line(a=self.base, b=self.tip).start_tangent()
}

///|
/// Whether a stroke from `from` to its turn at `bend` runs into the head from the front, or
/// touches a free end of it from behind: two round caps of one width need that width between them.
fn RoundHead::obstructs(
  self : RoundHead,
  from : Vec2,
  bend : Vec2,
  width : Double,
) -> Bool {
  let (left, right) = self.back
  let crosses = runs_with(self.base, from, bend, self.tip) &&
    width_across(bend, from, left) > EPS &&
    width_across(bend, from, right) < -EPS
  let line = Seg2::Line(a=from, b=bend)
  crosses ||
  (
    width_across(bend, self.tip, from).abs() > EPS &&
    [left, right].any(p => line.distance_to(p) <= width + EPS)
  )
}

///|
/// Whether the free ends of an open head, and a new line's start, miss the text.
fn RoundHead::caps_clear(
  self : RoundHead,
  start : Vec2?,
  text : Aabb2,
  width : Double,
  label : Label,
) -> Bool {
  let radius = width * 0.5 + EPS
  let near = if label.glyphs is None { radius } else { width }
  let caps = [self.back.0, self.back.1]
  if start is Some(p) {
    caps.push(p)
  }
  caps.all(p => text.distance_to(p) > near || label.clears(p, radius))
}

///|
/// The head on the first of `points` that a line from the text reaches, straight along the
/// radius from either side before with a turn.
fn RoundHead::choose(
  center : Vec2,
  points : Array[Vec2],
  label : Label,
  text : Aabb2,
  width : Double,
  keep_short : Bool,
) -> (RoundHead, Array[Vec2])? {
  let mut short = None
  for at in points {
    let mut join = None
    guard radial_through(center, at, ARROW_MM) is Some((_, outside)) else {
      return None
    }
    for side in [center, outside] {
      guard RoundHead::place(at, side) is Some(head) && !head.covers(text) else {
        continue
      }
      guard round_leader_start(label, head.base, head.axis())
        is Some((start, straight)) else {
        continue
      }
      let approach = if straight {
        Some([start])
      } else {
        head.turn(label, [start, head.base], width)
      }
      guard approach is Some([from, ..] as line) else { continue }
      // A pen width of the line stays in sight behind the filled head.
      if from.dist(head.base) + EPS < width ||
        !head.caps_clear(Some(from), text, width, label) {
        if short is None {
          short = Some((head, line))
        }
      } else if straight {
        return Some((head, line))
      } else if join is None {
        join = Some((head, line))
      }
    }
    if join is Some(_) {
      return join
    }
  }
  if keep_short {
    short
  } else {
    None
  }
}

///|
/// `line` with its turn moved back where it would close an arm of an open head.
fn RoundHead::turn(
  self : RoundHead,
  label : Label,
  line : Array[Vec2],
  width : Double,
) -> Array[Vec2]? {
  guard line is [.., start, _] else { return None }
  if !self.obstructs(start, self.base, width) {
    return Some(line)
  }
  let clearance = 2.0 * width
  guard radial_through(self.tip, self.base, clearance) is Some((_, knee)) else {
    return None
  }
  match round_leader_start(label, knee, self.axis()) {
    Some((start, _)) => Some([start, knee])
    None => round_corner(label.box, knee, self.tip, clearance)
  }
}

///|
/// Where a line from the text to a head's base starts, and whether it runs along the radius.
/// None where it would come through the head.
fn round_leader_start(label : Label, base : Vec2, axis : Vec2) -> (Vec2, Bool)? {
  let (a, b, c, d) = label.box
  guard @geom.span_through([(a, b), (b, c), (c, d), (d, a)], base, axis)
    is Some((past, _)) else {
    return None
  }
  let straight = past.dist(base) > EPS
  let zero = vec2(0.0, 0.0)
  let in_front = (p : Vec2) => runs_with(base, p, zero, axis)
  let anchor = if straight {
    past
  } else if in_front(label.centre) {
    // The box's first corner farthest back.
    [b, c, d]
    .iter()
    .fold(init=a, (back, p) => {
      if p.dot(axis) < back.dot(axis) {
        p
      } else {
        back
      }
    })
  } else {
    label.centre
  }
  if in_front(anchor) {
    return None
  }
  // A tight gap is split between white space and a visible length of line.
  let gap = fmin(GAP_MM, label.bounds.distance_to(base) * 0.5)
  match @geom.polyline_outside_rect([anchor, base], label.box, gap) {
    [.., [first, ..]] => Some((first, straight))
    _ => None
  }
}

///|
/// The line from the text's widest side that turns halfway across, for a text wholly in front
/// of the turn at the head.
fn round_corner(
  box : (Vec2, Vec2, Vec2, Vec2),
  turn : Vec2,
  tip : Vec2,
  clearance : Double,
) -> Array[Vec2]? {
  let across = (p : Vec2) => width_across(turn, tip, p)
  let corners = [box.0, box.1, box.2, box.3]
  let mut anchor = corners[0]
  for p in corners {
    if across(p).abs() >= across(anchor).abs() {
      anchor = p
    }
  }
  let side = across(anchor)
  guard radial_through(tip, turn, GAP_MM) is Some((_, behind)) else {
    return None
  }
  let offset = fmax(fmax(side.abs() * 0.5, GAP_MM), clearance)
  guard (tip - behind).normalized() is Some(u) else { return None }
  let way = if side < 0.0 { -1.0 } else { 1.0 }
  let corner = behind + u.perp().scale(way * offset)
  let bounds = Aabb2::from_iter(corners.iter())
  let gap = fmin(GAP_MM, bounds.distance_to(turn) * 0.5)
  @geom.polyline_outside_rect([anchor, corner, turn], box, gap).last()
}

///|
/// The layout of a radius whose circle, and not its arc, its text's leader would meet: pointed at
/// the round itself, on the opposite side of the centre or else at the arc's middle; with the
/// printed line where it isn't the layout's own.
fn point_at_round(
  frame : @dims.DimFrame,
  layout : @dims.DimLayout,
  label : Label,
  width : Double,
) -> (@dims.DimLayout, Array[Vec2]?) {
  guard frame is Radial(center~, radius~, arc=Some((start, sweep)), ..) &&
    layout.arrows is [(tip, dir)] else {
    return (layout, None)
  }
  let arc = Seg2::Arc(center~, radius~, start~, sweep~)
  let nearest = (p : Vec2) => arc.point_at(arc.closest_param(p))
  let hit = (p : Vec2) => {
    let near = nearest(p)
    if near.dist(p) <= SAME_POINT_MM {
      Some(near)
    } else {
      None
    }
  }
  let own = layout.lines[layout.extensions:].to_owned()
  let layout = { ..layout, lines: own, extensions: 0, }
  if hit(tip) is Some(_) {
    return (layout, None)
  }
  // Where the leader's line meets the circle on the other side of its centre.
  let reach = radius * radius
  let opposite = if reach >= 0.0 && reach.is_finite() {
    hit(center - dir.scale(reach.sqrt()))
  } else {
    None
  }
  let middle = arc.mid()
  let target = opposite.unwrap_or(middle)
  let text = label.bounds
  guard RoundHead::place(target, center) is Some(placed) else {
    return (layout, None)
  }
  let mut head = placed
  let base = head.base
  let mut end = match own {
    [[.., p], ..] if p.dist(center) > radius + SAME_POINT_MM => Some(p)
    _ => None
  }
  let mut bend = if radius < ARROW_MM { base } else { center }
  let clip = (path : Array[Vec2], gap : Double) => {
    @geom.polyline_outside_rect(path, label.box, gap)
  }
  let needs_break = (a : Vec2, b : Vec2) => {
    text.contains(a) || clip([a, b], 0.0).length() == 2
  }
  let gap = text.inflated(GAP_MM)
  let at_gap = gap.distance_to(base) <= SAME_POINT_MM
  // The tip moves where the head covers the text or the line would double back.
  let move_tip = head.covers(text) ||
    (match end {
      Some(p) => opposite is Some(_) && p.dist(target) <= ARROW_MM
      None => gap.contains(base) || (at_gap && bend.dist(base) <= SAME_POINT_MM)
    })
  let cut_off = if radius < ARROW_MM && end is Some(p) && needs_break(p, base) {
    end = None
    at_gap
  } else {
    at_gap && needs_break(bend, base)
  }
  if move_tip || cut_off {
    let first = if move_tip { nearest(label.centre) } else { target }
    for at in [first, middle] {
      if radial_through(center, at, ARROW_MM + GAP_MM) is Some((_, knee)) &&
        RoundHead::place(at, knee) is Some(outside) &&
        !outside.covers(text) {
        head = outside
        bend = knee
        end = None
        break
      }
    }
  }
  let mut line = match end {
    Some(p) => [p, bend]
    None => clip([label.centre, bend], GAP_MM).last().unwrap_or([bend])
  }
  // With the text at the centre the last leg can already cover the whole line.
  if covers(line, [bend, head.tip], SAME_POINT_MM) {
    line = [bend]
  }
  let at_base = bend.dist(head.base) <= SAME_POINT_MM
  let cut = !at_base && needs_break(bend, head.base)
  let missing = at_base && line.length() == 1
  let blocked = line is [from, _] && head.obstructs(from, bend, width)
  let visible = !move_tip && end is Some(p) && p.dist(base) > width * 0.5
  if !cut &&
    (
      missing ||
      blocked ||
      (visible && !head.caps_clear(None, text, width, label))
    ) {
    let points = [middle]
    if opposite is Some(p) {
      points.push(p)
    }
    points.append([arc.start(), arc.end()])
    let clearance = 2.0 * width
    let keep_short = blocked &&
      (head.covers(text) || text.distance_to(head.base) <= GAP_MM + clearance)
    if RoundHead::choose(center, points, label, text, width, keep_short)
      is Some((next, approach)) {
      head = next
      bend = head.base
      line = approach
    } else if blocked &&
      round_corner(label.box, head.base, head.tip, clearance) is Some(corner) &&
      head.turn(label, corner, width) is Some(approach) {
      line = approach
    }
  }
  // From a tangent point it moves inwards where the head then clears the text without a turn more.
  if !cut &&
    head.tip != target &&
    (head.tip == arc.start() || head.tip == arc.end()) {
    let inside = [0.5, 0.25, 0.75, 0.125, 0.875, 0.0625, 0.9375].map(t => {
      arc.point_at(t)
    })
    if RoundHead::choose(
        center,
        inside,
        label,
        text.inflated(width),
        width,
        false,
      )
      is Some((next, approach)) &&
      approach.length() <= line.length() {
      head = next
      bend = head.base
      line = approach
    }
  }
  let dir = Seg2::Line(a=bend, b=head.tip).start_tangent()
  let stroke = if line is [.., p] && p.dist(head.base) <= SAME_POINT_MM {
    Some(line.copy())
  } else if cut {
    Some(clip([bend, head.base], GAP_MM).last().unwrap_or([]))
  } else {
    None
  }
  let whole = [..line, head.tip]
  ({ ..layout, lines: [whole], arrows: [(head.tip, dir)], }, stroke)
}
