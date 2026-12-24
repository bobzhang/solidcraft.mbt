// The original's tests of `merged_topology`, on bodies made by this module's own builders:
// from crates/kernel-solidcore/src/{tests,mesh_memo_tests,measure,boundary_network}.rs. Where
// a test there also checks volumes, picks or meshes, only its counts are here.

///|
const PI : Double = 3.141592653589793

///|
using @values {vec3}

///|
fn cut(a : @brep.Brep, b : @brep.Brep) -> @brep.Brep raise {
  guard! @boolean.boolean(a, b, Difference).body is Some(body)
  body
}

///|
fn joined(a : @brep.Brep, b : @brep.Brep) -> @brep.Brep raise {
  guard! @boolean.boolean(a, b, Union).body is Some(body)
  body
}

///|
fn box(a : Vec3, b : Vec3) -> @brep.Brep raise {
  @primitives.make_box(a, b - a).brep
}

///|
fn cylinder(
  base : Vec3,
  axis : Vec3,
  radius : Double,
  height : Double,
) -> @brep.Brep raise {
  @primitives.make_cylinder(base, axis, radius, height).brep
}

///|
fn counted(b : @brep.Brep) -> (Int32, Int32, Int32) raise {
  let c = merged(b)
  assert_eq(c.planes + c.cylinders + c.cones + c.spheres + c.others, c.faces)
  (c.faces, c.edges, c.vertices)
}

///|
let xy : @values.Plane = {
  origin: @values.vec3_zero,
  x: @values.vec3_x,
  y: @values.vec3_y,
}

///|
fn polygon(points : Array[@values.Vec2]) -> @values.Region2 {
  let n = points.length()
  let segs = Array::makei(n, i => {
    @values.Seg2::Line(a=points[i], b=points[(i + 1) % n])
  })
  { outer: { segs, }, holes: [], }
}

///|
test "box_extrude_measures" {
  let b = @extrude.extrude_region(
      xy,
      polygon([
        { x: 0.0, y: 0.0, },
        { x: 40.0, y: 0.0, },
        { x: 40.0, y: 30.0, },
        { x: 0.0, y: 30.0, },
      ]),
      0.0,
      20.0,
    ).brep
  assert_eq(both(b), "6 12 8 -> 6 12 8, 6 0 0 0 0")
}

///|
/// Two closed circles and the side's seam; a vertex on each circle.
test "cylinder_measures_match_analytic" {
  let disc : @values.Region2 = {
    outer: {
      segs: [
        Arc(center={ x: 0.0, y: 0.0, }, radius=15.0, start=0.0, sweep=2.0 * PI),
      ],
    },
    holes: [],
  }
  let b = @extrude.extrude_region(xy, disc, 0.0, 50.0).brep
  assert_eq(shown(merged(b)), "3 3 2, 2 1 0 0 0")
}

///|
/// One spherical face, closed along its seam from pole to pole; then a ball cut out of the top
/// face of a slab: the box's 6 faces and the sphere's; its 12 edges, the rim circle and the
/// sphere's seam down to its pole; its 8 corners, the rim's vertex and the pole.
test "sphere_booleans" {
  let ball = @primitives.make_sphere(@values.vec3_zero, 15.0).brep
  let c = merged(ball)
  assert_eq((c.faces, c.edges), (1, 1))
  let slab = box(vec3(-25.0, -25.0, -20.0), vec3(25.0, 25.0, 0.0))
  assert_eq(counted(cut(slab, ball)), (7, 14, 10))
}

///|
let two_axes : Array[Vec3] = [
  @values.vec3_z,
  { x: -2.0 / 7.0, y: 3.0 / 7.0, z: 6.0 / 7.0, },
]

///|
/// Two caps and the wall, two rim edges and the seam, one vertex per rim.
test "cylinder_end_at_finds_both_ends_without_tessellating" {
  for axis in two_axes {
    let body = cylinder(vec3(1.0, 2.0, 3.0), axis, 2.0, 5.0)
    assert_eq(counted(body), (3, 3, 2))
    assert_eq(body.shells.length(), 1)
  }
}

///|
/// Two caps and two walls, each wall with two closed rims and one seam.
test "cylinder_face_preserves_the_frame_and_side_of_square_rims" {
  let base = vec3(1.0, 2.0, 3.0)
  for axis in two_axes {
    let shaft = cylinder(base, axis, 4.0, 5.0)
    let drill = cylinder(base - axis, axis, 1.0, 7.0)
    let tube = cut(shaft, drill)
    assert_eq(counted(tube), (4, 6, 4))
    assert_eq(tube.shells.length(), 1)
  }
}

