// Ported from the tests in `crates/io/src/point_cloud.rs` and
// `crates/engine/src/cmd/point_cloud.rs`.

///|
fn said_of(f : () -> Unit raise) -> String {
  f() catch {
    @timeline.Refused(why) => return why
    e => return "another error: \{e}"
  }
  "done"
}

///|
/// Points as PLY text, with `more` properties whose values follow each point.
fn ply(
  points : Array[String],
  more~ : String = "",
  comment~ : String = "",
) -> Bytes {
  @utf8.encode(
    "ply\nformat ascii 1.0\n\{comment}element vertex \{points.length()}\nproperty float x\nproperty float y\nproperty float z\n\{more}end_header\n" +
    points.map(p => "\{p}\n").join(""),
  )
}

///|
fn line(n : Int32) -> Array[String] {
  Array::makei(n, i => "\{i} 0.5 100000")
}

///|
fn floats(list : Array[Float]) -> Array[Double] {
  list.map(v => v.to_double())
}

///|
test "a PLY in metres is kept from its first point and thinned" {
  let c = @clouds.read(ply(line(10)), "scan.ply", scale=1000.0, most=5)
  assert_eq(c.source_points, 10)
  assert_eq(c.origin, @values.vec3(0, 500, 1.0e8))
  assert_eq(floats(c.points), [
    0, 0, 0, 2000, 0, 0, 4000, 0, 0, 6000, 0, 0, 8000, 0, 0,
  ])
  assert_true(c.colors.is_empty())
  json_inspect(c.said, content=["5 of the file's 10 points kept (one in 2)"])
  // A thinned file leaves out the edges that thinning would cut, and says so.
  let edged = b"ply\nformat ascii 1.0\nelement vertex 4\nproperty float x\nproperty float y\nproperty float z\nelement edge 2\nproperty int vertex1\nproperty int vertex2\nend_header\n0 0 0\n1 0 0\n2 0 0\n3 0 0\n0 1\n2 3\n"
  let e = @clouds.read(edged, "path.ply", most=2)
  assert_eq((e.points.length(), e.complex.segment_count()), (6, 0))
  assert_true(e.said.any(s => s.has_prefix("2 edge(s) and face(s) left out")))
  let all = @clouds.read(ply(line(10)), "scan.PLY")
  assert_eq((all.points.length(), all.said.length()), (30, 0))
}

///|
test "a point that can't be read takes only what ends on it" {
  let text = b"ply\nformat ascii 1.0\ncomment role: 7 wall\nelement vertex 5\nproperty float x\nproperty float y\nproperty float z\nproperty float t\nelement edge 3\nproperty int vertex1\nproperty int vertex2\nproperty int role\nelement face 2\nproperty list uchar int vertex_indices\nproperty int layer\nend_header\n0 0 0 10\nnan 0 0 11\n2 0 0 12\n3 0 0 13\n4 0 0 14\n0 1 7\n2 3 8\n3 4 9\n3 0 2 3 5\n3 1 2 3 6\n"
  let c = @clouds.read(text, "path.ply")
  assert_eq(floats(c.points), [0, 0, 0, 2, 0, 0, 3, 0, 0, 4, 0, 0])
  // Numbered among the points that are left.
  assert_eq(c.complex.segments, [1, 2, 2, 3])
  assert_eq(c.complex.triangles, [0, 1, 2])
  let column = (name : String, on : @meshio.On) => {
    c.complex.column(name, on).map(c => floats(c.values))
  }
  assert_eq(column("t", Point), Some([10, 12, 13, 14]))
  assert_eq(column("role", Segment), Some([8, 9]))
  assert_eq(column("layer", Triangle), Some([5]))
  assert_eq(c.complex.names("role").bind(n => n.name(7)), Some("wall"))
  c.complex.check(4)
  json_inspect(c.said, content=[
    "2 segment(s) and triangle(s) left out, since a point they end on could not be read",
    "1 point(s) could not be read and were left out",
  ])
}

