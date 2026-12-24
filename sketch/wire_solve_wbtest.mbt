// The tests of `crates/sketch/src/wire_solve_tests.rs` for the solve of 3D constraints and
// for what a saved one must be. That file adds curves and constraints with commands that
// are not ported; here they are written as a sketch saves them, with the ends those
// commands would pick. Left out are its tests of the commands themselves: naming points,
// joining ends, dropping, breaking, trimming, extending, moving and rounding.

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
/// Add a 3D curve with what else is saved of it.
fn put_wire(sk : Sketch, fields : Map[String, Json], link? : String) -> String {
  let id = "w\{sk.wires.length() + 1}"
  fields["id"] = Json::string(id)
  if link is Some(link) {
    fields["link"] = Json::string(link)
    fields["space"] = Json::string("component")
  }
  sk.wires.push({ id, link, saved: Json::object(fields), })
  id
}

///|
fn places_json(points : Array[@values.Vec3]) -> Json {
  Json::array(points.map(p => p.to_json()))
}

///|
fn drawn_through3(
  sk : Sketch,
  fit : Array[@values.Vec3],
  space~ : String = "component",
) -> String {
  put_wire(sk, {
    "pts": places_json(fit),
    "fit": places_json(fit),
    "space": Json::string(space),
  })
}

///|
fn line3(sk : Sketch, a : @values.Vec3, b : @values.Vec3) -> String {
  drawn_through3(sk, [a, b])
}

///|
fn arc3(
  sk : Sketch,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> String {
  let id = drawn_through3(sk, [a, b, c])
  let arc = arc_from_3_points(a, b, c).unwrap()
  let i = sk.wires.length() - 1
  sk.wires[i] = sk.wires[i].redrawn([a, b, c], Some(arc), arc.polyline(1.0e-3))
  id
}

///|
fn control3(sk : Sketch, ctrl : Array[@values.Vec3]) -> String raise {
  put_wire(sk, {
    "pts": places_json(drawn_control(ctrl, 3)),
    "fit": places_json(ctrl),
    "control": { "degree": 3 },
    "space": "component",
  })
}

///|
/// Add a 3D constraint, saved as `kind`.
fn hold3(sk : Sketch, kind : Json) -> String {
  guard kind is Object(fields) else { return "" }
  let id = "k\{sk.wire_constraints.length() + 1}"
  let fields = fields.copy()
  fields["id"] = Json::string(id)
  sk.wire_constraints.push({ id, link: None, saved: Json::object(fields), })
  id
}

///|
fn wire_named(sk : Sketch, id : String) -> SpaceCurve raise {
  sk.space_curves().iter().find_first(w => w.id == id).unwrap()
}

///|
/// The point a name such as `w1.start` or `w2.1` is.
fn point3(sk : Sketch, name : String) -> WirePoint raise {
  match name.split(".").map(s => s.to_owned()).to_array() {
    [wire, "start"] => { wire, index: 0, }
    [wire, "end"] => { wire, index: wire_named(sk, wire).fit.length() - 1, }
    [wire, index] => { wire, index: @string.parse_int(index), }
    _ => { wire: name, index: 0, }
  }
}

///|
fn ref3(sk : Sketch, name : String) -> Json raise {
  let p = point3(sk, name)
  { "wire": Json::string(p.wire), "index": Json::number(p.index.to_double()) }
}

///|
fn at3(sk : Sketch, name : String) -> @values.Vec3 raise {
  let p = point3(sk, name)
  wire_named(sk, p.wire).fit[p.index]
}

///|
fn close3(a : @values.Vec3, b : @values.Vec3) -> Bool {
  dist3(a, b) < 1.0e-7
}

///|
fn fix_at(sk : Sketch, name : String, at : @values.Vec3) -> String raise {
  hold3(sk, { "type": "fix", "p": ref3(sk, name), "at": at.to_json() })
}

///|
fn fix3(sk : Sketch, name : String) -> Unit raise {
  fix_at(sk, name, at3(sk, name)) |> ignore
}

///|
fn join3(sk : Sketch, a : String, b : String) -> String raise {
  hold3(sk, { "type": "coincident", "a": ref3(sk, a), "b": ref3(sk, b) })
}

///|
fn along3(sk : Sketch, line : String, axis : String) -> String {
  hold3(sk, {
    "type": "along_axis",
    "line": Json::string(line),
    "axis": Json::string(axis),
  })
}

///|
fn length3(sk : Sketch, line : String, value : Double) -> String raise {
  hold3(sk, {
    "type": "distance",
    "a": ref3(sk, "\{line}.start"),
    "b": ref3(sk, "\{line}.end"),
    "value": Json::number(value),
  })
}

///|
/// A constraint of two curves.
fn pair3(
  sk : Sketch,
  kind : String,
  a : String,
  b : String,
  arcs~ : Bool = false,
) -> String {
  hold3(sk, {
    "type": Json::string(kind),
    "a": Json::string(a),
    "b": Json::string(b),
    "arcs": Json::boolean(arcs),
  })
}

///|
fn angle3(sk : Sketch, a : String, b : String, degrees : Double) -> String {
  hold3(sk, {
    "type": "angle",
    "a": Json::string(a),
    "b": Json::string(b),
    "value": Json::number(degrees * PI / 180.0),
  })
}

///|
fn radius3(sk : Sketch, arc : String, value : Double) -> String {
  hold3(sk, {
    "type": "radius",
    "arc": Json::string(arc),
    "value": Json::number(value),
  })
}

///|
fn on_line3(sk : Sketch, p : String, line : String) -> String raise {
  hold3(sk, {
    "type": "point_on_line",
    "p": ref3(sk, p),
    "line": Json::string(line),
  })
}

///|
fn on_curve3(sk : Sketch, p : String, curve : String) -> String raise {
  hold3(sk, {
    "type": "point_on_curve",
    "p": ref3(sk, p),
    "curve": Json::string(curve),
  })
}

///|
fn tangent3(
  sk : Sketch,
  line : String,
  arc : String,
  line_end : Int32,
  arc_end : Int32,
) -> String {
  hold3(sk, {
    "type": "tangent",
    "line": Json::string(line),
    "arc": Json::string(arc),
    "line_end": Json::number(line_end.to_double()),
    "arc_end": Json::number(arc_end.to_double()),
  })
}

///|
fn measured3(sk : Sketch, id : String) -> Double raise {
  let space = sk.in_space(WirePlaces::default())
  let entry = space.laws.iter().find_first(c => c.id == id).unwrap()
  let at = space.operands(entry.law).unwrap()
  entry.law.measure_at(at.map(o => o.1.at())).unwrap()
}

///|
fn arc_radius(sk : Sketch, id : String) -> Double raise {
  wire_named(sk, id).arc.unwrap().radius
}

///|
/// The direction from the start of a line to its end.
fn run3(sk : Sketch, line : String) -> @values.Vec3 raise {
  at3(sk, "\{line}.end") - at3(sk, "\{line}.start")
}

///|
fn assert_solves(sk : Sketch, places? : WirePlaces) -> WireReport raise {
  let report = sk.solve_wires(places?)
  if !report.ok {
    fail("\{debug_text(report)}")
  }
  assert_true(sk.wire_constraints_hold(places?))
  sk.in_space(places.unwrap_or(WirePlaces::default())).validate_all()
  report
}

///|
fn debug_text(report : WireReport) -> String {
  "failing \{report.failing.join(", ")}, unknowns \{report.oversized.unwrap_or(0)}, out of time \{report.out_of_time}"
}

///|
/// Everything in the plane of the sketch, at XY.
fn on_xy() -> WirePlaces {
  { plane: Some(@values.plane_xy), planes: Map([]), }
}

///|
fn invalid_wires(sk : Sketch) -> String raise {
  sk.in_space(WirePlaces::default()).validate_all() catch {
    Invalid(why) => return why
    TooLarge => return "too large"
    _ => return "other"
  }
  fail("nothing was refused")
}

///|
test "a sketch without 3D constraints moves nothing and has three freedoms per point" {
  let sk = Sketch::new()
  line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 3.0, 4.0)) |> ignore
  let before = sk.copy()
  let report = sk.solve_wires()
  assert_true(report.ok)
  assert_eq(report.dof, 6)
  assert_true(sk == before)
  assert_eq(sk.solve_wires(count=false).dof, 0)
}

