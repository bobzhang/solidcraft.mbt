// What SolidCraft 0.70.0 made of parts and of seats in holes, recorded from it.

///|
fn blank() -> String {
  "{\"format\":\"solidcraft/99\",\"name\":\"T\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}"
}

///|
fn asked(text : String) -> Map[String, Json] raise {
  guard @json.parse(text) is Object(p) else { fail("no parameters") }
  p
}

///|
fn made(
  design : String,
  text : String,
) -> (@build.Model, @parts.Inserted) raise {
  let model = @build.Model::open(@utf8.encode(design))
  (model, @parts.insert(model, @components.Active::design(), asked(text)))
}

///|
/// Parts as they come: name, part number, volume, area, and how many faces, edges and corners.
let parts : ReadOnlyArray[
  (String, String, String, Double, Double, Int32, Int32, Int32),
] = [
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\"}", "SHCS M6x16", "ISO 4762 M6x16",
    853.045035428, 683.659457923, 14, 28, 18,
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M3\"}", "SHCS M3x8", "ISO 4762 M3x8",
    120.03983836, 181.9080199, 14, 28, 18,
  ),
  (
    "{\"family\": \"button_head_cap_screw\", \"size\": \"M6\"}", "BHCS M6x16", "ISO 7380-1 M6x16",
    630.702977397, 550.484567766, 14, 28, 18,
  ),
  (
    "{\"family\": \"button_head_cap_screw\", \"size\": \"M3\"}", "BHCS M3x8", "ISO 7380-1 M3x8",
    82.4965763132, 145.237370563, 14, 28, 18,
  ),
  (
    "{\"family\": \"countersunk_socket_screw\", \"size\": \"M6\"}", "CSK M6x16",
    "ISO 10642 M6x16", 602.968352868, 585.528094145, 12, 25, 16,
  ),
  (
    "{\"family\": \"countersunk_socket_screw\", \"size\": \"M3\"}", "CSK M3x8", "ISO 10642 M3x8",
    75.3580388312, 146.350417533, 12, 25, 16,
  ),
  (
    "{\"family\": \"pan_head_screw\", \"size\": \"M6\"}", "Pan Head M6x16", "ISO 7045 M6x16",
    785.360028832, 703.49720418, 19, 46, 30,
  ),
  (
    "{\"family\": \"pan_head_screw\", \"size\": \"M3\"}", "Pan Head M3x8", "ISO 7045 M3x8",
    98.49922625, 166.92705008, 19, 46, 30,
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M6\"}", "Hex Bolt M6x16", "ISO 4017 M6x16",
    795.530237699, 606.142323322, 11, 23, 15,
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M3\"}", "Hex Bolt M3x8", "ISO 4017 M3x8",
    108.521541175, 164.061343182, 11, 23, 15,
  ),
  (
    "{\"family\": \"hex_nut\", \"size\": \"M6\"}", "Hex Nut M6", "ISO 4032 M6", 297.414023909,
    380.043589341, 11, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut\", \"size\": \"M3\"}", "Hex Nut M3", "ISO 4032 M3", 44.9284543632,
    102.136937227, 11, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut_thin\", \"size\": \"M6\"}", "Thin Hex Nut M6", "ISO 4035 M6",
    180.757610917, 273.062445195, 11, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut_thin\", \"size\": \"M33\"}", "Thin Hex Nut M33", "ISO 4035 M33",
    20874.5397733, 6818.91508419, 11, 25, 16,
  ),
  (
    "{\"family\": \"washer\", \"size\": \"M6\"}", "Washer M6", "ISO 7089 M6", 129.48388281,
    254.343341235, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer\", \"size\": \"M3\"}", "Washer M3", "ISO 7089 M3", 15.2210164066,
    76.9061881599, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer_narrow\", \"size\": \"M6\"}", "Narrow Washer M6", "ISO 7092 M6",
    100.581230397, 213.188477473, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer_narrow\", \"size\": \"M3\"}", "Narrow Washer M3", "ISO 7092 M3",
    10.1159283446, 54.9150395847, 4, 6, 4,
  ),
  (
    "{\"family\": \"set_screw\", \"size\": \"M6\"}", "Set Screw M6x6", "ISO 4026 M6x6",
    147.519014162, 175.991179414, 12, 25, 16,
  ),
  (
    "{\"family\": \"set_screw\", \"size\": \"M3\"}", "Set Screw M3x4", "ISO 4026 M3x4",
    25.0927382546, 54.3985912924, 12, 25, 16,
  ),
  (
    "{\"family\": \"set_screw_cone\", \"size\": \"M6\"}", "Set Screw M6x6", "ISO 4027 M6x6",
    115.003576274, 151.779032152, 12, 25, 16,
  ),
  (
    "{\"family\": \"set_screw_cone\", \"size\": \"M3\"}", "Set Screw M3x4", "ISO 4027 M3x4",
    21.0413137958, 48.3771604801, 12, 25, 16,
  ),
  (
    "{\"family\": \"set_screw_dog\", \"size\": \"M6\"}", "Set Screw M6x6", "ISO 4028 M6x6",
    117.277958456, 160.814695209, 13, 27, 17,
  ),
  (
    "{\"family\": \"set_screw_dog\", \"size\": \"M3\"}", "Set Screw M3x4", "ISO 4028 M3x4",
    20.9329124868, 50.321916979, 13, 27, 17,
  ),
  (
    "{\"family\": \"shoulder_screw\", \"size\": \"8\"}", "Shoulder Screw 8x20", "ISO 7379 (similar to) 8x20",
    1971.48408851, 1258.84446416, 20, 37, 24,
  ),
  (
    "{\"family\": \"shoulder_screw\", \"size\": \"4\"}", "Shoulder Screw 4x10", "ISO 7379 (similar to) 4x10",
    281.344731659, 348.620942445, 20, 37, 24,
  ),
  (
    "{\"family\": \"dowel_pin\", \"size\": \"4\"}", "Dowel Pin 4x16", "ISO 8734 4x16",
    194.440985613, 214.455167631, 3, 5, 4,
  ),
  (
    "{\"family\": \"dowel_pin\", \"size\": \"16\"}", "Dowel Pin 16x65", "ISO 8734 16x65",
    12649.0158053, 3483.01842991, 3, 5, 4,
  ),
  (
    "{\"family\": \"parallel_pin_unhardened\", \"size\": \"2.5\"}", "Dowel Pin 2.5x10",
    "ISO 2338 2.5x10", 47.1909104471, 83.0794177242, 3, 5, 4,
  ),
  (
    "{\"family\": \"parallel_pin_unhardened\", \"size\": \"0.6\"}", "Dowel Pin 0.6x3",
    "ISO 2338 0.6x3", 0.816110373179, 5.85844198041, 3, 5, 4,
  ),
  (
    "{\"family\": \"bearing\", \"size\": \"608\"}", "Bearing 608", "608", 2221.42016535,
    1324.04258371, 16, 26, 16,
  ),
  (
    "{\"family\": \"bearing\", \"size\": \"681\"}", "Bearing 681", "681", 4.84433587184,
    29.4231685269, 16, 26, 16,
  ),
  (
    "{\"family\": \"bearing\", \"size\": \"6204\"}", "Bearing 6204", "6204", 19382.4580002,
    5625.97862991, 16, 26, 16,
  ),
  (
    "{\"family\": \"wood_screw\", \"size\": \"3.5\"}", "Wood Screw 3.5x10", "DIN 7997 3.5x10",
    122.247224133, 173.640857909, 5, 7, 4,
  ),
  (
    "{\"family\": \"wood_screw\", \"size\": \"6\"}", "Wood Screw 6x16", "DIN 7997 6x16",
    561.036088054, 480.041760664, 5, 7, 4,
  ),
  (
    "{\"family\": \"tee_nut\", \"size\": \"M4\"}", "Tee Nut M4x6.95", "DIN 1624 M4x6.95",
    228.323100081, 565.957916544, 6, 9, 6,
  ),
  (
    "{\"family\": \"tee_nut\", \"size\": \"M8\"}", "Tee Nut M8x12.75", "DIN 1624 M8x12.75",
    888.285322803, 1446.70341698, 6, 9, 6,
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M6\"}", "Hex Bolt M6x16", "GOST 7798-70 M6x16",
    795.530237699, 606.142323322, 11, 23, 15,
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M48\"}", "Hex Bolt M48x120", "GOST 7798-70 M48x120",
    362608.350464, 35349.1366234, 11, 23, 15,
  ),
  (
    "{\"family\": \"socket_head_cap_screw_gost\", \"size\": \"M6\"}", "SHCS M6x16",
    "GOST 11738-84 M6x16", 853.045035428, 683.659457923, 14, 28, 18,
  ),
  (
    "{\"family\": \"socket_head_cap_screw_gost\", \"size\": \"M3\"}", "SHCS M3x8",
    "GOST 11738-84 M3x8", 120.03983836, 181.9080199, 14, 28, 18,
  ),
  (
    "{\"family\": \"set_screw_gost\", \"size\": \"M6\"}", "Set Screw M6x6", "GOST 11074-93 M6x6",
    147.519014162, 175.991179414, 12, 25, 16,
  ),
  (
    "{\"family\": \"set_screw_gost\", \"size\": \"M3\"}", "Set Screw M3x3", "GOST 11074-93 M3x3",
    18.024154784, 44.9738133316, 12, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut_gost\", \"size\": \"M6\"}", "Hex Nut M6", "GOST 5915-70 M6",
    297.414023909, 380.043589341, 11, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut_gost\", \"size\": \"M3\"}", "Hex Nut M3", "GOST 5915-70 M3",
    44.9284543632, 102.136937227, 11, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut_thin_gost\", \"size\": \"M6\"}", "Thin Hex Nut M6", "GOST 5916-70 M6",
    180.757610917, 273.062445195, 11, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut_thin_gost\", \"size\": \"M3\"}", "Thin Hex Nut M3", "GOST 5916-70 M3",
    33.4512433668, 85.0505351201, 11, 25, 16,
  ),
  (
    "{\"family\": \"washer_gost\", \"size\": \"M1\"}", "Washer M1", "GOST 11371-78 M1",
    2.60123871717, 21.6769893098, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer_gost\", \"size\": \"M8\"}", "Washer M8", "GOST 11371-78 M8",
    233.030776673, 413.936248037, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer_large_gost\", \"size\": \"M6\"}", "Large Washer M6", "GOST 6958-78 M6",
    355.678553869, 567.245969532, 4, 6, 4,
  ),
  (
    "{\"family\": \"dowel_pin_gost\", \"size\": \"4\"}", "Dowel Pin 4x16", "GOST 3128-70 4x16",
    194.909644216, 215.199096771, 3, 5, 4,
  ),
  (
    "{\"family\": \"dowel_pin_gost\", \"size\": \"1.5\"}", "Dowel Pin 1.5x6", "GOST 3128-70 1.5x6",
    10.2578236127, 30.1749974377, 3, 5, 4,
  ),
  (
    "{\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\"}", "Hex Cap Screw 1/4-20 UNC x 3/4",
    "ASME B18.2.1 1/4-20 UNC x 3/4", 1021.47973756, 736.542692628, 11, 23, 15,
  ),
  (
    "{\"family\": \"hex_cap_screw_inch\", \"size\": \"1/2-20 UNF\"}", "Hex Cap Screw 1/2-20 UNF x 1-1/4",
    "ASME B18.2.1 1/2-20 UNF x 1-1/4", 6500.97873188, 2399.2790784, 11, 23, 15,
  ),
  (
    "{\"family\": \"hex_nut_inch\", \"size\": \"1/4-20 UNC\"}", "Hex Nut 1/4-20 UNC",
    "ASME B18.2.2 1/4-20 UNC", 410.634203809, 457.417289876, 11, 25, 16,
  ),
  (
    "{\"family\": \"hex_nut_inch\", \"size\": \"1-8 UNC\"}", "Hex Nut 1-8 UNC", "ASME B18.2.2 1-8 UNC",
    16047.2927058, 5907.24940535, 11, 25, 16,
  ),
  (
    "{\"family\": \"washer_sae\", \"size\": \"1/4\"}", "SAE Washer 1/4", "ANSI B18.22.1 1/4 N",
    260.730014093, 435.204973307, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer_sae\", \"size\": \"1\"}", "SAE Washer 1", "ANSI B18.22.1 1 N",
    4953.40518407, 3742.310382, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer_uss\", \"size\": \"5/16\"}", "USS Washer 5/16", "ANSI B18.22.1 5/16 W",
    667.650442146, 843.667952697, 4, 6, 4,
  ),
  (
    "{\"family\": \"washer_uss\", \"size\": \"3/4\"}", "USS Washer 3/4", "ANSI B18.22.1 3/4 W",
    6363.33084159, 4228.98872787, 4, 6, 4,
  ),
  (
    "{\"family\": \"pan_head_screw\", \"size\": \"M6\", \"length\": 3}", "Pan Head M6x3",
    "ISO 7045 M6x3", 417.793688362, 458.4529772, 19, 46, 30,
  ),
  (
    "{\"family\": \"pan_head_screw\", \"size\": \"M10\", \"length\": 0.9}", "Pan Head M10x0.9",
    "ISO 7045 M10x0.9", 1610.71822693, 1113.64116214, 19, 46, 30,
  ),
  (
    "{\"family\": \"dowel_pin\", \"size\": \"16\", \"length\": 4}", "Dowel Pin 16x4",
    "ISO 8734 16x4", 804.247719319, 603.185789489, 3, 3, 2,
  ),
  (
    "{\"family\": \"set_screw_cone\", \"size\": \"M10\", \"length\": 3}", "Set Screw M10x3",
    "ISO 4027 M10x3", 70.6603443247, 169.852998167, 9, 22, 14,
  ),
  (
    "{\"family\": \"set_screw_dog\", \"size\": \"M10\", \"length\": 3}", "Set Screw M10x3",
    "ISO 4028 M10x3", 100.423495497, 207.852400626, 11, 25, 16,
  ),
  (
    "{\"family\": \"set_screw_dog\", \"size\": \"M12\", \"length\": 4}", "Set Screw M12x4",
    "ISO 4028 M12x4", 187.324487188, 318.014790303, 11, 25, 16,
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 17.35}",
    "SHCS M6x17.35", "ISO 4762 M6x17.35", 891.215386169, 709.106358417, 14, 28, 18,
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M8\", \"property_class\": \"10.9\", \"grade\": \"12.9\", \"length\": 30}",
    "Hex Bolt M8x30 12.9", "ISO 4017 M8x30", 2276.690907, 1273.26762702, 11, 23,
    15,
  ),
]

