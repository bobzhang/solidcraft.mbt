// Ported from crates/engine/src/drawing_dimension_paper.rs and the terminators of
// crates/geom/src/paper/annotate.rs: a dimension's lines, arrows and text on paper, from the
// view's middle.

///|
/// The sizes every dimension is drawn with, in millimetres.
const ARROW_MM : Double = 3.0

///|
const GAP_MM : Double = 1.0

///|
const TOLERANCE_MM : Double = 2.5

///|
const STACK_GAP_MM : Double = 0.6

///|
const TOLERANCE_GAP_MM : Double = 0.7

///|
const LIMIT_GAP_MM : Double = 0.4

///|
/// How near two points on paper are one.
const SAME_POINT_MM : Double = 1.0e-6

///|
/// Between the lines of a baseline set, for a text 3.5 high.
const STACK_MM : Double = 7.0

///|
const TEXT_MM : Double = 3.5

///|
const BOX_PAD_MM : Double = 1.0

///|
/// A view's turn on its sheet.
priv struct Turn {
  sin : Double
  cos : Double
}

///|
fn Turn::none(self : Turn) -> Bool {
  self.sin == 0.0 && self.cos == 1.0
}

///|
fn Turn::on(self : Turn, p : Vec2) -> Vec2 {
  if self.none() {
    p
  } else {
    vec2(self.cos * p.x - self.sin * p.y, self.sin * p.x + self.cos * p.y)
  }
}

///|
fn Turn::back(self : Turn, p : Vec2) -> Vec2 {
  Turn::on({ ..self, sin: -self.sin, }, p)
}

///|
/// A text's direction turned with its view, still read from the bottom or the right.
fn Turn::reading(self : Turn, dir : Vec2) -> Vec2 {
  let turned = self.on(dir)
  let reads = (d : Vec2) => {
    LineCoords::forward(Aligned, d) is Some(line) && line.along(d) > 0.0
  }
  if reads(dir) && !reads(turned) {
    -turned
  } else {
    turned
  }
}

///|
/// The mark at the end `at` of a line coming from `from`, and where the line stops.
fn EndStyle::place(
  self : EndStyle,
  at : Vec2,
  from : Vec2,
  width : Double,
) -> (Array[Item], Vec2)? {
  guard (at - from).normalized() is Some(along) else { return None }
  let stroke = (path : Array[Seg2], closed : Bool) => {
    Stroke(path~, closed~, width~, pattern=None)
  }
  let base = at - along.scale(ARROW_MM)
  let side = along.perp().scale(ARROW_MM * @det.tan(PI / 9.0 / 2.0))
  let (left, right) = (base + side, base - side)
  let head : Array[Seg2] = [
    Line(a=at, b=left),
    Line(a=left, b=right),
    Line(a=right, b=at),
  ]
  let r = 5.0 * width / 2.0
  let ring = [Seg2::Arc(center=at, radius=r, start=0.0, sweep=TAU)]
  Some(
    match self {
      FilledArrow => ([Fill([head])], base)
      ClosedArrow => ([stroke(head, true)], base)
      OpenArrow =>
        ([stroke([Line(a=left, b=at), Line(a=at, b=right)], false)], at)
      Oblique => {
        let half = @geom.from_angle(along.angle() + PI / 4.0).scale(
          ARROW_MM / 2.0,
        )
        ([stroke([Line(a=at - half, b=at + half)], false)], at)
      }
      Dot => ([Fill([ring])], at)
      OpenCircle => ([stroke(ring, true)], at - along.scale(r))
      Nothing => ([], at)
    },
  )
}

///|
/// A line of a dimension with its text, before it is laid out.
priv struct Piece {
  frame : @dims.DimFrame
  at : @dims.DimText
  reach : ((Vec2, Vec2)?, (Vec2, Vec2)?)
  /// Its second end comes first along its line.
  swapped : Bool
  text : SetText
}