///|
test "along an axis turns a line onto it and keeps its length along it" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(100.0, 2.0, -3.0))
  along3(sk, l, "x") |> ignore
  let report = assert_solves(sk)
  let (a, b) = (at3(sk, "\{l}.start"), at3(sk, "\{l}.end"))
  assert_true((a.y - b.y).abs() < 1.0e-9 && (a.z - b.z).abs() < 1.0e-9)
  assert_true((b.x - a.x - 100.0).abs() < 1.0e-6)
  assert_eq(report.dof, 4)
  // The polyline follows the points.
  let w = wire_named(sk, l)
  assert_true(close3(w.pts[0], a) && close3(w.pts[1], b))
}

///|
test "a fixed corner holds and joined lines stay joined" {
  let sk = Sketch::new()
  let a = line3(sk, v3(0.0, 0.0, 0.0), v3(50.0, 1.0, 1.0))
  let b = line3(sk, v3(50.0, 1.0, 1.0), v3(49.0, 2.0, 40.0))
  join3(sk, "\{a}.end", "\{b}.start") |> ignore
  fix3(sk, "\{a}.start")
  along3(sk, a, "x") |> ignore
  along3(sk, b, "z") |> ignore
  let report = assert_solves(sk)
  assert_true(close3(at3(sk, "\{a}.start"), v3(0.0, 0.0, 0.0)))
  let corner = at3(sk, "\{a}.end")
  assert_true(close3(corner, at3(sk, "\{b}.start")))
  assert_true(corner.y.abs() < 1.0e-9 && corner.z.abs() < 1.0e-9)
  let top = at3(sk, "\{b}.end")
  assert_true((top.x - corner.x).abs() < 1.0e-9)
  assert_true((top.y - corner.y).abs() < 1.0e-9)
  // 12 coordinates; the fix takes 3, the joint 3, each axis 2: two lengths are left.
  assert_eq(report.dof, 2)
}

///|
test "a point on a line slides onto it" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let q = drawn_through3(sk, [v3(4.0, 3.0, 4.0)])
  fix3(sk, "\{l}.start")
  fix3(sk, "\{l}.end")
  on_line3(sk, q, l) |> ignore
  let report = assert_solves(sk)
  assert_true(close3(at3(sk, q), v3(4.0, 0.0, 0.0)))
  assert_eq(report.dof, 1)
}

///|
test "constraints that conflict are named and move nothing" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  fix_at(sk, "\{l}.start", v3(0.0, 0.0, 0.0)) |> ignore
  fix_at(sk, "\{l}.end", v3(0.0, 10.0, 0.0)) |> ignore
  let k = along3(sk, l, "x")
  let before = sk.wires.copy()
  let report = sk.solve_wires()
  assert_false(report.ok)
  assert_eq(report.failing, [k])
  assert_true(sk.wires == before)
  assert_eq(report.failure(ids => "conflict: \{ids}"), "conflict: \{k}")
}

///|
test "a held point stays where it was put and the rest follows" {
  let sk = Sketch::new()
  let a = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let b = line3(sk, v3(10.0, 0.0, 0.0), v3(10.0, 0.0, 10.0))
  join3(sk, "\{a}.end", "\{b}.start") |> ignore
  fix3(sk, "\{a}.start")
  along3(sk, b, "z") |> ignore
  // Drag the joint: the rise goes with it.
  let to = v3(20.0, 5.0, 0.0)
  sk.wires[1] = sk.wires[1].with_number(
    "fit",
    places_json([to, v3(10.0, 0.0, 10.0)]),
  )
  let report = sk.solve_wires(hold=point3(sk, "\{b}.start"))
  assert_true(report.ok)
  assert_true(close3(at3(sk, "\{b}.start"), to))
  assert_true(close3(at3(sk, "\{a}.end"), to))
  let top = at3(sk, "\{b}.end")
  assert_true((top.x - 20.0).abs() < 1.0e-9 && (top.y - 5.0).abs() < 1.0e-9)
}

///|
test "an arc squeezed into a line fails and keeps its shape" {
  let sk = Sketch::new()
  let a = arc3(sk, v3(0.0, 0.0, 0.0), v3(5.0, 5.0, 0.0), v3(10.0, 0.0, 0.0))
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  fix3(sk, "\{l}.start")
  fix3(sk, "\{l}.end")
  on_line3(sk, "\{a}.1", l) |> ignore
  join3(sk, "\{a}.start", "\{l}.start") |> ignore
  join3(sk, "\{a}.end", "\{l}.end") |> ignore
  let before = sk.wires.copy()
  assert_false(sk.solve_wires().ok)
  assert_true(sk.wires == before)
}

///|
test "a solved control point spline stays the spline over its control points" {
  let sk = Sketch::new()
  let ctrl = [
    v3(0.0, 0.0, 0.0),
    v3(10.0, 20.0, 5.0),
    v3(30.0, 25.0, -10.0),
    v3(50.0, 0.0, 15.0),
  ]
  let w = control3(sk, ctrl)
  assert_eq(sk.solve_wires().dof, 12)
  hold3(sk, { "type": "on_plane", "p": ref3(sk, "\{w}.2"), "plane": "xy" })
  |> ignore
  let report = assert_solves(sk)
  assert_eq(report.dof, 11)
  let moved = at3(sk, "\{w}.2")
  assert_true(moved.z.abs() < 1.0e-9 && close3(moved, v3(30.0, 25.0, 0.0)))
  let wire = wire_named(sk, w)
  let want = ctrl.copy()
  want[2] = moved
  assert_true(wire.fit == want)
  assert_eq(wire.control, Some(3))
  assert_true(wire.pts == control_samples(want, 3).unwrap())
  // Its middle is where the four control points put it.
  let mid = (want[0] + want[1].scale(3.0) + want[2].scale(3.0) + want[3]).scale(
    0.125,
  )
  assert_true(close3(wire.pts[12], mid))
}

///|
test "saved constraints that cannot be are refused" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let refused = (kind : Json) => {
    sk.wire_constraints.clear()
    hold3(sk, kind) |> ignore
    invalid_wires(sk)
  }
  let start = ref3(sk, "\{l}.start")
  let zero = @values.vec3_zero.to_json()
  refused({ "type": "fix", "p": ref3(sk, "\{l}.7"), "at": zero }) |> ignore
  refused({
    "type": "fix",
    "p": start,
    "at": v3(@double.not_a_number, 0.0, 0.0).to_json(),
  })
  |> ignore
  refused({ "type": "along_axis", "line": "nope", "axis": "y" }) |> ignore
  refused({ "type": "coincident", "a": start, "b": start }) |> ignore
  // Nor can the ends of one line be one point.
  refused({ "type": "coincident", "a": start, "b": ref3(sk, "\{l}.end") })
  |> ignore
  let long = refused({
    "type": "distance",
    "a": start,
    "b": ref3(sk, "\{l}.end"),
    "value": 1.5e6,
  })
  assert_true(long.has_prefix("k1: "))
  let arc = arc3(sk, v3(-5.0, 0.0, 0.0), v3(0.0, 5.0, 0.0), v3(5.0, 0.0, 0.0))
  refused({ "type": "radius", "arc": Json::string(arc), "value": -1.0 })
  |> ignore
  // One id twice, or that of a curve.
  sk.wire_constraints.clear()
  along3(sk, l, "x") |> ignore
  let one = sk.wire_constraints[0]
  sk.wire_constraints.push(one)
  assert_eq(invalid_wires(sk), "3D constraint ids are invalid")
  sk.wire_constraints = [{ ..one, id: l, }]
  assert_eq(invalid_wires(sk), "3D constraint ids are invalid")
  // More than the default limit opens, up to the ceiling.
  let many = (n : Int32) => Array::makei(n, i => { ..one, id: "k\{i + 1}", })
  sk.wire_constraints = many(max_constraints() + 1)
  sk.in_space(WirePlaces::default()).validate_all()
  sk.wire_constraints = many(CEILING_CONSTRAINTS + 1)
  assert_eq(invalid_wires(sk), "too large")
}

///|
test "a new id is never that of a 3D constraint" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let k = along3(sk, l, "x")
  assert_true(sk.fresh("k") != k)
}

