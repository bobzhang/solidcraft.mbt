// Polygons, slots and ellipses, ported from `crates/engine/src/cmd/sketch_ux_tests.rs` and
// `sketch_dimensioned_tests.rs`.

///|
/// The corners of a polygon in order, and the centre and radius of its support circle.
fn polygon_shape(
  sk : @sketch.Sketch,
  p : @sketchedit.Polygon,
) -> (Array[@values.Vec2], @values.Vec2, Double) {
  let c = index(sk, p.support_circle)
  (
    p.curves.map(id => places(sk, index(sk, id)).0),
    sk.center(c).unwrap_or(v(1.0e9, 0.0)),
    sk.radius(c).unwrap_or(-1.0),
  )
}

///|
/// Corners equally far from `c`, sides equally long.
fn assert_regular(
  corners : Array[@values.Vec2],
  c : @values.Vec2,
) -> Unit raise {
  let n = corners.length()
  let (reach, side) = (corners[0].dist(c), corners[0].dist(corners[1]))
  for i in 0..<n {
    assert_true(close(corners[i].dist(c), reach))
    assert_true(close(corners[i].dist(corners[(i + 1) % n]), side))
  }
}

///|
fn drawn_polygon(
  sk : @sketch.Sketch,
  c : @values.Vec2,
  r : Double,
  n : Int32,
  outside : Bool,
) -> @sketchedit.Polygon raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.polygon(sk, c, r, PI / 2.0, n, outside~)
  })
  assert_true(report.ok())
  out
}

///|
test "dragging_a_circumscribed_polygon_keeps_it_regular" {
  for outside in [true, false] {
    for n in [3, 4, 5, 6] {
      for by_corner in [false, true] {
        let sk = @sketch.Sketch::new()
        let p = drawn_polygon(sk, v(50.0, 50.0), 10.0, n, outside)
        assert_eq(dof(sk), 4)
        let (corners, c, r) = polygon_shape(sk, p)
        assert_regular(corners, c)
        assert_true((r - 10.0).abs() < 1.0e-9)
        // The area of a regular polygon from its half angle.
        let half = PI / n.to_double()
        let (cos, sin) = {
          let u = @geom.from_angle(half)
          (u.x, u.y)
        }
        let area = n.to_double() *
          100.0 *
          (if outside { sin / cos } else { sin * cos })
        assert_true(areas(sk) is [a] && close(a, area))
        let (i, to) = if by_corner {
          let i = ends(sk, index(sk, p.curves[0])).0
          (i, at(sk, i) + v(3.0, -4.0))
        } else {
          guard! sk.curves[index(sk, p.support_circle)].kind is Circle(c~, ..)
          (c, v(70.0, 60.0))
        }
        pull(sk, i, to)
        let (corners, c, r) = polygon_shape(sk, p)
        assert_regular(corners, c)
        let apothem = corners[0].dist(c) * cos
        assert_true(
          close(if outside { apothem } else { corners[0].dist(c) }, r),
        )
      }
    }
  }
}

