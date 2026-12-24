// Saving a sketch and opening it again. The tests of repairs and of damaged designs
// are ported from `crates/doc/src/format.rs`, around a sketch alone instead of a
// design; the others from `crates/sketch/src/tests.rs`, `line_circle_tests.rs`,
// `circle_edge_tests.rs`, `virtual_corner_tests.rs` and `curves.rs`.

///|
/// The sketch saved and read again.
fn reopened(sk : @sketch.Sketch) -> @sketch.Sketch raise {
  @sketch.Sketch::from_json(@json.parse(sk.save(), preserve_number_repr=true))
}

///|
/// The saved sketch, to change.
fn saved(sk : @sketch.Sketch) -> Json raise {
  @json.parse(sk.save(), preserve_number_repr=true)
}

///|
fn field(value : Json, name : String) -> Json {
  guard! value is Object(fields)
  fields.get(name).unwrap_or(null)
}

///|
fn set_field(value : Json, name : String, to : Json) -> Unit {
  guard! value is Object(fields)
  fields[name] = to
}

///|
fn drop_field(value : Json, name : String) -> Json {
  guard! value is Object(fields)
  guard! fields.get(name) is Some(old)
  fields.remove(name)
  old
}

///|
fn items(value : Json, name : String) -> Array[Json] {
  guard! field(value, name) is Array(items)
  items
}

///|
fn copied(value : Json) -> Json raise {
  @json.parse(value.stringify(), preserve_number_repr=true)
}

///|
/// What opening `value` says is wrong with it.
fn damage_said(value : Json) -> String raise {
  let why : Result[Unit, @sketch.SketchError] = try
    @sketch.Sketch::open(value.stringify())
  catch {
    e => Err(e)
  } noraise {
    _ => Ok(())
  }
  guard! why is Err(e)
  guard! e is Invalid(text)
  assert_true(text.has_prefix("damaged design: "), msg=text)
  text
}

///|
/// The points and orientations of the design the repair was written for, with other
/// coordinates.
fn tangent_line_fixture() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  for n in 1..<=15 {
    sk.add_point(v(n.to_double(), (n * n).to_double())) |> ignore
  }
  sk.add_curve(
    Spline(
      pts=[9, 8, 3, 4, 5, 6],
      control=false,
      degree=3,
      periodic=false,
      nurbs=None,
      handles=[10, 11, 15, 12, 13, 14],
    ),
    id="s1",
  )
  |> ignore
  for i, ab in [(9, 10), (8, 11), (3, 15), (4, 12), (5, 13), (14, 6)] {
    let line = sk.add_line_pts(ab.0, ab.1, id="h\{i + 1}")
    sk.curves[line].construction = true
    sk.curves[line].spline_handle_of = Some("s1")
  }
  sk
}

///|
fn curve_copy(sk : @sketch.Sketch, i : Int32, id : String) -> @sketch.Curve {
  { ..sk.curves[i], id, }
}

///|
fn named(sk : @sketch.Sketch, id : String) -> @sketch.Curve {
  guard! sk.curves.iter().find_first(c => c.id == id) is Some(c)
  c
}

///|
test "loading restores a missing spline tangent line without changing the curve" {
  let expected = tangent_line_fixture()
  let json = saved(expected)
  items(json, "curves").retain(c => field(c, "id") != "h3")
  let opened = @sketch.Sketch::open(json.stringify())
  assert_eq(opened.notes, [
    "spline s1 was missing 1 tangent line; it was restored",
  ])
  let sk = opened.sketch
  sk.validate_spline_handles()
  assert_true(
    sk.curves.any(c => {
      c.construction &&
      c.spline_handle_of == Some("s1") &&
      c.kind == Line(a=3, b=15)
    }),
  )
  assert_eq(sk.exact_pieces(0), expected.exact_pieces(0))
  assert_true(@sketch.Sketch::open(sk.save()).notes.is_empty())
}