///|
test "XYZ and PTS text" {
  let c = @clouds.read(
    b"# x y z r g b\n1 2 3 255 0 0\n4,5,6,0,255,0\n\n7\t8\t9\t0\t0\t255\nnot a point\n",
    "a.xyz",
  )
  assert_eq((c.source_points, c.origin), (3, @values.vec3(1, 2, 3)))
  assert_eq(floats(c.points), [0, 0, 0, 3, 3, 3, 6, 6, 6])
  assert_eq(c.colors, [255, 0, 0, 0, 255, 0, 0, 0, 255])
  json_inspect(c.said, content=[
    "1 point(s) could not be read and were left out",
  ])
  let c = @clouds.read(
    b"2\n0 0 0 -500 10 20 30\n1 1 1 -400 40 50 60\n",
    "a.pts",
    scale=25.4,
  )
  assert_eq((c.source_points, c.said.length()), (2, 0))
  assert_eq(c.colors, [10, 20, 30, 40, 50, 60])
  assert_true((c.points[3].to_double() - 25.4).abs() < 1.0e-6)
  assert_eq(@clouds.read(b"0 0 0\n1 0 0\n", "a.xyz", most=1).points.length(), 3)
}

///|
test "a PCD in metres keeps its colours and properties and is thinned" {
  let pcd = b"VERSION 0.7\nFIELDS x y z rgb intensity\nSIZE 4 4 4 4 4\nTYPE F F F U F\nCOUNT 1 1 1 1 1\nWIDTH 4\nHEIGHT 1\nPOINTS 4\nDATA ascii\n1 2 3 16711680 10\nnan nan nan 0 11\n1.5 2 3 65280 12\n2 2 3 255 13\n"
  let intensity = (c : @clouds.Scanned) => {
    c.complex.column("intensity", Point).map(c => floats(c.values))
  }
  let c = @clouds.read(pcd, "scan.PCD", scale=1000.0)
  assert_eq((c.source_points, c.origin), (4, @values.vec3(1000, 2000, 3000)))
  assert_eq(floats(c.points), [0, 0, 0, 500, 0, 0, 1000, 0, 0])
  assert_eq(c.colors, [255, 0, 0, 0, 255, 0, 0, 0, 255])
  assert_eq(intensity(c), Some([10, 12, 13]))
  json_inspect(c.said, content=[
    "1 point(s) could not be read and were left out",
  ])
  // Thinned, the point without a position takes no place: every second of the other three.
  let c = @clouds.read(pcd, "scan.pcd", most=2)
  assert_eq((c.source_points, floats(c.points)), (4, [0, 0, 0, 1, 0, 0]))
  assert_eq(c.colors, [255, 0, 0, 0, 0, 255])
  assert_eq(intensity(c), Some([10, 13]))
  json_inspect(c.said, content=[
    "1 point(s) could not be read and were left out", "2 of the file's 4 points kept (one in 2)",
  ])
}

///|
test "an ASC file reads as XYZ text and a grid of heights is refused" {
  let text = b"# x y z r g b\n1 2 3 255 0 0\n4 5 6 0 255 0\n"
  let asc = @clouds.read(text, "scan.ASC")
  assert_eq(floats(asc.points), [0, 0, 0, 3, 3, 3])
  assert_eq(asc.colors, [255, 0, 0, 0, 255, 0])
  assert_true(asc.said.is_empty())
  // An ESRI grid has the same ending: rows of heights, which are no points; also after the mark
  // that a Windows editor writes first.
  for
    grid in [
      b"ncols 3\nnrows 2\nxllcorner 0\nyllcorner 0\ncellsize 10\nNODATA_value -9999\n1 2 3\n4 5 6\n",
      b"\xef\xbb\xbfncols 3\n1 2 3\n",
    ] {
    inspect(
      said_of(() => @clouds.read(grid, "terrain.asc") |> ignore),
      content="the file is a grid of heights (an ESRI ASCII grid), not a list of points",
    )
  }
}

