// How a sketch takes its values from the design's parameters. Ported from
// `apply_dimension_values`, `apply_pattern_quantities`, `apply_pattern_values` and
// `apply_point_values` in `crates/doc/src/document.rs`, `crates/doc/src/point_expr.rs`,
// `val_with`, `pattern_row` and `resolve_sketch_pattern_rows` in
// `crates/doc/src/eval.rs`, `rename_param_in_sketch_with` in
// `crates/doc/src/params.rs`, and `crates/doc/src/driven_own.rs`.
//
// `apply_equation_values` is in `equation.mbt`.
//
// `apply_wire_values` and the solve of the 3D constraints are in `wire_solve.mbt`, and
// `apply_text_values` is in `text_values.mbt`. Not ported: making the curves of a text
// again, which needs fonts, and so `stored_with_rebuilt_texts`. `unfollowed` names what is
// left out of date.
//
// An error of the document is `Invalid` with the whole text the original shows for it.

///|
/// The key under which the values of a design may hold the millimetres in its unit of
/// length, as the original's `evaluation_values` does. No expression can name it.
pub const DESIGN_LEN : String = "\u{01}design_len"

///|
/// The most copies in a row of a pattern, before the lower limit of a sketch's own.
const MAX_ROW : Double = 10000.0

///|
/// The longest expression a rename may leave, in bytes.
const MAX_EXPRESSION : Int32 = 4096

///|
/// What an expression comes to as a `kind`. Bare numbers beside lengths, and a length
/// that comes out without a unit, are in units of `scale` millimetres, unless the
/// expression is just a number.
fn worked_out(
  values : Map[String, @expr.Value],
  e : String,
  kind : @expr.Kind,
  scale : Double,
  members? : (String, String) -> @expr.Value raise @expr.ExprError,
) -> Double raise @expr.ExprError {
  let lookup = (name : String) => {
    guard values.get(name) is Some(value) else {
      raise @expr.ExprError("unknown parameter `\{name}`")
    }
    value
  }
  let defaults = if kind is Length && scale != 1.0 && !@expr.is_literal(e) {
    { ..@expr.Defaults::default(), len: scale, }
  } else {
    @expr.Defaults::default()
  }
  @expr.eval_with(e, lookup, members?, defaults~).to_kind(kind, defaults~)
}

///|
fn design_scale(values : Map[String, @expr.Value]) -> Double {
  match values.get(DESIGN_LEN) {
    Some(value) => value.v
    None => 1.0
  }
}

///|
/// Give the sketch the values its expressions and dimensions have from the design's
/// parameters: the points placed by expressions, those of the equation curves, the
/// patterns, then the dimensions that drive. `values` has every parameter by name, as
/// `@expr.eval_params` gives them, and may have `DESIGN_LEN`.
///
/// The sketch is not solved: call `solve_after_value_edit` with the `driving_values` from
/// before. When it raises, the sketch is as it was. When it does not, the points, curves
/// and constraints are new objects: one taken from the sketch before is no longer in it.
///
/// The original gives the 3D dimensions and points their values here too. Here that is
/// `Sketch::follow_wires`, which also solves them: a value without its solve would leave
/// the 3D curves out of step.
///
/// What it can't work out keeps its old values: see `unfollowed`.
pub fn Sketch::apply_values(
  self : Sketch,
  values : Map[String, @expr.Value],
) -> Unit raise SketchError {
  let next = self.copy()
  next.apply_point_values(values)
  next.apply_equation_values(values)
  next.apply_pattern_values(values)
  for c in next.constraints {
    guard c.param is Some(name) && !c.driven else { continue }
    guard values.get(name) is Some(value) else {
      raise Invalid("unknown parameter `\{name}`")
    }
    let kind : @expr.Kind = if c.kind.is_angle() { Angle } else { Length }
    c.set_value(value.to_kind(kind)) catch {
      e => raise Invalid(e.to_string())
    }
  }
  for c in next.constraints {
    next.validate(c.kind)
  }
  next.refresh_pattern_spacings()
  self.become(next)
}

///|
/// The points and curves of a sketch by id, to look many names up.
priv struct Names {
  sketch : Sketch
  points : Map[String, Int32]
  curves : Map[String, Int32]
}

///|
fn Names::of(sketch : Sketch) -> Names {
  {
    sketch,
    points: first_index(sketch.points.iter().map(p => p.id)),
    curves: first_index(sketch.curves.iter().map(c => c.id)),
  }
}

///|
/// The point a name is, as `Sketch::resolve_point` finds it.
fn Names::point(self : Names, name : String) -> Int32? {
  if self.points.get(name) is Some(i) {
    return Some(i)
  }
  guard curve_and_role(name) is Some((id, role)) &&
    self.curves.get(id) is Some(c) else {
    return None
  }
  self.sketch.curves[c].point_at(role)
}

///|
/// The coordinate `axis` of a point: where it is now. One that no expression places
/// is where it was, and a later solve that moves it does not move the points that
/// read it.
fn Names::coordinate(
  self : Names,
  point : String,
  axis : String,
) -> @expr.Value raise @expr.ExprError {
  guard self.point(point) is Some(i) && self.sketch.point(i) is Some(pos) else {
    raise @expr.ExprError("unknown sketch point `\{point}`")
  }
  match axis {
    "x" => @expr.Value::length(pos.x)
    "y" => @expr.Value::length(pos.y)
    other =>
      raise @expr.ExprError(
        "a point's coordinate is `x` or `y`, not `\{other}`",
      )
  }
}

///|
/// Move the points placed by expressions to where those come to, and fix them there. An
/// expression may read another point's coordinate (`p1.x`).
fn Sketch::apply_point_values(
  self : Sketch,
  values : Map[String, @expr.Value],
) -> Unit raise SketchError {
  let placed = []
  for i, p in self.points {
    if p.exprs is Some(_) {
      placed.push(i)
    }
  }
  if placed.is_empty() {
    return
  }
  let names = Names::of(self)
  let scale = design_scale(values)
  let members = (point, axis) => names.coordinate(point, axis)
  for i in names.order(placed) {
    let p = self.points[i]
    guard p.exprs is Some(exprs) else { continue }
    let coordinate = (e : String?, axis : String, kept : Double) => {
      guard e is Some(e) else { return kept }
      worked_out(values, e, Length, scale, members~) catch {
        why => raise Invalid("expression: point \{p.id} \{axis}: \{why}")
      }
    }
    let x = coordinate(exprs.x, "X", p.pos.x)
    let y = coordinate(exprs.y, "Y", p.pos.y)
    let pos = @values.vec2(x, y)
    if !in_range(pos) {
      raise Invalid("point \{p.id} is placed out of range")
    }
    p.pos = pos
    p.fixed = true
  }
}

