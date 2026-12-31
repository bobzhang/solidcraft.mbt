// The sides of a rest with a wall. New in this port: SolidCraft 0.70.0 counts them through both walls,
// this package began anew with the inner one up to version 21.

///|
/// Every side of the rest of step `maker`, and its edge with the top, found by a pick on it with the
/// name it has now and with those it may have had up to version 21.
fn sides_of_a_rest(text : String, maker : String, count : Int32) -> Unit raise {
  let model = Model::open(@utf8.encode(text))
  guard! model.run.bodies is [shown]
  guard! shown.shape.brep is Some(brep)
  let finder = FaceFinder::new(model.run, frame_of(0))
  let table = finder.table(0)
  let part = "\{maker}:rest:side:"
  let sides = table.faces
    .mapi((i, face) => (face.name, i))
    .filter(x => x.0.has_prefix(part))
  sides.sort_by((a, b) => a.0.compare(b.0))
  assert_eq(sides.map(s => s.0), Array::makei(count, k => "\{part}\{k}"))
  let mut edges = 0
  for k, side in sides {
    let p = @faces.point_inside(brep, side.1)
    let stem = "\{part}\{k % (count / 2)}"
    for name in [side.0, stem, "\{stem}#1", "\{stem}#2"] {
      let (found, said) = overhearing(() => finder.among([0], name, p))
      assert_true(found is At(0, i) && i == side.1)
      assert_eq(said.length(), if name == side.0 { 0 } else { 1 })
    }
    // on neither wall
    let off = overhearing(() => {
      finder.among([0], stem, @values.vec3(1.0e3, 0.0, 0.0))
    }) catch {
      _ => (Gone, [])
    }
    assert_true(off.0 is Gone)
    for i, now in table.names {
      guard now == "\{side.0}|\{maker}:rest:top" else { continue }
      edges += 1
      let p = table.middle(i)
      for name in [side.0, stem, "\{stem}#2"] {
        let (found, said) = overhearing(() => {
          table.locate("\{name}|\{maker}:rest:top", p)
        })
        assert_true(found is One(hit) && hit.edge == i)
        assert_eq(said.length(), if name == side.0 { 0 } else { 1 })
      }
    }
  }
  assert_eq(edges, count)
}

///|
test "a rest's walls are counted on, and a pick on one by its former name goes by its place" {
  sides_of_a_rest(
    (
      #|{"format":"solidcraft/99","name":"f412014","units":"mm","next_id":25,"params":[],"features":[{"id":1,"name":"box1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"75","width":"30","height":"18","operation":"new_body","body_names":["Body1"]},{"id":2,"name":"box2","type":"box","suppressed":false,"corner":["2","2","2"],"length":"71","width":"26","height":"27","operation":"cut"},{"id":3,"name":"move3","type":"move","suppressed":false,"bodies":["Body1"],"translate":["-7","-18","-2"],"rotate_axis":[0,1,0],"angle":"30 deg"},{"id":4,"name":"rest4","type":"rest","suppressed":false,"position":[2.8660254037844375,-3,13.088457268119896],"direction":[0.49999999999999994,0,0.8660254037844387],"width":"8","height":"2","thickness":"1.5"}]}
    ),
    "F4",
    2,
  )
}

