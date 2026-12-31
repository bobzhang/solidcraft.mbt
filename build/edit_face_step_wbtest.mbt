// Edit Face: the tests of crates/engine/src/cmd/edit_face_tests.rs and crates/doc/src/eval_edit_face.rs
// on the designs their commands make. Left out: undo, the component moved with its edit and the
// occurrences (the caller's), Form mode, and the round trip through the document.

///|
/// The cubic of control points (0, 0), (10, 10), (20, -10), (30, 0) at z = 0, 10 and `top`, lofted into
/// one open sheet, and the steps after it.
fn panel_design(top : Double, after : Array[String]) -> Array[String] {
  let section = (id : Int32, z : Double) => {
    spline_sketch(id, level(z), [(0, 0), (10, 10), (20, -10), (30, 0)]).replace(
      old="\"periodic\"",
      new="\"control\":true,\"periodic\"",
    )
  }
  [
    section(1, 0.0),
    section(2, 10.0),
    section(3, top),
    "{\"id\":4,\"name\":\"Loft\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"c1\"]},{\"sketch\":2,\"curves\":[\"c1\"]},{\"sketch\":3,\"curves\":[\"c1\"]}],\"body_names\":[\"Panel\"]}",
    ..after,
  ]
}

///|
fn step_text(id : Int32, kind : String, fields : Map[String, Json]) -> String {
  let all : Map[String, Json] = {
    "id": Json::number(id.to_double()),
    "name": Json::string("Edit\{id}"),
    "type": Json::string(kind),
  }
  for k, v in fields {
    all[k] = v
  }
  Json::object(all).stringify()
}

///|
/// The panel's net with its sections along v, the first at z = 0.
fn panel_net(model : Model) -> Array[Array[@values.Vec3]] raise {
  let rows = model.face_net("Panel", p3(0.0, 0.0, 0.0)).points
  if rows.all(r => r[0].z.abs() < 1.0e-9) {
    rows
  } else {
    Array::makei(rows[0].length(), j => rows.map(r => r[j]))
  }
}

///|
/// The edit of `body`'s face at `at` that moves each point by what `by` says of it.
fn edit_of(
  model : Model,
  id : Int32,
  body : String,
  at : @values.Vec3,
  by : (@values.Vec3) -> @values.Vec3?,
  freeform~ : Bool = false,
) -> String raise {
  let moves = []
  for i, row in model.face_net(body, at, freeform~).points {
    for j, p in row {
      if by(p) is Some(d) {
        moves.push(((i, j), d))
      }
    }
  }
  step_text(id, "edit_face", model.edit_face_start(body, at, moves, freeform~))
}

///|
let on_panel : @values.Vec3 = p3(0.0, 0.0, 0.0)

///|
test "an inner point moves by exactly its move and the sides stay" {
  let plain = trim_model(panel_design(20.0, []))
  let before = panel_net(plain)
  assert_true(before.length() >= 3 && before[0].length() >= 3)
  let by = p3(0.0, 4.0, 3.0)
  let edit = step_text(
    5,
    "edit_face",
    plain.edit_face_start("Panel", on_panel, [((1, 1), by)]),
  )
  let model = trim_model(panel_design(20.0, [edit]))
  all_made(model)
  let after = panel_net(model)
  assert_eq(after.length(), before.length())
  for i, row in before {
    for j, p in row {
      let want = if (i, j) == (1, 1) { p + by } else { p }
      assert_true(after[i][j].dist(want) <= 1.0e-9)
    }
  }
  assert_eq(body_named(model, "Panel").shape.faces.length(), 1)
  assert_eq(body_face_names(model, "Panel"), body_face_names(plain, "Panel"))
}

