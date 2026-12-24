// Shared by the tests ported from the test modules of `crates/sketch/src/profiles.rs`.

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
/// The corners of a loop: each segment with the one after it.
fn joints(l : @values.Loop2) -> Array[(@values.Seg2, @values.Seg2)] {
  let n = l.segs.length()
  Array::makei(n, i => (l.segs[i], l.segs[(i + 1) % n]))
}

///|
/// The widest gap between the end of a segment of the loop and the start of the next.
fn widest_gap(l : @values.Loop2) -> Double {
  let mut gap = 0.0
  for joint in joints(l) {
    gap = gap.fmax(joint.0.end().dist(joint.1.start()))
  }
  gap
}

///|
fn rectangle(
  sk : @sketch.Sketch,
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Unit raise {
  let c = [v(x0, y0), v(x1, y0), v(x1, y1), v(x0, y1)]
  for i in 0..<4 {
    ignore(sk.add_line(c[i], c[(i + 1) % 4]))
  }
}

///|
/// An open control-point spline of degree 3 over points of its own.
fn control_spline(
  sk : @sketch.Sketch,
  controls : Array[(Double, Double)],
) -> Int32 raise {
  let pts = controls.map(c => sk.add_point(v(c.0, c.1)))
  sk.add_curve(@sketch.CurveKind::spline(pts, control=true, degree=3))
}

///|
/// An open spline through fit points of its own.
fn fit_spline(sk : @sketch.Sketch, at : Array[@values.Vec2]) -> Int32 raise {
  let pts = at.map(p => sk.add_point(p))
  sk.add_curve(@sketch.CurveKind::spline(pts, control=false, degree=3))
}

///|
/// What a search over the whole sketch finds, with its curves as one island or island by
/// island.
fn searched(
  sk : @sketch.Sketch,
  max_edges : Int32,
  split : Bool,
) -> ProfileSearch {
  let d = Drawing::of(sk)
  search(d, searched_curves(sk, d), max_edges, split)
}

///|
/// The same profiles, in the same order, with the same curves, holes and geometry.
fn assert_same(got : Array[Profile], want : Array[Profile]) -> Unit raise {
  assert_eq(got.length(), want.length())
  for i, g in got {
    let w = want[i]
    assert_eq(g.region, w.region)
    assert_eq(g.outer_curves, w.outer_curves)
    assert_eq(g.hole_curves, w.hole_curves)
    assert_eq(g.area, w.area)
    assert_eq(g.centroid, w.centroid)
    assert_eq(g.whole_curve_boundaries(), w.whole_curve_boundaries())
  }
}

///|
/// Searching island by island finds exactly what one search over the whole sketch finds.
/// Returns the number of islands.
fn islands_match_whole(sk : @sketch.Sketch) -> Int32 raise {
  let whole = searched(sk, MAX_PROFILE_EDGES, false)
  let split = searched(sk, MAX_PROFILE_EDGES, true)
  assert_true(!whole.incomplete && !split.incomplete)
  assert_same(split.profiles, whole.profiles)
  assert_same(find_profiles(sk), whole.profiles)
  let d = Drawing::of(sk)
  islands(d, Array::makei(sk.curves.length(), i => i)).length()
}

///|
fn rect_loop(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> @values.Loop2 {
  @values.Loop2::polygon([v(x0, y0), v(x1, y0), v(x1, y1), v(x0, y1)])
}

///|
fn solid(outer : @values.Loop2) -> @values.Region2 {
  { outer, holes: [], }
}

///|
/// The segments with the first `by` moved to the end.
fn rotated(l : @values.Loop2, by : Int32) -> @values.Loop2 {
  let n = l.segs.length()
  { segs: Array::makei(n, i => l.segs[(i + by) % n]), }
}

///|
fn sum(items : Array[Double]) -> Double {
  let mut s = 0.0
  for x in items {
    s += x
  }
  s
}
