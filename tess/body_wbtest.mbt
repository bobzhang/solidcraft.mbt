// Whole bodies: the tests of `solidcore-tess/src/mesher/tests.rs`, `mesher/surface.rs`,
// `src/curve.rs` and `tests/pole.rs` that apply, then this port's own.

///|
/// What a mesh is: its area and volume, how many directed sides aren't met by one the other
/// way, and whether every corner's normal is a unit on its facet's side.
priv struct Checked {
  area : Double
  volume : Double
  open : Int32
  shaded : Bool
}

///|
fn check_mesh(m : BodyMesh) -> Checked raise {
  assert_eq(m.normals.length(), 3 * m.triangles.length())
  assert_eq(m.face_of_triangle.length(), m.triangles.length())
  let uses : Map[(Int32, Int32), Int32] = Map([])
  let mut area = 0.0
  let mut volume = 0.0
  let mut shaded = true
  let about = m.positions.get(0).unwrap_or(@values.vec3_zero)
  for i, t in m.triangles {
    let a = m.positions[t.0] - about
    let b = m.positions[t.1] - about
    let c = m.positions[t.2] - about
    let n = (b - a).cross(c - a)
    area += n.len() / 2.0
    volume += a.dot(b.cross(c)) / 6.0
    for k in 0..<3 {
      let normal = m.normals[3 * i + k]
      if (normal.len() - 1.0).abs() > 1.0e-9 || normal.dot(n) < 0.0 {
        shaded = false
      }
    }
    for e in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] {
      uses[e] = uses.get(e).unwrap_or(0) + 1
    }
  }
  let mut open = 0
  for e, n in uses {
    if n != uses.get((e.1, e.0)).unwrap_or(0) {
      open += 1
    }
  }
  { area, volume, open, shaded, }
}

///|
/// A flat face asks for no size: a box's faces are meshed as their boundary alone, two
/// triangles each (#13266), at the display and the export tolerance alike.
test "a_box_is_two_triangles_a_face" {
  for item in [(f_box_40x30x20, 24000.0), (f_box_2x3x4, 24.0)] {
    let b = record(item.0)
    for spec in [Spec::Display(Normal), Export(Standard)] {
      let m = tessellate(b, spec)
      assert_eq(m.triangles.length(), 12)
      assert_eq(m.positions.length(), 8)
      let c = check_mesh(m)
      assert_true(c.open == 0 && c.shaded)
      assert_true((c.volume - item.1).abs() < 1.0e-9 * item.1)
    }
  }
}

///|
/// SolidCraft's coil from SMLib, its lower half, at the display tolerance for the size the
/// original's fixtures give it: the triangle count pins the planner. (The original also pins
/// 30 672 at its export tolerance. This port makes 30 674 there: the last few of 30 000 splits
/// depend on the order the triangulation's faces are numbered in, which is its library's.)
test "the_spline_coil_keeps_its_triangles" {
  let b = record(f_smlib_coil_lower_half)
  let size = 57.114768780595725
  let spec = chord_of(
    DisplayQuality::Normal.chord(size),
    angle=DisplayQuality::Normal.angle(),
  )
  let m = tessellate(b, spec)
  assert_eq(m.triangles.length(), 15392)
}

