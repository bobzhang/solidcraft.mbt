// `crates/sketch/src/dims.rs`, continued: a dimension's sizes, its text's default
// place and its layout in lines and arrows.

///|
/// The segments a dimension's extension lines (or an angle's rays) may start from, for
/// its first and second side (`dim_reach`); `(None, None)` for the measured points.
pub type DimReach = (
  (@values.Vec2, @values.Vec2)?,
  (@values.Vec2, @values.Vec2)?,
)

///|
/// A drawn dimension (sketch coordinates).
#derive(Eq, @debug.Debug)
pub(all) struct DimLayout {
  /// Extension lines, dimension lines and arcs as polylines.
  lines : Array[Array[@values.Vec2]]
  /// Arrowheads: tip and the unit direction they point in.
  arrows : Array[(@values.Vec2, @values.Vec2)]
  /// Centre of the value text.
  text : @values.Vec2
  /// The direction the value text runs in: level (+x), or along a linear dimension's
  /// line when it is above it (`DimSizes.above`).
  text_dir : @values.Vec2
  /// How many of `lines`, from the first, are extension lines: each kind lays those
  /// out before its dimension lines and arcs.
  extensions : Int32
}

///|
/// No lines, no arrows, and zero for the text and its direction.
pub impl Default for DimLayout with fn default() {
  {
    lines: [],
    arrows: [],
    text: @values.vec2_zero,
    text_dir: @values.vec2_zero,
    extensions: 0,
  }
}

///|
/// The sizes a dimension is laid out with, in its frame's units: `DimSizes::screen` on
/// screen, paper millimetres on a drawing.
#derive(Eq, @debug.Debug)
pub(all) struct DimSizes {
  /// An arrowhead's length.
  arrow : Double
  /// The gap between what is measured and an extension line.
  gap : Double
  /// How far an extension line runs past the dimension line.
  overshoot : Double
  /// How far across a linear dimension's text sits when it has no place of its own.
  /// The other kinds' default places are the same fractions of it as on screen.
  offset : Double
  /// A linear dimension's text above an unbroken dimension line (ISO 129-1), instead of
  /// level in a break in it.
  above : Bool
}

///|
/// A pixel size that isn't a finite number above 0 counts as 1.
fn usable_px(px : Double) -> Double {
  if @values.is_finite(px) && px > 0.0 {
    px
  } else {
    1.0
  }
}

///|
/// On screen, where one pixel is `px` long in the sketch: a 9 px arrowhead, a 3 px gap,
/// a 4 px overshoot and the text 22 px across, level in the line. A `px` that isn't a
/// finite number above 0 counts as 1.
pub fn DimSizes::screen(px : Double) -> DimSizes {
  let px = usable_px(px)
  {
    arrow: 9.0 * px,
    gap: 3.0 * px,
    overshoot: 4.0 * px,
    offset: 22.0 * px,
    above: false,
  }
}

///|
/// Each size as on a screen of 1 px unless it is a finite number above 0 and at most
/// `MAX_COORD` (the largest length a sketch takes, so sums of sizes stay finite): a bad
/// style can't make a bad layout.
fn DimSizes::usable(self : DimSizes) -> DimSizes {
  let one = DimSizes::screen(1.0)
  let or = (v : Double, fallback : Double) => {
    if @values.is_finite(v) && v > 0.0 && v <= @sketch.MAX_COORD {
      v
    } else {
      fallback
    }
  }
  {
    arrow: or(self.arrow, one.arrow),
    gap: or(self.gap, one.gap),
    overshoot: or(self.overshoot, one.overshoot),
    offset: or(self.offset, one.offset),
    above: self.above,
  }
}

///|
/// The linear frame a `DimFrame::HalfAxis` is drawn as for the stored text `t`: to the
/// end on the text's side, with `t` re-expressed for that frame.
fn half_axis_side(
  center : @values.Vec2,
  dir : @values.Vec2,
  len : Double,
  t : @values.Vec2,
) -> (DimFrame, @values.Vec2) {
  let dir = if t.dot(dir) < 0.0 { -dir } else { dir }
  let linear = Linear(p0=center, p1=center + dir.scale(len), dir~)
  (linear, encode_text(linear, center + t))
}

