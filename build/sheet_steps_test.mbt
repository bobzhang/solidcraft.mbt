// Sheet metal in the timeline. New in this port: each design was given to SolidCraft 0.70.0, and
// the volumes, areas and messages here are its answers.

///|
/// A design with the sheet metal rule every test has: 2 mm thick, bent at a radius of 2 mm.
fn sheet_model(features : String) -> @build.Model raise {
  let rule = "{\"name\":\"AL2\",\"thickness\":\"2 mm\",\"bend_radius\":\"2 mm\",\"k_factor\":\"0.44\",\"gap\":\"2 mm\",\"relief_width\":\"Thickness\",\"relief_depth\":\"Thickness * 0.5\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\",\"hem_gap\":\"0.01 mm\"}"
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/95\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"AL2\",\"rules\":[\{rule}]},\"features\":[\{features.split("\n").map(l => l.to_owned()).join(",")}]}",
    ),
  )
}

///|
/// The bodies have these names, volumes and areas, less what perforations take, and the steps say
/// this: a step that fails its reason, another its notes.
fn sheet_gives(
  features : String,
  bodies : Array[(String, Double, Double)],
  said : Array[String],
) -> Unit raise {
  let model = sheet_model(features)
  let shown = model.bodies()
  assert_eq(shown.map(b => b.name), bodies.map(b => b.0))
  for i, b in shown {
    // A lost pick marks the body it would have changed.
    if !said.any(s => s.has_suffix("reselect it")) {
      assert_eq(b.not_final, None)
    }
    guard b.brep is Some(brep) else { fail("no record of \{b.name}") }
    let m = @tess.measure(brep)
    let (volume, area) = match b.holes {
      Some(h) => {
        assert_eq(h.unknown, None)
        (m.volume - h.volume, m.area + h.area)
      }
      None => (m.volume, m.area)
    }
    let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-9 * b
    if !(near(volume, bodies[i].1) && near(area, bodies[i].2)) {
      fail("\{b.name}: \{volume} \{area}")
    }
  }
  let out = []
  for f in model.features() {
    match f.outcome {
      Failed(why) => out.push(why)
      NotCovered(why) => fail("\{f.name}: \{why}")
      _ => out.append(f.notes)
    }
  }
  assert_eq(out, said)
}

