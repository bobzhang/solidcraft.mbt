// Fillet: a corner rounded with an arc tangent to both sides. Ported from `fillet` and its
// helpers in `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// The angle within which two curves run on smoothly from each other.
const TANGENT_ANGLE_TOL : Double = 1.0e-6

///|
/// What a fillet or a chamfer did.
pub(all) struct Cornered {
  /// The new arcs or lines.
  curves : Array[String]
  /// The dimensions made: a fillet's radius (none for a half circle), a chamfer's sizes.
  dimensions : Array[String]
  /// The sharp corners kept as points, and the constraints that now measure to one.
  virtual_corners : Array[String]
  moved : Array[String]
  /// The offset curves that became ordinary ones.
  released : Array[String]
  /// The lines the radius used up, each with the construction line in its place, and the
  /// constraints the sketch lost with them.
  used_up : Array[(String, String?)]
  dropped : Array[String]
}

///|
/// What to tell of the lines a fillet's radius used up.
pub fn Cornered::warning(self : Cornered) -> String? {
  let names = self.used_up.map(x => "`\{x.0}`").join(", ")
  match self.used_up.length() {
    0 => None
    1 =>
      Some(
        "the radius needs the whole length of \{names}, so that line was removed; a smaller radius later does not bring it back",
      )
    _ =>
      Some(
        "the radius needs the whole length of \{names}, so those lines were removed; a smaller radius later does not bring them back",
      )
  }
}

///|
/// A number with `digits` decimals.
fn decimals(v : Double, digits : Int32) -> String {
  let mut unit = 1L
  for _ in 0..<digits {
    unit *= 10L
  }
  let n = (v.abs() * unit.to_double()).round().to_int64()
  let rest = (n % unit).to_string()
  "\{if v < 0.0 { "-" } else { "" }}\{n / unit}.\{rest.pad_start(digits, '0')}"
}

///|
/// Whole millimetres print without a decimal; any other value drops trailing zeros.
fn plain_millimetres(v : Double) -> String {
  let whole = v.round()
  if whole.abs() < 1.0e15 && (v - whole).abs() <= 1.0e-6 {
    return whole.to_int64().to_string()
  }
  let text = decimals(v, 6).to_array()
  while text.last() is Some('0') {
    text.pop() |> ignore
  }
  if text.last() is Some('.') {
    text.pop() |> ignore
  }
  String::from_array(text)
}

///|
/// Round the corners with one radius: the first arc carries it as a dimension, driven by
/// `param` where given, and the rest are equal to it. `far_end` picks the other end where a
/// corner could be made at either: the end of line `a` that a half circle joins for two parallel
/// lines, or the other piece of a curve that is crossed. `at` is where a circle was picked: the
/// side of it that stays. `shown` writes a length in the design's own unit.
pub fn fillet(
  sk : @sketch.Sketch,
  corners : Array[Corner],
  r : Double,
  param? : String,
  far_end~ : Bool = false,
  at? : @values.Vec2,
  shown? : (Double) -> String?,
) -> Cornered raise Refused {
  corners_asked(corners)
  for q in corners {
    refuse_group_corner(sk, q)
  }
  if !(r > 1.0e-9 && r < 1.0e8) {
    raise Refused("radius must be positive")
  }
  // Two parallel lines are joined by a half circle, whose radius their spacing fixes.
  if corners is [q] && parallel_pair(sk, q) is Some((la, lb)) {
    let arc = fillet_semicircle(sk, la, lb, far_end)
    return {
      curves: [curve_id(sk, arc)],
      dimensions: [],
      virtual_corners: [],
      moved: [],
      released: [],
      used_up: [],
      dropped: [],
    }
  }
  // A corner symmetric to another is rounded with it.
  let corners = symmetric_corners(sk, corners, Round)
  for q in corners {
    refuse_group_corner(sk, q)
  }
  let released = release_corner_offsets(sk, corners)
  let corners = cut_crossing_circles(sk, corners)
  // The arcs by id: a fillet that takes a whole line removes it, which renumbers the curves.
  let arcs = []
  let kept = []
  let dimensions = []
  // The constraints the sketch had: those the corners add among themselves are not the user's.
  let held = sk.constraints.map(c => c.id)
  for q in corners {
    let (arc, k) = fillet_corner(sk, q, r, far_end, at, shown)
    kept.push(k)
    // One radius for them all: the first carries the dimension, the rest are equal to it.
    let first = match arcs.get(0) {
      Some(id) => sk.curve_index(id)
      None => None
    }
    match first {
      None =>
        dimensions.push(
          asked(() => sk.add_constraint(Radius(c=arc, value=r), param?)),
        )
      Some(first) => put_c(sk, Equal(a=first, b=arc))
    }
    arcs.push(curve_id(sk, arc))
  }
  summed(arcs, dimensions, released, kept, held)
}

