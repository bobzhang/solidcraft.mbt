// New in this port, not ported: chamfers of two sizes where the two faces of an edge lean alike.
// The volumes are the web app 0.70.0's for the same designs, named in each test.

///|
fn has_volume(name : String, made : Dressed, app : Double) -> Unit raise Error {
  let (v, _) = measure(made.body)
  guard (v - app).abs() < 1.0e-9 * app else {
    fail("\{name}: \{v}, not \{app}")
  }
}

///|
fn pierced_wall() -> @brep.Brep raise Error {
  @primitives.make_box(v3(-6.0, -6.0, 0.0), v3(12.0, 12.0, 14.0)).brep
}

///|
test "an upright edge of a prism drawn on its side" {
  // lf-064: the first size goes by the last digit of the faces' normals, as in the original
  let h = 3.0.sqrt() / 2.0
  let at = [
    v2(5.0, 0.0),
    v2(2.5000000000000004, 4.330127018922193),
    v2(-2.499999999999999, 4.330127018922194),
    v2(-5.0, 6.123233995736766e-16),
    v2(-2.500000000000002, -4.330127018922192),
    v2(2.5000000000000004, -4.330127018922193),
  ]
  let segs : Array[@values.Seg2] = []
  for i, p in at {
    segs.push(Line(a=p, b=at[(i + 1) % 6]))
  }
  let b = @extrude.extrude_region(
      {
        origin: v3(1.3, -2.1, 3.0),
        x: v3(0.0, 0.0, 1.0),
        y: v3(1.0, 0.0, 0.0),
      },
      { outer: { segs, }, holes: [], },
      0.0,
      9.0,
    ).brep
  let pick = EdgePicks::at([v3(1.3 - 5.0 * h, 6.9, 3.0)])
  let made = chamfer(b, pick, 0.2, side=Distance(0.35), flip=true)
  has_volume("lf-064", made, 584.387432527)
}

///|
test "a level hole: by the Cylinder step, and by a drawn circle" {
  let axis = v3(1.0, 0.0, 0.0)
  let bored = combined(
      pierced_wall(),
      @primitives.make_cylinder(v3(-20.0, 0.0, 7.0), axis, 2.3, 40.0).brep,
      Difference,
    ).0
  let rim = EdgePicks::at([v3(6.0, 1.429702927022528, 8.801651892143212)])
  let two = (flip : Bool) => chamfer(bored, rim, 0.5, side=Distance(0.8), flip~)
  has_volume("lv-x-thru-two", two(false), 1813.34632989)
  has_volume("lv-x-thru-flip", two(true), 1813.4719936)
  has_volume(
    "lv-x-thru-angle",
    chamfer(bored, rim, 0.6, side=Angle(35.0 * PI / 180.0)),
    1814.63939027,
  )
  // the circle drawn from the side: SolidCraft's side goes by digits it fits
  let segs : Array[@values.Seg2] = [
    Arc(center=v2(0.0, 0.0), radius=2.3, start=0.0, sweep=@values.TAU),
  ]
  let pin = @extrude.extrude_region(
      {
        origin: v3(6.0, 0.0, 7.0),
        x: v3(0.0, -1.0, 0.0),
        y: v3(0.0, 0.0, -1.0),
      },
      { outer: { segs, }, holes: [], },
      -4.0,
      4.0,
    ).brep
  let drawn = combined(pierced_wall(), pin, Difference).0
  let rim = EdgePicks::at([v3(6.0, -1.429702927022528, 5.198348107856789)])
  let untold = (side : ChamferSide) => {
    why_not(() => chamfer(drawn, rim, 0.5, side~)).contains(SIDE_UNTOLD)
  }
  assert_true(untold(Distance(0.8)))
  assert_true(untold(Angle(35.0 * PI / 180.0)))
  // two sizes that are one, and the angle that makes them so, need no side
  let one = chamfer(drawn, rim, 0.3, side=Distance(0.3))
  has_volume("lq-xm-cut-0", one, 1948.84531544)
  let half = chamfer(drawn, rim, 0.3, side=Angle(PI / 4.0))
  has_volume("lq-xm-cut-1", half, 1948.84531544)
}

///|
test "two sizes on the rim of a ball's pocket" {
  let ball = (x : Double, z : Double) => {
    combined(
      pierced_wall(),
      @primitives.make_sphere(v3(x, 0.0, z), 2.5).brep,
      Difference,
    ).0
  }
  // where the pieces of the rim meet
  let side = EdgePicks::at([v3(6.0, 2.29128784747792, 7.0)])
  let pocket = ball(5.0, 7.0)
  let why = why_not(() => {
    chamfer(pocket, side, 0.6, side=Distance(0.9), tangent_chain=true)
  })
  assert_true(why.contains(PICKED_AT_A_JOINT))
  // zs-in-2-8, and zs-in-3-15, whose line runs through the ball's face: the app has no such one
  let top = EdgePicks::at([v3(1.4728114385841482, 1.755228323146505, 14.0)])
  let b = ball(0.0, 15.0)
  let made = chamfer(b, top, 0.2, side=Distance(0.8), tangent_chain=true)
  has_volume("zs-in-2-8", made, 2001.15279427)
  let why = why_not(() => {
    chamfer(b, top, 0.3, side=Distance(1.5), tangent_chain=true)
  })
  inspect(
    why,
    content="not covered: a blend larger than the faces beside its edges",
  )
}

