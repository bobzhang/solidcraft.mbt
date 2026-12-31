// Not a port (see error.mbt).

///|
/// What becomes of a pair: the volume, or why not.
fn outcome(a : @brep.Brep, b : Body, op : @boolean.Op) -> String raise {
  let r = @boolean.boolean(a, b.brep, op) catch {
    BadOperand(why) => return why
    e => raise e
  }
  let (v, _) = @boolean.measure(r.body.unwrap())
  "\{(v * 1.0e6).round() / 1.0e6}"
}

///|
test "a body whose top sinks through its bottom" {
  let square = [-8.0, 8.0, 8.0, -8.0].mapi((i, x) => {
    ({ x, y: if i < 2 { -8.0 } else { 8.0 }, } : @values.Vec2)
  })
  let over = (z : Double, x : @values.Vec3) => {
    @loft.Profile::new({ origin: at(0.0, 0.0, z), x, y: still.y, }, {
      outer: @values.Loop2::polygon(square),
      holes: [],
    })
  }
  let body = @loft.loft([over(0.0, still.x), over(4.0, at(0.6, 0.0, 0.8))]).brep
  // the two cross at x = -3; the original: "an operand self-intersects"
  inspect(
    outcome(
      body,
      block(at(-10.8, -4.82, -7.56), at(10.98, 12.47, 13.38)),
      Intersection,
    ),
    content="the first body crosses itself: two of its faces cross at (-3, -4.5311, 0)",
  )
  // where the tool stays clear of that it works with it (its own volume: 150.179753346)
  inspect(
    outcome(
      body,
      block(at(-2.7, -5.31, -0.91), at(8.86, 13.17, 10.05)),
      Difference,
    ),
    content="150.179753",
  )
}

///|
test "one wall that folds over itself" {
  // turned about x, from the axis out, back through where it was, and to the axis
  let body = egg([(0.0, 0.0), (14.0, 6.0), (-6.0, 6.0), (8.0, 0.0)])
  inspect(
    outcome(
      body.brep,
      block(at(-10.0, -10.0, 0.0), at(30.0, 20.0, 20.0)),
      Difference,
    ),
    content="the first body crosses itself near (4.4305, 2.3774, 0.6152)",
  )
  // one that only swings out and back doesn't: half of pi times the integral of y^2 dx, 648 / 7
  let body = egg([(0.0, 0.0), (2.0, 6.0), (6.0, 6.0), (8.0, 0.0)])
  inspect(
    outcome(
      body.brep,
      block(at(-10.0, -10.0, 0.0), at(30.0, 20.0, 20.0)),
      Difference,
    ),
    content="145.41086",
  )
}