///|
fn corners_asked(corners : Array[Corner]) -> Unit raise Refused {
  if corners.is_empty() || corners.length() > 500 {
    raise Refused("give 1…500 corners")
  }
}

///|
/// The outcome of all the corners together. A construction line one corner left and a later one
/// used up is not a line of the user's: the entry it stood in for takes what the later corner
/// left in its place.
fn summed(
  curves : Array[String],
  dimensions : Array[String],
  released : Array[String],
  kept : Array[CornerKept],
  held : Array[String],
) -> Cornered {
  let virtual_corners = []
  let moved = []
  let used_up : Array[(String, String?)] = []
  let dropped = []
  for k in kept {
    if k.virtual_corner is Some(id) {
      virtual_corners.push(id)
    }
    for id in k.moved {
      if !moved.contains(id) {
        moved.push(id)
      }
    }
    for used in k.used_up {
      let mut found = false
      for i, line in used_up {
        if line.1 is Some(id) && id == used.0 {
          used_up[i] = (line.0, used.1)
          found = true
          break
        }
      }
      if !found {
        used_up.push(used)
      }
    }
    dropped.append(k.dropped.filter(id => held.contains(id)))
  }
  { curves, dimensions, virtual_corners, moved, released, used_up, dropped, }
}

///|
/// The two lines of a corner when they are parallel, share no end and lie apart: a pair a half
/// circle joins.
fn parallel_pair(
  sk : @sketch.Sketch,
  corner : Corner,
) -> (Int32, Int32)? raise Refused {
  guard pair_of(sk, corner) is Some((la, lb)) &&
    la != lb &&
    line_ends(sk, la) is Some((a0, a1)) &&
    line_ends(sk, lb) is Some((b0, b1)) &&
    shared_end((a0, a1), (b0, b1)) is None else {
    return None
  }
  let (p0, q0) = (at_point(sk, a0), at_point(sk, b0))
  let (da, db) = (at_point(sk, a1) - p0, at_point(sk, b1) - q0)
  if da.len() <= TOL ||
    db.len() <= TOL ||
    da.cross(db).abs() > 1.0e-9 * da.len() * db.len() {
    return None
  }
  // Lying on one line: no corner, no half circle.
  if (q0 - p0).cross(da).abs() / da.len() <= TOL * 10.0 {
    return None
  }
  for l in [la, lb] {
    let plain = sk.curves.get(l) is Some(c) &&
      !c.infinite &&
      sk.offset_distance(c.id) is None
    if is_ellipse_axis(sk, l) || sk.is_linked_curve(l) || !plain {
      raise Refused(
        "a half circle cannot join an infinite line, an offset's line, or a linked or axis line",
      )
    }
  }
  Some((la, lb))
}

