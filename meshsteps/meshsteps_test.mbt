// Section stacks and the commands on mesh bodies. Ported from
// `crates/engine/src/cmd/mesh_tests.rs`, and the mount from
// `crates/engine/src/cmd/sketch_project_tests.rs`. What the app says and makes for the same
// designs was compared with it.

///|
/// Triangles by their corners.
struct Shape {
  points : Array[Double]
  triangles : Array[Int32]
}

///|
fn boxed(a : Array[Double], b : Array[Double]) -> Shape {
  let points = []
  for z in [a[2], b[2]] {
    for p in [(a[0], a[1]), (b[0], a[1]), (b[0], b[1]), (a[0], b[1])] {
      points.append([p.0, p.1, z])
    }
  }
  {
    points,
    triangles: [
      0, 2, 1, 0, 3, 2, 4, 5, 6, 4, 6, 7, 0, 1, 5, 0, 5, 4, 1, 2, 6, 1, 6, 5, 2,
      3, 7, 2, 7, 6, 3, 0, 4, 3, 4, 7,
    ],
  }
}

///|
fn both(a : Shape, b : Shape) -> Shape {
  let n = a.points.length() / 3
  {
    points: [..a.points, ..b.points],
    triangles: [..a.triangles, ..b.triangles.map(t => t + n)],
  }
}

///|
/// A round prism about the Z axis through `at`.
fn round(at : (Double, Double), r : Double, h : Double, n : Int32) -> Shape {
  let points = []
  for z in [0.0, h] {
    for k in 0..<n {
      let a = k.to_double() * 6.283185307179586 / n.to_double()
      points.append([at.0 + r * @det.cos(a), at.1 + r * @det.sin(a), z])
    }
  }
  points.append([at.0, at.1, 0, at.0, at.1, h])
  let triangles = []
  for k in 0..<n {
    let j = (k + 1) % n
    triangles.append([
      k,
      j,
      n + j,
      k,
      n + j,
      n + k,
      2 * n,
      j,
      k,
      2 * n + 1,
      n + k,
      n + j,
    ])
  }
  { points, triangles, }
}

///|
/// A design with `shape` as its one mesh body.
fn mesh_design(shape : Shape, units~ : String = "mm") -> @build.Model raise {
  let numbers = (a : Array[Double]) => a.map(x => Json::number(x))
  let design : Json = {
    "format": "solidcraft/99",
    "name": "t",
    "units": Json::string(units),
    "next_id": 2,
    "params": [],
    "features": [
      {
        "id": 1,
        "name": "Mesh1",
        "type": "mesh_import",
        "file": "shapes.stl",
        "meshes": [
          {
            "name": "Mesh",
            "positions": Json::array(numbers(shape.points)),
            "triangles": Json::array(
              numbers(shape.triangles.map(t => t.to_double())),
            ),
          },
        ],
      },
    ],
  }
  @build.Model::of(@design.Design::open(@utf8.encode(design.stringify())))
}

///|
fn box_mesh() -> @build.Model raise {
  mesh_design(boxed([0, 0, 0], [10, 20, 30]))
}

///|
let top : @components.Active = { component: 0, path: [], }

///|
fn origin(name : String) -> Json {
  { "type": "origin", "name": Json::string(name) }
}

///|
/// The heights of the sketches' planes along `axis`, what is drawn on each, and the areas of
/// its regions.
fn drawn(
  m : @build.Model,
  ids : Array[UInt64],
  axis~ : Int32 = 2,
) -> Array[String] raise {
  ids.map(id => {
    guard! m.features().iter().find_first(f => f.id == id)
      is Some({ outcome: Sketch(plane~, ..), .. })
    guard! m.design.sketches.search_by(s => s.id == id) is Some(index)
    let sketch = m.design.sketch(index).sketch
    let at = [plane.origin.x, plane.origin.y, plane.origin.z][axis]
    let mut kinds = ""
    for c in sketch.curves {
      kinds = kinds +
        (match c.kind {
          Line(..) => "l"
          Arc(..) => "a"
          Circle(r~, ..) => "c\{near(r)}"
          _ => "?"
        })
    }
    let areas = @regions.find_profiles(sketch).map(p => near(p.area))
    "\{near(at)}: \{kinds} \{areas.map(a => a.to_string()).join(" ")}"
  })
}