///|
/// A placed point being worked out: its place among them, the points its expressions
/// read, and how many of those were taken up.
priv struct Waiting {
  place : Int32
  reads : Array[String]
  mut taken : Int32
}

///|
/// The order in which the points `placed` by expressions can be worked out: a point
/// waits for those its expressions read. Refuses a cycle, naming the points in it.
fn Names::order(
  self : Names,
  placed : Array[Int32],
) -> Array[Int32] raise SketchError {
  let places : Map[Int32, Int32] = Map([])
  for k, i in placed {
    places[i] = k
  }
  let id = (place : Int32) => self.sketch.points[placed[place]].id
  let open = (place : Int32) => {
    let reads = []
    if self.sketch.points[placed[place]].exprs is Some(exprs) {
      for e in [exprs.x, exprs.y] {
        if e is Some(e) {
          for read in @expr.point_members(e) {
            reads.push(read.0)
          }
        }
      }
    }
    { place, reads, taken: 0, }
  }
  let order = []
  // 0: not reached yet, 1: being worked out, 2: worked out.
  let state = Array::make(placed.length(), 0)
  let path : Array[Waiting] = []
  for start in 0..<placed.length() {
    if state[start] != 0 {
      continue
    }
    state[start] = 1
    path.push(open(start))
    while path.last() is Some(at) {
      guard at.reads.get(at.taken) is Some(name) else {
        state[at.place] = 2
        order.push(placed[at.place])
        path.pop() |> ignore
        continue
      }
      at.taken += 1
      // Any other point is read where it is, so nothing waits for it.
      guard self.point(name) is Some(point) && places.get(point) is Some(next) else {
        continue
      }
      if state[next] == 0 {
        state[next] = 1
        path.push(open(next))
      } else if state[next] == 1 {
        let from = path.search_by(w => w.place == next).unwrap_or(0)
        let ids = path[from:].map(w => id(w.place))
        ids.push(id(next))
        raise Invalid("expression: circular reference: \{ids.join(" → ")}")
      }
    }
  }
  order
}

///|
/// Rebuild the patterns whose expressions come to something else than they have.
fn Sketch::apply_pattern_values(
  self : Sketch,
  values : Map[String, @expr.Value],
) -> Unit raise SketchError {
  self.apply_pattern_quantities(values)
  let scale = design_scale(values)
  for index in 0..<self.patterns.length() {
    guard self.patterns.get(index) is Some(pattern) else { continue }
    let mut kind = pattern.kind
    for entry in pattern.sorted_expressions() {
      let (key, e) = entry
      let unit : @expr.Kind = match key {
        "count" | "count2" => Unitless
        "spacing" | "spacing2" => Length
        "angle" => Angle
        _ => raise Invalid("unknown sketch pattern input `\{key}`")
      }
      let value = worked_out(values, e, unit, scale) catch {
        why =>
          raise Invalid("expression: pattern \{pattern.id} `\{key}`: \{why}")
      }
      let count = () => {
        if !(value >= 1.0 && value <= 500.0) || value != value.floor() {
          raise Invalid(
            "pattern `\{key}` must be a positive integer from 1 to 500",
          )
        }
        value.to_int()
      }
      kind = match (kind, key) {
        (Circular(c), "count") => Circular({ ..c, count: count(), })
        (Circular(c), "angle") =>
          Circular({ ..c, angle: value * 57.29577951308232, })
        (Rectangular(r), "count") => Rectangular({ ..r, count: count(), })
        (Rectangular(r), "count2") => Rectangular({ ..r, count2: count(), })
        (Rectangular(r), "spacing") => Rectangular({ ..r, spacing: value, })
        (Rectangular(r), "spacing2") => Rectangular({ ..r, spacing2: value, })
        _ => raise Invalid("invalid sketch pattern input `\{key}`")
      }
    }
    kind = kind.with_rows(values, pattern.expressions) catch {
      Invalid(why) => raise Invalid("pattern \{pattern.id}: \{why}")
      e => raise e
    }
    if kind != pattern.kind {
      self.update_pattern(index, kind)
    }
  }
}

///|
/// The pattern's expressions with the inputs they are for, in the order of those names.
fn SketchPattern::sorted_expressions(
  self : SketchPattern,
) -> Array[(String, String)] {
  let out = self.expressions.to_array()
  out.sort_by((a, b) => a.0.lexical_compare(b.0))
  out
}

///|
/// Give the circular patterns the counts their expressions come to.
fn Sketch::apply_pattern_quantities(
  self : Sketch,
  values : Map[String, @expr.Value],
) -> Unit raise SketchError {
  let counts = []
  for p in self.patterns {
    guard p.count_expression is Some(e) else { continue }
    let n = worked_out(values, e, Unitless, 1.0) catch {
      why => raise Invalid(why.to_string())
    }
    counts.push((p.id, SketchPattern::circular_quantity(n)))
  }
  for entry in counts {
    self.resize_circular_pattern(entry.0, entry.1)
  }
}