///|
/// The top section moved up after the edit: the panel lofted again takes the same displacement.
test "the edit follows its face through an upstream change" {
  let by = p3(0.0, -6.0, 0.0)
  let edit = step_text(
    5,
    "edit_face",
    trim_model(panel_design(20.0, [])).edit_face_start("Panel", on_panel, [
      ((1, 1), by),
    ]),
  )
  let base = panel_net(trim_model(panel_design(35.0, [])))
  let model = trim_model(panel_design(35.0, [edit]))
  all_made(model)
  let now = panel_net(model)
  for i, row in base {
    for j, p in row {
      let want = if (i, j) == (1, 1) { p + by } else { p }
      assert_true(now[i][j].dist(want) <= 1.0e-9)
    }
  }
}

///|
const CAN : String = "{\"id\":1,\"name\":\"Can\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"20\",\"operation\":\"new_body\",\"body_names\":[\"Can\"]}"

///|
const BLOCK : String = "{\"id\":1,\"name\":\"Box\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Box\"]}"

///|
/// Every point of the side's top row moved out by half the radius: a cone's frustum with its cap
/// following in its plane.
test "a cylinder widened at its top is a frustum with its cap following" {
  let can = trim_model([CAN])
  let side = p3(10.0, 0.0, 10.0)
  let plain = try can.face_net("Can", side) catch {
    e => e.message()
  } noraise {
    _ => "read"
  }
  assert_true(plain.contains("not_spline"))
  let edit = edit_of(can, 2, "Can", side, freeform=true, p => {
    if (p.z - 20.0).abs() < 1.0e-9 {
      Some(p3(0.5 * p.x, 0.5 * p.y, 0.0))
    } else {
      None
    }
  })
  let model = trim_model([CAN, edit])
  all_made(model)
  let frustum = 3.141592653589793 * 20.0 * (100.0 + 150.0 + 225.0) / 3.0
  let v = body_measures(model, "Can").volume
  assert_true((v - frustum).abs() <= 1.0e-6 * frustum)
  assert_eq(body_named(model, "Can").shape.faces.length(), 3)
}

///|
test "a box's top raised takes its walls along and a lifted rim is refused" {
  let block = trim_model([BLOCK])
  let top = p3(5.0, 5.0, 10.0)
  let up = (_ : @values.Vec3) => Some(p3(0.0, 0.0, 2.0))
  let edit = edit_of(block, 2, "Box", top, freeform=true, up)
  // never converted unasked
  assert_eq(
    why_refused([
      BLOCK,
      edit.replace(old="\"freeform\":true", new="\"freeform\":false"),
    ]),
    "Edit Face can't follow its face: it is now a plane surface; edit it again with Convert to freeform (not_spline)",
  )
  let model = trim_model([BLOCK, edit])
  all_made(model)
  let v = body_measures(model, "Box").volume
  assert_true((v - 1200.0).abs() <= 1.0e-6 * 1200.0)
  assert_eq(body_face_names(model, "Box"), body_face_names(block, "Box"))
  let lifted = edit_of(
    trim_model([CAN]),
    2,
    "Can",
    p3(10.0, 0.0, 10.0),
    freeform=true,
    p => {
      if (p.z - 20.0).abs() < 1.0e-9 && p.y > 5.0 {
        Some(p3(0.0, 0.0, 3.0))
      } else {
        None
      }
    },
  )
  assert_eq(
    why_refused([CAN, lifted]),
    "Edit Face: the edit failed: not supported yet: a moved edge leaves the plane of a face it bounds (failed)",
  )
}

///|
test "locked points and hostile moves are refused" {
  let model = trim_model(panel_design(20.0, []))
  let why = (at : (Int32, Int32), by : @values.Vec3, locks : @network.Locks) => {
    try model.edit_face_start("Panel", on_panel, [(at, by)], locks~) catch {
      e => e.message()
    } noraise {
      _ => "taken"
    }
  }
  let none = @network.Locks::none()
  let up = p3(0.0, 1.0, 0.0)
  assert_true(why((1, 1), up, { ..none, u_min: 2, v_min: 2, }).contains("lock"))
  assert_true(why((40, 1), up, none).contains("outside the net"))
  assert_true(why((-1, 1), up, none).contains("outside the net"))
  assert_true(why((1, 1), p3(0.0, 0.0, 0.0), none).contains("move nothing"))
  assert_true(
    why((1, 1), p3(0.0, @double.infinity, 0.0), none).contains("not finite"),
  )
}

