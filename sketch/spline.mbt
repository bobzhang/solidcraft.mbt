// Splines of every kind at given places: open or closed, through their points
// or over them, with tangent handles, or with knots and weights of their own.
// Ported from `crates/sketch/src/curves.rs` (`*_mode`, `*_with_handles`) and
// `crates/sketch/src/periodic.rs`.

///|
/// Sampling tolerance of a closed control spline's polyline.
const CLOSED_SPLINE_TOL : Double = 1.0e-3

///|
/// A spline with its points where they are.
priv struct SplineShape {
  /// A closed fit spline ends where it starts; a closed control spline has each
  /// point once.
  p : Array[@values.Vec2]
  control : Bool
  degree : Int32
  periodic : Bool
  nurbs : Nurbs?
  handles : Array[@values.Vec2]
}

///|
fn State::spline(self : State, c : Int32) -> SplineShape? {
  guard self.sk.curves.get(c)
    is Some(
      { kind: Spline(pts~, control~, degree~, periodic~, nurbs~, handles~), .. },
    ) else {
    return None
  }
  let p = pts.map(i => self.p(i))
  if periodic && !control && !p.is_empty() {
    p[p.length() - 1] = p[0]
  }
  Some({
    p,
    control,
    degree,
    periodic,
    nurbs,
    handles: if control {
      []
    } else {
      handles.map(i => self.p(i))
    },
  })
}

///|
/// Can a closed control spline have so many points and this degree.
pub fn validate_closed_control(
  points : Int32,
  degree : Int32,
) -> Unit raise SketchError {
  let most = @values.MAX_BEZIER_DEGREE
  if degree < 3 || degree > most {
    raise Invalid("a closed control spline has degree 3 to \{most}")
  }
  if points < degree + 1 || points > MAX_SPLINE_POINTS {
    raise Invalid(
      "a closed control spline of degree \{degree} needs \{degree + 1} to \{MAX_SPLINE_POINTS} control points",
    )
  }
}

///|
fn validate_periodic_points(p : Array[@values.Vec2]) -> Unit raise SketchError {
  let ok = p.length() <= MAX_SPLINE_POINTS &&
    (try @fit.check_periodic(p) catch {
      _ => false
    } noraise {
      _ => true
    })
  if !ok {
    raise Invalid(
      "periodic fit spline needs 3 distinct cyclic samples, an exact closing point, and regular bounded chords",
    )
  }
}

///|
/// The cubic pieces of the closed spline through `p`, whose last point is its
/// first.
pub fn periodic_beziers(
  p : Array[@values.Vec2],
) -> Array[@values.Seg2] raise SketchError {
  validate_periodic_points(p)
  fitted(() => @fit.fit_beziers(p, periodic=true))
}

///|
/// The cubic pieces of the natural spline through `p`, or of the closed one.
pub fn fit_beziers_mode(
  p : Array[@values.Vec2],
  periodic : Bool,
) -> Array[@values.Seg2] raise SketchError {
  if periodic {
    periodic_beziers(p)
  } else {
    fitted(() => @fit.fit_beziers(p))
  }
}

///|
/// Is every closed spline of the sketch one that can be.
pub fn Sketch::validate_periodic_splines(
  self : Sketch,
) -> Unit raise SketchError {
  fn bad() -> SketchError {
    Invalid(
      "periodic fit spline needs 3 distinct cyclic samples, an exact closing point, and regular bounded chords",
    )
  }

  let mut work = 0
  for c in self.curves {
    guard c.kind is Spline(pts~, control~, degree~, periodic=true, ..) else {
      continue
    }
    work += pts.length()
    if work > 1000000 || pts.length() > MAX_SPLINE_POINTS {
      raise bad()
    }
    let p = pts.map(i => {
      match self.point(i) {
        Some(p) => p
        None => raise bad()
      }
    })
    if control {
      validate_closed_control(pts.length(), degree)
      if p.any(p => !p.is_finite()) {
        raise Invalid("a closed control spline's points must be finite")
      }
    } else {
      if degree != 3 {
        raise bad()
      }
      validate_periodic_points(p)
    }
  }
}

