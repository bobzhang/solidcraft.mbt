///|
fn boxed(id : Int32, corner : String, size : String) -> String {
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{corner}],\{size},\"operation\":\"new_body\",\"param_names\":[\"a\{id}\",\"b\{id}\",\"c\{id}\"]}"
}

///|
fn sizes(x : Int32, y : Int32, z : Int32) -> String {
  "\"length\":\"\{x}\",\"width\":\"\{y}\",\"height\":\"\{z}\""
}

///|
fn model(features : Array[String]) -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[],\"features\":[\{features.join(",")}]}",
      ),
    ),
  )
}

///|
/// Two boxes that meet, a round on the second, and the join of both.
fn joined() -> @build.Model raise {
  model([
    boxed(1, "\"0\",\"0\",\"0\"", sizes(30, 20, 10)),
    boxed(2, "\"20\",\"5\",\"5\"", sizes(30, 8, 20)),
    "{\"id\":7,\"name\":\"Fillet7\",\"type\":\"fillet\",\"edges\":[[50,5,15]],\"radius\":\"1\",\"body\":\"Body2\",\"edge_names\":[\"F2:+x|F2:-y\"],\"overflow\":\"keep_edges\",\"turn\":\"auto\",\"param_names\":[\"r7\"]}",
    "{\"id\":8,\"name\":\"Combine8\",\"type\":\"combine\",\"target\":\"Body1\",\"tools\":[\"Body2\"],\"operation\":\"join\"}",
    boxed(9, "\"0\",\"50\",\"0\"", sizes(5, 5, 5)),
  ])
}

///|
/// The steps in order, and each body with its box.
fn line(model : @build.Model) -> String {
  let steps = model
    .features()
    .map(f => {
      let bad = if f.outcome is Failed(_) { "!" } else { "" }
      f.name + bad
    })
  let bodies = model
    .own_bodies()
    .map(b => {
      let faces = b.shape.brep.map_or(0, brep => brep.faces.length())
      "\{b.name} \{faces}"
    })
  "\{steps.join(" ")}; \{bodies.join(", ")}"
}

///|
fn refused(change : () -> Unit raise @timeline.Refused) -> String {
  try {
    change()
    ""
  } catch {
    Refused(why) => why
  }
}

///|
/// Refused in SolidCraft's words (0.70.0) for the same design, which then stays as it was.
test "a move that breaks a feature is refused" {
  let m = joined()
  let before = m.design.save()
  inspect(
    refused(() => @timeline.reorder(m, 8, Position(1)) |> ignore),
    content="moving Combine8 to position 1 breaks Combine8 (unknown body `Body2`); if it uses a feature that would now come after it, move that feature earlier first",
  )
  inspect(
    refused(() => @timeline.reorder(m, 2, Position(4)) |> ignore),
    content="moving Box2 there breaks Fillet7 (unknown body `Body2`); Combine8 (unknown body `Body2`)",
  )
  assert_eq(m.design.save(), before)
  inspect(line(m), content="Box1 Box2 Fillet7 Combine8 Box9; Body1 13, Body3 6")
  // Unless that is wanted.
  let moved = @timeline.reorder(m, 8, Position(1), allow_errors=true)
  assert_eq(moved.broken.map(b => b.name), ["Combine8"])
}

///|
test "bodies keep their names wherever their features go" {
  let m = joined()
  @timeline.reorder(m, 9, Position(0)) |> ignore
  inspect(line(m), content="Box9 Box1 Box2 Fillet7 Combine8; Body3 6, Body1 13")
}

///|
/// `blend_across_join`: the edge is on the joined body then, and on the tool again before it.
test "a round goes across a join with its edge" {
  let m = joined()
  @timeline.reorder(m, 7, Position(3)) |> ignore
  inspect(line(m), content="Box1 Box2 Combine8 Fillet7 Box9; Body1 13, Body3 6")
  json_inspect(m.design.feature_fields(7)["body"], content="Body1")
  @timeline.reorder(m, 7, Position(2)) |> ignore
  json_inspect(m.design.feature_fields(7)["body"], content="Body2")
  inspect(line(m), content="Box1 Box2 Fillet7 Combine8 Box9; Body1 13, Body3 6")
}

///|
test "what goes with a feature" {
  let m = joined()
  let before = m.design.save()
  let found = @timeline.dependents(m, 2)
  assert_eq(found.deleted_with_it, [])
  assert_eq(found.would_fail, ["Fillet7", "Combine8"])
  assert_eq(m.design.save(), before)
}

///|
/// A sketch with two dimensions, one after a parameter and one after the other, and its extrude.
fn plate() -> @build.Model raise {
  let points = [(0, 0), (20, 0), (20, 10), (0, 10)]
    .mapi((i, p) => {
      "{\"id\":\"p\{i + 1}\",\"pos\":[\{p.0},\{p.1}],\"fixed\":false}"
    })
    .join(",")
  let lines = [(1, 2), (2, 3), (3, 4), (4, 1)]
    .mapi((i, l) => {
      "{\"id\":\"l\{i + 1}\",\"type\":\"line\",\"a\":\{l.0},\"b\":\{l.1},\"construction\":false}"
    })
    .join(",")
  let sketch = "{\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},\{points}],\"curves\":[\{lines}],\"constraints\":[{\"id\":\"c1\",\"type\":\"coincident\",\"p\":1,\"q\":0},{\"id\":\"c2\",\"type\":\"horizontal\",\"l\":0},{\"id\":\"c3\",\"type\":\"horizontal\",\"l\":2},{\"id\":\"c4\",\"type\":\"vertical\",\"l\":1},{\"id\":\"c5\",\"type\":\"vertical\",\"l\":3},{\"id\":\"c6\",\"type\":\"length\",\"l\":0,\"value\":20,\"param\":\"wide\"},{\"id\":\"c7\",\"type\":\"length\",\"l\":1,\"value\":10,\"param\":\"deep\"}],\"counters\":{\"c\":7,\"l\":4,\"p\":4}}"
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[{\"name\":\"w\",\"expr\":\"20\",\"unit\":\"mm\"},{\"name\":\"wide\",\"expr\":\"w\",\"unit\":\"mm\",\"model\":true},{\"name\":\"deep\",\"expr\":\"wide / 2\",\"unit\":\"mm\",\"model\":true}],\"features\":[{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":\{sketch}},{\"id\":2,\"name\":\"Extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"convention\":\"total_distance\",\"distance\":\"wide / 4\",\"direction\":\"positive\"},\"operation\":\"new_body\",\"body_names\":[\"Plate\"],\"param_names\":[\"h\"]}]}",
      ),
    ),
  )
}

