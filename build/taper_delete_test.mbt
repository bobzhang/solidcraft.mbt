// Delete Face on the walls of a tapered extrusion. SolidCraft keeps the edges between them and
// at the end away from the sketch as splines, which its healing between flat faces refuses to
// stretch. Told from the app (0.70.0) by the designs f444005, f446019 and f444006.

///|
fn cut_corner(taper : String) -> Array[String] {
  [
    outline(1, "XY", [
      (0.0, 0.0),
      (21.0, 0.0),
      (24.5, 3.5),
      (24.5, 11.5),
      (0.0, 11.5),
    ]),
    "{\"id\":2,\"name\":\"E\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"drawn_material\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"8.5\",\"taper\":\"\{taper}\"},\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
  ]
}

///|
test "a tapered wall isn't deleted where its edges would have to stretch" {
  let wall = (at : String) => {
    face_step(
      3,
      "delete_face",
      ["F2:side:l2"],
      [at],
      ",\"body\":\"Body1\",\"grow\":true",
    )
  }
  let model = opened([..cut_corner("-5 deg"), wall("22.487,2.0129,4.25")])
  assert_true(
    reason(model, 2).contains("has a curved edge that would have to stretch"),
  )
  // without a taper it is: 24.5 by 11.5 by 8.5
  near(
    after([..cut_corner("0 deg"), wall("22.75,1.75,4.25")]),
    24.5 * 11.5 * 8.5,
  )
}

///|
test "a tapered wall whose far end was cut off is deleted" {
  let steps = [
    ..cut_corner("-5 deg"),
    "{\"id\":3,\"name\":\"C\",\"type\":\"box\",\"corner\":[-9,-9,6.5],\"length\":\"50\",\"width\":\"40\",\"height\":\"9\",\"operation\":\"cut\",\"targets\":[\"Body1\"]}",
    face_step(
      4,
      "delete_face",
      ["F2:side:l2"],
      ["22.487,2.0129,4.25"],
      ",\"body\":\"Body1\",\"grow\":true",
    ),
  ]
  // the frustum of a 24.5 by 11.5 rectangle whose sides lean in 5 degrees, 6.5 high
  let k = @det.tan(5.0 * 3.141592653589793 / 180.0)
  let h = 6.5
  near(
    after(steps),
    24.5 * 11.5 * h - k * h * h * (24.5 + 11.5) + 4.0 * k * k * h * h * h / 3.0,
  )
}