///|
test "repair multiple splines and surviving guides" {
  let sk = tangent_line_fixture()
  sk.curves.push(curve_copy(sk, 0, "s2"))
  sk.curves.retain(c => c.id != "h1" && c.id != "h3")
  let surviving = { ..named(sk, "h2"), id: "h2", }
  let constraint = sk.add_constraint(Horizontal(l=1))
  let notes = sk.repair_spline_handles()
  assert_eq(notes.length(), 2)
  sk.validate_spline_handles()
  assert_true(sk.curves.contains(surviving))
  assert_true(sk.constraints.any(c => c.id == constraint))
  assert_eq(
    Set::from_iter(sk.curves.iter().map(c => c.id)).length(),
    sk.curves.length(),
  )
}

///|
test "cut from round trips and an orphan is cleared" {
  let sk = tangent_line_fixture()
  let piece = curve_copy(sk, 1, "piece")
  piece.cut_from = Some("missing")
  let source = curve_copy(sk, 1, "src")
  source.link = Some("k1")
  let live = curve_copy(sk, 1, "live")
  live.cut_from = Some("src")
  sk.curves.append([piece, source, live])
  let back = reopened(sk)
  assert_eq(back, sk)
  assert_eq(named(back, "live").cut_from, Some("src"))
  for c in sk.curves {
    // The copies are lines the spline does not have.
    if c.id is ("piece" | "src" | "live") {
      c.spline_handle_of = None
    }
  }
  let opened = @sketch.Sketch::open(sk.save()).sketch
  assert_eq(named(opened, "piece").cut_from, None)
  assert_eq(named(opened, "live").cut_from, Some("src"))
}

///|
test "repair periodic and orphan guides" {
  let sk = tangent_line_fixture()
  guard! sk.curves[0].kind is Spline(pts~, handles~, ..)
  let round = curve_copy(sk, 0, "s1")
  round.kind = Spline(
    pts=[..pts, pts[0]],
    control=false,
    degree=3,
    periodic=true,
    nurbs=None,
    handles~,
  )
  sk.curves[0] = round
  sk.curves.retain(c => c.id != "h3")
  let orphan = curve_copy(sk, 1, "orphan")
  orphan.spline_handle_of = Some("missing")
  sk.curves.push(orphan)
  assert_eq(sk.repair_spline_handles(), [
    "1 tangent line belonged to no spline; it was kept as a construction line", "spline s1 was missing 1 tangent line; it was restored",
  ])
  sk.validate_spline_handles()
  let orphan = named(sk, "orphan")
  assert_true(orphan.construction && orphan.spline_guide_owner() is None)
}

///|
test "repair twenty thousand small splines" {
  let sk = tangent_line_fixture()
  let template = sk.curves.copy()
  sk.curves.clear()
  for n in 0..<20000 {
    for i, curve in template {
      if i == 3 {
        continue
      }
      let id = if i == 0 { "s\{n}" } else { "guide\{n}_\{i}" }
      let curve = { ..curve, id, }
      if i != 0 {
        curve.spline_handle_of = Some("s\{n}")
      }
      sk.curves.push(curve)
    }
  }
  assert_eq(sk.repair_spline_handles().length(), 20000)
  sk.validate_spline_handles()
}

///|
/// The original keeps such fields for the program that knows them; here opening says
/// which they are.
test "fields of a newer file are told of" {
  let json = saved(tangent_line_fixture())
  set_field(items(json, "curves")[0], "future_field", 42)
  set_field(json, "later", [])
  let opened = @sketch.Sketch::open(json.stringify())
  assert_eq(opened.unknown, ["curves[0].future_field", "later"])
  assert_true(@sketch.Sketch::open(opened.sketch.save()).unknown.is_empty())
}

///|
test "loading discards unrepairable spline handles" {
  for
    handles in [
      ([10, 11, 99, 12, 13, 14] : Json),
      [10, 11, 10, 12, 13, 14],
      [10, 11],
    ] {
    let json = saved(tangent_line_fixture())
    set_field(items(json, "curves")[0], "handles", handles)
    let opened = @sketch.Sketch::open(json.stringify())
    assert_eq(opened.notes, [
      "spline s1 had invalid tangent handles; its handles and tangent lines were removed, leaving a fit-point spline",
    ])
    let sk = opened.sketch
    sk.validate_spline_handles()
    guard! sk.curves[0].kind is Spline(handles=[], ..)
    assert_true(sk.curves.all(c => c.spline_handle_of is None))
  }
}

