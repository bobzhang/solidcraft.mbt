// The openings of countersinks in the flat pattern's file, by the original's own flat pattern.

///|
/// A plate 200 by 100, `thick` mm thick, with a flange along its edge at x = 200 and `steps` after.
fn plate_with(thick : String, steps : String) -> @build.Model raise {
  let corners = [(0, 0), (200, 0), (200, 100), (0, 100)]
  let points = Array::makei(4, i => {
    "{\"id\":\"p\{i + 1}\",\"pos\":[\{corners[i].0},\{corners[i].1}],\"fixed\":false}"
  })
  let curves = Array::makei(4, i => {
    "{\"id\":\"l\{i + 1}\",\"type\":\"line\",\"a\":\{i + 1},\"b\":\{(i + 1) % 4 + 1},\"construction\":false}"
  })
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/95\",\"name\":\"t\",\"units\":\"mm\",\"params\":[],\"next_id\":90,\"next_component_color_index\":0,\"sheet\":{\"active\":\"AL2\",\"rules\":[{\"name\":\"AL2\",\"thickness\":\"\{thick} mm\",\"bend_radius\":\"2 mm\",\"k_factor\":\"0.44\",\"gap\":\"2 mm\",\"hem_gap\":\"0.01 mm\",\"relief_width\":\"Thickness\",\"relief_depth\":\"Thickness * 0.5\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\"}]},\"features\":[" +
      "{\"id\":1,\"name\":\"Sk1\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"l\":4,\"p\":4},\"curves\":[" +
      curves.join(",") +
      "],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]}," +
      points.join(",") +
      "]}},{\"id\":2,\"name\":\"base\",\"type\":\"sheet_base\",\"suppressed\":false,\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"P\"],\"flip\":false}," +
      "{\"id\":3,\"name\":\"flange\",\"type\":\"sheet_flange\",\"suppressed\":false,\"edges\":[[200,50,\{thick}]],\"edge_names\":[\"F2:side:l2|F2:top\"],\"height\":\"30\",\"angle\":\"90 deg\",\"position\":\"inside\"}," +
      steps +
      "]}",
    ),
  )
}

///|
test "a countersink deeper than the sheet is cut as wide as it opens" {
  let hole = "{\"id\":5,\"name\":\"hole5\",\"type\":\"hole\",\"suppressed\":false,\"position\":[50,50,2],\"direction\":[0,0,-1],\"diameter\":\"4\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"9\",\"cs_angle\":\"90 deg\"}}"
  guard plate_with("2", hole).flat_drawing("P") is Ok(flat) else {
    fail("no flat")
  }
  let text = @sheetfile.export_dxf("P", flat, @sheetfile.Options::read({})).text
  // Of the one circle: its layer is CUT and its radius, group 40, 2.5.
  let lines = text.split("\n").map(l => l.trim().to_owned()).collect()
  let circles = []
  for i in 0..<lines.length() {
    if lines[i] == "0" && lines.get(i + 1) == Some("CIRCLE") {
      let mut k = i + 2
      let mut layer = ""
      let mut radius = ""
      while k + 1 < lines.length() && lines[k] != "0" {
        match lines[k] {
          "8" => layer = lines[k + 1]
          "40" => radius = lines[k + 1]
          _ => ()
        }
        k += 2
      }
      circles.push((layer, radius))
    }
  }
  assert_true(circles == [("CUT", "2.5")])
}
