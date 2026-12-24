// Equation curves: the points of a curve worked out from its formulas over the
// design's parameters. Ported from `crates/doc/src/sketch_equation.rs`, with
// `EquationCurve`, `place_equation_points` and `place_equation_wire_points` of
// `crates/sketch/src/equation.rs`, `drawn_polyline` of `crates/sketch/src/wire.rs`,
// `bezier_distance3` of `crates/sketch/src/curves.rs` and
// `crates/geom/src/catmull_rom.rs`.
//
// Not ported: adding an equation curve to a sketch and giving one other formulas.

///|
/// The tolerance a new equation curve gets, in millimetres.
pub const DEFAULT_TOLERANCE : Double = 0.01

///|
const MIN_TOLERANCE : Double = 1.0e-4

///|
const MAX_TOLERANCE : Double = 10.0

///|
/// The fewest points a fit starts from.
const FIRST_COUNT : Int32 = 9

///|
/// The widest range of the variable.
const MAX_RANGE : Double = 1.0e6

///|
/// How many times the number of points is raised before the fit gives up.
const MAX_FIT_ROUNDS : Int32 = 12

///|
/// The longest formula or end of the range, in characters.
const MAX_EQUATION_TEXT : Int32 = 1024

///|
/// The most points a drawn 3D curve goes through.
const MAX_FIT_POINTS : Int32 = 500

///|
/// The points of a drawn 3D curve's polyline in each of its spans.
const WIRE_SPAN_SAMPLES : Int32 = 24

///|
/// The formulas of an equation curve: x(t) and y(t) over t from `start` to `end`, or,
/// without `x`, y = f(x) over x. They are in the design's language of expressions. A
/// result without a unit is in the design's unit of length.
#derive(Eq, Debug)
pub(all) struct Formulas {
  x : String?
  y : String
  /// z(t): the height of a 3D curve.
  z : String?
  start : String
  end : String
  /// How far the spline may stray from the formulas, in millimetres.
  tolerance : Double
  /// The variable is a length, as its range is, and not a plain number.
  range_unit : Bool
  /// Plain numbers in the formulas' angles are radians, as they were in older designs,
  /// and not degrees.
  radians_trig : Bool
}

///|
/// The points of an equation curve, and how well the spline through them follows it.
#derive(Eq, Debug)
pub(all) struct EquationFit {
  /// In order; the last one of a closed curve is its first one again.
  points : Array[@values.Vec2]
  /// The curve ends where it starts, and the spline closes smoothly there.
  closed : Bool
  /// The largest distance found between the spline and the formulas, in millimetres.
  deviation : Double
}

///|
/// The points of a 3D equation curve, and how well the spline through them follows it.
#derive(Eq, Debug)
pub(all) struct EquationFit3 {
  /// In order; the last one of a closed curve is its first one again.
  points : Array[@values.Vec3]
  /// The curve ends where it starts, and the spline closes smoothly there.
  closed : Bool
  /// The largest distance found between the spline and the formulas, in millimetres.
  deviation : Double
}

///|
/// Why a curve can't be worked out: the whole text the original shows for it.
priv suberror Refused {
  Refused(String)
}

///|
/// `f`, with what went wrong in it said to be in `what`.
fn[T] said_in(what : String, f : () -> T raise Refused) -> T raise Refused {
  f() catch {
    Refused(why) => raise Refused("expression: \{what}: \{why}")
  }
}

///|
/// The parameters a curve's formulas read, and how they read bare numbers: lengths in
/// the design's unit, areas and volumes in its square and cube, angles in degrees or in
/// radians.
priv struct FormulaInputs {
  values : Map[String, @expr.Value]
  defaults : @expr.Defaults
}

///|
fn Formulas::reading(
  self : Formulas,
  values : Map[String, @expr.Value],
) -> FormulaInputs {
  let len = match values.get(DESIGN_LEN) {
    Some(value) if @values.is_finite(value.v) && value.v > 0.0 => value.v
    _ => 1.0
  }
  let defaults = @expr.Defaults::for_unit("", len)
  {
    values,
    defaults: if self.radians_trig {
      { ..defaults, ang: 1.0, }
    } else {
      defaults
    },
  }
}