///|
/// What the handle of the fit point `i` is measured against: a third of the mean
/// chord beside it. So a spline scales with its points and handles, and a handle
/// is about as long as the arm of its Bézier piece.
fn handle_unit(p : Array[@values.Vec2], periodic : Bool, i : Int32) -> Double {
  let n = p.length()
  let count = if periodic { n - 1 } else { n }
  let before = if i > 0 {
    Some(p[i - 1].dist(p[i]))
  } else if periodic && count > 0 {
    Some(p[count - 1].dist(p[count]))
  } else {
    None
  }
  let after = if i + 1 < n { Some(p[i].dist(p[i + 1])) } else { None }
  let unit = match (before, after) {
    (Some(a), Some(b)) => (a + b) / 2.0
    (Some(a), None) | (None, Some(a)) => a
    (None, None) => 1.0
  }
  let unit = unit / 3.0
  if @values.is_finite(unit) {
    fmax(unit, 1.0e-9)
  } else {
    1.0
  }
}

///|
/// Where the handles of a spline through `p` are while nobody has moved one: on
/// its tangents, forward along the curve, but back from the last point of an
/// open one.
pub fn fit_tangent_handles(
  p : Array[@values.Vec2],
  periodic : Bool,
) -> Array[@values.Vec2] raise SketchError {
  let n = p.length()
  if periodic {
    let pieces = periodic_beziers(p)
    let count = n - 1
    return Array::makei(count, i => {
      guard pieces.get(i) is Some(Cubic(p0~, p1~, ..)) else {
        raise SketchError::Invalid("periodic spline tangent data is incomplete")
      }
      let slope = (p1 - p0).scale(3.0 / p[i].dist(p[i + 1]))
      let handle = p[i] + slope.scale(handle_unit(p, true, i))
      if handle.dist(p[i]) > 1.0e-9 {
        handle
      } else {
        match (p[i + 1] - p[i]).normalized() {
          Some(d) => p[i] + d.scale(1.0e-6)
          None => raise Invalid("periodic spline has a degenerate chord")
        }
      }
    })
  }
  let spans = fit_spans(p)
  if spans.is_empty() {
    raise Invalid("a spline needs at least two fit points")
  }
  Array::makei(n, i => {
    let last = i + 1 == n
    let (derivative, chord) = if i == 0 {
      (spans[0].da, p[0].dist(p[1]))
    } else {
      (spans[i - 1].db, p[i - 1].dist(p[i]))
    }
    let arm = derivative
      .over(fmax(chord, 1.0e-9))
      .scale(handle_unit(p, false, i))
    let handle = if last { p[i] - arm } else { p[i] + arm }
    if handle.dist(p[i]) > 1.0e-9 {
      handle
    } else {
      let along = if last { p[i] - p[i - 1] } else { p[i + 1] - p[i] }
      match along.normalized() {
        Some(d) if last => p[i] - d.scale(1.0e-6)
        Some(d) => p[i] + d.scale(1.0e-6)
        None => raise SketchError::Invalid("spline has a degenerate tangent")
      }
    }
  })
}

///|
/// The cubic pieces of the spline through `p` with its tangents at `handles`;
/// without any, the natural or closed one.
pub fn fit_beziers_with_handles(
  p : Array[@values.Vec2],
  handles : Array[@values.Vec2],
  periodic : Bool,
) -> Array[@values.Seg2] raise SketchError {
  if handles.is_empty() {
    return fit_beziers_mode(p, periodic)
  }
  let n = p.length()
  let count = if periodic { n - 1 } else { n }
  if handles.length() != count ||
    n < 2 ||
    p.any(p => !in_range(p)) ||
    handles.any(p => !in_range(p)) {
    raise Invalid("spline tangent handles do not match its fit points")
  }
  if periodic {
    validate_periodic_points(p)
  }
  let slopes = handles.mapi((i, handle) => {
    let arm = if periodic || i + 1 < n { handle - p[i] } else { p[i] - handle }
    arm.over(handle_unit(p, periodic, i))
  })
  let pieces : Array[@values.Seg2] = []
  for i in 0..<(n - 1) {
    let next = if i + 1 == count { 0 } else { i + 1 }
    let (p0, p3) = (p[i], p[i + 1])
    let chord = fmax(p0.dist(p3), 1.0e-9)
    let p1 = p0 + slopes[i].scale(chord / 3.0)
    let p2 = p3 - slopes[next].scale(chord / 3.0)
    if !(in_range(p0) && in_range(p1) && in_range(p2) && in_range(p3)) {
      raise Invalid("spline tangent handle produces an out-of-range curve")
    }
    pieces.push(Cubic(p0~, p1~, p2~, p3~))
  }
  pieces
}

