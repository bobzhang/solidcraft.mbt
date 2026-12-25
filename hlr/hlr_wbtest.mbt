// Ported from the tests of `solidcore-hlr/src/hlr/tests.rs`, on bodies this port builds.

///|
fn drawn_body(b : @brep.Brep) -> Prepared raise {
  prepare(HlrBody::of_brep(b), Options::new())
}

///|
fn cuboid(lo : Vec3, hi : Vec3) -> @brep.Brep raise {
  @primitives.make_box(lo, hi - lo).brep
}

///|
fn cylinder(r : Double, h : Double) -> @brep.Brep raise {
  @primitives.make_cylinder(vec3_zero, vec3(0.0, 0.0, 1.0), r, h).brep
}

///|
fn view_along(d : Vec3) -> View raise {
  View::new(d, vec3(0.0, 0.0, 1.0))
}

///|
fn placed_at(body : Int32, t : Vec3) -> Placement {
  { ..Placement::unmoved(body), translation: t, }
}

///|
fn draw(defs : Array[Prepared], view : View) -> Drawing raise {
  hidden_lines(
    defs,
    defs.mapi((i, _) => Placement::unmoved(i)),
    view,
    Options::new(),
  )
}

///|
fn all_pieces(d : Drawing) -> Array[Piece] {
  let out = []
  for l in d.lines {
    out.append(l.pieces)
  }
  out
}

///|
fn silhouette_pieces(d : Drawing) -> Array[Piece] {
  let out = []
  for l in d.lines {
    if l.source is Silhouette(..) {
      out.append(l.pieces)
    }
  }
  out
}

///|
/// The edge whose ends (or, closed, whose point at a half) are these.
fn edge_between(b : @brep.Brep, p : Vec3, q : Vec3) -> Int32 raise {
  for i, e in b.edges {
    let a = b.vertices[e.vertices.0].point
    let c = b.vertices[e.vertices.1].point
    if (a.dist(p) < 1.0e-9 && c.dist(q) < 1.0e-9) ||
      (a.dist(q) < 1.0e-9 && c.dist(p) < 1.0e-9) {
      return i
    }
  }
  fail("no edge from \{p.x},\{p.y},\{p.z} to \{q.x},\{q.y},\{q.z}")
}

///|
fn edge_line(d : Drawing, placement : Int32, edge : Int32) -> Line raise {
  for l in d.lines {
    if l.placement == placement && l.source is Edge(edge=e, ..) && e == edge {
      return l
    }
  }
  fail("edge \{edge} is not drawn")
}

///|
fn seg_at(g : @values.Seg2, t : Double) -> Vec2 {
  @geom.seg_point_at(g, t)
}

///|
fn length2(v : Vec2) -> Double {
  @det.hypot(v.x, v.y)
}

///|
test "iso cube hides the three back edges" {
  let cube = cuboid(vec3_zero, vec3(1.0, 1.0, 1.0))
  let d = draw([drawn_body(cube)], view_along(vec3(-1.0, -1.0, -1.0)))
  let hidden = []
  for l in d.lines {
    guard l.source is Edge(edge~, ..) else { fail("a box has no silhouettes") }
    let state = l.pieces[0].visibility
    assert_true(l.pieces.all(p => p.visibility == state))
    if state == Hidden {
      hidden.push(edge)
    }
  }
  hidden.sort()
  let o = vec3_zero
  let want = [
    edge_between(cube, o, vec3(1.0, 0.0, 0.0)),
    edge_between(cube, o, vec3(0.0, 1.0, 0.0)),
    edge_between(cube, o, vec3(0.0, 0.0, 1.0)),
  ]
  want.sort()
  assert_eq(hidden, want)
}

///|
test "a box in front hides the middle of an edge" {
  let back = cuboid(vec3_zero, vec3(1.0, 1.0, 1.0))
  let front = cuboid(vec3(0.5, -2.0, 0.25), vec3(1.5, -1.0, 0.75))
  let d = draw(
    [drawn_body(back), drawn_body(front)],
    view_along(vec3(0.0, 1.0, 0.0)),
  )
  let edge = edge_between(back, vec3(1.0, 0.0, 0.0), vec3(1.0, 0.0, 1.0))
  let line = edge_line(d, 0, edge)
  assert_eq(line.pieces.length(), 3)
  let middle = line.pieces[1]
  assert_eq(middle.visibility, Hidden)
  assert_true(
    (middle.t.0 - 0.25).abs() < 1.0e-12 && (middle.t.1 - 0.75).abs() < 1.0e-12,
  )
  assert_eq(line.pieces[0].visibility, Visible)
  assert_eq(line.pieces[2].visibility, Visible)
}

