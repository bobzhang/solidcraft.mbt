// Offsets as an edit uses them. `crates/sketch/src/offset.rs` has no tests of its own;
// these are the cases of `crates/engine/src/cmd/sketch_modify_tests.rs` that are about
// the sketch, with its offset command replaced by `offset_of` and its parameter changes
// by `change`.

///|
/// Offset curves of `sk` the way the original's offset command does: a curve for each
/// source, in order, sharing their ends, placed by a refresh. The ids of the curves.
fn offset_of(
  sk : @sketch.Sketch,
  sources : Array[(String, Bool)],
  distance : Double,
  closed~ : Bool = false,
  free_ends~ : Bool = false,
) -> Array[String] raise {
  let n = sources.length()
  let nodes = []
  let outputs = []
  for i, entry in sources {
    let (id, forward) = entry
    let source = curve_of(sk, id).kind
    if source is Circle(c~, r~) {
      outputs.push(sk.curves[sk.add_circle(at(sk, c), r, c~)].id)
      continue
    }
    guard! source.ends() is Some((a, b))
    let (a, b) = if forward { (a, b) } else { (b, a) }
    if i == 0 {
      nodes.push(sk.add_point(at(sk, a)))
    }
    nodes.push(
      if i + 1 == n && closed {
        nodes[0]
      } else {
        sk.add_point(at(sk, b))
      },
    )
    let (s, e) = (nodes[i], nodes[i + 1])
    let k = if source is Arc(c~, ..) {
      let (s, e) = if forward { (s, e) } else { (e, s) }
      sk.add_arc(at(sk, c), at(sk, s), at(sk, e), c~, a=s, b=e)
    } else {
      let l = sk.add_line_pts(s, e)
      guard! sk.curve_index(id) is Some(original)
      sk.add_constraint(Parallel(a=original, b=l)) |> ignore
      l
    }
    outputs.push(sk.curves[k].id)
  }
  let record : @sketch.OffsetChain = {
    sources,
    outputs: outputs.copy(),
    distance,
    closed,
    free_ends: false,
    topology: None,
  }
  sk.offsets.push(record)
  sk.refresh_offsets()
  if free_ends {
    sk.offsets.pop() |> ignore
    sk.offsets.push({ ..record, free_ends: true, })
    sk.refresh_offsets()
  }
  outputs
}

///|
/// The offset's own dimension, driving; its id.
fn drive_offset(sk : @sketch.Sketch, output : String) -> String raise {
  guard! sk.offset_distance(output) is Some(d)
  sk.add_constraint(OffsetDistance(output~, value=d.abs(), reverse=d < 0.0))
}

///|
fn constraint_of(sk : @sketch.Sketch, id : String) -> @sketch.Constraint {
  guard! sk.constraints.search_by(c => c.id == id) is Some(i)
  sk.constraints[i]
}

///|
/// Solve, put the offsets back on their sources, and solve again, as a design does.
fn settle(
  sk : @sketch.Sketch,
  old : Map[String, Double],
) -> @sketch.SolveReport raise {
  let drawn = positions(sk)
  let first = sk.solve_after_value_edit(old, analysis=StatusOnly)
  sk.refresh_offsets()
  let report = if first.ok() {
    sk.solve()
  } else {
    sk.solve_after_value_edit(old, reference=drawn)
  }
  if report.ok() {
    return report
  }
  sk.solve_after_offset_edit(old, reference=drawn).unwrap_or(report)
}

///|
/// Give a dimension another value.
fn change(
  sk : @sketch.Sketch,
  id : String,
  value : Double,
) -> @sketch.SolveReport raise {
  let old = sk.driving_values()
  constraint_of(sk, id).set_value(value)
  settle(sk, old)
}

///|
/// Add a constraint and solve; its id and the freedoms left.
fn constrain(
  sk : @sketch.Sketch,
  kind : @sketch.ConstraintKind,
) -> (String, Int32) raise {
  let old = sk.driving_values()
  let id = sk.add_constraint(kind)
  let report = settle(sk, old)
  assert_true(report.ok(), msg=@debug.to_string(report))
  (id, report.dof)
}

///|
/// Fix curves with their points, by id.
fn fix(sk : @sketch.Sketch, ids : Array[String]) -> Unit {
  for id in ids {
    let c = curve_of(sk, id)
    c.fixed = true
    for p in c.kind.point_ids() {
      sk.points[p].fixed = true
    }
  }
}

///|
/// The index of the curve with this id.
fn curve_no(sk : @sketch.Sketch, id : String) -> Int32 {
  guard! sk.curve_index(id) is Some(i)
  i
}

///|
/// The ends of a line or an arc by id.
fn span(sk : @sketch.Sketch, id : String) -> (@values.Vec2, @values.Vec2) raise {
  line_pts(sk, curve_no(sk, id))
}

///|
fn length_of(sk : @sketch.Sketch, id : String) -> Double raise {
  let (a, b) = span(sk, id)
  dist(a, b)
}

///|
/// Lines `l1`, `l2`, … through `points`, sharing them.
fn outline(
  sk : @sketch.Sketch,
  points : Array[@values.Vec2],
  closed~ : Bool = false,
  prefix~ : String = "l",
) -> Array[(String, Bool)] raise {
  let nodes = []
  for p in points {
    nodes.push(sk.add_point(p))
  }
  let n = nodes.length()
  let out = []
  for i in 0..<(if closed { n } else { n - 1 }) {
    let id = "\{prefix}\{i + 1}"
    sk.add_line_pts(nodes[i], nodes[(i + 1) % n], id~) |> ignore
    out.push((id, true))
  }
  out
}