///|
fn near(x : Double) -> Double {
  (x * 1000).round() / 1000
}

///|
fn volumes(m : @build.Model, names : Array[String]) -> Array[Double] raise {
  names.map(name => {
    guard! m.bodies().iter().find_first(b => b.name == name)
      is Some({ brep: Some(brep), .. })
    @tess.measure(brep).volume
  })
}

///|
fn refusal(call : () -> Unit raise) -> String {
  try call() catch {
    @timeline.Refused(why) => why
    e => "?? \{e}"
  } noraise {
    _ => "made"
  }
}

///|
test "a box mesh gets one rectangle on each plane, in one folder" {
  let m = box_mesh()
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "5",
    from="5",
    to="25",
  )
  assert_eq(drawn(m, r.sketches), [
    "5: llll 200", "10: llll 200", "15: llll 200", "20: llll 200", "25: llll 200",
  ])
  assert_true(r.planes == 5 && r.empty == 0 && r.slabs.is_empty())
  let folders = m.design.history().folders
  assert_eq(folders.map(f => f.name), ["Section stack (Mesh)"])
  assert_eq(folders[0].id, r.folder)
  assert_eq(folders[0].features, r.sketches)
  assert_eq(m.features()[1].name, "Section 1 of 5 (5 mm)")
  assert_true(m.features().iter().all(f => !(f.outcome is Failed(_))))
  // Without ends it stays just inside the body.
  let r = @meshsteps.section_stack(m, top, "Mesh", origin("XY"), "0.5 in")
  assert_eq(drawn(m, r.sketches), [
    "0.001: llll 200", "12.701: llll 200", "25.401: llll 200", "29.999: llll 200",
  ])
}

///|
test "a stack runs along the normal of its plane" {
  let m = box_mesh()
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XZ"),
    "5",
    from="5",
    to="15",
  )
  assert_eq(drawn(m, r.sketches, axis=1), [
    "5: llll 300", "10: llll 300", "15: llll 300",
  ])
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("YZ"),
    "3",
    from="8",
    to="2",
    name=" Side ",
  )
  assert_eq(drawn(m, r.sketches, axis=0), [
    "2: llll 600", "5: llll 600", "8: llll 600",
  ])
  assert_true(m.features().iter().any(f => f.name == "Side 1 of 3 (2 mm)"))
}

///|
test "a stack follows the parameters its lengths name when it is made" {
  let m = box_mesh()
  m.design.set_parameter("pitch", "6", unit="mm") |> ignore
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "pitch / 2",
    from="pitch",
    to="pitch * 3",
  )
  assert_eq(drawn(m, r.sketches), [
    "6: llll 200", "9: llll 200", "12: llll 200", "15: llll 200", "18: llll 200",
  ])
}

///|
test "slabs of a box are bodies of their own" {
  let m = box_mesh()
  let stack = () => {
    @meshsteps.section_stack(
      m,
      top,
      "Mesh",
      origin("XY"),
      "2",
      from="5",
      to="11",
      extrude=true,
    )
  }
  let r = stack()
  assert_eq(r.bodies, [
    "Mesh slab 1", "Mesh slab 2", "Mesh slab 3", "Mesh slab 4",
  ])
  assert_true(volumes(m, r.bodies).all(v => (v - 400).abs() < 1.0e-6))
  guard! m.bodies().iter().find_first(b => b.name == "Mesh slab 2")
    is Some(second) &&
    second.bounds() is Some((low, high))
  assert_eq([low.z, high.z].map(near), [7, 9])
  assert_true(m.bodies().iter().any(b => b.name == "Mesh" && b.mesh is Some(_)))
  // Another one takes the next free names.
  let r = stack()
  assert_eq(r.bodies, [
    "Mesh slab 5", "Mesh slab 6", "Mesh slab 7", "Mesh slab 8",
  ])
  assert_true(m.features().iter().any(f => f.name == "Section 2 1 of 4 (5 mm)"))
  // The same after saving.
  let again = @build.Model::open(m.save())
  assert_true(volumes(again, r.bodies).all(v => (v - 400).abs() < 1.0e-6))
}