///|
/// The default text place of a dimension: a linear one on the side of its points away
/// from `away` (the centre of the geometry it measures), the others where `dim_layout`
/// puts them. `half` is the half size of the text box (sketch units): the text sits far
/// enough out that its box stays clear of the measured points (#12482).
pub fn default_text(
  f : DimFrame,
  away : @values.Vec2,
  px : Double,
  half : @values.Vec2,
) -> @values.Vec2? {
  guard f is Linear(p0~, p1~, dir~) else { return None }
  let side = if ((p0 + p1).scale(0.5) - away).dot(dir.perp()) < -1.0e-9 {
    -1.0
  } else {
    1.0
  }
  // A pixel size that isn't a finite number above 0 counts as 1, as in the layout.
  Some(@values.vec2(0.0, side * linear_offset(dir, usable_px(px), half)))
}

///|
/// How far across from its measured points a linear dimension's unplaced text sits: 22
/// pixels, or more when the text box (drawn level on screen, `half` its half size)
/// reaches further across `dir` than that, so the box keeps 8 pixels clear of the
/// measured line.
fn linear_offset(
  dir : @values.Vec2,
  px : Double,
  half : @values.Vec2,
) -> Double {
  let n = dir.perp()
  let across = half.x.abs() * n.x.abs() + half.y.abs() * n.y.abs()
  let across = if @values.is_finite(across) { across } else { 0.0 }
  (22.0 * px).fmax(across + 8.0 * px)
}

///|
/// The text offset `dim_layout_reaching` uses when a dimension's text was never placed:
/// frame-relative, as in `encode_text`. `half` is the half size of the text box.
pub fn default_text_offset(
  f : DimFrame,
  px : Double,
  half : @values.Vec2,
) -> @values.Vec2 {
  match f {
    Linear(dir~, ..) => @values.vec2(0.0, linear_offset(dir, px, half))
    // Where a linear dimension to the minor axis end puts it.
    HalfAxis(dir~, len~, ..) =>
      dir.scale(len * 0.5) + dir.perp().scale(linear_offset(dir, px, half))
    Radial(radius~, ..) =>
      @values.vec2(1.0, 1.0).scale((radius + 18.0 * px) * FRAC_1_SQRT_2)
    Angular(d0~, sweep~, ..) => bisector(d0, sweep).scale(48.0 * px)
    ArcLength(radius~, start~, sweep~, ..) =>
      @geom.from_angle(start + sweep * 0.5).scale(radius + 20.0 * px)
  }
}

///|
/// The unit direction halfway round an angle from the unit `d0` by `sweep`, where its
/// text sits unless it is placed.
fn bisector(d0 : @values.Vec2, sweep : Double) -> @values.Vec2 {
  @geom.from_angle(d0.angle() + sweep * 0.5)
}

///|
/// Points along an arc around `c` (counter-clockwise from `a0` by `sweep`).
fn arc_pts(
  c : @values.Vec2,
  r : Double,
  a0 : Double,
  sweep : Double,
) -> Array[@values.Vec2] {
  // 2 to 200 pieces; 2 where `sweep` is not a number.
  let steps = (sweep.abs() / 0.08).ceil()
  let n = if steps >= 200.0 {
    200
  } else if steps > 2.0 {
    steps.to_int()
  } else {
    2
  }
  Array::makei(n + 1, i => {
    c + @geom.from_angle(a0 + sweep * i.to_double() / n.to_double()).scale(r)
  })
}