///|
/// The pattern with its rows worked out: a direction set by an extent or a list of gaps
/// gets the count and spacing it comes to, and the places of its copies where the gaps
/// differ. A bare number is in millimetres, whatever the design's unit.
fn SketchPatternKind::with_rows(
  self : SketchPatternKind,
  values : Map[String, @expr.Value],
  expressions : Map[String, String],
) -> SketchPatternKind raise SketchError {
  guard self is Rectangular(r) else { return self }
  let given = (key : String, number : String) => {
    expressions.get(key).unwrap_or(number)
  }
  let mut out = r
  if r.row.distance.is_default() {
    out = { ..out, row: { ..r.row, offsets: [], }, }
  } else {
    let count = given("count", r.count.to_string())
    let spacing = given("spacing", "\{r.spacing} mm")
    let row = r.row.work_out(values, count, spacing, r.alignment)
    let offsets = row.offsets(r.alignment, r.reversed)
    out = {
      ..out,
      count: row.count,
      spacing: row.step,
      row: { ..r.row, offsets, },
    }
  }
  if r.row2.distance.is_default() {
    out = { ..out, row2: { ..r.row2, offsets: [], }, }
  } else {
    let count = given("count2", r.count2.to_string())
    let spacing = given("spacing2", "\{r.spacing2} mm")
    let row = r.row2.work_out(values, count, spacing, r.alignment2)
    let offsets = row.offsets(r.alignment2, r.reversed2)
    out = {
      ..out,
      count2: row.count,
      spacing2: row.step,
      row2: { ..r.row2, offsets, },
    }
  }
  Rectangular(out)
}

///|
/// What a direction of a rectangular pattern comes to.
priv struct WorkedRow {
  /// How many, the original included.
  count : Int32
  /// From one to the next; with a list of gaps, the first.
  step : Double
  /// The length the row spans when its last copy stands at the extent's end, nearer to
  /// the one before it than `step`; centred, one on each side does.
  end : Double?
  /// The gaps going out from the original, used in turn; empty when each is `step`.
  gaps : Array[Double]
}

///|
/// Work out a direction from its settings and the expressions of its count and spacing.
fn SketchPatternRow::work_out(
  self : SketchPatternRow,
  values : Map[String, @expr.Value],
  count : String,
  spacing : String,
  alignment : PatternAlignment,
) -> WorkedRow raise SketchError {
  let length = (e : String) => {
    worked_out(values, e, Length, 1.0) catch {
      why => raise Invalid(why.to_string())
    }
  }
  let sized = (v : Double) => @values.is_finite(v) && v > 0.0 && v < 1.0e9
  let positive = (e : String?, what : String) => {
    guard e is Some(e) else {
      raise Invalid("the pattern's \{what} is missing")
    }
    let v = length(e)
    if !sized(v) {
      raise Invalid("the pattern's \{what} must be greater than zero")
    }
    v
  }
  let counted = () => {
    let n = @expr.eval_count(count, values) catch {
      why => raise Invalid(why.to_string())
    }
    if !(n >= 1.0 && n <= MAX_ROW) {
      raise Invalid("pattern count must be 1…10000")
    }
    n.to_int()
  }
  match self.distance {
    CountSpacing => {
      let count = counted()
      { count, step: length(spacing), end: None, gaps: [], }
    }
    CountTotal => raise Invalid("total length requires measured seed width")
    CountExtent => {
      let count = counted()
      let extent = positive(self.extent, "extent")
      let step = if count > 1 { extent / (count - 1).to_double() } else { 0.0 }
      { count, step, end: None, gaps: [], }
    }
    SpacingExtent => {
      let step = positive(Some(spacing), "spacing")
      let extent = positive(self.extent, "extent")
      let centred = alignment is Center
      // How far the copies reach on each side they go to.
      let reach = if centred { extent / 2.0 } else { extent }
      // Noise such as 0.1 + 0.2 must not lose the copy at the extent's end.
      let tol = 1.0e-9 * fmax(extent, 1.0)
      if step > reach + tol {
        let what = if centred { "half its extent" } else { "its extent" }
        raise Invalid(
          "the pattern's spacing (\{written_out(step)} mm) is longer than \{what} (\{written_out(extent)} mm)",
        )
      }
      let sides = if centred { 2 } else { 1 }
      let fit = ((reach + tol) / step).floor()
      if !@values.is_finite(fit) || fit * sides.to_double() >= MAX_ROW {
        raise Invalid("pattern count must be 1…10000")
      }
      let gaps = fit.to_int() * sides
      if self.copy_at_end && reach - fit * step > tol {
        { count: gaps + 1 + sides, step, end: Some(extent), gaps: [], }
      } else {
        { count: gaps + 1, step, end: None, gaps: [], }
      }
    }
    CountList => {
      let count = counted()
      guard self.spacing_list is [_, ..] else {
        raise Invalid("the pattern's spacing list is missing")
      }
      if self.spacing_list.length().to_double() > MAX_ROW {
        raise Invalid(
          "the pattern's spacing list may have at most 10000 spacings",
        )
      }
      let gaps = []
      for i, e in self.spacing_list {
        let v = length(e)
        if !sized(v) {
          raise Invalid(
            "the pattern's spacing list: spacing \{i + 1} must be greater than zero",
          )
        }
        gaps.push(v)
      }
      { count, step: gaps[0], end: None, gaps, }
    }
  }
}

///|
/// A positive number below 1e21 as Rust prints it, without an exponent.
fn written_out(x : Double) -> String {
  let s = x.to_string()
  guard s.split_once("e-") is Some((digits, power)) else { return s }
  let zeros = @string.parse_int(power) catch { _ => return s }
  "0.\{"0".repeat(zeros - 1)}\{digits.replace(old=".", new="")}"
}

///|
/// 1 or -1 by the sign, that of a zero too.
fn unit_sign(x : Double) -> Double {
  if x.reinterpret_as_int64() < 0L {
    -1.0
  } else {
    1.0
  }
}

///|
/// Where each one stands along the direction, the original first at zero; empty when
/// they are all `step` apart.
fn WorkedRow::offsets(
  self : WorkedRow,
  alignment : PatternAlignment,
  reversed : Bool,
) -> Array[Double] {
  if !self.gaps.is_empty() {
    // Out from the original on each side the copies go to.
    let reach = [0.0]
    for i in 1..<self.count {
      reach.push(reach[i - 1] + self.gaps[(i - 1) % self.gaps.length()])
    }
    return Array::makei(self.count, i => {
      let m = alignment.multiplier(i, reversed)
      reach.get(m.abs().to_int()).unwrap_or(0.0) * unit_sign(m)
    })
  }
  guard self.end is Some(end) else { return [] }
  let at = (i : Int32) => alignment.multiplier(i, reversed)
  let out = Array::makei(self.count, i => self.step * at(i))
  let last = self.count - 1
  if alignment is Center {
    // The outermost on each side stands at half the extent.
    let mut outer = 0.0
    for i in 0..<self.count {
      outer = fmax(outer, at(i).abs())
    }
    for i in 0..<self.count {
      if outer > 0.0 && at(i).abs() == outer {
        out[i] = end / 2.0 * unit_sign(at(i))
      }
    }
  } else if last > 0 {
    let mut lo = 0.0
    let mut hi = 0.0
    for x in out[:last] {
      lo = fmin(lo, x)
      hi = fmax(hi, x)
    }
    out[last] = if at(last) >= 0.0 { lo + end } else { hi - end }
  }
  out
}

