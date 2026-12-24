// Hollowed bodies with an outline of splines: closed ones, ones with a hole, and splines closed by
// flat walls. The web app 0.70.0 gave the numbers. The moved walls are fitted, here and there, to
// within 1e-5 mm of the true offset, so volumes agree to about 1e-7 rather than to the last digits.

///|
fn hollowed_outline_as(
  design : String,
  volume : Double,
  area : Double,
  counted : (Int32, Int32, Int32),
) -> Unit raise Error {
  let model = @build.Model::open(@utf8.encode(design))
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  guard made is [b] else { fail("one body expected") }
  let (v, s) = @dress.measure(b)
  assert_true((v - volume).abs() < 2.0e-7 * v)
  assert_true((s - area).abs() < 2.0e-7 * s)
  assert_eq((b.faces.length(), b.edges.length(), b.vertices.length()), counted)
}

///|
test "a closed spline, walls inside, closed" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"p040-loop-0-in\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"id\": 1, \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 10, \"s\": 1, \"l\": 1, \"c\": 1}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s1\", \"periodic\": true, \"pts\": [1, 2, 3, 4, 5, 6, 7, 8, 9, 1], \"type\": \"spline\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [31.343, 0.0]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [23.427, 18.238]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [5.203, 28.425]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [-15.354, 24.613]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [-30.398, 9.763]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [-29.951, -9.266]}, {\"fixed\": false, \"id\": \"p7\", \"pos\": [-16.09, -23.535]}, {\"fixed\": false, \"id\": \"p8\", \"pos\": [5.504, -28.122]}, {\"fixed\": false, \"id\": \"p9\", \"pos\": [23.281, -17.642]}]}, \"type\": \"sketch\", \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"39\"}, \"id\": 2, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [], \"id\": 3, \"param_names\": [\"d2\"], \"thickness\": \"3\", \"type\": \"shell\", \"suppressed\": false, \"name\": \"S3\"}]}",
    34331.5114174,
    22944.2209837,
    (6, 6, 4),
  )
}

///|
test "a closed spline, walls to both sides, one end opened" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"p005-loop-1-both\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"id\": 1, \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 9, \"s\": 1, \"l\": 1, \"c\": 1}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s1\", \"periodic\": true, \"pts\": [1, 2, 3, 4, 5, 6, 7, 8, 1], \"type\": \"spline\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [38.179, 0.0]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [29.528, 14.939]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [0.0, 19.162]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [-30.127, 15.476]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [-42.383, 0.0]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [-26.003, -15.962]}, {\"fixed\": false, \"id\": \"p7\", \"pos\": [-0.0, -20.327]}, {\"fixed\": false, \"id\": \"p8\", \"pos\": [26.005, -14.221]}]}, \"type\": \"sketch\", \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"21\"}, \"id\": 2, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [[0.7, 6.5, 21.0]], \"id\": 3, \"param_names\": [\"d2\"], \"thickness\": \"1\", \"type\": \"shell\", \"direction\": \"both\", \"suppressed\": false, \"name\": \"S3\"}]}",
    6726.65859891,
    13653.1295563,
    (5, 6, 4),
  )
}

///|
test "a closed spline, walls outside, both ends opened" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"p023-loop-2-outside\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"id\": 1, \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 8, \"s\": 1, \"l\": 1, \"c\": 1}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s1\", \"periodic\": true, \"pts\": [1, 2, 3, 4, 5, 6, 7, 1], \"type\": \"spline\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [51.037, 0.0]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [28.04, 25.406]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [-10.393, 34.105]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [-48.209, 13.89]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [-46.105, -15.759]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [-10.844, -35.51]}, {\"fixed\": false, \"id\": \"p7\", \"pos\": [28.672, -28.557]}]}, \"type\": \"sketch\", \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"27\"}, \"id\": 2, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [[0.7, 6.5, 0.0], [0.7, 6.5, 27.0]], \"id\": 3, \"param_names\": [\"d2\"], \"thickness\": \"0.8\", \"type\": \"shell\", \"direction\": \"outside\", \"suppressed\": false, \"name\": \"S3\"}]}",
    5924.08130959,
    15249.0211607,
    (4, 6, 4),
  )
}