///|
test "flanges, hems and cuts give the volume and area SolidCraft gives" {
  // plain
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
    ),
    [("P", 50684.9555921, 51991.805148)],
    [],
  )
  // two-corner
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0],[0.0,50.0,2.0]],"edge_names":["F2:side:l3|F2:top","F2:side:l4|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 49765.5254965, 51103.9108998)],
    [],
  )
  // four
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0],[0.0,50.0,2.0],[100.0,0.0,2.0],[200.0,50.0,2.0]],"edge_names":["F2:side:l3|F2:top","F2:side:l4|F2:top","F2:side:l1|F2:top","F2:side:l2|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 59007.2352097, 60493.3785994)],
    [],
  )
  // two-out
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0],[0.0,50.0,2.0]],"edge_names":["F2:side:l3|F2:top","F2:side:l4|F2:top"],"height":"20","angle":"90 deg","position":"material_outside"}
    ),
    [("P", 51107.2246083, 52461.6100117)],
    [],
  )
  // hem
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"length":"8"}
    ),
    [("P", 43660.9202466, 44897.529449)],
    [],
  )
  // hem-flip
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"length":"8","gap":"1","flip":true}
    ),
    [("P", 44084.9555922, 45325.8051481)],
    [],
  )
  // flange-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"sheet_flange4","type":"sheet_flange","suppressed":false,"edges":[[100.0,98.0,30.0]],"edge_names":["F3:far:F2:side:l3|F3:top:F2:side:l3"],"height":"15","angle":"90 deg","position":"inside"}
    ),
    [("P", 55369.9111842, 56723.610296)],
    [],
  )
  // flange-setback-obround
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"material_outside","start_setback":"20","end_setback":"40","bend_relief_shape":"obround"}
    ),
    [("P", 48017.1857292, 49352.6016557)],
    [],
  )
  // contour
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XZ","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[50.0,0.0]},{"id":"p3","fixed":false,"pos":[50.0,30.0]},{"id":"p4","fixed":false,"pos":[80.0,30.0]}]}}
      #|{"id":2,"name":"sheet_contour2","type":"sheet_contour","suppressed":false,"sketch":1,"curves":["l1","l2","l3"],"distance":"40","body_names":["P"]}
    ),
    [("P", 8593.98223683, 9183.68134868)],
    [],
  )
  // hole-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,98.0,20.0],"direction":[0.0,1.0,0.0],"diameter":"8","hole":{"type":"simple"}}
    ),
    [("P", 50584.4246272, 51941.5396655)],
    [],
  )
  // cyl-edge
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"cylinder5","type":"cylinder","suppressed":false,"base":[0.0,50.0,-3.0],"axis":[0.0,0.0,1.0],"radius":"6","height":"20","operation":"cut"}
    ),
    [("P", 50571.8582566, 51892.4069243)],
    [],
  )
  // box-corner
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[-5.0,-5.0,-1.0],"length":"30","width":"40","height":"50","operation":"cut"}
    ),
    [("P", 48934.9555921, 50241.805148)],
    [],
  )
  // box-flange-cutedge
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[150.0,-20.0,-1.0],"length":"60","width":"60","height":"4","operation":"cut"}
      #|{"id":7,"name":"sheet_flange7","type":"sheet_flange","suppressed":false,"edges":[[175.0,40.0,2.0]],"edge_names":["F2:top|F5:-y"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 48262.0989164, 49663.7980283)],
    [],
  )
  // ext-cut
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"Sk4","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":3,"p":3},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[20.0,20.0]},{"id":"p2","fixed":false,"pos":[60.0,25.0]},{"id":"p3","fixed":false,"pos":[30.0,60.0]}]}}
      #|{"id":5,"name":"extrude5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"10"}}
    ),
    [("P", 49134.9555921, 50697.0852826)],
    [],
  )
  // hole-pattern-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[20.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"8","hole":{"type":"simple"}}
      #|{"id":6,"name":"pattern6","type":"pattern","suppressed":false,"features":[5],"pattern":{"type":"rectangular","dir1":[1.0,0.0,0.0],"count1":"4","spacing1":"30"}}
      #|{"id":7,"name":"sheet_flange7","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 56967.7873245, 58542.5483662)],
    [],
  )
  // combine-cut
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[20.0,20.0,-1.0],"length":"30","width":"40","height":"4","operation":"new_body","body_names":["T"]}
      #|{"id":6,"name":"combine6","type":"combine","suppressed":false,"target":"P","tools":["T"],"operation":"cut","keep_tools":false}
    ),
    [("P", 48284.9555921, 49871.805148)],
    [],
  )
  // fillet-corner
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"fillet5","type":"fillet","suppressed":false,"edges":[[0.0,0.0,1.0]],"edge_names":["F2:side:l1|F2:side:l4"],"radius":"5"}
    ),
    [("P", 50674.2255003, 51976.7830194)],
    [],
  )
  // hardware-nut
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"5.4","hole":{"type":"simple"},"hardware":{"kind":"nut","part":"nut.m4","thread":"M4"}}
    ),
    [("P", 50639.1511712, 51979.9299278)],
    [],
  )
}

///|
test "hems that meet at a corner touch there and stay two" {
  // hem-two
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","suppressed":false,"edges":[[100.0,0.0,2.0],[200.0,50.0,2.0]],"edge_names":["F2:side:l1|F2:top","F2:side:l2|F2:top"],"length":"8","gap":"1"}
    ),
    [("P", 46035.8206899, 47304.6325001)],
    [],
  )
  // hem-four
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","suppressed":false,"edges":[[100.0,0.0,2.0],[200.0,50.0,2.0],[100.0,100.0,2.0],[0.0,50.0,2.0]],"edge_names":["F2:side:l1|F2:top","F2:side:l2|F2:top","F2:side:l3|F2:top","F2:side:l4|F2:top"],"length":"8","gap":"1"}
    ),
    [("P", 51888.4159831, 53200.2650002)],
    [],
  )
  // hem-two-steps
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"length":"8","gap":"1"}
      #|{"id":4,"name":"sheet_hem4","type":"sheet_hem","suppressed":false,"edges":[[200.0,50.0,2.0]],"edge_names":["F2:side:l2|F2:top"],"length":"8","gap":"1"}
    ),
    [("P", 46035.8206899, 47304.6325001)],
    [],
  )
  // hem-m2
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","suppressed":false,"edges":[[100.0,0.0,2.0],[200.0,50.0,2.0]],"edge_names":["F2:side:l1|F2:top","F2:side:l2|F2:top"],"length":"12","gap":"3"}
    ),
    [("P", 49619.8057196, 50930.7208337)],
    [],
  )
}