///|
test "a hidden edge under a visible edge is hidden" {
  let cube = cuboid(vec3_zero, vec3(10.0, 10.0, 10.0))
  let d = draw([drawn_body(cube)], view_along(vec3(-1.0, -1.0, -0.5)))
  for x in [0.0, 10.0] {
    for y in [0.0, 10.0] {
      let edge = edge_between(cube, vec3(x, y, 0.0), vec3(x, y, 10.0))
      let want = if x == 0.0 && y == 0.0 { Hidden } else { Visible }
      let line = edge_line(d, 0, edge)
      assert_true(!line.pieces.is_empty())
      for p in line.pieces {
        assert_eq(p.visibility, want)
      }
    }
  }
}

///|
test "two touching boxes draw each shared edge once" {
  let a = cuboid(vec3_zero, vec3(10.0, 10.0, 10.0))
  let b = cuboid(vec3(10.0, 0.0, 0.0), vec3(20.0, 10.0, 10.0))
  let d = draw(
    [drawn_body(a), drawn_body(b)],
    view_along(vec3(-1.0, -0.7, -0.5)),
  )
  assert_eq(d.stats.uncertain_uncovered, 0)
  let uncovered = (l : Line) => {
    l.pieces.filter(p => !p.covered).fold(init=0.0, (s, p) => s + p.t.1 - p.t.0)
  }
  let c = (y : Double, z : Double) => vec3(10.0, y, z)
  for
    ends in [
      (c(0.0, 0.0), c(10.0, 0.0)),
      (c(0.0, 10.0), c(10.0, 10.0)),
      (c(0.0, 0.0), c(0.0, 10.0)),
      (c(10.0, 0.0), c(10.0, 10.0)),
    ] {
    let once = uncovered(edge_line(d, 0, edge_between(a, ends.0, ends.1))) +
      uncovered(edge_line(d, 1, edge_between(b, ends.0, ends.1)))
    assert_true((once - 1.0).abs() < 1.0e-9)
  }
}

///|
/// The two sides of a cylinder's outline are drawn as lines at x = -10 and 10, `rise` long each.
fn check_sides(d : Drawing, rise : Double, tol : Double) -> Unit raise {
  let sil = silhouette_pieces(d)
  assert_true(!sil.is_empty())
  let mut left = 0.0
  let mut right = 0.0
  for p in sil {
    assert_eq(p.accuracy, Analytic)
    assert_eq(p.visibility, Visible)
    for g in p.geometry {
      guard g is Line(a~, b~) else { fail("a silhouette ruling is a line") }
      assert_true(
        (a.x.abs() - 10.0).abs() < 1.0e-12 && (a.x - b.x).abs() < 1.0e-12,
      )
      if a.x < 0.0 {
        left += (b.y - a.y).abs()
      } else {
        right += (b.y - a.y).abs()
      }
    }
  }
  assert_true((left - rise).abs() < tol && (right - rise).abs() < tol)
  assert_eq(d.stats.uncertain_uncovered, 0)
  assert_true(d.unsupported.is_empty())
}

///|
test "a cylinder seen from the side has exact silhouette lines" {
  let def = drawn_body(cylinder(10.0, 30.0))
  for dir in [vec3(1.0, 0.0, -0.3), vec3(0.0, 1.0, -0.3)] {
    let view = view_along(dir)
    check_sides(draw([def], view), 30.0 * view.y.z, 1.0e-9)
  }
  let low = drawn_body(cylinder(10.0, 0.05))
  check_sides(draw([low], view_along(vec3(0.0, -1.0, 0.0))), 0.05, 1.0e-6)
}

///|
test "a sphere's outline is exact conic arcs in any view" {
  let def = drawn_body(@primitives.make_sphere(vec3_zero, 10.0).brep)
  let views = [
    view_along(vec3(1.0, 2.0, 3.0)),
    View::new(vec3(0.0, 0.0, -1.0), vec3(0.0, 1.0, 0.0)),
    view_along(vec3(-0.3, 1.0, 0.1)),
  ]
  for view in views {
    let d = draw([def], view)
    let mut turned = 0.0
    for p in silhouette_pieces(d) {
      assert_eq(p.accuracy, Analytic)
      for g in p.geometry {
        guard g is Conic(w~, ..) else { fail("a ball's outline is conic arcs") }
        for k in 0..<=16 {
          let q = seg_at(g, k.to_double() / 16.0)
          assert_true((length2(q) - 10.0).abs() < 1.0e-9)
        }
        if p.visibility == Visible && !p.covered {
          turned += 2.0 * @det.acos(w)
        }
      }
    }
    assert_true((turned - TAU).abs() < 1.0e-9)
    assert_eq(d.stats.uncertain_uncovered, 0)
  }
}

