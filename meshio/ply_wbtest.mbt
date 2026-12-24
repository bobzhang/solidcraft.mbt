// The original's tests: `crates/io/src/ply.rs`, `ply_complex.rs` and the PLY
// parts of `crates/doc/src/point_cloud_complex.rs`.

///|
fn ply_binary(big : Bool) -> Bytes {
  let order = if big { "big" } else { "little" }
  let out = @buffer.Buffer()
  out.write_string_utf8(
    "ply\r\nformat binary_\{order}_endian 1.0\r\ncomment made by hand\r\nelement camera 1\r\nproperty double k\r\nelement vertex 3\r\nproperty float32 x\r\nproperty float32 y\r\nproperty float32 z\r\nproperty uchar red\r\nproperty uchar green\r\nproperty uchar blue\r\nproperty float intensity\r\nelement face 1\r\nproperty list uchar int vertex_indices\r\nend_header\r\n",
  )
  let float = (v : Float) => {
    if big {
      out.write_float_be(v)
    } else {
      out.write_float_le(v)
    }
  }
  if big {
    out.write_double_be(9.5)
  } else {
    out.write_double_le(9.5)
  }
  let points : Array[Array[Float]] = [
    [0.0, 0.0, 0.0],
    [1.5, 0.0, 0.0],
    [0.0, 2.5, -3.0],
  ]
  for i, p in points {
    for v in p {
      float(v)
    }
    out.write_byte((10 * i).to_byte())
    out.write_byte(20)
    out.write_byte(255)
    float(0.5)
  }
  out.write_byte(3)
  for i in 0..<3 {
    if big {
      out.write_int_be(i)
    } else {
      out.write_int_le(i)
    }
  }
  out.to_bytes()
}

///|
fn ply_mesh(bytes : BytesView) -> (MeshObject, Array[String]) raise {
  let (objects, warnings) = read_ply_mesh(bytes, "Tri")
  assert_eq(objects.length(), 1)
  (objects[0], warnings)
}

///|
/// The message of what `f` raises; empty when it raises nothing.
fn message_of(f : () -> Unit raise IoError) -> String {
  try {
    f()
    ""
  } catch {
    Invalid(message) => message
  }
}

///|
test "ply: binary little and big endian with colours and other elements" {
  for big in [false, true] {
    let file = ply_binary(big)
    let cloud = read_ply_cloud(file, 3)
    assert_eq(cloud.vertices, 3)
    assert_true(cloud.colors is Some([_, (10, 20, 255), _]))
    assert_eq(cloud.positions[1], @values.vec3(1.5, 0.0, 0.0))
    assert_eq(cloud.positions[2], @values.vec3(0.0, 2.5, -3.0))
    // A thinned file leaves its face out: it would lose a corner.
    let thin = read_ply_cloud(file, 2)
    assert_eq(thin.positions.length(), 2)
    assert_eq(thin.complex.triangle_count(), 0)
    assert_eq(thin.cells_left_out, 1)
    let (mesh, warnings) = ply_mesh(file)
    assert_true(warnings.is_empty())
    assert_eq(mesh.name, "Tri")
    assert_eq(mesh.triangles, [(0, 1, 2)])
    assert_eq(ply_counts(file), (3, 1))
  }
}

///|
test "ply: ascii with float colours, lists and a quad" {
  let file =
    #|ply
    #|format ascii 1.0
    #|element vertex 4
    #|property double x
    #|property double y
    #|property double z
    #|property float red
    #|property float green
    #|property float blue
    #|element face 1
    #|property list uchar uint vertex_index
    #|end_header
    #|0 0 0 1 0 0
    #|1 0 0 0 1 0
    #|1 1 0 0 0 1
    #|0 1 0 0.5 0.5 0.5
    #|4 0 1 2 3
    #|
  let file = @utf8.encode(file)
  let cloud = read_ply_cloud(file, 4)
  assert_eq(cloud.vertices, 4)
  assert_eq(cloud.positions.length(), 4)
  guard! cloud.colors is Some(colors)
  assert_true(colors[0] is (255, 0, 0))
  assert_eq(cloud.positions[3], @values.vec3(0.0, 1.0, 0.0))
  assert_true(colors[3] is (128, 128, 128))
  let (mesh, _) = ply_mesh(file)
  assert_eq(mesh.triangles, [(0, 1, 2), (0, 2, 3)])
  // Only points (as the glim maps are written): no colours, no faces.
  let points = b"ply\nformat ascii 1.0\nelement vertex 2\nproperty float32 x\nproperty float32 y\nproperty float32 z\nend_header\n1 2 3\n4 5 6\n"
  let cloud = read_ply_cloud(points, 2)
  assert_eq(cloud.vertices, 2)
  assert_true(cloud.colors is None)
  assert_eq(cloud.positions, [
    @values.vec3(1.0, 2.0, 3.0),
    @values.vec3(4.0, 5.0, 6.0),
  ])
  // Points alone are thinned: every second one.
  let thin = read_ply_cloud(points, 1)
  assert_eq(thin.positions, [@values.vec3(1.0, 2.0, 3.0)])
  assert_true(thin.colors is None)
  assert_eq(
    message_of(() => read_ply_mesh(points, "x") |> ignore),
    "PLY: the file has no faces: it is a point cloud (insert it with pointcloud.insert)",
  )
}

