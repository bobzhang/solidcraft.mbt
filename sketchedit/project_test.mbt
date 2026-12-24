///|
fn from_face() -> Map[String, Json] {
  {
    "kind": "project",
    "source": { "type": "face", "body": "Body1", "at": [1, 1, 10] },
    "face_name": "top",
  }
}

///|
test "an outline shares its corners and stays where it is" {
  let sk = @sketch.Sketch::new()
  let at = (x, y) => @values.vec2(x, y)
  let traces : Array[@sketchedit.Trace] = [
    Straight(at(0.0, 0.0), at(10.0, 0.0)),
    Straight(at(10.0, 5.0), at(10.0, 0.0)),
    Bow(at(5.0, 5.0), at(10.0, 5.0), at(0.0, 5.0)),
    Straight(at(0.0, 5.0), at(0.0, 0.0)),
    Ring(at(5.0, 5.0), 2.0),
  ]
  let names = ["a", "b", "c", "d", "e"]
  let id = @sketchedit.project(sk, from_face(), traces, names)
  assert_eq(sk.curves.length(), 5)
  // The origin of the sketch is a point of its own.
  assert_eq(sk.points.filter(p => p.link == Some(id)).length(), 5)
  assert_true(sk.points.all(p => p.link is None || p.fixed))
  assert_true(sk.solve().ok())
  assert_true(
    sk
    .to_json()
    .stringify()
    .contains("\"curve_edges\":[\"a\",\"b\",\"c\",\"d\",\"e\"]"),
  )
  let again = try
    @sketchedit.project(sk, from_face(), [traces[1]], ["b"])
  catch {
    @sketchedit.Refused(why) => why
    _ => ""
  } noraise {
    _ => ""
  }
  assert_true(again.contains("already"))
  assert_eq(sk.links.length(), 1)
}
