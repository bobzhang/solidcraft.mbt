// `crates/sketch/src/dims.rs`: where a sketch dimension is drawn: extension lines
// from the measured geometry, the dimension line (or arc) with its arrows, and the
// value text. Shared by the UI (drawing and hit testing) and the engine (storing a
// dragged text position), all in sketch coordinates, and by drawings in paper
// millimetres (`DimSizes`).
//
// A dimension's text position is kept relative to its own frame
// (`Constraint.text`), so it follows the geometry: for a linear dimension it is
// (along, across) from the middle of the measured points, for the others an offset
// from the centre or the vertex.
//
// This file: what a dimension measures, which edge and axis a click picks, and
// where its text is. `layout.mbt` draws it.

///|
/// What a dimension measures, in a form that can be drawn.
#derive(Eq, @debug.Debug)
pub(all) enum DimFrame {
  /// The distance from `p0` to `p1` along the unit direction `dir` (aligned,
  /// horizontal or vertical).
  Linear(p0~ : @values.Vec2, p1~ : @values.Vec2, dir~ : @values.Vec2)
  /// Radius or diameter of a circle or arc. `arc` is the arc's (start angle,
  /// counter-clockwise sweep), None for a full circle: an arrow past the arc's ends
  /// gets an extension of the arc.
  Radial(
    center~ : @values.Vec2,
    radius~ : Double,
    diameter~ : Bool,
    arc~ : (Double, Double)?,
  )
  /// The angle at `vertex` from the unit ray `d0`, counter-clockwise by `sweep`
  /// radians.
  Angular(vertex~ : @values.Vec2, d0~ : @values.Vec2, sweep~ : Double)
  /// Length along an arc around `center` from angle `start` by `sweep`.
  ArcLength(
    center~ : @values.Vec2,
    radius~ : Double,
    start~ : Double,
    sweep~ : Double,
  )
  /// An ellipse's minor half-axis: `len` from `center` along the unit `dir` or
  /// against it, drawn as a linear dimension to the minor axis end on the text's
  /// side, as the distance to that end is when the ellipse has its axes. The text is
  /// stored from `center`, as a radius's is, so a radius placed before it was drawn
  /// this way keeps its text.
  HalfAxis(center~ : @values.Vec2, dir~ : @values.Vec2, len~ : Double)
}

///|
fn line_ends(sk : @sketch.Sketch, l : Int32) -> (@values.Vec2, @values.Vec2)? {
  guard sk.curves.get(l) is Some({ kind: Line(a~, b~), .. }) else {
    return None
  }
  guard (sk.point(a), sk.point(b)) is (Some(a), Some(b)) else { return None }
  Some((a, b))
}

///|
fn is_round(sk : @sketch.Sketch, c : Int32) -> Bool {
  sk.curves.get(c) is Some({ kind: Circle(..) | Arc(..), .. })
}

///|
/// The centre and radius of a circle or arc.
fn round(sk : @sketch.Sketch, c : Int32) -> (@values.Vec2, Double)? {
  guard (sk.center(c), sk.radius(c)) is (Some(centre), Some(radius)) else {
    return None
  }
  Some((centre, radius))
}

///|
/// The arc a circle or arc is, as (centre, radius, start, sweep): the first of its
/// `Sketch::segs` where that is an arc. `None` for any other curve.
fn arc_of(
  sk : @sketch.Sketch,
  c : Int32,
) -> (@values.Vec2, Double, Double, Double)? {
  match sk.curves.get(c) {
    Some({ kind: Circle(c~, r~), .. }) =>
      sk.point(c).map(center => (center, r, 0.0, TAU))
    Some({ kind: Arc(..), .. }) =>
      if @sketch.line_or_arc_seg(sk, c)
        is Some(Arc(center~, radius~, start~, sweep~)) {
        Some((center, radius, start, sweep))
      } else {
        None
      }
    _ => None
  }
}

///|
/// Whether a click at `at` on circle or arc `c` lies on its far side from `other`, a
/// line or another circle or arc: clearly in the half of the circle that faces away
/// from it (#26202). A dimension between them then goes to the far edge of `c`.
/// False for any other pair, when the side cannot be told (`other` passes through the
/// centre of `c`, or the centres coincide) and when one circle lies inside the other.
pub fn picked_far_side(
  sk : @sketch.Sketch,
  c : Int32,
  other : Int32,
  at : @values.Vec2,
) -> Bool {
  if c == other || !is_round(sk, c) {
    return false
  }
  guard round(sk, c) is Some((centre, radius)) else { return false }
  if line_ends(sk, other) is Some((a, b)) {
    far_half_from_line(centre, radius, a, b, at)
  } else if is_round(sk, other) && round(sk, other) is Some((o, r)) {
    far_half_from_circle(centre, radius, o, r, at)
  } else {
    false
  }
}