///|
/// The arc around `c` from the nearer end of the arc (`start`, counter-clockwise by
/// `sweep`) to angle `at`, and `over` past it; None when `at` lies on the arc.
fn arc_extension(
  c : @values.Vec2,
  r : Double,
  start : Double,
  sweep : Double,
  at : Double,
  over : Double,
) -> Array[@values.Vec2]? {
  if !(r > 0.0 &&
    @values.is_finite(r) &&
    @values.is_finite(sweep) &&
    @values.is_finite(at)) {
    return None
  }
  let ta = rem_euclid(at - start, TAU)
  if ta <= sweep + 1.0e-9 {
    return None
  }
  let past = over / r
  let after_end = ta - sweep
  let before_start = TAU - ta
  if after_end <= before_start {
    Some(arc_pts(c, r, start + sweep, after_end + past))
  } else {
    Some(arc_pts(c, r, at - past, before_start + past))
  }
}

///|
/// Where an extension line from what it measures at `p` out to `q` starts: `gap` along
/// it, or at `q` when that is nearer. At `p` when they meet. A drawing's ordinate
/// leaders start by this rule too.
pub fn extension_start(
  p : @values.Vec2,
  q : @values.Vec2,
  gap : Double,
) -> @values.Vec2 {
  let v = q - p
  match v.normalized() {
    Some(u) => p + u.scale(gap.fmin(v.len()))
    None => p
  }
}

///|
/// How close to a gap clear of its view's lines an ordinate leader's start counts as
/// clear: rounding.
const CLEAR_MM : Double = 1.0e-6

///|
/// The fewest millimetres a leader's start moves on along it in each step of
/// `clear_start`'s search.
const CLEAR_STEP_MM : Double = 1.0e-4

///|
/// The most steps of that search: a leader across a whole sheet in its smallest steps.
const CLEAR_STEPS : Int32 = 100000

///|
/// Where a leader from `p` running along `u` (a unit direction), `across` of it signed
/// along `u` to where it ends or turns, starts, `gap` being the drawing's
/// extension-line gap: as an extension line does, a gap along it (`extension_start`),
/// and on past any of `lines` it runs along, until it is a gap clear of them all, so it
/// is never drawn over an object line and leaves a visible gap from the outline (ASME
/// Y14.5). A leader can cross a line further out. Where it ends when it is never clear
/// before then; a gap along `u` when it ends before its point.
pub fn clear_start(
  p : @values.Vec2,
  u : @values.Vec2,
  across : Double,
  lines : ArrayView[@values.Seg2],
  gap : Double,
) -> @values.Vec2 {
  if across.is_nan() || across <= 0.0 {
    return p + u.scale(gap)
  }
  let to = p + u.scale(across)
  let length = across
  let first = extension_start(p, to, gap)
  let corridor = @geom.Aabb2::from_iter([p, to].iter()).inflated(gap)
  let near = lines.iter().filter(seg => seg.bounds().meets(corridor)).collect()
  if near.is_empty() {
    return first
  }
  // A straight line it runs along, from the leader's point: past its far end.
  let mut t = p.dist(first)
  for seg in near {
    if @geom.along_line(p, u, seg) is Some((a, b)) {
      t = t.fmax(a.fmax(b))
    }
  }
  // Then on until it is a gap clear of every line: no nearer start can be, as a point
  // moved by `d` along the leader comes at most `d` nearer a line.
  for _ in 0..<CLEAR_STEPS {
    if t >= length {
      return to
    }
    let at = p + u.scale(t)
    let clear = near
      .iter()
      .fold(init=@double.infinity, (m, seg) => m.fmin(seg.distance_to(at)))
    if !@values.is_finite(clear) || clear >= gap - CLEAR_MM {
      break
    }
    t += (gap - clear).fmax(CLEAR_STEP_MM)
  }
  p + u.scale(t.fmin(length))
}

///|
/// `seg` turned back by the turn whose sine and cosine are `sin` and `cos`: a drawing
/// view's piece of line on paper, on the view's own axes.
pub fn turned_back(
  seg : @values.Seg2,
  sin : Double,
  cos : Double,
) -> @values.Seg2 {
  let back = (p : @values.Vec2) => {
    @values.vec2(cos * p.x + sin * p.y, -sin * p.x + cos * p.y)
  }
  seg.mapped(back, @profile.ArcMap::turn(-@det.atan2(sin, cos), false))
}