///|
test "every family has the app's names, volume, area and faces" {
  for row in parts {
    let (text, name, number, volume, area, faces, edges, vertices) = row
    let (model, r) = made(blank(), text)
    assert_eq(r.name, name)
    guard model.design.root().get("components")
      is Some([{ "metadata": { "part_number": String(told), .. }, .. }]) else {
      fail("no part number: \{text}")
    }
    assert_eq(told, number)
    guard model.bodies() is [{ brep: Some(brep), .. }] else {
      fail("no body: \{text}")
    }
    let (v, a) = @boolean.measure(brep)
    let n = @counts.merged(brep)
    if (v - volume).abs() > 1.0e-6 * volume || (a - area).abs() > 1.0e-6 * area {
      fail("\{text}: \{v} \{a}, not \{volume} \{area}")
    }
    assert_eq(
      (n.faces, n.edges, n.vertices),
      (faces, edges, vertices),
      msg=text,
    )
  }
}

///|
/// Designs with parts in them, as the app saves them.
let saved : ReadOnlyArray[(String, String)] = [
  (
    "{\"family\": \"button_head_cap_screw\", \"size\": \"M3\"}",
    (
      #|{"format":"solidcraft/99","name":"button_head_cap_screw M3","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[1.4,-1.65],"fixed":false},{"id":"l1.end","pos":[0.0,-1.65],"fixed":false},{"id":"l2.end","pos":[0.0,8.0],"fixed":false},{"id":"l3.end","pos":[1.19,8.0],"fixed":false},{"id":"l4.end","pos":[1.5,7.69],"fixed":false},{"id":"l5.end","pos":[1.5,-0.0],"fixed":false},{"id":"l6.end","pos":[2.85,-0.0],"fixed":false},{"id":"l7.end","pos":[2.85,-0.24749999999999997],"fixed":false},{"id":"a1.center","pos":[-4.0734641790485996e-15,1.2482196969697],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":7,"construction":false,"fixed":true},{"id":"l7","type":"line","a":7,"b":8,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":9,"a":1,"b":8,"construction":false,"reversed":true,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":4,"name":"Revolve1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"component":1,"type":"revolve","sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":5,"name":"Sketch2","suppressed":false,"param_names":["d2"],"component":1,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"1.65 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-0.5773502691896255,1.0],"fixed":false},{"id":"p2","pos":[-1.1547005383792515,1.4141003182998758e-16],"fixed":false},{"id":"p3","pos":[-0.5773502691896263,-0.9999999999999998],"fixed":false},{"id":"p4","pos":[0.577350269189625,-1.0000000000000004],"fixed":false},{"id":"p5","pos":[1.1547005383792515,-2.8282006365997516e-16],"fixed":false},{"id":"p6","pos":[0.5773502691896254,1.0000000000000002],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":1.0,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":1.1547005383792515,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":6,"name":"Extrude1","suppressed":false,"param_names":["d3"],"component":1,"name_kept_by":[],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"1.04 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":7,"name":"Thread1","suppressed":false,"component":1,"face_names":["F4:side:l5"],"type":"thread","face":[1.5,0.0,-4.0],"designation":"M3","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":8,"components":[{"id":1,"identification_color_index":0,"name":"BHCS M3x8","parent":0,"metadata":{"description":"Button head cap screw M3x8","part_number":"ISO 7380-1 M3x8"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"BHCS M3x8:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"button_head_cap_screw","size":"M3","length":8.0}},"materials":{"Body1":"Steel"}}
    ),
  ),
  (
    "{\"family\": \"pan_head_screw\", \"size\": \"M6\"}",
    (
      #|{"format":"solidcraft/99","name":"pan_head_screw M6","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,-4.6],"fixed":false},{"id":"l1.end","pos":[0.0,16.0],"fixed":false},{"id":"l2.end","pos":[2.39,16.0],"fixed":false},{"id":"l3.end","pos":[3.0,15.39],"fixed":false},{"id":"l4.end","pos":[3.0,-0.0],"fixed":false},{"id":"l5.end","pos":[6.0,-0.0],"fixed":false},{"id":"l6.end","pos":[6.0,-2.5999999999999996],"fixed":false},{"id":"a1.center","pos":[-5.473202033961736e-16,5.400000000000001],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":7,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":8,"a":1,"b":7,"construction":false,"reversed":true,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8}],"counters":{"a":1,"k":8,"l":6}}},{"id":4,"name":"Revolve1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"component":1,"type":"revolve","sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":5,"name":"Sketch2","suppressed":false,"param_names":["d2"],"component":1,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"4.6 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[3.45,-1.15],"fixed":false},{"id":"l1.end","pos":[3.45,1.15],"fixed":false},{"id":"l2.end","pos":[1.15,1.15],"fixed":false},{"id":"l3.end","pos":[1.15,3.45],"fixed":false},{"id":"l4.end","pos":[-1.15,3.45],"fixed":false},{"id":"l5.end","pos":[-1.15,1.15],"fixed":false},{"id":"l6.end","pos":[-3.45,1.15],"fixed":false},{"id":"l7.end","pos":[-3.45,-1.15],"fixed":false},{"id":"l8.end","pos":[-1.15,-1.15],"fixed":false},{"id":"l9.end","pos":[-1.15,-3.45],"fixed":false},{"id":"l10.end","pos":[1.15,-3.45],"fixed":false},{"id":"l11.end","pos":[1.15,-1.15],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":7,"construction":false,"fixed":true},{"id":"l7","type":"line","a":7,"b":8,"construction":false,"fixed":true},{"id":"l8","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l9","type":"line","a":9,"b":10,"construction":false,"fixed":true},{"id":"l10","type":"line","a":10,"b":11,"construction":false,"fixed":true},{"id":"l11","type":"line","a":11,"b":12,"construction":false,"fixed":true},{"id":"l12","type":"line","a":12,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9},{"id":"k10","type":"fix","p":10},{"id":"k11","type":"fix","p":11},{"id":"k12","type":"fix","p":12}],"counters":{"k":12,"l":12}}},{"id":6,"name":"Extrude1","suppressed":false,"param_names":["d3"],"component":1,"name_kept_by":[],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"3.1 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":7,"name":"Thread1","suppressed":false,"component":1,"face_names":["F4:side:l4"],"type":"thread","face":[3.0,0.0,-8.0],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":8,"components":[{"id":1,"identification_color_index":0,"name":"Pan Head M6x16","parent":0,"metadata":{"description":"Pan head screw, cross recess M6x16","part_number":"ISO 7045 M6x16"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Pan Head M6x16:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"pan_head_screw","size":"M6","length":16.0}},"materials":{"Body1":"Steel"}}
    ),
  ),
  (
    "{\"family\": \"bearing\", \"size\": \"681\"}",
    (
      #|{"format":"solidcraft/99","name":"bearing 681","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.55,-0.0],"fixed":false},{"id":"l1.end","pos":[0.72,-0.0],"fixed":false},{"id":"l2.end","pos":[0.72,-0.2],"fixed":false},{"id":"l3.end","pos":[1.28,-0.2],"fixed":false},{"id":"l4.end","pos":[1.28,-0.0],"fixed":false},{"id":"l5.end","pos":[1.45,-0.0],"fixed":false},{"id":"l6.end","pos":[1.5,-0.05],"fixed":false},{"id":"l7.end","pos":[1.5,-0.95],"fixed":false},{"id":"l8.end","pos":[1.45,-1.0],"fixed":false},{"id":"l9.end","pos":[1.28,-1.0],"fixed":false},{"id":"l10.end","pos":[1.28,-0.8],"fixed":false},{"id":"l11.end","pos":[0.72,-0.8],"fixed":false},{"id":"l12.end","pos":[0.72,-1.0],"fixed":false},{"id":"l13.end","pos":[0.55,-1.0],"fixed":false},{"id":"l14.end","pos":[0.5,-0.95],"fixed":false},{"id":"l15.end","pos":[0.5,-0.05],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":7,"construction":false,"fixed":true},{"id":"l7","type":"line","a":7,"b":8,"construction":false,"fixed":true},{"id":"l8","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l9","type":"line","a":9,"b":10,"construction":false,"fixed":true},{"id":"l10","type":"line","a":10,"b":11,"construction":false,"fixed":true},{"id":"l11","type":"line","a":11,"b":12,"construction":false,"fixed":true},{"id":"l12","type":"line","a":12,"b":13,"construction":false,"fixed":true},{"id":"l13","type":"line","a":13,"b":14,"construction":false,"fixed":true},{"id":"l14","type":"line","a":14,"b":15,"construction":false,"fixed":true},{"id":"l15","type":"line","a":15,"b":16,"construction":false,"fixed":true},{"id":"l16","type":"line","a":16,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9},{"id":"k10","type":"fix","p":10},{"id":"k11","type":"fix","p":11},{"id":"k12","type":"fix","p":12},{"id":"k13","type":"fix","p":13},{"id":"k14","type":"fix","p":14},{"id":"k15","type":"fix","p":15},{"id":"k16","type":"fix","p":16}],"counters":{"k":16,"l":16}}},{"id":4,"name":"Revolve1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"component":1,"type":"revolve","sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true}],"next_id":5,"components":[{"id":1,"identification_color_index":0,"name":"Bearing 681","parent":0,"metadata":{"description":"Deep groove ball bearing (envelope) 681","part_number":"681"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Bearing 681:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"bearing","size":"681"}},"materials":{"Body1":"Steel"},"appearances":{"faces":[{"body":"Body1","point":[0.72,0.0,0.1],"look":{"name":"Custom","color":[196,199,204],"opacity":1.0},"name":"F4:side:l2"},{"body":"Body1","point":[1.28,0.0,0.1],"look":{"name":"Custom","color":[196,199,204],"opacity":1.0},"name":"F4:side:l4"}]}}
    ),
  ),
  (
    "{\"family\": \"hex_nut\", \"size\": \"M6\"}",
    (
      #|{"format":"solidcraft/99","name":"hex_nut M6","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"param_names":["d1"],"component":1,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"0 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-2.8867513459481273,5.0],"fixed":false},{"id":"p2","pos":[-5.773502691896257,7.070501591499379e-16],"fixed":false},{"id":"p3","pos":[-2.8867513459481313,-4.999999999999999],"fixed":false},{"id":"p4","pos":[2.8867513459481247,-5.000000000000002],"fixed":false},{"id":"p5","pos":[5.773502691896257,-1.4141003182998758e-15],"fixed":false},{"id":"p6","pos":[2.886751345948127,5.000000000000001],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":5.0,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":5.773502691896257,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":4,"name":"Extrude1","suppressed":false,"body_names":["Body1"],"param_names":["d2"],"component":1,"type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"distance":"5.2 mm","convention":"total_distance","direction":"positive"},"operation":"new_body"},{"id":5,"name":"Cylinder1","suppressed":false,"param_names":["d3","d4"],"component":1,"name_kept_by":[],"type":"cylinder","base":[0.0,0.0,-1.0],"axis":[0.0,0.0,1.0],"radius":"(6 mm) / 2","height":"7.2 mm","operation":"cut"},{"id":6,"name":"Sketch2","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[4.573502691896258,-5.2],"fixed":false},{"id":"l1.end","pos":[5.773502691896258,-4.763235718880558],"fixed":false},{"id":"l2.end","pos":[5.773502691896258,-5.2],"fixed":false},{"id":"l4.start","pos":[5.773502691896258,-0.4367642811194428],"fixed":false},{"id":"l4.end","pos":[5.773502691896258,-0.0],"fixed":false},{"id":"l5.end","pos":[4.573502691896258,-0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":1,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":4,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6}],"counters":{"k":6,"l":6}}},{"id":7,"name":"Revolve1","suppressed":false,"param_names":["d5"],"component":1,"name_kept_by":[],"type":"revolve","sketch":6,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"cut","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":8,"name":"Thread1","suppressed":false,"component":1,"face_names":["F5:side"],"type":"thread","face":[3.0,0.0,2.6],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":9,"components":[{"id":1,"identification_color_index":0,"name":"Hex Nut M6","parent":0,"metadata":{"description":"Hex nut M6","part_number":"ISO 4032 M6"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Hex Nut M6:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"hex_nut","size":"M6"}},"materials":{"Body1":"Steel"}}
    ),
  ),
  (
    "{\"family\": \"set_screw_dog\", \"size\": \"M6\", \"thread\": \"modeled\", \"length\": 10}",
    (
      #|{"format":"solidcraft/99","name":"cut set_screw_dog M6 10","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,10.0],"fixed":false},{"id":"l1.end","pos":[2.0,10.0],"fixed":false},{"id":"l2.end","pos":[2.0,8.4],"fixed":false},{"id":"l3.end","pos":[3.0,7.4],"fixed":false},{"id":"l4.end","pos":[3.0,0.61],"fixed":false},{"id":"l5.end","pos":[2.39,-0.0],"fixed":false},{"id":"l6.end","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":7,"construction":false,"fixed":true},{"id":"l7","type":"line","a":7,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"coincident","p":0,"q":7},{"id":"k2","type":"fix","p":1},{"id":"k3","type":"fix","p":2},{"id":"k4","type":"fix","p":3},{"id":"k5","type":"fix","p":4},{"id":"k6","type":"fix","p":5},{"id":"k7","type":"fix","p":6},{"id":"k8","type":"fix","p":7}],"counters":{"k":8,"l":7}}},{"id":4,"name":"Revolve1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"component":1,"type":"revolve","sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":5,"name":"Sketch2","suppressed":false,"param_names":["d2"],"component":1,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"0 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-0.8660254037844383,1.5],"fixed":false},{"id":"p2","pos":[-1.7320508075688772,2.1211504774498136e-16],"fixed":false},{"id":"p3","pos":[-0.8660254037844394,-1.4999999999999996],"fixed":false},{"id":"p4","pos":[0.8660254037844375,-1.5000000000000007],"fixed":false},{"id":"p5","pos":[1.7320508075688772,-4.242300954899627e-16],"fixed":false},{"id":"p6","pos":[0.8660254037844382,1.5000000000000002],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":1.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":1.7320508075688772,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":6,"name":"Extrude1","suppressed":false,"param_names":["d3"],"component":1,"name_kept_by":[],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"2 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":7,"name":"Thread1","suppressed":false,"component":1,"face_names":["F4:side:l4"],"type":"thread","face":[3.0,0.0,-5.0],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3.0,0.0,-9.0],"tip":"start"}],"next_id":8,"components":[{"id":1,"identification_color_index":0,"name":"Set Screw M6x10","parent":0,"metadata":{"description":"Hex socket set screw, dog point M6x10","part_number":"ISO 4028 M6x10"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Set Screw M6x10:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"set_screw_dog","size":"M6","length":10.0,"thread":"modeled"}},"materials":{"Body1":"Steel"}}
    ),
  ),
  (
    "{\"family\": \"tee_nut\", \"size\": \"M4\"}",
    (
      #|{"format":"solidcraft/99","name":"tee_nut M4","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[2.0,6.0],"fixed":false},{"id":"l1.end","pos":[2.8,6.0],"fixed":false},{"id":"l2.end","pos":[2.8,-0.0],"fixed":false},{"id":"l3.end","pos":[7.5,-0.0],"fixed":false},{"id":"l4.end","pos":[7.5,-0.95],"fixed":false},{"id":"l5.end","pos":[2.0,-0.95],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6}],"counters":{"k":6,"l":6}}},{"id":4,"name":"Revolve1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"component":1,"type":"revolve","sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":5,"name":"Thread1","suppressed":false,"component":1,"face_names":["F4:side:l6"],"type":"thread","face":[2.0,0.0,-2.525],"designation":"M4","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":6,"components":[{"id":1,"identification_color_index":0,"name":"Tee Nut M4x6.95","parent":0,"metadata":{"description":"Tee nut (prongs not modeled) M4x6.95","part_number":"DIN 1624 M4x6.95"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Tee Nut M4x6.95:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"tee_nut","size":"M4","length":6.95}},"materials":{"Body1":"Steel"}}
    ),
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M8\", \"property_class\": \"10.9\", \"grade\": \"12.9\", \"length\": 30}",
    (
      #|{"format":"solidcraft/99","name":"class","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"param_names":["d1"],"component":1,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"0 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-3.7527767497325653,6.5],"fixed":false},{"id":"p2","pos":[-7.505553499465134,9.191652068949192e-16],"fixed":false},{"id":"p3","pos":[-3.7527767497325706,-6.499999999999998],"fixed":false},{"id":"p4","pos":[3.752776749732562,-6.500000000000002],"fixed":false},{"id":"p5","pos":[7.505553499465134,-1.8383304137898384e-15],"fixed":false},{"id":"p6","pos":[3.752776749732565,6.500000000000001],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":6.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":7.505553499465134,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":4,"name":"Extrude1","suppressed":false,"body_names":["Body1"],"param_names":["d2"],"component":1,"type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"distance":"5.3 mm","convention":"total_distance","direction":"positive"},"operation":"new_body"},{"id":5,"name":"Sketch2","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,30.0],"fixed":false},{"id":"l1.end","pos":[3.23,30.0],"fixed":false},{"id":"l2.end","pos":[4.0,29.23],"fixed":false},{"id":"l3.end","pos":[4.0,-2.65],"fixed":false},{"id":"l4.end","pos":[0.0,-2.65],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5}],"counters":{"k":5,"l":5}}},{"id":6,"name":"Revolve1","suppressed":false,"param_names":["d3"],"component":1,"type":"revolve","sketch":5,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"join","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":7,"name":"Thread1","suppressed":false,"component":1,"face_names":["F6:side:l3"],"type":"thread","face":[4.0,0.0,-15.0],"designation":"M8","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":8,"components":[{"id":1,"identification_color_index":0,"name":"Hex Bolt M8x30 12.9","parent":0,"metadata":{"com.solidcraft.part":{"grade":"12.9","property_class":"10.9"},"description":"Hex head bolt / screw M8x30","part_number":"ISO 4017 M8x30"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Hex Bolt M8x30 12.9:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"hex_bolt","size":"M8","length":30.0}},"materials":{"Body1":"Steel"}}
    ),
  ),
]

