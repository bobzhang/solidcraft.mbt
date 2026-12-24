///|
fn read(text : String) -> (Array[MeshObject], Array[String]) raise {
  read_obj(@utf8.encode(text), "x")
}

///|
fn obj_error(text : String) -> String {
  try {
    read_obj(@utf8.encode(text), "x") |> ignore
    ""
  } catch {
    e => e.to_string()
  }
}

///|
let triangle : String = "v 0 0 0\nv 1 0 0\nv 0 1 0\n"

///|
let folded : String = "\{triangle}v 0 -0.8660254037844386 0.5\n"

///|
test "lines, points and free-form elements are counted as left out" {
  let (objects, warnings) = read(
    triangle +
    "f 1 2 3\nl 1 2\nl 2 3\np 1\ncurv 0 1 1 2 3\nsurf 0 1 0 1 1 2 3\n",
  )
  assert_eq(objects.length(), 1)
  assert_eq(objects[0].name, "x")
  assert_true(
    warnings ==
    [
      "2 line (l) element(s) are not faces and were left out", "1 point (p) element(s) are not faces and were left out",
      "2 free-form curve or surface (curv, curv2, surf) element(s) are not faces and were left out",
    ],
  )
}

///|
test "authored corner normals and smoothing groups survive import" {
  let z = @values.vec3_z
  let (objects, warnings) = read(
    folded +
    "vn 0 0 1\nvn 0 0.5 0.8660254037844386\nf 1//-2 2//-2 3//-2\nf 2//-1 1//-1 4//-1\n",
  )
  assert_true(warnings.is_empty())
  assert_eq(objects[0].positions.length(), 4)
  assert_eq(objects[0].corner_normals.length(), 2)
  assert_true(objects[0].corner_normals[0] == (z, z, z))
  let authored = @values.vec3(0.0, 0.5, 0.8660254037844386)
  assert_true(distance(objects[0].corner_normals[1].0, authored) < 1.0e-12)
  let normals_of = (faces : String) => {
    let (objects, _) = read(folded + faces)
    objects[0].corner_normals
  }
  let grouped = normals_of("s 5\nf 1 2 3\nf 2 1 4\n")
  assert_true(grouped[0].0 == grouped[1].1)
  assert_true(grouped[0].0.y > 0.2)
  let separated = normals_of("s 5\nf 1 2 3\ns off\nf 2 1 4\n")
  assert_true(separated[0].0 == z)
  assert_true(normals_of("f 1 2 3\nf 2 1 4\n").is_empty())
}

///|
/// The original goes on to make a kernel body of the object.
test "smoothing groups ignore repeated index faces without losing normals" {
  let (objects, warnings) = read(folded + "s 1\nf 1 2 3\nf 1 1 2\nf 2 1 4\n")
  assert_true(warnings.is_empty())
  assert_eq(objects.length(), 1)
  let object = objects[0]
  assert_eq(object.triangles.length(), 3)
  assert_eq(object.corner_normals.length(), 3)
  let theta = 15.0 * (3.141592653589793 / 180.0)
  let shared = @values.vec3(0.0, @det.sin(theta), @det.cos(theta))
  let normals = object.corner_normals
  assert_true(distance(normals[0].0, shared) < 1.0e-12)
  assert_true(normals[0].0 == normals[2].1)
  for n in [normals[1].0, normals[1].1, normals[1].2] {
    assert_true(n.is_finite() && (length(n) - 1.0).abs() < 1.0e-12)
  }
}

///|
test "objects, quads and negative indices" {
  let (objects, warnings) = read(
    (
      #|# cube
      #|o Cube
      #|v 0 0 0
      #|v 1 0 0
      #|v 1 1 0
      #|v 0 1 0
      #|v 0 0 1
      #|v 1 0 1
      #|v 1 1 1
      #|v 0 1 1
      #|f 1 4 3 2
      #|f 5 6 7 8
      #|f 1 2 6 5
      #|f 2/1 3/2 7/3 6/4
      #|f 3//1 4//1 8//1 7//1
      #|f -4 -8 -5 -1
      #|o Tri
      #|v 5 5 5
      #|v 6 5 5
      #|v 5 6 5
      #|f -3 -2 -1
      #|
    ),
  )
  assert_true(warnings.is_empty())
  assert_eq(objects.length(), 2)
  assert_eq(objects[0].name, "Cube")
  assert_eq(objects[0].triangles.length(), 12)
  assert_eq(objects[0].positions.length(), 8)
  assert_eq(objects[1].name, "Tri")
  assert_eq(objects[1].triangles.length(), 1)
}

///|
fn tetrahedron_mesh() -> @mesh.Mesh {
  @mesh.Mesh::new(
    positions=[origin, @values.vec3_x, @values.vec3_y, @values.vec3_z],
    triangles=[(0, 2, 1), (0, 1, 3), (1, 2, 3), (0, 3, 2)],
  )
}