///|
/// A sketch with one outline of lines, and its sources.
fn outlined(
  points : Array[(Double, Double)],
) -> (@sketch.Sketch, Array[(String, Bool)]) raise {
  let sk = @sketch.Sketch::new()
  let sources = outline(sk, points.map(p => v(p.0, p.1)), closed=true)
  (sk, sources)
}

///|
/// The offset circle follows the source's radius, which is no freedom of the solve
/// (#9264).
test "an offset circle takes its radius from the source" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 25.0, c=0, id="source")
  let d = sk.add_constraint(Diameter(c~, value=50.0))
  let out = offset_of(sk, [("source", true)], -5.0)[0]
  assert_eq(solved(sk).dof, 0)
  near(radius(sk, curve_no(sk, out)), 30.0, 1.0e-9)
  assert_eq(change(sk, d, 60.0).dof, 0)
  near(radius(sk, curve_no(sk, out)), 35.0, 1.0e-6)
  // Inward by its radius or more there is no circle.
  sk.offsets[0].distance = 30.0
  let reason = refused_unchanged(sk, () => sk.refresh_offsets())
  assert_true(reason.contains("collapses a circle"))
}

///|
test "an offset stays without a short line its neighbours run over" {
  let (sk, sources) = outlined([
    (0.0, 0.0),
    (62.0, 0.0),
    (62.0, 47.2),
    (61.2, 48.0),
    (0.0, 48.0),
  ])
  // The cut, l3, is left out.
  let kept = sources.filter(s => s.0 != "l3")
  let made = offset_of(sk, kept, 4.5, closed=true)
  assert_eq(made.length(), 4)
  let want = [v(4.5, 4.5), v(57.5, 4.5), v(57.5, 43.5), v(4.5, 43.5)]
  for i, id in made {
    near2(span(sk, id).0, want[i], 1.0e-9)
  }
  // At 0.3 mm its copy has room again: the change is refused.
  let refuses = (sk : @sketch.Sketch) => {
    let reason = refused_unchanged(sk, () => sk.refresh_offsets())
    assert_true(reason.contains("left out has room for a copy now"), msg=reason)
  }
  sk.offsets[0].distance = 0.3
  refuses(sk)
  sk.offsets[0].distance = 4.0
  sk.refresh_offsets()
  near2(span(sk, made[2]).0, v(58.0, 44.0), 1.0e-9)
  // So is a cut made long enough to keep a copy at 4.5 mm.
  sk.offsets[0].distance = 4.5
  sk.refresh_offsets()
  let (a, b) = ends(sk, curve_no(sk, "l3"))
  sk.points[a].pos = v(62.0, 38.0)
  sk.points[b].pos = v(52.0, 48.0)
  refuses(sk)
}

///|
/// The arc through three points from `start` to `end`, sharing the points `a` and `b`;
/// its source entry the way it was asked for.
fn arc_through(
  sk : @sketch.Sketch,
  a : Int32,
  b : Int32,
  through : @values.Vec2,
  id : String,
) -> (String, Bool) raise {
  let (p, q) = (at(sk, a), at(sk, b))
  let (u, w) = (q - p, through - p)
  let d = 2.0 * (u.x * w.y - u.y * w.x)
  let (uu, ww) = (dot(u, u), dot(w, w))
  let c = p + v((w.y * uu - u.y * ww) / d, (u.x * ww - w.x * uu) / d)
  let forward = d < 0.0
  if forward {
    sk.add_arc(c, p, q, a~, b~, id~) |> ignore
  } else {
    sk.add_arc(c, q, p, a=b, b=a, id~) |> ignore
  }
  (id, forward)
}

///|
/// An inward offset wider than half a neck would pinch the outline into two. One that
/// crosses itself already keeps its crossing offset.
test "an offset refuses an outline that would loop over itself" {
  let necked = @sketch.Sketch::new()
  let nodes = []
  for
    p in [
      v(-18.297, -25.082),
      v(16.306, -24.151),
      v(12.319, -5.785),
      v(19.695, 22.256),
      v(-2.01, 25.074),
      v(-12.378, 20.824),
      v(-24.959, -8.303),
    ] {
    nodes.push(necked.add_point(p))
  }
  let sources = [
    arc_through(necked, nodes[0], nodes[1], v(-1.25, -15.158), "a1"),
    arc_through(necked, nodes[1], nodes[2], v(21.544, -13.398), "a2"),
  ]
  for i in 2..<6 {
    necked.add_line_pts(nodes[i], nodes[i + 1], id="l\{i}") |> ignore
    sources.push(("l\{i}", true))
  }
  sources.push(
    arc_through(necked, nodes[6], nodes[0], v(-19.508, -15.851), "a3"),
  )
  let made = (
    sk : @sketch.Sketch,
    sources : Array[(String, Bool)],
    distance : Double,
  ) => {
    let sk = sk.copy()
    try offset_of(sk, sources, distance, closed=true) catch {
      e => {
        assert_true(@debug.to_string(e).contains("would cross"))
        None
      }
    } noraise {
      ids => Some(ids.length())
    }
  }
  assert_true(made(necked, sources, 3.71) is None)
  assert_true(made(necked, sources, 1.0) == Some(7))
  let (bow_tie, sources) = outlined([
    (0.0, 0.0),
    (20.0, 20.0),
    (20.0, 0.0),
    (0.0, 20.0),
  ])
  assert_true(made(bow_tie, sources, -1.0) == Some(4))
  // Split where it crosses itself it only touches itself there.
  let (split, sources) = outlined([
    (0.0, 0.0),
    (10.0, 10.0),
    (20.0, 20.0),
    (20.0, 0.0),
    (0.0, 20.0),
  ])
  assert_true(made(split, sources, -1.0) == Some(5))
  // Inward by exactly half the neck its two sides land on one another.
  let (dumbbell, sources) = outlined([
    (0.0, 0.0),
    (4.0, 0.0),
    (4.0, 1.0),
    (8.0, 1.0),
    (8.0, 0.0),
    (12.0, 0.0),
    (12.0, 4.0),
    (8.0, 4.0),
    (8.0, 3.0),
    (4.0, 3.0),
    (4.0, 4.0),
    (0.0, 4.0),
  ])
  assert_true(made(dumbbell, sources, 1.0) is None)
  assert_true(made(dumbbell, sources, 0.9) == Some(12))
}

