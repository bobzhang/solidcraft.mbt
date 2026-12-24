// Tests of the equation curves. Ported from the tests of
// `crates/doc/src/sketch_equation.rs`, and from those of
// `crates/engine/src/cmd/sketch_equation_tests.rs` that change a parameter: there a
// command makes the curve, here `equation_sketch` does.

///|
fn formulas(
  x? : String,
  y : String,
  z? : String,
  start : String,
  end : String,
  tolerance~ : Double = @sketch.DEFAULT_TOLERANCE,
  range_unit~ : Bool = false,
  radians_trig~ : Bool = false,
) -> @sketch.Formulas {
  { x, y, z, start, end, tolerance, range_unit, radians_trig, }
}

///|
/// The parameter `a`, and the design's unit.
fn with_a(length : Double, unit? : Double) -> Map[String, @expr.Value] {
  let values = { "a": mm(length) }
  if unit is Some(unit) {
    values[@sketch.DESIGN_LEN] = num(unit)
  }
  values
}

///|
fn first_of(fit : @sketch.EquationFit) -> @values.Vec2 {
  fit.points[0]
}

///|
fn last_of(fit : @sketch.EquationFit) -> @values.Vec2 {
  fit.points[fit.points.length() - 1]
}

///|
fn refused_by(f : () -> Unit raise) -> String raise {
  try f() catch {
    @sketch.SketchError::Invalid(why) => why
    other => raise other
  } noraise {
    _ => fail("it was not refused")
  }
}

///|
test "a circle closes and stays within the tolerance" {
  for
    e in [
      // A curve from before plain numbers were degrees.
      formulas(x="10 * cos(t)", "10 * sin(t)", "0", "2 * pi", radians_trig=true),
      formulas(x="10 * cos(t)", "10 * sin(t)", "0", "360"),
      formulas(x="10 * cos(t rad)", "10 * sin(t rad)", "0 deg", "360 deg"),
      formulas(
        x="10 * cos(t)",
        "10 * sin(t)",
        "0 deg",
        "360 deg",
        radians_trig=true,
      ),
    ] {
    let fit = e.fit({})
    assert_true(fit.closed)
    assert_true(fit.deviation <= @sketch.DEFAULT_TOLERANCE)
    for p in fit.points {
      near(len(p), 10.0, 1.0e-9)
    }
    assert_eq(first_of(fit), last_of(fit))
  }
}

///|
test "angles at the ends of the range are radians, also in new curves" {
  let simple = formulas("x / 2", "0", "90 deg").fit({})
  assert_eq(last_of(simple), v(HALF_PI, HALF_PI / 2.0))
  // The default holds while the end itself is worked out.
  let compound = formulas("x / 2", "0", "1 + 90 deg").fit({})
  near(last_of(compound).x, deg(91.0), 1.0e-12)
}

///|
/// #19630.
test "a new curve reads sin(90) as one" {
  let fit = formulas("sin(90)", "0 mm", "10 mm").fit({})
  assert_true(!fit.points.is_empty())
  for p in fit.points {
    near(p.y, 1.0, 1.0e-12)
  }
}

///|
test "the variable hides a parameter, and parameters drive the curve" {
  let fit = formulas("amp * sin(x / 10)", "0 mm", "100 mm", radians_trig=true).fit({
      "t": mm(1000.0),
      "amp": mm(5.0),
    },
  )
  assert_true(!fit.closed)
  assert_true(len(first_of(fit)) < 1.0e-9)
  near(last_of(fit).x, 100.0, 1.0e-9)
  near(last_of(fit).y, 5.0 * @det.sin(10.0), 1.0e-9)
  assert_true(fit.points.all(p => p.y.abs() <= 5.0 + 1.0e-9))
  // `t` is the variable here, and the parameter of that name is not read.
  let fit = formulas(x="t", "t * t", "-2", "2").fit({ "t": mm(1000.0) })
  assert_true(fit.points.all(p => (p.y - p.x * p.x).abs() < 1.0e-9))
}