///|
/// The view a dimension stands on.
priv struct OnView {
  frame : ViewFrame
  view : ResolvedView
  /// The view's lines, its middle at the origin.
  items : Array[Item]
  rotation : Double
  group : LineGroup
  /// The straight strokes of its centre marks and centre lines.
  marks : Array[(Vec2, Vec2)]
  /// What an ordinate set keeps off: the other views and what lies outside the drawing space.
  neighbours : Array[Aabb2]
}

///|
/// A dimension as it is drawn, with the lines and the texts that centre marks keep clear of.
priv struct Laid {
  items : Array[Item]
  lines : Array[Array[Vec2]]
  boxes : Array[(Vec2, Vec2, Vec2, Vec2)]
  /// Its dimension lines whole, up to the arrows' tips.
  measured : Array[Array[Vec2]]
  /// Its extension lines, each from its end near what it measures.
  extensions : Array[Array[Vec2]]
  /// Its edges were told from others of like names by what it measured when it was saved.
  by_size : Bool
  by_place : Bool
}

///|
/// The stretch of an edge at `anchor` square to the dimension's line, from the edges it names, and
/// of `before`.
fn extend_reach(
  anchor : Vec2,
  coords : LineCoords,
  segments : Array[(Vec2, Vec2)],
  before~ : (Vec2, Vec2)?,
) -> (Vec2, Vec2)? {
  let ta = coords.across(anchor)
  let mut out = before
  for segment in segments {
    let (s0, s1) = segment
    let len = s0.dist(s1)
    if len <= EPS ||
      coords.along(s1 - s0).abs() > 1.0e-5 * len ||
      coords.along(anchor - s0).abs() > 1.0e-3 {
      continue
    }
    let (lo, hi) = if coords.across(s0) <= coords.across(s1) {
      (s0, s1)
    } else {
      (s1, s0)
    }
    if ta < coords.across(lo) - 1.0e-3 || ta > coords.across(hi) + 1.0e-3 {
      continue
    }
    out = Some(
      match out {
        Some((a, b)) =>
          (
            if coords.across(lo) < coords.across(a) {
              lo
            } else {
              a
            },
            if coords.across(hi) > coords.across(b) {
              hi
            } else {
              b
            },
          )
        None => (lo, hi)
      },
    )
  }
  out
}

///|
fn linear_piece(
  a : Vec2,
  b : Vec2,
  coords : LineCoords,
  at : @dims.DimText,
  reach : ((Vec2, Vec2)?, (Vec2, Vec2)?),
  text : SetText,
) -> Piece {
  {
    frame: Linear(p0=a, p1=b, dir=coords.unit),
    at,
    reach,
    swapped: coords.along(b - a) < 0.0,
    text,
  }
}

///|
/// Where the lines through two pairs of points meet.
fn crossing_of(a0 : Vec2, a1 : Vec2, b0 : Vec2, b1 : Vec2) -> Vec2? {
  guard (a1 - a0).normalized() is Some(along_a) &&
    (b1 - b0).normalized() is Some(along_b) else {
    return None
  }
  let turn = along_a.perp().dot(along_b)
  if turn.abs() < 1.0e-9 {
    None
  } else {
    Some(a0 + along_a.scale((b0 - a0).perp().dot(along_b) / turn))
  }
}

///|
fn angular_piece(
  on : Array[Vec2],
  other_side : Bool,
  d : Dimension,
  text : SetText,
) -> Piece? {
  guard on is [a0, a1, b0, b1] && crossing_of(a0, a1, b0, b1) is Some(vertex) else {
    return None
  }
  let ray = (p : Vec2, q : Vec2) => {
    let far = if p.dist(vertex) >= q.dist(vertex) { p } else { q }
    (far - vertex).normalized()
  }
  guard ray(a0, a1) is Some(from_a) && ray(b0, b1) is Some(from_b) else {
    return None
  }
  let from_b = if (from_a.dot(from_b) < 0.0) != other_side {
    -from_b
  } else {
    from_b
  }
  let cross = from_a.perp().dot(from_b)
  let sweep = @det.atan2(cross.abs(), from_a.dot(from_b))
  let far = d.offset.abs()
  Some({
    frame: Angular(
      vertex~,
      d0=if cross >= 0.0 { from_a } else { from_b },
      sweep~,
    ),
    at: match d.text.bind(at => (at - vertex).normalized()) {
      Some(u) => At(u.scale(far))
      None => Across(far)
    },
    reach: (None, None),
    swapped: cross < 0.0,
    text,
  })
}

