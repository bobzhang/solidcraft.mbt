// Conversions that leave a narrow strip between a window and an edge cut open: what both cuts take
// of it is gone. Volumes, areas and centres are the answers of SolidCraft 0.70.0.

///|
/// A box `length` by 52 by 16 with a window `opening` long from x = 12, bent along its left edge and
/// open at the top, against the app's volume, area and centre.
fn strip_as_app(
  length : Double,
  opening : Double,
  volume : Double,
  area : Double,
  centre : (Double, Double, Double),
) -> Unit raise {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":20,"params":[],
        #|"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},
        #|"features":[
        #|{"id":1,"name":"S1","type":"box","corner":[0,0,0],"length":"LONG","width":"52","height":"16","operation":"new_body","body_names":["P"],"suppressed":false},
        #|{"id":2,"name":"S2","type":"box","corner":[12,12,-5],"length":"OPEN","width":"28","height":"26","operation":"new_body","body_names":["C"],"suppressed":false},
        #|{"id":3,"name":"S3","type":"combine","target":"P","tools":["C"],"keep_tools":false,"operation":"cut","suppressed":false},
        #|{"id":9,"name":"S9","type":"sheet_surface_convert","body":"P","bends":[[0,26,0]],"skip":[[5,26,16]],"suppressed":false}]}
      )
      .replace(old="LONG", new=length.to_string())
      .replace(old="OPEN", new=opening.to_string()),
    ),
  )
  guard! model.features()[3].reason() is None
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-6 * volume)
  assert_true((m.area - area).abs() < 1.0e-6 * area)
  assert_true((m.centre.x - centre.0).abs() < 1.0e-4)
  assert_true((m.centre.y - centre.1).abs() < 1.0e-4)
  assert_true((m.centre.z - centre.2).abs() < 1.0e-4)
  assert_eq(brep.faces.length(), 68)
}

///|
test "a strip wider than its two cuts" {
  strip_as_app(
    88.0,
    69,
    13339.155015143799,
    16264.86748610526,
    (42.98989502719043, 26.000000000000004, 8.172387721112537),
  )
}

///|
test "a strip narrower than its two cuts" {
  strip_as_app(
    88.0,
    71.68,
    13440.450608591356,
    16262.09956442088,
    (43.395298607171256, 26.000000000000004, 8.205736927402423),
  )
}

///|
test "a strip hardly wider than the sheet is thick twice" {
  strip_as_app(
    88.0,
    72,
    13455.605808591352,
    16278.004571061041,
    (43.454201113956714, 26.000000000000004, 8.208045661977518),
  )
}

///|
test "the box made shorter" {
  strip_as_app(
    80.0,
    64,
    12484.625144527357,
    15115.023906997041,
    (39.495793732031984, 26.000000000000004, 8.206874832383038),
  )
}

///|
/// A box 88 by 52 by 16 bent at both ends of its bottom, whose window from x = 20 to 60 cuts the
/// bottom in two: against the app's volume, area and box, with `more` steps after it.
fn halves_as_app(
  more : String,
  volume : Double,
  area : Double,
  size : (Double, Double, Double),
) -> Unit raise {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":30,"params":[],
        #|"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},
        #|"features":[
        #|{"id":1,"name":"S1","type":"box","corner":[0,0,0],"length":"88","width":"52","height":"16","operation":"new_body","body_names":["P"],"suppressed":false},
        #|{"id":2,"name":"S2","type":"box","corner":[20,4.5,-5],"length":"40","width":"43","height":"26","operation":"new_body","body_names":["C"],"suppressed":false},
        #|{"id":3,"name":"S3","type":"combine","target":"P","tools":["C"],"keep_tools":false,"operation":"cut","suppressed":false},
        #|{"id":9,"name":"S9","type":"sheet_surface_convert","body":"P","bends":[[0,26,0],[88,26,0]],"skip":[[10,26,16]],"suppressed":false}MORE]}
      ).replace(old="MORE", new=more),
    ),
  )
  guard! model.features().all(f => f.reason() is None)
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-6 * volume)
  assert_true((m.area - area).abs() < 1.0e-6 * area)
  assert_true((m.max.x - m.min.x - size.0).abs() < 1.0e-4)
  assert_true((m.max.y - m.min.y - size.1).abs() < 1.0e-4)
  assert_true((m.max.z - m.min.z - size.2).abs() < 1.0e-4)
}

///|
test "a window that cuts the bottom in two" {
  halves_as_app("", 13925.970918797659, 16168.189799913747, (88, 52, 16))
}

///|
test "both halves of a bottom, unfolded" {
  halves_as_app(
    ",{\"id\":20,\"name\":\"S20\",\"type\":\"sheet_unfold\",\"suppressed\":false,\"body\":\"P\"}",
    13838.016787396551,
    16075.963102504233,
    (572.942422896, 45.17157287599999, 2),
  )
}