///|
test "a constraint that moves nothing is refused" {
  let sk = Sketch::new()
  let edge = put_wire(
    sk,
    { "pts": places_json([v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0)]) },
    link="g1",
  )
  let other = put_wire(
    sk,
    { "pts": places_json([v3(0.0, 5.0, 0.0), v3(10.0, 5.0, 0.0)]) },
    link="g2",
  )
  let end = { "wire": Json::string(other), "index": 1 }
  let start = { "wire": Json::string(edge), "index": 0 }
  hold3(sk, { "type": "coincident", "a": start, "b": end }) |> ignore
  assert_true(invalid_wires(sk).contains("nothing the 3D sketch can move"))
  sk.wire_constraints.clear()
  hold3(sk, { "type": "fix", "p": start, "at": @values.vec3_zero.to_json() })
  |> ignore
  assert_true(invalid_wires(sk).contains("only those can be fixed"))
  // A curve fixed in the world cannot lean on the sketch's planar geometry.
  sk.wire_constraints.clear()
  let p = sk.points[sk.add_point(@values.vec2(1.0, 1.0))].id
  let w = drawn_through3(sk, [v3(2.0, 2.0, 2.0)], space="world")
  hold3(sk, {
    "type": "coincident",
    "a": ref3(sk, w),
    "b": { "wire": Json::string(p), "index": 0 },
  })
  |> ignore
  assert_true(invalid_wires(sk).contains("fixed in the world"))
}

///|
test "freedoms are counted far from the origin as near it" {
  let sk = Sketch::new()
  let o = v3(4.0e5, -3.0e5, 2.5e5)
  let l = line3(sk, o, o + v3(3.0e5, 4.0e5, 1.2e5))
  fix3(sk, "\{l}.start")
  fix3(sk, "\{l}.end")
  let q = drawn_through3(sk, [o + v3(1.0e5, 1.0e5, 3.0e4)])
  on_line3(sk, q, l) |> ignore
  assert_eq(assert_solves(sk).dof, 1)
}

///|
test "joined points fixed in two places conflict" {
  let sk = Sketch::new()
  let a = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let b = line3(sk, v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0))
  join3(sk, "\{a}.end", "\{b}.start") |> ignore
  fix_at(sk, "\{a}.end", v3(10.0, 0.0, 0.0)) |> ignore
  let k = fix_at(sk, "\{b}.start", v3(11.0, 0.0, 0.0))
  let before = sk.wires.copy()
  assert_false(sk.wire_constraints_hold())
  let report = sk.solve_wires()
  assert_false(report.ok)
  assert_eq(report.failing, [k])
  assert_true(sk.wires == before)
}

///|
test "a group too large to solve says so and moves nothing" {
  // 520 lines end to end, each along an axis: 521 joined points, 1563 unknowns.
  let sk = Sketch::new()
  for i in 0..<520 {
    let x = i.to_double()
    let start = if i == 0 { v3(0.0, 0.0, 0.0) } else { v3(x, 0.1, 0.0) }
    line3(sk, start, v3(x + 1.0, 0.1, 0.0)) |> ignore
  }
  for i in 1..<520 {
    hold3(sk, {
      "type": "coincident",
      "a": { "wire": Json::string("w\{i}"), "index": 1 },
      "b": { "wire": Json::string("w\{i + 1}"), "index": 0 },
    })
    |> ignore
  }
  for i in 1..<=520 {
    along3(sk, "w\{i}", "x") |> ignore
  }
  let before = sk.wires.copy()
  let report = sk.solve_wires()
  assert_false(report.ok)
  assert_eq(report.oversized, Some(1563))
  assert_true(report.failure(f => f).contains("1500"))
  assert_true(sk.wires == before)
}

///|
test "a group that fails leaves the others to solve" {
  let sk = Sketch::new()
  let bad = line3(sk, v3(0.0, 0.0, 0.0), v3(0.0, 10.0, 0.0))
  fix3(sk, "\{bad}.start")
  fix3(sk, "\{bad}.end")
  along3(sk, bad, "x") |> ignore
  let good = line3(sk, v3(20.0, 0.0, 0.0), v3(21.0, 1.0, 30.0))
  along3(sk, good, "z") |> ignore
  assert_false(sk.solve_wires().ok)
  let d = run3(sk, good)
  assert_true(d.x.abs() < 1.0e-9 && d.y.abs() < 1.0e-9)
  assert_true(close3(at3(sk, "\{bad}.end"), v3(0.0, 10.0, 0.0)))
}

///|
test "a curve that cannot be made again holds back only its own group" {
  let sk = Sketch::new()
  let a = arc3(sk, v3(0.0, 0.0, 0.0), v3(5.0, 5.0, 0.0), v3(10.0, 0.0, 0.0))
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  fix3(sk, "\{l}.start")
  fix3(sk, "\{l}.end")
  let k = on_line3(sk, "\{a}.1", l)
  let good = line3(sk, v3(20.0, 0.0, 0.0), v3(21.0, 1.0, 30.0))
  along3(sk, good, "z") |> ignore
  let arc_before = sk.wires[0]
  let report = sk.solve_wires()
  assert_false(report.ok)
  assert_eq(report.failing, [k])
  assert_true(sk.wires[0] == arc_before)
  let d = run3(sk, good)
  assert_true(d.x.abs() < 1.0e-9 && d.y.abs() < 1.0e-9)
}

///|
test "a length stretches a line along itself" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(3.0, 4.0, 0.0))
  fix3(sk, "\{l}.start")
  length3(sk, l, 10.0) |> ignore
  let report = assert_solves(sk)
  assert_true(close3(at3(sk, "\{l}.end"), v3(6.0, 8.0, 0.0)))
  assert_eq(report.dof, 2)
}

///|
test "a distance along an axis keeps its side" {
  let sk = Sketch::new()
  let a = drawn_through3(sk, [v3(10.0, 0.0, 0.0)])
  let b = drawn_through3(sk, [v3(3.0, 5.0, 1.0)])
  fix3(sk, a)
  hold3(sk, {
    "type": "axis_distance",
    "a": ref3(sk, a),
    "b": ref3(sk, b),
    "axis": "x",
    "reversed": true,
    "value": 20.0,
  })
  |> ignore
  assert_solves(sk) |> ignore
  assert_true(close3(at3(sk, b), v3(-10.0, 5.0, 1.0)))
}

///|
test "an angle turns the free line" {
  let sk = Sketch::new()
  let a = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let b = line3(sk, v3(0.0, 0.0, 0.0), v3(5.0, 0.0, 5.0))
  fix3(sk, "\{a}.start")
  fix3(sk, "\{a}.end")
  fix3(sk, "\{b}.start")
  let k = angle3(sk, a, b, 90.0)
  assert_solves(sk) |> ignore
  let end = at3(sk, "\{b}.end")
  assert_true(end.x.abs() < 1.0e-7 && end.z > 0.0)
  assert_true((measured3(sk, k) - FRAC_PI_2).abs() < 1.0e-9)
}

///|
test "a radius resizes an arc through fixed ends" {
  let sk = Sketch::new()
  let arc = arc3(sk, v3(-5.0, 0.0, 0.0), v3(0.0, 5.0, 0.0), v3(5.0, 0.0, 0.0))
  fix3(sk, "\{arc}.start")
  fix3(sk, "\{arc}.end")
  radius3(sk, arc, 8.0) |> ignore
  assert_solves(sk) |> ignore
  assert_true((arc_radius(sk, arc) - 8.0).abs() < 1.0e-7)
}

///|
test "a driven dimension measures and constrains nothing" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(3.0, 4.0, 12.0))
  let driven = (kind : Json) => {
    guard kind is Object(fields) else { fail("not an object") }
    fields["driven"] = Json::boolean(true)
    hold3(sk, kind)
  }
  let value = (id : String) => {
    let space = sk.in_space(WirePlaces::default())
    space.laws.iter().find_first(c => c.id == id).unwrap().law.value().unwrap()
  }
  let (a, b) = (ref3(sk, "\{l}.start"), ref3(sk, "\{l}.end"))
  let d = driven({ "type": "distance", "a": a, "b": b, "value": 1.0 })
  let report = assert_solves(sk)
  assert_eq(report.dof, 6)
  assert_true((value(d) - 13.0).abs() < 1.0e-9)
  // It takes any number it measures: 1.5 km, and the radius of an arc nearly flat.
  let far = line3(sk, v3(0.0, 0.0, 0.0), v3(1.5e6, 0.0, 0.0))
  ignore(far)
  let flat = arc3(
    sk,
    v3(0.0, 0.0, 0.0),
    v3(5.0, 1.0e-3, 0.0),
    v3(10.0, 0.0, 0.0),
  )
  let r = driven({ "type": "radius", "arc": Json::string(flat), "value": 0.0 })
  assert_solves(sk) |> ignore
  assert_true(value(r) > 1.0e3)
}

