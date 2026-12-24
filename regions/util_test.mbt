// Shared by the tests ported from `crates/sketch/src/tests.rs`.

///|
const PI : Double = 3.141592653589793

///|
const HALF_PI : Double = 1.5707963267948966

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
/// The point at angle `a` of the circle of radius `r` about `c`.
fn on_circle(c : @values.Vec2, r : Double, a : Double) -> @values.Vec2 {
  v(c.x + r * @det.cos(a), c.y + r * @det.sin(a))
}

///|
fn dist(a : @values.Vec2, b : @values.Vec2) -> Double {
  @det.hypot(a.x - b.x, a.y - b.y)
}

///|
fn cross(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
/// The points at the two ends of a line or an arc.
fn ends_of(sk : @sketch.Sketch, c : Int32) -> (Int32, Int32) {
  guard! sk.curves[c].kind.ends() is Some(ends)
  ends
}

///|
/// A closed polygon of lines sharing its corners.
fn polygon(sk : @sketch.Sketch, p : Array[@values.Vec2]) -> Array[Int32] raise {
  let ids = p.map(q => sk.add_point(q))
  let n = ids.length()
  Array::makei(n, i => sk.add_line_pts(ids[i], ids[(i + 1) % n]))
}

///|
/// The corners of the rectangle from (x0, y0) to (x1, y1).
fn box_of(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Array[@values.Vec2] {
  [v(x0, y0), v(x1, y0), v(x1, y1), v(x0, y1)]
}

///|
fn areas_of(ps : Array[@regions.Profile]) -> Array[Double] {
  ps.map(p => p.area)
}

///|
/// The profiles' areas, smallest first.
fn sorted_areas(sk : @sketch.Sketch) -> Array[Double] {
  let areas = areas_of(@regions.find_profiles(sk))
  areas.sort()
  areas
}

///|
fn sum(items : Array[Double]) -> Double {
  let mut s = 0.0
  for x in items {
    s += x
  }
  s
}

///|
fn assert_near(got : Double, want : Double, tol : Double) -> Unit raise {
  if !((got - want).abs() < tol) {
    fail("\{got} is not \{want} within \{tol}")
  }
}

///|
/// The sorted `ids`.
fn sorted_ids(ids : Array[String]) -> Array[String] {
  let ids = ids.copy()
  ids.sort()
  ids
}

///|
/// Sorted curve ids.
fn id_set(sk : @sketch.Sketch, curves : Array[Int32]) -> Array[String] {
  sorted_ids(curves.map(c => sk.curves[c].id))
}

///|
fn closed(p : @regions.Profile, tol : Double) -> Bool {
  @profile.Loop2Geom::is_closed(p.region.outer, tol)
}

///|
/// The widest gap between the end of a segment of the loop and the start of the next.
fn widest_gap(l : @values.Loop2) -> Double {
  let n = l.segs.length()
  let mut gap = 0.0
  for i, s in l.segs {
    let d = dist(
      @profile.Seg2Geom::end(s),
      @profile.Seg2Geom::start(l.segs[(i + 1) % n]),
    )
    if !(d <= gap) {
      gap = d
    }
  }
  gap
}

///|
fn region_area(r : @values.Region2) -> Double {
  @profile.Region2Geom::area(r)
}
