// Two sheets trimmed by each other, one stopping short of the other too: tests of the original's
// crates/kernel-solidcore/src/surface_trim.rs, with its numbers.

///|
fn bent(
  a : (Double, Double),
  b : (Double, Double),
  c : (Double, Double),
  z0 : Double,
  z1 : Double,
) -> @brep.Brep raise {
  let p = (q : (Double, Double)) => @values.vec2(q.0, q.1)
  @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Line(a=p(a), b=p(b)), Line(a=p(b), b=p(c))]],
    z0,
    z1,
  ).body
}

///|
fn stitched_floor(join : Double) -> @brep.Brep raise {
  @surfaces.stitch(
    [floor(-10.0, 0.0, join, 10.0), floor(join, 0.0, 10.0, 10.0)],
    0.0,
  ).body
}

///|
/// Both trimmed, their areas and faces, and the faces and area of the two sewn.
fn trimmed(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  extend_ : Bool,
  want_a : (Int32, Double),
  want_b : (Int32, Double),
) -> Unit raise {
  let (ta, tb) = @surfaces.mutual_trim(a, b, Side(at_a), Side(at_b), extend_)
  for t in [(ta, want_a), (tb, want_b)] {
    let (made, (faces, area)) = t
    assert_eq(made.body.faces.length(), faces)
    let got = @tess.measure(made.body).area
    assert_true((got - area).abs() < 1.0e-9 * area, msg="\{got} is not \{area}")
    made.body.validate_built()
  }
  let sewn = @surfaces.stitch([ta.body, tb.body], 0.0).body
  assert_eq(sewn.faces.length(), want_a.0 + want_b.0)
  let got = @tess.measure(sewn).area
  assert_true((got - want_a.1 - want_b.1).abs() < 1.0e-6)
}

///|
fn not_trimmed(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  extend_ : Bool,
) -> String {
  refusal(() => @surfaces.mutual_trim(a, b, Side(at_a), Side(at_b), extend_).0)
}

///|
let on_floor : @values.Vec3 = { x: 7.0, y: 6.0, z: 0.0, }

///|
let on_wall : @values.Vec3 = { x: 0.0, y: 6.0, z: 6.0, }

///|
let bent_top : Double = 10.0 * (10.0 + 5.0 * 2.0.sqrt())

///|
/// `a_short_sheet_is_extended_to_meet`.
test "a sheet 3 short of the other is extended to it" {
  let a = floor(-10.0, 0.0, 10.0, 10.0)
  let b = upright(0.0, 0.0, 3.0, 10.0, 10.0)
  let (at_a, at_b) = (p3(5.0, 5.0, 0.0), p3(0.0, 5.0, 5.0))
  assert_true(not_trimmed(a, b, at_a, at_b, false).contains("extend"))
  trimmed(a, b, at_a, at_b, true, (1, 100.0), (1, 100.0))
}

///|
/// `a_short_sheet_of_several_faces_is_extended_to_meet`.
test "a bent wall 3 short of a floor comes down to it" {
  let short = bent((0.0, 0.0), (0.0, 10.0), (5.0, 15.0), 3.0, 10.0)
  let f = floor(-10.0, 0.0, 10.0, 10.0)
  assert_eq(
    not_trimmed(f, short, on_floor, on_wall, false),
    "the second surface does not reach the other one: extend it to meet",
  )
  trimmed(f, short, on_floor, on_wall, true, (1, 100.0), (2, bent_top))
  trimmed(short, f, on_wall, on_floor, true, (2, bent_top), (1, 100.0))
  let near = @surfaces.stitch(
      [floor(3.0, 0.0, 5.0, 10.0), floor(5.0, 0.0, 10.0, 10.0)],
      0.0,
    ).body
  trimmed(
    near,
    upright(0.0, 0.0, -10.0, 10.0, 10.0),
    on_floor,
    on_wall,
    true,
    (2, 100.0),
    (1, 100.0),
  )
}

///|
/// `a_surface_short_of_a_bent_wall_is_extended`.
test "a floor short of a wall bent away from it is extended" {
  let f = floor(3.0, 0.0, 10.0, 10.0)
  let w = bent((0.0, 0.0), (0.0, 10.0), (-5.0, 15.0), -10.0, 10.0)
  assert_eq(
    not_trimmed(f, w, on_floor, on_wall, false),
    "the first surface does not reach the other one: extend it to meet",
  )
  trimmed(f, w, on_floor, on_wall, true, (1, 100.0), (2, bent_top))
}

///|
/// `a_short_wall_comes_down_to_a_stitched_floor`.
test "a bent wall comes down to a stitched floor's plane" {
  trimmed(
    stitched_floor(5.0),
    bent((0.0, 0.0), (0.0, 10.0), (5.0, 15.0), 3.0, 10.0),
    on_floor,
    on_wall,
    true,
    (2, 100.0),
    (2, bent_top),
  )
}

