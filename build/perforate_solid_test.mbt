// Perforations cut into the solid (`cut: model`), those within a sketch, and what later steps make of
// them. New in this port: SolidCraft 0.70.0 gave the volumes, areas, counts of faces and messages.

///|
/// A 100 x 60 x 2 sheet, and the steps that follow it.
fn bored_model(steps : String) -> @build.Model raise {
  let features = [
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[100,0],"fixed":false},{"id":"q2","pos":[100,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
    ),
    (
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
    ),
  ]
  for l in steps.split("\n") {
    features.push(l.to_owned())
  }
  let rule =
    #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.4","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"M\",\"rules\":[\{rule}]},\"features\":[\{features.join(",")}]}",
    ),
  )
}

///|
/// The bodies have these volumes, areas (perforations taken off) and faces, and the steps say this.
fn bored_gives(
  what : String,
  steps : String,
  bodies : Array[(Double, Double, Int32)],
  said : Array[String],
) -> Unit raise {
  let model = bored_model(steps)
  let got = []
  for b in model.bodies() {
    guard! b.brep is Some(brep)
    let m = @tess.measure(brep)
    let (v, a) = match b.holes {
      Some(h) => (m.volume - h.volume, m.area + h.area)
      None => (m.volume, m.area)
    }
    // Counted as shown, the two halves of a round wall as one.
    let n = @counts.merged(brep, keep=@build.split_lines(brep, b.faces))
    got.push((v, a, n.faces))
  }
  let near = (a : Double, b : Double) => (a - b).abs() <= 2.0e-9 * b
  if got.length() != bodies.length() ||
    !got
    .zip(bodies)
    .all(p => near(p.0.0, p.1.0) && near(p.0.1, p.1.1) && p.0.2 == p.1.2) {
    fail("\{what}: \{got.map(b => "\{b.0} \{b.1} \{b.2}").join(", ")}")
  }
  let out = []
  for f in model.features() {
    match f.outcome {
      Failed(why) => out.push(why)
      NotCovered(why) => fail("\{what}: \{f.name}: \{why}")
      _ => out.append(f.notes)
    }
  }
  assert_eq(out, said)
}

///|
test "perforations cut into the solid" {
  bored_gives(
    "plate",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
    ),
    [(9587.256842043025, 12639.99999999989, 102)],
    [],
  )
  bored_gives(
    "square",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model","pattern":"square"}
    ),
    [(9888.849736787743, 12640.0, 90)],
    [],
  )
  bored_gives(
    "tiny",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"4.01","margin":"0.01","cut":"model"}
    ),
    [(1745.84157868293, 12639.999999999967, 414)],
    [],
  )
  bored_gives(
    "none",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"50","pitch":"51","margin":"10","cut":"model"}
    ),
    [(12000.0, 12640.0, 6)],
    [],
  )
  bored_gives(
    "two_apart",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"32","margin":"2","cut":"model","pattern":"square"}
      #|{"id":5,"name":"S5","type":"sheet_perforate","suppressed":false,"diameter":"1","pitch":"32","margin":"14","cut":"model","pattern":"square"}
    ),
    [(11844.491163647308, 12654.137166941153, 15)],
    [],
  )
  bored_gives(
    "two_plain",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_perforate","suppressed":false,"diameter":"3","pitch":"7","margin":"2","cut":"annotate"}
    ),
    [(7862.522475222233, 13214.911455606823, 102)],
    [],
  )
  bored_gives(
    "bead_clear",
    (
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a","pos":[30,31],"fixed":false},{"id":"b","pos":[70,31],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"sheet_bead","suppressed":false,"sketch":5,"curves":["l0"],"depth":"3","width":"10","angle":"45 deg","base_radius":"0.5","end_length":"4","flip":true,"body":"P"}
      #|{"id":8,"name":"S8","type":"sheet_perforate","suppressed":false,"diameter":"3","pitch":"47","margin":"3","cut":"model","pattern":"square"}
    ),
    [(12114.652657732648, 12830.05088135411, 36)],
    [],
  )
  bored_gives(
    "unfold",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    [(9587.256842043025, 12639.99999999989, 102)],
    [],
  )
  bored_gives(
    "mirror",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"mirror","suppressed":false,"features":[],"bodies":["P"],"plane":{"type":"origin","name":"XZ"},"body_names":["Q"]}
    ),
    [
      (9587.256842043025, 12639.99999999989, 102),
      (9587.256842043025, 12639.99999999989, 102),
    ],
    [],
  )
  bored_gives(
    "scale2",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"scale","suppressed":false,"bodies":["P"],"factor":"2"}
    ),
    [(76698.0547363442, 50559.99999999956, 102)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
    ],
  )
}

