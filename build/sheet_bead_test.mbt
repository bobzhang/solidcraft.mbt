// Beads of a sheet in the timeline. New in this port: each design was given to SolidCraft 0.70.0, and
// the bodies and messages here are its answers.

///|
/// The design's bodies have these names, volumes, areas and records of so many faces, edges and vertices,
/// and its steps say this.
fn bead_gives(
  text : String,
  bodies : Array[(String, Double, Double, (Int32, Int32, Int32))],
  said : Array[String],
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  let words = []
  for f in model.features() {
    if f.reason() is Some(why) {
      words.push(why.to_lower())
    } else {
      words.append(f.notes.map(n => n.to_lower()))
    }
  }
  assert_eq(words, said.map(s => s.to_lower()))
  let shown = model.bodies()
  assert_eq(shown.map(b => b.name), bodies.map(b => b.0))
  for i, b in shown {
    guard b.brep is Some(brep) else { fail("no record of \{b.name}") }
    let m = @tess.measure(brep)
    let (_, volume, area, (f, e, v)) = bodies[i]
    if (m.volume - volume).abs() > 1.0e-6 * volume ||
      (m.area - area).abs() > 1.0e-6 * area {
      fail("\{b.name}: \{m.volume}, \{m.area}")
    }
    assert_eq(
      (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
      (f, e, v),
    )
  }
}

///|
test "a bead alone" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"0.5 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[115,0],"fixed":false},{"id":"q2","pos":[115,55],"fixed":false},{"id":"q3","pos":[0,55],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[93,39],"fixed":false},{"id":"b0","pos":[22,39],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"2","width":"12","crown_width":"3","base_radius":"0.5","flip":true}],"next_id":5}
    ),
    [("P", 12763.9326, 13443.9326, (32, 84, 56))],
    [],
  )
}

///|
test "a bead in a sheet laid flat" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[139,0],"fixed":false},{"id":"q2","pos":[139,58],"fixed":false},{"id":"q3","pos":[0,58],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[89,48],"fixed":false},{"id":"b0","pos":[89,17],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"1","width":"10","crown_width":"2","margin":"5"},{"id":5,"name":"S5","type":"sheet_unfold","suppressed":false,"body":"P"}],"next_id":6}
    ),
    [("P", 12093, 16715, (6, 12, 8))],
    [],
  )
}

///|
test "a bead in a sheet laid flat and folded again" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[126,0],"fixed":false},{"id":"q2","pos":[126,65],"fixed":false},{"id":"q3","pos":[0,65],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[22,46],"fixed":false},{"id":"b0","pos":[112,46],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"3","width":"10","crown_width":"4","base_radius":"0.5","crown_radius":"2","end_length":"4","margin":"1"},{"id":5,"name":"S5","type":"sheet_unfold","suppressed":false,"body":"P"},{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P","refold":true}],"next_id":7}
    ),
    [("P", 12577.6255, 17343.1673, (32, 84, 56))],
    [],
  )
}

///|
test "a fold beside a bead" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"0.5 mm","k_factor":"0.5","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[123,0],"fixed":false},{"id":"q2","pos":[123,56],"fixed":false},{"id":"q3","pos":[0,56],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[23,39],"fixed":false},{"id":"b0","pos":[103,19],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"2","width":"15","crown_width":"3","base_radius":"0.5","end_length":"6","flip":true},{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[115,-5],"fixed":false},{"id":"b0","pos":[115,61],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":6,"name":"S6","type":"sheet_fold","suppressed":false,"sketch":5,"curve":"l0","a":[115,-5,0],"b":[115,61,0],"angle":"60","position":"centerline","stays":"left"}],"next_id":7}
    ),
    [("P", 6942.30853, 14242.6171, (40, 84, 48))],
    [],
  )
}

///|
test "a flange beside a bead" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[131,0],"fixed":false},{"id":"q2","pos":[131,90],"fixed":false},{"id":"q3","pos":[0,90],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[114,19],"fixed":false},{"id":"b0","pos":[23,19],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"2","width":"15","angle":"60 deg","base_radius":"0.5","crown_radius":"0.5","margin":"0","body":"P"},{"id":5,"name":"S5","type":"sheet_flange","suppressed":false,"edges":[[131,45,1]],"height":"15","angle":"90 deg","position":"inside"}],"next_id":6}
    ),
    [("P", 13159.9641, 26788.6406, (40, 100, 64))],
    [],
  )
}

