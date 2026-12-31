// New in this port, not ported: rounds and chamfers at the free walls of lofts (canal.mbt,
// flat_walls.mbt). The volumes, areas and counts are those the original's app shows for the same
// designs.

///|
fn blend_is(
  made : @dress.Dressed,
  volume : Double,
  area : Double,
  faces : Int32,
) -> Unit raise {
  let (v, a) = @dress.measure(made.body)
  assert_eq(@counts.merged(made.body).faces, faces)
  guard (v - volume).abs() < 1.0e-9 * volume && (a - area).abs() < 1.0e-7 * area else {
    fail("\{v} and \{a}, want \{volume} and \{area}")
  }
}

///|
/// The middles of the sides of a square.
fn around(r : Double) -> @dress.EdgePicks {
  let at = @values.vec3
  @dress.EdgePicks::at([
    at(0.0, r, 0.0),
    at(-r, 0.0, 0.0),
    at(0.0, -r, 0.0),
    at(r, 0.0, 0.0),
  ])
}

///|
fn turning() -> @brep.Brep raise {
  @loft.loft(
    [section(0.0, square(6.0, 6.0)), section(15.0, square(1.83, 6.83))],
    measured=true,
  ).brep
}

///|
test "blends beside twisted walls" {
  let body = turning()
  blend_is(
    @dress.fillet(body, around(6.0), 0.5),
    1736.29059312,
    880.941283858,
    10,
  )
  blend_is(
    @dress.chamfer(body, around(6.0), 0.5),
    1733.75459962,
    878.003336058,
    10,
  )
}

///|
test "a chamfer beside one twisted wall keeps its distance" {
  let edge = @dress.EdgePicks::at([@values.vec3(0.0, 6.0, 0.0)])
  blend_is(
    @dress.chamfer(turning(), edge, 0.5),
    1738.09565257,
    890.331616874,
    7,
  )
}

///|
test "a round between two twisted walls" {
  let edge = @dress.EdgePicks::at([@values.vec3(3.915, 6.415, 7.5)])
  blend_is(@dress.fillet(turning(), edge, 0.4), 1739.01527552, 891.689281653, 7)
}

///|
test "blends all round a loft with rounded corners" {
  let body = @loft.loft(
      [
        section(0.0, rounded(14.0, 10.0, 1.5)),
        section(14.0, rounded(12.0, 7.0, 1.1)),
      ],
      measured=true,
    ).brep
  let at = @values.vec3
  let c = 1.5 * 0.5.sqrt()
  let picks = [
    at(7.0, 0.0, 0.0),
    at(0.0, 5.0, 0.0),
    at(-7.0, 0.0, 0.0),
    at(0.0, -5.0, 0.0),
  ]
  for x in [1.0, -1.0] {
    for y in [1.0, -1.0] {
      picks.push(at(x * (5.5 + c), y * (3.5 + c), 0.0))
    }
  }
  let rim = @dress.EdgePicks::at(picks)
  blend_is(@dress.fillet(body, rim, 0.4), 1531.60454551, 784.715834169, 18)
  blend_is(@dress.chamfer(body, rim, 0.4), 1529.97485112, 782.422103649, 18)
}

///|
test "chamfers at the ends of a loft through three circles" {
  let body = @loft.loft(
      [
        section(0.0, round(6.0, 0.0)),
        section(6.5, round(7.25, 0.0)),
        section(13.0, round(4.0, 2.0)),
      ],
      measured=true,
    ).brep
  let (low, high) = (@values.vec3(6.0, 0.0, 0.0), @values.vec3(6.0, 0.0, 13.0))
  let one = @dress.EdgePicks::at([high])
  let two = @dress.EdgePicks::at([low, high])
  blend_is(@dress.chamfer(body, one, 0.4), 1755.9758524, 735.189628814, 4)
  // nothing lies flush with the rims of a loft just made
  blend_is(
    @dress.chamfer(body, two, 0.4, whole_rims=true),
    1754.27339929,
    731.003595556,
    5,
  )
}

///|
/// The original's app gives the first of two mirrored edges one offset instead (976.751477844),
/// the second these: the note says so.
test "mirrored edges are cut alike, with a note" {
  let top = @loft.Profile::new(
    {
      origin: @values.vec3(0.0, 0.0, 13.4),
      x: @values.vec3(0.9800665778412416, 0.0, 0.19866933079506122),
      y: @values.vec3(0.0, 1.0, 0.0),
    },
    { outer: { segs: round(8.79, 0.0), }, holes: [], },
  )
  let body = @loft.loft(
      [
        section(0.0, square(3.658, 3.658)),
        section(6.7, square(3.292, 3.292)),
        top,
      ],
      measured=true,
    ).brep
  for y in [-3.658, 3.658] {
    let edge = @dress.EdgePicks::at([@values.vec3(0.0, y, 0.0)])
    let made = @dress.chamfer(body, edge, 0.27)
    blend_is(made, 976.735652692, 794.001013916, 7)
    assert_true(made.warning.contains("open at a changing angle"))
  }
}

///|
/// A quarter of the body's size, as far as a pick may be looked for, is that of its bulging wall.
test "a pick on a seam finds the nearest rim" {
  let body = @loft.loft(
      [
        section(0.0, round(6.86, 0.0)),
        section(6.6, round(8.23, 0.0)),
        section(13.2, round(3.54, 1.92)),
      ],
      measured=true,
    ).brep
  let pick = @values.vec3(8.181340344, 0.0, 7.241418834)
  let made = @dress.fillet(body, @dress.EdgePicks::at([pick]), 0.4)
  blend_is(made, 2234.65650194, 861.63079616, 4)
  assert_eq(made.warning, "1 edge reference(s) re-found on the nearest edge")
}

///|
test "a round that ends at the walls of a loft from a square to a circle" {
  let body = @loft.loft(
      [section(0.0, square(6.0, 6.0)), section(14.0, round(7.0, 0.0))],
      measured=true,
    ).brep
  let edge = @dress.EdgePicks::at([@values.vec3(0.0, 6.0, 0.0)])
  blend_is(@dress.fillet(body, edge, 0.5), 2092.31681383, 928.970051028, 7)
}