///|
test "the steps are the ones the app writes" {
  for row in saved {
    let (text, want) = row
    let (model, _) = made(blank(), text)
    let mine = @json.parse(@utf8.decode(model.design.save()))
    guard (mine, @json.parse(want)) is (Object(mine), Object(want)) else {
      fail("no design")
    }
    want.remove("name")
    mine.remove("name")
    @debug.assert_eq(mine, want)
  }
}

///|
/// A plate with holes of many kinds, one with countersinks, and a rod with round holes across it.
let hosts : Map[String, String] = {
  "h0": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 1, "params": [], "features": []}
  ),
  "h1": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "100", "width": "60", "height": "20", "operation": "new_body", "body_names": ["Body1"]}, {"id": 2, "name": "Cyl2", "type": "cylinder", "base": [15, 15, 10], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Body1"]}, {"id": 3, "name": "Cyl3", "type": "cylinder", "base": [40, 15, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 4, "name": "Cyl4", "type": "cylinder", "base": [40, 15, 14], "axis": [0, 0, 1], "radius": "5.5", "height": "6", "operation": "cut", "participants": ["Body1"]}, {"id": 5, "name": "Cyl5", "type": "cylinder", "base": [70, 15, 20], "axis": [0, 0, 1], "radius": "4", "height": "12", "operation": "join", "participants": ["Body1"]}, {"id": 6, "name": "Cyl6", "type": "cylinder", "base": [88, 0, 10], "axis": [0, 1, 0], "radius": "2.75", "height": "60", "operation": "cut", "participants": ["Body1"]}, {"id": 7, "name": "Cyl7", "type": "cylinder", "base": [15, 45, 0], "axis": [0, 0, 1], "radius": "4.25", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 8, "name": "Cyl8", "type": "cylinder", "base": [25, 45, 0], "axis": [0, 0, 1], "radius": "4.25", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 9, "name": "Cyl9", "type": "cylinder", "base": [50, 45, -5], "axis": [0.6, 0, 0.8], "radius": "3", "height": "45", "operation": "cut", "participants": ["Body1"]}, {"id": 10, "name": "Cyl10", "type": "cylinder", "base": [70, 45, 0], "axis": [0, 0, 1], "radius": "2.459", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 11, "name": "Cyl11", "type": "cylinder", "base": [70, 55, 0], "axis": [0, 0, 1], "radius": "2", "height": "20", "operation": "cut", "participants": ["Body1"]}]}
  ),
  "h2": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "60", "width": "40", "height": "12", "operation": "new_body", "body_names": ["Body1"]}, {"id": 2, "name": "Hole2", "type": "hole", "suppressed": false, "position": [15, 20, 12], "direction": [0, 0, -1], "diameter": "6.6", "hole": {"type": "countersink", "cs_diameter": "12.6", "cs_angle": "90 deg"}}, {"id": 3, "name": "Hole3", "type": "hole", "suppressed": false, "position": [40, 20, 12], "direction": [0, 0, -1], "diameter": "5.5", "hole": {"type": "countersink", "cs_diameter": "11", "cs_angle": "82 deg"}}]}
  ),
  "h3": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "60", "width": "40", "height": "12", "operation": "new_body", "body_names": ["Body1"], "component": 20}, {"id": 2, "name": "Cyl2", "type": "cylinder", "base": [10, 20, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "12", "operation": "cut", "participants": ["Body1"], "component": 20}, {"id": 3, "name": "Cyl3", "type": "cylinder", "base": [30, 20, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "12", "operation": "cut", "participants": ["Body1"], "component": 20}], "components": [{"id": 20, "identification_color_index": 0, "name": "Plate", "parent": 0}], "occurrences": [{"id": 21, "component": 20, "parent": 0, "name": "Plate:1", "transform": [[0.8660254037844387, 0.49999999999999994, 0, 0], [0, 0, 1, 0], [0.49999999999999994, -0.8660254037844387, 0, 0], [5, 7, 9, 1]], "grounded": false}], "next_component_color_index": 1}
  ),
  "h4": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "60", "width": "40", "height": "12", "operation": "new_body", "body_names": ["Body1"], "component": 20}, {"id": 2, "name": "Cyl2", "type": "cylinder", "base": [10, 20, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "12", "operation": "cut", "participants": ["Body1"], "component": 20}, {"id": 3, "name": "Cyl3", "type": "cylinder", "base": [30, 20, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "12", "operation": "cut", "participants": ["Body1"], "component": 20}], "components": [{"id": 20, "identification_color_index": 0, "name": "Plate", "parent": 0}], "occurrences": [{"id": 21, "component": 20, "parent": 0, "name": "Plate:1", "transform": [[0.8660254037844387, 0.49999999999999994, 0, 0], [0, 0, 1, 0], [0.49999999999999994, -0.8660254037844387, 0, 0], [5, 7, 9, 1]], "grounded": false}, {"id": 22, "component": 20, "parent": 0, "name": "Plate:2", "transform": [[0.8660254037844387, 0.49999999999999994, 0, 0], [0, 0, 1, 0], [0.49999999999999994, -0.8660254037844387, 0, 0], [75, 7, 9, 1]], "grounded": false}], "next_component_color_index": 1}
  ),
  "h5": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Rod", "type": "cylinder", "base": [0, 0, 0], "axis": [0, 0, 1], "radius": "15", "height": "40", "operation": "new_body", "body_names": ["Body1"]}, {"id": 2, "name": "Cyl2", "type": "cylinder", "base": [-20, 0, 20], "axis": [1, 0, 0], "radius": "3.3", "height": "40", "operation": "cut", "participants": ["Body1"]}, {"id": 3, "name": "Cyl3", "type": "cylinder", "base": [0, 0, 8], "axis": [0, 1, 0], "radius": "2.5", "height": "20", "operation": "cut", "participants": ["Body1"]}]}
  ),
}

