// New in this port, not ported: blends that end where their edge runs on smoothly, with the
// numbers SolidCraft's own app gives for the same designs.

///|
/// A block with its four upright edges rounded.
fn round_block() -> @brep.Brep raise {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 20.0)).brep
  fillet(
    block,
    at_points([
      (0.0, 0.0, 10.0),
      (40.0, 0.0, 10.0),
      (40.0, 30.0, 10.0),
      (0.0, 30.0, 10.0),
    ]),
    5.0,
  ).body
}

///|
test "a blend along one side of a rounded top" {
  let b = round_block()
  let side = at_points([(20.0, 0.0, 20.0)])
  let alone = (made : Dressed) => made.body
  measures(
    "r1",
    alone(fillet(b, side, 1.0, tangent_chain=false)),
    23563.7886179,
    4971.04830054,
    1.0e-8,
  )
  measures(
    "r4",
    alone(fillet(b, side, 4.0, tangent_chain=false)),
    23450.4737535,
    4921.40475574,
    1.0e-8,
  )
  measures(
    "c1",
    alone(chamfer(b, side, 1.0, tangent_chain=false)),
    23554.1464377,
    4965.25772404,
    1.0e-9,
  )
  let made = chamfer(b, side, 4.0, tangent_chain=false)
  measures("c4", made.body, 23281.7496357, 4891.96015536, 1.0e-9)
  // it runs on into the round walls, without walls of its own
  assert_eq((made.body.faces.length(), made.body.edges.length()), (11, 27))
}

///|
test "a blend along one corner of a rounded top" {
  let b = round_block()
  let c = 5.0 - 5.0 * 0.7071067811865476
  let corner = at_points([(c, c, 20.0)])
  measures(
    "r1",
    fillet(b, corner, 1.0, tangent_chain=false).body,
    23569.1861443,
    4982.34520269,
    1.0e-9,
  )
  let made = chamfer(b, corner, 2.5, tangent_chain=false)
  measures("c2.5", made.body, 23550.3432496, 4978.11300752, 1.0e-9)
  // a flat wall closes each end
  assert_eq((made.body.faces.length(), made.body.edges.length()), (13, 31))
  let both = at_points([(c, c, 20.0), (20.0, 0.0, 20.0)])
  measures(
    "two",
    fillet(b, both, 2.0, tangent_chain=false).body,
    23537.3196193,
    4951.19389126,
    1.0e-8,
  )
}

///|
test "a blend along the round end of a slot" {
  let block = @primitives.make_box(v3(-15.0, -20.0, 0.0), v3(60.0, 40.0, 20.0)).brep
  let slot = @primitives.make_box(v3(0.0, -5.0, 10.0), v3(30.0, 10.0, 10.0)).brep
  let b = combined(block, slot, Difference).0
  let b = with_pin(b, pin(5.0, 10.0, 0.0, 0.0, 10.0), Difference)
  let b = with_pin(b, pin(5.0, 10.0, 30.0, 0.0, 10.0), Difference)
  let rim = at_points([(35.0, 0.0, 20.0)])
  measures(
    "r2",
    fillet(b, rim, 2.0, tangent_chain=false).body,
    44196.4120867,
    9697.3857104,
    1.0e-8,
  )
  measures(
    "c1",
    chamfer(b, rim, 1.0, tangent_chain=false).body,
    44204.4556219,
    9703.13231597,
    1.0e-9,
  )
}

///|
test "a blend along an arc that runs on into arcs" {
  let p = (x : Double, y : Double) => v2(x, y)
  let segs : Array[@values.Seg2] = []
  let arc = (c : @values.Vec2, a : @values.Vec2, b : @values.Vec2) => {
    let (u, w) = (a - c, b - c)
    @values.Seg2::Arc(
      center=c,
      radius=@det.hypot(u.x, u.y),
      start=@det.atan2(u.y, u.x),
      sweep=@det.atan2(u.x * w.y - u.y * w.x, u.x * w.x + u.y * w.y),
    )
  }
  segs.push(
    arc(
      p(0.6805415845470973, -5.573600037532194),
      p(0.0, 0.0),
      p(5.392717160850258, -2.52015025658463),
    ),
  )
  segs.push(
    arc(
      p(14.960199085827142, 3.6794968310477767),
      p(5.392717160850258, -2.52015025658463),
      p(8.637264387264446, -5.806958312664245),
    ),
  )
  segs.push(
    arc(
      p(11.69352823297195, -1.2215701563950319),
      p(8.637264387264446, -5.806958312664245),
      p(14.584380042744115, -5.912999475074978),
    ),
  )
  segs.push(
    Line(
      a=p(14.584380042744115, -5.912999475074978),
      b=p(14.584380042744115, 40.0),
    ),
  )
  segs.push(Line(a=p(14.584380042744115, 40.0), b=p(0.0, 40.0)))
  segs.push(Line(a=p(0.0, 40.0), b=p(0.0, 0.0)))
  let b = @extrude.extrude_region(
      { origin: v3(0.0, 0.0, 0.0), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 1.0, 0.0), },
      { outer: { segs, }, holes: [], },
      0.0,
      20.0,
    ).brep
  let edge = at_points([(6.846808184558226, -4.329574430912324, 20.0)])
  measures(
    "r0.5",
    fillet(b, edge, 0.5, tangent_chain=false).body,
    12786.274442,
    3631.42544249,
    1.0e-8,
  )
  measures(
    "r1.2",
    fillet(b, edge, 1.2, tangent_chain=false).body,
    12784.5457094,
    3629.20695372,
    1.0e-8,
  )
  measures(
    "r1.8",
    fillet(b, edge, 1.8, tangent_chain=false).body,
    12781.7234328,
    3627.1275689,
    1.0e-8,
  )
}