///|
fn radial_piece(
  on : Array[Vec2],
  diameter : Bool,
  d : Dimension,
  text : SetText,
) -> Piece? {
  guard on is [centre, start, mid, end] else { return None }
  let radius = centre.dist(start)
  let whole = start.dist(end) <= SAME_POINT_MM
  let arc = if whole {
    None
  } else {
    let from = (start - centre).angle()
    let to = (end - centre).angle()
    let sweep = rem_euclid(to - from, TAU)
    Some(
      if rem_euclid((mid - centre).angle() - from, TAU) <= sweep {
        (from, sweep)
      } else {
        (to, TAU - sweep)
      },
    )
  }
  let towards = match d.text.bind(at => (at - centre).normalized()) {
    Some(u) => Some(u)
    None if whole => Some(vec2(0.7071067811865476, 0.7071067811865476))
    None => (mid - centre).normalized()
  }
  guard towards is Some(towards) else { return None }
  Some({
    frame: Radial(center=centre, radius~, diameter~, arc~),
    at: At(towards.scale(fmax(radius + d.offset, 0.0))),
    reach: (None, None),
    swapped: false,
    text,
  })
}

///|
/// The pieces of `d`, its points `on` paper with the view's turn taken off.
fn OnView::pieces(
  self : OnView,
  d : Dimension,
  found : Measured,
  turn : Turn,
  on : Array[Vec2],
  text : () -> SetText raise DrawingError,
  each : (Int32) -> SetText raise DrawingError,
  cap : Double,
) -> Array[Piece]? raise DrawingError {
  let visible : Array[Seg2] = []
  if !d.extension_from_point {
    for item in self.items {
      if item is Stroke(path~, width~, pattern=None, ..) &&
        width >= self.group.wide() {
        visible.append(path)
      }
    }
  }
  // The solid lines of the view that run on from `p` square to the dimension's line.
  let square = (coords : LineCoords, p : Vec2) => {
    guard in_line_reach(turn.on(p), turn.on(coords.normal), visible)
      is Some((a, b)) else {
      return None
    }
    let (a, b) = (turn.back(a), turn.back(b))
    let len = a.dist(b)
    if len > EPS && coords.along(b - a).abs() <= 1.0e-5 * len {
      Some((a, b))
    } else {
      None
    }
  }
  let offset = d.offset
  let placed = (coords : LineCoords, a : Vec2, b : Vec2) => {
    match d.text {
      Some(at) =>
        @dims.DimText::At(vec2(coords.along(at - (a + b).scale(0.5)), offset))
      None => Across(offset)
    }
  }
  let broken = self.view.broken(self.frame)
  let shown = (p : Vec3) => {
    let paper = self.frame.to_paper(p)
    match broken {
      Some(broken) => broken.point(paper)
      None => Some(paper)
    }
  }
  match (d.kind, on) {
    (Linear(_, _, way, ..), [a, b]) => {
      guard LineCoords::forward(way, b - a) is Some(coords) else { return None }
      let (from, to) = match d.kind {
        Linear(from, to, _, ..) => (from.centre, to.centre)
        _ => (false, false)
      }
      let end = (p : Vec2, segments : Array[(Vec3, Vec3)], centre : Bool) => {
        let kept = []
        for s in segments {
          if (shown(s.0), shown(s.1)) is (Some(from), Some(to)) {
            kept.push((turn.back(from), turn.back(to)))
          }
        }
        let segments = kept
        let named = extend_reach(p, coords, segments, before=None)
        let reached = if centre {
          let marks = self.marks.map(s => (turn.back(s.0), turn.back(s.1)))
          extend_reach(p, coords, marks, before=named)
        } else {
          named
        }
        match reached {
          Some(reach) => Some(reach)
          None => square(coords, p)
        }
      }
      let reach = (end(a, found.reach.0, from), end(b, found.reach.1, to))
      Some([linear_piece(a, b, coords, placed(coords, a, b), reach, text())])
    }
    (FlatDistance(_, from, to, way), [a, b]) => {
      guard LineCoords::forward(way, b - a) is Some(coords) else { return None }
      // A bend line lies inside the flat: its extension line starts past the outline.
      let lines = outline_of(self.items, turn).0.filter_map(seg => {
        if seg is Line(a~, b~) {
          Some((a, b))
        } else {
          None
        }
      })
      let reach = (r : FlatRef, p : Vec2) => {
        if r is FlatBendLine(_, _, ..) {
          span_through(lines, p, coords.normal)
        } else {
          None
        }
      }
      let reach = (reach(from, a), reach(to, b))
      Some([linear_piece(a, b, coords, placed(coords, a, b), reach, text())])
    }
    (Length(_, way, ..) | FlatLength(_, _, way), [a, b]) => {
      guard LineCoords::forward(way, b - a) is Some(coords) else { return None }
      let reach = (square(coords, a), square(coords, b))
      Some([linear_piece(a, b, coords, placed(coords, a, b), reach, text())])
    }
    (Angle(_, _, other_side~, ..), _) =>
      angular_piece(on, other_side, d, text()).map(piece => [piece])
    (Radial(_, diameter~) | FlatRadial(_, _, diameter~), _) =>
      radial_piece(on, diameter, d, text()).map(piece => [piece])
    (Cylinder(_), _) => across_piece(on, Aligned, d, text)
    // As an angle's, the larger side when its outlines are more than a right angle apart.
    (Cone(_), [a0, a1, b0, b1]) =>
      angular_piece(on, (a1 - a0).dot(b1 - b0) < 0.0, d, text()).map(piece => {
        [piece]
      })
    (Sphere(_), _) =>
      radial_piece(on, found.sign == Some("SØ"), d, text()).map(piece => {
        [piece]
      })
    (Torus(_), _) => radial_piece(on, false, d, text()).map(piece => [piece])
    (Outlines(_, _, way) | Faces(_, _, way), _) =>
      across_piece(on, way, d, text)
    (Chain(_, way), [first, .., last]) => {
      guard LineCoords::forward(way, last - first) is Some(coords) else {
        return None
      }
      let line = coords.across((first + last).scale(0.5)) + offset
      let reach = on.map(p => square(coords, p))
      let out = []
      for i in 1..<on.length() {
        let (a, b) = (on[i - 1], on[i])
        let at = @dims.DimText::At(
          vec2(0.0, line - coords.across((a + b).scale(0.5))),
        )
        out.push(
          linear_piece(a, b, coords, at, (reach[i - 1], reach[i]), each(i - 1)),
        )
      }
      Some(out)
    }
    (Baseline(_, _, way), [origin, .. targets]) => {
      guard targets is [.., last] &&
        LineCoords::forward(way, last - origin) is Some(coords) else {
        return None
      }
      let side = if offset < 0.0 { -1.0 } else { 1.0 }
      let outer = side *
        on
        .iter()
        .fold(init=@double.neg_infinity, (far, p) => {
          fmax(far, side * coords.across(p))
        })
      let nearest = Array::makei(targets.length(), i => i)
      nearest.sort_by((i, j) => {
        let by = found.members[i].compare(found.members[j])
        if by != 0 {
          by
        } else {
          i.compare(j)
        }
      })
      let from_origin = square(coords, origin)
      let stack = STACK_MM * cap / TEXT_MM
      let out = []
      for k, i in nearest {
        let target = targets[i]
        let line = outer + offset + side * stack * k.to_double()
        let at = @dims.DimText::At(
          vec2(0.0, line - coords.across((origin + target).scale(0.5))),
        )
        out.push(
          linear_piece(
            origin,
            target,
            coords,
            at,
            (from_origin, square(coords, target)),
            each(i),
          ),
        )
      }
      Some(out)
    }
    _ => None
  }
}