///|
test "a flange on an edge between rounded corners starts as wide as the plate is there" {
  // round-1
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"fillet3","type":"fillet","suppressed":false,"edges":[[0.0,0.0,1.0],[200.0,0.0,1.0]],"edge_names":["F2:side:l1|F2:side:l4","F2:side:l1|F2:side:l2"],"radius":"12"}
      #|{"id":4,"name":"sheet_flange4","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0],[200.0,50.0,2.0],[0.0,50.0,2.0]],"edge_names":["F2:side:l1|F2:top","F2:side:l2|F2:top","F2:side:l4|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 52846.0954009, 54256.0166516)],
    [],
  )
  // round-3
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"fillet3","type":"fillet","suppressed":false,"edges":[[0.0,0.0,1.0],[200.0,0.0,1.0]],"edge_names":["F2:side:l1|F2:side:l4","F2:side:l1|F2:side:l2"],"radius":"8"}
      #|{"id":4,"name":"sheet_flange4","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"outside"}
    ),
    [("P", 47567.2210745, 48836.3361129)],
    [],
  )
  // round-5
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"fillet3","type":"fillet","suppressed":false,"edges":[[0.0,0.0,1.0],[200.0,0.0,1.0]],"edge_names":["F2:side:l1|F2:side:l4","F2:side:l1|F2:side:l2"],"radius":"8"}
      #|{"id":4,"name":"sheet_flange4","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"120 deg","position":"inside","flip":true}
    ),
    [("P", 44965.0249887, 46214.4565465)],
    [],
  )
  // round-unfold
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"fillet3","type":"fillet","suppressed":false,"edges":[[0.0,0.0,1.0],[200.0,0.0,1.0]],"edge_names":["F2:side:l1|F2:side:l4","F2:side:l1|F2:side:l2"],"radius":"8"}
      #|{"id":4,"name":"sheet_flange4","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
    ),
    [("P", 46516.0138668, 47778.5774142)],
    [],
  )
}

///|
test "a cut goes across a bend" {
  // box-bend
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[20.0,80.0,-1.0],"length":"30","width":"40","height":"50","operation":"cut"}
    ),
    [("P", 47882.2122533, 49375.9113651)],
    [],
  )
  // xb-120
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"120 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[20.0,80.0,-1.0],"length":"30","width":"40","height":"50","operation":"cut"}
    ),
    [("P", 46425.1048077, 47884.5190385)],
    [],
  )
  // xb-then-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[20.0,80.0,-1.0],"length":"30","width":"40","height":"50","operation":"cut"}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 54567.1678454, 56127.7165131)],
    [],
  )
  // xb-refold
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[20.0,80.0,-1.0],"length":"30","width":"40","height":"50","operation":"cut"}
      #|{"id":6,"name":"sheet_unfold6","type":"sheet_unfold","suppressed":false}
      #|{"id":7,"name":"sheet_unfold7","type":"sheet_unfold","suppressed":false,"refold":true}
    ),
    [("P", 47882.2122533, 49375.9113651)],
    [],
  )
  // ext-intersect2
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"Sk4","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[20.0,20.0]},{"id":"p2","fixed":false,"pos":[160.0,20.0]},{"id":"p3","fixed":false,"pos":[160.0,150.0]},{"id":"p4","fixed":false,"pos":[20.0,150.0]}]}}
      #|{"id":5,"name":"extrude5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"intersect","extent":{"convention":"total_distance","direction":"positive","distance":"60"}}
    ),
    [("P", 29879.4689145, 30866.3184704)],
    [],
  )
  // xb-hem
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"length":"8","gap":"1"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[60.0,-10.0,-10.0],"length":"30","width":"30","height":"40","operation":"cut"}
    ),
    [("P", 42272.2122533, 43633.9113652)],
    [],
  )
}

