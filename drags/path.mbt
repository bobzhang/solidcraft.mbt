// What a drag moves, what its solves hold, and in how many steps. Ported from `Path`, `plan`,
// `plan_group` and `smallest_size` in `crates/engine/src/cmd/sketch_drag.rs`.

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  normalized,
}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// The longest step, by the smallest length or radius that the dragged geometry has to keep.
const STEP_FRACTION : Double = 0.25

///|
/// The same once a solve's construction ran out of work.
const SHORT_STEP_FRACTION : Double = 0.125

///|
/// The shortest step (mm): a tiny feature can't make a drag crawl.
const MIN_STEP : Double = 1.0e-3

///|
const MAX_STEPS : Int32 = 64

///|
/// What is grabbed, by its index in the sketch.
#derive(Eq, Debug)
pub(all) enum Grab {
  Point(Int32)
  Curve(Int32)
}

///|
/// What a drag moves, from where it is (`t` = 0) to where the pointer puts it (`t` = 1).
priv enum Path {
  /// Points go by `d`.
  Slide(Array[(Int32, @values.Vec2)], @values.Vec2)
  /// The radius of a circle, or the smaller one of an ellipse.
  Radius(Int32, Double, Double)
  /// An arc's ends go along their rays from its centre.
  ArcRadius(@values.Vec2, Array[(Int32, @values.Vec2)], Double, Double)
  /// How full a conic is; its ends and its apex stay.
  ConicRho(Int32, Double, Double)
}

///|
fn Path::length(self : Path) -> Double {
  match self {
    Slide(_, d) => d.len()
    Radius(_, from, to) | ArcRadius(_, _, from, to) | ConicRho(_, from, to) =>
      (to - from).abs()
  }
}

///|
/// The points the drag moves.
fn Path::points(self : Path) -> Array[Int32] {
  match self {
    Slide(points, _) | ArcRadius(_, points, _, _) => points.map(p => p.0)
    _ => []
  }
}

///|
/// Put what is dragged where it is at `t`.
fn Path::apply(self : Path, sk : @sketch.Sketch, t : Double) -> Unit {
  match self {
    Slide(points, d) =>
      for p in points {
        sk.points[p.0].pos = p.1 + d.scale(t)
      }
    ArcRadius(o, ends, from, to) =>
      for p in ends {
        sk.points[p.0].pos = o + p.1.scale(from + (to - from) * t)
      }
    Radius(c, from, to) => {
      let r = from + (to - from) * t
      match sk.curves[c].kind {
        Circle(c=centre, ..) => sk.curves[c].kind = Circle(c=centre, r~)
        Ellipse(c=centre, m~, ..) =>
          sk.curves[c].kind = Ellipse(c=centre, m~, r~)
        _ => ()
      }
    }
    ConicRho(c, from, to) =>
      if sk.curves[c].kind is Conic(a~, b~, apex~, ..) {
        sk.curves[c].kind = Conic(a~, b~, apex~, rho=from + (to - from) * t)
      }
  }
}

///|
/// The way of one dragged entity and what the solves hold; `None` where it can't move.
fn plan(
  sk : @sketch.Sketch,
  grab : Grab,
  from : @values.Vec2,
  to : @values.Vec2,
) -> (Path, @sketch.Hold)? {
  let c = match grab {
    Point(q) => {
      guard sk.point(q) is Some(at) && !sk.point_locked(q) else { return None }
      return Some((Slide([(q, at)], to - at), { points: [q], radii: [], }))
    }
    Curve(c) => c
  }
  guard sk.curves.get(c) is Some(curve) && !sk.curve_locked(c) else {
    return None
  }
  let locked = sk.locked_points()
  // The pointer on the centre leaves the radius as it is.
  let radius_to = (o : @values.Vec2, r : Double) => {
    if o.dist(to) > 1.0e-9 {
      o.dist(to)
    } else {
      r
    }
  }
  match curve.kind {
    Circle(c=centre, r~) =>
      Some(
        (
          Radius(c, r, sk.point(centre).map_or(r, o => radius_to(o, r))),
          { points: [centre], radii: [c], },
        ),
      )
    Arc(c=centre, a~, b~) => {
      guard sk.point(centre) is Some(o) else { return None }
      let r = sk.radius(c).unwrap_or(0.0)
      let ends = []
      for q in [a, b] {
        if locked.get(q) == Some(false) &&
          sk.point(q) is Some(at) &&
          (at - o).normalized() is Some(u) {
          ends.push((q, u))
        }
      }
      Some(
        (
          ArcRadius(o, ends, r, radius_to(o, r)),
          { points: [centre, a, b], radii: [], },
        ),
      )
    }
    Ellipse(c=centre, m~, r~) => {
      // Its larger radius stays.
      guard (sk.point(centre), sk.point(m)) is (Some(o), Some(end)) else {
        return None
      }
      let u = (end - o).normalized().unwrap_or(@values.vec2_x)
      let minor = u.cross(to - o).abs()
      Some(
        (
          Radius(c, r, if minor > 1.0e-9 { minor } else { r }),
          { points: [centre, m], radii: [c], },
        ),
      )
    }
    Conic(a~, b~, apex~, rho~) => {
      guard (sk.point(a), sk.point(apex), sk.point(b))
        is (Some(pa), Some(px), Some(pb)) else {
        return None
      }
      Some(
        (
          ConicRho(c, rho, @sketch.conic_rho_from_point(pa, px, pb, to)),
          { points: [a, b, apex], radii: [], },
        ),
      )
    }
    kind => {
      let ids = kind.point_ids()
      let radii = []
      if ellipse_of_axis(sk, c) is Some(e) {
        with_ellipse(sk, e, ids, radii)
      }
      ids.sort()
      ids.dedup()
      Some(
        (
          Slide(free_places(sk, locked, ids), to - from),
          { points: ids, radii, },
        ),
      )
    }
  }
}

