// The original's tests of the record: solidcore/crates/cad-values/src/brep/tests.rs, and
// those of curve2.rs. Fixtures are built by hand: planar faces with placeholder pcurves,
// which validation reads structurally.

///|
fn p3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  { x, y, z, }
}

///|
fn segment2(a : Double, b : Double) -> Curve2 {
  Spline(knots=[a, a, b, b], points=[{ x: a, y: 0, }, { x: b, y: 1, }])
}

///|
fn a_frame() -> Frame {
  { origin: p3(1, 2, 3), x_axis: p3(1, 0, 0), y_axis: p3(0, 1, 0), }
}

///|
/// What a check says, or nothing when it passes.
fn refusal(check : () -> Unit raise Invalid) -> String? {
  try {
    check()
    None
  } catch {
    Invalid(why) => Some(why)
  }
}

///|
/// Every edge's uses as the canonical walk meets them (faces are all forward here).
fn list_uses(b : Brep) -> Unit {
  for e in b.edges {
    e.uses.clear()
  }
  for fi, f in b.faces {
    for li, l in f.loops {
      if l is Edges(edges~) {
        for p, u in edges {
          if b.edges.get(u.edge) is Some(e) {
            e.uses.push({ face: fi, loop_: li, position: p, upper: !u.forward, })
          }
        }
      }
    }
  }
}

///|
/// Planar faces, one per vertex cycle, grouped into shells; edges and vertices numbered in
/// canonical order as the cycles first meet them.
fn faceted(
  points : Array[@values.Vec3],
  shells : Array[Array[Array[Int32]]],
  regions : Array[Region],
) -> Brep {
  let b : Brep = {
    version: VERSION,
    tolerance: 1.0e-7,
    regions,
    shells: [],
    faces: [],
    edges: [],
    vertices: [],
  }
  let vertex_of : Map[Int32, Int32] = Map([])
  let vertex = (p : Int32) => {
    vertex_of.get_or_init(p, () => {
      b.vertices.push({ point: points[p], tolerance: 1.0e-7, })
      b.vertices.length() - 1
    })
  }
  let by_pair : Map[(Int32, Int32), Int32] = Map([])
  for cycles in shells {
    let uses : Array[OrientedFace] = []
    for cycle in cycles {
      let loop_ : Array[OrientedEdge] = []
      for k, a in cycle {
        let z = cycle[(k + 1) % cycle.length()]
        let (edge, forward) = match by_pair.get((z, a)) {
          Some(e) => (e, false)
          None => {
            let start = vertex(a)
            let end = vertex(z)
            b.edges.push({
              nurbs: None,
              curve: Line(start=points[a], end=points[z]),
              interval: (0, 1),
              vertices: (start, end),
              tolerance: 1.0e-7,
              uses: [],
            })
            by_pair[(a, z)] = b.edges.length() - 1
            (b.edges.length() - 1, true)
          }
        }
        loop_.push({ edge, forward, pcurve: segment2(0, 1), })
      }
      uses.push({ face: b.faces.length(), forward: true, })
      // The plane through the cycle's first three points.
      let o = points[cycle[0]]
      b.faces.push({
        nurbs: None,
        surface: Plane(
          origin=o,
          u_axis=points[cycle[1]] - o,
          v_axis=points[cycle[2]] - o,
        ),
        domain: ((-10, 10), (-10, 10)),
        loops: [Edges(edges=loop_)],
      })
    }
    b.shells.push(Faces(faces=uses, wires=[]))
  }
  list_uses(b)
  b
}

///|
fn infinite(shells : Array[Int32]) -> Region {
  { shells, void_: false, }
}

///|
fn square() -> Array[@values.Vec3] {
  [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 1, 0)]
}

///|
fn sheet() -> Brep {
  faceted(square(), [[[0, 1, 2, 3]]], [infinite([0])])
}

///|
fn tetra_points() -> Array[@values.Vec3] {
  [p3(0, 0, 0), p3(1, 0, 0), p3(0, 1, 0), p3(0, 0, 1)]
}