///|
test "ply: a header marker inside a comment does not end the header" {
  for ending in ["\n", "\r\n", "\r"] {
    for
      comment in [
        "comment end_header", "comment end_header marks the data", "comment prefix_end_header",
        "obj_info end_header",
      ] {
      let text = "ply\nformat ascii 1.0\n\{comment}\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0\n1 0 0\n0 1 0\n3 0 1 2\n"
      let file = @utf8.encode(text.replace_all(old="\n", new=ending))
      assert_eq(ply_counts(file), (3, 1))
      let (mesh, warnings) = ply_mesh(file)
      assert_true(warnings.is_empty())
      assert_eq(mesh.positions, [
        @values.vec3_zero, @values.vec3_x, @values.vec3_y,
      ])
      assert_eq(mesh.triangles, [(0, 1, 2)])
    }
  }
}

///|
test "ply: a marker in a binary file's comment keeps the data offset" {
  for big in [false, true] {
    let file = b"ply\r\ncomment end_header\r\n" + ply_binary(big)[5:].to_owned()
    assert_eq(ply_counts(file), (3, 1))
    let (mesh, warnings) = ply_mesh(file)
    assert_true(warnings.is_empty())
    assert_eq(mesh.positions, [
      @values.vec3_zero,
      @values.vec3(1.5, 0.0, 0.0),
      @values.vec3(0.0, 2.5, -3.0),
    ])
    assert_eq(mesh.triangles, [(0, 1, 2)])
  }
}

///|
test "ply: the header limit keeps whole directives and line ends" {
  let padded = (len : Int32) => {
    let start = b"ply\nformat ascii 1.0\ncomment "
    Bytes::makei(len, i => {
      if i < start.length() {
        start[i]
      } else if i == len - 1 {
        b'\n'
      } else {
        b' '
      }
    })
  }
  let file = padded(MAX_HEADER - 10) + b"end_header_suffix\n"
  // A line cut off by the header limit is not a directive.
  assert_eq(
    message_of(() => ply_header(file) |> ignore),
    "PLY: no `end_header` in the first megabyte",
  )
  // A complete directive at the end of the file needs no line end.
  assert_eq(ply_header(file[:MAX_HEADER]).body, MAX_HEADER)
  // Both bytes of CRLF at the header limit are consumed.
  let file = padded(MAX_HEADER - 11) + b"end_header\r\npayload"
  let body = ply_header(file).body
  assert_eq(body, MAX_HEADER + 1)
  assert_true(file[body:] == b"payload")
}

