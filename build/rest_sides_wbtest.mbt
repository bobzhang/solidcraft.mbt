// The sides of a rest with a wall. New in this port: SolidCraft 0.70.0 counts them through both walls,
// this package began anew with the inner one up to version 21.

///|
fn sides_of_a_rest(text : String, count : Int32) -> Unit raise {
  let model = Model::open(@utf8.encode(text))
  guard! model.run.bodies is [shown]
  guard! shown.shape.brep is Some(brep)
  let finder = FaceFinder::new(model.run, frame_of(0))
  let table = finder.table(0)
  let sides = []
  for i, face in table.faces {
    if face.name.has_prefix("F4:rest:side:") {
      sides.push((face.name, @faces.point_inside(brep, i), i))
    }
  }
  sides.sort_by((a, b) => a.0.compare(b.0))
  assert_eq(sides.map(s => s.0), Array::makei(count, k => "F4:rest:side:\{k}"))
  for side in sides {
    let p = side.1
    let (found, said) = overhearing(() => finder.among([0], side.0, p))
    assert_true(found is At(0, i) && i == side.2 && said.is_empty())
    for old in ["F4:rest:side:0#1", "F4:rest:side:0#2"] {
      let (found, said) = overhearing(() => finder.among([0], old, p))
      assert_true(found is At(0, i) && i == side.2 && said.length() == 1)
    }
  }
  // the same of its edges with the top
  let mut edges = 0
  for i, name in table.names {
    guard name.split_once("|") is Some((side, "F4:rest:top")) &&
      side.has_prefix("F4:rest:side:") else {
      continue
    }
    edges += 1
    let p = table.middle(i)
    let (found, said) = overhearing(() => table.locate(name, p))
    assert_true(found is One(hit) && hit.edge == i && said.is_empty())
    for number in ["1", "2"] {
      let old = "F4:rest:side:0#\{number}|F4:rest:top"
      let (found, said) = overhearing(() => table.locate(old, p))
      assert_true(found is One(hit) && hit.edge == i)
      // no other edge ever had this name where the pick lies on one that still has it
      assert_eq(said.length(), if side == "F4:rest:side:0" { 0 } else { 1 })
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
    2,
  )
}