///|
/// The free ones of these points, and where they are.
fn free_places(
  sk : @sketch.Sketch,
  locked : Array[Bool],
  ids : Array[Int32],
) -> Array[(Int32, @values.Vec2)] {
  let out = []
  for q in ids {
    if locked.get(q) == Some(false) && sk.point(q) is Some(at) {
      out.push((q, at))
    }
  }
  out
}

///|
/// The ellipse that the line `l` is an axis of.
fn ellipse_of_axis(sk : @sketch.Sketch, l : Int32) -> Int32? {
  guard sk.curves.get(l) is Some({ kind: Line(..), .. }) else { return None }
  for e, c in sk.curves {
    if c.kind is Ellipse(..) &&
      sk.ellipse_axis_lines(e) is Some((major, minor)) &&
      (
        (major is Some((line, _)) && line == l) ||
        (minor is Some((line, _, _)) && line == l)
      ) {
      return Some(e)
    }
  }
  None
}

///|
/// An axis takes its ellipse and the other axis along, with their sizes.
fn with_ellipse(
  sk : @sketch.Sketch,
  e : Int32,
  points : Array[Int32],
  radii : Array[Int32],
) -> Unit {
  guard sk.ellipse_axis_lines(e) is Some((major, minor)) else { return }
  points.append(sk.curves[e].kind.point_ids())
  if major is Some((_, q)) {
    points.push(q)
  }
  if minor is Some((_, p, q)) {
    points.push(p)
    points.push(q)
  }
  radii.push(e)
}

///|
/// A selection dragged by one of its entities: all of it goes by `d`, held as one.
fn plan_group(
  sk : @sketch.Sketch,
  grabs : Array[Grab],
  d : @values.Vec2,
) -> (Path, @sketch.Hold)? {
  let points = []
  let radii = []
  for grab in grabs {
    match grab {
      Point(q) => points.push(q)
      Curve(c) => {
        guard sk.curves.get(c) is Some(curve) else { continue }
        points.append(curve.kind.point_ids())
        if curve.kind is (Circle(..) | Ellipse(..)) {
          radii.push(c)
        }
        if ellipse_of_axis(sk, c) is Some(e) {
          with_ellipse(sk, e, points, radii)
        }
      }
    }
  }
  points.sort()
  points.dedup()
  radii.sort()
  radii.dedup()
  let places = free_places(sk, sk.locked_points(), points)
  if places.is_empty() {
    None
  } else {
    Some((Slide(places, d), { points, radii, }))
  }
}

///|
/// `hold` and the far ends of the lines that end at a point dragged alone and touch a curve
/// smoothly; `None` when there are none. The curve can take the change where the far end needn't
/// move.
fn keep_line_ends(
  sk : @sketch.Sketch,
  q : Int32,
  hold : @sketch.Hold,
) -> @sketch.Hold? {
  let locked = sk.locked_points()
  let points = hold.points.copy()
  for i, c in sk.curves {
    guard c.kind is Line(a~, b~) &&
      (a == q || b == q) &&
      sk.constraints.any(k => k.kind is Tangent(a~, b~) && (a == i || b == i)) else {
      continue
    }
    let far = if a == q { b } else { a }
    if far != q && locked.get(far) == Some(false) && !points.contains(far) {
      points.push(far)
    }
  }
  if points.length() > hold.points.length() {
    Some({ ..hold, points, })
  } else {
    None
  }
}

///|
/// Steps of at most `step` for `length`.
fn steps(length : Double, step : Double) -> Int32 {
  let n = (length / step).ceil()
  if n >= MAX_STEPS.to_double() && @values.is_finite(n) {
    MAX_STEPS
  } else if n >= 1.0 && @values.is_finite(n) {
    n.to_int()
  } else {
    1
  }
}

