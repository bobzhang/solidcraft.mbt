// The original's own tests of its steps (`crates/doc/src/format/`), and of which are taken.

///|
/// What the step called `name` makes of a design.
fn stepped(name : String, text : String, format~ : UInt32 = 0) -> Json raise {
  let json = @json.parse(text)
  guard json is Object(root) &&
    format_steps.iter().find_first(s => s.name == name) is Some(step) else {
    fail("no step \{name}")
  }
  (step.run)(root, format)
  json
}

///|
/// The value at a path such as `/features/0/type`.
fn value_at(json : Json, path : String) -> Json? {
  let mut at = json
  for part in path.split("/").to_array()[1:] {
    let part = part.to_owned()
    let next = match at {
      Object(fields) => fields.get(part)
      Array(items) =>
        items.get(part.iter().fold(init=0, (n, c) => n * 10 + c.to_int() - 48))
      _ => None
    }
    guard next is Some(next) else { return None }
    at = next
  }
  Some(at)
}

///|
/// Which features have `true` at `path`: `+` for each that has, `-` for the others.
fn marks(
  name : String,
  features : Array[String],
  path : String,
  format~ : UInt32 = 0,
) -> String raise {
  let json = stepped(name, "{\"features\":[\{features.join(",")}]}", format~)
  let out = StringBuilder()
  for i in 0..<features.length() {
    out.write_string(
      if value_at(json, "/features/\{i}\{path}") is Some(True) {
        "+"
      } else {
        "-"
      },
    )
  }
  // A design with nothing in it is left as it is.
  assert_eq(stepped(name, "{\"name\":\"Untitled\"}", format~), {
    "name": "Untitled",
  })
  out.to_string()
}

///|
test "joins to an object of before format 40 leave their end apart" {
  let features = [
    "{\"type\": \"extrude\", \"operation\": \"join\", \"extent\": {\"distance\": \"0\", \"to\": [0.0, 0.0, 30.0]}}",
    "{\"type\": \"extrude\", \"operation\": \"join\", \"extent\": {\"distance\": \"10 mm\"}}",
    "{\"type\": \"extrude\", \"operation\": \"cut\", \"extent\": {\"distance\": \"0\", \"to\": [0.0, 0.0, 30.0]}}",
  ]
  assert_eq(
    marks("join-to-body-apart", features, "/extent/to_body_apart", format=39),
    "+--",
  )
  assert_eq(
    marks("join-to-body-apart", features, "/extent/to_body_apart", format=40),
    "---",
  )
  assert_eq(
    marks("join-to-body-apart", features, "/extent/to_body_apart", format=46),
    "---",
  )
}

///|
test "an automatic thread keeps the old rule and a named one is left alone" {
  let features = [
    "{\"type\": \"thread\", \"face\": [6, 0, 5]}", "{\"type\": \"thread\", \"designation\": \"M12\"}",
    "{\"type\": \"hole\", \"thread\": \"M12\"}",
  ]
  assert_eq(marks("thread-nominal-size", features, "/old_auto_size"), "+--")
}

///|
test "saved two-sided extrudes keep their sides and distances" {
  let features = [
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-10 mm\", \"distance2\": \"5 mm\"}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-10 mm\", \"direction\": \"negative\", \"distance2\": \"5 mm\"}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-0 mm\", \"distance2\": \"5 mm\"}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-width\", \"distance2\": \"10 mm\"}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-10 mm\"}}", "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-10 mm\", \"through_all\": true, \"distance2\": \"5 mm\"}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-10 mm\", \"to\": [0.0, 0.0, 1.0], \"distance2\": \"5 mm\"}}",
    "{\"type\": \"sketch\"}",
  ]
  assert_eq(
    marks(
      "two-sided-extrude-fixed-sides", features, "/extent/second_follows_first",
    ),
    "++++----",
  )
}

///|
test "saved holes at sketch points keep starting at the surface" {
  let features = [
    "{\"type\": \"hole\", \"points\": {\"sketch\": 3, \"ids\": [\"p1\"]}}", "{\"type\": \"hole\", \"points\": {\"sketch\": 3, \"ids\": [\"p1\", \"p2\"], \"flip\": true}}",
    "{\"type\": \"hole\", \"points\": {\"sketch\": 3, \"ids\": [\"p1\"], \"single\": true}}",
    "{\"type\": \"hole\", \"position\": [0.0, 0.0, 10.0]}", "{\"type\": \"extrude\", \"points\": {\"sketch\": 3, \"ids\": [\"p1\"]}}",
  ]
  assert_eq(
    marks("hole-sketch-plane-start", features, "/old_surface_start"),
    "++---",
  )
}

///|
test "saved patterns of several bodies keep reading their names in order" {
  let features = [
    "{\"type\": \"pattern\", \"bodies\": [\"Base\", \"Post\"], \"body_names\": [\"Base (2)\", \"Base (3)\", \"Post (2)\", \"Post (3)\"], \"features\": []}",
    "{\"type\": \"pattern\", \"bodies\": [\"Base\"], \"body_names\": [\"Base (2)\"], \"features\": []}",
    "{\"type\": \"pattern\", \"bodies\": [\"Base\", \"Post\"], \"features\": []}",
    "{\"type\": \"pattern\", \"bodies\": [], \"features\": [3, 4]}", "{\"type\": \"box\", \"body_names\": [\"Base\"]}",
  ]
  assert_eq(
    marks("pattern-names-by-source", features, "/pattern_names_in_order"),
    "+----",
  )
}

///|
test "saved extrudes from an object keep starting at its level" {
  let features = [
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": null}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"to\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"revolve\", \"extent\": {\"from\": [1.0, 2.0, 3.0]}}",
  ]
  assert_eq(
    marks("extrude-from-slanted-face", features, "/extent/from_level"),
    "+---",
  )
}

///|
test "saved extrudes from a round face keep starting at its level" {
  let features = [
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": null}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"to\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"revolve\", \"extent\": {\"from\": [1.0, 2.0, 3.0]}}",
  ]
  assert_eq(
    marks("extrude-from-curved-face", features, "/extent/from_curved_level"),
    "+---",
  )
}

///|
test "saved surface sweeps along 3D curves keep their sampled walls" {
  let features = [
    "{\"id\": 2, \"type\": \"sketch\", \"sketch\": {\"wires\": [{\"id\": \"w1\"}]}}",
    "{\"id\": 3, \"type\": \"sketch\", \"sketch\": {\"curves\": [{\"id\": \"l1\"}]}}",
    "{\"id\": 4, \"type\": \"surface_sweep\", \"path_sketch\": 2, \"path\": [\"w1\"]}",
    "{\"id\": 5, \"type\": \"surface_sweep\", \"path_sketch\": 3, \"path\": [\"l1\"]}",
    "{\"id\": 6, \"type\": \"surface_sweep\", \"path_body\": \"Body1\", \"path_edges\": [[0.0, 0.0, 0.0]]}",
    "{\"id\": 7, \"type\": \"sweep\", \"path_sketch\": 2, \"path\": [\"w1\"]}",
  ]
  assert_eq(
    marks("surface-sweep-exact-spline-path", features, "/spline_as_samples"),
    "--+---",
  )
}

///|
test "saved extrudes from and to an object keep starting at the from level" {
  let features = [
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": [1.0, 2.0, 3.0], \"to\": [1.0, 2.0, 9.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": [1.0, 2.0, 3.0], \"to\": null}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"to\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"revolve\", \"extent\": {\"from\": [1.0, 2.0, 3.0], \"to\": [1.0, 2.0, 9.0]}}",
  ]
  assert_eq(
    marks("extrude-from-slanted-to-flat", features, "/extent/from_level"),
    "+----",
  )
}