///|
/// Parts in holes, on faces and at points: the size or what is refused, where each copy stands,
/// and the component, the wall and the end that each joint is on.
let seats : ReadOnlyArray[(String, String, String, String, String)] = [
  (
    "h0", "{\"family\": \"washer\", \"size\": \"M6\", \"point\": [10, 20, 30], \"direction\": [1, 1, 0]}",
    "M6", "[[[0.5,-0.5,-0.707106781],[-0.5,0.5,-0.707106781],[0.707106781,0.707106781,0.0],[10.0,20.0,30.0]]]",
    "[]",
  ),
  (
    "h0", "{\"family\": \"hex_bolt\", \"size\": \"M6\", \"point\": [10, 20, 30], \"flip\": true}",
    "M6", "[[[1.0,0.0,0.0],[0.0,-1.0,0.0],[0.0,0.0,-1.0],[10.0,20.0,30.0]]]", "[]",
  ),
  (
    "h0", "{\"family\": \"hex_nut\", \"size\": \"M5\", \"placements\": [{\"point\": [0, 0, 0]}, {\"point\": [20, 0, 0], \"direction\": [0, 1, 0]}, {\"point\": [40, 0, 5], \"direction\": [0, 0, -1], \"x_axis\": [0, 1, 0]}]}",
    "M5", "[[[1.0,-0.0,-0.0],[-0.0,1.0,-0.0],[0.0,0.0,1.0],[0.0,0.0,0.0]],[[1.0,-0.0,-0.0],[-0.0,0.0,-1.0],[0.0,1.0,0.0],[20.0,0.0,0.0]],[[0.0,1.0,0.0],[1.0,-0.0,0.0],[0.0,0.0,-1.0],[40.0,0.0,5.0]]]",
    "[]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [18.3, 15, 20]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,15.0,20.0]]]",
    "[[0, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [18.3, 15, 10]}",
    "M6", "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[15.0,15.0,10.0]]]", "[[0, \"F2:side\", \"F2:bottom\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [15, 18.3, 13]}",
    "M6", "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[15.0,15.0,10.0]]]", "[[0, \"F2:side\", \"F2:bottom\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"size\": \"M6\", \"at\": [15, 15, 10]}", "M6",
    "[[[1.0,-1.2246468e-16,-3.04146602e-32],[1.2246468e-16,1.0,2.48354548e-16],[0.0,-2.48354548e-16,1.0],[15.0,15.0,10.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [[18.3, 15, 10], [18.3, 15, 20]]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,15.0,20.0]]]",
    "[[0, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [45.5, 15, 20]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,15.0,20.0]]]",
    "[[0, \"F4:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [43.3, 15, 14]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,15.0,14.0]]]",
    "[[0, \"F3:side\", \"F4:bottom\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [45.5, 15, 17]}",
    "M6", "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[40.0,15.0,14.0]]]", "[[0, \"F4:side\", \"F4:bottom\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_nut\", \"size\": \"M6\", \"at\": [43.3, 15, 0]}", "M6",
    "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[40.0,15.0,0.0]]]", "[[0, \"F3:side\", \"F1:-z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [[43.3, 15, 0], [45.5, 15, 20]]}",
    "M6", "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[40.0,15.0,0.0]]]", "[[0, \"F3:side\", \"F1:-z\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"size\": \"M6\", \"at\": [44.4, 15, 14]}", "M6",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[44.4,15.0,14.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"size\": \"M8\", \"at\": [74, 15, 32]}", "M8",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[70.0,15.0,32.0]]]",
    "[[0, \"F5:side\", \"F5:top\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"size\": \"M8\", \"at\": [74, 15, 20]}", "M8",
    "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[70.0,15.0,20.0]]]", "[[0, \"F5:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"size\": \"M8\", \"at\": [70, 15, 32]}", "M8",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[70.0,15.0,32.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_bolt\", \"size\": \"M5\", \"at\": [90.75, 0, 10]}",
    "M5", "[[[1.0,0.0,-1.2246468e-16],[1.2246468e-16,0.0,1.0],[0.0,-1.0,0.0],[88.0,0.0,10.0]]]",
    "[[0, \"F6:side\", \"F1:-y\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_bolt\", \"size\": \"M5\", \"at\": [88, 60, 12.75]}",
    "M5", "[[[1.0,0.0,1.2246468e-16],[1.2246468e-16,0.0,-1.0],[0.0,1.0,0.0],[88.0,60.0,10.0]]]",
    "[[0, \"F6:side\", \"F1:+y\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_nut\", \"size\": \"M5\", \"at\": [88, 60, 12.75], \"flip\": true}",
    "M5", "[[[1.0,0.0,1.2246468e-16],[-1.2246468e-16,0.0,1.0],[0.0,-1.0,0.0],[88.0,60.0,10.0]]]",
    "[[0, \"F6:side\", \"F1:+y\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"at\": [20, 45, 20]}",
    "M8", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[20.0,45.0,20.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"at\": [19.254, 45, 20]}",
    "M8", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,45.0,20.0]]]",
    "[[0, \"F7:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"at\": [10, 45, 20]}",
    "M8", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[10.0,45.0,20.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M5\", \"at\": [65, 48, 20]}",
    "M5", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[65.0,48.0,20.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M5\", \"at\": [68.75, 45, 20]}",
    "M5", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[68.75,45.0,20.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"size\": \"M6\", \"at\": [0, 30, 5]}", "M6",
    "[[[0.0,-1.0,0.0],[0.0,0.0,1.0],[-1.0,0.0,0.0],[0.0,30.0,5.0]]]", "[[0, \"\", \"\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"at\": [18.3, 15, 20]}", "M6",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,15.0,20.0]]]",
    "[[0, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"at\": [18.3, 15, 20]}", "no washer size fits a 6.60 mm hole: give `size`",
    "[]", "[]",
  ),
  (
    "h1", "{\"family\": \"tee_nut\", \"at\": [18.3, 15, 20]}", "M5", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,15.0,20.0]]]",
    "[[0, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"dowel_pin\", \"at\": [18.3, 15, 20]}", "6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,15.0,20.0]]]",
    "[[0, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_nut\", \"at\": [18.3, 15, 20]}", "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,15.0,20.0]]]",
    "[[0, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"at\": [45.5, 15, 20]}", "M10",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,15.0,20.0]]]",
    "[[0, \"F4:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"at\": [45.5, 15, 20]}", "no washer size fits a 11.00 mm hole: give `size`",
    "[]", "[]",
  ),
  (
    "h1", "{\"family\": \"tee_nut\", \"at\": [45.5, 15, 20]}", "M8", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,15.0,20.0]]]",
    "[[0, \"F4:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"dowel_pin\", \"at\": [45.5, 15, 20]}", "10", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,15.0,20.0]]]",
    "[[0, \"F4:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_nut\", \"at\": [45.5, 15, 20]}", "M10", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,15.0,20.0]]]",
    "[[0, \"F4:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"at\": [19.25, 45, 20]}", "M10",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,45.0,20.0]]]",
    "[[0, \"F7:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"at\": [19.25, 45, 20]}", "no washer size fits a 8.50 mm hole: give `size`",
    "[]", "[]",
  ),
  (
    "h1", "{\"family\": \"tee_nut\", \"at\": [19.25, 45, 20]}", "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,45.0,20.0]]]",
    "[[0, \"F7:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"dowel_pin\", \"at\": [19.25, 45, 20]}", "8", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,45.0,20.0]]]",
    "[[0, \"F7:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_nut\", \"at\": [19.25, 45, 20]}", "M10", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,45.0,20.0]]]",
    "[[0, \"F7:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"at\": [72, 55, 20]}", "M3",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[70.0,55.0,20.0]]]",
    "[[0, \"F11:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"washer\", \"at\": [72, 55, 20]}", "no washer size fits a 4.00 mm hole: give `size`",
    "[]", "[]",
  ),
  (
    "h1", "{\"family\": \"tee_nut\", \"at\": [72, 55, 20]}", "no tee_nut size fits a 4.00 mm hole: give `size`",
    "[]", "[]",
  ),
  (
    "h1", "{\"family\": \"dowel_pin\", \"at\": [72, 55, 20]}", "4", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[70.0,55.0,20.0]]]",
    "[[0, \"F11:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"hex_nut\", \"at\": [72, 55, 20]}", "M3", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[70.0,55.0,20.0]]]",
    "[[0, \"F11:side\", \"F1:+z\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"at\": [74, 15, 32]}", "M6",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[70.0,15.0,32.0]]]",
    "[[0, \"F5:side\", \"F5:top\"]]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\", \"at\": [0, 30, 5]}", "the point at `at` is on no hole: give `size`",
    "[]", "[]",
  ),
  (
    "h1", "{\"family\": \"socket_head_cap_screw\"}", "`size` is required: give one, or pick a hole with `at` or `picks`",
    "[]", "[]",
  ),
  (
    "h2", "{\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"at\": [21.3, 20, 12]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,20.0,12.42]]]",
    "[[0, \"F2:bore:side:0\", \"F2:csink:side:0\"]]",
  ),
  (
    "h2", "{\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"at\": [19.8, 20, 10.5]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,20.0,12.42]]]",
    "[[0, \"F2:bore:side:0\", \"F2:csink:side:0\"]]",
  ),
  (
    "h2", "{\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"at\": [18.3, 20, 9]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,20.0,12.42]]]",
    "[[0, \"F2:bore:side:0\", \"F2:csink:side:0\"]]",
  ),
  (
    "h2", "{\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"at\": [18.3, 20, 0]}",
    "M6", "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[15.0,20.0,-3.42]]]", "[[0, \"F2:bore:side:0\", \"F1:-z\"]]",
  ),
  (
    "h2", "{\"family\": \"countersunk_socket_screw\", \"size\": \"M5\", \"at\": [45.5, 20, 12]}",
    "M5", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,20.0,11.6864869]]]",
    "[[0, \"F3:bore:side:0\", \"F3:csink:side:0\"]]",
  ),
  (
    "h2", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [21.3, 20, 12]}",
    "M6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[21.3,20.0,12.0]]]",
    "[[0, \"\", \"\"]]",
  ),
  (
    "h2", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [19.7, 20, 10.4]}",
    "M6", "[[[-1.0,-1.28375339e-45,-2.13376197e-15],[0.0,1.0,-6.01638519e-31],[2.13376197e-15,-6.01638519e-31,-1.0],[15.0,20.0,9.0]]]",
    "[[0, \"F2:csink:side:0\", \"F2:bore:side:0\"]]",
  ),
  (
    "h2", "{\"family\": \"wood_screw\", \"size\": \"6\", \"at\": [21.3, 20, 12]}",
    "6", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,20.0,11.7]]]",
    "[[0, \"F2:bore:side:0\", \"F2:csink:side:0\"]]",
  ),
  (
    "h2", "{\"family\": \"countersunk_socket_screw\", \"at\": [21.3, 20, 12]}", "the point at `at` is on no hole: give `size`",
    "[]", "[]",
  ),
  (
    "h2", "{\"family\": \"countersunk_socket_screw\", \"size\": \"M5\", \"at\": [[21.3, 20, 12], [45.5, 20, 12]], \"length\": 25}",
    "M5", "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[15.0,20.0,11.3]],[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[40.0,20.0,11.6864869]]]",
    "[[0, \"F2:bore:side:0\", \"F2:csink:side:0\"], [0, \"F3:bore:side:0\", \"F3:csink:side:0\"]]",
  ),
  (
    "h3", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [22.51813787, 3.257695155, 29]}",
    "M6", "[[[0.866025404,0.5,-1.2246468e-16],[1.06057524e-16,6.123234e-17,1.0],[0.5,-0.866025404,0.0],[19.660254,1.60769515,29.0]]]",
    "[[21, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h3", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [16.51813787, 13.65, 29]}",
    "M6", "[[[0.866025404,0.5,1.2246468e-16],[1.06057524e-16,6.123234e-17,-1.0],[-0.5,0.866025404,0.0],[13.660254,12.0,29.0]]]",
    "[[21, \"F2:side\", \"F1:-z\"]]",
  ),
  (
    "h3", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [[22.51813787, 3.257695155, 29], [39.838645946, 13.257695155, 29]]}",
    "M6", "[[[0.866025404,0.5,-1.2246468e-16],[1.06057524e-16,6.123234e-17,1.0],[0.5,-0.866025404,0.0],[19.660254,1.60769515,29.0]],[[0.866025404,0.5,-1.2246468e-16],[1.06057524e-16,6.123234e-17,1.0],[0.5,-0.866025404,0.0],[36.9807621,11.6076952,29.0]]]",
    "[[21, \"F2:side\", \"F1:+z\"], [21, \"F3:side\", \"F1:+z\"]]",
  ),
  (
    "h3", "{\"family\": \"washer\", \"size\": \"M6\", \"at\": [28.320508076, 6.607695155, 14]}",
    "M6", "[[[0.866025404,0.5,-1.2246468e-16],[1.06057524e-16,6.123234e-17,1.0],[0.5,-0.866025404,0.0],[28.3205081,6.60769516,14.0]]]",
    "[[21, \"\", \"\"]]",
  ),
  (
    "h4", "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"at\": [[22.51813787, 3.257695155, 29], [92.51813787, 3.257695155, 29]]}",
    "M6", "[[[0.866025404,0.5,-1.2246468e-16],[1.06057524e-16,6.123234e-17,1.0],[0.5,-0.866025404,0.0],[19.660254,1.60769515,29.0]],[[0.866025404,0.5,-1.2246468e-16],[1.06057524e-16,6.123234e-17,1.0],[0.5,-0.866025404,0.0],[89.660254,1.60769515,29.0]]]",
    "[[21, \"F2:side\", \"F1:+z\"], [22, \"F2:side\", \"F1:+z\"]]",
  ),
  (
    "h4", "{\"family\": \"hex_nut\", \"size\": \"M6\", \"at\": [103.838645946, 23.65, 29]}",
    "M6", "[[[0.866025404,0.5,1.2246468e-16],[1.06057524e-16,6.123234e-17,-1.0],[-0.5,0.866025404,0.0],[100.980762,22.0,29.0]]]",
    "[[22, \"F3:side\", \"F1:-z\"]]",
  ),
  (
    "h5", "{\"family\": \"hex_bolt\", \"size\": \"M5\", \"at\": [14.6325, 3.3, 20]}",
    "M5", "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[0.0,0.0,0.0]]]", "[[0, \"F1:side\", \"F1:bottom\"]]",
  ),
  (
    "h5", "{\"family\": \"hex_bolt\", \"size\": \"M5\", \"at\": [-14.6325, 3.3, 20]}",
    "M5", "[[[-1.0,0.0,0.0],[0.0,1.0,0.0],[0.0,0.0,-1.0],[0.0,0.0,0.0]]]", "[[0, \"F1:side\", \"F1:bottom\"]]",
  ),
  (
    "h5", "{\"family\": \"hex_bolt\", \"size\": \"M5\", \"at\": [15, 0, 30]}", "M5",
    "[[[1.0,-1.2246468e-16,0.0],[1.2246468e-16,1.0,0.0],[0.0,0.0,1.0],[0.0,0.0,40.0]]]",
    "[[0, \"F1:side\", \"F1:top\"]]",
  ),
]

