// From `blend_curve_joins_tangentially` in `crates/engine/src/cmd/sketch_modify_tests.rs`.

///|
extend @values.Seg2 with @profile.Seg2Geom::{derivatives}

///|
test "a blend leaves one line and arrives along the other" {
  let sk = @sketch.Sketch::new()
  let l1 = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let l2 = line(sk, v(20.0, 10.0), v(20.0, 20.0))
  guard! sk.curves[l1].kind is Line(b=a, ..) &&
    sk.curves[l2].kind is Line(a=b, ..)
  let (id, report) = @sketchedit.edit(sk, sk => @sketchedit.blend(sk, a, b))
  assert_true(report.ok())
  guard! sk.curve_index(id) is Some(c) &&
    sk.curves[c].kind is Spline(pts~, control=true, degree=3, ..)
  let at = pts.map(p => sk.points[p].pos)
  let (d0, d1) = (at[1] - at[0], at[3] - at[2])
  assert_true(d0.y.abs() < 1.0e-6 && d0.x > 0.0)
  assert_true(d1.x.abs() < 1.0e-6 && d1.y > 0.0)
}

///|
test "a smoother blend has the curvature of both ends" {
  let sk = @sketch.Sketch::new()
  let arc = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0))
  let l = line(sk, v(-30.0, 25.0), v(-40.0, 25.0))
  guard! sk.curves[arc].kind is Arc(b=a, ..) &&
    sk.curves[l].kind is Line(a=b, ..)
  let bend = (seg : @values.Seg2, t : Double) => {
    guard! seg.derivatives(t, 2) is Some(d)
    let l = d[0].len()
    d[0].cross(d[1]) / (l * l * l)
  }
  for order in 2..<=4 {
    let work = sk.copy()
    let id = @sketchedit.blend(work, a, b, order~)
    guard! work.curve_index(id) is Some(c)
    let pieces = work.exact_pieces(c)
    assert_true(close(bend(pieces[0], 0.0), 0.1))
    assert_true(close(bend(pieces[pieces.length() - 1], 1.0), 0.0))
  }
}

///|
test "a blend needs two ends" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let alone = sk.add_point(v(5.0, 5.0))
  guard! sk.curves[l].kind is Line(a~, b~)
  for pair in [(a, a), (alone, b), (a, alone)] {
    try @sketchedit.blend(sk.copy(), pair.0, pair.1) catch {
      _ => ()
    } noraise {
      _ => fail("blended")
    }
  }
}