///|
test "pockets and countersunk holes are cut again from every body the sheet builds" {
  // hole-csink
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"6","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90 deg"}}
    ),
    [("P", 50603.6668822, 51959.3207739)],
    [],
  )
  // hole-cbore
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"6","hole":{"type":"counterbore","cb_diameter":"10","cb_depth":"1"}}
    ),
    [("P", 50578.1414419, 51985.5219627)],
    [],
  )
  // pk-two
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"4","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90 deg"}}
      #|{"id":6,"name":"hole6","type":"hole","suppressed":false,"position":[80.0,30.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"4","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90 deg"}}
      #|{"id":7,"name":"hole7","type":"hole","suppressed":false,"position":[120.0,60.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"4","hole":{"type":"counterbore","cb_diameter":"10","cb_depth":"1"}}
    ),
    [("P", 50435.7225749, 51968.5510156)],
    [],
  )
  // pk-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"4","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90 deg"}}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 57290.8477691, 58722.5584518)],
    [],
  )
  // pk-in-flat
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
      #|{"id":6,"name":"hole6","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"4","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90 deg"}}
      #|{"id":7,"name":"sheet_unfold7","type":"sheet_unfold","suppressed":false,"refold":true}
    ),
    [("P", 50605.892177, 51970.7533038)],
    [],
  )
  // pk-then-over
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"4","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90 deg"}}
      #|{"id":6,"name":"hole6","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"14","hole":{"type":"simple"}}
    ),
    [("P", 50377.079512, 51771.8936623)],
    [],
  )
  // pk-copy
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"4","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90 deg"}}
      #|{"id":6,"name":"move6","type":"move","suppressed":false,"bodies":["P"],"translate":["0","0","50"],"copy":true,"body_names":["Q"]}
      #|{"id":7,"name":"sheet_flange7","type":"sheet_flange","suppressed":false,"body":"Q","edges":[[100.0,0.0,52.0]],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 50605.892177, 51970.7533038), ("Q", 57290.8477691, 58722.5584518)],
    [],
  )
  // box-blind
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[20.0,20.0,1.0],"length":"30","width":"40","height":"4","operation":"cut"}
    ),
    [("P", 49484.9555921, 52131.805148)],
    [],
  )
  // pk-under
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[50.0,50.0,0.0],"direction":[0.0,0.0,1.0],"diameter":"4","hole":{"type":"counterbore","cb_diameter":"10","cb_depth":"1"}}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 57278.8049972, 58762.4598519)],
    [],
  )
}

///|
test "a sheet unfolded, cut and folded back" {
  // unfold
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
    ),
    [("P", 50609.5573684, 51915.6529421)],
    [],
  )
  // unfold-cut-refold
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
      #|{"id":6,"name":"box6","type":"box","suppressed":false,"corner":[50.0,80.0,-1.0],"length":"20","width":"30","height":"4","operation":"cut"}
      #|{"id":7,"name":"sheet_unfold7","type":"sheet_unfold","suppressed":false,"refold":true}
    ),
    [("P", 49477.4157697, 50985.0193079)],
    [],
  )
  // side-refold-a
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[200.0,50.0,2.0]],"edge_names":["F2:side:l2|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
      #|{"id":8,"name":"Sk8","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"c":1,"p":1},"curves":[{"id":"c1","type":"circle","construction":false,"c":1,"r":3.0}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[196.0,50.0]}]}}
      #|{"id":6,"name":"extrude6","type":"extrude","suppressed":false,"sketch":8,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
      #|{"id":7,"name":"sheet_unfold7","type":"sheet_unfold","suppressed":false,"refold":true}
    ),
    [("P", 45284.751031, 46629.7397467)],
    [],
  )
  // side-cyl-c
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[200.0,50.0,2.0]],"edge_names":["F2:side:l2|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
      #|{"id":6,"name":"cylinder6","type":"cylinder","suppressed":false,"base":[198.0,50.0,-1.0],"axis":[0.0,0.0,1.0],"radius":"3","height":"10","operation":"cut"}
      #|{"id":7,"name":"sheet_unfold7","type":"sheet_unfold","suppressed":false,"refold":true}
    ),
    [("P", 45283.9183084, 46629.1929194)],
    [],
  )
  // unfold-rect-refold
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
      #|{"id":8,"name":"Sk8","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[40.0,85.0]},{"id":"p2","fixed":false,"pos":[60.0,85.0]},{"id":"p3","fixed":false,"pos":[60.0,110.0]},{"id":"p4","fixed":false,"pos":[40.0,110.0]}]}}
      #|{"id":6,"name":"extrude6","type":"extrude","suppressed":false,"sketch":8,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
      #|{"id":7,"name":"sheet_unfold7","type":"sheet_unfold","suppressed":false,"refold":true}
    ),
    [("P", 49677.4157697, 51165.0193079)],
    [],
  )
}