///|
/// Steps for a move of `length`, none longer than `fraction` of the smallest size that moves.
fn step_count(
  sk : @sketch.Sketch,
  hold : @sketch.Hold,
  length : Double,
  fraction : Double,
) -> Int32 {
  let step = (size : Double) => more(size * fraction, MIN_STEP)
  if length <= step(smallest_size(sk, hold, None)) {
    return 1
  }
  steps(
    length,
    step(smallest_size(sk, hold, Some(sk.coupled(hold.points, hold.radii)))),
  )
}

///|
/// The larger number; the other one where one is NaN.
fn more(a : Double, b : Double) -> Double {
  if a.is_nan() || a < b {
    b
  } else {
    a
  }
}

///|
/// The smaller number; the other one where one is NaN.
fn less(a : Double, b : Double) -> Double {
  if a.is_nan() || a > b {
    b
  } else {
    a
  }
}

///|
/// How large the sketch is: the diagonal of the box of its points, and its largest circle.
fn extent(sk : @sketch.Sketch) -> Double {
  let mut lo = @values.vec2(@double.infinity, @double.infinity)
  let mut hi = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  for p in sk.points {
    if p.pos.is_finite() {
      lo = @values.vec2(less(lo.x, p.pos.x), less(lo.y, p.pos.y))
      hi = @values.vec2(more(hi.x, p.pos.x), more(hi.y, p.pos.y))
    }
  }
  let mut radius = 0.0
  for c in sk.curves {
    if c.kind is (Circle(r~, ..) | Ellipse(r~, ..)) && @values.is_finite(r) {
      radius = more(radius, r.abs())
    }
  }
  (if lo.x <= hi.x { lo.dist(hi) } else { 0.0 }) + 2.0 * radius
}

///|
/// The ends of a line.
fn line_ends(sk : @sketch.Sketch, l : Int32) -> (@values.Vec2, @values.Vec2)? {
  guard sk.curves.get(l) is Some({ kind: Line(a~, b~), .. }) &&
    sk.point(a) is Some(pa) &&
    sk.point(b) is Some(pb) else {
    return None
  }
  Some((pa, pb))
}

///|
/// The smallest size that the constraints hold, of the points and radii in `group` or of the
/// whole sketch: a shape no larger than the step could come out in another of its solutions.
/// That is dimensions of length, radii, and lines held as long as others. A line that only keeps
/// its direction holds none, nor does a distance between two held points. Infinite when there
/// is nothing.
fn smallest_size(
  sk : @sketch.Sketch,
  hold : @sketch.Hold,
  group : (Array[Bool], Array[Bool])?,
) -> Double {
  let moves = (points : Array[Int32], curves : Array[Int32]) => {
    match group {
      None => true
      Some((ps, rs)) =>
        points.any(p => ps.get(p) == Some(true)) ||
        curves.any(c => rs.get(c) == Some(true))
    }
  }
  // An arc's radius is the distance between its points.
  let radius_moves = (c : Int32) => {
    match sk.curves.get(c) {
      Some({ kind: Circle(..) | Ellipse(..), .. }) => moves([], [c])
      Some(curve) => moves(curve.kind.point_ids(), [])
      None => false
    }
  }
  let line_length = (l : Int32) => line_ends(sk, l).map(e => e.0.dist(e.1))
  let mut min = @double.infinity
  fn take(size : Double, counts : () -> Bool) {
    let size = size.abs()
    if @values.is_finite(size) && size > 1.0e-9 && size < min && counts() {
      min = size
    }
  }

  for k in sk.constraints {
    if k.driven {
      continue
    }
    match k.kind {
      Equal(a~, b~) => {
        let least = match (line_length(a), line_length(b)) {
          (Some(p), Some(q)) => less(p, q)
          (Some(p), None) | (None, Some(p)) => p
          _ => continue
        }
        take(least, () => moves(sk.constraint_points(k.kind), []))
      }
      Radius(c~, value~) => take(value, () => radius_moves(c))
      Diameter(c~, value~) => take(value / 2.0, () => radius_moves(c))
      kind => {
        guard !kind.is_angle() && kind.value() is Some(value) else { continue }
        let value = if kind is LinearDiameter(..) { value / 2.0 } else { value }
        take(value, () => {
          let points = sk.constraint_points(kind)
          !points.all(p => hold.points.contains(p)) &&
          moves(points, kind.indices().1)
        })
      }
    }
  }
  for c in 0..<sk.curves.length() {
    if sk.radius(c) is Some(r) {
      take(r, () => radius_moves(c))
    }
  }
  min
}