///|
test "thinning a PTS file counts points only" {
  let pts = b"3\n# scan\n0 0 0 -200 255 0 0\n\n20 0 0 -150 0 255 0\n// end of scan\n40 0 0 -100 0 0 255\n"
  let full = @clouds.read(pts, "scan.pts", most=3)
  assert_eq((full.source_points, full.said.length()), (3, 0))
  assert_eq(floats(full.points), [0, 0, 0, 20, 0, 0, 40, 0, 0])
  let thin = @clouds.read(pts, "scan.pts", most=2)
  assert_eq((thin.source_points, floats(thin.points)), (3, [0, 0, 0, 40, 0, 0]))
  assert_eq(thin.colors, [255, 0, 0, 0, 0, 255])
  json_inspect(thin.said, content=["2 of the file's 3 points kept (one in 2)"])
  for
    c in (
      [
        ("NaN", 1.0),
        ("inf", 1.0),
        ("1e309", 1.0),
        ("1000000001", 1.0),
        ("1000000", 1.0e6),
        ("1e308", 1.0e6),
      ] : Array[(String, Double)]) {
    let (bad, scale) = c
    let read = @clouds.read(
      @utf8.encode(
        "4\n\{bad} 0 0 -200 255 0 0\n1 0 0 -150 0 255 0\n\{bad} 0 0 -200 255 0 0\n2 0 0 -100 0 0 255\n# scan\n",
      ),
      "scan.pts",
      scale~,
      most=2,
    )
    assert_eq((read.source_points, read.origin), (4, @values.vec3(scale, 0, 0)))
    assert_eq(floats(read.points), [0, 0, 0, scale, 0, 0])
    assert_eq(read.colors, [0, 255, 0, 0, 0, 255])
    assert_eq(read.said, ["2 point(s) could not be read and were left out"])
  }
}

///|
test "files without points are refused in words" {
  let cases : Array[(Bytes, String)] = [
    (b"", "a.ply"),
    (b"", "a.xyz"),
    (b"1e400 0 0\n", "a.xyz"),
    (b"nan nan nan\n", "a.xyz"),
    (b"1 2\n3\n", "a.xyz"),
    (b"\xff\xfe\x00", "a.xyz"),
    (
      b"ply\nformat ascii 1.0\nelement vertex 1\nproperty float x\nproperty float y\nproperty float z\nend_header\n1e300 0 0\n",
      "a.ply",
    ),
    (b"PLY", "b.ply"),
    (b"", "a.pcd"),
    (b"", "a.e57"),
    (b"ASTM-E57", "a.e57"),
    (b"1 2 3\n", "a.e57"),
    (b"1 2 3\n", "a.pcd"),
    (
      b"FIELDS x y z\nSIZE 4 4 4\nTYPE F F F\nPOINTS 1\nDATA ascii\n1e300 0 0\n",
      "a.pcd",
    ),
    (b"", "a.asc"),
    (b"NCOLS 2\n1 2 3\n", "a.asc"),
    (b"1 2 3\n", "a.las"),
  ]
  json_inspect(
    cases.map(c => said_of(() => @clouds.read(c.0, c.1, scale=1000.0) |> ignore)),
    content=[
      "PLY: not a PLY file (it must start with `ply`)", "the file has no points SolidCraft can read",
      "the file has no points SolidCraft can read", "the file has no points SolidCraft can read",
      "the file has no points SolidCraft can read", "the file has no points SolidCraft can read",
      "the file has no points SolidCraft can read", "PLY: not a PLY file (it must start with `ply`)",
      "PCD: no `DATA` line in the first megabyte", "E57: the file does not start with `ASTM-E57`",
      "E57: the file ends early", "E57: the file does not start with `ASTM-E57`",
      "PCD: no `DATA` line in the first megabyte", "the file has no points SolidCraft can read",
      "the file has no points SolidCraft can read", "the file is a grid of heights (an ESRI ASCII grid), not a list of points",
      "only PLY, PCD, E57, XYZ, PTS and ASC files (.ply, .pcd, .e57, .xyz, .pts, .asc) can be inserted as point clouds",
    ],
  )
  assert_true(
    ["x.PLY", "y.xyz", "z.pts", "x.PCD", "y.asc", "z.E57"].all(@clouds.is_cloud),
  )
  assert_false(["w.stl", "w.las", "ply"].any(@clouds.is_cloud))
}