///|
/// The point of segment `s` nearest `q`.
fn nearest_on(
  s : (@values.Vec2, @values.Vec2),
  q : @values.Vec2,
) -> @values.Vec2 {
  let d = s.1 - s.0
  let l2 = d.dot(d)
  if !(l2 > 1.0e-24) {
    return s.0
  }
  s.0 + d.scale(((q - s.0).dot(d) / l2).fclamp(0.0, 1.0))
}

///|
/// How far the ray from `vertex` along `u` reaches the segment `s`: the distance to the
/// point of `s` on the ray's line, negative when that point lies behind the vertex. Zero
/// when the segment does not lie on the ray's line, as when the two lines are parallel
/// and have no vertex to meet at.
fn ray_reach(
  vertex : @values.Vec2,
  u : @values.Vec2,
  s : (@values.Vec2, @values.Vec2),
) -> Double {
  let d = nearest_on(s, vertex) - vertex
  let along = d.dot(u)
  if (d - u.scale(along)).len() > 1.0e-6 * (1.0 + along.abs()) {
    return 0.0
  }
  along
}

///|
/// How far a line from the centre of an upright text box of half size `half` runs along
/// the unit `u` before it leaves the box. An axis `u` doesn't move along gives `h / 0`
/// (infinite, or NaN for an empty box), which `fmin` passes over.
fn box_exit(half : @values.Vec2, u : @values.Vec2) -> Double {
  (half.x / u.x.abs()).fmin(half.y / u.y.abs())
}

///|
/// How far a linear dimension's line runs on past an arrow that is outside, in arrow
/// lengths.
const TAIL : Double = 1.8

///|
/// How far an angle's arc runs on past an arrow that is outside, in arrow lengths.
const ARC_TAIL : Double = 2.0

///|
/// Half a dimension's text along its line where that runs along the unit `dir` (level,
/// or running along it when `above`), and a gap.
fn half_along(
  sizes : DimSizes,
  dir : @values.Vec2,
  half : @values.Vec2,
) -> Double {
  let text = if sizes.above {
    half.x
  } else {
    half.x * dir.x.abs() + half.y * dir.y.abs()
  }
  text + sizes.gap
}

///|
/// Whether a dimension's arrows go inside its `span` (a length along its line or arc):
/// it holds them and its text, and the text, `s` along from the middle and `along` half
/// long (`half_along`), lies between them.
fn fits(span : Double, s : Double, along : Double, arrow : Double) -> Bool {
  span > 2.0 * arrow + 2.0 * along && s.abs() + along <= span * 0.5
}

///|
/// Where `dim_layout_sized` puts a dimension's text, from its frame's origin.
#derive(Eq, @debug.Debug)
pub(all) enum DimText {
  /// The default place (`default_text_offset`).
  Default
  /// A place of its own.
  At(@values.Vec2)
  /// A linear dimension's text this far across its line, and along it in the middle when
  /// it fits between the arrows, or else beyond the arrow at the line's `dir` end, a gap
  /// past the arrow's tail (ISO 129-1). An angle's text this far out from its vertex, in
  /// the middle of its arc when it fits there, or else beyond the arrow at the arc's
  /// counter-clockwise end, a gap past the arrow's tail along the arc's tangent there.
  /// The other kinds take their default place.
  Across(Double)
}

///|
/// Lay a dimension out. `text` is the stored text position (None: the default place),
/// `px` the sketch length of one screen pixel and `half` the half size of the text box
/// (sketch units), which the dimension line leaves a gap for.
pub fn dim_layout(
  f : DimFrame,
  text : @values.Vec2?,
  px : Double,
  half : @values.Vec2,
) -> DimLayout {
  dim_layout_reaching(f, text, px, half, (None, None))
}

///|
/// `dim_layout` with the extension lines of a linear dimension starting from the nearest
/// point of the geometry in `reach` (`dim_reach`) instead of the measured points, and an
/// angle dimension's rays reaching the lines they measure.
pub fn dim_layout_reaching(
  f : DimFrame,
  text : @values.Vec2?,
  px : Double,
  half : @values.Vec2,
  reach : DimReach,
) -> DimLayout {
  let text = match text {
    Some(t) => At(t)
    None => Default
  }
  dim_layout_sized(f, text, DimSizes::screen(px), half, reach)
}