///|
test "parts are seated where the app seats them" {
  for row in seats {
    let (host, text, size, places, joints) = row
    let what = "\{host} \{text}"
    guard hosts.get(host) is Some(design) else { fail(what) }
    let model = @build.Model::open(@utf8.encode(design))
    let before = @utf8.decode(model.design.save())
    let r = Ok(@parts.insert(model, @components.Active::design(), asked(text))) catch {
      e => Err(@timeline.said(e))
    }
    let r = match r {
      Ok(r) => r
      Err(why) => {
        assert_eq(why, size, msg=what)
        assert_eq(@utf8.decode(model.design.save()), before)
        continue
      }
    }
    assert_eq(r.size, size, msg=what)
    guard @json.parse(places) is Array(places) else { fail(what) }
    let root = model.design.root()
    guard root.get("occurrences") is Some(Array(standing)) else { fail(what) }
    let standing = standing.filter(o => {
      o is { "component": Number(c, ..), .. } && c == r.component.to_double()
    })
    assert_eq(standing.length(), places.length(), msg=what)
    for i, o in standing {
      guard (o, places[i]) is ({ "transform": Array(mine), .. }, Array(theirs)) else {
        fail(what)
      }
      for c in 0..<4 {
        guard (mine[c], theirs[c])
          is (
            [Number(a, ..), Number(b, ..), Number(c, ..), _],
            [Number(x, ..), Number(y, ..), Number(z, ..)],
          ) else {
          fail(what)
        }
        if [a - x, b - y, c - z].any(d => d.abs() > 2.0e-7) {
          fail("\{what}: \{o.stringify()}")
        }
      }
    }
    let on = []
    if root.get("assembly") is Some({ "joints": Array(list), .. }) {
      for j in list {
        if j is { "a": { "occurrence": of, "snap": Object(snap), .. }, .. } {
          let text = (key : String) => snap.get(key).unwrap_or(Json::string(""))
          on.push(Json::array([of, text("face"), text("end")]))
        }
      }
    }
    @debug.assert_eq(Json::array(on), @json.parse(joints))
  }
}

