// Curves drawn from formulas: placing the points, and drawing them again after the formulas
// changed. Ported from `add_equation_curve`, `replace_equation_curve` and `equation_points` of
// `crates/sketch/src/equation.rs`. 3D curves are not here: they are 3D wires.

///|
/// The formulas of the curve `curve`, when it has some.
pub fn Sketch::equation_of(self : Sketch, curve : String) -> EquationCurve? {
  self.equations.iter().find_first(e => e.curve == curve)
}

///|
/// The formulas as a design keeps them, for the curve `curve`.
fn Formulas::kept(self : Formulas, curve : String) -> EquationCurve {
  let fields : Map[String, Json] = { "curve": Json::string(curve) }
  if self.x is Some(x) {
    fields["x"] = Json::string(x)
  }
  fields["y"] = Json::string(self.y)
  if self.z is Some(z) {
    fields["z"] = Json::string(z)
  }
  fields["start"] = Json::string(self.start)
  fields["end"] = Json::string(self.end)
  fields["tolerance"] = Json::number(self.tolerance)
  if self.range_unit {
    fields["variable_unit"] = Json::string("range")
  }
  if self.radians_trig {
    fields["radians_trig"] = Json::boolean(true)
    return { curve, saved: Json::object(fields), }
  }
  { curve, saved: Json::object({ "degrees": Json::object(fields) }), }
}

///|
/// The fixed points of an equation curve, in its order. A closed curve ends on its first point.
/// `reuse` are the ends of the curve there was, which keep their ids.
fn Sketch::equation_points(
  self : Sketch,
  fit : EquationFit,
  reuse : (Int32, Int32?)?,
) -> Array[Int32] raise SketchError {
  let at = fit.points
  let wanted = if fit.closed { 3 } else { 2 }
  if at.length() < wanted || at.length() > MAX_SPLINE_POINTS {
    raise Invalid(
      "an equation curve needs \{wanted} to \{MAX_SPLINE_POINTS} points",
    )
  }
  if self.points.length() + at.length() > max_points() {
    raise TooLarge
  }
  let place = (there : Int32?, p : @values.Vec2) => {
    let i = match there {
      Some(i) => {
        check_pos(p)
        self.points[i].pos = p
        i
      }
      None => self.add_point(p)
    }
    self.points[i].fixed = true
    i
  }
  let pts = [place(reuse.map(r => r.0), at[0])]
  let last = at.length() - 1
  for i in 1..<last {
    pts.push(place(None, at[i]))
  }
  if fit.closed {
    pts.push(pts[0])
  } else {
    pts.push(place(reuse.bind(r => r.1), at[last]))
  }
  pts
}

///|
/// Draw the curve of `formulas` through the points `fit` worked out, and keep the formulas with
/// it. Gives its index.
pub fn Sketch::add_equation_curve(
  self : Sketch,
  fit : EquationFit,
  formulas : Formulas,
) -> Int32 raise SketchError {
  let pts = self.equation_points(fit, None)
  let c = self.add_curve(CurveKind::spline(pts, periodic=fit.closed))
  self.equations.push(formulas.kept(self.curves[c].id))
  c
}

///|
/// Draw the equation curve `c` again from other formulas. The curve, its first point and the
/// last one of an open curve keep their ids, so what is joined there stays joined.
pub fn Sketch::replace_equation_curve(
  self : Sketch,
  c : Int32,
  fit : EquationFit,
  formulas : Formulas,
) -> Unit raise SketchError {
  guard self.curves.get(c) is Some(curve) &&
    curve.kind is Spline(pts=old, control=false, ..) &&
    old is [first, ..] else {
    raise Invalid("an equation curve must be a fit point spline")
  }
  let last = old[old.length() - 1]
  let pts = self.equation_points(
    fit,
    Some((first, if last != first { Some(last) } else { None })),
  )
  curve.kind = CurveKind::spline(pts, periodic=fit.closed)
  let gone = []
  for p in old {
    if p != 0 &&
      !pts.contains(p) &&
      !gone.contains(p) &&
      !self.curves.any(k => k.kind.uses(p)) {
      gone.push(p)
    }
  }
  gone.sort()
  self.remove_points(gone)
  let kept = formulas.kept(curve.id)
  match self.equations.search_by(e => e.curve == curve.id) {
    Some(i) => self.equations[i] = kept
    None => self.equations.push(kept)
  }
}