///|
test "a design in inches reads bare numbers in inches" {
  let values = Map([(@sketch.DESIGN_LEN, num(25.4))])
  let fit = formulas(x="t", "2", "0", "1").fit(values)
  assert_true(dist(last_of(fit), v(25.4, 50.8)) < 1.0e-9)
}

///|
test "a design in inches reads bare areas and volumes in square and cubic inches" {
  let values = with_a(25.4, unit=25.4)
  let area = formulas(x="t", "sqrt(a * a + 3)", "0", "1").fit(values)
  assert_true(dist(last_of(area), v(25.4, 50.8)) < 1.0e-9)
  let volume = formulas(x="t", "(a * a * a + 7) / (a * a)", "0", "1").fit(
    values,
  )
  assert_true(dist(last_of(volume), v(25.4, 203.2)) < 1.0e-9)
}

///|
/// #19630.
test "plain numbers are degrees in the formulas' angles, and `rad` is for radians" {
  let height = (e : @sketch.Formulas, want : Double) => {
    for p in e.fit({}).points {
      near(p.y, want, 1.0e-9)
    }
  }
  height(formulas("cos(0.5)", "0 mm", "10 mm"), @det.cos(deg(0.5)))
  height(formulas("cos(0.5 rad)", "0 mm", "10 mm"), @det.cos(0.5))
  height(
    formulas("cos(0.5)", "0 mm", "10 mm", radians_trig=true),
    @det.cos(0.5),
  )
}

///|
test "there are more points where the tolerance is tighter" {
  let spiral = (tolerance : Double) => {
    formulas(
      x="t * cos(t)",
      "t * sin(t)",
      "0",
      "6 * pi",
      tolerance~,
      radians_trig=true,
    ).fit({})
  }
  let loose = spiral(0.1)
  let tight = spiral(0.005)
  assert_true(tight.points.length() > loose.points.length())
  assert_true(tight.deviation <= 0.005 && loose.deviation <= 0.1)
}

///|
/// #10404: a wave in step with the samples was taken for a flat line through its zeros.
/// Each is drawn as it is, measured densely, or refused as too fine.
test "a wave in step with the samples is not drawn flat" {
  let mut drawn = 0
  for
    wave in [
      ("sin(64 * 180 * x)", 0.0001),
      ("sin(64 * 180 * x)", 0.01),
      ("sin(64 * 180 * x)", 0.1),
      ("sin(32 * 180 * x)", 0.1),
      ("0.01 * sin(64 * 180 * x)", 0.001),
      ("sin(800 * 180 * x)", 0.01),
      ("sin(2048 * 180 * x)", 0.0001),
      ("sin(63 * 180 * x)", 0.01),
      ("sin(96 * 180 * x)", 0.01),
      ("sin(799 * 180 * x)", 0.01),
    ] {
    let (y, tolerance) = wave
    let fit = formulas(y, "0", "1", tolerance~).fit({}) catch { _ => continue }
    drawn += 1
    let pieces = @sketch.fit_beziers_mode(fit.points, fit.closed)
    let mut far = 0.0
    for k in 0..<=5000 {
      let at = k.to_double() / 5000.0
      let height = @expr.eval_with(y, _ => num(at)).to_kind(Length)
      // The piece under the place and its neighbours can only be further than the spline.
      let n = pieces.length()
      let under = @cmp.minimum((at * n.to_double()).to_int(), n - 1)
      let mut near = @double.infinity
      for i in @cmp.maximum(under - 1, 0)..<@cmp.minimum(under + 2, n) {
        let d = @sketch.bezier_distance(pieces[i], v(at, height))
        if d < near {
          near = d
        }
      }
      if near > far {
        far = near
      }
    }
    assert_true(far <= 2.0 * tolerance)
  }
  assert_eq(drawn, 3)
}