///|
test "a rest whose two walls shared plain names up to version 21" {
  sides_of_a_rest(
    (
      #|{"format":"solidcraft/99","name":"f412005","units":"mm","next_id":26,"params":[],"components":[{"id":1,"name":"Part","parent":0}],"occurrences":[{"id":11,"name":"Part:1","component":1,"parent":0,"transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[4,5,-10,1]]}],"plastic":{"active":"ABS (0.1 in)"},"features":[{"id":1,"name":"sketch1","type":"sketch","suppressed":false,"component":1,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"a":99,"l":99,"c":99,"w":99},"curves":[{"construction":false,"id":"c1","type":"line","a":1,"b":2},{"construction":false,"id":"c2","type":"arc","c":3,"a":2,"b":4},{"construction":false,"id":"c3","type":"line","a":4,"b":5},{"construction":false,"id":"c4","type":"arc","c":6,"a":5,"b":7},{"construction":false,"id":"c5","type":"line","a":7,"b":8},{"construction":false,"id":"c6","type":"arc","c":9,"a":8,"b":10},{"construction":false,"id":"c7","type":"line","a":10,"b":11},{"construction":false,"id":"c8","type":"arc","c":12,"a":11,"b":1}],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[7,0],"fixed":false},{"id":"p2","pos":[32,0],"fixed":false},{"id":"p3","pos":[32,7],"fixed":false},{"id":"p4","pos":[39,7],"fixed":false},{"id":"p5","pos":[39,50],"fixed":false},{"id":"p6","pos":[32,50],"fixed":false},{"id":"p7","pos":[32,57],"fixed":false},{"id":"p8","pos":[7,57],"fixed":false},{"id":"p9","pos":[7,50],"fixed":false},{"id":"p10","pos":[0,50],"fixed":false},{"id":"p11","pos":[0,7],"fixed":false},{"id":"p12","pos":[7,7],"fixed":false}]}},{"id":2,"name":"extrude2","type":"extrude","suppressed":false,"component":1,"sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","distance":"10","direction":"positive"},"operation":"new_body","body_names":["Body1"]},{"id":3,"name":"sketch3","type":"sketch","suppressed":false,"component":1,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"a":99,"l":99,"c":99,"w":99},"curves":[{"construction":false,"id":"c1","type":"line","a":1,"b":2},{"construction":false,"id":"c2","type":"arc","c":3,"a":2,"b":4},{"construction":false,"id":"c3","type":"line","a":4,"b":5},{"construction":false,"id":"c4","type":"arc","c":6,"a":5,"b":7},{"construction":false,"id":"c5","type":"line","a":7,"b":8},{"construction":false,"id":"c6","type":"arc","c":9,"a":8,"b":10},{"construction":false,"id":"c7","type":"line","a":10,"b":11},{"construction":false,"id":"c8","type":"arc","c":12,"a":11,"b":1}],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[7,2],"fixed":false},{"id":"p2","pos":[32,2],"fixed":false},{"id":"p3","pos":[32,7],"fixed":false},{"id":"p4","pos":[37,7],"fixed":false},{"id":"p5","pos":[37,50],"fixed":false},{"id":"p6","pos":[32,50],"fixed":false},{"id":"p7","pos":[32,55],"fixed":false},{"id":"p8","pos":[7,55],"fixed":false},{"id":"p9","pos":[7,50],"fixed":false},{"id":"p10","pos":[2,50],"fixed":false},{"id":"p11","pos":[2,7],"fixed":false},{"id":"p12","pos":[7,7],"fixed":false}]}},{"id":4,"name":"extrude4","type":"extrude","suppressed":false,"component":1,"sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","distance":"10","direction":"positive"},"operation":"cut"},{"id":5,"name":"rest5","type":"rest","suppressed":false,"component":1,"position":[21.5,28.5,2],"direction":[0.1,0,1],"width":"2","height":"1","length":"3","along":[2,1,0],"thickness":"0.5"}]}
    ),
    "F5",
    8,
  )
}