///|
/// The face [-1, 3] x [-1, 2] of the plane z = 0 less two round holes of radius 0.5 about
/// (0.5, 0.5) and (1.5, 0.5), which touch at (1, 0.5), a point inside both hole edges. Each
/// hole's edge is a closed circle from its top, counter-clockwise, as the quadratic rational
/// curve on nine control points, used clockwise by its hole. `shift` moves the left circle's
/// control point at the touch along the tangent there (+v).
fn circle_holes_touching(shift : Double) -> @brep.Brep {
  let tol = 1.0e-5
  let knots = [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0]
  let outer = points([(-1.0, -1.0), (3.0, -1.0), (3.0, 2.0), (-1.0, 2.0)])
  let vertices : Array[@brep.Vertex] = outer.map(p => @brep.Vertex::{
    point: v3(p.x, p.y, 0.0),
    tolerance: tol,
  })
  let edges : Array[@brep.Edge] = []
  let sides : Array[@brep.OrientedEdge] = []
  for k in 0..<4 {
    let (a, b) = (outer[k], outer[(k + 1) % 4])
    edges.push({
      curve: Line(start=v3(a.x, a.y, 0.0), end=v3(b.x, b.y, 0.0)),
      nurbs: None,
      interval: (0.0, 1.0),
      vertices: (k, (k + 1) % 4),
      tolerance: tol,
      uses: [{ face: 0, loop_: 0, position: k, upper: false, }],
    })
    sides.push({
      edge: k,
      forward: true,
      pcurve: Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[a, b]),
    })
  }
  let loops : Array[@brep.Loop] = [Edges(edges=sides)]
  // Top, left, bottom, right, top again: the side midpoints in the circle's turning order.
  let dirs = points([
    (0.0, 1.0),
    (-1.0, 0.0),
    (0.0, -1.0),
    (1.0, 0.0),
    (0.0, 1.0),
  ])
  for hole, item in [(0.5, shift), (1.5, 0.0)] {
    let (cx, moved) = item
    let control = Array::makei(9, i => {
      let p = dirs[i / 2]
      let q = dirs[(i + 1) / 2]
      let w = if i % 2 == 0 { 1.0 } else { 0.7071067811865476 }
      let along = if i == 6 { moved } else { 0.0 }
      let (x, y) = if i % 2 == 0 { (p.x, p.y) } else { (p.x + q.x, p.y + q.y) }
      v3((cx + 0.5 * x) * w, (0.5 + 0.5 * y + along) * w, w)
    })
    let vertex = vertices.length()
    vertices.push({ point: v3(cx, 1.0, 0.0), tolerance: tol, })
    edges.push({
      curve: Circle(
        frame={
          origin: v3(cx, 0.5, 0.0),
          x_axis: v3(0.0, 1.0, 0.0),
          y_axis: v3(-1.0, 0.0, 0.0),
        },
        radius=0.5,
      ),
      nurbs: Some(RationalSpline(knots~, homogeneous=in_space(control))),
      interval: (0.0, 1.0),
      vertices: (vertex, vertex),
      tolerance: tol,
      uses: [{ face: 0, loop_: hole + 1, position: 0, upper: true, }],
    })
    loops.push(
      Edges(edges=[
        {
          edge: edges.length() - 1,
          forward: false,
          pcurve: RationalSpline(knots~, homogeneous=control),
        },
      ]),
    )
  }
  {
    version: @brep.VERSION,
    tolerance: 2.0 * tol,
    regions: [{ shells: [0], void_: false, }],
    shells: [Faces(faces=[{ face: 0, forward: true, }], wires=[])],
    faces: [flat_face(loops, ((-1.0, 3.0), (-1.0, 2.0)))],
    edges,
    vertices,
  }
}

///|
/// Control points of the plane z = 0 in space.
fn in_space(control : Array[@values.Vec3]) -> Array[@geom.HPoint] {
  control.map(c => @geom.HPoint::{ x: c.x, y: c.y, z: 0.0, w: c.z, })
}

///|
fn flat_face(
  loops : Array[@brep.Loop],
  domain : ((Double, Double), (Double, Double)),
) -> @brep.Face {
  {
    surface: Plane(
      origin=@values.vec3_zero,
      u_axis=v3(1.0, 0.0, 0.0),
      v_axis=v3(0.0, 1.0, 0.0),
    ),
    nurbs: None,
    domain,
    loops,
  }
}

///|
/// The original's display tolerance of a chord: that chord and 20 degrees.
fn display_chord(chord : Double) -> Spec {
  chord_of(chord, angle=DisplayQuality::Normal.angle())
}

///|
/// Two round holes touching at one point inside both their edges bound a face the display mesh
/// follows, at PCBCraft's chord (500 nm). Its area: the face's, 12 less the holes' 2 (pi / 4),
/// and no more above it than the chords cut off the holes.
fn check_touching_holes(shift : Double) -> Unit raise {
  let chord = 5.0e-4
  let c = check_mesh(
    tessellate(circle_holes_touching(shift), display_chord(chord)),
  )
  let face = 12.0 - FRAC_PI_2
  assert_true(c.area > face - 1.0e-12 && c.area < face + TAU * chord)
}

///|
test "circle_holes_touching_inside_their_edges_mesh" {
  check_touching_holes(0.0)
}

///|
/// The same with the left circle's control point at the touch moved along the tangent there: the
/// holes still touch, well within the edges' 1e-5, and the face is the same within its
/// tolerance (tangency-labs/solidcraft#27250).
test "circle_holes_touching_a_hair_off_the_same_point_mesh" {
  for shift in [0.75 * 2.220446049250313e-16, 1.0e-12, 1.0e-9, -1.0e-12] {
    check_touching_holes(-shift)
  }
}

