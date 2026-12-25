// Lines drawn from meshes: the original's tests of the projection, the search and the joining,
// and a body whose mesh lines are compared with its exact ones.

///|
fn near_to(a : Double, b : Double, by : Double) -> Bool {
  (a - b).abs() <= by
}

///|
fn owned(body : Int32) -> Owner {
  { placement: body, silhouette: false, index: 0, }
}

///|
fn flat(
  a : Double,
  b : Double,
  hidden : Bool,
  body : Int32,
  depth : Double,
) -> FlatLine {
  {
    a: vec2(a, 0.0),
    b: vec2(b, 0.0),
    hidden,
    owner: owned(body),
    covered: false,
    depth,
  }
}

///|
test "a shared stretch belongs to its first visible source" {
  let merged = merge_lines(
    [
      flat(0.0, 10.0, true, 0, 0.0),
      flat(2.0, 6.0, false, 1, 0.0),
      flat(4.0, 8.0, false, 2, 0.0),
      flat(5.0, 9.0, true, 3, 0.0),
    ],
    1.0e-8,
  )
  let got = merged.map(l => {
    (
      whole(l.a.x * 1.0e6),
      whole(l.b.x * 1.0e6),
      l.hidden,
      l.owner.placement,
      l.covered,
    )
  })
  assert_eq(got, [
    (0.0, 2.0e6, true, 0, false),
    (2.0e6, 6.0e6, false, 1, true),
    (6.0e6, 8.0e6, false, 2, true),
    (8.0e6, 1.0e7, true, 0, true),
  ])
}

///|
test "a shared stretch belongs to its nearest source" {
  for pair in [(0, 1), (1, 0)] {
    let (near, far) = pair
    let merged = merge_lines(
      [flat(0.0, 10.0, false, far, 0.0), flat(0.0, 10.0, false, near, 5.0)],
      1.0e-8,
    )
    assert_eq(merged.map(l => (l.owner.placement, l.covered, l.depth)), [
      (near, true, 5.0),
    ])
  }
  let level = merge_lines(
    [flat(0.0, 10.0, false, 1, 5.0), flat(0.0, 10.0, false, 0, 5.0 + 1.0e-9)],
    1.0e-8,
  )
  assert_eq(level.map(l => l.owner.placement), [0])
}

///|
test "a line is split at triangle boundaries and depth crossings" {
  let (p, q, r) = (
    vec3(0.0, 0.0, 1.0),
    vec3(2.0, 0.0, 1.0),
    vec3(0.0, 2.0, 1.0),
  )
  let over = (a, b) => occluded(a, b, p, q, r, 0.0)
  guard over(vec3(-1.0, 0.5, 0.0), vec3(3.0, 0.5, 0.0)) is Some(span) else {
    fail("nothing covered")
  }
  assert_true(near_to(span.lo, 0.25, 1.0e-9) && near_to(span.hi, 0.625, 1.0e-9))
  assert_true(over(vec3(0.0, 0.5, 2.0), vec3(1.0, 0.5, 2.0)) is None)
  guard over(vec3(0.0, 0.5, 0.0), vec3(1.0, 0.5, 2.0)) is Some(span) else {
    fail("nothing covered")
  }
  assert_true(near_to(span.lo, 0.0, 1.0e-9) && near_to(span.hi, 0.5, 1.0e-9))
}

///|
test "coverage handles spans apart and is complete early" {
  let c : Coverage = { spans: [], }
  c.add(0.4, 0.6)
  c.add(0.0, 0.2)
  assert_true(c.holds(0.05, 0.15))
  assert_false(c.holds(0.0, 1.0))
  c.add(0.2, 0.9)
  c.add(0.8, 1.0)
  assert_eq(c.spans, [(0.0, 1.0)])
}