///|
test "older features with face names have them plain" {
  let features = [
    "{\"type\": \"offset_face\", \"face_names\": [\"F1:side\"], \"faces\": [[1, 2, 3]]}",
    "{\"type\": \"extrude\", \"face_names\": [], \"faces\": []}", "{\"type\": \"box\", \"corner\": [0, 0, 0], \"length\": 1, \"width\": 1, \"height\": 1}",
    "{\"type\": \"offset_face\", \"face_names\": [\"F1:side\"], \"plain_face_names\": true}",
  ]
  assert_eq(marks("plain-face-names", features, "/plain_face_names"), "+--+")
}

///|
test "only through-all extrudes of before format 52 take the side from the direction" {
  let features = [
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-44 mm\", \"direction\": \"negative\", \"through_all\": true}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"-44 mm\", \"direction\": \"negative\"}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"0\", \"through_all\": true, \"to\": [0.0, 0.0, 30.0]}}",
    "{\"type\": \"surface_extrude\", \"extent\": {\"distance\": \"-5 mm\", \"through_all\": true}}",
    "{\"type\": \"sketch\"}",
  ]
  assert_eq(
    marks(
      "through-all-side-by-direction",
      features,
      "/extent/through_all_by_direction",
      format=51,
    ),
    "+----",
  )
  assert_eq(
    marks(
      "through-all-side-by-direction",
      features,
      "/extent/through_all_by_direction",
      format=52,
    ),
    "-----",
  )
}

///|
test "saved picks that extend to a face keep the face they snapped to" {
  let features = [
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"0\", \"to\": [6.0, 0.0, -4.0], \"extend_to_face\": true}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"0\", \"to\": [6.0, 0.0, -4.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"to\": null, \"extend_to_face\": true}}",
    "{\"type\": \"revolve\", \"extent\": {\"to\": [1.0, 2.0, 3.0], \"extend_to_face\": true}}",
    "{\"type\": \"sketch\"}",
  ]
  assert_eq(
    marks("extend-to-face-edge-picks", features, "/extent/to_snapped_face"),
    "+----",
  )
}

///|
test "saved extrudes with an object pick keep moving it" {
  let features = [
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"to\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"from\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"to2\": [1.0, 2.0, 3.0]}}",
    "{\"type\": \"extrude\", \"extent\": {\"distance\": \"5\", \"to\": null}}", "{\"type\": \"revolve\", \"extent\": {\"to\": [1.0, 2.0, 3.0]}}",
  ]
  assert_eq(
    marks("extrude-exact-object-pick", features, "/extent/pick_clamped"),
    "+++--",
  )
}

///|
test "sketches on a face found by its lineage keep the moves of formats 75 to 77" {
  let features = [
    "{\"type\": \"sketch\", \"plane\": {\"type\": \"face\", \"anchor\": {\"target\": {\"certificate\": {\"kind\": \"lineage\"}}, \"coordinates\": [0.0, 0.0], \"x_axis\": [1.0, 0.0]}}}",
    "{\"type\": \"sketch\", \"plane\": {\"type\": \"face\", \"anchor\": {\"target\": {\"certificate\": {\"kind\": \"extrude_cap\"}}, \"coordinates\": [0.0, 0.0], \"x_axis\": [1.0, 0.0]}}}",
    "{\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}}",
  ]
  assert_eq(
    marks(
      "lineage-frame-moves",
      features,
      "/plane/anchor/moved_frame",
      format=52,
    ),
    "---",
  )
  assert_eq(
    marks(
      "lineage-frame-moves",
      features,
      "/plane/anchor/moved_frame",
      format=74,
    ),
    "---",
  )
  assert_eq(
    marks(
      "lineage-frame-moves",
      features,
      "/plane/anchor/moved_frame",
      format=75,
    ),
    "+--",
  )
  assert_eq(
    marks(
      "lineage-frame-moves",
      features,
      "/plane/anchor/moved_frame",
      format=76,
    ),
    "+--",
  )
  assert_eq(
    marks(
      "lineage-frame-moves",
      features,
      "/plane/anchor/moved_frame",
      format=77,
    ),
    "+--",
  )
}

///|
test "saved scales keep their thread records" {
  let features = [
    "{\"type\": \"scale\", \"bodies\": [\"Pin\"], \"factor\": \"2\"}", "{\"type\": \"extrude\", \"distance\": \"5\"}",
  ]
  assert_eq(
    marks("scale-drops-thread-records", features, "/keeps_thread_records"),
    "+-",
  )
}

///|
test "saved holes keep turning an outward direction in" {
  let features = [
    "{\"type\": \"hole\", \"position\": [0.0, 0.0, 10.0]}", "{\"type\": \"extrude\"}",
  ]
  assert_eq(
    marks("hole-keeps-explicit-direction", features, "/mirror_outward"),
    "+-",
  )
}

///|
test "older splits along a sketch keep their drawn polylines" {
  let features = [
    "{\"type\": \"split_face\", \"faces\": [[0, 0, 10]], \"plane\": {\"origin\": \"XY\"}, \"sketch\": 2}",
    "{\"type\": \"split_face\", \"faces\": [[0, 0, 10]], \"plane\": {\"origin\": \"XY\"}, \"sketch\": 2, \"loops\": true}",
    "{\"type\": \"split_face\", \"faces\": [[0, 0, 10]], \"plane\": {\"origin\": \"XY\"}, \"sketch\": 2, \"wires\": [\"w1\"]}",
    "{\"type\": \"split_face\", \"faces\": [[0, 0, 10]], \"plane\": {\"origin\": \"XY\"}}",
    "{\"type\": \"split_body\", \"body\": \"Body1\", \"sketch\": 2}",
  ]
  assert_eq(
    marks("split-face-exact-curves", features, "/drawn_polylines"),
    "+----",
  )
}

///|
test "only older modelled tapped holes keep their half-turn flanks" {
  let features = [
    "{\"type\": \"hole\", \"thread\": \"M8\", \"modeled\": true}", "{\"type\": \"hole\", \"thread\": \"M8\"}",
    "{\"type\": \"hole\", \"diameter\": \"8\", \"modeled\": true}", "{\"type\": \"thread\", \"designation\": \"M8\", \"modeled\": true}",
  ]
  assert_eq(
    marks("tapped-continuous-flanks", features, "/half_turn_flanks"),
    "+---",
  )
}

///|
test "only older modelled tapped holes keep their drill" {
  let features = [
    "{\"type\": \"hole\", \"thread\": \"M8\", \"modeled\": true}", "{\"type\": \"hole\", \"thread\": \"M8\"}",
    "{\"type\": \"hole\", \"diameter\": \"8\", \"modeled\": true}", "{\"type\": \"thread\", \"designation\": \"M8\", \"modeled\": true}",
  ]
  assert_eq(
    marks("hole-tapped-drilled-at-size", features, "/drilled_then_sized"),
    "+---",
  )
}