///|
/// What an expression comes to. The variable, where there is one, hides a parameter of
/// its name.
fn FormulaInputs::value(
  self : FormulaInputs,
  e : String,
  variable? : (String, @expr.Value),
) -> @expr.Value raise @expr.ExprError {
  let lookup = (name : String) => {
    if variable is Some((variable, at)) && name == variable {
      return at
    }
    guard self.values.get(name) is Some(value) else {
      raise @expr.ExprError("unknown parameter `\{name}`")
    }
    value
  }
  @expr.eval_with(e, lookup, defaults=self.defaults)
}

///|
/// What a formula comes to in millimetres where the variable is `at`.
fn FormulaInputs::formula(
  self : FormulaInputs,
  e : String,
  variable : String,
  at : @expr.Value,
) -> Double raise Refused {
  let v = self
    .value(e, variable=(variable, at))
    .to_kind(Length, defaults=self.defaults) catch {
      why => raise Refused(why.to_string())
    }
  if @values.is_finite(v) && v.abs() < MAX_COORD {
    v
  } else {
    raise Refused("expression: the curve goes out of range")
  }
}

///|
/// An end of the range as a plain number, with what it was: a length is in the design's
/// unit, an angle in radians.
fn FormulaInputs::range_end(
  self : FormulaInputs,
  e : String,
) -> (Double, @expr.Kind) raise Refused {
  let v = self.value(e) catch { why => raise Refused(why.to_string()) }
  let (out, kind) : (Double, @expr.Kind) = match v.kind() {
    Some(Unitless) => (v.v, Unitless)
    Some(Angle) => (v.v, Angle)
    Some(Length) => (v.v / self.defaults.len, Length)
    Some(Mass | Volume | Area) | None =>
      raise Refused(
        "expression: expected a number, an angle or a length, got \{v.describe()}",
      )
  }
  if @values.is_finite(out) {
    (out, kind)
  } else {
    raise Refused("expression: not a finite number")
  }
}

///|
/// The text without the blanks around it. Refuses none, and one that is too long.
fn checked_text(what : String, e : String) -> String raise Refused {
  let e = e.trim_by(c => c.is_whitespace()).to_owned()
  if e.is_empty() {
    raise Refused("\{what} is empty")
  }
  if e.iter().count() > MAX_EQUATION_TEXT {
    raise Refused("\{what} is longer than \{MAX_EQUATION_TEXT} characters")
  }
  e
}

///|
/// What the formulas call the variable.
fn Formulas::variable(self : Formulas) -> String {
  if self.x is Some(_) {
    "t"
  } else {
    "x"
  }
}

///|
/// Check the texts and the tolerance before anything is worked out.
fn Formulas::checked(self : Formulas) -> Unit raise Refused {
  if self.x is Some(x) {
    checked_text("x(t)", x) |> ignore
  }
  checked_text(if self.x is Some(_) { "y(t)" } else { "y(x)" }, self.y)
  |> ignore
  if self.z is Some(z) {
    if self.x is None {
      raise Refused(
        "an explicit curve y = f(x) is a plane curve: leave out `z`",
      )
    }
    checked_text("z(t)", z) |> ignore
  }
  checked_text("the start", self.start) |> ignore
  checked_text("the end", self.end) |> ignore
  if !(self.tolerance >= MIN_TOLERANCE && self.tolerance <= MAX_TOLERANCE) {
    raise Refused("the tolerance must be from 0.0001 mm to 10 mm")
  }
}

///|
/// The checked range of the variable.
fn Formulas::range(
  self : Formulas,
  reading : FormulaInputs,
) -> (Double, Double) raise Refused {
  let start = checked_text("the start", self.start)
  let (a, from) = said_in("start", () => reading.range_end(start))
  let end = checked_text("the end", self.end)
  let (b, to) = said_in("end", () => reading.range_end(end))
  // A plain number beside a length is in the design's unit.
  if self.range_unit &&
    !((from, to) is ((Length, Length | Unitless) | (Unitless, Length))) {
    raise Refused(
      "with the variable in its range's unit, start and end must both be lengths, or one a length and the other a plain number",
    )
  }
  if (b - a).abs() <= 1.0e-12 * fmax(fmax(a.abs(), b.abs()), 1.0) {
    raise Refused("the start and the end of the range must differ")
  }
  if (b - a).abs() > MAX_RANGE {
    raise Refused("the range is wider than 1000000")
  }
  (a, b)
}