///|
test "a move leaves the sheet where it was made, and a copy takes it along" {
  // move-holes
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"move5","type":"move","suppressed":false,"bodies":["P"],"translate":["10","20","30"]}
      #|{"id":6,"name":"hole6","type":"hole","suppressed":false,"position":[60.0,70.0,32.0],"direction":[0.0,0.0,-1.0],"diameter":"8","hole":{"type":"simple"}}
    ),
    [("P", 50584.4246272, 51941.5396655)],
    [],
  )
  // move-unfold
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"move5","type":"move","suppressed":false,"bodies":["P"],"translate":["10","20","30"]}
      #|{"id":6,"name":"sheet_unfold6","type":"sheet_unfold","suppressed":false}
    ),
    [("P", 50609.5573684, 51915.6529421)],
    [],
  )
  // move-small
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"move5","type":"move","suppressed":false,"bodies":["P"],"translate":["1","0","0"]}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"edges":[[101.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 57369.9111842, 58743.610296)],
    [],
  )
  // copy-flange2
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"move5","type":"move","suppressed":false,"bodies":["P"],"translate":["0","0","50"],"copy":true,"body_names":["Q"]}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"body":"Q","edges":[[100.0,0.0,52.0]],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 50684.9555921, 51991.805148), ("Q", 57369.9111842, 58743.610296)],
    [],
  )
  // copy-flange3
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"move5","type":"move","suppressed":false,"bodies":["P"],"translate":["0","0","50"],"copy":true,"body_names":["Q"]}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"body":"Q","edges":[[100.0,0.0,52.0]],"edge_names":["F2:side:l1@F5.1|F2:top@F5.1"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 50684.9555921, 51991.805148), ("Q", 57369.9111842, 58743.610296)],
    [],
  )
  // pattern-body-newest
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"pattern5","type":"pattern","suppressed":false,"features":[],"bodies":["P"],"pattern":{"type":"rectangular","dir1":[0.0,0.0,1.0],"count1":"3","spacing1":"60"},"body_names":["Q","R"]}
      #|{"id":6,"name":"sheet_unfold6","type":"sheet_unfold","suppressed":false}
    ),
    [
      ("P", 50684.9555921, 51991.805148),
      ("Q", 50684.9555921, 51991.805148),
      ("R", 50609.5573684, 51915.6529421),
    ],
    [],
  )
  // mirror-body
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"mirror5","type":"mirror","suppressed":false,"features":[],"bodies":["P"],"plane":{"name":"XZ","type":"origin"},"body_names":["Q"]}
    ),
    [("P", 50684.9555921, 51991.805148), ("Q", 50684.9555921, 51991.805148)],
    [],
  )
}