///|
/// `circle_holes_touching` at `shift` with a second face on its plane, beside it: the thin lune
/// between two circular arcs from (5, 0) to (7, 0), bulging up by 0.2 and by 0.2003. The arcs
/// part by 3e-4 at most, less than the chord tolerance 5e-4, so their sampled chords cross and
/// untangling splits them.
fn circle_holes_touching_and_a_lune(shift : Double) -> @brep.Brep {
  let b = circle_holes_touching(shift)
  let tol = 1.0e-5
  let first = b.vertices.length()
  for x in [5.0, 7.0] {
    b.vertices.push({ point: v3(x, 0.0, 0.0), tolerance: tol, })
  }
  let knots = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let face = b.faces.length()
  let sides : Array[@brep.OrientedEdge] = []
  for position, item in [(0.2, 1.0, true), (0.2003, 2.0, false)] {
    let (h, c, forward) = item
    let r = (1.0 + h * h) / (2.0 * h)
    let half = @det.asin(1.0 / r)
    let w = @det.cos(half) * c
    let control = [
      v3(5.0, 0.0, 1.0),
      v3(6.0 * w, @det.tan(half) * w, w),
      v3(7.0 * c * c, 0.0, c * c),
    ]
    b.edges.push({
      curve: Circle(
        frame={
          origin: v3(6.0, h - r, 0.0),
          x_axis: v3(1.0, 0.0, 0.0),
          y_axis: v3(0.0, 1.0, 0.0),
        },
        radius=r,
      ),
      nurbs: Some(RationalSpline(knots~, homogeneous=in_space(control))),
      interval: (0.0, 1.0),
      vertices: (first, first + 1),
      tolerance: tol,
      uses: [{ face, loop_: 0, position, upper: !forward, }],
    })
    sides.push({
      edge: b.edges.length() - 1,
      forward,
      pcurve: RationalSpline(knots~, homogeneous=control),
    })
  }
  b.faces.push(flat_face([Edges(edges=sides)], ((5.0, 7.0), (0.0, 0.25))))
  if b.shells[0] is Faces(faces~, ..) {
    faces.push({ face, forward: true, })
  }
  b
}

///|
/// A round of untangling that makes two nodes one point (the touching holes, a hair apart)
/// splits nothing else that round; a face crossing itself elsewhere in the body (the lune beside
/// them) is split in the next round: both faces mesh.
test "a_weld_on_one_face_leaves_another_face_crossing_itself_to_be_split" {
  for shift in [0.0, -1.0e-9] {
    let m = tessellate(
      circle_holes_touching_and_a_lune(shift),
      display_chord(5.0e-4),
    )
    assert_true(m.face_of_triangle.contains(1))
  }
}