///|
/// The piece where the paper has it, its view turned by `degrees`.
fn Piece::turned(self : Piece, turn : Turn, degrees : Double) -> Piece {
  if turn.none() {
    return self
  }
  let delta = degrees * (PI / 180.0)
  let seg = (s : (Vec2, Vec2)?) => s.map(s => (turn.on(s.0), turn.on(s.1)))
  {
    ..self,
    frame: match self.frame {
      Linear(p0~, p1~, dir~) =>
        Linear(p0=turn.on(p0), p1=turn.on(p1), dir=turn.on(dir))
      Angular(vertex~, d0~, sweep~) =>
        Angular(vertex=turn.on(vertex), d0=turn.on(d0), sweep~)
      Radial(center~, radius~, diameter~, arc~) =>
        Radial(
          center=turn.on(center),
          radius~,
          diameter~,
          arc=arc.map(a => (a.0 + delta, a.1)),
        )
      other => other
    },
    at: match (self.frame, self.at) {
      (Linear(..), at) => at
      (_, At(v)) => At(turn.on(v))
      (_, at) => at
    },
    reach: (seg(self.reach.0), seg(self.reach.1)),
  }
}

///|
fn text_box(centre : Vec2, dir : Vec2, half : Vec2) -> (Vec2, Vec2, Vec2, Vec2) {
  let along = dir.scale(half.x)
  let up = dir.perp().scale(half.y)
  (
    centre - along - up,
    centre + along - up,
    centre + along + up,
    centre - along + up,
  )
}

