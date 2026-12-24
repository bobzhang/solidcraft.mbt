// Mirrors, ported from `crates/engine/src/cmd/sketch_modify_tests.rs`. The original's tests that
// mirror about an origin axis draw the axis here as a construction line on it.

///|
/// A vertical construction line at `x`, fixed.
fn upright(sk : @sketch.Sketch, x : Double) -> Unit raise {
  let l = sk.add_line(v(x, -20.0), v(x, 40.0), id="ax")
  sk.curves[l].construction = true
  let (a, b) = ends(sk, l)
  ignore(hold(sk, Fix(p=a)))
  ignore(hold(sk, Fix(p=b)))
}

///|
fn mirrored(
  sk : @sketch.Sketch,
  ids : Array[String],
) -> @sketchedit.Mirrored raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.mirror(sk, ids, "ax")
  })
  assert_true(report.ok())
  out
}

///|
test "mirror_closed_rectangle_about_origin_y_preserves_both_profiles" {
  let sk = @sketch.Sketch::new()
  let l = chain(
    sk,
    [v(5.0, 0.0), v(10.0, 0.0), v(10.0, 10.0), v(5.0, 10.0)],
    closed=true,
  ).map(i => sk.curves[i].id)
  upright(sk, 0.0)
  let free = dof(sk)
  let out = mirrored(sk, l)
  assert_eq(out.curves.length(), 4)
  assert_eq(dof(sk), free)
  let a = areas(sk)
  assert_true(a.length() == 2 && a.all(a => close(a, 50.0)))
  assert_true(box_is(sk, out.curves, v(-10.0, 0.0), v(-5.0, 10.0)))
  assert_eq(how_many(sk, k => k is Symmetric(..)), 4)
}

///|
test "offset_chain_mirror_patterns_move_scale: the mirror" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(100.0, 0.0), 10.0))
  upright(sk, 120.0)
  let out = mirrored(sk, ["c1"])
  let i = index(sk, out.curves[0])
  assert_true(sk.center(i).unwrap_or(v(0.0, 0.0)).dist(v(140.0, 0.0)) < 1.0e-7)
  assert_true(close(sk.radius(i).unwrap_or(0.0), 10.0))
}

///|
test "mirror_origin_axes_keep_symmetry_and_fully_constrained_sources_driving_copies" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(10.0, 3.0), v(15.0, 8.0))
  let (a, b) = ends(sk, l)
  let width = hold(sk, DistanceX(p=0, q=a, value=10.0))
  ignore(hold(sk, DistanceY(p=0, q=a, value=3.0)))
  ignore(hold(sk, DistanceX(p=a, q=b, value=5.0)))
  ignore(hold(sk, DistanceY(p=a, q=b, value=5.0)))
  upright(sk, 0.0)
  assert_eq(dof(sk), 0)
  let out = mirrored(sk, ["l1"])
  assert_eq(dof(sk), 0)
  for w in [10.0, 20.0] {
    drive(sk, [width], w)
    let (p, q) = places(sk, index(sk, out.curves[0]))
    assert_true(near(p, v(-w, 3.0)) && near(q, v(-w - 5.0, 8.0)))
  }
}

///|
test "a_mirrored_ellipse_follows_the_minor_radius_of_its_source" {
  // Also `a_curve_listed_twice_is_mirrored_once_and_each_copy_follows_its_own_source`.
  let sk = @sketch.Sketch::new()
  let e = sk.add_curve(
    Ellipse(c=sk.add_point(v(20.0, 10.0)), m=sk.add_point(v(30.0, 10.0)), r=4.0),
  )
  let minor = hold(sk, Radius(c=e, value=4.0))
  let c = sk.add_circle(v(20.0, 30.0), 3.0)
  upright(sk, 0.0)
  let free = dof(sk)
  let out = mirrored(sk, ["e1", "e1", "c1"])
  assert_eq(dof(sk), free)
  guard! out.curves is [e2, c2]
  let tied = (a, b) => {
    sk.constraints.any(k => {
      k.kind == @sketch.ConstraintKind::Equal(a~, b=index(sk, b))
    })
  }
  assert_true(tied(e, e2) && tied(c, c2) && !tied(e, c2))
  drive(sk, [minor], 6.0)
  guard! sk.curves[index(sk, e2)].kind is Ellipse(c=at_, r~, ..)
  assert_true(close(r, 6.0) && near(at(sk, at_), v(-20.0, 10.0)))
  assert_true(close(sk.radius(index(sk, c2)).unwrap_or(0.0), 3.0))
}

///|
test "a mirror turns arcs over and shares the points on the line" {
  // By the rule of `mirror`: half a shape drawn from the line round to it closes with its copy.
  let sk = @sketch.Sketch::new()
  upright(sk, 0.0)
  let p = [v(0.0, 0.0), v(20.0, 0.0), v(10.0, 10.0), v(0.0, 10.0)].map(p => {
    sk.add_point(p)
  })
  ignore(sk.add_line_pts(p[0], p[1]))
  ignore(sk.add_arc(v(10.0, 0.0), v(20.0, 0.0), v(10.0, 10.0), a=p[1], b=p[2]))
  ignore(sk.add_line_pts(p[2], p[3]))
  let out = mirrored(sk, ["l1", "a1", "l2"])
  let a = areas(sk)
  assert_true(a is [a] && close(a, 2.0 * (100.0 + PI * 25.0)))
  let (from, to) = places(sk, index(sk, out.curves[1]))
  assert_true(near(from, v(-10.0, 10.0)) && near(to, v(-20.0, 0.0)))
  assert_true(sk.curves[index(sk, out.curves[1])].reversed)
  assert_eq(how_many(sk, k => k is Symmetric(..)), 3)
  assert_eq(how_many(sk, k => k is PointOnCurve(..)), 2)
}

///|
test "mirror refusals" {
  // From `mirror_origin_axis_in_rotated_plane_reuses_projection_and_rejects_invalid_lines`.
  let sk = @sketch.Sketch::new()
  ignore(line(sk, v(10.0, 3.0), v(15.0, 8.0)))
  ignore(sk.add_circle(v(20.0, 10.0), 2.0))
  for l in ["c1", "missing"] {
    assert_true(
      why(sk, sk => ignore(@sketchedit.mirror(sk, ["l1"], l))).contains(
        "the mirror must be a straight curve",
      ),
    )
  }
  assert_eq(
    why(sk, sk => ignore(@sketchedit.mirror(sk, ["nope"], "l1"))),
    "unknown sketch entity `nope`",
  )
  assert_true(
    why(sk, sk => ignore(@sketchedit.mirror(sk, [], "l1"))).contains(
      "must list",
    ),
  )
}

///|
test "a_fillet_reaches_the_mirrored_corner_of_a_mirrored_copy" {
  // A 30 × 10 plate mirrored about the line of its top: a fillet on one corner rounds both.
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(5.0, 0.0), v(20.0, 20.0)).map(i => sk.curves[i].id)
  upright(sk, 0.0)
  ignore(mirrored(sk, l))
  let f = round_all(sk, [At("l1.end")], 3.0)
  assert_eq(f.curves.length(), 2)
  let xs = f.curves.map(id => round_of(sk, id).0)
  assert_true(near(xs[0], v(17.0, 3.0)) && near(xs[1], v(-17.0, 3.0)))
  let a = areas(sk)
  assert_true(a.length() == 2 && a.all(a => close(a, 300.0 - cut_off(3.0))))
}