///|
/// Half of an offset spline's points moved onto one another.
test "aliased and missing offset geometry is refused" {
  let record : Json = {
    "source": "ellipse",
    "output": "offset",
    "forward": true,
    "distance": 2.0,
    "divisions": 8,
    "pieces": 4,
    "closed": true,
    "tolerance": 0.002,
    "certificate": 1,
  }
  let json = saved(@sketch.Sketch::new())
  set_field(json, "freeform_offsets", [record])
  damage_said(json) |> ignore
}

///|
/// Four points of a closed spline, on themselves alone.
fn closed_spline(extra : Map[String, Json]) -> Json {
  let point = (id : String, x : Int32, y : Int32) => {
    ({ "id": id, "pos": [x, y] } : Json)
  }
  let curve : Map[String, Json] = {
    "id": "closed",
    "type": "spline",
    "pts": [0, 1, 2, 3],
    "periodic": true,
  }
  for k, v in extra {
    curve[k] = v
  }
  {
    "points": [
      point("a", 0, 0),
      point("b", 10, 0),
      point("c", 0, 10),
      point("d", 0, 0),
    ],
    "curves": [Json::object(curve)],
    "constraints": [],
  }
}

///|
test "periodic markers are bounded" {
  @sketch.Sketch::open(closed_spline({}).stringify()) |> ignore
  for
    key, malformed in (
      { "periodic": "true", "control": "yes", "degree": 2, "pts": [0, 1, 2] } :
      Map[String, Json]) {
    damage_said(closed_spline(Map([(key, malformed)]))) |> ignore
  }
  damage_said(
    closed_spline({
      "pts": [
        0,
        1,
        2,
        Json::number(1.8446744073709552e19, repr="18446744073709551615"),
      ],
    }),
  )
  |> ignore
  damage_said(closed_spline({ "pts": Json::array(Array::make(501, 0)) }))
  |> ignore
  let open_control = closed_spline({ "control": true, "periodic": false })
  @sketch.Sketch::open(open_control.stringify()) |> ignore
}

///|
test "periodic file validation refuses damaged closed geometry" {
  let sk = @sketch.Sketch::new()
  let pts = [v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0), v(0.0, 0.0)].map(p => {
    sk.add_point(p)
  })
  sk.add_curve(
    Spline(pts~, control=false, degree=3, periodic=true, nurbs=None, handles=[]),
  )
  |> ignore
  assert_eq(@sketch.Sketch::open(sk.save()).sketch, sk)
  let json = saved(sk)
  let points = items(json, "points")
  set_field(points[pts[3]], "pos", [1, 0])
  assert_true(damage_said(json).contains("periodic"))
  set_field(points[pts[3]], "pos", [0, 0])
  set_field(points[pts[1]], "pos", [0, 0])
  assert_true(damage_said(json).contains("periodic"))
}

///|
test "freeform offset metadata is bounded" {
  let valid : Json = {
    "source": "ellipse",
    "output": "offset",
    "forward": true,
    "distance": 2.0,
    "divisions": 8,
    "pieces": 4,
    "closed": true,
    "tolerance": 0.002,
    "certificate": 1,
  }
  let huge : Json = Json::number(
    1.8446744073709552e19,
    repr="18446744073709551615",
  )
  let malformed = []
  for
    (key, value) in (
      [
        ("divisions", huge),
        ("pieces", huge),
        ("divisions", 3),
        ("distance", 0),
        ("tolerance", 0.003),
        ("certificate", 2),
        ("output", Json::string("x".repeat(513))),
        ("source", "offset"),
        ("unknown", true),
      ] : Array[(String, Json)]) {
    let record = copied(valid)
    set_field(record, key, value)
    malformed.push([record])
  }
  malformed.push(Array::make(129, valid))
  malformed.push([valid, valid])
  let cycle = copied(valid)
  set_field(cycle, "source", "offset")
  set_field(cycle, "output", "ellipse")
  malformed.push([valid, cycle])
  for records in malformed {
    let json = saved(@sketch.Sketch::new())
    set_field(json, "freeform_offsets", Json::array(records))
    damage_said(json) |> ignore
  }
}

