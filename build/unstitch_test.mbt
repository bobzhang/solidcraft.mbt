// Faces taken out of a body; the web app 0.70.0 gave the same bodies, names and counts.

///|
fn unstitch(id : Int32, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Unstitch\{id}\",\"type\":\"unstitch\",\"body\":\"Body1\"\{more}}"
}

///|
/// The bodies' names and how much surface each has.
fn areas(model : @build.Model) -> Array[(String, Double)] raise {
  model
  .own_bodies()
  .map(b => {
    guard! b.shape.brep is Some(brep)
    (b.name, (@tess.measure(brep).area * 1.0e6).round() / 1.0e6)
  })
}

///|
test "a box taken apart" {
  let block = box(1, "0,0,0", "2 3 5", "new_body")
  let model = opened([block, unstitch(2, "")])
  made(model, 1)
  debug_inspect(
    areas(model),
    content=(
      #|[
      #|  ("Body2", 6),
      #|  ("Body3", 10),
      #|  ("Body4", 15),
      #|  ("Body5", 10),
      #|  ("Body6", 15),
      #|  ("Body7", 6),
      #|]
    ),
  )
  assert_true(model.own_bodies().all(b => b.is_surface()))
  // Two of its faces, one picked twice: what is left keeps the name and its place.
  let model = opened([
    block,
    box(3, "10,0,0", "1 1 1", "new_body"),
    unstitch(
      2, ",\"faces\":[[2,1,1],[1,1,5],[2,2,2]],\"body_names\":[\"Side\"]",
    ),
  ])
  made(model, 2)
  debug_inspect(
    areas(model),
    content=(
      #|[("Body1", 41), ("Side", 15), ("Side (2)", 6), ("Body2", 6)]
    ),
  )
  assert_eq(face_list(model, "Side"), ["F1:+x"])
}

///|
test "a round wall comes out whole, and the pieces sew together again" {
  let rod = cylinder(1, "0,0,0", "2", "7", "new_body")
  let model = opened([
    rod,
    unstitch(2, ",\"faces\":[[2,0,3]]"),
    "{\"id\":3,\"name\":\"Stitch3\",\"type\":\"stitch\",\"bodies\":[\"Body1\",\"Body2\"],\"tolerance\":\"0.01\"}",
  ])
  made(model, 1)
  made(model, 2)
  near(volume(body(model, "Body1")), 28.0 * PI)
}

///|
test "what can't be taken apart" {
  let ball = "{\"id\":1,\"name\":\"Ball\",\"type\":\"sphere\",\"center\":[\"0\",\"0\",\"0\"],\"radius\":\"6\",\"operation\":\"new_body\"}"
  assert_eq(
    reason(opened([ball, unstitch(2, "")]), 1),
    "invalid input: the body has one face: nothing to unstitch",
  )
  let block = box(1, "0,0,0", "2 3 5", "new_body")
  let model = opened([block, unstitch(2, ",\"faces\":[[2,3,1]]")])
  // The first of them to the original, which this can't tell.
  assert_true(model.features()[1].outcome is NotCovered(_))
}