///|
test "a field that is not a net is refused before the kernel" {
  let field = (
    degree : String,
    count : String,
    knots : String,
    vectors : String,
  ) => {
    "{\"id\":2,\"name\":\"Edit\",\"type\":\"edit_face\",\"body\":\"Box\",\"face\":[5,5,10],\"freeform\":true,\"field\":{\"degree\":\{degree},\"count\":\{count},\"knots\":\{knots},\"vectors\":\{vectors}},\"made_on\":{\"degree\":{\"u\":1,\"v\":1},\"count\":{\"u\":2,\"v\":2}}}"
  }
  let (one, two) = ("{\"u\":1,\"v\":1}", "{\"u\":2,\"v\":2}")
  let knots = "{\"u\":[0,0,1,1],\"v\":[0,0,1,1]}"
  let still = "[[0,0,0],[0,0,0],[0,0,0],[0,0,0]]"
  all_made(trim_model([BLOCK, field(one, two, knots, still)]))
  let why = step => why_refused([BLOCK, step])
  assert_eq(
    why(field("{\"u\":0,\"v\":1}", two, knots, still)),
    "Edit Face: each degree must be 1 to 16",
  )
  assert_eq(
    why(field(one, "{\"u\":2,\"v\":1}", knots, still)),
    "Edit Face: each count must be more than its degree and at most 4096",
  )
  let rise = "Edit Face: the knots must rise from 0 to 1, count plus degree plus 1 of them each way"
  assert_eq(
    why(field(one, two, "{\"u\":[0,0.5,0.2,1],\"v\":[0,0,1,1]}", still)),
    rise,
  )
  assert_eq(
    why(field(one, two, "{\"u\":[0,0,1,1],\"v\":[0,0,1]}", still)),
    rise,
  )
  let finite = "Edit Face: the field needs count.u * count.v finite displacements"
  assert_eq(why(field(one, two, knots, "[[0,0,0],[0,0,0],[0,0,0]]")), finite)
  assert_eq(
    why(field(one, two, knots, "[[0,0,0],[0,0,0],[null,0,0],[0,0,0]]")),
    finite,
  )
}

///|
/// The ways an Edit Face can't follow a net that changed each say what changed.
test "what changed under an edit is said" {
  let clamped = [0.0, 0.0, 0.0, 0.0, 0.25, 0.5, 0.75, 1.0, 1.0, 1.0, 1.0]
  let moved = clamped.copy()
  moved[5] += 0.005
  let net = (degree : (Int32, Int32), count : (Int32, Int32)) => {
    let n : @network.TensorNet = {
      degree,
      knots: (clamped, clamped),
      points: Array::makei(count.0, _ => {
        Array::make(count.1, @geom.HPoint::weighted(p3(0.0, 0.0, 0.0), 1.0))
      }),
      rational: false,
    }
    n
  }
  let field = (u : Array[Double], v : Array[Double]) => {
    let f : @network.OffsetField = {
      degree: (3, 3),
      knots: (u, v),
      vectors: [],
    }
    f
  }
  let kept : FieldKept = {
    field: field(clamped, clamped),
    degree: (3L, 3L),
    count: (7L, 7L),
    same_sense: Some(true),
  }
  let same = net((3, 3), (7, 7))
  assert_eq(
    net_change(kept, net((3, 3), (9, 7)), None),
    "changed from 7 x 7 to 9 x 7 points",
  )
  let says = (still : @network.OffsetField?) => net_change(kept, same, still)
  assert_eq(
    says(Some(field(moved, clamped))),
    "still has 7 x 7 points, but its knots along u moved",
  )
  assert_eq(
    says(Some(field(clamped, moved))),
    "still has 7 x 7 points, but its knots along v moved",
  )
  assert_eq(
    says(Some(field(moved, moved))),
    "still has 7 x 7 points, but its knots along u and v moved",
  )
  assert_eq(
    net_change(kept, net((2, 3), (7, 7)), None),
    "still has 7 x 7 points, but its degrees changed from 3 x 3 to 2 x 3",
  )
  let none = "still has 7 x 7 points, but is no longer the net the edit was made on"
  assert_eq(says(Some(field(clamped, clamped))), none)
  assert_eq(says(None), none)
}