///|
/// `dim_layout_reaching` with its sizes given: on paper, a drawing's in millimetres.
/// `half` is the text box's half size in the text's own direction
/// (`DimLayout.text_dir`).
pub fn dim_layout_sized(
  f : DimFrame,
  text : DimText,
  sizes : DimSizes,
  half : @values.Vec2,
  reach : DimReach,
) -> DimLayout {
  let sizes = sizes.usable()
  // The default text places as on screen, in 22nds of the offset: a linear one 22
  // across, the others 18, 48 and 20 out.
  let px = sizes.offset / 22.0
  // A text box is no larger than a sketch can be.
  let size = (h : Double) => {
    if @values.is_finite(h) {
      h.fclamp(0.0, @sketch.MAX_COORD)
    } else {
      0.0
    }
  }
  let half = @values.vec2(size(half.x), size(half.y))
  // The text's place from the frame's origin.
  let t = match (text, f) {
    (At(t), _) => t
    (Across(h), Linear(..)) => @values.vec2(0.0, h)
    (Across(h), Angular(d0~, sweep~, ..)) => bisector(d0, sweep).scale(h)
    (Default | Across(_), _) => default_text_offset(f, px, half)
  }
  match f {
    HalfAxis(center~, dir~, len~) => {
      let (linear, t) = half_axis_side(center, dir, len, t)
      dim_layout_sized(linear, At(t), sizes, half, reach)
    }
    Linear(p0~, p1~, dir~) =>
      linear_layout(p0, p1, dir, t, text is Across(_), sizes, half, reach)
    Radial(center~, radius~, diameter~, arc~) =>
      radial_layout(center, radius, diameter, arc, t, sizes, half)
    Angular(vertex~, d0~, sweep~) =>
      angular_layout(
        vertex,
        d0,
        sweep,
        t,
        text is Across(_),
        sizes,
        half,
        reach,
      )
    ArcLength(center~, radius~, start~, sweep~) =>
      arc_length_layout(center, radius, start, sweep, t, sizes)
  }
}

