// Sketches that follow the design's parameters. Ported from
// `crates/engine/tests/unit/cmd/sketch_point_expr_tests.rs`, the tests of expressions and
// rows in `crates/engine/src/cmd/sketch_pattern_tests.rs`,
// `crates/engine/src/tests/spline_corner_side_saved.rs` and the sketch part of
// `crates/doc/src/prune_params_tests.rs`: around a sketch alone, with the values of its
// parameters, instead of a design in a session. Commands that read what is typed, undo and
// the solids made from the sketches are left out.

///|
fn mm(x : Double) -> @expr.Value {
  @expr.Value::length(x)
}

///|
fn num(x : Double) -> @expr.Value {
  @expr.Value::num(x)
}

///|
/// The values of parameters written as in a design: name, expression and unit.
fn params(
  all : Array[(String, String, String)],
) -> Map[String, @expr.Value] raise {
  let (values, errors) = @expr.eval_params(
    all.map(p => { name: p.0, expr: p.1, unit: p.2, }),
    1.0,
  )
  assert_true(errors.is_empty(), msg=@debug.to_string(errors))
  values
}

///|
/// A point placed by expressions; its index.
fn placed(
  sk : @sketch.Sketch,
  id : String,
  x? : String,
  y? : String,
  pos~ : @values.Vec2 = v(0.0, 0.0),
) -> Int32 raise {
  let i = sk.add_point(pos, id~)
  sk.points[i].exprs = Some({ x, y, })
  i
}

///|
/// What the sketch refuses the values with. It must be as it was.
fn not_applied(
  sk : @sketch.Sketch,
  values : Map[String, @expr.Value],
) -> String raise {
  let before = sk.copy()
  let text = sk.save()
  let why = try sk.apply_values(values) catch {
    Invalid(why) => why
    e => fail("another error: \{@debug.to_string(e)}")
  } noraise {
    _ => fail("the values were taken")
  }
  assert_true(sk == before, msg="changed by a refusal: \{why}")
  assert_eq(sk.save(), text)
  why
}

///|
/// Take the values and solve, from the sketch as it is. Whether it solves with no part of
/// it turned over.
fn follow(sk : @sketch.Sketch, values : Map[String, @expr.Value]) -> Bool raise {
  let design : @sketch.DesignParameters = {
    defs: [],
    driven: [],
    length_unit: 1.0,
  }
  sk
  .follow_parameters(values, design, sk.driving_values(), moved_from=sk.copy())
  .keeps_orientation()
}

///|
fn followed(
  sk : @sketch.Sketch,
  values : Map[String, @expr.Value],
) -> Unit raise {
  assert_true(follow(sk, values), msg="it does not solve, or turns over")
}

///|
test "a point expression reads another point's coordinate" {
  let sk = @sketch.Sketch::new()
  let base = placed(sk, "base", x="W")
  let derived = placed(sk, "derived", x="base.x + 10 mm", y="base.y")
  followed(sk, { "W": mm(40.0) })
  assert_eq(at(sk, base), v(40.0, 0.0))
  assert_eq(at(sk, derived), v(50.0, 0.0))
  let sk = reopened(sk)
  followed(sk, { "W": mm(70.0) })
  assert_eq(at(sk, base), v(70.0, 0.0))
  assert_eq(at(sk, derived), v(80.0, 0.0))
  assert_eq(sk.parameters_read(), ["W"])
}

///|
test "a point reads a point that reads another one, in any order" {
  let sk = @sketch.Sketch::new()
  // `c` is listed before `b`, which it reads.
  let c = placed(sk, "c", x="b.x - 5 mm", y="b.y + 5 mm")
  let b = placed(sk, "b", x="a.x + 5 mm", y="a.y - 5 mm")
  sk.add_point(v(10.0, 20.0), id="a") |> ignore
  sk.apply_values(Map([]))
  assert_eq(at(sk, b), v(15.0, 15.0))
  assert_eq(at(sk, c), v(10.0, 20.0))
  // Only the placed points are fixed.
  assert_eq(sk.points.map(p => p.fixed), [true, true, true, false])
}

///|
test "a point reads the end of a curve by its role" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(23.0, 0.0), id="a")
  let b = sk.add_point(v(20.0, 3.0), id="b")
  let arc = sk.add_arc(v(20.0, 0.0), at(sk, a), at(sk, b), a~, b~, id="a1")
  let p = placed(sk, "p", x="a1.start.x + a1.center.x", y="2 * a1.end.y")
  sk.apply_values(Map([]))
  assert_eq(at(sk, p), v(43.0, 6.0))
  // An arc drawn clockwise has its ends the other way round.
  sk.curves[arc].reversed = true
  sk.apply_values(Map([]))
  assert_eq(at(sk, p), v(40.0, 0.0))
}

///|
test "a point expression that names no point is refused" {
  for
    entry in [
      ("nope.x", "unknown sketch point `nope`"),
      // Only `x` and `y` make it a point's coordinate.
      ("a.z", "unknown parameter `a.z`"),
      ("a.start.x", "unknown sketch point `a.start`"),
    ] {
    let (e, why) = entry
    let sk = @sketch.Sketch::new()
    sk.add_point(v(10.0, 0.0), id="a") |> ignore
    let p = placed(sk, "p", x=e)
    assert_eq(
      not_applied(sk, Map([])),
      "expression: point p X: expression: \{why}",
    )
    sk.points[p].exprs = Some({ x: Some("a.x"), y: Some(e), })
    assert_eq(
      not_applied(sk, Map([])),
      "expression: point p Y: expression: \{why}",
    )
  }
}

///|
test "points reading each other are refused" {
  let sk = @sketch.Sketch::new()
  placed(sk, "first", x="a.x + W") |> ignore
  placed(sk, "a", x="b.x", pos=v(10.0, 0.0)) |> ignore
  placed(sk, "b", y="c.y", pos=v(20.0, 0.0)) |> ignore
  let c = placed(sk, "c", x="1", y="a.x")
  assert_eq(
    not_applied(sk, { "W": mm(1.0) }),
    "expression: circular reference: a → b → c → a",
  )
  // The same names without a cycle.
  sk.points[c].exprs = Some({ x: Some("1"), y: Some("2"), })
  sk.apply_values({ "W": mm(1.0) })
  assert_eq(at(sk, 1), v(21.0, 0.0))
  // A point that reads itself.
  sk.points[c].exprs = Some({ x: Some("c.y"), y: None, })
  assert_eq(
    not_applied(sk, { "W": mm(1.0) }),
    "expression: circular reference: c → c",
  )
}

///|
test "a long chain of points is worked out from its far end" {
  let sk = @sketch.Sketch::new()
  let n = 5000
  for i in 1..<n {
    placed(sk, "q\{i}", x="q\{i + 1}.x + 1") |> ignore
  }
  placed(sk, "q\{n}", x="W") |> ignore
  sk.apply_values({ "W": mm(3.0) })
  assert_eq(at(sk, 1), v(3.0 + (n - 1).to_double(), 0.0))
}

///|
test "an outline through points typed as expressions follows its parameters" {
  let sk = @sketch.Sketch::new()
  let corners = [
    placed(sk, "a", x="0", y="0"),
    placed(sk, "b", x="W", y="0"),
    placed(sk, "c", x="W", y="H / 2 + H / 2"),
    placed(sk, "d", x="0", y="H"),
  ]
  for i in 0..<4 {
    sk.add_line_pts(corners[i], corners[(i + 1) % 4]) |> ignore
  }
  let area = (sk : @sketch.Sketch) => {
    let (a, c) = (at(sk, corners[0]), at(sk, corners[2]))
    (c.x - a.x) * (c.y - a.y)
  }
  followed(sk, params([("W", "40 mm", "mm"), ("H", "30 mm", "mm")]))
  assert_eq(area(sk), 1200.0)
  followed(sk, params([("W", "70 mm", "mm"), ("H", "2 in", "mm")]))
  near(area(sk), 70.0 * 50.8, 1.0e-6)
  assert_eq(sk.parameters_read(), ["W", "H"])
}

///|
test "a placed point is fixed and renamed with its parameters" {
  let sk = @sketch.Sketch::new()
  let c = placed(sk, "c", x="W / 2", y="H / 3")
  let hole = sk.add_circle(v(0.0, 5.0), 2.0, id="hole")
  guard! sk.curves[hole].kind is Circle(c=middle, ..)
  sk.points[middle].exprs = Some({ x: Some("W / 4"), y: None, })
  let free = sk.add_point(v(5.0, 6.0), id="free")
  followed(sk, { "W": mm(60.0), "H": mm(30.0) })
  assert_eq(at(sk, c), v(30.0, 10.0))
  assert_true(sk.points[c].fixed && !sk.points[free].fixed)
  followed(sk, { "W": mm(100.0), "H": mm(30.0) })
  assert_eq(at(sk, c), v(50.0, 10.0))
  // The coordinate without an expression keeps its number.
  assert_eq(center(sk, hole), v(25.0, 5.0))
  assert_eq(sk.parameters_read(), ["W", "H"])
  assert_eq(sk.rename_parameter("W", "width"), 2)
  assert_eq(
    sk.points[c].exprs,
    Some({ x: Some("width / 2"), y: Some("H / 3"), }),
  )
  assert_eq(sk.parameters_read(), ["width", "H"])
  followed(sk, { "width": mm(80.0), "H": mm(30.0) })
  assert_eq(at(sk, c), v(40.0, 10.0))
}