///|
/// The variable as the formulas see it.
fn Formulas::variable_value(
  self : Formulas,
  reading : FormulaInputs,
  at : Double,
) -> @expr.Value {
  if self.range_unit {
    @expr.Value::length(at * reading.defaults.len)
  } else {
    @expr.Value::num(at)
  }
}

///|
/// The point of the curve where the variable is `at`.
fn Formulas::point_at(
  self : Formulas,
  reading : FormulaInputs,
  at : Double,
) -> @values.Vec2 raise Refused {
  let variable = self.variable()
  let value = self.variable_value(reading, at)
  let x = match self.x {
    Some(e) => said_in("x", () => reading.formula(e, variable, value))
    // x is the variable, in the design's unit.
    None => {
      let x = at * reading.defaults.len
      if !(@values.is_finite(x) && x.abs() < MAX_COORD) {
        raise Refused("expression: the curve goes out of range")
      }
      x
    }
  }
  let y = said_in("y", () => reading.formula(self.y, variable, value))
  @values.vec2(x, y)
}

///|
/// The point of the 3D curve where the variable is `at`.
fn Formulas::point_at3(
  self : Formulas,
  reading : FormulaInputs,
  at : Double,
) -> @values.Vec3 raise Refused {
  guard (self.x, self.z) is (Some(x), Some(z)) else {
    raise Refused("a 3D curve takes x(t), y(t) and z(t)")
  }
  let variable = self.variable()
  let value = self.variable_value(reading, at)
  let x = said_in("x", () => reading.formula(x, variable, value))
  let y = said_in("y", () => reading.formula(self.y, variable, value))
  let z = said_in("z", () => reading.formula(z, variable, value))
  { x, y, z, }
}

///|
/// The points at `count` evenly spaced values of the variable, from start to end.
fn[P] Formulas::samples(
  self : Formulas,
  range : (Double, Double),
  count : Int32,
  point_at : (Double) -> P raise Refused,
) -> Array[P] raise Refused {
  let (a, b) = range
  let last = (count - 1).to_double()
  let points = []
  for i in 0..<count {
    let at = a + (b - a) * (i.to_double() / last)
    points.push(
      said_in("at \{self.variable()} = \{short(at)}", () => point_at(at)),
    )
  }
  points
}

///|
/// A number short enough for a message.
fn short(v : Double) -> String {
  let s = decimals(v, 6)
  if s.contains(".") {
    s.trim_end(chars="0").trim_end(chars=".").to_owned()
  } else {
    s
  }
}

///|
/// The larger side of the box around the points.
fn extent(points : Array[@values.Vec2]) -> Double {
  let mut lo = @values.vec2(@double.infinity, @double.infinity)
  let mut hi = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  for p in points {
    lo = @values.vec2(fmin(lo.x, p.x), fmin(lo.y, p.y))
    hi = @values.vec2(fmax(hi.x, p.x), fmax(hi.y, p.y))
  }
  fmax(fmax(hi.x - lo.x, hi.y - lo.y), 0.0)
}

///|
/// The larger side of the box around the points in space.
fn extent3(points : Array[@values.Vec3]) -> Double {
  let depth = extent(points.map(p => @values.vec2(p.z, p.z)))
  fmax(extent(points.map(p => @values.vec2(p.x, p.y))), depth)
}

///|
/// Does a curve of this size through these points end where it starts.
fn[P] closes(points : Array[P], size : Double, dist : (P, P) -> Double) -> Bool {
  points.length() >= 4 &&
  dist(points[0], points[points.length() - 1]) <= 1.0e-7 * fmax(size, 1.0)
}

///|
/// Refuse points a spline can't go through: two in a row on one spot, or all of them.
fn[P] check_samples(
  points : Array[P],
  closed : Bool,
  size : Double,
  dist : (P, P) -> Double,
) -> Unit raise Refused {
  if size <= 1.0e-9 {
    raise Refused("the formulas give the same point all along the range")
  }
  let spans = if closed { points.length() - 1 } else { points.length() }
  for i in 0..<(points.length() - 1) {
    if i < spans && dist(points[i], points[i + 1]) <= 1.0e-9 * fmax(size, 1.0) {
      raise Refused(
        "the curve stands still between two of its points: narrow the range or use fewer points",
      )
    }
  }
}

