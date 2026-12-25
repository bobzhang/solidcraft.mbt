// The tests of `close_chains` in `solidcore/crates/cad-geom/src/loop_close.rs`, on `close_paths`,
// which gives one refusal for each of its reasons, the page's sentence.

///|
fn close_ring(corners : Array[(Double, Double)]) -> @values.Loop2 {
  @values.Loop2::polygon(corners.map(p => v2(p.0, p.1)))
}

///|
/// A 10 x 10 sheet, with a hole from (4, 4) to (6, 6) when `holed`.
fn close_sheet(holed : Bool) -> Array[@values.Region2] {
  let hole = close_ring([(4.0, 4.0), (6.0, 4.0), (6.0, 6.0), (4.0, 6.0)])
  [
    {
      outer: close_ring([(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0)]),
      holes: if holed {
        [hole]
      } else {
        []
      },
    },
  ]
}

///|
fn close_path(
  points : Array[(Double, Double)],
  probe : (Double, Double),
) -> OpenPath {
  let segs : Array[(@values.Seg2, Int32)] = []
  for i in 1..<points.length() {
    let (a, b) = (points[i - 1], points[i])
    segs.push((Line(a=v2(a.0, a.1), b=v2(b.0, b.1)), i))
  }
  { segs, probe: v2(probe.0, probe.1), }
}

///|
/// The loops' areas and numbers of edges, and where the paths' ends were put.
fn closed_up(
  paths : Array[OpenPath],
  sheet : Array[@values.Region2],
  snap : Double,
) -> (Array[(Double, Int32)], Array[@values.Vec2])? raise {
  let reader : ShadowReader = {
    now: {
      version: 0,
      tolerance: 1.0e-6,
      regions: [],
      shells: [],
      faces: [],
      edges: [],
      vertices: [],
    },
    ways: [],
    sheet: { pieces: [], t: 1.0, },
    name: "F1",
    tol: 1.0e-6,
    sag: 1.0e-3,
    step: 0.1,
    rings: Map([]),
  }
  let joins = []
  let loops = reader.close_paths(paths, sheet, snap, joins) catch {
    Refused("the cut's outline on F1 can't be followed round") => return None
    e => raise e
  }
  Some(
    (
      loops.map(segs => {
        let l : @values.Loop2 = { segs: segs.map(s => s.0), }
        (l.signed_area(), segs.length())
      }),
      joins,
    ),
  )
}

///|
/// A notch 2 wide and 3 deep from the bottom edge, with the notch on the path's left.
fn close_notch() -> OpenPath {
  close_path([(6.0, 0.0), (6.0, 3.0), (4.0, 3.0), (4.0, 0.0)], (5.0, 1.5))
}

///|
fn assert_closed(
  got : (Array[(Double, Int32)], Array[@values.Vec2])?,
  areas : Array[(Double, Int32)],
  ends : Array[(Double, Double)],
) -> Unit raise {
  guard got is Some((loops, joins)) else { fail("refused") }
  assert_eq(loops.length(), areas.length())
  for i, l in loops {
    assert_true((l.0 - areas[i].0).abs() < 1.0e-9)
    assert_eq(l.1, areas[i].1)
  }
  if !ends.is_empty() {
    assert_eq(joins.length(), ends.length())
    for i, p in joins {
      assert_true(p.dist2(v2(ends[i].0, ends[i].1)) < 1.0e-9)
    }
  }
}

///|
test "a_chain_on_the_outer_loop_closes_along_it" {
  assert_closed(
    closed_up([close_notch()], close_sheet(false), 1.0e-3),
    [(6.0, 4)],
    [(6.0, 0.0), (4.0, 0.0)],
  )
}

///|
test "ends_near_the_boundary_snap_onto_it_no_further_than_the_snap" {
  let near = close_path(
    [(6.0, 0.001), (6.0, 3.0), (4.0, 3.0), (4.0, 0.002)],
    (5.0, 1.5),
  )
  assert_closed(closed_up([near], close_sheet(false), 0.01), [(6.0, 4)], [
    (6.0, 0.0),
    (4.0, 0.0),
  ])
  assert_true(closed_up([near], close_sheet(false), 0.0015) is None)
}

