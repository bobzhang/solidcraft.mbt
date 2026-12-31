// Ported from the mesh tests of `crates/io/src/lib.rs`, `crates/io/src/design.rs` and
// `crates/kernel-solidcore/src/meshbody.rs`; the damaged files are its own.

///|
fn refused(work : () -> Unit raise) -> String {
  try {
    work()
    "allowed"
  } catch {
    @trimesh.Refused(why) => why
    _ => "another error"
  }
}

///|
/// The triangles as a binary STL file. `count` is what the file says of how many there are.
fn stl_of(
  triangles : Array[Array[(Double, Double, Double)]],
  header~ : Bytes = b"x",
  count? : Int32,
) -> Bytes {
  let out = Buffer()
  out.write_bytesview(header)
  for _ in header.length()..<80 {
    out.write_byte(b' ')
  }
  out.write_int_le(count.unwrap_or(triangles.length()))
  let float = (x : Double) => {
    out.write_int_le(Float::from_double(x).reinterpret_as_int())
  }
  for t in triangles {
    for _ in 0..<3 {
      float(0)
    }
    for p in t {
      float(p.0)
      float(p.1)
      float(p.2)
    }
    out.write_byte(b'\x00')
    out.write_byte(b'\x00')
  }
  out.to_bytes()
}

///|
/// A cube of 10, with some of its triangles turned over.
fn cube(flip~ : Array[Int32] = []) -> Array[Array[(Double, Double, Double)]] {
  let corner = (i : Int32) => {
    (
      (i & 1).to_double() * 10,
      ((i >> 1) & 1).to_double() * 10,
      ((i >> 2) & 1).to_double() * 10,
    )
  }
  let out = []
  for
    q in [
      (0, 2, 3, 1),
      (4, 5, 7, 6),
      (0, 1, 5, 4),
      (2, 6, 7, 3),
      (0, 4, 6, 2),
      (1, 3, 7, 5),
    ] {
    out.push([corner(q.0), corner(q.1), corner(q.2)])
    out.push([corner(q.0), corner(q.2), corner(q.3)])
  }
  for i in flip {
    out[i].swap(1, 2)
  }
  out
}

///|
fn volume(bytes : Bytes, unit? : String) -> Double raise {
  let read = @trimesh.read(bytes, "a/x.stl", unit?)
  read.meshes[0].body().volume().unwrap()
}

///|
test "an STL file's unit scales it as it is read" {
  let stl = stl_of(cube(), header=b"solid exported by something")
  assert_true((volume(stl) - 1000).abs() < 1.0e-6)
  let inch = 25.4 * 25.4 * 25.4
  assert_true((volume(stl, unit="IN") - 1000 * inch).abs() < 1.0e-3 * inch)
  assert_eq(
    refused(() => @trimesh.read(stl, "x.stl", unit="yd") |> ignore),
    "`units` must be one of mm, cm, m, in, ft (not `yd`)",
  )
  assert_eq(
    refused(() => @trimesh.read(stl, "x.3mf", unit="in") |> ignore),
    "`units` applies to STL, OBJ and PLY files only: a 3MF, glTF or OpenUSD file states its own",
  )
}

///|
test "each coordinate is the file's times the unit" {
  let (a, b, c, d) = (
    (0.5, -3.75, 1.25),
    (7.0, 0.25, -2.5),
    (-1.5, 4.0, 0.125),
    (2.0, 2.0, 9.5),
  )
  let triangles = [[a, b, c], [a, c, d], [a, d, b], [b, d, c]]
  let ply = "ply\nformat ascii 1.0\nelement vertex 4\nproperty float x\nproperty float y\nproperty float z\nelement face 4\nproperty list uchar int vertex_indices\nend_header\n0.5 -3.75 1.25\n7 0.25 -2.5\n-1.5 4 0.125\n2 2 9.5\n3 0 1 2\n3 0 2 3\n3 0 3 1\n3 1 3 2\n"
  for unit in @trimesh.units {
    let at = (p : (Double, Double, Double)) => {
      @values.vec3(p.0 * unit.1, p.1 * unit.1, p.2 * unit.1)
    }
    for file in [(stl_of(triangles), "t.stl"), (@utf8.encode(ply), "t.ply")] {
      let mesh = @trimesh.read(file.0, file.1, unit=unit.0).meshes[0]
      assert_eq(mesh.points.length(), 4)
      for i, t in mesh.triangles {
        let own = [t.0, t.1, t.2].map(k => mesh.points[k])
        assert_eq(own, triangles[i].map(at))
      }
    }
  }
}

