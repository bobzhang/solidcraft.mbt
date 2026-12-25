// New in this port, not ported: shells round drilled holes whose wall meets another wall. The volumes
// and areas are SolidCraft's.

///|
test "a drilled hole whose wall runs into the floor's" {
  let body = block_of(55.474513, 44.984352, 15.458395)
  let body = hole(body, {
      position: v3(26.313613, 25.54338, 15.458395),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 5.493979,
      depth: Some(12.357685),
      kind: Drilled(tip_angle=90.0 * PI / 180.0),
    }).body
  let made = shell(
    body,
    FacePicks::at([v3(0.0, 14.994784, 5.152798)]),
    0.903473,
  )
  measures("sy", made.body, 6635.2383162, 14785.6815067, 1.0e-9)
}

///|
test "a drilled boss with a wall as thick as its own" {
  let body = block_of(54.682485, 43.472622, 16.928669)
  let body = combined(
      body,
      cylinder(
        v3(17.9943, 21.320385, 15.928669),
        v3(0.0, 0.0, 1.0),
        5.087339,
        7.0,
      ),
      Union,
    ).0
  let body = hole(body, {
      position: v3(17.9943, 21.320385, 22.928669),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 3.292056,
      depth: Some(13.477563),
      kind: Drilled(tip_angle=90.0 * PI / 180.0),
    }).body
  let made = shell(body, FacePicks::at([v3(1.5, 1.5, 0.0)]), 1.894874)
  measures("sy", made.body, 10545.7741672, 11292.3595514, 1.0e-9)
}

///|
test "a hole that widens on its way through" {
  let body = block_of(51.090072, 43.89515, 16.648566)
  let body = less(
    body,
    @primitives.make_cone(
      v3(28.539592, 15.489382, -1.0),
      v3(0.0, 0.0, 1.0),
      1.675418,
      3.350836,
      18.648566,
    ).brep,
  )
  let made = shell(
    body,
    FacePicks::at([v3(0.0, 14.631717, 5.549522)]),
    1.135116,
  )
  measures("tv", made.body, 7707.20211431, 13708.8503623, 1.0e-9)
}

///|
test "two drilled holes whose walls meet" {
  let body = block_of(45.575366, 38.565504, 14.507759)
  let body = hole(body, {
      position: v3(13.0, 20.52054, 14.507759),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 5.866201,
      depth: Some(12.897167),
      kind: Drilled(tip_angle=135.0 * PI / 180.0),
    }).body
  let body = hole(body, {
      position: v3(21.716666, 20.52054, 14.507759),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 4.692961,
      depth: Some(11.60745),
      kind: Drilled(tip_angle=135.0 * PI / 180.0),
    }).body
  let made = shell(body, FacePicks::at([v3(0.0, 12.855168, 4.83592)]), 0.896938)
  measures("tv", made.body, 5019.96322192, 11248.5654896, 1.0e-9)
}