///|
test "an angle at a joint is that of the corner and turns parallel lines apart" {
  let sk = Sketch::new()
  let a = line3(sk, v3(10.0, 0.0, 0.0), v3(0.0, 0.0, 0.0))
  let b = line3(sk, v3(10.0, 0.0, 0.0), v3(20.0, 0.0, 0.0))
  join3(sk, "\{b}.start", "\{a}.start") |> ignore
  fix3(sk, "\{a}.start")
  fix3(sk, "\{a}.end")
  let k = angle3(sk, a, b, 60.0)
  assert_solves(sk) |> ignore
  assert_true((measured3(sk, k) - radians(60.0)).abs() < 1.0e-9)
  let (u, w) = (run3(sk, a), run3(sk, b))
  assert_true((dot3(u, w) / (len3(u) * len3(w)) - 0.5).abs() < 1.0e-9)
  assert_true((len3(w) - 10.0).abs() < 2.0)
}

///|
test "angles of 0 and 180 degrees hold lines parallel either way" {
  let sk = Sketch::new()
  let a = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let b = line3(sk, v3(0.0, 5.0, 0.0), v3(8.0, 9.0, 3.0))
  let c = line3(sk, v3(0.0, -5.0, 0.0), v3(-8.0, -7.0, 1.0))
  for p in ["\{a}.start", "\{a}.end", "\{b}.start", "\{c}.start"] {
    fix3(sk, p)
  }
  angle3(sk, a, b, 0.0) |> ignore
  angle3(sk, a, c, 180.0) |> ignore
  let report = assert_solves(sk)
  let (db, dc) = (run3(sk, b), run3(sk, c))
  assert_true(db.y.abs() < 1.0e-9 && db.z.abs() < 1.0e-9 && db.x > 0.0)
  assert_true(dc.y.abs() < 1.0e-9 && dc.z.abs() < 1.0e-9 && dc.x < 0.0)
  assert_eq(report.dof, 2)
}

///|
test "an angle stalled beside a solved length is still turned" {
  let sk = Sketch::new()
  let dir = v3(3.0, 4.0, 12.0).scale(1.0 / 13.0)
  let a = line3(sk, v3(0.0, 0.0, 0.0), dir.scale(1000.0))
  let b = line3(sk, v3(0.0, 0.0, 0.0), dir.scale(700.0))
  join3(sk, "\{b}.start", "\{a}.start") |> ignore
  fix3(sk, "\{a}.start")
  fix3(sk, "\{a}.end")
  length3(sk, b, 700.0) |> ignore
  angle3(sk, a, b, 40.0) |> ignore
  assert_solves(sk) |> ignore
  let w = at3(sk, "\{b}.end")
  assert_true((len3(w) - 700.0).abs() < 1.0e-6)
  assert_true((dot3(w, dir) / len3(w) - @det.cos(radians(40.0))).abs() < 1.0e-9)
}

///|
test "an angle beside a length solves at the scale of a building" {
  for l in [1000.0, 5000.0, 20000.0] {
    let sk = Sketch::new()
    let a = line3(sk, v3(0.0, 0.0, 0.0), v3(l, 0.0, 0.0))
    let b = line3(sk, v3(0.0, l / 2.0, 0.0), v3(l, l / 2.0, 1.0e-10 * l))
    fix3(sk, "\{a}.start")
    fix3(sk, "\{a}.end")
    fix3(sk, "\{b}.start")
    length3(sk, b, l) |> ignore
    let k = angle3(sk, a, b, 50.0)
    assert_solves(sk) |> ignore
    assert_true((measured3(sk, k) - radians(50.0)).abs() < 1.0e-9)
  }
}

///|
test "parallel, perpendicular and equal hold between free lines" {
  let sk = Sketch::new()
  let a = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let b = line3(sk, v3(0.0, 5.0, 0.0), v3(8.0, 6.0, 2.0))
  let c = line3(sk, v3(0.0, 0.0, 0.0), v3(1.0, 9.0, 3.0))
  for p in ["\{a}.start", "\{a}.end", "\{b}.start", "\{c}.start"] {
    fix3(sk, p)
  }
  pair3(sk, "parallel", a, b) |> ignore
  pair3(sk, "equal", a, b) |> ignore
  pair3(sk, "perpendicular", a, c) |> ignore
  assert_solves(sk) |> ignore
  assert_true(close3(at3(sk, "\{b}.end"), v3(10.0, 5.0, 0.0)))
  assert_true(at3(sk, "\{c}.end").x.abs() < 1.0e-7)
}

///|
test "collinear puts the second line on the first" {
  let sk = Sketch::new()
  let a = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let b = line3(sk, v3(20.0, 3.0, 4.0), v3(30.0, 3.0, 4.0))
  fix3(sk, "\{a}.start")
  fix3(sk, "\{a}.end")
  pair3(sk, "collinear", a, b) |> ignore
  assert_solves(sk) |> ignore
  for end in ["start", "end"] {
    let q = at3(sk, "\{b}.\{end}")
    assert_true(q.y.abs() < 1.0e-7 && q.z.abs() < 1.0e-7)
  }
}

///|
test "a midpoint holds a point halfway along a line" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 4.0, 2.0))
  let q = drawn_through3(sk, [v3(1.0, 1.0, 1.0)])
  fix3(sk, "\{l}.start")
  fix3(sk, "\{l}.end")
  hold3(sk, { "type": "midpoint", "p": ref3(sk, q), "line": Json::string(l) })
  |> ignore
  assert_eq(assert_solves(sk).dof, 0)
  assert_true(close3(at3(sk, q), v3(5.0, 2.0, 1.0)))
}

///|
/// A quarter arc about the origin from X to Y.
fn quarter3(sk : Sketch) -> String {
  let h = 10.0 * (0.5 : Double).sqrt()
  arc3(sk, v3(10.0, 0.0, 0.0), v3(h, h, 0.0), v3(0.0, 10.0, 0.0))
}

///|
test "a line turns tangent to the arc it leaves" {
  let sk = Sketch::new()
  let arc = quarter3(sk)
  for i in 0..<3 {
    fix3(sk, "\{arc}.\{i}")
  }
  let l = line3(sk, v3(0.0, 10.0, 0.0), v3(-8.0, 13.0, 1.0))
  tangent3(sk, l, arc, 0, 2) |> ignore
  assert_solves(sk) |> ignore
  let end = at3(sk, "\{l}.end")
  assert_true(
    (end.y - 10.0).abs() < 1.0e-7 && end.z.abs() < 1.0e-7 && end.x < 0.0,
  )
  assert_true(close3(at3(sk, "\{l}.start"), v3(0.0, 10.0, 0.0)))
}

///|
test "a tangent line leaves the arc the way it runs and never folds back" {
  let sk = Sketch::new()
  let arc = quarter3(sk)
  // Drawn back over the arc.
  let l = line3(sk, v3(0.0, 10.0, 0.0), v3(8.0, 10.5, 0.0))
  join3(sk, "\{l}.start", "\{arc}.end") |> ignore
  for i in 0..<3 {
    fix3(sk, "\{arc}.\{i}")
  }
  tangent3(sk, l, arc, 0, 2) |> ignore
  assert_solves(sk) |> ignore
  let d = run3(sk, l)
  assert_true(d.x < 0.0 && d.y.abs() < 1.0e-9 && d.z.abs() < 1.0e-9)
  // At the arc's start from the line's end it runs back before it.
  let sk = Sketch::new()
  let arc = quarter3(sk)
  let l = line3(sk, v3(11.0, -8.0, 0.5), v3(10.0, 0.0, 0.0))
  join3(sk, "\{l}.end", "\{arc}.start") |> ignore
  for i in 0..<3 {
    fix3(sk, "\{arc}.\{i}")
  }
  tangent3(sk, l, arc, 1, 0) |> ignore
  assert_solves(sk) |> ignore
  let d = run3(sk, l)
  assert_true(d.y > 0.0 && d.x.abs() < 1.0e-9 && d.z.abs() < 1.0e-9)
}

///|
test "constraints to the origin planes" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 1.0, 7.0))
  fix3(sk, "\{l}.start")
  hold3(sk, {
    "type": "parallel_to_plane",
    "line": Json::string(l),
    "plane": "xy",
  })
  |> ignore
  let q = drawn_through3(sk, [v3(3.0, 4.0, 5.0)])
  hold3(sk, { "type": "on_plane", "p": ref3(sk, q), "plane": "yz" }) |> ignore
  let r = drawn_through3(sk, [v3(1.0, -2.0, 3.0)])
  hold3(sk, {
    "type": "plane_distance",
    "p": ref3(sk, r),
    "plane": "xz",
    "reversed": true,
    "value": 6.0,
  })
  |> ignore
  assert_solves(sk) |> ignore
  assert_true(at3(sk, "\{l}.end").z.abs() < 1.0e-7)
  assert_true(close3(at3(sk, q), v3(0.0, 4.0, 5.0)))
  assert_true(close3(at3(sk, r), v3(1.0, -6.0, 3.0)))
  // A line at 30 degrees to XY, measured.
  let m = line3(sk, v3(0.0, 0.0, 0.0), v3((3.0 : Double).sqrt(), 0.0, 1.0))
  let k = plane_angle_of(sk, m, 0.0)
  assert_true((measured3(sk, k) - PI / 6.0).abs() < 1.0e-12)
}