///|
test "a point expression that cannot be worked out is refused" {
  let values = { "turn": @expr.Value::angle(0.5), "W": mm(40.0), "n": num(2.0) }
  for
    entry in [
      ("nope", "unknown parameter `nope`"),
      ("turn", "expected a length, got an angle"),
      ("", "empty expression"),
      ("1 / 0", ""),
      ("1e300 * 1e300", ""),
      ("W * 1e300 * 1e300", ""),
      ("W *", ""),
    ] {
    let (e, why) = entry
    let sk = @sketch.Sketch::new()
    placed(sk, "before", x="W") |> ignore
    placed(sk, "p", x="n", y=e) |> ignore
    let said = not_applied(sk, values)
    assert_true(
      said.has_prefix("expression: point p Y: expression: \{why}"),
      msg=said,
    )
  }
}

///|
test "a point its parameters put out of range is refused" {
  let sk = @sketch.Sketch::new()
  placed(sk, "before", x="W / 1e6") |> ignore
  let c = placed(sk, "c", x="W")
  for x in [1.0e12, -1.0e12, 1.0e9] {
    assert_eq(not_applied(sk, { "W": mm(x) }), "point c is placed out of range")
  }
  followed(sk, { "W": mm(50.0) })
  assert_eq(at(sk, c), v(50.0, 0.0))
}

///|
test "a bare number beside a length is in the design's unit" {
  let sk = @sketch.Sketch::new()
  let p = placed(sk, "p", x="W + 1", y="n")
  let q = placed(sk, "q", x="1", y="1 cm")
  let values = { "W": mm(10.0), "n": num(2.0) }
  sk.apply_values(values)
  assert_eq(at(sk, p), v(11.0, 2.0))
  assert_eq(at(sk, q), v(1.0, 10.0))
  values[@sketch.DESIGN_LEN] = num(25.4)
  sk.apply_values(values)
  assert_eq(at(sk, p), v(35.4, 50.8))
  // A number alone is in millimetres: the unit is written in when it is typed.
  assert_eq(at(sk, q), v(1.0, 10.0))
  assert_eq(sk.parameters_read(), ["W", "n"])
}

///|
/// A line from a placed point, tangent to an arc at the end they share: moved by its
/// parameters, the line stays on the side it was drawn on, or it is said that it can't.
test "a tangent from a placed point keeps the side it was drawn on" {
  let r = 7.5
  let e0 = v(30.0, -12.0)
  let a = angle(e0) + @det.acos(r / len(e0))
  let on_arc = (t : Double) => v(r * @det.cos(t), r * @det.sin(t))
  let sk = @sketch.Sketch::new()
  let e = placed(sk, "e", x="ex", y="ey", pos=e0)
  let o = sk.add_point(v(0.0, 0.0), id="o")
  sk.add_constraint(Fix(p=o)) |> ignore
  let q = sk.add_point(on_arc(a + 1.2), id="q")
  sk.add_constraint(Fix(p=q)) |> ignore
  let round = sk.add_arc(v(0.0, 0.0), on_arc(a), on_arc(a + 1.2), id="round")
  guard! sk.curves[round].kind is Arc(c~, a=start, b=end)
  sk.add_constraint(Coincident(p=c, q=o)) |> ignore
  sk.add_constraint(Coincident(p=end, q~)) |> ignore
  let flank = sk.add_line_pts(e, start, id="flank")
  sk.add_constraint(Tangent(a=flank, b=round)) |> ignore
  let side = (sk : @sketch.Sketch) => {
    let (e, t) = (at(sk, e), at(sk, start))
    (e.x * t.y - e.y * t.x > 0.0, (len(t) - r).abs() < 1.0e-6)
  }
  let at_mm = (x : Double, y : Double) => { "ex": mm(x), "ey": mm(y) }
  followed(sk, at_mm(30.0, -12.0))
  assert_eq(side(sk), (true, true))
  let drawn = sk
  for
    to in [
      (12.0, -25.0),
      (-20.0, -18.0),
      (-28.0, 5.0),
      (-10.0, 26.0),
      (18.0, 22.0),
      (30.0, -12.0),
      (-30.0, -2.0),
      (25.0, 15.0),
      (5.0, -30.0),
      (-25.0, 20.0),
      (30.0, -12.0),
    ] {
    // Each from the sketch as drawn: the original stores a solved sketch only when a
    // dimension, a pattern or linked geometry changed (`Model::edited_sketches`).
    let sk = drawn.copy()
    let warned = !follow(sk, at_mm(to.0, to.1))
    let (kept, on) = side(sk)
    let what = "(\{to.0}, \{to.1}): kept \{kept}, on \{on}, warned \{warned}"
    assert_true(on || warned, msg=what)
    assert_true(kept || warned, msg=what)
    if to is ((12.0, -25.0) | (-20.0, -18.0) | (5.0, -30.0) | (25.0, 15.0)) {
      assert_true(kept && !warned, msg=what)
    }
  }
}

///|
test "a rectangle corner typed as an expression follows its parameters" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(100.0, 100.0))
  sk.points[a].fixed = true
  let b = sk.add_point(v(140.0, 100.0))
  let c = placed(sk, "corner", x="100 + W", y="110", pos=v(140.0, 110.0))
  let d = sk.add_point(v(100.0, 110.0))
  hold_all(sk, [
    Horizontal(l=sk.add_line_pts(a, b)),
    Vertical(l=sk.add_line_pts(b, c)),
    Horizontal(l=sk.add_line_pts(c, d)),
    Vertical(l=sk.add_line_pts(d, a)),
  ])
  |> ignore
  followed(sk, { "W": mm(40.0) })
  assert_eq(at(sk, c), v(140.0, 110.0))
  followed(sk, { "W": mm(80.0) })
  assert_eq(at(sk, c), v(180.0, 110.0))
  near2(at(sk, b), v(180.0, 100.0), 1.0e-6)
  near2(at(sk, d), v(100.0, 110.0), 1.0e-6)
}

///|
test "dimensions follow their parameters" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(10.0, 0.0), 4.0)
  let l = sk.add_line(v(0.0, 0.0), v(10.0, 0.0), a=0)
  sk.add_constraint(Radius(c~, value=4.0), param="d1") |> ignore
  sk.add_constraint(Length(l~, value=10.0), param="d2") |> ignore
  sk.add_constraint(LineAngle(l~, value=0.1), param="d3") |> ignore
  let values = {
    "d1": mm(9.0),
    "d2": num(20.0),
    "d3": @expr.Value::angle(deg(30.0)),
  }
  assert_eq(sk.parameters_read(), ["d1", "d2", "d3"])
  followed(sk, values)
  near(radius(sk, c), 9.0, 1.0e-9)
  near2(at(sk, ends(sk, l).1), from_angle(deg(30.0)).scale(20.0), 1.0e-6)
  // A dimension that only measures takes nothing, whatever its parameter is.
  sk.constraints[1].driven = true
  values["d2"] = @expr.Value::mass(1.0)
  sk.apply_values(values)
  values.remove("d2")
  sk.apply_values(values)
  near(sk.constraints[1].kind.value().unwrap(), 20.0, 1.0e-6)
  sk.constraints[1].driven = false
  assert_eq(not_applied(sk, values), "unknown parameter `d2`")
  values["d2"] = @expr.Value::angle(1.0)
  assert_eq(
    not_applied(sk, values),
    "expression: expected a length, got an angle",
  )
  values["d2"] = mm(20.0)
  values["d3"] = mm(20.0)
  assert_eq(
    not_applied(sk, values),
    "expression: expected an angle, got a length",
  )
}

///|
test "a value a dimension can't have changes nothing" {
  let sk = @sketch.Sketch::new()
  placed(sk, "p", x="W") |> ignore
  let c = sk.add_circle(v(10.0, 0.0), 4.0)
  sk.add_constraint(Radius(c~, value=4.0), param="d1") |> ignore
  for x in [-1.0, 2.0e9] {
    assert_eq(
      not_applied(sk, { "W": mm(5.0), "d1": mm(x) }),
      "dimension value \{x}",
    )
  }
  // Every constraint is checked, not only the dimension that changed.
  sk.apply_values({ "W": mm(5.0), "d1": mm(3.0) })
  sk.constraints.push(@sketch.Constraint::of("bad", Horizontal(l=c)))
  let before = sk.copy()
  let why = try sk.apply_values({ "W": mm(6.0), "d1": mm(3.0) }) catch {
    e => Some(e)
  } noraise {
    _ => None
  }
  assert_true(why == Some(WrongKind(sk.curves[c].id, "needs a line")))
  assert_true(sk == before)
}

