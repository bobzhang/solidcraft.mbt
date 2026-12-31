// The original's tests of its STEP writer, from solidcore/crates/solidcore-step/src/write.rs and
// write/{product,topology,writer_tests}.rs, on bodies made by this module's own builders.

///|
fn count(text : String, what : String) -> Int32 {
  text.split(what).count() - 1
}

///|
fn alone(b : @brep.Brep) -> String raise StepError {
  write([Part::new("B", b)])
}

///|
test "numbers and strings" {
  let number = (x : Double, s : String) => assert_eq(text_of_real(x), s)
  number(0.0, "0.0")
  number(-0.0, "-0.0")
  number(1.0, "1.0")
  number(0.1, "0.1")
  number(1.0e-5, "1.E-5")
  number(1.0e-6, "1.E-6")
  number(1.5e-7, "1.5E-7")
  number(0.0001, "0.0001")
  number(0.00002, "2.E-5")
  number(-0.0000123, "-1.23E-5")
  number(1.0e15, "1000000000000000.0")
  number(1.0e16, "1.E16")
  number(-2.5e20, "-2.5E20")
  number(3.0e100, "3.E100")
  number(1.7976931348623157e308, "1.7976931348623157E308")
  number(5.0e-324, "5.E-324")
  assert_eq(text_literal("it's"), "'it''s'")
  assert_eq(text_literal("a\\b"), "'a\\\\b'")
  assert_eq(text_literal("é"), "'\\X2\\00E9\\X0\\'")
  assert_eq(text_literal("😀"), "'\\X4\\0001F600\\X0\\'")
}

///|
test "bodies write as one part" {
  let text = write(
    [
      Part::new("Block", cube(v3(0.0, 0.0, 0.0), v3(10.0, 20.0, 5.0))),
      Part::new("Pin", rod(v3(30.0, 0.0, 0.0), @values.vec3_z, 2.0, 8.0)),
    ],
    header=Header::new(file_name="parts.step"),
  )
  assert_true(text.contains("AP242_MANAGED_MODEL_BASED_3D_ENGINEERING_MIM_LF"))
  assert_eq(count(text, "MANIFOLD_SOLID_BREP("), 2)
  assert_true(text.contains("MANIFOLD_SOLID_BREP('Block'"))
  assert_true(text.contains("MANIFOLD_SOLID_BREP('Pin'"))
  assert_true(text.contains("PRODUCT('','parts'"))
}

///|
test "a face's surface is written once" {
  let text = alone(cube(v3(0.0, 0.0, 0.0), v3(10.0, 20.0, 5.0)))
  assert_eq(count(text, "=PLANE("), 6)
  assert_eq(count(text, "=PCURVE("), 24)
  assert_eq(count(text, "=VERTEX_POINT("), 8)
  assert_eq(count(text, "=EDGE_CURVE("), 12)
  assert_eq(count(text, "=DIRECTION('',(0.0,0.0,1.0))"), 1)
}

///|
test "a brief file leaves out what a plane has anyway" {
  let parts = [
    Part::new("Block", cube(v3(0.0, 0.0, 0.0), v3(10.0, 20.0, 5.0))),
    Part::new("Pin", rod(v3(30.0, 0.0, 0.0), @values.vec3_z, 2.0, 8.0)),
  ]
  let (whole, brief) = (write(parts), write(parts, brief=true))
  // The block's 24; the pin's stay.
  assert_eq(count(whole, "=PCURVE(") - count(brief, "=PCURVE("), 24)
  assert_true(count(brief, "=PCURVE(") > 0)
  let a = read(@utf8.encode(whole)).parts
  let b = read(@utf8.encode(brief)).parts
  assert_eq(b.length(), 2)
  for i, p in a {
    let (p, q) = (p.body, b[i].body)
    assert_eq(q.edges, p.edges)
    assert_eq(q.vertices, p.vertices)
    assert_eq(q.faces.length(), p.faces.length())
    for j, f in p.faces {
      assert_eq(q.faces[j].surface, f.surface)
    }
  }
}

