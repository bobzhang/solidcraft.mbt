// The tests of `solidcore-tess/src/mesher/tangle.rs`, and those of the crossings in
// `mesher/tests.rs`.

///|
test "crossing_chords_are_found_and_touching_ones_are_not" {
  let cross = (a, b, c, d) => {
    let v = (p : (Double, Double)) => v2(p.0, p.1)
    segments_cross(v(a), v(b), v(c), v(d))
  }
  assert_true(cross((0.0, 0.0), (2.0, 2.0), (0.0, 2.0), (2.0, 0.0)))
  // Ending on the other, sharing an end, collinear: no crossing.
  assert_false(cross((0.0, 0.0), (2.0, 0.0), (1.0, 0.0), (1.0, 1.0)))
  assert_false(cross((0.0, 0.0), (2.0, 0.0), (2.0, 0.0), (3.0, 1.0)))
  assert_false(cross((0.0, 0.0), (2.0, 0.0), (1.0, 0.0), (3.0, 0.0)))
}

///|
fn flat_loop(uv : Array[@values.Vec2]) -> UvLoop {
  { uv, pts: flat_points(uv), }
}

///|
/// A crossing near an end is an event, not a request to bisect the whole segment. Sixteen
/// midpoint splits can still miss it. Keep its fraction on both chords (and on a reversed use),
/// so the edge sampler can evaluate a new point on each real curve there.
test "crossing_refinement_keeps_the_crossing_parameter_near_an_end" {
  let f = @det.powi(2.0, -20)
  for reversed in [false, true] {
    let mut a = points([(0.0, 0.0), (1.0, 0.0), (1.0, -2.0), (0.0, -2.0)])
    if reversed {
      let r = a.rev()
      a = [r[2], r[3], r[0], r[1]]
    }
    let b = points([(f, -1.0), (f, 1.0), (-1.0, 1.0), (-1.0, -1.0)])
    let events = crossing_events(flat_plane(), 0.0, [flat_loop(a), flat_loop(b)])
    let first = events.filter(e => e.at == (0, 0))
    assert_eq(first[0].fraction, if reversed { 1.0 - f } else { f })
    assert_true(events.iter().any(e => e.at == (1, 0) && e.fraction == 0.5))
  }
}

///|
fn crossing_nodes(f : Double) -> Array[Nodes] {
  let out = []
  for
    lp in [
      [(0.0, 0.0), (1.0, 0.0), (1.0, -2.0), (0.0, -2.0)],
      [(f, -1.0), (f, 1.0), (-1.0, 1.0), (-1.0, -1.0)],
    ] {
    for k in 0..<4 {
      out.push(
        Nodes::whole(flat_points(points([lp[k], lp[(k + 1) % 4]])), [0.0, 1.0]),
      )
    }
  }
  out
}

///|
/// Two four-edge loops from shared nodes, optionally both traversed backwards.
fn crossing_boundary(
  nodes : Array[Nodes],
  reversed : Bool,
  scale : @values.Vec2,
) -> Boundary {
  let loops = []
  let segments = []
  for group in 0..<2 {
    let lp : UvLoop = { uv: [], pts: [], }
    let segs = []
    for k in 0..<4 {
      let e = group * 4 + (if reversed { 3 - k } else { k })
      let n = nodes[e]
      for i in 0..<n.segments() {
        let j = if reversed { n.segments() - 1 - i } else { i }
        let p = n.points[if reversed { j + 1 } else { j }]
        lp.pts.push(p)
        lp.uv.push(v2(p.x * scale.x, p.y * scale.y))
        segs.push((e, j))
      }
    }
    loops.push(lp)
    segments.push(segs)
  }
  { loops, segments, reach: 0.0, }
}

///|
/// The flat faces `boundaries` are of, on the edges `nodes`.
fn crossing_work(
  nodes : Array[Nodes],
  boundaries : Array[Boundary],
) -> Work raise {
  let b = record(f_box_10x6x4)
  {
    b,
    rules: chord_alone(0.0),
    evals: boundaries.map(_ => flat_plane()),
    maps: boundaries.map(_ => Params::Same),
    edge_faces: b.edges.map(_ => []),
    nodes,
    boundaries,
  }
}

///|
test "near_end_crossings_part_in_one_round_on_forward_and_reversed_uses" {
  let f = @det.powi(2.0, -20)
  for reversed in [false, true] {
    let nodes = crossing_nodes(f)
    let work = crossing_work(nodes, [crossing_boundary(nodes, reversed, unit)])
    let split = work.crossing_parameters([0])
    assert_eq(split.get(0), Some([f]))
    for e, ts in split {
      // On the segment, whatever curve the box's edge has: the edges here are lines.
      assert_true(insert_nodes(work.b, e, nodes[e], ts, false))
    }
    assert_eq(nodes[0].params, [0.0, f, 1.0])
    let after = crossing_boundary(nodes, reversed, unit)
    assert_true(crossing_chords(flat_plane(), 0.0, after.loops).is_empty())
  }
}

///|
test "two_faces_report_one_crossing_event_despite_metric_rounding" {
  let nodes = crossing_nodes(0.3)
  let work = crossing_work(nodes, [
    crossing_boundary(nodes, false, unit),
    crossing_boundary(nodes, true, v2(7.3, 0.9)),
  ])
  let first = work.crossing_parameters([0])
  let second = work.crossing_parameters([1])
  guard! first.get(0) is Some(a) && second.get(0) is Some(b)
  // The metrics round differently.
  assert_not_eq(a[0], b[0])
  let split = work.crossing_parameters([1, 0])
  // One canonical parameter for both faces, and one node for the event.
  assert_eq(split.get(0), Some(a))
  assert_true(insert_nodes(work.b, 0, nodes[0], a, false))
  assert_eq(nodes[0].points.length(), 3)
}

///|
test "terminal_touch_keeps_a_strictly_interior_near_end_node" {
  let f = @det.powi(2.0, -20)
  let nodes = crossing_nodes(f)
  let tip = v3(f, 0.0, 0.0)
  nodes[4].points[0] = tip
  nodes[7].points[1] = tip
  for reversed in [false, true] {
    let fb = crossing_boundary(nodes, reversed, unit)
    let work = crossing_work(nodes, [fb])
    let mut at = 0
    while fb.segments[0][at] != (0, 0) {
      at += 1
    }
    assert_eq(work.touch(fb, (0, at), (0, 0)), Some((f, tip)))
    assert_true(
      crossing_events(flat_plane(), 0.0, fb.loops)
      .iter()
      .any(e => e.at == (0, at) && e.end >= 0),
    )
  }
}

///|
/// Two chords that end on one vertex (the same point in space) meet only there, even where
/// their (u, v) ends differ by a rounding, as a seam's two copies do: no crossing and no node on
/// the other chord, which would split a segment a rounding from the vertex round after round (the
/// bowl rim cut by a cylinder, #1753, welded those nodes into over-shared mesh edges).
test "chords_ending_on_one_vertex_never_cross" {
  let a = flat_loop(points([(0.0, 0.0), (1.0, 0.0), (1.0, -1.0), (0.0, -1.0)]))
  let uv = points([(1.0e-13, 0.0), (0.0, 1.0), (-1.0, 1.0), (-1.0, 0.0)])
  let pts = flat_points(uv)
  pts[0] = v3(0.0, 0.0, 0.0)
  assert_true(crossing_events(flat_plane(), 0.0, [a, { uv, pts, }]).is_empty())
}