///|
test "the free end of an offset arc meets a circle" {
  let sk = @sketch.Sketch::new()
  sk.add_arc(v(4.0, 20.0), v(21.0, 20.0), v(-13.0, 20.0), id="a1") |> ignore
  let c1 = sk.add_circle(v(16.0, 6.0), 5.0, id="c1")
  fix(sk, ["a1", "c1"])
  let held = sk.copy()
  offset_of(held, [("a1", true)], 2.0) |> ignore
  assert_eq(solved(held).dof, 0)
  let out = offset_of(sk, [("a1", true)], 2.0, free_ends=true)[0]
  let k = drive_offset(sk, out)
  assert_eq(solved(sk).dof, 2)
  let (start, _) = ends(sk, curve_no(sk, out))
  assert_eq(constrain(sk, PointOnCurve(p=start, c=c1)).1, 1)
  let check = (distance : Double) => {
    let (a, b) = span(sk, out)
    let centre = center(sk, curve_no(sk, out))
    near(sk.offset_distance(out).unwrap_or(0.0), distance, 1.0e-9)
    near(dist(a, centre), 17.0 - distance, 1.0e-6)
    near(dist(b, centre), 17.0 - distance, 1.0e-6)
    near(dist(a, v(16.0, 6.0)), 5.0, 1.0e-6)
  }
  check(2.0)
  near2(at(sk, start), v(16.0, 11.0), 1.0e-6)
  for distance in [3.0, 2.0] {
    assert_true(change(sk, k, distance).ok())
    check(distance)
  }
}

///|
test "free offset ends slide on a line and an arc but the join stays tangent" {
  let sk = @sketch.Sketch::new()
  let corner = sk.add_point(v(40.0, 0.0))
  let start = sk.add_point(v(0.0, 0.0))
  sk.add_line_pts(start, corner, id="l1") |> ignore
  sk.add_arc(v(40.0, 12.0), v(40.0, 0.0), v(52.0, 12.0), a=corner, id="a1")
  |> ignore
  let l2 = sk.add_line(v(-5.0, -5.0), v(-5.0, 10.0), id="l2")
  let l3 = sk.add_line(v(40.0, 16.0), v(60.0, 16.0), id="l3")
  fix(sk, ["l1", "a1", "l2", "l3"])
  let out = offset_of(sk, [("l1", true), ("a1", true)], 2.0, free_ends=true)
  let k = drive_offset(sk, out[0])
  assert_eq(solved(sk).dof, 2)
  let first = ends(sk, curve_no(sk, out[0])).0
  let last = ends(sk, curve_no(sk, out[1])).1
  constrain(sk, PointOnCurve(p=first, c=l2)) |> ignore
  assert_eq(constrain(sk, PointOnCurve(p=last, c=l3)).1, 0)
  for distance in [2.0, 4.0] {
    assert_true(change(sk, k, distance).ok())
    let (a, b) = span(sk, out[0])
    let (c, d) = span(sk, out[1])
    near2(a, v(-5.0, distance), 1.0e-6)
    assert_true(b == c)
    near2(b, v(40.0, distance), 1.0e-6)
    near(d.y, 16.0, 1.0e-6)
    near(dist(d, v(40.0, 12.0)), 12.0 - distance, 1.0e-6)
  }
}

///|
/// Ends in line with the sources' would meet the corner at 10 mm. The actual ones still
/// span both legs; at 20 mm the second leg does collapse.
test "free offset ends determine when a corner collapses" {
  let sk = @sketch.Sketch::new()
  let sources = outline(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)])
  let l3 = sk.add_line(v(-20.0, -5.0), v(-20.0, 30.0), id="l3")
  let l4 = sk.add_line(v(-10.0, 20.0), v(15.0, 20.0), id="l4")
  fix(sk, ["l1", "l2", "l3", "l4"])
  let out = offset_of(sk, sources, 2.0, free_ends=true)
  let k = drive_offset(sk, out[0])
  let (a, _) = ends(sk, curve_no(sk, out[0]))
  let (_, d) = ends(sk, curve_no(sk, out[1]))
  constrain(sk, PointOnCurve(p=a, c=l3)) |> ignore
  constrain(sk, PointOnCurve(p=d, c=l4)) |> ignore
  assert_true(change(sk, k, 10.0).ok())
  let (a, b) = span(sk, out[0])
  let (c, d) = span(sk, out[1])
  near2(a, v(-20.0, 10.0), 1.0e-6)
  near2(b, v(0.0, 10.0), 1.0e-6)
  assert_true(b == c)
  near2(d, v(0.0, 20.0), 1.0e-6)
  let collapsed = try change(sk.copy(), k, 20.0) catch {
    _ => true
  } noraise {
    report => !report.ok()
  }
  assert_true(collapsed)
}

///|
test "free offset ends only affect open chains" {
  let sk = @sketch.Sketch::new()
  sk.add_line(v(0.0, 0.0), v(10.0, 0.0), id="l1") |> ignore
  let l2 = sk.add_line(v(13.0, -5.0), v(13.0, 5.0), id="l2")
  sk.add_circle(v(30.0, 0.0), 5.0, id="c1") |> ignore
  fix(sk, ["l1", "l2", "c1"])
  let lines = []
  for d in [2.0, -2.0] {
    lines.push((offset_of(sk, [("l1", true)], d, free_ends=true)[0], d))
    offset_of(sk, [("c1", true)], d, free_ends=true) |> ignore
  }
  // Only the two lines gain freedom.
  assert_eq(solved(sk).dof, 4)
  for entry in lines {
    let (line, height) = entry
    let (_, end) = ends(sk, curve_no(sk, line))
    constrain(sk, PointOnCurve(p=end, c=l2)) |> ignore
    near2(at(sk, end), v(13.0, height), 1.0e-6)
  }
}