///|
/// Ends a line `back` short of the tip it runs into, so that none shows inside the mark there.
fn stop_at_base(
  line : Array[Vec2],
  tip : Vec2,
  dir : Vec2,
  back : Double,
) -> Unit {
  if back <= 0.0 {
    return
  }
  let runs_in = (end : Vec2?, before : Vec2?) => {
    end is Some(p) &&
    p.dist(tip) <= SAME_POINT_MM &&
    before is Some(q) &&
    (tip - q).normalized() is Some(u) &&
    u.dot(dir) > 0.5
  }
  let n = line.length()
  if !runs_in(line.last(), line.get(n - 2)) {
    if !runs_in(line.get(0), line.get(1)) {
      return
    }
    line.rev_in_place()
  }
  // An arc's points under the arrowhead go too.
  while line.last() is Some(p) && p.dist(tip) < back {
    ignore(line.pop())
  }
  line.push(tip - dir.scale(back))
}

///|
fn polyline(points : Array[Vec2], width : Double) -> Item? {
  let path : Array[Seg2] = []
  for i in 1..<points.length() {
    if points[i - 1] != points[i] {
      path.push(Line(a=points[i - 1], b=points[i]))
    }
  }
  if path.is_empty() {
    None
  } else {
    Some(Stroke(path~, closed=false, width~, pattern=None))
  }
}

///|
/// The text of a dimension set `cap` high, with room for its box when it is an exact one.
fn Lettering::dimension_text(
  self : Lettering,
  shown : Shown,
  exact : Bool,
  cap : Double,
) -> SetText raise DrawingError {
  let text = match shown {
    Plain(text) => self.text(text, cap)
    Stacked(before, upper, lower, after, together~) =>
      self.stacked(before, upper, lower, after, together, cap)
  }
  if !exact || text.runs.is_empty() {
    return text
  }
  let pad = BOX_PAD_MM * cap / TEXT_MM
  text.shifted(vec2(pad, -pad), text.half + vec2(pad, pad))
}

///|
fn SetText::shifted(self : SetText, by : Vec2, half : Vec2) -> SetText {
  {
    runs: self.runs.map(run => {
      ..run,
      origin: vec2(run.origin.x + by.x, run.origin.y + by.y),
    }),
    half,
  }
}