///|
/// A sheet of 2 x 5 points, a corner of it moved by an edit, then its inner knot along v moved from 0.5 to
/// 0.6 of the way, all knots run three times as far.
test "a moved knot under a moved side is named" {
  let sheet = (inner : Double, end : Double) => {
    let rows = [0.0, 10.0].map(x => {
      "[" +
      [0.0, 5.0, 10.0, 15.0, 20.0]
      .map(y => "[\{x},\{y},\{0.1 * y * y}]")
      .join(",") +
      "]"
    })
    let e = end
    "{\"id\":1,\"name\":\"Net\",\"type\":\"surface_from_net\",\"body_names\":[\"Net\"],\"net\":{\"degree\":{\"u\":1,\"v\":3},\"knots\":{\"u\":[0,0,\{e},\{e}],\"v\":[0,0,0,0,\{inner * e},\{e},\{e},\{e},\{e}]},\"control_points\":[\{rows.join(",")}]}}"
  }
  let made = trim_model([sheet(0.5, 1.0)])
  let at = p3(0.0, 0.0, 0.0)
  let edit = step_text(
    2,
    "edit_face",
    made.edit_face_start("Net", at, [((0, 0), p3(0.0, 0.0, 1.0))]),
  )
  all_made(trim_model([sheet(0.5, 1.0), edit]))
  let (size, along) = if made.face_net("Net", at).points.length() == 2 {
    ("2 x 5", "v")
  } else {
    ("5 x 2", "u")
  }
  assert_eq(
    why_refused([sheet(0.6, 3.0), edit]),
    "Edit Face can't follow its face: its control net still has \{size} points, but its knots along \{along} moved, and the edit moves its edges; edit the face again (net_changed)",
  )
}

///|
/// A half turned block from lines alone: its flat sides are planes, which hold the moved rims. The volume
/// is SolidCraft's own.
test "a wall of a half turned solid is widened between its flat sides" {
  let steps = [
    "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":5,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[3.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[5.25,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[4.25,9.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[3.0,9.0]}]},\"id\":1,\"suppressed\":false,\"name\":\"S1\"}",
    "{\"type\":\"revolve\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"y\"},\"angle\":\"180\",\"operation\":\"new_body\",\"body_names\":[\"A\"],\"id\":2,\"suppressed\":false,\"name\":\"S2\"}",
    "{\"type\":\"edit_face\",\"body\":\"A\",\"face\":[1.8369701987210297e-16,-3.0,4.5],\"field\":{\"degree\":{\"u\":2,\"v\":1},\"count\":{\"u\":5,\"v\":2},\"knots\":{\"u\":[0.0,0.0,0.0,0.5000000000000002,0.5000000000000002,1.0,1.0,1.0],\"v\":[0.0,0.0,1.0,1.0]},\"vectors\":[[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[1.6,0.0,0],[1.6,0.0,0]]},\"made_on\":{\"degree\":{\"u\":2,\"v\":1},\"count\":{\"u\":5,\"v\":2}},\"freeform\":true,\"id\":3,\"suppressed\":false,\"name\":\"S3\"}",
  ]
  let model = trim_model(steps)
  all_made(model)
  let m = body_measures(model, "A")
  assert_true((m.volume - 214.513423884).abs() <= 1.0e-6 * 214.0)
  assert_true((m.area - 309.37456877).abs() <= 1.0e-6 * 309.0)
}