///|
/// A circle patterned round the origin, with its count from an expression.
fn holes(
  count : String,
  n : Int32,
  turn~ : Double = 360.0,
  alignment~ : @sketch.PatternAlignment = Right,
  reversed~ : Bool = false,
) -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  let seed = sk.add_circle(v(20.0, 0.0), 2.0, id="seed")
  let kind = @sketch.SketchPatternKind::Circular({
    center: "origin",
    count: n,
    angle: turn,
    alignment,
    reversed,
  })
  make_pattern(sk, seed, kind) |> ignore
  sk.patterns[0].count_expression = Some(count)
  sk
}

///|
test "a circular quantity expression follows its parameter" {
  let sk = holes("HoleAmount", 5)
  let original = sk.patterns[0].instances.copy()
  followed(sk, { "HoleAmount": num(7.0) })
  assert_eq(sk.curves.length(), 7)
  assert_eq(sk.patterns[0].count_expression, Some("HoleAmount"))
  assert_eq(sk.patterns[0].instances[:4].to_owned(), original)
  near2(copy_at(sk, (1, 0)), from_angle(2.0 * PI / 7.0).scale(20.0), 1.0e-6)
  assert_eq(sk.parameters_read(), ["HoleAmount"])
  assert_eq(sk.rename_parameter("HoleAmount", "holes"), 1)
  assert_eq(sk.patterns[0].count_expression, Some("holes"))
  let sk = reopened(sk)
  followed(sk, { "holes": num(9.0) })
  assert_eq(sk.curves.length(), 9)
  followed(sk, { "holes": num(3.0) })
  assert_eq(sk.curves.length(), 3)
  sk.patterns[0].count_expression = None
  followed(sk, { "holes": num(6.0) })
  assert_eq(sk.curves.length(), 3)
}

///|
test "a circular quantity that is no count changes nothing" {
  let whole = "circular pattern Quantity must be a whole number from 2 to 500"
  let sk = holes("holes + 1e-10", 5)
  for n in [1.0, 0.0, -3.0, 3.5, 501.0, 1.0e300] {
    assert_eq(not_applied(sk, { "holes": num(n) }), whole)
  }
  // The number in it is a length beside one.
  assert_eq(
    not_applied(sk, { "holes": mm(5.0) }),
    "expression: expected a unit-less number, got a length (a count needs a unit-less value: divide by a length, e.g. `floor(L / (210 mm))`)",
  )
  assert_eq(not_applied(sk, Map([])), "expression: unknown parameter `holes`")
  followed(sk, { "holes": num(5.0) })
  assert_eq(sk.curves.length(), 5)
}

///|
test "circular quantity changes keep partial, full, centred and reversed placements" {
  let alignments : Array[@sketch.PatternAlignment] = [Right, Left, Center]
  for turn in [90.0, -90.0, 360.0, -360.0] {
    for alignment in alignments {
      for reversed in [false, true] {
        let sk = holes("holes", 4, turn~, alignment~, reversed~)
        for count in [6, 3] {
          followed(sk, { "holes": num(count.to_double()) })
          let gaps = if turn.abs() == 360.0 { count } else { count - 1 }
          let step = turn / gaps.to_double()
          assert_eq(sk.patterns[0].instances.length(), count - 1)
          for i in 1..<count {
            let a = deg(step * alignment.multiplier(i, reversed))
            near2(copy_at(sk, (i, 0)), from_angle(a).scale(20.0), 1.0e-6)
          }
          sk.validate_patterns()
        }
      }
    }
  }
}

///|
/// A circle of radius 1 at `at`, patterned as `kind` with these expressions.
fn grid(
  at : @values.Vec2,
  kind : @sketch.SketchPatternKind,
  expressions : Map[String, String],
) -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  let seed = sk.add_circle(at, 1.0, id="seed")
  make_pattern(sk, seed, kind) |> ignore
  sk.patterns[0].expressions = expressions
  sk
}

///|
test "rectangular pattern expressions follow parameters and survive reopening" {
  let sk = grid(
    v(5.0, 5.0),
    rows_of(v(1.0, 0.0), 3, 30.0, count2=2, spacing2=15.0),
    {
      "spacing2": "pitch / 2",
      "count": "copies",
      "spacing": "pitch",
      "count2": "2",
    },
  )
  let first = sk.patterns[0].instances[0].curves[0]
  // In the order of the inputs' names, as the original keeps them.
  assert_eq(sk.parameters_read(), ["copies", "pitch"])
  let sk = reopened(sk)
  let values = { "pitch": mm(40.0), "copies": num(4.0) }
  followed(sk, values)
  assert_eq(sk.patterns[0].instances.length(), 7)
  assert_eq(sk.patterns[0].instances[0].curves[0], first)
  near2(copy_at(sk, (0, 1), r=1.0), v(5.0, 25.0), 1.0e-6)
  near2(copy_at(sk, (3, 1), r=1.0), v(125.0, 25.0), 1.0e-6)
  values["copies"] = num(2.0)
  followed(sk, values)
  assert_eq(sk.patterns[0].instances.length(), 3)
  assert_eq(sk.rename_parameter("pitch", "step"), 2)
  assert_eq(sk.patterns[0].expressions.get("spacing"), Some("step"))
  assert_eq(sk.patterns[0].expressions.get("spacing2"), Some("step / 2"))
  // The spacings are lengths, in the design's unit where they have none.
  let values = { "step": num(2.0), "copies": num(2.0) }
  values[@sketch.DESIGN_LEN] = num(10.0)
  followed(sk, values)
  near2(copy_at(sk, (1, 1), r=1.0), v(25.0, 15.0), 1.0e-6)
}

///|
test "circular pattern expressions check their inputs" {
  let sk = @sketch.Sketch::new()
  let seed = sk.add_circle(v(20.0, 0.0), 1.0, id="seed")
  make_pattern(sk, seed, circular("origin", 3, 90.0)) |> ignore
  let pattern = sk.patterns[0]
  pattern.expressions = { "count": "copies", "angle": "turn" }
  let values = params([("turn", "180", "deg"), ("copies", "4", "")])
  followed(sk, values)
  near2(copy_at(sk, (3, 0), r=1.0), v(-20.0, 0.0), 1.0e-6)
  for n in [2.5, 501.0, 0.0, -1.0] {
    values["copies"] = num(n)
    assert_eq(
      not_applied(sk, values),
      "pattern `count` must be a positive integer from 1 to 500",
    )
  }
  values["copies"] = num(4.0)
  values["turn"] = @expr.Value::angle(0.0)
  assert_eq(
    not_applied(sk, values),
    "pattern angle must be nonzero and at most 360 degrees",
  )
  values["turn"] = mm(3.0)
  assert_eq(
    not_applied(sk, values),
    "expression: pattern \{pattern.id} `angle`: expression: expected an angle, got a length",
  )
  values.remove("turn")
  assert_eq(
    not_applied(sk, values),
    "expression: pattern \{pattern.id} `angle`: expression: unknown parameter `turn`",
  )
  sk.patterns[0].expressions = { "spacing": "3" }
  assert_eq(not_applied(sk, values), "invalid sketch pattern input `spacing`")
  sk.patterns[0].expressions = { "turns": "3" }
  assert_eq(not_applied(sk, values), "unknown sketch pattern input `turns`")
}

///|
/// The centres of a pattern's copies, in the order of their places.
fn assert_centres(
  sk : @sketch.Sketch,
  want : Array[(Double, Double)],
) -> Unit raise {
  let instances = sk.patterns[0].instances
  assert_eq(instances.length(), want.length())
  for i, instance in instances {
    let (x, y) = want[i]
    near2(copy_at(sk, instance.index, r=1.0), v(x, y), 1.0e-6)
  }
}

///|
/// A row along x of copies of a circle at the origin, set as `row` says.
fn row_set(
  row : @sketch.SketchPatternRow,
  count~ : Int32 = 2,
  spacing~ : Double = 10.0,
  alignment~ : @sketch.PatternAlignment = Right,
  reversed~ : Bool = false,
) -> @sketch.Sketch raise {
  let sk = grid(v(0.0, 0.0), rows_of(v(1.0, 0.0), count, spacing), Map([]))
  guard! sk.patterns[0].kind is Rectangular(r)
  sk.patterns[0].kind = Rectangular({ ..r, row, alignment, reversed, })
  sk
}