///|
fn plane_angle_of(sk : Sketch, line : String, degrees : Double) -> String {
  hold3(sk, {
    "type": "plane_angle",
    "line": Json::string(line),
    "plane": "xy",
    "value": Json::number(radians(degrees)),
  })
}

///|
test "angles to a plane drive from lying in it to standing square" {
  let sk = Sketch::new()
  let flat = line3(sk, v3(0.0, 0.0, 0.0), v3(10.0, 0.0, 0.0))
  let slope = line3(
    sk,
    v3(0.0, 5.0, 0.0),
    v3((3.0 : Double).sqrt() * 5.0, 5.0, 5.0),
  )
  let up = line3(sk, v3(0.0, 9.0, 0.0), v3(0.1, 9.0, 10.0))
  for l in [flat, slope, up] {
    fix3(sk, "\{l}.start")
  }
  plane_angle_of(sk, flat, 80.0) |> ignore
  plane_angle_of(sk, slope, 0.0) |> ignore
  plane_angle_of(sk, up, 90.0) |> ignore
  assert_solves(sk) |> ignore
  let rise = (l : String) => {
    let d = run3(sk, l)
    d.z / len3(d)
  }
  assert_true((rise(flat) - @det.sin(radians(80.0))).abs() < 1.0e-9)
  assert_true(rise(slope).abs() < 1.0e-9)
  assert_true((rise(up) - 1.0).abs() < 1.0e-9)
}

///|
test "perpendicular turns lines that start parallel" {
  // The second a hair off parallel: too little for a step to register, too much for a
  // slope of zero.
  for lift in [0.0, 5.0e-7] {
    let sk = Sketch::new()
    let l = if lift == 0.0 { 10.0 } else { 5000.0 }
    let a = line3(sk, v3(0.0, 0.0, 0.0), v3(l, 0.0, 0.0))
    let b = line3(sk, v3(0.0, l / 2.0, 0.0), v3(l, l / 2.0, lift))
    fix3(sk, "\{a}.start")
    fix3(sk, "\{a}.end")
    fix3(sk, "\{b}.start")
    if lift != 0.0 {
      length3(sk, b, l) |> ignore
    }
    pair3(sk, "perpendicular", a, b) |> ignore
    assert_solves(sk) |> ignore
    let d = run3(sk, b)
    if lift == 0.0 {
      assert_true(d.x.abs() < 1.0e-9 && len3(d) > 1.0)
    } else {
      assert_true(d.x.abs() < 1.0e-6 && (len3(d) - l).abs() < 1.0e-6)
    }
  }
}

///|
test "equal arcs hold one radius" {
  let sk = Sketch::new()
  let a = arc3(sk, v3(0.0, 0.0, 0.0), v3(5.0, 5.0, 0.0), v3(10.0, 0.0, 0.0))
  let b = arc3(sk, v3(0.0, 20.0, 0.0), v3(3.0, 23.0, 0.0), v3(6.0, 20.0, 0.0))
  for i in 0..<3 {
    fix3(sk, "\{a}.\{i}")
  }
  fix3(sk, "\{b}.start")
  fix3(sk, "\{b}.end")
  pair3(sk, "equal", a, b, arcs=true) |> ignore
  assert_solves(sk) |> ignore
  assert_true((arc_radius(sk, a) - arc_radius(sk, b)).abs() < 1.0e-7)
  assert_true((arc_radius(sk, a) - 5.0).abs() < 1.0e-9)
}

///|
test "equal arcs that start as semicircles follow a radius" {
  let sk = Sketch::new()
  let a = arc3(sk, v3(0.0, 0.0, 0.0), v3(3.0, 3.0, 0.0), v3(6.0, 0.0, 0.0))
  let b = arc3(sk, v3(0.0, 20.0, 0.0), v3(3.0, 23.0, 0.0), v3(6.0, 20.0, 0.0))
  for arc in [a, b] {
    fix3(sk, "\{arc}.start")
    fix3(sk, "\{arc}.end")
  }
  radius3(sk, a, 5.0) |> ignore
  pair3(sk, "equal", a, b, arcs=true) |> ignore
  assert_solves(sk) |> ignore
  assert_true((arc_radius(sk, a) - 5.0).abs() < 1.0e-7)
  assert_true((arc_radius(sk, b) - 5.0).abs() < 1.0e-7)
}

///|
test "a drawn point is held to an edge of the model, its end, line and circle" {
  let sk = Sketch::new()
  let edge = put_wire(
    sk,
    {
      "pts": places_json([v3(0.0, 0.0, 10.0), v3(50.0, 0.0, 10.0)]),
      "exact": [
        {
          "curve": {
            "kind": "line",
            "start": [0.0, 0.0, 10.0],
            "end": [50.0, 0.0, 10.0],
          },
          "interval": [0.0, 1.0],
        },
      ],
    },
    link="g1",
  )
  let rim = put_wire(
    sk,
    {
      "pts": places_json(
        Array::makei(17, i => {
          let t = i.to_double() * 2.0 * PI / 16.0
          v3(20.0 * @det.cos(t), 20.0 * @det.sin(t), 30.0)
        }),
      ),
      "exact": [
        {
          "curve": {
            "kind": "circle",
            "frame": {
              "origin": [0.0, 0.0, 30.0],
              "x_axis": [1.0, 0.0, 0.0],
              "y_axis": [0.0, 1.0, 0.0],
            },
            "radius": 20.0,
          },
          "interval": [0.0, 1.0],
        },
      ],
    },
    link="g2",
  )
  let a = line3(sk, v3(1.0, 2.0, 12.0), v3(30.0, 5.0, 15.0))
  let q = drawn_through3(sk, [v3(3.0, 25.0, 31.0)])
  let edge_end = (index : Int32) => {
    let index = Json::number(index.to_double())
    ({ "wire": Json::string(edge), "index": index } : Json)
  }
  hold3(sk, {
    "type": "coincident",
    "a": ref3(sk, "\{a}.start"),
    "b": edge_end(0),
  })
  |> ignore
  on_line3(sk, "\{a}.end", edge) |> ignore
  on_curve3(sk, q, rim) |> ignore
  let report = assert_solves(sk)
  assert_true(close3(at3(sk, "\{a}.start"), v3(0.0, 0.0, 10.0)))
  let end = at3(sk, "\{a}.end")
  assert_true(end.y.abs() < 1.0e-7 && (end.z - 10.0).abs() < 1.0e-7)
  let p = at3(sk, q)
  assert_true((p.z - 30.0).abs() < 1.0e-7)
  assert_true(((p.x * p.x + p.y * p.y).sqrt() - 20.0).abs() < 1.0e-7)
  assert_eq(report.dof, 2)
  // A distance from the other end of the edge.
  hold3(sk, {
    "type": "distance",
    "a": edge_end(1),
    "b": ref3(sk, "\{a}.end"),
    "value": 10.0,
  })
  |> ignore
  assert_solves(sk) |> ignore
  let end = at3(sk, "\{a}.end")
  assert_true(
    close3(end, v3(40.0, 0.0, 10.0)) || close3(end, v3(60.0, 0.0, 10.0)),
  )
}