///|
/// `picked_far_side` for a dimension that measures along `axis`. Along x or y between
/// two circles or arcs, the edge measured is the leftmost or rightmost point (the
/// lowest or the highest), so the click picks it by which side of the centre it lies
/// on along the axis: the side away from the other circle is the far edge. Where that
/// side cannot be told, and for an aligned dimension or any other pair, it is
/// `picked_far_side`.
pub fn picked_far_side_along(
  sk : @sketch.Sketch,
  c : Int32,
  other : Int32,
  at : @values.Vec2,
  axis : LinearAxis,
) -> Bool {
  if (axis.dir(), sk.center(c), sk.center(other))
    is (Some(dir), Some(centre), Some(o)) &&
    c != other &&
    is_round(sk, c) &&
    is_round(sk, other) &&
    far_side_along(centre, o, at, dir) is Some(far) {
    far
  } else {
    picked_far_side(sk, c, other, at)
  }
}

///|
/// Whether a click at `at` on circle or arc `c` picks its far edge for a dimension
/// from point `p` that measures along `axis`: aligned, the half that faces away from
/// the point; along x or y, the side of the centre away from it. False for any other
/// curve.
pub fn picked_far_edge_from_point(
  sk : @sketch.Sketch,
  c : Int32,
  p : Int32,
  at : @values.Vec2,
  axis : LinearAxis,
) -> Bool {
  guard is_round(sk, c) &&
    round(sk, c) is Some((centre, radius)) &&
    sk.point(p) is Some(point) else {
    return false
  }
  far_edge_from_point(centre, radius, point, at, axis.dir())
}

///|
/// A dimension from a point to the near edge of a circle or arc, told again which
/// side of that edge its point lies on now: a reference dimension follows its point
/// across the edge, and one that starts to drive must hold the point where it is. Any
/// other dimension is returned as it is. (The original changes `kind` in place.)
pub fn settle_point_side(
  sk : @sketch.Sketch,
  kind : @sketch.ConstraintKind,
) -> @sketch.ConstraintKind {
  guard kind is PointCircleDistance(p~, c~, value~, far=false, axis~, ..) &&
    round(sk, c) is Some((centre, r)) &&
    sk.point(p) is Some(point) else {
    return kind
  }
  let inside = apart_along(centre, point, axis.dir()).0 < r
  PointCircleDistance(p~, c~, value~, inside~, far=false, axis~)
}

///|
/// A linear frame from `p0` to `p1` along the line between them.
fn aligned(p0 : @values.Vec2, p1 : @values.Vec2) -> DimFrame {
  Linear(p0~, p1~, dir=unit(p1 - p0, @values.vec2_x))
}