///|
test "hostile formulas and ranges are refused" {
  let long = "t + ".repeat(400) + "t"
  for
    e in [
      formulas(x="t", "sqrt(t)", "-1", "1"),
      formulas(x="t", "1 / t", "-1", "1"),
      formulas(x="t", "t", "0", "0"),
      formulas(x="t", "t", "0", "1e300"),
      formulas(x="t", "t", "0", "nan"),
      formulas(x="t", "t", "0", "(2 mm)^3"),
      formulas(x="t", "t", "2 mm * 2 mm", "9"),
      formulas(x="t * 1 deg", "t", "0", "1"),
      formulas(x="1e300 * t", "t", "0", "1"),
      formulas(x="5", "5", "0", "1"),
      formulas(x="", "t", "0", "1"),
      formulas(x="t", "t", "0", "1", tolerance=@double.not_a_number),
      formulas(x="t", "t", "0", "1", tolerance=0.0),
      formulas(x="t", "unknown_name * t", "0", "1"),
      formulas(x="t", "sin(1e5 * t)", "0", "1000", tolerance=1.0e-4),
      formulas(x=long, "t", "0", "1"),
    ] {
    refused_by(() => e.fit({}) |> ignore) |> ignore
  }
}

///|
test "a refusal says where and why" {
  let why = (e : @sketch.Formulas) => refused_by(() => e.fit({}) |> ignore)
  assert_eq(why(formulas(x="t", "", "0", "1")), "y(t) is empty")
  assert_eq(why(formulas("  ", "0", "1")), "y(x) is empty")
  assert_eq(
    why(formulas("x" + " + x".repeat(400), "0", "1")),
    "y(x) is longer than 1024 characters",
  )
  assert_eq(
    why(formulas("x", "0", "1", tolerance=11.0)),
    "the tolerance must be from 0.0001 mm to 10 mm",
  )
  assert_eq(
    why(formulas("x", "b", "1")),
    "expression: start: expression: unknown parameter `b`",
  )
  assert_eq(
    why(formulas("x", "2", "2")),
    "the start and the end of the range must differ",
  )
  assert_eq(why(formulas("x", "0", "2e6")), "the range is wider than 1000000")
  assert_eq(
    why(formulas(x="t", "b * t", "0.5", "1")),
    "expression: at t = 0.5: expression: y: expression: unknown parameter `b`",
  )
  assert_eq(
    why(formulas("1e9", "0", "1")),
    "expression: at x = 0: expression: y: expression: the curve goes out of range",
  )
  assert_eq(
    why(formulas(x="5", "5", "0", "1")),
    "the formulas give the same point all along the range",
  )
  // Every count of points is asked for by whoever has a curve.
  for count in [-1, 0, 1, 501, 2147483647] {
    assert_eq(
      refused_by(() => formulas("x", "0", "1").sample({}, count) |> ignore),
      "an equation curve takes 2 to 500 points",
    )
  }
}

///|
/// #9333: y = a² / (4 t), where t is a length. The curve is the same in millimetres
/// whatever the design's unit.
test "a variable in its range's unit gives the exact parabola in any unit" {
  for values in [with_a(10.0), with_a(10.0, unit=25.4)] {
    let fit = formulas(x="t", "a ^ 2 / (4 * t)", "a", "3 * a", range_unit=true).fit(
      values,
    )
    assert_true(dist(first_of(fit), v(10.0, 2.5)) < 1.0e-9)
    assert_true(dist(last_of(fit), v(30.0, 100.0 / 120.0)) < 1.0e-9)
    for p in fit.points {
      near(p.y, 100.0 / (4.0 * p.x), 1.0e-9)
      assert_true(p.x >= 10.0 - 1.0e-9 && p.x <= 30.0 + 1.0e-9)
    }
    assert_true(fit.deviation <= @sketch.DEFAULT_TOLERANCE)
  }
}

///|
test "the explicit form and bare numbers follow the design's unit" {
  let fit = formulas("x + 1", "0", "a", range_unit=true).fit(
    with_a(25.4, unit=25.4),
  )
  assert_true(dist(first_of(fit), v(0.0, 25.4)) < 1.0e-9)
  assert_true(dist(last_of(fit), v(25.4, 50.8)) < 1.0e-9)
}