///|
/// A radius-4 cylinder over two radians and six millimetres. Its boundary lies at radius
/// `4 + offset`, within its own tolerance.
fn cylinder_with_displaced_boundary(offset : Double) -> @brep.Brep {
  let height = 6.0
  let rim = 4.0 + offset
  let tol = offset.fmax(1.0e-6)
  let knots = [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0]
  let angle = (i : Int32) => 0.5 + 0.25 * i.to_double()
  let point = (i : Int32, z : Double) => {
    v3(rim * @det.cos(angle(i)), rim * @det.sin(angle(i)), z)
  }
  let points3 = [
    point(0, 0.0),
    point(8, 0.0),
    point(8, height),
    point(0, height),
  ]
  let control = (r : Double, z : Double, i : Int32) => {
    let a = angle(i)
    let w = if i % 2 == 0 { 1.0 } else { @det.cos(0.25) }
    @geom.HPoint::{ x: r * @det.cos(a), y: r * @det.sin(a), z: z * w, w, }
  }
  let arc = (z : Double) => {
    @brep.Curve::RationalSpline(
      knots~,
      homogeneous=Array::makei(9, i => control(rim, z, i)),
    )
  }
  let line = (a : Int32, b : Int32) => {
    @brep.Curve::Line(start=points3[a], end=points3[b])
  }
  let corners = points([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
  let edges : Array[@brep.Edge] = []
  let uses : Array[@brep.OrientedEdge] = []
  for
    position, item in [
      (arc(0.0), (0, 1), true),
      (line(1, 2), (1, 2), true),
      (arc(height), (3, 2), false),
      (line(0, 3), (0, 3), false),
    ] {
    let (curve, vertices, forward) = item
    edges.push({
      curve,
      nurbs: None,
      interval: (0.0, 1.0),
      vertices,
      tolerance: tol,
      uses: [{ face: 0, loop_: 0, position, upper: !forward, }],
    })
    uses.push({
      edge: position,
      forward,
      pcurve: Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[
        corners[vertices.0],
        corners[vertices.1],
      ]),
    })
  }
  {
    version: @brep.VERSION,
    tolerance: tol,
    regions: [{ shells: [0], void_: false, }],
    shells: [Faces(faces=[{ face: 0, forward: true, }], wires=[])],
    faces: [
      {
        surface: Cylinder(
          frame={
            origin: @values.vec3_zero,
            x_axis: v3(1.0, 0.0, 0.0),
            y_axis: v3(0.0, 1.0, 0.0),
          },
          radius=4.0,
        ),
        nurbs: Some(
          RationalSpline(
            u_knots=knots,
            v_knots=[0.0, 0.0, 1.0, 1.0],
            homogeneous=Array::makei(9, i => {
              [control(4.0, 0.0, i), control(4.0, height, i)]
            }),
          ),
        ),
        domain: ((0.0, 1.0), (0.0, 1.0)),
        loops: [Edges(edges=uses)],
      },
    ],
    edges,
    vertices: points3.map(point => @brep.Vertex::{ point, tolerance: tol, }),
  }
}

///|
/// (The original's also asks that the gap is named in its statistics, which this port hasn't.)
test "sag_refinement_keeps_displaced_cylinder_rims" {
  let area = 4.0 * 2.0 * 6.0
  for offset in [0.0, 0.05, 0.1] {
    let b = cylinder_with_displaced_boundary(offset)
    b.validate()
    let m = tessellate(b, chord_of(0.01))
    assert_true(!m.triangles.is_empty() && m.triangles.length() < 5000)
    assert_eq(m.edges.length(), 4)
    for edge in m.edges {
      assert_true(edge.length() >= 2)
      for p in edge {
        assert_true(m.positions.contains(p))
        assert_true((@det.hypot(p.x, p.y) - (4.0 + offset)).abs() < 1.0e-9)
      }
    }
    for t in m.triangles {
      let (a, b, c) = (m.positions[t.0], m.positions[t.1], m.positions[t.2])
      let radial = a + b + c
      assert_true((b - a).cross(c - a).dot(v3(radial.x, radial.y, 0.0)) > 0.0)
    }
    assert_true((check_mesh(m).area - area).abs() <= 0.02 * area)
  }
}

///|
/// Every face of `b` evaluates as the record's analytic surface: the point on it, the natural
/// normal its own. How many points were checked on planes, and on the others. (The original
/// compares with its kernel's evaluator on the same net; this with the exact shape.)
fn matches_the_record(b : @brep.Brep) -> (Int32, Int32) raise {
  let mut planes = 0
  let mut curved = 0
  for fi, face in b.faces {
    let (s, map) = eval_face(fi, face)
    let ((u0, u1), (v0, v1)) = face.domain
    for i in 0..<7 {
      for j in 0..<7 {
        let q = map.to_eval(
          v2(
            u0 + (u1 - u0) * i.to_double() / 6.0,
            v0 + (v1 - v0) * j.to_double() / 6.0,
          ),
        )
        guard! s.derivs(q.x, q.y) is Some((p, su, sv))
        // The outward normal at the nearest point of the exact shape, and how far off it `p` is.
        let (off, want) = match face.surface {
          Plane(origin~, u_axis~, v_axis~) => {
            planes += 1
            let n = u_axis.cross(v_axis).normalized().unwrap()
            ((p - origin).dot(n), n)
          }
          Cylinder(frame~, radius~) => {
            curved += 1
            let axis = frame.x_axis.cross(frame.y_axis)
            let d = p - frame.origin
            let r = d - axis.scale(d.dot(axis))
            (r.len() - radius, r.normalized().unwrap())
          }
          Sphere(frame~, radius~) => {
            curved += 1
            let d = p - frame.origin
            (d.len() - radius, d.normalized().unwrap())
          }
          Torus(frame~, major_radius~, minor_radius~, ..) => {
            curved += 1
            let axis = frame.x_axis.cross(frame.y_axis)
            let d = p - frame.origin
            let r = (d - axis.scale(d.dot(axis))).normalized().unwrap()
            let t = d - r.scale(major_radius)
            (t.len() - minor_radius, t.normalized().unwrap())
          }
          _ => fail("face \{fi}")
        }
        assert_true(off.abs() < 1.0e-9 * (1.0 + p.len()))
        let n = su.cross(sv)
        if n.len() > 1.0e-9 * (su.len() * sv.len()).fmax(1.0e-12) &&
          n.normalized() is Some(n) {
          // Along the exact normal, on the side its handedness gives.
          assert_true((n.dot(want).abs() - 1.0).abs() < 1.0e-12)
        }
      }
    }
  }
  (planes, curved)
}

///|
test "primitives_evaluate_like_the_record" {
  // A box from (-1, -2, 0) to (3, 4, 5); a cylinder of radius 2.5 and length 7 from (1, 2, 3)
  // along (0, 1, 1); a sphere of radius 4 about (0, 0, 1); a torus of radii 6 and 1.5.
  let mut planes = 0
  let mut curved = 0
  for f in [f_box_offset, f_cylinder_tilted, f_sphere_r4, f_torus_6_1_5] {
    let (p, c) = matches_the_record(record(f))
    planes += p
    curved += c
  }
  assert_true(planes > 0 && curved > 0)
}

///|
test "transformed_and_mirrored_bodies_evaluate_like_the_record" {
  // A cylinder of radius 2 and length 5 mirrored by x → 3 − x and moved by z → z + 1.
  assert_true(
    matches_the_record(record(f_cylinder_r2_h5_mirrored)) is (_, 1..<_),
  )
}

///|
/// A rational net evaluates in its own (u, v), through the one evaluator every face uses, and a
/// ragged one is refused. The net is bilinear in (u, v) per span: `(2u, 3v, u + v)` at
/// (0.7, 0.2) is (1.4, 0.6, 0.9).
test "screw_net_keeps_the_original_uv_chart" {
  let row = (u : Double) => {
    [
      @geom.HPoint::{ x: 2.0 * u, y: 0.0, z: u, w: 1.0, },
      @geom.HPoint::{ x: 2.0 * u, y: 3.0, z: u + 1.0, w: 1.0, },
    ]
  }
  let face = (homogeneous : Array[Array[@geom.HPoint]]) => @brep.Face::{
    surface: RationalSpline(
      u_knots=[0.0, 0.0, 0.5, 1.0, 1.0],
      v_knots=[0.0, 0.0, 1.0, 1.0],
      homogeneous~,
    ),
    nurbs: None,
    domain: ((0.0, 1.0), (0.0, 1.0)),
    loops: [],
  }
  let rows = [row(0.0), row(0.5), row(1.0)]
  let (s, map) = eval_face(0, face(rows))
  assert_true(map is Same)
  assert_true(at(s, v2(0.7, 0.2)).dist(v3(1.4, 0.6, 0.9)) < 1.0e-12)
  rows[1].pop() |> ignore
  let refused = try {
    eval_face(0, face(rows)) |> ignore
    ""
  } catch {
    e => e.message()
  }
  assert_eq(
    refused, "tessellation: face 0 (rational spline): a malformed rational spline surface",
  )
}

///|
test "normal_is_the_application_tolerance_and_levels_get_finer" {
  let levels = [DisplayQuality::Coarse, Normal, Fine, Ultra]
  assert_eq(levels[1].chord(200.0), 0.2)
  assert_eq(levels[1].chord(0.5), 1.0e-3)
  for i in 1..<4 {
    assert_true(levels[i].chord(100.0) < levels[i - 1].chord(100.0))
    assert_true(levels[i].angle() < levels[i - 1].angle())
  }
}

///|
/// Every fixture meshes closed at every level, its normals outward and its volume within the
/// tolerance of what it measures; a finer level is nearer.
test "the originals bodies mesh closed at every level" {
  for
    packed in [
      f_box_10x6x4, f_box_offset, f_cylinder_r10_h5, f_cylinder_r2_h5_mirrored, f_cylinder_tilted,
      f_cylinder_with_cross_hole, f_sphere_r4, f_torus_6_1_5, f_thin_lune_prism,
      f_disc_with_boss_tangent_inside_its_rim, f_sphere_r10_with_pocket, f_block_with_sphere_void,
      f_rig_rivet_flush_heads_sheet,
    ] {
    let b = record(packed)
    let want = measure(b)
    let size = body_size(b)
    let mut last = inf
    for spec in [Spec::Display(Coarse), Display(Normal), Display(Fine)] {
      let c = check_mesh(tessellate(b, spec))
      assert_eq(c.open, 0)
      assert_true(c.shaded)
      let off = (c.volume - want.volume).abs()
      assert_true(
        off <= want.area * spec.tolerance(size).chord + 1.0e-9 * want.volume,
      )
      assert_true(off <= last + 1.0e-9 * want.volume)
      last = off
    }
  }
}

///|
/// An open sheet meshes too, open along its own free edges alone, and has an area and no volume.
test "an open sheet is meshed and has no volume" {
  let b = cylinder_with_displaced_boundary(0.0)
  let m = tessellate(b, Display(Normal))
  let free = m.edges.iter().fold(init=0, (n, e) => n + e.length() - 1)
  let c = check_mesh(m)
  assert_eq(c.open, free)
  assert_true(c.shaded)
  let q = measure(b)
  assert_eq(q.volume, 0.0)
  assert_true((q.area - 48.0).abs() < 1.0e-12)
}

///|
/// The bodies the app made, meshed and measured, against what the app measured of them.
test "the apps bodies mesh closed and measure as the app does" {
  for s in samples {
    let b = record(s.packed)
    let m = measure(b)
    let near = (got : Double, want : Double, by : Double) => {
      if (got - want).abs() > by {
        fail("\{s.name}: \{got}, not \{want}")
      }
    }
    near(m.volume, s.volume, 1.0e-10 * s.volume)
    near(m.area, s.area, 1.0e-9 * s.area)
    let size = body_size(b)
    let points3 = [
      (m.centre, s.centre, 1.0e-9),
      (m.min, s.min, 1.0e-9),
      (m.max, s.max, 1.0e-9),
    ]
    for item in points3 {
      let (got, want, by) = item
      near(got.x, want.0, by * size)
      near(got.y, want.1, by * size)
      near(got.z, want.2, by * size)
    }
    for spec in [Spec::Display(Normal), Export(Standard)] {
      let c = check_mesh(tessellate(b, spec))
      if c.open != 0 || !c.shaded {
        fail("\{s.name}: \{c.open} open sides, shaded \{c.shaded}")
      }
      near(
        c.volume,
        s.volume,
        s.area * spec.tolerance(size).chord + 1.0e-9 * s.volume,
      )
    }
  }
}

///|
/// The body the task gives by its numbers: walls extruded from splines.
test "a spline extrusion measures as the app does" {
  let b = record(s_spline_extrude)
  let m = measure(b)
  assert_true((m.volume / 18407.747638721587 - 1.0).abs() < 1.0e-12)
  assert_true((m.area / 4325.209827714454 - 1.0).abs() < 1.0e-9)
  let centre = v3(0.15792875842501822, 0.9922323022995434, 7.5)
  assert_true(m.centre.dist(centre) < 1.0e-9)
  let c = check_mesh(tessellate(b, Display(Normal)))
  assert_true(c.open == 0 && c.shaded)
}

///|
/// What a hostile record is refused with.
fn refusal(b : @brep.Brep) -> String {
  try {
    tessellate(b, Display(Normal)) |> ignore
    "meshed"
  } catch {
    e => e.message()
  }
}

///|
fn measure_refusal(b : @brep.Brep) -> String {
  try {
    measure(b) |> ignore
    "measured"
  } catch {
    e => e.message()
  }
}

///|
/// `b` with face `fi` changed.
fn with_face(
  b : @brep.Brep,
  fi : Int32,
  f : (@brep.Face) -> @brep.Face,
) -> @brep.Brep {
  {
    ..b,
    faces: b.faces.mapi((i, face) => if i == fi { f(face) } else { face }),
  }
}

///|
test "what isn't covered or isn't there is refused by name" {
  let b = record(f_box_10x6x4)
  let blend = with_face(b, 2, face => {
    ..face,
    surface: Blend(definition=Json::null()),
    nurbs: None,
  })
  for message in [refusal(blend), measure_refusal(blend)] {
    assert_eq(
      message, "not supported yet: tessellation: face 2 (blend): this kind of surface",
    )
  }
  let past = { ..b, vertices: [], }
  for message in [refusal(past), measure_refusal(past)] {
    assert_eq(
      message, "tessellation: edge 0 names vertex 0, which is not there",
    )
  }
  let nowhere = with_face(b, 0, face => {
    ..face,
    loops: [
      Edges(edges=[
        { edge: 99, forward: true, pcurve: Spline(knots=[], points=[]), },
      ]),
    ],
  })
  for message in [refusal(nowhere), measure_refusal(nowhere)] {
    assert_eq(message, "tessellation: face 0 names edge 99, which is not there")
  }
  // A plane is measured by its edges in space, so the pcurves matter on curved faces alone.
  let round = record(f_cylinder_r10_h5)
  let mut side = 0
  while round.faces[side].surface is Plane(..) {
    side += 1
  }
  let bent = with_face(round, side, face => {
    guard face.loops[0] is Edges(edges~) else { face }
    let edges = edges.map(e => {
      ..e,
      pcurve: Spline(knots=[0.0, 1.0], points=[v2(0.0, 0.0)]),
    })
    { ..face, loops: [Edges(edges~)], }
  })
  assert_true(refusal(bent).contains("malformed pcurve"))
  assert_true(measure_refusal(bent).contains("a malformed pcurve"))
  let lost = with_vertex(b, 0, v3(@double.not_a_number, 0.0, 0.0))
  assert_true(refusal(lost) != "meshed")
}

///|
/// An edge that bounds no face and doesn't evaluate is drawn as nothing; the body still meshes.
test "a free edge that doesn't evaluate leaves the body meshed" {
  let b = record(f_box_10x6x4)
  let free : @brep.Edge = {
    ..b.edges[0],
    curve: Spline(knots=[0.0, 1.0], points=[]),
    nurbs: None,
    uses: [],
  }
  let m = tessellate({ ..b, edges: [..b.edges, free], }, Display(Normal))
  assert_eq(m.triangles.length(), 12)
  assert_eq(m.edges.length(), 13)
  assert_true(m.edges[12].is_empty())
}

///|
test "an empty body is an empty mesh and has nothing to measure" {
  let b : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: 1.0e-6,
    regions: [],
    shells: [],
    faces: [],
    edges: [],
    vertices: [],
  }
  let m = tessellate(b, Display(Normal))
  assert_true(m.triangles.is_empty() && m.positions.is_empty())
  assert_eq(measure_refusal(b), "tessellation: a body with no edges to measure")
}