///|
test "what no such perforation may be" {
  bored_gives(
    "small",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"0.005","cut":"model"}
    ),
    [(12000.0, 12640.0, 6)],
    [
      "a perforation cut into the solid keeps its holes clear of the sheet's edges, cut-outs and bends: give it a margin of at least 0.01 mm (margin 0.005)",
    ],
  )
  bored_gives(
    "two",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_perforate","suppressed":false,"diameter":"3","pitch":"7","margin":"2","cut":"model"}
    ),
    [(9587.256842043025, 12639.99999999989, 102)],
    [
      "the perforations F4 and F5 are both cut into the solid and their holes meet: keep their fields apart",
    ],
  )
  bored_gives(
    "bead",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a","pos":[30,31],"fixed":false},{"id":"b","pos":[70,31],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"sheet_bead","suppressed":false,"sketch":5,"curves":["l0"],"depth":"3","width":"10","angle":"45 deg","base_radius":"0.5","end_length":"4","flip":true,"body":"P"}
    ),
    [(9587.256842043025, 12639.99999999989, 102)],
    [
      "the perforation F4 is cut into the solid and a hole of it meets a bead: keep the field off the bead",
    ],
  )
  bored_gives(
    "bad",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"punch"}
    ),
    [(12000.0, 12640.0, 6)],
    ["perforation cut \"punch\": use \"annotate\" or \"model\""],
  )
}

///|
test "bends made before and after a perforation cut into the solid" {
  bored_gives(
    "flange_then",
    (
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[100,30,2]],"height":"20","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
    ),
    [(11492.21255477123, 14712.336233564423, 110)],
    [],
  )
  bored_gives(
    "then_flange",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_flange","suppressed":false,"edges":[[100,30,2]],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [(11182.534688423944, 14708.571594682817, 114)],
    [],
  )
  bored_gives(
    "then_flange_unf",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_flange","suppressed":false,"edges":[[100,30,2]],"height":"20","angle":"90 deg","position":"inside"}
      #|{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    [(11152.920548183534, 14673.380484659885, 110)],
    [],
  )
  bored_gives(
    "fold",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_fold","suppressed":false,"a":[50,0,2],"b":[50,60,2],"angle":"90 deg","position":"centerline","fixed":[20,30,2]}
    ),
    [(9616.866437240074, 12675.187534392044, 98)],
    [],
  )
  bored_gives(
    "fold_unf",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_fold","suppressed":false,"a":[50,0,2],"b":[50,60,2],"angle":"90 deg","position":"centerline","fixed":[20,30,2]}
      #|{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    [(9587.25684204303, 12639.999999999984, 94)],
    [],
  )
  bored_gives(
    "hem",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"sheet_hem","suppressed":false,"edges":[[100,30,2]],"length":"9"}
    ),
    [(10590.026411079238, 13893.972848541134, 106)],
    [],
  )
  bored_gives(
    "jog",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":6,"name":"Sk6","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a","pos":[50,0],"fixed":false},{"id":"b","pos":[50,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"sheet_jog","suppressed":false,"sketch":6,"curve":"l0","a":[50,0,2],"b":[50,60,2],"offset":"10","measure":"outside","angle":"45 deg","position":"start"}
    ),
    [(9617.693767072033, 12675.698664552796, 98)],
    [],
  )
}