///|
/// How a whole file reads, but for its geometry: the original's own order and spelling.
test "the file's frame" {
  let text = write(
    [
      Part::new("B", cube(v3(0.0, 0.0, 0.0), v3(1.0, 2.0, 3.0)), color={
        rgb: (1.0, 0.5, 0.0),
        opacity: 0.75,
        name: "",
      }),
    ],
    header=Header::new(file_name="A.STEP", time="2026-01-02T03:04:05"),
  )
  let lines = text.split("\n").map(l => l.to_owned()).collect()
  let n = lines.length()
  assert_eq(
    lines[3],
    "FILE_NAME('A.STEP','2026-01-02T03:04:05',(''),(''),'SolidCraft','SolidCraft','');",
  )
  assert_eq(
    lines[7],
    "#1=APPLICATION_CONTEXT('managed model based 3d engineering');",
  )
  assert_eq(
    lines[11],
    "#5=(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.));",
  )
  assert_eq(
    lines[14],
    "#8=UNCERTAINTY_MEASURE_WITH_UNIT(LENGTH_MEASURE(2.E-5),#5,'distance_accuracy_value','confusion accuracy');",
  )
  assert_eq(lines[20], "#14=PRODUCT('','A','',(#3));")
  assert_true(text.contains("=SURFACE_STYLE_TRANSPARENT(0.25);"))
  assert_eq(lines[n - 3], "ENDSEC;")
  assert_eq(lines[n - 2], "END-ISO-10303-21;")
}

///|
test "faces with surfaces of their own" {
  let kinds = [
    "PLANE(", "CYLINDRICAL_SURFACE(", "CONICAL_SURFACE(", "SPHERICAL_SURFACE(", "TOROIDAL_SURFACE(",
    "B_SPLINE_SURFACE(", "B_SPLINE_SURFACE_WITH_KNOTS('", "VERTEX_LOOP(", "EDGE_CURVE(",
    "MANIFOLD_SOLID_BREP(", "BREP_WITH_VOIDS(",
  ]
  let want : Map[String, Array[Int32]] = {
    "box": [6, 0, 0, 0, 0, 0, 0, 0, 12, 1, 0],
    "cylinder": [2, 1, 0, 0, 0, 0, 0, 0, 3, 1, 0],
    "cone to a point": [1, 0, 1, 0, 0, 0, 0, 0, 2, 1, 0],
    // a whole ball: a point at its pole
    "ball": [0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 0],
    "ball drilled": [0, 1, 0, 1, 0, 0, 0, 0, 4, 1, 0],
    "torus": [0, 0, 0, 0, 1, 0, 0, 0, 2, 1, 0],
    "extrusion": [4, 1, 0, 0, 0, 0, 1, 0, 12, 1, 0],
    // voids
    "block with a ball in it": [6, 0, 0, 1, 0, 0, 0, 1, 12, 0, 1],
    "hollow block": [12, 0, 0, 0, 0, 0, 0, 0, 24, 0, 1],
    // rounds are cylinders, tori and, at the corners, nets of balls
    "one round": [6, 1, 0, 0, 0, 0, 0, 0, 15, 1, 0],
    "rounds with corners": [6, 8, 0, 0, 0, 4, 0, 0, 36, 1, 0],
    "rounded rim": [2, 1, 0, 0, 1, 0, 0, 0, 5, 1, 0],
    "bosses foot rounded": [7, 1, 0, 0, 1, 0, 0, 0, 17, 1, 0],
    "spring": [2, 0, 0, 0, 0, 1, 0, 0, 3, 1, 0],
  }
  let mut seen = 0
  for b in every_body() {
    let (name, b) = b
    guard want.get(name) is Some(want) else { continue }
    seen += 1
    let text = alone(b)
    // (one placement may serve two faces, so their surfaces are shared)
    let found = kinds.map(k => {
      count(text, if k == "B_SPLINE_SURFACE(" { ")" + k } else { "=" + k })
    })
    if found != want {
      fail("\{name}: \{found.map(i => i.to_string()).join(" ")}")
    }
  }
  assert_eq(seen, want.length())
}

///|
fn refusal(f : () -> String raise StepError) -> String {
  f() catch {
    e => e.message()
  }
}