///|
/// #9333.
test "a range gives its unit only from lengths and plain numbers beside them" {
  for design in [(with_a(100.0), 1.0), (with_a(100.0, unit=25.4), 25.4)] {
    let (values, unit) = design
    let up = formulas(x="t", "t / 2", "1", "a", range_unit=true).fit(values)
    assert_true(dist(first_of(up), v(unit, unit / 2.0)) < 1.0e-9)
    assert_true(dist(last_of(up), v(100.0, 50.0)) < 1.0e-9)
    let down = formulas(x="t", "t / 2", "a", "1", range_unit=true).fit(values)
    assert_true(dist(first_of(down), v(100.0, 50.0)) < 1.0e-9)
    assert_true(dist(last_of(down), v(unit, unit / 2.0)) < 1.0e-9)
  }
  let values = with_a(10.0)
  for
    ends in [
      ("a", "90 deg"),
      ("90 deg", "a"),
      ("0 deg", "90 deg"),
      ("0", "90 deg"),
      ("90 deg", "0"),
      ("0", "1"),
    ] {
    let e = formulas(x="t", "t", ends.0, ends.1, range_unit=true)
    assert_eq(
      refused_by(() => e.fit(values) |> ignore),
      "with the variable in its range's unit, start and end must both be lengths, or one a length and the other a plain number",
    )
  }
  // Without it, the same range has plain numbers.
  formulas(x="t", "t", "a", "90 deg").fit(values) |> ignore
}

///|
/// #9333.
test "without its range's unit the variable stays a plain number" {
  let values = with_a(10.0)
  let plain = formulas(x="t", "t * t / 20", "0 mm", "40 mm").fit(values)
  assert_true(dist(last_of(plain), v(40.0, 80.0)) < 1.0e-9)
  let e = formulas(x="t", "a ^ 2 / (4 * t)", "a", "3 * a")
  assert_true(refused_by(() => e.fit(values) |> ignore).contains("an area"))
  // With it, the first is a length squared.
  let e = formulas(x="t", "t * t / 20", "0 mm", "40 mm", range_unit=true)
  refused_by(() => e.fit(values) |> ignore) |> ignore
}

///|
test "hostile formulas with the variable in its range's unit are refused" {
  let values = with_a(10.0, unit=25.4)
  for
    e in [
      ("t", "a ^ 2 / (4 * t)", "0", "a"),
      ("t", "sqrt(t)", "a", "3 * a"),
      ("t", "t ^ 1000", "a", "3 * a"),
      ("t", "t", "a", "a"),
      ("t", "t", "0", "1e300 mm"),
      ("t", "t", "a", "1e308 in"),
      ("t", "t", "a", "nan"),
      ("t", "t", "a * a", "3 * a"),
      ("1e300 * t", "t", "a", "3 * a"),
      ("sin(t)", "t", "a", "3 * a"),
      ("t", "unknown_name * t", "a", "3 * a"),
    ] {
    let e = formulas(x=e.0, e.1, e.2, e.3, range_unit=true)
    refused_by(() => e.fit(values) |> ignore) |> ignore
  }
}

///|
/// #12662: a helix.
test "a 3D curve follows its formulas within the tolerance" {
  let fit = formulas(
    x="10 * cos(t)",
    "10 * sin(t)",
    z="t / 2",
    "0",
    "4 * pi",
    radians_trig=true,
  ).fit3({})
  assert_true(!fit.closed)
  assert_true(fit.deviation <= @sketch.DEFAULT_TOLERANCE)
  for p in fit.points {
    near(len(v(p.x, p.y)), 10.0, 1.0e-9)
    near(p.x, 10.0 * @det.cos(2.0 * p.z), 1.0e-9)
    near(p.y, 10.0 * @det.sin(2.0 * p.z), 1.0e-9)
  }
  let first = fit.points[0]
  near(first.x, 10.0, 1.0e-9)
  near(first.y, 0.0, 1.0e-9)
  near(first.z, 0.0, 1.0e-9)
  near(fit.points[fit.points.length() - 1].z, 2.0 * PI, 1.0e-9)
}