///|
test "a torus seen face on is drawn at both equators" {
  let def = drawn_body(@primitives.make_torus(vec3_zero, 20.0, 5.0).brep)
  let d = draw([def], View::new(vec3(0.0, 0.0, -1.0), vec3(0.0, 1.0, 0.0)))
  let mut outer = false
  let mut inner = false
  for p in all_pieces(d) {
    if p.visibility != Visible || p.covered {
      continue
    }
    for g in p.geometry {
      for k in 0..<=8 {
        let r = length2(seg_at(g, k.to_double() / 8.0))
        let out = (r - 25.0).abs() < 1.0e-9
        let in_ = (r - 15.0).abs() < 1.0e-9
        assert_true(out || in_)
        outer = outer || out
        inner = inner || in_
      }
    }
  }
  assert_true(outer && inner)
  assert_eq(d.stats.silhouettes, 2)
  assert_eq(d.stats.uncertain_uncovered, 0)
}

///|
test "an edge under a torus is hidden where the tube covers it" {
  let t = drawn_body(@primitives.make_torus(vec3_zero, 20.0, 5.0).brep)
  let bar = cuboid(vec3(-40.0, -1.0, -12.0), vec3(40.0, 1.0, -10.0))
  let d = draw(
    [t, drawn_body(bar)],
    View::new(vec3(0.0, 0.0, -1.0), vec3(0.0, 1.0, 0.0)),
  )
  let p = vec3(-40.0, 1.0, -10.0)
  let q = vec3(40.0, 1.0, -10.0)
  let hidden = []
  for p in edge_line(d, 1, edge_between(bar, p, q)).pieces {
    if p.visibility == Hidden {
      let a = p.t.0 * 80.0 - 40.0
      let b = p.t.1 * 80.0 - 40.0
      hidden.push((a.abs().fmin(b.abs()), a.abs().fmax(b.abs())))
    }
  }
  assert_eq(hidden.length(), 2)
  for h in hidden {
    assert_true((h.0 - (224.0 : Double).sqrt()).abs() < 1.0e-9)
    assert_true((h.1 - (624.0 : Double).sqrt()).abs() < 1.0e-9)
  }
  assert_eq(d.stats.uncertain_uncovered, 0)
}

///|
test "a torus seen obliquely spans its outer diameter" {
  let def = drawn_body(@primitives.make_torus(vec3_zero, 20.0, 5.0).brep)
  for tilt in [0.3, 1.0, 3.0] {
    let d = draw([def], view_along(vec3(0.0, 1.0, -tilt)))
    assert_eq(d.stats.uncertain_uncovered, 0)
    let mut dev = 0.0
    let mut lo = MAX
    let mut hi = -MAX
    for p in all_pieces(d) {
      if p.visibility != Visible || p.covered {
        continue
      }
      if p.accuracy is Sampled(x) {
        dev = dev.fmax(x)
      }
      for g in p.geometry {
        for s in [0.0, 0.5, 1.0] {
          let q = seg_at(g, s)
          lo = lo.fmin(q.x)
          hi = hi.fmax(q.x)
        }
      }
    }
    assert_true(dev < 1.0e-3)
    assert_true((hi - 25.0).abs() < 1.0e-3 && (lo + 25.0).abs() < 1.0e-3)
  }
}

