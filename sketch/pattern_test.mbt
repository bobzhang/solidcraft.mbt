// The tests of patterns in `crates/sketch/src/tests.rs`, without their counts of
// searches by id, and the solver's part of the tests of driven spacings in
// `crates/engine/src/cmd/sketch_pattern_tests.rs`.

///|
fn circular(
  center : String,
  count : Int32,
  angle : Double,
) -> @sketch.SketchPatternKind {
  Circular({ center, count, angle, alignment: Right, reversed: false, })
}

///|
fn rows_of(
  dir : @values.Vec2,
  count : Int32,
  spacing : Double,
  dir2? : @values.Vec2,
  count2~ : Int32 = 1,
  spacing2~ : Double = 1.0,
  direction? : String,
  direction2? : String,
  row~ : @sketch.SketchPatternRow = @sketch.SketchPatternRow::plain(),
  row2~ : @sketch.SketchPatternRow = @sketch.SketchPatternRow::plain(),
) -> @sketch.SketchPatternKind {
  Rectangular({
    dir,
    dir2,
    direction,
    direction2,
    count,
    spacing,
    count2,
    spacing2,
    alignment: Right,
    alignment2: Right,
    reversed: false,
    reversed2: false,
    row,
    row2,
  })
}

///|
fn pattern_of(
  id : String,
  entities : Array[String],
  kind : @sketch.SketchPatternKind,
  instances~ : Array[@sketch.PatternInstance] = [],
) -> @sketch.SketchPattern {
  {
    id,
    entities,
    kind,
    count_expression: None,
    instances,
    expressions: Map([]),
  }
}

///|
/// Pattern the curve `c` as `kind`; the pattern's id.
fn make_pattern(
  sk : @sketch.Sketch,
  c : Int32,
  kind : @sketch.SketchPatternKind,
) -> String raise {
  let id = sk.fresh("pat")
  sk.patterns.push(pattern_of(id, [sk.curves[c].id], kind))
  sk.update_pattern(sk.patterns.length() - 1, kind)
  sk.validate_patterns()
  id
}

///|
test "the copies follow their seed's arc direction" {
  let sk = @sketch.Sketch::new()
  let center = sk.add_point(v(0.0, 0.0))
  let arc = sk.add_arc(v(20.0, 0.0), v(23.0, 0.0), v(20.0, 3.0))
  make_pattern(sk, arc, circular(sk.points[center].id, 50, 360.0)) |> ignore
  assert_eq(sk.curves.length(), 50)
  sk.curves[arc].reversed = true
  solved(sk) |> ignore
  assert_true(sk.curves.all(c => c.reversed))
}

///|
/// Where the copy of a circle at a slot has its centre.
fn copy_at(
  sk : @sketch.Sketch,
  slot : (Int32, Int32),
  pattern~ : Int32 = 0,
  r~ : Double = 2.0,
) -> @values.Vec2 raise {
  guard! sk.patterns[pattern].instances.iter().find_first(i => i.index == slot)
    is Some(i)
  guard! sk.curve_index(i.curves[0]) is Some(c)
  near(radius(sk, c), r, 1.0e-6, what="the copy's radius")
  center(sk, c)
}

///|
test "rectangular pattern rows place copies at their offsets" {
  let sk = @sketch.Sketch::new()
  let circle = sk.add_circle(v(5.0, 5.0), 1.0)
  fn kind(offsets : Array[Double], offsets2 : Array[Double]) {
    let plain = @sketch.SketchPatternRow::plain()
    rows_of(
      v(0.0, 1.0),
      3,
      10.0,
      dir2=v(1.0, 0.0),
      count2=2,
      spacing2=7.0,
      row={ ..plain, distance: CountList, offsets, },
      row2={ ..plain, offsets: offsets2, },
    )
  }

  make_pattern(sk, circle, kind([0.0, 10.0, 30.0], [])) |> ignore
  near2(copy_at(sk, (1, 0), r=1.0), v(5.0, 15.0), 1.0e-9)
  near2(copy_at(sk, (2, 0), r=1.0), v(5.0, 35.0), 1.0e-9)
  // The second direction has no offsets: its slot stands at the spacing.
  near2(copy_at(sk, (2, 1), r=1.0), v(12.0, 35.0), 1.0e-9)
  let ids = sk.patterns[0].instances.map(i => i.curves[0])
  sk.update_pattern(0, kind([0.0, 4.0, 6.0], [0.0, -3.0]))
  assert_eq(sk.patterns[0].instances.map(i => i.curves[0]), ids)
  near2(copy_at(sk, (2, 1), r=1.0), v(2.0, 11.0), 1.0e-9)
  sk.follow_pattern_seeds()
  near2(copy_at(sk, (1, 0), r=1.0), v(5.0, 9.0), 1.0e-9)
  let before = sk.copy()
  let bad : Array[(Array[Double], Array[Double])] = [
    ([0.0, 4.0], []),
    ([0.0, 4.0, @double.not_a_number], []),
    ([0.0, 4.0, 1.0e300], []),
    ([], [0.0, 1.0, 2.0]),
  ]
  for entry in bad {
    let refused = try sk.update_pattern(0, kind(entry.0, entry.1)) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
    // A refused edit changes nothing.
    assert_true(sk.points == before.points)
    assert_true(sk.curves == before.curves)
    assert_true(sk.constraints == before.constraints)
    assert_true(sk.patterns == before.patterns)
    assert_true(sk.groups == before.groups)
  }
}