///|
test "the last slab ends just inside the body" {
  let m = box_mesh()
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "2",
    from="24",
    to="29.5",
    extrude=true,
  )
  assert_eq(volumes(m, r.bodies).map(near), [400, 400, 300, 99.8])
}

///|
test "each outline of a section is a slab body" {
  let m = mesh_design(
    both(boxed([0, 0, 0], [10, 10, 10]), boxed([20, 0, 0], [30, 10, 10])),
  )
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "3",
    from="2",
    to="8",
    extrude=true,
  )
  assert_eq(drawn(m, r.sketches)[0], "2: llllllll 100 100")
  assert_eq(r.bodies[:3].to_owned(), [
    "Mesh slab 1", "Mesh slab 1 (2)", "Mesh slab 2",
  ])
  assert_eq(volumes(m, r.bodies).map(near), [300, 300, 300, 300, 199.9, 199.9])
}

///|
test "slabs stop where the next plane misses the mesh" {
  let m = mesh_design(
    both(boxed([0, 0, 0], [10, 20, 10]), boxed([0, 0, 30], [10, 20, 40])),
  )
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "5",
    extrude=true,
  )
  assert_true(r.planes == 9 && r.empty == 4)
  assert_eq(volumes(m, r.bodies).map(near), [1000, 1000, 1000, 999.6])
  assert_eq(r.skipped.map(s => s.1), ["the stack's end: drawn, not extruded"])
  // A thin last slab doesn't run on into the gap either.
  let m = mesh_design(
    both(boxed([0, 0, 0], [10, 20, 6.5]), boxed([0, 0, 15], [10, 20, 20])),
  )
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "3",
    from="0.001",
    to="7",
    extrude=true,
  )
  assert_true(r.planes == 4 && r.empty == 1)
  assert_eq(volumes(m, r.bodies).map(near), [600, 600, 199.8])
}

///|
test "a plane on a shoulder inside the mesh is cut" {
  let m = mesh_design(
    both(boxed([0, 0, 0], [20, 20, 5]), boxed([0, 0, 5], [10, 20, 10])),
  )
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "2.5",
    from="2.5",
    to="7.5",
  )
  assert_eq(r.sketches.length(), 3)
  let areas = drawn(m, r.sketches)
  assert_eq(areas[0], "2.5: llll 400")
  assert_eq(areas[2], "7.5: llll 200")
}

///|
test "planes that miss the mesh make no sketch" {
  let m = mesh_design(round((7, 7), 7, 10, 64))
  let slanted : Json = {
    "type": "custom",
    "plane": { "origin": [0, 0, 0], "x_dir": [0, 0, 1], "y_dir": [1, -1, 0] },
  }
  let r = @meshsteps.section_stack(m, top, "Mesh", slanted, "1")
  assert_eq((r.planes, r.empty, r.sketches.length()), (21, 7, 14))
  let before = m.design.json_text()
  let why = refusal(() => {
    @meshsteps.section_stack(m, top, "Mesh", slanted, "1", from="0", to="1")
    |> ignore
  })
  assert_true(why.contains("none of the 2 planes"))
  assert_eq(m.design.json_text(), before)
}