///|
test "ply: hostile files give an error or a result" {
  let good = ply_binary(false)
  let cases : Array[Bytes] = [
    b"", b"ply", b"ply\nformat ascii 1.0\n", b"ply\nformat ascii 1.0\nelement vertex 18446744073709551615\nproperty float x\nproperty float y\nproperty float z\nend_header\n1 2 3",
    b"ply\nformat binary_little_endian 1.0\nelement vertex 18446744073709551615\nproperty float x\nproperty float y\nproperty float z\nend_header\n1234",
    b"ply\nformat binary_little_endian 1.0\nelement vertex 1\nproperty list uchar float x\nproperty float y\nproperty float z\nend_header\n\xff",
    b"ply\nformat ascii 1.0\nelement vertex 1\nproperty float x\nend_header\n1",
    b"ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0 1 0 0 0 1 0 3 0 1 99\n",
    b"ply\nformat ascii 1.0\nelement vertex 1\nproperty float x\nproperty float y\nproperty float z\nend_header\nnan inf -inf\n",
    b"ply\nformat ascii 1.0\nproperty float x\nend_header\n", b"ply\nformat binary_big_endian 1.0\nelement face 2\nproperty list float int vertex_indices\nend_header\n",
  ]
  // Every truncation of a good file.
  for n in 0..<good.length() {
    cases.push(good[:n].to_owned())
  }
  for c in cases {
    for most in [1, 1000] {
      message_of(() => read_ply_cloud(c, most) |> ignore) |> ignore
    }
    message_of(() => ply_counts(c) |> ignore) |> ignore
    assert_true(message_of(() => read_ply_mesh(c, "x") |> ignore) != "")
  }
  // A cut-off file is refused.
  let cut = good[:good.length() - 30]
  assert_eq(
    message_of(() => read_ply_cloud(cut, 1000) |> ignore),
    "PLY: the file ends early",
  )
  assert_eq(
    message_of(() => read_ply_mesh(cut, "x") |> ignore),
    "PLY: the file is too short for its 3 vertex",
  )
  // A face naming a vertex that isn't there is left out, with a warning.
  let (mesh, warnings) = ply_mesh(
    b"ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nelement face 2\nproperty list uchar int vertex_indices\nend_header\n0 0 0 1 0 0 0 1 0\n3 0 1 2\n3 0 1 99\n",
  )
  assert_eq(mesh.triangles.length(), 1)
  assert_eq(warnings, ["1 face(s) could not be read and were left out"])
}

///|
test "ply: a binary face row passes over the lists that are not wanted" {
  let out = @buffer.Buffer()
  out.write_string_utf8(
    "ply\nformat binary_little_endian 1.0\nelement vertex 3\nproperty short x\nproperty char y\nproperty uint z\nelement face 1\nproperty list ushort double texcoord\nproperty list uchar ushort vertex_index\nproperty uchar flags\nelement edge 1\nproperty int vertex1\nproperty int vertex2\nend_header\n",
  )
  for p in [(-2, -1, 0U), (300, 5, 4000000000U), (0, 127, 1U)] {
    out.write_uint16_le(p.0.to_uint16())
    out.write_byte(p.1.to_byte())
    out.write_uint_le(p.2)
  }
  out.write_uint16_le(2)
  out.write_double_le(0.25)
  out.write_double_le(0.75)
  out.write_byte(3)
  for i in [2, 1, 0] {
    out.write_uint16_le(i.to_uint16())
  }
  out.write_byte(9)
  out.write_int_le(0)
  out.write_int_le(1)
  let (mesh, warnings) = ply_mesh(out.to_bytes())
  assert_true(warnings.is_empty())
  assert_eq(mesh.triangles, [(2, 1, 0)])
  assert_eq(mesh.positions, [
    @values.vec3(-2.0, -1.0, 0.0),
    @values.vec3(300.0, 5.0, 4000000000.0),
    @values.vec3(0.0, 127.0, 1.0),
  ])
  let cloud = read_ply_cloud(out.to_bytes(), 3)
  cloud.complex.check(3)
  assert_eq(cloud.complex.segments, [0, 1])
}