///|
/// How far the spline through the points strays from the formulas: the largest distance
/// from the formulas' points to the piece between two samples, a quarter, a half and three
/// quarters along, and at a place that moves by the golden ratio from span to span, since
/// a wave in step with the samples is zero at the other three (#10404).
fn Formulas::deviation(
  self : Formulas,
  reading : FormulaInputs,
  range : (Double, Double),
  points : Array[@values.Vec2],
  closed : Bool,
) -> Double raise Refused {
  let pieces = fit_beziers_mode(points, closed) catch {
    Invalid(why) => raise Refused("invalid value: \{why}")
    _ => raise Refused("the spline through the points can't be made")
  }
  let (a, b) = range
  let step = (b - a) / (points.length() - 1).to_double()
  let mut worst = 0.0
  for i, piece in pieces {
    let turns = (i + 1).to_double() * 0.618033988749895
    for k in [0.25, 0.5, 0.75, turns - turns.floor()] {
      let q = self.point_at(reading, a + step * (i.to_double() + k))
      worst = fmax(worst, bezier_distance(piece, q))
    }
  }
  worst
}

///|
/// How far the 3D spline through the points strays from the formulas, measured at places
/// that neither the samples nor the quarters between them land on (#12662).
fn Formulas::deviation3(
  self : Formulas,
  reading : FormulaInputs,
  range : (Double, Double),
  points : Array[@values.Vec3],
) -> Double raise Refused {
  let pieces = match points {
    [] | [_] => return 0.0
    // A straight curve.
    [p, q] => [(p, p, q, q)]
    _ =>
      match catmull_rom_beziers(points) {
        Some(pieces) => pieces
        None => raise Refused("the 3D curve's spline is not finite")
      }
  }
  let (a, b) = range
  let step = (b - a) / (points.length() - 1).to_double()
  let mut worst = 0.0
  for i, piece in pieces {
    for k in [0.25, 0.382, 0.5, 0.618, 0.75] {
      let q = self.point_at3(reading, a + step * (i.to_double() + k))
      worst = fmax(worst, bezier_distance3(piece, q))
    }
  }
  worst
}

///|
fn check_count(count : Int32) -> Unit raise Refused {
  if count < 2 || count > MAX_SPLINE_POINTS {
    raise Refused("an equation curve takes 2 to \{MAX_SPLINE_POINTS} points")
  }
}

///|
/// Check the texts and the tolerance of the formulas, before any is worked out.
pub fn Formulas::check(self : Formulas) -> Unit raise SketchError {
  self.checked() catch {
    Refused(why) => raise Invalid(why)
  }
}

///|
fn Formulas::sampled(
  self : Formulas,
  values : Map[String, @expr.Value],
  count : Int32,
  closed : Bool?,
) -> EquationFit raise Refused {
  self.checked()
  check_count(count)
  let reading = self.reading(values)
  let range = self.range(reading)
  let points = self.samples(range, count, at => self.point_at(reading, at))
  let dist = (p : @values.Vec2, q : @values.Vec2) => p.dist(q)
  let closed = (match closed {
      Some(closed) => closed
      None => closes(points, extent(points), dist)
    }) &&
    count >= 4
  if closed {
    points[count - 1] = points[0]
  }
  check_samples(points, closed, extent(points), dist)
  let deviation = self.deviation(reading, range, points, closed)
  { points, closed, deviation, }
}

///|
fn Formulas::sampled3(
  self : Formulas,
  values : Map[String, @expr.Value],
  count : Int32,
  closed : Bool?,
) -> EquationFit3 raise Refused {
  self.checked()
  if self.z is None {
    raise Refused("a 3D equation curve takes a z(t) formula")
  }
  check_count(count)
  let reading = self.reading(values)
  let range = self.range(reading)
  let points = self.samples(range, count, at => self.point_at3(reading, at))
  let dist = (p : @values.Vec3, q : @values.Vec3) => @geom.Vec3Geom::dist(p, q)
  let closed = (match closed {
      Some(closed) => closed
      None => closes(points, extent3(points), dist)
    }) &&
    count >= 4
  if closed {
    points[count - 1] = points[0]
  }
  check_samples(points, closed, extent3(points), dist)
  let deviation = self.deviation3(reading, range, points)
  { points, closed, deviation, }
}

