// Meshes as bodies: brought in, moved, made solid and reduced. The digits that name faces are those
// of `reconstructed_mesh_roles_keep_the_versioned_binary_identity` of `crates/doc/src/tests.rs`.

///|
/// A box of 10, 20 and 30 from the origin, in triangles.
const BOX = "\"positions\":[0,0,0,10,0,0,10,20,0,0,20,0,0,0,30,10,0,30,10,20,30,0,20,30],\"triangles\":[0,2,1,0,3,2,4,5,6,4,6,7,0,1,5,0,5,4,1,2,6,1,6,5,2,3,7,2,7,6,3,0,4,3,4,7]"

///|
fn mesh_step(id : Int32, rest : String, component~ : Int32 = 0) -> String {
  "{\"id\":\{id},\"name\":\"Mesh\{id}\",\"type\":\"mesh_import\",\"file\":\"box.stl\",\"meshes\":[{\"name\":\"box\",\{BOX}\{rest}}],\"component\":\{component}}"
}

///|
fn with_steps(steps : Array[String], rest~ : String = "") -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[],\"features\":[\{steps.join(",")}]\{rest}}",
      ),
    ),
  )
}

///|
/// Each step's outcome with its notes, then the bodies: what they are, how big, and their colour.
fn told(m : @build.Model) -> String raise {
  let out = []
  for f in m.features() {
    let how = match f.outcome {
      Failed(why) => why
      NotCovered(why) => "NOT COVERED \{why}"
      Suppressed => "suppressed"
      _ => "ok"
    }
    out.push([how, ..f.notes].join(" / "))
  }
  for b in m.bodies() {
    let near = (x : Double) => (x * 1000).round() / 1000
    match (b.brep, b.mesh) {
      (Some(brep), None) => {
        guard! m.own_bodies().iter().find_first(o => o.name == b.name)
          is Some(own)
        out.push(
          "\{b.name}: solid, \{brep.faces.length()} faces, \{near(volume(own))}",
        )
      }
      (None, Some(mesh)) => {
        let body = mesh.body()
        let (lo, hi) = body.bounds()
        let size = match body.volume() {
          Some(v) => near(v).to_string()
          None => "open"
        }
        let look = match b.color {
          Some((r, g, b)) => ", colour \{r} \{g} \{b}"
          None => ""
        }
        out.push(
          "\{b.name}: mesh of \{mesh.count()}, \{size}, \{near(lo.x)},\{near(lo.y)},\{near(lo.z)} to \{near(hi.x)},\{near(hi.y)},\{near(hi.z)}\{look}",
        )
      }
      _ => out.push("\{b.name}: nothing")
    }
    if b.not_final is Some(why) {
      out.push("  " + why)
    }
  }
  out.join("\n")
}

///|
const SHIFT = "{\"id\":2,\"name\":\"Move\",\"type\":\"move\",\"bodies\":[\"box\"],\"translate\":[\"100 mm\",\"0\",\"0\"],\"rotate_axis\":[\"0\",\"0\",\"1\"],\"angle\":\"90 deg\",\"param_names\":[]}"

///|
fn convert(rest~ : String = "") -> String {
  "{\"id\":3,\"name\":\"Convert\",\"type\":\"mesh_convert\",\"body\":\"box\",\"tolerance\":\"0.01 mm\"\{rest}}"
}

///|
const CUT = "{\"id\":4,\"name\":\"Cut\",\"type\":\"box\",\"corner\":[\"0\",\"0\",\"0\"],\"length\":\"5\",\"width\":\"5\",\"height\":\"5\",\"operation\":\"cut\",\"participants\":[\"box\"],\"param_names\":[]}"

///|
test "a mesh is a body that is moved, copied and coloured" {
  let m = with_steps([mesh_step(1, ",\"color\":[1,0.5,0]"), SHIFT])
  inspect(
    told(m),
    content=(
      #|ok
      #|ok
      #|box: mesh of 12, 6000, 80,0,0 to 100,10,30, colour 255 128 0
    ),
  )
  let copied = with_steps([
    mesh_step(1, ""),
    SHIFT.replace(old="\"bodies\"", new="\"copy\":true,\"bodies\""),
  ])
  inspect(
    told(copied),
    content=(
      #|ok
      #|ok
      #|box: mesh of 12, 6000, 0,0,0 to 10,20,30
      #|box (2): mesh of 12, 6000, 80,0,0 to 100,10,30
    ),
  )
}