///|
/// How a text kept in saved JSON refers to parameters.
priv enum Use {
  /// The parameter that gives a 3D dimension its value, by name; one that only
  /// measures (`driven`) does not take it.
  Dimension(driven~ : Bool)
  /// The parameter that has what a driven 3D dimension measures.
  Measured
  /// An expression.
  Number(String)
  /// A formula of an equation curve, whose variable hides a parameter of its name.
  Formula(String, variable~ : String)
  /// An end of the variable's range, which reads such a parameter.
  Range(String, variable~ : String)
  /// The words of a text: quoted texts and parameters joined by `+`.
  Words
}

///|
/// What the original calls the input.
fn Use::label(self : Use) -> String {
  match self {
    Dimension(..) | Measured => "3D dimension"
    Number(label) | Formula(label, ..) | Range(label, ..) => label
    Words => "Text"
  }
}

///|
/// The parameters `text` reads.
fn Use::reads(self : Use, text : String) -> Array[String] {
  match self {
    Dimension(..) => [text]
    Measured => []
    Number(_) | Range(_) => @expr.references(text)
    Formula(_, variable~) => @expr.references(text).filter(n => n != variable)
    Words => @paramtext.references(text)
  }
}

///|
/// `value` with the strings in these fields of the object at `path` as `visit` gives
/// them back. What has none of them is returned as it is.
fn revisited(
  value : Json,
  path : ArrayView[String],
  fields : Array[(String, Use)],
  visit : (Use, String) -> String raise?,
) -> Json raise? {
  guard value is Object(object) else { return value }
  let out = object.copy()
  match path {
    [first, .. rest] =>
      if object.get(first) is Some(inner) {
        out[first] = revisited(inner, rest, fields, visit)
      }
    [] =>
      for entry in fields {
        let (name, use_) = entry
        if object.get(name) is Some(String(text)) {
          out[name] = Json::string(visit(use_, text))
        }
      }
  }
  Json::object(out)
}

///|
/// The link with the expressions of its text as `visit` gives them back.
fn Link::revisited(
  self : Link,
  visit : (Use, String) -> String raise?,
) -> Link raise? {
  guard self.saved is { "source": { "type": "text", .. }, .. } else {
    return self
  }
  let fields = [
    ("x", Number("Text X")),
    ("y", Number("Text Y")),
    ("height", Number("Text height")),
    ("angle", Number("Text angle")),
    ("letter_spacing", Number("Text letter spacing")),
    ("line_spacing", Number("Text line spacing")),
    ("text", Words),
  ]
  { ..self, saved: revisited(self.saved, ["source", "exprs"], fields, visit), }
}

///|
/// The 3D constraint with its parameters and expressions as `visit` gives them back.
fn WireRecord::constraint_revisited(
  self : WireRecord,
  visit : (Use, String) -> String raise?,
) -> WireRecord raise? {
  let driven = self.saved is { "driven": True, .. }
  let fields = [("param", Dimension(driven~))]
  if driven {
    fields.push(("driven_param", Measured))
  }
  let mut saved = revisited(self.saved, [], fields, visit)
  if saved is { "type": "fix", .. } {
    let fields = [
      ("x", Number("3D Point X")),
      ("y", Number("3D Point Y")),
      ("z", Number("3D Point Z")),
    ]
    saved = revisited(saved, ["exprs"], fields, visit)
  }
  { ..self, saved, }
}

///|
/// The equation curve with its formulas as `visit` gives them back.
fn EquationCurve::revisited(
  self : EquationCurve,
  visit : (Use, String) -> String raise?,
) -> EquationCurve raise? {
  let (path, inner) = match self.saved {
    { "degrees": inner, .. } => (["degrees"], inner)
    flat => ([], flat)
  }
  // Without a formula for x the variable is x itself.
  let variable = if inner is { "x": String(_), .. } { "t" } else { "x" }
  let fields = [
    ("x", Formula("Curve X", variable~)),
    ("y", Formula("Curve Y", variable~)),
    ("z", Formula("Curve Z", variable~)),
    ("start", Range("Curve Start", variable~)),
    ("end", Range("Curve End", variable~)),
  ]
  { ..self, saved: revisited(self.saved, path, fields, visit), }
}

///|
/// Something in a sketch that reads parameters and that `Sketch::apply_values` leaves
/// as it was saved.
#derive(Eq, Debug)
pub struct Unfollowed {
  /// The id of the link that made a text, or of a 3D constraint.
  id : String
  /// Which of its inputs read parameters, by the names SolidCraft has for them: `Text
  /// height`, `Text` for the words, `3D Point X`, `3D dimension`…
  inputs : Array[String]
  /// The parameters they read.
  reads : Array[String]
}

///|
/// What of the sketch reads parameters and does not follow them by `Sketch::apply_values`:
/// texts, 3D dimensions and 3D points. They are as they were saved, so after a change of a
/// parameter that one of them `reads` it is out of date until SolidCraft opens the design.
///
/// The curves of a text are never made again here. Give what `Sketch::text_values` found as
/// `texts`, and a text is only here when its curves are out of date.
///
/// The 3D ones are followed by `Sketch::follow_wires` and `Sketch::follow_parameters`:
/// give the report of that as `wires`, and they are only here when it left them alone.
pub fn Sketch::unfollowed(
  self : Sketch,
  wires? : WireReport,
  texts? : Array[TextValues],
) -> Array[Unfollowed] {
  let out = []
  let current = (id : String) => {
    texts is Some(texts) && texts.any(t => t.id == id && !t.changed)
  }
  fn gather(id : String, each : ((Use, String) -> String) -> Unit) {
    let inputs = []
    let reads = Set([])
    each((use_, text) => {
      let names = use_.reads(text)
      if !(use_ is Dimension(driven=true)) && !names.is_empty() {
        inputs.push(use_.label())
        for name in names {
          reads.insert(name)
        }
      }
      text
    })
    if !inputs.is_empty() {
      out.push({ id, inputs, reads: reads.to_array(), })
    }
  }

  for l in self.links {
    if !current(l.id) {
      gather(l.id, visit => l.revisited(visit) |> ignore)
    }
  }
  if !(wires is Some({ unplaced: [], .. })) {
    for c in self.wire_constraints {
      gather(c.id, visit => c.constraint_revisited(visit) |> ignore)
    }
  }
  out
}

