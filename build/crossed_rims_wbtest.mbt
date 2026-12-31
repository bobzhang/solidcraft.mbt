// A sketch that takes over a piece of a rim whose vertex SolidCraft may leave elsewhere, and what a
// step that fails half way leaves of it.

///|
/// A cylinder, a box flush with half its top that takes nothing, a notch in its rim, and `more`.
fn notched_can(more : String) -> Model raise {
  let steps =
    #|{"id":1,"name":"C","type":"cylinder","base":[0,0,0],"axis":[0,0,1],"radius":"5","height":"10","operation":"new_body","body_names":["Can"]},{"id":2,"name":"B","type":"box","corner":[1,-10,10],"length":"10","width":"20","height":"5","operation":"cut","targets":["Can"]},{"id":3,"name":"N","type":"box","corner":[-6,-1,8],"length":"3","width":"2","height":"4","operation":"cut","targets":["Can"]}
  Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"params\":[{\"name\":\"w\",\"expr\":\"3 mm\",\"unit\":\"mm\"}],\"features\":[\{steps}\{more}],\"next_id\":20}",
    ),
  )
}

///|
test "a sketch that takes over a piece of a rim says where it may end otherwise" {
  let base = notched_can("")
  guard! base.own_bodies() is [can]
  guard! EdgeTable::of(can.shape) is Some(table)
  let pieces = []
  for i, edge in table.brep.edges {
    guard edge.curve is Circle(radius~, ..) &&
      edge.vertices.0 != edge.vertices.1 else {
      continue
    }
    let m = table.middle(i)
    guard (m.z - 10.0).abs() < 1.0e-6 && (radius - 5.0).abs() < 1.0e-6 else {
      continue
    }
    let a = table.brep.vertices[edge.vertices.0].point
    let b = table.brep.vertices[edge.vertices.1].point
    let model = notched_can(
      ",{\"id\":4,\"name\":\"S\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,10],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[0,0],\"fixed\":true,\"link\":\"k1\"},{\"id\":\"p2\",\"pos\":[\{a.x},\{a.y}],\"fixed\":true,\"link\":\"k1\"},{\"id\":\"p3\",\"pos\":[\{b.x},\{b.y}],\"fixed\":true,\"link\":\"k1\"}],\"curves\":[{\"id\":\"c1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3,\"construction\":false,\"link\":\"k1\"}],\"links\":[{\"id\":\"k1\",\"kind\":\"project\",\"edge_name\":\"\{table.names[i]}\",\"source\":{\"type\":\"edge\",\"body\":\"Can\",\"at\":[\{m.x},\{m.y},\{m.z}]}}]}}",
    )
    let step = model.features()[3]
    pieces.push((table.names[i], step.reason(), step.notes))
  }
  assert_true(
    pieces ==
    [
      ("F1:side|F1:top~1", None, [OTHER_POINT]),
      ("F1:side|F1:top~2", None, [OTHER_POINT]),
      ("F1:side|F1:top~3", None, [OTHER_POINT]),
    ],
  )
}

///|
/// A cylinder, a box flush with half its top, the two combined, and a plane on the rim.
fn combined_before_plane(operation : String) -> Model raise {
  let features =
    #|{"id":1,"name":"C","type":"cylinder","base":[0,0,0],"axis":[0,0,1],"radius":"5","height":"10","operation":"new_body","body_names":["Can"]},{"id":2,"name":"B","type":"box","corner":[1,-10,10],"length":"10","width":"20","height":"h","operation":"new_body","body_names":["Box"]},{"id":3,"name":"M","type":"combine","target":"Can","tools":["Box"],"operation":"OPERATION","keep_tools":true},{"id":4,"name":"P","type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-5,0,10]},"t":"0.3"}}
  Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"params\":[{\"name\":\"h\",\"expr\":\"5 mm\",\"unit\":\"mm\"}],\"features\":[\{features.replace(old="OPERATION", new=operation)}],\"next_id\":20}",
    ),
  )
}

///|
test "a step that fails half way leaves no rim for the next, nor does a change and back" {
  for
    operation, says in {
      "cut": (None, [OTHER_POINT]),
      "intersect": (
        Some(
          "the intersection is empty: nothing of `Can` would remain; check that the tool bodies overlap the body",
        ),
        [],
      ),
    } {
    let model = combined_before_plane(operation)
    for h in ["5", "6", "5"] {
      ignore(model.set_parameter("h", h))
      let steps = model.features()
      assert_true(steps[2].reason() == says.0)
      assert_true(steps[3].reason() is None && steps[3].notes == says.1)
    }
  }
}

///|
test "a flat hole and a counterbore that end flush with a rim beside them" {
  let base =
    #|{"id":1,"name":"Pl","type":"box","corner":[-6,-10,0],"length":"30","width":"20","height":"2","operation":"new_body","body_names":["P"]},{"id":2,"name":"C","type":"cylinder","base":[0,0,1],"axis":[0,0,1],"radius":"5","height":"9","operation":"join"},{"id":3,"name":"B","type":"box","corner":[6,-10,1],"length":"14","width":"20","height":"19","operation":"join"}
  let plane =
    #|{"id":9,"name":"Q","type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-5,0,10]},"t":"0.3"}}
  let list : Array[String] = [
    (
      #|{"id":4,"name":"H","type":"hole","position":[8,0,20],"direction":[0,0,-1],"diameter":"8","hole":{"type":"simple"},"depth":"10"}
    ),
    (
      #|{"id":4,"name":"H","type":"hole","position":[8,0,20],"direction":[0,0,-1],"diameter":"2","hole":{"type":"counterbore","cb_diameter":"8","cb_depth":"10"},"depth":"16"}
    ),
  ]
  for one in list {
    let model = Model::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"params\":[],\"features\":[\{base},\{one},\{plane}],\"next_id\":20}",
      ),
    )
    let steps = model.features()
    assert_true(steps.all(f => f.reason() is None))
    assert_true(steps[4].notes == [OTHER_POINT])
  }
}