///|
fn tetra_faces() -> Array[Array[Int32]] {
  [[0, 2, 1], [0, 1, 3], [1, 2, 3], [0, 3, 2]]
}

///|
fn tetra() -> Brep {
  faceted(tetra_points(), [tetra_faces()], [
    infinite([0]),
    { shells: [0], void_: false, },
  ])
}

///|
/// A tetrahedron with a tetrahedral void inside it.
fn hollow() -> Brep {
  let points = tetra_points()
  for p in tetra_points() {
    points.push(p3(0.2 + 0.1 * p.x, 0.2 + 0.1 * p.y, 0.2 + 0.1 * p.z))
  }
  let inner = tetra_faces().map(c => [c[2] + 4, c[1] + 4, c[0] + 4])
  faceted(points, [tetra_faces(), inner], [
    infinite([0]),
    { shells: [0, 1], void_: false, },
    { shells: [1], void_: true, },
  ])
}

///|
/// The sheet with a vertex loop inside it, a wire shell and a vertex shell beside it.
fn sheet_with_lower_forms() -> Brep {
  let b = sheet()
  let n = b.vertices.length()
  // Vertex order: edge vertices first, then the vertex loop's, then the shell's.
  for point in [p3(2, 0, 0), p3(3, 0, 0), p3(0.5, 0.5, 0), p3(5, 5, 5)] {
    b.vertices.push({ point, tolerance: 1.0e-7, })
  }
  b.edges.push({
    nurbs: None,
    curve: Line(start=p3(2, 0, 0), end=p3(3, 0, 0)),
    interval: (0, 1),
    vertices: (n, n + 1),
    tolerance: 1.0e-7,
    uses: [],
  })
  b.faces[0].loops.push(Vertex(vertex=n + 2))
  b.shells.push(Wire(edges=[4]))
  b.shells.push(Vertex(vertex=n + 3))
  b.regions[0].shells.append([1, 2])
  b
}

///|
fn loop_edges(b : Brep) -> Array[OrientedEdge] {
  match b.faces[0].loops[0] {
    Edges(edges~) => edges
    Vertex(..) => []
  }
}

///|
fn shell_faces(b : Brep) -> Array[OrientedFace] {
  match b.shells[0] {
    Faces(faces~, ..) => faces
    _ => []
  }
}

///|
/// The body again from the text it is written as.
fn reread(b : Brep) -> Brep raise {
  Brep::parse(b.to_json().stringify())
}

///|
test "every structure validates and round trips" {
  for
    body in [
      ("sheet", sheet()),
      ("closed", tetra()),
      ("void", hollow()),
      ("lower forms", sheet_with_lower_forms()),
    ] {
    let (name, body) = body
    assert_eq(refusal(() => body.validate()), None, msg=name)
    assert_eq(reread(body), body, msg=name)
  }
}