///|
/// A fixed line from (0, 0) to (40, 0) and a fixed arc tangent to it round (40, 12),
/// offset 3 mm as `l2` and `a2`; the two offset curves and the offset's dimension.
fn tangent_chain_offset() -> (@sketch.Sketch, Array[String], String) raise {
  let sk = @sketch.Sketch::new()
  let start = sk.add_point(v(0.0, 0.0))
  let corner = sk.add_point(v(40.0, 0.0))
  let l = sk.add_line_pts(start, corner, id="l1")
  let a = sk.add_arc(
    v(40.0, 12.0),
    v(40.0, 0.0),
    v(52.0, 12.0),
    a=corner,
    id="a1",
  )
  sk.add_constraint(Tangent(a=l, b=a)) |> ignore
  fix(sk, ["l1", "a1"])
  let out = offset_of(sk, [("l1", true), ("a1", true)], 3.0)
  let k = drive_offset(sk, out[0])
  (sk, out, k)
}

///|
/// The height of the offset line and the radius of the offset arc, checked to be still
/// one offset at `d`.
fn chain_offset(
  sk : @sketch.Sketch,
  out : Array[String],
  d : Double,
) -> Unit raise {
  let (a, b) = span(sk, out[0])
  let (c, e) = span(sk, out[1])
  assert_true(
    curve_of(sk, out[1]).kind is Arc(c~, ..) &&
    curve_of(sk, "a1").kind is Arc(c=centre, ..) &&
    c == centre,
  )
  near2(a, v(0.0, d), 1.0e-6)
  near2(b, v(40.0, d), 1.0e-6)
  near2(c, b, 1.0e-6)
  near2(e, v(52.0 - d, 12.0), 1.0e-6)
}

///|
test "an offset's distance turns driven and other constraints set it" {
  let (sk, out, k) = tangent_chain_offset()
  chain_offset(sk, out, 3.0)
  let measured = (sk : @sketch.Sketch) => {
    constraint_of(sk, k).kind.value().unwrap_or(0.0)
  }
  constraint_of(sk, k).driven = true
  let free = settle(sk, sk.driving_values())
  // Nothing sets the distance yet.
  assert_eq(free.dof, 1)
  chain_offset(sk, out, 3.0)
  near(measured(sk), 3.0, 1.0e-9)
  let before = sk.copy()

  let l3 = sk.add_line(v(0.0, 8.0), v(40.0, 8.0), id="l3")
  fix(sk, ["l3"])
  let p = ends(sk, curve_no(sk, out[0])).0
  let (d, dof) = constrain(sk, PointLineDistance(p~, l=l3, value=3.0))
  assert_eq(dof, 0)
  chain_offset(sk, out, 5.0)
  near(measured(sk), 5.0, 1.0e-6)
  assert_true(change(sk, d, 2.0).ok())
  chain_offset(sk, out, 6.0)
  near(measured(sk), 6.0, 1.0e-6)
  near(sk.offset_distance(out[0]).unwrap_or(0.0), 6.0, 1.0e-6)

  // Tangent to a fixed circle of radius 1 round (20, 9).
  let sk = before.copy()
  let c = sk.add_circle(v(20.0, 9.0), 1.0, id="c1")
  fix(sk, ["c1"])
  let l = curve_no(sk, out[0])
  assert_eq(constrain(sk, Tangent(a=l, b=c)).1, 0)
  chain_offset(sk, out, 8.0)

  // Driving again, it holds the distance it measured.
  let sk = before
  constraint_of(sk, k).driven = false
  assert_eq(settle(sk, sk.driving_values()).dof, 0)
  chain_offset(sk, out, 3.0)
}

///|
/// A driven distance needs lines, arcs or a circle, and one dimension.
test "a rounded offset's distance cannot be driven, nor dimensioned twice" {
  let (sk, sources) = rounded(2.0)
  let made = sk.add_convex_offset(sources, 1.4)
  let k = drive_offset(sk, made.curves[0])
  constraint_of(sk, k).driven = true
  let reason = refused_unchanged(sk, () => sk.refresh_offsets())
  assert_true(reason.contains("can have a driven distance"))
  let (sk, out, _) = tangent_chain_offset()
  drive_offset(sk, out[1]) |> ignore
  let reason = refused_unchanged(sk, () => sk.refresh_offsets())
  assert_true(reason.contains("exactly one distance dimension"))
  assert_true(
    refusal(() => {
      sk.add_constraint(OffsetDistance(output="l1", value=3.0, reverse=false))
      |> ignore
      0
    })
    is Some(_),
  )
}

///|
/// A 65 by 94 rectangle round the origin, its width dimensioned, offset 4 inward. The
/// outputs are named as the sources, in order.
fn framed() -> (@sketch.Sketch, Array[String]) raise {
  let sk = @sketch.Sketch::new()
  let sources = outline(
    sk,
    [v(-32.5, -47.0), v(32.5, -47.0), v(32.5, 47.0), v(-32.5, 47.0)],
    closed=true,
  )
  let l = (i : Int32) => curve_no(sk, "l\{i}")
  hold_all(sk, [
    Horizontal(l=l(1)),
    Vertical(l=l(2)),
    Horizontal(l=l(3)),
    Vertical(l=l(4)),
    Length(l=l(1), value=65.0),
  ])
  |> ignore
  // Centred on the origin by a diagonal.
  let (a, _) = ends(sk, l(1))
  let (c, _) = ends(sk, l(3))
  let diagonal = sk.add_line_pts(a, c, id="diagonal")
  sk.curves[diagonal].construction = true
  sk.add_constraint(Midpoint(p=0, l=diagonal)) |> ignore
  let out = offset_of(sk, sources, 4.0, closed=true)
  drive_offset(sk, out[0]) |> ignore
  (sk, out)
}