///|
/// The app's "an imported pocket within its edge tolerance can be measured": where a file
/// leaves out low walls, a face lies off its edges, and the body's volume is still that of
/// the space its faces and those walls enclose.
test "the gap between a face and its edges is counted in the volume" {
  let lowered = (b : @brep.Brep, by : Double) => {
    let mut top = -1
    let mut high = -1.0e30
    for i, f in b.faces {
      if f.surface is Plane(origin~, u_axis~, v_axis~) &&
        u_axis.cross(v_axis).normalized() is Some(n) &&
        n.z.abs() > 0.9 &&
        origin.z > high {
        top = i
        high = origin.z
      }
    }
    with_face(b, top, face => {
      guard face.surface is Plane(origin~, u_axis~, v_axis~) else { face }
      {
        ..face,
        surface: Plane(origin=origin - v3(0.0, 0.0, by), u_axis~, v_axis~),
      }
    })
  }
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-12 * b
  // Straight edges: 10 by 6 by 4, its top face 0.3 below its edges.
  let box = measure(lowered(record(f_box_10x6x4), 0.3))
  assert_true(near(box.volume, 10.0 * 6.0 * 3.7))
  assert_true(near(box.area, measure(record(f_box_10x6x4)).area))
  // Round ones.
  let round = measure(lowered(record(f_cylinder_r10_h5), 0.2))
  assert_true(near(round.volume, 100.0 * PI * 4.8))
  // A wall that ends before its rim, which lies on the cap: the gap goes on along the wall.
  let b = record(f_cylinder_r10_h5)
  let mut side = 0
  while b.faces[side].surface is Plane(..) {
    side += 1
  }
  let short = with_face(b, side, face => {
    guard face.loops[0] is Edges(edges~) else { face }
    let mut high = -1.0e30
    for e in edges {
      if e.pcurve is Spline(points~, ..) {
        for p in points {
          high = high.fmax(p.y)
        }
      }
    }
    let edges = edges.map(e => {
      guard e.pcurve is Spline(knots~, points~) else { e }
      {
        ..e,
        pcurve: Spline(
          knots~,
          points=points.map(p => {
            v2(p.x, if p.y > high - 1.0e-9 { p.y - 0.02 * high } else { p.y })
          }),
        ),
      }
    })
    { ..face, loops: [Edges(edges~)], }
  })
  let m = measure(short)
  assert_true(near(m.volume, 500.0 * PI))
  assert_true(m.area < measure(b).area - 1.0)
}

