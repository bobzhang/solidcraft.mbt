// What stays where it is when a body is scaled, told by its corners. The web app 0.70.0 gave
// the same bodies.

///|
fn scaled(id : Int32, about : String) -> String {
  "{\"id\":\{id},\"name\":\"Scale\{id}\",\"type\":\"scale\",\"bodies\":[\"Body1\"],\"factor\":\"3\",\"origin\":[0,0,0],\"about\":\{about}}"
}

///|
fn about_face(at : String, name : String) -> String {
  "{\"type\":\"pick\",\"at\":{\"type\":\"face\",\"at\":[\{at}],\"name\":\"\{name}\"}}"
}

///|
/// Where the corner at the origin of a body scaled three times goes: minus twice the point it
/// is scaled about.
fn fixed_point(steps : Array[String]) -> (Double, Double, Double) raise {
  let model = opened(steps)
  made(model, steps.length() - 1)
  let lo = box_of(body(model, "Body1")).0
  let shown = (x : Double) => (x * -0.5 * 1.0e9).round() / 1.0e9 + 0.0
  (shown(lo.x), shown(lo.y), shown(lo.z))
}

///|
test "a scale about the middle of a body, a face, a bore's end and a corner" {
  let plate = box(1, "0,0,0", "20 10 5", "new_body")
  let bore = cylinder(2, "4,3,-1", "2", "9", "cut")
  let all = [plate, bore]
  debug_inspect(
    fixed_point([..all, scaled(3, "{\"type\":\"centre\"}")]),
    content="(10, 5, 2.5)",
  )
  // The middle of the face's area, without the hole.
  let hole = 4.0 * PI
  let (x, y, z) = fixed_point([..all, scaled(3, about_face("15,8,5", "F1:+z"))])
  let whole = 200.0
  near(x, (whole * 10.0 - hole * 4.0) / (whole - hole))
  near(y, (whole * 5.0 - hole * 3.0) / (whole - hole))
  assert_eq(z, 5.0)
  // The nearer end of a round face, on its axis.
  debug_inspect(
    fixed_point([..all, scaled(3, about_face("6,3,1", "F2:side"))]),
    content="(4, 3, 0)",
  )
  debug_inspect(
    fixed_point([..all, scaled(3, about_face("6,3,4", "F2:side"))]),
    content="(4, 3, 5)",
  )
  debug_inspect(
    fixed_point(
      [
        ..all,
        scaled(
          3, "{\"type\":\"pick\",\"at\":{\"type\":\"point\",\"p\":[20,10,5]}}",
        ),
      ],
    ),
    content="(20, 10, 5)",
  )
}

///|
test "the box of round bodies is exact" {
  let ball = "{\"id\":1,\"name\":\"Ball\",\"type\":\"sphere\",\"center\":[\"3\",\"4\",\"5\"],\"radius\":\"6\",\"operation\":\"new_body\"}"
  let centre = scaled(9, "{\"type\":\"centre\"}")
  // Cut at x = 1 the ball reaches from there to 9, as wide as before the other ways.
  let model = opened([
    ball,
    box(2, "-20,-20,-20", "21 40 40", "cut"),
    centre,
    box(3, "0,0,0", "30 30 30", "intersect"),
  ])
  for i in 1..<4 {
    made(model, i)
  }
  // About (5, 4, 5): the ball's middle (3, 4, 5) goes to (-1, 4, 5).
  let (lo, _) = box_of(body(model, "Body1"))
  near(lo.x + 1.0, 1.0)
  assert_eq(
    reason(opened([ball, scaled(2, about_face("9,4,5", "F1:side"))]), 1),
    "this face has no centre to scale about: pick a flat or round face, a vertex or a point",
  )
}