///|
test "a hem beside a bead" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[110,0],"fixed":false},{"id":"q2","pos":[110,72],"fixed":false},{"id":"q3","pos":[0,72],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[17,55],"fixed":false},{"id":"b0","pos":[88,55],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"3","width":"12","margin":"0"},{"id":5,"name":"S5","type":"sheet_hem","suppressed":false,"edges":[[55,72,1]],"length":"5"}],"next_id":6}
    ),
    [("P", 8679.89993, 17734.9629, (40, 100, 64))],
    [],
  )
}

///|
test "a rounded corner beside a bead" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[83,0],"fixed":false},{"id":"q2","pos":[83,90],"fixed":false},{"id":"q3","pos":[0,90],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[25,60],"fixed":false},{"id":"b0","pos":[60,51],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"3","width":"15","angle":"60 deg","end_length":"6","margin":"1","body":"P"},{"id":5,"name":"S5","type":"fillet","suppressed":false,"edges":[[0,90,0.5]],"radius":"2"}],"next_id":6}
    ),
    [("P", 7570.76813, 15486.6778, (33, 87, 58))],
    [],
  )
}

///|
test "a hole beside a bead" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[113,0],"fixed":false},{"id":"q2","pos":[113,84],"fixed":false},{"id":"q3","pos":[0,84],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,2],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[96,70],"fixed":false},{"id":"b0","pos":[18,70],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"5","width":"15","angle":"45 deg","base_radius":"0.5","end_length":"4","flip":true,"body":"P"},{"id":5,"name":"S5","type":"cylinder","suppressed":false,"base":["5","6","-20"],"axis":[0,0,1],"radius":"1.5","height":"50","operation":"cut"}],"next_id":6}
    ),
    [("P", 19611.4427, 20418.2923, (34, 90, 60))],
    [],
  )
}

