// Constraints the engine picks by itself: all a sketch still needs, or the one that fits what is
// selected; and a regular polygon of a closed chain of lines. Ported from `run_auto`, `try_add`,
// `guess` and `c_polygon` of `crates/engine/src/cmd/sketch_constraints.rs`.

///|
/// The most constraints one run tries.
const MOST_TRIALS : Int32 = 2000

///|
/// Lines and ends this near to a relation get it: in mm, and in radians.
const NEAR_POINTS : Double = 0.01

///|
let near_angle : Double = @math.PI / 180.0

///|
/// A length as the design keeps one it measured, in its own unit.
fn as_measured(s : Session, mm : Double) -> String {
  let each = unit_size(s)
  let places = (12.0 + @math.log10(each)).ceil().clamp(min=0.0, max=15.0)
  let whole = @math.pow(10.0, places)
  "\{(mm / each * whole).round() / whole} \{s.units()}"
}

///|
/// Constrain the sketch: ends that touch, lines that lie flat or stand upright and curves that
/// run into one another first, then sizes and places from `datum` until nothing can move. Each
/// is kept only when it takes a freedom away and the sketch still solves.
fn constrain_all(
  k : Sketching,
  s : Session,
  datum : Int32,
  sizes : Bool,
) -> Unit raise {
  let sk = k.sketch
  let report = settled(sk)
  guard report.ok() else { raise Unfit(failure(k, report)) }
  let mut dof = report.dof
  let had = sk.constraints.length()
  let mut trials = 0
  let groups = sk.group_members_now(true)
  let open = sk.open_contents()
  let outside = (kind : @sketch.ConstraintKind) => {
    guard open is Some((points, curves)) else { return false }
    let (ps, cs) = kind.indices()
    !(ps.all(p => points.get(p).unwrap_or(false)) &&
    cs.all(c => curves.get(c).unwrap_or(false)))
  }
  // Tries one: the sketch of `k` is another one after it was kept.
  let attempt = (kind : @sketch.ConstraintKind) => {
    if dof == 0 || trials >= MOST_TRIALS || groups.hold(kind) || outside(kind) {
      return
    }
    trials += 1
    let trial = k.sketch.copy()
    let id = trial.add_constraint(kind) catch { _ => return }
    let report = trial.solve_with(analysis=Freedom)
    if report.ok() && report.dof < dof {
      dof = report.dof
      k.sketch = trial
      match kind.value() {
        Some(v) =>
          k.typed[id] = if kind.is_angle() {
            "\{(v * 180.0 / @math.PI * 1.0e6).round() / 1.0e6} deg"
          } else {
            as_measured(s, v)
          }
        None => ()
      }
    }
  }
  let points = sk.points.length()
  let curves = sk.curves.length()
  for i in 0..<points {
    for j in (i + 1)..<points {
      if k.sketch.point(i) is Some(a) &&
        k.sketch.point(j) is Some(b) &&
        size(a - b) <= NEAR_POINTS {
        attempt(Coincident(p=i, q=j))
      }
    }
  }
  for i in 0..<curves {
    if k.sketch.curves[i].kind is Line(a~, b~) &&
      k.sketch.point(a) is Some(from) &&
      k.sketch.point(b) is Some(to) {
      let way = to - from
      let long = size(way)
      let near = @math.sin(near_angle)
      if way.y.abs() <= near * long {
        attempt(Horizontal(l=i))
      } else if way.x.abs() <= near * long {
        attempt(Vertical(l=i))
      }
    }
  }
  for i in 0..<curves {
    for j in (i + 1)..<curves {
      let a = k.sketch.curves[i].kind
      let b = k.sketch.curves[j].kind
      guard (a is (Arc(..) | Circle(..)) || b is (Arc(..) | Circle(..))) &&
        a.ends() is Some((a0, a1)) &&
        b.ends() is Some((b0, b1)) else {
        continue
      }
      let shared = if a0 == b0 || a0 == b1 {
        a0
      } else if a1 == b0 || a1 == b1 {
        a1
      } else {
        continue
      }
      let way = (kind : @sketch.CurveKind) => {
        match kind {
          Line(a~, b~) => {
            guard k.sketch.point(a) is Some(p) && k.sketch.point(b) is Some(q) else {
              return None
            }
            unit(q - p)
          }
          Arc(c~, ..) => {
            guard k.sketch.point(c) is Some(p) &&
              k.sketch.point(shared) is Some(q) else {
              return None
            }
            unit(left_of(q - p))
          }
          _ => None
        }
      }
      if way(a) is Some(u) &&
        way(b) is Some(v) &&
        (u.x * v.y - u.y * v.x).abs() <= @math.sin(near_angle) {
        attempt(Tangent(a=i, b=j))
      }
    }
  }
  if sizes {
    for i in 0..<curves {
      match k.sketch.curves[i].kind {
        Circle(r~, ..) => attempt(Diameter(c=i, value=2.0 * r))
        Arc(..) => attempt(Radius(c=i, value=k.sketch.radius(i).unwrap_or(1.0)))
        Line(a~, b~) =>
          if k.sketch.point(a) is Some(p) && k.sketch.point(b) is Some(q) {
            attempt(Length(l=i, value=size(q - p)))
          }
        _ => ()
      }
    }
    let from = k.sketch.point(datum).unwrap_or(@values.vec2(0.0, 0.0))
    for i in 0..<points {
      if i != datum && k.sketch.point(i) is Some(at) {
        attempt(DistanceX(p=datum, q=i, value=(at.x - from.x).abs()))
        attempt(DistanceY(p=datum, q=i, value=(at.y - from.y).abs()))
      }
    }
  }
  let made = k.sketch.constraints.length() - had
  told.val = if made == 0 {
    if dof == 0 {
      "Nothing can move any more: there was nothing to add."
    } else {
      "Nothing fits: draw it nearer to what it should be, or add the sizes yourself."
    }
  } else if dof == 0 {
    "Added \{counted(made)}: nothing can move any more."
  } else {
    "Added \{counted(made)}; \{dof} ways to move are left."
  }
}