///|
/// The frame of a dimension constraint (None for geometric constraints).
pub fn dim_frame(sk : @sketch.Sketch, k : @sketch.ConstraintKind) -> DimFrame? {
  match k {
    OffsetDistance(output~, ..) =>
      sk.offset_dimension_points(output).map(ends => aligned(ends.0, ends.1))
    PatternSpacing(pattern~, second~, ..) =>
      sk
      .pattern_spacing_points(pattern, second)
      .map(ends => aligned(ends.0, ends.1))
    Distance(p~, q~, ..) => {
      guard (sk.point(p), sk.point(q)) is (Some(a), Some(b)) else {
        return None
      }
      Some(aligned(a, b))
    }
    DistanceX(p~, q~, ..) => {
      guard (sk.point(p), sk.point(q)) is (Some(p0), Some(p1)) else {
        return None
      }
      Some(Linear(p0~, p1~, dir=@values.vec2_x))
    }
    DistanceY(p~, q~, ..) => {
      guard (sk.point(p), sk.point(q)) is (Some(p0), Some(p1)) else {
        return None
      }
      Some(Linear(p0~, p1~, dir=@values.vec2_y))
    }
    Length(l~, ..) => line_ends(sk, l).map(ends => aligned(ends.0, ends.1))
    LineAngle(l~, value~) => {
      guard line_ends(sk, l) is Some((a, b)) else { return None }
      if value < 0.0 {
        let d = unit(b - a, @values.vec2_x)
        Some(Angular(vertex=a, d0=d, sweep=rem_euclid(-value, TAU)))
      } else {
        Some(Angular(vertex=a, d0=@values.vec2_x, sweep=rem_euclid(value, TAU)))
      }
    }
    ArcSweep(c~, ..) => {
      guard arc_of(sk, c) is Some((center, _, start, sweep)) else {
        return None
      }
      Some(Angular(vertex=center, d0=@geom.from_angle(start), sweep~))
    }
    SlotOverallLength(a~, b~, ..) => {
      guard round(sk, a) is Some((ca, ra)) && round(sk, b) is Some((cb, rb)) else {
        return None
      }
      let dir = unit(cb - ca, @values.vec2_x)
      Some(Linear(p0=ca - dir.scale(ra), p1=cb + dir.scale(rb), dir~))
    }
    PointLineDistance(p~, l~, ..) | LinearDiameter(p~, l~, ..) => {
      guard line_ends(sk, l) is Some((a, b)) && sk.point(p) is Some(q) else {
        return None
      }
      let d = unit(b - a, @values.vec2_x)
      let foot = a + d.scale((q - a).dot(d))
      let p0 = if k is LinearDiameter(..) { foot.scale(2.0) - q } else { foot }
      Some(Linear(p0~, p1=q, dir=unit(q - foot, d.perp())))
    }
    LineCircleDistance(l~, c~, far~, ..) => {
      // From the line to the circle's edge point nearest it (beyond it when the line
      // cuts the circle), or with `far` the one farthest from it, along the line's
      // normal.
      guard line_ends(sk, l) is Some((a, b)) &&
        round(sk, c) is Some((centre, r)) else {
        return None
      }
      let d = unit(b - a, @values.vec2_x)
      let normal = unit(centre - (a + d.scale((centre - a).dot(d))), d.perp())
      let p1 = if far {
        centre + normal.scale(r)
      } else {
        centre - normal.scale(r)
      }
      let p0 = a + d.scale((p1 - a).dot(d))
      Some(Linear(p0~, p1~, dir=unit(p1 - p0, normal)))
    }
    PointCircleDistance(p~, c~, far~, axis~, ..) => {
      // From the circle's edge, where the radius through the point crosses it, to the
      // point; with `far` from the edge across the centre. Along x or y, from the
      // circle's extreme point on that side.
      guard sk.point(p) is Some(q) && round(sk, c) is Some((centre, r)) else {
        return None
      }
      let (edge, u) = circle_edge_from_point(centre, r, q, far, axis.dir())
      let dir = match axis.dir() {
        Some(dir) => dir
        None => unit(q - edge, u)
      }
      Some(Linear(p0=edge, p1=q, dir~))
    }
    CircleCircleDistance(a~, b~, circles~, axis~, ..) => {
      // Along the line through the centres, between the edge points that face each
      // other: for nested circles, where the inner one comes nearest the outer one. A
      // far edge is the edge point that faces away from the other circle. Along x or
      // y, the same edge points of the circles' reach along it: their leftmost and
      // rightmost points, or their lowest and highest.
      guard round(sk, a) is Some((ca, ra)) && round(sk, b) is Some((cb, rb)) else {
        return None
      }
      let u = apart_along(ca, cb, axis.dir()).1
      let (p0, p1) = match circles {
        Nested =>
          if ra >= rb {
            (cb + u.scale(rb), ca + u.scale(ra))
          } else {
            (ca - u.scale(ra), cb - u.scale(rb))
          }
        Apart | Crossing => (ca + u.scale(ra), cb - u.scale(rb))
        Overall => (ca - u.scale(ra), cb + u.scale(rb))
        FarA => (ca - u.scale(ra), cb - u.scale(rb))
        FarB => (ca + u.scale(ra), cb + u.scale(rb))
      }
      Some(Linear(p0~, p1~, dir=u))
    }
    Radius(c~, ..) | Diameter(c~, ..) => {
      let diameter = k is Diameter(..)
      guard sk.curves.get(c) is Some(curve) && sk.center(c) is Some(center) else {
        return None
      }
      match curve.kind {
        Ellipse(m~, r~, ..) =>
          if diameter {
            Some(Radial(center~, radius=r, diameter~, arc=None))
          } else {
            guard sk.point(m) is Some(m) else { return None }
            let dir = unit(m - center, @values.vec2_x).perp()
            Some(HalfAxis(center~, dir~, len=r))
          }
        Arc(..) => {
          guard arc_of(sk, c) is Some((_, radius, start, sweep)) else {
            return None
          }
          Some(Radial(center~, radius~, diameter~, arc=Some((start, sweep))))
        }
        _ => {
          guard sk.radius(c) is Some(radius) else { return None }
          Some(Radial(center~, radius~, diameter~, arc=None))
        }
      }
    }
    ArcLength(c~, ..) => {
      guard arc_of(sk, c) is Some((center, radius, start, sweep)) else {
        return None
      }
      Some(ArcLength(center~, radius~, start~, sweep~))
    }
    Angle(a~, b~, flip~, ..) => {
      guard line_ends(sk, a) is Some((a0, a1)) &&
        line_ends(sk, b) is Some((b0, b1)) else {
        return None
      }
      let da = unit(a1 - a0, @values.vec2_x)
      let db = unit(b1 - b0, @values.vec2_y)
      let db = if flip { -db } else { db }
      let den = da.cross(db)
      let ma = (a0 + a1).scale(0.5)
      let mb = (b0 + b1).scale(0.5)
      let vertex = if den.abs() < 1.0e-12 {
        (ma + mb).scale(0.5)
      } else {
        a0 + da.scale((b0 - a0).cross(db) / den)
      }
      // The angle from `da` to `db` equals the one from `-da` to `-db`: draw the pair
      // of rays that point at the lines themselves.
      let score = (s : Double) => {
        (ma - vertex).dot(da.scale(s)) + (mb - vertex).dot(db.scale(s))
      }
      let s = if score(1.0) >= score(-1.0) { 1.0 } else { -1.0 }
      let d0 = da.scale(s)
      let d1 = db.scale(s)
      let sweep = rem_euclid(@det.atan2(d0.cross(d1), d0.dot(d1)), TAU)
      Some(Angular(vertex~, d0~, sweep~))
    }
    _ => None
  }
}

