///|
/// A plate: a sketch, what is made from it and by it, and a step of its own.
let steps : String =
  #|{
  #|  "format": "solidcraft/99", "name": "Steps", "units": "mm", "next_id": 9, "marker": 4,
  #|  "params": [
  #|    {"name": "width", "expr": "40", "unit": "mm"},
  #|    {"name": "d1", "expr": "width / 2", "unit": "mm", "model": true},
  #|    {"name": "d2", "expr": "d1 + 1", "unit": "mm", "model": true},
  #|    {"name": "d9", "expr": "3", "unit": "mm", "model": true}
  #|  ],
  #|  "param_comments": {"d3": "how high", "d4": "kept"}, "favorites": ["d3", "d4", "width"],
  #|  "materials": {"Body1": "steel", "Body2": "brass"},
  #|  "timeline_groups": [{"id": 8, "name": "All", "features": [1, 2, 3, 4]}],
  #|  "features": [
  #|    {"id": 1, "name": "Sketch1", "type": "sketch", "plane": {"type": "origin", "name": "XY"}, "sketch": {
  #|      "points": [{"id": "origin", "x": 0.0, "y": 0.0, "fixed": true}, {"id": "p1", "x": 21.0, "y": 0.0}],
  #|      "curves": [{"id": "c1", "type": "line", "a": "origin", "b": "p1"}],
  #|      "constraints": [{"id": "k1", "type": "length", "l": "c1", "value": 21.0, "param": "d2"}]}, "suppressed": false},
  #|    {"id": 2, "name": "Extrude1", "type": "extrude", "sketch": 1, "distance": "5", "param_names": ["d3"], "body_names": ["Body1"]},
  #|    {"id": 3, "name": "Hole1", "type": "hole", "points": {"sketch": 1, "ids": ["p1"]}, "diameter": "d9", "param_names": ["d5"]},
  #|    {"id": 4, "name": "Box1", "type": "box", "length": "1", "param_names": ["d4"], "body_names": ["Body2"]}
  #|  ]
  #|}

///|
fn json_of(design : @design.Design) -> Map[String, Json] raise {
  guard @json.parse(@utf8.decode(design.save())) is Object(fields) else {
    fail("no object")
  }
  fields
}

///|
fn count(design : @design.Design) -> Int32 raise {
  guard json_of(design)["features"] is Array(features) else {
    fail("no features")
  }
  features.length()
}

///|
test "a deleted sketch takes what is made from it, and only that" {
  let design = opened(steps)
  assert_eq(design.delete_feature(1), [1, 2, 3])
  let now = json_of(design)
  json_inspect(now["features"], content=[
    {
      "id": 4,
      "name": "Box1",
      "type": "box",
      "length": "1",
      "param_names": ["d4"],
      "body_names": ["Body2"],
    },
  ])
  // d2 went with its dimension, d1 with d2, d9 with the hole.
  json_inspect(now["params"], content=[
    { "name": "width", "expr": "40", "unit": "mm" },
  ])
  json_inspect(now["param_comments"], content={ "d4": "kept" })
  json_inspect(now["favorites"], content=["d4", "width"])
  json_inspect(now["materials"], content={ "Body2": "brass" })
  json_inspect(now["marker"], content=1)
  json_inspect(now["deleted_feature_names"], content={
    "1": "Sketch1",
    "2": "Extrude1",
    "3": "Hole1",
  })
  json_inspect(now["timeline_groups"], content=[
    { "id": 8, "name": "All", "features": [4] },
  ])
  assert_eq(design.sketches.length(), 0)
}

///|
test "steps deleted one by one from any place leave a whole file" {
  for
    order in ([[4, 3, 2, 1], [2, 4, 3, 1], [3, 2, 1, 4]] : Array[Array[UInt64]]) {
    let design = opened(steps)
    for id in order {
      let before = count(design)
      assert_eq(design.delete_feature(id), [id])
      assert_eq(count(design), before - 1)
    }
    json_inspect(json_of(design)["features"], content=[])
  }
}

///|
test "a feature is suppressed and taken back" {
  let design = opened(steps)
  design.suppress_feature(2, true)
  design.suppress_feature(1, true)
  assert_true(design.sketches[0].suppressed)
  guard json_of(design)["features"] is Array([_, Object(extrude), ..]) else {
    fail("no features")
  }
  assert_eq(extrude.get("suppressed"), Some(true))
  design.suppress_feature(1, false)
  assert_false(design.sketches[0].suppressed)
}

