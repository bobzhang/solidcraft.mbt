// What a drawing of a flat pattern holds. New in this port: SolidCraft 0.70.0 gave the numbers, but
// for the letters'.

///|
fn places4(x : Double) -> String {
  let n = (x.abs() * 10000.0).round().to_int64()
  let whole = (n / 10000L).to_string()
  let part = (n % 10000L).to_string()
  let mut part = "0".repeat(4 - part.length()) + part
  while part.has_suffix("0") {
    part = part[:part.length() - 1].to_owned()
  }
  let sign = if x < 0.0 && n > 0L { "-" } else { "" }
  if part == "" {
    sign + whole
  } else {
    sign + whole + "." + part
  }
}

///|
fn corner_at(p : @values.Vec2) -> String {
  "(\{places4(p.x)},\{places4(p.y)})"
}

///|
fn extent_of(r : @values.Region2) -> String {
  let b = @profile.Region2Geom::bounds(r)
  "\{corner_at(b.min)} to \{corner_at(b.max)}"
}

///|
fn drawn_flat(
  rule : String,
  features : String,
) -> @build.FlatDrawing raise Error {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"M\",\"rules\":[\{rule}]},\"features\":[\{features.split("\n").map(l => l.to_owned()).join(",")}]}",
    ),
  )
  match model.flat_drawing("P") {
    Ok(d) => d
    Err(why) => fail(why)
  }
}

///|
fn told_flat(d : @build.FlatDrawing) -> String {
  let way = (up : Bool) => if up { "up" } else { "down" }
  let turn = 180.0 / 3.141592653589793
  [
    ..d.sheet.bends.map(b => {
      "bend \{b.number} \{places4(b.angle * turn)} \{way(b.up)} \{corner_at(b.start)} to \{corner_at(b.end)}"
    }),
    ..d.sheet.regions.map(r => "piece " + extent_of(r)),
    ..d.sheet.slits.map(s => "slit \{corner_at(s.0)} to \{corner_at(s.1)}"),
    ..d.pockets.map(p => {
      "pocket \{extent_of(p.region)} \{places4(p.z0)}..\{places4(p.z1)}"
    }),
    ..d.sheet.beads.map(b => {
      "bead \{corner_at(b.start)} to \{corner_at(b.end)} \{way(b.up)} " +
      b.footprint.map(corner_at).join(" ")
    }),
    ..d.labels.map(r => "letter \{extent_of(r)} \{r.holes.length()}"),
    ..d.left_out.map(w => "left out: " + w),
  ].join("\n")
}

///|
test "a pocket and a flange are drawn flat" {
  let d = drawn_flat(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[90,0],"fixed":false},{"id":"q2","pos":[90,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[20,15],"fixed":false},{"id":"q1","pos":[45,15],"fixed":false},{"id":"q2","pos":[45,35],"fixed":false},{"id":"q3","pos":[20,35],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"extrude","sketch":3,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"negative","distance":"0.6"}}
      #|{"id":5,"name":"S5","type":"sheet_flange","edges":[[90,25,2]],"height":"15","angle":"90 deg","position":"inside","flip":true}
    ),
  )
  assert_eq(
    told_flat(d),
    (
      #|bend 1 90 down (87.66,0) to (87.66,50)
      #|piece (0,0) to (100.3199,50)
      #|pocket (20,15) to (45,35) 1.4..2
    ),
  )
}

///|
test "a flange torn from its panel leaves slits" {
  let d = drawn_flat(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm","bend_relief_shape":"tear"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[90,0],"fixed":false},{"id":"q2","pos":[90,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[90,25,0]],"height":"15","angle":"60 deg","position":"inside","flip":false,"start_setback":"10","end_setback":"12"}
    ),
  )
  assert_eq(
    told_flat(d),
    (
      #|bend 1 60 down (88.8516,10) to (88.8516,38)
      #|piece (0,0) to (102.7032,50)
      #|slit (86.1132,38) to (102.7032,38)
      #|slit (86.1132,10) to (90,10)
    ),
  )
}

///|
test "a bead is drawn by its axis and its footprint" {
  let d = drawn_flat(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[90,0],"fixed":false},{"id":"q2","pos":[90,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[20,20],"fixed":false},{"id":"q1","pos":[70,28],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"sheet_bead","sketch":3,"curves":["l0"],"depth":"4","width":"16","angle":"50 deg","end_length":"10","body":"P"}
    ),
  )
  assert_eq(
    told_flat(d),
    (
      #|piece (0,0) to (90,50)
      #|bead (20,20) to (70,28) down (21.1474,11.6096) (71.5278,19.6705) (68.8526,36.3904) (18.4722,28.3295)
    ),
  )
}

