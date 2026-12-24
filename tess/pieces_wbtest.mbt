// The tests of `solidcore-tess/src/mesher/pieces.rs`, and those of `graded` and of the thread's
// crest in `mesher/tests.rs`.

///|
/// The area the patches cover between them.
fn patches_area(
  b : Array[@values.Vec2],
  cut : (Array[@values.Vec2], Array[Patch]),
) -> Double {
  let all = b + cut.0
  cut.1.fold(init=0.0, (sum, p) => sum + signed_area(p.ring, all))
}

///|
test "a_smaller_patch_cannot_host_a_hole" {
  let pos = points([
    // A clockwise hole, area 4.
    (1.0, 1.0),
    (1.0, 3.0),
    (3.0, 3.0),
    (3.0, 1.0),
    // Area 1, contains the first point only.
    (0.5, 0.5),
    (1.5, 0.5),
    (1.5, 1.5),
    (0.5, 1.5),
    // The true host, area 16.
    (0.0, 0.0),
    (4.0, 0.0),
    (4.0, 4.0),
    (0.0, 4.0),
  ])
  let small : Patch = { ring: [4, 5, 6, 7], holes: [], }
  let host : Patch = { ring: [8, 9, 10, 11], holes: [], }
  assert_eq(enclosing_piece([small, host], [0, 1, 2, 3], pos), Some(1))
  assert_eq(enclosing_piece([small], [0, 1, 2, 3], pos), None)
}

///|
/// A square cut by four segments meeting at its centre (one point inside the face, shared)
/// gives four quarters covering it.
test "a_cross_cuts_a_square_into_four" {
  let b = points([
    (0.0, 0.0),
    (1.0, 0.0),
    (2.0, 0.0),
    (2.0, 1.0),
    (2.0, 2.0),
    (1.0, 2.0),
    (0.0, 2.0),
    (0.0, 1.0),
  ])
  let segs = [1, 3, 5, 7].map(k => Segment::{
    a: Node(k),
    b: Point(v2(1.0, 1.0)),
    count: None,
  })
  guard! cut_pieces(b, [(0, 8)], segs, unit, (_, _, _, _) => [0.5]) is Some(cut)
  assert_eq(cut.1.length(), 4)
  assert_true((patches_area(b, cut) - 4.0).abs() < 1.0e-12)
}

///|
/// A segment ending on another (a T-node) splits it there: three patches.
test "a_t_node_splits_the_segment_it_lands_on" {
  let b = points([
    (0.0, 0.0),
    (1.0, 0.0),
    (2.0, 0.0),
    (2.0, 1.0),
    (2.0, 2.0),
    (0.0, 2.0),
    (0.0, 1.0),
  ])
  let segs : Array[Segment] = [
    { a: Node(6), b: Node(3), count: None, },
    { a: Node(1), b: On(0, v2(1.0, 1.0)), count: None, },
  ]
  guard! cut_pieces(b, [(0, 7)], segs, unit, (_, _, _, _) => []) is Some(cut)
  assert_eq(cut.1.length(), 3)
  assert_true((patches_area(b, cut) - 4.0).abs() < 1.0e-12)
}

///|
test "no_segments_no_cut" {
  let b = points([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
  assert_true(cut_pieces(b, [(0, 4)], [], unit, (_, _, _, _) => []) is None)
}

///|
/// A cut that names a node or a segment that is not there is no cut (this port's own).
test "a cut to nothing is refused" {
  let b = points([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
  for
    end in [
      CutEnd::Node(4),
      Node(-1),
      On(3, v2(0.5, 0.5)),
      On(-1, v2(0.5, 0.5)),
    ] {
    let segs : Array[Segment] = [{ a: Node(0), b: end, count: None, }]
    assert_true(cut_pieces(b, [(0, 4)], segs, unit, (_, _, _, _) => []) is None)
  }
}

///|
test "a_cross_at_signed_zero_origin_unifies_center_node" {
  let b = points([
    (-1.0, -1.0),
    (0.0, -1.0),
    (1.0, -1.0),
    (1.0, 0.0),
    (1.0, 1.0),
    (0.0, 1.0),
    (-1.0, 1.0),
    (-1.0, 0.0),
  ])
  let segs : Array[Segment] = [
    { a: Node(1), b: Point(v2(0.0, 0.0)), count: None, },
    { a: Node(3), b: Point(v2(-0.0, 0.0)), count: None, },
    { a: Node(5), b: Point(v2(0.0, -0.0)), count: None, },
    { a: Node(7), b: Point(v2(-0.0, -0.0)), count: None, },
  ]
  guard! cut_pieces(b, [(0, 8)], segs, unit, (_, _, _, _) => [0.5]) is Some(cut)
  // One unified centre node plus four segment midpoints.
  assert_eq(cut.0.length(), 5)
  assert_eq(cut.0.filter(q => q.x == 0.0 && q.y == 0.0).length(), 1)
  assert_eq(cut.1.length(), 4)
  assert_true((patches_area(b, cut) - 4.0).abs() < 1.0e-12)
}