///|
test "a 3D curve that ends where it starts closes" {
  let fit = formulas(
    x="12 * cos(t)",
    "12 * sin(t)",
    z="5",
    "0",
    "2 * pi",
    radians_trig=true,
  ).fit3({})
  assert_true(fit.closed)
  assert_eq(fit.points[0], fit.points[fit.points.length() - 1])
  assert_true(fit.deviation <= @sketch.DEFAULT_TOLERANCE)
  assert_true(fit.points.all(p => (p.z - 5.0).abs() < 1.0e-9))
}

///|
test "the explicit form takes no z" {
  let e = formulas("x / 2", z="x", "0", "10")
  assert_eq(
    refused_by(() => e.check()),
    "an explicit curve y = f(x) is a plane curve: leave out `z`",
  )
  refused_by(() => e.fit3({}) |> ignore) |> ignore
  let e = formulas(x="t", "t", "0", "1")
  assert_eq(
    refused_by(() => e.sample3({}, 9) |> ignore),
    "a 3D equation curve takes a z(t) formula",
  )
}

///|
test "hostile 3D formulas and ranges are refused" {
  let long = "t + ".repeat(400) + "t"
  for
    e in [
      ("t", "t", "sqrt(t)", "-1", "1"),
      ("t", "t", "1 / t", "-1", "1"),
      ("t", "t", "t", "0", "0"),
      ("t", "t", "t", "0", "1e300"),
      ("t", "t", "t", "0", "nan"),
      ("t", "t", "1e300 * t", "0", "1"),
      ("5", "5", "5", "0", "1"),
      ("t", "sin(1e5 * t)", "t", "0", "1000"),
      ("t", "t", long, "0", "1"),
    ] {
    let e = formulas(x=e.0, e.1, z=e.2, e.3, e.4)
    refused_by(() => e.fit3({}) |> ignore) |> ignore
  }
}

///|
/// The formulas as a design saves them.
fn equation_json(curve : String, e : @sketch.Formulas) -> Json {
  let fields : Map[String, Json] = {
    "curve": Json::string(curve),
    "y": Json::string(e.y),
    "start": Json::string(e.start),
    "end": Json::string(e.end),
    "tolerance": Json::number(e.tolerance),
  }
  if e.x is Some(x) {
    fields["x"] = Json::string(x)
  }
  if e.z is Some(z) {
    fields["z"] = Json::string(z)
  }
  if e.range_unit {
    fields["variable_unit"] = "range"
  }
  if e.radians_trig {
    fields["radians_trig"] = true
    Json::object(fields)
  } else {
    { "degrees": Json::object(fields) }
  }
}

///|
/// A sketch with the curve of these formulas, `c1`, as the command makes it, or the 3D
/// curve `w1`. Every point of the plane curve is its own.
fn equation_sketch(
  e : @sketch.Formulas,
  values : Map[String, @expr.Value],
) -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  if e.z is Some(_) {
    let fit = e.fit3(values)
    let json = saved(sk)
    let points = Json::array(fit.points.map(p => p.to_json()))
    set_field(json, "wires", [
      { "id": "w1", "pts": points, "space": "component", "fit": points },
    ])
    set_field(json, "equations", [equation_json("w1", e)])
    return @sketch.Sketch::from_json(json)
  }
  let fit = e.fit(values)
  let pts = []
  for i, p in fit.points {
    if fit.closed && i == fit.points.length() - 1 {
      pts.push(pts[0])
    } else {
      let point = sk.add_point(p)
      sk.points[point].fixed = true
      pts.push(point)
    }
  }
  sk.add_curve(
    Spline(pts~, control=false, degree=3, periodic=fit.closed, nurbs=None, handles=[]),
    id="c1",
  )
  |> ignore
  let json = saved(sk)
  set_field(json, "equations", [equation_json("c1", e)])
  @sketch.Sketch::from_json(json)
}

