// Recognised rolls: crates/engine/src/cmd/sheet_recognize_tests.rs (the helical seam), and
// pockets and bosses on rolls with the numbers of the SolidCraft app.

///|
/// The body's volume and area, and what is noted at the step that recognises it.
fn recognised_roll(text : String) -> (Double, Double, String) raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  let said = []
  for f in model.features() {
    assert_eq(f.reason(), None)
    said.append(f.notes)
  }
  (m.volume, m.area, said.join("; "))
}

///|
fn as_solidcraft(
  text : String,
  volume : Double,
  area : Double,
  says : String,
) -> Unit raise {
  let (v, a, note) = recognised_roll(text)
  assert_true((v - volume).abs() <= 1.0e-6 * volume)
  assert_true((a - area).abs() <= 1.0e-6 * area)
  assert_true(note.contains(says))
}

///|
test "a pocket in a roll is cut all through, as SolidCraft does" {
  // f160276
  as_solidcraft(
    (
      #|{"format":"solidcraft/99","name":"f160276","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"1.5","k_factor":"0.44","bend_radius":"1.5"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0.0,36.5],"fixed":false},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[25.809397513308987,62.30939751330898],"fixed":false},{"id":"p3","pos":[0.0,1.5],"fixed":false},{"id":"p4","pos":[24.748737341529164,61.24873734152916],"fixed":false}],"curves":[{"id":"c0","type":"arc","c":0,"a":1,"b":2,"construction":false},{"id":"c1","type":"arc","c":0,"a":3,"b":4,"construction":false},{"id":"c2","type":"line","a":1,"b":3,"construction":false},{"id":"c3","type":"line","a":2,"b":4,"construction":false}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":5,"name":"N5","type":"box","suppressed":false,"corner":[32.22160293666197,21.032054718674225,12.5],"length":"3","width":"3","height":"15.0","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
    ),
    4982.441161357497,
    7070.502876893,
    "cut away there all through",
  )
  // f160277
  as_solidcraft(
    (
      #|{"format":"solidcraft/99","name":"f160277","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"1.5","k_factor":"0.44","bend_radius":"3.0"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0.0,36.5],"fixed":false},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[25.809397513308987,62.30939751330898],"fixed":false},{"id":"p3","pos":[0.0,1.5],"fixed":false},{"id":"p4","pos":[24.748737341529164,61.24873734152916],"fixed":false}],"curves":[{"id":"c0","type":"arc","c":0,"a":1,"b":2,"construction":false},{"id":"c1","type":"arc","c":0,"a":3,"b":4,"construction":false},{"id":"c2","type":"line","a":1,"b":3,"construction":false},{"id":"c3","type":"line","a":2,"b":4,"construction":false}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":5,"name":"N5","type":"box","suppressed":false,"corner":[32.22160293666197,21.032054718674225,12.5],"length":"3","width":"3","height":"15.0","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
    ),
    4982.441161357499,
    7070.502876893,
    "cut away there all through",
  )
  // f160314
  as_solidcraft(
    (
      #|{"format":"solidcraft/99","name":"f160314","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2","k_factor":"0.44","bend_radius":"2"}]},"features":[{"id":1,"name":"C1","type":"cylinder","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"radius":"40","height":"40","operation":"new_body","body_names":["P"]},{"id":2,"name":"C2","type":"cylinder","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"radius":"38","height":"40","operation":"cut","targets":["P"]},{"id":3,"name":"B3","type":"box","suppressed":false,"corner":[0,-45,-1],"length":"45","width":"45","height":"42","operation":"cut","targets":["P"]},{"id":5,"name":"N5","type":"box","suppressed":false,"corner":[-41.5,-1.4999999999999951,12.5],"length":"3","width":"3","height":"15.0","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
    ),
    14614.883039339997,
    15581.718464207992,
    "cut away there all through",
  )
  // f160810
  as_solidcraft(
    (
      #|{"format":"solidcraft/99","name":"f160810","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"1.5","k_factor":"0.44","bend_radius":"3.0"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[20.0,0.0],"fixed":false},{"id":"p2","pos":[0.0,1.5],"fixed":false},{"id":"p3","pos":[20.0,1.5],"fixed":false},{"id":"p4","pos":[20.0,-2.0],"fixed":false},{"id":"p5","pos":[22.0,-1.9999999999999998],"fixed":false},{"id":"p6","pos":[23.5,-1.9999999999999998],"fixed":false},{"id":"p7","pos":[22.0,-22.0],"fixed":false},{"id":"p8","pos":[23.5,-22.0],"fixed":false}],"curves":[{"id":"c0","type":"line","a":0,"b":1,"construction":false},{"id":"c1","type":"line","a":2,"b":3,"construction":false},{"id":"c2","type":"arc","c":4,"a":5,"b":1,"construction":false},{"id":"c3","type":"arc","c":4,"a":6,"b":3,"construction":false},{"id":"c4","type":"line","a":5,"b":7,"construction":false},{"id":"c5","type":"line","a":6,"b":8,"construction":false},{"id":"c6","type":"line","a":0,"b":2,"construction":false},{"id":"c7","type":"line","a":7,"b":8,"construction":false}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":5,"name":"K5","type":"cylinder","suppressed":false,"base":[19.190983005625053,-2.5877852522924734,24.0],"axis":[0.8090169943749475,0.5877852522924731,0],"radius":"2","height":"3.45","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
    ),
    2633.429173524692,
    3762.9103567089833,
    "cut away there all through",
  )
}

