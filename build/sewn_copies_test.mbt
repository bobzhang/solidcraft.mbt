// Copies of a Stitch and of the sheets of a surface loft: what the web app 0.70.0 gave for the
// same steps.

///|
/// Two open boxes sewn into one block of 20 x 20 x 20, as `name`, and a mirror of `features`.
fn sewn_pair(
  name : String,
  owned : Bool,
  features : String,
) -> @build.Model raise {
  let owner = (body : String) => {
    if owned {
      ",\"body\":\"\{body}\""
    } else {
      ""
    }
  }
  let half = (id : Int32, body : String, corner : String, face : String) => {
    [
      "{\"id\":\{id},\"name\":\"\{body}\",\"type\":\"box\",\"operation\":\"new_body\",\"body_names\":[\"\{body}\"],\"corner\":[\{corner}],\"length\":\"20\",\"width\":\"20\",\"height\":\"10\"}",
      "{\"id\":\{id + 1},\"name\":\"Open\{id}\",\"type\":\"delete_face\",\"faces\":[[0,0,10]],\"face_names\":[\"F\{id}:\{face}\"],\"heal\":false,\"grow\":true\{owner(body)}}",
    ]
  }
  let named = if name == "" { "" } else { ",\"body_names\":[\"\{name}\"]" }
  @build.Model::open(
    design(
      [
        ..half(1, "Low", "-10,-10,0", "+z"),
        ..half(3, "High", "-10,-10,10", "-z"),
        "{\"id\":5,\"name\":\"Stitch1\",\"type\":\"stitch\",\"bodies\":[\"Low\",\"High\"],\"tolerance\":\"0\"\{named}}",
        "{\"id\":6,\"name\":\"Mirror1\",\"type\":\"mirror\",\"features\":[\{features}],\"body_names\":[\"Copy\"],\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[30,0,0],\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]}}}",
      ],
    ),
  )
}

///|
test "a mirrored stitch sews its own copies" {
  for name in ["Joined", ""] {
    let model = sewn_pair(name, false, "1,2,5")
    made(model, 5)
    assert_eq(volumes(model), [
      (if name == "" { "Low" } else { name }, 8000.0),
      ("Copy", 8000.0),
    ])
  }
}

///|
test "a mirrored face edit of a body that was sewn away" {
  let model = sewn_pair("Joined", true, "1,2,5")
  assert_eq(model.features()[5].reason(), Some("unknown body `Low`"))
}

///|
test "copies of the sheets of a surface loft" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"S1\", \"suppressed\": false, \"type\": \"sketch\", \"plane\": {\"type\": \"origin\", \"name\": \"XY\"}, \"sketch\": {\"points\": [{\"id\": \"origin\", \"pos\": [0.0, 0.0], \"fixed\": true}], \"curves\": [], \"constraints\": [], \"counters\": {\"w\": 9}, \"view\": {\"three_d\": true}, \"wires\": [{\"id\": \"w1\", \"pts\": [[25, -5, 2], [25, 5, 2]], \"fit\": [[25, -5, 2], [25, 5, 2]], \"space\": \"component\"}, {\"id\": \"w2\", \"pts\": [[30, -5, 8], [30, 5, 8]], \"fit\": [[30, -5, 8], [30, 5, 8]], \"space\": \"component\"}, {\"id\": \"w3\", \"pts\": [[35, -5, 8], [35, 5, 8]], \"fit\": [[35, -5, 8], [35, 5, 8]], \"space\": \"component\"}]}}",
      "{\"id\": 2, \"name\": \"S2\", \"suppressed\": false, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w1\"]}, {\"sketch\": 1, \"curves\": [\"w2\"]}], \"faced\": true, \"stays_surface\": true, \"body_names\": [\"Sheet\"]}",
      "{\"id\": 3, \"name\": \"S3\", \"suppressed\": false, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w2\"]}, {\"sketch\": 1, \"curves\": [\"w3\"]}], \"faced\": true, \"stays_surface\": true, \"body_names\": [\"Flat\"]}",
      "{\"id\": 4, \"name\": \"S4\", \"suppressed\": false, \"type\": \"stitch\", \"bodies\": [\"Sheet\", \"Flat\"], \"tolerance\": \"0\", \"allow_open\": true, \"body_names\": [\"Joined\"], \"requested_body_names\": [\"Joined\"]}",
      "{\"id\": 5, \"name\": \"S5\", \"suppressed\": false, \"type\": \"mirror\", \"features\": [2, 3, 4], \"plane\": {\"type\": \"origin\", \"name\": \"YZ\"}, \"body_names\": [\"Body1\"]}",
    ]),
  )
  made(model, 4)
  assert_eq(areas(model), [
    ("Joined", 128.102497),
    ("Body1", 128.102497),
    ("Body2", 50.0),
  ])
}
