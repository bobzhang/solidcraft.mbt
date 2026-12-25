// A sketch projected from another whose source has changed since: a design changed and saved by an
// earlier version of this port. It is drawn as it was saved, and says so; SolidCraft projects anew.

///|
fn projected(right : Double) -> @build.Model raise {
  let x = right.to_string()
  @build.Model::open(
    @utf8.encode(
      (
        $|{"format":"solidcraft/99","name":"held","units":"mm","next_id":9,"params":[],"features":[
        $|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[
        $|{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[28,0],"fixed":false},{"id":"q2","pos":[0,20],"fixed":false}],"curves":[
        $|{"id":"l0","type":"line","construction":false,"a":0,"b":1},{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":0}]}},
        $|{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[
        $|{"id":"p0","pos":[0,0],"fixed":true,"link":"j0"},{"id":"p1","pos":[\{x},0],"fixed":true,"link":"j0"},{"id":"p2","pos":[\{x},0],"fixed":true,"link":"j1"},{"id":"p3","pos":[0,20],"fixed":true,"link":"j1"},{"id":"p4","pos":[0,20],"fixed":true,"link":"j2"},{"id":"p5","pos":[0,0],"fixed":true,"link":"j2"}],"curves":[
        $|{"id":"c0","type":"line","construction":false,"a":0,"b":1,"link":"j0"},{"id":"c1","type":"line","construction":false,"a":2,"b":3,"link":"j1"},{"id":"c2","type":"line","construction":false,"a":4,"b":5,"link":"j2"}],"links":[
        $|{"id":"j0","kind":"project","source":{"type":"sketch_curve","sketch":1,"curve":"l0"}},{"id":"j1","kind":"project","source":{"type":"sketch_curve","sketch":1,"curve":"l1"}},{"id":"j2","kind":"project","source":{"type":"sketch_curve","sketch":1,"curve":"l2"}}]}},
        $|{"id":4,"name":"E4","type":"extrude","suppressed":false,"sketch":3,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"6"},"operation":"new_body","body_names":["A"]}
        $|]}
      ),
    ),
  )
}

///|
test "an outline older than the sketch it is of says so" {
  let model = projected(23.0)
  guard! model.features() is [_, held, _]
  assert_true(
    held.notes.contains(
      "the face or outlines it was drawn on are not as they were saved; it is drawn as it was saved",
    ),
  )
  guard! model.bodies() is [body]
  assert_true(body.not_final is Some(_))
}

///|
test "an outline that lies on its sketch says nothing" {
  let model = projected(28.0)
  assert_true(model.features().all(f => f.notes.is_empty()))
  guard! model.bodies() is [body]
  assert_true(body.not_final is None)
}