///|
test "ply: edges, faces and every property are kept" {
  let text = "ply\nformat ascii 1.0\ncomment role: 7 wall, -1 none\ncomment t: seconds since the start\ncomment width: 0 thin\nelement vertex 4\nproperty float x\nproperty float y\nproperty float z\nproperty double t\nelement edge 2\nproperty int vertex1\nproperty int vertex2\nproperty int role\nproperty double width\nelement face 1\nproperty list uchar int vertex_indices\nproperty int layer\nend_header\n0 0 0 0.5\n1 0 0 1.5\n1 1 0 2.5\n0 1 0 3.5\n0 1 7 0.42\n1 2 -1 0\n4 0 1 2 3 9\n"
  let r = read_ply_cloud(@utf8.encode(text), 10)
  assert_eq(r.positions.length(), 4)
  assert_eq(r.complex.segments, [0, 1, 1, 2])
  // A quad is a fan of two.
  assert_eq(r.complex.triangles, [0, 1, 2, 0, 2, 3])
  let column = (name : String, on : On) => r.complex.column(name, on)
  assert_true(column("t", Point) is Some({ values: [0.5, 1.5, 2.5, 3.5], .. }))
  assert_true(
    column("role", Segment) is Some({ integer: true, values: [7.0, -1.0], .. }),
  )
  assert_true(column("width", Segment) is Some({ integer: false, .. }))
  // Each triangle of the fan has the face's.
  assert_true(column("layer", Triangle) is Some({ values: [9.0, 9.0], .. }))
  r.complex.check(4)
  // Names for the whole-numbered `role` only: `t` is no list and `width` is not
  // whole.
  assert_eq(r.complex.names.length(), 1)
  guard! r.complex.names("role") is Some(names)
  assert_eq(names.name(-1), Some("none"))
  // Too many vertices: thinned, with the edges and faces that thinning would cut
  // left out.
  let thin = read_ply_cloud(@utf8.encode(text), 3)
  assert_eq(thin.positions.length(), 2)
  assert_eq(thin.cells_left_out, 3)
  assert_true(thin.complex.segments.is_empty())
  assert_true(thin.complex.triangles.is_empty())
  assert_true(
    thin.complex.column("t", Point) is Some({ values: [0.5, 2.5], .. }),
  )
  assert_true(thin.complex.column("role", Segment) is None)
  thin.complex.check(2)
  let bad = @utf8.encode(text.replace(old="1 2 -1 0", new="1 9 -1 0"))
  assert_eq(
    message_of(() => read_ply_cloud(bad, 10) |> ignore),
    "PLY: an edge names a missing vertex",
  )
}

///|
test "a complex is checked against its points" {
  let columns : Array[Column] = [
    { name: "t", on: Point, integer: false, values: [0.0, 0.5, 1.0], },
    { name: "role", on: Segment, integer: true, values: [0.0, 4.0], },
  ]
  let complex : Complex = {
    segments: [0, 1, 1, 2],
    triangles: [0, 1, 2],
    columns,
    names: [],
  }
  complex.check(3)
  // Index 2 names a missing point.
  assert_true(message_of(() => complex.check(2)) != "")
  assert_true(complex.integer("role"))
  assert_true(!complex.integer("t") && !complex.integer("nope"))
  assert_true(complex.column("role", Segment) is Some(_))
  assert_true(complex.column("role", Point) is None)
  guard! Names::parse("role: 0 outer wall, 4 bridge, -1 none") is Some(names)
  assert_eq(names.name(4), Some("bridge"))
  assert_eq(names.name(-1), Some("none"))
  assert_eq(names.name(2), None)
  for
    text in [
      "t: seconds since the start", "role 0 wall", ": 0 a", "role: x wall", "role: 0 ",
    ] {
    assert_true(Names::parse(text) is None)
  }
  guard! Names::parse("t: 0 zero") is Some(zero)
  let named = { ..complex, names: [names, zero], }
  // Only whole numbers are labels.
  assert_true(named.names("role") is Some(_) && named.names("t") is None)
  // One role for two segments.
  let short = {
    ..complex,
    columns: [columns[0], { ..columns[1], values: [0.0], }],
  }
  assert_eq(
    message_of(() => short.check(3)),
    "point cloud complex: property `role` does not have one number per segment",
  )
}

///|
test "ply survives mutation" {
  let ascii = b"ply\nformat ascii 1.0\ncomment role: 1 a, 2 b\nelement vertex 4\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nelement edge 1\nproperty int vertex1\nproperty int vertex2\nproperty int role\nelement face 2\nproperty list uchar int vertex_indices\nend_header\n0 0 0 1 2 3\n1 0 0 4 5 6\n1 1 0 7 8 9\n0 1 0.5 10 11 12\n0 1 2\n4 0 1 2 3\n3 0 1 2\n"
  let mut read = 0
  for
    good in [
      (ply_binary(false), false, 0x917UL),
      (ply_binary(true), false, 0x918),
      (ascii, true, 0x919),
    ] {
    for b in mutations(good.0, good.1, good.2) {
      if message_of(() => read_ply_mesh(b, "fuzz") |> ignore) == "" {
        read += 1
      }
      message_of(() => read_ply_cloud(b, 3) |> ignore) |> ignore
      message_of(() => {
        let cloud = read_ply_cloud(b, 1000)
        cloud.complex.check(cloud.positions.length())
        read += 1
      })
      |> ignore
    }
  }
  assert_true(read > 100)
}