///|
test "a hole in a spline outline, walls outside" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"p000-hole-1-outside\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"id\": 1, \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 7, \"s\": 1, \"l\": 1, \"c\": 1}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s1\", \"periodic\": true, \"pts\": [1, 2, 3, 4, 5, 6, 1], \"type\": \"spline\"}, {\"c\": 7, \"construction\": false, \"id\": \"c1\", \"r\": 3.0, \"type\": \"circle\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [32.948, 0.0]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [18.578, 27.449]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [-15.396, 26.108]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [-32.546, 0.0]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [-15.715, -26.147]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [18.562, -26.204]}, {\"fixed\": false, \"id\": \"p7\", \"pos\": [0.5, 0.3]}]}, \"type\": \"sketch\", \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"34\"}, \"id\": 2, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [[0.7, 7.7, 34.0]], \"id\": 3, \"param_names\": [\"d2\"], \"thickness\": \"1\", \"type\": \"shell\", \"direction\": \"outside\", \"suppressed\": false, \"name\": \"S3\"}]}",
    10290.6791832,
    20787.7272599,
    (5, 6, 4),
  )
}

///|
test "a spline closed by one flat wall" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"p012-half-1-in\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"id\": 1, \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 7, \"s\": 1, \"l\": 1, \"c\": 1}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s1\", \"pts\": [1, 2, 3, 4, 5, 6], \"type\": \"spline\"}, {\"a\": 6, \"b\": 1, \"construction\": false, \"id\": \"l1\", \"type\": \"line\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [19.196, 0.0]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [15.53, 9.817]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [5.932, 15.141]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [-5.932, 17.539]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [-15.53, 11.372]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [-19.196, 0.0]}]}, \"type\": \"sketch\", \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"17\"}, \"id\": 2, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [[0.7, 6.5, 17.0]], \"id\": 3, \"param_names\": [\"d2\"], \"thickness\": \"0.8\", \"type\": \"shell\", \"suppressed\": false, \"name\": \"S3\"}]}",
    1622.29713649,
    4132.58578441,
    (7, 12, 8),
  )
}

///|
test "a block with a wavy side, closed" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"q026-wavy-XY-0-in-2\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 10, \"s\": 9, \"l\": 9, \"c\": 9}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s0\", \"pts\": [4, 5, 6, 7, 8, 9, 1], \"type\": \"spline\"}, {\"a\": 1, \"b\": 2, \"construction\": false, \"id\": \"l1\", \"type\": \"line\"}, {\"a\": 2, \"b\": 3, \"construction\": false, \"id\": \"l2\", \"type\": \"line\"}, {\"a\": 3, \"b\": 4, \"construction\": false, \"id\": \"l3\", \"type\": \"line\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [0, 31]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [0, 0]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [30, 0]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [30, 31]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [25.0, 32.355]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [20.0, 32.147]}, {\"fixed\": false, \"id\": \"p7\", \"pos\": [15.0, 30.091]}, {\"fixed\": false, \"id\": \"p8\", \"pos\": [10.0, 30.551]}, {\"fixed\": false, \"id\": \"p9\", \"pos\": [5.0, 30.511]}]}, \"type\": \"sketch\", \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"11\"}, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [], \"param_names\": [\"d2\"], \"thickness\": \"2\", \"type\": \"shell\", \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}]}",
    5341.96505354,
    5373.73749946,
    (12, 24, 16),
  )
}

