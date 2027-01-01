// New in this port, not ported: blends of part of a rim that a block or a post stands over, and of
// the valley under one (rim_to_walls.mbt). The volumes, areas and counts are those the original's
// app shows for the same designs.

///|
fn upright(
  x : Double,
  y : Double,
  z : Double,
  r : Double,
  high : Double,
) -> @brep.Brep raise {
  @primitives.make_cylinder(
    @values.vec3(x, y, z),
    @values.vec3(0.0, 0.0, 1.0),
    r,
    high,
  ).brep
}

///|
fn block_at(
  x : Double,
  y : Double,
  z : Double,
  size : (Double, Double, Double),
) -> @brep.Brep raise {
  @primitives.make_box(
    @values.vec3(x, y, z),
    @values.vec3(size.0, size.1, size.2),
  ).brep
}

///|
test "a boss's rim is rounded up to a block that stands over it" {
  let body = combined_with(
    upright(0.0, 0.0, 0.0, 6.5, 6.39),
    block_at(1.31, -7.68, 6.39, (4.71, 3.76, 4.15)),
    Union,
  )
  let picks = @dress.EdgePicks::at([
    @values.vec3(-6.303859169632374, -1.5847269699988786, 6.39),
  ])
  blend_is(
    @dress.fillet(body, picks, 0.99, tangent_chain=true),
    914.262446774,
    604.912637756,
    11,
  )
}

///|
test "a hole's rim is chamfered up to a post beside it" {
  let plate = block_at(-14.79, -14.79, 0.0, (29.58, 29.58, 5.06))
  let body = combined_with(
    plate,
    upright(0.0, 0.0, -1.0, 4.93, 7.06),
    Difference,
  )
  let body = combined_with(body, upright(5.37, 0.37, 5.06, 2.64, 3.03), Union)
  let picks = @dress.EdgePicks::at([
    @values.vec3(2.7308745968106947, -4.104536994168042, 5.06),
  ])
  blend_is(
    @dress.chamfer(body, picks, 0.53, tangent_chain=true),
    4103.58125956,
    2410.39078252,
    11,
  )
}

///|
test "the valley under a post that stands out over a boss" {
  let body = combined_with(
    upright(0.0, 0.0, 0.0, 7.22, 10.1),
    upright(5.41, 1.84, 10.1, 2.73, 5.54),
    Union,
  )
  let picks = @dress.EdgePicks::at([
    @values.vec3(6.819600197775558, 2.3709603840004507, 10.1),
  ])
  blend_is(
    @dress.fillet(body, picks, 0.57, tangent_chain=true),
    1784.09885087,
    888.804520164,
    7,
  )
}

///|
test "a rim that a block leaves open in two places, rounded in one" {
  let plate = block_at(-21.27, -21.27, 0.0, (42.54, 42.54, 6.01))
  let body = combined_with(
    plate,
    upright(0.0, 0.0, -1.0, 7.09, 8.01),
    Difference,
  )
  let body = combined_with(
    body,
    block_at(-2.78, -5.96, 6.01, (9.41, 9.46, 5.34)),
    Union,
  )
  let picks = @dress.EdgePicks::at([
    @values.vec3(-0.7368434777765891, -7.051607028845134, 6.01),
  ])
  blend_is(
    @dress.fillet(body, picks, 0.4, tangent_chain=true),
    10401.0729875,
    4959.86397873,
    15,
  )
}

///|
test "a block's corner that ends on the band itself is refused, as in the original's app" {
  let body = combined_with(
    upright(0.0, 0.0, 0.0, 4.49, 7.83),
    block_at(-4.52, -2.86, 7.83, (5.1, 7.07, 5.13)),
    Union,
  )
  let picks = @dress.EdgePicks::at([
    @values.vec3(4.291431432162696, 1.320498490361135, 7.83),
  ])
  let made = Some(@dress.chamfer(body, picks, 0.37, tangent_chain=true)) catch {
    _ => None
  }
  assert_true(made is None)
}