///|
/// One defect each; every one is refused.
test "one defect fixtures are refused" {
  let cases : Array[(String, String, Brep)] = []
  let add = (name : String, expected : String, b : Brep) => {
    cases.push((name, expected, b))
  }
  add("version", "unsupported version", { ..sheet(), version: 3, })
  add("tolerance", "tolerance", { ..sheet(), tolerance: 0.0 / 0.0, })
  let b = sheet()
  b.vertices[0] = { ..b.vertices[0], tolerance: 0, }
  add("vertex tolerance", "tolerance", b)
  let b = sheet()
  b.vertices[0] = { ..b.vertices[0], point: p3(1.0 / 0.0, 0, 0), }
  add("coordinate", "non-finite or excessive coordinate", b)
  // -1 is how `u32::MAX` is held.
  let b = sheet()
  loop_edges(b)[0] = { ..loop_edges(b)[0], edge: -1, }
  add("edge reference", "edge reference", b)
  let b = sheet()
  b.edges[0] = { ..b.edges[0], vertices: (-1, 1), }
  add("edge vertices", "edge vertices", b)
  let b = sheet()
  let edges = loop_edges(b)
  let second = edges[1]
  edges[1] = edges[2]
  edges[2] = second
  list_uses(b)
  add("disconnected loop", "disconnected loop", b)
  let b = sheet()
  loop_edges(b)[1] = { ..loop_edges(b)[1], forward: false, }
  list_uses(b)
  add("reversed use", "disconnected loop", b)
  let b = sheet_with_lower_forms()
  b.faces[0].loops.rev_in_place()
  add("outer vertex loop", "outer loop is not an edge loop", b)
  let b = tetra()
  b.edges[0].uses.pop() |> ignore
  add("missing use", "edge uses do not list the edge's uses", b)
  let b = tetra()
  b.edges[0].uses[1] = b.edges[0].uses[0]
  add("repeated use", "edge use listed twice or not a use of the edge", b)
  let b = tetra()
  b.edges[0].uses.rev_in_place()
  add("primary not first", "edge's primary use is not its first", b)
  let b = tetra()
  let u = b.edges[0].uses[1]
  b.edges[0].uses[1] = { ..u, upper: !u.upper, }
  add("upper", "edge use listed twice or not a use of the edge", b)
  let b = sheet_with_lower_forms()
  b.edges[4].uses.push(b.edges[0].uses[0])
  add("wire edge with uses", "wire edge with face uses", b)
  let b = sheet()
  b.edges[0] = {
    ..b.edges[0],
    curve: Spline(knots=[0, 0, 1, 1], points=[square()[0], square()[1]]),
    interval: (0, 1.5),
  }
  add(
    "edge interval outside a spline", "parameter interval outside the natural domain",
    b,
  )
  let b = sheet()
  b.edges[0] = { ..b.edges[0], interval: (1, 1), }
  add("empty edge interval", "empty parameter interval", b)
  let b = sheet()
  b.faces[0] = {
    ..b.faces[0],
    surface: Spline(u_knots=[0, 0, 1, 1], v_knots=[0, 0, 1, 1], points=[
      [p3(0, 0, 0), p3(0, 1, 0)],
      [p3(1, 0, 0), p3(1, 1, 0)],
    ]),
  }
  add(
    "face domain outside a spline surface", "parameter interval outside the natural domain",
    b,
  )
  let b = sheet()
  let first = b.edges[0]
  b.edges[0] = b.edges[1]
  b.edges[1] = first
  for i, u in loop_edges(b) {
    loop_edges(b)[i] = { ..u, edge: [1, 0, 2, 3][u.edge], }
  }
  list_uses(b)
  add("edges out of order", "edges out of canonical order", b)
  let b = sheet()
  let first = b.vertices[0]
  b.vertices[0] = b.vertices[1]
  b.vertices[1] = first
  for i, e in b.edges {
    let swap = [1, 0, 2, 3]
    b.edges[i] = { ..e, vertices: (swap[e.vertices.0], swap[e.vertices.1]), }
  }
  add("vertices out of order", "vertices out of canonical order", b)
  let b = tetra()
  let first = shell_faces(b)[0]
  shell_faces(b)[0] = shell_faces(b)[1]
  shell_faces(b)[1] = first
  add("faces out of order", "faces out of canonical order", b)
  let b = sheet()
  b.vertices.push({ point: p3(9, 9, 9), tolerance: 1.0e-7, })
  add("orphan vertex", "vertices out of canonical order", b)
  // The void lists its one shell twice: still within the shell count.
  let b = hollow()
  b.regions[2].shells.push(b.regions[2].shells[0])
  add("shell twice in a region", "shell listed twice in a region", b)
  let b = sheet()
  b.regions[0] = { ..b.regions[0], void_: true, }
  add("void infinite region", "the infinite region is a void", b)
  let b = sheet()
  b.regions.push({ shells: [0], void_: false, })
  add("open outer shell", "an open, wire or vertex shell lies in one region", b)
  let b = tetra()
  b.regions.pop() |> ignore
  add(
    "closed shell in one region", "a closed shell bounds two regions and encloses one",
    b,
  )
  let b = tetra()
  b.regions.push({ shells: [], void_: true, })
  add(
    "bounded region without shells", "bounded region without an outer shell", b,
  )
  let b = hollow()
  b.regions[1].shells.pop() |> ignore
  b.regions.pop() |> ignore
  add("unlisted shell", "a closed shell bounds two regions and encloses one", b)
  let b = tetra()
  shell_faces(b).push({ face: 0, forward: false, })
  shell_faces(b).push({ face: 0, forward: true, })
  add(
    "face used three times", "face used by neither one nor two oriented faces", b,
  )
  let b = tetra()
  shell_faces(b).push({ face: 0, forward: false, })
  add("face twice in one shell", "a face's two sides", b)
  assert_eq(cases.length(), 29)
  for case in cases {
    let (name, expected, body) = case
    assert_eq(refusal(() => body.validate()), Some(expected), msg=name)
  }
}