///|
/// A design's clouds, as they are after saving and opening it.
fn reopened(design : @design.Design) -> Array[@clouds.PointCloud] raise {
  @clouds.point_clouds(@design.Design::open(design.save()))
}

///|
fn empty() -> @design.Design raise {
  @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
    ),
  )
}

///|
fn only(design : @design.Design) -> @clouds.PointCloud raise {
  let list = @clouds.point_clouds(design)
  assert_eq(list.length(), 1)
  list[0]
}

///|
let moved_100 : Json = [1, 0, 0, 100, 0, 1, 0, 0, 0, 0, 1, 0]

///|
test "insert a scan in metres, change it and save it with the design" {
  let design = empty()
  let colors = "property uchar red\nproperty uchar green\nproperty uchar blue\n"
  let room = ply(
    [
      "0 0 0 0 100 200", "2 0 0 1 100 200", "2 3 1.5 2 100 200", "10 20 2.5 3 100 200",
    ],
    more=colors,
  )
  let made = @clouds.insert(design, room, "scans/room.ply", unit="m").cloud
  assert_eq((made.name, made.file, made.length()), ("room", "room.ply", 4))
  assert_eq(
    made.bounds(),
    Some((@values.vec3(0, 0, 0), @values.vec3(10000, 20000, 2500))),
  )
  let id = made.id
  let c = only(design)
  assert_eq(c.colors[6:9].to_owned(), b"\x02\x64\xc8")
  assert_eq(c.point(2), @values.vec3(2000, 3000, 1500))
  // The file was in millimetres after all; then moved 100 mm along X.
  let orange : @clouds.Color = { r: 1, g: 0.5, b: 0, }
  let _ = @clouds.edit(design, id, unit="mm", point_size=4, color=Some(orange))
  let _ = @clouds.edit(design, id, matrix=moved_100)
  let c = only(design)
  assert_eq(c.point(3), @values.vec3(110, 20, 2.5))
  assert_eq((c.point_size, c.color, c.color_by), (4, Some(orange), Single))
  // By height, its own range, then the automatic one again; back to the file's colours.
  let c = @clouds.edit(design, id, color_by="height", color_range=Some((0, 10)))
  assert_eq((c.color_by, c.color_range()), (Height, Some((0, 10))))
  let c = @clouds.edit(design, id, color_range=None)
  assert_eq((c.color_by, c.height_range), (Height, None))
  let _ = @clouds.edit(design, id, color=None)
  assert_eq(only(design).color_by, File)
  // The one colour was kept meanwhile.
  let c = @clouds.edit(design, id, color_by="single", visible=false)
  assert_eq((c.color, c.units, c.visible), (Some(orange), "mm", false))
  assert_eq(c.matrix()[3], 100)
  // Saved and read back with the design, points and all.
  let back = reopened(design)[0]
  assert_eq(back.points, c.points)
  assert_eq(back.colors, c.colors)
  assert_eq(
    (back.id, back.name, back.color, back.color_by, back.visible),
    (c.id, c.name, c.color, c.color_by, false),
  )
  @clouds.delete(design, id)
  assert_eq(@clouds.point_clouds(design).length(), 0)
}

///|
test "a saved scan with properties, edges and faces opens again" {
  let text = b"ply\nformat ascii 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nproperty float nx\nproperty float ny\nproperty float nz\nproperty int layer\nelement edge 1\nproperty int vertex1\nproperty int vertex2\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n0 0 0 0 0 1 0\n1 0 0 0 0 1 1\n0 1 0 0 0 1 1\n0 1\n3 0 1 2\n"
  let design = empty()
  let c = @clouds.insert(design, text, "normals.ply").cloud
  assert_eq(c.property_names(), ["x", "y", "z", "nx", "ny", "nz", "layer"])
  assert_eq(only(design).complex, c.complex)
  assert_eq(reopened(design)[0].complex, c.complex)
  assert_eq(c.isolated_points(), 0)
  // Changing how it is shown writes no numbers again and keeps them.
  let c = @clouds.edit(design, c.id, color_by="layer", known=[c])
  assert_eq(reopened(design)[0].complex, c.complex)
}