///|
test "a cone in a front view has exact outline rulings and edge-on circles" {
  let up = vec3(0.0, 0.0, 1.0)
  let cone = @primitives.make_cone(vec3_zero, up, 5.0, 10.0, 20.0).brep
  let d = draw([drawn_body(cone)], view_along(vec3(0.0, 1.0, 0.0)))
  assert_eq(d.stats.uncertain_uncovered, 0)
  let mut rulings = 0
  for p in silhouette_pieces(d) {
    assert_eq(p.visibility, Visible)
    assert_eq(p.accuracy, Analytic)
    for g in p.geometry {
      guard g is Line(a~, b~) else { fail("a ruling is a line") }
      let (a, b) = if a.y <= b.y { (a, b) } else { (b, a) }
      assert_true(a.y.abs() < 1.0e-9 && (b.y - 20.0).abs() < 1.0e-9)
      assert_true(
        (a.x.abs() - 5.0).abs() < 1.0e-9 && (b.x.abs() - 10.0).abs() < 1.0e-9,
      )
      rulings += 1
    }
  }
  assert_eq(rulings, 2)
  for rim in [(0.0, 5.0), (20.0, 10.0)] {
    let (y, half) = rim
    let mut drawn = 0.0
    for l in d.lines {
      if l.source is Edge(..) {
        for p in l.pieces {
          for g in p.geometry {
            let a = seg_at(g, 0.0)
            let b = seg_at(g, 1.0)
            if p.visibility == Visible &&
              !p.covered &&
              (a.y - y).abs() < 1.0e-9 &&
              (b.y - y).abs() < 1.0e-9 {
              drawn += (b.x - a.x).abs()
            }
          }
        }
      }
    }
    assert_true((drawn - 2.0 * half).abs() < 1.0e-6)
  }
}

///|
test "a part far from the origin draws the same as at the origin" {
  let def = drawn_body(cylinder(10.0, 30.0))
  let view = view_along(vec3(-1.0, -0.7, -0.4))
  let base = all_pieces(draw([def], view))
  for t in [vec3(1.0e5, 2.0e5, -3.0e5), vec3(1.0e7, 2.0e7, -3.0e7)] {
    let moved = all_pieces(
      hidden_lines([def], [placed_at(0, t)], view, Options::new()),
    )
    assert_eq(moved.length(), base.length())
    let shift = view.screen(t)
    let tol = 1.0e-15 * (t.x.abs() + t.y.abs() + t.z.abs()) + 1.0e-9
    for i, a in base {
      let b = moved[i]
      assert_eq(a.visibility, b.visibility)
      assert_eq(a.covered, b.covered)
      assert_eq(a.geometry.length(), b.geometry.length())
      for j, g in a.geometry {
        for s in [0.0, 0.5, 1.0] {
          let p = seg_at(g, s)
          let q = seg_at(b.geometry[j], s)
          assert_true((q.x - shift.0 - p.x).abs() < tol)
          assert_true((q.y - shift.1 - p.y).abs() < tol)
        }
      }
    }
  }
}

///|
/// A round block of radius 20 and height 20 about Z with a blind hole of radius 7.5 down to `floor`.
fn blind_hole_block(floor : Double) -> @brep.Brep raise {
  let at = (x : Double, y : Double) => vec2_of((x, y))
  let corners = [
    at(0.0, 0.0),
    at(20.0, 0.0),
    at(20.0, 20.0),
    at(7.5, 20.0),
    at(7.5, floor),
    at(0.0, floor),
  ]
  let n = corners.length()
  let segs = corners.mapi((i, a) => {
    @values.Seg2::Line(a~, b=corners[(i + 1) % n])
  })
  let plane : @values.Plane = {
    origin: vec3_zero,
    x: vec3(1.0, 0.0, 0.0),
    y: vec3(0.0, 0.0, 1.0),
  }
  @primitives.revolve_region(
    plane,
    { outer: { segs, }, holes: [], },
    at(0.0, 0.0),
    at(0.0, 1.0),
    TAU,
  ).brep
}

///|
test "the flat bottom of a blind hole is hidden in the side views" {
  for floor in [8.0, 5.1, 10.0] {
    let block = blind_hole_block(floor)
    let def = drawn_body(block)
    for
      seen in [
        (vec3(0.0, 1.0, 0.0), vec3_zero),
        (vec3(0.0, 1.0, 0.0), vec3(12345.6, -9876.5, 3456.7)),
        (vec3(0.0, -1.0, 0.0), vec3_zero),
        (vec3(1.0, 0.0, 0.0), vec3_zero),
        (vec3(0.6, 0.8, 0.0), vec3_zero),
        (vec3(0.6, 0.8, 0.0), vec3(-7654.3, 8765.4, 23456.7)),
        (vec3(-0.28, 0.96, 0.0), vec3_zero),
      ] {
      let d = hidden_lines(
        [def],
        [placed_at(0, seen.1)],
        view_along(seen.0),
        Options::new(),
      )
      let mut drawn = 0.0
      for i, e in block.edges {
        let v = block.vertices[e.vertices.0].point
        if e.vertices.0 != e.vertices.1 ||
          (v.z - floor).abs() > 1.0e-9 ||
          (@det.hypot(v.x, v.y) - 7.5).abs() > 1.0e-9 {
          continue
        }
        for p in edge_line(d, 0, i).pieces {
          assert_eq(p.visibility, Hidden)
          if !p.covered {
            for g in p.geometry {
              drawn += (seg_at(g, 0.0).x - seg_at(g, 1.0).x).abs()
            }
          }
        }
      }
      assert_true((drawn - 15.0).abs() < 1.0e-6)
    }
  }
}