///|
fn curve_points(sk : @sketch.Sketch) -> Array[@values.Vec2] {
  guard! sk.curves[0].kind is Spline(pts~, ..)
  pts.map(p => sk.points[p].pos)
}

///|
/// The points of the 3D curve in this field.
fn wire_points(sk : @sketch.Sketch, name : String) -> Array[@values.Vec3] raise {
  items(items(saved(sk), "wires")[0], name).map(p => @json.from_json(p))
}

///|
test "a wave follows its parameter" {
  let e = formulas("h + 5 * sin(360 * x / 100)", "0", "100 mm")
  let sk = equation_sketch(e, { "h": mm(10.0) })
  assert_eq(sk.equations[0].formulas(), e)
  let before = curve_points(sk)
  // The values it was made with leave it as it is.
  let same = sk.copy()
  same.apply_values({ "h": mm(10.0) })
  assert_true(same == sk)
  // A line from its end follows with it.
  guard! sk.curves[0].kind is Spline(pts~, ..)
  let foot = sk.add_point(v(100.0, 0.0))
  sk.points[foot].fixed = true
  let side = sk.add_line_pts(pts[pts.length() - 1], foot)
  assert_true(follow(sk, { "h": mm(20.0) }))
  let after = curve_points(sk)
  assert_eq(before.length(), after.length())
  for i, p in before {
    near(p.y, 10.0 + 5.0 * @det.sin(2.0 * PI * p.x / 100.0), 1.0e-9)
    near(after[i].y - p.y, 10.0, 1.0e-9)
    near(after[i].x, p.x, 1.0e-9)
  }
  guard! sk.curves[side].kind is Line(a~, b~)
  near(dist(sk.points[a].pos, sk.points[b].pos), 20.0, 1.0e-9)
  assert_true(pts.all(p => sk.points[p].fixed))
  // A rename reaches the formula, and a design saved and opened follows it.
  assert_eq(sk.rename_parameter("h", "height"), 1)
  let sk = @sketch.Sketch::from_json(saved(sk))
  assert_eq(sk.equations[0].formulas().y, "height + 5 * sin(360 * x / 100)")
  sk.apply_values({ "height": mm(10.0) })
  for i, p in curve_points(sk) {
    near(p.y, before[i].y, 1.0e-9)
  }
  assert_true(sk.unfollowed().is_empty())
}

///|
test "a closed curve follows its parameter and stays closed" {
  let e = formulas(x="r * cos(t)", "r * sin(t)", "0", "360")
  let sk = equation_sketch(e, { "r": mm(20.0) })
  sk.apply_values({ "r": mm(30.0) })
  guard! sk.curves[0].kind is Spline(pts~, periodic=true, ..)
  assert_eq(pts[0], pts[pts.length() - 1])
  for p in curve_points(sk) {
    near(len(p), 30.0, 1.0e-9)
  }
}

///|
test "a curve its parameters break is an error that changes nothing" {
  for z in [None, Some("sqrt(k / 1 mm - t)")] {
    let e = if z is Some(z) {
      formulas(x="t", "0", z~, "0", "0.5")
    } else {
      formulas(x="t", "sqrt(k / 1 mm - t)", "0", "0.5")
    }
    let sk = equation_sketch(e, { "k": mm(1.0) })
    let before = sk.copy()
    let why = refused_by(() => sk.apply_values({ "k": mm(0.25) }))
    assert_true(
      why.has_prefix("expression: equation curve \{sk.equations[0].curve}: "),
    )
    assert_true(sk == before)
    sk.apply_values({ "k": mm(1.0) })
  }
}