///|
test "a large scan is thinned and centred" {
  let design = empty()
  let text = ply(Array::makei(100, i => "\{i} 1000 \{50 + i % 2}"))
  let made = @clouds.insert(
    design,
    text,
    "line.ply",
    most=10,
    center=true,
    name="Line",
  )
  let c = made.cloud
  assert_eq((c.length(), c.source_points, made.said.length()), (10, 100, 1))
  // The middle of its base at the origin.
  assert_eq(c.bounds(), Some((@values.vec3(-45, 0, 0), @values.vec3(45, 0, 0))))
  // A second one of the same file gets a name of its own.
  assert_eq(@clouds.insert(design, text, "line.ply").cloud.name, "line")
  assert_eq(@clouds.insert(design, text, "line.ply").cloud.name, "line (2)")
  assert_eq(
    said_of(() => @clouds.edit(design, c.id, name=" line (2) ") |> ignore),
    "another point cloud is named `line (2)`",
  )
}

///|
fn layered(n : Int32, layer~ : Bool = true) -> Bytes {
  if layer {
    ply(Array::makei(n, i => "\{i} 0 0 \{i}"), more="property int layer\n")
  } else {
    ply(Array::makei(n, i => "\{i} 0 0"))
  }
}

///|
test "reading the file again keeps how the cloud is shown" {
  let design = empty()
  let id = @clouds.insert(design, layered(3), "scan.ply", unit="m").cloud.id
  let _ = @clouds.edit(
    design,
    id,
    name="Scan",
    point_size=4,
    matrix=moved_100,
    color_by="layer",
    filters=[{ property: "layer", keep: Range(0, 2), }],
  )
  let c = @clouds.reload(design, id, layered(5)).cloud
  assert_eq((c.id, c.name, c.units, c.point_size), (id, "Scan", "m", 4))
  assert_eq((c.color_by, c.color_property), (Property, Some("layer")))
  assert_eq((c.length(), c.filters.length()), (5, 1))
  // In metres and moved, as before: the last point is at 4 m, plus 100 mm.
  assert_eq(c.point(4).x, 4100)
  // What the file no longer has is no longer coloured or filtered by.
  let c = @clouds.reload(design, id, layered(2, layer=false)).cloud
  assert_eq(
    (c.length(), c.color_by, c.color_property, c.filters.length()),
    (2, File, None, 0),
  )
  // A file that can't be read is refused, and the cloud stays as it was.
  assert_eq(
    said_of(() => @clouds.reload(design, id, b"") |> ignore).has_prefix(
      "scan.ply: ",
    ),
    true,
  )
  assert_eq(only(design).points, c.points)
}

///|
test "a filter by values goes when the file stops naming them" {
  let file = (comment : String) => {
    ply(["0 0 0 0", "1 0 0 1"], more="property int layer\n", comment~)
  }
  let named = file("comment layer: 0 first, 1 second\n")
  let design = empty()
  let id = @clouds.insert(design, named, "scan.ply").cloud.id
  let one : Array[@clouds.Filter] = [{ property: "layer", keep: Values([1]), }]
  let c = @clouds.edit(design, id, filters=one)
  assert_eq(floats(c.drawn().dots), [1, 0, 0])
  assert_eq(@clouds.reload(design, id, named).cloud.filters, one)
  assert_eq(@clouds.reload(design, id, file("")).cloud.filters, [])
  let _ = @clouds.edit(design, id, point_size=4)
  inspect(
    said_of(() => @clouds.edit(design, id, filters=one) |> ignore),
    content="`layer` has no named values: filter it with a range",
  )
}

///|
test "a file that grew is read whole and a thinned cloud stays thinned" {
  let design = empty()
  let whole = @clouds.insert(design, layered(4), "whole.ply").cloud
  // One point in ten is the fewest that fit in 11: ten points, under the limit.
  let thin = @clouds.insert(design, layered(100), "thin.ply", most=11).cloud
  assert_eq((thin.length(), thin.source_points), (10, 100))
  assert_eq(@clouds.reload(design, whole.id, layered(100)).cloud.length(), 100)
  // The same file reads as the very same points.
  assert_eq(
    @clouds.reload(design, thin.id, layered(100)).cloud.points,
    thin.points,
  )
  let c = @clouds.reload(design, thin.id, layered(500)).cloud
  assert_eq((c.length(), c.source_points), (11, 500))
}

