// The tests of `solidcore-tess/src/mesher/edges.rs`, and those of the sampling in
// `mesher/tests.rs`.

///|
/// A direction's angle does not depend on its length: a derivative of 1e160 along a chord
/// turns 0 from it, not a quarter turn (its squared length overflowed before), and the angles
/// of ordinary and tiny vectors are kept. A direction that is not finite, also with one NaN
/// component, turns 0 (none is known), never NaN.
test "a_turn_is_the_same_whatever_the_lengths" {
  let x = v3(1.0, 0.0, 0.0)
  assert_eq(turn(v3(1.0e160, 0.0, 0.0), x), 0.0)
  assert_true((turn(v3(0.0, 1.0e160, 0.0), x) - FRAC_PI_2).abs() < 1.0e-12)
  assert_true((turn(v3(1.0e-300, 1.0e-300, 0.0), x) - PI / 4.0).abs() < 1.0e-12)
  // A subnormal direction is still a direction.
  assert_eq(turn(v3(1.0e-310, 0.0, 0.0), x), 0.0)
  assert_eq(turn(v3(inf, 0.0, 0.0), x), 0.0)
  assert_eq(turn(v3(@double.not_a_number, 1.0, 0.0), x), 0.0)
}

///|
fn edge_ends(b : @brep.Brep, ei : Int32) -> (@values.Vec3, @values.Vec3) {
  let v = b.edges[ei].vertices
  (b.vertices[v.0].point, b.vertices[v.1].point)
}

///|
fn is_straight(b : @brep.Brep, ei : Int32) -> Bool {
  b.edges[ei].curve is Line(..)
}

///|
/// `b` with vertex `v` moved.
fn with_vertex(b : @brep.Brep, v : Int32, point : @values.Vec3) -> @brep.Brep {
  {
    ..b,
    vertices: b.vertices.mapi((i, old) => {
      if i == v {
        { ..old, point, }
      } else {
        old
      }
    }),
  }
}