///|
test "saved surface lofts through 3D curves keep their sampled sections" {
  let features = [
    "{\"id\": 1, \"type\": \"sketch\", \"sketch\": {\"curves\": [{\"id\": \"l1\"}], \"wires\": [{\"id\": \"w1\"}, {\"id\": \"w2\"}]}}",
    "{\"id\": 2, \"type\": \"sketch\", \"sketch\": {\"curves\": [{\"id\": \"l1\"}], \"wires\": [{\"id\": \"w1\"}, {\"id\": \"w2\"}]}}",
    "{\"id\": 3, \"type\": \"sketch\", \"sketch\": {\"curves\": [{\"id\": \"l1\"}]}}",
    "{\"id\": 10, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w1\"]}, {\"sketch\": 2, \"curves\": [\"w2\"]}]}",
    "{\"id\": 11, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}], \"continuity\": [\"g0\", \"G0\"], \"rails\": []}",
    "{\"id\": 12, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w1\"]}, {\"sketch\": 2, \"curves\": [\"w1\"]}], \"rails\": [{\"sketch\": 1, \"curves\": [\"w2\"]}]}",
    "{\"id\": 13, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w1\"]}, {\"sketch\": 2, \"curves\": [\"w1\"]}], \"continuity\": [\"g1\", \"g0\"]}",
    "{\"id\": 14, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w1\"]}, {\"body\": \"Box\", \"edges\": [[0, 0, 0]]}]}",
    "{\"id\": 15, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 1, \"curves\": [\"l1\"]}]}",
    "{\"id\": 16, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 3, \"profiles\": [0]}, {\"sketch\": 3, \"profiles\": [0]}]}",
    "{\"id\": 17, \"type\": \"loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"w1\"]}, {\"sketch\": 2, \"curves\": [\"w1\"]}]}",
    "{\"id\": 18, \"type\": \"surface_loft\"}",
  ]
  assert_eq(
    marks("surface-loft-sampled-sections", features, "/sampled_sections"),
    "---++-------",
  )
}

///|
test "a surface loft through a curve a link may bring back is sampled" {
  let features = [
    "{\"id\": 1, \"type\": \"sketch\", \"sketch\": {\"curves\": [{\"id\": \"l1\"}], \"links\": [{\"id\": \"k\"}]}}",
    "{\"id\": 2, \"type\": \"sketch\", \"sketch\": {\"curves\": [{\"id\": \"l1\"}, {\"id\": \"l2\"}]}}",
    "{\"id\": 10, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"k.e3\"]}, {\"sketch\": 2, \"curves\": [\"l1\"]}]}",
    "{\"id\": 11, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 1, \"curves\": [\"l1\"]}, {\"sketch\": 2, \"curves\": [\"l2\"]}]}",
    "{\"id\": 12, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 2, \"profiles\": [0]}, {\"sketch\": 1, \"profiles\": [0]}]}",
    "{\"id\": 13, \"type\": \"surface_loft\", \"sections\": [{\"sketch\": 9, \"curves\": [\"x\"]}, {\"sketch\": 2, \"curves\": [\"l1\"]}]}",
  ]
  assert_eq(
    marks("surface-loft-sampled-sections", features, "/sampled_sections"),
    "--+--+",
  )
}

///|
test "saved lofts along three or more rails keep leaning" {
  let features = [
    "{\"id\": 1, \"type\": \"loft\", \"rails\": [{\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}]}",
    "{\"id\": 2, \"type\": \"surface_loft\", \"rails\": [{\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}]}",
    "{\"id\": 3, \"type\": \"loft\", \"rails\": [{\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}]}",
    "{\"id\": 4, \"type\": \"surface_loft\"}", "{\"id\": 5, \"type\": \"sweep\", \"rails\": [{\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}]}",
    "{\"id\": 6, \"type\": \"loft\", \"rails\": [{\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}, {\"sketch\": 3, \"curves\": [\"l1\"]}], \"rails_leaning\": false}",
    "7",
  ]
  assert_eq(marks("loft-rails-leaning", features, "/rails_leaning"), "++-----")
}

///|
test "older offsets of named faces take pieces by their names" {
  let features = [
    "{\"type\": \"offset_face\", \"face_names\": [\"F1:side\"], \"faces\": [[1, 2, 3]]}",
    "{\"type\": \"offset_face\", \"face_names\": [], \"faces\": []}", "{\"type\": \"shell\", \"face_names\": [\"F1:top\"], \"faces\": [[1, 2, 3]]}",
    "{\"type\": \"box\", \"corner\": [0, 0, 0], \"length\": 1, \"width\": 1, \"height\": 1}",
  ]
  assert_eq(
    marks("offset-faces-whole-split-face", features, "/piece_face_names"),
    "+---",
  )
}

///|
test "folds saved with no side or fixed point keep the old side" {
  let features = [
    "{\"type\": \"sheet_fold\", \"a\": [14.0, 26.0, 2.0], \"b\": [14.0, -16.5, 2.0], \"angle\": \"20\", \"position\": \"centerline\"}",
    "{\"type\": \"sheet_fold\", \"a\": [0.0, 0.0, 0.0], \"b\": [1.0, 0.0, 0.0], \"angle\": \"90\", \"position\": \"start\", \"stays\": \"left\"}",
    "{\"type\": \"sheet_fold\", \"a\": [0.0, 0.0, 0.0], \"b\": [1.0, 0.0, 0.0], \"angle\": \"90\", \"position\": \"start\", \"fixed\": [0.0, 5.0, 0.0]}",
    "{\"type\": \"sheet_fold\", \"a\": [0.0, 0.0, 0.0], \"b\": [1.0, 0.0, 0.0], \"angle\": \"90\", \"position\": \"start\", \"fixed\": null}",
    "{\"type\": \"sheet_jog\", \"a\": [0.0, 0.0, 0.0], \"b\": [1.0, 0.0, 0.0]}",
  ]
  assert_eq(marks("fold-side-as-before", features, "/side_as_before"), "+--+-")
}

///|
test "older reversed two-sided extrudes keep their shape" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "extent": {"distance": "10 mm", "direction": "negative", "distance2": "5 mm"}},
    #|{"type": "surface_extrude", "extent": {"distance": "10 mm", "direction": "negative", "distance2": "5 mm"}},
    #|{"type": "extrude", "extent": {"distance": "10 mm", "direction": "negative"}},
    #|{"type": "extrude", "extent": {"distance": "10 mm", "direction": "symmetric", "distance2": "5 mm"}},
    #|{"type": "revolve", "extent": {"direction": "negative", "distance2": "5 mm"}}
    #|]}
  let json = stepped("two-sided-extrude-direction", text)
  assert_eq(
    value_at(json, "/features/0/extent/direction"),
    Some(@json.parse("\"positive\"")),
  )
  assert_eq(
    value_at(json, "/features/1/extent/direction"),
    Some(@json.parse("\"positive\"")),
  )
  assert_eq(
    value_at(json, "/features/2/extent/direction"),
    Some(@json.parse("\"negative\"")),
  )
  assert_eq(
    value_at(json, "/features/3/extent/direction"),
    Some(@json.parse("\"symmetric\"")),
  )
  assert_eq(
    value_at(json, "/features/4/extent/direction"),
    Some(@json.parse("\"negative\"")),
  )
}

///|
test "a chamfered tip becomes both ends and the start's run-out goes" {
  let text =
    #|{"features": [
    #|{"type": "thread", "designation": "M10", "modeled": true, "tip": "chamfer", "ease_in": "standard", "ease_out": "short"},
    #|{"type": "thread", "designation": "M10", "modeled": true},
    #|{"type": "chamfer", "tip": "chamfer"}
    #|]}
  let json = stepped("thread-ends", text)
  assert_eq(value_at(json, "/features/0/tip"), Some(@json.parse("\"both\"")))
  assert_true(value_at(json, "/features/0/ease_in") is None)
  assert_eq(
    value_at(json, "/features/0/ease_out"),
    Some(@json.parse("\"short\"")),
  )
  assert_true(value_at(json, "/features/1/tip") is None)
  assert_eq(value_at(json, "/features/2/tip"), Some(@json.parse("\"chamfer\"")))
}