///|
/// The frame of a dimension constraint drawn with its stored text `text`
/// (frame-relative, as in `encode_text`). An angle between two lines measures the same
/// value in two vertically opposite sectors around their crossing; its arc goes in the
/// one the text sits in (#11800), otherwise in the one whose rays point at the lines,
/// as `dim_frame` has it.
pub fn dim_frame_at(
  sk : @sketch.Sketch,
  k : @sketch.ConstraintKind,
  text : @values.Vec2?,
) -> DimFrame? {
  let frame = dim_frame(sk, k)
  if k is Angle(..) &&
    frame is Some(Angular(vertex~, d0~, sweep~)) &&
    text is Some(t) &&
    !in_sector(d0, sweep, t) &&
    in_sector(-d0, sweep, t) {
    Some(Angular(vertex~, d0=-d0, sweep~))
  } else {
    frame
  }
}

///|
/// Whether `t`, a text place from an angle's vertex, is in the sector from the unit
/// ray `d0` counter-clockwise by `sweep`: the one rule for which sector an angle is
/// drawn in, a sketch's (`dim_frame_at`) and a drawing's as its Dimension tool places
/// it.
pub fn in_sector(d0 : @values.Vec2, sweep : Double, t : @values.Vec2) -> Bool {
  t.len() > 1.0e-12 &&
  t.is_finite() &&
  rem_euclid(t.angle() - d0.angle(), TAU) <= sweep
}

///|
/// Whether a linear dimension measures the distance itself: its axis is saved only
/// when it does not (`LinearAxis::is_aligned`).
pub fn is_aligned(axis : LinearAxis) -> Bool {
  axis is Aligned
}

///|
/// The axis a linear dimension measures along once what it measures has turned a
/// quarter turn (`LinearAxis::quarter_turned`).
pub fn quarter_turned(axis : LinearAxis) -> LinearAxis {
  match axis {
    Aligned => Aligned
    Horizontal => Vertical
    Vertical => Horizontal
  }
}

///|
/// Which way a dimension between `a` and `b` (two points or a line's ends) measures
/// with its text placed at `text_at`: the sketch Dimension tool's rule, which a
/// drawing's Dimension tool shares. Across from the two, between the perpendiculars
/// through them on either side, it is the distance between them, and a little past
/// those too (a tenth of that distance), so it takes a clear pull past an end to
/// change it. Pulled past an end, the pull as seen from that end decides: up or down
/// the horizontal distance, sideways the vertical one (#257, #7295). The two meet on
/// the diagonals through the end, so each has a wide zone however shallow or steep the
/// line is. When the two already line up with an axis, it stays the distance between
/// them.
pub fn linear_axis(
  a : @values.Vec2,
  b : @values.Vec2,
  text_at : @values.Vec2,
) -> LinearAxis {
  let d = b - a
  let len = d.len()
  if d.x.abs() <= 1.0e-9 * len || d.y.abs() <= 1.0e-9 * len {
    return Aligned
  }
  guard end_passed(a, b, text_at) is Some(end) else { return Aligned }
  let pull = text_at - end
  if pull.y.abs() >= pull.x.abs() {
    Horizontal
  } else {
    Vertical
  }
}