///|
/// A piece of an edge-on line from screen x `x0` to `x1` at y = 2, as the geometry step leaves it.
fn flat_piece(
  t : Pair,
  visibility : Visibility,
  covered : Bool,
  x0 : Double,
  x1 : Double,
) -> Piece {
  {
    ..Piece::new(t, visibility, Analytic),
    covered,
    geometry: [Line(a=vec2_of((x0, 2.0)), b=vec2_of((x1, 2.0)))],
    points: [(x0, 2.0), (x1, 2.0)],
  }
}

///|
/// What `join_edge_on` leaves of `pieces`: each uncovered piece's visibility and screen x range.
fn joined(pieces : Array[Piece]) -> Array[(Visibility, Double, Double)] {
  let line : Line = {
    placement: 0,
    source: Edge(edge=0, tangent=false),
    pieces,
  }
  join_edge_on(line, 1.0e-9)
  let out = line.pieces
    .filter(p => !p.covered)
    .map(p => {
      let a = seg_at(p.geometry[0], 0.0).x
      let b = seg_at(p.geometry[0], 1.0).x
      (p.visibility, a.fmin(b), a.fmax(b))
    })
  stable_sort(out, (x, y) => total_cmp(x.1, y.1))
  out
}

///|
test "an edge-on line's visible run wins over what lies under it" {
  let v = Visible
  let u = Uncertain
  let h = Hidden
  assert_eq(
    joined([
      flat_piece((0.0, 3.0), v, false, -5.0, 5.0),
      flat_piece((3.0, 6.0), h, false, 10.0, -10.0),
    ]),
    [(h, -10.0, -5.0), (v, -5.0, 5.0), (h, 5.0, 10.0)],
  )
  assert_eq(
    joined([
      flat_piece((0.0, 2.0), u, false, -10.0, 0.0),
      flat_piece((2.0, 4.0), v, false, -2.0, 3.0),
      flat_piece((4.0, 6.0), h, false, -10.0, 10.0),
    ]),
    [(u, -10.0, -2.0), (v, -2.0, 3.0), (h, 3.0, 10.0)],
  )
  // A covered piece stays as it is and takes no part.
  assert_eq(
    joined([
      flat_piece((0.0, 3.0), v, false, -5.0, 5.0),
      flat_piece((3.0, 6.0), v, true, -10.0, 10.0),
    ]),
    [(v, -5.0, 5.0)],
  )
}

///|
test "an edge-on circle is one line, drawn once" {
  let body = cylinder(10.0, 30.0)
  let def = drawn_body(body)
  for
    dir in [
      vec3(1.0, 0.0, 0.0),
      vec3(-1.0, 0.0, 0.0),
      vec3(0.0, 1.0, 0.0),
      vec3(0.0, -1.0, 0.0),
      vec3(0.6, 0.8, 0.0),
    ] {
    let d = draw([def], view_along(dir))
    let mut rims = 0
    for i, e in body.edges {
      if e.vertices.0 != e.vertices.1 {
        continue
      }
      rims += 1
      let drawn = edge_line(d, 0, i).pieces.filter(p => !p.covered)
      assert_eq(drawn.length(), 1)
      assert_eq(drawn[0].visibility, Visible)
      let g = drawn[0].geometry[0]
      let length = (seg_at(g, 0.0).x - seg_at(g, 1.0).x).abs()
      assert_true((length - 20.0).abs() < 1.0e-9)
    }
    assert_eq(rims, 2)
  }
}