///|
test "an angle parameter at the end of the range is in radians" {
  let e = formulas(x="t", "sqrt(limit / (1 rad) - t)^2", "0", "limit")
  let sk = equation_sketch(e, { "limit": @expr.Value::angle(deg(29.0)) })
  sk.apply_values({ "limit": @expr.Value::angle(deg(30.0)) })
  let points = curve_points(sk)
  let end = points[points.length() - 1]
  near(end.x, PI / 6.0, 1.0e-12)
  assert_eq(end.y, 0.0)
}

///|
/// #9333.
test "a variable in its range's unit follows the parameter and the design's unit" {
  let e = formulas(x="t", "a ^ 2 / (4 * t)", "a", "3 * a", range_unit=true)
  let sk = equation_sketch(e, with_a(10.0))
  let parabola = (a : Double) => {
    let points = curve_points(sk)
    assert_true(dist(points[0], v(a, a / 4.0)) < 1.0e-9)
    let last = points[points.length() - 1]
    assert_true(dist(last, v(3.0 * a, a / 12.0)) < 1.0e-9)
    assert_true(points.all(p => (p.y - a * a / (4.0 * p.x)).abs() < 1.0e-9))
  }
  parabola(10.0)
  sk.apply_values(with_a(20.0))
  parabola(20.0)
  sk.apply_values(with_a(20.0, unit=25.4))
  parabola(20.0)
  sk.apply_values(with_a(50.8, unit=25.4))
  parabola(50.8)
  // A plain end is in the design's unit, so it moves when the unit does.
  let e = formulas(x="t", "t / 2", "1", "a", range_unit=true)
  let sk = equation_sketch(e, with_a(100.0))
  assert_true(dist(curve_points(sk)[0], v(1.0, 0.5)) < 1.0e-9)
  sk.apply_values(with_a(100.0, unit=25.4))
  let points = curve_points(sk)
  assert_true(dist(points[0], v(25.4, 12.7)) < 1.0e-9)
  assert_true(dist(points[points.length() - 1], v(100.0, 50.0)) < 1.0e-9)
}

///|
test "hostile saved formulas are an error" {
  let e = formulas(x="t", "a ^ 2 / (4 * t)", "a", "3 * a", range_unit=true)
  let good = saved(equation_sketch(e, with_a(10.0)))
  let changed = (name : String, to : Json) => {
    let json = copied(good)
    set_field(field(items(json, "equations")[0], "degrees"), name, to)
    let sk = @sketch.Sketch::from_json(json)
    refused_by(() => sk.apply_values(with_a(10.0)))
  }
  assert_true(changed("end", "90 deg").contains("must both be lengths"))
  assert_eq(
    changed("variable_unit", "furlong"),
    "equation curve c1.variable_unit: unknown variant `furlong`",
  )
  assert_eq(
    changed("tolerance", null),
    "equation curve c1.tolerance: expected a number",
  )
  assert_eq(changed("x", 5), "equation curve c1.x: expected a string")
}

///|
test "a curve keeps the angles it was saved with" {
  let old = formulas(x="t", "sin(90)", "0", "10", radians_trig=true)
  let sk = equation_sketch(old, {})
  // As the original leaves stale points in the file.
  for p in sk.points {
    p.pos = v(p.pos.x, 0.0)
  }
  sk.apply_values({})
  assert_true(curve_points(sk).all(p => p.y == @det.sin(90.0)))
  // An older file has no mark.
  let json = saved(sk)
  drop_field(items(json, "equations")[0], "radians_trig") |> ignore
  let sk = @sketch.Sketch::from_json(json)
  sk.apply_values({})
  assert_true(curve_points(sk).all(p => p.y == @det.sin(90.0)))
  let new = equation_sketch(formulas(x="t", "sin(90)", "0", "10"), {})
  new.apply_values({})
  assert_true(curve_points(new).all(p => (p.y - 1.0).abs() < 1.0e-12))
}