///|
test "a reversed face is walked backwards" {
  // The sheet seen from below: its first (only) side is reversed, so the canonical walk
  // meets its loop's edges last to first.
  let b = sheet()
  shell_faces(b)[0] = { face: 0, forward: false, }
  assert_true(refusal(() => b.validate()) is Some(_))
  // Renumber the edges (and vertices) in the backward walk's order.
  let edges = loop_edges(b)
  let order = edges.rev().map(u => u.edge)
  let new = Array::make(order.length(), 0)
  for i, e in order {
    new[e] = i
  }
  for i, u in edges {
    edges[i] = { ..u, edge: new[u.edge], }
  }
  let old_edges = b.edges.copy()
  for old, e in old_edges {
    b.edges[new[old]] = e
  }
  let seen = []
  for e in b.edges {
    for v in [e.vertices.0, e.vertices.1] {
      if !seen.contains(v) {
        seen.push(v)
      }
    }
  }
  let old_vertices = b.vertices.copy()
  for i, v in seen {
    b.vertices[i] = old_vertices[v]
  }
  let place = (v : Int32) => seen.search(v).unwrap_or(-1)
  for i, e in b.edges {
    b.edges[i] = {
      ..e,
      vertices: (place(e.vertices.0), place(e.vertices.1)),
      uses: [],
    }
  }
  for p in edges.length()>..0 {
    let u = edges[p]
    b.edges[u.edge].uses.push({
      face: 0,
      loop_: 0,
      position: p,
      upper: !u.forward,
    })
  }
  assert_eq(refusal(() => b.validate()), None)
}

///|
/// A valid record of more than `MAX_ITEMS` items: the sheet with its first edge a polyline
/// of that many points.
fn over_the_item_budget() -> Brep {
  let b = sheet()
  b.edges[0] = {
    ..b.edges[0],
    curve: Polyline(
      points=Array::makei(MAX_ITEMS, i => p3(i.to_double() * 1.0e-6, 0, 0)),
    ),
  }
  b
}

///|
fn collapse(b : Brep) -> Unit {
  if b.edges[0].curve is Polyline(points~) {
    points[1] = points[0]
  }
}

///|
test "the item budget bounds input records and not the kernel's own" {
  let big = over_the_item_budget()
  assert_eq(refusal(() => big.validate()), Some("item budget"))
  assert_eq(refusal(() => big.validate_built()), None)
  // Every other check still holds for a built record.
  collapse(big)
  assert_eq(
    refusal(() => big.validate_built()),
    Some("collapsed polyline segment"),
  )
}

///|
/// A valid record of more than `MAX_SHELLS` shells: one square per shell, side by side.
fn over_the_shell_cap() -> Brep {
  let squares = []
  let shells = []
  for k in 0..<=MAX_SHELLS {
    let x = k.to_double()
    squares.append([p3(x, 0, 0), p3(x + 1, 0, 0), p3(x + 1, 1, 0), p3(x, 1, 0)])
    shells.push([[4 * k, 4 * k + 1, 4 * k + 2, 4 * k + 3]])
  }
  faceted(squares, shells, [infinite(Array::makei(MAX_SHELLS + 1, k => k))])
}

///|
test "the shell cap bounds input records and not the kernel's own" {
  let many = over_the_shell_cap()
  assert_eq(many.shells.length(), MAX_SHELLS + 1)
  assert_eq(refusal(() => many.validate()), Some("shell count"))
  assert_eq(
    try {
      many.validate_file(1)
      ""
    } catch {
      e => e.to_string()
    },
    "portable B-rep: shell count",
  )
  assert_eq(refusal(() => many.validate_built()), None)
  // A record of no shell is refused however it got here.
  let none = { ..sheet(), shells: [], }
  assert_eq(refusal(() => none.validate_built()), Some("shell count"))
}