///|
test "a mesh mirrored and scaled goes on enclosing what it did" {
  let m = with_steps([
    mesh_step(1, ""),
    "{\"id\":2,\"name\":\"Mirror\",\"type\":\"mirror\",\"bodies\":[\"box\"],\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"},\"operation\":\"new_body\"}",
    "{\"id\":3,\"name\":\"Scale\",\"type\":\"scale\",\"bodies\":[\"box\"],\"factor\":\"2\"}",
  ])
  inspect(
    told(m),
    content=(
      #|ok
      #|ok
      #|ok
      #|box: mesh of 12, 48000, 0,0,0 to 20,40,60
      #|box (2): mesh of 12, 6000, -10,0,0 to 0,20,30
    ),
  )
}

///|
test "a converted mesh is found by its name, and the step can be left out" {
  let m = with_steps([mesh_step(1, ""), SHIFT, convert(), CUT])
  inspect(
    told(m),
    content=(
      #|ok
      #|ok
      #|ok
      #|ok / the cut removes no material; check that the box overlaps a body
      #|box: solid, 6 faces, 6000
    ),
  )
  let off = with_steps([
    mesh_step(1, ""),
    convert(rest=",\"suppressed\":true"),
    CUT,
  ])
  inspect(
    told(off),
    content=(
      #|ok
      #|suppressed
      #|box is a mesh body, and a cut needs a solid: use Convert Mesh to make it a solid first
      #|box: mesh of 12, 6000, 0,0,0 to 10,20,30
    ),
  )
  let on = with_steps([mesh_step(1, ""), convert(), CUT])
  inspect(
    told(on),
    content=(
      #|ok
      #|ok
      #|ok
      #|box: solid, 9 faces, 5875
    ),
  )
  let named = with_steps([
    mesh_step(1, ""),
    convert(rest=",\"body_names\":[\"Solid\"],\"method\":\"reconstruct\""),
  ])
  inspect(
    told(named),
    content=(
      #|ok
      #|ok
      #|Solid: solid, 6 faces, 6000
    ),
  )
}

///|
test "steps that need a solid say so of a mesh" {
  let why = (step : String) => {
    let m = with_steps([mesh_step(1, ""), step])
    guard! m.features()[1].outcome is Failed(why)
    why
  }
  inspect(
    [
      why(CUT),
      why(CUT.replace(old="\"cut\"", new="\"intersect\"")),
      why(CUT.replace(old="\"cut\"", new="\"join\"")),
      why(
        "{\"id\":2,\"name\":\"F\",\"type\":\"fillet\",\"body\":\"box\",\"edges\":[[0,0,10]],\"radius\":\"2\"}",
      ),
      why(
        "{\"id\":2,\"name\":\"S\",\"type\":\"shell\",\"body\":\"box\",\"faces\":[[5,5,30]],\"thickness\":\"1\"}",
      ),
    ].join("\n"),
    content=(
      #|box is a mesh body, and a cut needs a solid: use Convert Mesh to make it a solid first
      #|box is a mesh body, and an intersect needs a solid: use Convert Mesh to make it a solid first
      #|invalid input: a boolean needs a solid body; mesh bodies can only be moved, measured and exported
      #|none of the selected edges exist any more
      #|invalid input: shell needs a solid body; mesh bodies can only be moved, measured and exported
    ),
  )
}