///|
test "a scan with Y up is stood up and turned back" {
  let phone = ply(["1 2 3", "4 10 -6"])
  let design = empty()
  let c = @clouds.insert(design, phone, "phone.ply", up=Y).cloud
  let id = c.id
  assert_eq(c.bounds(), Some((@values.vec3(1, -3, 2), @values.vec3(4, 6, 10))))
  assert_eq(c.point(1), @values.vec3(4, 6, 10))
  // The turn is in the cloud's own placement, which is kept through it.
  let c = @clouds.edit(design, id, matrix=moved_100)
  assert_eq(c.point(0), @values.vec3(101, -3, 2))
  let c = @clouds.edit(design, id, up=Z)
  assert_eq(c.point(0), @values.vec3(101, 2, 3))
  assert_eq(c.point(1), @values.vec3(104, 10, -6))
  let c = @clouds.edit(design, id, up=Y, unit="cm")
  assert_eq(c.point(1), @values.vec3(140, 60, 100))
  // Read again, the points are stood up again.
  let again = @clouds.reload(design, id, phone).cloud
  assert_eq((again.points, again.origin, again.up), (c.points, c.origin, Y))
  assert_eq(reopened(design)[0].up, Y)
  // Centred after the turn.
  let c = @clouds.insert(design, phone, "phone.ply", up=Y, center=true).cloud
  assert_eq(
    c.bounds(),
    Some((@values.vec3(-1.5, -4.5, 0), @values.vec3(1.5, 4.5, 8))),
  )
}

///|
test "what can't be is refused in words and changes nothing" {
  let design = empty()
  let two = ply(["0 0 0", "1 1 1"])
  let red : @clouds.Color = { r: 2, g: 0, b: 0, }
  let insert = (f : () -> @clouds.Read raise) => said_of(() => f() |> ignore)
  json_inspect(
    [
      insert(() => @clouds.insert(design, two, "a.stl")),
      insert(() => @clouds.insert(design, two, "a.ply", unit="parsec")),
      insert(() => @clouds.insert(design, two, "a.ply", most=0)),
      insert(() => @clouds.insert(design, two, "a.ply", point_size=1.0e9)),
      insert(() => @clouds.insert(design, two, "a.ply", color=Some(red))),
      insert(() => @clouds.insert(design, two, "a.ply", color_by="rainbow")),
      insert(() => {
        @clouds.insert(design, two, "a.ply", color_range=Some((5, 1)))
      }),
      insert(() => {
        @clouds.insert(design, two, "a.ply", color_range=Some((0, 1.0e12)))
      }),
      insert(() => {
        @clouds.insert(design, two, "a.ply", filters=[
          { property: "x", keep: Range(2, 1), },
        ])
      }),
    ],
    content=[
      "a.stl: only PLY, PCD, E57, XYZ, PTS and ASC files (.ply, .pcd, .e57, .xyz, .pts, .asc) can be inserted as point clouds",
      "the units must be one of mm, cm, m, in, ft (not `parsec`)", "the most points kept must be a whole number from 1 to 20000000",
      "the point size must be a number of pixels from 0.5 to 16", "the colour must be red, green and blue with each from 0 to 1",
      "the point cloud has no property `rainbow` (it has x, y, z)", "the range of the colours must be two numbers, lowest first",
      "the range of the colours must be two numbers, lowest first", "there may be at most 8 filters, each with a range, lowest first, or at most 256 values",
    ],
  )
  assert_eq(@clouds.point_clouds(design).length(), 0)
  let id = @clouds.insert(design, two, "a.ply").cloud.id
  let far = @clouds.insert(design, ply(["2e6 0 0", "2e6 1 0"]), "far.ply").cloud
  let edit = (f : () -> @clouds.PointCloud raise) => {
    said_of(() => f() |> ignore)
  }
  json_inspect(
    [
      edit(() => @clouds.edit(design, 999)),
      edit(() => {
        @clouds.edit(design, id, matrix=[2, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0])
      }),
      edit(() => @clouds.edit(design, id, matrix="x")),
      edit(() => @clouds.edit(design, id, unit="km")),
      edit(() => @clouds.edit(design, id, point_size=-1)),
      edit(() => @clouds.edit(design, far.id, unit="m")),
      said_of(() => @clouds.delete(design, 999)),
    ],
    content=[
      "no point cloud `999`", "matrix is not rigid: it scales or shears", "matrix must be 12 numbers (3x4, row by row) or 16 (4x4), flat or as rows",
      "the units must be one of mm, cm, m, in, ft (not `km`)", "the point size must be a number of pixels from 0.5 to 16",
      "point cloud `far`: its origin is out of range", "no point cloud `999`",
    ],
  )
  let list = @clouds.point_clouds(design)
  assert_eq(list.length(), 2)
  assert_eq((list[1].points, list[1].units), (far.points, "mm"))
}