///|
/// The curve through `count` points at evenly spaced values of the variable. `closed` says
/// whether it closes; without it, it does when it ends where it starts. `values` has the
/// parameters, and may have `DESIGN_LEN`.
pub fn Formulas::sample(
  self : Formulas,
  values : Map[String, @expr.Value],
  count : Int32,
  closed? : Bool,
) -> EquationFit raise SketchError {
  self.sampled(values, count, closed) catch {
    Refused(why) => raise Invalid(why)
  }
}

///|
/// The 3D curve through `count` points at evenly spaced values of the variable.
pub fn Formulas::sample3(
  self : Formulas,
  values : Map[String, @expr.Value],
  count : Int32,
  closed? : Bool,
) -> EquationFit3 raise SketchError {
  self.sampled3(values, count, closed) catch {
    Refused(why) => raise Invalid(why)
  }
}

///|
/// The curve `sample` gives through as few points as keep the spline within the tolerance.
fn[F] Formulas::fitted(
  self : Formulas,
  sample : (Int32) -> F raise Refused,
  deviation : (F) -> Double,
) -> F raise SketchError {
  let mut count = FIRST_COUNT
  for _ in 0..<MAX_FIT_ROUNDS {
    let fit = sample(count) catch { Refused(why) => raise Invalid(why) }
    let strays = deviation(fit)
    if strays <= self.tolerance {
      return fit
    }
    if count >= MAX_SPLINE_POINTS {
      raise Invalid(
        "even \{MAX_SPLINE_POINTS} points stray \{short(strays)} mm from the formulas, more than the tolerance of \{short(self.tolerance)} mm: raise the tolerance or narrow the range",
      )
    }
    // The error of a cubic falls with the fourth power of the spacing. A little more than
    // that asks for, and at least half as many points again.
    let ratio = @det.powf(strays / self.tolerance, 0.25) * 1.2
    let next = (count.to_double() * fmax(ratio, 1.5)).ceil()
    count = if next < MAX_SPLINE_POINTS.to_double() {
      next.to_int()
    } else {
      MAX_SPLINE_POINTS
    }
  }
  raise Invalid("the equation curve's points could not be fitted")
}

///|
/// The curve through as few points as keep the spline within the tolerance of the
/// formulas. Refused when the most points a spline takes do not.
pub fn Formulas::fit(
  self : Formulas,
  values : Map[String, @expr.Value],
) -> EquationFit raise SketchError {
  self.fitted(count => self.sampled(values, count, None), f => f.deviation)
}

///|
/// The 3D curve through as few points as keep the spline within the tolerance.
pub fn Formulas::fit3(
  self : Formulas,
  values : Map[String, @expr.Value],
) -> EquationFit3 raise SketchError {
  self.fitted(count => self.sampled3(values, count, None), f => f.deviation)
}

///|
/// The formulas of the curve as the design has them. The original refuses a design in
/// which they can't be read; here only what works them out does.
pub fn EquationCurve::formulas(
  self : EquationCurve,
) -> Formulas raise SketchError {
  let place : Place = {
    path: "equation curve \{self.curve}",
    unknown: [],
    strict: false,
  }
  let (value, radians_trig) = match self.saved {
    { "degrees": inner, .. } => (inner, false)
    flat => (flat, true)
  }
  let o = place.object(value)
  {
    x: o.some_text("x"),
    y: o.text("y"),
    z: o.some_text("z"),
    start: o.text("start"),
    end: o.text("end"),
    tolerance: o.real("tolerance"),
    range_unit: o.word("variable_unit", false, word => {
      match word {
        "number" => Some(false)
        "range" => Some(true)
        _ => None
      }
    }),
    radians_trig,
  }
}

