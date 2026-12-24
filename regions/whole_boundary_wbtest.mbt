// Ported from `whole_boundary_tests` in `crates/sketch/src/profiles.rs`.

///|
test "whole_boundary_coverage_requires_every_piece_once_in_one_direction" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(@values.vec2_zero, 5.0, id="c1"))
  let d = Drawing::of(sk)
  let tag = (segment : Int32, piece : Int32, pieces : Int32, forward : Bool) => {
    Some(Tag::{ piece: { curve: 0, segment, piece, pieces, }, forward, })
  }
  let expected : Map[Int32, Array[Int32]] = Map([(0, [2, 3])])
  let full : Array[Tag?] = [
    tag(0, 0, 2, true),
    tag(0, 1, 2, true),
    tag(1, 0, 3, true),
    tag(1, 1, 3, true),
    tag(1, 2, 3, true),
  ]
  assert_eq(complete_loop(full, expected, d), Some(["c1"]))
  assert_true(complete_loop(full[:4].to_owned(), expected, d) is None)
  let duplicate = full.copy()
  duplicate[4] = duplicate[3]
  assert_true(complete_loop(duplicate, expected, d) is None)
  let cut = full.copy()
  cut[2] = None
  assert_true(complete_loop(cut, expected, d) is None)
  let permuted = full.copy()
  permuted.swap(2, 3)
  assert_true(complete_loop(permuted, expected, d) is None)
  assert_true(complete_loop(full, Map([]), d) is None)
  // A skipped tiny graph span still belongs to the original curve and cannot be ignored.
  assert_true(complete_loop(full, Map([(0, [2, 4])]), d) is None)
  let reverse = full.copy()
  reverse[2] = tag(1, 0, 3, false)
  assert_true(complete_loop(reverse, expected, d) is None)
}

///|
test "whole_boundary_refuses_globally_truncated_graph_context" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(@values.vec2_zero, 10.0, id="outline"))
  ignore(sk.add_circle(@values.vec2_zero, 5.0, id="hole"))
  ignore(sk.add_line(v(-12.0, 0.0), v(12.0, 0.0), id="later-crossing"))
  // Exercise the production truncation branch with a small deterministic budget;
  // the old display still has outlines, but the omitted crossing forbids persistence.
  let displayed = searched(sk, 1, true).profiles
  assert_eq(displayed.length(), 2)
  assert_true(displayed.all(p => p.whole_curve_boundaries() is None))
}

///|
test "whole_boundary_records_holes_but_refuses_intersection_fragments" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(@values.vec2_zero, 10.0, id="outer"))
  ignore(sk.add_circle(@values.vec2_zero, 5.0, id="hole"))
  let profiles = find_profiles(sk)
  let annulus = profiles.filter(p => !p.region.holes.is_empty())[0]
  assert_eq(annulus.whole_curve_boundaries(), Some((["outer"], [["hole"]])))
  // A line through the ring creates bounded fragments of both original circles.
  ignore(sk.add_line(v(-12.0, 0.0), v(12.0, 0.0), id="cut"))
  let profiles = find_profiles(sk)
  assert_true(!profiles.is_empty())
  assert_true(profiles.all(p => p.whole_curve_boundaries() is None))
}
