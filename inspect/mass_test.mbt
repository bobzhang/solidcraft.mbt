///|
fn boxed(
  id : Int32,
  corner : String,
  size : String,
  component : Int32,
) -> String {
  let size = size.split(",").to_array()
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{corner}],\"length\":\"\{size[0]}\",\"width\":\"\{size[1]}\",\"height\":\"\{size[2]}\",\"operation\":\"new_body\",\"param_names\":[\"a\{id}\",\"b\{id}\",\"c\{id}\"],\"component\":\{component},\"body_names\":[\"Body\{id}\"]}"
}

///|
fn opened(rest : String) -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[],\{rest}}",
      ),
    ),
  )
}

///|
fn rounded(x : Double) -> Double {
  (x * 1.0e6).round() / 1.0e6 + 0.0
}

///|
fn told(m : @inspect.Masses) -> Json {
  let at = (p : @values.Vec3) => {
    Json::array([p.x, p.y, p.z].map(x => Json::number(rounded(x))))
  }
  let rows = (t : Array[Array[Double]]) => {
    Json::array(
      t.map(row => Json::array(row.map(x => Json::number(rounded(x))))),
    )
  }
  let out : Map[String, Json] = {
    "volume": Json::number(rounded(m.volume)),
    "mass": Json::number(rounded(m.mass)),
    "centre": at(m.centre),
  }
  if m.inertia is Some(t) {
    out["inertia"] = rows(t)
  }
  if m.principal is Some((moments, axes)) {
    out["moments"] = rows([moments])
    out["axes"] = Json::array(axes.map(at))
  }
  out["bodies"] = Json::array(
    m.bodies.map(b => Json::string("\{b.title} \{b.material} \{b.density}")),
  )
  if !m.skipped.is_empty() {
    out["skipped"] = Json::array(
      m.skipped.map(s => Json::string("\{s.0}: \{s.1}")),
    )
  }
  Json::object(out)
}

///|
test "a box has the mass and the inertia of the formula" {
  let model = opened(
    "\"features\":[\{boxed(1, "0,0,0", "10,20,30", 0)}],\"materials\":{\"Body1\":\"steel\"}",
  )
  let m = @inspect.masses(model)
  // 47.1 g; m/12 (b² + c²) and so on.
  json_inspect(told(m), content={
    "volume": 6000,
    "mass": 47.1,
    "centre": [5, 10, 15],
    "inertia": [[5102.5, 0, 0], [0, 3925, 0], [0, 0, 1962.5]],
    "moments": [[1962.5, 3925, 5102.5]],
    "axes": [[0, 0, 1], [0, 1, 0], [-1, 0, 0]],
    "bodies": ["Body1 Steel 7.85"],
  })
}

