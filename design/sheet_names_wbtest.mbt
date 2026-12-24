// The original's tests of the step to format 62 for names on sheets
// (`crates/doc/src/format/v62/sheet-edge-names.rs`, `sheet-face-names.rs`).

///|
/// The names of the edges, or of the faces, after the step `name`: of the features that have any.
fn named_now(name : String, key : String, text : String) -> Json raise {
  guard stepped(name, text) is Object({ "features": Array(features), .. }) else {
    fail("no features")
  }
  Json::array(
    features.filter_map(f => {
      guard f is Object(f) else { None }
      f.get(key)
    }),
  )
}

///|
test "a flange's and a hem's edges take the model's names" {
  assert_eq(
    named_now(
      "sheet-edge-names",
      "edge_names",
      (
        #|{"features": [
        #| {"id": 1, "type": "sketch", "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "l1.start", "pos": [0, 0]}, {"id": "l1.end", "pos": [100, 0]}, {"id": "l2.start", "pos": [100, 0]}, {"id": "l2.end", "pos": [100, 60]}, {"id": "l3.start", "pos": [100, 60]}, {"id": "l3.end", "pos": [0, 60]}, {"id": "l4.start", "pos": [0, 60]}, {"id": "l4.end", "pos": [0, 0]}, {"id": "l5.start", "pos": [0, 30]}, {"id": "l5.end", "pos": [100, 30]}], "curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 3, "b": 4, "construction": false}, {"id": "l3", "type": "line", "a": 5, "b": 6, "construction": false}, {"id": "l4", "type": "line", "a": 7, "b": 8, "construction": false}, {"id": "l5", "type": "line", "a": 9, "b": 10, "construction": true}]}},
        #| {"id": 2, "type": "sheet_base", "sketch": 1, "profiles": {"type": "all"}},
        #| {"id": 3, "type": "sheet_flange", "edges": [[50, 0, 1], [100, 30, 0]], "edge_names": ["base:l1:top", "base:l2:bottom"]},
        #| {"id": 4, "type": "sheet_hem", "edges": [[50, 1, 20], [100, 0, 10], [100, 60, 10]], "edge_names": ["F3.0:far:top", "F3.1:side0:bottom", "F3.1:side1:top"]},
        #| {"id": 5, "type": "sheet_flange", "edges": [[50, -3, 15]], "edge_names": ["F4.0:far:bottom"]},
        #| {"id": 6, "type": "sheet_flange", "edges": [{"point": [0, 30, 1], "segments": [{"from": 0, "to": 0.5}, {"from": 0.5, "to": 1, "height": "5"}]}, [50, 60, 1]], "edge_names": ["base:l4:top", "base:l3:top"]},
        #| {"id": 7, "type": "sheet_hem", "edges": [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0]], "edge_names": ["F6.1:far:top", "F6.0:far:top", "F3.0:bend:top", "F9.0:far:top", "base:l5:top", "base:l9:top", "", "F2.0:far:top"]},
        #| {"id": 8, "type": "fillet", "edge_names": ["base:l1:top"]},
        #| {"id": 9, "type": "sheet_flange", "edges": [[50, 0, 0]], "edge_names": ["base:l1:bottom"]}
        #|]}
      ),
    ),
    [
      ["F2:side:l1|F2:top", "F2:bottom|F2:side:l2"],
      [
        "F3:far:F2:side:l1|F3:top:F2:side:l1", "F3:bottom:F2:side:l2|F3:end1:F2:side:l2",
        "F3:end0:F2:side:l2|F3:top:F2:side:l2",
      ],
      ["F4:bottom:F3:far:F2:side:l1|F4:far:F3:far:F2:side:l1"],
      ["F2:side:l4|F2:top", "F2:side:l3|F2:top"],
      [
        "F6.1:far:top", "F6.0:far:top", "F3.0:bend:top", "F9.0:far:top", "base:l5:top",
        "base:l9:top", "", "F2.0:far:top",
      ],
      ["base:l1:top"],
      ["F2:bottom|F2:side:l1"],
    ],
  )
}