///|
/// The offset's upright side takes a driving dimension, and the rectangle follows it
/// with the offset still 4 inside it (#32863).
test "an offset side takes a driving dimension and its source follows" {
  let (sk, out) = framed()
  assert_eq(solved(sk).dof, 1)
  let follows = (sk : @sketch.Sketch, inner : Double) => {
    near(length_of(sk, out[1]), inner, 1.0e-6)
    near(length_of(sk, "l2"), inner + 8.0, 1.0e-6)
    near(length_of(sk, "l1"), 65.0, 1.0e-6)
    near(length_of(sk, out[0]), 57.0, 1.0e-6)
    near(sk.offset_distance(out[0]).unwrap_or(0.0), 4.0, 1.0e-9)
  }
  let side = curve_no(sk, out[1])
  let (d, dof) = constrain(sk, Length(l=side, value=80.0))
  assert_eq(dof, 0)
  follows(sk, 80.0)
  assert_true(change(sk, d, 70.0).ok())
  follows(sk, 70.0)
  // Without the dimension the height is free again and the offset held as before.
  sk.constraints.retain(c => c.id != d)
  assert_eq(settle(sk, sk.driving_values()).dof, 1)
  follows(sk, 70.0)
  // A reference dimension there measures, and turns driving.
  let (sk, _) = framed()
  let r = sk.add_constraint(Length(l=side, value=1.0))
  constraint_of(sk, r).driven = true
  solved(sk) |> ignore
  near(constraint_of(sk, r).kind.value().unwrap_or(0.0), 86.0, 1.0e-6)
  constraint_of(sk, r).driven = false
  assert_eq(settle(sk, sk.driving_values()).dof, 0)
  follows(sk, 86.0)
}

///|
/// Only a dimension of the offset's own geometry moves its source: a point dimensioned
/// from an offset side moves itself.
test "a point dimensioned to an offset side moves and the source keeps its size" {
  for side in [0, 2] {
    let (sk, out) = framed()
    let p = sk.add_point(v(0.0, 80.0))
    constrain(sk, PointLineDistance(p~, l=curve_no(sk, out[side]), value=40.0))
    |> ignore
    near(length_of(sk, "l2"), 94.0, 1.0e-6)
    near(length_of(sk, out[1]), 86.0, 1.0e-6)
    near(length_of(sk, "l1"), 65.0, 1.0e-6)
    near(length_of(sk, out[0]), 57.0, 1.0e-6)
    assert_true(dist(at(sk, p), v(0.0, 80.0)) > 1.0)
  }
}

///|
/// The Parallel between each source line and its copy is the offset's to keep: solved,
/// it pinned the source to the direction the copy is held in (#4464).
test "an offset leaves its source lines free to turn" {
  let (sk, sources) = outlined([
    (-2.0, 38.9),
    (36.7, 17.1),
    (-5.0, 0.0),
    (57.7, -17.7),
    (-7.6, -25.7),
    (-22.0, 21.3),
  ])
  let mut angle = ""
  for pair in [(6, 1), (1, 2), (2, 3), (4, 5)] {
    let (a, b) = (curve_no(sk, "l\{pair.0}"), curve_no(sk, "l\{pair.1}"))
    let kind : @sketch.ConstraintKind = Angle(a~, b~, value=0.0, flip=false)
    guard! sk.measure(kind) is Some(value)
    angle = sk.add_constraint(kind.with_value(value))
  }
  assert_eq(solved(sk).dof, 8)
  let out = offset_of(sk, sources, -2.0, closed=true)
  assert_eq(solved(sk).dof, 8)
  let follows = () => {
    for i, id in out {
      let (a, b) = span(sk, "l\{i + 1}")
      let (c, d) = span(sk, id)
      let n = perp(b - a).scale(1.0 / dist(a, b))
      near(dot(n, c - a).abs(), 2.0, 1.0e-6)
      near(dot(n, d - a).abs(), 2.0, 1.0e-6)
    }
  }
  follows()
  assert_eq(constrain(sk, Horizontal(l=curve_no(sk, "l4"))).1, 7)
  follows()
  let (a, b) = span(sk, "l4")
  near(a.y, b.y, 1.0e-7)
  let want = if constraint_of(sk, angle).kind.value() is Some(v) && v < 0.0 {
    -HALF_PI
  } else {
    HALF_PI
  }
  assert_true(change(sk, angle, want).ok())
  follows()
}