///|
/// A sketch shaped like a hostile design file: one copy names, at every reference,
/// the last of `n` points, `n` curves and `2n` constraints; then `m` patterns that
/// need no copies each name the last curve.
fn sketch_naming_its_last_ids(n : Int32, m : Int32) -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(1.0, 0.0))
  let line = sk.add_line_pts(0, a)
  let (point, curve) = (sk.points[a], sk.curves[line])
  for i in 0..<n {
    sk.points.push({ ..point, id: "q\{i}", })
  }
  for i in 0..<n {
    sk.curves.push({ ..curve, id: "c\{i}", })
  }
  for i in 0..<(2 * n - 1) {
    sk.constraints.push(@sketch.Constraint::of("k\{i}", Fix(p=a)))
  }
  sk.constraints.push(
    @sketch.Constraint::of(
      "kz",
      PatternPoint(p=0, q=a, center=Some(0), angle=PI, offset=v(0.0, 0.0), directions=[]),
    ),
  )
  let (p, c) = ("q\{n - 1}", "c\{n - 1}")
  let instance : @sketch.PatternInstance = {
    index: (1, 0),
    curves: Array::make(n, c),
    points: Array::make(n, (p, p)),
    constraints: Array::make(2 * n, "kz"),
  }
  sk.patterns.push(
    pattern_of("pat", [c], circular("origin", 2, 180.0), instances=[instance]),
  )
  for i in 0..<m {
    let kind = if i % 2 == 0 {
      circular("\{c}.start", 1, 180.0)
    } else {
      rows_of(v(1.0, 0.0), 1, 1.0, direction=c, direction2=c)
    }
    sk.patterns.push(pattern_of("pat\{i}", [c], kind))
  }
  sk
}

///|
/// Checks twenty thousand patterns against the last ids of a large sketch: a
/// search per reference would take minutes.
test "pattern checks accept and refuse what they should in a large sketch" {
  let n = 20000
  let sk = sketch_naming_its_last_ids(n, n)
  let last = "c\{n - 1}"
  let bad_copy = Some("invalid sketch pattern instance")
  let bad_settings = Some("invalid sketch pattern settings")
  // The last circular pattern is the last but one, the last rectangular the last.
  fn centre(sk : @sketch.Sketch, id : String) {
    let p = sk.patterns[n - 1]
    if p.kind is Circular(c) {
      p.kind = Circular({ ..c, center: id, })
    }
  }
  fn direction(sk : @sketch.Sketch, id : String) {
    let p = sk.patterns[n]
    if p.kind is Rectangular(r) {
      p.kind = Rectangular({ ..r, direction2: Some(id), })
    }
  }
  fn circle(sk : @sketch.Sketch, id : String) {
    sk.curves[0] = { ..sk.curves[0], id, kind: Circle(c=0, r=1.0), }
  }

  let cases : Array[(String, (@sketch.Sketch) -> Unit, String?)] = [
    ("every reference found", _ => (), None),
    (
      "an unknown curve",
      sk => sk.patterns[0].instances[0].curves[n / 2] = "c-1",
      bad_copy,
    ),
    (
      "an unknown point",
      sk => {
        let points = sk.patterns[0].instances[0].points
        points[n / 2] = (points[n / 2].0, "q-1")
      },
      bad_copy,
    ),
    (
      "a constraint that is no pattern relation",
      sk => sk.patterns[0].instances[0].constraints[n] = "k0",
      bad_copy,
    ),
    (
      "an id a fix shares with the relation",
      sk => sk.constraints[0] = { ..sk.constraints[0], id: "kz", },
      None,
    ),
    (
      "a pattern radius between a line and itself",
      sk => sk.constraints[2 * n - 1].kind = PatternRadius(a=0, b=0),
      Some("pattern radius needs two circles or ellipses"),
    ),
    (
      "a centre on an unknown curve",
      sk => centre(sk, "c-1.start"),
      bad_settings,
    ),
    (
      "a centre a line does not have",
      sk => centre(sk, "\{last}.center"),
      bad_settings,
    ),
    (
      "a point named like a centre a line does not have",
      sk => {
        sk.points[1] = { ..sk.points[1], id: "\{last}.center", }
        centre(sk, "\{last}.center")
      },
      None,
    ),
    ("the origin as a centre", sk => centre(sk, "origin"), None),
    (
      "a circle before the last curve with its id",
      sk => circle(sk, last),
      bad_settings,
    ),
    (
      "a direction on an unknown curve",
      sk => direction(sk, "c-1"),
      bad_settings,
    ),
    (
      "a direction that is no line",
      sk => {
        circle(sk, sk.curves[0].id)
        direction(sk, sk.curves[0].id)
      },
      bad_settings,
    ),
  ]
  for entry in cases {
    let (what, change, want) = entry
    let sk = sk.copy()
    change(sk)
    let got = try sk.validate_patterns() catch {
      Invalid(s) => Some(s)
      e => Some(@debug.to_string(e))
    } noraise {
      _ => None
    }
    assert_eq(got, want, msg="\{what}: \{@debug.to_string(got)}")
  }
}