///|
test "a feature is renamed, but not to a name that is taken" {
  let design = opened(steps)
  design.rename_feature(1, "  Outline ")
  assert_eq(design.sketches[0].name, "Outline")
  let refused = (id : UInt64, name : String) => {
    try {
      design.rename_feature(id, name)
      ""
    } catch {
      e => e.to_string()
    }
  }
  assert_true(refused(4, "Hole1").contains("another feature is called `Hole1`"))
  assert_true(refused(4, " ").contains("1…128"))
  assert_true(refused(77, "x").contains("unknown feature 77"))
  assert_eq(refused(4, "outline"), "")
}

///|
test "what takes more with it is not deleted" {
  let refused = (text : String, id : UInt64) => {
    let design = opened(text)
    let before = design.save()
    let said = try {
      design.delete_feature(id) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
    assert_eq(design.save(), before)
    said
  }
  assert_true(
    refused(
      steps.replace(old="\"type\": \"box\"", new="\"type\": \"import\""),
      4,
    ).contains("`import` can't be deleted here yet"),
  )
  assert_true(refused(steps, 12).contains("unknown feature 12"))
}

///|
/// `remove_configuration_bodies` of the original, and as 0.70.0 leaves the column that suppresses
/// a deleted feature.
test "the configurations of a deleted feature and its body go with it" {
  let design = opened(
    steps.replace(
      old="\"units\": \"mm\", \"next_id\"",
      new="\"units\": \"mm\", \"configs\": {\"columns\": [{\"material\": \"Body2\"}, {\"suppress\": 4}, {\"suppress\": 2}], \"rows\": [{\"id\": 7, \"name\": \"A\", \"cells\": [\"brass\", \"true\", \"false\"]}]}, \"next_id\"",
    ),
  )
  design.delete_feature(4) |> ignore
  json_inspect(json_of(design)["configs"], content={
    "columns": [{ "suppress": 2 }],
    "rows": [{ "id": 7, "name": "A", "cells": ["false"] }],
  })
}

///|
/// `pin_body_names_pass` of the original: a number a body had is not used again while a body is
/// named, and the count starts again after the last.
test "the number of a deleted body is not used again" {
  let design = opened(steps)
  let cube : @design.NewFeature = {
    kind: "box",
    title: "Box",
    fields: { "length": "1" },
    inputs: 1,
    bodies: 1,
  }
  design.delete_feature(4) |> ignore
  json_inspect(json_of(design)["reserved_body_names"], content=["Body2"])
  let id = design.add_feature(cube)
  guard json_of(design)["features"] is Array([.., Object(made)]) else {
    fail("no features")
  }
  json_inspect(made["body_names"], content=["Body3"])
  design.delete_feature(id) |> ignore
  json_inspect(json_of(design)["reserved_body_names"], content=[
    "Body2", "Body3",
  ])
  // Without a named body the list goes.
  design.delete_feature(2) |> ignore
  assert_true(json_of(design).get("reserved_body_names") is None)
}

///|
/// A flange goes alone, or with the sketch of its outline when nothing else is made from that; and
/// it goes with the sketch.
test "a flange is deleted" {
  let flange = (id : Int32, profile : String) => {
    "{\"id\": \{id}, \"name\": \"Flange\{id}\", \"type\": \"sheet_flange\", \"suppressed\": false, \"edges\": [[10, 3, 2]], \"height\": \"20\"\{profile}}"
  }
  let sketch = (id : Int32) => {
    "{\"id\": \{id}, \"name\": \"Sketch\{id}\", \"type\": \"sketch\", \"suppressed\": false, \"plane\": {\"type\": \"origin\", \"name\": \"XY\"}, \"sketch\": {\"points\": [], \"curves\": [], \"constraints\": [], \"counters\": {}}}"
  }
  let design = (features : Array[String]) => {
    opened(
      "{\"format\": \"solidcraft/99\", \"name\": \"c\", \"units\": \"mm\", \"next_id\": 20, \"features\": [\{features.join(", ")}]}",
    )
  }
  let left = (d : @design.Design) => d.history().order
  let alone = design([sketch(1), flange(2, "")])
  assert_eq(alone.delete_feature(2), [2])
  assert_eq(left(alone), [1])
  let shaped = design([sketch(1), sketch(3), flange(4, ", \"profile\": 3")])
  assert_eq(shaped.delete_feature(4), [4, 3])
  assert_eq(left(shaped), [1])
  let with_sketch = design([sketch(3), flange(4, ", \"profile\": 3")])
  assert_eq(with_sketch.delete_feature(3), [3, 4])
  let twice = design([
    sketch(3),
    flange(4, ", \"profile\": 3"),
    flange(5, ", \"profile\": 3"),
  ])
  assert_eq(twice.delete_feature(4), [4])
  assert_eq(left(twice), [3, 5])
}