///|
/// A number with a tolerance's two lines after it.
fn Lettering::stacked(
  self : Lettering,
  before : String,
  upper : String,
  lower : String,
  after : String,
  together : Bool,
  cap : Double,
) -> SetText raise DrawingError {
  let small = TOLERANCE_MM * cap / TEXT_MM
  let total = fmax(small + STACK_GAP_MM + small, cap)
  let none : SetText = { runs: [], half: vec2(0.0, 0.0), }
  let set = (text : String, cap : Double) => {
    if text == "" {
      none
    } else {
      self.text(text, cap)
    }
  }
  let b = set(before, cap)
  let u = self.text(upper, small)
  let l = self.text(lower, small)
  let a = set(after, cap)
  let wide = (t : SetText) => t.half.x * 2.0
  let blank = (c : Char?) => c is Some(c) && c.is_whitespace()
  let last = before.to_array().last()
  let gap_before = if before == "" || blank(last) {
    0.0
  } else if together {
    LIMIT_GAP_MM
  } else {
    TOLERANCE_GAP_MM
  }
  let gap_after = if after == "" || blank(after.get_char(0)) {
    0.0
  } else {
    TOLERANCE_GAP_MM
  }
  let stack = fmax(wide(u), wide(l))
  let x = wide(b) + gap_before
  let end = (t : SetText) => if together { x + (stack - wide(t)) } else { x }
  let main = -(total - cap) * 0.5
  let runs = []
  let put = (t : SetText, dx : Double, dy : Double) => {
    runs.append(t.shifted(vec2(dx, dy), t.half).runs)
  }
  put(b, 0.0, main)
  put(u, end(u), cap - total + small + STACK_GAP_MM)
  put(l, end(l), cap - total)
  put(a, x + stack + gap_after, main)
  let width = wide(b) + gap_before + stack + gap_after + wide(a)
  { runs, half: vec2(width * 0.5, total * 0.5), }
}

