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

///|
/// Two parts whose position the timeline captured, the second one's only place, a third whose
/// earlier place is null.
let with_captures : String =
  #|{
  #|  "format": "solidcraft/99", "name": "J", "units": "mm", "next_id": 30, "params": [],
  #|  "features": [{"id": 25, "name": "CapturePosition1", "type": "capture_position", "moves": [{"occurrence": 9, "translate": ["5 mm", "0", "0"]}]}],
  #|  "components": [{"id": 1, "name": "A", "parent": 0}],
  #|  "occurrences": [
  #|    {"id": 9, "component": 1, "parent": 0, "name": "A:1", "transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [5, 0, 0, 1]], "base_transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]], "kept": 1.50},
  #|    {"id": 10, "component": 1, "parent": 0, "name": "A:2"},
  #|    {"id": 11, "component": 1, "parent": 0, "name": "A:3", "base_transform": null}
  #|  ],
  #|  "assembly": {"joints": [{"id": 20}]}
  #|}

///|
/// How far along x the occurrences are: now, and earlier in the timeline.
fn stand(design : @design.Design) -> Array[(Double?, Double?)] raise {
  guard @json.parse(@utf8.decode(design.save()))
    is Object({ "occurrences": Array(list), .. }) else {
    fail("no design")
  }
  let x = (at : Json?) => {
    match at {
      Some(Array([_, _, _, Array([Number(x, ..), ..])])) => Some(x)
      _ => None
    }
  }
  list.map(o => {
    match o {
      Object(o) => (x(o.get("transform")), x(o.get("base_transform")))
      _ => (None, None)
    }
  })
}

///|
test "with captured positions places and earlier places are written, together or alone" {
  let joints : Json = { "joints": [{ "id": 20 }, { "id": 31 }] }
  let opened = () => @design.Design::open(@utf8.encode(with_captures))
  // A new joint moves the part and where it stood earlier.
  let design = opened()
  let before = design.copy()
  let text = design.save()
  design.write_joints(
    Some(joints),
    [(9, moved_to(8)), (10, moved_to(2))],
    captured=true,
    bases=[(9, moved_to(3))],
  )
  debug_inspect(
    stand(design),
    content=(
      #|[(Some(8), Some(3)), (Some(2), None), (None, None)]
    ),
  )
  let written = @utf8.decode(design.save())
  assert_true(written.contains("\"kept\": 1.50"))
  assert_true(written.contains("\"translate\": [\"5 mm\", \"0\", \"0\"]"))
  assert_true(written.contains("\"name\": \"A:3\", \"base_transform\": null"))
  design.restore(before)
  assert_eq(design.save(), text)
  // Driving a joint leaves the earlier place.
  let design = opened()
  design.write_joints(None, [(9, moved_to(8))], captured=true)
  assert_true(stand(design)[0] == (Some(8), Some(0)))
  // The earlier place alone.
  let design = opened()
  design.write_joints(None, [], captured=true, bases=[(9, moved_to(3))])
  assert_true(stand(design)[0] == (Some(5), Some(3)))
}

///|
test "earlier places that can't be written are refused, and the design stays" {
  let why = (
    text : String,
    captured : Bool,
    places : Array[(UInt64, Array[Array[Double]])],
    bases : Array[(UInt64, Array[Array[Double]])],
  ) => {
    let design = @design.Design::open(@utf8.encode(text))
    let before = design.save()
    let why = try {
      design.write_joints(
        Some({ "joints": [{ "id": 31 }] }),
        places,
        captured~,
        bases~,
      )
      "written"
    } catch {
      e => e.to_string()
    }
    assert_eq(design.save(), before)
    why
  }
  let to = moved_to(3)
  inspect(
    why(with_captures, false, [], []),
    content="the design has captured positions, which its joints go with: they can't be changed here yet",
  )
  inspect(
    why(with_captures, false, [], [(9, to)]),
    content="places earlier in the timeline are only written with captured positions",
  )
  inspect(
    why(with_captures, true, [(9, to)], [(10, to)]),
    content="occurrence 10 has no other place earlier in the timeline",
  )
  inspect(
    why(with_captures, true, [], [(11, to)]),
    content="occurrence 11 has no other place earlier in the timeline",
  )
  inspect(
    why(with_captures, true, [], [(12, to)]),
    content="occurrence 12 is not in the design's file",
  )
  inspect(
    why(with_captures, true, [(12, to)], []),
    content="occurrence 12 is not in the design's file",
  )
  inspect(
    why(with_captures, true, [], [(9, to), (9, to)]),
    content="occurrence 9 is given twice",
  )
  inspect(
    why(with_joints, false, [(9, to), (9, to)], []),
    content="occurrence 9 is given twice",
  )
  let bad = [
    to[:3].to_owned(),
    [[1, 0, 0], [0, 1, 0], [0, 0, 1], [3, 0, 0]],
    moved_to(0.0 / 0.0),
    moved_to(1.0 / 0.0),
  ]
  for m in bad {
    inspect(
      why(with_captures, true, [], [(9, m)]),
      content="the place of occurrence 9 is not four columns of four finite numbers",
    )
    inspect(
      why(with_captures, true, [(9, m)], []),
      content="the place of occurrence 9 is not four columns of four finite numbers",
    )
  }
}

///|
test "steps that captured positions forget deleted joints" {
  let step = (joints : String) => {
    with_captures.replace(
      old="\"translate\": [\"5 mm\", \"0\", \"0\"]}]",
      new="\"translate\": [\"5 mm\", \"0\", \"0\"]}]\{joints}",
    )
  }
  let gone = (text : String) => {
    let design = @design.Design::open(@utf8.encode(text))
    design.write_joints(Some({ "joints": [{ "id": 21 }] }), [], captured=true, deleted=[
      20,
    ])
    @utf8.decode(design.save())
  }
  let one = ", \"joints\": [{\"joint\": 20, \"values\": [1]}]"
  let left = gone(step(one))
  assert_false(left.contains("\"values\""))
  assert_true(left.contains("CapturePosition1"))
  let two = ", \"joints\": [{\"joint\": 20, \"values\": [1]}, {\"joint\": 21, \"values\": [2]}]"
  let left = gone(step(two))
  assert_false(left.contains("\"joint\":20"))
  assert_true(left.contains("\"joint\":21"))
}

///|
test "a design not edited yet is saved with its parts where captured positions put them" {
  let design = @design.Design::open(@utf8.encode(with_captures))
  design.place_occurrences([(9, moved_to(7), None)])
  assert_true(stand(design)[0] == (Some(7), Some(0)))
}