///|
test "two boxes of two materials weigh about their common centre" {
  let model = opened(
    "\"features\":[\{boxed(1, "0,0,0", "10,10,10", 0)},\{boxed(2, "30,0,0", "10,10,10", 0)}],\"materials\":{\"Body1\":\"Aluminum\"}",
  )
  json_inspect(told(@inspect.masses(model)), content={
    "volume": 2000,
    "mass": 3.99,
    "centre": [14.699248, 5, 5],
    "inertia": [[66.5, 0, 0], [0, 852.139098, 0], [0, 0, 852.139098]],
    "moments": [[66.5, 852.139098, 852.139098]],
    "axes": [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
    "bodies": ["Body1 Aluminum 2.7", "Body2 Default 1.29"],
  })
  json_inspect(told(@inspect.masses(model, names=["Body2"])), content={
    "volume": 1000,
    "mass": 1.29,
    "centre": [35, 5, 5],
    "inertia": [[21.5, 0, 0], [0, 21.5, 0], [0, 0, 21.5]],
    "moments": [[21.5, 21.5, 21.5]],
    "axes": [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
    "bodies": ["Body2 Default 1.29"],
  })
}

///|
test "a component placed twice weighs twice, each place where it stands" {
  let model = opened(
    "\"features\":[\{boxed(1, "0,0,0", "10,20,30", 20)}]," +
    "\"components\":[{\"id\":20,\"name\":\"Part\",\"parent\":0,\"identification_color_index\":0}]," +
    "\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"Part:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],\"grounded\":false}," +
    "{\"id\":22,\"component\":20,\"parent\":0,\"name\":\"Part:2\",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[100,0,0,1]],\"grounded\":false}]," +
    "\"next_component_color_index\":1",
  )
  let m = @inspect.masses(model)
  json_inspect(told(m), content={
    "volume": 12000,
    "mass": 15.48,
    "centre": [47.5, 7.5, 15],
    "inertia": [[1580.25, 1644.75, 0], [1644.75, 29444.25, 0], [0, 0, 28702.5]],
    "moments": [[1483.5, 28702.5, 29541]],
    "axes": [[0.998274, -0.058722, 0], [0, 0, 1], [-0.058722, -0.998274, 0]],
    "bodies": ["Body1 Default 1.29", "Body1 (Part:2) Default 1.29"],
  })
  // The second place, measured on its own, says the same.
  let alone = @inspect.masses(model, names=[m.bodies[1].title]).bodies[0]
  assert_true((alone.centre.x - m.bodies[1].centre.x).abs() < 1.0e-9)
  guard (alone.inertia, m.bodies[1].inertia) is (Some(a), Some(b)) else {
    fail("no inertia")
  }
  for r in 0..<3 {
    for c in 0..<3 {
      assert_true((a[r][c] - b[r][c]).abs() < 1.0e-6)
    }
  }
}

///|
test "a copy is made of what it was copied from" {
  let copy = "{\"id\":2,\"name\":\"Move1\",\"type\":\"move\",\"bodies\":[\"Body1\"],\"translate\":[\"40\",\"0\",\"0\"],\"copy\":true,\"body_names\":[\"Body2\"]}"
  let again = "{\"id\":3,\"name\":\"Move2\",\"type\":\"move\",\"bodies\":[],\"body_features\":[2],\"translate\":[\"40\",\"0\",\"0\"],\"copy\":true,\"body_names\":[\"Body3\"]}"
  let of = (materials : String) => {
    let model = opened(
      "\"features\":[\{boxed(1, "0,0,0", "10,10,10", 0)},\{copy},\{again}],\{materials}",
    )
    let materials = @inspect.Materials::of(model)
    ["Body1", "Body2", "Body3"].map(name => materials.body(name).0)
  }
  json_inspect(
    [
      of("\"materials\":{\"Body1\":\"Brass\"}"),
      of("\"materials\":{\"Body1\":\"Brass\",\"Body2\":\"Default\"}"),
      of(
        "\"materials\":{\"Body1\":\"lead\"},\"user_materials\":[{\"name\":\"Lead\",\"density\":11.34}]",
      ),
      of(
        "\"materials\":{\"Body1\":\"lead\"},\"user_materials\":[{\"name\":\"Lead\",\"density\":-1}]",
      ),
    ],
    content=[
      ["Brass", "Brass", "Brass"],
      ["Brass", "Default", "Default"],
      ["Lead", "Lead", "Lead"],
      ["Default", "Default", "Default"],
    ],
  )
}

///|
test "what can't be weighed is said" {
  let of = (rest : String, names : Array[String]) => {
    try
      told(
        @inspect.masses(
          opened("\"features\":[\{boxed(1, "0,0,0", "10,10,10", 0)}]\{rest}"),
          names~,
        ),
      )
    catch {
      e => Json::string("\{e}")
    } noraise {
      told => told
    }
  }
  json_inspect(
    [of("", ["Body9"]), of(",\"massless_bodies\":[\"Body1\"]", [])],
    content=[
      "There is no body named \"Body9\".", "There is no body to weigh: \"Body1\": it is left out of the mass.",
    ],
  )
  let nothing = Ok(@inspect.masses(opened("\"features\":[]"))) catch {
    e => Err("\{e}")
  }
  assert_true(nothing is Err("There are no bodies."))
}

///|
/// A box of 10, 20 and 30 of triangles, all or without the first.
fn mesh_box(id : Int32, name : String, open~ : Bool = false) -> String {
  let first = if open { "" } else { "0,2,1," }
  "{\"id\":\{id},\"name\":\"M\{id}\",\"type\":\"mesh_import\",\"file\":\"a.stl\",\"meshes\":[{\"name\":\"\{name}\",\"positions\":[0,0,0,10,0,0,10,20,0,0,20,0,0,0,30,10,0,30,10,20,30,0,20,30],\"triangles\":[\{first}0,3,2,4,5,6,4,6,7,0,1,5,0,5,4,1,2,6,1,6,5,2,3,7,2,7,6,3,0,4,3,4,7]}]}"
}

///|
test "a mesh weighs what the solid of its shape does" {
  let turn = (id : Int32, body : String) => {
    "{\"id\":\{id},\"name\":\"T\{id}\",\"type\":\"move\",\"bodies\":[\"\{body}\"],\"translate\":[\"3\",\"-40\",\"5\"],\"rotate_axis\":[1,2,3],\"angle\":\"40 deg\",\"param_names\":[]}"
  }
  let m = opened(
    "\"features\":[" +
    [
      mesh_box(1, "mesh"),
      mesh_box(2, "solid"),
      "{\"id\":3,\"name\":\"C\",\"type\":\"mesh_convert\",\"body\":\"solid\",\"tolerance\":\"0.01 mm\"}",
      turn(4, "mesh"),
      turn(5, "solid"),
      mesh_box(6, "open", open=true),
    ].join(",") +
    "]",
  )
  let found = @inspect.masses(m)
  guard! found.bodies is [a, b]
  guard! (a.inertia, b.inertia) is (Some(s), Some(t))
  let near = (x : Double, y : Double) => (x - y).abs() < 1.0e-8 * (1 + x.abs())
  assert_true(near(a.volume, 6000) && near(b.volume, 6000))
  assert_true(near(a.area, 2200) && near(b.area, 2200))
  assert_true((a.centre - b.centre).len() < 1.0e-9)
  for r in 0..<3 {
    for c in 0..<3 {
      assert_true(near(s[r][c], t[r][c]))
    }
  }
  debug_inspect(
    found.skipped,
    content=(
      #|[("open", "it encloses no volume")]
    ),
  )
}

///|
test "what needs a solid says so of a mesh" {
  let m = opened("\"features\":[" + mesh_box(1, "mesh") + "]")
  let out = []
  for t in @inspect.thicknesses(m).0 {
    out.push("\{t.title}: \{t.why.unwrap_or("")}")
  }
  try @inspect.machinability(m, bodies=["mesh"]) catch {
    @inspect.Refused(why) => out.push(why)
  } noraise {
    _ => out.push("checked")
  }
  for u in @inspect.interference(m).unchecked {
    out.push("\{u.a}: \{u.why}")
  }
  for u in @inspect.holes_of(m).unchecked {
    out.push("\{u.0}: \{u.1}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|mesh: it is a mesh: use Convert Mesh to make it a solid first
      #|mesh is a mesh: use Convert Mesh to make it a solid first.
      #|mesh: it is a mesh: use Convert Mesh to make it a solid first
      #|mesh: it is a mesh: use Convert Mesh to make it a solid first
    ),
  )
}