///|
test "a boss on a roll is left out, or the sheet under it is cut away, as SolidCraft does" {
  // f160702
  as_solidcraft(
    (
      #|{"format":"solidcraft/99","name":"f160702","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"1.5","k_factor":"0.44","bend_radius":"3.0"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[30.0,0.0],"fixed":false},{"id":"p2","pos":[0.0,1.5],"fixed":false},{"id":"p3","pos":[30.0,1.5],"fixed":false},{"id":"p4","pos":[30.0,9.5],"fixed":false},{"id":"p5","pos":[36.7175144212722,2.7824855787277984],"fixed":false},{"id":"p6","pos":[35.656854249492376,3.84314575050762],"fixed":false}],"curves":[{"id":"c0","type":"line","a":0,"b":1,"construction":false},{"id":"c1","type":"line","a":2,"b":3,"construction":false},{"id":"c2","type":"arc","c":4,"a":1,"b":5,"construction":false},{"id":"c3","type":"arc","c":4,"a":3,"b":6,"construction":false},{"id":"c4","type":"line","a":0,"b":2,"construction":false},{"id":"c5","type":"line","a":5,"b":6,"construction":false}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":6,"name":"K6","type":"cylinder","suppressed":false,"base":[32.72394299843728,4.153960854869792,16.0],"axis":[0.45399049973954664,-0.8910065241883679,0],"radius":"2.5","height":"2.75","operation":"join","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
    ),
    2212.3340358000005,
    3180.395416189999,
    "cut away there all through",
  )
  // f160776
  as_solidcraft(
    (
      #|{"format":"solidcraft/99","name":"f160776","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2","k_factor":"0.44","bend_radius":"2"}]},"features":[{"id":1,"name":"C1","type":"cone","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"radius":"25","top_radius":"17","height":"40","operation":"new_body","body_names":["P"]},{"id":2,"name":"C2","type":"cone","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"radius":"22.960392194562885","top_radius":"14.960392194562885","height":"40","operation":"cut","targets":["P"]},{"id":3,"name":"B3","type":"box","suppressed":false,"corner":[0,-30,-1],"length":"30","width":"30","height":"42","operation":"cut","targets":["P"]},{"id":6,"name":"K6","type":"cylinder","suppressed":false,"base":[-24.0,2.9391523179536475e-15,20.0],"axis":[-1.0,1.2246467991473532e-16,0],"radius":"2.5","height":"3.0","operation":"join","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
    ),
    7696.606172768571,
    8237.131961322148,
    "goes on there without it",
  )
}

///|
/// The original's test counts two slanted lines of six. SolidCraft 0.70.0 gives the six lines
/// below, four of them slanted: each side of the seam is in two where the tube's own seam at
/// 0.6131 rad crosses it.
test "a helical seam of a rolled tube unrolls to straight lines" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"f160230","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"3","k_factor":"0.44","bend_radius":"3"}]},"features":[{"id":1,"name":"C1","type":"cylinder","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"radius":"150","height":"200","operation":"new_body","body_names":["P"]},{"id":2,"name":"C2","type":"cylinder","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"radius":"147","height":"200","operation":"cut","targets":["P"]},{"id":3,"name":"Sk3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"points":[{"id":"p0","pos":[140.0,-10.0],"fixed":false},{"id":"p1","pos":[160.0,-10.0],"fixed":false},{"id":"p2","pos":[160.0,-9.9],"fixed":false},{"id":"p3","pos":[140.0,-9.9],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}],"constraints":[]}},{"id":4,"name":"Coil4","type":"coil","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"pitch":"1500","turns":"0.16","section":"circular","operation":"cut","sketch":3,"targets":["P"]},{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"}]}
      ),
    ),
  )
  guard! model.flat_drawing("P") is Ok(flat)
  let segs = flat.sheet.regions.map(r => r.outer.segs).flatten()
  assert_eq(segs.length(), 6)
  let slope = 2.0 * 3.141592653589793 * 148.5 / 1500.0
  let points = [
    (200.0, 802.420136084),
    (136.373541412, 842.007668116),
    (0.0, 926.827205166),
    (0.0, -6.163627153),
    (136.473541412, -91.04535),
    (200.0, -130.570696235),
  ]
  let mut slanted = 0
  for s in segs {
    guard! s is Line(a~, b~)
    assert_true(
      points.any(p => (p.0 - a.x).abs() < 1.0e-6 && (p.1 - a.y).abs() < 1.0e-6),
    )
    let (along, round) = ((b.x - a.x).abs(), (b.y - a.y).abs())
    if along > 1.0 && round > 1.0 {
      slanted += 1
      assert_true((round / along - slope).abs() < 1.0e-3)
    }
  }
  assert_eq(slanted, 4)
}