///|
/// The names of the parameters the sketch reads, each once, in the order of their first
/// use: by its dimensions (also those that only measure and keep a parameter), its points,
/// its patterns, then its texts, 3D constraints and equation curves. The parameter that
/// has what a driven dimension measures is not read, and neither is the variable of an
/// equation curve.
pub fn Sketch::parameters_read(self : Sketch) -> Array[String] {
  let names = Set([])
  fn read(e : String?) {
    if e is Some(e) {
      for name in @expr.references(e) {
        names.insert(name)
      }
    }
  }

  for c in self.constraints {
    if c.param is Some(name) {
      names.insert(name)
    }
  }
  for p in self.points {
    if p.exprs is Some(exprs) {
      read(exprs.x)
      read(exprs.y)
    }
  }
  for p in self.patterns {
    read(p.count_expression)
    for entry in p.sorted_expressions() {
      read(Some(entry.1))
    }
    for e in p.kind.row_expressions() {
      read(Some(e))
    }
  }
  let visit = (use_ : Use, text : String) => {
    for name in use_.reads(text) {
      names.insert(name)
    }
    text
  }
  for l in self.links {
    l.revisited(visit) |> ignore
  }
  for c in self.wire_constraints {
    c.constraint_revisited(visit) |> ignore
  }
  for e in self.equations {
    e.revisited(visit) |> ignore
  }
  names.to_array()
}

///|
/// Call the parameter `old` `new` wherever the sketch names it, in what it keeps as it was
/// saved too; how many places changed. A driven dimension's own parameter is renamed
/// without being counted. An equation curve whose variable is called `old` is left
/// alone. Raises, with nothing changed, when an expression would get longer than 4096
/// bytes. With `word`, `old` is a unit now, and is renamed where a design of before that read it
/// as the parameter: `2 g` was twice `g`.
pub fn Sketch::rename_parameter(
  self : Sketch,
  old : String,
  new : String,
  word~ : Bool = false,
) -> Int32 raise SketchError {
  let renamed = if word { @expr.rename_word } else { @expr.rename_reference }
  let mut n = 0
  let name = (param : String?) => {
    if param == Some(old) {
      Some(new)
    } else {
      param
    }
  }
  let changed = (before : String, after : String, what : String) => {
    if after != before {
      if utf8_length(after) > MAX_EXPRESSION {
        raise Invalid(
          "renaming `\{old}` to `\{new}` makes \{what} longer than 4096 bytes",
        )
      }
      n += 1
    }
    after
  }
  let rename = (e : String, what : String) => {
    changed(e, renamed(e, old, new), what)
  }
  let next = self.copy()
  for c in next.constraints {
    if c.param == Some(old) {
      n += 1
    }
    c.param = name(c.param)
    if c.driven {
      c.driven_param = name(c.driven_param)
    }
  }
  for p in next.patterns {
    let what = "sketch pattern expression"
    if p.count_expression is Some(e) {
      p.count_expression = Some(rename(e, what))
    }
    for entry in p.sorted_expressions() {
      p.expressions[entry.0] = rename(entry.1, what)
    }
    if p.kind is Rectangular(r) {
      let row = (row : SketchPatternRow) => {
        let extent = match row.extent {
          Some(e) => Some(rename(e, what))
          None => None
        }
        let spacing_list = []
        for e in row.spacing_list {
          spacing_list.push(rename(e, what))
        }
        { ..row, extent, spacing_list, }
      }
      p.kind = Rectangular({ ..r, row: row(r.row), row2: row(r.row2), })
    }
  }
  for p in next.points {
    guard p.exprs is Some(exprs) else { continue }
    let coordinate = (e : String?) => {
      match e {
        Some(e) => Some(rename(e, "sketch text expression"))
        None => None
      }
    }
    p.exprs = Some({ x: coordinate(exprs.x), y: coordinate(exprs.y), })
  }
  let visit = (use_ : Use, text : String) => {
    match use_ {
      Dimension(_) =>
        if text == old {
          n += 1
          new
        } else {
          text
        }
      Measured => if text == old { new } else { text }
      Number(_) => rename(text, "sketch text expression")
      Formula(_, variable~) | Range(_, variable~) =>
        if variable == old {
          text
        } else {
          rename(text, "equation curve expression")
        }
      Words =>
        changed(
          text,
          @paramtext.rename_reference(text, old, new),
          "sketch text expression",
        )
    }
  }
  for i, l in next.links {
    next.links[i] = l.revisited(visit)
  }
  for i, c in next.wire_constraints {
    next.wire_constraints[i] = c.constraint_revisited(visit)
  }
  for i, e in next.equations {
    next.equations[i] = e.revisited(visit)
  }
  self.become(next)
  n
}

///|
/// The parameters of a design, as far as a sketch needs them to work them out again when
/// its own driven dimensions measure something else.
pub(all) struct DesignParameters {
  /// Every parameter and named input of a feature, in the design's order, with its unit.
  defs : Array[@expr.ParamDef]
  /// The parameter of every driven dimension in the design, with the name of its sketch.
  driven : Array[(String, String)]
  /// The millimetres in the design's unit of length.
  length_unit : Double
}

///|
/// The names each parameter's expression refers to.
fn DesignParameters::references(
  self : DesignParameters,
) -> Map[String, Array[String]] {
  let out = Map([])
  for d in self.defs {
    out[d.name] = @expr.references(d.expr)
  }
  out
}