///|
test "beads the sheet has no room for" {
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.5","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[110,0],"fixed":false},{"id":"q2","pos":[110,88],"fixed":false},{"id":"q3","pos":[0,88],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[55,0,1]],"height":"25","angle":"90 deg","position":"outside"},{"id":4,"name":"S4","type":"cylinder","suppressed":false,"base":["70","78","-5"],"axis":[0,0,1],"radius":"3","height":"20","operation":"cut"},{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[36.666666666666664,20],"fixed":false},{"id":"b0","pos":[36.666666666666664,76],"fixed":false},{"id":"a1","pos":[24,46],"fixed":false},{"id":"b1","pos":[91,39],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false}]}},{"id":6,"name":"S6","type":"sheet_bead","suppressed":false,"sketch":5,"curves":["l0","l1"],"depth":"4","width":"12","crown_width":"4","base_radius":"1","crown_radius":"1","end_length":"4","flip":true},{"id":7,"name":"S7","type":"cylinder","suppressed":false,"base":["36.666666666666664","48","-20"],"axis":[0,0,1],"radius":"3","height":"50","operation":"cut"}],"next_id":8}
    ),
    [("P", 12412.6327, 25309.677, (18, 40, 24))],
    ["a bead's footprint meets another bead"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[128,0],"fixed":false},{"id":"q2","pos":[128,88],"fixed":false},{"id":"q3","pos":[0,88],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[64,0,1]],"height":"25","angle":"90 deg","position":"inside"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[23,39],"fixed":false},{"id":"b0","pos":[100,64],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_bead","suppressed":false,"sketch":4,"curves":["l0"],"depth":"4","width":"8","base_radius":"0.5","crown_radius":"2"},{"id":6,"name":"S6","type":"sheet_flange","suppressed":false,"edges":[[128,44,1]],"height":"17","angle":"90 deg","position":"inside"}],"next_id":7}
    ),
    [("P", 15534.6432, 31579.8827, (24, 50, 28))],
    ["a bead 8 wide leaves no crown at 45.000°, 4 deep: at least 10.4863 wide"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[84,0],"fixed":false},{"id":"q2","pos":[84,80],"fixed":false},{"id":"q3","pos":[0,80],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1.5],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[28,21],"fixed":false},{"id":"b0","pos":[56,16],"fixed":false},{"id":"a1","pos":[66,53.333333333333336],"fixed":false},{"id":"b1","pos":[23,53.333333333333336],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0","l1"],"depth":"2","width":"8","crown_width":"3","base_radius":"1","margin":"20"},{"id":5,"name":"S5","type":"sheet_flange","suppressed":false,"edges":[[84,40,1.5]],"height":"13","angle":"90 deg","position":"inside"}],"next_id":6}
    ),
    [("P", 11486.7407, 15839.9009, (66, 172, 112))],
    ["a bead lies within 20 mm of the sheet's edge"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[132,0],"fixed":false},{"id":"q2","pos":[132,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[66,0,2]],"height":"15","angle":"90 deg","position":"inside"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[20,34],"fixed":false},{"id":"b0","pos":[24,34],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_bead","suppressed":false,"sketch":4,"curves":["l0"],"depth":"4","width":"12","angle":"45 deg","margin":"0"},{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P"}],"next_id":7}
    ),
    [("P", 18904.3858, 19718.8159, (14, 28, 16))],
    ["a bead 4.0000 long is too short for its two end ramps: at least 24.9747"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[92,0],"fixed":false},{"id":"q2","pos":[92,68],"fixed":false},{"id":"q3","pos":[0,68],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[46,0,1]],"height":"18","angle":"60 deg","position":"outside"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[21,17],"fixed":false},{"id":"b0","pos":[78,17],"fixed":false},{"id":"a1","pos":[46,55],"fixed":false},{"id":"b1","pos":[51,55],"fixed":false},{"id":"a2","pos":[69,15],"fixed":false},{"id":"b2","pos":[69,54],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_bead","suppressed":false,"sketch":4,"curves":["l0","l1","l2"],"depth":"1","width":"15","end_length":"10"},{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P"}],"next_id":7}
    ),
    [("P", 7987.72623, 16333.0987, (14, 28, 16))],
    [
      "a bead 1 deep is too shallow for its radii at 45.000°: at least 1.4645 deep, or smaller radii",
    ],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.5","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[135,0],"fixed":false},{"id":"q2","pos":[135,71],"fixed":false},{"id":"q3","pos":[0,71],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[17,16],"fixed":false},{"id":"b0","pos":[116,16],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"5","width":"10","angle":"75 deg","base_radius":"1","end_length":"15","flip":true,"body":"P"}],"next_id":5}
    ),
    [("P", 20174.824, 20998.824, (32, 84, 56))],
    ["a bead 5 deep is deeper than a third of its width (3.3333)"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.5","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[103,0],"fixed":false},{"id":"q2","pos":[103,86],"fixed":false},{"id":"q3","pos":[0,86],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"cylinder","suppressed":false,"base":["77","53","-5"],"axis":[0,0,1],"radius":"2","height":"20","operation":"cut"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[23,65],"fixed":false},{"id":"b0","pos":[113,65],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_bead","suppressed":false,"sketch":4,"curves":["l0"],"depth":"4","width":"10","crown_radius":"2","body":"P"},{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P"},{"id":7,"name":"S7","type":"sheet_unfold","suppressed":false,"body":"P","refold":true}],"next_id":8}
    ),
    [("P", 8845.43363, 18081.4336, (8, 18, 12))],
    ["a bead's centreline must lie on a face of a planar panel of the sheet"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[98,0],"fixed":false},{"id":"q2","pos":[98,54],"fixed":false},{"id":"q3","pos":[0,54],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"cylinder","suppressed":false,"base":["27","31","-5"],"axis":[0,0,1],"radius":"3","height":"20","operation":"cut"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[18,19],"fixed":false},{"id":"b0","pos":[78,38],"fixed":false},{"id":"a1","pos":[71,40],"fixed":false},{"id":"b1","pos":[28,24],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_bead","suppressed":false,"sketch":4,"curves":["l0","l1"],"depth":"3","width":"8","angle":"50 deg","crown_radius":"0.5"},{"id":6,"name":"S6","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[66,-5],"fixed":false},{"id":"b0","pos":[66,59],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":7,"name":"S7","type":"sheet_fold","suppressed":false,"sketch":6,"curve":"l0","a":[66,-5,0],"b":[66,59,0],"angle":"60","position":"centerline","stays":"left"}],"next_id":8}
    ),
    [("P", 5267.11859, 10857.2124, (16, 34, 20))],
    ["a bead's footprint meets a cut-out"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[134,0],"fixed":false},{"id":"q2","pos":[134,62],"fixed":false},{"id":"q3","pos":[0,62],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0.75],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[14,33],"fixed":false},{"id":"b0","pos":[106,33],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"2","width":"12","angle":"60 deg","base_radius":"0.5","crown_radius":"0.5","end_length":"6"},{"id":5,"name":"S5","type":"cylinder","suppressed":false,"base":["4","6","-20"],"axis":[0,0,1],"radius":"3","height":"50","operation":"cut"}],"next_id":6}
    ),
    [("P", 12419.5885, 17175.7257, (8, 18, 12))],
    ["a bead's centreline must lie on a planar panel of a sheet"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.5","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[100,0],"fixed":false},{"id":"q2","pos":[100,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"cylinder","suppressed":false,"base":["65","23","-5"],"axis":[0,0,1],"radius":"5","height":"20","operation":"cut"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[15,38],"fixed":false},{"id":"b0","pos":[78,38],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_bead","suppressed":false,"sketch":4,"curves":["l0"],"depth":"3","width":"15","crown_width":"2","base_radius":"3","crown_radius":"0.5","end_length":"10"},{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P"}],"next_id":7}
    ),
    [("P", 5921.46018, 12194.3363, (8, 18, 12))],
    ["a bead lies within 3 mm of a cut-out"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.5","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[95,0],"fixed":false},{"id":"q2","pos":[95,69],"fixed":false},{"id":"q3","pos":[0,69],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[47.5,0,1.5]],"height":"21","angle":"90 deg","position":"outside"},{"id":4,"name":"S4","type":"cylinder","suppressed":false,"base":["85","58","-5"],"axis":[0,0,1],"radius":"5","height":"20","operation":"cut"},{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1.5],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[26,37],"fixed":false},{"id":"b0","pos":[67,26],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":6,"name":"S6","type":"sheet_bead","suppressed":false,"sketch":5,"curves":["l0"],"depth":"3","width":"15","end_length":"4","flip":true},{"id":7,"name":"S7","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1.5],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[20,10],"fixed":false},{"id":"b0","pos":[75,10],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":8,"name":"S8","type":"sheet_bead","suppressed":false,"sketch":7,"curves":["l0"],"depth":"2","width":"8"}],"next_id":9}
    ),
    [("P", 13059.8596, 18017.7291, (68, 178, 116))],
    ["a bead lies within 4.5 mm of another bead"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.5","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[120,0],"fixed":false},{"id":"q2","pos":[120,59],"fixed":false},{"id":"q3","pos":[0,59],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[60,0,2]],"height":"21","angle":"90 deg","position":"inside"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[21,14],"fixed":false},{"id":"b0","pos":[99,14],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_bead","suppressed":false,"sketch":4,"curves":["l0"],"depth":"2","width":"12","crown_width":"4","crown_radius":"2"}],"next_id":6}
    ),
    [("P", 18646.7203, 19435.2867, (40, 100, 64))],
    ["a bead lies within 6 mm of the sheet's edge"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[119,0],"fixed":false},{"id":"q2","pos":[119,54],"fixed":false},{"id":"q3","pos":[0,54],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,1],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[32,13],"fixed":false},{"id":"b0","pos":[32,44],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0"],"depth":"5","width":"15","angle":"75 deg","end_length":"4","crown_width":"3"},{"id":5,"name":"S5","type":"sheet_unfold","suppressed":false,"body":"P"}],"next_id":6}
    ),
    [("P", 6426, 13198, (6, 12, 8))],
    ["a bead takes its flanks' angle or its crown width, not both"],
  )
  bead_gives(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[129,0],"fixed":false},{"id":"q2","pos":[129,88],"fixed":false},{"id":"q3","pos":[0,88],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"a0","pos":[106,54],"fixed":false},{"id":"b0","pos":[26,36],"fixed":false},{"id":"a1","pos":[17,58.666666666666664],"fixed":false},{"id":"b1","pos":[108,58.666666666666664],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false}]}},{"id":4,"name":"S4","type":"sheet_bead","suppressed":false,"sketch":3,"curves":["l0","l1"],"depth":"2","width":"8","crown_width":"20","margin":"0"},{"id":5,"name":"S5","type":"sheet_hem","suppressed":false,"edges":[[64.5,88,1.5]],"length":"5"}],"next_id":6}
    ),
    [("P", 18163.2456, 24886.2615, (14, 28, 16))],
    ["a bead's crown width (20) must be at least 0 and less than its width (8)"],
  )
}