///|
/// The cubic pieces of a closed spline or one with handles; none where it is
/// not a curve.
fn SplineShape::fit_pieces(self : SplineShape) -> Array[@values.Seg2] {
  try fit_beziers_with_handles(self.p, self.handles, self.periodic) catch {
    _ => []
  } noraise {
    pieces => pieces
  }
}

///|
fn cubic_at(seg : @values.Seg2, t : Double) -> @values.Vec2 {
  guard seg is Cubic(p0~, p1~, p2~, p3~) else { return @values.vec2_zero }
  let u = 1.0 - t
  p0.scale(u * u * u) +
  p1.scale(3.0 * u * u * t) +
  p2.scale(3.0 * u * t * t) +
  p3.scale(t * t * t)
}

///|
/// The closed control spline's exact pieces.
fn SplineShape::closed_segs(self : SplineShape) -> Array[@values.Seg2] {
  match closed_control_beziers(self.p, self.degree) {
    Some(pieces) => pieces.filter_map(b => @profile.bezier(b))
    None => []
  }
}

///|
/// The point at `t` from 0 to 1. A closed fit spline is run through by the
/// length of its chords, any other by its spans or knots.
fn SplineShape::point(self : SplineShape, t : Double) -> @values.Vec2 {
  let { p, control, degree, periodic, nurbs, handles, } = self
  let start = p.get(0).unwrap_or(@values.vec2_zero)
  if nurbs is Some(own) {
    return own.point(p, degree, t).unwrap_or(start)
  }
  let t = fmin(fmax(t, 0.0), 1.0)
  if periodic && control {
    let pieces = self.closed_segs()
    if pieces.is_empty() {
      return start
    }
    let (i, s) = span_at(t, pieces.length())
    return pieces[i].point_at(fmin(fmax(s, 0.0), 1.0))
  }
  if !periodic && handles.is_empty() {
    return spline_point(p, control, degree, t)
  }
  let pieces = self.fit_pieces()
  if pieces.is_empty() {
    return start
  }
  if !periodic {
    let (i, s) = span_at(t, pieces.length())
    return cubic_at(pieces[i], s)
  }
  let lengths = Array::makei(p.length() - 1, i => p[i].dist(p[i + 1]))
  let mut left = t * lengths.fold(init=0.0, (a, b) => a + b)
  let mut i = 0
  while i + 1 < pieces.length() && left > lengths[i] {
    left -= lengths[i]
    i += 1
  }
  cubic_at(pieces[i], fmin(fmax(left / fmax(lengths[i], 1.0e-9), 0.0), 1.0))
}

///|
/// The span at `t` of `n` equal ones, and how far into it.
fn span_at(t : Double, n : Int32) -> (Int32, Double) {
  let x = t * n.to_double()
  let i = x.floor().to_int()
  let i = if i < n - 1 { i } else { n - 1 }
  (i, x - i.to_double())
}

///|
fn SplineShape::polyline(self : SplineShape) -> Array[@values.Vec2] {
  let { p, control, degree, periodic, nurbs, handles, } = self
  if nurbs is Some(own) {
    return own.polyline(p, degree)
  }
  if periodic && control {
    let out : Array[@values.Vec2] = []
    for seg in self.closed_segs() {
      for q in seg.polyline(CLOSED_SPLINE_TOL) {
        if !(out is [.., last] && last.dist(q) <= 1.0e-12) {
          out.push(q)
        }
      }
    }
    return out
  }
  if !periodic && handles.is_empty() {
    return spline_polyline(p, control, degree)
  }
  let pieces = self.fit_pieces()
  if pieces.is_empty() {
    return []
  }
  let out = []
  for piece in pieces {
    for i in 0..<SPAN_SAMPLES {
      out.push(cubic_at(piece, i.to_double() / SPAN_SAMPLES.to_double()))
    }
  }
  out.push(p[p.length() - 1])
  out
}