///|
test "open and damaged meshes are refused in words" {
  let one = (mesh : String) => {
    told(
      with_steps([
        "{\"id\":1,\"name\":\"M\",\"type\":\"mesh_import\",\"file\":\"a.stl\",\"meshes\":[\{mesh}]}",
        "{\"id\":3,\"name\":\"C\",\"type\":\"mesh_convert\",\"body\":\"a\",\"tolerance\":\"0.01 mm\"}",
      ]),
    )
  }
  let few = (triangles : String, rest : String) => {
    one(
      "{\"name\":\"a\",\"positions\":[0,0,0,1,0,0,0,1,0,0,0,1],\"triangles\":[\{triangles}]\{rest}}",
    )
  }
  inspect(
    [
      few("0,2,1,0,1,3,0,3,2", ""),
      few("0,2,1,0,1,3,0,3,2,1,2,9", ""),
      few("0,2,1,0,1", ""),
      few("0,0,1", ""),
      few("", ""),
      few("0,2,1", ",\"fan_diagonals\":[0,7]"),
      few("0,2,1", ",\"corner_normals\":[0,0,0,0,0,1,0,0,1]"),
      one(
        "{\"name\":\"a\",\"positions\":[0,0,0,1e300,0,0,0,1,0],\"triangles\":[0,1,2]}",
      ),
      one(
        "{\"name\":\"a\",\"positions\":[],\"triangles\":[],\"mesh_blob\":\"blobs/x.mesh\"}",
      ),
      one("{\"positions\":[],\"triangles\":[]}"),
      one("7"),
    ].join("\n--\n"),
    content=(
      #|ok
      #|the mesh isn't closed: 3 edges have a triangle on one side only, one of them at (0, 1, 0); Repair mesh first (under Options) closes this mesh, filling its holes and dropping repeated facets: turn it on and convert again
      #|a: mesh of 3, open, 0,0,0 to 1,1,1
      #|--
      #|mesh `a`: invalid input: mesh triangle refers to a missing vertex
      #|unknown body `a`
      #|--
      #|damaged design: `triangles` of a mesh is no list of threes
      #|unknown body `a`
      #|--
      #|mesh `a`: invalid input: mesh has no triangles
      #|unknown body `a`
      #|--
      #|mesh `a`: invalid input: mesh has no triangles
      #|unknown body `a`
      #|--
      #|mesh `a`: invalid input: mesh fan diagonal refers to a missing vertex
      #|unknown body `a`
      #|--
      #|mesh `a`: invalid input: mesh shading normals must contain three finite nonzero vectors per triangle
      #|unknown body `a`
      #|--
      #|mesh `a`: invalid input: mesh with non-finite or huge coordinates
      #|unknown body `a`
      #|--
      #|mesh `a`: the design has lost its file `blobs/x.mesh`
      #|unknown body `a`
      #|--
      #|damaged design: mesh 1 has no name
      #|unknown body `a`
      #|--
      #|damaged design: mesh 1 is not whole
      #|unknown body `a`
    ),
  )
}

///|
test "a reduced mesh is one more body" {
  let m = with_steps([
    mesh_step(1, ""),
    "{\"id\":2,\"name\":\"R\",\"type\":\"mesh_reduce\",\"body\":\"box\",\"triangle_count\":4}",
    "{\"id\":3,\"name\":\"R\",\"type\":\"mesh_reduce\",\"body\":\"box\",\"percentage\":100}",
    "{\"id\":4,\"name\":\"R\",\"type\":\"mesh_reduce\",\"body\":\"box\",\"triangle_count\":12}",
    "{\"id\":5,\"name\":\"R\",\"type\":\"mesh_reduce\",\"body\":\"none\",\"triangle_count\":4}",
  ])
  inspect(
    told(m),
    content=(
      #|ok
      #|mesh reduction could not remove any triangles under its geometric and topology constraints
      #|specify exactly one positive triangle_count or percentage between 0 and 100
      #|target 12 must be less than the original 12 triangles
      #|unknown body `none`
      #|box: mesh of 12, 6000, 0,0,0 to 10,20,30
    ),
  )
}

///|
test "a mesh of another component isn't converted" {
  let m = with_steps(
    [mesh_step(1, "", component=20), convert()],
    rest=",\"components\":[{\"id\":20,\"name\":\"A\",\"parent\":0}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"A:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,5,1]],\"grounded\":true}]",
  )
  inspect(
    told(m),
    content=(
      #|ok
      #|activate the mesh body's component before converting it
      #|box: mesh of 12, 6000, 0,0,5 to 10,20,35
    ),
  )
}

///|
/// A plate 5 thick with this outline, in triangles, its caps given by their corners.
fn mesh_plate(
  outline : Array[(Double, Double)],
  caps : Array[(Int32, Int32, Int32)],
) -> String {
  let n = outline.length()
  let points = []
  for z in ["0", "5"] {
    for p in outline {
      points.push("\{p.0},\{p.1},\{z}")
    }
  }
  let triangles = []
  for t in caps {
    triangles.push("\{t.0},\{t.2},\{t.1}")
    triangles.push("\{t.0 + n},\{t.1 + n},\{t.2 + n}")
  }
  for i in 0..<n {
    let j = (i + 1) % n
    triangles.push("\{i},\{j},\{j + n}")
    triangles.push("\{i},\{j + n},\{i + n}")
  }
  "{\"id\":1,\"name\":\"M\",\"type\":\"mesh_import\",\"file\":\"a.stl\",\"meshes\":[{\"name\":\"box\",\"positions\":[\{points.join(",")}],\"triangles\":[\{triangles.join(",")}]}]}"
}

