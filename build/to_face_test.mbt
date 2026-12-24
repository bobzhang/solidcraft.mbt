// Extrudes that end on slanted and round faces: what the web app 0.70.0 gave for the same steps.

///|
test "to the far side of a rod" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, -40, 30], \"axis\": [0, 1, 0], \"radius\": \"12\", \"height\": \"80\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [6.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [6.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 0, 42]}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  made(model, 2)
  assert_eq(volumes(model), [("W", 36191.147369), ("T", 5485.099653)])
}

///|
test "a join to the near side of a rod" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, -40, 30], \"axis\": [0, 1, 0], \"radius\": \"12\", \"height\": \"80\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [6.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [6.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 0, 18]}, \"operation\": \"join\", \"face_names\": [\"\"], \"targets\": [\"W\"]}",
    ]),
  )
  made(model, 2)
  assert_eq(volumes(model), [("W", 38626.047717)])
}

///|
test "a cut to the near side of a rod, carried on" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, -40, 30], \"axis\": [0, 1, 0], \"radius\": \"12\", \"height\": \"80\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [6.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [6.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 0, 18], \"extend_to_face\": true}, \"operation\": \"cut\", \"face_names\": [\"\"], \"targets\": [\"W\"]}",
    ]),
  )
  made(model, 2)
  assert_eq(volumes(model), [("W", 36191.147369)])
}

///|
test "to a rod carried on past its end" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, -3, 30], \"axis\": [0, 1, 0], \"radius\": \"12\", \"height\": \"20\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [6.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [6.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 3, 18], \"extend_to_face\": true}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  made(model, 2)
  assert_eq(volumes(model), [("W", 9047.786842), ("T", 2434.900347)])
}

///|
test "a round profile to a rod at a slant" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [-20, -40, 20], \"axis\": [0.7071067811865476, 0.7071067811865476, 0.2], \"radius\": \"12\", \"height\": \"90\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"c1\", \"type\": \"circle\", \"c\": 1, \"r\": 3.0}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [8.0, -10.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [8, -10, 16.0500726369933]}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  made(model, 2)
  guard model.bodies()[1].brep is Some(brep) else { fail("no body") }
  // The quicker measure of the other tests is some 1e-9 off along such an edge.
  let v = @tess.measure(brep).volume
  assert_true((v - 456.589585143).abs() < 1.0e-7)
}

///|
test "a ring to a slanted face, started off the sketch" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"Sketch1\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, -20.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 0.0, 1.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-20.0, 20.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [20.0, 30.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [20.0, 50.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-20.0, 50.0], \"fixed\": false}]}}",
      "{\"id\": 2, \"name\": \"Extrude2\", \"suppressed\": false, \"type\": \"extrude\", \"operation\": \"new_body\", \"sketch\": 1, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"negative\", \"distance\": \"40\"}, \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 3, \"name\": \"Sketch3\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"c1\", \"type\": \"circle\", \"c\": 1, \"r\": 6.0}, {\"construction\": false, \"id\": \"c2\", \"type\": \"circle\", \"c\": 1, \"r\": 3.0}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [1.0, 2.0], \"fixed\": false}]}}",
      "{\"id\": 4, \"name\": \"S4\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 3, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 0, 25], \"extend_to_face\": true, \"start_offset\": \"3\"}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  made(model, 3)
  assert_eq(volumes(model), [("W", 40000.0), ("T", 2516.415716)])
}

///|
test "to a slanted face carried on" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"Sketch1\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, -20.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 0.0, 1.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-20.0, 20.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [20.0, 30.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [20.0, 50.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-20.0, 50.0], \"fixed\": false}]}}",
      "{\"id\": 2, \"name\": \"Extrude2\", \"suppressed\": false, \"type\": \"extrude\", \"operation\": \"new_body\", \"sketch\": 1, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"negative\", \"distance\": \"40\"}, \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 3, \"name\": \"Sketch3\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [26.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [26.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 4, \"name\": \"S4\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 3, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 0, 25], \"extend_to_face\": true}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  made(model, 3)
  assert_eq(volumes(model), [("W", 40000.0), ("T", 10276.5)])
}

///|
test "a pick on an edge takes the face square to the extrusion" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"box\", \"corner\": [-20, -20, 20], \"length\": \"40\", \"width\": \"40\", \"height\": \"10\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [6.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [6.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [-20, 0, 20]}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  made(model, 2)
  assert_eq(volumes(model), [("W", 16000.0), ("T", 2640.0)])
}

///|
test "a profile that hangs over the end of the face is refused" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, -3, 30], \"axis\": [0, 1, 0], \"radius\": \"12\", \"height\": \"20\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [6.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [6.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 3, 18]}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  assert_eq(
    model.features()[2].reason(),
    Some(
      "Not rebuilt: an extrude to a face that doesn't lie over the whole profile can't be rebuilt yet.",
    ),
  )
}

///|
test "a profile the carried on rod passes beside" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, -40, 30], \"axis\": [0, 1, 0], \"radius\": \"12\", \"height\": \"80\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"Sketch2\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"custom\", \"plane\": {\"origin\": [0.0, 0.0, 0.0], \"x_dir\": [1.0, 0.0, 0.0], \"y_dir\": [0.0, 1.0, 0.0]}}, \"sketch\": {\"constraints\": [], \"counters\": {\"a\": 9, \"l\": 9, \"c\": 9, \"w\": 20}, \"curves\": [{\"construction\": false, \"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}, {\"construction\": false, \"id\": \"l2\", \"type\": \"line\", \"a\": 2, \"b\": 3}, {\"construction\": false, \"id\": \"l3\", \"type\": \"line\", \"a\": 3, \"b\": 4}, {\"construction\": false, \"id\": \"l4\", \"type\": \"line\", \"a\": 4, \"b\": 1}], \"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}, {\"id\": \"p0\", \"pos\": [-5.0, -5.0], \"fixed\": false}, {\"id\": \"p1\", \"pos\": [16.0, -5.0], \"fixed\": false}, {\"id\": \"p2\", \"pos\": [16.0, 7.0], \"fixed\": false}, {\"id\": \"p3\", \"pos\": [-5.0, 7.0], \"fixed\": false}]}}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"extrude\", \"sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"0\", \"to\": [0, 0, 18], \"extend_to_face\": true}, \"operation\": \"new_body\", \"face_names\": [\"\"], \"body_names\": [\"T\"], \"requested_body_names\": [\"T\"]}",
    ]),
  )
  assert_eq(
    model.features()[2].reason(),
    Some(
      "the To face, extended, does not meet the whole profile: its surface never crosses the extrusion's path over part of it (the far side of a cone's apex, or a plane that runs along the extrusion)",
    ),
  )
}

///|
test "a cut from a face no step made is what SolidCraft calls it: lost" {
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "20 20 10", "new_body"),
      "{\"id\":2,\"name\":\"S\",\"suppressed\":false,\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,10],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"c\",\"pos\":[10,10],\"fixed\":false}],\"curves\":[{\"id\":\"c1\",\"type\":\"circle\",\"c\":1,\"r\":3,\"construction\":false}]}}",
      "{\"id\":3,\"name\":\"Cut\",\"suppressed\":false,\"type\":\"extrude\",\"operation\":\"cut\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"negative\",\"distance\":\"3\",\"from\":[10,10,10]},\"face_names\":[\"F47:top#[F1:top,F47:side:a2]\"]}",
    ]),
  )
  assert_eq(
    model.features()[2].reason(),
    Some(
      "Cut: the reference `F47:top#[F1:top,F47:side:a2]` no longer exists as it was picked; reselect it",
    ),
  )
}