///|
test "a drawn point is held to a planar point, line and circle of the sketch" {
  let sk = Sketch::new()
  let p2 = sk.points[sk.add_point(@values.vec2(5.0, 5.0))].id
  let l2 = sk.add_line(@values.vec2(0.0, 20.0), @values.vec2(10.0, 20.0))
  let l2 = sk.curves[l2].id
  let c2 = sk.curves[sk.add_circle(@values.vec2(40.0, 0.0), 8.0)].id
  let a = line3(sk, v3(4.0, 6.0, 30.0), v3(3.0, 22.0, 31.0))
  let q = drawn_through3(sk, [v3(45.0, 3.0, 14.0)])
  hold3(sk, {
    "type": "coincident",
    "a": ref3(sk, "\{a}.start"),
    "b": { "wire": Json::string(p2), "index": 0 },
  })
  |> ignore
  on_line3(sk, "\{a}.end", l2) |> ignore
  on_curve3(sk, q, c2) |> ignore
  // The sketch on a plane 10 above XY.
  let places : WirePlaces = {
    plane: Some({ ..@values.plane_xy, origin: v3(0.0, 0.0, 10.0), }),
    planes: Map([]),
  }
  assert_solves(sk, places~) |> ignore
  assert_true(close3(at3(sk, "\{a}.start"), v3(5.0, 5.0, 10.0)))
  let end = at3(sk, "\{a}.end")
  assert_true((end.y - 20.0).abs() < 1.0e-7 && (end.z - 10.0).abs() < 1.0e-7)
  let p = at3(sk, q)
  let off = ((p.x - 40.0) * (p.x - 40.0) + p.y * p.y).sqrt() - 8.0
  assert_true((p.z - 10.0).abs() < 1.0e-7 && off.abs() < 1.0e-7)
  // Without the plane the planar geometry has no place.
  let report = sk.solve_wires()
  assert_false(report.ok)
  assert_eq(report.failing.length(), 3)
}

///|
test "a drawn point is held on a plane of the model once that has a place" {
  let sk = Sketch::new()
  let q = drawn_through3(sk, [v3(10.0, 0.0, 10.0)])
  let k = hold3(sk, {
    "type": "on_plane",
    "p": ref3(sk, q),
    "plane": {
      "source": { "type": "face", "body": "Body1", "at": [0.0, 0.0, 5.0] },
      "face_name": "f1",
    },
  })
  let report = sk.solve_wires()
  assert_false(report.ok)
  assert_eq(report.failing, [k])
  let h = (0.5 : Double).sqrt()
  // Its normal leans in XZ.
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 5.0),
    x: v3(0.0, 1.0, 0.0),
    y: v3(-h, 0.0, h),
  }
  let places : WirePlaces = { plane: None, planes: Map([(k, plane)]), }
  let was = sk.wire_constraints[0]
  assert_solves(sk, places~) |> ignore
  let normal = v3(h, 0.0, h)
  assert_true(dot3(at3(sk, q) - plane.origin, normal).abs() < 1.0e-9)
  // Where the plane was is not saved.
  assert_true(sk.wire_constraints[0] == was)
  // A plane of the component is nothing to a curve that is fixed in the world.
  let sk = Sketch::new()
  let q = drawn_through3(sk, [v3(3.0, 4.0, 20.0)], space="world")
  hold3(sk, {
    "type": "on_plane",
    "p": ref3(sk, q),
    "plane": { "source": { "type": "construction_plane", "feature": 7 } },
  })
  |> ignore
  assert_false(sk.solve_wires(places~).ok)
  assert_true(close3(at3(sk, q), v3(3.0, 4.0, 20.0)))
}

///|
test "an anchor that fails keeps back what leans on it and nothing else" {
  let sk = Sketch::new()
  let point = sk.add_point(@values.vec2(0.0, 0.0))
  let a = drawn_through3(sk, [@values.vec3_zero])
  let b = drawn_through3(sk, [v3(5.0, 0.0, 0.0)])
  let c = drawn_through3(sk, [@values.vec3_zero])
  let d = drawn_through3(sk, [v3(5.0, 0.0, 0.0)])
  let free = drawn_through3(sk, [v3(0.0, 0.0, 9.0)])
  let apart = (a : String, b : String, value : Double) => {
    hold3(sk, {
      "type": "axis_distance",
      "a": ref3(sk, a),
      "b": ref3(sk, b),
      "axis": "x",
      "value": Json::number(value),
    })
  }
  hold3(sk, {
    "type": "coincident",
    "a": ref3(sk, a),
    "b": { "wire": Json::string(sk.points[point].id), "index": 0 },
  })
  |> ignore
  fix3(sk, a)
  let leaning = apart(a, b, 5.0)
  fix3(sk, c)
  apart(c, d, 8.0) |> ignore
  hold3(sk, { "type": "on_plane", "p": ref3(sk, free), "plane": "xy" })
  |> ignore
  sk.points[point].pos = @values.vec2(10.0, 0.0)
  let report = sk.solve_wires(places=on_xy())
  assert_false(report.ok)
  assert_true(report.failing.contains(leaning))
  assert_true(at3(sk, a) == @values.vec3_zero)
  assert_true(at3(sk, b) == v3(5.0, 0.0, 0.0))
  assert_true((at3(sk, d).x - 8.0).abs() < 1.0e-7)
  assert_true(at3(sk, free).z.abs() < 1.0e-7)
}

///|
/// Where the joint `m` of a staircase of lines 10 long along X, Y and Z in turn is.
fn stair(m : Int32) -> @values.Vec3 {
  v3(
    10.0 * ((m + 2) / 3).to_double(),
    10.0 * ((m + 1) / 3).to_double(),
    10.0 * (m / 3).to_double(),
  )
}

///|
/// The same, as it is drawn: a little off.
fn stair_drawn(m : Int32) -> @values.Vec3 {
  let f = m.to_double()
  stair(m) +
  v3(0.8 * @det.sin(f * 0.7), 0.8 * @det.cos(f * 1.1), 0.8 * @det.sin(f * 0.5))
}

///|
/// The staircase from a fixed origin, its constraints added out of order.
fn staircase(segments : Int32) -> (Sketch, Array[String]) raise {
  let sk = Sketch::new()
  let ids = []
  for i in 0..<segments {
    let start = if i == 0 { stair(0) } else { stair_drawn(i) }
    ids.push(line3(sk, start, stair_drawn(i + 1)))
    if i > 0 {
      join3(sk, "\{ids[i - 1]}.end", "\{ids[i]}.start") |> ignore
    }
  }
  fix3(sk, "\{ids[0]}.start")
  for k in 0..<segments {
    let i = k * 37 % segments
    along3(sk, ids[i], ["x", "y", "z"][i % 3]) |> ignore
    length3(sk, ids[i], 10.0) |> ignore
  }
  (sk, ids)
}

///|
test "a chain solves alike with dense and sparse equations" {
  for segments in [10, 30] {
    let (sk, ids) = staircase(segments)
    assert_eq(assert_solves(sk).dof, 0)
    for i, id in ids {
      assert_true(close3(at3(sk, "\{id}.start"), stair(i)))
      assert_true(close3(at3(sk, "\{id}.end"), stair(i + 1)))
    }
  }
  let segments = 30
  let x0 = Array::make(3 * segments, 0.0)
  let var_of = (i : Int32) => i * 37 % segments
  let blocks = []
  for i in 0..<segments {
    let p = stair_drawn(i + 1)
    x0[3 * var_of(i)] = p.x
    x0[3 * var_of(i) + 1] = p.y
    x0[3 * var_of(i) + 2] = p.z
    let points = [
      if i == 0 {
        Const(@values.vec3_zero)
      } else {
        Var(var_of(i - 1))
      },
      Var(var_of(i)),
    ]
    let axis = [SpaceAxis::X, Y, Z][i % 3]
    let end : WirePoint = { wire: "", index: 0, }
    blocks.push(
      WireBlock::new(Some(("axis", AlongAxis3(line="", axis~))), points),
    )
    blocks.push(
      WireBlock::new(Some(("length", Distance3(end, end, value=10.0))), points),
    )
  }
  let solve = (sparse_from : Int32, work : Ref[Double]) => {
    match solve_wire_group(blocks, x0, work, sparse_from~) {
      Done(x) => x
      _ => fail("it did not finish")
    }
  }
  let (dense_work, sparse_work) = (Ref(0.0), Ref(0.0))
  let dense = solve(1000000, dense_work)
  let sparse = solve(SPARSE_MIN_VARS, sparse_work)
  assert_true(all_hold(blocks, dense) && all_hold(blocks, sparse))
  for i in 0..<segments {
    let (d, s) = (unknown_at(dense, var_of(i)), unknown_at(sparse, var_of(i)))
    assert_true(close3(d, stair(i + 1)) && close3(s, stair(i + 1)))
    assert_true(dist3(d, s) < 1.0e-9)
  }
  assert_true(sparse_work.val < dense_work.val / 10.0)
}

///|
test "the end of a long chain is dragged" {
  let (sk, ids) = staircase(30)
  let last = ids[29]
  // Its last length is free.
  sk.wire_constraints = sk.wire_constraints.filter(c => {
    let law = c.space_law(WirePlaces::default()).law
    !(law is Distance3(a, _, ..) && a.wire == last)
  })
  let pulled = stair(30) + v3(0.0, 0.0, 5.0)
  let start = at3(sk, "\{last}.start")
  sk.wires[29] = sk.wires[29].with_number("fit", places_json([start, pulled]))
  let report = sk.solve_wires(hold=point3(sk, "\{last}.end"))
  assert_true(report.ok)
  assert_eq(report.dof, 1)
  assert_true(close3(at3(sk, "\{last}.end"), pulled))
}