///|
test "a_line_with_no_side_limit_keeps_both_finite_vertices" {
  let b = record(f_cylinder_r10_h5)
  let mut edge = 0
  while !is_straight(b, edge) {
    edge += 1
  }
  let (a, z) = b.edges[edge].vertices
  let want = [v3(-1.0e200, 0.0, 0.0), v3(1.0e200, 0.0, 0.0)]
  let b = with_vertex(with_vertex(b, a, want[0]), z, want[1])
  let rules = chord_alone(0.01)
  assert_eq(sample_edge(b, edge, rules, inf).points, want)
  let b = with_vertex(b, z, v3(inf, 0.0, 0.0))
  let refused = try {
    sample_edge(b, edge, rules, inf) |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(refused)
}

///|
test "circle_edges_are_within_tolerance_and_end_on_vertices" {
  let b = record(f_cylinder_r10_h5)
  for tol in [0.1, 0.01, 0.001] {
    for ei in 0..<b.edges.length() {
      let pts = sample_edge(b, ei, chord_alone(tol), inf).points
      let n = pts.length()
      let (front, back) = edge_ends(b, ei)
      assert_eq(pts[0], front)
      assert_eq(pts[n - 1], back)
      if is_straight(b, ei) {
        assert_eq(n, 2)
        continue
      }
      // Circle of radius 10: every chord's middle sags at most `tol` (plus rounding).
      for i in 1..<n {
        let m = (pts[i - 1] + pts[i]).scale(0.5)
        assert_true(10.0 - (m.x * m.x + m.y * m.y).sqrt() <= tol * 1.0001)
      }
    }
  }
}

///|
test "edges_are_split_to_the_side_length_and_turn" {
  let b = record(f_cylinder_r10_h5)
  // A coarse tolerance alone would leave a few long chords; a 30° facet angle keeps every
  // side within 30° of arc: at least 12 around each of the two circles.
  let mut sides = 0
  for ei in 0..<b.edges.length() {
    let pts = sample_edge(b, ei, chord_alone(1.0), 1.2).points
    let n = pts.length()
    for i in 1..<n {
      assert_true(pts[i - 1].dist(pts[i]) <= 1.2 + 1.0e-9)
    }
    // The ends are the vertices' own points, to the last bit.
    let (front, back) = edge_ends(b, ei)
    assert_eq(pts[0], front)
    assert_eq(pts[n - 1], back)
    if is_straight(b, ei) {
      // 5 mm in sides of at most 1.2: five equal sides.
      assert_eq(n, 6)
    } else {
      let rules : Rules = { tol: 5.0, max_len: inf, turn: thirty, }
      sides += sample_edge(b, ei, rules, inf).segments()
    }
  }
  assert_true(sides >= 24)
}

///|
/// The nodes of every edge where two curved faces meet carry their curve parameters: each
/// face's pcurve of the edge puts each node on that face's surface, at the node.
test "edge_nodes_carry_their_parameters_on_both_faces" {
  // A pin with a cross hole cut through it.
  let b = record(f_cylinder_with_cross_hole)
  let flat = (f : Int32) => b.faces[f].surface is (Plane(..) | PlaneThrough(..))
  let mut edges = 0
  let mut checked = 0
  for ei, e in b.edges {
    if e.uses.length() != 2 || e.uses.iter().any(u => flat(u.face)) {
      continue
    }
    let n = sample_edge(b, ei, chord_alone(0.01), inf)
    edges += 1
    for u in e.uses {
      let face = b.faces[u.face]
      guard! face.loops[u.loop_] is Edges(edges~)
      guard! pcurve_of(edges[u.position].pcurve) is Some(pcurve)
      let (s, map) = eval_face(u.face, face)
      for i, t in n.params {
        guard! pcurve.derivs(t) is Some((q, _))
        let p = at(s, map.to_eval(v2(q.x, q.y)))
        assert_true(p.dist(n.points[i]) < 1.0e-6 + e.tolerance)
        checked += 1
      }
    }
  }
  assert_true(edges > 0 && checked > 20)
}

///|
/// #35050: when a long curved edge reaches `MAX_EDGE_NODES`, worst-first bisection distributes
/// nodes evenly across the whole parameter range instead of refining only the start and leaving
/// multi-turn chords on the tail.
test "capped_bisection_distributes_nodes_across_the_whole_curve" {
  let at = (t : Double) => {
    let a = 40.3 * TAU * t
    v3(11.0 * @det.cos(a), 11.0 * @det.sin(a), 200.0 * t)
  }
  let nodes = bisect_at(
    t => at(t),
    _ => None,
    (0.0, 1.0),
    (at(0.0), at(1.0)),
    1,
    chord_alone(2.5e-4),
    (_, _) => inf,
  )
  assert_eq(nodes.points.length(), MAX_EDGE_NODES)
  let quarters = [0, 0, 0, 0]
  for i, t in nodes.params {
    assert_true(i == 0 || nodes.params[i - 1] < t)
    quarters[(t * 4.0).to_int().min(3)] += 1
  }
  guard! nodes.capped is Some((Nodes, sag))
  assert_true(sag < 1.0e-3)
  assert_true(quarters.all(n => n >= MAX_EDGE_NODES / 8))
}

///|
/// #33085: four whole turns of a coil (radius 8, lead 5, the crest helix of the reported ball
/// screw) taken from one segment, at the display's chord of 0.8 mm and its facet angle. Its
/// quarter points and middle fall at whole turns, back on the chord, so on points alone the four
/// turns stayed one 20 mm chord through the coil. With the coil's direction at the middle
/// checked, every chord stays within the tolerance of the coil along its whole length (checked at
/// 64 points of each), and no chord spans more than a quarter turn: with the facet angle, and
/// without it, as a crowded face's relaxed rules sample its edges.
test "a_coil_taken_whole_turns_at_a_time_is_followed_by_its_chords" {
  let point = (t : Double) => {
    v3(8.0 * @det.cos(TAU * t), 5.0 * t, 8.0 * @det.sin(TAU * t))
  }
  let direction = (t : Double) => {
    Some(v3(-8.0 * TAU * @det.sin(TAU * t), 5.0, 8.0 * TAU * @det.cos(TAU * t)))
  }
  let (tol, turn) = tolerance_rules(
    { chord: 0.8, angle: Some(DisplayQuality::Normal.angle()), },
    0.0,
  )
  let ends = (point(0.0), point(4.0))
  for turn in [turn, None] {
    let rules : Rules = { tol, max_len: inf, turn, }
    let nodes = bisect_at(
      t => point(t),
      direction,
      (0.0, 4.0),
      ends,
      1,
      rules,
      (_, _) => inf,
    )
    assert_true(nodes.capped is None)
    let mut worst = 0.0
    for i in 1..<nodes.params.length() {
      let a = nodes.params[i - 1]
      let span = nodes.params[i] - a
      assert_true(span <= 0.25 + 1.0e-9)
      for k in 0..<65 {
        worst = worst.fmax(
          point(a + span * k.to_double() / 64.0).dist_to_segment(
            nodes.points[i - 1],
            nodes.points[i],
          ),
        )
      }
    }
    assert_true(worst <= tol * (1.0 + 1.0e-9))
    assert_true(nodes.points.length() > 4 * 4)
    // With no direction the four turns stay one chord: the rule alone splits it.
    let undirected = bisect_at(
      t => point(t),
      _ => None,
      (0.0, 4.0),
      ends,
      1,
      rules,
      (_, _) => inf,
    )
    assert_eq(undirected.points.length(), 2)
  }
}

///|
/// A circle's edges are sampled without its direction: the point rules alone give the same
/// nodes, to the last bit, as with the direction at every middle, for arcs from a hundredth of a
/// turn to a whole one, at any place along the parameter (`warp`: the middle parameter off the
/// arc's middle, as a rational spline's is), from flat to finely divided, with the facet angle
/// and without it.
test "an_arc_is_divided_the_same_with_and_without_its_direction" {
  let mut most = 0
  for r in [0.01, 1.0, 2.5, 400.0] {
    for tol in [1.0e-3, 0.03, 0.3, 5.0] {
      let (chord, facet) = tolerance_rules(
        { chord: tol, angle: Some(DisplayQuality::Normal.angle()), },
        0.0,
      )
      guard! facet is Some(whole)
      for turn in [facet, whole.relaxed(1), None] {
        for share in [0.01, 0.1, 0.25, 0.4, 0.5, 0.7, 0.99, 1.0] {
          for warp in [0.0, 0.05, 0.3] {
            let angle = (t : Double) => TAU * share * (t + warp * t * (1.0 - t))
            let speed = (t : Double) => {
              TAU * share * (1.0 + warp * (1.0 - 2.0 * t))
            }
            let point = (t : Double) => {
              v3(r * @det.cos(angle(t)), r * @det.sin(angle(t)), 0.0)
            }
            let along = (t : Double) => {
              Some(
                v3(-r * @det.sin(angle(t)), r * @det.cos(angle(t)), 0.0).scale(
                  speed(t),
                ),
              )
            }
            let rules : Rules = { tol: chord, max_len: inf, turn, }
            let nodes = (direction : (Double) -> @values.Vec3?) => {
              let n = bisect_at(
                t => point(t),
                direction,
                (0.0, 1.0),
                (point(0.0), point(1.0)),
                if share == 1.0 {
                  4
                } else {
                  1
                },
                rules,
                (_, _) => inf,
              )
              assert_true(n.capped is None)
              n.params
            }
            let with_it = nodes(along)
            assert_eq(with_it, nodes(_ => None))
            most = most.max(with_it.length())
          }
        }
      }
    }
  }
  assert_true(most > 32)
}

///|
/// An edge bent sharply at a corner no halving reaches (a spline turning back on itself at a
/// third of its parameter) is halved at the corner until the depth bound: there its chords
/// follow it to a hair, but no segment across the corner turns less than a quarter turn.
test "an_edge_stopped_at_its_depth_bound_is_within_its_tolerance" {
  let b = record(f_box_10x6x4)
  let bent : @brep.Edge = {
    ..b.edges[2],
    curve: Spline(knots=[0.0, 0.0, 1.0 / 3.0, 1.0, 1.0], points=[
      v3(10.0, 0.0, 4.0),
      v3(10.0, 2.0, 20.0),
      v3(10.0, 6.0, 4.0),
    ]),
    nurbs: None,
  }
  let b = { ..b, edges: b.edges.mapi((i, e) => if i == 2 { bent } else { e }), }
  guard! sample_edge(b, 2, chord_alone(0.01), inf).capped is Some((Depth, sag))
  assert_true(sag <= 0.01)
}

///|
/// Each rule of a stopped chord shows in its excess alone: a chord within every other rule that
/// breaks just one has an excess above 1 from that rule, and below 1 with it left out. Here the
/// direction across the chord (0.75 quarter turn against half a quarter turn: 1.5), the bend past
/// the facet angle (0.3 rad against 0.1: 3), and the turn across the chord past the facet angle
/// (0.3 rad against 0.1: 3), each with every other measure well inside its limit.
test "a_stopped_chords_excess_counts_each_rule_on_its_own" {
  let quiet : Chord = {
    length: 0.1,
    sag: 1.0e-4,
    bend: 0.0,
    across: 0.0,
    across_sag: 0.0,
  }
  let angle : Turn? = Some({ angle: 0.1, floor: 1.0e-6, })
  let of = (t : Turn?, c : Chord) => excess(t, 0.01, 1.0, c)
  assert_true(of(angle, quiet) < 0.2)
  let direction = { ..quiet, across: 0.75 * FRAC_PI_2, }
  assert_true((of(None, direction) - 1.5).abs() < 1.0e-6)
  let bent = { ..quiet, bend: 0.3, }
  assert_true((of(angle, bent) - 3.0).abs() < 1.0e-9)
  assert_true(of(None, bent) < 1.0)
  let across = { ..quiet, across: 0.3, across_sag: 1.0e-3, }
  assert_true((of(angle, across) - 3.0).abs() < 1.0e-9)
  assert_true(of(None, across) < 1.0)
}

///|
/// The nearest chord is found however long it is: a 10 km chord beside 50,000 short ones
/// answers a point 0.5 off it with 0.5 (after the original's
/// `the_chord_index_finds_a_chord_too_long_to_file_everywhere`, whose index this port hasn't).
test "the nearest chord is found however long it is" {
  let chords = (points : Array[@values.Vec3]) => {
    let bounds = Bounds::new()
    for p in points {
      bounds.add(p)
    }
    EdgeChords::{ edge: 0, points, bounds, }
  }
  let long = chords([v3(0.0, 0.0, 0.0), v3(1.0e7, 0.0, 0.0)])
  let short = chords(
    Array::makei(50001, i => v3(i.to_double() * 1.0e-3, 1.0e6, 0.0)),
  )
  for x in [1220.0, 5.0e6, 9.9999e6] {
    let p = [v3(x, 0.5, 0.0)]
    let found = nearest(p, long, nearest(p, short, 1.0))
    assert_true((found - 0.5).abs() < 1.0e-9)
  }
}