///|
/// The constraint a line, or two things picked, come nearest to.
fn nearest_constraint(
  sk : @sketch.Sketch,
  curves : Array[Int32],
  points : Array[Int32],
) -> @sketch.ConstraintKind raise Unfit {
  let ends = (c : Int32) => {
    guard sk.curves[c].kind is Line(a~, b~) &&
      sk.point(a) is Some(p) &&
      sk.point(b) is Some(q) else {
      return None
    }
    Some((p, q))
  }
  let line = (c : Int32) => {
    guard ends(c) is Some((a, b)) else { return None }
    unit(b - a)
  }
  let round = (c : Int32) => sk.curves[c].kind is (Circle(..) | Arc(..))
  match (curves, points) {
    ([c], []) => {
      guard line(c) is Some(d) else {
        raise Unfit("Pick a line, or two things.")
      }
      if d.x.abs() >= d.y.abs() {
        Horizontal(l=c)
      } else {
        Vertical(l=c)
      }
    }
    ([], [p, q]) => Coincident(p~, q~)
    ([c], [p]) => {
      if sk.curves[c].kind is (Circle(c=middle, ..) | Arc(c=middle, ..)) &&
        sk.point(middle) is Some(x) &&
        sk.point(p) is Some(y) &&
        size(x - y) < sk.radius(c).unwrap_or(1.0) * 0.25 {
        return Coincident(p~, q=middle)
      }
      PointOnCurve(p~, c~)
    }
    ([x, y], []) => {
      if line(x) is Some(u) && line(y) is Some(v) {
        let turn = (u.x * v.y - u.y * v.x).abs()
        if turn < 0.2 {
          guard ends(x) is Some((a, _)) && ends(y) is Some((b, _)) else {
            return Parallel(a=x, b=y)
          }
          let beside = b - a
          let off = (u.x * beside.y - u.y * beside.x).abs()
          let along = sk.polyline(x)
          let mut long = 0.0
          for i in 1..<along.length() {
            long += size(along[i] - along[i - 1])
          }
          return if off < long * 0.05 {
            Collinear(a=x, b=y)
          } else {
            Parallel(a=x, b=y)
          }
        }
        return if dot2(u, v).abs() < 0.2 {
          Perpendicular(a=x, b=y)
        } else {
          Equal(a=x, b=y)
        }
      }
      if round(x) && round(y) {
        let zero = @values.vec2(0.0, 0.0)
        let apart = size(
          sk.center(x).unwrap_or(zero) - sk.center(y).unwrap_or(zero),
        )
        let a = sk.radius(x).unwrap_or(1.0)
        let b = sk.radius(y).unwrap_or(1.0)
        let small = if a < b { a } else { b }
        return if apart < 0.25 * small {
          Concentric(a=x, b=y)
        } else if (apart - (a + b)).abs() < 0.15 * small ||
          (apart - (a - b).abs()).abs() < 0.15 * small {
          Tangent(a=x, b=y)
        } else {
          Equal(a=x, b=y)
        }
      }
      Tangent(a=x, b=y)
    }
    _ => raise Unfit("Pick a line, or two things.")
  }
}