///|
/// A body's name may hold a `#` ("Plate #2"), and the writer writes it as it is.
/// Read back, each body keeps its name and its own triangles.
test "a name with a hash in it reads back as written" {
  let names = ["Plate #1", "#2", "Plate", "a#b # c"]
  let (objects, warnings) = read(obj(names.map(n => (n, tetrahedron_mesh()))))
  assert_true(warnings.is_empty())
  assert_true(objects.map(o => o.name) == names)
  for o in objects {
    assert_eq(o.triangles.length(), 4)
    assert_eq(o.positions.length(), 4)
  }
  let named = (text : String) => {
    let (objects, warnings) = read(text)
    assert_true(warnings.is_empty())
    objects.map(o => (o.name, o.triangles.length()))
  }
  // A comment is still a comment: on its own line, and after the numbers of
  // another line.
  assert_true(
    named(
      "# o Not a name\no Tri\nv 0 0 0 # origin\nv 1 0 0\nv 0 1 0\nf 1 2 3 # the face\n",
    ) ==
    [("Tri", 1)],
  )
  // A comment right after the keyword names nothing, so the groups after it are
  // still read.
  assert_true(
    named(
      "o# a note\n\{triangle}v 0 0 1\ng First\nf 1 2 3\ng Second\nf 1 2 4\n",
    ) ==
    [("First", 1), ("Second", 1)],
  )
}

///|
/// Names that differ only in their spacing are different names, and each reads
/// back as written. Spacing round the name is not part of it.
test "a name keeps the spacing inside it" {
  let names = ["Base  plate", "Base plate", "Left   side"]
  let (objects, warnings) = read(obj(names.map(n => (n, tetrahedron_mesh()))))
  assert_true(warnings.is_empty())
  assert_true(objects.map(o => o.name) == names)
  // A tab or other control character in a name is one space, one at its edge
  // none.
  let (objects, _) = read(
    " \to \t Spaced \t out\u{1}of\tdoors \u{1}\n\{triangle}f 1 2 3\n",
  )
  assert_true(objects.map(o => o.name) == ["Spaced   out of doors"])
}

///|
test "polygons record the diagonals their fan split added" {
  let diagonals = (text : String) => {
    let (objects, warnings) = read(text)
    assert_true(warnings.is_empty())
    objects[0].fan_diagonals
  }
  // Two quads: each fan adds one diagonal, from the face's first corner to the
  // corner the first triangle does not use, as the object's own indices.
  let quads = "v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nv 0 0 1\nv 1 0 1\nv 1 1 1\nv 0 1 1\nf 1 2 3 4\nf 5 6 7 8\n"
  assert_true(diagonals(quads) == [(0, 2), (4, 6)])
  // A pentagon's fan adds two; a triangle's face adds none.
  assert_true(
    diagonals("v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nv 0.5 0.5 1\nf 1 2 3 4 5\n") ==
    [(0, 2), (0, 3)],
  )
  assert_true(diagonals("\{triangle}f 1 2 3\n").is_empty())
  // A face repeating a corner marks no side for the pair that collapsed onto
  // it, and none that is a side of the polygon's own perimeter.
  assert_true(
    diagonals("\{triangle}v 0 0 1\nf 1 2 3 1\nf 1 1 1 1\nf 1 2 1 3 4\n").is_empty(),
  )
  // The diagonals name the same vertices as the triangles they came from.
  let (objects, _) = read(quads)
  for pair in objects[0].fan_diagonals {
    assert_true(
      objects[0].triangles.any(t => {
        let corners = [t.0, t.1, t.2]
        corners.contains(pair.0) && corners.contains(pair.1)
      }),
    )
  }
}

///|
/// A file whose faces are all unreadable is not a file with no faces: the error
/// says how many lines could not be read and why they can fail.
test "a file whose faces are all unreadable says so" {
  for
    text in [
      "v nan 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n",
      "\{triangle}f 1 2 4\n",
      "\{triangle}f 0 1 2\n",
      "v 0 0 0\nv 1 0 0\nf 1 2\n",
    ] {
    let error = obj_error(text)
    assert_true(error.has_prefix("OBJ has no usable faces: "))
    assert_true(error.contains("could not be read"))
  }
  let error = obj_error("v nan 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n")
  assert_true(error.contains(": 2 vertex, normal or face line(s)"))
  // A normal with too few numbers is counted too, and named in the reasons.
  let error = obj_error("\{triangle}vn 0 0\nf 1 2 4\n")
  assert_eq(
    error, "OBJ has no usable faces: 2 vertex, normal or face line(s) could not be read (a coordinate is not a finite number, a normal does not have three numbers, or a face has fewer than three corners or names a vertex the file does not have)",
  )
  for text in ["", "v 0 0 0\nv 1 0 0\n", "v 0 0 0\nl 1 1\n", "v nan 0 0\n"] {
    assert_eq(obj_error(text), "OBJ has no faces")
  }
}