///|
test "slots_and_polygon_keep_permanent_typed_dimensions" {
  for outside in [false, true] {
    let sk = @sketch.Sketch::new()
    let p = drawn_polygon(sk, v(4.0, 5.0), 10.0, 6, outside)
    let support = index(sk, p.support_circle)
    assert_true(sk.curves[support].construction)
    let d = hold(sk, Radius(c=support, value=10.0))
    drive(sk, [d], 15.0)
    let (corners, c, r) = polygon_shape(sk, p)
    assert_true(close(r, 15.0))
    assert_regular(corners, c)
  }
  let sk = @sketch.Sketch::new()
  let (p, _) = @sketchedit.edit(sk, sk => {
    @sketchedit.polygon_on_edge(sk, v(0.0, 0.0), v(10.0, 0.0), 5)
  })
  let (a, b) = places(sk, index(sk, p.curves[0]))
  assert_true(near(a, v(0.0, 0.0)) && near(b, v(10.0, 0.0)))
  assert_true(polygon_shape(sk, p).0.all(q => q.y > -1.0e-9))
  let d = hold(sk, Length(l=index(sk, p.curves[0]), value=10.0))
  drive(sk, [d], 20.0)
  assert_true(lengths(sk).all(l => close(l, 20.0)))
  for whole in [false, true] {
    let sk = @sketch.Sketch::new()
    let (s, report) = @sketchedit.edit(sk, sk => {
      if whole {
        @sketchedit.slot_overall(sk, v(2.0, 3.0), v(22.0, 3.0), 4.0)
      } else {
        @sketchedit.slot(sk, v(2.0, 3.0), v(22.0, 3.0), 4.0)
      }
    })
    // Its place (2), its turn, length and width.
    assert_true(report.ok() && report.dof == 5)
    let l = if whole { 16.0 } else { 20.0 }
    assert_true(areas(sk) is [a] && close(a, l * 4.0 + PI * 4.0))
    assert_true(near(named(sk, s.middle), v(12.0, 3.0)))
    let i = id => index(sk, id)
    let length = if whole {
      hold(
        sk,
        SlotOverallLength(a=i(s.curves[1]), b=i(s.curves[3]), value=20.0),
      )
    } else {
      hold(sk, Length(l=i(s.curves[0]), value=20.0))
    }
    let width = hold(sk, Diameter(c=i(s.curves[1]), value=4.0))
    drive(sk, [length], 30.0)
    drive(sk, [width], 6.0)
    let l = if whole { 24.0 } else { 30.0 }
    assert_true(areas(sk) is [a] && close(a, l * 6.0 + PI * 9.0))
    let (c0, c1) = places(sk, i(s.centre_line))
    assert_true(near(named(sk, s.middle), (c0 + c1).scale(0.5)))
  }
}

///|
test "an ellipse comes with its axes" {
  // Five freedoms, as the comment in `ellipse` (`sketch_create.rs`) counts them.
  let sk = @sketch.Sketch::new()
  let (c, m) = (v(3.0, 4.0), v(11.0, 10.0))
  let r = @sketchedit.minor_radius_through(c, m, v(3.0, 4.0) + v(-3.0, 4.0))
  assert_true(close(r, 5.0))
  let (id, report) = @sketchedit.edit(sk, sk => @sketchedit.ellipse(sk, c, m, r))
  assert_true(report.ok() && report.dof == 5)
  assert_true(sk.ellipse_axis_lines(index(sk, id)) is Some((Some(_), Some(_))))
  let a = areas(sk)
  assert_true(a.length() == 1 && (a[0] - PI * 50.0).abs() < 1.0e-3)
}

///|
test "shapes refused" {
  let sk = @sketch.Sketch::new()
  let o = v(0.0, 0.0)
  let of = f => why(sk, f)
  for n in [2, 201] {
    assert_eq(
      of(sk => ignore(@sketchedit.polygon(sk, o, 5.0, 0.0, n))),
      "sides must be an integer from 3 to 200",
    )
  }
  assert_eq(
    of(sk => ignore(@sketchedit.polygon_on_edge(sk, o, o, 5))),
    "the points must differ",
  )
  assert_eq(
    of(sk => ignore(@sketchedit.slot(sk, o, o, 5.0))),
    "the slot ends must differ",
  )
  assert_eq(
    of(sk => ignore(@sketchedit.slot(sk, o, v(9.0, 0.0), 0.0))),
    "`width` must be positive",
  )
  assert_eq(
    of(sk => ignore(@sketchedit.slot_overall(sk, o, v(5.0, 0.0), 5.0))),
    "the slot must be longer than it is wide",
  )
  assert_eq(
    of(sk => ignore(@sketchedit.ellipse(sk, o, v(5.0, 0.0), 0.0))),
    "the minor radius must be positive",
  )
}