///|
/// Join two parallel lines with a half circle tangent to both, bulging away from the lines at
/// their start (the end at the lower side along line `a`'s direction) or, with `far`, at the
/// other side. Both lines are cut back to where the half circle meets them. The arc.
fn fillet_semicircle(
  sk : @sketch.Sketch,
  la : Int32,
  lb : Int32,
  far : Bool,
) -> Int32 raise Refused {
  guard line_ends(sk, la) is Some((a0, a1)) &&
    line_ends(sk, lb) is Some((b0, b1)) else {
    raise Refused("a half circle joins two lines")
  }
  let (p0, p1) = (at_point(sk, a0), at_point(sk, a1))
  let (q0, q1) = (at_point(sk, b0), at_point(sk, b1))
  guard (p1 - p0).normalized() is Some(u) else {
    raise Refused("degenerate line")
  }
  if (q0 - p0).cross(u).abs() <= TOL * 10.0 {
    raise Refused(
      "the lines lie on each other: there is no gap for a half circle",
    )
  }
  // Positions along `u`, from line a's first end; each line's end at the low and the high side.
  let ordered = (a : (Int32, Double), b : (Int32, Double)) => {
    if a.1 <= b.1 {
      (a, b)
    } else {
      (b, a)
    }
  }
  let tb0 = (q0 - p0).dot(u)
  let (low_a, high_a) = ordered((a0, 0.0), (a1, (p1 - p0).dot(u)))
  let (low_b, high_b) = ordered((b0, tb0), (b1, (q1 - p0).dot(u)))
  let (lo, hi) = (fmax(low_a.1, low_b.1), fmin(high_a.1, high_b.1))
  if hi - lo <= TOL * 10.0 {
    raise Refused(
      "the lines do not overlap, so there is no end of both for a half circle to join",
    )
  }
  let x = if far { hi } else { lo }
  let (end_a, end_b) = if far {
    (high_a.0, high_b.0)
  } else {
    (low_a.0, low_b.0)
  }
  let (pa, pb) = (p0 + u.scale(x), q0 + u.scale(x - tb0))
  // A line whose end moves must not be held by anything that moving would break.
  for step in [(la, end_a, pa), (lb, end_b, pb)] {
    let (l, e, to) = step
    if at_point(sk, e).dist(to) <= TOL * 10.0 {
      continue
    }
    if end_attached(sk, l, e) ||
      is_sized(sk, l) ||
      sk.constraints.any(k => refers_to(k.kind, e)) {
      raise Refused(
        "`\{curve_id(sk, l)}` must be cut back to the half circle, and its end or its length is held by other geometry",
      )
    }
  }
  for step in [(end_a, pa), (end_b, pb)] {
    if sk.points.get(step.0) is Some(q) {
      q.pos = step.1
    }
  }
  let center = (pa + pb).scale(0.5)
  // Run counter-clockwise from the end whose offset from the centre is the turn of the bulge.
  let w = if far { u } else { u.scale(-1.0) }
  let n = @values.vec2(w.y, -w.x)
  let (first, second, from) = if (pa - center).dot(n) > 0.0 {
    (end_a, end_b, pa)
  } else {
    (end_b, end_a, pb)
  }
  let arc = asked(() => {
    sk.add_arc(center, from, center.scale(2.0) - from, a=first, b=second)
  })
  put_c(sk, Tangent(a=la, b=arc))
  put_c(sk, Tangent(a=lb, b=arc))
  arc
}