///|
test "edges on a sheet the design does not say, or along a notch, are left" {
  assert_eq(
    named_now(
      "sheet-edge-names",
      "edge_names",
      (
        #|{"features": [
        #| {"id": 1, "type": "sketch", "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "l1.start", "pos": [0, 0]}, {"id": "l1.end", "pos": [100, 0]}, {"id": "l2.start", "pos": [100, 0]}, {"id": "l2.end", "pos": [100, 60]}, {"id": "l3.start", "pos": [100, 60]}, {"id": "l3.end", "pos": [0, 60]}, {"id": "l4.start", "pos": [0, 60]}, {"id": "l4.end", "pos": [0, 0]}], "curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 3, "b": 4, "construction": false}, {"id": "l3", "type": "line", "a": 5, "b": 6, "construction": false}, {"id": "l4", "type": "line", "a": 7, "b": 8, "construction": false}]}},
        #| {"id": 2, "type": "sheet_base", "sketch": 1, "profiles": {"type": "all"}, "body_names": ["Plate"]},
        #| {"id": 3, "type": "sketch", "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "l1.start", "pos": [0, 0]}, {"id": "l1.end", "pos": [100, 0]}, {"id": "l2.start", "pos": [100, 0]}, {"id": "l2.end", "pos": [100, 60]}, {"id": "l3.start", "pos": [100, 60]}, {"id": "l3.end", "pos": [0, 60]}, {"id": "l4.start", "pos": [0, 60]}, {"id": "l4.end", "pos": [0, 0]}], "curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 3, "b": 4, "construction": false}, {"id": "l3", "type": "line", "a": 5, "b": 6, "construction": false}, {"id": "l4", "type": "line", "a": 7, "b": 8, "construction": false}]}},
        #| {"id": 4, "type": "sheet_base", "sketch": 3, "profiles": {"type": "all"}},
        #| {"id": 5, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["base:l1:top"], "body": "Plate"},
        #| {"id": 6, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["base:l1:top"]},
        #| {"id": 7, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["base:l1:top"], "body": "Body2"},
        #| {"id": 8, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["F5.0:far:top"], "body": "Plate"}
        #|]}
      ),
    ),
    [
      ["F2:side:l1|F2:top"],
      ["base:l1:top"],
      ["base:l1:top"],
      ["F5:far:F2:side:l1|F5:top:F2:side:l1"],
    ],
  )
  assert_eq(
    named_now(
      "sheet-edge-names",
      "edge_names",
      (
        #|{"features": [
        #| {"id": 1, "type": "sketch", "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "l1.start", "pos": [0, 0]}, {"id": "l1.end", "pos": [100, 0]}, {"id": "l2.start", "pos": [100, 0]}, {"id": "l2.end", "pos": [100, 60]}, {"id": "l3.start", "pos": [100, 60]}, {"id": "l3.end", "pos": [0, 60]}, {"id": "l4.start", "pos": [0, 60]}, {"id": "l4.end", "pos": [0, 0]}], "curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 3, "b": 4, "construction": false}, {"id": "l3", "type": "line", "a": 5, "b": 6, "construction": false}, {"id": "l4", "type": "line", "a": 7, "b": 8, "construction": false}]}},
        #| {"id": 2, "type": "sheet_base", "sketch": 1, "profiles": {"type": "all"}, "body_names": ["Plate"]},
        #| {"id": 3, "type": "mirror", "bodies": ["Plate"]},
        #| {"id": 4, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["base:l1:top"]},
        #| {"id": 5, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["base:l1:top"], "body": "Plate"}
        #|]}
      ),
    ),
    [["base:l1:top"], ["F2:side:l1|F2:top"]],
  )
  assert_eq(
    named_now(
      "sheet-edge-names",
      "edge_names",
      (
        #|{"features": [
        #| {"id": 1, "type": "sketch", "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "l1.start", "pos": [0, 0]}, {"id": "l1.end", "pos": [100, 0]}, {"id": "l2.start", "pos": [100, 0]}, {"id": "l2.end", "pos": [100, 60]}, {"id": "l3.start", "pos": [100, 60]}, {"id": "l3.end", "pos": [0, 60]}, {"id": "l4.start", "pos": [0, 60]}, {"id": "l4.end", "pos": [0, 0]}], "curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 3, "b": 4, "construction": false}, {"id": "l3", "type": "line", "a": 5, "b": 6, "construction": false}, {"id": "l4", "type": "line", "a": 7, "b": 8, "construction": false}]}},
        #| {"id": 2, "type": "sheet_base", "sketch": 1, "profiles": {"type": "all"}, "body_names": ["Plate"]},
        #| {"id": 3, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["base:l1:top"]},
        #| {"id": 4, "type": "mirror", "bodies": ["Plate"], "body_names": ["Plate (2)"]},
        #| {"id": 5, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["base:l3:top"]},
        #| {"id": 6, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["F3.0:far:top"]}
        #|]}
      ),
    ),
    [["F2:side:l1|F2:top"], ["base:l3:top"], ["F3.0:far:top"]],
  )
  assert_eq(
    named_now(
      "sheet-edge-names",
      "edge_names",
      (
        #|{"features": [
        #| {"id": 1, "type": "sketch", "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "l1.start", "pos": [0, 0]}, {"id": "l1.end", "pos": [40, 0]}, {"id": "l2.start", "pos": [40, 0]}, {"id": "l2.end", "pos": [40, 20]}, {"id": "l3.start", "pos": [40, 20]}, {"id": "l3.end", "pos": [60, 20]}, {"id": "l4.start", "pos": [60, 20]}, {"id": "l4.end", "pos": [60, 0]}, {"id": "l5.start", "pos": [60, 0]}, {"id": "l5.end", "pos": [100, 0]}, {"id": "l6.start", "pos": [100, 0]}, {"id": "l6.end", "pos": [100, 60]}, {"id": "l7.start", "pos": [100, 60]}, {"id": "l7.end", "pos": [0, 60]}, {"id": "l8.start", "pos": [0, 60]}, {"id": "l8.end", "pos": [0, 0]}], "curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 3, "b": 4, "construction": false}, {"id": "l3", "type": "line", "a": 5, "b": 6, "construction": false}, {"id": "l4", "type": "line", "a": 7, "b": 8, "construction": false}, {"id": "l5", "type": "line", "a": 9, "b": 10, "construction": false}, {"id": "l6", "type": "line", "a": 11, "b": 12, "construction": false}, {"id": "l7", "type": "line", "a": 13, "b": 14, "construction": false}, {"id": "l8", "type": "line", "a": 15, "b": 16, "construction": false}]}},
        #| {"id": 2, "type": "sheet_base", "sketch": 1, "profiles": {"type": "all"}},
        #| {"id": 3, "type": "sheet_flange", "edges": [[80, 0, 1], [100, 30, 1], [50, 20, 1]], "edge_names": ["base:l1:top", "base:l6:top", "base:l3:top"]}
        #|]}
      ),
    ),
    [["base:l1:top", "F2:side:l6|F2:top", "F2:side:l3|F2:top"]],
  )
  assert_eq(
    named_now(
      "sheet-edge-names",
      "edge_names",
      (
        #|{"features": [
        #| {"id": 1, "type": "box", "body_names": ["Tray"]},
        #| {"id": 2, "type": "sheet_convert", "body": "Tray", "face": [50, 30, 0], "bends": [[50, 0, 0]], "edge_names": ["F1:-y|F1:-z"]},
        #| {"id": 3, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["F2.0:far:top"], "body": "Tray"},
        #| {"id": 4, "type": "sheet_flange", "edges": [[50, 0, 1]], "edge_names": ["F2.0:far:top"]}
        #|]}
      ),
    ),
    [["F1:-y|F1:-z"], ["F2.0:far:top"], ["F2.0:far:top"]],
  )
}

