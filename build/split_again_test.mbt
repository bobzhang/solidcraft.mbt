// Patterns whose copies change bodies the step has split already: what the web app 0.70.0 gave
// for the same steps.

///|
test "spokes that touch the hub only along an edge join the rim it was parted from" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, 0, 0], \"axis\": [0, 0, 1.0], \"radius\": \"40\", \"height\": \"4\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"S2\", \"suppressed\": false, \"type\": \"cylinder\", \"base\": [0, 0, 0], \"axis\": [0, 0, 1.0], \"radius\": \"36\", \"height\": \"4\", \"operation\": \"cut\", \"participants\": [\"W\"], \"name_kept_by\": []}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"box\", \"corner\": [-8, -8, 0], \"length\": \"16\", \"width\": \"16\", \"height\": \"4\", \"operation\": \"join\", \"participants\": [\"W\"]}",
      "{\"id\": 4, \"name\": \"S4\", \"suppressed\": false, \"type\": \"box\", \"corner\": [8, 8, 1], \"length\": \"29\", \"width\": \"2\", \"height\": \"2\", \"operation\": \"join\", \"participants\": [\"W\"]}",
      "{\"id\": 5, \"name\": \"S5\", \"suppressed\": false, \"type\": \"pattern\", \"features\": [4], \"pattern\": {\"type\": \"circular\", \"angle\": \"360 deg\", \"axis\": [0, 0, 1.0], \"count\": \"3\", \"origin\": [0, 0, 0]}}",
    ]),
  )
  made(model, 4)
  assert_eq(volumes(model), [("W", 1024.0), ("W (1)", 4142.397655)])
}

///|
test "a row of blocks that touch only along their edges" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"box\", \"corner\": [0, 0, 0], \"length\": \"10\", \"width\": \"10\", \"height\": \"10\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"S2\", \"suppressed\": false, \"type\": \"box\", \"corner\": [10, 10, 0], \"length\": \"10\", \"width\": \"10\", \"height\": \"10\", \"operation\": \"join\", \"participants\": [\"W\"]}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"pattern\", \"features\": [2], \"pattern\": {\"type\": \"rectangular\", \"dir1\": [1.0, 0, 0], \"count1\": \"3\", \"spacing1\": \"20\"}}",
    ]),
  )
  made(model, 2)
  assert_eq(volumes(model), [("W", 3000.0), ("W (1)", 1000.0)])
}

///|
test "pieces a pattern parts and then cuts" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"box\", \"corner\": [-10, -10, 0], \"length\": \"20\", \"width\": \"20\", \"height\": \"10\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"S2\", \"suppressed\": false, \"type\": \"box\", \"corner\": [10, 10, 0], \"length\": \"20\", \"width\": \"4\", \"height\": \"10\", \"operation\": \"join\", \"participants\": [\"W\"]}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"box\", \"corner\": [14, 11, -1], \"length\": \"3\", \"width\": \"2\", \"height\": \"12\", \"operation\": \"cut\", \"participants\": [\"W (1)\"]}",
      "{\"id\": 4, \"name\": \"S4\", \"suppressed\": false, \"type\": \"pattern\", \"features\": [2, 3], \"pattern\": {\"type\": \"circular\", \"angle\": \"360 deg\", \"axis\": [0, 0, 1.0], \"count\": \"4\", \"origin\": [0, 0, 0]}}",
    ]),
  )
  made(model, 3)
  assert_eq(volumes(model), [
    ("W", 4000.0),
    ("W (2)", 800.0),
    ("W (3)", 800.0),
    ("W (4)", 800.0),
    ("W (1)", 740.0),
  ])
}

///|
test "a pattern of cuts that splits its own pieces again" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"box\", \"corner\": [0, 0, 0], \"length\": \"100\", \"width\": \"20\", \"height\": \"10\", \"operation\": \"new_body\", \"body_names\": [\"W\"], \"requested_body_names\": [\"W\"]}",
      "{\"id\": 2, \"name\": \"S2\", \"suppressed\": false, \"type\": \"box\", \"corner\": [5, 5, 10], \"length\": \"4\", \"width\": \"4\", \"height\": \"4\", \"operation\": \"join\", \"participants\": [\"W\"]}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"box\", \"corner\": [15, -1, -1], \"length\": \"5\", \"width\": \"22\", \"height\": \"12\", \"operation\": \"cut\", \"participants\": [\"W\"], \"name_kept_by\": []}",
      "{\"id\": 4, \"name\": \"S4\", \"suppressed\": false, \"type\": \"pattern\", \"features\": [3], \"pattern\": {\"type\": \"rectangular\", \"dir1\": [1.0, 0, 0], \"count1\": \"3\", \"spacing1\": \"25\"}, \"skip\": []}",
    ]),
  )
  made(model, 3)
  assert_eq(volumes(model), [
    ("W", 4000.0),
    ("W (2)", 6000.0),
    ("W (3)", 4000.0),
    ("W (1)", 3064.0),
  ])
}