///|
/// Two whole circles given as a corner are cut where they cross, as two lines that run past each
/// other are: each loses its shorter piece between the two crossings. Both crossings are then
/// corners of the two arcs left. Circles that don't cross or only touch have no corner; another
/// curve crossing a piece that would go is refused.
fn cut_crossing_circles(
  sk : @sketch.Sketch,
  corners : Array[Corner],
) -> Array[Corner] raise Refused {
  let out = []
  for q in corners {
    guard pair_of(sk, q) is Some((a, b)) &&
      a != b &&
      kind_of(sk, a) is Some(Circle(..)) &&
      kind_of(sk, b) is Some(Circle(..)) &&
      @sketch.shape_of(sk, a) is Some(Round(c=ca, r=ra, ..) as sa) &&
      @sketch.shape_of(sk, b) is Some(Round(c=cb, r=rb, ..) as sb) else {
      out.push(q)
      continue
    }
    for c in [a, b] {
      if sk.is_linked_curve(c) {
        raise Refused(
          "`\{curve_id(sk, c)}` is projected from the model — use Break Link on it, then Fillet again",
        )
      }
    }
    let tol = TOL * 10.0 * (1.0 + fmax(ra, rb))
    guard @sketch.intersections(sa, sb) is [x0, x1] else {
      raise Refused("the circles don't cross: there is no corner to round")
    }
    if x0.dist(x1) <= tol {
      raise Refused("the circles only touch: there is no corner to round")
    }
    for step in [(a, ca, ra, cb), (b, cb, rb, ca)] {
      let (c, centre, r, other) = step
      guard shorter_piece_middle(centre, r, other, x0) is Some(pick) else {
        raise Refused("the circles don't cross: there is no corner to round")
      }
      guard @sketch.shape_of(sk, c) is Some(shape) else {
        raise Refused("curve")
      }
      let cuts = cuts_around(
        trim_cuts(sk, c, shape),
        shape.param(shape.project(pick)),
        true,
      )
      if cuts.length() != 2 ||
        !cuts.all(k => k.position.dist(x0) <= tol || k.position.dist(x1) <= tol) {
        raise Refused(
          "another curve crosses the piece of `\{curve_id(sk, c)}` the fillet would cut off: trim the circles first",
        )
      }
      remove_piece(sk, c, pick) |> ignore
    }
    // One corner at each crossing.
    out.push(q)
    out.push(q)
  }
  out
}

///|
/// The middle of the shorter piece the circle about `c` of radius `r` is cut into by a crossing
/// `x` and its mirror image across the line from `c` towards `toward`.
fn shorter_piece_middle(
  c : @values.Vec2,
  r : Double,
  toward : @values.Vec2,
  x : @values.Vec2,
) -> @values.Vec2? {
  guard (toward - c).normalized() is Some(u) else { return None }
  Some(c + u.scale(if (x - c).dot(u) >= 0.0 { r } else { -r }))
}

///|
/// Move a constraint that sets `from`'s direction onto `to`.
fn retarget_line_direction(
  kind : @sketch.ConstraintKind,
  from : Int32,
  to : Int32,
) -> @sketch.ConstraintKind {
  let on = x => if x == from { to } else { x }
  match kind {
    Horizontal(l~) => Horizontal(l=on(l))
    Vertical(l~) => Vertical(l=on(l))
    LineAngle(l~, value~) => LineAngle(l=on(l), value~)
    Parallel(a~, b~) => Parallel(a=on(a), b=on(b))
    Perpendicular(a~, b~) => Perpendicular(a=on(a), b=on(b))
    Collinear(a~, b~) => Collinear(a=on(a), b=on(b))
    Angle(a~, b~, value~, flip~) => Angle(a=on(a), b=on(b), value~, flip~)
    _ => kind
  }
}