///|
test "a body is converted or recognized" {
  // recognize
  sheet_gives(
    (
      #|{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[0.0,0.0,0.0],"length":"100","width":"60","height":"2","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"sheet_recognize2","type":"sheet_recognize","suppressed":false,"body":"P"}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[50.0,0.0,2.0]],"edge_names":["F1:-y|F1:+z"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 15342.477796, 16049.327352)],
    [],
  )
  // recognize-hole
  sheet_gives(
    (
      #|{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[0.0,0.0,0.0],"length":"100","width":"60","height":"2","operation":"new_body","body_names":["P"]}
      #|{"id":4,"name":"hole4","type":"hole","suppressed":false,"position":[30.0,30.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"8","hole":{"type":"simple"}}
      #|{"id":2,"name":"sheet_recognize2","type":"sheet_recognize","suppressed":false,"body":"P"}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[60.0,30.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"8","hole":{"type":"simple"}}
    ),
    [("P", 11798.9380702, 12539.4690351)],
    [],
  )
  // convert
  sheet_gives(
    (
      #|{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[0.0,0.0,0.0],"length":"100","width":"60","height":"30","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"sheet_convert2","type":"sheet_convert","suppressed":false,"body":"P","face":[50.0,30.0,30.0],"face_names":["F1:+z"],"body_names":["S"]}
    ),
    [("S", 12000.0, 12640.0)],
    [],
  )
  // convert-keep
  sheet_gives(
    (
      #|{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[0.0,0.0,0.0],"length":"100","width":"60","height":"30","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"sheet_convert2","type":"sheet_convert","suppressed":false,"body":"P","face":[50.0,30.0,30.0],"face_names":["F1:+z"],"body_names":["S","P"],"keep_body":true}
    ),
    [("S", 12000.0, 12640.0), ("P", 180000.0, 21600.0)],
    [],
  )
  // convert-hole
  sheet_gives(
    (
      #|{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[0.0,0.0,0.0],"length":"100","width":"60","height":"30","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"sheet_convert2","type":"sheet_convert","suppressed":false,"body":"P","face":[50.0,30.0,30.0],"face_names":["F1:+z"]}
      #|{"id":5,"name":"hole5","type":"hole","suppressed":false,"position":[60.0,30.0,30.0],"direction":[0.0,0.0,-1.0],"diameter":"8","hole":{"type":"simple"}}
    ),
    [("P", 11899.4690351, 12589.7345175)],
    [],
  )
}

///|
test "a perforation is in the measure and not in the body" {
  // perf
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8"}
    ),
    [("P", 41637.1687497, 51991.805148)],
    [],
  )
  // perf-sq
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8","pattern":"square","margin":"10"}
    ),
    [("P", 44904.4251095, 51991.805148)],
    [],
  )
  // perf-move
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8"}
      #|{"id":6,"name":"move6","type":"move","suppressed":false,"bodies":["P"],"translate":["10","20","30"]}
    ),
    [("P", 41637.1687497, 51991.805148)],
    [],
  )
  // perf-scale
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8"}
      #|{"id":6,"name":"scale6","type":"scale","suppressed":false,"bodies":["P"],"factor":"2","center":[0.0,0.0,0.0]}
    ),
    [("P", 333097.349998, 207967.220592)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
    ],
  )
  // perf-copy
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8"}
      #|{"id":6,"name":"move6","type":"move","suppressed":false,"bodies":["P"],"translate":["0","0","50"],"copy":true,"body_names":["Q"]}
    ),
    [("P", 41637.1687497, 51991.805148), ("Q", 41637.1687497, 51991.805148)],
    [],
  )
  // perf-hole
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8"}
      #|{"id":6,"name":"hole6","type":"hole","suppressed":false,"position":[50.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"20","hole":{"type":"simple"}}
    ),
    [("P", 41310.4431138, 51489.1503234)],
    [],
  )
  // perf-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8"}
      #|{"id":7,"name":"sheet_flange7","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 47097.947353, 58735.510816)],
    [],
  )
  // unfold-perf
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"8"}
      #|{"id":6,"name":"sheet_unfold6","type":"sheet_unfold","suppressed":false}
    ),
    [("P", 41561.7705261, 51915.6529421)],
    [],
  )
}