///|
/// The original builds these past the caps too, without reading them.
test "oversized sketches are refused" {
  let sk = @sketch.Sketch::new()
  let mut previous = 0
  while sk.points.length() < @sketch.max_points() {
    let i = sk.add_point(v(0.001 * sk.points.length().to_double(), 0.0))
    sk.add_constraint(Coincident(p=previous, q=i)) |> ignore
    previous = i
  }
  assert_eq(@sketch.Sketch::open(sk.save()).sketch, sk)
  let repeated = (key : String, item : String, count : Int32) => {
    let text = StringBuilder()
    text.write_string("{")
    for other in ["points", "curves", "constraints"] {
      if other != key {
        text.write_string("\"\{other}\":[],")
      }
    }
    text.write_string("\"\{key}\":[\{item}")
    for _ in 1..<count {
      text.write_string(",")
      text.write_string(item)
    }
    text.write_string("]}")
    text.to_string()
  }
  for
    (key, item, cap) in [
      ("points", "{\"id\":\"p\",\"pos\":[0,0]}", @sketch.CEILING_POINTS),
      (
        "constraints",
        "{\"id\":\"k\",\"type\":\"fix\",\"p\":0}",
        @sketch.CEILING_CONSTRAINTS,
      ),
      (
        "curves",
        "{\"id\":\"l\",\"type\":\"line\",\"a\":0,\"b\":0}",
        @sketch.CEILING_CURVES,
      ),
    ] {
    let why : String = try
      @sketch.Sketch::open(repeated(key, item, cap + 1))
    catch {
      Invalid(why) => why
      _ => "another"
    } noraise {
      _ => "opened"
    }
    assert_eq(why, "damaged design: sketch too large")
  }
}

///|
test "a sketch past the default limit opens" {
  let points = Array::makei(@sketch.max_points() + 1, i => {
    (
      {
        "id": Json::string("p\{i + 1}"),
        "pos": [Json::number(i.to_double()), 0.0],
      } : Json)
  })
  let curves = Array::makei(@sketch.max_curves() + 1, i => {
    (
      {
        "id": Json::string("l\{i + 1}"),
        "type": "line",
        "a": Json::number((i % @sketch.max_points()).to_double()),
        "b": Json::number((i % @sketch.max_points() + 1).to_double()),
      } : Json)
  })
  let json : Json = {
    "points": Json::array(points),
    "curves": Json::array(curves),
    "constraints": [],
  }
  let sk = @sketch.Sketch::open(json.stringify()).sketch
  assert_eq(sk.points.length(), @sketch.max_points() + 1)
  assert_eq(sk.curves.length(), @sketch.max_curves() + 1)
}

///|
test "text that is no sketch is refused" {
  for
    (text, why) in [
      ("", ""),
      ("[]", ""),
      ("{\"points\":[]", ""),
      ("{\"points\":[],\"points\":[]}", ""),
      (
        "{\"points\":[{\"id\":\"p\",\"pos\":[1e400,0]}]}", "1e400 is out of range",
      ),
      (
        "{\"points\":[{\"id\":\"p\",\"pos\":[1000000001.0,0]}]}", "1000000001.0 is out of range",
      ),
      (
        "{\"points\":[{\"id\":\"p\",\"pos\":[1000000001,0]}]}", "1000000001 is out of range",
      ),
      ("{\"x\":" + "[".repeat(300) + "]".repeat(300) + "}", "nested too deeply"),
    ] {
    let said : String = try @sketch.Sketch::open(text) catch {
      Invalid(why) => why
      _ => "another"
    } noraise {
      _ => "opened"
    }
    assert_true(
      said.has_prefix("damaged design: ") && said.contains(why),
      msg="\{text}: \{said}",
    )
  }
}