///|
/// A linear dimension with its text at `t`, (along, across) from the middle of its
/// points; `free` when it has no place along the line (`DimText::Across`).
fn linear_layout(
  p0 : @values.Vec2,
  p1 : @values.Vec2,
  dir : @values.Vec2,
  t : @values.Vec2,
  free : Bool,
  sizes : DimSizes,
  half : @values.Vec2,
  reach : DimReach,
) -> DimLayout {
  let { arrow, gap, overshoot: over, .. } = sizes
  let lines = []
  let arrows = []
  let n = dir.perp()
  let m = (p0 + p1).scale(0.5)
  let h = t.y
  // The dimension line sits `h` across from the middle of the measured points.
  let q0 = p0 + n.scale(h - (p0 - m).dot(n))
  let q1 = p1 + n.scale(h - (p1 - m).dot(n))
  for side in [(p0, q0, reach.0), (p1, q1, reach.1)] {
    let (p, q, r) = side
    let p = match r {
      Some(r) => nearest_on(r, q)
      None => p
    }
    if (q - p).normalized() is Some(u) {
      lines.push([extension_start(p, q, gap), q + u.scale(over)])
    }
  }
  let extensions = lines.length()
  let len = (q1 - q0).dot(dir)
  let (lo, hi) = if len >= 0.0 { (q0, q1) } else { (q1, q0) }
  let span = len.abs()
  let along = half_along(sizes, dir, half)
  // A text with no place along the line that doesn't fit between the arrows goes beyond
  // the one at the `dir` end, a gap past its tail.
  let beyond = span * 0.5 + arrow * TAIL + along
  let s = if free && !fits(span, 0.0, along, arrow) && @values.is_finite(beyond) {
    beyond
  } else {
    t.x
  }
  let tc = m + n.scale(h) + dir.scale(s)
  let mut text = tc
  let mut text_dir = @values.vec2_x
  if sizes.above {
    // Along the line, read from the bottom of the sheet or, for a vertical line, from
    // the right, `gap` clear of the line on its upper side.
    text_dir = if dir.x.abs() > 1.0e-9 {
      dir.scale(if dir.x < 0.0 { -1.0 } else { 1.0 })
    } else {
      @values.vec2(0.0, 1.0)
    }
    text = text + text_dir.perp().scale(gap + half.y)
  }
  // The line stops where it meets the text box (`meet`): `along` for text above it, the
  // box's edge along the line for level text.
  let meet = if sizes.above { along } else { box_exit(half, dir) + gap }
  if fits(span, s, along, arrow) {
    // Arrows inside, pointing out, the line broken around level text.
    arrows.push((lo, -dir))
    arrows.push((hi, dir))
    if sizes.above {
      lines.push([lo, hi])
    } else {
      lines.push([lo, tc - dir.scale(meet)])
      lines.push([tc + dir.scale(meet), hi])
    }
  } else {
    // Too tight (or the text pulled out): arrows outside pointing in, short tails.
    arrows.push((lo, dir))
    arrows.push((hi, -dir))
    let tail = arrow * TAIL
    lines.push([lo - dir.scale(tail), hi + dir.scale(tail)])
    // A text outside the extension lines gets a leader along the line.
    let reach = (tc - m - n.scale(h)).dot(dir)
    if reach.abs() > span * 0.5 + tail {
      let way = if reach > 0.0 { 1.0 } else { -1.0 }
      let end = if reach > 0.0 {
        hi + dir.scale(tail)
      } else {
        lo - dir.scale(tail)
      }
      // Level text ends the leader where it meets the text box; text above it has the
      // leader run on under it.
      let side = if sizes.above { way } else { -way }
      lines.push([end, tc + dir.scale(meet * side)])
    }
  }
  { lines, arrows, text, text_dir, extensions, }
}

///|
/// A radius or diameter with its text at `t` from the centre.
fn radial_layout(
  center : @values.Vec2,
  radius : Double,
  diameter : Bool,
  arc : (Double, Double)?,
  t : @values.Vec2,
  sizes : DimSizes,
  half : @values.Vec2,
) -> DimLayout {
  let lines = []
  let u = unit(t, @values.vec2(1.0, 1.0).scale(FRAC_1_SQRT_2))
  let d = t.len()
  let at = center + u.scale(radius)
  // An arrow past the ends of an arc points at the arc's extension (#3393).
  if arc is Some((start, sweep)) {
    let tips = if diameter { [u, -u] } else { [u] }
    for tip in tips {
      if arc_extension(
          center,
          radius,
          start,
          sweep,
          tip.angle(),
          sizes.overshoot,
        )
        is Some(ext) {
        lines.push(ext)
      }
    }
  }
  let extensions = lines.length()
  // The leader stops where it meets the (level) text box.
  let rim = box_exit(half, u) + sizes.gap
  let from = if diameter { center - u.scale(radius) } else { center }
  if d > radius {
    // Leader from the far side (or centre) out to the text, arrows on the rim.
    lines.push([from, center + u.scale((d - rim).fmax(radius))])
  } else {
    // Text inside: the line runs rim to rim (or centre to rim) around it.
    let t0 = (d - rim).fmax(0.0)
    let start_d = if diameter { -radius } else { 0.0 }
    if t0 > start_d {
      lines.push([from, center + u.scale(t0)])
    }
    if d + rim < radius {
      lines.push([center + u.scale(d + rim), at])
    }
  }
  let arrows = [(at, u)]
  if diameter {
    arrows.push((center - u.scale(radius), -u))
  }
  { lines, arrows, text: center + t, text_dir: @values.vec2_x, extensions, }
}

