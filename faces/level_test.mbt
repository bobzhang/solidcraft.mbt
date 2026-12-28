// New in this port, not ported: faces moved to end level with others that their outline crosses.

///|
fn lowered_floor(
  b : @brep.Brep,
  at : (Double, Double, Double),
  by : Double,
) -> @faces.Edited raise {
  @faces.offset_faces(b, [pick(b, at.0, at.1, at.2)], -by)
}

///|
test "a pocket's floor lowered to the level of a pocket below, whose outline it crosses" {
  let body = cut(
    cut(
      block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0)),
      block((10.0, 10.0, 10.0), (22.0, 20.0, 40.0)),
    ),
    block((18.0, 16.0, -1.0), (26.0, 24.0, 4.0)),
  )
  // where the two overlap, the way is open
  check(
    lowered_floor(body, (11.0, 11.0, 10.0), 6.0),
    24000.0 - 12.0 * 10.0 * 16.0 - 8.0 * 8.0 * 4.0,
    area=2.0 * (1200.0 + 800.0 + 600.0) + 44.0 * 16.0 + 32.0 * 4.0 - 2.0 * 16.0,
    faces=16,
  )
}

///|
/// SolidCraft's app refuses its kind (designs f454306 to f454390).
test "a post cut down to the level of a round step beside it is refused" {
  let up = (0.0, 0.0, 1.0)
  let body = join(
    join(
      block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)),
      block((10.0, 10.0, 9.0), (22.0, 20.0, 22.0)),
    ),
    rod((22.0, 15.0, 9.0), up, 3.0, 5.0),
  )
  inspect(
    refusal(() => lowered_floor(body, (11.0, 11.0, 22.0), 8.0)),
    content="not supported yet: a move that ends just touching another face",
  )
  ignore(lowered_floor(body, (11.0, 11.0, 22.0), 7.0))
}