///|
test "pruning drops exactly the patterns that lost a curve" {
  let m = 20000
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(1.0, 0.0))
  let c = sk.curves[sk.add_line_pts(0, a)].id
  let before = sk.constraints.length()
  for i in 0..<m {
    sk.constraints.push(@sketch.Constraint::of("f\{i}", Fix(p=a)))
    sk.patterns.push(
      pattern_of(
        "pat\{i}",
        // Every other pattern copies a curve that is gone.
        [if i % 2 == 0 { c } else { "gone" }],
        rows_of(v(1.0, 0.0), 2, 1.0, direction=c),
        instances=[
          { index: (1, 0), curves: [], points: [], constraints: ["f\{i}"], },
        ],
      ),
    )
  }
  sk.prune_patterns()
  let even = Array::makei(m / 2, i => 2 * i)
  assert_true(sk.patterns.map(p => p.id) == even.map(i => "pat\{i}"))
  let fixes = sk.constraints[before:].to_owned().map(k => k.id)
  assert_true(fixes == even.map(i => "f\{i}"))
}

///|
/// A fixed circle of radius 2 round (0, `y`), patterned 4 times along x, and a
/// construction line from its centre to the first copy's: the pattern's spacing
/// dimension, and the line.
fn row_of_circles(
  sk : @sketch.Sketch,
  y : Double,
  spacing : Double,
) -> (@sketch.Constraint, Int32) raise {
  let c = sk.add_circle(v(0.0, y), 2.0)
  sk.curves[c].fixed = true
  let id = make_pattern(sk, c, rows_of(v(1.0, 0.0), 4, spacing))
  let k = sk.add_constraint(
    PatternSpacing(pattern=id, second=false, value=spacing),
  )
  guard! sk.patterns.iter().find_first(p => p.id == id) is Some(pattern)
  guard! sk.curve_index(pattern.instances[0].curves[0]) is Some(copy)
  guard! sk.curves[c].kind is Circle(c=from, ..)
  guard! sk.curves[copy].kind is Circle(c=to, ..)
  let bridge = sk.add_line_pts(from, to)
  sk.curves[bridge].construction = true
  guard! sk.constraints.iter().find_first(c => c.id == k) is Some(dimension)
  (dimension, bridge)
}

///|
/// A line from a fixed start, held level or upright, `length` long.
fn measure_line(
  sk : @sketch.Sketch,
  from : @values.Vec2,
  to : @values.Vec2,
) -> (Int32, @sketch.Constraint) raise {
  let l = sk.add_line(from, to)
  sk.add_constraint(if from.y == to.y { Horizontal(l~) } else { Vertical(l~) })
  |> ignore
  sk.add_constraint(Fix(p=ends(sk, l).0)) |> ignore
  sk.add_constraint(Length(l~, value=dist(from, to))) |> ignore
  (l, sk.constraints[sk.constraints.length() - 1])
}

///|
fn row_at(
  sk : @sketch.Sketch,
  pattern : Int32,
  spacing : Double,
  y : Double,
) -> Unit raise {
  assert_eq(sk.patterns[pattern].instances.length(), 3)
  for i in 1..<4 {
    near2(
      copy_at(sk, (i, 0), pattern~),
      v(i.to_double() * spacing, y),
      1.0e-6,
      what="copy \{i}",
    )
  }
}