///|
test "links to the walls of a sweep along several curves drop their names" {
  let text =
    #|{"features": [
    #|{"id": 8, "type": "sweep", "path": ["l1", "a1"]},
    #|{"id": 9, "type": "sweep", "path": ["l1"]},
    #|{"id": 10, "type": "sketch", "sketch": {"links": [
    #|  {"id": "j1", "vertex_name": "F8:side:l1#1|F8:side:l2|F4:top"},
    #|  {"id": "j2", "edge_name": "F33:top#[F8:side:l2]|F33:side:l1"},
    #|  {"id": "j3", "vertex_name": "F9:side:l1|F9:side:l2|F9:start"},
    #|  {"id": "j4", "edge_name": "F18:side:l1|F4:top"},
    #|  {"id": "j5", "auto_face": true, "face_name": "F8:side:l1#1"},
    #|  {"id": "j6", "face_name": "F8:side:l1#2"}]}}
    #|]}
  let json = stepped("sweep-walls-named-along-the-path", text)
  assert_true(value_at(json, "/features/2/sketch/links/0/vertex_name") is None)
  assert_true(value_at(json, "/features/2/sketch/links/1/edge_name") is None)
  assert_eq(
    value_at(json, "/features/2/sketch/links/0/name_dropped"),
    Some(@json.parse("true")),
  )
  assert_eq(
    value_at(json, "/features/2/sketch/links/1/name_dropped"),
    Some(@json.parse("true")),
  )
  assert_eq(
    value_at(json, "/features/2/sketch/links/2/vertex_name"),
    Some(@json.parse("\"F9:side:l1|F9:side:l2|F9:start\"")),
  )
  assert_eq(
    value_at(json, "/features/2/sketch/links/3/edge_name"),
    Some(@json.parse("\"F18:side:l1|F4:top\"")),
  )
  assert_eq(
    value_at(json, "/features/2/sketch/links/4/face_name"),
    Some(@json.parse("\"F8:side:l1#1\"")),
  )
  assert_true(value_at(json, "/features/2/sketch/links/5/face_name") is None)
  assert_true(value_at(json, "/features/2/sketch/links/2/name_dropped") is None)
  assert_true(value_at(json, "/features/2/sketch/links/3/name_dropped") is None)
  assert_true(value_at(json, "/features/2/sketch/links/4/name_dropped") is None)
  assert_true(value_at(json, "/features/2/sketch/links/5/name_dropped") is None)
}

///|
test "saved hem gaps double, and a rule without one gets twice the old default" {
  let text =
    #|{"features": [
    #|{"type": "sheet_hem", "edges": [[0, 0, 0]], "length": "10 mm", "gap": "0.5 mm"},
    #|{"type": "sheet_hem", "edges": [[0, 0, 0]], "length": "10 mm"},
    #|{"type": "extrude", "gap": "1 mm"}
    #|], "sheet": {"rules": [{"name": "A", "hem_gap": "T / 4"}, {"name": "B"}]}}
  let json = stepped("sheet-hem-gap", text)
  assert_eq(
    value_at(json, "/features/0/gap"),
    Some(@json.parse("\"2 * (0.5 mm)\"")),
  )
  assert_true(value_at(json, "/features/1/gap") is None)
  assert_eq(value_at(json, "/features/2/gap"), Some(@json.parse("\"1 mm\"")))
  assert_eq(
    value_at(json, "/sheet/rules/0/hem_gap"),
    Some(@json.parse("\"2 * (T / 4)\"")),
  )
  assert_eq(
    value_at(json, "/sheet/rules/1/hem_gap"),
    Some(@json.parse("\"0.02 mm\"")),
  )
}

///|
test "a conversion of a plate is one that recognizes it" {
  let text =
    #|{"features": [
    #|{"id": 2, "name": "C1", "type": "sheet_convert", "body": "Plate", "face": [50, 30, 2], "rule": "R1"},
    #|{"id": 4, "name": "C2", "type": "sheet_convert", "body": "Slab", "face": [0, 0, 1], "bends": []},
    #|{"id": 6, "name": "C3", "type": "sheet_convert", "body": "Tray", "face": [50, 30, 0], "bends": [[50, 0, 0]], "face_names": ["F5:-z"]},
    #|{"id": 7, "name": "C4", "type": "sheet_convert", "body": "Part", "face": [0, 0, 1], "faces": [[0, 0, 0]]},
    #|{"id": 8, "name": "E1", "type": "extrude", "body": "Plate"}
    #|]}
  let json = stepped("sheet-surface-convert", text)
  assert_eq(
    value_at(json, "/features/0"),
    Some(
      @json.parse(
        "{\"id\": 2, \"name\": \"C1\", \"type\": \"sheet_recognize\", \"body\": \"Plate\", \"face\": [50, 30, 2], \"rule\": \"R1\"}",
      ),
    ),
  )
  assert_eq(
    value_at(json, "/features/1"),
    Some(
      @json.parse(
        "{\"id\": 4, \"name\": \"C2\", \"type\": \"sheet_recognize\", \"body\": \"Slab\", \"face\": [0, 0, 1]}",
      ),
    ),
  )
  assert_eq(
    value_at(json, "/features/2"),
    Some(
      @json.parse(
        "{\"id\": 6, \"name\": \"C3\", \"type\": \"sheet_convert\", \"body\": \"Tray\", \"face\": [50, 30, 0], \"bends\": [[50, 0, 0]], \"face_names\": [\"F5:-z\"]}",
      ),
    ),
  )
  assert_eq(
    value_at(json, "/features/3/type"),
    Some(@json.parse("\"sheet_convert\"")),
  )
  assert_eq(
    value_at(json, "/features/4/type"),
    Some(@json.parse("\"extrude\"")),
  )
}

///|
test "older varied rounds stay on their picked edges" {
  let text =
    #|{"features": [
    #|{"type": "fillet", "edges": [[1, 0, 0]], "radius": "2", "style": {"type": "variable", "radius2": "1", "start": [0, 0, 0]}},
    #|{"type": "fillet", "edges": [[1, 0, 0]], "radius": "2", "style": {"type": "spline", "start": [0, 0, 0], "knots": [0, 0, 1, 1], "radii": ["1"]}, "tangent_chain": true},
    #|{"type": "fillet", "edges": [[1, 0, 0]], "radius": "2"},
    #|{"type": "fillet", "edges": [[1, 0, 0]], "radius": "2", "style": {"type": "chord"}},
    #|{"type": "chamfer", "edges": [[1, 0, 0]], "distance": "1"}
    #|]}
  let json = stepped("variable-fillet-tangent-chain", text)
  assert_eq(
    value_at(json, "/features/0/tangent_chain"),
    Some(@json.parse("false")),
  )
  assert_eq(
    value_at(json, "/features/1/tangent_chain"),
    Some(@json.parse("false")),
  )
  assert_true(value_at(json, "/features/2/tangent_chain") is None)
  assert_true(value_at(json, "/features/3/tangent_chain") is None)
  assert_true(value_at(json, "/features/4/tangent_chain") is None)
}

///|
test "older fillets that chose their turns sweep them" {
  let text =
    #|{"features": [
    #|{"type": "fillet", "turn": "auto"},
    #|{"type": "fillet"},
    #|{"type": "fillet", "turn": "swept"},
    #|{"type": "fillet", "turn": "mitre"},
    #|{"type": "chamfer", "turn": "auto"}
    #|]}
  let json = stepped("fillet-auto-mitres-first", text)
  assert_eq(value_at(json, "/features/0/turn"), Some(@json.parse("\"swept\"")))
  assert_true(value_at(json, "/features/1/turn") is None)
  assert_eq(value_at(json, "/features/2/turn"), Some(@json.parse("\"swept\"")))
  assert_eq(value_at(json, "/features/3/turn"), Some(@json.parse("\"mitre\"")))
  assert_eq(value_at(json, "/features/4/turn"), Some(@json.parse("\"auto\"")))
}