///|
test "what the sheet cannot hold stays on the body until a sheet feature builds it again" {
  // shell
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"shell5","type":"shell","suppressed":false,"body":"P","faces":[],"thickness":"0.5"}
    ),
    [("P", 25668.190185, 102674.760672)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
    ],
  )
  // ext-join-thick
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"Sk4","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[20.0,20.0]},{"id":"p2","fixed":false,"pos":[50.0,20.0]},{"id":"p3","fixed":false,"pos":[50.0,60.0]},{"id":"p4","fixed":false,"pos":[20.0,60.0]}]}}
      #|{"id":5,"name":"extrude5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"12"}}
    ),
    [("P", 62684.9555921, 53391.805148)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
    ],
  )
  // join-then-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"Sk4","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[20.0,20.0]},{"id":"p2","fixed":false,"pos":[50.0,20.0]},{"id":"p3","fixed":false,"pos":[50.0,60.0]},{"id":"p4","fixed":false,"pos":[20.0,60.0]}]}}
      #|{"id":5,"name":"extrude5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"12"}}
      #|{"id":7,"name":"sheet_flange7","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 57369.9111842, 58743.610296)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
      "`P` is rebuilt from its sheet metal features: what extrude5 changed is not kept (not supported yet)",
    ],
  )
  // join-then-hole
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"Sk4","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[20.0,20.0]},{"id":"p2","fixed":false,"pos":[50.0,20.0]},{"id":"p3","fixed":false,"pos":[50.0,60.0]},{"id":"p4","fixed":false,"pos":[20.0,60.0]}]}}
      #|{"id":5,"name":"extrude5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"12"}}
      #|{"id":7,"name":"hole7","type":"hole","suppressed":false,"position":[100.0,50.0,2.0],"direction":[0.0,0.0,-1.0],"diameter":"8","hole":{"type":"simple"}}
    ),
    [("P", 50584.4246272, 51941.5396655)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
      "`P` is rebuilt from its sheet metal features: what extrude5 changed is not kept (not supported yet)",
    ],
  )
  // scale
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"scale5","type":"scale","suppressed":false,"bodies":["P"],"factor":"2","center":[0.0,0.0,0.0]}
    ),
    [("P", 405479.644737, 207967.220592)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
    ],
  )
  // offset-face
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"offset_face5","type":"offset_face","suppressed":false,"faces":[[100.0,0.0,1.0]],"face_names":["F2:side:l1"],"distance":"5","body":"P"}
    ),
    [("P", 52684.9555921, 54011.805148)],
    [
      "`P` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it",
    ],
  )
}

///|
test "what SolidCraft refuses is refused in its words" {
  // move
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"move5","type":"move","suppressed":false,"bodies":["P"],"translate":["10","20","30"]}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"edges":[[110.0,20.0,32.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 50684.9555921, 51991.805148)],
    [
      "no free edge of the sheet lies at (110.000, 20.000, 32.000): pick one on the sheet",
    ],
  )
  // move-orig-named
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"move5","type":"move","suppressed":false,"bodies":["P"],"translate":["10","20","30"]}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 50684.9555921, 51991.805148)],
    [
      "sheet_flange6: the reference `F2:side:l1|F2:top` no longer exists as it was picked; reselect it",
    ],
  )
  // no-edge
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_flange5","type":"sheet_flange","suppressed":false,"edges":[[50.0,50.0,2.0]],"height":"10","angle":"90 deg","position":"inside"}
    ),
    [("P", 50684.9555921, 51991.805148)],
    [
      "no free edge of the sheet lies at (50.000, 50.000, 2.000): pick one on the sheet",
    ],
  )
  // no-body
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[0.0,0.0,100.0],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["T"]}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"body":"T","edges":[[5.0,0.0,110.0]],"height":"10","angle":"90 deg","position":"inside"}
    ),
    [("P", 50684.9555921, 51991.805148), ("T", 1000.0, 600.0)],
    [
      "`T` is not a sheet metal body; a solid of even thickness becomes one with Recognize Sheet Metal (sheet.recognize)",
    ],
  )
  // refold-none
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false,"refold":true}
    ),
    [("P", 50684.9555921, 51991.805148)],
    [
      "Refold folds back a sheet that Unfold laid flat, and this design has none: to bend an edge, start a sheet with Flange, then add an edge flange",
    ],
  )
  // unfold-fixed
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false,"fixed":[50.0,98.0,20.0]}
    ),
    [("P", 50684.9555921, 51991.805148)],
    ["the fixed point lies on no flat panel of the sheet"],
  )
  // unfold-flange
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_unfold5","type":"sheet_unfold","suppressed":false}
      #|{"id":7,"name":"sheet_flange7","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 50609.5573684, 51915.6529421)],
    ["refold the sheet before adding flanges"],
  )
  // perf-bad
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"sheet_perforate5","type":"sheet_perforate","suppressed":false,"diameter":"4","pitch":"3"}
    ),
    [("P", 50684.9555921, 51991.805148)],
    [
      "perforation needs diameter > 0, pitch > diameter and margin >= 0 (diameter 4, pitch 3, margin 4)",
    ],
  )
  // recognize-thick
  sheet_gives(
    (
      #|{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[0.0,0.0,0.0],"length":"100","width":"60","height":"20","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"sheet_recognize2","type":"sheet_recognize","suppressed":false,"body":"P"}
    ),
    [("P", 120000.0, 18400.0)],
    [
      "not sheet metal: no face of the body has another facing back at it a small, even distance behind; Convert takes its surfaces",
    ],
  )
}