///|
/// `values` with the driven dimensions in `measured` at those values, and the parameters
/// that use them worked out again. One that had a value and fails with these keeps it for
/// now, and the failure comes back: it is the error if the driven dimensions measure the
/// same once the sketch settles (#25097).
fn DesignParameters::with_driven_values(
  self : DesignParameters,
  values : Map[String, @expr.Value],
  measured : Map[String, @expr.Value],
) -> (Map[String, @expr.Value], String?) {
  let driven = Map([])
  let unavailable = Map([])
  for d in self.driven {
    let (name, feature) = d
    if (measured.get(name), values.get(name)) is ((Some(v), _) | (_, Some(v))) {
      driven[name] = v
    } else {
      unavailable[name] = "driven dimension `\{name}` (from `\{feature}`) is unavailable"
    }
  }
  let (out, errors) = @expr.eval_params(
    self.defs,
    self.length_unit,
    driven~,
    unavailable~,
  )
  let mut failed : (String, String)? = None
  for name, why in errors {
    if values.contains(name) &&
      !(failed is Some(first) && first.0.lexical_compare(name) < 0) {
      failed = Some((name, why))
    }
  }
  // What is not a parameter (the design's unit of length), and what failed, stays as it
  // was.
  for name, v in values {
    if !out.contains(name) {
      out[name] = v
    }
  }
  let failed = match failed {
    Some((name, why)) =>
      Some(
        "`\{name}` with what the sketch's driven dimensions measure now: \{why}",
      )
    None => None
  }
  (out, failed)
}

///|
/// The names of the parameters that have what driven dimensions of the sketch measure,
/// planar and 3D, with the value where there is one and whether it is an angle.
fn Sketch::driven_dimensions(self : Sketch) -> Array[(String, Double?, Bool)] {
  let out = []
  for c in self.constraints {
    if c is { driven: true, driven_param: Some(name), .. } {
      out.push((name, c.kind.value(), c.kind.is_angle()))
    }
  }
  for c in self.wire_constraints {
    if c.saved is { "driven": True, "driven_param": String(name), .. } {
      let value = if c.saved is { "value": Number(v, ..), .. } {
        Some(v)
      } else {
        None
      }
      out.push(
        (name, value, c.saved is { "type": "angle" | "plane_angle", .. }),
      )
    }
  }
  out
}

///|
/// What the sketch's named driven dimensions measure, by the names of their parameters.
/// The values a sketch is to follow must have those of its own driven dimensions. A 3D one
/// has the value it was saved with.
pub fn Sketch::driven_values(self : Sketch) -> Map[String, @expr.Value] {
  let out = Map([])
  for d in self.driven_dimensions() {
    if d.1 is Some(v) && @values.is_finite(v) {
      out[d.0] = if d.2 {
        @expr.Value::angle(v)
      } else {
        @expr.Value::length(v)
      }
    }
  }
  out
}

///|
/// Solves of one sketch, the first one included, before a driven value that dimensions of
/// the same sketch use must have settled.
const MAX_PASSES : Int32 = 8

///|
/// Names followed through the expressions of parameters at most.
const MAX_REACH : Int32 = 65536

///|
/// The names `start` reaches through the expressions of parameters, with those in `start`.
fn reached(
  refs : Map[String, Array[String]],
  start : Array[String],
) -> Set[String] {
  let stack = start.copy()
  let seen = Set([])
  while stack.pop() is Some(name) {
    if seen.length() >= MAX_REACH || seen.contains(name) {
      continue
    }
    seen.insert(name)
    if refs.get(name) is Some(next) {
      stack.append(next)
    }
  }
  seen
}

///|
/// A driving dimension, by index and parameter, that uses a driven one of its own sketch.
priv struct OwnUse {
  constraint : Int32
  param : String
  driven : String
}

///|
/// The planar driving dimensions that use a named driven dimension of the sketch. Its
/// other inputs may not use one: `Err` is the refusal.
fn Sketch::own_users(
  self : Sketch,
  refs : Map[String, Array[String]],
) -> Result[Array[OwnUse], String] {
  let own = self.driven_dimensions().map(d => d.0)
  own.sort_by((a, b) => a.lexical_compare(b))
  own.dedup()
  let users = []
  if own.is_empty() {
    return Ok(users)
  }
  for i, c in self.constraints {
    guard c is { driven: false, param: Some(param), .. } else { continue }
    let names = reached(refs, [param])
    for driven in own {
      if names.contains(driven) {
        users.push({ constraint: i, param, driven, })
      }
    }
  }
  let others : Array[(String, String)] = []
  for c in self.wire_constraints {
    if c.saved is { "param": String(param), "driven"? : driven, .. } &&
      !(driven is Some(True)) {
      others.push(("3D dimension \{c.id}", param))
    }
  }
  for p in self.points {
    if p.exprs is Some(exprs) {
      for e in [exprs.x, exprs.y] {
        if e is Some(e) {
          others.push(("point \{p.id}", e))
        }
      }
    }
  }
  for p in self.patterns {
    let what = "pattern \{p.id}"
    if p.count_expression is Some(e) {
      others.push((what, e))
    }
    for entry in p.sorted_expressions() {
      others.push((what, entry.1))
    }
    for e in p.kind.row_expressions() {
      others.push((what, e))
    }
  }
  // The original's list of texts has the numbers of texts, the formulas of equation curves
  // and the 3D points, and calls them all texts. The words of a text are not in it.
  let visit = (use_ : Use, text : String) => {
    if use_ is (Number(what) | Formula(what, ..) | Range(what, ..)) {
      others.push(("text \{what}", text))
    }
    text
  }
  for l in self.links {
    l.revisited(visit) |> ignore
  }
  for e in self.equations {
    e.revisited(visit) |> ignore
  }
  for c in self.wire_constraints {
    c.constraint_revisited(visit) |> ignore
  }
  for other in others {
    let (what, e) = other
    let names = reached(refs, @expr.references(e))
    if own.iter().find_first(d => names.contains(d)) is Some(d) {
      return Err(
        "circular reference: the \{what} of this sketch cannot use driven dimension `\{d}` of the same sketch (only its dimensions can)",
      )
    }
  }
  Ok(users)
}