///|
test "a mesh too far out says which units fit" {
  let far = @utf8.encode(
    "o part\nv 4000000 0 0\nv 4000010 0 0\nv 4000000 10 0\nv 4000000 0 10\nf 1 3 2\nf 1 2 4\nf 1 4 3\nf 2 3 4\n",
  )
  let read = (bytes : Bytes, unit : String) => {
    refused(() => @trimesh.read(bytes, "far.obj", unit~) |> ignore)
  }
  assert_eq(
    read(far, "m"),
    "mesh `part` reaches 4000010 from the origin, which at m is 4000010000 mm, past the limit of 1000000000 mm; units that fit: mm, cm, in",
  )
  assert_eq(read(far, "mm"), "allowed")
  assert_eq(read(far, "in"), "allowed")
  let big = @utf8.encode("o big\nv 2e9 0 0\nv 0 1 0\nv 0 0 1\nf 1 2 3\n")
  assert_true(
    read(big, "cm").has_suffix(
      "no unit brings it within the limit; move it nearer the origin in the file",
    ),
  )
  let hair = @utf8.encode(
    "o hair\nv 1000000.0001 0 0\nv 0 1 0\nv 0 0 1\nf 1 2 3\n",
  )
  assert_eq(
    read(hair, "m"),
    "mesh `hair` reaches 1000000.0001 from the origin, which at m is 1000000000.1 mm, past the limit of 1000000000 mm; units that fit: mm, cm, in, ft",
  )
}

///|
test "triangles that are turned over are turned back" {
  let turned = stl_of(cube(flip=[1, 4, 7]))
  assert_true((volume(turned) - 1000).abs() < 1.0e-6)
  // The design keeps them as the file has them.
  let mesh = @trimesh.read(turned, "x.stl").meshes[0]
  let same = @trimesh.read(stl_of(cube()), "x.stl").meshes[0]
  assert_eq(mesh.points.length(), 8)
  assert_not_eq(mesh.triangles, same.triangles)
  let body = mesh.body()
  assert_true(body.closed)
  assert_true((body.area() - 600).abs() < 1.0e-9)
  assert_eq(body.bounds(), (@values.vec3(0, 0, 0), @values.vec3(10, 10, 10)))
  // A file that says it has none, and all of them inside out.
  let none = stl_of(cube(flip=Array::makei(12, i => i)), count=0)
  assert_true((volume(none) - 1000).abs() < 1.0e-6)
}

///|
test "an open mesh has no volume" {
  let sides = cube()
  sides.pop() |> ignore
  let open = @trimesh.read(stl_of(sides), "x.stl").meshes[0].body()
  assert_false(open.closed)
  assert_true(open.volume() is None)
  // Nor has one with three triangles on a side.
  let sides = cube()
  sides.push([(0, 0, 0), (10, 0, 0), (5, -5, 5)])
  assert_false(@trimesh.read(stl_of(sides), "x.stl").meshes[0].body().closed)
}

///|
test "shading is smoothed over blunt sides only" {
  let stl = stl_of(cube())
  let shaded = (crease : Double) => {
    @trimesh.read(stl, "x.stl", crease~).meshes[0].shades
  }
  assert_eq(shaded(0).length(), 0)
  let z = (s : @trimesh.Shade) => s.0.z.abs()
  assert_true(shaded(40).length() == 12 && z(shaded(40)[0]) > 0.999999)
  let round = z(shaded(95)[0])
  assert_true(round > 0.5 && round < 0.9)
  assert_eq(
    refused(() => @trimesh.read(stl, "x.stl", crease=181) |> ignore),
    "crease_angle_degrees must be between 0 and 180 degrees",
  )
}