///|
test "the valley under a post whose own seam ends on the band" {
  let body = upright(0.0, 0.0, 0.0, 7.6, 9.08)
  let body = combined_with(body, upright(-2.6, 4.65, 9.08, 6.01, 3.51), Union)
  let picks = @dress.EdgePicks::at([
    @values.vec3(-6.654906782456759, 3.6704517047375815, 9.08),
  ])
  blend_is(
    @dress.fillet(body, picks, 1.09, tangent_chain=true),
    2049.42058539,
    1003.57333098,
    7,
  )
}

///|
test "a boss's rim chamfered between two posts on both sides" {
  let body = upright(0.0, 0.0, 0.0, 5.1, 8.48)
  let body = combined_with(body, upright(4.24, 4.67, 8.48, 2.3, 6.09), Union)
  let body = combined_with(body, upright(3.54, -1.4, 8.48, 3.15, 2.53), Union)
  let picks = @dress.EdgePicks::at([
    @values.vec3(1.7058855891671, 4.806241187942196, 8.48),
    @values.vec3(4.599906527952325, 2.20246678388156, 8.48),
  ])
  blend_is(
    @dress.chamfer(body, picks, 0.7, tangent_chain=true),
    867.953538775,
    612.320890743,
    11,
  )
}

///|
test "the valleys under two posts at once" {
  let body = upright(0.0, 0.0, 0.0, 4.06, 8.32)
  let body = combined_with(body, upright(4.27, -2.6, 8.32, 1.91, 3.84), Union)
  let body = combined_with(body, upright(-3.75, -1.11, 8.32, 1.17, 3.64), Union)
  let picks = @dress.EdgePicks::at([
    @values.vec3(-4.056996099439688, -0.15614944486341506, 8.32),
    @values.vec3(3.930628618883728, -1.0167392293071982, 8.32),
  ])
  blend_is(
    @dress.fillet(body, picks, 0.2, tangent_chain=true),
    490.559484162,
    411.082398433,
    11,
  )
}

///|
test "the valley under a block that begins just inside the rim" {
  // (the app's design has a cut that takes nothing off besides)
  let body = upright(0.0, 0.0, 0.0, 5.44, 10.63)
  let body = combined_with(body, upright(3.8, -2.28, 10.63, 4.15, 6.7), Union)
  let body = combined_with(
    body,
    block_at(5.13, -3.66, 10.63, (6.7, 5.4, 4.08)),
    Union,
  )
  let picks = @dress.EdgePicks::at([
    @values.vec3(1.4088454379409898, -5.2544033469075115, 10.63),
  ])
  blend_is(
    @dress.fillet(body, picks, 0.35, tangent_chain=true),
    1450.15316262,
    857.955521893,
    13,
  )
}

///|
test "a hole's rim whose other open piece has a block's corner beside it" {
  let plate = block_at(-26.79, -26.79, 0.0, (53.58, 53.58, 9.57))
  let body = combined_with(
    plate,
    upright(0.0, 0.0, -1.0, 8.93, 11.57),
    Difference,
  )
  let body = combined_with(
    body,
    block_at(-8.61, 2.41, 9.57, (11.18, 4.15, 5.46)),
    Union,
  )
  let body = combined_with(body, upright(9.5, 2.71, 9.57, 3.36, 3.1), Union)
  let picks = @dress.EdgePicks::at([
    @values.vec3(2.1635001771813918, 8.663957928299057, 9.57),
  ])
  blend_is(
    @dress.chamfer(body, picks, 1.32, tangent_chain=true),
    25425.2331452,
    8157.75059229,
    17,
  )
}

///|
test "both pieces of a rim are named as blended by a pick on one" {
  let body = combined_with(
    upright(0.0, 0.0, 0.0, 8.0, 10.0),
    block_at(5.0, -2.0, 7.0, (6.0, 4.0, 10.0)),
    Difference,
  )
  let picks = @dress.EdgePicks::at([@values.vec3(0.0, 8.0, 10.0)])
  let all = @dress.blended_edges(body, picks, tangent_chain=true)
  let one = @dress.blended_edges(body, picks)
  assert_eq(one.length(), 1)
  assert_eq(all.length(), 2)
  assert_true(all.contains(one[0]) && all[0] != all[1])
  assert_eq(@dress.count_edges(body, picks, tangent_chain=true), 2)
}
