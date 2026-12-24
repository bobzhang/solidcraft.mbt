// New in this port: bodies written and read back, whole files, and assemblies.

///|
/// A file and what it is to be read as.
priv struct Case {
  name : String
  text : () -> String
  /// How near volume and area are to be, as a fraction.
  rel : Double
  /// For each body its volume and area where known, its faces, and whether it is a solid.
  parts : Array[(Double?, Double?, Int32, Bool)]
}

///|
fn near(a : Double, b : Double, rel : Double) -> Bool {
  (a - b).abs() <= rel * b.abs()
}

///|
fn read_text(text : String) -> Import raise StepError {
  read(@utf8.encode(text))
}

///|
fn check_cases(cases : Array[Case]) -> Unit raise {
  let wrong = []
  for c in cases {
    let i = read_text((c.text)())
    if i.parts.length() != c.parts.length() {
      wrong.push("\{c.name}: \{i.parts.length()} bodies, \{i.notes.join("; ")}")
      continue
    }
    for k, want in c.parts {
      let (volume, area, faces, solid) = want
      let b = i.parts[k].body
      let m = @tess.measure(b)
      if b.faces.length() != faces {
        wrong.push("\{c.name}: \{b.faces.length()} faces")
      }
      if (b.regions.length() > 1) != solid {
        wrong.push("\{c.name}: \{b.regions.length()} regions")
      }
      if volume is Some(v) && !near(m.volume, v, c.rel) {
        wrong.push("\{c.name}: volume \{m.volume} for \{v}")
      }
      if area is Some(a) && !near(m.area, a, c.rel) {
        wrong.push("\{c.name}: area \{m.area} for \{a}")
      }
    }
  }
  debug_inspect(wrong, content="[]")
}

///|
test "the original's regression files" {
  check_cases(regressions)
}

///|
test "files of known parts" {
  check_cases(known_parts)
}

///|
test "bodies written and read back are the same" {
  let wrong = []
  for entry in every_body() {
    let (name, b) = entry
    let i = read_text(alone(b))
    if !i.notes.is_empty() || i.parts.length() != 1 {
      wrong.push("\{name}: \{i.parts.length()} bodies, \{i.notes.join("; ")}")
      continue
    }
    let r = i.parts[0].body
    let was = @tess.measure(b)
    let is_ = @tess.measure(r)
    // Round faces crossed by a free curve: a file has the curve, not where the body had it in
    // each face's parameters, and those are only as near as the body's tolerance. The app gives
    // the same area as the body read back.
    let rel = match name {
      "crossed rods" | "rod with a slanted bore" => 1.0e-8
      _ => 1.0e-9
    }
    let size = was.min.dist(was.max)
    if !near(is_.volume, was.volume, rel) || !near(is_.area, was.area, rel) {
      wrong.push(
        "\{name}: volume \{was.volume} \{is_.volume}, area \{was.area} \{is_.area}",
      )
    }
    if is_.min.dist(was.min) > 1.0e-9 * size ||
      is_.max.dist(was.max) > 1.0e-9 * size {
      wrong.push("\{name}: bounds")
    }
    if (b.faces.length(), b.edges.length(), b.vertices.length()) !=
      (r.faces.length(), r.edges.length(), r.vertices.length()) ||
      b.regions != r.regions {
      wrong.push("\{name}: topology")
    }
    let (c, d) = (@counts.merged(b), @counts.merged(r))
    if (c.faces, c.edges, c.vertices) != (d.faces, d.edges, d.vertices) {
      wrong.push("\{name}: merged counts")
    }
  }
  debug_inspect(wrong, content="[]")
}

///|
test "names, colours and places of an assembly" {
  let red = Color::rgb(1.0, 0.0, 0.0)
  let glass = { rgb: (0.0, 0.5, 1.0), opacity: 0.25, name: "Glass", }
  let block = Part::new(
    "Block",
    cube(v3(0.0, 0.0, 0.0), v3(1.0, 2.0, 3.0)),
    color=red,
    faces=[(2, glass)],
  )
  let pin = Part::new("", rod(v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), 1.0, 4.0))
  // A quarter turn about x, then moved.
  let place = @geom.Matrix::of_axes(
    v3(1.0, 0.0, 0.0),
    v3(0.0, 0.0, 1.0),
    v3(0.0, -1.0, 0.0),
    v3(10.0, 20.0, 30.0),
  )
  let up = @geom.Matrix::translation_of(v3(0.0, 0.0, 5.0))
  let text = write_products(
    [
      {
        name: "Top",
        parts: [block],
        children: [{ product: 1, place, name: "", }],
      },
      {
        name: "Middle",
        parts: [],
        children: [
          { product: 2, place: up, name: "left", },
          { product: 2, place: @geom.matrix_identity, name: "right", },
        ],
      },
      { name: "Pin", parts: [pin], children: [], },
    ],
    0,
  )
  let i = read_text(text)
  debug_inspect(i.notes, content="[]")
  debug_inspect(
    i.parts.map(p => p.name),
    content=(
      #|["Block", "Pin", "Pin"]
    ),
  )
  assert_true(i.parts[0].color == Some(red))
  assert_true(i.parts[0].faces == [(2, glass)])
  assert_true(i.parts[1].color is None)
  let close = (a : Vec3, b : Vec3) => a.dist(b) < 1.0e-9
  // The pin runs along z from 0 to 4; up 5, then z becomes -y.
  let a = @tess.measure(i.parts[1].body)
  assert_true(close(a.min, v3(9.0, 11.0, 29.0)))
  assert_true(close(a.max, v3(11.0, 15.0, 31.0)))
  let b = @tess.measure(i.parts[2].body)
  assert_true(close(b.min, v3(9.0, 16.0, 29.0)))
}