///|
test "the faces of a base flange's panel and a converted fixed face take the model's names" {
  let v = stepped(
    "sheet-face-names",
    (
      #|{"features": [
      #| {"id": 1, "type": "sketch", "plane": {"type": "origin", "name": "XY"}, "sketch": {"curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 2, "b": 3, "construction": true}, {"id": "a1", "type": "arc", "a": 3, "b": 1}]}},
      #| {"id": 2, "type": "sheet_base", "sketch": 1, "body_names": ["Plate"]},
      #| {"id": 3, "type": "sketch", "plane": {"type": "face", "plane": {}, "at": [0, 0, 0], "name": "sheet:Plate:base:top"}},
      #| {"id": 4, "type": "sketch", "plane": {"type": "offset", "base": {"type": "face", "plane": {}, "at": [0, 0, 0], "name": "sheet:Plate:base:bottom"}, "distance": "5"}},
      #| {"id": 5, "type": "hole", "face_names": ["sheet:Plate:base:rim.l1", "sheet:Plate:base:rim.l2", "sheet:Plate:base:rim.edge0", "sheet:Plate:F6.0:top", ""]},
      #| {"id": 6, "type": "sheet_flange", "edge_names": ["base:l1:top"]},
      #| {"id": 7, "type": "box", "body_names": ["Tray"]},
      #| {"id": 8, "type": "sheet_convert", "body": "Tray", "face": [50, 30, 0], "bends": [[50, 0, 0]], "face_names": ["F7:-z"]},
      #| {"id": 9, "name": "sheet:Plate:base:top", "type": "construction_plane", "plane": {"type": "face", "plane": {}, "at": [0, 0, 0], "name": "sheet:Tray:base:bottom"}},
      #| {"id": 10, "type": "sketch", "plane": {"type": "face", "plane": {}, "at": [0, 0, 0], "name": "sheet:Tray:base:top"}},
      #| {"id": 11, "type": "sheet_base", "sketch": 1, "body_names": ["Twice"]},
      #| {"id": 12, "type": "join", "body_names": ["Twice"]},
      #| {"id": 13, "type": "sheet_convert", "body": "Slab", "face": [0, 0, 1]},
      #| {"id": 14, "type": "sketch", "plane": {"type": "face", "plane": {}, "at": [0, 0, 0], "name": "sheet:Twice:base:top"}},
      #| {"id": 15, "type": "sketch", "plane": {"type": "face", "plane": {}, "at": [0, 0, 0], "name": "sheet:Slab:base:top"}}
      #|]}
    ),
  )
  let said = (path : String) => value_at(v, "/features/\{path}")
  assert_eq(said("2/plane/name"), Some("F2:top"))
  assert_eq(said("3/plane/base/name"), Some("F2:bottom"))
  assert_eq(
    said("4/face_names"),
    Some([
      "F2:side:l1", "sheet:Plate:base:rim.l2", "sheet:Plate:base:rim.edge0", "sheet:Plate:F6.0:top",
      "",
    ]),
  )
  assert_eq(said("5/edge_names"), Some(["base:l1:top"]))
  assert_eq(said("8/plane/name"), Some("F7:-z"))
  assert_eq(said("8/name"), Some("sheet:Plate:base:top"))
  assert_eq(said("9/plane/name"), Some("F8:bottom:F7:-z"))
  assert_eq(said("7/face_names"), Some(["F7:-z"]))
  assert_eq(said("13/plane/name"), Some("sheet:Twice:base:top"))
  assert_eq(said("14/plane/name"), Some("sheet:Slab:base:top"))
}