///|
test "a pattern's spacing turns driven and other constraints set it" {
  // Nothing sets it: one more freedom, the copies where they were.
  let sk = @sketch.Sketch::new()
  let (k, bridge) = row_of_circles(sk, 0.0, 10.0)
  assert_eq(solved(sk).dof, 0)
  k.driven = true
  assert_eq(solved(sk).dof, 1)
  row_at(sk, 0, 10.0, 0.0)
  // Equal to a level line 12 long, then 15.
  let (width, length) = measure_line(sk, v(0.0, -10.0), v(12.0, -10.0))
  sk.add_constraint(Equal(a=bridge, b=width)) |> ignore
  assert_eq(solved(sk).dof, 0)
  row_at(sk, 0, 12.0, 0.0)
  length.set_value(15.0)
  solved(sk) |> ignore
  row_at(sk, 0, 15.0, 0.0)
  guard! sk.constraints.iter().find_first(c => c.id == k.id) is Some(measured)
  guard! measured.kind.value() is Some(value)
  near(value, 15.0, 1.0e-6)
  guard! sk.patterns[0].kind is Rectangular({ spacing, .. })
  near(spacing, 15.0, 1.0e-6)

  // Driving, the same equal does not solve.
  let sk = @sketch.Sketch::new()
  let (_, bridge) = row_of_circles(sk, 0.0, 10.0)
  let (width, _) = measure_line(sk, v(0.0, -10.0), v(12.0, -10.0))
  sk.add_constraint(Equal(a=bridge, b=width)) |> ignore
  assert_false(sk.solve().ok())
}

///|
test "a driven spacing follows another pattern's" {
  let sk = @sketch.Sketch::new()
  let (first, l1) = row_of_circles(sk, 0.0, 7.0)
  let (second, l2) = row_of_circles(sk, 20.0, 10.0)
  second.driven = true
  sk.add_constraint(Equal(a=l2, b=l1)) |> ignore
  assert_eq(solved(sk).dof, 0)
  row_at(sk, 1, 7.0, 20.0)
  guard! sk.constraints.iter().find_first(c => c.id == first.id) is Some(first)
  first.set_value(9.0)
  sk.refresh_pattern_spacings()
  solved(sk) |> ignore
  row_at(sk, 0, 9.0, 0.0)
  row_at(sk, 1, 9.0, 20.0)
}

///|
test "each direction of a pattern has its own driven spacing" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 2.0)
  sk.curves[c].fixed = true
  let id = make_pattern(
    sk,
    c,
    rows_of(v(1.0, 0.0), 3, 10.0, count2=3, spacing2=8.0),
  )
  fn grid_at(sx : Double, sy : Double) -> Unit raise {
    for i in sk.patterns[0].instances {
      let (a, b) = i.index
      near2(
        copy_at(sk, i.index),
        v(a.to_double() * sx, b.to_double() * sy),
        1.0e-6,
        what="copy \{a}, \{b}",
      )
    }
  }
  fn dimension(second : Bool, value : Double) -> @sketch.Constraint raise {
    sk.add_constraint(PatternSpacing(pattern=id, second~, value~)) |> ignore
    sk.constraints[sk.constraints.length() - 1]
  }
  fn bridge(slot : (Int32, Int32)) -> Int32 raise {
    guard! sk.patterns[0].instances.iter().find_first(i => i.index == slot)
      is Some(i)
    guard! sk.curve_index(i.curves[0]) is Some(copy)
    guard! sk.curves[c].kind is Circle(c=from, ..)
    guard! sk.curves[copy].kind is Circle(c=to, ..)
    sk.add_line_pts(from, to)
  }

  let along = dimension(false, 10.0)
  let across = dimension(true, 8.0)
  let (first, second) = (bridge((1, 0)), bridge((0, 1)))
  let (width, w) = measure_line(sk, v(0.0, -20.0), v(12.0, -20.0))
  let (height, h) = measure_line(sk, v(-20.0, 0.0), v(-20.0, 6.0))
  solved(sk) |> ignore
  grid_at(10.0, 8.0)
  // The first direction driven, the second still drives.
  along.driven = true
  assert_eq(solved(sk).dof, 1)
  sk.add_constraint(Equal(a=first, b=width)) |> ignore
  assert_eq(solved(sk).dof, 0)
  grid_at(12.0, 8.0)
  let both = sk.copy()
  both.add_constraint(Equal(a=second, b=height)) |> ignore
  assert_false(both.solve().ok())
  // Then the second, each set by its own line.
  across.driven = true
  assert_eq(solved(sk).dof, 1)
  sk.add_constraint(Equal(a=second, b=height)) |> ignore
  assert_eq(solved(sk).dof, 0)
  grid_at(12.0, 6.0)
  w.set_value(15.0)
  h.set_value(5.0)
  solved(sk) |> ignore
  grid_at(15.0, 5.0)
  let values = sk.constraints.filter_map(c => {
    if c.kind is PatternSpacing(value~, ..) {
      Some(value)
    } else {
      None
    }
  })
  near(values[0], 15.0, 1.0e-6)
  near(values[1], 5.0, 1.0e-6)
}