///|
/// The sketch's own driven dimensions that each dimension in `users` moves, by its index:
/// nudged, it changes what they measure. The sketch is solved.
fn Sketch::moved_by(
  self : Sketch,
  users : Array[OwnUse],
) -> Map[Int32, Array[String]] {
  let before = self.driven_values().to_array()
  before.sort_by((a, b) => a.0.lexical_compare(b.0))
  let moves = Map([])
  for u in users {
    let i = u.constraint
    if moves.contains(i) {
      continue
    }
    let moved = []
    if self.constraints[i].kind.value() is Some(v) && @values.is_finite(v) {
      let step = 1.0e-3 * fmax(v.abs(), 1.0)
      let nudged = self.copy()
      nudged.constraints[i].set_value(v + step)
      // A nudge the sketch can't take tells nothing.
      let valid = try nudged.validate(nudged.constraints[i].kind) catch {
        _ => false
      } noraise {
        _ => true
      }
      if valid && nudged.solve_with(analysis=StatusOnly).ok() {
        let after = nudged.driven_values()
        for entry in before {
          if after.get(entry.0) is Some(a) &&
            (a.v - entry.1.v).abs() > 1.0e-4 * step {
            moved.push(entry.0)
          }
        }
      }
    }
    moves[i] = moved
  }
  moves
}

///|
/// A dimension that uses the driven dimension `from` and moves the driven dimension `to`.
priv struct DrivenEdge {
  param : String
  from : String
  to : String
}

///|
/// The edges of a loop, in order.
fn find_loop(edges : Map[String, Array[DrivenEdge]]) -> Array[DrivenEdge]? {
  let starts = edges.keys().to_array()
  starts.sort_by((a, b) => a.lexical_compare(b))
  let done = Set([])
  for start in starts {
    if done.contains(start) {
      continue
    }
    // Depth first without recursion: each node on the way with the next edge to follow,
    // and the edges taken.
    let frames = [(start, 0)]
    let taken : Array[DrivenEdge] = []
    let on_way = Set([start])
    while frames.last() is Some((node, i)) {
      if edges.get(node) is Some(out) && out.get(i) is Some(edge) {
        frames[frames.length() - 1] = (node, i + 1)
        if on_way.contains(edge.to) {
          taken.push(edge)
          let from = taken.search_by(e => e.from == edge.to).unwrap_or(0)
          return Some(taken[from:].to_owned())
        }
        if !done.contains(edge.to) {
          on_way.insert(edge.to)
          taken.push(edge)
          frames.push((edge.to, 0))
        }
      } else {
        frames.pop() |> ignore
        on_way.remove(node)
        done.insert(node)
        taken.pop() |> ignore
      }
    }
  }
  None
}

///|
/// Dimensions of the sketch that depend on themselves through its own driven dimensions:
/// one that moves what the driven dimension it uses measures, or several that each move
/// what the next one uses (#23774). The sketch is solved. The parameter of the first such
/// dimension, and the refusal.
fn Sketch::self_dependence(
  self : Sketch,
  users : Array[OwnUse],
) -> (String, String)? {
  let moves = self.moved_by(users)
  let moved = (u : OwnUse) => moves.get(u.constraint).unwrap_or([])
  for u in users {
    if moved(u).contains(u.driven) {
      return Some(
        (
          u.param,
          "circular reference: `\{u.param}` would depend on itself through driven dimension `\{u.driven}`, which measures geometry `\{u.param}` moves",
        ),
      )
    }
  }
  let edges : Map[String, Array[DrivenEdge]] = Map([])
  for u in users {
    for to in moved(u) {
      let edge : DrivenEdge = { param: u.param, from: u.driven, to, }
      match edges.get(u.driven) {
        Some(out) => out.push(edge)
        None => edges[u.driven] = [edge]
      }
    }
  }
  guard find_loop(edges) is Some(found) else { return None }
  let links = found.map(e => "`\{e.param}` uses `\{e.from}` and moves `\{e.to}`")
  Some(
    (
      found[0].param,
      "circular reference: dimensions of this sketch depend on each other through its driven dimensions: \{links.join(", ")}",
    ),
  )
}

///|
/// Why the sketch, which is solved, may not use its own driven dimensions as it does: a
/// dimension depends on itself through them, or another input uses one. The parameter,
/// when it is one, and the refusal. For a design to check before it takes a change.
pub fn Sketch::own_driven_problem(
  self : Sketch,
  parameters : DesignParameters,
) -> (String?, String)? {
  if self.driven_dimensions().is_empty() {
    return None
  }
  match self.own_users(parameters.references()) {
    Err(why) => Some((None, why))
    Ok(users) =>
      match self.self_dependence(users) {
        Some((param, why)) => Some((Some(param), why))
        None => None
      }
  }
}

///|
/// Where the sketch's points were in `stored`, the same sketch before, by id; a point it
/// does not have is where it is now. `None` when none moved.
pub fn Sketch::positions_in(
  self : Sketch,
  stored : Sketch,
) -> Array[@values.Vec2]? {
  let places = Map([])
  for p in stored.points {
    places[p.id] = p.pos
  }
  let was = self.points.map(p => places.get(p.id).unwrap_or(p.pos))
  for i, p in self.points {
    if p.pos != was[i] {
      return Some(was)
    }
  }
  None
}