///|
test "bad placements, views and options are refused" {
  let def = drawn_body(cuboid(vec3_zero, vec3(1.0, 1.0, 1.0)))
  let view = view_along(vec3(0.0, 1.0, 0.0))
  let o = Placement::unmoved(0)
  let mirrored : Placement = {
    ..o,
    rotation: (vec3(-1.0, 0.0, 0.0), o.rotation.1, o.rotation.2),
  }
  let refused = (scene : Array[Placement], opts : Options) => {
    hidden_lines([def], scene, view, opts) |> ignore
    ""
  }
  inspect(
    refused([mirrored], Options::new()) catch {
      e => e.message()
    },
    content="hidden lines: invalid placement (not a rotation and translation)",
  )
  inspect(
    refused([Placement::unmoved(1)], Options::new()) catch {
      e => e.message()
    },
    content="hidden lines: invalid placement body index",
  )
  inspect(
    refused([o], { ..Options::new(), max_rays: 3, }) catch {
      e => e.message()
    },
    content="hidden lines: ray budget exceeded",
  )
  inspect(
    refused([o], { ..Options::new(), max_tracks: 3, }) catch {
      e => e.message()
    },
    content="hidden lines: curve budget exceeded",
  )
}

///|
test "a ray along the wall of a cylinder crosses it nowhere for certain" {
  let body = drawn_body(cylinder(4.5, 59.0))
  for face in body.faces {
    guard face.analytic is Cylinder(p~, r~, ..) else { continue }
    let middle = { ..p, z: 0.0, }
    // The axis as a body turned into its place has it: a rounding off the direction of sight.
    let wall = Cylinder(p=middle, a=vec3(3.0e-17, -2.0e-17, 1.0), r~)
    let hits : Array[Hit] = []
    for i in 0..<720 {
      let t = i.to_double() * 0.0087
      let from = middle + vec3(r * @det.cos(t), r * @det.sin(t), -29.0)
      face.surface.ray_as(wall, from, vec3(0.0, 0.0, 1.0), (1.0e-4, 58.0), hits)
    }
    assert_true(!hits.is_empty() && hits.all(h => h.grazing))
    // Across the wall it is crossed as ever.
    hits.clear()
    face.surface.ray_as(wall, middle, vec3(1.0, 0.0, 0.0), (0.0, 9.0), hits)
    assert_true(
      hits is [{ grazing: false, lam, .. }] && (lam - 4.5).abs() < 1.0e-12,
    )
  }
}

///|
test "a circle a rounding beside a face's end runs along its boundary" {
  let body = drawn_body(cylinder(4.5, 59.0))
  for face in body.faces {
    guard face.analytic is Cylinder(p~, r~, ..) else { continue }
    // The circle `off` past the end of the wall, turned by `tilt` about x.
    let ranges = (off : Double, tilt : Double) => {
      let (sin, cos) = @det.sin_cos(tilt)
      let circle = C3::Arc(
        o={ ..p, z: 29.5 + off, },
        x=vec3(1.0, 0.0, 0.0),
        y=vec3(0.0, cos, sin),
        r=(r, r),
        range=(0.0, TAU),
      )
      ranges_along_boundary(circle, face.surface, face.trim)
    }
    assert_eq(ranges(6.0e-6, 0.0), [(0.0, TAU)])
    assert_eq(ranges(1.0e-3, 0.0), [])
    // One that only crosses the end.
    assert_eq(ranges(0.0, 0.1), [])
  }
}

///|
test "only real gaps between the ranges held are left free" {
  assert_eq(gaps((0.0, 6.0), [(1.0, 2.0), (2.05, 6.0)], 0.1), [(0.0, 1.0)])
  assert_eq(gaps((0.0, 6.0), [], 0.1), [(0.0, 6.0)])
  assert_eq(gaps((1.0, 2.0), [(0.0, 1.5), (4.0, 5.0)], 0.1), [(1.5, 2.0)])
}

///|
test "a point on the line of a side beyond its end is outside" {
  let box = @primitives.make_box(vec3_zero, vec3(3.0, 2.0, 1.0))
  let mut wrong = 0
  let mut asked = 0
  for turn in 1..<60 {
    let axis = vec3(0.3, 0.5 + turn.to_double() * 0.01, 0.8)
      .normalized()
      .unwrap()
    let motion = @primitives.motion(
      vec3(0.375, -1.2, 0.7),
      axis,
      vec3(0.1, 0.2, 0.3),
      turn.to_double() * 0.11,
    )
    let body = drawn_body(@primitives.transform(box, motion).brep)
    for face in body.faces {
      for chord in face.trim.boundary_chords() {
        let (a, b) = chord
        for t in [-0.3, -0.01, 1.01, 1.3] {
          let p = a + (b - a).scale(t)
          guard face.surface.inverse(p, None) is Some(uv) else { continue }
          asked += 1
          if !(face.trim.contains(uv) is Some(false)) {
            wrong += 1
          }
        }
      }
    }
  }
  assert_true(asked > 5000)
  assert_eq(wrong, 0)
}
