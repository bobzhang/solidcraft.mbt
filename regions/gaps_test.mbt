// Ported from `crates/sketch/src/tests.rs`: `enclosed_gaps` and `crossing_loops`.

///|
/// Four closed strips laid out as a #.
fn strips(sk : @sketch.Sketch) -> Unit raise {
  for
    b in [
      (-6.0, 3.0, 6.0, 4.0),
      (-6.0, -4.0, 6.0, -3.0),
      (-4.0, -6.0, -3.0, 6.0),
      (3.0, -6.0, 4.0, 6.0),
    ] {
    ignore(polygon(sk, box_of(b.0, b.1, b.2, b.3)))
  }
}

///|
/// The areas of the gaps of a sketch.
fn gap_areas(sk : @sketch.Sketch) -> Array[Double] raise {
  let ps = @regions.find_profiles(sk)
  let gaps = @regions.enclosed_gaps(sk, ps)
  assert_eq(gaps.length(), ps.length())
  let found = []
  for i, p in ps {
    if gaps[i] {
      found.push(p.area)
    }
  }
  found
}

///|
/// Four closed strips laid out as a # shut off a 6 x 6 square inside none of them: the one gap
/// (#19963). Four open lines laid out as a # close off the same square, which was drawn by them,
/// so it is no gap; neither is a region inside a strip or where two strips cross.
test "enclosed_gaps_are_regions_crossing_closed_loops_shut_off" {
  let sk = @sketch.Sketch::new()
  strips(sk)
  let ps = @regions.find_profiles(sk)
  let gaps = @regions.enclosed_gaps(sk, ps)
  let found = gap_areas(sk)
  assert_eq(found.length(), 1)
  assert_near(found[0], 36.0, 1.0e-9)
  for i, p in ps {
    assert_true(gaps[i] || !p.contains(v(0.0, 0.0)))
  }
  let open = @sketch.Sketch::new()
  ignore(open.add_line(v(-6.0, 3.0), v(6.0, 3.0)))
  ignore(open.add_line(v(-6.0, -3.0), v(6.0, -3.0)))
  ignore(open.add_line(v(-3.0, -6.0), v(-3.0, 6.0)))
  ignore(open.add_line(v(3.0, -6.0), v(3.0, 6.0)))
  let ps = @regions.find_profiles(open)
  assert_eq(ps.length(), 1)
  assert_eq(@regions.enclosed_gaps(open, ps), [false])
}

///|
/// Nine 5 x 5 squares in a 3 x 3 grid, 3 apart, cover [0, 11]² with no gap. The centre cell
/// [5, 6]² is bounded only by the four squares beside the middle one, which do not hold it, but the
/// middle square [3, 8]² holds it, so it is no gap (#24857).
test "enclosed_gaps_leave_a_cell_another_crossing_loop_holds" {
  let sk = @sketch.Sketch::new()
  for x in [0.0, 3.0, 6.0] {
    for y in [0.0, 3.0, 6.0] {
      ignore(polygon(sk, box_of(x, y, x + 5.0, y + 5.0)))
    }
  }
  let ps = @regions.find_profiles(sk)
  guard! ps.filter(p => p.contains(v(5.5, 5.5))) is [centre]
  assert_near(centre.area, 1.0, 1.0e-9)
  assert_true(gap_areas(sk).is_empty())
}

///|
/// Only loops that cross the ones around a gap can hold it (#24857). The # of four strips from
/// `enclosed_gaps_are_regions_crossing_closed_loops_shut_off` inside an outline [-10, 10]² that
/// crosses none of them keeps its 6 x 6 gap: the outline counts only through nesting. A square
/// [-5, 5]² that crosses all four strips holds the middle, so there is no gap.
test "enclosed_gaps_ask_only_loops_crossing_the_ones_around_them" {
  let outlined = @sketch.Sketch::new()
  strips(outlined)
  ignore(polygon(outlined, box_of(-10.0, -10.0, 10.0, 10.0)))
  let found = gap_areas(outlined)
  assert_eq(found.length(), 1)
  assert_near(found[0], 36.0, 1.0e-9)
  let crossed = @sketch.Sketch::new()
  strips(crossed)
  ignore(polygon(crossed, box_of(-5.0, -5.0, 5.0, 5.0)))
  assert_true(gap_areas(crossed).is_empty())
}

///|
/// A closed polygon of 1000 sides (the most `crossing_loops` checks) crosses nowhere. The
/// original also counts its searches by id, which has no counterpart here.
test "crossing_loops_of_a_large_simple_polygon" {
  let sk = @sketch.Sketch::new()
  ignore(
    polygon(
      sk,
      Array::makei(1000, i => {
        on_circle(v(0.0, 0.0), 100.0, 2.0 * PI * i.to_double() / 1000.0)
      }),
    ),
  )
  assert_eq(@regions.crossing_loops(sk), [])
}

///|
/// Not from the original's `tests.rs`: an outline whose sides cross, one that only touches
/// itself, and one whose corners a coincident constraint holds together.
test "crossing_loops_name_the_curves_that_cross" {
  let sk = @sketch.Sketch::new()
  // A bow tie: the second and the fourth side cross at (5, 5).
  let tie = polygon(sk, [v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0), v(10.0, 10.0)])
  ignore(polygon(sk, box_of(20.0, 0.0, 30.0, 10.0)))
  let id = (k : Int32) => sk.curves[tie[k]].id
  let want = @regions.CrossingLoop::{
    curves: [id(0), id(1), id(2), id(3)],
    crossings: [(id(1), id(3))],
  }
  assert_eq(@regions.crossing_loops(sk), [want])
  // A corner on another side is no crossing.
  let sk = @sketch.Sketch::new()
  ignore(polygon(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0), v(5.0, 0.0)]))
  assert_eq(@regions.crossing_loops(sk), [])
  // Lines with ends of their own make a loop only once those are held together.
  let sk = @sketch.Sketch::new()
  let corners = [v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0), v(10.0, 10.0)]
  let lines = Array::makei(4, i => sk.add_line(corners[i], corners[(i + 1) % 4]))
  assert_eq(@regions.crossing_loops(sk), [])
  for i in 0..<4 {
    let p = ends_of(sk, lines[i]).1
    let q = ends_of(sk, lines[(i + 1) % 4]).0
    ignore(sk.add_constraint(Coincident(p~, q~)))
  }
  assert_eq(@regions.crossing_loops(sk).length(), 1)
}