///|
/// `a_cut_along_a_join_parts_the_surface`.
test "a wall along a floor's join parts it, extended or not" {
  for extend_ in [false, true] {
    trimmed(
      stitched_floor(0.0),
      upright(0.0, 0.0, -10.0, 10.0, 10.0),
      on_floor,
      on_wall,
      extend_,
      (1, 100.0),
      (1, 100.0),
    )
  }
}

///|
/// `a_sheet_that_crosses_without_parting_is_refused`.
test "a wall inside a floor doesn't cut it through" {
  for c in [(-10.0, false), (3.0, true)] {
    assert_eq(
      not_trimmed(
        floor(-10.0, 0.0, 10.0, 10.0),
        bent((0.0, 2.0), (0.0, 6.0), (2.0, 8.0), c.0, 10.0),
        on_floor,
        p3(0.0, 4.0, 6.0),
        c.1,
      ),
      "the other surface meets the first surface only inside it and does not cut it through: make it reach across the first surface, or end on its edge",
    )
  }
}

///|
/// Of `a_surface_ending_on_a_wall_of_several_faces_is_kept_whole`, the walls bent away.
test "a floor that ends on a bent wall stays whole" {
  for z0 in [-10.0, 3.0] {
    trimmed(
      floor(0.0, 0.0, 10.0, 10.0),
      bent((0.0, 0.0), (0.0, 10.0), (-5.0, 15.0), z0, 10.0),
      p3(5.0, 5.0, 0.0),
      p3(0.0, 5.0, 5.0),
      z0 > 0.0,
      (1, 100.0),
      (2, bent_top),
    )
  }
}

///|
/// Of `curved_sheets_of_several_faces_trim_each_other`, the wall with a rounded corner.
test "a wall with a rounded corner comes down to a floor" {
  let quarter = @values.TAU / 4.0
  for z0 in [-10.0, 3.0] {
    let w = @surfaces.extrude_sheet(
        @values.plane_xy,
        [
          [
            Arc(
              center=@values.vec2(5.0, 10.0),
              radius=5.0,
              start=quarter,
              sweep=quarter,
            ),
            Line(a=@values.vec2(0.0, 10.0), b=@values.vec2(0.0, 0.0)),
          ],
        ],
        z0,
        10.0,
      ).body
    trimmed(
      floor(-10.0, 0.0, 10.0, 10.0),
      w,
      on_floor,
      on_wall,
      z0 > 0.0,
      (1, 100.0),
      (2, 10.0 * (10.0 + 10.0 * quarter / 2.0)),
    )
  }
}

///|
/// `the_short_sheet_grows_first_and_cuts_the_other_as_grown`, with flat patches for the flat
/// nets.
test "the short sheet grows first and cuts the other as grown" {
  let a = floor(0.0, 0.0, 100.0, 120.0)
  let b = upright(50.0, -10.0, 5.0, 130.0, 40.0)
  trimmed_apart(a, b, p3(25.0, 60.0, 0.0), p3(50.0, 60.0, 20.0), 6000.0, 5600.0)
}

///|
fn trimmed_apart(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  want_a : Double,
  want_b : Double,
) -> Unit raise {
  assert_true(not_trimmed(a, b, at_a, at_b, false).contains("extend"))
  let (ta, tb) = @surfaces.mutual_trim(a, b, Side(at_a), Side(at_b), true)
  assert_true((@tess.measure(ta.body).area - want_a).abs() < 1.0e-6 * want_a)
  assert_true((@tess.measure(tb.body).area - want_b).abs() < 1.0e-6 * want_b)
}

///|
/// The floor's end follows both faces of the wall, so no one of them stops it whole; and a floor
/// joined where the wall's first face stands, which its second leaves. The areas are worked out
/// by hand: 14 by 18 less the triangle of 3 by 8, and 12 by 18 less that of 1 by 10.
test "a floor against a wall bent into it" {
  trimmed(
    floor(3.5, 0.0, 14.0, 18.0),
    bent((0.0, 0.0), (0.0, 10.0), (3.0, 18.0), -8.0, 8.0),
    p3(12.0, 6.0, 0.0),
    p3(0.0, 6.0, 5.0),
    true,
    (1, 14.0 * 18.0 - 12.0),
    (2, 8.0 * (10.0 + 73.0.sqrt())),
  )
  let joined = @surfaces.stitch(
      [floor(-12.0, 0.0, 0.0, 18.0), floor(0.0, 0.0, 14.0, 18.0)],
      0.0,
    ).body
  for z0 in [0.0, -2.0, 2.0] {
    trimmed(
      joined,
      bent((0.0, 0.0), (0.0, 8.0), (-1.0, 18.0), z0, 8.0),
      p3(-11.0, 4.0, 0.0),
      p3(0.0, 4.0, 7.0),
      true,
      (1, 12.0 * 18.0 - 5.0),
      (2, 8.0 * (8.0 + 101.0.sqrt())),
    )
  }
}
