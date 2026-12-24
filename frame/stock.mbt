// Exact line and arc stock paths of curved and continuous frame members: their pieces, how they are
// put end to end, the section's plane and how clear of its bends it stays. Ported from
// `crates/feature-frames/src/sweep_member.rs` and `frame_data.rs`, and `region_reach_lower` and
// `projected_direction` of `solidcore/crates/solidcore-kernel/src/prism/reach.rs`.

///|
/// Why a path or its section can't be used (`PathRefusal`); the numbers name the later curve.
pub(all) suberror PathRefusal {
  Line
  Arc
  Frame
  Connection(Int32)
  Tangency(Int32)
  Closed
  Bend(Int32)
  Profile
  Count
}

///|
/// The kernel's words for it.
pub fn PathRefusal::words(self : PathRefusal) -> String {
  match self {
    Line => "the line has no length or has invalid coordinates"
    Arc => "the arc needs a finite, open circular path"
    Frame => "no plane square to the member"
    Connection(i) =>
      "curve \{i} is not connected end to end in path order; pick the curves in order along the path"
    Tangency(i) =>
      "curve \{i} is not tangent to the previous curve; draw a bend arc"
    Closed => "not supported yet: a continuous member must have two open ends"
    Bend(i) => "arc \{i}: the bend radius is too small for the anchored profile"
    Profile =>
      "not supported yet: the profile has no certified bound for bend clearance"
    Count => "a member path needs 1 to 1000 curves"
  }
}

///|
/// One validated piece of a stock path: its ends, its unit tangents there and its exact segment.
#derive(Eq, @debug.Debug)
pub struct StockPiece {
  a : @values.Vec3
  b : @values.Vec3
  t0 : @values.Vec3
  t1 : @values.Vec3
  span : @geom.PathSpan
}

///|
/// Least stock length and radius (mm).
const MIN_STOCK : Double = 1.0e-6