///|
test "cuts lay a perforation in the solid out again" {
  bored_gives(
    "cut_hole",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[41.5,21.3],"fixed":false},{"id":"q1","pos":[63.7,21.3],"fixed":false},{"id":"q2","pos":[63.7,38.9],"fixed":false},{"id":"q3","pos":[41.5,38.9],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
    ),
    [(9157.675219245086, 12017.75999999991, 92)],
    [],
  )
  bored_gives(
    "cut_edge",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[80,-5],"fixed":false},{"id":"q1","pos":[110,-5],"fixed":false},{"id":"q2","pos":[110,33],"fixed":false},{"id":"q3","pos":[80,33],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
    ),
    [(8568.849736787646, 11319.999999999904, 92)],
    [],
  )
  bored_gives(
    "cut_part",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[48,-5],"fixed":false},{"id":"q1","pos":[52,-5],"fixed":false},{"id":"q2","pos":[52,65],"fixed":false},{"id":"q3","pos":[48,65],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
    ),
    [(9308.318771872782, 12384.000000000033, 56)],
    [],
  )
  bored_gives(
    "cut_part_before",
    (
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[48,-5],"fixed":false},{"id":"q1","pos":[52,-5],"fixed":false},{"id":"q2","pos":[52,65],"fixed":false},{"id":"q3","pos":[48,65],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
      #|{"id":8,"name":"S8","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
    ),
    [(9308.318771872782, 12384.000000000033, 56)],
    [],
  )
  bored_gives(
    "cut_partial",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[40,20,1],"length":"20","width":"20","height":"5","operation":"cut"}
    ),
    [(9278.252674147556, 12615.293670824809, 111)],
    [],
  )
  bored_gives(
    "cut_partial_before",
    (
      #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[40,20,1],"length":"20","width":"20","height":"5","operation":"cut"}
      #|{"id":8,"name":"S8","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
    ),
    [(9278.252674147554, 12615.293670824807, 111)],
    [],
  )
  bored_gives(
    "hole",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"hole","suppressed":false,"position":[50,30,2],"direction":[0,0,-1],"diameter":"8","hole":{"type":"simple"}}
    ),
    [(9587.256842043025, 12589.73451754246, 99)],
    [],
  )
  bored_gives(
    "hole_before",
    (
      #|{"id":5,"name":"S5","type":"hole","suppressed":false,"position":[50,30,2],"direction":[0,0,-1],"diameter":"8","hole":{"type":"counterbore","cb_diameter":"14","cb_depth":"0.9"}}
      #|{"id":8,"name":"S8","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
    ),
    [(9494.050767631854, 12604.407090637445, 101)],
    [],
  )
  bored_gives(
    "tab",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[95,20],"fixed":false},{"id":"q1","pos":[120,20],"fixed":false},{"id":"q2","pos":[120,40],"fixed":false},{"id":"q3","pos":[95,40],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"sheet_tab","suppressed":false,"sketch":5,"profiles":{"type":"all"}}
    ),
    [(10261.593135899433, 13519.999999999885, 111)],
    [],
  )
  bored_gives(
    "join",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[40,20,2],"length":"20","width":"20","height":"5","operation":"join"}
    ),
    [(11587.256842043043, 13221.99166420895, 116)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
    ],
  )
  bored_gives(
    "move",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"move","suppressed":false,"bodies":["P"],"translate":["10","0","40"],"rotation":{"axis":[0,0,1],"angle":"30"}}
      #|{"id":6,"name":"S6","type":"sheet_flange","suppressed":false,"edges":[[81.60254037844388,75.98076211353316,42]],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [(9587.256842043025, 12639.99999999989, 102)],
    [
      "no free edge of the sheet lies at (81.603, 75.981, 42.000): pick one on the sheet",
    ],
  )
  bored_gives(
    "copy",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"move","suppressed":false,"bodies":["P"],"copy":true,"translate":["0","0","40"],"body_names":["Q"]}
    ),
    [
      (9587.256842043025, 12639.99999999989, 102),
      (9587.256842043025, 12639.99999999989, 102),
    ],
    [],
  )
}

///|
test "a parted sheet keeps the holes of its loose pieces" {
  bored_gives(
    "cut_part_p",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2"}
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[48,-5],"fixed":false},{"id":"q1","pos":[52,-5],"fixed":false},{"id":"q2","pos":[52,65],"fixed":false},{"id":"q3","pos":[48,65],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
    ),
    [(9308.31877187279, 12384.0, 12)],
    [],
  )
  bored_gives(
    "cut_part_before_p",
    (
      #|{"id":5,"name":"Sk5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[48,-5],"fixed":false},{"id":"q1","pos":[52,-5],"fixed":false},{"id":"q2","pos":[52,65],"fixed":false},{"id":"q3","pos":[48,65],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
      #|{"id":8,"name":"S8","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2"}
    ),
    [(9308.31877187279, 12384.0, 12)],
    [],
  )
}

///|
test "a perforation within a sketch" {
  bored_gives(
    "outline",
    (
      #|{"id":3,"name":"Sk3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[10,10],"fixed":false},{"id":"q1","pos":[60,10],"fixed":false},{"id":"q2","pos":[60,40],"fixed":false},{"id":"q3","pos":[10,40],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","sketch":3}
    ),
    [(11447.079692968196, 12640.0, 6)],
    [],
  )
  bored_gives(
    "outline_model",
    (
      #|{"id":3,"name":"Sk3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[10,10],"fixed":false},{"id":"q1","pos":[60,10],"fixed":false},{"id":"q2","pos":[60,40],"fixed":false},{"id":"q3","pos":[10,40],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model","sketch":3}
    ),
    [(11447.079692968198, 12639.99999999998, 28)],
    [],
  )
  bored_gives(
    "outline_off",
    (
      #|{"id":3,"name":"Sk3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[110,10],"fixed":false},{"id":"q1","pos":[160,10],"fixed":false},{"id":"q2","pos":[160,40],"fixed":false},{"id":"q3","pos":[110,40],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model","sketch":3}
    ),
    [(12000.0, 12640.0, 6)],
    [
      "the perforation's outline does not overlap the sheet, so it holds no holes",
    ],
  )
}

