// Cuts by bodies with a clearance: what the web app 0.70.0 gave for the same steps.

///|
/// A block of 40 x 40 x 10 cut by a bar of `corners` that stands 4 above its base.
fn cleared(
  corners : Array[(Double, Double)],
  height : String,
  more : String,
) -> @build.Model raise {
  @build.Model::open(
    design([
      box(1, "-20,-20,0", "40 40 10", "new_body"),
      outline(2, "XY", corners),
      "{\"id\":3,\"name\":\"Bar\",\"type\":\"extrude\",\"operation\":\"new_body\",\"body_names\":[\"Bar\"],\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"\{height}\",\"start_offset\":\"4\"}}",
      "{\"id\":4,\"name\":\"Pocket\",\"type\":\"combine\",\"operation\":\"cut\",\"target\":\"Body1\",\"tools\":[\"Bar\"],\"keep_tools\":false,\{more}}",
    ]),
  )
}

///|
let bar_corners : Array[(Double, Double)] = [
  (-4.0, -3.0),
  (4.0, -3.0),
  (4.0, 3.0),
  (-4.0, 3.0),
]

///|
let bent_corners : Array[(Double, Double)] = [
  (0.0, 0.0),
  (10.0, 0.0),
  (10.0, 4.0),
  (4.0, 4.0),
  (4.0, 10.0),
  (0.0, 10.0),
]

///|
test "a cut's tools grow by its clearance" {
  for
    row in [
      (
        bar_corners, "20", "\"offset\":\"0.5\",\"offset_edges\":\"sharp\"", 15590.5,
        5008.0,
      ),
      (
        bar_corners, "20", "\"offset\":\"0.5\",\"offset_edges\":\"round\"", 15593.5280245,
        4995.62610266,
      ),
      (
        bar_corners, "20", "\"offset\":\"0.5\",\"offset_edges\":\"round\",\"offset_radius\":\"1\"",
        15602.2772894, 4983.39822369,
      ),
      (
        bent_corners, "20", "\"offset\":\"0.5\",\"offset_edges\":\"round\"", 15451.5116162,
        5069.70961914,
      ),
      (
        bent_corners, "20", "\"offset\":\"-0.5\",\"offset_edges\":\"round\"", 15752.2049225,
        4996.8196899,
      ),
      (
        bent_corners, "3", "\"offset\":\"0.5\",\"offset_edges\":\"round\"", 15665.6089618,
        5122.53981634,
      ),
      (
        bar_corners, "20", "\"offset\":\"0.5\",\"offset_faces\":[[4,0,12]]", 15694,
        4974.0,
      ),
    ] {
    let (corners, height, more, v, a) = row
    let model = cleared(corners, height, more)
    made(model, 3)
    guard model.own_bodies() is [block] && block.shape.brep is Some(brep) else {
      fail("not one body")
    }
    let (volume, area) = @boolean.measure(brep) catch {
      _ => {
        let m = @tess.measure(brep)
        (m.volume, m.area)
      }
    }
    near(volume, v)
    near(area, a)
  }
}

///|
test "a clearance that can't be" {
  let said = (more : String) => {
    cleared(bar_corners, "20", more).features()[3].reason().unwrap_or("")
  }
  assert_eq(
    said("\"offset\":\"0.5\",\"offset_radius\":\"1\""),
    "a rounding radius is only for an offset with round edges",
  )
  assert_eq(
    said("\"offset\":\"0.5\",\"offset_faces\":[[9,0,12]]"),
    "no tool face at (9.000, 0.000, 12.000) to offset",
  )
}
