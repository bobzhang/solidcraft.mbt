// Points added to a spline and taken out of it, and a spline run the other way.
// Ported from `crates/sketch/src/spline_points.rs`.
//
// The spline keeps its index and its other points, so what holds them and the
// curve stays. A control spline takes no new points: with uniform knots, one
// more would move the whole curve.

///|
/// A new point nearer than this to one of the spline's, as a share of its size,
/// would double it.
const SAME_POINT : Double = 1.0e-6

///|
/// Insert a fit point where the spline passes nearest to `at`; its index. The
/// curve still runs through all its points, and shifts a little between them.
pub fn Sketch::insert_spline_point(
  self : Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Int32 raise SketchError {
  let pts = self.editable_spline(ci)
  if !at.is_finite() {
    raise Invalid("the position must be finite")
  }
  let pos = self.places(pts)
  let pieces = self.exact_pieces(ci)
  // One piece between any two points next to each other.
  if pieces.is_empty() || pieces.length() + 1 != pos.length() {
    raise Invalid("the spline has no exact pieces to place a point on")
  }
  let mut best = @double.infinity
  let mut piece = 0
  let mut new = pos[0]
  let mut slope = @values.vec2_zero
  for i, seg in pieces {
    let t = seg.closest_param(at)
    let q = seg.point_at(t)
    let d = q.dist(at)
    if d < best {
      best = d
      piece = i
      new = q
      slope = seg.derivative(t)
    }
  }
  let (a, b) = (pos[piece], pos[piece + 1])
  let near = SAME_POINT * spread(pos)
  if a.dist(new) <= near || b.dist(new) <= near {
    raise Invalid("there is already a spline point there")
  }
  // A handle there follows the curve.
  let chord = fmax(a.dist(b), 1.0e-9)
  let unit = fmax((a.dist(new) + new.dist(b)) / 2.0, 1.0e-9)
  let handle = new + slope.scale(unit / chord)
  let p = self.add_point(new)
  self.curves[ci].set_spline(pts=with_inserted(pts, piece + 1, p))
  self.add_spline_handle(ci, piece + 1, p, handle, last=false)
  p
}

///|
fn with_inserted(all : Array[Int32], at : Int32, x : Int32) -> Array[Int32] {
  let out = all.copy()
  out.insert(if at < out.length() { at } else { out.length() }, x)
  out
}

///|
/// If the spline has handles, give its new point `p`, its handle number `at`, one
/// too. That of an open spline's `last` point points back.
fn Sketch::add_spline_handle(
  self : Sketch,
  ci : Int32,
  at : Int32,
  p : Int32,
  handle : @values.Vec2,
  last~ : Bool,
) -> Unit raise SketchError {
  let c = self.curves[ci]
  guard c.kind is Spline(handles~, ..) && !handles.is_empty() else { return }
  let h = self.add_point(handle)
  c.set_spline(handles=with_inserted(handles, at, h))
  if last {
    self.add_handle_line(c.id, h, p)
  } else {
    self.add_handle_line(c.id, p, h)
  }
}

///|
/// Do a constraint on the point, or a tangency of the curve, hold an end.
fn Sketch::holds_end(self : Sketch, ci : Int32, p : Int32) -> Bool {
  self.constraints.any(k => {
    let (points, curves) = k.kind.indices()
    points.contains(p) ||
    (curves.contains(ci) && k.kind is (Tangent(..) | Smooth(..)))
  })
}

///|
/// Run a fit spline on to a new last point, or `at_start` a new first one; its
/// index. The old end becomes an inner point, so nothing else may be joined to it.
/// The original counts the line of the end's own handle too, so a spline with
/// handles is refused, though it goes on to place a handle at the new end.
pub fn Sketch::extend_spline(
  self : Sketch,
  ci : Int32,
  to : @values.Vec2,
  at_start : Bool,
) -> Int32 raise SketchError {
  let pts = self.editable_spline(ci)
  let c = self.curves[ci]
  if c.kind is Spline(periodic=true, ..) {
    raise Invalid("a closed spline has no end to extend")
  }
  if !to.is_finite() {
    raise Invalid("the position must be finite")
  }
  guard pts is [first, .., last] else { raise Invalid("empty spline") }
  let end = if at_start { first } else { last }
  let mut joined = self.holds_end(ci, end)
  for i, other in self.curves {
    joined = joined || (i != ci && other.kind.uses(end))
  }
  if joined {
    raise Invalid(
      "that end of the spline is joined to other geometry; add the point inside the spline instead",
    )
  }
  let pos = self.places(pts)
  let near = SAME_POINT * spread(pos)
  if pos.any(p => p.dist(to) <= near) {
    raise Invalid("there is already a spline point there")
  }
  let old_end = if at_start { pos[0] } else { pos[pos.length() - 1] }
  // The handle of a last point points back, that of an inner one forward.
  if !at_start &&
    c.kind is Spline(handles=[.., h], ..) &&
    self.points.get(h) is Some(q) {
    q.pos = old_end.scale(2.0) - q.pos
  }
  let along = (to - old_end).normalized().unwrap_or(@values.vec2_x)
  let handle = to - along.scale(fmax(old_end.dist(to), 1.0e-9))
  let p = self.add_point(to)
  let at = if at_start { 0 } else { pts.length() }
  c.set_spline(pts=with_inserted(pts, at, p))
  self.add_spline_handle(ci, at, p, handle, last=!at_start)
  p
}

///|
/// Take a point out of a spline: true when the point itself went too, with what
/// held it. It stays when another curve uses it, and the origin always does. An
/// open spline keeps two points and any end joined to something; a closed one its
/// closing point and three others.
pub fn Sketch::remove_spline_point(
  self : Sketch,
  ci : Int32,
  p : Int32,
) -> Bool raise SketchError {
  guard self.curves.get(ci) is Some(curve) else { raise Unknown("curve \{ci}") }
  guard curve.kind is Spline(pts~, periodic~, control~, nurbs~, ..) else {
    raise WrongKind(curve.id, "only a spline has points to remove")
  }
  if control && periodic {
    raise Invalid(
      "not supported yet: removing a control point from a closed control spline",
    )
  }
  if nurbs is Some(_) {
    raise Invalid(
      "a spline with its own knots keeps every control point: its knots would no longer fit the rest",
    )
  }
  if curve.link is Some(_) {
    raise Invalid(
      "a projected spline follows its source; its points can't be removed",
    )
  }
  if self.is_freeform_offset_output(curve.id) {
    raise Invalid(
      "an offset spline follows its source; break the offset association first",
    )
  }
  if self.is_linked_freeform_offset_source(curve.id) {
    raise Invalid(
      "not supported yet: removing a point from a spline that has an offset; break the offset association first",
    )
  }
  if self.patterns.any(pattern => pattern.contains(curve.id)) {
    raise Invalid("not supported yet: removing a point from a patterned spline")
  }
  let mut at = -1
  for i, q in pts {
    if q == p {
      if at >= 0 {
        raise Invalid("that point closes the spline; remove another one")
      }
      at = i
    }
  }
  if at < 0 {
    raise Invalid("that point isn't one of \{curve.id}'s points")
  }
  let last = pts.length() - 1
  let inner = at != 0 && at != last
  if periodic && !inner {
    raise Invalid("a closed spline's closing point stays; remove another one")
  }
  if pts.length() < (if periodic { 5 } else { 3 }) {
    raise Invalid(
      "a spline keeps at least \{if periodic { 3 } else { 2 }} points",
    )
  }
  let id = curve.id
  // Its handle lines and polygon are part of it.
  fn own(c : Curve) {
    c.spline_guide_owner() == Some(id)
  }

  if !periodic && !inner {
    let mut joined = self.holds_end(ci, p)
    for i, c in self.curves {
      joined = joined || (i != ci && !own(c) && c.kind.uses(p))
    }
    if joined {
      raise Invalid(
        "that end of the spline is joined to other geometry or held by a constraint; remove those first",
      )
    }
  }
  // Of its polygon the sides at the point go, and one takes their place.
  let sides = []
  for i, c in self.curves {
    if c.spline_control_polygon_of == Some(id) && c.kind.uses(p) {
      sides.push(i)
    }
  }
  let across = if sides.is_empty() || !inner {
    None
  } else {
    Some((pts[at - 1], pts[at + 1]))
  }
  if across is Some((a, b)) && a == b {
    raise Invalid(
      "removing that point would put the same control point twice in a row; remove another one",
    )
  }
  let left = pts.copy()
  left.remove(at) |> ignore
  if periodic {
    validate_periodic_points(self.places(left))
  }
  let mut handle = None
  if curve.kind is Spline(handles~, ..) {
    let handles = handles.copy()
    if at < handles.length() {
      handle = Some(handles.remove(at))
    }
    curve.set_spline(pts=left, handles~)
  }
  if handle is Some(h) {
    let lines = []
    for i, c in self.curves {
      if own(c) && c.kind.uses(h) && c.kind.uses(p) {
        lines.push(i)
      }
    }
    self.drop_curves(lines)
  }
  // The indices of `sides` hold: a spline has handles or a polygon, not both.
  self.drop_curves(sides)
  if across is Some((a, b)) {
    self.add_polygon_side(id, a, b) |> ignore
  }
  let gone = []
  let goes = p != 0 && !self.point_used_by_curve(p)
  if goes {
    gone.push(p)
  }
  if handle is Some(h) && h != 0 && !self.point_used_by_curve(h) {
    gone.push(h)
  }
  self.keep_ties_through(gone)
  self.remove_points(gone)
  goes
}

///|
/// Run a spline the other way along the same path. What holds its points and the
/// curve stays.
pub fn Sketch::reverse_spline(
  self : Sketch,
  ci : Int32,
) -> Unit raise SketchError {
  guard self.curves.get(ci) is Some(c) else { raise Unknown("curve \{ci}") }
  guard c.kind is Spline(pts~, control~, degree~, periodic~, nurbs~, handles~) else {
    raise WrongKind(c.id, "only a spline can be reversed")
  }
  if c.link is Some(_) {
    raise Invalid(
      "a projected spline follows its source; it can't be reversed on its own",
    )
  }
  // An offset's side is taken along its sources' directions.
  if self.is_offset_source(c.id) || self.is_offset_output(c.id) {
    raise Invalid(
      "the spline is part of an offset; break the offset association first",
    )
  }
  let pts = pts.rev()
  let handles = if periodic && handles is [first, .. rest] {
    // The closing point is the first, which keeps its place.
    [first, ..rest.to_owned().rev()]
  } else {
    handles.rev()
  }
  let nurbs = nurbs.map(own => own.reversed())
  c.kind = Spline(pts~, control~, degree~, periodic~, nurbs~, handles~)
  // The end handles of an open spline point the other way already.
  for i, h in handles {
    if periodic || (i != 0 && i + 1 != handles.length()) {
      if self.point(pts[i]) is Some(at) && self.points.get(h) is Some(q) {
        q.pos = at.scale(2.0) - q.pos
      }
    }
  }
}

///|
/// The points of a spline that may take another.
fn Sketch::editable_spline(
  self : Sketch,
  ci : Int32,
) -> Array[Int32] raise SketchError {
  guard self.curves.get(ci) is Some(c) else { raise Unknown("curve \{ci}") }
  guard c.kind is Spline(pts~, control~, ..) else {
    raise WrongKind(c.id, "only a spline takes another point")
  }
  if control {
    raise Invalid(
      "not supported yet: adding a point to a control point spline (it would reshape the whole curve)",
    )
  }
  if c.link is Some(_) {
    raise Invalid(
      "a projected spline follows its source; it takes no points of its own",
    )
  }
  if self.is_freeform_offset_output(c.id) {
    raise Invalid(
      "an offset spline follows its source; break the offset association first",
    )
  }
  if self.is_linked_freeform_offset_source(c.id) {
    raise Invalid(
      "not supported yet: adding a point to a spline that has an offset; break the offset association first",
    )
  }
  if self.patterns.any(p => p.contains(c.id)) {
    raise Invalid("not supported yet: adding a point to a patterned spline")
  }
  if pts.length() >= MAX_SPLINE_POINTS {
    raise Invalid("a spline has at most \{MAX_SPLINE_POINTS} points")
  }
  pts
}

///|
/// The diagonal of the points' box, at least 1 mm.
fn spread(pos : Array[@values.Vec2]) -> Double {
  let mut lo = @values.vec2(@double.infinity, @double.infinity)
  let mut hi = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  for p in pos {
    lo = @values.vec2(fmin(lo.x, p.x), fmin(lo.y, p.y))
    hi = @values.vec2(fmax(hi.x, p.x), fmax(hi.y, p.y))
  }
  if lo.is_finite() && hi.is_finite() {
    fmax(lo.dist(hi), 1.0)
  } else {
    1.0
  }
}