///|
test "item limit is the floor raised by the file up to the ceiling" {
  assert_eq(ITEM_BYTES, 16)
  assert_eq(ITEM_LIMIT_CEILING, 16_000_000)
  assert_eq(item_limit(0), MAX_ITEMS)
  assert_eq(item_limit(1), MAX_ITEMS)
  let bytes = MAX_ITEMS.to_uint64() * ITEM_BYTES * 2
  assert_eq(item_limit(bytes), MAX_ITEMS * 2)
  assert_eq(item_limit(18446744073709551615UL), ITEM_LIMIT_CEILING)
  // The cap never drops under today's, whatever the file.
  for file_bytes in [0UL, 1, 1 << 20, 1 << 30, 18446744073709551615UL] {
    assert_true(item_limit(file_bytes) >= MAX_ITEMS)
  }
}

///|
test "validate file names the count when the record passes the cap" {
  let big = over_the_item_budget()
  guard! refusal(() => big.validate_file(1)) is Some(message)
  assert_eq(item_limit(1), MAX_ITEMS)
  // 1 region, 1 face, 4 edges and 4 vertices, the edge itself and its points.
  let counted = 1 + 1 + 4 + 4 + 1 + MAX_ITEMS
  assert_eq(
    message,
    "the file is valid but too large: \{counted} items, cap 4000000",
  )
}

///|
test "validate file accepts the record when the file pays for it" {
  let bytes = MAX_ITEMS.to_uint64() * ITEM_BYTES * 2
  let big = over_the_item_budget()
  assert_eq(refusal(() => big.validate_file(bytes)), None)
}

///|
test "validate file reports a collapsed segment ahead of the size" {
  let collapsed = over_the_item_budget()
  collapse(collapsed)
  let bytes = MAX_ITEMS.to_uint64() * ITEM_BYTES * 2
  assert_eq(
    refusal(() => collapsed.validate_file(bytes)),
    Some("collapsed polyline segment"),
  )
}

///|
test "validate file reports a collapsed segment past the cap" {
  // The walk stops at the item cap before it reaches the collapsed segment; the record is
  // not valid, so the error must not say that it is.
  let collapsed = over_the_item_budget()
  collapse(collapsed)
  assert_eq(
    refusal(() => collapsed.validate_file(1)),
    Some("collapsed polyline segment"),
  )
}

///|
test "spline domains weights and nesting are bounded" {
  let budget = Budget::input()
  assert_eq(refusal(() => knots([0, 0, 1, 1], 2, budget)), None)
  for bad in [[0.0, 0, 0, 0], [0.0, 1, 0, 1], [0.0, 0, 1.0 / 0.0, 1]] {
    assert_true(refusal(() => knots(bad, 2, Budget::input())) is Some(_))
  }
  let c : Curve = RationalSpline(knots=[0, 0, 1, 1], homogeneous=[
    { x: 0, y: 0, z: 0, w: 0, },
    { x: 1, y: 0, z: 0, w: 1, },
  ])
  assert_true(refusal(() => curve(c, 0, Budget::input())) is Some(_))
  let line : Curve = Line(start=p3(0, 0, 0), end=p3(1, 1, 1))
  assert_true(
    refusal(() => curve(line, MAX_DEPTH + 1, Budget::input())) is Some(_),
  )
  let full = Budget::input()
  full.used = MAX_ITEMS.to_int64()
  assert_true(refusal(() => full.count(1)) is Some(_))
  let c : Curve = Spline(
    knots=[0, 0, 0, 1, 2, 2, 2],
    points=Array::make(4, p3(0, 0, 0)),
  )
  assert_eq(c.natural(), Range(0, 2))
}

///|
fn a_plane(z : Double) -> Surface {
  Plane(origin=p3(0, 0, z), u_axis=p3(1, 0, 0), v_axis=p3(0, 1, 0))
}