///|
fn by_extent(
  distance : @sketch.PatternDistance,
  extent : String,
  copy_at_end~ : Bool = false,
) -> @sketch.SketchPatternRow {
  {
    ..@sketch.SketchPatternRow::plain(),
    distance,
    extent: Some(extent),
    copy_at_end,
  }
}

///|
fn by_list(gaps : Array[String]) -> @sketch.SketchPatternRow {
  {
    ..@sketch.SketchPatternRow::plain(),
    distance: CountList,
    spacing_list: gaps,
  }
}

///|
test "a count and an extent spread copies over the extent" {
  let sk = row_set(by_extent(CountExtent, "80"), count=5)
  followed(sk, Map([]))
  assert_centres(sk, [(20.0, 0.0), (40.0, 0.0), (60.0, 0.0), (80.0, 0.0)])
  let sk = row_set(by_extent(CountExtent, "w"), count=3)
  followed(sk, { "w": mm(100.0) })
  assert_centres(sk, [(50.0, 0.0), (100.0, 0.0)])
  let sk = reopened(sk)
  followed(sk, { "w": mm(120.0) })
  assert_centres(sk, [(60.0, 0.0), (120.0, 0.0)])
  assert_eq(sk.parameters_read(), ["w"])
  let id = sk.patterns[0].id
  assert_eq(
    not_applied(sk, { "w": mm(-5.0) }),
    "pattern \{id}: the pattern's extent must be greater than zero",
  )
  assert_eq(sk.rename_parameter("w", "span"), 1)
  assert_eq(sk.patterns[0].kind.row_inputs(), [("extent", "span")])
  // One has no gap to spread.
  let sk = row_set(by_extent(CountExtent, "80"), count=1)
  followed(sk, Map([]))
  assert_centres(sk, [])
}

///|
test "a spacing with an extent and a list of gaps place copies by their gaps" {
  let check = (sk : @sketch.Sketch, want : Array[Double]) => {
    followed(sk, { "gap": mm(20.0) })
    assert_centres(sk, want.map(x => (x, 0.0)))
    // Worked out again, nothing changes.
    let before = sk.copy()
    sk.apply_values({ "gap": mm(20.0) })
    assert_true(sk.patterns == before.patterns)
  }
  let extent = (extent : String, copy_at_end : Bool) => {
    by_extent(SpacingExtent, extent, copy_at_end~)
  }
  check(row_set(extent("80", false), spacing=30.0), [30.0, 60.0])
  check(row_set(extent("80", true), spacing=30.0), [30.0, 60.0, 80.0])
  // The spacing divides the extent: nothing to add at its end.
  check(row_set(extent("90 mm", true), spacing=30.0), [30.0, 60.0, 90.0])
  check(row_set(extent("80", true), spacing=30.0, alignment=Left), [
    -30.0, -60.0, -80.0,
  ])
  check(row_set(extent("100", true), spacing=30.0, alignment=Center), [
    30.0, -30.0, 50.0, -50.0,
  ])
  let gaps = by_list(["10", "gap", "30"])
  check(row_set(gaps, count=5), [10.0, 30.0, 60.0, 70.0])
  check(row_set(gaps, count=5, alignment=Center), [10.0, -10.0, 30.0, -30.0])
  check(row_set(gaps, count=5, alignment=Center, reversed=true), [
    -10.0, 10.0, -30.0, 30.0,
  ])
  check(row_set(by_extent(CountExtent, "80"), count=5, alignment=Center), [
    20.0, -20.0, 40.0, -40.0,
  ])
  check(row_set(by_extent(CountExtent, "80"), count=5, alignment=Left), [
    -20.0, -40.0, -60.0, -80.0,
  ])
  let sk = row_set(extent("10", true), spacing=4.0)
  followed(sk, Map([]))
  guard! sk.patterns[0].kind is Rectangular(r)
  assert_eq(r.row.offsets, [0.0, 4.0, 8.0, 10.0])
  assert_eq((r.count, r.spacing), (4, 4.0))
}

///|
test "each direction of a pattern has its own distance type" {
  let sk = grid(
    v(0.0, 0.0),
    rows_of(v(1.0, 0.0), 2, 10.0, count2=3, spacing2=10.0),
    { "count2": "n", "spacing": "s" },
  )
  guard! sk.patterns[0].kind is Rectangular(r)
  let row2 = by_extent(CountExtent, "2 * s")
  sk.patterns[0].kind = Rectangular({ ..r, row2, })
  assert_eq(sk.parameters_read(), ["n", "s"])
  followed(sk, { "n": num(3.0), "s": mm(10.0) })
  assert_centres(sk, [
    (0.0, 10.0),
    (0.0, 20.0),
    (10.0, 0.0),
    (10.0, 10.0),
    (10.0, 20.0),
  ])
  followed(sk, { "n": num(2.0), "s": mm(15.0) })
  assert_centres(sk, [(0.0, 30.0), (15.0, 0.0), (15.0, 30.0)])
}

///|
test "malformed distance types change nothing" {
  let extent = (extent : String) => by_extent(CountExtent, extent)
  let spaced = (extent : String) => by_extent(SpacingExtent, extent)
  let plain = @sketch.SketchPatternRow::plain()
  let long = Array::make(501, "1")
  let bad = [
    (
      { ..plain, distance: CountExtent, },
      10.0,
      "the pattern's extent is missing",
    ),
    (extent("-5"), 10.0, "the pattern's extent must be greater than zero"),
    (extent("0"), 10.0, "the pattern's extent must be greater than zero"),
    (extent("1e9"), 10.0, "the pattern's extent must be greater than zero"),
    (extent("nope + 1"), 10.0, "expression: unknown parameter `nope`"),
    (extent("30 deg"), 10.0, "expression: expected a length, got an angle"),
    (by_list([]), 10.0, "the pattern's spacing list is missing"),
    (
      by_list(["10", "-1"]),
      10.0,
      "the pattern's spacing list: spacing 2 must be greater than zero",
    ),
    (spaced("80"), -10.0, "the pattern's spacing must be greater than zero"),
    (
      spaced("10"),
      30.0,
      "the pattern's spacing (30 mm) is longer than its extent (10 mm)",
    ),
    (
      spaced("1e-9"),
      2.5e-8,
      "the pattern's spacing (0.000000025 mm) is longer than its extent (0.000000001 mm)",
    ),
    (spaced("1e8"), 0.001, "pattern count must be 1…10000"),
    (
      { ..plain, distance: CountTotal, extent: Some("80"), },
      10.0,
      "total length requires measured seed width",
    ),
  ]
  for entry in bad {
    let (row, spacing, why) = entry
    let sk = row_set(row, spacing~)
    let id = sk.patterns[0].id
    assert_eq(not_applied(sk, Map([])), "pattern \{id}: \{why}")
  }
  let sk = row_set(spaced("10"), spacing=6.0, alignment=Center)
  let id = sk.patterns[0].id
  assert_eq(
    not_applied(sk, Map([])),
    "pattern \{id}: the pattern's spacing (6 mm) is longer than half its extent (10 mm)",
  )
  // More copies than a sketch takes, and a list longer than it keeps.
  assert_eq(
    not_applied(row_set(spaced("600"), spacing=1.0), Map([])),
    "pattern count must be a positive integer from 1 to 500",
  )
  assert_eq(
    not_applied(row_set(by_list(long)), Map([])),
    "invalid sketch pattern distance settings",
  )
  let sk = row_set(extent("80"))
  sk.patterns[0].expressions = { "count": "n" }
  let id = sk.patterns[0].id
  assert_eq(
    not_applied(sk, { "n": num(2.5) }),
    "pattern `count` must be a positive integer from 1 to 500",
  )
  assert_eq(
    not_applied(sk, { "m": num(2.0) }),
    "expression: pattern \{id} `count`: expression: unknown parameter `n`",
  )
}

///|
test "the lengths of a row are in millimetres in any design" {
  let sk = row_set(by_extent(CountExtent, "pitch + 1"))
  let values = { "pitch": mm(25.4) }
  sk.apply_values(values)
  let kind = sk.patterns[0].kind
  near2(copy_at(sk, (1, 0), r=1.0), v(26.4, 0.0), 1.0e-9)
  values[@sketch.DESIGN_LEN] = num(25.4)
  sk.apply_values(values)
  assert_true(sk.patterns[0].kind == kind)
}

///|
test "a spacing dimension's parameter spaces the copies" {
  let sk = @sketch.Sketch::new()
  let (k, _) = row_of_circles(sk, 0.0, 10.0)
  k.param = Some("d1")
  let id = k.id
  followed(sk, { "d1": mm(12.0) })
  row_at(sk, 0, 12.0, 0.0)
  // The count a parameter takes to 1 keeps the dimension, for when copies come back.
  sk.patterns[0].expressions = { "count": "copies" }
  sk.apply_values({ "d1": mm(12.0), "copies": num(1.0) })
  assert_true(sk.patterns[0].instances.is_empty())
  assert_true(sk.constraints.any(c => c.id == id))
  sk.apply_values({ "d1": mm(9.0), "copies": num(4.0) })
  assert_true(sk.solve().ok())
  row_at(sk, 0, 9.0, 0.0)
}