///|
test "cuts a sheet can't hold and work on a mirrored sheet are not covered" {
  let not_covered = (features : String) => {
    let model = sheet_model(features)
    let last = model.features()[model.features().length() - 1]
    assert_true(last.outcome is NotCovered(_))
    // the body it would have changed says so
    assert_true(model.bodies().any(b => b.not_final is Some(_)))
  }
  // ext-tilt
  not_covered(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"Sk4","plane":{"name":"XZ","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[20.0,-5.0]},{"id":"p2","fixed":false,"pos":[30.0,-5.0]},{"id":"p3","fixed":false,"pos":[40.0,10.0]},{"id":"p4","fixed":false,"pos":[30.0,10.0]}]}}
      #|{"id":5,"name":"extrude5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
  )
  // xb-slot-low
  not_covered(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[60.0,90.0,-1.0],"length":"30","width":"20","height":"4","operation":"cut"}
    ),
  )
  // xb-two
  not_covered(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0],[100.0,0.0,2.0]],"edge_names":["F2:side:l3|F2:top","F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[60.0,-10.0,-1.0],"length":"30","width":"120","height":"40","operation":"cut"}
    ),
  )
  // pk-box-bend
  not_covered(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[20.0,80.0,1.5],"length":"30","width":"40","height":"4","operation":"cut"}
    ),
  )
  // cyl-lie
  not_covered(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"cylinder5","type":"cylinder","suppressed":false,"base":[-10.0,50.0,1.0],"axis":[1.0,0.0,0.0],"radius":"6","height":"40","operation":"cut"}
    ),
  )
  // mirror-flange
  not_covered(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"mirror5","type":"mirror","suppressed":false,"features":[],"bodies":["P"],"plane":{"name":"XZ","type":"origin"},"body_names":["Q"]}
      #|{"id":6,"name":"sheet_flange6","type":"sheet_flange","suppressed":false,"body":"Q","edges":[[0.0,-50.0,2.0]],"height":"20","angle":"90 deg","position":"inside"}
    ),
  )
}

///|
// SolidCraft 0.70.0's bodies.
test "torn reliefs, and a flange beside rounded corners" {
  // round-0
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"fillet3","type":"fillet","suppressed":false,"edges":[[0.0,0.0,1.0],[200.0,0.0,1.0]],"edge_names":["F2:side:l1|F2:side:l4","F2:side:l1|F2:side:l2"],"radius":"3"}
      #|{"id":4,"name":"sheet_flange4","type":"sheet_flange","suppressed":false,"edges":[[100.0,0.0,2.0]],"edge_names":["F2:side:l1|F2:top"],"height":"20","angle":"90 deg","position":"inside"}
    ),
    [("P", 46684.7629, 47952.3936)],
    [],
  )
  // flange-setback-tear
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside","start_setback":"20","end_setback":"40","bend_relief_shape":"tear"}
    ),
    [("P", 47479.4689, 48818.3185)],
    [],
  )
  // two-tear
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0],[0.0,50.0,2.0]],"edge_names":["F2:side:l3|F2:top","F2:side:l4|F2:top"],"height":"20","angle":"90 deg","position":"inside","corner_relief_shape":"tear"}
    ),
    [("P", 49776.1943, 51112.785)],
    [],
  )
}