///|
/// The original leaves discs of the sheet standing where holes were that the tool took with it: here
/// a tool that takes the ring round them, and one that takes a window.
test "a cut takes the holes in its way with it" {
  let discs = "The cut takes the perforation's holes in its way with it: SolidCraft leaves the discs of the holes standing in the opening."
  bored_gives(
    "hole_cb",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"hole","suppressed":false,"position":[50,30,2],"direction":[0,0,-1],"diameter":"8","hole":{"type":"counterbore","cb_diameter":"14","cb_depth":"0.9"}}
    ),
    [(9494.050767631854, 12604.407090637445, 101)],
    [discs],
  )
  bored_gives(
    "combine_cut",
    (
      #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
      #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[41,21,-5],"length":"20","width":"17","height":"20","operation":"new_body","body_names":["T"]}
      #|{"id":6,"name":"S6","type":"combine","suppressed":false,"target":"P","tools":["T"],"keep_tools":false,"operation":"cut"}
    ),
    [(9259.115219245085, 12108.0, 92)],
    [discs],
  )
}

///|
test "the drawing has each hole once, and the walls their step's name" {
  let steps =
    #|{"id":4,"name":"S4","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","margin":"2","cut":"model"}
    #|{"id":5,"name":"S5","type":"sheet_fold","suppressed":false,"a":[50,0,2],"b":[50,60,2],"angle":"90 deg","position":"centerline","fixed":[20,30,2]}
  let model = bored_model(steps)
  guard! model.flat_drawing("P") is Ok(flat)
  assert_eq(flat.sheet.holes.map(h => h.centres.length()), [96])
  guard! model.bodies() is [b]
  // Those the bend runs through are in no solid.
  let walls = b.faces.filter(n => n.name.has_prefix("F4:perforation"))
  assert_eq(walls.length(), 2 * 88)
  guard! b.holes is Some(left)
  assert_eq(left.count, 8)
}

///|
/// A hat's holes lie in its flat where the flat lies, which its largest wall decides.
test "a perforated hat laid flat" {
  // Its walls cross the sketch from x 10 or from x 40 on.
  let centre = (first : Int32, features : String) => {
    let other = 50 - first
    let model = @build.Model::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"M\",\"rules\":[{\"name\":\"M\",\"thickness\":\"2 mm\",\"bend_radius\":\"2 mm\",\"k_factor\":\"0.4\",\"gap\":\"Thickness\",\"relief_width\":\"2 mm\",\"relief_depth\":\"1 mm\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\",\"hem_gap\":\"0.01 mm\"}]},\"features\":[{\"id\":1,\"name\":\"S1\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"p0\",\"pos\":[\{first},60],\"fixed\":false},{\"id\":\"p1\",\"pos\":[\{first},0],\"fixed\":false},{\"id\":\"p2\",\"pos\":[\{other},0],\"fixed\":false},{\"id\":\"p3\",\"pos\":[\{other},60],\"fixed\":false}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":0,\"b\":1,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"l3\",\"type\":\"line\",\"a\":2,\"b\":3,\"construction\":false}]}},\{features},{\"id\":5,\"name\":\"U5\",\"type\":\"sheet_unfold\",\"suppressed\":false,\"body\":\"P\"}]}",
      ),
    )
    guard! model.bodies() is [{ brep: Some(brep), holes, .. }]
    let m = @tess.measure(brep)
    match holes {
      Some(h) =>
        (m.centre.scale(m.volume) - h.centre.scale(h.volume)).scale(
          1.0 / (m.volume - h.volume),
        )
      None => m.centre
    }
  }
  let solid = centre(
    10,
    (
      #|{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l1","l2","l3"],"distance":"25","body_names":["P"],"symmetric":true,"flip":true},{"id":6,"name":"S6","type":"sheet_perforate","suppressed":false,"diameter":"2.4","pitch":"9","margin":"1","cut":"model","pattern":"square"}
    ),
  )
  let d = solid - @values.vec3(11.0, -11.493696702120811, 0.016864677306768255)
  assert_true(d.x * d.x + d.y * d.y + d.z * d.z < 1.0e-12)
  let noted = centre(
    40,
    (
      #|{"id":2,"name":"C2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l1","l2","l3"],"distance":"25","body_names":["P"],"symmetric":true},{"id":6,"name":"S6","type":"sheet_perforate","suppressed":false,"diameter":"3","pitch":"7","margin":"2"}
    ),
  )
  let d = noted - @values.vec3(11.0, -11.140204530662123, -0.05625716778690804)
  assert_true(d.x * d.x + d.y * d.y + d.z * d.z < 1.0e-12)
}