///|
test "a rename reaches dimensions, points and patterns, and counts them" {
  let sk = holes("w / (1 mm) + n", 5)
  let l = sk.add_line(v(0.0, 0.0), v(30.0, 0.0))
  sk.add_constraint(Length(l~, value=30.0), param="w") |> ignore
  let k = sk.constraints[sk.constraints.length() - 1]
  k.driven_param = Some("w")
  placed(sk, "p", x="w + w", y="w.x + 2w") |> ignore
  assert_eq(sk.parameters_read(), ["w", "n"])
  // The one a dimension measures into, only while it measures.
  assert_eq(sk.rename_parameter("w", "e3"), 4)
  let last = sk.constraints[sk.constraints.length() - 1]
  assert_eq((last.param, last.driven_param), (Some("e3"), Some("w")))
  // A point's coordinate is no parameter, and a name does not join the number before it.
  assert_eq(
    sk.points[sk.points.length() - 1].exprs,
    Some({ x: Some("e3 + e3"), y: Some("w.x + 2 e3"), }),
  )
  assert_eq(sk.patterns[0].count_expression, Some("e3 / (1 mm) + n"))
  last.driven = true
  last.param = None
  assert_eq(sk.rename_parameter("w", "v"), 0)
  assert_eq(sk.constraints[sk.constraints.length() - 1].driven_param, Some("v"))
  assert_eq(sk.parameters_read(), ["e3", "n"])
  assert_eq(sk.rename_parameter("nope", "yes"), 0)
}

///|
test "a rename that makes an expression too long changes nothing" {
  let sk = @sketch.Sketch::new()
  placed(sk, "a", x="w") |> ignore
  // 4096 bytes with a name of one letter.
  let long = "w" + "+w".repeat(2047) + " "
  placed(sk, "b", x=long) |> ignore
  let before = sk.copy()
  let why = try sk.rename_parameter("w", "wd") catch {
    e => Some(e)
  } noraise {
    _ => None
  }
  assert_true(
    why ==
    Some(
      Invalid(
        "renaming `w` to `wd` makes sketch text expression longer than 4096 bytes",
      ),
    ),
  )
  assert_true(sk == before)
  assert_eq(sk.rename_parameter("w", "v"), 2)
}

///|
/// A sketch with a text, 3D dimensions, a placed 3D point and two equation curves, as a
/// design has them.
fn with_kept() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  placed(sk, "p", x="W") |> ignore
  let json = saved(sk)
  set_field(json, "links", [
    { "id": "j1", "kind": "project", "source": { "type": "origin" } },
    {
      "id": "j2",
      "kind": "text",
      "source": {
        "type": "text",
        "text": "W 40",
        "at": [0.0, 0.0],
        "height": 5.0,
        "exprs": {
          "height": "W / 8",
          "angle": "30 deg",
          "text": "'W ' + number( W , 1) + Label + \"W\" + number(2 * W + n)",
        },
      },
    },
    {
      "id": "j3",
      "kind": "text",
      "source": { "type": "text", "text": "W", "at": [0.0, 0.0], "height": 5.0 },
    },
  ])
  set_field(json, "wires", [
    {
      "id": "w1",
      "pts": [[0.0, 0.0, 0.0], [30.0, 0.0, 0.0]],
      "space": "component",
      "fit": [[0.0, 0.0, 0.0], [30.0, 0.0, 0.0]],
    },
  ])
  let a : Json = { "wire": "w1", "index": 0 }
  let b : Json = { "wire": "w1", "index": 1 }
  set_field(json, "wire_constraints", [
    {
      "id": "k1",
      "type": "distance",
      "a": a,
      "b": b,
      "value": 30.0,
      "param": "d1",
    },
    {
      "id": "k2",
      "type": "distance",
      "a": a,
      "b": b,
      "value": 30.0,
      "param": "d2",
      "driven": true,
      "driven_param": "d3",
    },
    {
      "id": "k3",
      "type": "fix",
      "p": a,
      "at": [0.0, 0.0, 0.0],
      "exprs": { "x": "W - 40 mm", "z": "D" },
    },
    { "id": "k4", "type": "fix", "p": b, "at": [30.0, 0.0, 0.0] },
  ])
  set_field(json, "equations", [
    {
      "degrees": {
        "curve": "s1",
        "x": "t * W",
        "y": "A * sin(t)",
        "start": "0",
        "end": "t + n",
        "tolerance": 0.01,
      },
    },
    {
      "curve": "s2",
      "y": "x ^ 2 + t",
      "start": "0",
      "end": "1",
      "tolerance": 0.01,
      "radians_trig": true,
    },
  ])
  let sk = @sketch.Sketch::from_json(json)
  assert_eq(saved(sk), json)
  sk
}

///|
test "what is kept as it was saved is named, and not worked out" {
  let sk = with_kept()
  assert_eq(sk.parameters_read(), ["W", "Label", "n", "d1", "d2", "D", "A", "t"])
  let unfollowed = sk.unfollowed().map(u => (u.id, u.inputs, u.reads))
  assert_eq(unfollowed, [
    ("j2", ["Text height", "Text"], ["W", "Label", "n"]),
    ("k1", ["3D dimension"], ["d1"]),
    ("k3", ["3D Point X", "3D Point Z"], ["W", "D"]),
  ])
  let before = saved(sk)
  sk.apply_values({ "W": mm(80.0) })
  let after = saved(sk)
  for name in ["links", "wires", "wire_constraints", "equations"] {
    assert_eq(field(after, name), field(before, name))
  }
  assert_eq(at(sk, 1), v(80.0, 0.0))
  assert_true(@sketch.Sketch::new().unfollowed().is_empty())
}

///|
test "a rename reaches what is kept as it was saved" {
  let sk = with_kept()
  let want = saved(sk)
  // The point, the text's height and words, the 3D point and the curve.
  assert_eq(sk.rename_parameter("W", "Width"), 5)
  set_field(field(items(want, "points")[1], "exprs"), "x", "Width")
  let text = field(field(items(want, "links")[1], "source"), "exprs")
  set_field(text, "height", "Width / 8")
  set_field(
    text, "text", "'W ' + number( Width , 1) + Label + \"W\" + number(2 * Width + n)",
  )
  let fixed = field(items(want, "wire_constraints")[2], "exprs")
  set_field(fixed, "x", "Width - 40 mm")
  let curve = field(items(want, "equations")[0], "degrees")
  set_field(curve, "x", "t * Width")
  assert_eq(saved(sk), want)
  // Text parameters, and those of 3D dimensions; what is measured is not counted.
  assert_eq(sk.rename_parameter("Label", "Name"), 1)
  set_field(
    text, "text", "'W ' + number( Width , 1) + Name + \"W\" + number(2 * Width + n)",
  )
  assert_eq(sk.rename_parameter("d1", "e1"), 1)
  set_field(items(want, "wire_constraints")[0], "param", "e1")
  assert_eq(sk.rename_parameter("d2", "e2"), 1)
  set_field(items(want, "wire_constraints")[1], "param", "e2")
  assert_eq(sk.rename_parameter("d3", "e3"), 0)
  set_field(items(want, "wire_constraints")[1], "driven_param", "e3")
  // The variable of the first curve is `t`, so its formulas are left alone.
  assert_eq(sk.rename_parameter("t", "u"), 1)
  set_field(items(want, "equations")[1], "y", "x ^ 2 + u")
  assert_eq(saved(sk), want)
}

///|
test "names are found in the words of a text and not in its quotes" {
  let words = (text : String) => {
    let sk = @sketch.Sketch::new()
    let json = saved(sk)
    set_field(json, "links", [
      {
        "id": "j1",
        "kind": "text",
        "source": {
          "type": "text",
          "text": "x",
          "at": [0.0, 0.0],
          "height": 5.0,
          "exprs": { "text": Json::string(text) },
        },
      },
    ])
    let sk = @sketch.Sketch::from_json(json)
    let read = sk.parameters_read()
    let n = sk.rename_parameter("k", "pins")
    let source = field(items(saved(sk), "links")[0], "source")
    guard! field(field(source, "exprs"), "text") is String(after)
    assert_eq(n, if after == text { 0 } else { 1 })
    (read, after)
  }
  let same = (text : String) => (([] : Array[String]), text)
  assert_eq(words("k"), (["k"], "pins"))
  assert_eq(words("'k' + k + 'it''s k'"), (["k"], "'k' + pins + 'it''s k'"))
  assert_eq(
    words("number(k)+number (k,2)"),
    (["k"], "number(pins)+number (pins,2)"),
  )
  assert_eq(words("number(2' + k, 008)"), (["k"], "number(2' + pins, 008)"))
  assert_eq(
    words("number(max(k, 2 mm) / (1 mm), 0)"),
    (["k"], "number(max(pins, 2 mm) / (1 mm), 0)"),
  )
  assert_eq(words("number(pi)"), same("number(pi)"))
  assert_eq(words("é + k"), (["é", "k"], "é + pins"))
  assert_eq(words("'😀' + k"), (["k"], "'😀' + pins"))
  assert_eq(words("part.k + number"), (["part.k", "number"], "part.k + number"))
  // What can't be read is left alone.
  for
    bad in [
      "", "k +", "k k", "'k + k", "number(k, 9) + k", "number(k,) + k", "number() + k",
      "number('k') + k", "number(k", "k + 3", "k.x + k", "k-1",
    ] {
    assert_eq(words(bad), same(bad))
  }
}