///|
/// An offset arc shares its source's centre and its ends are held while the sketch
/// solves. Its own condition tied that centre to the middle of the held ends (#6569).
test "an offset slot still moves with the dimension that places it" {
  let build = (offset : Bool) => {
    let sk = @sketch.Sketch::new()
    let l = sk.add_line(v(0.0, 20.0), v(0.0, 10.0), id="guide")
    let (top, p0) = ends(sk, l)
    sk.points[top].fixed = true
    let place = sk.add_constraint(Length(l~, value=10.0))
    sk.add_constraint(Vertical(l~)) |> ignore
    let p1 = sk.add_point(v(8.0, 10.0))
    let nodes = []
    for p in [v(0.0, 8.5), v(8.0, 8.5), v(8.0, 11.5), v(0.0, 11.5)] {
      nodes.push(sk.add_point(p))
    }
    let bottom = sk.add_line_pts(nodes[0], nodes[1], id="bottom")
    let right = sk.add_arc(
      v(8.0, 10.0),
      v(8.0, 8.5),
      v(8.0, 11.5),
      c=p1,
      a=nodes[1],
      b=nodes[2],
      id="right",
    )
    let top = sk.add_line_pts(nodes[2], nodes[3], id="top")
    let left = sk.add_arc(
      v(0.0, 10.0),
      v(0.0, 11.5),
      v(0.0, 8.5),
      c=p0,
      a=nodes[3],
      b=nodes[0],
      id="left",
    )
    hold_all(sk, [
      Tangent(a=bottom, b=right),
      Tangent(a=right, b=top),
      Tangent(a=top, b=left),
      Tangent(a=left, b=bottom),
      Equal(a=left, b=right),
    ])
    |> ignore
    let out = if offset {
      let sources = ["bottom", "right", "top", "left"].map(id => (id, true))
      offset_of(sk, sources, -1.0, closed=true)
    } else {
      []
    }
    let dof = solved(sk).dof
    assert_true(change(sk, place, 8.0).ok())
    (sk, dof, out)
  }
  let (plain, without, _) = build(false)
  let (sk, dof, out) = build(true)
  assert_eq(dof, without)
  for i, p in plain.points {
    near2(at(sk, i), p.pos, 1.0e-9)
  }
  for pair in [("right", out[1]), ("left", out[3])] {
    let (source, output) = (curve_no(sk, pair.0), curve_no(sk, pair.1))
    assert_true(center(sk, source) == center(sk, output))
    near(radius(sk, output) - radius(sk, source), 1.0, 1.0e-6)
  }
}

///|
/// A line from the origin up to (0, 50), its offset 2 mm to the left, and a cap from the
/// one's end to the other's.
fn capped_line_offset(fixed_cap : Bool) -> (@sketch.Sketch, String) raise {
  let sk = @sketch.Sketch::new()
  let end = sk.add_point(v(0.0, 50.0), id="end")
  let oa = sk.add_point(v(-2.0, 0.0), id="oa")
  let ob = sk.add_point(v(-2.0, 50.0), id="ob")
  let centre = sk.add_point(v(-1.0, 50.0), id="center")
  let cap_end = sk.add_point(v(-2.0, 50.0), id="cap_end")
  sk.points[oa].fixed = true
  sk.points[ob].fixed = true
  sk.points[cap_end].fixed = fixed_cap
  let source = sk.add_line_pts(0, end, id="source")
  let offset = sk.add_line_pts(oa, ob, id="offset")
  let cap = sk.add_arc(
    v(-1.0, 50.0),
    v(0.0, 50.0),
    v(-2.0, 50.0),
    c=centre,
    a=end,
    b=cap_end,
    id="cap",
  )
  let ids = hold_all(sk, [
    Vertical(l=source),
    Length(l=source, value=50.0),
    Tangent(a=source, b=cap),
    Tangent(a=offset, b=cap),
    Coincident(p=ob, q=cap_end),
  ])
  sk.offsets.push({
    sources: [("source", true)],
    outputs: ["offset"],
    distance: 2.0,
    closed: false,
    free_ends: false,
    topology: None,
  })
  (sk, ids[1])
}

///|
/// The cap joins the source to the offset's held end, so solving against the old end
/// first makes every change of the length look contradictory (#4823).
test "a tangent cap follows its offset when the source length changes" {
  let (sk, length) = capped_line_offset(false)
  for height in [60.0, 40.0, 70.0] {
    let report = change(sk, length, height)
    assert_true(report.keeps_orientation(), msg=@debug.to_string(report))
    assert_true(report.fully_constrained())
    for
      want in [
        ("origin", v(0.0, 0.0)),
        ("end", v(0.0, height)),
        ("oa", v(-2.0, 0.0)),
        ("ob", v(-2.0, height)),
        ("center", v(-1.0, height)),
        ("cap_end", v(-2.0, height)),
      ] {
      guard! sk.point_index(want.0) is Some(p)
      near2(at(sk, p), want.1, 1.0e-6, what=want.0)
    }
    assert_eq(sk.constraints.length(), 5)
    assert_eq(sk.offsets.length(), 1)
  }
  // Fixed at the old height, the cap still refuses the change.
  let (sk, length) = capped_line_offset(true)
  assert_false(change(sk, length, 60.0).ok())
}