///|
test "the line and circle dimension survives a round trip" {
  let (sk, l, c, _) = line_and_circle(v(20.0, 3.0), 5.0)
  sk.add_constraint(
    LineCircleDistance(l~, c~, value=2.0, inside=true, far=false),
  )
  |> ignore
  let json = saved(sk)
  guard! items(json, "constraints") is [.., last]
  assert_eq(field(last, "type"), "line_circle_distance")
  assert_eq(field(last, "inside"), true)
  assert_eq(@sketch.Sketch::from_json(json), sk)
  // `inside` is left out when false.
  sk.constraints[sk.constraints.length() - 1].kind = LineCircleDistance(
    l~,
    c~,
    value=2.0,
    inside=false,
    far=false,
  )
  guard! items(saved(sk), "constraints") is [.., last]
  assert_eq(field(last, "inside"), null)
}

///|
test "the circle dimensions survive a round trip" {
  let (sk, a, b, _) = two_circles(10.0, 4.0, 3.0)
  let p = sk.add_point(v(30.0, 0.0))
  sk.add_constraint(
    PointCircleDistance(
      p~,
      c=a,
      value=1.0,
      inside=true,
      far=false,
      axis=Aligned,
    ),
  )
  |> ignore
  sk.add_constraint(
    CircleCircleDistance(a~, b~, value=3.0, circles=Nested, axis=Aligned),
  )
  |> ignore
  let json = saved(sk)
  guard! items(json, "constraints") is [.., point, circles]
  assert_eq(field(point, "type"), "point_circle_distance")
  assert_eq(field(point, "inside"), true)
  assert_eq(field(circles, "type"), "circle_circle_distance")
  assert_eq(field(circles, "circles"), "nested")
  assert_eq(field(circles, "axis"), null)
  assert_eq(@sketch.Sketch::from_json(json), sk)
  let last = sk.constraints.length() - 1
  // What a dimension measures is written only where it is not the usual.
  for
    (circles, axis, name, along) in (
      [
        (Apart, Aligned, null, null),
        (Overall, Aligned, "overall", null),
        (Apart, Horizontal, null, "horizontal"),
        (Apart, Vertical, null, "vertical"),
      ] : Array[(@sketch.TwoCircles, @sketch.LinearAxis, Json, Json)]) {
    sk.constraints[last].kind = CircleCircleDistance(
      a~,
      b~,
      value=12.0,
      circles~,
      axis~,
    )
    let json = saved(sk)
    guard! items(json, "constraints") is [.., one]
    assert_eq(field(one, "circles"), name)
    assert_eq(field(one, "axis"), along)
    assert_eq(@sketch.Sketch::from_json(json), sk)
  }
  for far in [false, true] {
    sk.constraints[last].kind = PointCircleDistance(
      p~,
      c=a,
      value=1.0,
      inside=false,
      far~,
      axis=Aligned,
    )
    let json = saved(sk)
    guard! items(json, "constraints") is [.., one]
    assert_eq(field(one, "inside"), null)
    assert_eq(field(one, "far"), if far { true } else { null })
    assert_eq(@sketch.Sketch::from_json(json), sk)
  }
}

///|
test "virtual corners are the same in a saved copy" {
  let sk = @sketch.Sketch::new()
  let p = sk.add_point(v(10.0, 10.0))
  let horizontal = sk.add_line(v(0.0, 10.0), v(8.0, 10.0))
  let vertical = sk.add_line(v(10.0, 0.0), v(10.0, 7.0))
  sk.add_constraint(PointOnCurve(p~, c=vertical)) |> ignore
  sk.add_constraint(PointOnCurve(p~, c=horizontal)) |> ignore
  assert_eq(reopened(sk), sk)
}

