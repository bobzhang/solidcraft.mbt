// New in this port, not ported: chamfers round balls and tori on the flat ends of lofts, together
// with the loft's own rim (`offsets_on_curves`, laid_on_cone.mbt). The volumes, areas and counts
// are those the original's app shows for the same designs.

///|
/// A loft from a circle about the origin to one `x` away along X at the height `z`.
fn widening(
  r : Double,
  top : Double,
  x : Double,
  z : Double,
) -> @brep.Brep raise {
  @loft.loft(
    [section(0.0, round(r, 0.0)), section(z, round(top, x))],
    measured=true,
  ).brep
}

///|
fn combined_with(
  body : @brep.Brep,
  tool : @brep.Brep,
  how : @boolean.Op,
) -> @brep.Brep raise {
  guard @boolean.boolean(body, tool, how).body is Some(made) else {
    fail("no body")
  }
  made
}

///|
test "a groove's rim and the loft's own, chamfered together" {
  let at = @values.vec3
  let groove = @primitives.make_torus(at(-0.31, 0.06, -0.2), 1.98, 0.69).brep
  let body = combined_with(widening(5.51, 8.07, 1.54, 11.3), groove, Difference)
  let picks = [
    at(-0.697720497, 1.321377519, 0.0),
    at(-1.618903777, 5.266806486, 0.0),
  ]
  blend_is(
    @dress.chamfer(body, @dress.EdgePicks::at(picks), 0.25),
    1648.91956776,
    797.263518072,
    7,
  )
}

///|
test "a bored ball's foot is chamfered to one cone" {
  let at = @values.vec3
  let ball = @primitives.make_sphere(at(0.08, -0.22, 0.58), 1.94).brep
  let bore = @primitives.make_cylinder(
      at(-0.23, -0.22, -20.0),
      at(0.0, 0.0, 1.0),
      0.52,
      60.0,
    ).brep
  let body = combined_with(widening(6.38, 4.36, 1.91, 9.7), ball, Union)
  let body = combined_with(body, bore, Difference)
  let foot = [
    at(1.389045454, 1.089045454, 0.0),
    at(-1.229045454, -1.529045454, 0.0),
  ]
  let made = @dress.chamfer(body, @dress.EdgePicks::at(foot), 0.12)
  let rim = [at(-1.874520163, 6.09840751, 0.0)]
  blend_is(
    @dress.chamfer(made.body, @dress.EdgePicks::at(rim), 0.4),
    885.461669205,
    552.275565101,
    7,
  )
}

///|
/// The original's app makes 1621.46818824 of both rims in one step, but 1620.89837159 after a cut
/// flush with the lower rim that takes nothing off, for it has that rim in two pieces then. The
/// record is the same for both, so the step is refused unless the caller knows (`whole_rims`);
/// each rim alone is one body in both.
test "both rims of a loft in one step can't be told from those after a flush cut" {
  let at = @values.vec3
  let funnel = @primitives.make_cone(
      at(-0.37, 0.1, 0.0),
      at(0.0, 0.0, 1.0),
      2.47,
      0.99,
      2.96,
    ).brep
  let body = combined_with(widening(5.51, 8.07, 1.54, 11.3), funnel, Difference)
  let (top, foot) = (
    at(-0.831062337, 7.713816396, 11.3),
    at(-1.618903777, 5.266806486, 0.0),
  )
  let both = @dress.EdgePicks::at([top, foot])
  let mut told = ""
  let made = Some(@dress.chamfer(body, both, 0.4)) catch {
    e => {
      told = "\{e}"
      None
    }
  }
  assert_true(made is None)
  assert_true(told.contains("the rim of a wall curved both ways beside"))
  let known = @dress.chamfer(body, both, 0.4, whole_rims=true)
  blend_is(known, 1621.46818824, 796.982301192, 7)
  let one = @dress.chamfer(body, @dress.EdgePicks::at([foot]), 0.4)
  assert_eq(one.warning, "")
}