///|
/// An angle with its text at `t` from the vertex; `free` when it has no place along the
/// arc (`DimText::Across`).
fn angular_layout(
  vertex : @values.Vec2,
  d0 : @values.Vec2,
  sweep : Double,
  t : @values.Vec2,
  free : Bool,
  sizes : DimSizes,
  half : @values.Vec2,
  reach : DimReach,
) -> DimLayout {
  let { arrow, gap, overshoot: over, .. } = sizes
  let lines = []
  let a0 = d0.angle()
  let r = t.len().fmax(arrow)
  // Extension rays from the vertex out past the arc, reaching the lines they measure
  // (#15610): two lines that do not meet have their vertex where their extensions cross,
  // far from them, and the rays are what keeps the dimension attached.
  for side in [(a0, reach.0), (a0 + sweep, reach.1)] {
    let (a, seg) = side
    let u = @geom.from_angle(a)
    let along = match seg {
      Some(s) => ray_reach(vertex, u, s)
      None => 0.0
    }
    let from = if along < 0.0 { along } else { (r * 0.15).fmin(gap * 3.0) }
    let to = if along > r + over { along } else { r + over }
    lines.push([vertex + u.scale(from), vertex + u.scale(to)])
  }
  let extensions = lines.length()
  let arc_len = r * sweep
  // A text with no place along the arc that doesn't fit on it between the arrows goes
  // beyond the one at the counter-clockwise end, as a linear one does: from its tip along
  // the arc's tangent out of the angle (`out_dir`), its tail, a gap and half the level
  // text. Its box is then past the line through the vertex and that tip, where no part of
  // the angle reaches, and the tail's arc, which runs no further along `out_dir` than its
  // own length, stays short of it (#13937).
  let first = @geom.from_angle(a0)
  let end = @geom.from_angle(a0 + sweep)
  let out_dir = end.perp()
  let level = { ..sizes, above: false, }
  let beyond = if free &&
    !fits(
      arc_len,
      0.0,
      half_along(level, bisector(d0, sweep).perp(), half),
      arrow,
    ) {
    Some(
      vertex +
      end.scale(r) +
      out_dir.scale(ARC_TAIL * arrow + half_along(level, out_dir, half)),
    )
  } else {
    None
  }
  let arrows = if arc_len > 2.5 * arrow && beyond is None {
    lines.push(arc_pts(vertex, r, a0, sweep))
    [(vertex + first.scale(r), -first.perp()), (vertex + end.scale(r), out_dir)]
  } else {
    // A narrow angle, or its text beyond: arrows outside the sector pointing in.
    let tail = ARC_TAIL * arrow / r
    lines.push(arc_pts(vertex, r, a0 - tail, sweep + 2.0 * tail))
    [(vertex + first.scale(r), first.perp()), (vertex + end.scale(r), -out_dir)]
  }
  let text = match beyond {
    Some(at) => at
    None => {
      // Text placed beyond the sector: the arc reaches round to it.
      let ta = rem_euclid(t.angle() - a0, TAU)
      if ta > sweep {
        let (from, by) = if ta - sweep < TAU - ta {
          (a0 + sweep, ta - sweep)
        } else {
          (t.angle(), TAU - ta)
        }
        lines.push(arc_pts(vertex, r, from, by))
      }
      vertex + t
    }
  }
  { lines, arrows, text, text_dir: @values.vec2_x, extensions, }
}

///|
/// The length of an arc with its text at `t` from the centre.
fn arc_length_layout(
  center : @values.Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
  t : @values.Vec2,
  sizes : DimSizes,
) -> DimLayout {
  let { arrow, gap, overshoot: over, .. } = sizes
  let r = t.len().fmax(arrow)
  let (from, to) = if r >= radius {
    (radius + gap, r + over)
  } else {
    (radius - gap, r - over)
  }
  let first = @geom.from_angle(start)
  let last = @geom.from_angle(start + sweep)
  let lines = [first, last].map(u => {
    [center + u.scale(from), center + u.scale(to)]
  })
  let extensions = lines.length()
  lines.push(arc_pts(center, r, start, sweep))
  {
    lines,
    arrows: [
      (center + first.scale(r), -first.perp()),
      (center + last.scale(r), last.perp()),
    ],
    text: center + t,
    text_dir: @values.vec2_x,
    extensions,
  }
}