///|
/// Hold a closed chain of lines as a regular polygon: equal sides, corners on a helper circle.
fn regular_polygon(sk : @sketch.Sketch, lines : Array[Int32]) -> Unit raise {
  if lines.length() < 3 || lines.length() > 200 {
    raise Unfit("Pick the 3 to 200 lines of a closed outline.")
  }
  let corners : Array[Int32] = []
  for l in lines {
    guard sk.curves[l].kind is Line(a~, b~) else {
      raise Unfit("A polygon is made of lines.")
    }
    for p in [a, b] {
      if !corners.contains(p) {
        corners.push(p)
      }
    }
  }
  if corners.length() != lines.length() {
    raise Unfit("The lines must form one closed outline.")
  }
  let at = corners.filter_map(p => sk.point(p))
  let count = at.length().to_double()
  let mut middle = @values.vec2(0.0, 0.0)
  for p in at {
    middle = middle + p
  }
  middle = middle.scale(1.0 / count)
  let mut radius = 0.0
  for p in at {
    radius += size(p - middle)
  }
  radius = radius / count
  let circle = sk.add_circle(
    middle,
    if radius > 1.0e-6 {
      radius
    } else {
      1.0e-6
    },
  )
  sk.curves[circle].construction = true
  for i in 1..<lines.length() {
    sk.add_constraint(Equal(a=lines[i - 1], b=lines[i])) |> ignore
  }
  for p in corners {
    sk.add_constraint(PointOnCurve(p~, c=circle)) |> ignore
  }
}

///|
/// What the parameters of the design are for the formulas of a curve.
fn formula_values(s : Session) -> Map[String, @expr.Value] raise {
  let values : Map[String, @expr.Value] = Map([])
  values[@sketch.DESIGN_LEN] = @expr.Value::length(unit_size(s))
  for p in s.model.design.parameters() {
    values[p.name] = read_parameter(s, p.name) catch { _ => continue }
  }
  values
}

///|
/// Draw a curve from formulas, `x(t)` and `y(t)` or `y` alone as a formula of x; or, with a
/// curve in `curves`, change the formulas of that one.
fn from_formulas(
  k : Sketching,
  s : Session,
  asked : Map[String, Json],
) -> Unit raise {
  let sk = k.sketch
  let curves = indexes(asked.get("curves"), sk.curves.length())
  let old = match curves {
    [] => None
    [c] => {
      guard sk.equation_of(sk.curves[c].id) is Some(e) else {
        raise Unfit("This curve has no formulas.")
      }
      Some(e.formulas())
    }
    _ => raise Unfit("Pick one curve.")
  }
  let given = (name : String, what : String) => {
    let text = typed(asked, name).trim().to_owned()
    if text == "" {
      raise Unfit("\{what} is missing.")
    }
    text
  }
  let formulas : @sketch.Formulas = {
    x: if asked.get("plain") is Some(True) {
      None
    } else {
      Some(given("fx", "The formula for x"))
    },
    y: given("fy", "The formula for y"),
    z: None,
    start: given("start", "Where it starts"),
    end: given("end", "Where it ends"),
    tolerance: typed_value(
      s,
      in_units(s, given("tolerance", "The tolerance")),
      false,
    ),
    range_unit: asked.get("lengths") is Some(True),
    radians_trig: old is Some({ radians_trig: true, .. }),
  }
  let fit = formulas.fit(formula_values(s)) catch {
    @sketch.SketchError::Invalid(why) =>
      raise Unfit(sentence(why.replace_all(old="expression: ", new="")))
    e => raise e
  }
  match curves {
    [c] => sk.replace_equation_curve(c, fit, formulas)
    _ => sk.add_equation_curve(fit, formulas) |> ignore
  }
  let points = fit.points.length() - (if fit.closed { 1 } else { 0 })
  told.val = if fit.closed {
    "A closed curve through \{points} points."
  } else {
    "A curve through \{points} points."
  }
}