///|
/// Open a closed side at the chosen crossing, retaining its id and centre. Separate end points
/// let the rounder move just the end at the corner. The circle, and whether the corner is at its
/// counter-clockwise side.
fn open_circle_corner(
  sk : @sketch.Sketch,
  corner : Corner,
  far_end : Bool,
  at : @values.Vec2?,
) -> (Int32, Bool)? raise Refused {
  guard pair_of(sk, corner) is Some((a, b)) else { return None }
  let is_pair = (c, other) => {
    kind_of(sk, c) is Some(Circle(..)) &&
    editable_line_or_arc(sk, other) is Some(_)
  }
  let (circle, other) = if is_pair(a, b) {
    (a, b)
  } else if is_pair(b, a) {
    (b, a)
  } else {
    return None
  }
  if sk.is_linked_curve(circle) {
    raise Refused("the circle is projected: use Break Link before Fillet")
  }
  guard @sketch.shape_of(sk, circle) is Some(Round(c=centre, r~, ..) as sa) &&
    @sketch.shape_of(sk, other) is Some(sb) else {
    return None
  }
  if kind_of(sk, other) is Some(Arc(..)) {
    raise Refused(
      "not supported yet: filleting a circle and an arc; trim the circle first",
    )
  }
  if (sb.project(centre).dist(centre) - r).abs() <= TOL * 10.0 {
    raise Refused(
      "the line is tangent to the circle: there is no corner to round",
    )
  }
  // The intersection routine uses supporting circles and infinite lines. Only crossings on both
  // selected curves can become this corner.
  let hits = @sketch.intersections_within(sa, sb, TOL * 10.0).filter(hit => {
    on_bounded(sa, hit) is Some(_) && on_bounded(sb, hit) is Some(_)
  })
  guard (if far_end { hits.last() } else { hits.get(0) }) is Some(hit) else {
    raise Refused(
      "the circle and the other curve do not meet: there is no corner to round",
    )
  }
  guard sk.curves.get(circle) is Some(cv) && cv.kind is Circle(c~, ..) else {
    return None
  }
  let ccw = match at {
    Some(pick) =>
      rem_euclid(sa.param(sa.project(pick)) - sa.param(hit), TAU) <= PI
    None => true
  }
  let start = new_point(sk, hit)
  let end = new_point(sk, hit)
  sk.release_pattern_radius(circle)
  cv.kind = Arc(c~, a=start, b=end)
  Some((circle, ccw))
}

///|
/// The direction of travel of a curve at its end `at`.
fn end_direction(
  sk : @sketch.Sketch,
  curve : Int32,
  at : Int32,
) -> @values.Vec2? {
  guard kind_of(sk, curve) is Some(kind) else { return None }
  let way = (from : Int32, to : Int32) => {
    match (sk.point(from), sk.point(to)) {
      (Some(p), Some(q)) => (q - p).normalized()
      _ => None
    }
  }
  match kind {
    Line(a~, b~) => way(a, b)
    Arc(c~, ..) | Circle(c~, ..) =>
      match (sk.point(at), sk.point(c)) {
        (Some(p), Some(c)) => (p - c).perp().normalized()
        _ => None
      }
    Conic(a~, b~, apex~, ..) =>
      if at == a {
        way(a, apex)
      } else if at == b {
        way(apex, b)
      } else {
        None
      }
    _ => None
  }
}

///|
/// A curve that is not construction and already ends at `far` tangent to `line`.
fn tangent_continuation(
  sk : @sketch.Sketch,
  line : Int32,
  far : Int32,
) -> Int32? {
  guard end_direction(sk, line, far) is Some(dir) else { return None }
  for i, c in sk.curves {
    if i != line &&
      !c.construction &&
      c.kind.ends() is Some(ends) &&
      shares(ends, far) &&
      end_direction(sk, i, far) is Some(t) &&
      dir.cross(t).abs() <= TANGENT_ANGLE_TOL {
      return Some(i)
    }
  }
  None
}