///|
test "an upright corner beside a round wall" {
  let slab = @primitives.make_box(v3(-10.0, -8.0, 0.0), v3(20.0, 16.0, 9.0)).brep
  let round = (x : Double, z : Double, r : Double, h : Double) => {
    @primitives.make_cylinder(v3(x, 0.0, z), v3(0.0, 0.0, 1.0), r, h).brep
  }
  let bitten = combined(slab, round(10.0, -1.0, 4.0, 11.0), Difference).0
  let corner = EdgePicks::at([v3(10.0, 4.0, 4.5)])
  let made = chamfer(bitten, corner, 0.5, side=Distance(0.3), exact_walls=true)
  has_volume("lh-032", made, 2653.13586836)
  let bulged = combined(slab, round(8.0, 0.0, 3.0, 9.0), Union).0
  let valley = EdgePicks::at([v3(10.0, 5.0.sqrt(), 4.5)])
  let made = chamfer(bulged, valley, 0.3, side=Distance(0.5), exact_walls=true)
  has_volume("lh-060", made, 2908.3098887)
  // a body that may have been mirrored: SolidCraft's round wall leans by its last digits
  let why = why_not(() => chamfer(bitten, corner, 0.5, side=Distance(0.3)))
  assert_true(why.contains(SIDE_UNTOLD))
}

///|
test "a chamfer by its angle along a round wall" {
  let turn = 30.0 * PI / 180.0
  let up = v3(0.0, 0.0, 1.0)
  let slab = @primitives.make_box(v3(-10.0, -8.0, 0.0), v3(20.0, 16.0, 9.0)).brep
  let bitten = combined(
      slab,
      @primitives.make_cylinder(v3(12.0, 0.0, -1.0), up, 5.0, 11.0).brep,
      Difference,
    ).0
  let by = (b : @brep.Brep, y : Double, x : Double, flip : Bool, angle : Double) => {
    chamfer(
      b,
      EdgePicks::at([v3(x, y, 4.5)]),
      0.4,
      side=Angle(angle),
      flip~,
      exact_walls=true,
    )
  }
  has_volume(
    "lh-031",
    by(bitten, 21.0.sqrt(), 10.0, false, turn),
    2701.08041595,
  )
  let two = combined(
      @primitives.make_cylinder(v3(-4.0, 0.0, 0.0), up, 6.0, 9.0).brep,
      @primitives.make_cylinder(v3(4.0, 0.0, 0.0), up, 6.0, 9.0).brep,
      Union,
    ).0
  let y = 20.0.sqrt()
  has_volume("lh-150", by(two, -y, 0.0, true, turn), 1813.22386644)
  has_volume("lh-151", by(two, y, 0.0, false, turn), 1813.22386644)
  // past the straight corner's room, as in the original
  let why = why_not(() => by(two, y, 0.0, false, 2.9))
  assert_true(why.contains("never reaches the other face"))
}

///|
test "the rim of a deep ball pocket rounded wide" {
  // SolidCraft finds no such round (zr-box-balldeep-r12): what it takes off is
  // pi times the integral of (3.7^2 - 0.2^2)^.5 - (r^2 - (s - r)^2)^.5 squared less
  // 2.5^2 - (s - 1)^2, from the wall to where the round meets the ball
  let ball = @primitives.make_sphere(v3(5.0, 0.0, 7.0), 2.5).brep
  let pocket = combined(pierced_wall(), ball, Difference).0
  let rim = EdgePicks::at([v3(6.0, 1.4728114385841482, 8.755228323146504)])
  let made = fillet(pocket, rim, 1.2, tangent_chain=true)
  has_volume(
    "zr-box-balldeep-r12",
    made,
    1964.687319991367 - 6.3169638023166295,
  )
}

///|
test "the rim of a ball pocket chamfered by its angle" {
  // bm-00-0-a: the two arcs of the rim give second sizes that differ in the last digit
  let ball = @primitives.make_sphere(v3(5.0, 0.0, 7.0), 2.5).brep
  let pocket = combined(pierced_wall(), ball, Difference).0
  let rim = EdgePicks::at([v3(6.0, 1.7524736089633797, 8.476088157898053)])
  let side = ChamferSide::Angle(35.0 / 180.0 * PI)
  let made = chamfer(pocket, rim, 0.6, side~, tangent_chain=true)
  has_volume("bm-00-0-a", made, 1963.1033964)
}