///|
/// The original's `a_faceted_brep_of_poly_loops_is_a_closed_solid`, with one face that names no
/// surface.
test "a faceted solid of polygons" {
  let k = 0.5773502691896258
  let plane = (id : Int32, o : Int32, z : String, x : String) => {
    "#\{id}=PLANE('',#\{id + 1});#\{id + 1}=AXIS2_PLACEMENT_3D('',#\{o},#\{id + 2},#\{id + 3});" +
    "#\{id + 2}=DIRECTION('',(\{z}));#\{id + 3}=DIRECTION('',(\{x}));"
  }
  let text = section(
    "#1=CARTESIAN_POINT('',(0.,0.,0.));#2=CARTESIAN_POINT('',(10.,0.,0.));" +
    "#3=CARTESIAN_POINT('',(0.,10.,0.));#4=CARTESIAN_POINT('',(0.,0.,10.));" +
    "#11=POLY_LOOP('',(#1,#3,#2));#12=POLY_LOOP('',(#1,#2,#4));" +
    "#13=POLY_LOOP('',(#1,#4,#3));#14=POLY_LOOP('',(#2,#3,#4,#2));" +
    "#21=FACE_OUTER_BOUND('',#11,.T.);#22=FACE_OUTER_BOUND('',#12,.T.);" +
    "#23=FACE_OUTER_BOUND('',#13,.T.);#24=FACE_OUTER_BOUND('',#14,.T.);" +
    "#31=FACE_SURFACE('',(#21),#41,.T.);#32=FACE_SURFACE('',(#22),#51,.T.);" +
    "#33=FACE('',(#23));#34=FACE_SURFACE('',(#24),#61,.T.);" +
    plane(41, 1, "0.,0.,-1.", "1.,0.,0.") +
    plane(51, 1, "0.,-1.,0.", "1.,0.,0.") +
    plane(61, 2, "\{k},\{k},\{k}", "-1.,1.,0.") +
    "#71=CLOSED_SHELL('',(#31,#32,#33,#34));#72=FACETED_BREP('tetra',#71);" +
    "#73=SHAPE_REPRESENTATION('',(#72),$);",
  )
  let i = read_text(text)
  inspect(i.parts.length(), content="1")
  inspect(i.parts[0].name, content="tetra")
  let b = i.parts[0].body
  debug_inspect(
    (
      b.regions.length(),
      b.shells.length(),
      b.faces.length(),
      b.edges.length(),
      b.vertices.length(),
    ),
    content="(2, 1, 4, 6, 4)",
  )
  assert_true(near(@tess.measure(b).volume, 500.0 / 3.0, 1.0e-12))
}

///|
/// A block of 1 by 2 by 3 as a surface model, without its last face if `open`.
fn block_surface(open : Bool) -> String raise {
  let text = alone(cube(v3(0.0, 0.0, 0.0), v3(1.0, 2.0, 3.0)))
  let lines = text.split("\n").map(l => l.to_owned()).collect()
  let mut shell = ""
  for i, l in lines {
    if l.contains("=CLOSED_SHELL(") {
      guard! l.find("=") is Some(e)
      shell = l[:e].to_owned()
      if open {
        guard! l.rev_find(",") is Some(k)
        lines[i] = l[:k]
          .to_owned()
          .replace(old="CLOSED_SHELL", new="OPEN_SHELL") +
          "));"
      }
    }
  }
  for i, l in lines {
    if l.contains("=MANIFOLD_SOLID_BREP(") {
      guard! l.find("=") is Some(e)
      lines[i] = l[:e].to_owned() +
        "=SHELL_BASED_SURFACE_MODEL('B',(\{shell}));"
    }
  }
  lines.join("\n")
}

///|
test "surfaces, open and closed" {
  let i = read_text(block_surface(true))
  inspect(i.parts.length(), content="1")
  let b = i.parts[0].body
  debug_inspect((b.faces.length(), b.regions.length()), content="(5, 1)")
  // A closed one of this app's is a surface, unless the design is from before it was one.
  let text = block_surface(false)
  let b = read_text(text).parts[0].body
  debug_inspect((b.faces.length(), b.regions.length()), content="(6, 2)")
  assert_true(b.regions[1].void_)
  let b = read(@utf8.encode(text), closed_surfaces=false).parts[0].body
  assert_true(!b.regions[1].void_)
  assert_true(near(@tess.measure(b).volume, 6.0, 1.0e-12))
  // Another program's closed surface is the solid it encloses.
  let other = text.replace_all(old=PREPROCESSOR, new="Another")
  assert_true(!read_text(other).parts[0].body.regions[1].void_)
}