///|
/// A mesh whose corners' normals are its facets', all on face 0.
fn faceted(
  positions : Array[Vec3],
  triangles : Array[(Int32, Int32, Int32)],
  edges : Array[(Int32, Int32)],
) -> @tess.BodyMesh {
  let normals = []
  for t in triangles {
    let (p, q, r) = (positions[t.0], positions[t.1], positions[t.2])
    let n = (q - p).cross(r - p).normalized().unwrap_or(vec3_zero)
    normals.append([n, n, n])
  }
  {
    positions,
    normals,
    triangles,
    face_of_triangle: triangles.map(_ => 0),
    edges: edges.map(e => [positions[e.0], positions[e.1]]),
  }
}

///|
fn box_mesh() -> @tess.BodyMesh {
  let positions = []
  for z in [0.0, 3.0] {
    positions.append([
      vec3(0.0, 0.0, z),
      vec3(8.0, 0.0, z),
      vec3(8.0, 6.0, z),
      vec3(0.0, 6.0, z),
    ])
  }
  faceted(
    positions,
    [
      (0, 2, 1),
      (0, 3, 2),
      (4, 5, 6),
      (4, 6, 7),
      (0, 1, 5),
      (0, 5, 4),
      (1, 2, 6),
      (1, 6, 5),
      (2, 3, 7),
      (2, 7, 6),
      (3, 0, 4),
      (3, 4, 7),
    ],
    [
      (0, 1),
      (1, 2),
      (2, 3),
      (3, 0),
      (4, 5),
      (5, 6),
      (6, 7),
      (7, 4),
      (0, 4),
      (1, 5),
      (2, 6),
      (3, 7),
    ],
  )
}

///|
fn sorted_lines(lines : Array[FlatLine]) -> Array[String] {
  let near = (v : Double) => whole(v * 1.0e6) + 0.0
  let out = lines.map(l => {
    let (a, b) = ((near(l.a.x), near(l.a.y)), (near(l.b.x), near(l.b.y)))
    let (a, b) = if a.compare(b) < 0 { (a, b) } else { (b, a) }
    "\{a.0} \{a.1} \{b.0} \{b.1} \{l.hidden}"
  })
  out.sort()
  out
}

///|
test "a mesh placed three times is drawn as three meshes are" {
  let one = box_mesh()
  let turned = (angle : Double) => {
    let (s, c) = @det.sin_cos(angle)
    (vec3(c, s, 0.0), vec3(-s, c, 0.0), vec3(0.0, 0.0, 1.0))
  }
  let places = [
    (turned(0.0), vec3_zero),
    (turned(0.3), vec3(3.0, 2.0, 4.0)),
    (turned(-0.6), vec3(2.0, 1.0, -4.0)),
  ]
  let eps = 1.0e-7
  let none : Map[(Int32, Int32), Bool] = Map([])
  let drawn = one.edges.map(_ => true)
  let shared : MeshScene = {
    parts: [MeshPart::new(one, eps)],
    placements: places.mapi((body, at) => {
      body,
      part: 0,
      rotation: at.0,
      translation: at.1,
      drawn,
      joins: none,
      steps: None,
    }),
    eps,
  }
  let apart : MeshScene = {
    parts: places.map(at => {
      let ((x, y, z), shift) = at
      let place = (p : Vec3) => {
        x.scale(p.x) + y.scale(p.y) + z.scale(p.z) + shift
      }
      let turn = (n : Vec3) => x.scale(n.x) + y.scale(n.y) + z.scale(n.z)
      MeshPart::new(
        {
          ..one,
          positions: one.positions.map(place),
          normals: one.normals.map(turn),
          edges: one.edges.map(e => e.map(place)),
        },
        eps,
      )
    }),
    placements: places.mapi((body, _) => {
      body,
      part: body,
      rotation: turned(0.0),
      translation: vec3_zero,
      drawn,
      joins: none,
      steps: None,
    }),
    eps,
  }
  for view in ([Front, Top, IsoFrontRight, IsoBackLeft] : Array[NamedView]) {
    let on = FlatView::on(view.basis())
    let all = shared.lines(on, true)
    assert_true(all.iter().any(l => l.hidden))
    assert_eq(sorted_lines(all), sorted_lines(apart.lines(on, true)))
    // Without the hidden pieces: the same visible ones, and nothing else.
    assert_eq(
      sorted_lines(shared.lines(on, false)),
      sorted_lines(all.filter(l => !l.hidden)),
    )
  }
}

