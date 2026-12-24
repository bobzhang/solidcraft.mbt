// Shells of everyday bodies: blocks rounded all over with walls as thick as the round and
// thicker, and chamfered ones whose corners come apart when a side is opened. What the web app
// 0.70.0 gave for the same bodies, and what is refused.

///|
test "rounded all over, a thicker wall, opened above" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(59.0, 28.0, 26.0)).brep
  let b = fillet(
      b,
      at_points([
        (0.0, 0.0, 13.0),
        (59.0, 0.0, 13.0),
        (0.0, 28.0, 13.0),
        (59.0, 28.0, 13.0),
        (29.5, 0.0, 26.0),
        (29.5, 28.0, 26.0),
        (0.0, 14.0, 26.0),
        (59.0, 14.0, 26.0),
        (29.5, 0.0, 0.0),
        (29.5, 28.0, 0.0),
        (0.0, 14.0, 0.0),
        (59.0, 14.0, 0.0),
      ]),
      2.0,
    ).body
  let made = shell(b, FacePicks::at([v3(52.7, 21.9, 26.0)]), 2.5).body
  between_as("a-", made, 13387.7137537, 11054.4689145, (31, 60, 32))
}

///|
test "rounded all over, a wall as thick as the round" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(59.0, 28.0, 26.0)).brep
  let b = fillet(
      b,
      at_points([
        (0.0, 0.0, 13.0),
        (59.0, 0.0, 13.0),
        (0.0, 28.0, 13.0),
        (59.0, 28.0, 13.0),
        (29.5, 0.0, 26.0),
        (29.5, 28.0, 26.0),
        (0.0, 14.0, 26.0),
        (59.0, 14.0, 26.0),
        (29.5, 0.0, 0.0),
        (29.5, 28.0, 0.0),
        (0.0, 14.0, 0.0),
        (59.0, 14.0, 0.0),
      ]),
      2.0,
    ).body
  let made = shell(b, FacePicks::at([v3(52.7, 21.9, 26.0)]), 2.0).body
  between_as("d-", made, 10894.7137537, 11227.4689145, (30, 56, 28))
}

///|
test "rounded all over, opened at a side" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(59.0, 28.0, 26.0)).brep
  let b = fillet(
      b,
      at_points([
        (0.0, 0.0, 13.0),
        (59.0, 0.0, 13.0),
        (0.0, 28.0, 13.0),
        (59.0, 28.0, 13.0),
        (29.5, 0.0, 26.0),
        (29.5, 28.0, 26.0),
        (0.0, 14.0, 26.0),
        (59.0, 14.0, 26.0),
        (29.5, 0.0, 0.0),
        (29.5, 28.0, 0.0),
        (0.0, 14.0, 0.0),
        (59.0, 14.0, 0.0),
      ]),
      2.0,
    ).body
  let made = shell(b, FacePicks::at([v3(29.0, 0.0, 13.0)]), 2.5).body
  between_as("i-", made, 13657.7137537, 11260.4689145, (31, 60, 32))
}

///|
test "a chamfered bottom rim, a side opened" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(36.0, 50.0, 15.0)).brep
  let b = chamfer(
      b,
      at_points([
        (18.0, 0.0, 0.0),
        (18.0, 50.0, 0.0),
        (0.0, 25.0, 0.0),
        (36.0, 25.0, 0.0),
      ]),
      3.0,
    ).body
  let made = shell(b, FacePicks::at([v3(18.0, 0.0, 7.5)]), 2.0).body
  between_as("y035", made, 9799.63444003, 10014.4121215, (19, 42, 26))
}

///|
test "six chamfers, a side opened" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(48.0, 32.0, 22.0)).brep
  let b = chamfer(
      b,
      at_points([
        (0.0, 16.0, 22.0),
        (24.0, 0.0, 0.0),
        (24.0, 0.0, 22.0),
        (24.0, 32.0, 0.0),
        (48.0, 16.0, 22.0),
        (0.0, 32.0, 11.0),
      ]),
      2.0,
    ).body
  let made = shell(b, FacePicks::at([v3(24.4, 16.7, 0.0)]), 1.5).body
  between_as("z030", made, 6974.19513011, 9579.58831175, (23, 53, 33))
}

///|
test "five chamfers, walls outside" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(38.0, 48.0, 13.0)).brep
  let b = chamfer(
      b,
      at_points([
        (38.0, 24.0, 13.0),
        (0.0, 48.0, 6.5),
        (38.0, 24.0, 0.0),
        (0.0, 0.0, 6.5),
        (0.0, 24.0, 13.0),
      ]),
      2.0,
    ).body
  let made = shell(b, FacePicks::at([v3(19.4, 0.0, 6.5)]), 1.2, side=Outside).body
  between_as("z012", made, 6629.18378367, 11180.0919164, (21, 51, 33))
}

///|
test "six chamfers, walls to both sides" {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(58.0, 44.0, 18.0)).brep
  let b = chamfer(
      b,
      at_points([
        (29.0, 0.0, 18.0),
        (0.0, 22.0, 18.0),
        (58.0, 22.0, 18.0),
        (0.0, 0.0, 9.0),
        (58.0, 22.0, 0.0),
        (58.0, 0.0, 9.0),
      ]),
      2.0,
    ).body
  let made = shell(b, FacePicks::at([v3(29.4, 0.0, 9.0)]), 2.5, side=Both).body
  between_as("z071", made, 19100.9292308, 15736.0574926, (23, 60, 40))
}

///|
test "a hole two walls from the side" {
  // the app: "the 2 mm walls would meet along a line (between a hole and the side"
  let b = cut_by(box(30.0, 30.0, 14.0), [
    @primitives.make_cylinder(
      v3(15.0, 19.0, -2.0),
      v3(0.0, 0.0, 1.0),
      7.0,
      18.0,
    ).brep,
  ])
  not_covered(b, [], 2.0, "walls that would meet along a line")
}