///|
test "a feature that names steel beside the design's own rules names the first" {
  let text =
    #|{"features": [
    #|{"type": "sheet_base", "sketch": 1, "rule": "Steel (mm)"},
    #|{"type": "sheet_recognize", "body": "B", "rule": "Steel (mm)"},
    #|{"type": "sheet_base", "sketch": 2, "rule": "Mid"},
    #|{"type": "sheet_contour", "sketch": 3},
    #|{"type": "extrude", "rule": "Steel (mm)"}
    #|], "sheet": {"rules": [{"name": "Thin"}, {"name": "Mid"}], "active": "Steel (mm)"}}
  let json = stepped("sheet-steel-rule-by-name", text)
  assert_eq(value_at(json, "/features/0/rule"), Some(@json.parse("\"Thin\"")))
  assert_eq(value_at(json, "/features/1/rule"), Some(@json.parse("\"Thin\"")))
  assert_eq(value_at(json, "/features/2/rule"), Some(@json.parse("\"Mid\"")))
  assert_true(value_at(json, "/features/3/rule") is None)
  assert_eq(
    value_at(json, "/features/4/rule"),
    Some(@json.parse("\"Steel (mm)\"")),
  )
  assert_true(value_at(json, "/sheet/active") is None)
}

///|
test "steel is steel with no rules, or with one of its name (1)" {
  let text =
    #|{"features": [
    #|{"type": "sheet_base", "sketch": 1, "rule": "Steel (mm)"}
    #|], "sheet": {}}
  let json = stepped("sheet-steel-rule-by-name", text)
  assert_eq(
    value_at(json, "/features/0/rule"),
    Some(@json.parse("\"Steel (mm)\"")),
  )
  assert_eq(value_at(json, "/sheet"), Some(@json.parse("{}")))
}

///|
test "steel is steel with no rules, or with one of its name (2)" {
  let text =
    #|{"features": [
    #|{"type": "sheet_base", "sketch": 1, "rule": "Steel (mm)"}
    #|], "sheet": {"rules": []}}
  let json = stepped("sheet-steel-rule-by-name", text)
  assert_eq(
    value_at(json, "/features/0/rule"),
    Some(@json.parse("\"Steel (mm)\"")),
  )
  assert_eq(value_at(json, "/sheet"), Some(@json.parse("{\"rules\": []}")))
}

///|
test "steel is steel with no rules, or with one of its name (3)" {
  let text =
    #|{"features": [
    #|{"type": "sheet_base", "sketch": 1, "rule": "Steel (mm)"}
    #|], "sheet": {"rules": [{"name": "Thin"}, {"name": "Steel (mm)"}]}}
  let json = stepped("sheet-steel-rule-by-name", text)
  assert_eq(
    value_at(json, "/features/0/rule"),
    Some(@json.parse("\"Steel (mm)\"")),
  )
  assert_eq(
    value_at(json, "/sheet"),
    Some(
      @json.parse(
        "{\"rules\": [{\"name\": \"Thin\"}, {\"name\": \"Steel (mm)\"}]}",
      ),
    ),
  )
}

///|
test "the names of a join's pieces become its split names" {
  let text =
    #|{"features": [
    #|{"type": "box", "operation": "new_body", "body_names": ["A"]},
    #|{"type": "box", "operation": "join", "body_names": ["Stopper"]},
    #|{"type": "combine", "operation": "join", "touching": "separate", "body_names": ["Lug", "Ear"]},
    #|{"type": "box", "operation": "join", "touching": "one_body", "body_names": ["Tool"]},
    #|{"type": "pattern", "operation": "join", "body_names": ["Copy"]},
    #|{"type": "box", "operation": "cut", "body_names": ["Piece"]},
    #|{"type": "box", "operation": "join"},
    #|{"type": "box", "operation": "join", "body_names": ["Old"], "split_names": ["New"]}
    #|]}
  let json = stepped("join-split-names", text)
  assert_true(value_at(json, "/features/0/split_names") is None)
  assert_eq(
    value_at(json, "/features/1/split_names"),
    Some(@json.parse("[\"Stopper\"]")),
  )
  assert_eq(
    value_at(json, "/features/2/split_names"),
    Some(@json.parse("[\"Lug\", \"Ear\"]")),
  )
  assert_true(value_at(json, "/features/3/split_names") is None)
  assert_true(value_at(json, "/features/4/split_names") is None)
  assert_true(value_at(json, "/features/5/split_names") is None)
  assert_true(value_at(json, "/features/6/split_names") is None)
  assert_eq(
    value_at(json, "/features/7/split_names"),
    Some(@json.parse("[\"New\"]")),
  )
  assert_eq(
    value_at(json, "/features/1/body_names"),
    Some(@json.parse("[\"Stopper\"]")),
  )
}

///|
test "a new body of an older extrude is as many as its profile's pieces" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "operation": "new_body", "touching": "one_body", "body_names": ["A", "A (2)"]},
    #|{"type": "extrude", "operation": "join", "touching": "one_body"},
    #|{"type": "combine", "operation": "new_body", "touching": "one_body"}
    #|]}
  let json = stepped("new-profile-one-body", text)
  assert_true(value_at(json, "/features/0/touching") is None)
  assert_eq(
    value_at(json, "/features/0/body_names"),
    Some(@json.parse("[\"A\", \"A (2)\"]")),
  )
  assert_eq(
    value_at(json, "/features/1/touching"),
    Some(@json.parse("\"one_body\"")),
  )
  assert_eq(
    value_at(json, "/features/2/touching"),
    Some(@json.parse("\"one_body\"")),
  )
}

///|
test "a new body of an older revolve is as many as its profile's pieces" {
  let text =
    #|{"features": [
    #|{"type": "revolve", "operation": "new_body", "touching": "one_body", "body_names": ["A", "A (2)"]},
    #|{"type": "revolve", "operation": "join", "touching": "one_body"},
    #|{"type": "combine", "operation": "new_body", "touching": "one_body"}
    #|]}
  let json = stepped("new-profile-one-body", text)
  assert_true(value_at(json, "/features/0/touching") is None)
  assert_eq(
    value_at(json, "/features/0/body_names"),
    Some(@json.parse("[\"A\", \"A (2)\"]")),
  )
  assert_eq(
    value_at(json, "/features/1/touching"),
    Some(@json.parse("\"one_body\"")),
  )
  assert_eq(
    value_at(json, "/features/2/touching"),
    Some(@json.parse("\"one_body\"")),
  )
}

///|
test "a new body of an older sweep is as many as its profile's pieces" {
  let text =
    #|{"features": [
    #|{"type": "sweep", "operation": "new_body", "touching": "one_body", "body_names": ["A", "A (2)"]},
    #|{"type": "sweep", "operation": "join", "touching": "one_body"},
    #|{"type": "combine", "operation": "new_body", "touching": "one_body"}
    #|]}
  let json = stepped("new-profile-one-body", text)
  assert_true(value_at(json, "/features/0/touching") is None)
  assert_eq(
    value_at(json, "/features/0/body_names"),
    Some(@json.parse("[\"A\", \"A (2)\"]")),
  )
  assert_eq(
    value_at(json, "/features/1/touching"),
    Some(@json.parse("\"one_body\"")),
  )
  assert_eq(
    value_at(json, "/features/2/touching"),
    Some(@json.parse("\"one_body\"")),
  )
}