///|
/// The lines, arrows and texts of a dimension round the middle of its view, or None when it has
/// no place there (`laid_out`).
fn OnView::dimension(
  self : OnView,
  d : Dimension,
  found : Measured,
  ends : (EndStyle, EndStyle),
  level : Bool,
  cap : Double,
  text : () -> SetText raise DrawingError,
  each : (Int32) -> SetText raise DrawingError,
) -> Laid? raise DrawingError {
  let width = self.group.narrow()
  let (sin, cos) = turn_sin_cos(self.rotation)
  let turn : Turn = { sin, cos, }
  // The numbers are the model's; a break moves only where they stand.
  guard self.view.anchors(self.frame, found) is Some(on) else { return None }
  let broken = self.view.broken(self.frame)
  if d.kind is Angle(_, _, ..) &&
    broken is Some(broken) &&
    !broken.keeps_edges(self.frame, found) {
    return None
  }
  let on = on.map(p => turn.back(p))
  if d.kind is Ordinate(_, _, way) {
    return self.ordinate(d, way, found, turn, on, cap, each)
  }
  guard self.pieces(d, found, turn, on, text, each, cap) is Some(pieces) else {
    return None
  }
  let sizes : @dims.DimSizes = {
    arrow: ARROW_MM,
    gap: GAP_MM,
    overshoot: 2.0,
    offset: 10.0,
    above: !level,
  }
  // A level text is laid out on the paper as it is, others with their view and then turned.
  let after : Turn = if level { { sin: 0.0, cos: 1.0, } } else { turn }
  // Each with whether it is a dimension line, not an extension line.
  let mut lines : Array[(Array[Vec2], Bool)] = []
  let arrows : Array[(Vec2, Vec2, EndStyle)] = []
  let boxes = []
  let texts = []
  let mut printed : Array[Vec2]? = None
  for piece in pieces {
    let piece = if level { piece.turned(turn, self.rotation) } else { piece }
    let half = piece.text.half
    let layout = @dims.dim_layout_sized(
      piece.frame,
      piece.at,
      sizes,
      half,
      piece.reach,
    )
    let centre = after.on(layout.text)
    let dir = after.reading(layout.text_dir)
    if !piece.text.runs.is_empty() {
      boxes.push(text_box(centre, dir, half))
    }
    let placed = piece.text.placed(cap, centre, dir)
    texts.append(placed)
    // A rounded edge's leader points at the round itself, never at its circle drawn on.
    let layout = if d.kind is Torus(_) && layout.extensions != 0 {
      let box = text_box(layout.text, layout.text_dir, half)
      let outlines = []
      for item in placed {
        if item is Text(run) {
          for ring in run.outlines() {
            outlines.append(ring)
          }
        }
      }
      let label : Label = {
        box,
        bounds: Aabb2::from_iter([box.0, box.1, box.2, box.3].iter()),
        centre: layout.text,
        glyphs: if placed.is_empty() {
          None
        } else {
          Some((outlines, after))
        },
      }
      let (layout, stroke) = point_at_round(piece.frame, layout, label, width)
      printed = stroke.map(line => line.map(p => after.on(p)))
      layout
    } else {
      layout
    }
    for i, line in layout.lines {
      let line = line.map(p => after.on(p))
      if !lines.iter().any(other => covers(line, other.0, SAME_POINT_MM)) {
        lines = lines.filter(other => !covers(other.0, line, SAME_POINT_MM))
        lines.push((line, i >= layout.extensions))
      }
    }
    for i, arrow in layout.arrows {
      let first = (i == 0) != piece.swapped
      arrows.push(
        (
          after.on(arrow.0),
          after.on(arrow.1),
          if first {
            ends.0
          } else {
            ends.1
          },
        ),
      )
    }
  }
  let measured = lines.filter(one => one.1).map(one => one.0.copy())
  let extensions = lines.filter(one => !one.1).map(one => one.0.copy())
  let marks = []
  for arrow in arrows {
    let (tip, dir, style) = arrow
    guard style.place(tip, tip - dir, width) is Some((mark, stop)) else {
      return None
    }
    let back = tip.dist(stop)
    if printed is Some(line) && lines is [(_, role)] {
      // It stops at a filled arrowhead's base: on to a shorter mark.
      if back < ARROW_MM - SAME_POINT_MM {
        line.push(stop)
      }
      lines = [(line, role)]
    } else {
      for line in lines {
        stop_at_base(line.0, tip, dir, back)
      }
    }
    printed = None
    marks.append(mark)
  }
  let items = []
  let painted = []
  for one in lines {
    let (line, measured) = one
    let runs = match (d.kind.is_angle(), boxes) {
      (true, [box, ..]) =>
        @geom.polyline_outside_rect(line, box, GAP_MM + width * 0.5)
      _ => [line]
    }
    for run in runs {
      if polyline(run, width) is Some(item) {
        items.push(item)
      }
      if measured {
        painted.push(run)
      }
    }
  }
  items.append(marks)
  if d.role is Exact {
    for box in boxes {
      let (a, b, c, e) = box
      items.push(
        Stroke(
          path=[Line(a~, b~), Line(a=b, b=c), Line(a=c, b=e), Line(a=e, b=a)],
          closed=true,
          width~,
          pattern=None,
        ),
      )
    }
  }
  items.append(texts)
  Some({
    items,
    lines: painted,
    boxes,
    measured,
    extensions,
    by_size: found.by_size,
    by_place: found.by_place,
  })
}

///|
/// The line between the ends of two outlines or faces on the side its offset has.
fn across_piece(
  on : Array[Vec2],
  way : Way,
  d : Dimension,
  text : () -> SetText raise DrawingError,
) -> Array[Piece]? raise DrawingError {
  let side = if d.offset < 0.0 { -1.0 } else { 1.0 }
  guard across_ends(on, way, side) is Some((p, q, coords)) else { return None }
  let at = match d.text {
    Some(at) =>
      @dims.DimText::At(vec2(coords.along(at - (p + q).scale(0.5)), d.offset))
    None => Across(d.offset)
  }
  Some([linear_piece(p, q, coords, at, (None, None), text())])
}