///|
/// Round one corner with an arc of radius `r` tangent to both curves: the arc and what became of
/// the corner point.
fn fillet_corner(
  sk : @sketch.Sketch,
  corner : Corner,
  r : Double,
  far_end : Bool,
  at : @values.Vec2?,
  shown : ((Double) -> String?)?,
) -> (Int32, CornerKept) raise Refused {
  refuse_infinite_corner(sk, corner)
  refuse_offset_corner(sk, corner)
  let opened = open_circle_corner(sk, corner, far_end, at)
  weld_corner(sk, corner)
  let (corner, split_moved) = match
    meet_touching_or_crossing(sk, corner, far_end) {
    Some(met) => met
    None => (corner, [])
  }
  // Either end can be attached by the meeting step. Anticlockwise picks need the shared corner
  // at the start; clockwise picks need it at the end.
  if opened is Some((circle, ccw)) {
    for ci in named_curves(sk, corner) {
      if ci != circle &&
        ends_of(sk, ci) is Some(other) &&
        sk.curves.get(circle) is Some(cv) &&
        cv.kind is Arc(c~, a~, b~) {
        if (ccw && shares(other, b)) || (!ccw && shares(other, a)) {
          cv.kind = Arc(c~, a=b, b=a)
        }
        break
      }
    }
  }
  meet_lines(sk, corner)
  let lines = line_corner(sk, corner, Round) catch {
    // Not two lines: a corner with an arc.
    e =>
      match round_corner(sk, corner, r, opened.map(x => x.0)) {
        Some((arc, kept)) => {
          kept.moved.append(split_moved)
          return (arc, kept)
        }
        None => raise e
      }
  }
  let { la, lb, c, fa, fb, } = lines
  for l in [la, lb] {
    if sk.is_control_polygon_segment(l) {
      raise Refused("control polygon sides cannot be filleted")
    }
    if sk.curves.get(l) is Some({ spline_handle_of: Some(spline), .. }) {
      raise Refused("`\{spline}` has tangent handles: reset them first")
    }
  }
  let (pc, pa, pb) = (at_point(sk, c), at_point(sk, fa), at_point(sk, fb))
  guard (pa - pc).normalized() is Some(u) && (pb - pc).normalized() is Some(v) else {
    raise Refused("degenerate line")
  }
  let half = 0.5 * @det.atan2(u.cross(v), u.dot(v)).abs()
  if !(half >= 1.0e-6 && half <= PI / 2.0 - 1.0e-9) {
    raise Refused("the lines are parallel")
  }
  let d = r / @det.tan(half)
  let (len_a, len_b) = (pa.dist(pc), pb.dist(pc))
  // The tangent point lands on a line's far end within the sketch's own end-join tolerance: that
  // line leaves the profile. Any further and the radius does not fit.
  let tol = ENDPOINT_JOIN_TOL
  if d > len_a + tol || d > len_b + tol {
    let largest = fmin(len_a, len_b) * @det.tan(half)
    let write = (v, plain : String) => {
      match shown {
        Some(f) => f(v).unwrap_or(plain)
        None => plain
      }
    }
    raise Refused(
      "the radius is too large for that corner (it needs \{write(d, decimals(d, 3) + " mm")} of each line; the largest radius is \{write(largest, plain_millimetres(largest) + " mm")})",
    )
  }
  let spent = [d + tol >= len_a, d + tol >= len_b]
  // A spent line is cut just short of its far end, and the stub is removed below.
  let short = (len : Double) => len - fmax(len * 1.0e-6, 1.0e-6)
  let far_ids = [point_id(sk, fa), point_id(sk, fb)]
  // The arc stays tangent to a spent line's direction. A curve already tangent at the far end
  // takes the tangency; a corner there does not, or the solve walks out to the exterior arc.
  let follows : Array[String?] = [None, None]
  let supports : Array[String?] = [None, None]
  for i, side in [(la, fa), (lb, fb)] {
    if !spent[i] {
      continue
    }
    let (line, far) = side
    match tangent_continuation(sk, line, far) {
      Some(next) => follows[i] = Some(curve_id(sk, next))
      None => {
        // A construction copy of the line, so the arc can stay tangent to that direction after
        // the stub is deleted. Direction constraints move onto the copy.
        guard line_ends(sk, line) is Some((a, b)) else {
          raise Refused("degenerate line")
        }
        let support = support_line(sk, a, b)
        for k in sk.constraints {
          k.kind = retarget_line_direction(k.kind, line, support)
        }
        supports[i] = Some(curve_id(sk, support))
      }
    }
  }
  guard (u + v).normalized() is Some(bis) else {
    raise Refused("the lines are parallel")
  }
  let center = pc + bis.scale(r / @det.sin(half))
  let da = if spent[0] { short(len_a) } else { d }
  let db = if spent[1] { short(len_b) } else { d }
  let (ta, tb, kept) = cut_corner(sk, lines, da, db, false)
  kept.moved.append(split_moved)
  let arc = arc_between(sk, center, ta, tb)
  let arc_id = curve_id(sk, arc)
  let stubs = []
  for i, side in [(la, ta), (lb, tb)] {
    let (line, t) = side
    if !spent[i] {
      put_c(sk, Tangent(a=line, b=arc))
      continue
    }
    guard sk.point_index(far_ids[i]) is Some(far) else {
      raise Refused("the line's far end is gone")
    }
    // The arc ends where the line did. Tangent to the curve that already continues it, or to the
    // construction copy of this line when the far end is a corner.
    swap_point(sk, arc, t, far)
    let next = if follows[i] is Some(_) { follows[i] } else { supports[i] }
    if next is Some(name) && sk.curve_index(name) is Some(n) {
      put_c(sk, Tangent(a=n, b=arc))
    }
    kept.used_up.push((curve_id(sk, line), supports[i]))
    stubs.push(line)
  }
  if stubs.is_empty() {
    return (arc, kept)
  }
  let before = sk.constraints.map(c => c.id)
  sk.remove_curves(stubs)
  let left = sk.constraints.map(c => c.id)
  kept.dropped.append(before.filter(id => !left.contains(id)))
  guard sk.curve_index(arc_id) is Some(arc) else {
    raise Refused("the fillet arc is gone")
  }
  (arc, kept)
}

