// Ends fitted to tubes. Ported from `crates/doc/src/frame_multi_trim_tests.rs`, by its tests' names. Left
// out: `a_fitted_ends_clip_faces_are_named_for_the_zone` (those faces get no names of their own here) and
// `auto_groups_sharing_a_point_fit_across` (lines in two planes at once, which no design here holds); the
// outline tests are in frame/outlines_test.mbt.

///|
/// The plane square to the line from `a` towards `b`, centred on `a`, as a member's section is placed.
fn member_plane(a : @values.Vec3, b : @values.Vec3) -> @values.Plane raise {
  guard @frame.UpAxis::named("Z") is Some(up) &&
    @frame.member_axes(b - a, 0.0, up) is Some((x, y)) &&
    @geom.plane_new(a, x, y) is Some(plane) else {
    fail("no plane")
  }
  plane
}

///|
fn fit_section(
  kind : String,
  dims : Map[String, Double],
) -> Array[@values.Region2] raise {
  [@frame.Profile::of(kind, dims).region()]
}

///|
fn fit_box_tube() -> Array[@values.Region2] raise {
  fit_section("rect_tube", { "width": 40.0, "height": 40.0, "wall": 3.0 })
}

///|
/// A tube on the line from `a` to `b`, built from `start` to `end` along it.
fn fit_member(
  regions : Array[@values.Region2],
  a : @values.Vec3,
  b : @values.Vec3,
  start : Double,
  end : Double,
) -> Shape raise {
  let made = prism_of(member_plane(a, b), whole_arcs(regions[0]).0, start, end)
  stock_shape(made.brep, no_names(made.brep))
}

///|
fn fit_tool_of(
  regions : Array[@values.Region2],
  a : @values.Vec3,
  b : @values.Vec3,
  start : Double,
  end : Double,
) -> @brep.Brep raise {
  stock_tool(
    member_plane(a, b),
    @frame.squared_outline(regions),
    start,
    end,
    [],
    0.0,
  )
}

///|
/// A 40 × 40 tool tube along +Y at `x`, from y = −200 to 200.
fn fit_box_tool(x : Double) -> @brep.Brep raise {
  fit_tool_of(
    fit_box_tube(),
    @values.vec3(x, -200.0, 0.0),
    @values.vec3(x, 200.0, 0.0),
    0.0,
    400.0,
  )
}

///|
fn box_member() -> (Shape, FitEnd) raise {
  let x = @values.vec3(1.0, 0.0, 0.0)
  let m = fit_member(
    fit_box_tube(),
    @values.vec3_zero,
    x.scale(300.0),
    0.0,
    320.0,
  )
  // Its middle in the wall, halfway along.
  (
    m,
    {
      end: x.scale(300.0),
      toward: x,
      middle: @values.vec3(150.0, 18.5, 0.0),
      id: "m",
      doubts: [],
    },
  )
}

///|
fn fit_measure(shape : Shape) -> (Double, Box) raise {
  let brep = brep_of(shape)
  brep.validate_built()
  (stock_mass(brep).0, exact_box(brep))
}

///|
fn fit_same(got : Double, want : Double, part~ : Double = 1.0e-9) -> Unit raise {
  if !((got - want).abs() <= part * want) {
    fail("\{got}, not \{want}")
  }
}

///|
test "a_box_end_fits_flat_on_a_box_side" {
  let (m, end) = box_member()
  guard end.fitted(2UL, m, [fit_box_tool(300.0)], 0.0, false) is Some(fitted) else {
    fail("nothing left")
  }
  let (v, b) = fit_measure(fitted)
  assert_true((b.hi.x - 280.0).abs() < 1.0e-6)
  fit_same(v, frame_tube_area() * 280.0)
}

///|
test "a_round_end_is_fishmouthed" {
  let tube = fit_section("round_tube", { "diameter": 40.0, "wall": 3.0 })
  let v = @values.vec3
  let left = fit_member(
    tube,
    v(0.0, 0.0, 0.0),
    v(0.0, 400.0, 0.0),
    -20.0,
    420.0,
  )
  let bottom = fit_tool_of(
    tube,
    v(0.0, 0.0, 0.0),
    v(600.0, 0.0, 0.0),
    -20.0,
    620.0,
  )
  let top = fit_tool_of(
    tube,
    v(600.0, 400.0, 0.0),
    v(0.0, 400.0, 0.0),
    -20.0,
    620.0,
  )
  let middle = v(18.5, 200.0, 0.0)
  let start : FitEnd = {
    end: v(0.0, 0.0, 0.0),
    toward: v(0.0, -1.0, 0.0),
    middle,
    id: "left",
    doubts: [],
  }
  let end : FitEnd = {
    end: v(0.0, 400.0, 0.0),
    toward: v(0.0, 1.0, 0.0),
    middle,
    id: "left",
    doubts: [],
  }
  guard start.fitted(2UL, left, [bottom, top], 0.0, false) is Some(once) &&
    end.fitted(2UL, once, [bottom, top], 0.0, false) is Some(fitted) else {
    fail("nothing left")
  }
  let (volume, b) = fit_measure(fitted)
  assert_true(b.lo.y.abs() < 1.0e-3 && (b.hi.y - 400.0).abs() < 1.0e-3)
  // A·360 + 2∫(20 − √(400 − z²)) dA over the annulus.
  fit_same(volume, 129_458.17, part=1.0e-3)
}

///|
test "a_far_tool_leaves_the_end_alone" {
  let (m, end) = box_member()
  guard end.fitted(2UL, m, [fit_box_tool(800.0)], 0.0, false) is Some(fitted) else {
    fail("nothing left")
  }
  assert_true(physical_equal(fitted, m))
  fit_same(fit_measure(fitted).0, frame_tube_area() * 320.0)
}