///|
test "saved mitred corners read as rips and the overlaps are kept" {
  let text =
    #|{"features": [
    #|{"type": "sheet_corner_join", "covering": "a", "covered": "b", "kind": "miter", "gap": 0.8},
    #|{"type": "sheet_corner_join", "covering": "a", "covered": "b"},
    #|{"type": "sheet_flange", "corners": [{"covering": "a", "covered": "b", "kind": "miter"}, {"covering": "a", "covered": "b", "kind": "butt"}, {"covering": "a", "covered": "b", "kind": "partial_overlap", "overlap": 1.0}, {"covering": "a", "covered": "b", "kind": "full_overlap"}]},
    #|{"type": "other", "kind": "miter"}
    #|]}
  let json = stepped("corner-join-rip", text)
  assert_eq(value_at(json, "/features/0/kind"), Some(@json.parse("\"butt\"")))
  assert_eq(value_at(json, "/features/1/kind"), Some(@json.parse("\"butt\"")))
  assert_eq(
    value_at(json, "/features/2/corners/0/kind"),
    Some(@json.parse("\"butt\"")),
  )
  assert_eq(
    value_at(json, "/features/2/corners/1/kind"),
    Some(@json.parse("\"butt\"")),
  )
  assert_eq(
    value_at(json, "/features/2/corners/2/kind"),
    Some(@json.parse("\"partial_overlap\"")),
  )
  assert_eq(
    value_at(json, "/features/2/corners/3/kind"),
    Some(@json.parse("\"full_overlap\"")),
  )
  assert_eq(value_at(json, "/features/3/kind"), Some(@json.parse("\"miter\"")))
}

///|
test "saved projections onto a surface are whole" {
  let text =
    #|{"features": [
    #|{"type": "sketch", "sketch": {"links": [{"id": "j1", "source": {"type": "on_surface", "sketch": 3, "curve": "l0"}}, {"id": "j2", "source": {"type": "sketch_curve", "sketch": 3, "curve": "l0"}}]}},
    #|{"type": "extrude"}
    #|]}
  let json = stepped("projected-curves-whole", text)
  assert_eq(
    value_at(json, "/features/0/sketch/links/0/source/whole"),
    Some(@json.parse("true")),
  )
  assert_true(value_at(json, "/features/0/sketch/links/1/source/whole") is None)
}

///|
test "sides that name their loop's curves are kept" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"curve": "r4", "side": "left"}, {"curve": "r1", "side": "left"}, {"curve": "r2", "side": "left"}, {"curve": "r3", "side": "left"}], [{"curve": "ring", "side": "inside"}]]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_eq(
    value_at(json, "/features/0/profiles/sides"),
    Some(
      @json.parse(
        "[[{\"curve\": \"r4\", \"side\": \"left\"}, {\"curve\": \"r1\", \"side\": \"left\"}, {\"curve\": \"r2\", \"side\": \"left\"}, {\"curve\": \"r3\", \"side\": \"left\"}], [{\"curve\": \"ring\", \"side\": \"inside\"}]]",
      ),
    ),
  )
}

///|
test "sides that don't name their loop are dropped" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"curve": "p1", "side": "left"}, {"curve": "r2", "side": "left"}, {"curve": "r3", "side": "left"}, {"curve": "r4", "side": "left"}], [{"curve": "ring", "side": "inside"}]]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_eq(
    value_at(json, "/features/0/profiles/sides"),
    Some(@json.parse("[[], [{\"curve\": \"ring\", \"side\": \"inside\"}]]")),
  )
}

///|
test "sides of which none names its loop go" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"curve": "p1", "side": "left"}, {"curve": "r2", "side": "left"}], []]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_true(value_at(json, "/features/0/profiles/sides") is None)
}

///|
test "sides of more loops than there are go" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"curve": "r1", "side": "left"}], [{"curve": "ring", "side": "inside"}], [{"curve": "x", "side": "left"}]]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_true(value_at(json, "/features/0/profiles/sides") is None)
}

///|
test "sides of loops that aren't whole are kept" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", 7]], "sides": [[{"curve": "r1", "side": "left"}]]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_eq(
    value_at(json, "/features/0/profiles/sides"),
    Some(@json.parse("[[{\"curve\": \"r1\", \"side\": \"left\"}]]")),
  )
}

///|
test "sides that aren't whole are kept (1)" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"side": "left"}], []]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_eq(
    value_at(json, "/features/0/profiles/sides"),
    Some(@json.parse("[[{\"side\": \"left\"}], []]")),
  )
}

///|
test "sides that aren't whole are kept (2)" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"curve": "x"}], []]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_eq(
    value_at(json, "/features/0/profiles/sides"),
    Some(@json.parse("[[{\"curve\": \"x\"}], []]")),
  )
}

///|
test "sides that aren't whole are kept (3)" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"curve": "x", "side": "above"}], []]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_eq(
    value_at(json, "/features/0/profiles/sides"),
    Some(@json.parse("[[{\"curve\": \"x\", \"side\": \"above\"}], []]")),
  )
}

///|
test "sides that aren't whole are kept (4)" {
  let text =
    #|{"features": [
    #|{"type": "extrude", "profiles": {"type": "curves", "loops": [["r1", "r2", "r3", "r4"], ["ring"]], "sides": [[{"curve": "x", "side": "left", "extra": 1}], []]}}
    #|]}
  let json = stepped("curve-pick-sides-match-loops", text)
  assert_eq(
    value_at(json, "/features/0/profiles/sides"),
    Some(
      @json.parse(
        "[[{\"curve\": \"x\", \"side\": \"left\", \"extra\": 1}], []]",
      ),
    ),
  )
}

///|
test "construction references become ids" {
  let text =
    #|{"features": [
    #|{"id": 1, "name": "Spine", "type": "construction_axis"},
    #|{"id": 2, "name": "Pin", "type": "construction_point"},
    #|{"id": 3, "name": "Shelf", "type": "construction_plane"},
    #|{"id": 4, "name": "Rail", "type": "frame_member"},
    #|{"id": 5, "name": "Fence", "type": "construction_plane", "def": {"line": {"type": "axis", "name": "Spine"}, "point": {"type": "construct_point", "name": "Pin"}}},
    #|{"id": 6, "name": "Turn", "type": "revolve", "axis": {"type": "construction", "name": "Spine"}},
    #|{"id": 7, "name": "Ring", "type": "pattern", "pattern": {"type": "circular", "axis_feature": "Spine"}}
    #|], "next_id": 9}
  let json = stepped("construction-refs-by-id", text)
  assert_eq(
    value_at(json, "/features/4/def/line"),
    Some(@json.parse("{\"type\": \"axis\", \"feature\": 1}")),
  )
  assert_eq(
    value_at(json, "/features/4/def/point"),
    Some(@json.parse("{\"type\": \"construct_point\", \"feature\": 2}")),
  )
  assert_eq(
    value_at(json, "/features/5/axis"),
    Some(@json.parse("{\"type\": \"construction\", \"feature\": 1}")),
  )
  assert_eq(
    value_at(json, "/features/6/pattern/axis_feature"),
    Some(@json.parse("1")),
  )
}

///|
test "a sketch's links name construction features by id and origins by name" {
  let text =
    #|{"features": [
    #|{"id": 1, "name": "Spine", "type": "construction_axis"},
    #|{"id": 2, "name": "Pin", "type": "construction_point"},
    #|{"id": 3, "name": "Shelf", "type": "construction_plane"},
    #|{"id": 4, "name": "Rail", "type": "frame_member"},
    #|{"id": 5, "name": "Trace", "type": "sketch", "sketch": {"links": [{"source": {"type": "axis", "name": "Spine"}}, {"source": {"type": "axis", "name": "X"}}, {"source": {"type": "construction_point", "name": "Pin"}}, {"source": {"type": "plane", "name": "shelf"}}, {"source": {"type": "plane", "name": "XY"}}]}}
    #|], "next_id": 9}
  let json = stepped("construction-refs-by-id", text)
  assert_eq(
    value_at(json, "/features/4/sketch/links/0/source"),
    Some(@json.parse("{\"type\": \"construction_axis\", \"feature\": 1}")),
  )
  assert_eq(
    value_at(json, "/features/4/sketch/links/1/source"),
    Some(@json.parse("{\"type\": \"axis\", \"name\": \"X\"}")),
  )
  assert_eq(
    value_at(json, "/features/4/sketch/links/2/source"),
    Some(@json.parse("{\"type\": \"construction_point\", \"feature\": 2}")),
  )
  assert_eq(
    value_at(json, "/features/4/sketch/links/3/source"),
    Some(@json.parse("{\"type\": \"construction_plane\", \"feature\": 3}")),
  )
  assert_eq(
    value_at(json, "/features/4/sketch/links/4/source"),
    Some(@json.parse("{\"type\": \"plane\", \"name\": \"XY\"}")),
  )
}

