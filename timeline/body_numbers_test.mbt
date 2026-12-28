///|
/// A body with a number in its name that is deleted or renamed keeps the number taken; with none
/// left the count starts again. The names are SolidCraft 0.70.0's for the same steps, on designs it
/// wrote and on designs written here.
test "a body's number isn't given out again" {
  let add = (m : @build.Model) => {
    m.design.add_feature({
      kind: "box",
      title: "Box",
      fields: {
        "corner": [0, 0, 0],
        "length": "10",
        "width": "10",
        "height": "10",
        "operation": "new_body",
      },
      inputs: 3,
      bodies: 1,
    })
    |> ignore
    m.update()
    m.set_marker(m.features().length())
  }
  let delete = (m : @build.Model, id : UInt64) => {
    let leaving = m.design.copy().delete_feature(id)
    m.keep_names(leaving~) |> ignore
    m.design.delete_feature(id) |> ignore
    m.update()
    m.set_marker(m.features().length())
  }
  let names = (steps : String) => {
    let m = @build.Model::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"s\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
      ),
    )
    for step in steps {
      match step {
        '+' => add(m)
        'r' => @timeline.rename_body(m, "Body1", "Plate") |> ignore
        '1' => delete(m, 1)
        _ => delete(m, 2)
      }
    }
    m.own_bodies().iter().map(b => b.name).join(",")
  }
  assert_eq(names("++2+"), "Body1,Body3")
  assert_eq(names("++r+"), "Plate,Body2,Body3")
  assert_eq(names("++2r+"), "Plate,Body3")
  assert_eq(names("++21+"), "Body1")
}