///|
/// Place the points of the equation curves where their formulas put them now, as many as
/// each has. They are fixed, so a solve keeps them there. A curve that is gone or is no
/// longer of the kind it was made as is left as it is.
fn Sketch::apply_equation_values(
  self : Sketch,
  values : Map[String, @expr.Value],
) -> Unit raise SketchError {
  for equation in self.equations {
    let formulas = equation.formulas()
    if formulas.z is Some(_) {
      guard self.wires.search_by(w => w.id == equation.curve) is Some(w) &&
        self.wires[w].link is None else {
        continue
      }
      // Whether the curve closes comes from the points it has now (#12662).
      let count = self.wires[w].fit_count()
      let fit = formulas.sampled3(values, count, None) catch {
        Refused(why) =>
          raise Invalid("expression: equation curve \{equation.curve}: \{why}")
      }
      self.wires[w] = self.wires[w].drawn_through(fit.points)
      continue
    }
    guard self.curve_index(equation.curve) is Some(c) &&
      self.curves[c].kind is Spline(pts~, control=false, periodic~, ..) else {
      continue
    }
    let fit = formulas.sampled(values, pts.length(), Some(periodic)) catch {
      Refused(why) =>
        raise Invalid("expression: equation curve \{equation.curve}: \{why}")
    }
    for i, p in pts {
      check_pos(fit.points[i])
      guard self.points.get(p) is Some(point) else {
        raise Invalid("missing equation curve point")
      }
      point.pos = fit.points[i]
      point.fixed = true
    }
  }
}

///|
/// How many points the 3D curve was drawn through.
fn WireRecord::fit_count(self : WireRecord) -> Int32 {
  if self.saved is { "fit": Array(fit), .. } {
    fit.length()
  } else {
    0
  }
}

///|
/// The 3D curve drawn through other points.
fn WireRecord::drawn_through(
  self : WireRecord,
  fit : Array[@values.Vec3],
) -> WireRecord raise SketchError {
  let pts = drawn_polyline(fit)
  guard self.saved is Object(fields) else { return self }
  let fields = fields.copy()
  fields["fit"] = Json::array(fit.map(p => p.to_json()))
  fields["pts"] = Json::array(pts.map(p => p.to_json()))
  fields.remove("arc")
  { ..self, saved: Json::object(fields), }
}

///|
fn in_range3(p : @values.Vec3) -> Bool {
  p.is_finite() &&
  p.x.abs() < MAX_COORD &&
  p.y.abs() < MAX_COORD &&
  p.z.abs() < MAX_COORD
}

///|
/// The polyline of a drawn 3D curve through the points.
fn drawn_polyline(
  fit : Array[@values.Vec3],
) -> Array[@values.Vec3] raise SketchError {
  if fit.is_empty() || fit.length() > MAX_FIT_POINTS {
    raise Invalid("a 3D curve needs 1 to \{MAX_FIT_POINTS} points")
  }
  if !fit.all(in_range3) {
    raise Invalid("3D point out of range")
  }
  for i in 1..<fit.length() {
    if @geom.Vec3Geom::dist(fit[i - 1], fit[i]) < 1.0e-9 {
      raise Invalid("the points of a 3D curve must differ")
    }
  }
  let pts = catmull_rom_samples(fit)
  if !pts.all(in_range3) {
    raise Invalid("3D spline samples out of range")
  }
  pts
}

///|
/// The distance from `q` to a cubic in space, sampled finely.
fn bezier_distance3(
  piece : (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3),
  q : @values.Vec3,
) -> Double {
  let steps = 32
  let at = (t : Double) => {
    let s = 1.0 - t
    piece.0.scale(s * s * s) +
    piece.1.scale(3.0 * t * s * s) +
    piece.2.scale(3.0 * t * t * s) +
    piece.3.scale(t * t * t)
  }
  let mut best = @double.infinity
  let mut prev = at(0.0)
  for i in 1..<=steps {
    let next = at(i.to_double() / steps.to_double())
    let d = next - prev
    let l2 = @geom.Vec3Geom::len2(d)
    let t = if l2 > 0.0 {
      clamp(@geom.Vec3Geom::dot(q - prev, d) / l2, 0.0, 1.0)
    } else {
      0.0
    }
    best = fmin(best, @geom.Vec3Geom::dist(q, prev + d.scale(t)))
    prev = next
  }
  best
}