///|
test "a_member_wholly_inside_a_tool_is_cut_away" {
  let (m, end) = box_member()
  let tool = fit_tool_of(
    fit_box_tube(),
    @values.vec3(-50.0, 0.0, 0.0),
    @values.vec3(400.0, 0.0, 0.0),
    0.0,
    450.0,
  )
  assert_true(end.fitted(2UL, m, [tool], 0.0, false) is None)
}

///|
test "an_oblique_tool_crossing_mid_span_leaves_the_member_whole" {
  let v = @values.vec3
  let m = fit_member(
    fit_box_tube(),
    v(0.0, 0.0, 0.0),
    v(600.0, 0.0, 0.0),
    0.0,
    600.0,
  )
  let (a, b) = (v(0.0, -200.0, 0.0), v(800.0, 600.0, 0.0))
  let tool = fit_tool_of(fit_box_tube(), a, b, 0.0, a.dist(b))
  let end : FitEnd = {
    end: v(600.0, 0.0, 0.0),
    toward: v(1.0, 0.0, 0.0),
    middle: v(300.0, 18.5, 0.0),
    id: "m",
    doubts: [],
  }
  guard end.fitted(2UL, m, [tool], 0.0, false) is Some(fitted) else {
    fail("nothing left")
  }
  assert_true(physical_equal(fitted, m))
}

///|
test "an_x_brace_crossing_does_not_cut_the_brace" {
  let v = @values.vec3
  let (a, b) = (v(0.0, 0.0, 0.0), v(600.0, 400.0, 0.0))
  let len = a.dist(b)
  let brace = fit_member(fit_box_tube(), a, b, 0.0, len)
  let (c, d) = (v(0.0, 400.0, 0.0), v(600.0, 0.0, 0.0))
  let other = fit_tool_of(fit_box_tube(), c, d, 0.0, c.dist(d))
  let side = fit_tool_of(fit_box_tube(), d, b, -20.0, 420.0)
  guard (b - a).normalized() is Some(toward) &&
    @frame.UpAxis::named("Z") is Some(up) &&
    @frame.member_axes(toward, 0.0, up) is Some((x, _)) else {
    fail("no axes")
  }
  let end : FitEnd = {
    end: b,
    toward,
    middle: (a + b).scale(0.5) + x.scale(18.5),
    id: "brace",
    doubts: [],
  }
  guard end.fitted(2UL, brace, [other, side], 0.0, false) is Some(fitted) else {
    fail("nothing left")
  }
  let (got, box) = fit_measure(fitted)
  let (all, was) = fit_measure(brace)
  assert_true(box.lo.dist(was.lo) < 1.0e-6 && (box.hi.x - 580.0).abs() < 1.0e-6)
  assert_true(got > frame_tube_area() * (len - 100.0) && got < all)
}

///|
test "a_grown_tool_stands_off_by_the_gap" {
  let v = @values.vec3
  let plane = member_plane(v(300.0, -200.0, 0.0), v(300.0, 200.0, 0.0))
  let cut : @frame.Cut = {
    origin: v(300.0, 100.0, 0.0),
    normal: v(0.0, -1.0, 0.0),
  }
  let squared = @frame.squared_outline(fit_box_tube())
  let p = exact_box(stock_tool(plane, squared, 0.0, 400.0, [cut], 0.0))
  let g = exact_box(stock_tool(plane, squared, 0.0, 400.0, [cut], 2.0))
  let on = (x : Double, y : Double) => (x - y).abs() < 1.0e-9
  assert_true(on(p.lo.x, 280.0) && on(p.hi.y, 100.0))
  assert_true(on(g.lo.x, 278.0) && on(g.hi.x, 322.0))
  assert_true(on(g.lo.z, -22.0) && on(g.hi.z, 22.0))
  assert_true(on(g.hi.y, 102.0) && on(g.lo.y, -200.0))
  // The real shape grows too, its radii kept: its round corners 6 + 2 out.
  let filled = @frame.filled_outline(fit_box_tube())
  let coped = stock_tool(plane, filled, 0.0, 400.0, [cut], 2.0)
  fit_same(stock_mass(coped).0, (44.0 * 44.0 - (4.0 - FRAME_PI) * 64.0) * 302.0)
}

///|
test "a_gap_wider_than_a_channels_root_radius_grows_it_as_if_its_inside_corners_were_sharp" {
  let v = @values.vec3
  let plane = member_plane(v(300.0, -200.0, 0.0), v(300.0, 200.0, 0.0))
  let tool = (root : Double, gap : Double) => {
    let channel = fit_section("channel", {
      "height": 150.0,
      "width": 75.0,
      "web": 6.0,
      "flange": 9.0,
      "root_radius": root,
    })
    stock_tool(plane, @frame.squared_outline(channel), 0.0, 400.0, [], gap)
  }
  let (p, g) = (exact_box(tool(5.0, 0.0)), exact_box(tool(5.0, 10.0)))
  for t in [(p.lo.x, p.hi.x, g.lo.x, g.hi.x), (p.lo.z, p.hi.z, g.lo.z, g.hi.z)] {
    assert_true((t.2 - (t.0 - 10.0)).abs() < 1.0e-9)
    assert_true((t.3 - (t.1 + 10.0)).abs() < 1.0e-9)
  }
  // 95 × 170 less a slot 69 deep and 112 wide, over 400.
  fit_same(stock_mass(tool(5.0, 10.0)).0, 8422.0 * 400.0)
  fit_same(stock_mass(tool(0.0, 10.0)).0, 8422.0 * 400.0)
}
