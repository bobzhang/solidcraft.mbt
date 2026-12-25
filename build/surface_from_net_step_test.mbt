// Surface from Net: the step around `surfaces/net_sheet.mbt`, on the refusals the app gives.

///|
fn net_step(id : Int32, net : String, body : String) -> String {
  "{\"id\":\{id},\"name\":\"Net\{id}\",\"type\":\"surface_from_net\",\"net\":\{net},\"body_names\":[\"\{body}\"]}"
}

///|
test "a surface from a net is a sheet other steps can use" {
  let flat = "\"control_points\":[[[0,0,0],[0,10,0]],[[20,0,0],[20,10,0]]]"
  let model = @build.Model::open(
    design([
      net_step(1, "{\"degree\":{\"u\":1,\"v\":1},\{flat}}", "Flat"),
      net_step(
        2,
        "{\"degree\":{\"u\":1,\"v\":1},\{flat},\"weights\":[[1,1],[2,2]]}",
        "Weighted",
      ),
      "{\"id\":3,\"name\":\"Wall\",\"type\":\"thicken\",\"bodies\":[\"Flat\"],\"thickness\":\"2\",\"operation\":\"new_body\",\"body_names\":[\"Plate\"]}",
      net_step(4, "{\"degree\":{\"u\":2,\"v\":1},\{flat}}", "Few"),
      net_step(
        5, "{\"degree\":{\"u\":1,\"v\":1},\"control_points\":[[[0,0,0],[0,10,0]],[[20,0,0]]]}",
        "Ragged",
      ),
      net_step(
        6, "{\"degree\":{\"u\":1,\"v\":1},\"control_points\":[[[0,0,0],[5,0,0]],[[10,0,0],[20,0,0]]]}",
        "Line",
      ),
    ]),
  )
  assert_eq(failures(model), [
    "Surface from Net: 2 control points along u for degree 2: at least 2 and degree + 1 are needed (count)",
    "Surface from Net: ragged B-spline surface (ragged)", "Surface from Net: the surface spans no area: its control points lie on one point or one curve (degenerate)",
  ])
  for name in ["Flat", "Weighted"] {
    about(skin_area(model, name), 200.0, 1.0e-9)
  }
  // 2 × 20 × 10 on both sides, and the walls of 2 round it.
  about(skin_area(model, "Plate"), 520.0, 1.0e-9)
}
