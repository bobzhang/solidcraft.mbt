// The tests of `solidcore-tess/src/mesher/motorcycle.rs`.

///|
test "a_convex_face_has_no_traces" {
  let b = circle_points((0.0, 0.0), 1.0, 32, true)
  assert_true(traces(b, [(0, 32)], unit, 0.0).is_empty())
  let sq = points([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
  assert_true(traces(sq, [(0, 4)], unit, 0.0).is_empty())
}

///|
/// Whether a trace of `t` runs on `axis` = `at` from `from` to `to`.
fn runs_on(
  t : Array[Trace],
  axis : Int32,
  at : Double,
  from : Double,
  to : Double,
) -> Bool {
  t
  .iter()
  .any(x => {
    x.axis == axis &&
    (x.at - at).abs() < 1.0e-12 &&
    (x.from - from).abs() < 1.0e-9 &&
    (x.to - to).abs() < 1.0e-9
  })
}

///|
/// A centred round hole: its four extremes are concave peaks, and each motorcycle runs
/// straight to the outer square (none meets another).
test "a_hole_sends_four_traces_to_the_outside" {
  let b = points([(0.0, 0.0), (4.0, 0.0), (4.0, 4.0), (0.0, 4.0)]) +
    circle_points((2.0, 2.0), 1.0, 32, false)
  let t = traces(b, [(0, 4), (4, 36)], unit, 0.0)
  assert_eq(t.length(), 4)
  assert_true(runs_on(t, 1, 2.0, 0.0, 1.0))
  assert_true(runs_on(t, 1, 2.0, 3.0, 4.0))
  assert_true(runs_on(t, 0, 2.0, 0.0, 1.0))
  assert_true(runs_on(t, 0, 2.0, 3.0, 4.0))
}

///|
/// An L: the reflex corner is a concave peak in both u and v, and its two motorcycles cut the
/// L into three rectangles.
test "an_l_is_cut_at_its_reflex_corner" {
  let b = points([
    (0.0, 0.0),
    (2.0, 0.0),
    (2.0, 1.0),
    (1.0, 1.0),
    (1.0, 2.0),
    (0.0, 2.0),
  ])
  let t = traces(b, [(0, 6)], unit, 0.0)
  assert_eq(t.length(), 2)
  for axis in 0..<2 {
    assert_true(
      t
      .iter()
      .any(x => {
        x.axis == axis &&
        x.at == 1.0 &&
        x.from == 0.0 &&
        x.to == 1.0 &&
        x.start == 3 &&
        x.end is Boundary(_, _)
      }),
    )
  }
}

///|
/// Two holes side by side: the inner motorcycles meet head-on halfway, and a later
/// motorcycle stops on an earlier one's trace (no crossings).
test "traces_meet_head_on_and_never_cross" {
  let outer = points([(0.0, 0.0), (8.0, 0.0), (8.0, 4.0), (0.0, 4.0)])
  let loops = [(0, 4), (4, 36), (36, 68)]
  let b = outer +
    circle_points((2.0, 2.0), 1.0, 32, false) +
    circle_points((6.0, 2.5), 1.0, 32, false)
  let t = traces(b, loops, unit, 0.0)
  for i, a in t {
    for c in t[i + 1:] {
      if a.axis != c.axis {
        assert_false(
          c.at > a.from + 1.0e-9 &&
          c.at < a.to - 1.0e-9 &&
          a.at > c.from + 1.0e-9 &&
          a.at < c.to - 1.0e-9,
        )
      }
    }
  }
  // Same-line pair: two holes at the same height meet halfway.
  let b = outer +
    circle_points((2.0, 2.0), 1.0, 32, false) +
    circle_points((6.0, 2.0), 1.0, 32, false)
  let t = traces(b, loops, unit, 0.0)
  assert_true(runs_on(t, 1, 2.0, 3.0, 4.0))
  assert_true(runs_on(t, 1, 2.0, 4.0, 5.0))
  // Those two ended head-on with each other.
  let from = (x : Double) => {
    for i, a in t {
      if a.axis == 1 && (a.from - x).abs() < 1.0e-9 {
        return i
      }
    }
    -1
  }
  let i = from(3.0)
  let j = from(4.0)
  assert_true(t[i].end is HeadOn(k) && k == j)
  assert_true(t[j].end is HeadOn(k) && k == i)
}