///|
test "two_chains_on_one_loop_close_into_one_loop" {
  let left = close_path([(3.0, 10.0), (3.0, 0.0)], (3.5, 5.0))
  let right = close_path([(7.0, 0.0), (7.0, 10.0)], (6.5, 5.0))
  assert_closed(
    closed_up([left, right], close_sheet(false), 1.0e-3),
    [(40.0, 4)],
    [],
  )
  let outside : OpenPath = { ..right, probe: v2(8.5, 5.0), }
  assert_true(closed_up([left, outside], close_sheet(false), 1.0e-3) is None)
}

///|
test "two_notches_on_one_edge_close_separately" {
  let far = close_path(
    [(9.0, 0.0), (9.0, 1.0), (8.0, 1.0), (8.0, 0.0)],
    (8.5, 0.5),
  )
  assert_closed(
    closed_up([close_notch(), far], close_sheet(false), 1.0e-3),
    [(6.0, 4), (1.0, 4)],
    [],
  )
}

///|
test "a_chain_on_a_hole_closes_along_the_hole" {
  let slot = close_path(
    [(4.0, 5.5), (3.0, 5.5), (3.0, 4.5), (4.0, 4.5)],
    (3.5, 5.0),
  )
  assert_closed(closed_up([slot], close_sheet(true), 1.0e-3), [(1.0, 4)], [
    (4.0, 5.5),
    (4.0, 4.5),
  ])
}

///|
test "ends_on_two_different_loops_are_refused" {
  let across = close_path([(2.0, 0.0), (2.0, 2.0), (4.0, 5.0)], (2.5, 1.0))
  assert_true(closed_up([across], close_sheet(true), 1.0e-3) is None)
}

///|
test "a_probe_outside_the_closed_loop_is_refused" {
  let away : OpenPath = { ..close_notch(), probe: v2(5.0, 5.0), }
  assert_true(closed_up([away], close_sheet(false), 1.0e-3) is None)
  let round_the_material = close_path(
    [(4.0, 0.0), (4.0, 3.0), (6.0, 3.0), (6.0, 0.0)],
    (5.0, 1.5),
  )
  assert_true(
    closed_up([round_the_material], close_sheet(false), 1.0e-3) is None,
  )
}

///|
test "nothing_to_close_and_an_end_after_an_end_are_refused" {
  assert_true(
    closed_up([{ segs: [], probe: v2(0.0, 0.0), }], close_sheet(false), 1.0e-3)
    is None,
  )
  assert_true(closed_up([close_notch()], [], 1.0e-3) is None)
  let a = close_path(
    [(2.0, 0.0), (2.0, 1.0), (1.0, 1.0), (1.0, 0.0)],
    (1.5, 0.5),
  )
  let b = close_path(
    [(2.0, 0.0), (2.0, 1.0), (3.0, 1.0), (3.0, 0.0)],
    (2.5, 0.5),
  )
  assert_true(closed_up([a, b], close_sheet(false), 1.0e-3) is None)
}

///|
test "an_arc_end_off_the_boundary_gets_a_line_to_it" {
  let quarter : @values.Seg2 = Arc(
    center=v2(5.0, 0.002),
    radius=1.0,
    start=0.0,
    sweep=PI / 2.0,
  )
  let rest = close_path([(5.0, 1.002), (4.0, 1.002), (4.0, 0.0)], (4.5, 0.5))
  let notch : OpenPath = { ..rest, segs: [(quarter, 0), ..rest.segs], }
  guard closed_up([notch], close_sheet(false), 0.01)
    is Some(([(area, edges)], joins)) else {
    fail("refused")
  }
  // the line onto the edge, the arc, two lines, then the edge back
  assert_eq(edges, 5)
  assert_true((area - (1.0 + PI / 4.0)).abs() < 1.0e-2)
  assert_true(joins[0].dist2(v2(6.0, 0.0)) < 1.0e-9)
  assert_true(joins[1].dist2(v2(4.0, 0.0)) < 1.0e-9)
}
