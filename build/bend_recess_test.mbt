// A tool that ends within the thickness of a bend leaves a recess there, which is no cut through the
// sheet. New in this port: the original refuses a wall that meets one side of the sheet only.

///|
test "a slanted cut in a bend whose floor runs out through the outer side at one end" {
  let text =
    #|{"format":"solidcraft/99","name":"f159368","units":"mm","next_id":60,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"15 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[
    #|{"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[45,0],"fixed":false},{"id":"p2","pos":[45,45],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2}]},"id":1,"name":"S1","type":"sketch","suppressed":false},
    #|{"sketch":1,"curves":["l0","l1"],"distance":"50","body_names":["P"],"id":2,"name":"S2","type":"sheet_contour","suppressed":false},
    #|{"plane":{"type":"custom","plane":{"origin":[30.04435739095013,14.901594444567415,16.02766488838796],"x_dir":[0.41039310027573306,-0.9104449137628495,0.051648448664307435],"y_dir":[0.9116616829013567,0.41094157240350626,0]}},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[4.123213680425156,-5.987967998317638],"fixed":false},{"id":"p1","pos":[16.724884549332767,-5.987967998317638],"fixed":false},{"id":"p2","pos":[16.724884549332767,4.798973943998903],"fixed":false},{"id":"p3","pos":[4.123213680425156,4.798973943998903],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2},{"id":"l2","construction":false,"type":"line","a":2,"b":3},{"id":"l3","construction":false,"type":"line","a":3,"b":0}]},"id":30,"name":"S30","type":"sketch","suppressed":false},
    #|{"sketch":30,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"4.179830103275467"},"operation":"cut","targets":["P"],"id":40,"name":"E40","type":"extrude","suppressed":false}
    #|]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features() is [.., cut]
  guard! cut.reason() is Some(why)
  assert_true(
    why.has_suffix(
      "leaves a recess in bend 1: not supported yet at a slant, on a roll or in a bend",
    ),
  )
}

///|
test "a slanted cut in a bend whose floor just reaches the outer side" {
  let text =
    #|{"format":"solidcraft/99","name":"f159283","units":"mm","next_id":60,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"15 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[
    #|{"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[45,0],"fixed":false},{"id":"p2","pos":[45,45],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2}]},"id":1,"name":"S1","type":"sketch","suppressed":false},
    #|{"sketch":1,"curves":["l0","l1"],"distance":"50","body_names":["P"],"id":2,"name":"S2","type":"sheet_contour","suppressed":false},
    #|{"plane":{"type":"custom","plane":{"origin":[30.154649393164718,14.943527605403919,22.315951924726498],"x_dir":[0.9369423093265286,-0.3421376231958192,0.07128082342248368],"y_dir":[0.34301014260000906,0.9393316997065102,0]}},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[9.04525114745827,-6.125531601083343],"fixed":false},{"id":"p1","pos":[17.03591407643047,-6.125531601083343],"fixed":false},{"id":"p2","pos":[17.03591407643047,2.6838262275625704],"fixed":false},{"id":"p3","pos":[9.04525114745827,2.6838262275625704],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2},{"id":"l2","construction":false,"type":"line","a":2,"b":3},{"id":"l3","construction":false,"type":"line","a":3,"b":0}]},"id":30,"name":"S30","type":"sketch","suppressed":false},
    #|{"sketch":30,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"4.6194102020272005"},"operation":"cut","targets":["P"],"id":40,"name":"E40","type":"extrude","suppressed":false}
    #|]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features() is [.., cut]
  guard! cut.reason() is Some(why)
  assert_true(
    why.has_suffix(
      "leaves a recess in bend 1: not supported yet at a slant, on a roll or in a bend",
    ),
  )
}