///|
test "a cylinder and a sphere have circles" {
  let m = mesh_design(round((0, 0), 7, 30, 64))
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "8",
    from="3",
    to="27",
    extrude=true,
  )
  assert_true(drawn(m, r.sketches).all(d => d.contains(": c7 ")))
  // A sphere of radius 10 from rings of its points.
  let n = 72
  let points = [0.0, 0, -10, 0, 0, 10]
  let triangles = []
  for i in 1..<36 {
    let a = (-90 + 5 * i).to_double() * 3.141592653589793 / 180
    for k in 0..<n {
      let b = k.to_double() * 6.283185307179586 / n.to_double()
      points.append([
        10 * @det.cos(a) * @det.cos(b),
        10 * @det.cos(a) * @det.sin(b),
        10 * @det.sin(a),
      ])
    }
  }
  let at = (i : Int32, k : Int32) => {
    if i == 0 {
      0
    } else if i == 36 {
      1
    } else {
      2 + (i - 1) * n + k % n
    }
  }
  for i in 0..<36 {
    for k in 0..<n {
      if i > 0 {
        triangles.append([at(i, k), at(i, k + 1), at(i + 1, k + 1)])
      }
      if i < 35 {
        triangles.append([at(i, k), at(i + 1, k + 1), at(i + 1, k)])
      }
    }
  }
  let m = mesh_design({ points, triangles, })
  let r = @meshsteps.section_stack(
    m,
    top,
    "Mesh",
    origin("XY"),
    "4",
    from="-8",
    to="8",
    extrude=true,
  )
  assert_eq(r.slabs.length(), 5)
  let heights : Array[Double] = [4, 4, 4, 4, 1.999]
  let tolerance = 1200.0.sqrt() * 2.0e-3
  for i, v in volumes(m, r.bodies) {
    let z = -8.0 + 4.0 * i.to_double()
    let r = (100.0 - z * z).sqrt()
    let pi = 3.141592653589793
    assert_true(
      (v - pi * r * r * heights[i]).abs() <=
      (2.0 * pi * r * tolerance + pi * tolerance * tolerance) * heights[i],
    )
  }
}