///|
/// Which way a dimension between two circles or arcs, or from a point to one, measures
/// with its text placed at `text_at`: `linear_axis`'s rule for the two ends of their
/// reach along the line through their centres (a point is its own centre), which takes
/// in both centres and the edge points the aligned dimension `aligned` measures.
/// Across from that reach it is the aligned distance; pulled past an end, up or down
/// from it the horizontal one, sideways the vertical one.
pub fn circles_axis(
  sk : @sketch.Sketch,
  aligned : @sketch.ConstraintKind,
  text_at : @values.Vec2,
) -> LinearAxis {
  let (a, b) = match aligned {
    CircleCircleDistance(a~, b~, ..) => (sk.center(a), sk.center(b))
    PointCircleDistance(p~, c~, ..) => (sk.center(c), sk.point(p))
    _ => return Aligned
  }
  guard (a, b, dim_frame(sk, aligned))
    is (Some(ca), Some(cb), Some(Linear(p0~, p1~, dir~))) else {
    return Aligned
  }
  match extent_along([ca, cb, p0, p1], dir) {
    Some((back, front)) => linear_axis(back, front, text_at)
    None => Aligned
  }
}

///|
/// The stored text position for text centred at `at`.
pub fn encode_text(f : DimFrame, at : @values.Vec2) -> @values.Vec2 {
  match f {
    Linear(p0~, p1~, dir~) => {
      let m = (p0 + p1).scale(0.5)
      @values.vec2((at - m).dot(dir), (at - m).dot(dir.perp()))
    }
    Radial(center~, ..) | ArcLength(center~, ..) | HalfAxis(center~, ..) =>
      at - center
    Angular(vertex~, ..) => at - vertex
  }
}

///|
/// The text centre a stored text position `stored` stands for: the inverse of
/// `encode_text`.
pub fn decode_text(f : DimFrame, stored : @values.Vec2) -> @values.Vec2 {
  match f {
    Linear(p0~, p1~, dir~) => from_frame((p0 + p1).scale(0.5), dir, stored)
    Radial(center~, ..) | ArcLength(center~, ..) | HalfAxis(center~, ..) =>
      center + stored
    Angular(vertex~, ..) => vertex + stored
  }
}

///|
/// Per point: the centre of the connected geometry it belongs to (points joined by
/// curves), which a dimension's default place keeps away from.
pub fn chain_centres(sk : @sketch.Sketch) -> Array[@values.Vec2] {
  let n = sk.points.length()
  let parent = Array::makei(n, i => i)
  for c in sk.curves {
    let ids = c.kind.point_ids()
    for i in 1..<ids.length() {
      @union_find.union(parent, ids[i - 1], ids[i])
    }
  }
  let sum = Array::make(n, (@values.vec2_zero, 0))
  let roots = Array::makei(n, i => @union_find.find(parent, i))
  for i, r in roots {
    if sum.get(r) is Some((s, k)) {
      sum[r] = (s + sk.points[i].pos, k + 1)
    }
  }
  roots.map(r => {
    match sum.get(r) {
      Some((s, k)) => s.over((if k > 1 { k } else { 1 }).to_double())
      None => @values.vec2_zero
    }
  })
}

///|
/// The lines a dimension's two extension lines may start from (#1361), for its `p0`
/// and `p1` sides: a dimension to a line reaches the nearest part of that line, not
/// the foot of the measured point, and a dimension between two parallel lines reaches
/// the nearest part of the line whose end it measures from. An angle dimension's two
/// rays reach the lines it measures (#15610). `None` for a side that measures a point.
pub fn dim_reach(sk : @sketch.Sketch, k : @sketch.ConstraintKind) -> DimReach {
  let (p, l, to_line) = match k {
    PointLineDistance(p~, l~, ..) => (p, l, true)
    LinearDiameter(p~, l~, ..) => (p, l, false)
    LineCircleDistance(l~, ..) => return (line_ends(sk, l), None)
    Angle(a~, b~, ..) => return (line_ends(sk, a), line_ends(sk, b))
    _ => return (None, None)
  }
  guard line_ends(sk, l) is Some((a, b)) else { return (None, None) }
  let d = b - a
  // A line ending at `p` that runs parallel to `l`.
  let mut parallel = None
  for i, c in sk.curves {
    if c.kind is Line(a=pa, b=pb) &&
      i != l &&
      (pa == p || pb == p) &&
      line_ends(sk, i) is Some((u, v)) {
      let e = v - u
      if e.len() > 1.0e-12 && d.cross(e).abs() <= 1.0e-9 * d.len() * e.len() {
        parallel = Some((u, v))
        break
      }
    }
  }
  (if to_line { Some((a, b)) } else { None }, parallel)
}