///|
test "a surface seen side-on draws no silhouettes however its triangles tilt" {
  // Half a cylinder about y, whose middle row of points lies halfway between the angles of the
  // others, seen along its axis.
  let n = 8
  let positions : Array[Vec3] = []
  let rows : Array[Array[(Double, Int32)]] = []
  for row in [(0.0, false), (5.0, true), (10.0, false)] {
    let (y, half) = row
    let angles = if half {
      let out = [0.0]
      for k in 0..<n {
        out.push(k.to_double() + 0.5)
      }
      out.push(n.to_double())
      out
    } else {
      Array::makei(n + 1, k => k.to_double())
    }
    rows.push(
      angles.map(a => {
        let a = a * PI / n.to_double()
        positions.push(vec3(5.0 * @det.cos(a), y, 5.0 * @det.sin(a)))
        (a, positions.length() - 1)
      }),
    )
  }
  let triangles = []
  for k in 1..<rows.length() {
    let (a, b) = (rows[k - 1], rows[k])
    let mut i = 0
    let mut j = 0
    while i + 1 < a.length() || j + 1 < b.length() {
      if j + 1 >= b.length() || (i + 1 < a.length() && a[i + 1].0 <= b[j + 1].0) {
        triangles.push((a[i].1, a[i + 1].1, b[j].1))
        i += 1
      } else {
        triangles.push((a[i].1, b[j + 1].1, b[j].1))
        j += 1
      }
    }
  }
  let normal = (i : Int32) => {
    vec3(positions[i].x / 5.0, 0.0, positions[i].z / 5.0)
  }
  let normals = []
  for t in triangles {
    normals.append([normal(t.0), normal(t.1), normal(t.2)])
  }
  let mesh = { ..faceted(positions, triangles, []), normals, }
  let scene : MeshScene = {
    parts: [MeshPart::new(mesh, 1.0e-7)],
    placements: [
      {
        body: 0,
        part: 0,
        rotation: (
          vec3(1.0, 0.0, 0.0),
          vec3(0.0, 1.0, 0.0),
          vec3(0.0, 0.0, 1.0),
        ),
        translation: vec3_zero,
        drawn: [],
        joins: Map([]),
        steps: None,
      },
    ],
    eps: 1.0e-7,
  }
  // Only the ends of the open strip, one behind the other.
  assert_eq(
    scene.lines(FlatView::on(NamedView::Front.basis()), true).length(),
    n,
  )
}

///|
fn round_to(degrees : Double) -> Vec2 {
  from_angle(degrees * PI / 180.0).scale(5.0)
}

///|
test "a run on an arc is drawn as its part of the arc" {
  let quarter : Seg2 = Arc(
    center=vec2(0.0, 0.0),
    radius=5.0,
    start=0.0,
    sweep=PI / 2.0,
  )
  let on = (points : Array[Vec2], only : Bool, join : Double) => {
    on_arc(quarter, points, only, 0.01, join)
  }
  let degree = PI / 180.0
  assert_eq(
    on([round_to(0.0), round_to(45.0), round_to(90.0)], true, 1.0e-9),
    Some((quarter, true)),
  )
  for
    points in [
      [round_to(10.0), round_to(30.0), round_to(60.0)],
      [round_to(60.0), round_to(30.0), round_to(10.0)],
    ] {
    guard on(points, false, 1.0e-9) is Some((Arc(start~, sweep~, ..), false)) else {
      fail("no part of the arc")
    }
    assert_true(near_to(start, 10.0 * degree, 1.0e-12))
    assert_true(near_to(sweep, 50.0 * degree, 1.0e-12))
  }
  assert_true(
    on([round_to(0.0), vec2(4.0, 4.0), round_to(90.0)], true, 1.0e-9) is None,
  )
  // Ends that stop within the join of the arc's own are its ends.
  let short = (mm : Double) => {
    let by = mm / 5.0 / degree
    [round_to(by), round_to(45.0), round_to(90.0 - by)]
  }
  assert_eq(on(short(1.0e-7), true, 1.0e-6), Some((quarter, true)))
  assert_true(on(short(1.0e-5), true, 1.0e-6) is Some((_, false)))
  // A whole circle in one closed run, and one cut across its start.
  let circle : Seg2 = Arc(
    center=vec2(0.0, 0.0),
    radius=5.0,
    start=0.0,
    sweep=-TAU,
  )
  let ring = Array::makei(9, i => round_to(-45.0 * i.to_double()))
  assert_eq(on_arc(circle, ring, true, 0.01, 1.0e-9), Some((circle, true)))
  assert_true(on_arc(circle, ring, false, 0.01, 1.0e-9) is Some((_, false)))
  assert_true(on(ring, true, 1.0e-9) is None)
  let across = [round_to(20.0), round_to(0.0), round_to(-20.0)]
  guard on_arc(circle, across, false, 0.01, 1.0e-9)
    is Some((Arc(start~, sweep~, ..), false)) else {
    fail("no part of the circle")
  }
  assert_true(near_to(start, 20.0 * degree, 1.0e-12))
  assert_true(near_to(sweep, -40.0 * degree, 1.0e-12))
}

