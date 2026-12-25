// Offset Face, Delete Face, Transform Face, Draft and Split Face in designs: volumes and faces
// worked out by hand, and that later steps find the faces they changed.

///|
fn face_step(
  id : Int32,
  kind : String,
  names : Array[String],
  points : Array[String],
  more : String,
) -> String {
  let names = names.map(n => "\"\{n}\"").join(",")
  let points = points.map(p => "[\{p}]").join(",")
  "{\"id\":\{id},\"name\":\"\{kind}\{id}\",\"type\":\"\{kind}\",\"face_names\":[\{names}],\"faces\":[\{points}]\{more}}"
}

///|
fn opened(steps : Array[String]) -> @build.Model raise {
  @build.Model::open(design(steps))
}

///|
/// The volume of `Body1` once step `last` is made.
fn after(steps : Array[String]) -> Double raise {
  let model = opened(steps)
  for i in 0..<steps.length() {
    if !steps[i].contains("\"type\":\"sketch\"") {
      made(model, i)
    }
  }
  volume(body(model, "Body1"))
}

///|
fn named(model : @build.Model, name : String) -> Int32 {
  model.bodies()[0].faces.filter(face => face.name == name).length()
}

///|
let block : String = box(1, "0,0,0", "10 20 30", "new_body")

///|
test "faces moved out and in, found again by later steps" {
  let out = face_step(
    2,
    "offset_face",
    ["F1:+z"],
    ["5,5,30"],
    ",\"distance\":\"2\"",
  )
  near(after([block, out]), 6400.0)
  // The face keeps its name: a step after it takes it, though its pick is where it was.
  let more = face_step(
    3,
    "offset_face",
    ["F1:+z"],
    ["5,5,30"],
    ",\"distance\":\"-5\"",
  )
  near(after([block, out, more]), 5400.0)
  let shell = face_step(
    3,
    "shell",
    ["F1:+z"],
    ["5,5,30"],
    ",\"thickness\":\"1\"",
  )
  near(after([block, out, shell]), 6400.0 - 8.0 * 18.0 * 31.0)
  // Without a name it is where it is picked.
  let bare = face_step(3, "offset_face", [], ["5,5,32"], ",\"distance\":\"1\"")
  near(after([block, out, bare]), 6600.0)
  // By nothing: the same body.
  let none = face_step(
    2,
    "offset_face",
    ["F1:+z"],
    ["5,5,30"],
    ",\"distance\":\"0\"",
  )
  near(after([block, none]), 6000.0)
}

///|
test "what a face edit can't take says so and changes nothing" {
  let lost = opened([
    block,
    face_step(2, "offset_face", ["F9:+z"], ["5,5,30"], ",\"distance\":\"2\""),
  ])
  assert_eq(
    reason(lost, 1),
    "offset_face2: the reference `F9:+z` no longer exists as it was picked; reselect it",
  )
  near(volume(body(lost, "Body1")), 6000.0)
  let empty = opened([
    block,
    face_step(2, "offset_face", [], [], ",\"distance\":\"2\""),
  ])
  assert_eq(reason(empty, 1), "no faces selected")
  let far = opened([block, face_step(2, "delete_face", [], ["5,5,90"], "")])
  assert_eq(reason(far, 1), "Delete Face: no face of Body1 at [5, 5, 90]")
  let nobody = opened([
    block,
    face_step(
      2,
      "offset_face",
      ["F1:+z"],
      ["5,5,30"],
      ",\"distance\":\"2\",\"body\":\"Lid\"",
    ),
  ])
  assert_eq(reason(nobody, 1), "unknown body `Lid`")
  for
    json in [
      ",\"distance\":\"2\",\"body\":7", ",\"distance\":\"1e400\"", ",\"distance\":\"0/0\"",
      "",
    ] {
    ignore(
      opened([block, face_step(2, "offset_face", ["F1:+z"], ["5,5,30"], json)]),
    )
  }
}

