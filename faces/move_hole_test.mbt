// New in this port, not ported: round holes moved to where they open a side of the body, and flat
// faces turned over what lies beneath them, by their closed forms. That the app builds the first
// and refuses those after it was told from designs 452600 to 452699 and 454700 to 454795.

///|
fn shifted(
  b : @brep.Brep,
  at : (Double, Double, Double),
  by : (Double, Double, Double),
) -> @faces.Edited raise {
  @faces.transform_face(
    b,
    pick(b, at.0, at.1, at.2),
    at3(by.0, by.1, by.2),
    at3(0.0, 0.0, 0.0),
    up,
    0.0,
  )
}

///|
/// The part of a circle of radius `r` that lies past a line at `d` from its centre.
fn past_line(r : Double, d : Double) -> Double {
  r * r * @det.acos(d / r) - d * (r * r - d * d).sqrt()
}

///|
test "a round hole moved until it opens the side" {
  let b = cut(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 12.0)),
    rod((14.0, 13.0, -1.0), (0.0, 0.0, 1.0), 4.0, 14.0),
  )
  let r = shifted(b, (18.0, 13.0, 6.0), (-12.5, 0.4, 0.0))
  let hole = PI * 16.0 - past_line(4.0, 1.5)
  check(r, 12.0 * (1200.0 - hole), counts=(8, 18, 12))
}

///|
test "a tapered hole moved until it opens the side" {
  let cone = @primitives.make_cone(at3(14.0, 13.0, -1.0), up, 4.0, 3.0, 14.0)
  let b = cut(block((0.0, 0.0, 0.0), (40.0, 30.0, 12.0)), cone.brep)
  // at height z its radius is 4 - (z + 1) / 14
  let radius = (z : Double) => 4.0 - (z + 1.0) / 14.0
  let r = shifted(b, (14.0 + radius(6.0), 13.0, 6.0), (-12.5, 0.0, 0.0))
  let v = up_to(0.0, 12.0, z => {
    let r = radius(z)
    1200.0 - PI * r * r + past_line(r, 1.5)
  })
  check(r, v)
}

///|
test "a hole that ends inside, or runs into another, isn't moved to open them" {
  let b = block((0.0, 0.0, 0.0), (40.0, 30.0, 12.0))
  let blind = cut(b, rod((14.0, 13.0, 5.0), (0.0, 0.0, 1.0), 4.0, 14.0))
  let two = cut(
    cut(b, rod((14.0, 13.0, -1.0), (0.0, 0.0, 1.0), 4.0, 14.0)),
    rod((30.0, 13.0, -1.0), (0.0, 0.0, 1.0), 4.0, 14.0),
  )
  let no = "not supported yet: a move that runs into the rest of the body, or splits a face"
  inspect(
    refusal(() => shifted(blind, (18.0, 13.0, 8.0), (-12.5, 0.0, 0.0))),
    content=no,
  )
  inspect(
    refusal(() => shifted(two, (18.0, 13.0, 6.0), (10.0, 0.0, 0.0))),
    content=no,
  )
}

///|
test "a top turned about a line inside it, down into a hole that ran beneath" {
  let (long, wide, high) = (45.0, 23.0, 9.0)
  let b = cut(
    block((0.0, 0.0, 0.0), (long, wide, high)),
    rod((33.0, -1.0, 5.0), (0.0, 1.0, 0.0), 1.8, 25.0),
  )
  let a = 13.0 * PI / 180.0
  let r = @faces.transform_face(
    b,
    pick(b, 44.0, 1.0, high),
    at3(0.0, 0.0, 0.0),
    at3(22.0, 0.0, high),
    at3(0.0, 1.0, 0.0),
    a,
  )
  // seen along the hole: the top runs through (22, 9), falling by the tangent of the angle
  let area = high * long - @det.tan(a) * (23.0 * 23.0 - 22.0 * 22.0) / 2.0
  let d = 4.0 * @det.cos(a) - 11.0 * @det.sin(a)
  let hole = PI * 1.8 * 1.8 - past_line(1.8, d)
  check(r, wide * (area - hole), counts=(8, 18, 12))
}