///|
test "files that aren't meshes are refused" {
  let read = (bytes : Bytes, path : String) => {
    refused(() => @trimesh.read(bytes, path) |> ignore)
  }
  assert_eq(
    read(b"x", "a.step"),
    "only 3MF, STL, OBJ and PLY files (.3mf, .stl, .obj, .ply) can be inserted as meshes",
  )
  assert_eq(
    read(b"x", "a.GLB"),
    "this version can't read .glb files yet: save the mesh as STL, OBJ, PLY or 3MF",
  )
  assert_eq(read(stl_of([]), "a.stl"), "STL has no triangles")
  let flat = [(1.0, 1.0, 1.0), (1.0, 1.0, 1.0), (2.0, 1.0, 1.0)]
  assert_eq(read(stl_of([flat]), "a.stl"), "mesh `a`: mesh has no triangles")
  // Files cut off anywhere: a mesh or a sentence.
  let stl = stl_of(cube())
  for path in ["a.stl", "a.obj", "a.ply", "a.3mf"] {
    for n in 0..<stl.length() {
      if n % 37 == 0 {
        assert_not_eq(read(stl[:n].to_owned(), path), "another error")
      }
    }
  }
}

///|
test "names come from the file" {
  let name = (path : String) => @trimesh.read(stl_of(cube()), path).name
  assert_eq(name("C:\\parts\\Arm v2.STL"), "Arm v2")
  assert_eq(name("dir.d/x.y.stl"), "x.y")
  assert_eq(name(" .stl"), "Mesh")
}

///|
test "a packed mesh comes back as it was" {
  let read = @trimesh.read(stl_of(cube()), "x.stl", crease=95)
  let mesh = read.meshes[0]
  let bytes = mesh.pack()
  assert_eq(bytes.length(), 32 + 8 * 24 + 12 * 12 + 12 * 72)
  let back = @trimesh.unpack(bytes, "x")
  assert_eq(back.points, mesh.points)
  assert_eq(back.triangles, mesh.triangles)
  assert_eq(back.shades, mesh.shades)
  let flat = @trimesh.Source::new("x", mesh.points, mesh.triangles).pack()
  assert_eq(flat.length(), 24 + 8 * 24 + 12 * 12)
  assert_eq(@trimesh.unpack(flat, "x").shades.length(), 0)
  // Cut off, too long, and with each byte damaged in turn: a mesh or a sentence.
  let open = (bytes : Bytes) => {
    refused(() => @trimesh.unpack(bytes, "x").body() |> ignore)
  }
  for n in 0..<flat.length() {
    assert_true(open(flat[:n].to_owned()).contains("mesh blob"))
    let damaged = Bytes::makei(flat.length(), i => {
      if i == n {
        flat[i] ^ b'\xff'
      } else {
        flat[i]
      }
    })
    assert_not_eq(open(damaged), "another error")
  }
  assert_eq(open(flat + b"\x00"), "invalid mesh blob lengths")
  let beyond = @trimesh.Source::new("x", mesh.points, [(0, 1, 8)]).pack()
  assert_eq(open(beyond), "invalid mesh coordinates or indices")
}

///|
test "damaged meshes are refused by name" {
  let points = [
    @values.vec3(0, 0, 0),
    @values.vec3(1, 0, 0),
    @values.vec3(0, 1, 0),
  ]
  let body = (
    points : Array[@values.Vec3],
    triangle : @trimesh.Tri,
    shades : Array[@trimesh.Shade],
  ) => {
    refused(() => {
      @trimesh.Source::new("m", points, [triangle], shades~).body() |> ignore
    })
  }
  assert_eq(body(points, (0, 1, 2), []), "allowed")
  let lost = "mesh `m`: mesh triangle refers to a missing vertex"
  assert_eq(body(points, (0, 1, 3), []), lost)
  assert_eq(body(points, (0, -1, 2), []), lost)
  assert_eq(
    body([..points, @values.vec3(0, 0, 1.0 / 0)], (0, 1, 2), []),
    "mesh `m`: mesh with non-finite or huge coordinates",
  )
  let none = @values.vec3(0, 0, 0)
  assert_eq(
    body(points, (0, 1, 2), [(none, none, none)]),
    "mesh `m`: mesh shading normals must contain three finite nonzero vectors per triangle",
  )
}

///|
test "many sides at one point take no longer" {
  // A cone of 60,000 sides.
  let n = 60000
  let points = Array::makei(n + 2, i => {
    if i < 2 {
      @values.vec3(0, 0, i.to_double())
    } else {
      let t = i.to_double() / n.to_double() * 4 - 2
      let side = if i % 2 == 0 { 1.0 } else { -1.0 }
      @values.vec3(t, side * (4.1 - t * t), -1)
    }
  })
  let triangles = Array::makei(n - 1, i => (0, i + 2, i + 3))
  let mesh = @trimesh.Source::new("cone", points, triangles)
  assert_eq(mesh.body().triangles.length(), n - 1)
}