///|
test "a pocket deleted, and a face that lost its name found by its place" {
  let pocket = box(2, "2,2,20", "4 5 10", "cut")
  let walls = ["F2:+x", "F2:-x", "F2:+y", "F2:-y", "F2:-z"]
  let at = ["6,4,25", "2,4,25", "4,7,25", "4,2,25", "4,4,20"]
  near(after([block, pocket]), 5800.0)
  near(
    after([block, pocket, face_step(3, "delete_face", walls, at, "")]),
    6000.0,
  )
  let other = walls.map(n => n.replace(old="F2", new="F7"))
  let model = opened([block, pocket, face_step(3, "delete_face", other, at, "")])
  made(model, 2)
  near(volume(body(model, "Body1")), 6000.0)
  assert_true(
    model.features()[2].notes.any(n => {
      n.contains(
        "face `F7:+x` is no longer named so: the one face at [6, 4, 25] is used",
      )
    }),
  )
}

///|
test "a face split by a plane: each side has its name" {
  let half = face_step(
    2,
    "split_face",
    ["F1:+x", "F1:-x"],
    ["10,5,5", "0,5,5"],
    ",\{raised("10")}",
  )
  let model = opened([block, half])
  made(model, 1)
  near(volume(body(model, "Body1")), 6000.0)
  assert_eq(model.bodies()[0].faces.length(), 8)
  for name in ["F1:+x#[F2:split:+]", "F1:+x#[F2:split:-]", "F1:-x#[F2:split:+]"] {
    assert_eq(named(model, name), 1, msg=name)
  }
  // A step picks the upper half, wherever its pick says it was.
  let up = face_step(
    3,
    "offset_face",
    ["F1:+x#[F2:split:+]"],
    ["10,5,20"],
    ",\"distance\":\"1\"",
  )
  near(after([block, half, up]), 6400.0)
  // The whole face's name stands for both halves.
  let both = face_step(
    3,
    "offset_face",
    ["F1:+x"],
    ["10,5,5"],
    ",\"distance\":\"1\"",
  )
  near(after([block, half, both]), 6600.0)
  // A split of a split, and a pocket cut across it, leave the names good.
  let again = face_step(
    3,
    "split_face",
    ["F1:+x#[F2:split:+]"],
    ["10,5,20"],
    ",\"plane\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"YZ\"},\"distance\":\"0\"}",
  )
  let missed = opened([block, half, again])
  assert_true(
    missed.features()[2].notes.any(n => {
      n ==
      "the tool does not cross 1 of the 1 picked faces, left whole: at (10.000, 5.000, 20.000)"
    }) ||
    !(missed.features()[2].outcome is Made),
  )
  let pocket = box(4, "8,2,18", "2 5 4", "cut")
  let later = face_step(
    5,
    "offset_face",
    ["F1:+x#[F2:split:+]"],
    ["10,15,20"],
    ",\"distance\":\"1\"",
  )
  near(after([block, half, pocket, later]), 6000.0 - 40.0 + 400.0 - 20.0)
}

///|
test "faces split along drawn lines and circles" {
  let line = outline(2, "XY", [
    (4.0, -5.0),
    (4.0, 25.0),
    (60.0, 25.0),
    (60.0, -5.0),
  ])
  let split = face_step(3, "split_face", ["F1:+z"], ["5,5,30"], ",\"sketch\":2")
  let model = opened([block, line, split])
  made(model, 2)
  near(volume(body(model, "Body1")), 6000.0)
  let pieces = model.bodies()[0].faces.filter(face => {
    face.name.has_prefix("F1:+z#[F3:split:")
  })
  assert_eq(pieces.length(), 2)
  // On the left of the line, x from 0 to 4.
  let left = pieces.filter(p => p.name.contains("left:1"))
  assert_eq(left.length(), 1)
  let up = face_step(
    4,
    "offset_face",
    [left[0].name],
    ["2,5,30"],
    ",\"distance\":\"2\"",
  )
  near(after([block, line, split, up]), 6000.0 + 4.0 * 20.0 * 2.0)
  let none = opened([
    block,
    line,
    face_step(
      3,
      "split_face",
      ["F1:+z"],
      ["5,5,30"],
      ",\"sketch\":2,\"direction\":[0,0,0]",
    ),
  ])
  assert_eq(
    reason(none, 2),
    "Split Face: the direction is zero: give it a direction [x, y, z] that isn't [0, 0, 0]",
  )
}