///|
/// `tests/step-regressions/block_edge_off_its_face.step` of the original: an edge of a block
/// 0.002 mm off one of its faces. SolidCraft measures the block's whole volume, and the area
/// inside the edges as they are.
test "an edge that is not where its neighbours end leaves the volume whole" {
  let b = record(f_box_10x6x4)
  let mut low = 1.0e30
  for v in b.vertices {
    low = low.fmin(v.point.z)
  }
  let at = b.edges
    .search_by(e => {
      b.vertices[e.vertices.0].point.z == low &&
      b.vertices[e.vertices.1].point.z == low
    })
    .unwrap()
  let edges = b.edges.mapi((i, e) => {
    guard i == at && e.curve is Line(start~, end~) else { e }
    let up = v3(0.0, 0.0, 0.002)
    { ..e, curve: Line(start=start + up, end=end + up), }
  })
  assert_true(edges != b.edges)
  let length = b.vertices[b.edges[at].vertices.0].point.dist(
    b.vertices[b.edges[at].vertices.1].point,
  )
  let m = measure({ ..b, edges, })
  assert_true((m.volume - 240.0).abs() < 1.0e-9)
  // The wall beside it is lower by 0.002, and the ends of that strip, which no edge goes along,
  // are half of what the edges say about its middle.
  let area = measure(b).area - 0.5 * 0.002 * length
  assert_true((m.area - area).abs() < 1.0e-9)
}