///|
test "a wall of a rest told apart by its neighbours up to version 21" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"f412005","units":"mm","next_id":26,"params":[],"components":[{"id":1,"name":"Part","parent":0}],"occurrences":[{"id":11,"name":"Part:1","component":1,"parent":0,"transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[4,5,-10,1]]}],"plastic":{"active":"ABS (0.1 in)"},"features":[{"id":1,"name":"sketch1","type":"sketch","suppressed":false,"component":1,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"a":99,"l":99,"c":99,"w":99},"curves":[{"construction":false,"id":"c1","type":"line","a":1,"b":2},{"construction":false,"id":"c2","type":"arc","c":3,"a":2,"b":4},{"construction":false,"id":"c3","type":"line","a":4,"b":5},{"construction":false,"id":"c4","type":"arc","c":6,"a":5,"b":7},{"construction":false,"id":"c5","type":"line","a":7,"b":8},{"construction":false,"id":"c6","type":"arc","c":9,"a":8,"b":10},{"construction":false,"id":"c7","type":"line","a":10,"b":11},{"construction":false,"id":"c8","type":"arc","c":12,"a":11,"b":1}],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[7,0],"fixed":false},{"id":"p2","pos":[32,0],"fixed":false},{"id":"p3","pos":[32,7],"fixed":false},{"id":"p4","pos":[39,7],"fixed":false},{"id":"p5","pos":[39,50],"fixed":false},{"id":"p6","pos":[32,50],"fixed":false},{"id":"p7","pos":[32,57],"fixed":false},{"id":"p8","pos":[7,57],"fixed":false},{"id":"p9","pos":[7,50],"fixed":false},{"id":"p10","pos":[0,50],"fixed":false},{"id":"p11","pos":[0,7],"fixed":false},{"id":"p12","pos":[7,7],"fixed":false}]}},{"id":2,"name":"extrude2","type":"extrude","suppressed":false,"component":1,"sketch":1,"profiles":{"type":"all"},"extent":{"convention":"total_distance","distance":"10","direction":"positive"},"operation":"new_body","body_names":["Body1"]},{"id":3,"name":"sketch3","type":"sketch","suppressed":false,"component":1,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"a":99,"l":99,"c":99,"w":99},"curves":[{"construction":false,"id":"c1","type":"line","a":1,"b":2},{"construction":false,"id":"c2","type":"arc","c":3,"a":2,"b":4},{"construction":false,"id":"c3","type":"line","a":4,"b":5},{"construction":false,"id":"c4","type":"arc","c":6,"a":5,"b":7},{"construction":false,"id":"c5","type":"line","a":7,"b":8},{"construction":false,"id":"c6","type":"arc","c":9,"a":8,"b":10},{"construction":false,"id":"c7","type":"line","a":10,"b":11},{"construction":false,"id":"c8","type":"arc","c":12,"a":11,"b":1}],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[7,2],"fixed":false},{"id":"p2","pos":[32,2],"fixed":false},{"id":"p3","pos":[32,7],"fixed":false},{"id":"p4","pos":[37,7],"fixed":false},{"id":"p5","pos":[37,50],"fixed":false},{"id":"p6","pos":[32,50],"fixed":false},{"id":"p7","pos":[32,55],"fixed":false},{"id":"p8","pos":[7,55],"fixed":false},{"id":"p9","pos":[7,50],"fixed":false},{"id":"p10","pos":[2,50],"fixed":false},{"id":"p11","pos":[2,7],"fixed":false},{"id":"p12","pos":[7,7],"fixed":false}]}},{"id":4,"name":"extrude4","type":"extrude","suppressed":false,"component":1,"sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","distance":"10","direction":"positive"},"operation":"cut"},{"id":5,"name":"rest5","type":"rest","suppressed":false,"component":1,"position":[21.5,28.5,2],"direction":[0.1,0,1],"width":"2","height":"1","length":"3","along":[2,1,0],"thickness":"0.5"}]}
      ),
    ),
  )
  let finder = FaceFinder::new(model.run, frame_of(0))
  let p = @values.vec3(21.407, 29.005, 2.679)
  let inner = "F5:rest:side:1#[F5:rest:base]"
  let (found, said) = overhearing(() => finder.among([0], inner, p))
  assert_true(
    found is At(0, i) && finder.table(0).faces[i].name == "F5:rest:side:5",
  )
  assert_eq(said.length(), 1)
  // more pieces than there are, and a neighbour that this wall doesn't have
  for gone in ["F5:rest:side:1#3", "F5:rest:side:1#[F2:start]"] {
    let found = finder.among([0], gone, p) catch { _ => Gone }
    assert_true(found is Gone)
  }
}