///|
/// The design in `crates/engine/src/tests/fixtures/spline-corner-side-0.69.0.sc` as
/// SolidCraft 0.69.0 saved it (MIT OR Apache-2.0), without the package around it and its
/// picture.
let corner_side : String =
  #|{"features":[{"id":1,"name":"Held","plane":{"name":"XY","type":"origin"},"sketch":{"constraints":[{"id":"k1","p":1,"type":"fix"},{"id":"k2","p":3,"type":"fix"},{"c":0,"id":"k3","p":4,"type":"point_on_curve"}],"counters":{"k":3,"p":3,"s":1},"curves":[{"construction":false,"control":true,"degree":1,"id":"s1","pts":[1,2,3],"type":"spline"}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-9.692,-3.507]},{"fixed":false,"id":"p2","pos":[-0.29870073418691906,0.6163183789250486]},{"fixed":false,"id":"p3","pos":[-1.184,-13.331]},{"exprs":{"x":"-4.056 mm + T * 5.377","y":"-1.033 mm + T * 2.083"},"fixed":true,"id":"q","pos":[-4.056,-1.033]}]},"suppressed":false,"type":"sketch"},{"id":2,"name":"Free","plane":{"name":"XY","type":"origin"},"sketch":{"constraints":[{"c":0,"id":"k1","p":4,"type":"point_on_curve"}],"counters":{"k":1,"p":3,"s":1},"curves":[{"construction":false,"control":true,"degree":1,"id":"s1","pts":[1,2,3],"type":"spline"}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[3.055,4.053]},{"fixed":false,"id":"p2","pos":[-3.516,-3.571]},{"fixed":false,"id":"p3","pos":[0.436,-4.863]},{"exprs":{"x":"-3.516 mm + T * -2.992","y":"-3.571 mm + T * -1.962"},"fixed":true,"id":"q","pos":[-3.516,-3.571]}]},"suppressed":false,"type":"sketch"}],"format":"solidcraft/98","name":"d","next_component_color_index":0,"next_id":3,"params":[{"expr":"1 mm","model":false,"name":"T","unit":"mm"}],"units":"mm"}

///|
/// Two sketches, each with a control spline of degree 1 (two legs and a corner, p1 p2 p3)
/// and a point q held on it. The parameter T moves q past the corner, outside the bend, so
/// the corner has to follow. The ends of the spline are fixed in Held and free in Free.
test "a real design: a point its parameter moves takes the corner of a spline with it" {
  let design = @design.Design::open(@utf8.encode(corner_side))
  // Its first end, its last end, q at T = 0, and how far q goes for each 1 of T.
  let sketches = [
    (v(-9.692, -3.507), v(-1.184, -13.331), v(-4.056, -1.033), v(5.377, 2.083)),
    (v(3.055, 4.053), v(0.436, -4.863), v(-3.516, -3.571), v(-2.992, -1.962)),
  ]
  assert_eq(design.sketches.map(s => s.name), ["Held", "Free"])
  for i, entry in sketches {
    let (first, last, start, step) = entry
    let sk = design.sketch(i).sketch
    assert_eq(sk.parameters_read(), ["T"])
    assert_true(sk.unfollowed().is_empty())
    let missing = not_applied(sk, Map([]))
    assert_eq(
      missing, "expression: point q X: expression: unknown parameter `T`",
    )
    for t in [1.0, 1.5, 3.0] {
      followed(sk, params([("T", "\{t} mm", "mm")]))
      let q = start + step.scale(t)
      assert_eq(at(sk, 4), q)
      for want in [(1, first), (2, q), (3, last)] {
        // As close as a sketch joins curves.
        near2(at(sk, want.0), want.1, 1.0e-5, what="T = \{t}, p\{want.0}")
      }
    }
    assert_eq(sk.rename_parameter("T", "travel"), 2)
    design.replace(i, sk) |> ignore
    let again = design.sketch(i).sketch
    assert_eq(again.parameters_read(), ["travel"])
    assert_true(again == sk)
  }
}

///|
/// The offset cases below are those of `crates/engine/src/cmd/sketch_modify_tests.rs`
/// whose distance is a parameter, with `offset_of` in place of the offset command.
///
/// An offset's own dimension, driven by the parameter `param`.
fn offset_by(
  sk : @sketch.Sketch,
  output : String,
  param : String,
) -> Unit raise {
  guard! sk.offset_distance(output) is Some(d)
  sk.add_constraint(
    OffsetDistance(output~, value=d.abs(), reverse=d < 0.0),
    param~,
  )
  |> ignore
}

///|
/// The curves' ends fill the box from `lo` to `hi`.
fn fills(
  sk : @sketch.Sketch,
  curves : Array[String],
  lo : (Double, Double),
  hi : (Double, Double),
) -> Unit raise {
  let ends = []
  for id in curves {
    let (a, b) = span(sk, id)
    ends.push(a)
    ends.push(b)
  }
  let least = (f : (@values.Vec2) -> Double) => {
    ends.map(f).iter().fold(init=@double.infinity, Double::min)
  }
  near2(
    v(least(p => p.x), least(p => p.y)),
    v(lo.0, lo.1),
    1.0e-6,
    what="low corner",
  )
  near2(
    v(-least(p => -p.x), -least(p => -p.y)),
    v(hi.0, hi.1),
    1.0e-6,
    what="high corner",
  )
}

///|
/// What following the values is refused with. The sketch must be as it was.
fn not_followed(
  sk : @sketch.Sketch,
  values : Map[String, @expr.Value],
) -> String raise {
  let before = sk.copy()
  let why = try follow(sk, values) catch {
    @sketch.SketchError::Invalid(why) => why
    e => raise e
  } noraise {
    kept => fail("followed, turned over: \{!kept}")
  }
  assert_true(sk == before, msg="changed by a refusal: \{why}")
  why
}

///|
test "a parameter that changes sign turns its offset to the other side" {
  let (sk, sources) = outlined([
    (-20.0, -15.0),
    (20.0, -15.0),
    (20.0, 15.0),
    (-20.0, 15.0),
  ])
  let out = offset_of(sk, sources, -2.0, closed=true)
  offset_by(sk, out[0], "off")
  fills(sk, out, (-22.0, -17.0), (22.0, 17.0))
  followed(sk, { "off": mm(-2.0) })
  fills(sk, out, (-18.0, -13.0), (18.0, 13.0))
  let sk = reopened(sk)
  followed(sk, { "off": mm(2.0) })
  fills(sk, out, (-22.0, -17.0), (22.0, 17.0))
  // No distance, or one the outline has no room for.
  assert_eq(
    not_applied(sk, { "off": mm(0.0) }),
    "offset dimension needs a nonzero distance and an existing association",
  )
  let why = not_followed(sk, { "off": mm(-20.0) })
  assert_eq(why, "the offset curves would cross")
  fills(sk, out, (-22.0, -17.0), (22.0, 17.0))
}

///|
test "both sides of an offset follow their own parameters" {
  let (sk, sources) = outlined([
    (0.0, 0.0),
    (40.0, 0.0),
    (40.0, 30.0),
    (0.0, 30.0),
  ])
  let inside = offset_of(sk, sources, 2.0, closed=true)
  let outside = offset_of(sk, sources, -1.0, closed=true)
  offset_by(sk, inside[0], "d1")
  offset_by(sk, outside[0], "d2")
  followed(sk, { "d1": mm(4.0), "d2": mm(1.0) })
  fills(sk, inside, (4.0, 4.0), (36.0, 26.0))
  fills(sk, outside, (-1.0, -1.0), (41.0, 31.0))
  let sk = reopened(sk)
  followed(sk, { "d1": mm(4.0), "d2": mm(3.0) })
  fills(sk, inside, (4.0, 4.0), (36.0, 26.0))
  fills(sk, outside, (-3.0, -3.0), (43.0, 33.0))
  assert_eq(sk.parameters_read(), ["d1", "d2"])
  // One parameter for both sides: they change places.
  for c in sk.constraints {
    if c.param is Some("d2") {
      c.param = Some("d1")
    }
  }
  followed(sk, { "d1": mm(-3.0) })
  fills(sk, inside, (-3.0, -3.0), (43.0, 33.0))
  fills(sk, outside, (3.0, 3.0), (37.0, 27.0))
}