///|
/// The formulas of the sketch's curves by index, as the panel shows them.
fn formulas_shown(sk : @sketch.Sketch) -> Json {
  let out : Map[String, Json] = Map([])
  for i, c in sk.curves {
    guard sk.equation_of(c.id) is Some(e) else { continue }
    let f = e.formulas() catch { _ => continue }
    out["\{i}"] = {
      "fx": Json::string(f.x.unwrap_or("")),
      "plain": Json::boolean(f.x is None),
      "fy": Json::string(f.y),
      "start": Json::string(f.start),
      "end": Json::string(f.end),
      "tolerance": Json::string("\{f.tolerance} mm"),
      "lengths": Json::boolean(f.range_unit),
    }
  }
  Json::object(out)
}

///|
/// The numbers of a line of text, with commas, semicolons, tabs or blanks between them.
fn numbers(text : String) -> Array[Double] raise Unfit {
  let out = []
  let word = StringBuilder()
  let take = () => {
    let w = word.to_string()
    word.reset()
    if w != "" {
      let v = @string.parse_double(w) catch {
        _ => raise Unfit("“\{w}” is not a number.")
      }
      out.push(v)
    }
  }
  for c in text {
    if c is (',' | ';' | '\t' | ' ' | '\r') {
      take()
    } else {
      word.write_char(c)
    }
  }
  take()
  out
}

///|
/// One spline of a list of points, a line of text each, in the design's unit: through as few of
/// them as keep all within the tolerance, or drawn towards them with the knots and weights given.
fn spline_of_list(
  k : Sketching,
  s : Session,
  asked : Map[String, Json],
) -> Unit raise {
  let sk = k.sketch
  let each = unit_size(s)
  let at : Array[@values.Vec2] = []
  for i, line in typed(asked, "list").split("\n").to_array() {
    match numbers(line.to_owned()) {
      [] => ()
      [x, y] => at.push(@values.vec2(x * each, y * each))
      _ => raise Unfit("Line \{i + 1} needs two numbers, across and up.")
    }
  }
  if at.length() < 2 || at.length() > 10000 {
    raise Unfit("The list needs 2 to 10000 points.")
  }
  let closed = asked.get("closed") is Some(True)
  let control = asked.get("control") is Some(True)
  let mut strays = 0.0
  let places = if control {
    if at.length() > 200 {
      raise Unfit("A spline by control points takes 200 at most here.")
    }
    at
  } else {
    let tolerance = typed_value(
      s,
      in_units(s, typed(asked, "tolerance")),
      false,
    )
    if !(tolerance >= 1.0e-4 && tolerance <= 10.0) {
      raise Unfit("The tolerance is from 0.0001 to 10 mm.")
    }
    let fit = @sketch.fit_within_tolerance(at, tolerance, closed)
    strays = fit.deviation
    fit.chosen
  }
  let pts = []
  for i, p in places {
    if i > 0 && size(p - places[i - 1]) < 1.0e-9 {
      raise Unfit("Two points that follow one another are in one place.")
    }
    pts.push(sk.add_point(p))
  }
  if !control {
    if closed && size(places[0] - places[places.length() - 1]) > 0.0 {
      pts.push(pts[0])
    }
    sk.add_curve(@sketch.CurveKind::spline(pts, periodic=closed)) |> ignore
    told.val = "Through \{places.length()} of the \{at.length()} points; the others are within \{(strays * 1.0e4).ceil() / 1.0e4} mm."
    return
  }
  let degree = typed_number(s, typed(asked, "degree"))
  if degree != degree.floor() || degree < 1.0 || degree > 9.0 {
    raise Unfit("The degree is a whole number from 1 to 9.")
  }
  let knots = numbers(typed(asked, "knots"))
  let weights = numbers(typed(asked, "weights"))
  if weights.iter().any(w => w != weights[0]) && degree != 2.0 {
    raise Unfit(
      "Weights that differ need degree 2: only there is the shape exact.",
    )
  }
  if knots.is_empty() && !weights.is_empty() {
    raise Unfit("Weights need the knots too.")
  }
  let nurbs : @sketch.Nurbs? = if knots.is_empty() {
    None
  } else {
    Some({ knots, weights, })
  }
  sk.add_curve(
    Spline(
      pts~,
      control=true,
      degree=degree.to_int(),
      periodic=closed,
      nurbs~,
      handles=[],
    ),
  )
  |> ignore
}