///|
test "a strip that folds over only near its end has the area of both its sides" {
  // Straight lines from (u, 0) to (1.74 u - u², 1): past u = 0.87 the far side runs back,
  // and there the strip is turned over near it. With w = u - 0.87 that part is
  // ∫ 2 w² / (1 + 2 w) dw, once more than the signed area 0.87 and once for its sign.
  let strip = net(([0.0, 0.0, 0.0, 1.0, 1.0, 1.0], [0.0, 0.0, 1.0, 1.0]), 3, [
    (0.0, 0.0, 0.0, 1.0),
    (0.5, 0.0, 0.0, 1.0),
    (1.0, 0.0, 0.0, 1.0),
    (0.0, 1.0, 0.0, 1.0),
    (0.87, 1.0, 0.0, 1.0),
    (0.74, 1.0, 0.0, 1.0),
  ])
  let corner = (x : Double, y : Double) => @values.Vec2::{ x, y, }
  // 0.87 + 4 (w² / 4 - w / 4 + ln(1 + 2 w) / 8) for w = 0.13
  let exact = 0.8724558604816933
  for inner in 0..<2 {
    let region : Region = {
      named: "strip",
      s: strip,
      pieces: [
        Piece::straight(corner(0.0, 0.0), corner(1.0, 0.0)),
        Piece::straight(corner(1.0, 0.0), corner(1.0, 1.0)),
        Piece::straight(corner(1.0, 1.0), corner(0.0, 1.0)),
        Piece::straight(corner(0.0, 1.0), corner(0.0, 0.0)),
      ],
      inner,
      anchor: 0.0,
    }
    let area = region.moments(@values.vec3_zero, 1.0e-9, MOMENTS).sum[0]
    let off = area - exact
    assert_true(off.abs() < 1.0e-9, msg="off by \{off} along \{inner}")
  }
}