///|
/// From `saved_partial_arc_conversion_rebuilds_and_reports_obsolete_wall_references`.
test "half a hole in the edge of a plate becomes one cylinder" {
  let root3 = 3.0.sqrt()
  let outline = [
    (-4.0, -3.0),
    (4.0, -3.0),
    (4.0, 3.0),
    (2.0, 3.0),
    (root3, 2.0),
    (1.0, 3.0 - root3),
    (0.0, 1.0),
    (-1.0, 3.0 - root3),
    (-root3, 2.0),
    (-2.0, 3.0),
    (-4.0, 3.0),
  ]
  let caps = [
    (0, 1, 6),
    (1, 5, 6),
    (1, 4, 5),
    (1, 2, 4),
    (2, 3, 4),
    (0, 6, 7),
    (0, 7, 8),
    (0, 8, 10),
    (8, 9, 10),
  ]
  let m = with_steps([
    mesh_plate(outline, caps),
    "{\"id\":3,\"name\":\"C\",\"type\":\"mesh_convert\",\"body\":\"box\",\"tolerance\":\"0.1 mm\"}",
  ])
  guard! m.own_bodies() is [own] && own.shape.brep is Some(brep)
  assert_eq(brep.faces.length(), 8)
  assert_eq(brep.faces.filter(f => f.surface is Cylinder(..)).length(), 1)
  assert_true((volume(own) - (240.0 - 10.0 * 3.141592653589793)).abs() < 1.0e-6)
}

///|
/// From `saved_mesh_conversion_modes_replay_the_current_converter`: words that older files have in
/// the step change nothing.
test "conversions of older files are made as now" {
  let of = (rest : String) => {
    let m = with_steps([mesh_step(1, ""), convert(rest~)])
    guard! m.bodies() is [body]
    (told(m), body.faces)
  }
  let want = of("")
  for
    rest in [
      ",\"reconstruction\":\"legacy_prism\"", ",\"reconstruction\":\"analytic_v1\"",
      ",\"source_bound_names\":false", ",\"source_bound_names\":true",
    ] {
    assert_eq(of(rest), want)
  }
}

///|
test "a reduced mesh is converted and cut, with steps switched off and on" {
  let steps = (reduce : Bool, change : Bool) => {
    with_steps([
      mesh_plate([(0, 0), (10, 0), (20, 0), (20, 20), (10, 20), (0, 20)], [
        (0, 1, 5),
        (1, 4, 5),
        (1, 2, 4),
        (2, 3, 4),
      ]),
      "{\"id\":2,\"name\":\"R\",\"type\":\"mesh_reduce\",\"body\":\"box\",\"triangle_count\":12,\"suppressed\":\{!reduce}}",
      "{\"id\":3,\"name\":\"C\",\"type\":\"mesh_convert\",\"body\":\"box Reduced\",\"tolerance\":\"0.01 mm\",\"suppressed\":\{!change}}",
      CUT.replace(old="[\"box\"]", new="[\"box Reduced\"]"),
    ])
  }
  let all = told(steps(true, true))
  inspect(
    all,
    content=(
      #|ok
      #|ok
      #|ok
      #|ok
      #|box: mesh of 20, 2000, 0,0,0 to 20,20,5
      #|box Reduced: solid, 8 faces, 1875
    ),
  )
  inspect(
    told(steps(true, false)),
    content=(
      #|ok
      #|ok
      #|suppressed
      #|box Reduced is a mesh body, and a cut needs a solid: use Convert Mesh to make it a solid first
      #|box: mesh of 20, 2000, 0,0,0 to 20,20,5
      #|box Reduced: mesh of 12, 2000, 0,0,0 to 20,20,5
    ),
  )
  inspect(
    told(steps(false, true)),
    content=(
      #|ok
      #|suppressed
      #|unknown body `box Reduced`
      #|unknown body `box Reduced`
      #|box: mesh of 20, 2000, 0,0,0 to 20,20,5
    ),
  )
  assert_eq(told(steps(true, true)), all)
}
