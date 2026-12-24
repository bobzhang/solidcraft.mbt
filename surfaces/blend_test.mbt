// Blends against the original's own tests (crates/engine/src/cmd/surface.rs,
// `surface_blend_bridges_…`; bridge_tests.rs) and what the released app reports.

///|
fn plain_blend(conditions : (Int32, Int32)) -> @surfaces.BlendSpec {
  { conditions, crown: (0.0, 0.0), align: None, seam: None, }
}

///|
fn block(
  region : @values.Region2,
  low : Double,
  high : Double,
) -> @brep.Brep raise {
  @extrude.extrude_region(@values.plane_xy, region, low, high).brep
}

///|
fn post(
  x : Double,
  r : Double,
  low : Double,
  high : Double,
) -> @brep.Brep raise {
  block(
    { outer: @values.Loop2::circle(@values.vec2(x, 0.0), r), holes: [], },
    low,
    high,
  )
}

///|
fn blend_refusal(run : () -> @surfaces.Made raise) -> String {
  try run() catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
}

///|
/// `surface_blend_bridges_two_box_rims`: the flat sheet between two level tops.
test "two level rims" {
  let a = block(rect(0.0, 0.0, 40.0, 10.0), 0.0, 10.0)
  let b = block(rect(0.0, 20.0, 40.0, 30.0), 0.0, 10.0)
  let on = p3(20.0, 10.0, 10.0)
  let to = p3(20.0, 20.0, 10.0)
  let m = @surfaces.blend_between(a, [on], b, [to], plain_blend((2, 2)))
  let (volume, area, seen, raw) = tuple(m)
  assert_true(volume is None)
  assert_true(near(area, 400.0))
  assert_eq(seen, [1, 1, 1])
  assert_eq(raw, [1, 4, 4])
  assert_eq(m.notes, [])
  let (lo, hi) = corners(m.body)
  assert_true(near(lo.z, 10.0) && near(hi.z, 10.0))
  // the same edge twice, a pick in the air, edges with a gap between, no picks
  let with_ = (x, y) => {
    blend_refusal(() => @surfaces.blend_between(a, x, b, y, plain_blend((2, 2))))
  }
  assert_true(with_([p3(20.0, 14.0, 10.0)], [to]).contains("no edge near"))
  assert_true(with_([on, p3(20.0, 0.0, 10.0)], [to]).contains("do not run on"))
  assert_true(with_([], [to]) != "made")
  assert_true(
    blend_refusal(() => {
      @surfaces.blend_between(a, [on], a, [on], plain_blend((2, 2)))
    }).contains("coincide"),
  )
}

///|
/// A step of 5 mm across 10: the app's areas for every order, and for fuller blends.
test "a step, by continuity and bulge" {
  let a = block(rect(0.0, 0.0, 40.0, 10.0), 0.0, 10.0)
  let b = block(rect(0.0, 20.0, 40.0, 30.0), 5.0, 15.0)
  let area = (spec : @surfaces.BlendSpec) => {
    tuple(
      @surfaces.blend_between(
        a,
        [p3(20.0, 10.0, 10.0)],
        b,
        [p3(20.0, 20.0, 15.0)],
        spec,
      ),
    ).1
  }
  let close = (got : Double, want : Double) => {
    assert_true((got - want).abs() < 1.0e-6 * want)
  }
  close(area(plain_blend((1, 1))), 40.0 * 125.0.sqrt())
  close(area(plain_blend((2, 2))), 448.836180218)
  close(area(plain_blend((3, 3))), 450.700550575)
  close(area(plain_blend((4, 4))), 452.140931246)
  close(area(plain_blend((2, 4))), 451.892272816)
  close(area({ ..plain_blend((2, 2)), crown: (0.6, 0.6), }), 450.548561233)
  close(area({ ..plain_blend((2, 2)), crown: (-0.5, 2.0), }), 452.73180477)
  let seam = Some((p3(0.0, 10.0, 10.0), p3(40.0, 20.0, 15.0)))
  close(area({ ..plain_blend((2, 2)), seam, }), 289.824000147)
}

///|
/// `surface_blend_bridges_two_tube_rims`, and a neck between rims of two sizes.
test "round rims" {
  let low = post(0.0, 10.0, 0.0, 30.0)
  let m = (high, r : Double, spec) => {
    tuple(
      @surfaces.blend_between(
        low,
        [p3(0.0, 10.0, 30.0)],
        high,
        [p3(0.0, r, 40.0)],
        spec,
      ),
    )
  }
  let wall = post(0.0, 10.0, 40.0, 70.0)
  let (_, area, _, raw) = m(wall, 10.0, plain_blend((2, 2)))
  assert_true((area - 628.317996164).abs() < 1.0e-6 * area)
  assert_eq(raw, [1, 4, 4])
  let neck = post(0.0, 6.0, 40.0, 70.0)
  for
    x in [
      ((1, 1), 541.375289947),
      ((2, 2), 542.715548823),
      ((3, 3), 544.252785904),
      ((4, 4), 545.441137531),
    ] {
    let (_, area, _, _) = m(neck, 6.0, plain_blend(x.0))
    assert_true((area - x.1).abs() < 1.0e-6 * area)
  }
  // a quarter turn between the seams
  let seam = Some((p3(10.0, 0.0, 30.0), p3(0.0, 10.0, 40.0)))
  let (_, area, _, _) = m(wall, 10.0, { ..plain_blend((2, 2)), seam, })
  assert_true((area - 624.234609979).abs() < 1.0e-6 * area)
  // a closed rim and an open edge
  let box_ = block(rect(-20.0, 30.0, 20.0, 40.0), 30.0, 40.0)
  assert_true(
    blend_refusal(() => {
      @surfaces.blend_between(
        low,
        [p3(0.0, 10.0, 30.0)],
        box_,
        [p3(0.0, 30.0, 40.0)],
        plain_blend((2, 2)),
      )
    }).contains("closed chain"),
  )
}