///|
/// The exact pieces; none for a general weighted spline.
fn SplineShape::segs(self : SplineShape) -> Array[@values.Seg2] {
  let { p, control, degree, periodic, nurbs, handles, } = self
  if p.length() < 2 {
    return []
  }
  match nurbs {
    Some(own) => own.segs(p, degree).unwrap_or([])
    None if control && periodic => self.closed_segs()
    None if !periodic && handles.is_empty() => spline_segs(p, control, degree)
    None => self.fit_pieces()
  }
}

///|
/// The unit tangent at the start or end, along the curve. A closed control
/// spline has no end.
fn SplineShape::end_tangent(self : SplineShape, at_end : Bool) -> @values.Vec2? {
  let { p, control, periodic, handles, .. } = self
  if control && periodic {
    return None
  }
  if control || (!periodic && handles.is_empty()) {
    return spline_end_tangent(p, control, at_end)
  }
  match self.fit_pieces() {
    [] => None
    [.., Cubic(p2~, p3~, ..)] if at_end => (p3 - p2).normalized()
    [Cubic(p0~, p1~, ..), ..] => (p1 - p0).normalized()
    _ => None
  }
}

///|
/// A weighted spline without exact pieces of the kinds a sketch has.
fn SplineShape::is_general(self : SplineShape) -> Bool {
  match self.nurbs {
    Some(own) =>
      own.is_general(self.degree) && own.fits(self.p.length(), self.degree)
    None => false
  }
}

///|
/// The nearest point of a spline with knots and weights of its own, and the
/// direction there.
fn SplineShape::rational_closest(
  self : SplineShape,
  q : @values.Vec2,
) -> (@values.Vec2, @values.Vec2)? {
  match self.nurbs {
    Some({ knots, weights, }) =>
      @fit.rational_closest(self.p, self.degree, knots, weights, q)
    None => None
  }
}

///|
/// The nearest place on a control spline without differing weights.
fn SplineShape::closest(self : SplineShape, q : @values.Vec2) -> @fit.Closest? {
  if !self.control {
    return None
  }
  match self.nurbs {
    Some({ knots, weights, }) =>
      @fit.bspline_closest(
        self.p,
        self.degree,
        q,
        periodic=self.periodic,
        knots~,
        weights~,
      )
    None => @fit.bspline_closest(self.p, self.degree, q, periodic=self.periodic)
  }
}

///|
/// What closing the splines of a solved sketch comes to.
priv enum ClosedSplines {
  /// The sketch has no closed fit spline.
  Open
  /// Where every point is then.
  Closed(Array[@values.Vec2])
  /// Points that must be one are held apart, or a spline would be no curve.
  Refused
}

///|
/// Put the two ends of every closed fit spline exactly together, and so all that
/// are joined by several splines: where a held one is, or else the first.
fn State::close_splines(self : State) -> ClosedSplines {
  let sk = self.sk
  let closed = sk.curves.filter_map(c => {
    match c.kind {
      Spline(pts~, control=false, periodic=true, degree~, ..) =>
        Some((pts, degree))
      _ => None
    }
  })
  if closed.is_empty() {
    return Open
  }
  let n = sk.points.length()
  let at = Array::makei(n, i => self.p(i))
  let parent = Array::makei(n, i => i)
  for spline in closed {
    if spline.0 is [a, .., b] && a >= 0 && b >= 0 && a < n && b < n {
      @union_find.union(parent, b, a)
    }
  }
  let fixed = (p : Int32) => self.lay.var_of(p) < 0
  let chosen = Array::make(n, -1)
  let mut valid = true
  for i in 0..<n {
    let root = @union_find.find(parent, i)
    let before = chosen[root]
    if before < 0 {
      chosen[root] = i
    } else {
      if fixed(i) && fixed(before) && at[i] != at[before] {
        valid = false
      }
      if fixed(i) && !fixed(before) {
        chosen[root] = i
      }
    }
  }
  let places = Array::makei(n, i => at[chosen[@union_find.find(parent, i)]])
  for spline in closed {
    let (pts, degree) = spline
    let p = pts.filter_map(i => places.get(i))
    let ok = degree == 3 &&
      p.length() == pts.length() &&
      (try validate_periodic_points(p) catch {
        _ => false
      } noraise {
        _ => true
      })
    valid = valid && ok
  }
  if valid {
    Closed(places)
  } else {
    Refused
  }
}