///|
/// Round the corner where the end of `a` and the start of `b` are, as the original's
/// command does: gives the arc, and the point kept at the corner.
fn round3(
  sk : Sketch,
  a : String,
  b : String,
  r : Double,
) -> (String, String) raise {
  let corner = at3(sk, "\{a}.end")
  let (far_a, far_b) = (at3(sk, "\{a}.start"), at3(sk, "\{b}.end"))
  let (on_a, middle, on_b) = corner_round_fit3(corner, far_a, far_b, r).unwrap()
  let arc = arc3(sk, on_a, middle, on_b)
  let kept = drawn_through3(sk, [corner])
  let (end_a, end_b) = (point3(sk, "\{a}.end"), point3(sk, "\{b}.start"))
  for i, w in sk.wires {
    if w.id == a {
      sk.wires[i] = w.redrawn([far_a, on_a], None, [far_a, on_a])
    } else if w.id == b {
      sk.wires[i] = w.redrawn([on_b, far_b], None, [on_b, far_b])
    }
  }
  let to = ref3(sk, kept)
  sk.wire_constraints = sk.wire_constraints.filter_map(c => {
    match c.space_law(WirePlaces::default()).law {
      Coincident3(p, q) if p == end_a && q == end_b => None
      Fix3(p~, ..) if p == end_a || p == end_b => Some(c.with_number("p", to))
      _ => Some(c)
    }
  })
  // Names stay apart from those of the constraints that went.
  for
    kind in (
      [
        { "type": "point_on_line", "p": to, "line": Json::string(a) },
        { "type": "point_on_line", "p": to, "line": Json::string(b) },
        {
          "type": "tangent",
          "line": Json::string(a),
          "arc": Json::string(arc),
          "line_end": 1,
          "arc_end": 0,
        },
        {
          "type": "tangent",
          "line": Json::string(b),
          "arc": Json::string(arc),
          "line_end": 0,
          "arc_end": 2,
        },
      ] : Array[Json]) {
    hold3(sk, kind) |> ignore
  }
  number3(sk)
  (arc, kept)
}

///|
/// Number the 3D constraints anew.
fn number3(sk : Sketch) -> Unit {
  for i, c in sk.wire_constraints {
    let id = "k\{i + 1}"
    sk.wire_constraints[i] = { ..c.with_number("id", Json::string(id)), id, }
  }
}

///|
/// Fix the point that is fixed of the curve `wire` somewhere else.
fn move_fix(sk : Sketch, wire : String, to : @values.Vec3) -> Unit raise {
  for i, c in sk.wire_constraints {
    if c.space_law(WirePlaces::default()).law is Fix3(p~, ..) && p.wire == wire {
      sk.wire_constraints[i] = c.with_number("at", to.to_json())
    }
  }
}

///|
fn turned_about_y(p : @values.Vec3, degrees : Double) -> @values.Vec3 {
  let (s, c) = (@det.sin(radians(degrees)), @det.cos(radians(degrees)))
  v3(p.x * c + p.z * s, p.y, -p.x * s + p.z * c)
}

///|
test "a rounded corner follows its anchors" {
  let sk = Sketch::new()
  let (p0, p1) = (v3(0.0, 0.0, -20.0), v3(0.0, 0.0, -10.0))
  let l0 = line3(sk, p0, p1)
  let l1 = line3(sk, p1, v3(20.0, 0.0, -10.0))
  join3(sk, "\{l0}.end", "\{l1}.start") |> ignore
  fix3(sk, "\{l0}.start")
  fix3(sk, "\{l0}.end")
  fix3(sk, "\{l1}.end")
  let (arc, corner) = round3(sk, l0, l1, 3.0)
  radius3(sk, arc, 3.0) |> ignore
  assert_eq(assert_solves(sk).dof, 0)
  for degrees in [10.0, 20.0, 40.0, 60.0, 0.0] {
    move_fix(sk, l0, turned_about_y(p0, degrees))
    move_fix(sk, corner, turned_about_y(p1, degrees))
    assert_eq(assert_solves(sk).dof, 0)
    assert_true((arc_radius(sk, arc) - 3.0).abs() < 1.0e-6)
    let fit = wire_named(sk, arc).fit
    let off : Double = arc_midpoint3(
      V3::of(fit[0]),
      V3::of(fit[1]),
      V3::of(fit[2]),
    )
    assert_true(off.abs() < 1.0e-6)
  }
}

///|
test "a chain of rounded corners follows its anchors" {
  let sk = Sketch::new()
  let pts = [
    v3(0.0, 0.0, -30.0),
    v3(0.0, 0.0, -15.0),
    v3(20.0, 0.0, -15.0),
    v3(20.0, 15.0, -15.0),
    v3(40.0, 15.0, -15.0),
  ]
  let lines = Array::makei(4, i => line3(sk, pts[i], pts[i + 1]))
  for i in 1..<4 {
    join3(sk, "\{lines[i - 1]}.end", "\{lines[i]}.start") |> ignore
  }
  fix3(sk, "\{lines[0]}.start")
  for l in lines {
    fix3(sk, "\{l}.end")
  }
  let arcs = []
  let corners = []
  for i in 1..<4 {
    let (arc, corner) = round3(sk, lines[i - 1], lines[i], 2.5)
    corners.push(corner)
    if arcs is [first, ..] {
      pair3(sk, "equal", first, arc, arcs=true) |> ignore
    } else {
      radius3(sk, arc, 2.5) |> ignore
    }
    arcs.push(arc)
  }
  assert_eq(assert_solves(sk).dof, 0)
  move_fix(sk, lines[0], turned_about_y(pts[0], 45.0))
  move_fix(sk, corners[0], turned_about_y(pts[1], 45.0))
  assert_eq(assert_solves(sk).dof, 0)
  for arc in arcs {
    assert_true((arc_radius(sk, arc) - 2.5).abs() < 1.0e-6)
  }
}

///|
test "a rounded corner that no longer fits names only real constraints" {
  let sk = Sketch::new()
  let l0 = line3(sk, v3(0.0, 0.0, -20.0), v3(0.0, 0.0, -10.0))
  let l1 = line3(sk, v3(0.0, 0.0, -10.0), v3(20.0, 0.0, -10.0))
  join3(sk, "\{l0}.end", "\{l1}.start") |> ignore
  fix3(sk, "\{l0}.start")
  fix3(sk, "\{l0}.end")
  fix3(sk, "\{l1}.end")
  let (arc, corner) = round3(sk, l0, l1, 3.0)
  radius3(sk, arc, 3.0) |> ignore
  // The first leg is now shorter than the round takes.
  move_fix(sk, corner, v3(0.0, 0.0, -19.0))
  let report = sk.solve_wires()
  assert_false(report.ok)
  assert_false(report.failing.is_empty())
  let known = sk.wire_constraints.map(c => c.id)
  assert_true(report.failing.all(id => known.contains(id)))
}

///|
fn tangent_to_xy(
  sk : Sketch,
  curve : String,
  end : Int32,
  is_arc : Bool,
) -> Unit {
  hold3(sk, {
    "type": "tangent_to_plane",
    "curve": Json::string(curve),
    "plane": "xy",
    "end": Json::number(end.to_double()),
    "curve_is_arc": Json::boolean(is_arc),
  })
  |> ignore
}

///|
/// The way an arc runs at its start.
fn arc_way(sk : Sketch, id : String) -> @values.Vec3 raise {
  let arc = wire_named(sk, id).arc.unwrap()
  let way = cross3(arc.normal, arc.start - arc.center)
  way.scale(1.0 / len3(way))
}

