// A shell's face picked by a name that no face has: the app refuses, wherever its point lies.

///|
fn shelled_by(name : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"s\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[" +
      "{\"id\":3,\"name\":\"Box\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"56\",\"width\":\"48\",\"height\":\"30\",\"operation\":\"new_body\",\"body_names\":[\"P\"]}," +
      "{\"id\":4,\"name\":\"Shell1\",\"type\":\"shell\",\"faces\":[[56,32,20]],\"face_names\":[\"\{name}\"],\"thickness\":\"1\"}]}",
    ),
  )
}

///|
test "a shell whose face's name is gone is refused, not opened at the point" {
  assert_eq(
    shelled_by("F1:+x").features()[1].reason(),
    Some(
      "Shell1: the reference `F1:+x` no longer exists as it was picked; reselect it",
    ),
  )
  // by its own name, and without one by its place
  assert_true(shelled_by("F3:+x").features()[1].reason() is None)
  assert_true(shelled_by("").features()[1].reason() is None)
}

///|
test "a shell of a copy whose face has the name it had before the copy" {
  let text = "{\"format\":\"solidcraft/99\",\"name\":\"s\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[" +
    "{\"id\":3,\"name\":\"Box\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"56\",\"width\":\"48\",\"height\":\"30\",\"operation\":\"new_body\",\"body_names\":[\"P\"]}," +
    "{\"id\":5,\"name\":\"Copy\",\"type\":\"move\",\"bodies\":[\"P\"],\"body_names\":[\"Q\"],\"translate\":[\"0\",\"0\",\"0\"],\"copy\":true}," +
    "{\"id\":6,\"name\":\"Shell1\",\"type\":\"shell\",\"faces\":[[56,32,20]],\"face_names\":[\"F3:+x\"],\"thickness\":\"1\",\"body\":\"Q\"}]}"
  let model = @build.Model::open(@utf8.encode(text))
  assert_true(model.features()[2].reason() is None)
  guard! model.bodies().filter(b => b.name == "Q") is [{ brep: Some(brep), .. }]
  // open at x = 56, walls of 1
  assert_true(
    (@tess.measure(brep).volume - (56.0 * 48.0 * 30.0 - 55.0 * 46.0 * 28.0)).abs() <
    1.0e-6,
  )
}