///|
/// An arc about `center` between two points, the short way round.
fn arc_between(
  sk : @sketch.Sketch,
  center : @values.Vec2,
  a : Int32,
  b : Int32,
) -> Int32 raise Refused {
  let (qa, qb) = (at_point(sk, a), at_point(sk, b))
  asked(() => {
    if (qa - center).cross(qb - center) > 0.0 {
      sk.add_arc(center, qa, qb, a~, b~)
    } else {
      sk.add_arc(center, qb, qa, a=b, b=a)
    }
  })
}

///|
/// The two curves with ends that make a corner, and the point they share.
fn curve_corner(
  sk : @sketch.Sketch,
  corner : Corner,
  takes : (Int32) -> Bool,
  sides : (Array[Int32]) -> Array[Int32],
) -> (Int32, Int32, Int32)? {
  match corner {
    At(name) => {
      guard sk.resolve_point(name) is Some(q) else { return None }
      let at = []
      for i in 0..<sk.curves.length() {
        if takes(i) &&
          ends_of(sk, i) is Some(ends) &&
          shares(ends, q) &&
          !sk.is_linked_curve(i) &&
          !is_ellipse_axis(sk, i) {
          at.push(i)
        }
      }
      if sides(at) is [a, b] {
        Some((a, b, q))
      } else {
        None
      }
    }
    Between(_) => {
      guard pair_of(sk, corner) is Some((a, b)) &&
        a != b &&
        takes(a) &&
        takes(b) &&
        !is_ellipse_axis(sk, a) &&
        !is_ellipse_axis(sk, b) &&
        ends_of(sk, a) is Some(ea) &&
        ends_of(sk, b) is Some(eb) &&
        shared_end(ea, eb) is Some(q) else {
        return None
      }
      Some((a, b, q))
    }
  }
}

