// Profiles bounded by closed splines: tests of `crates/sketch/src/profiles.rs`,
// and one of the port's own.

///|
/// A fit spline that ends on a closed one, between two samples of its polyline,
/// and bulges out of it closes a region with it.
test "a_spline_ending_on_a_spline_between_its_samples_closes_a_region" {
  let sk = @sketch.Sketch::new()
  let ring = [
    v(20.0, 0.0),
    v(10.0, 17.0),
    v(-10.0, 17.0),
    v(-20.0, 0.0),
    v(-10.0, -17.0),
    v(10.0, -17.0),
  ].map(p => sk.add_point(p))
  ring.push(ring[0])
  let outline = sk.add_curve(@sketch.CurveKind::spline(ring, periodic=true))
  let pieces = sk.exact_pieces(outline)
  assert_true(pieces.length() >= 2)
  // The point of a piece furthest from the middle chord of its polyline.
  fn off_chord(seg : @values.Seg2) -> @values.Vec2 raise {
    let poly = seg.polyline(SAMPLE_TOL)
    let k = poly.length() / 2 - 1
    let (p, q) = (poly[k], poly[k + 1])
    let e = seg.point_at(seg.closest_param((p + q).scale(0.5)))
    assert_true((e - p).cross(q - p).abs() / p.dist(q) > 1.0e-4)
    e
  }

  let (start, end) = (off_chord(pieces[0]), off_chord(pieces[1]))
  let corner = pieces[0].end().scale(1.15)
  let bulge = fit_spline(sk, [start, corner, end])
  ignore(islands_match_whole(sk))
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 2)
  let (outline, bulge) = (sk.curves[outline].id, sk.curves[bulge].id)
  guard! ps.iter().find_first(p => p.outer_curves.contains(bulge)) is Some(lens)
  guard! ps.iter().find_first(p => !p.outer_curves.contains(bulge))
    is Some(inside)
  assert_true(lens.outer_curves.contains(outline))
  assert_true(lens.area > 0.1 && lens.area < inside.area * 0.2)
  assert_true(widest_gap(lens.region.outer) < 1.0e-6)
}

///|
test "a_line_crossing_a_spline_at_a_shallow_angle_keeps_the_exact_curve" {
  let sk = @sketch.Sketch::new()
  let controls = Array::makei(12, k => {
    let a = @values.TAU * k.to_double() / 12.0
    v(30.0 * @det.cos(a), 10.0 * @det.sin(a))
  }).map(p => sk.add_point(p))
  let spline = sk.add_curve(
    @sketch.CurveKind::spline(controls, control=true, periodic=true),
  )
  let mut top = 0.0
  for p in sk.polyline(spline) {
    if p.y > top {
      top = p.y
    }
  }
  ignore(sk.add_line(v(-40.0, top - 0.004), v(40.0, top - 0.004)))
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 2)
  for p in ps {
    let lines = p.region.outer.segs.filter(s => s is Line(..))
    assert_eq(lines.length(), 1)
    assert_true(widest_gap(p.region.outer) < 1.0e-6)
  }
}

///|
/// Closed and open fit splines crossing each other, a line and a circle: every
/// profile closes, and is found the same with the curves searched all at once.
test "crossing closed splines leave closed profiles" {
  let mut seed = 28650UL
  fn rnd() {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    (seed >> 11).to_double() / 9007199254740992.0 * 20.0
  }

  let mut found = 0
  for i in 0..<12 {
    let sk = @sketch.Sketch::new()
    for s in 0..<3 {
      let pts = Array::makei(5, _ => {
        let x = rnd()
        v(x, rnd())
      }).map(p => sk.add_point(p))
      let periodic = (i + s) % 3 == 0
      if periodic {
        pts.push(pts[0])
      }
      ignore(sk.add_curve(@sketch.CurveKind::spline(pts, periodic~)))
    }
    let p = Array::makei(4, _ => rnd())
    ignore(sk.add_line(v(p[0], p[1]), v(p[2], p[3])))
    let p = Array::makei(3, _ => rnd())
    ignore(sk.add_circle(v(p[0], p[1]), 2.0 + p[2] / 4.0))
    ignore(islands_match_whole(sk))
    for p in find_profiles(sk) {
      found += 1
      assert_true(widest_gap(p.region.outer) < 1.0e-6)
    }
  }
  assert_true(found >= 24)
}
