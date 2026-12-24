// Pieces whose order hangs on the numbers of faces without a role: the random design f303033,
// where the web app 0.70.0 gives `Body1` to the other piece.

///|
fn cut_by_a_torus(more : Array[String]) -> Bytes {
  design(
    [
      box(1, "0,0,0", "45 41 27", "new_body"),
      "{\"id\":2,\"name\":\"Shell1\",\"type\":\"shell\",\"faces\":[[0,27.333,9]],\"face_names\":[\"F1:-x\"],\"thickness\":\"1.5\"}",
      "{\"id\":3,\"name\":\"Box2\",\"type\":\"box\",\"length\":\"17\",\"width\":\"14\",\"height\":\"8\",\"corner\":[-5,26,-5],\"operation\":\"join\",\"name_kept_by\":[]}",
      "{\"id\":4,\"name\":\"Torus1\",\"type\":\"torus\",\"major\":\"12\",\"minor\":\"2\",\"center\":[13,41,21],\"operation\":\"intersect\",\"name_kept_by\":[]}",
      ..more,
    ],
  )
}

///|
test "pieces told apart only by numbered faces say their names may be swapped" {
  let model = @build.Model::open(cut_by_a_torus([]))
  let volumes = []
  for name in ["Body1", "Body1 (1)"] {
    let piece = body(model, name)
    assert_true(piece.name_note is Some(_))
    assert_true(piece.not_final.is_empty())
    guard piece.shape.brep is Some(brep) else { fail("no record") }
    volumes.push(@boolean.measure(brep).0)
  }
  volumes.sort()
  assert_true(
    (volumes[0] - 15.36).abs() < 0.01,
    msg="\{volumes[0]} \{volumes[1]}",
  )
  assert_true(
    (volumes[1] - 18.90).abs() < 0.01,
    msg="\{volumes[0]} \{volumes[1]}",
  )
}

///|
test "a step on one of them leaves neither final" {
  let model = @build.Model::open(
    cut_by_a_torus([
      "{\"id\":5,\"name\":\"Move1\",\"type\":\"move\",\"bodies\":[\"Body1\"],\"translate\":[\"100\",\"0\",\"0\"],\"rotate_axis\":[0,1,0],\"angle\":\"0 deg\"}",
    ]),
  )
  for name in ["Body1", "Body1 (1)"] {
    assert_false(body(model, name).not_final.is_empty())
  }
}

///|
test "a primitive's `targets` don't keep a missing cut to the bodies they name" {
  // A box has no such field in SolidCraft: it cuts whatever it meets.
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "50 20 2", "new_body"),
      "{\"id\":2,\"name\":\"Gone\",\"type\":\"no_such_feature\",\"body_names\":[\"X\"]}",
      "{\"id\":3,\"name\":\"Cut\",\"type\":\"box\",\"corner\":[10,5,0],\"length\":\"5\",\"width\":\"5\",\"height\":\"1\",\"operation\":\"cut\",\"targets\":[\"X\"]}",
    ]),
  )
  let part = body(model, "Body1")
  guard part.shape.brep is Some(brep) else { fail("no record") }
  let volume = @boolean.measure(brep).0
  assert_true(
    !part.not_final.is_empty() || (volume - 1975.0).abs() < 1.0e-9,
    msg="\{volume} \{part.not_final.join("; ")}",
  )
}
