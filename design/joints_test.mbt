///|
let with_joints : String =
  #|{
  #|  "format": "solidcraft/99", "name": "J", "units": "mm", "next_id": 30, "params": [], "features": [],
  #|  "components": [{"id": 1, "name": "A", "parent": 0}],
  #|  "occurrences": [
  #|    {"id": 9, "component": 1, "parent": 0, "name": "A:1", "transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [5, 0, 0, 1]]},
  #|    {"id": 10, "component": 1, "parent": 0, "name": "A:2", "kept": 1.50}
  #|  ],
  #|  "assembly": {"joints": [{"id": 20}, {"id": 21}]},
  #|  "timeline_groups": [{"id": 1, "features": [], "joints": [20, 21]}]
  #|}

///|
fn moved_to(x : Double) -> Array[Array[Double]] {
  [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [x, 0, 0, 1]]
}

///|
test "joints and places are written, and nothing else is" {
  let design = @design.Design::open(@utf8.encode(with_joints))
  design.write_joints(Some({ "joints": [{ "id": 20 }] }), [(10, moved_to(7))], deleted=[
    21,
  ])
  let text = @utf8.decode(design.save())
  assert_true(text.contains("\"name\": \"A:2\", \"kept\": 1.50"))
  guard @json.parse(text)
    is Object(
      {
        "occurrences": Array(
          [
            Object({ "transform": first, .. }),
            Object({ "transform": second, .. }),
          ],
        ),
        "assembly": assembly,
        "timeline_groups": Array([Object({ "joints": grouped, .. })]),
        "next_id": Number(next, ..),
        ..
      },
    ) else {
    fail("no design")
  }
  assert_true(first is [_, _, _, [Number(5, ..), ..]])
  assert_true(second is [_, _, _, [Number(7, ..), ..]])
  assert_eq(assembly, { "joints": [{ "id": 20 }] })
  assert_eq(grouped, [20])
  assert_eq(next, 30)
  // A new joint's id is counted, and a design without joints has no `assembly`.
  design.write_joints(Some({ "joints": [{ "id": 34 }] }), [])
  assert_true(
    @json.parse(@utf8.decode(design.save()))
    is Object({ "next_id": Number(35, ..), .. }),
  )
  design.write_joints(None, [], deleted=[34])
  guard @json.parse(@utf8.decode(design.save())) is Object(root) else {
    fail("no design")
  }
  assert_true(root.get("assembly") is None)
}

///|
test "a place that isn't in the file, or has another earlier, is refused" {
  let refused = (text : String, id : UInt64) => {
    let design = @design.Design::open(@utf8.encode(text))
    let before = design.save()
    let refused = try {
      design.write_joints(None, [(id, moved_to(7))])
      false
    } catch {
      _ => true
    }
    refused && design.save() == before
  }
  assert_true(refused(with_joints, 11))
  assert_true(
    refused(
      with_joints.replace(
        old="\"kept\": 1.50",
        new="\"base_transform\": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]]",
      ),
      10,
    ),
  )
}