///|
test "the flat of a recognized body lies as the plane of its largest face does" {
  let d = drawn_flat(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"3 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[4.5,0],"fixed":false},{"id":"q1","pos":[90,0],"fixed":false},{"id":"q2","pos":[90,1.5],"fixed":false},{"id":"q3","pos":[4.5,1.5],"fixed":false},{"id":"q4","pos":[1.5,4.5],"fixed":false},{"id":"q5","pos":[1.5,40],"fixed":false},{"id":"q6","pos":[0,40],"fixed":false},{"id":"q7","pos":[0,4.5],"fixed":false},{"id":"q8","pos":[4.5,4.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":4,"b":5,"construction":false},{"id":"l4","type":"line","a":5,"b":6,"construction":false},{"id":"l5","type":"line","a":6,"b":7,"construction":false},{"id":"a0","type":"arc","c":8,"a":4,"b":3,"construction":false},{"id":"a1","type":"arc","c":8,"a":7,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"57"},"operation":"new_body","body_names":["P"]}
      #|{"id":3,"name":"S3","type":"box","corner":[-5,0,-5.5],"length":"16.5","width":"5","height":"12.5","operation":"new_body","body_names":["C"]}
      #|{"id":4,"name":"S4","type":"combine","target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_recognize","body":"P"}
      #|{"id":20,"name":"S20","type":"sheet_unfold","body":"P"}
    ),
  )
  assert_eq(
    told_flat(d),
    (
      #|bend 1 90 down (1.6254,5) to (1.6254,57)
      #|piece (-36.7491,0) to (90,57)
    ),
  )
}

///|
test "of the cut-outs the letters are told apart" {
  let d = drawn_flat(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[90,0],"fixed":false},{"id":"q2","pos":[90,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"links":[{"kind":"text","source":{"type":"text","text":"A","at":[20,10],"height":20,"angle":0},"id":"j1"}],"points":[{"id":"q0","pos":[20,10],"fixed":false},{"id":"q1","pos":[40,10],"fixed":false},{"id":"q2","pos":[30,30],"fixed":false},{"id":"q3","pos":[26,13],"fixed":false},{"id":"q4","pos":[34,13],"fixed":false},{"id":"q5","pos":[30,22],"fixed":false},{"id":"q6","pos":[60,10],"fixed":false},{"id":"q7","pos":[70,10],"fixed":false},{"id":"q8","pos":[65,20],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false,"link":"j1"},{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"},{"id":"l2","type":"line","a":2,"b":0,"construction":false,"link":"j1"},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"link":"j1"},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"link":"j1"},{"id":"l5","type":"line","a":5,"b":3,"construction":false,"link":"j1"},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":8,"construction":false},{"id":"l8","type":"line","a":8,"b":6,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"extrude","sketch":3,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"100"}}
      #|{"id":5,"name":"S5","type":"hole","position":[80.0,40.0,2],"direction":[0.0,0.0,-1],"diameter":"5","hole":{"type":"countersink","cs_diameter":"7","cs_angle":"90 deg"}}
    ),
  )
  assert_eq(
    told_flat(d),
    (
      #|piece (0,0) to (90,50)
      #|piece (26,13) to (34,22)
      #|letter (20,10) to (40,30) 1
      #|left out: a countersink or another recess in `P` without a flat floor over all of it
    ),
  )
}

///|
test "loose pieces as large as each other that lean two ways are told" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"cham","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"3 mm","bend_radius":"0.5 mm","k_factor":"0.44","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"58","width":"67","height":"36","operation":"new_body","body_names":["P"]},{"id":2,"name":"S2","type":"chamfer","suppressed":false,"edges":[[58,67,18.0],[0,67,18.0]],"distance":"8"},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[29.0,0,0]],"skip":[[29.0,33.5,36]]}]}
      ),
    ),
  )
  guard! model.flat_drawing("P") is Ok(drawing)
  assert_eq(drawing.sheet.regions.length(), 6)
  inspect(
    drawing.left_out.join("; "),
    content="which of the loose pieces of `P`, as large as each other, comes first: they may lie the other way round",
  )
}