///|
/// Two source arcs of radii 3 and 6 touch from outside; their offsets share their
/// centres, and a cap of radius 1 closes the gap of 2 mm. One jump used to stretch the
/// cap onto another tangency branch.
test "a cap on an offset arc keeps its radius through large length edits" {
  let dy = 65.0.sqrt()
  let end_dy = 11.0.sqrt()
  let sk = @sketch.Sketch::new()
  let places = [
    ("end", v(0.0, 50.0), false),
    ("bend_center", v(3.0, 50.0), false),
    ("bend_join", v(3.0 + 4.0 / 3.0, 50.0 - dy / 3.0), false),
    ("tip_center", v(7.0, 50.0 - dy), false),
    ("tip_end", v(2.0, 50.0 - dy - end_dy), false),
    ("oa", v(-2.0, 0.0), true),
    ("ob", v(-2.0, 50.0), true),
    ("offset_join", v(3.0 + 20.0 / 9.0, 50.0 - dy * 5.0 / 9.0), true),
    ("offset_end", v(7.0 - 10.0 / 3.0, 50.0 - dy - end_dy * 2.0 / 3.0), true),
    ("cap_center", v(7.0 - 25.0 / 6.0, 50.0 - dy - end_dy * 5.0 / 6.0), false),
    ("cap_end", v(7.0 - 10.0 / 3.0, 50.0 - dy - end_dy * 2.0 / 3.0), false),
  ]
  for place in places {
    let p = sk.add_point(place.1, id=place.0)
    sk.points[p].fixed = place.2
  }
  let arc = (id : String, c : Int32, a : Int32, b : Int32) => {
    sk.add_arc(at(sk, c), at(sk, a), at(sk, b), c~, a~, b~, id~)
  }
  let source = sk.add_line_pts(0, 1, id="source")
  let bend = arc("bend", 2, 3, 1)
  let tip = arc("tip", 4, 3, 5)
  sk.add_line_pts(6, 7, id="offset") |> ignore
  arc("bend_offset", 2, 8, 7) |> ignore
  arc("tip_offset", 4, 8, 9) |> ignore
  let cap = arc("cap", 10, 5, 11)
  let ids = hold_all(sk, [
    Vertical(l=source),
    Length(l=source, value=50.0),
    Tangent(a=source, b=bend),
    Tangent(a=bend, b=tip),
    LineCircleDistance(l=source, c=tip, value=1.0, inside=false, far=false),
    Radius(c=bend, value=3.0),
    Radius(c=tip, value=6.0),
    PointLineDistance(p=5, l=source, value=2.0),
    Tangent(a=tip, b=cap),
    Coincident(p=9, q=11),
  ])
  sk.offsets.push({
    sources: [("source", true), ("bend", false), ("tip", true)],
    outputs: ["offset", "bend_offset", "tip_offset"],
    distance: 2.0,
    closed: false,
    free_ends: false,
    topology: None,
  })
  let initial = sk.copy()
  for height in [55.0, 60.0, 70.0, 40.0] {
    let report = change(sk, ids[1], height)
    assert_true(
      report.keeps_orientation() && report.fully_constrained(),
      msg="\{height}: \{@debug.to_string(report)}",
    )
    for i, p in initial.points {
      let shift = if p.id == "origin" || p.id == "oa" {
        0.0
      } else {
        height - 50.0
      }
      near2(at(sk, i), p.pos + v(0.0, shift), 1.0e-6, what="\{height} \{p.id}")
      // The holds of the retry are not kept.
      assert_eq(sk.points[i].fixed, p.fixed)
    }
    assert_eq(sk.constraints.length(), 10)
  }
}

///|
/// The points an offset holds, what its distance is shown between, and what removing a
/// source or a copy does to it.
test "an offset holds its points until it is over" {
  let (sk, sources) = outlined([
    (0.0, 0.0),
    (20.0, 0.0),
    (20.0, 10.0),
    (0.0, 10.0),
  ])
  let out = offset_of(sk, sources, 2.0, closed=true)
  drive_offset(sk, out[0]) |> ignore
  let (a, _) = ends(sk, curve_no(sk, out[0]))
  assert_true(sk.points[a].fixed)
  assert_true(sk.offset_pinned_point_curve(a) == Some(out[0]))
  let (s, _) = ends(sk, 0)
  assert_true(sk.offset_pinned_point_curve(s) is None)
  let pinned = Array::make(sk.points.length(), false)
  sk.mark_offset_pinned_points(pinned)
  assert_eq(pinned, sk.points.map(p => p.fixed && p.id != "origin"))
  guard! sk.offset_dimension_points(out[0]) is Some((p, q))
  near2(p, v(10.0, 0.0), 1.0e-9)
  near2(q, v(10.0, 2.0), 1.0e-9)
  // Without a source, its record stays and the next refresh refuses it.
  let broken = sk.copy()
  broken.remove_curves([0])
  assert_eq(broken.offsets.length(), 1)
  let reason = refused_unchanged(broken, () => broken.refresh_offsets())
  assert_true(reason.contains("vanished"))
  // Released first, its curves stay as plain geometry and the dimension goes.
  let released = sk.copy()
  released.release_offsets_following(["l1"])
  released.remove_curves([0])
  assert_true(released.offsets.is_empty())
  assert_eq(released.curves.length(), 7)
  assert_true(
    released.points.all(p => p.id == "origin" || !p.fixed) &&
    released.constraints.all(c => !(c.kind is OffsetDistance(..))),
  )
  // So do the others when one of its own curves goes.
  sk.remove_curves([curve_no(sk, out[1])])
  assert_true(sk.offsets.is_empty())
  assert_true(
    sk.points.all(p => p.id == "origin" || !p.fixed) &&
    sk.constraints.all(c => !(c.kind is OffsetDistance(..))),
  )
}

///|
/// A line that leaves an arc in its middle, tangent to it, meets the arc's offset with its
/// own, though the two are not one chain.
test "a tangent line's offset ends on the offset of the arc it leaves" {
  let sk = @sketch.Sketch::new()
  let host = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(-10.0, 0.0), id="host")
  let contact = sk.add_point(v(0.0, 10.0))
  let end = sk.add_point(v(-15.0, 10.0))
  let spur = sk.add_line_pts(contact, end, id="spur")
  hold_all(sk, [PointOnCurve(p=contact, c=host), Tangent(a=spur, b=host)])
  |> ignore
  let round = offset_of(sk, [("host", true)], -2.0)
  // The spur runs the way the arc does, whose left is inside.
  let line = offset_of(sk, [("spur", true)], -2.0)
  let (a, _) = ends(sk, curve_no(sk, line[0]))
  let centre = center(sk, curve_no(sk, round[0]))
  near(dist(at(sk, a), centre), 12.0, 1.0e-9)
  near2(at(sk, a), v(0.0, 12.0), 1.0e-9)
  // On the other side of the line, 4 mm away, it is left alone.
  sk.offsets[1].distance = 2.0
  sk.refresh_offsets()
  near2(at(sk, a), v(0.0, 8.0), 1.0e-9)
}