///|
/// A data line that ends in a backslash goes on in the next line, so a long face
/// may be written over several lines. A name that ends in a backslash is only a
/// name.
test "a data line ending in a backslash goes on in the next" {
  let clean = (text : String) => {
    let (objects, warnings) = read(text)
    assert_true(warnings.is_empty())
    assert_eq(objects.length(), 1)
    objects[0]
  }
  let quad = clean(
    "v 0 0 0\nv 1 0 \\\n0\nv 0 1 0\nv 1 1 0\nf 1 2 \\\n  3 \\\n4\n",
  )
  assert_eq(quad.positions.length(), 4)
  assert_eq(quad.triangles.length(), 2)
  assert_true(quad.positions[1] == @values.vec3_x)
  let named = clean("o C:\\parts\\\n\{triangle}f 1 2 3\n")
  assert_eq(named.name, "C:\\parts\\")
  assert_eq(named.triangles.length(), 1)
  // A continued last line is the whole file, with nothing after it to join.
  assert_eq(clean("\{triangle}f 1 2 3 \\").triangles.length(), 1)
  // A backslash inside a comment ends nothing: the next line is its own record.
  assert_eq(
    clean("v 0 0 0\nv 1 0 0\nv 0 1 0 # note \\\nf 1 2 3\n").triangles.length(),
    1,
  )
  // A comment after a real continuation is dropped, and the next line still
  // joins.
  assert_eq(clean("\{triangle}f 1 2 \\\n3 # done\n").triangles.length(), 1)
}

///|
test "hostile obj gives an error or a result" {
  for
    text in [
      "",
      "f 1 2 3",
      "v 1 2\nf 1 1 1",
      "v nan 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3",
      "\{triangle}f 1 2 99999999999999999999",
      "\{triangle}f -1 -2 -9",
      "\{triangle}f 1 2 -9223372036854775808",
      "o\ng\nf",
      "\u{0}\u{ff}v 1 1 1",
      "v 1e308 0 0\nv -1e308 0 0\nv 0 1e308 0\ns 1\nf 1 2 3",
    ] {
    obj_error(text) |> ignore
  }
  let (_, warnings) = read("\{triangle}f 1 2 3\nf 1 2 x")
  assert_eq(warnings.length(), 1)
}

///|
/// Not in the original as such: its exports go through a document.
test "obj text: welded, with normals, names and colours" {
  let up = @values.vec3_z
  let mesh = @mesh.Mesh::new(
    // Two triangles with corners of their own: a square, welded into one.
    positions=[
      origin,
      @values.vec3_x,
      @values.vec3(1.0, 1.0, 0.0),
      origin,
      @values.vec3(1.0, 1.0, 0.0),
      @values.vec3(0.0, 1.0e-7, 0.0) + @values.vec3_y,
    ],
    normals=[up, up, up, up, up, @values.vec3(-0.0, 0.0, 1.0)],
    triangles=[(0, 1, 2), (3, 4, 5)],
  )
  let body = (name, color) => ObjBody::{
    name,
    mesh,
    color,
    require_closed: None,
  }
  let files = obj_files(
    [
      body("Red\tBlock", Some((0.8156863, 0.1882353, 2.0))),
      body("Red Block", Some((@float.not_a_number, -1.0, 0.0625))),
      body("plain", None),
    ],
    "part.mtl",
  )
  inspect(
    files.obj,
    content=(
      #|# SolidCraft OBJ export (mm)
      #|mtllib part.mtl
      #|o Red Block
      #|usemtl Red_Block
      #|v 0 0 0
      #|v 1 0 0
      #|v 1 1 0
      #|v 0 1.0000001 0
      #|vn 0 0 1
      #|f 1//1 2//1 3//1
      #|f 1//1 3//1 4//1
      #|o Red Block
      #|usemtl Red_Block_2
      #|v 0 0 0
      #|v 1 0 0
      #|v 1 1 0
      #|v 0 1.0000001 0
      #|vn 0 0 1
      #|f 5//2 6//2 7//2
      #|f 5//2 7//2 8//2
      #|o plain
      #|v 0 0 0
      #|v 1 0 0
      #|v 1 1 0
      #|v 0 1.0000001 0
      #|vn 0 0 1
      #|f 9//3 10//3 11//3
      #|f 9//3 11//3 12//3
      #|
    ),
  )
  inspect(
    files.mtl,
    content=(
      #|# SolidCraft material library
      #|newmtl Red_Block
      #|Kd 0.816 0.188 1.000
      #|newmtl Red_Block_2
      #|Kd 0.000 0.000 0.062
      #|
    ),
  )
  // What was written reads back, normals included.
  let (objects, warnings) = read(files.obj)
  assert_true(warnings.is_empty())
  assert_eq(objects.length(), 3)
  assert_true(objects[2].corner_normals[1] == (up, up, up))
  assert_true(objects[2].triangles == [(0, 1, 2), (0, 2, 3)])
}