///|
test "a part at a free point stands on the plane nearest to it, as in the app" {
  let design =
    #|{"format":"solidcraft/99","name":"T","units":"mm","next_id":40,"params":[],"features":[{"id":1,"name":"Box1","type":"box","corner":[0,0,0],"length":"100","width":"60","height":"20","operation":"new_body","body_names":["Body1"]},{"id":2,"name":"Box2","type":"box","corner":[70,10,20],"length":"20","width":"20","height":"15","operation":"new_body","body_names":["Body2"]}]}
  // the point, and the way out there: on edges and beside another body not of the face under it
  let places = [
    ((40.0, 33.0, 20.0), (0.0, 0.0, 1.0)),
    ((91.78, 33.0, 20.0), (0.0, 0.0, -1.0)),
    ((100.0, 57.55, 20.0), (1.0, 0.0, 0.0)),
    ((86.59, 30.0, 0.0), (0.0, 1.0, 0.0)),
  ]
  for place in places {
    let ((x, y, z), way) = place
    let (_, r) = made(
      design,
      "{\"family\": \"hex_nut\", \"size\": \"M6\", \"at\": [\{x}, \{y}, \{z}]}",
    )
    guard r.directions is [d] else { fail("one part") }
    let off = (d.x - way.0).abs() + (d.y - way.1).abs() + (d.z - way.2).abs()
    assert_true(off < 1.0e-9, msg="\{x} \{y} \{z}: \{d.x} \{d.y} \{d.z}")
  }
}