///|
test "a control spline without points has no pieces" {
  let sk = @sketch.Sketch::new()
  let pts = [v(0.0, 0.0), v(10.0, 5.0), v(20.0, -3.0), v(30.0, 8.0)].map(p => {
    sk.add_point(p)
  })
  let index = sk.add_curve(
    Spline(pts~, control=true, degree=3, periodic=false, nurbs=None, handles=[]),
    id="s1",
  )
  assert_eq(sk.exact_pieces(index).length(), 1)
  let json = saved(sk)
  set_field(items(json, "curves")[index], "pts", [])
  let damaged = @sketch.Sketch::from_json(json)
  assert_eq(damaged.exact_pieces(index).length(), 0)
}

///|
test "control polygon ownership round trips from the original field" {
  let sk = @sketch.Sketch::new()
  let pts = [v(0.0, 10.0), v(10.0, 20.0), v(20.0, 10.0)].map(p => {
    sk.add_point(p)
  })
  let spline = sk.add_curve(
    Spline(pts~, control=true, degree=3, periodic=false, nurbs=None, handles=[]),
  )
  let sides = sk.add_spline_control_polygon(spline)
  let old = saved(sk)
  for side in sides {
    let curve = items(old, "curves")[side]
    assert_eq(field(curve, "spline_handle_of"), null)
    let owner = drop_field(curve, "spline_control_polygon_of")
    set_field(curve, "spline_handle_of", owner)
  }
  assert_eq(@sketch.Sketch::from_json(old), sk)
  let opened = @sketch.Sketch::open(old.stringify())
  assert_eq(opened.sketch, sk)
  assert_true(opened.notes.is_empty())
}

///|
test "spline variants round trip after deleting guides and points" {
  for
    (control, periodic, with_handles) in [
      (false, false, false),
      (false, false, true),
      (false, true, true),
      (true, false, false),
    ] {
    let sk = @sketch.Sketch::new()
    let pts = [
      v(0.0, 0.0),
      v(8.0, 6.0),
      v(17.0, 2.0),
      v(25.0, 10.0),
      v(20.0, 18.0),
      v(3.0, 15.0),
    ].map(p => sk.add_point(p))
    if periodic {
      pts.push(pts[0])
    }
    let spline = sk.add_curve(
      Spline(pts~, control~, degree=3, periodic~, nurbs=None, handles=[]),
      id="s1",
    )
    if with_handles {
      sk.add_spline_handles(spline)
    } else if control {
      sk.add_spline_control_polygon(spline) |> ignore
    }
    let round_trip = (sk : @sketch.Sketch) => {
      let opened = @sketch.Sketch::open(sk.save())
      assert_eq(opened.sketch, sk)
      assert_true(opened.notes.is_empty())
    }
    round_trip(sk)
    let guides = []
    for i, c in sk.curves {
      if c.spline_guide_owner() == Some("s1") {
        guides.push(i)
      }
    }
    if with_handles || control {
      let deleted = sk.copy()
      deleted.remove_curves([guides[2]])
      round_trip(deleted)
      guard! named(deleted, "s1").kind is Spline(handles=[], ..)
      assert_true(deleted.curves.all(c => c.spline_guide_owner() is None))
    }
    guard! sk.curves[spline].kind is Spline(pts~, handles~, ..)
    for point in [handles.get(2), pts.get(2)] {
      if point is Some(point) {
        let deleted = sk.copy()
        deleted.remove_points([point])
        round_trip(deleted)
      }
    }
  }
}