///|
/// Curves and points of `sk` again, all under new ids; the ids by the old ones.
fn duplicate(sk : @sketch.Sketch) -> Map[String, String] raise {
  let ids : Map[String, String] = Map([])
  let points = sk.points.copy()
  let place = []
  for p in points {
    let i = sk.add_point(p.pos + v(100.0, 0.0))
    place.push(i)
    ids[p.id] = sk.points[i].id
  }
  for c in sk.curves.copy() {
    let i = match c.kind {
      Line(a~, b~) => sk.add_line_pts(place[a], place[b])
      Arc(c~, a~, b~) =>
        sk.add_arc(
          at(sk, place[c]),
          at(sk, place[a]),
          at(sk, place[b]),
          c=place[c],
          a=place[a],
          b=place[b],
        )
      other => fail("cannot copy \{@debug.to_string(other)}")
    }
    ids[c.id] = sk.curves[i].id
  }
  ids
}

///|
test "copied offsets follow the copies, retired corners among them" {
  let (sk, sources) = rounded(1.0)
  let made = sk.add_convex_offset(sources, 1.4)
  let plain = offset_of(sk, sources, -1.0, closed=true)
  let all = Set(sk.curves.map(c => c.id))
  let copied = sk.offsets_among(all)
  assert_true(
    copied.owns_output(made.curves[0]) && copied.owns_output(plain[0]),
  )
  let retired = topology(sk, 0).roles.filter(r => r.retired).map(r => r.output)
  assert_eq(retired.length(), 4)
  assert_true(retired.all(id => copied.owns_output(id)))
  // Copied in part, it is no offset.
  all.remove(made.curves[0])
  assert_false(sk.offsets_among(all).owns_output(made.curves[0]))
  let ids = duplicate(sk)
  sk.add_copied_offsets(copied, ids)
  assert_eq(sk.offsets.length(), 4)
  assert_true(retired.all(id => ids.contains(id)))
  sk.validate_offset_topologies()
  // The copy's sources grow round corners: its own arcs come back.
  for i, at in rounded_at(2.0) {
    guard! ids.get("source-p\{i}") is Some(id) && sk.point_index(id) is Some(p)
    sk.points[p].pos = at + v(100.0, 0.0)
  }
  sk.refresh_offsets()
  assert_eq(sk.offsets[0].outputs, made.curves)
  assert_eq(sk.offsets[2].outputs.length(), 8)
  near(profile_area(sk, sk.offsets[2].outputs), rounded_inner_area, 1.0e-8)
  // An id with no copy is refused.
  assert_true(
    refusal(() => {
      sk.add_copied_offsets(copied, Map([]))
      0
    })
    is Some(_),
  )
}

///|
/// A circle tangent to a line whose ends are moved far: it stays on its side when it is
/// walked there, and what cannot be walked is refused.
test "moved fixed points are walked to where they are" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(20.0, 0.0), id="l")
  fix(sk, ["l"])
  let c = sk.add_circle(v(10.0, 3.0), 3.0)
  let centre = curve_of(sk, sk.curves[c].id).kind.point_ids()[0]
  hold_all(sk, [Tangent(a=l, b=c), Radius(c~, value=3.0)]) |> ignore
  let stored = sk.copy()
  let old = sk.driving_values()
  assert_true(sk.solve_after_link_move(stored, old) is None)
  for p in [ends(sk, l).0, ends(sk, l).1] {
    sk.points[p].pos = at(sk, p) + v(0.0, 40.0)
  }
  guard! sk.solve_after_link_move(stored, old) is Some(report)
  assert_true(report.ok())
  near(at(sk, centre).y, 43.0, 1.0e-6)
  assert_true(sk.side_flips_from_stored(stored).is_empty())
  sk.points[centre].pos = v(10.0, 37.0)
  assert_eq(sk.side_flips_from_stored(stored).length(), 1)
  assert_eq(sk.flips_from_stored(stored).length(), 1)
}

///|
/// The port's own: groups and offsets come from separate parts of the solver.
test "an offset follows the group its sources are in" {
  for scale in [@sketch.GroupScale::Fixed, Free] {
    let (sk, sources) = outlined([
      (10.0, 5.0),
      (50.0, 5.0),
      (50.0, 25.0),
      (10.0, 25.0),
    ])
    let made = sk.make_group(sources.map(s => s.0), scale)
    let outputs = offset_of(sk, sources, 2.0, closed=true)
    assert_true(sk.solve().ok())
    let why = refused_unchanged(sk, () => {
      sk.make_group([outputs[0]], Fixed) |> ignore
    })
    assert_true(why.contains("output of an offset"), msg=why)
    // The group is placed at an angle, and a free one doubled.
    let axis = curve_no(sk, made.axis)
    guard! sk.point_index(made.origin) is Some(o)
    constrain(sk, Coincident(p=o, q=0)) |> ignore
    constrain(sk, LineAngle(l=axis, value=0.4)) |> ignore
    let size = if scale is Free {
      constrain(sk, Length(l=curve_no(sk, sources[0].0), value=80.0)) |> ignore
      2.0
    } else {
      1.0
    }
    near(length_of(sk, sources[1].0), 20.0 * size, 1.0e-8)
    let grown = length_of(sk, outputs[0]) - length_of(sk, sources[0].0)
    near(grown.abs(), 4.0, 1.0e-8)
    for i, s in sources {
      let (a, b) = span(sk, s.0)
      let (c, d) = span(sk, outputs[i])
      let along = b - a
      for p in [c, d] {
        let (off, across) = (p - a, perp(along))
        let apart = (off.x * across.x + off.y * across.y).abs() / dist(a, b)
        near(apart, 2.0, 1.0e-8)
      }
    }
    sk.validate_groups()
    sk.validate_offset_topologies()
  }
}