///|
fn stock_rotate(
  v : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> @values.Vec3 {
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  v.scale(c) + axis.cross(v).scale(s) + axis.scale(axis.dot(v) * (1.0 - c))
}

///|
fn stock_point(p : @values.Vec3) -> Bool {
  p.is_finite() &&
  p.x.abs() <= 1.0e9 &&
  p.y.abs() <= 1.0e9 &&
  p.z.abs() <= 1.0e9
}

///|
/// The exact line from `a` to `b`.
pub fn StockPiece::line(
  a : @values.Vec3,
  b : @values.Vec3,
) -> StockPiece raise PathRefusal {
  guard (b - a).normalized() is Some(t) &&
    a.dist(b) > MIN_STOCK &&
    stock_point(a) &&
    stock_point(b) else {
    raise Line
  }
  { a, b, t0: t, t1: t, span: Line(a~, b~), }
}

///|
/// An open arc from `a` to `b`, turning positively about `axis` by `angle`.
pub fn StockPiece::arc(
  a : @values.Vec3,
  b : @values.Vec3,
  center : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> StockPiece raise PathRefusal {
  guard axis.normalized() is Some(k) else { raise Arc }
  let radius = a.dist(center)
  if !stock_point(a) ||
    !stock_point(b) ||
    !stock_point(center) ||
    !@values.is_finite(radius) ||
    radius <= MIN_STOCK ||
    !@values.is_finite(angle) ||
    angle <= MIN_STOCK ||
    angle >= 2.0 * PI - 1.0e-9 ||
    (b.dist(center) - radius).abs() > MIN_STOCK ||
    (a - center).dot(k).abs() > 1.0e-6 ||
    (b - center).dot(k).abs() > 1.0e-6 ||
    (center + stock_rotate(a - center, k, angle)).dist(b) > MIN_STOCK {
    raise Arc
  }
  guard k.cross(a - center).normalized() is Some(t0) &&
    k.cross(b - center).normalized() is Some(t1) else {
    raise Arc
  }
  { a, b, t0, t1, span: Arc(a~, center~, axis=k, angle~), }
}

///|
/// A spatial circle's open positive arc, its angle from its ends.
pub fn StockPiece::spatial_arc(
  a : @values.Vec3,
  b : @values.Vec3,
  center : @values.Vec3,
  normal : @values.Vec3,
  radius : Double,
) -> StockPiece raise PathRefusal {
  if !@values.is_finite(radius) ||
    !normal.is_finite() ||
    (normal.len() - 1.0).abs() > 1.0e-6 ||
    (a.dist(center) - radius).abs() > 1.0e-6 {
    raise Arc
  }
  let u = a - center
  let v = b - center
  let around = 2.0 * PI
  let turn = @det.atan2(normal.dot(u.cross(v)), u.dot(v)) % around
  let angle = if turn < 0.0 { turn + around } else { turn }
  StockPiece::arc(a, b, center, normal, angle)
}

///|
/// A line or arc of a sketch on `plane`.
pub fn StockPiece::planar(
  plane : @values.Plane,
  segment : @values.Seg2,
) -> StockPiece raise PathRefusal {
  let (x, y) = (plane.x, plane.y)
  let at = (p : @values.Vec2) => plane.origin + x.scale(p.x) + y.scale(p.y)
  match segment {
    Line(a~, b~) => StockPiece::line(at(a), at(b))
    Arc(center~, sweep~, ..) => {
      let sign = if sweep < 0.0 { -1.0 } else { 1.0 }
      StockPiece::arc(
        at(@profile.Seg2Geom::start(segment)),
        at(@profile.Seg2Geom::end(segment)),
        at(center),
        x.cross(y).scale(sign),
        sweep.abs(),
      )
    }
    _ => raise Arc
  }
}

///|
/// The part of the line from `start` to `end` over `interval`.
pub fn StockPiece::retained_line(
  start : @values.Vec3,
  end : @values.Vec3,
  interval : (Double, Double),
) -> StockPiece raise PathRefusal {
  let d = end - start
  StockPiece::line(start + d.scale(interval.0), start + d.scale(interval.1))
}

///|
/// The same curve run the other way.
pub fn StockPiece::reversed(self : StockPiece) -> StockPiece {
  let span : @geom.PathSpan = match self.span {
    Line(a~, b~) => Line(a=b, b=a)
    Arc(center~, axis~, angle~, ..) =>
      Arc(a=self.b, center~, axis=-axis, angle~)
    s => s
  }
  { a: self.b, b: self.a, t0: -self.t1, t1: -self.t0, span, }
}

///|
/// Its straight length, `None` for an arc.
pub fn StockPiece::line_length(self : StockPiece) -> Double? {
  if self.span is Line(..) {
    Some(self.a.dist(self.b))
  } else {
    None
  }
}

///|
/// The pieces turned as needed to run on from each other in the order given (`orient`).
pub fn orient_stock(
  pieces : Array[StockPiece],
) -> Array[StockPiece] raise PathRefusal {
  guard pieces.length() >= 1 && pieces.length() <= 1000 else { raise Count }
  let out = pieces.copy()
  if out.length() > 1 {
    let (first, next) = (out[0], out[1])
    let near = (p : @values.Vec3) => {
      @cmp.minimum(p.dist(next.a), p.dist(next.b))
    }
    if near(first.a) < near(first.b) {
      out[0] = first.reversed()
    }
  }
  for i in 1..<out.length() {
    let before = out[i - 1]
    if out[i].b.dist(before.b) < out[i].a.dist(before.b) {
      out[i] = out[i].reversed()
    }
    if out[i].a.dist(before.b) > 1.0e-6 {
      raise Connection(i)
    }
    if out[i].t0.dot(before.t1) < @det.cos(1.0e-6) {
      raise Tangency(i)
    }
  }
  if out[0].a.dist(out[out.length() - 1].b) <= 1.0e-6 {
    raise Closed
  }
  out
}

///|
/// The starting section plane, anchored at `at` and turned by `turn`.
pub fn stock_section_plane(
  first : StockPiece,
  at : @values.Vec2,
  turn : Double,
) -> @values.Plane raise PathRefusal {
  guard axes_with_z_up(first.t0, turn) is Some((x, y)) else { raise Frame }
  let origin = first.a - x.scale(at.x) - y.scale(at.y)
  guard x.normalized() is Some(x) &&
    x.cross(y).normalized() is Some(n) &&
    n.cross(x).normalized() is Some(y) &&
    origin.is_finite() else {
    raise Frame
  }
  { origin, x, y, }
}

///|
/// Both terminal section planes, the section's axes carried along the path as the sweep carries them;
/// both normals along travel.
pub fn stock_terminal_planes(
  path : Array[StockPiece],
  at : @values.Vec2,
  turn : Double,
) -> (@values.Plane, @values.Plane) raise PathRefusal {
  guard path.length() <= 1000 &&
    path.get(0) is Some(first) &&
    path.last() is Some(last) else {
    raise Count
  }
  let start = stock_section_plane(first, at, turn)
  let mut x = start.x
  let mut y = start.y
  for p in path {
    if p.span is Arc(axis~, angle~, ..) {
      x = stock_rotate(x, axis, angle)
      y = stock_rotate(y, axis, angle)
    }
  }
  guard last.t1.normalized() is Some(axis) &&
    (x - axis.scale(x.dot(axis))).normalized() is Some(x) &&
    axis.cross(x).normalized() is Some(up) &&
    up.dot(y) > 0.0 else {
    raise Frame
  }
  let origin = last.b - x.scale(at.x) - up.scale(at.y)
  guard origin.is_finite() else { raise Frame }
  (start, { origin, x, y: up, })
}

///|
/// A certified lower bound of how far `region`'s outline reaches from `at` along `(dx, dy)`: a line
/// counts its ends, an arc its circle, a free-form curve its control points.
pub fn region_reach_lower(
  region : @values.Region2,
  at : @values.Vec2,
  dx : @geom.Ivl,
  dy : @geom.Ivl,
) -> Double? {
  let point = @geom.Ivl::point
  let mut lo = @double.infinity
  let project = (p : @values.Vec2) => {
    (point(p.x) - point(at.x)) * dx + (point(p.y) - point(at.y)) * dy
  }
  let taken = (bound : @geom.Ivl) => {
    if bound.is_finite() {
      if bound.lo < lo {
        lo = bound.lo
      }
      true
    } else {
      false
    }
  }
  let all = (ps : ArrayView[@values.Vec2]) => {
    ps
    .iter()
    .all(p => {
      @values.is_finite(p.x) && @values.is_finite(p.y) && taken(project(p))
    })
  }
  for seg in region.outer.segs {
    let known = match seg {
      Line(a~, b~) => all([a, b])
      Arc(center~, radius~, start~, sweep~) =>
        @values.is_finite(radius) &&
        @values.is_finite(start) &&
        @values.is_finite(sweep) &&
        // the centre too, as the original has it
        all([center]) &&
        taken(
          project(center) - point(radius.abs()) * (dx * dx + dy * dy).sqrt(),
        )
      Cubic(p0~, p1~, p2~, p3~) => all([p0, p1, p2, p3])
      Conic(a~, apex~, b~, w~) =>
        @values.is_finite(w) && w > 0.0 && all([a, apex, b])
      Bezier(ps) => all(ps[:])
    }
    if !known {
      return None
    }
  }
  if @values.is_finite(lo) {
    Some(lo)
  } else {
    None
  }
}

///|
/// The direction `onto` seen in a plane with the axes `x` and `y`, each product enclosed.
fn projected_direction(
  x : @values.Vec3,
  y : @values.Vec3,
  onto : @values.Vec3,
) -> (@geom.Ivl, @geom.Ivl) {
  let point = @geom.Ivl::point
  let dot = (v : @values.Vec3) => {
    point(v.x) * point(onto.x) +
    point(v.y) * point(onto.y) +
    point(v.z) * point(onto.z)
  }
  (dot(x), dot(y))
}

///|
/// Refuses a section that isn't sure to stay clear of every bend's axis.
pub fn check_bend_clearance(
  path : Array[StockPiece],
  region : @values.Region2,
  at : @values.Vec2,
  turn : Double,
) -> Unit raise PathRefusal {
  guard path.length() <= 1000 && path.get(0) is Some(first) else { raise Count }
  guard @values.is_finite(at.x) &&
    @values.is_finite(at.y) &&
    axes_with_z_up(first.t0, turn) is Some(axes) else {
    raise Frame
  }
  let mut x = axes.0
  let mut y = axes.1
  let inward = (dx : @geom.Ivl, dy : @geom.Ivl) => {
    match region_reach_lower(region, at, dx, dy) {
      Some(lo) => if lo < 0.0 { lo } else { 0.0 }
      None => raise PathRefusal::Profile
    }
  }
  // The section is checked even for a path without bends.
  inward(@geom.Ivl::point(1.0), @geom.Ivl::point(0.0)) |> ignore
  for i, p in path {
    if p.span is Arc(center~, axis~, angle~, ..) {
      guard (p.a - center).normalized() is Some(radial) else { raise Arc }
      let (dx, dy) = projected_direction(x, y, radial)
      if p.a.dist(center) + inward(dx, dy) <= MIN_STOCK + 2.0e-3 {
        raise Bend(i)
      }
      x = stock_rotate(x, axis, angle)
      y = stock_rotate(y, axis, angle)
    }
  }
}