///|
/// The name of the plane of a sketch on the one sheet of an old design, made by `base`.
fn on_the_one_sheet(base : String, last : String) -> Json? raise {
  let v = stepped(
    "sheet-face-names",
    "{\"features\": [{\"id\": 1, \"type\": \"sketch\", \"sketch\": {\"curves\": [{\"id\": \"l1\", \"type\": \"line\", \"a\": 1, \"b\": 2}]}}, {\"id\": 2, \"type\": \"sheet_base\", \"sketch\": 1, \{base}}, {\"id\": 3, \"type\": \"box\", \"body_names\": [\"Block\"]}, {\"id\": 4, \"type\": \"sketch\", \"plane\": {\"type\": \"face\", \"at\": [0, 0, 2.5], \"name\": \"sheet:Body1:base:top\"}}, {\"id\": 5, \"type\": \"hole\", \"face_names\": [\"sheet:Body1:base:rim.l1\", \"sheet:Block:base:top\"]}, {\"id\": 6, \{last}}]}",
  )
  // A name another feature keeps is no sheet's.
  assert_eq(
    value_at(v, "/features/4/face_names/1"),
    Some("sheet:Block:base:top"),
  )
  value_at(v, "/features/3/plane/name")
}

///|
test "a design saved before bodies kept names takes its one base flange's names" {
  let picked = (fields : String) => "\"profiles\": {\{fields}}"
  let loop1 = picked("\"type\": \"curves\", \"loops\": [[\"l1\"]]")
  let extrude = "\"type\": \"extrude\""
  for
    base in [
      loop1,
      picked("\"type\": \"indices\", \"indices\": [0, 0]"),
      picked("\"type\": \"points\", \"points\": [[1, 1]]"),
    ] {
    assert_eq(on_the_one_sheet(base, extrude), Some("F2:top"))
  }
  for
    one in [
      (loop1, "\"type\": \"mirror\""),
      (loop1, "\"type\": \"sheet_base\", \"sketch\": 1"),
      ("\"body_names\": [\"Plate\"]", extrude),
      (picked("\"type\": \"curves\", \"loops\": [[\"l1\"], [\"l2\"]]"), extrude),
      (picked("\"type\": \"indices\", \"indices\": [0, 1]"), extrude),
      (picked("\"type\": \"points\", \"points\": [[1, 1], [9, 9]]"), extrude),
      (picked("\"type\": \"all\""), extrude),
    ] {
    assert_eq(on_the_one_sheet(one.0, one.1), Some("sheet:Body1:base:top"))
  }
}
