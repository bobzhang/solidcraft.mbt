// Bodies as the app recorded them, against the counts the app itself gives them
// (`inspect.measure`). The records are in fixtures_wbtest.mbt.

///|
fn record(packed : String) -> @brep.Brep raise {
  let text = packed.replace_all(old="\n", new="")
  @brep.decode(@zip.inflate(@base64.decode(text)[:], 10000000)).solid
}

///|
/// Faces, edges, vertices, then planes, cylinders, cones, spheres and others.
fn shown(c : Counts) -> String {
  "\{c.faces} \{c.edges} \{c.vertices}, \{c.planes} \{c.cylinders} \{c.cones} \{c.spheres} \{c.others}"
}

///|
/// The counts of the body, after its record's own.
fn both(b : @brep.Brep) -> String raise {
  "\{b.faces.length()} \{b.edges.length()} \{b.vertices.length()} -> \{shown(merged(b))}"
}

///|
test "a wall held in two pieces is one face" {
  assert_eq(both(record(d_shaft_record)), "5 9 6 -> 4 6 4, 3 1 0 0 0")
  assert_eq(both(record(corner_cut_record)), "8 18 12 -> 7 15 10, 6 1 0 0 0")
}

///|
test "a leaning bore's rims are one edge each" {
  assert_eq(both(record(leaning_cut_record)), "7 17 12 -> 7 15 10, 6 1 0 0 0")
}

///|
test "surfaces closed on themselves" {
  assert_eq(both(record(torus_record)), "1 2 1 -> 1 1 1, 0 0 0 0 1")
  assert_eq(both(record(ball_record)), "1 1 2 -> 1 1 2, 0 0 0 1 0")
  // The apex counts as an edge and a vertex.
  assert_eq(both(record(cone_record)), "2 2 2 -> 2 3 3, 1 0 1 0 0")
}

///|
test "a ball joined to a box" {
  assert_eq(both(record(ball_joined_record)), "7 15 11 -> 7 14 10, 6 0 0 1 0")
}

///|
test "free-form faces cut from one surface are one face" {
  assert_eq(
    both(record(square_coil_record)),
    "26 52 28 -> 16 42 28, 2 2 0 0 12",
  )
  assert_eq(both(record(ellipse_record)), "3 3 2 -> 3 3 2, 2 0 0 0 1")
}

///|
test "bodies with nothing to merge" {
  assert_eq(both(record(apart_record)), "12 24 16 -> 12 24 16, 12 0 0 0 0")
  assert_eq(both(record(rounded_record)), "10 21 13 -> 10 21 13, 6 3 0 1 0")
}
