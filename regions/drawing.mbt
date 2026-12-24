// What `profiles.rs` reads of a sketch, taken from it once: its points, and each
// curve as profile finding sees it. In the original these are calls on `Sketch`
// (`segs`, `exact_segs` of `model.rs`), each of which works the curve out again.

///|
priv enum DrawnKind {
  Line(a~ : Int32, b~ : Int32)
  Circle(c~ : Int32, r~ : Double)
  Arc(c~ : Int32, a~ : Int32, b~ : Int32)
  Conic(a~ : Int32, b~ : Int32, apex~ : Int32, rho~ : Double)
  /// An ellipse or a spline, by its boundary segments and, where it is open, its end
  /// points. `exact` when the segments are the curve itself, not chords of it.
  Free(ends~ : (Int32, Int32)?, segs~ : Array[@values.Seg2], exact~ : Bool)
}

///|
fn DrawnKind::ends(self : DrawnKind) -> (Int32, Int32)? {
  match self {
    Line(a~, b~) | Arc(a~, b~, ..) | Conic(a~, b~, ..) => Some((a, b))
    Circle(..) => None
    Free(ends~, ..) => ends
  }
}

///|
priv struct DrawnCurve {
  id : String
  kind : DrawnKind
  /// Whether it can bound a profile: not construction, not a centerline, not infinite.
  drawn : Bool
  linked : Bool
}

///|
priv struct Drawing {
  points : Array[@values.Vec2]
  curves : Array[DrawnCurve]
}

///|
fn Drawing::of(sk : @sketch.Sketch) -> Drawing {
  let curves = sk.curves.mapi((ci, c) => {
    let drawn = !c.construction && !c.centerline && !c.infinite
    let kind = match c.kind {
      Line(a~, b~) => DrawnKind::Line(a~, b~)
      Circle(c=centre, r~) => Circle(c=centre, r~)
      Arc(c=centre, a~, b~) => Arc(c=centre, a~, b~)
      Conic(a~, b~, apex~, rho~) => Conic(a~, b~, apex~, rho~)
      _ => free_form(sk, ci, c)
    }
    { id: c.id, kind, drawn, linked: c.link is Some(_), }
  })
  { points: sk.points.map(p => p.pos), curves, }
}

///|
/// Is it an ellipse, conic or spline whose points the sketch has.
fn whole_free_form(sk : @sketch.Sketch, c : @sketch.Curve) -> Bool {
  c.kind.is_freeform() &&
  c.kind.point_ids().all(p => p >= 0 && p < sk.points.length())
}

///|
/// The chords of a free-form curve's polyline: `Sketch::segs` of the original.
fn chords_of(sk : @sketch.Sketch, ci : Int32) -> Array[@values.Seg2] {
  let poly = sk.polyline(ci)
  let segs : Array[@values.Seg2] = []
  for i in 1..<poly.length() {
    if poly[i - 1].dist(poly[i]) > 1.0e-12 {
      segs.push(Line(a=poly[i - 1], b=poly[i]))
    }
  }
  segs
}

///|
/// An ellipse or a spline: its exact pieces or, for what has none (an ellipse whose
/// major axis has no length, a spline of too high a degree), chords along it.
fn free_form(sk : @sketch.Sketch, ci : Int32, c : @sketch.Curve) -> DrawnKind {
  let ends = c.kind.ends()
  if !whole_free_form(sk, c) {
    return Free(ends~, segs=[], exact=false)
  }
  let exact = match c.kind {
    Ellipse(c~, m~, ..) =>
      (sk.point(c), sk.point(m)) is (Some(c), Some(m)) &&
      (m - c).perp().normalized() is Some(_)
    Spline(control=true, degree~, ..) => degree <= @values.MAX_BEZIER_DEGREE
    _ => true
  }
  if exact {
    let segs = sk.exact_pieces(ci)
    if !segs.is_empty() {
      return Free(ends~, segs~, exact=true)
    }
  }
  Free(ends~, segs=chords_of(sk, ci), exact=false)
}