///|
test "face_list_measures_an_eccentric_bore_without_tessellating" {
  let stock = cylinder(@values.vec3_zero, @values.vec3_z, 10.0, 5.0)
  let tool = cylinder(vec3(3.0, 0.0, -1.0), @values.vec3_z, 2.0, 7.0)
  assert_eq(counted(cut(stock, tool)), (4, 6, 4))
}

///|
test "through_cut_preserves_a_larger_blind_pocket" {
  let plate = box(vec3(-30.0, -28.0, 0.0), vec3(60.0, 22.0, 8.0))
  let pocket = cylinder(@values.vec3_zero, @values.vec3_z, 11.0, 6.0)
  let through = cylinder(vec3(0.0, 0.0, -1.0), @values.vec3_z, 9.5, 10.0)
  assert_eq(merged(cut(cut(plate, pocket), through)).faces, 9)
  assert_eq(merged(cut(cut(plate, through), pocket)).faces, 9)
}

///|
/// Holes at ±15 and ±25 touch along a line; ±30 overlaps ±25. A tangent line contact does not
/// split a face, so there are 6 planes and 6 hole walls.
test "tangent_holes_pinch_alike" {
  let mut b = box(vec3(-50.0, -20.0, 0.0), vec3(50.0, 20.0, 5.0))
  for x in [15.0, 25.0, 30.0, -15.0, -25.0, -30.0] {
    b = cut(b, cylinder(vec3(x, 0.0, -1.0), @values.vec3_z, 5.0, 7.0))
  }
  let c = merged(b)
  assert_eq((c.faces, c.planes, c.cylinders), (12, 6, 6))
}

///|
/// Two equal cylinders on one axis, overlapping: one longer cylinder.
test "overlapping_holes_and_mirror_joins" {
  let a = cylinder(@values.vec3_zero, @values.vec3_z, 10.0, 30.0)
  let b = cylinder(vec3(0.0, 0.0, 20.0), @values.vec3_z, 10.0, 30.0)
  assert_eq(merged(joined(a, b)).faces, 3)
}

///|
/// A quarter turn of a rectangle with an edge on the axis: no zero-area face along the axis.
test "partial_revolve_on_the_axis" {
  let profile = polygon([
    { x: 0.0, y: 0.0, },
    { x: 20.0, y: 0.0, },
    { x: 20.0, y: 7.5, },
    { x: 0.0, y: 7.5, },
  ])
  let plane = { ..xy, y: @values.vec3_z, }
  let pie = @primitives.revolve_region(
      plane,
      profile,
      { x: 0.0, y: 0.0, },
      { x: 0.0, y: 1.0, },
      PI / 2.0,
    ).brep
  assert_eq(merged(pie).faces, 5)
}

///|
/// A 0.05 mm cube on a 60000 × 40000 × 25000 mm block, and on a 60 mm one: small features keep
/// their faces, edges and vertices however large the part is.
test "small_features_on_large_parts_keep_their_merged_topology_counts" {
  let sizes = [
    (60000.0, 40000.0, 25000.0, 30000.0, 20000.0),
    (60.0, 40.0, 25.0, 30.0, 20.0),
  ]
  for size in sizes {
    let (len, wid, ht, x, y) = size
    let base = box(@values.vec3_zero, vec3(len, wid, ht))
    let boss = box(vec3(x, y, ht), vec3(x + 0.05, y + 0.05, ht + 0.05))
    assert_eq(both(joined(base, boss)), "11 24 16 -> 11 24 16, 11 0 0 0 0")
  }
  // A 30 mm square narrowing to a 0.00004 mm one 20 mm above it.
  let ring = (a : Double, b : Double, z : Double) => {
    [vec3(a, a, z), vec3(b, a, z), vec3(b, b, z), vec3(a, b, z)]
  }
  let frustum = polyhedron(
    [..ring(0.0, 30.0, 0.0), ..ring(14.99998, 15.00002, 20.0)],
    [
      [3, 2, 1, 0],
      [4, 5, 6, 7],
      [0, 1, 5, 4],
      [1, 2, 6, 5],
      [2, 3, 7, 6],
      [3, 0, 4, 7],
    ],
  )
  assert_eq(both(frustum), "6 12 8 -> 6 12 8, 6 0 0 0 0")
}

///|
/// A body of 5000 faces counts right.
test "measure_of_a_body_with_many_faces" {
  let n = 5000
  let points = Array::makei(n, i => {
    let a = TAU * i.to_double() / n.to_double()
    @values.Vec2::{ x: 20.0 * @det.cos(a), y: 20.0 * @det.sin(a), }
  })
  let b = @extrude.extrude_region(xy, polygon(points), 0.0, 10.0).brep
  assert_eq(counted(b), (n + 2, 3 * n, 2 * n))
}