///|
test "a suppressed construction doesn't take a name found elsewhere" {
  let text =
    #|{"features": [
    #|{"id": 1, "name": "Spine", "type": "construction_axis", "suppressed": true},
    #|{"id": 2, "name": "Spine", "type": "construction_axis"},
    #|{"id": 3, "name": "Pin", "type": "construction_point", "suppressed": true},
    #|{"id": 4, "name": "Turn", "type": "revolve", "axis": {"type": "construction", "name": "Spine"}},
    #|{"id": 5, "name": "Brace", "type": "construction_axis", "def": {"a": {"type": "construct_point", "name": "Pin"}}}
    #|], "next_id": 9}
  let json = stepped("construction-refs-by-id", text)
  assert_eq(
    value_at(json, "/features/3/axis"),
    Some(@json.parse("{\"type\": \"construction\", \"feature\": 2}")),
  )
  assert_eq(
    value_at(json, "/features/4/def/a"),
    Some(@json.parse("{\"type\": \"construct_point\", \"feature\": 3}")),
  )
}

///|
test "a thread's form and designation read as its series" {
  let text =
    #|{"features": [
    #|{"type": "thread", "face": [5, 0, 5]},
    #|{"type": "thread", "designation": "M10"},
    #|{"type": "thread", "designation": "M10x1"},
    #|{"type": "thread", "designation": "Tr20x4"},
    #|{"type": "thread", "designation": "1/4-20 UNC"},
    #|{"type": "thread", "form": "unified", "designation": "1/4-20 UNC-2A"},
    #|{"type": "thread", "form": "unified"},
    #|{"type": "thread", "form": "trapezoidal", "designation": "M10"},
    #|{"type": "thread", "form": "bspt", "designation": "Rc 1/2"},
    #|{"type": "thread", "form": "rp"},
    #|{"type": "thread", "form": "npt", "designation": "1/2-14 NPT"},
    #|{"type": "hole", "thread": "M8", "thread_class": "6H"}
    #|]}
  let json = stepped("thread-series", text)
  assert_true(value_at(json, "/features/0/series") is None)
  assert_true(value_at(json, "/features/1/series") is None)
  assert_eq(
    value_at(json, "/features/2/series"),
    Some(@json.parse("\"iso_metric_fine\"")),
  )
  assert_true(value_at(json, "/features/3/series") is None)
  assert_true(value_at(json, "/features/4/series") is None)
  assert_eq(value_at(json, "/features/5/series"), Some(@json.parse("\"unc\"")))
  assert_eq(value_at(json, "/features/6/series"), Some(@json.parse("\"unc\"")))
  assert_eq(
    value_at(json, "/features/7/series"),
    Some(@json.parse("\"trapezoidal\"")),
  )
  assert_eq(
    value_at(json, "/features/8/series"),
    Some(@json.parse("\"bspt_r\"")),
  )
  assert_eq(
    value_at(json, "/features/9/series"),
    Some(@json.parse("\"bspt_r\"")),
  )
  assert_eq(value_at(json, "/features/10/series"), Some(@json.parse("\"npt\"")))
  assert_true(value_at(json, "/features/11/series") is None)
  assert_true(value_at(json, "/features/0/form") is None)
  assert_true(value_at(json, "/features/1/form") is None)
  assert_true(value_at(json, "/features/2/form") is None)
  assert_true(value_at(json, "/features/3/form") is None)
  assert_true(value_at(json, "/features/4/form") is None)
  assert_true(value_at(json, "/features/5/form") is None)
  assert_true(value_at(json, "/features/6/form") is None)
  assert_true(value_at(json, "/features/7/form") is None)
  assert_true(value_at(json, "/features/8/form") is None)
  assert_true(value_at(json, "/features/9/form") is None)
  assert_true(value_at(json, "/features/10/form") is None)
  assert_true(value_at(json, "/features/11/form") is None)
  assert_eq(
    value_at(json, "/features/3/series_from_designation"),
    Some(@json.parse("true")),
  )
  assert_true(value_at(json, "/features/2/series_from_designation") is None)
}

///|
test "older names that are units now are listed" {
  let text =
    #|{"params": [{"name": "g"}, {"name": "width"}, {"name": "kg"}, {"name": "g"}], "text_params": [{"name": "ml", "text": "A"}, {"name": "tag", "text": "B"}],
    #|"features": [{"type": "box", "param_names": ["d1", "lb"]}, {"param_names": ["mm³", "m²", "ft³"]}, {"type": "sketch"}]}
  let json = stepped("mass-volume-and-area-units", text)
  assert_eq(
    value_at(json, "/unit_word_params"),
    Some(
      @json.parse(
        "[\"g\", \"kg\", \"lb\", \"ml\", \"mm³\", \"ft³\", \"m²\"]",
      ),
    ),
  )
}

///|
test "names that are no units stay unlisted" {
  let text =
    #|{"params": [{"name": "l"}, {"name": "L"}, {"name": "t"}, {"name": "m3"}, {"name": "cm2"}, {"name": "oz"}, {"name": "mm"}], "features": [{"param_names": ["G", "gram", "kg_", ""]}]}
  let json = stepped("mass-volume-and-area-units", text)
  assert_true(value_at(json, "/unit_word_params") is None)
}

///|
test "names listed before stay listed" {
  let text =
    #|{"params": [{"name": "kg"}], "unit_word_params": ["oz"]}
  let json = stepped("mass-volume-and-area-units", text)
  assert_eq(
    value_at(json, "/unit_word_params"),
    Some(@json.parse("[\"oz\", \"kg\"]")),
  )
}

///|
/// The marks a whole design gets, as its format says.
fn taken(format : UInt32, rest : String) -> Json raise {
  let json = @json.parse(
    "{\"format\":\"solidcraft/\{format}\",\"features\":[{\"id\":1,\"type\":\"hole\",\"position\":[0,0,0]},{\"id\":2,\"type\":\"fillet\",\"turn\":\"auto\"}]\{rest}}",
  )
  guard json is Object(root) else { fail("not a design") }
  take_format_steps(root, format)
  json
}

///|
test "a design takes the steps later than its format, in order" {
  let hole = "/features/0/mirror_outward"
  let turn = "/features/1/turn"
  let order = "/features/0/shell_piece_order"
  let at = (json, path) => value_at(json, path)
  let old = taken(13, "")
  assert_eq(at(old, hole), Some(true))
  assert_eq(at(old, turn), Some("swept"))
  assert_eq(at(old, order), Some(true))
  assert_eq(at(taken(14, ""), order), None)
  assert_eq(at(taken(77, ""), hole), Some(true))
  assert_eq(at(taken(78, ""), hole), None)
  assert_eq(at(taken(79, ""), turn), Some("swept"))
  assert_eq(at(taken(80, ""), turn), Some("auto"))
  assert_eq(at(taken(99, ""), turn), Some("auto"))
}

///|
test "a design saved while its format was made takes what it doesn't list" {
  let hole = "/features/0/mirror_outward"
  let taken_at = (names : String) => {
    value_at(taken(78, ",\"format_pending\":[\{names}]"), hole)
  }
  assert_eq(taken_at("\"hole-keeps-explicit-direction\""), None)
  assert_eq(taken_at(""), Some(true))
  assert_eq(taken_at("\"extrude-exact-object-pick\", 7"), Some(true))
}