///|
test "a face moved, turned and drafted" {
  let shift = (id : Int32, face : String, at : String, more : String) => {
    "{\"id\":\{id},\"name\":\"Move\{id}\",\"type\":\"transform_face\",\"body\":\"Body1\",\"face_names\":[\"\{face}\"],\"face\":[\{at}],\{more}}"
  }
  let up = shift(
    2, "F1:+z", "5,10,30", "\"translate\":[\"0\",\"0\",\"3\"],\"rotate_axis\":[0,0,1]",
  )
  near(after([block, up]), 6600.0)
  // About its middle a turn takes as much as it gives.
  let turn = shift(
    3, "F1:+z", "5,10,33", "\"translate\":[\"0\",\"0\",\"0\"],\"rotate_axis\":[1,0,0],\"angle\":\"10 deg\"",
  )
  near(after([block, up, turn]), 6600.0)
  let wrong = opened([
    block,
    shift(
      2, "F9:+z", "5,10,30", "\"translate\":[\"0\",\"0\",\"3\"],\"rotate_axis\":[0,0,1]",
    ),
  ])
  assert_eq(
    reason(wrong, 1),
    "Move2: the reference `F9:+z` no longer exists as it was picked; reselect it",
  )
  // One side leaning by atan(1/10) over 30: a prism of 3 × 30 / 2 × 20.
  let draft = face_step(
    2,
    "draft",
    ["F1:+x"],
    ["10,10,15"],
    ",\"angle\":\"atan(0.1)\",\"neutral\":{\"type\":\"origin\",\"name\":\"XY\"},\"pull\":[0,0,1]",
  )
  near(after([block, draft]), 6000.0 - 900.0)
  // The side it leaned is still found.
  let out = face_step(3, "delete_face", ["F1:+x"], ["10,10,15"], "")
  let gone = opened([block, draft, out])
  assert_true(!(gone.features()[2].outcome is Made))
  near(volume(body(gone, "Body1")), 5100.0)
}

///|
test "face edits repeat in a pattern" {
  let slab = box(1, "0,0,0", "40 10 5", "new_body")
  let peg = box(2, "2,2,5", "4 6 3", "join")
  let peg_row = row(3, "2")
  near(after([slab, peg, peg_row]), 2000.0 + 3.0 * 72.0)
  let up = face_step(
    4,
    "offset_face",
    ["F2:+z"],
    ["4,5,8"],
    ",\"distance\":\"2\"",
  )
  near(after([slab, peg, peg_row, up]), 2000.0 + 3.0 * 72.0 + 48.0)
  let same = row(5, "4")
  near(after([slab, peg, peg_row, up, same]), 2000.0 + 3.0 * 120.0)
}