///|
fn Drawing::point(self : Drawing, i : Int32) -> @values.Vec2? {
  self.points.get(i)
}

///|
/// The two points of an open curve, where both are there.
fn Drawing::two_points(
  self : Drawing,
  a : Int32,
  b : Int32,
) -> (@values.Vec2, @values.Vec2)? {
  if (self.point(a), self.point(b)) is (Some(a), Some(b)) {
    Some((a, b))
  } else {
    None
  }
}

///|
/// The id of curve `ci` (empty for none).
fn Drawing::id(self : Drawing, ci : Int32) -> String {
  match self.curves.get(ci) {
    Some(c) => c.id
    None => ""
  }
}

///|
/// The segment of an arc.
fn Drawing::arc(
  self : Drawing,
  c : Int32,
  a : Int32,
  b : Int32,
) -> @values.Seg2? {
  if (self.point(c), self.point(a), self.point(b))
    is (Some(c), Some(a), Some(b)) {
    Some(arc_seg(c, a, b))
  } else {
    None
  }
}

///|
/// The exact boundary segments of a free-form curve; `None` for other curves and
/// for one that is only chords.
fn Drawing::exact_segs(self : Drawing, ci : Int32) -> Array[@values.Seg2]? {
  match self.curves.get(ci) {
    Some({ kind: Free(segs~, exact=true, ..), .. }) => Some(segs)
    Some({ kind: Conic(a~, b~, apex~, rho~), .. }) =>
      if (self.point(a), self.point(b), self.point(apex))
        is (Some(a), Some(b), Some(apex)) {
        Some([Conic(a~, apex~, b~, w=rho / (1.0 - rho).fmax(1.0e-9))])
      } else {
        None
      }
    _ => None
  }
}

///|
/// Boundary segments of a curve; none for a conic, which is always exact.
fn Drawing::segs(self : Drawing, ci : Int32) -> Array[@values.Seg2] {
  match self.curves.get(ci) {
    Some({ kind: Line(a~, b~), .. }) =>
      match self.two_points(a, b) {
        Some((a, b)) => [Line(a~, b~)]
        None => []
      }
    Some({ kind: Circle(c~, r~), .. }) =>
      match self.point(c) {
        Some(c) => @values.Loop2::circle(c, r).segs
        None => []
      }
    Some({ kind: Arc(c~, a~, b~), .. }) =>
      match self.arc(c, a, b) {
        Some(s) => [s]
        None => []
      }
    Some({ kind: Free(segs~, ..), .. }) => segs
    Some({ kind: Conic(..), .. }) | None => []
  }
}

///|
/// A conic whose apex is within `tol` of the chord through its ends. A positive
/// weight keeps the curve inside the triangle of those three points, so the whole
/// curve is within `tol` of the chord: it is that line, not a bow. A bow of a few
/// millionths (the flat cubic beside its chord) stays a region of its own.
fn Drawing::conic_lies_on_its_chord(
  self : Drawing,
  ci : Int32,
  tol : Double,
) -> Bool {
  guard self.curves.get(ci) is Some({ kind: Conic(a~, b~, apex~, rho~), .. }) else {
    return false
  }
  if !(rho > 0.0 && rho < 1.0) {
    return false
  }
  guard (self.point(a), self.point(apex), self.point(b))
    is (Some(a), Some(apex), Some(b)) else {
    return false
  }
  // The same sideways distance a line already uses. The chord is long enough to be
  // a line, and the apex sits within `tol` of it.
  a.dist(b) > MERGE_TOL && side_of(Line(a~, b~), apex).abs() <= tol
}

///|
/// Lines, arcs and circles (free-form curves take part as sampled pieces, unless
/// the curve is a straight conic).
fn Drawing::analytic(self : Drawing, ci : Int32) -> Bool {
  match self.curves.get(ci) {
    Some({ kind: Line(..) | Arc(..) | Circle(..), .. }) => true
    Some({ kind: Conic(..), .. }) => self.conic_lies_on_its_chord(ci, MERGE_TOL)
    _ => false
  }
}