///|
test "a dimension keeps its tolerance, role and count, and an older one reads with none" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 5.0)
  let made : @sketch.Constraint = @sketch.Constraint::of(
    "k1",
    Radius(c~, value=5.0),
    param="d1",
  )
  made.tolerance = Some(PlusMinus(plus=0.05, minus=0.05))
  made.count = Some(4)
  sk.constraints.push(made)
  let json = saved(sk)
  let one = items(json, "constraints")[0]
  assert_eq(field(one, "tolerance"), { "plus": 0.05, "minus": 0.05 })
  assert_eq(field(one, "count"), 4)
  assert_eq(field(one, "role"), null)
  assert_eq(@sketch.Sketch::from_json(json), sk)
  made.role = Exact
  made.tolerance = None
  let json = saved(sk)
  assert_eq(field(items(json, "constraints")[0], "role"), "exact")
  assert_eq(@sketch.Sketch::from_json(json), sk)
  for
    (t, shape) in (
      [
        (Limits(upper=20.1, lower=19.9), { "upper": 20.1, "lower": 19.9 }),
        (Fit("H7"), { "fit": "H7" }),
      ] : Array[(@sketch.DimensionTolerance, Json)]) {
    made.tolerance = Some(t)
    let json = saved(sk)
    assert_eq(field(items(json, "constraints")[0], "tolerance"), shape)
    assert_eq(@sketch.Sketch::from_json(json), sk)
  }
  let old = @sketch.Sketch::from_json({
    "points": [],
    "curves": [],
    "constraints": [{ "id": "c2", "type": "radius", "c": 0, "value": 5.0 }],
  })
  guard! old.constraints is [c]
  assert_true(c.tolerance is None && c.role is Normal && c.count is None)
}

///|
test "a tolerance follows the dimension rules whatever holds it" {
  let pm = (plus : Double, minus : Double) => {
    @sketch.DimensionTolerance::PlusMinus(plus~, minus~)
  }
  let nan = 0.0 / 0.0
  let said = (
    role : @sketch.DimensionRole,
    tolerance : @sketch.DimensionTolerance?,
    count : UInt32?,
    angle : Bool,
  ) => {
    try @sketch.check_annotation(role, tolerance, count, angle) catch {
      Invalid(why) => why
      _ => "another"
    } noraise {
      _ => ""
    }
  }
  assert_eq(said(Normal, Some(pm(0.1, 0.1)), None, false), "")
  assert_true(
    said(Normal, Some(pm(0.1, -0.2)), None, false).contains("greater than"),
  )
  assert_true(
    said(Normal, Some(pm(2.0e6, 0.0)), None, false).contains("at most 1e6"),
  )
  assert_true(said(Normal, Some(pm(nan, 0.1)), None, false) != "")
  assert_true(
    said(Exact, Some(pm(0.1, 0.1)), None, false).contains("no tolerance"),
  )
  assert_eq(said(Auxiliary, None, None, false), "")
  assert_eq(said(Normal, Some(Fit("H7")), None, false), "")
  assert_true(said(Normal, Some(Fit("H7")), None, true).contains("angle"))
  assert_true(said(Normal, Some(Fit("Hq7")), None, false) != "")
  assert_true(
    said(Normal, Some(Limits(upper=19.9, lower=20.1)), None, false).contains(
      "upper limit",
    ),
  )
  assert_true(said(Normal, None, Some(1), false) != "")
  assert_eq(said(Normal, None, Some(4), false), "")
  let mm = (x : Double) => x
  assert_eq(pm(0.05, 0.05).suffix(mm), " ±0.05")
  assert_eq(pm(0.1, 0.05).suffix(mm), " +0.1/-0.05")
  assert_eq(pm(0.1, -0.05).suffix(mm), " +0.1/+0.05")
  assert_eq(pm(-0.05, 0.1).suffix(mm), " -0.05/-0.1")
  assert_eq(pm(0.1, 0.0).suffix(mm), " +0.1/0")
}

///|
test "an offset with rounded corners opens again" {
  let (sk, sources) = rounded(1.0)
  let made = sk.add_convex_offset(sources, 0.4)
  // Its roles have no `flags`: all of them are as usual.
  let text = sk.save()
  assert_true(text.contains("\"retired\"") && !text.contains("\"flags\""))
  let opened = @sketch.Sketch::open(text).sketch
  assert_true(
    opened
    .offsets_among(Set(opened.curves.map(c => c.id)))
    .owns_output(made.curves[0]),
  )
  assert_eq(opened.save(), text)
  let odd = text.replace(old="\"retired\"", new="\"extra\": 1, \"retired\"")
  let refused = try {
    @sketch.Sketch::open(odd) |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(refused)
}