///|
test "round_every_edge_of_a_box" {
  let b = box(@values.vec3_zero, vec3(40.0, 30.0, 20.0))
  let middles = b.edges.map(edge_middle)
  let f = @dress.fillet(b, @dress.EdgePicks::at(middles), 3.0).body
  assert_eq(shown(merged(f)), "26 48 24, 6 12 0 8 0")
}

///|
/// A half cylinder of two quarter walls of one circle is one face to the user, its two pieces
/// split only by a seam. (The original's test counts the faces only. A free edge separates its
/// face from itself, so by the same rules all round the sheet is one closed edge.)
test "a_rim_cut_by_a_seam_is_taken_whole_from_a_pick_on_one_piece" {
  let wall = quarter_walls()
  assert_eq(both(wall), "2 7 6 -> 1 1 1, 0 1 0 0 0")
}

///|
/// The sheet of radius 300 and height 200 over two quarter turns, as stitching leaves it.
fn quarter_walls() -> @brep.Brep {
  let frame = (z : Double) => @brep.Frame::{
    origin: vec3(0.0, 0.0, z),
    x_axis: @values.vec3_x,
    y_axis: @values.vec3_y,
  }
  let at = (k : Int32, z : Double) => {
    let a = 0.5 * PI * k.to_double()
    vec3(300.0 * @det.cos(a), 300.0 * @det.sin(a), z)
  }
  // Vertices 0 1 2 round the bottom, 3 4 5 round the top.
  let points = [
    at(0, 0.0),
    at(1, 0.0),
    at(2, 0.0),
    at(0, 200.0),
    at(1, 200.0),
    at(2, 200.0),
  ]
  let arc = (k : Int32, z : Double) => {
    let a = 0.5 * PI * k.to_double()
    (
      @brep.Curve::Circle(frame=frame(z), radius=300.0),
      (a, a + 0.5 * PI),
      if z > 0.0 {
        (k + 3, k + 4)
      } else {
        (k, k + 1)
      },
    )
  }
  let rise = (k : Int32) => {
    (
      @brep.Curve::Line(start=points[k], end=points[k + 3]),
      (0.0, 1.0),
      (k, k + 3),
    )
  }
  let edges = [
    arc(0, 0.0),
    arc(1, 0.0),
    arc(0, 200.0),
    arc(1, 200.0),
    rise(0),
    rise(1),
    rise(2),
  ]
  let loops = [
    [(0, true), (5, true), (2, false), (4, false)],
    [(1, true), (6, true), (3, false), (5, false)],
  ]
  let surface : @brep.Surface = Cylinder(frame=frame(0.0), radius=300.0)
  body(points, edges, loops.map(l => (surface, [l])))
}

///|
/// A record of the given points, edges (curve, interval and ends) and faces (surface and
/// loops of edges, each with its direction). The pcurves are empty: a count reads them only
/// of a face whose corners span no area.
fn body(
  points : Array[Vec3],
  edges : Array[(@brep.Curve, (Double, Double), (Int32, Int32))],
  faces : Array[(@brep.Surface, Array[Array[(Int32, Bool)]])],
) -> @brep.Brep {
  let uses : Array[Array[@brep.EdgeUseRef]] = edges.map(_ => [])
  for f, face in faces {
    for l, lp in face.1 {
      for k, u in lp {
        uses[u.0].push({ face: f, loop_: l, position: k, upper: u.1, })
      }
    }
  }
  {
    version: @brep.VERSION,
    tolerance: 2.0e-5,
    regions: [{ shells: [0], void_: true, }, { shells: [0], void_: false, }],
    shells: [
      Faces(
        faces=Array::makei(faces.length(), i => { face: i, forward: true, }),
        wires=[],
      ),
    ],
    faces: faces.map(f => {
      surface: f.0,
      nurbs: None,
      domain: ((0.0, 1.0), (0.0, 1.0)),
      loops: f.1.map(lp => {
        @brep.Loop::Edges(
          edges=lp.map(u => {
            edge: u.0,
            forward: u.1,
            pcurve: Spline(knots=[], points=[]),
          }),
        )
      }),
    }),
    edges: edges.mapi((i, e) => {
      curve: e.0,
      nurbs: None,
      interval: e.1,
      vertices: e.2,
      tolerance: 2.0e-5,
      uses: uses[i],
    }),
    vertices: points.map(p => { point: p, tolerance: 2.0e-5, }),
  }
}