///|
/// The names, the parameters and the plane are those SolidCraft gives the copies.
test "copies have parameters of their own" {
  let m = plate()
  let pasted = @timeline.paste(m, [1, 2], by=(0, 30, 5))
  assert_eq(pasted.map(p => p.name), ["Sketch1 (2)", "Extrude2 (2)"])
  assert_eq(pasted.map(p => p.id), [100, 101])
  inspect(
    line(m),
    content="Sketch1 Extrude2 Sketch1 (2) Extrude2 (2); Plate 6, Plate (2) 6",
  )
  let sketch = m.design.feature_fields(100)
  json_inspect(sketch["plane"], content={
    "type": "custom",
    "plane": { "origin": [0, 30, 5], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0] },
  })
  let extrude = m.design.feature_fields(101)
  json_inspect(extrude["sketch"], content=100)
  json_inspect(extrude["extent"], content={
    "convention": "total_distance",
    "distance": "d1 / 4",
    "direction": "positive",
  })
  json_inspect(extrude["param_names"], content=["d3"])
  let rows = m.design
    .parameters()
    .filter(p => p.name is ("d1" | "d2"))
    .map(p => "\{p.name} = \{p.expression}")
  assert_eq(rows, ["d1 = w", "d2 = d1 / 2"])
}

///|
test "copies go where the timeline is rolled to" {
  let m = joined()
  m.set_marker(1)
  let pasted = @timeline.paste(m, [1], by=(0, 100, 0))
  assert_eq(pasted.map(p => p.name), ["Box1 (2)"])
  assert_eq(m.marker(), 2)
  inspect(
    line(m),
    content="Box1 Box1 (2) Box2 Fillet7 Combine8 Box9; Body1 6, Body1 (2) 6",
  )
  m.set_marker(6)
  inspect(
    line(m),
    content="Box1 Box1 (2) Box2 Fillet7 Combine8 Box9; Body1 13, Body1 (2) 6, Body3 6",
  )
}

///|
/// A sketch on a face of `Box1`, held to that body, as 0.70.0 refuses to move it before the body.
test "a sketch stays after the body it lies on" {
  let sketch =
    #|{"id": 2, "name": "S2", "suppressed": false, "type": "sketch",
    #| "plane": {"type": "face", "plane": {"origin": [0, 0, 2], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]},
    #|  "at": [0, 0, 2], "name": "F1:top",
    #|  "anchor": {"target": {"body": "Body1", "origin_feature": 1, "name": "F1:top", "point": [0, 0, 2]},
    #|   "component": 0, "path": [], "author_path": [], "coordinates": [0, 0], "x_axis": [1, 0]}},
    #| "sketch": {"points": [{"id": "q0", "pos": [0, 0], "fixed": false}],
    #|  "curves": [{"id": "c0", "type": "circle", "c": 0, "r": 0.5, "construction": false}],
    #|  "constraints": [], "counters": {}}}
  let m = model([boxed(1, "\"0\",\"0\",\"0\"", sizes(2, 2, 2)), sketch])
  let before = m.design.save()
  inspect(
    refused(() => @timeline.reorder(m, 2, Position(0)) |> ignore),
    content="moving S2 to position 0 breaks S2 (unknown anchored body `Body1`); if it uses a feature that would now come after it, move that feature earlier first",
  )
  assert_eq(m.design.save(), before)
  assert_eq(@timeline.dependents(m, 1).would_fail, ["S2"])
}

///|
/// A sketch on a construction plane that failed before the move: 0.70.0 names the plane.
test "a sketch stays after the plane it is on" {
  let plane =
    #|{"id": 2, "name": "P2", "suppressed": false, "type": "construction_plane",
    #| "plane": {"type": "axis_point", "axis": {"type": "edge", "at": [50, 50, 50]},
    #|  "point": {"type": "point", "p": [5, 5, 5]}}}
  let sketch =
    #|{"id": 3, "name": "S3", "suppressed": false, "type": "sketch",
    #| "plane": {"type": "construction", "feature": 2},
    #| "sketch": {"points": [{"id": "q0", "pos": [0, 0], "fixed": false}],
    #|  "curves": [{"id": "c0", "type": "circle", "c": 0, "r": 0.5, "construction": false}],
    #|  "constraints": [], "counters": {}}}
  let m = model([
    boxed(1, "\"0\",\"0\",\"0\"", sizes(2, 2, 2)),
    plane,
    sketch,
  ])
  inspect(
    refused(() => @timeline.reorder(m, 3, Position(1)) |> ignore),
    content="moving S3 to position 1 would put a feature before one it uses: S3 uses P2, so it must come after it",
  )
}