///|
test "how far a scan is from a body" {
  // A block 20 × 20 × 10 from the origin.
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":2,\"params\":[],\"features\":[{\"id\":1,\"name\":\"Box1\",\"suppressed\":false,\"type\":\"box\",\"body_names\":[\"Box\"],\"corner\":[0,0,0],\"length\":\"20\",\"width\":\"20\",\"height\":\"10\",\"operation\":\"new_body\"}]}",
  )
  let model = @build.Model::of(design)
  let c = @clouds.insert(design, ply(["5 5 0", "5 5 0.25"]), "scan.ply").cloud
  // Lifted 12 mm, the points are 2 and 2.25 mm above the top.
  let c = @clouds.edit(design, c.id, matrix=[
    1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 12,
  ])
  let r = c.deviation(model, "Box")
  assert_eq(r.max_abs, Some(2.25))
  assert_eq(r.mean_signed, Some(2.125))
  assert_eq((r.outside, r.inside), (Some(2), Some(0)))
  inspect(
    said_of(() => c.deviation(model, "Lid") |> ignore),
    content="no body `Lid`",
  )
}

///|
test "a line of sight picks a point where it now is" {
  let design = empty()
  let phone = ply(["1 2 3", "4 10 -6", "4 9.8 -20"])
  let c = @clouds.insert(design, phone, "phone.ply", up=Y).cloud
  let down = (c : @clouds.PointCloud, x : Double, y : Double) => {
    c
    .pick(@values.vec3(x, y, 50), @values.vec3(0, 0, -2), radius=0.5)
    .map(p => (p.index, p.point, p.depth))
  }
  assert_eq(down(c, 4, 6), Some((1, @values.vec3(4, 6, 10), 40)))
  let c = @clouds.edit(design, c.id, matrix=moved_100, up=Z)
  assert_eq(down(c, 104, 10), Some((1, @values.vec3(104, 10, -6), 56)))
  assert_eq(down(c, 104, 6), None)
  // One behind isn't taken, though it is nearer to the line; one that a filter hides isn't either.
  assert_eq(down(c, 104, 9.8).map(p => p.0), Some(1))
  let c = @clouds.edit(design, c.id, filters=[
    { property: "z", keep: Range(-99, -10), },
  ])
  assert_eq(down(c, 104, 9.8).map(p => p.0), Some(2))
}

///|
test "a cloud in the text of a plain design can be changed" {
  // One point at 1, 2, 3 in single precision.
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":2,\"params\":[],\"features\":[],\"point_clouds\":[{\"id\":1,\"name\":\"scan\",\"file\":\"s.ply\",\"origin\":[10,0,0],\"points\":\"AACAPwAAAEAAAEBA\",\"source_points\":1,\"units\":\"mm\"}]}",
  )
  let _ = @clouds.edit(design, 1, name="new")
  let again = @design.Design::open(design.save())
  guard! @clouds.point_clouds(again) is [c]
  assert_eq((c.name, c.point(0)), ("new", @values.vec3(11, 2, 3)))
}