///|
test "offsets of offsets all follow one parameter" {
  let (sk, sources) = outlined([
    (0.0, 0.0),
    (40.0, 0.0),
    (40.0, 30.0),
    (0.0, 30.0),
  ])
  let rings = []
  let mut from = sources
  for _ in 0..<3 {
    let ring = offset_of(sk, from, -5.0, closed=true)
    offset_by(sk, ring[0], "step")
    rings.push(ring)
    from = ring.map(id => (id, true))
  }
  for step in [5.0, 8.0, -2.0] {
    followed(sk, { "step": mm(step) })
    for i, ring in rings {
      let out = step * (i + 1).to_double()
      fills(sk, ring, (-out, -out), (40.0 + out, 30.0 + out))
    }
  }
}

///|
test "an offset follows its distance and its source's size together" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 10.0, c=0, id="source")
  sk.add_constraint(Radius(c~, value=10.0), param="r") |> ignore
  let out = offset_of(sk, [("source", true)], 2.0)[0]
  offset_by(sk, out, "off")
  followed(sk, { "r": mm(12.0), "off": mm(3.0) })
  near(radius(sk, curve_no(sk, "source")), 12.0, 1.0e-9)
  near(radius(sk, curve_no(sk, out)), 9.0, 1.0e-9)
  followed(sk, { "r": mm(10.0), "off": mm(2.0) })
  near(radius(sk, curve_no(sk, out)), 8.0, 1.0e-9)
  // The solved circle has no room for the offset.
  for entry in [(3.0, 5.0), (1.0, 2.0)] {
    let why = not_followed(sk, { "r": mm(entry.0), "off": mm(entry.1) })
    assert_true(why.contains("collapses a circle"), msg=why)
  }
}

///|
/// #12294: the offset of a spline and a line is trimmed, but keeps its sources.
test "a chain offset with a spline follows its distance parameter" {
  let sk = @sketch.Sketch::new()
  let fit = [(-20.0, 0.0), (-10.0, 15.0), (10.0, 15.0), (20.0, 0.0)].map(p => {
    v(p.0, p.1)
  })
  let spline = spline(sk, add_points(sk, fit), control=false)
  guard! sk.curves[spline].kind.ends() is Some((a, b))
  let line = sk.add_line_pts(b, a)
  let gap = (sk : @sketch.Sketch, curves : Array[String]) => {
    let (a, b) = line_pts(sk, line)
    let along = b - a
    let mut least = @double.infinity
    for id in curves {
      for p in curve_of(sk, id).kind.point_ids() {
        let at = sk.points[p].pos
        let t = (dot(at - a, along) / dot(along, along)).clamp(min=0.0, max=1.0)
        least = least.min(dist(at, a + along.scale(t)))
      }
    }
    least
  }
  // The outline runs clockwise, so inside is on its right.
  let order = [(spline, true), (line, true)]
  let made = sk.offset_freeform_chain(order, -1.0)
  sk.record_freeform_chain_offset(order, made, -1.0)
  let curves = made.map(i => sk.curves[i].id)
  offset_by(sk, curves[0], "wall")
  followed(sk, { "wall": mm(1.0) })
  near(gap(sk, curves), 1.0, 0.01)
  let sk = reopened(sk)
  followed(sk, { "wall": mm(2.0) })
  assert_true(curves.iter().all(id => sk.curve_index(id) is Some(_)))
  near(gap(sk, curves), 2.0, 0.01)
}

///|
/// The cases below are those of `crates/doc/src/tests.rs` about dimensions that use a driven
/// dimension of their own sketch (#11138, #23774, #25097), without the design around the
/// sketch, and some of the port's own.
///
/// The sketch rebuilt with these parameters (name and expression, all in mm), as a design
/// does it.
fn rebuilt(
  sk : @sketch.Sketch,
  all : Array[(String, String)],
) -> @sketch.SolveReport raise {
  let (values, errors) = @expr.eval_params(
    mm_params(all).defs,
    1.0,
    driven=sk.driven_values(),
  )
  assert_true(errors.is_empty(), msg=@debug.to_string(errors))
  sk.follow_parameters(
    values,
    mm_params(all),
    sk.driving_values(),
    moved_from=sk.copy(),
  )
}

///|
fn mm_params(all : Array[(String, String)]) -> @sketch.DesignParameters {
  {
    defs: all.map(p => { name: p.0, expr: p.1, unit: "mm", }),
    driven: ["diag", "ma", "mb"].map(name => (name, "Sketch1")),
    length_unit: 1.0,
  }
}

///|
/// What rebuilding is refused with. The sketch must be as it was.
fn not_rebuilt(
  sk : @sketch.Sketch,
  all : Array[(String, String)],
) -> String raise {
  let before = sk.copy()
  let why = try rebuilt(sk, all) catch {
    @sketch.SketchError::Invalid(why) => why
    e => raise e
  } noraise {
    report => fail("rebuilt: \{@debug.to_string(report)}")
  }
  assert_true(sk == before, msg="changed by a refusal: \{why}")
  why
}

///|
/// A driven distance whose value the parameter `name` has.
fn measure(
  sk : @sketch.Sketch,
  p : Int32,
  q : Int32,
  name : String,
) -> Unit raise {
  let id = sk.add_constraint(Distance(p~, q~, value=dist(at(sk, p), at(sk, q))))
  let c = constraint_of(sk, id)
  c.driven = true
  c.driven_param = Some(name)
}

///|
/// The value of the dimension with this parameter.
fn size_of(sk : @sketch.Sketch, param : String) -> Double {
  guard! sk.constraints.search_by(c => c.param == Some(param)) is Some(i)
  guard! sk.constraints[i].kind.value() is Some(v)
  v
}

///|
/// The original's plate of `d1` by `d2`, its diagonal measured as `diag`, and a line of
/// length `d3` apart from it.
fn plate() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  let p = [(0.0, 0.0), (38.0, 0.5), (39.0, 31.0), (0.5, 29.0)].map(p => {
    sk.add_point(v(p.0, p.1))
  })
  let l = [0, 1, 2, 3].map(i => sk.add_line_pts(p[i], p[(i + 1) % 4]))
  sk.add_constraint(Coincident(p=p[0], q=0)) |> ignore
  sk.add_constraint(Horizontal(l=l[0])) |> ignore
  sk.add_constraint(Horizontal(l=l[2])) |> ignore
  sk.add_constraint(Vertical(l=l[1])) |> ignore
  sk.add_constraint(Vertical(l=l[3])) |> ignore
  sk.add_constraint(Length(l=l[0], value=40.0), param="d1") |> ignore
  sk.add_constraint(Length(l=l[1], value=30.0), param="d2") |> ignore
  measure(sk, p[0], p[2], "diag")
  let a = sk.add_point(v(60.0, 0.0))
  let b = sk.add_point(v(70.0, 0.0))
  let slot = sk.add_line_pts(a, b)
  sk.add_constraint(Length(l=slot, value=10.0), param="d3") |> ignore
  sk
}

///|
fn plate_params(
  width : String,
  height : String,
  slot : String,
) -> Array[(String, String)] {
  [("width", width), ("d1", "width"), ("d2", height), ("d3", slot)]
}

///|
test "a driven dimension drives another dimension of its own sketch" {
  let sk = plate()
  let all = plate_params("40 mm", "30 mm", "diag / 2")
  assert_true(rebuilt(sk, all).keeps_orientation())
  near(size_of(sk, "d3"), 25.0, 1.0e-6)
  assert_true(sk.own_driven_problem(mm_params(all)) is None)
  // A wider plate: the diagonal and the line follow in one rebuild.
  let wide = plate_params("60 mm", "30 mm", "diag / 2")
  let half = (60.0 * 60.0 + 30.0 * 30.0).sqrt() / 2.0
  assert_true(rebuilt(sk, wide).keeps_orientation())
  near(size_of(sk, "d3"), half, 1.0e-6)
  let sk = reopened(sk)
  assert_true(rebuilt(sk, wide).keeps_orientation())
  near(size_of(sk, "d3"), half, 1.0e-6)
  // The height from the diagonal would depend on itself, and so would the width, through
  // a parameter.
  for
    entry in [
      ("d2", plate_params("60 mm", "diag * 0.5", "diag / 2")),
      ("d1", plate_params("diag", "30 mm", "diag / 2")),
    ] {
    let (param, all) = entry
    let why = "circular reference: `\{param}` would depend on itself through driven dimension `diag`, which measures geometry `\{param}` moves"
    guard! sk.own_driven_problem(mm_params(all)) is Some((Some(named), found))
    assert_eq((named, found), (param, why))
  }
  assert_eq(
    not_rebuilt(sk, plate_params("60 mm", "diag * 0.5", "diag / 2")),
    "expression: circular reference: `d2` would depend on itself through driven dimension `diag`, which measures geometry `d2` moves",
  )
}

