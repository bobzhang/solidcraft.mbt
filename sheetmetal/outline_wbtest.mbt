// Tests of the flat's outlines with free curves; the first ported from
// crates/doc/src/sheet_surface_convert.rs, the others new in this port.

///|
fn near_pair(got : (Double, Double)?, want : (Double, Double)) -> Bool {
  got is Some(g) &&
  (g.0 - want.0).abs() < 1.0e-9 &&
  (g.1 - want.1).abs() < 1.0e-9
}

///|
test "a line crosses an outline where its curves do" {
  let half = (start : Double) => {
    @values.Seg2::Arc(center=v2(0.0, 0.0), radius=2.0, start~, sweep=PI)
  }
  let disc : @values.Region2 = {
    outer: { segs: [half(0.0), half(PI)], },
    holes: [],
  }
  let root3 = 3.0.sqrt()
  assert_true(
    near_pair(
      extent_across(disc, v2(-5.0, 1.0), v2(1.0, 0.0)),
      (5.0 - root3, 5.0 + root3),
    ),
  )
  let arch : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v2(0.0, 0.0), b=v2(4.0, 0.0)),
        Cubic(
          p0=v2(4.0, 0.0),
          p1=v2(4.0, 3.0),
          p2=v2(0.0, 3.0),
          p3=v2(0.0, 0.0),
        ),
      ],
    },
    holes: [],
  }
  let reach = 22.0 * 5.0.sqrt() / 27.0
  assert_true(
    near_pair(
      extent_across(arch, v2(-1.0, 1.0), v2(1.0, 0.0)),
      (3.0 - reach, 3.0 + reach),
    ),
  )
  assert_true(extent_across(arch, v2(-1.0, 3.0), v2(1.0, 0.0)) is None)
}

///|
test "a line through the end of a curve crosses the outline once there" {
  // the line meets the outline where a line and a conic join, at (4, 1)
  let r : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v2(0.0, 0.0), b=v2(4.0, 0.0)),
        Line(a=v2(4.0, 0.0), b=v2(4.0, 1.0)),
        Conic(a=v2(4.0, 1.0), apex=v2(5.0, 3.0), b=v2(0.0, 3.0), w=0.5),
        Line(a=v2(0.0, 3.0), b=v2(0.0, 0.0)),
      ],
    },
    holes: [],
  }
  let all = crossings_across(r, v2(0.0, 1.0), v2(1.0, 0.0))
  assert_eq(all.length(), 2)
  assert_true(all[0].abs() < 1.0e-9 && (all[1] - 4.0).abs() < 1.0e-9)
}

///|
test "the halves of one curve share it, two curves that only meet don't" {
  let c : @values.Seg2 = Cubic(
    p0=v2(0.0, 0.0),
    p1=v2(1.0, 2.0),
    p2=v2(3.0, 2.0),
    p3=v2(4.0, 0.0),
  )
  let d : @values.Seg2 = Conic(
    a=v2(0.0, 0.0),
    apex=v2(2.0, 3.0),
    b=v2(4.0, 0.0),
    w=0.5,
  )
  let ends = [v2(0.0, 0.0), v2(4.0, 0.0)]
  assert_true(shared_run(c, c.part(0.0, 0.5), [c.start(), c.point_at(0.5)]))
  assert_true(!shared_run(c, d, ends))
  assert_eq(meetings(c, c.part(0.25, 0.75)).length(), 2)
}

///|
test "two plates joined and one cut from the other" {
  let plate = (x : Double) => {
    polygon([v2(x, 0.0), v2(x + 4.0, 0.0), v2(x + 4.0, 2.0), v2(x, 2.0)])
  }
  guard! flat_combine([plate(0.0)], [plate(3.0)], union=true) is [all]
  assert_true((all.area() - 14.0).abs() < 1.0e-9)
  assert_eq(all.outer.segs.length(), 4)
  guard! flat_combine([plate(0.0)], [plate(3.0)], union=false) is [left]
  assert_true((left.area() - 6.0).abs() < 1.0e-9)
  let apart = flat_combine([plate(0.0)], [plate(9.0)], union=true)
  assert_eq(apart.length(), 2)
  assert_true(flat_combine([plate(0.0)], [plate(0.0)], union=false).is_empty())
  // touching only at a corner
  let beyond = polygon([v2(4.0, 2.0), v2(6.0, 2.0), v2(6.0, 5.0), v2(4.0, 5.0)])
  assert_eq(flat_combine([plate(0.0)], [beyond], union=true).length(), 2)
}
