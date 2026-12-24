// Perforated sheets whose outlines have splines in them. New in this port: SolidCraft 0.70.0 gave the
// volumes and areas.

///|
/// The one body of a design with a sheet rule of its own.
fn perforated_gives(
  rule : String,
  features : String,
  volume : Double,
  area : Double,
) -> Unit raise {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"M\",\"rules\":[\{rule}]},\"features\":[\{features.split("\n").map(l => l.to_owned()).join(",")}]}",
    ),
  )
  guard! model.bodies() is [b]
  guard! b.brep is Some(brep)
  let m = @tess.measure(brep)
  let (v, a) = match b.holes {
    Some(h) => (m.volume - h.volume, m.area + h.area)
    None => (m.volume, m.area)
  }
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-9 * b
  if !(near(v, volume) && near(a, area)) {
    fail("\{v} \{a}")
  }
}

///|
test "perforations keep inside an outline with a spline" {
  perforated_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[68,21.0],"fixed":false},{"id":"q3","pos":[51,42.0],"fixed":false},{"id":"q4","pos":[60,63],"fixed":false},{"id":"q5","pos":[0,63],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false,"control":true,"degree":3},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[0,31.5,0]],"height":"15","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"3","pitch":"9"}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    8263.32209361,
    9552.6248155,
  )
  perforated_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[77,0],"fixed":false},{"id":"q2","pos":[96,19.666666666666668],"fixed":false},{"id":"q3","pos":[68,39.333333333333336],"fixed":false},{"id":"q4","pos":[77,59],"fixed":false},{"id":"q5","pos":[0,59],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[0,29.5,0]],"height":"15","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"3","pitch":"9"}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    5119.11996933,
    11100.5838835,
  )
  perforated_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[73,0],"fixed":false},{"id":"q2","pos":[86,20.666666666666668],"fixed":false},{"id":"q3","pos":[64,41.333333333333336],"fixed":false},{"id":"q4","pos":[73,62],"fixed":false},{"id":"q5","pos":[0,62],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[0,31.0,0]],"height":"15","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"2","pitch":"7"}
    ),
    10107.9465528,
    11988.0953462,
  )
  perforated_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[86,0],"fixed":false},{"id":"q2","pos":[103,17.333333333333332],"fixed":false},{"id":"q3","pos":[77,34.666666666666664],"fixed":false},{"id":"q4","pos":[86,52],"fixed":false},{"id":"q5","pos":[0,52],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"2","pitch":"7"}
    ),
    4324.40990806,
    9534.73628891,
  )
}