///|
/// A line of this length at height `y`, measured by the parameter `measured`, if any.
fn measured_line(
  sk : @sketch.Sketch,
  y : Double,
  len : Double,
  measured? : String,
) -> Int32 raise {
  let a = sk.add_point(v(0.0, y))
  let b = sk.add_point(v(len, y))
  let l = sk.add_line_pts(a, b)
  if measured is Some(name) {
    measure(sk, a, b, name)
  }
  l
}

///|
test "dimensions that depend on each other through driven dimensions are refused" {
  let sk = @sketch.Sketch::new()
  let la = measured_line(sk, 0.0, 20.0, measured="ma")
  let lb = measured_line(sk, 10.0, 20.0, measured="mb")
  // One way is fine.
  sk.add_constraint(Length(l=la, value=20.0), param="d1") |> ignore
  assert_true(sk.own_driven_problem(mm_params([("d1", "mb")])) is None)
  // Both ways is a loop.
  let id = sk.add_constraint(Length(l=lb, value=20.0), param="d2")
  let all = [("d1", "mb"), ("d2", "ma")]
  let why = "circular reference: dimensions of this sketch depend on each other through its driven dimensions: `d2` uses `ma` and moves `mb`, `d1` uses `mb` and moves `ma`"
  guard! sk.own_driven_problem(mm_params(all)) is Some((Some(param), found))
  assert_eq((param, found), ("d2", why))
  assert_eq(not_rebuilt(sk, all), "expression: \{why}")
  // Also when the stored lengths differ.
  constraint_of(sk, id).set_value(35.0)
  assert_eq(not_rebuilt(sk, all), "expression: \{why}")
}

///|
test "a dimension whose expression fails as its sketch settles reports it" {
  let sk = plate()
  // Valid while the diagonal is under 60: 50 gives 33.17.
  let slot = "sqrt(3600 - (diag / (1 mm))^2) * 1 mm"
  assert_true(
    rebuilt(sk, plate_params("40 mm", "30 mm", slot)).keeps_orientation(),
  )
  near(size_of(sk, "d3"), 1100.0.sqrt(), 1.0e-6)
  // A 60 wide plate: the diagonal is 67.08, the square root of a negative number.
  let why = not_rebuilt(sk, plate_params("60 mm", "30 mm", slot))
  assert_true(
    why.has_prefix(
      "expression: `d3` with what the sketch's driven dimensions measure now: ",
    ),
    msg=why,
  )
}

///|
test "a chain of dimensions settles before an expression error is reported" {
  let sk = @sketch.Sketch::new()
  let la = measured_line(sk, 0.0, 10.0, measured="ma")
  let lb = measured_line(sk, 10.0, 20.0, measured="mb")
  let lc = measured_line(sk, 20.0, 3.0)
  for entry in [(la, "d1", 10.0), (lb, "d2", 20.0), (lc, "d3", 10.0.sqrt())] {
    let (l, param, value) = entry
    sk.add_constraint(Length(l~, value~), param~) |> ignore
  }
  let all = (first : String) => {
    [("d1", first), ("d2", "2 * ma"), ("d3", "sqrt((mb - ma) / (1 mm)) * 1 mm")]
  }
  assert_true(rebuilt(sk, all("10 mm")).keeps_orientation())
  // At 30, on the first pass `d2` is still 20, so `d3` would take the square root of -10.
  assert_true(rebuilt(sk, all("30 mm")).keeps_orientation())
  near(size_of(sk, "d2"), 60.0, 1.0e-6)
  near(size_of(sk, "d3"), 30.0.sqrt(), 1.0e-6)
}

///|
/// Each solve again brings a change one dimension further: seven are followed in the eight
/// solves of a sketch, an eighth is not.
test "a chain of dimensions longer than the solves does not settle" {
  for links in [7, 8] {
    let sk = @sketch.Sketch::new()
    let all = [("d0", "20 mm")]
    let driven = []
    for i in 0..<=links {
      let l = measured_line(sk, 10.0 * i.to_double(), 10.0, measured="m\{i}")
      sk.add_constraint(Length(l~, value=10.0), param="d\{i}") |> ignore
      driven.push(("m\{i}", "Sketch1"))
      if i > 0 {
        all.push(("d\{i}", "m\{i - 1}"))
      }
    }
    let design = { ..mm_params(all), driven, }
    let (values, _) = @expr.eval_params(
      design.defs,
      1.0,
      driven=sk.driven_values(),
    )
    let before = sk.copy()
    let why = try
      sk.follow_parameters(
        values,
        design,
        sk.driving_values(),
        moved_from=before,
      )
    catch {
      Invalid(why) => why
      e => raise e
    } noraise {
      report => {
        assert_true(report.keeps_orientation())
        ""
      }
    }
    if links == 7 {
      assert_eq(why, "")
      near(size_of(sk, "d7"), 20.0, 1.0e-6)
    } else {
      assert_eq(
        why, "expression: driven dimension `m0`, `m1`, `m2`, `m3`, `m4`, `m5`, `m6`, `m7` does not settle: the dimensions that use it keep changing what it measures",
      )
      assert_true(sk == before)
    }
  }
}

///|
test "only dimensions may use a driven dimension of their own sketch" {
  // Why the sketch may not have a driven dimension of this name; `k` is twice as much.
  let problem = (sk : @sketch.Sketch, name : String) => {
    let sk = sk.copy()
    measure(sk, 0, 1, name)
    let design : @sketch.DesignParameters = {
      defs: [{ name: "k", expr: "2 * \{name}", unit: "mm", }],
      driven: [(name, "Sketch1")],
      length_unit: 1.0,
    }
    sk.own_driven_problem(design)
  }
  let refused = (sk : @sketch.Sketch, name : String, what : String) => {
    guard! problem(sk, name) is Some((None, why))
    assert_eq(
      why,
      "circular reference: the \{what} of this sketch cannot use driven dimension `\{name}` of the same sketch (only its dimensions can)",
    )
  }
  let sk = with_kept()
  refused(sk, "d1", "3D dimension k1")
  refused(sk, "W", "point p")
  refused(sk, "A", "text Curve Y")
  refused(sk, "n", "text Curve End")
  refused(sk, "D", "text 3D Point Z")
  // As in the original, the words of a text are not looked at.
  assert_true(problem(sk, "Label") is None)
  sk.points[1].exprs = None
  refused(sk, "W", "text Text height")
  // Through another parameter.
  sk.points[1].exprs = Some({ x: None, y: Some("k + 1 mm"), })
  refused(sk, "W", "point p")
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(5.0, 5.0), 2.0)
  make_pattern(sk, c, rows_of(v(1.0, 0.0), 3, 10.0)) |> ignore
  sk.patterns[0].expressions["spacing"] = "k"
  refused(sk, "W", "pattern \{sk.patterns[0].id}")
}

///|
/// #23774: a dimension may use a named 3D driven dimension of its sketch, also when that is
/// the only one: it follows what that measures once the 3D curves are solved.
test "a dimension follows a 3D driven dimension of its sketch" {
  let json = saved(with_kept())
  // The end of the 3D line is free, so that its length may change.
  items(json, "wire_constraints").pop() |> ignore
  for case in [(30.0, 15.0), (50.0, 25.0)] {
    let (length, half) = case
    let sk = @sketch.Sketch::from_json(json)
    assert_eq(sk.driven_values(), { "d3": mm(30.0) })
    let l = measured_line(sk, 90.0, 20.0)
    sk.add_constraint(Length(l~, value=20.0), param="half") |> ignore
    let design : @sketch.DesignParameters = {
      defs: [
        { name: "half", expr: "d3 / 2", unit: "mm", },
        { name: "W", expr: "40 mm", unit: "mm", },
        { name: "D", expr: "0 mm", unit: "mm", },
        { name: "d1", expr: "\{length} mm", unit: "mm", },
      ],
      driven: [("d3", "Sketch1")],
      length_unit: 1.0,
    }
    let (values, _) = @expr.eval_params(
      design.defs,
      1.0,
      driven=sk.driven_values(),
    )
    let report = sk.follow_parameters(
      values,
      design,
      sk.driving_values(),
      moved_from=sk.copy(),
    )
    assert_true(report.keeps_orientation())
    assert_true(report.wires is Some({ ok: true, .. }))
    guard sk.driven_values().get("d3") is Some(measured) else { fail("no d3") }
    near(measured.v, length, 1.0e-6)
    near(size_of(sk, "half"), half, 1.0e-6)
  }
}