///|
/// A span of a centripetal Catmull–Rom spline, from `p1` to `p2`: the four points around
/// it with their knots, of which the first is at 0.
priv struct SplineSpan {
  p0 : @values.Vec3
  p1 : @values.Vec3
  p2 : @values.Vec3
  p3 : @values.Vec3
  t1 : Double
  t2 : Double
  t3 : Double
}

///|
/// The spans of the spline through three or more points. One of more than three that ends
/// where it starts is closed, and its neighbours wrap round; an open one mirrors its ends.
fn catmull_rom_spans(fit : Array[@values.Vec3]) -> Array[SplineSpan] {
  let n = fit.length()
  if n < 2 {
    return []
  }
  let closed = n > 3 && @geom.Vec3Geom::dist(fit[0], fit[n - 1]) < 1.0e-9
  let at = (i : Int32) => {
    if i < 0 {
      if closed {
        fit[n - 2]
      } else {
        fit[0].scale(2.0) - fit[1]
      }
    } else if i < n {
      fit[i]
    } else if closed {
      fit[1]
    } else {
      fit[n - 1].scale(2.0) - fit[n - 2]
    }
  }
  let knot = (a, b) => fmax(@geom.Vec3Geom::dist(a, b).sqrt(), 1.0e-9)
  Array::makei(n - 1, k => {
    let p0 = at(k - 1)
    let p1 = at(k)
    let p2 = at(k + 1)
    let p3 = at(k + 2)
    let t1 = knot(p0, p1)
    let t2 = t1 + knot(p1, p2)
    let t3 = t2 + knot(p2, p3)
    { p0, p1, p2, p3, t1, t2, t3, }
  })
}

///|
/// The polyline of the spline: the point, the line, or so many points in each span.
fn catmull_rom_samples(fit : Array[@values.Vec3]) -> Array[@values.Vec3] {
  if fit.length() <= 2 {
    return fit.copy()
  }
  let out = [fit[0]]
  for span in catmull_rom_spans(fit) {
    let { p0, p1, p2, p3, t1, t2, t3, } = span
    let t0 = 0.0
    for s in 1..<=WIRE_SPAN_SAMPLES {
      let t = t1 + (t2 - t1) * s.to_double() / WIRE_SPAN_SAMPLES.to_double()
      let a1 = p0.scale((t1 - t) / (t1 - t0)) + p1.scale((t - t0) / (t1 - t0))
      let a2 = p1.scale((t2 - t) / (t2 - t1)) + p2.scale((t - t1) / (t2 - t1))
      let a3 = p2.scale((t3 - t) / (t3 - t2)) + p3.scale((t - t2) / (t3 - t2))
      let b1 = a1.scale((t2 - t) / (t2 - t0)) + a2.scale((t - t0) / (t2 - t0))
      let b2 = a2.scale((t3 - t) / (t3 - t1)) + a3.scale((t - t1) / (t3 - t1))
      out.push(b1.scale((t2 - t) / (t2 - t1)) + b2.scale((t - t1) / (t2 - t1)))
    }
  }
  out
}

///|
/// The spline through three or more points exactly, a cubic for each span. `None` when it
/// does not come out finite.
fn catmull_rom_beziers(
  fit : Array[@values.Vec3],
) -> Array[(@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3)]? {
  let t0 = 0.0
  let out = catmull_rom_spans(fit).map(span => {
    let { p0, p1, p2, p3, t1, t2, t3, } = span
    let h = t2 - t1
    let m1 = (p1 - p0).scale(1.0 / (t1 - t0)) -
      (p2 - p0).scale(1.0 / (t2 - t0)) +
      (p2 - p1).scale(1.0 / h)
    let m2 = (p2 - p1).scale(1.0 / h) -
      (p3 - p1).scale(1.0 / (t3 - t1)) +
      (p3 - p2).scale(1.0 / (t3 - t2))
    (p1, p1 + m1.scale(h / 3.0), p2 - m2.scale(h / 3.0), p2)
  })
  if out.all(b => {
      b.0.is_finite() && b.1.is_finite() && b.2.is_finite() && b.3.is_finite()
    }) {
    Some(out)
  } else {
    None
  }
}