///|
test "stretches join end to end at one visibility" {
  let line = (ax : Double, ay : Double, bx : Double, by : Double, hidden : Bool) => {
    (
      { ..flat(0.0, 1.0, hidden, 0, 0.0), a: vec2(ax, ay), b: vec2(bx, by), } :
      FlatLine)
  }
  let runs = end_to_end(
    [
      line(2.0, 0.0, 1.0, 0.0, false),
      line(0.0, 0.0, 1.0, 0.0, false),
      line(2.0, 0.0, 3.0, 1.0, false),
      line(3.0, 1.0, 4.0, 1.0, true),
      line(4.0 + 5.0e-7, 1.0, 5.0, 1.0, true),
      line(9.0, 9.0, 10.0, 9.0, false),
    ],
    1.0e-6,
  )
  runs.sort_by((a, b) => a.1.length().compare(b.1.length()))
  assert_eq(runs.map(r => (r.0, r.1.length())), [
    (false, 2),
    (true, 3),
    (false, 4),
  ])
  let long = runs[2].1
  let ends = [long[0], long[3]]
  assert_true(ends.contains(vec2(0.0, 0.0)) && ends.contains(vec2(3.0, 1.0)))
}

///|
let drilled_box : String =
  #|{"format":"solidcraft/98","name":"Box","units":"mm","next_id":3,"params":[],"features":[
  #|{"length":"40","width":"30","height":"20","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"param_names":["d1","d2","d3"],"body_names":["Body1"]},
  #|{"radius":"5","height":"60","base":[15,12,-20],"axis":[0,0,1],"operation":"cut","type":"cylinder","id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"body_names":[]}]}

///|
test "a body's mesh gives the lines its exact faces give" {
  let (_, bodies) = bodies_of(drilled_box)
  for view in ([Front, Top, IsoFrontRight] : Array[NamedView]) {
    let frame = bodies.frame(view.basis(), Scale::parse("1:1"), vec2(0.0, 0.0))
    let exact = view_lines(
      bodies.bodies,
      frame,
      hidden=true,
      tangent_edges=true,
    )
    assert_eq(exact.provenance(), "hidden_lines")
    let (lines, _) = meshed(
      bodies.bodies,
      frame,
      true,
      true,
      0.01,
      [true],
      [],
      None,
    )
    let length = (lines : Array[ViewLine], hidden : Bool) => {
      let mut total = 0.0
      for l in lines {
        for p in l.pieces {
          if p.hidden == hidden {
            total += sum(p.path.map(s => s.length()))
          }
        }
      }
      total
    }
    for hidden in [false, true] {
      assert_true(
        near_to(length(lines, hidden), length(exact.lines, hidden), 0.05),
      )
    }
    if view is Top {
      // The hole's rims are arcs of their own curve.
      assert_true(
        lines
        .iter()
        .any(l => {
          l.pieces
          .iter()
          .any(p => p.path is [Arc(radius~, ..)] && near_to(radius, 5.0, 1.0e-9))
        }),
      )
    }
  }
}