///|
test "a round wall in two halves is one face" {
  // A slot of two bores and a box: the second bore's wall has a seam in it.
  let slab = box(1, "0,0,0", "60 40 20", "new_body")
  let slot = box(2, "20,14,8", "20 12 20", "cut")
  let bore = (id : Int32, x : Int32) => {
    "{\"id\":\{id},\"name\":\"Bore\{id}\",\"type\":\"cylinder\",\"base\":[\{x},20,8],\"axis\":[0,0,1],\"radius\":\"6\",\"height\":\"20\",\"operation\":\"cut\"}"
  }
  let base = [slab, slot, bore(3, 20), bore(4, 40)]
  let pi = 3.14159265358979323846
  let whole = 48000.0 - 2880.0 - 432.0 * pi
  near(after(base), whole)
  let walls = ["30,14,14", "30,26,14", "14,20,14", "46,20,14"]
  let named = ["F2:-y", "F2:+y", "F3:side", "F4:side"]
  // Each wall leans in by a tenth of its depth: 1.2 at the floor.
  let lean = ",\"angle\":\"atan(0.1)\",\"neutral\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"distance\":\"20\"},\"pull\":[0,0,1]"
  let pocket = 2880.0 - 240.0 * 1.2 + 12.0 * pi * (36.0 - 7.2 + 0.48)
  // The halves have names of their own, so the wall's isn't there: SolidCraft 0.70.0 says so too.
  let across = ",\{raised("14")}"
  for step in [
      face_step(5, "draft", named, walls, lean),
      face_step(5, "split_face", ["F4:side"], ["46,20,14"], across),
    ] {
    let lost = opened([..base, step])
    guard! lost.features()[4].reason() is Some(why)
    assert_true(
      why.has_suffix(
        "the reference `F4:side` no longer exists as it was picked; reselect it",
      ),
    )
  }
  near(
    after([..base, face_step(5, "draft", [], walls, lean)]),
    48000.0 - pocket,
  )
  // Split across, both halves are: each side is one face by its name.
  {
    let split = face_step(5, "split_face", [], ["46,20,14"], across)
    let model = opened([..base, split])
    made(model, 4)
    near(volume(body(model, "Body1")), whole)
    let wall = model.bodies()[0].faces.filter(face => {
      face.name.has_prefix("F4:side")
    })
    assert_true(wall.all(face => face.name.contains("F5:split:")))
    assert_true(!wall.any(face => face.name.contains("]#")))
    let again = face_step(
      6,
      "split_face",
      [],
      ["46,20,17"],
      ",\{raised("17")}",
    )
    near(after([..base, split, again]), whole)
    let missed = face_step(
      6,
      "split_face",
      [],
      ["46,20,17", "46,20,10"],
      ",\{raised("17")}",
    )
    assert_eq(opened([..base, split, missed]).features()[5].notes, [
      "the tool does not cross 1 of the 2 picked faces, left whole: at (46.000, 20.000, 10.000)",
    ])
  }
}

///|
test "a fillet rounds the edges of a face it picks" {
  // All four edges of the top of a box, once by the face and once one by one.
  let base = box(1, "0,0,0", "10 20 30", "new_body")
  let round = (picks : String) => {
    @build.Model::open(
      design([
        base,
        "{\"id\":2,\"name\":\"Fillet2\",\"type\":\"fillet\",\"radius\":\"1\",\"body\":\"Body1\",\"tangent_chain\":true,\{picks}}",
      ]),
    )
  }
  let by_face = round(
    "\"edges\":[],\"faces\":[[5,10,30]],\"face_names\":[\"F1:+z\"]",
  )
  made(by_face, 1)
  let by_edges = round(
    "\"edges\":[[5,0,30],[10,10,30],[5,20,30],[0,10,30]],\"edge_names\":[\"F1:+z|F1:-y\",\"F1:+x|F1:+z\",\"F1:+y|F1:+z\",\"F1:+z|F1:-x\"]",
  )
  made(by_edges, 1)
  assert_eq(volumes(by_face), volumes(by_edges))
  assert_eq(counts(body(by_face, "Body1")), counts(body(by_edges, "Body1")))
  assert_true(volumes(by_face)[0].1 < 6000.0)
  let gone = round(
    "\"edges\":[],\"faces\":[[5,10,30]],\"face_names\":[\"F1:nowhere\"]",
  )
  // as the app says it
  assert_eq(
    reason(gone, 1),
    "Fillet2: the reference `F1:nowhere` no longer exists as it was picked; reselect it",
  )
}