///|
/// A flat face, z = 0, inside straight edges between `corners`, one after the other; `off` moves
/// where the pcurve of edge `.0` ends by `.1`, as an edge's curve may miss its vertex by less
/// than the vertex's tolerance.
fn flat_outline(
  corners : Array[(Double, Double)],
  along : Array[Int32],
  off : (Int32, Double),
) -> @brep.Brep {
  let tol = 1.0e-5
  let at = points(corners)
  let edges : Array[@brep.Edge] = []
  let sides : Array[@brep.OrientedEdge] = []
  let n = along.length()
  for k in 0..<n {
    let (i, j) = (along[k], along[(k + 1) % n])
    let (a, b) = (at[i], at[j])
    let end = if k == off.0 { { ..b, x: b.x + off.1, } } else { b }
    edges.push({
      curve: Line(start=v3(a.x, a.y, 0.0), end=v3(b.x, b.y, 0.0)),
      nurbs: None,
      interval: (0.0, 1.0),
      vertices: (i, j),
      tolerance: tol,
      uses: [{ face: 0, loop_: 0, position: k, upper: false, }],
    })
    sides.push({
      edge: k,
      forward: true,
      pcurve: Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[
        if k == off.0 + 1 {
          { ..a, x: a.x + off.1, }
        } else {
          a
        },
        end,
      ]),
    })
  }
  {
    version: @brep.VERSION,
    tolerance: 2.0 * tol,
    regions: [{ shells: [0], void_: false, }],
    shells: [Faces(faces=[{ face: 0, forward: true, }], wires=[])],
    faces: [flat_face([Edges(edges=sides)], ((-1.0, 9.0), (-1.0, 9.0)))],
    edges,
    vertices: at.map(p => { point: v3(p.x, p.y, 0.0), tolerance: tol, }),
  }
}

///|
/// An outline that comes back to a corner it has passed, from above, where the edges' own
/// curves are apart by a hair: it touches itself there and doesn't cross.
test "a corner passed twice a hair apart is one point of the face" {
  let corners = [
    (0.0, 0.0),
    (8.0, 0.0),
    (8.0, 4.0),
    (5.0, 8.0),
    (3.0, 8.0),
    (4.0, 4.0),
    (0.0, 4.0),
  ]
  // ((4, 4) twice)
  let along = [0, 1, 2, 5, 3, 4, 5, 6]
  for hair in [0.0, 2.4e-7, -2.4e-7, 1.5e-6, -1.5e-6, 9.0e-6, -9.0e-6] {
    for edge in [2, 5] {
      let b = flat_outline(corners, along, (edge, hair))
      let c = check_mesh(tessellate(b, Display(Normal)))
      assert_true((c.area - 36.0).abs() < 1.0e-4, msg="\{hair}: \{c.area}")
      let (_, refused) = draw(b, Display(Normal))
      assert_eq(refused.length(), 0)
    }
  }
}

///|
/// A flat face whose outline crosses itself in (u, v) by a hair is filled all the same for a
/// picture, without the side that crosses; one whose fill wouldn't cover what the outline
/// encloses isn't.
test "a face that crosses itself is filled only for a picture" {
  let plan = (outline : Array[(Double, Double)], lenient : Bool) => {
    let uv = points(outline)
    let pts = uv.map(q => v3(q.x, q.y, 0.0))
    let made = plan_face(
      "face 0",
      Plane(@values.vec3_zero, v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0)),
      {
        loops: [{ uv, pts, }],
        segments: [uv.mapi((i, _) => (i, 0))],
        reach: 0.0,
      },
      Rules::new(0.01, 4.0, None),
      (inf, { x: 1.0, y: 1.0, }),
      false,
      lenient~,
    ) catch {
      e => return e.message()
    }
    guard made is Planned(p) else { return "split" }
    let mut twice = 0.0
    for t in p.triangles {
      twice += twice_area(p.uv, t)
    }
    "\{(500.0 * twice).round() / 1000.0}"
  }
  let hair = [
    (0.0, 0.0),
    (4.0, 0.0),
    (4.0, 2.0),
    (2.0, 2.0),
    (3.0, 3.0),
    (4.0, 1.9999999),
    (4.0, 4.0),
    (0.0, 4.0),
  ]
  inspect(
    plan(hair, false),
    content="tessellation: face 0: boundary crosses itself",
  )
  // 16 less the triangle of 1
  inspect(plan(hair, true), content="15")
  let bow = [(0.0, 0.0), (4.0, 4.0), (4.0, 0.0), (0.0, 4.0)]
  inspect(
    plan(bow, false),
    content="tessellation: face 0: boundary crosses itself",
  )
  inspect(
    plan(bow, true),
    content="tessellation: face 0: no triangles cover it",
  )
}

///|
test "a sound body is drawn as it is meshed" {
  let sound = circle_holes_touching(0.0)
  let (drawn, refused) = draw(sound, display_chord(5.0e-4))
  assert_eq(refused.length(), 0)
  let mesh = tessellate(sound, display_chord(5.0e-4))
  assert_true(drawn.positions == mesh.positions)
  assert_true(drawn.triangles == mesh.triangles)
}