///|
test "exact procedural records are validated and round trip" {
  let leader : Curve = Polyline(points=[p3(0, 0, 0), p3(0, 0, 0), p3(1, 0, 0)])
  let c : Curve = SurfaceIntersection(
    surfaces=(a_plane(0), a_plane(1)),
    leader~,
    tolerance=1.0e-6,
  )
  assert_eq(refusal(() => check_curve(c, Budget::input())), None)
  assert_eq(c.natural(), Range(0, 2))
  assert_eq(Curve::from_json(parse_json(c.to_json().stringify())), c)
  let line : Curve = Line(start=p3(0, 0, 0), end=p3(1, 1, 1))
  let bad : Array[Curve] = [
    SurfaceIntersection(
      surfaces=(a_plane(0), a_plane(1)),
      leader=line,
      tolerance=1.0e-6,
    ),
    SurfaceIntersection(
      surfaces=(a_plane(0), a_plane(1)),
      leader~,
      tolerance=0.0 / 0.0,
    ),
    SurfaceIntersection(
      surfaces=(a_plane(1.0 / 0.0), a_plane(1)),
      leader~,
      tolerance=1.0e-6,
    ),
  ]
  for bad in bad {
    assert_true(refusal(() => check_curve(bad, Budget::input())) is Some(_))
  }
  let identity : Array[@geom.HPoint] = [
    { x: 1, y: 0, z: 0, w: 0, },
    { x: 0, y: 1, z: 0, w: 0, },
    { x: 0, y: 0, z: 1, w: 0, },
    { x: 0, y: 0, z: 0, w: 1, },
  ]
  let s : Surface = PlacedRevolution(
    profile=line,
    origin=p3(0, 0, 0),
    axis=p3(0, 0, 1),
    matrix=identity,
    forward=false,
  )
  assert_eq(refusal(() => check_surface(s, Budget::input())), None)
  assert_eq(Surface::from_json(parse_json(s.to_json().stringify())), s)
  let nan = 0.0 / 0.0
  let bad : Surface = PlacedRevolution(
    profile=line,
    origin=p3(0, 0, 0),
    axis=p3(0, 0, 1),
    matrix=Array::make(4, { x: nan, y: nan, z: nan, w: nan, }),
    forward=true,
  )
  assert_true(refusal(() => check_surface(bad, Budget::input())) is Some(_))
}

///|
test "analytic records are unbounded with independent frames" {
  let f = a_frame()
  for flat in [0.0, 1.0e-13, -1.0e-13, FRAC_PI_2, -FRAC_PI_2] {
    let cone : Surface = Cone(frame=f, radius_at_origin=2, half_angle=flat)
    assert_true(refusal(() => check_surface(cone, Budget::input())) is Some(_))
  }
  let surfaces : Array[Surface] = [
    Cylinder(frame=f, radius=2),
    Cone(frame=f, radius_at_origin=2, half_angle=0.2),
    Cone(frame=f, radius_at_origin=2, half_angle=-0.2),
    Sphere(frame=f, radius=2),
    Torus(frame=f, major_radius=4, minor_radius=1, tube_start=0),
  ]
  for s in surfaces {
    assert_eq(refusal(() => check_surface(s, Budget::input())), None)
    let encoded = s.to_json().stringify()
    assert_eq(Surface::from_json(parse_json(encoded)), s)
    assert_true(
      !encoded.contains("\"angle\"") &&
      !encoded.contains("height") &&
      !encoded.contains("longitude"),
    )
  }
  let curves : Array[Curve] = [
    Circle(frame=f, radius=2),
    Ellipse(frame=f, radii=(2, 3)),
  ]
  for c in curves {
    assert_eq(refusal(() => check_curve(c, Budget::input())), None)
    assert_eq(Curve::from_json(parse_json(c.to_json().stringify())), c)
    assert_eq(c.natural(), Periodic)
    // A periodic edge may start anywhere and run up to one turn.
    assert_eq(
      refusal(() => check_interval((-1, @values.TAU - 1), Periodic)),
      None,
    )
  }
  let bad = { ..f, y_axis: p3(0, 0.0 / 0.0, 0), }
  assert_true(refusal(() => frame(bad, Budget::input())) is Some(_))
  assert_true(refusal(() => check_interval((2, 1), unbounded)) is Some(_))
  assert_true(refusal(() => radius(0.0 / 0.0)) is Some(_))
  let spindle : Surface = Torus(
    frame=f,
    major_radius=1,
    minor_radius=2,
    tube_start=0,
  )
  assert_true(refusal(() => check_surface(spindle, Budget::input())) is Some(_))
}