///|
/// Fillet a corner where a line meets an arc, or two arcs meet: the arc of radius `r` touching
/// both, nearest the corner; both curves are cut back to it. `None` when the corner is not of
/// that kind.
fn round_corner(
  sk : @sketch.Sketch,
  corner : Corner,
  r : Double,
  opened : Int32?,
) -> (Int32, CornerKept)? raise Refused {
  guard curve_corner(sk, corner, i => takes_side(sk, i), at => at)
    is Some((ca, cb, q)) &&
    @sketch.shape_of(sk, ca) is Some(sa) &&
    @sketch.shape_of(sk, cb) is Some(sb) &&
    sk.point(q) is Some(pc) else {
    return None
  }
  let offsets = (sh : @sketch.Shape) => {
    match sh {
      Line(a~, b~) => {
        guard (b - a).normalized() is Some(d) else { return [] }
        let side = (s : Double) => {
          let by = d.perp().scale(r * s)
          @sketch.Shape::Line(a=a + by, b=b + by)
        }
        [side(1.0), side(-1.0)]
      }
      Round(c~, r=rr, ..) => {
        let around = r => @sketch.Shape::Round(c~, r~, start=0.0, sweep=TAU)
        if rr - r > 1.0e-9 {
          [around(rr + r), around(rr - r)]
        } else {
          [around(rr + r)]
        }
      }
    }
  }
  // A tangent point at a curve's other end would leave nothing of it: that radius does not fit,
  // as one too large for two lines doesn't.
  let far = c => {
    match ends_of(sk, c) {
      Some((a, b)) => sk.point(if a == q { b } else { a })
      None => None
    }
  }
  let (far_a, far_b) = (far(ca), far(cb))
  let used_up = (t : @values.Vec2, end : @values.Vec2?) => {
    end is Some(e) && t.dist(e) < TOL * 10.0
  }
  // A newly opened circle has coincident ends: boundedness alone admits both tangent points. Cut
  // back the end on the picked side.
  let wrong_way = (ci : Int32, sh : @sketch.Shape, t : @values.Vec2) => {
    opened is Some(circle) &&
    circle == ci &&
    ends_of(sk, ci) is Some((a, _)) &&
    (if a == q { sh.param(t) > PI } else { sh.param(t) < PI })
  }
  // Where the curves meet smoothly, the round's tangent points fall on the corner within
  // rounding: an arc of no length, refused as such.
  let mut smooth = false
  let mut short = false
  let mut best : (Double, @values.Vec2, @values.Vec2, @values.Vec2)? = None
  for oa in offsets(sa) {
    for ob in offsets(sb) {
      for cen in @sketch.intersections(oa, ob) {
        let (ta, tb) = (sa.project(cen), sb.project(cen))
        if on_bounded(sa, ta) is None || on_bounded(sb, tb) is None {
          continue
        }
        if ta.dist(pc) < TOL * 10.0 || tb.dist(pc) < TOL * 10.0 {
          smooth = true
          continue
        }
        if used_up(ta, far_a) || used_up(tb, far_b) {
          short = true
          continue
        }
        if wrong_way(ca, sa, ta) || wrong_way(cb, sb, tb) {
          continue
        }
        let score = ta.dist(pc) + tb.dist(pc)
        if best is Some((least, _, _, _)) && !(score < least) {
          continue
        }
        best = Some((score, cen, ta, tb))
      }
    }
  }
  guard best is Some((_, cen, ta, tb)) else {
    raise Refused(
      if smooth && !short {
        "the curves meet smoothly there: there is no corner to round"
      } else {
        "that radius does not fit the corner"
      },
    )
  }
  let na = new_point(sk, ta)
  let nb = new_point(sk, tb)
  swap_point(sk, ca, q, na)
  swap_point(sk, cb, q, nb)
  let arc = arc_between(sk, cen, na, nb)
  put_c(sk, Tangent(a=ca, b=arc))
  put_c(sk, Tangent(a=cb, b=arc))
  match keep_corner(sk, q, [(ca, na), (cb, nb)], false) {
    Some(kept) => Some((arc, kept))
    None => {
      sk.remove_points([q])
      Some((arc, CornerKept::none()))
    }
  }
}