///|
/// The solid of flat faces with the given corners, each counter-clockwise from outside.
fn polyhedron(points : Array[Vec3], faces : Array[Array[Int32]]) -> @brep.Brep {
  let edges : Array[(@brep.Curve, (Double, Double), (Int32, Int32))] = []
  let made = faces.map(f => {
    let lp = f.mapi((i, a) => {
      let b = f[(i + 1) % f.length()]
      for k, e in edges {
        if e.2 == (b, a) {
          return (k, false)
        }
        if e.2 == (a, b) {
          return (k, true)
        }
      }
      edges.push((Line(start=points[a], end=points[b]), (0.0, 1.0), (a, b)))
      (edges.length() - 1, true)
    })
    let surface : @brep.Surface = PlaneThrough(
      origin=points[f[0]],
      u_point=points[f[1]],
      v_point=points[f[2]],
    )
    (surface, [lp])
  })
  body(points, edges, made)
}

///|
/// A box whose top is held in two halves, split across the middle: `x` where.
fn halved(x : Double) -> @brep.Brep {
  let points = [
    vec3(0.0, 0.0, 0.0),
    vec3(4.0, 0.0, 0.0),
    vec3(4.0, 2.0, 0.0),
    vec3(0.0, 2.0, 0.0),
    vec3(0.0, 0.0, 1.0),
    vec3(4.0, 0.0, 1.0),
    vec3(4.0, 2.0, 1.0),
    vec3(0.0, 2.0, 1.0),
    vec3(x, 0.0, 1.0),
    vec3(x, 2.0, 1.0),
  ]
  polyhedron(points, [
    [3, 2, 1, 0],
    [4, 8, 9, 7],
    [8, 5, 6, 9],
    [0, 1, 5, 8, 4],
    [1, 2, 6, 5],
    [2, 3, 7, 9, 6],
    [3, 0, 4, 7],
  ])
}

///|
test "a flat face in two pieces is one, unless it was split on purpose" {
  let b = halved(1.5)
  assert_eq(both(b), "7 15 10 -> 6 12 8, 6 0 0 0 0")
  let line = [vec3(1.5, 0.0, 1.0), vec3(1.5, 2.0, 1.0)]
  assert_eq(shown(merged(b, keep=[line])), "7 15 10, 7 0 0 0 0")
  // A line somewhere else keeps nothing apart.
  let other = line.map(p => p + @values.vec3_x)
  assert_eq(shown(merged(b, keep=[other])), "6 12 8, 6 0 0 0 0")
  // The split runs along two lines, end to end.
  let mid = vec3(1.5, 1.0, 1.0)
  assert_eq(merged(b, keep=[[line[0], mid], [mid, line[1]]]).faces, 7)
  assert_eq(merged(b, keep=[[line[0], mid]]).faces, 6)
}

///|
test "a face of no area doesn't count" {
  // Between two edges that lie on each other, along x from 0 to 1.
  let sliver = (height : Double) => {
    let b = polyhedron(
      [vec3(0.0, 0.0, 0.0), vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0)],
      [[0, 1, 2]],
    )
    let line = (from : Double, to : Double) => {
      @brep.Curve2::Spline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], points=[
        { x: from, y: 0.0, },
        { x: 0.5, y: height, },
        { x: to, y: 0.0, },
      ])
    }
    let flat : @brep.Curve2 = Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[
      { x: 0.0, y: 0.0, },
      { x: 1.0, y: 0.0, },
    ])
    let face : @brep.Face = {
      surface: Plane(
        origin=@values.vec3_zero,
        u_axis=@values.vec3_x,
        v_axis=@values.vec3_y,
      ),
      nurbs: None,
      domain: ((0.0, 1.0), (0.0, 1.0)),
      loops: [
        Edges(edges=[
          { edge: 0, forward: true, pcurve: flat, },
          { edge: 1, forward: true, pcurve: line(1.0, 0.0), },
        ]),
      ],
    }
    { ..b, faces: [face], }
  }
  assert_eq(merged(sliver(0.0)).faces, 0)
  assert_eq(merged(sliver(1.0)).faces, 1)
  // (two thirds of the control point's height, times the width)
  assert_true((face_area(sliver(0.3).faces[0]) - 0.1).abs() < 1.0e-12)
}

///|
test "a record that points past its lists is refused" {
  let b = halved(1.0)
  let bad = [
    { ..b, vertices: b.vertices[:9].to_owned(), },
    { ..b, faces: b.faces[:6].to_owned(), },
    { ..b, edges: b.edges[:14].to_owned(), },
  ]
  for b in bad {
    try merged(b) catch {
      Malformed(_) => ()
    } noraise {
      c => fail("counted \{shown(c)}")
    }
  }
}