///|
/// Give the sketch these values and solve it once; `Sketch::follow_parameters` says how.
/// A raise may leave it half done.
fn Sketch::solve_sketch_once(
  self : Sketch,
  values : Map[String, @expr.Value],
  stored : Map[String, Double],
  moved_from : Sketch?,
  analysis : Analysis,
  places : WirePlaces,
) -> SolveReport raise SketchError {
  self.apply_values(values)
  let unplaced = self.apply_wire_values(values, places)
  let edited = (analysis : Analysis) => {
    let reference = match moved_from {
      Some(from) => self.positions_in(from)
      None => None
    }
    self.solve_after_value_edit(stored, analysis~, reference?)
  }
  let offsets = !self.offsets.is_empty() ||
    !self.freeform_offsets.is_empty() ||
    !self.freeform_chain_offsets.is_empty()
  // Offsets always require another solve after the refresh. The first report only decides
  // which state that one starts from.
  let first = if offsets { StatusOnly } else { analysis }
  let given_moved = moved_from is Some(from) && self.givens_moved(from)
  let mut report = edited(first)
  // Links that moved far: when the jump fails, or turns part of the stored sketch over,
  // they are walked there in steps. A side or turn the walk cannot avoid either is
  // reported as failing.
  if moved_from is Some(from) && given_moved {
    let flips = if report.ok() { self.flips_from_stored(from) } else { [] }
    if !report.keeps_orientation() || !flips.is_empty() {
      if self.solve_after_link_move(from, stored, analysis=first)
        is Some(walked) {
        report = walked
      } else if !flips.is_empty() {
        let failing = report.failing.copy()
        let folded = report.folded.copy()
        for id in self.side_flips_from_stored(from) {
          if !failing.contains(id) {
            failing.push(id)
          }
          if !folded.contains(id) {
            folded.push(id)
          }
        }
        report = { ..report, failing, folded, }
      }
    }
  }
  if offsets {
    // Dimensions of the sources may have moved curves during the solve.
    self.refresh_offsets()
    report = if report.ok() {
      self.solve_with(analysis~)
    } else {
      edited(analysis)
    }
    // An attachment to the old offset can prevent the source from moving at all.
    if !report.ok() && report.oversized is None {
      let reference = match moved_from {
        Some(from) => self.positions_in(from)
        None => None
      }
      if self.solve_after_offset_edit(stored, reference?, analysis~)
        is Some(retried) {
        report = retried
      }
    }
  }
  if self.has_drawn_wires() {
    // Reported apart: the planar report is the planar sketch's.
    let wires = if unplaced.is_empty() {
      self.solve_wires(places~, count=!(analysis is StatusOnly))
    } else {
      { ..WireReport::new(), ok: false, unplaced, }
    }
    report = { ..report, wires: Some(wires), }
  }
  report
}

///|
/// A circle's or ellipse's radius, which a linked one keeps as a constant.
fn round_radius(kind : CurveKind) -> Double? {
  match kind {
    Circle(r~, ..) | Ellipse(r~, ..) => Some(r)
    _ => None
  }
}

///|
/// Is a linked or fixed point not where `stored` has it, or the radius of a linked circle
/// not the one it has there.
fn Sketch::givens_moved(self : Sketch, stored : Sketch) -> Bool {
  for i, p in self.points {
    if stored.points.get(i) is Some(q) &&
      (p.fixed || p.link is Some(_)) &&
      p.id == q.id &&
      p.pos != q.pos {
      return true
    }
  }
  for i, c in self.curves {
    if stored.curves.get(i) is Some(d) &&
      c.link is Some(_) &&
      c.id == d.id &&
      round_radius(c.kind) != round_radius(d.kind) {
      return true
    }
  }
  false
}

///|
fn close(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-9 * (1.0 + fmax(a.abs(), b.abs()))
}

///|
/// Give the sketch the values of the design's `parameters`, as `Sketch::apply_values`
/// does, and solve it. `values` must have those of its own driven dimensions, as
/// `Sketch::driven_values` gives them.
///
/// `stored` are the values its geometry is solved for: what the solve cannot reach in one
/// jump it reaches by stepping the changed values from there. `moved_from` is the sketch
/// as it was: the sides and turns the solve keeps are those it has there. Offsets are
/// refreshed and solved again.
///
/// A dimension may use a driven dimension of the same sketch (#11138): the sketch is solved
/// again with what that measures until it settles. Raises when the values cannot be taken,
/// an offset has no room, a dimension would depend on itself or it does not settle;
/// nothing changes then. A solve that fails does not raise: its report says so.
///
/// The 3D dimensions, points and constraints follow too, as `Sketch::follow_wires` has
/// them do with `places`; what came of that is in the `wires` of the report. It does not
/// change whether the report is `ok`.
pub fn Sketch::follow_parameters(
  self : Sketch,
  values : Map[String, @expr.Value],
  parameters : DesignParameters,
  stored : Map[String, Double],
  moved_from? : Sketch,
  analysis~ : Analysis = Full,
  places~ : WirePlaces = WirePlaces::default(),
) -> SolveReport raise SketchError {
  let next = self.copy()
  let report = next.solve_sketch_once(
    values, stored, moved_from, analysis, places,
  )
  let report = next.settle_own_driven(
    values, parameters, report, analysis, places,
  )
  self.become(next)
  report
}

///|
/// After the first solve (`report`, with `values`): when the sketch's dimensions use its
/// own driven dimensions, refuse a loop, then solve again with what the driven dimensions
/// measure until it settles.
fn Sketch::settle_own_driven(
  self : Sketch,
  values : Map[String, @expr.Value],
  parameters : DesignParameters,
  report : SolveReport,
  analysis : Analysis,
  places : WirePlaces,
) -> SolveReport raise SketchError {
  if self.driven_dimensions().is_empty() {
    return report
  }
  let users = match self.own_users(parameters.references()) {
    Ok(users) => users
    Err(why) => raise Invalid("expression: \{why}")
  }
  if users.is_empty() || !report.keeps_orientation() {
    return report
  }
  // A loop is refused before any solve again, which could not settle it.
  if self.self_dependence(users) is Some((_, why)) {
    raise Invalid("expression: \{why}")
  }
  let used = users.map(u => u.driven)
  used.sort_by((a, b) => a.lexical_compare(b))
  used.dedup()
  let mut values = values
  let mut report = report
  // An expression that failed with what the driven dimensions measured on the last pass
  // may only be waiting for another one to settle: it is the error only once they have.
  let mut failed : String? = None
  for pass in 1..<=MAX_PASSES {
    let measured = self.driven_values()
    let now = Map([])
    let mut stale = false
    for name in used {
      if measured.get(name) is Some(v) {
        now[name] = v
        if !(values.get(name) is Some(w) && close(w.v, v.v)) {
          stale = true
        }
      }
    }
    if !stale || !report.ok() || !report.keeps_orientation() {
      if failed is Some(why) {
        raise Invalid("expression: \{why}")
      }
      return report
    }
    if pass == MAX_PASSES {
      break
    }
    let (next, why) = parameters.with_driven_values(values, now)
    values = next
    failed = why
    report = self.solve_sketch_once(
      values,
      self.driving_values(),
      None,
      analysis,
      places,
    )
  }
  raise Invalid(
    "expression: driven dimension `\{used.join("`, `")}` does not settle: the dimensions that use it keep changing what it measures",
  )
}