///|
/// #12662.
test "a 3D curve follows its parameter" {
  let e = formulas(x="t", "0", z="h + t * t / 10", "0", "10")
  let sk = equation_sketch(e, { "h": mm(5.0) })
  let before = wire_points(sk, "fit")
  assert_true(before.length() >= 9)
  assert_true(follow(sk, { "h": mm(15.0) }))
  let after = wire_points(sk, "fit")
  assert_eq(before.length(), after.length())
  for i, p in before {
    near(p.z, 5.0 + p.x * p.x / 10.0, 1.0e-9)
    near(after[i].z - p.z, 10.0, 1.0e-9)
    near(after[i].x, p.x, 1.0e-9)
    near(after[i].y, 0.0, 1.0e-9)
  }
  // Its polyline has 24 steps from each point to the next, and is close to the curve.
  let pts = wire_points(sk, "pts")
  assert_eq(pts.length(), 24 * (after.length() - 1) + 1)
  for i, p in after {
    let q = pts[24 * i]
    near(q.x, p.x, 1.0e-9)
    near(q.z, p.z, 1.0e-9)
  }
  for p in pts {
    near(p.z, 15.0 + p.x * p.x / 10.0, 0.02)
  }
  assert_eq(sk.rename_parameter("h", "height"), 1)
  let sk = @sketch.Sketch::from_json(saved(sk))
  assert_eq(sk.equations[0].formulas().z, Some("height + t * t / 10"))
  sk.apply_values({ "height": mm(15.0) })
  assert_eq(wire_points(sk, "fit"), after)
}

///|
test "a 3D curve closes when its points now do" {
  let e = formulas(x="12 * cos(t)", "12 * sin(t)", z="5", "0", "turn")
  let sk = equation_sketch(e, { "turn": num(180.0) })
  let count = wire_points(sk, "fit").length()
  // An arc of three points is not one any more.
  let json = saved(sk)
  set_field(items(json, "wires")[0], "arc", {})
  let sk = @sketch.Sketch::from_json(json)
  sk.apply_values({ "turn": num(360.0) })
  let fit = wire_points(sk, "fit")
  assert_eq(fit.length(), count)
  assert_eq(fit[0], fit[count - 1])
  assert_true(field(items(saved(sk), "wires")[0], "arc") is Null)
  // The closed spline leaves its first point as it comes back to it: evenly.
  let pts = wire_points(sk, "pts")
  let n = pts.length()
  near(pts[1].x, pts[n - 2].x, 1.0e-9)
  near(pts[1].y, -pts[n - 2].y, 1.0e-9)
}

///|
test "an equation whose curve is gone or another kind is left alone" {
  let e = formulas("x * a / 1 mm", "0", "1")
  let json = saved(equation_sketch(e, with_a(2.0)))
  let left = (equation : Json) => {
    let json = copied(json)
    set_field(json, "equations", [equation])
    let sk = @sketch.Sketch::from_json(json)
    let before = sk.copy()
    sk.apply_values(with_a(5.0))
    assert_true(sk == before)
  }
  left(equation_json("gone", e))
  // The formulas say a 3D curve, and there is only the plane one.
  left(equation_json("c1", { ..e, x: Some("t"), z: Some("t"), }))
  // The other way round, and a 3D curve that a link makes.
  let e3 = formulas(x="t", "0", z="a", "0", "10")
  let json = saved(equation_sketch(e3, with_a(2.0)))
  let sk = @sketch.Sketch::from_json(json)
  set_field(json, "equations", [equation_json("w1", { ..e3, z: None, })])
  let plane = @sketch.Sketch::from_json(json)
  let before = plane.copy()
  plane.apply_values(with_a(5.0))
  assert_true(plane == before)
  sk.apply_values(with_a(5.0))
  assert_true(wire_points(sk, "fit").all(p => p.z == 5.0))
  // One without points to draw it through can't follow.
  set_field(json, "equations", [equation_json("w1", e3)])
  drop_field(items(json, "wires")[0], "fit") |> ignore
  let bare = @sketch.Sketch::from_json(json)
  assert_eq(
    refused_by(() => bare.apply_values(with_a(5.0))),
    "expression: equation curve w1: an equation curve takes 2 to 500 points",
  )
}