///|
/// Sheets turned about the vertical axis from lines (`l`), arcs (`a`: centre, start, end) and splines (`s`), and
/// whether SolidCraft's own net of the face at the point runs round the axis along u: it says so where an
/// edit was made on the other one.
test "a turned wall's net runs as SolidCraft's does" {
  let cases = [
    // right-up-360-S
    (
      [(6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["s1,2,3"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      true,
    ),
    // right-up-360-LS
    (
      [(8.0, -4.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "s2,3,4"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      false,
    ),
    // right-up--360-LS
    (
      [(8.0, -4.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "s2,3,4"],
      "-360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      true,
    ),
    // right-down--360-SL
    (
      [(8.0, 13.0), (6.5, 9.0), (7.5, 5.0), (6.0, 0.0)],
      ["l1,2", "s2,3,4"],
      "-360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      false,
    ),
    // left-up--360-LS
    (
      [(-8.0, -4.0), (-6.0, 0.0), (-7.5, 5.0), (-6.5, 9.0)],
      ["l1,2", "s2,3,4"],
      "-360",
      p3(-7.1650236684420445, -2.2164015499600467, 5.0),
      false,
    ),
    // left-down-360-SL
    (
      [(-8.0, 13.0), (-6.5, 9.0), (-7.5, 5.0), (-6.0, 0.0)],
      ["l1,2", "s2,3,4"],
      "360",
      p3(-7.1650236684420445, -2.2164015499600467, 5.0),
      false,
    ),
    // right-up-90-LS
    (
      [(8.0, -4.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "s2,3,4"],
      "90",
      p3(5.303300858899107, -5.303300858899106, 5.0),
      true,
    ),
    // right-up-360-LLS
    (
      [(8.0, -6.0), (9.0, -3.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "l2,3", "s3,4,5"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      false,
    ),
    // right-up--360-LLS
    (
      [(8.0, -6.0), (9.0, -3.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "l2,3", "s3,4,5"],
      "-360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      true,
    ),
    // right-up-360-PS
    (
      [(3.0, 0.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "s2,3,4"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      false,
    ),
    // right-up--360-PS
    (
      [(3.0, 0.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "s2,3,4"],
      "-360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      false,
    ),
    // right-up-360-QS
    (
      [(10.0, 0.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "s2,3,4"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      true,
    ),
    // right-up-360-LPS
    (
      [(9.0, -6.0), (9.0, 0.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["l1,2", "l2,3", "s3,4,5"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      true,
    ),
    // right-up-360-AS
    (
      [(4.0, 0.0), (4.0, -2.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["a1,2,3", "s3,4,5"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      false,
    ),
    // right-up--360-AS
    (
      [(4.0, 0.0), (4.0, -2.0), (6.0, 0.0), (7.5, 5.0), (6.5, 9.0)],
      ["a1,2,3", "s3,4,5"],
      "-360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      true,
    ),
    // left-down-360-LLS
    (
      [(-6.5, 9.0), (-7.5, 5.0), (-6.0, 0.0), (-9.0, -3.0), (-8.0, -6.0)],
      ["s1,2,3", "l3,4", "l4,5"],
      "360",
      p3(-7.1650236684420445, -2.2164015499600467, 5.0),
      false,
    ),
    // right-up-360-SLT
    (
      [
        (6.0, 0.0),
        (7.5, 5.0),
        (6.5, 9.0),
        (8.0, 13.0),
        (7.4, 15.0),
        (8.0, 18.0),
      ],
      ["s1,2,3", "l3,4", "s4,5,6"],
      "360",
      p3(7.1650236684420445, 2.2164015499600467, 5.0),
      true,
    ),
    // one (its own net)
    (
      [(8.8, -0.91), (11.02, 3.338)],
      ["l1,2"],
      "360",
      p3(9.467384607234756, 2.928605248013875, 1.214),
      true,
    ),
    // one (its own net)
    (
      [(7.86, 3.68), (5.17, 0.72)],
      ["l1,2"],
      "360",
      p3(6.224017226653324, 1.9253141463986274, 2.2),
      false,
    ),
    // one (its own net)
    (
      [(-7.22, 1.08), (-10.5, 6.548)],
      ["l1,2"],
      "360",
      p3(-8.464281293652869, -2.6183090310194683, 3.814),
      false,
    ),
    // one (its own net)
    (
      [(-8.38, 3.826), (-5.23, -0.19)],
      ["l1,2"],
      "360",
      p3(-6.501064808499749, -2.0110150063304157, 1.818),
      true,
    ),
    // one (its own net)
    (
      [(8.43, -1.66), (11.38, 1.1)],
      ["l1,2"],
      "180",
      p3(6.065063272777267e-16, -9.905000000000001, -0.2799999999999998),
      true,
    ),
    // one (its own net)
    (
      [(8.63, 4.616), (6.36, -0.9)],
      ["l1,2"],
      "180",
      p3(4.589363879804707e-16, -7.495000000000001, 1.8579999999999999),
      false,
    ),
    // rect (its own net)
    (
      [(5.89, -0.11), (6.0, 11.92), (7.56, 11.92), (8.55, -0.11)],
      ["l1,2", "l2,3", "l3,4", "l4,1"],
      "360",
      p3(5.679475427851727, 1.7568676286016638, 5.905),
      false,
    ),
    // bow (its own net)
    (
      [(5.92, 0.0), (9.122139, 0.224517), (8.622502, 1.732219)],
      ["a1,2,3"],
      "360",
      p3(8.566546243467808, 2.649943287061738, 1.009759),
      true,
    ),
  ]
  for c in cases {
    let (points, curves, angle, at, round_first) = c
    let numbers = (t : String) => t.split(",").to_array()
    let drawn = curves.mapi((i, t) => {
      let n = numbers(t.unsafe_substring(start=1, end=t.length()))
      let rest = match t.unsafe_get(0) {
        'l' => "\"type\":\"line\",\"a\":\{n[0]},\"b\":\{n[1]}"
        'a' => "\"type\":\"arc\",\"c\":\{n[0]},\"a\":\{n[1]},\"b\":\{n[2]}"
        _ => "\"type\":\"spline\",\"degree\":3,\"pts\":[\{n.join(",")}]"
      }
      "{\"id\":\"c\{i + 1}\",\"construction\":false,\{rest}}"
    })
    let placed = points.mapi((i, p) => {
      "{\"fixed\":false,\"id\":\"p\{i + 1}\",\"pos\":[\{p.0},\{p.1}]}"
    })
    let ids = curves.mapi((i, _) => "\"c\{i + 1}\"").join(",")
    let model = trim_model([
      "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":99,\"c\":99,\"l\":99,\"a\":99},\"curves\":[\{drawn.join(",")}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},\{placed.join(",")}]},\"id\":1,\"suppressed\":false,\"name\":\"S1\"}",
      "{\"type\":\"surface_revolve\",\"sketch\":1,\"curves\":[\{ids}],\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"y\"},\"angle\":\"\{angle}\",\"faced\":true,\"whole_curves\":true,\"body_names\":[\"A\"],\"id\":2,\"suppressed\":false,\"name\":\"S2\"}",
    ])
    let net = model.face_net("A", at, freeform=true)
    let (rows, cols) = (net.points.length(), net.points[0].length())
    // two points more for each quarter turn begun
    let round = match angle {
      "360" | "-360" => rows == 9
      "180" => rows == 5
      _ => rows == 3
    }
    assert_eq(
      (points[0], angle, rows, cols, round),
      (points[0], angle, rows, cols, round_first),
    )
  }
}

///|
/// The two sides of a tube's seam are one edge drawn on one net: a point moved beside the seam takes both along,
/// each by its own trim. The area is SolidCraft's (0.70.0).
test "a point beside a tube's seam moves" {
  let model = trim_model([
    "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":3,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"circle\",\"c\":1,\"r\":1.5},{\"id\":\"c2\",\"construction\":false,\"type\":\"circle\",\"c\":2,\"r\":2}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-4.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[3.0,1.0]}]},\"id\":1,\"name\":\"S1\"}",
    "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":3,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.0,9.368]}]},\"id\":2,\"name\":\"S2\"}",
    "{\"type\":\"surface_sweep\",\"sketch\":1,\"curves\":[\"c1\",\"c2\"],\"stays_surface\":true,\"whole_curves\":true,\"path_sketch\":2,\"path\":[\"c1\"],\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
    "{\"type\":\"edit_face\",\"body\":\"A\",\"face\":[5.0,1.0,4.684],\"field\":{\"degree\":{\"u\":2,\"v\":1},\"count\":{\"u\":9,\"v\":2},\"knots\":{\"u\":[0.0,0.0,0.0,0.25,0.25,0.5,0.5,0.75,0.75,1.0,1.0,1.0],\"v\":[0.0,0.0,1.0,1.0]},\"vectors\":[[0.0,0.0,0.0],[-1.58,-0.03,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0]]},\"made_on\":{\"degree\":{\"u\":2,\"v\":1},\"count\":{\"u\":9,\"v\":2}},\"freeform\":true,\"id\":4,\"name\":\"S4\"}",
  ])
  all_made(model)
  guard body_named(model, "A").shape.brep is Some(brep) else { fail("no A") }
  assert_true((@tess.measure(brep).area - 203.805007547).abs() < 1.0e-6)
}

///|
/// A cylinder that a sweep cut at a corner of its path has no net to edit, though the whole one has.
test "a wall cut at a sweep's mitre has no net" {
  let model = trim_model([
    "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":5,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[5.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[0.0,5.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[-4.0,5.0]}]},\"id\":1,\"name\":\"S1\"}",
    "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":4,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.0,20.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[20.0,20.0]}]},\"id\":2,\"name\":\"S2\"}",
    "{\"type\":\"surface_sweep\",\"sketch\":1,\"curves\":[\"c1\",\"c2\"],\"stays_surface\":true,\"whole_curves\":true,\"path_sketch\":2,\"path\":[\"c1\",\"c2\"],\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
    "{\"type\":\"edit_face\",\"body\":\"A\",\"face\":[3.5355339059327378,3.5355339059327378,4],\"freeform\":true,\"field\":{\"degree\":{\"u\":2,\"v\":1},\"count\":{\"u\":3,\"v\":2},\"knots\":{\"u\":[0,0,0,1,1,1],\"v\":[0,0,1,1]},\"vectors\":[[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0]]},\"made_on\":{\"degree\":{\"u\":2,\"v\":1},\"count\":{\"u\":3,\"v\":2}},\"id\":4,\"name\":\"S4\"}",
  ])
  guard model.features()[3].outcome is Failed(why) else { fail("made") }
  assert_eq(
    why, "Edit Face can't follow its face: it is now a cylinder surface, which has no control net to edit (not_spline)",
  )
}

///|
/// A line and an arc swept aslant as a sheet: the line's far edge runs on to the moved corner, as in SolidCraft 0.70.0.
test "a line swept aslant follows a moved corner" {
  let rows : Array[(String, Double, String)] = [
    (
      "",
      95.9734485742,
      (
        #|{"format":"solidcraft/99","name":"lea-la-u1","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":2,"b":4}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[8.0,0.0]},{"fixed":false,"id":"p2","pos":[5.0,0.0]},{"fixed":false,"id":"p3","pos":[0.0,0.0]},{"fixed":false,"id":"p4","pos":[0.0,5.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[3.0,8.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"edit_face","body":"A","face":[5.035533905932738,3.5355339059327378,4],"freeform":true,"field":{"degree":{"u":2,"v":1},"count":{"u":3,"v":2},"knots":{"u":[0,0,0,1,1,1],"v":[0,0,1,1]},"vectors":[[0,0,-2],[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0]]},"made_on":{"degree":{"u":2,"v":1},"count":{"u":3,"v":2}},"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
    (
      "",
      79.1599052147,
      (
        #|{"format":"solidcraft/99","name":"leb-la-u1","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":2,"b":4}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[8.0,0.0]},{"fixed":false,"id":"p2","pos":[5.0,0.0]},{"fixed":false,"id":"p3","pos":[0.0,0.0]},{"fixed":false,"id":"p4","pos":[0.0,5.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[-3.0,-8.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"edit_face","body":"A","face":[2.0355339059327378,3.5355339059327378,-4],"freeform":true,"field":{"degree":{"u":2,"v":1},"count":{"u":3,"v":2},"knots":{"u":[0,0,0,1,1,1],"v":[0,0,1,1]},"vectors":[[0,0,-2],[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0]]},"made_on":{"degree":{"u":2,"v":1},"count":{"u":3,"v":2}},"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
    (
      "Edit Face: the edit failed: not supported yet: a moved edge leaves the plane of a face it bounds (failed)",
      90.6177247656,
      (
        #|{"format":"solidcraft/99","name":"lea-cw-u1","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":4,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,8.0]},{"fixed":false,"id":"p2","pos":[0.0,5.0]},{"fixed":false,"id":"p3","pos":[0.0,0.0]},{"fixed":false,"id":"p4","pos":[5.0,0.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[3.0,8.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"edit_face","body":"A","face":[5.035533905932738,3.5355339059327378,4],"freeform":true,"field":{"degree":{"u":2,"v":1},"count":{"u":3,"v":2},"knots":{"u":[0,0,0,1,1,1],"v":[0,0,1,1]},"vectors":[[0,0,-2],[0,0,0],[0,0,0],[0,0,0],[0,0,0],[0,0,0]]},"made_on":{"degree":{"u":2,"v":1},"count":{"u":3,"v":2}},"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  ]
  for row in rows {
    let (said, area, text) = row
    let model = Model::open(@utf8.encode(text))
    let why = model
      .features()
      .filter_map(f => if f.outcome is Failed(why) { Some(why) } else { None })
    if said == "" {
      assert_eq(why, [])
    } else {
      assert_eq(why.length(), 1)
      assert_true(why[0].contains(said))
    }
    guard body_named(model, "A").shape.brep is Some(brep) else {
      fail("no record")
    }
    assert_true((@tess.measure(brep).area - area).abs() <= 1.0e-6 * area)
  }
}

///|
/// SolidCraft 0.70.0 saves the face's name in `face_names`: the edit follows it when the point is
/// no longer on the face, and is refused when no face has the name.
test "a face saved with its name is found by it" {
  let block = trim_model([BLOCK])
  let step = edit_of(block, 2, "Box", p3(5.0, 5.0, 10.0), freeform=true, _ => {
    Some(p3(0.0, 0.0, 2.0))
  })
  let edit = (name : String, up : Double) => {
    guard @json.parse(step) is Object(fields) else { fail("the step") }
    fields["face_names"] = [name]
    fields["face"] = [5.0, 5.0, up]
    Json::object(fields).stringify()
  }
  let name = "F1:+z"
  assert_true(body_face_names(block, "Box").contains(name))
  let height = (step : String) => {
    let model = trim_model([BLOCK, step])
    all_made(model)
    guard body_named(model, "Box").shape.brep is Some(brep) else {
      fail("no body")
    }
    @tess.measure(brep).max.z
  }
  assert_true((height(edit(name, 10.0)) - 12.0).abs() < 1.0e-9)
  assert_true((height(edit(name, 40.0)) - 12.0).abs() < 1.0e-9)
  assert_true((height(edit("", 10.0)) - 12.0).abs() < 1.0e-9)
  assert_eq(
    why_refused([BLOCK, edit("F1:side:c97", 10.0)]),
    "Edit2: the reference `F1:side:c97` no longer exists as it was picked; reselect it",
  )
}