///|
fn a_form() -> Surface {
  Spline(u_knots=[-10, -10, 10, 10], v_knots=[-10, -10, 10, 10], points=[
    [p3(-10, -10, 0), p3(-10, 10, 0)],
    [p3(10, -10, 0), p3(10, 10, 0)],
  ])
}

///|
/// `sheet()` with its face `surface` on the net `a_form()`.
fn labelled(surface : Surface) -> Brep {
  let b = sheet()
  b.faces[0] = { ..b.faces[0], surface, nurbs: Some(a_form()), }
  b
}

///|
fn without_form(b : Brep) -> Brep {
  { ..b, faces: [{ ..b.faces[0], nurbs: None, }], }
}

///|
test "degenerate cone and torus labels are valid only with their form" {
  let labels : Array[Surface] = [
    Cone(frame=a_frame(), radius_at_origin=2, half_angle=1.0e-13),
    Cone(frame=a_frame(), radius_at_origin=2, half_angle=0),
    Torus(frame=a_frame(), major_radius=1, minor_radius=2, tube_start=0),
    Torus(frame=a_frame(), major_radius=2, minor_radius=2, tube_start=0),
  ]
  for label in labels {
    let b = labelled(label)
    assert_eq(refusal(() => b.validate()), None)
    let bare = without_form(b)
    assert_true(refusal(() => bare.validate()) is Some(_))
    assert_true(refusal(() => check_surface(label, Budget::input())) is Some(_))
  }
}

///|
test "a version 4 record reads exactly as before" {
  let b = Brep::parse(gear_tooth)
  assert_eq(b.version, 4)
  assert_eq(refusal(() => b.validate()), None)
  assert_eq(b.value(), Value::of_json(parse_json(gear_tooth)))
  let current = { ..b, version: VERSION, }
  assert_eq(refusal(() => current.validate()), None)
  assert_eq(VERSION, 5)
  assert_eq(OLDEST_VERSION, 4)
  for version in [3U, 6] {
    let other = { ..b, version, }
    assert_eq(refusal(() => other.validate()), Some("unsupported version"))
  }
}

///|
test "a face stand-in takes half the least stated half tolerance" {
  assert_eq(approximation_tolerance(1.0e-5, 2.0e-3), 5.0e-6)
  assert_eq(approximation_tolerance(1.0e-2, 2.0e-3), 5.0e-4)
  assert_eq(approximation_tolerance(0.0 / 0.0, 2.0e-3), 5.0e-4)
  assert_eq(approximation_tolerance(0.0, 2.0e-3), 5.0e-4)
}

///|
test "pcurves validate and round trip" {
  let line : Curve2 = Spline(knots=[0, 0, 1, 1], points=[
    { x: 0, y: 0, },
    { x: 1, y: 2, },
  ])
  assert_eq(refusal(() => check_curve2(line, Budget::input())), None)
  assert_eq(line.interval(), Some((0, 1)))
  assert_eq(Curve2::from_json(parse_json(line.to_json().stringify())), line)
  let bad : Curve2 = RationalSpline(knots=[0, 0, 1, 1], homogeneous=[
    p3(0, 0, 1),
    p3(1, 2, 0),
  ])
  assert_true(refusal(() => check_curve2(bad, Budget::input())) is Some(_))
  let nan : Curve2 = Spline(knots=[0, 0, 1, 1], points=[
    { x: 0, y: 0.0 / 0.0, },
    { x: 1, y: 2, },
  ])
  assert_true(refusal(() => check_curve2(nan, Budget::input())) is Some(_))
}