///|
/// The STL file of a mount: a plate of 60 x 40 x 12 with corners of radius 10, a boss of radius
/// 12 up to 30, a bore of radius 7 and two holes of radius 3.
fn mount() -> Bytes raise {
  let m = @build.Model::of(
    @design.Design::open(
      b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[{\"id\":1,\"name\":\"B\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"60\",\"width\":\"40\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Mount\"]},{\"id\":2,\"name\":\"F\",\"type\":\"fillet\",\"edges\":[[0,0,6],[60,0,6],[0,40,6],[60,40,6]],\"radius\":\"10\"},{\"id\":3,\"name\":\"C1\",\"type\":\"cylinder\",\"base\":[30,20,12],\"axis\":[0,0,1],\"radius\":\"12\",\"height\":\"18\",\"operation\":\"join\"},{\"id\":4,\"name\":\"C2\",\"type\":\"cylinder\",\"base\":[30,20,-1],\"axis\":[0,0,1],\"radius\":\"7\",\"height\":\"40\",\"operation\":\"cut\"},{\"id\":5,\"name\":\"C3\",\"type\":\"cylinder\",\"base\":[10,20,-1],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"20\",\"operation\":\"cut\"},{\"id\":6,\"name\":\"C4\",\"type\":\"cylinder\",\"base\":[50,20,-1],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"20\",\"operation\":\"cut\"}]}",
    ),
  )
  guard! m.bodies() is [{ brep: Some(brep), .. }]
  let mesh = @tess.tessellate(brep, Export(Standard))
  let out = StringBuilder()
  out.write_string("solid mount\n")
  for t in mesh.triangles {
    out.write_string("facet normal 0 0 0\nouter loop\n")
    for i in [t.0, t.1, t.2] {
      let p = mesh.positions[i]
      out.write_string("vertex \{p.x} \{p.y} \{p.z}\n")
    }
    out.write_string("endloop\nendfacet\n")
  }
  out.write_string("endsolid mount\n")
  @utf8.encode(out.to_string())
}

///|
test "sections of an STL file are the part's own lines, arcs and circles" {
  let m = @build.Model::of(
    @design.Design::open(
      b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
    ),
  )
  let put = @components.insert_mesh(m, top, @trimesh.read(mount(), "mount.stl"))
  let r = @meshsteps.section_stack(
    m,
    top,
    put.bodies[0],
    origin("XY"),
    "3",
    extrude=true,
  )
  assert_eq((r.sketches.length(), r.slabs.length()), (11, 10))
  let chord = 2.0e-4 * (3600.0 + 1600.0 + 900.0).sqrt()
  let pi = 3.141592653589793
  let plate = 2000.0 + 33.0 * pi
  let boss = 95.0 * pi
  for i, v in volumes(m, r.bodies) {
    guard! m.design.sketches.search_by(s => s.id == r.sketches[i])
      is Some(index)
    let sketch = m.design.sketch(index).sketch
    let count = (is_it : (@sketch.CurveKind) -> Bool) => {
      sketch.curves.filter(c => is_it(c.kind)).length()
    }
    let circles = count(k => k is Circle(..))
    if i < 4 {
      assert_eq(
        (count(k => k is Line(..)), count(k => k is Arc(..)), circles),
        (4, 4, 3),
      )
    } else {
      assert_eq((circles, sketch.curves.length()), (2, 2))
    }
    let height = if i == 9 { 2.998 } else { 3.0 }
    let (area, length) = if i < 4 {
      (plate, 120.0 + 46.0 * pi)
    } else {
      (boss, 38.0 * pi)
    }
    assert_true((v / height - area).abs() <= length * chord)
  }
}

///|
/// A box of 10 x 20 x 30 as the text of an STL file.
fn stl_box() -> Bytes {
  let shape = boxed([0, 0, 0], [10, 20, 30])
  let out = StringBuilder()
  out.write_string("solid box\n")
  for k, i in shape.triangles {
    if k % 3 == 0 {
      out.write_string("facet normal 0 0 0\nouter loop\n")
    }
    let p = shape.points[3 * i:3 * i + 3]
    out.write_string("vertex \{p[0]} \{p[1]} \{p[2]}\n")
    if k % 3 == 2 {
      out.write_string("endloop\nendfacet\n")
    }
  }
  out.write_string("endsolid box\n")
  @utf8.encode(out.to_string())
}

///|
test "a mesh is cut where it is placed, or in its own component" {
  let m = @build.Model::of(
    @design.Design::open(
      b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
    ),
  )
  let put = @components.insert_mesh(m, top, @trimesh.read(stl_box(), "box.stl"))
  let body = put.bodies[0]
  @components.ground(m, put.occurrence, false)
  @components.move_occurrence(m, put.occurrence, {
    by: (100, 0, 50),
    origin: (0, 0, 0),
    axis: (0, 0, 1),
    angle: 0,
  })
  let r = @meshsteps.section_stack(m, top, body, origin("XY"), "10")
  assert_eq(drawn(m, r.sketches), [
    "50.001: llll 200", "60.001: llll 200", "70.001: llll 200", "79.999: llll 200",
  ])
  let own = @components.activate(m, put.component)
  let r = @meshsteps.section_stack(m, own, body, origin("XY"), "10")
  assert_eq(drawn(m, r.sketches), [
    "0.001: llll 200", "10.001: llll 200", "20.001: llll 200", "29.999: llll 200",
  ])
  assert_true(
    r.sketches.all(id => {
      m.features().iter().any(f => f.id == id && f.component == put.component)
    }),
  )
  // Twice in the design there is no one place to cut it.
  @components.copy_occurrence(m, top, put.occurrence, by=(0, 0, 90)) |> ignore
  assert_eq(
    refusal(() => {
      @meshsteps.section_stack(m, top, body, origin("XY"), "10") |> ignore
    }),
    "the mesh body is placed 2 times: activate component 'box' to cut it there",
  )
}

///|
test "bad calls are refused and change nothing" {
  let m = box_mesh()
  m.design.add_feature({
    kind: "box",
    title: "Box",
    fields: {
      "corner": [50, 0, 0],
      "length": "5",
      "width": "5",
      "height": "5",
      "operation": "new_body",
      "body_names": ["Solid"],
    },
    inputs: 3,
    bodies: 0,
  })
  |> ignore
  m.update()
  m.set_marker(2)
  let before = m.design.json_text()
  let xy = origin("XY")
  let said = [
    refusal(() => @meshsteps.section_stack(m, top, "Solid", xy, "5") |> ignore),
    refusal(() => @meshsteps.section_stack(m, top, "Nope", xy, "5") |> ignore),
    refusal(() => {
      @meshsteps.section_stack(m, top, "Mesh", origin("Nowhere"), "5") |> ignore
    }),
    refusal(() => @meshsteps.section_stack(m, top, "Mesh", {}, "5") |> ignore),
    ..["0", "-2", "30 deg", "nonsense", "0.01", "1e-300"].map(spacing => {
      refusal(() => {
        @meshsteps.section_stack(m, top, "Mesh", xy, spacing) |> ignore
      })
    }),
    ..[0, 1001].map(most => {
      refusal(() => {
        @meshsteps.section_stack(m, top, "Mesh", xy, "5", most~) |> ignore
      })
    }),
    ..["", "x".repeat(101)].map(name => {
      refusal(() => {
        @meshsteps.section_stack(m, top, "Mesh", xy, "5", name~) |> ignore
      })
    }),
    refusal(() => {
      @meshsteps.section_stack(m, top, "Mesh", xy, "5", from="nonsense")
      |> ignore
    }),
    refusal(() => {
      @meshsteps.section_stack(m, top, "Mesh", xy, "5", from="-100", to="-50")
      |> ignore
    }),
  ]
  inspect(
    said.join("\n"),
    content=(
      #|`Solid` is a solid body, not a mesh body
      #|no body `Nope`
      #|`plane`: unknown plane `Nowhere`
      #|`plane`: damaged design: a plane is not whole
      #|`spacing` must be more than 0
      #|`spacing` must be more than 0
      #|spacing: expected a length, got an angle
      #|spacing: unknown parameter `nonsense`
      #|3000 sections from 0.001 mm to 29.999 mm every 0.01 mm are more than `max_sections` (100): a spacing of at least 0.304 mm fits
      #|too many sections from 0.001 mm to 29.999 mm every 0 mm are more than `max_sections` (100): a spacing of at least 0.304 mm fits
      #|`max_sections` must be a whole number from 1 to 1000
      #|`max_sections` must be a whole number from 1 to 1000
      #|`name` must be 1…100 characters
      #|`name` must be 1…100 characters
      #|from: unknown parameter `nonsense`
      #|`from` and `to` (-100 mm to -50 mm) lie outside the mesh body, which reaches from 0 mm to 30 mm along the plane's normal
    ),
  )
  assert_eq(m.design.json_text(), before)
}

///|
test "a mesh body becomes a solid and gives reduced copies" {
  let m = mesh_design(round((0, 0), 7, 30, 48))
  let low = @meshsteps.reduce_mesh(m, top, "Mesh", Percent(50))
  assert_eq(
    (low.step.body, low.original, low.target),
    ("Mesh Reduced", 192, 96),
  )
  assert_true(low.achieved < low.original)
  let again = @meshsteps.reduce_mesh(m, top, "Mesh", Triangles(150))
  assert_eq(again.step.body, "Mesh Reduced (2)")
  let named = @meshsteps.reduce_mesh(m, top, "Mesh", Percent(80), name=" Low ")
  assert_eq(named.step.body, "Low")
  let made = @meshsteps.convert_mesh(
    m,
    top,
    "Mesh",
    tolerance="0.1",
    how=Reconstruct,
  )
  assert_eq(made.body, "Mesh")
  assert_true(
    (volumes(m, ["Mesh"])[0] - 49.0 * 3.141592653589793 * 30).abs() < 1.0e-3,
  )
  let before = m.design.json_text()
  inspect(
    [
      refusal(() => @meshsteps.convert_mesh(m, top, "Mesh") |> ignore),
      refusal(() => @meshsteps.convert_mesh(m, top, "Nope") |> ignore),
      refusal(() => {
        @meshsteps.convert_mesh(m, top, "Low", tolerance="3 deg") |> ignore
      }),
      refusal(() => {
        @meshsteps.convert_mesh(m, top, "Low", tolerance="5") |> ignore
      }),
      refusal(() => @meshsteps.reduce_mesh(m, top, "Mesh", Percent(5)) |> ignore),
      refusal(() => {
        @meshsteps.reduce_mesh(m, top, "Low", Percent(100)) |> ignore
      }),
      refusal(() => {
        @meshsteps.reduce_mesh(m, top, "Low", Triangles(0)) |> ignore
      }),
      refusal(() => {
        @meshsteps.reduce_mesh(m, top, "Low", Triangles(100000)) |> ignore
      }),
    ].join("\n"),
    content=(
      #|`Mesh` is already a solid body: there is nothing to convert
      #|no body `Nope`
      #|tolerance: expected a length, got an angle
      #|the tolerance must be from 0.000001 to 1 mm
      #|`Mesh` is a solid body, not a mesh body
      #|percentage must be finite and strictly between 0 and 100
      #|triangle_count must be a positive integer
      #|target 100000 must be less than the original 152 triangles
    ),
  )
  assert_eq(m.design.json_text(), before)
}
