// What the page and the drawings ask of a model: where holes begin, faces by name, a body's box
// and the design's own settings.

///|
let asked_plate : String =
  #|{"format":"solidcraft/99","name":"d","units":"mm","next_id":9,"params":[],"materials":{"A":"steel"},"features":[{"id":1,"name":"Box","type":"box","suppressed":false,"corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["A"]},{"id":2,"name":"Hole","type":"hole","suppressed":false,"position":[12,9,10],"direction":[0,0,-1],"diameter":"6","depth":"5","hole":{"type":"simple"}}]}

///|
test "where a hole begins and which way it goes" {
  let model = @build.Model::open(@utf8.encode(asked_plate))
  guard! model.hole_starts(2UL) is Some((starts, way))
  guard! starts[:] is [(at, point)]
  assert_true(at == @values.vec3(12.0, 9.0, 10.0))
  assert_eq(point, "")
  assert_true(way == @values.vec3(0.0, 0.0, -1.0))
  assert_true(model.hole_starts(1UL) is None)
}

///|
test "a body's box and a setting of the design" {
  let model = @build.Model::open(@utf8.encode(asked_plate))
  guard! model.bodies()[:] is [body]
  guard! body.bounds() is Some((lo, hi))
  assert_true(lo == @values.vec3(0.0, 0.0, 0.0))
  assert_true(hi == @values.vec3(40.0, 30.0, 10.0))
  assert_true(model.setting("materials") is Some(Object(_)))
  assert_true(model.setting("nothing") is None)
  assert_eq(model.standings().length(), 0)
}

///|
test "a face by its saved name" {
  let model = @build.Model::open(@utf8.encode(asked_plate))
  guard! model.own_bodies()[0].named_edges() is Some(table)
  guard! table.find_face("F1:+z") is One(_, ..)
  guard! table.find_face("F1:gone") is Gone
  assert_eq(table.faces_alike("F1:+z").length(), 1)
}