///|
test "square to a plane from lying in it, and tangent to a plane" {
  let sk = Sketch::new()
  let l = line3(sk, v3(2.0, 3.0, 0.0), v3(12.0, 3.0, 0.0))
  fix3(sk, "\{l}.start")
  hold3(sk, {
    "type": "perpendicular_to_plane",
    "line": Json::string(l),
    "plane": "xy",
  })
  |> ignore
  assert_solves(sk) |> ignore
  let d = run3(sk, l)
  assert_true(d.x.abs() < 1.0e-6 && d.y.abs() < 1.0e-6 && d.z.abs() > 1.0)
  // An arc in XZ, tangent to XY at its start.
  let arc = arc3(sk, v3(0.0, 0.0, 4.0), v3(5.0, 0.0, 9.0), v3(10.0, 0.0, 4.0))
  tangent_to_xy(sk, arc, 0, true)
  assert_solves(sk) |> ignore
  assert_true(at3(sk, "\{arc}.start").z.abs() < 1.0e-6)
  assert_true(arc_way(sk, arc).z.abs() < 1.0e-6)
  // A control point spline, at its start.
  let spline = control3(sk, [
    v3(0.0, 0.0, 2.0),
    v3(4.0, 0.0, 6.0),
    v3(8.0, 2.0, 9.0),
    v3(12.0, 4.0, 12.0),
  ])
  tangent_to_xy(sk, spline, 0, false)
  assert_solves(sk) |> ignore
  assert_true(at3(sk, "\{spline}.0").z.abs() < 1.0e-6)
  assert_true(at3(sk, "\{spline}.1").z.abs() < 1.0e-6)
  // The end of a line: it lies in the plane.
  let leg = line3(sk, v3(0.0, 0.0, 4.0), v3(10.0, 0.0, 9.0))
  tangent_to_xy(sk, leg, 0, false)
  assert_solves(sk) |> ignore
  assert_true(at3(sk, "\{leg}.start").z.abs() < 1.0e-6)
  assert_true(at3(sk, "\{leg}.end").z.abs() < 1.0e-6)
}

///|
test "3D curves turn tangent to planar ones" {
  let sk = Sketch::new()
  let l2 = sk.add_line(@values.vec2(0.0, 0.0), @values.vec2(20.0, 0.0))
  let l2 = sk.curves[l2].id
  let c2 = sk.curves[sk.add_circle(@values.vec2(0.0, 0.0), 10.0)].id
  // A line, touching the circle anywhere.
  let l3 = line3(sk, v3(-5.0, 14.0, 3.0), v3(8.0, 15.0, 5.0))
  hold3(sk, {
    "type": "tangent_curve",
    "curve": Json::string(l3),
    "target": Json::string(c2),
  })
  |> ignore
  let touching = (curve : String, target : String, is_arc : Bool) => {
    hold3(sk, {
      "type": "tangent_curve",
      "curve": Json::string(curve),
      "target": Json::string(target),
      "end": 0,
      "curve_is_arc": Json::boolean(is_arc),
    })
    |> ignore
  }
  // An arc square to the plane, by its start.
  let a3 = arc3(sk, v3(11.0, 0.5, 2.0), v3(15.0, 0.5, 7.0), v3(20.0, 0.5, 2.0))
  touching(a3, c2, true)
  // The start of a control point spline, to the line.
  let spline = control3(sk, [
    v3(4.0, 2.0, 3.0),
    v3(9.0, 4.0, 5.0),
    v3(14.0, 8.0, 9.0),
    v3(18.0, 10.0, 14.0),
  ])
  touching(spline, l2, false)
  assert_solves(sk, places=on_xy()) |> ignore
  let (s, d) = (at3(sk, "\{l3}.start"), run3(sk, l3))
  assert_true(s.z.abs() < 1.0e-6 && at3(sk, "\{l3}.end").z.abs() < 1.0e-6)
  assert_true((len3(cross3(s, d)) / len3(d) - 10.0).abs() < 1.0e-5)
  let p = at3(sk, "\{a3}.start")
  assert_true(p.z.abs() < 1.0e-6)
  assert_true(((p.x * p.x + p.y * p.y).sqrt() - 10.0).abs() < 1.0e-5)
  let round = cross3(@values.vec3_z, p)
  let round = round.scale(1.0 / len3(round))
  assert_true(len3(cross3(arc_way(sk, a3), round)) < 1.0e-6)
  for i in 0..<2 {
    let q = at3(sk, "\{spline}.\{i}")
    assert_true(q.y.abs() < 1.0e-6 && q.z.abs() < 1.0e-6)
  }
}

///|
test "following gives 3D dimensions and points their values and solves them" {
  let sk = Sketch::new()
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(3.0, 4.0, 0.0))
  hold3(sk, {
    "type": "fix",
    "p": ref3(sk, "\{l}.start"),
    "at": [0.0, 0.0, 0.0],
    "exprs": { "z": "d1 / 2" },
  })
  |> ignore
  let k = length3(sk, l, 5.0)
  sk.wire_constraints[1] = sk.wire_constraints[1].with_number(
    "param",
    Json::string("d1"),
  )
  along3(sk, l, "x") |> ignore
  let mm = (v : Double) => Map([("d1", @expr.Value::length(v))])
  assert_eq(sk.unfollowed().map(u => u.id), ["k1", k])
  let report = sk.follow_wires(mm(10.0))
  assert_true(report.ok)
  assert_eq(report.dof, 0)
  assert_true(close3(at3(sk, "\{l}.start"), v3(0.0, 0.0, 5.0)))
  assert_true(close3(at3(sk, "\{l}.end"), v3(10.0, 0.0, 5.0)))
  assert_true(sk.unfollowed(wires=report).is_empty())
  // Once more it is as it was.
  let was = sk.copy()
  sk.follow_wires(mm(10.0)) |> ignore
  assert_true(sk == was)
  // What can't be changes nothing.
  for
    case in [
      (Map([]), "expression: unknown parameter `d1`"),
      (mm(-1.0), "invalid value: k2: "),
      (mm(5.0e6), "invalid value: k2: "),
      (mm(1.0e300), "invalid value: k1: 3D point out of range"),
    ] {
    try sk.follow_wires(case.0) catch {
      Invalid(why) => if !why.has_prefix(case.1) { fail(why) }
      _ => fail("another error")
    } noraise {
      _ => fail("nothing was refused")
    }
    assert_true(sk == was)
  }
}

///|
test "a dimension that measures from a place not known keeps its value" {
  let sk = Sketch::new()
  let p = sk.points[sk.add_point(@values.vec2(3.0, 4.0))].id
  let q = drawn_through3(sk, [v3(0.0, 0.0, 0.0)])
  let k = hold3(sk, {
    "type": "distance",
    "a": { "wire": Json::string(p), "index": 0 },
    "b": ref3(sk, q),
    "value": 1.0,
    "driven": true,
  })
  let was = sk.copy()
  let report = sk.follow_wires(Map([]))
  assert_true(report.ok && report.unplaced.is_empty())
  assert_eq(report.unmeasured, [k])
  assert_true(sk == was)
  let report = sk.follow_wires(Map([]), places=on_xy())
  assert_true(report.unmeasured.is_empty())
  let entry = sk.wire_constraints[0].space_law(on_xy())
  assert_eq(entry.law.value(), Some(5.0))
}

///|
test "following leaves what has no known place as it was saved" {
  let sk = Sketch::new()
  let p2 = sk.points[sk.add_point(@values.vec2(5.0, 5.0))].id
  let l = line3(sk, v3(0.0, 0.0, 0.0), v3(3.0, 4.0, 0.0))
  length3(sk, l, 5.0) |> ignore
  sk.wire_constraints[0] = sk.wire_constraints[0].with_number(
    "param",
    Json::string("d1"),
  )
  let k = hold3(sk, {
    "type": "coincident",
    "a": ref3(sk, "\{l}.start"),
    "b": { "wire": Json::string(p2), "index": 0 },
  })
  let values = Map([("d1", @expr.Value::length(10.0))])
  let was = sk.copy()
  let refused = try sk.follow_wires(Map([]), places=on_xy()) catch {
    Invalid(why) => why
    _ => "another error"
  } noraise {
    _ => "nothing"
  }
  assert_eq(refused, "unknown parameter `d1`")
  let report = sk.follow_wires(values)
  assert_false(report.ok)
  assert_eq(report.unplaced, [k])
  assert_true(report.failure(f => f).contains(k))
  assert_true(sk == was)
  assert_eq(sk.unfollowed(wires=report).length(), 1)
  let design : DesignParameters = { defs: [], driven: [], length_unit: 1.0, }
  // The report of the whole sketch says so too, and with the plane both follow.
  let report = sk.follow_parameters(values, design, Map([]))
  assert_true(report.status is Solved)
  assert_true(report.wires is Some({ unplaced: [_], .. }))
  assert_true(sk.wires == was.wires)
  let report = sk.follow_parameters(values, design, Map([]), places=on_xy())
  assert_true(report.wires is Some({ ok: true, dof: 2, .. }))
  assert_true(close3(at3(sk, "\{l}.start"), v3(5.0, 5.0, 0.0)))
  assert_true((len3(run3(sk, l)) - 10.0).abs() < 1.0e-7)
}