///|
test "what isn't written" {
  let b = cube(v3(0.0, 0.0, 0.0), v3(1.0, 2.0, 3.0))
  assert_eq(refusal(() => write([])), "nothing to export")
  let clear : Color = { rgb: (0.0, 0.0, 0.0), opacity: 1.5, name: "", }
  assert_eq(
    refusal(() => write([Part::new("B", b, color=clear)])),
    "STEP export of 'B': a colour or opacity is not a number from 0 to 1",
  )
  let red = Color::rgb(1.0, 0.0, 0.0)
  assert_eq(
    refusal(() => write([Part::new("B", b, faces=[(6, red)])])),
    "STEP export of 'B': face 6 has a colour, but the body has 6 faces",
  )
  let vertices = b.vertices.copy()
  vertices[0] = { ..vertices[0], point: v3(@double.not_a_number, 0.0, 0.0), }
  assert_eq(
    refusal(() => write([Part::new("B", { ..b, vertices, })])),
    "STEP export of 'B': its geometry holds a number that is not finite",
  )
  // Records that hold wrong indices are refused, not followed.
  for
    broken in [
      { ..b, vertices: [], },
      { ..b, edges: [], },
      { ..b, faces: b.faces[:3].to_owned(), },
      { ..b, shells: [], },
    ] {
    ignore(refusal(() => write([Part::new("B", broken)])))
  }
}

///|
test "assemblies" {
  let b = cube(v3(0.0, 0.0, 0.0), v3(1.0, 2.0, 3.0))
  let part : Product = {
    name: "Part",
    parts: [Part::new("B", b)],
    children: [],
  }
  let placed = (m : @geom.Matrix) => {
    refusal(() => {
      write_products(
        [
          {
            name: "Root",
            parts: [],
            children: [{ product: 1, place: m, name: "", }],
          },
          part,
        ],
        0,
      )
    })
  }
  let moved = @geom.Matrix::translation_of(v3(5.0, 6.0, 7.0))
  let text = placed(moved)
  assert_true(
    text.contains("=NEXT_ASSEMBLY_USAGE_OCCURRENCE('Part:1','Part:1','',"),
  )
  assert_true(text.contains("=CARTESIAN_POINT('',(5.0,6.0,7.0));"))
  assert_eq(count(text, "=PRODUCT("), 2)
  let rigid = "component placements must be rigid (rotation and translation) to export as STEP"
  let mirrored = @geom.Matrix::of_axes(
    v3(-1.0, 0.0, 0.0),
    v3(0.0, 1.0, 0.0),
    v3(0.0, 0.0, 1.0),
    v3(0.0, 0.0, 0.0),
  )
  assert_eq(placed(mirrored), rigid)
  assert_eq(placed({ ..moved, x: @geom.row4(2.0, 0.0, 0.0, 0.0), }), rigid)
  // A component that holds itself; one that isn't there; a tower of 2^40 parts in 41 levels,
  // written once each.
  let me = (k : Int32) => ({ product: k, place: moved, name: "", } : Child)
  assert_eq(
    refusal(() => write_products([{ ..part, children: [me(0)], }], 0)),
    "the component tree is recursive",
  )
  assert_eq(
    refusal(() => write_products([{ ..part, children: [me(9)], }], 0)),
    "bad component reference",
  )
  let tower = Array::makei(41, i => {
    if i == 40 {
      part
    } else {
      ({ name: "L\{i}", parts: [], children: [me(i + 1), me(i + 1)], } : Product)
    }
  })
  let text = refusal(() => write_products(tower, 0))
  assert_eq(count(text, "=NEXT_ASSEMBLY_USAGE_OCCURRENCE("), 80)
  assert_eq(count(text, "=MANIFOLD_SOLID_BREP("), 1)
}

///|
/// The file states the loosest body's accuracy; a finer body has a context of its own.
test "each body's accuracy" {
  let b = cube(v3(0.0, 0.0, 0.0), v3(1.0, 1.0, 1.0))
  let loose = { ..b, tolerance: 0.001, }
  let text = write([Part::new("a", b), Part::new("b", loose), Part::new("c", b)])
  assert_eq(count(text, "GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT("), 2)
  assert_true(text.contains("LENGTH_MEASURE(0.001)"))
  assert_true(text.contains("'Context #2'"))
  // three runs of bodies
  assert_eq(count(text, "=ADVANCED_BREP_SHAPE_REPRESENTATION("), 3)
}