///|
test "steps leave what isn't whole as it is" {
  for step in format_steps {
    for
      text in [
        "{\"features\":7}", "{\"features\":[5,null,{\"type\":7},{\"type\":[\"hole\"]}]}",
        "{\"params\":\"g\"}", "{\"params\":[5,null,{\"name\":7}]}", "{\"sheet\":[1]}",
        "{\"sheet\":{\"rules\":7}}",
      ] {
      guard @json.parse(text) is Object(root) else { fail("not an object") }
      (step.run)(root, 1) catch {
        _ => ()
      }
    }
  }
}

///|
/// `from format 3's joints were flipped on the way up` of `format.rs`, and `v13_to_v14`'s snaps.
test "joints mate unless flipped, and their faces' old names find nothing" {
  let text =
    #|{"features": [], "assembly": {
    #|  "joints": [
    #|    {"a": {"occurrence": 1, "snap": {"type": "face_center", "face": "F1:+x"}},
    #|     "b": {"occurrence": 2, "snap": {"type": "circle_center", "face": ""}},
    #|     "limit": {"to": {"type": "face", "at": [1, 2, 3], "name": "F1:top"}}},
    #|    {"flip": true, "a": {"occurrence": 1, "snap": {"type": "point", "face": "F1:+x"}}}],
    #|  "origins": [{"origin": {"snap": {"type": "circle_center", "face": "F2:side"}}}]}}
  let taken = (format : UInt32) => {
    let json = @json.parse(text)
    guard json is Object(root) else { fail("no object") }
    take_format_steps(root, format)
    json
  }
  let old = taken(3)
  assert_true(value_at(old, "/assembly/joints/0/flip") is Some(True))
  assert_true(value_at(old, "/assembly/joints/1/flip") is Some(False))
  let old = taken(4)
  assert_true(value_at(old, "/assembly/joints/0/flip") is None)
  assert_true(
    value_at(old, "/assembly/joints/0/a/snap/face") is Some(String("?F1:+x")),
  )
  assert_true(
    value_at(old, "/assembly/joints/0/b/snap/face") is Some(String("")),
  )
  assert_true(
    value_at(old, "/assembly/joints/0/limit/to/name") is Some(String("?F1:top")),
  )
  assert_true(
    value_at(old, "/assembly/joints/1/a/snap/face") is Some(String("F1:+x")),
  )
  assert_true(
    value_at(old, "/assembly/origins/0/origin/snap/face")
    is Some(String("?F2:side")),
  )
  let new = taken(14)
  assert_true(
    value_at(new, "/assembly/joints/0/a/snap/face") is Some(String("F1:+x")),
  )
}

///|
/// `a_joint_names_its_construction_axis_by_id`, `a_joint_side_finds_its_axis_in_its_own_component`
/// and `a_name_that_finds_nothing_gets_a_new_id_and_keeps_its_name`.
test "a joint's construction axis is that of its part's component" {
  let out = stepped(
    "construction-refs-by-id",
    (
      #|{"next_id": 9, "features": [
      #|  {"id": 1, "name": "Spine", "type": "construction_axis", "component": 1},
      #|  {"id": 2, "name": "Spine", "type": "construction_axis", "component": 2}],
      #| "occurrences": [{"id": 10, "component": 1}, {"id": 20, "component": 2}, {"id": 30, "component": 3}],
      #| "assembly": {"joints": [{
      #|   "a": {"occurrence": 20, "snap": {"type": "axis", "axis": "Spine"}},
      #|   "b": {"occurrence": 10, "snap": {"type": "axis", "axis": {"type": "construction", "name": "Spine"}}},
      #|   "c": {"occurrence": 30, "inside": [20], "snap": {"type": "axis", "axis": "Spine"}},
      #|   "d": {"occurrence": 0, "snap": {"type": "axis", "axis": "Spine"}},
      #|   "e": {"occurrence": 20, "snap": {"type": "axis", "axis": "z"}}}]}}
    ),
  )
  let at = (path : String) => value_at(out, path).unwrap_or(Json::null())
  let axis = side => at("/assembly/joints/0/\{side}/snap/axis")
  json_inspect(axis("a"), content={ "type": "construction", "feature": 2 })
  json_inspect(axis("b"), content={ "type": "construction", "feature": 1 })
  json_inspect(axis("c"), content={ "type": "construction", "feature": 2 })
  json_inspect(axis("d"), content={ "type": "construction", "feature": 9 })
  json_inspect(axis("e"), content="z")
  json_inspect(at("/deleted_feature_names"), content={ "9": "Spine" })
  json_inspect(at("/next_id"), content=10)
}

///|
/// `rename_unit_word_params`: `2 g` was twice the parameter, not 2 grams.
test "parameters named after what are units now get other names" {
  let text =
    #|{"format": "solidcraft/69", "name": "D", "units": "mm", "next_id": 3,
    #|  "params": [{"name": "g", "expr": "4", "unit": "mm"}, {"name": "w", "expr": "2 g + 1", "unit": "mm"}],
    #|  "features": [{"id": 1, "name": "Box1", "type": "box", "suppressed": false, "corner": ["0", "0", "0"], "operation": "new_body", "length": "3 g", "width": "w", "height": "g * 2",
    #|    "param_names": ["d1", "lb", "d3"], "body_names": ["Body1"]}]}
  let old = Design::open(@utf8.encode(text))
  assert_eq(old.table().values.get("g_param").map(x => x.v), Some(4.0))
  assert_eq(old.table().values.get("w").map(x => x.v), Some(9.0))
  assert_eq(old.table().values.get("lb_param").map(x => x.v), Some(9.0))
  assert_true(old.table().param("g") is None)
  assert_eq(
    old.table().comment_of("g_param"),
    "renamed from `g`, which is now a unit",
  )
  let saved = @utf8.decode(old.save())
  assert_true(saved.contains("\"length\": \"3 g_param\""))
  assert_true(saved.contains("solidcraft/69"))
  // saved so, it opens the same
  assert_eq(
    Design::open(old.save()).table().values.get("w").map(x => x.v),
    Some(9.0),
  )
  // since format 70 it is what it says
  let now = Design::open(
    @utf8.encode(text.replace(old="solidcraft/69", new="solidcraft/70")),
  )
  assert_true(now.table().values.get("g_param") is None)
}

///|
/// `place_unplaced_components`, for designs of any format.
test "a component without an occurrence gets one where it was made" {
  let text =
    #|{"next_id": 4, "features": [], "components": [
    #|  {"id": 1, "name": "A", "parent": 0}, {"id": 2, "name": "B", "parent": 1},
    #|  {"id": 7, "name": "A", "parent": 0}],
    #| "occurrences": [{"id": 5, "component": 1, "parent": 0, "name": "A:1"}]}
  let json = @json.parse(text)
  guard json is Object(root) else { fail("no object") }
  place_unplaced(root)
  let at = (path : String) => value_at(json, path).unwrap_or(Json::null())
  json_inspect(at("/occurrences/1/component"), content=2)
  json_inspect(at("/occurrences/1/parent"), content=1)
  json_inspect(at("/occurrences/1/name"), content="B:1")
  json_inspect(at("/occurrences/1/id"), content=8)
  // the free number after the one there is
  json_inspect(at("/occurrences/2/name"), content="A:2")
  json_inspect(at("/next_id"), content=10)
  let looped =
    #|{"components": [{"id": 1, "name": "A", "parent": 2}, {"id": 2, "name": "B", "parent": 1}]}
  guard @json.parse(looped) is Object(root) else { fail("no object") }
  let refused = try place_unplaced(root) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
}