///|
test "a block with a wavy side on another plane, opened" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"q034-wavy-YZ-1-in-1\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"plane\": {\"name\": \"YZ\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 7, \"s\": 9, \"l\": 9, \"c\": 9}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s0\", \"pts\": [4, 5, 6, 1], \"type\": \"spline\"}, {\"a\": 1, \"b\": 2, \"construction\": false, \"id\": \"l1\", \"type\": \"line\"}, {\"a\": 2, \"b\": 3, \"construction\": false, \"id\": \"l2\", \"type\": \"line\"}, {\"a\": 3, \"b\": 4, \"construction\": false, \"id\": \"l3\", \"type\": \"line\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [0, 24]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [0, 0]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [35, 0]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [35, 24]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [23.333, 24.059]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [11.667, 25.064]}]}, \"type\": \"sketch\", \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"10\"}, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [[10.0, 17.87, 8.0]], \"param_names\": [\"d2\"], \"thickness\": \"1\", \"type\": \"shell\", \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}]}",
    1881.86470279,
    3881.8430261,
    (11, 24, 16),
  )
}

///|
test "a block with a wavy side and a hole, both ends opened" {
  hollowed_outline_as(
    "{\"format\": \"solidcraft/99\", \"name\": \"q009-hole-XY-2-in-1\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 8, \"s\": 9, \"l\": 9, \"c\": 9}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s0\", \"pts\": [4, 5, 6, 1], \"type\": \"spline\"}, {\"a\": 1, \"b\": 2, \"construction\": false, \"id\": \"l1\", \"type\": \"line\"}, {\"a\": 2, \"b\": 3, \"construction\": false, \"id\": \"l2\", \"type\": \"line\"}, {\"a\": 3, \"b\": 4, \"construction\": false, \"id\": \"l3\", \"type\": \"line\"}, {\"c\": 7, \"construction\": false, \"id\": \"c4\", \"r\": 5.0, \"type\": \"circle\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [0, 32]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [0, 0]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [55, 0]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [55, 32]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [36.667, 29.993]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [18.333, 33.247]}, {\"fixed\": false, \"id\": \"p7\", \"pos\": [16.5, 12.8]}]}, \"type\": \"sketch\", \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"31\"}, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [[38.5, 10.666666666666666, 0.0], [38.5, 10.666666666666666, 31.0]], \"param_names\": [\"d2\"], \"thickness\": \"1\", \"type\": \"shell\", \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}]}",
    5285.73378768,
    10912.4880083,
    (10, 24, 16),
  )
}

///|
test "flat walls beside a spline, walls outside" {
  // the app lengthens the spline wall here; this port refuses and leaves the body as it was
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"q095-wavy-YZ-1-outside-2\", \"units\": \"mm\", \"next_id\": 4, \"params\": [], \"features\": [{\"plane\": {\"name\": \"YZ\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"p\": 7, \"s\": 9, \"l\": 9, \"c\": 9}, \"curves\": [{\"construction\": false, \"degree\": 3, \"id\": \"s0\", \"pts\": [4, 5, 6, 1], \"type\": \"spline\"}, {\"a\": 1, \"b\": 2, \"construction\": false, \"id\": \"l1\", \"type\": \"line\"}, {\"a\": 2, \"b\": 3, \"construction\": false, \"id\": \"l2\", \"type\": \"line\"}, {\"a\": 3, \"b\": 4, \"construction\": false, \"id\": \"l3\", \"type\": \"line\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [0, 41]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [0, 0]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [40, 0]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [40, 41]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [26.667, 38.308]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [13.333, 42.644]}]}, \"type\": \"sketch\", \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"body_names\": [\"Body1\"], \"requested_body_names\": [\"Body1\"], \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"31\"}, \"operation\": \"new_body\", \"param_names\": [\"d1\"], \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"type\": \"extrude\", \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"body\": \"Body1\", \"faces\": [[31.0, 20.37, 13.666666666666666]], \"param_names\": [\"d2\"], \"thickness\": \"2\", \"type\": \"shell\", \"direction\": \"outside\", \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}]}",
    ),
  )
  guard model.own_bodies().filter_map(b => b.shape.brep) is [b] else {
    fail("one body expected")
  }
  assert_eq(
    (b.faces.length(), b.edges.length(), b.vertices.length()),
    (6, 12, 8),
  )
  assert_true(model.features()[2].outcome is NotCovered(_))
}
