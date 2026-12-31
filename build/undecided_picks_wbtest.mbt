// Saved names that another edge or face had up to version 21, where the pick alone doesn't settle it or is a
// colour's (like_edges.mbt, painted.mbt). The designs are of this port's own.

///|
test "a pick on two like edges at once says so" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"f425022","units":"mm","next_id":24,"params":[],"features":[{"id":1,"name":"cylinder1","type":"cylinder","suppressed":false,"base":[0,0,0],"axis":[0,0,1],"operation":"new_body","radius":"12.0","height":"20","body_names":["A"]},{"id":2,"name":"box2","type":"box","suppressed":false,"corner":[-6.5,-6.5,30.5],"length":"13.0","width":"13.0","height":"20","operation":"new_body","body_names":["B"]},{"id":3,"name":"move3","type":"move","suppressed":false,"bodies":["A","B"],"translate":["-12","8","-8"],"rotate_axis":[1,0,0],"angle":"30 deg"},{"id":4,"name":"surface_blend4","type":"surface_blend","suppressed":false,"from":{"body":"B","edges":[[-12.0,-12.879165124598849,15.16377481542538],[-5.5,-7.249999999999998,18.41377481542538],[-12.0,-1.6208348754011475,21.66377481542538],[-18.5,-7.249999999999998,18.41377481542538]]},"to":{"body":"A","edges":[[-12.0,8.392304845413266,15.320508075688775]]},"continuity":["g0","g2"],"bulge":[-0.4,1.2],"body_names":["Bl"]}]}
      ),
    ),
  )
  let shape = body_named(model, "Bl").shape
  guard EdgeTable::of(shape, makers=model.run.makers()) is Some(table) else {
    fail("no body")
  }
  let p = @values.vec3(
    -20.238454387454063, -11.283123292237516, 8.92777371470992,
  )
  let on = table.names
    .mapi((i, _) => i)
    .filter(i => table.distance(i, p) < table.reach())
  assert_true(on.length() > 1)
  let former = former_edge_names(table.brep, shape.faces)
  let mut said = 0
  for i in on {
    said_of_picks.val = []
    guard table.locate(table.names[i], p) is One(hit) else { fail("not found") }
    assert_eq(hit.edge, i)
    assert_eq(said_of_picks.val.is_empty(), former[i] == table.names[i])
    if !said_of_picks.val.is_empty() {
      said += 1
    }
  }
  assert_true(said > 0)
  said_of_picks.val = []
}

///|
fn painted_as(
  got : (Array[Int32], Bool),
  want : (Array[Int32], Bool),
) -> Unit raise {
  assert_eq(got.0, want.0)
  assert_eq(got.1, want.1)
}

///|
test "a colour whose face had another name goes by its point, with a doubt" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r007-revolved-thicken","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.94,0.0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.5","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  )
  let shape = body_named(model, "Slab").shape
  guard shape.brep is Some(brep) else { fail("no body") }
  let document = model.run.document
  let mut swapped = 0
  for i, face in shape.faces {
    let point = Some(@faces.point_inside(brep, i))
    let ask = (name : String, point : @values.Vec3?, strict : Bool) => {
      let paint : Paint = { name: None, color: (1, 2, 3), opacity: 1.0, }
      document.painted(shape, { name: Some(name), point, strict, paint, })
    }
    painted_as(ask(face.name, point, false), ([i], true))
    if face.before() != face.name {
      swapped += 1
      // saved with the name it had: the point is on it, not on the one that has the name now
      painted_as(ask(face.before(), point, false), ([i], false))
      guard shape.faces.search_by(f => f.name == face.before()) is Some(k) else {
        fail("no face has the name")
      }
      // without a point, or by the name alone, on that one, and in doubt
      painted_as(ask(face.before(), None, false), ([k], false))
      painted_as(ask(face.before(), point, true), ([k], false))
    }
  }
  assert_true(swapped > 0)
}

///|
/// SolidCraft 0.70.0 gives the edge picked here this name; the edge between pieces of the same faces that the
/// name leads to here is another one.
test "a name of pieces that leads away from its pick says so" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r056-spl","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,-10,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-12.0,3.12]},{"fixed":false,"id":"p2","pos":[-4.0,2.86]},{"fixed":false,"id":"p3","pos":[4.0,0.22]},{"fixed":false,"id":"p4","pos":[12.0,1.49]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,10,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-12.0,0.28]},{"fixed":false,"id":"p2","pos":[-4.0,4.17]},{"fixed":false,"id":"p3","pos":[4.0,3.52]},{"fixed":false,"id":"p4","pos":[12.0,2.03]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_loft","sections":[{"sketch":1,"curves":["c1"]},{"sketch":2,"curves":["c1"]}],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"surface_ruled","body":"A","edges":[[-4,-10,2.86],[-12,0,1.7],[12,0,1.76],[4,10,3.52]],"distance":"3.67","mode":"angle","angle":"-58.67 deg","corners":"round","flip":true,"body_names":["T"],"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  )
  let shape = body_named(model, "T").shape
  guard EdgeTable::of(shape, makers=model.run.makers()) is Some(table) else {
    fail("no body")
  }
  said_of_picks.val = []
  let found = table.locate(
    "F4:blend(F3:face:0~3)#[F4:blend(F3:face:0~4)]|F4:blend(F3:face:0~4)",
    @values.vec3(13.22894388714201, -10.036779205480368, 2.8521927955691586),
  )
  assert_true(!(found is One({ on_point: true, .. })))
  assert_eq(said_of_picks.val.length(), 1)
  said_of_picks.val = []
}

///|
/// The pick was made at a thickness of 1.5 and is on neither of the like edges at 1.6: the name decides, and up
/// to version 21 it was the other edge's.
test "a place that fits no like edge says so in words of its own" {
  for
    text in [
      (
        #|{"format":"solidcraft/99","name":"p21base-f487407-a","units":"mm","next_id":6,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[14.94,0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.6","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[-1.8192166090011597,-10.317290306091309,15.429547309875488]],"edge_names":["F4:blend(F2:side:c1~2)|F4:inner(F2:side:c1)"],"body":"Slab","radius":"0.3","overflow":"keep_edges","turn":"auto","type":"fillet","id":5,"name":"Fillet1","suppressed":false,"param_names":["d1"]}]}
      ),
      (
        #|{"format":"solidcraft/99","name":"r007-revolved-thicken","units":"mm","next_id":6,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[14.94,0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.6","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"},{"plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[-5.551115123125783e-16,4.440892098500626e-16],"fixed":true,"link":"j1"},{"id":"p2","pos":[-9.844643806824948,3.5831573126373932],"fixed":true,"link":"j1"},{"id":"p3","pos":[10.476451117165755,0],"fixed":true,"link":"j1"}],"curves":[{"id":"a1","type":"arc","c":1,"a":2,"b":3,"construction":false,"link":"j1"}],"constraints":[],"links":[{"kind":"project","source":{"type":"edge","body":"Slab","at":[9.193950810921583,-5.022678219507799,15.42954734820659]},"edge_name":"F4:blend(F2:side:c1~2)|F4:inner(F2:side:c1)","id":"j1"}],"counters":{"a":1,"j":1,"p":3}},"type":"sketch","id":5,"name":"Sketch1","suppressed":false}]}
      ),
    ] {
    let model = Model::open(@utf8.encode(text))
    guard model.features().last() is Some(last) else { fail("no steps") }
    assert_eq(last.notes.filter(n => n.has_prefix(FITS_NOT)).length(), 1)
    assert_eq(last.notes.any(n => n.contains("was found by geometry")), false)
  }
}

///|
/// After an extension and a match the faces have the names of those they lie on, as in SolidCraft. Up to version 21
/// they were `F…:face:…` of the step: such names are found where they were picked, with a word.
test "names of version 21 after steps that name by place" {
  for
    case in [
      (
        #|{"format":"solidcraft/99","name":"f433038","units":"mm","next_id":23,"params":[],"features":[{"id":1,"name":"sketch1","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":3,"s":1},"curves":[{"construction":false,"degree":3,"id":"s1","pts":[1,2,3],"type":"spline"}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[-8.0,-2.5]},{"fixed":false,"id":"p2","pos":[1.5,7.0]},{"fixed":false,"id":"p3","pos":[8.0,7.0]}]}},{"id":2,"name":"surface_extrude2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["s1"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"7"},"body_names":["S"],"faced":true,"stays_surface":true},{"id":3,"name":"surface_extend3","type":"surface_extend","suppressed":false,"body":"S","edges":[[-8.0,-2.5,3.5]],"distance":"12","mode":"tangent"}]}
      ),
      (
        #|{"format":"solidcraft/95","name":"m-hi-g0","next_component_color_index":0,"next_id":90,"params":[],"sheet":{"active":"AL2","rules":[{"bend_radius":"2 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","gap":"2 mm","hem_gap":"0.01 mm","k_factor":"0.44","name":"AL2","relief_depth":"Thickness * 0.5","relief_width":"Thickness","thickness":"2 mm"}]},"units":"mm","features":[{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[0.0,-15.0,-6.0],"length":"20","width":"15","height":"9","operation":"new_body","body_names":["Body1"]},{"id":3,"name":"Sk3","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"k":4,"p":5},"curves":[{"id":"k1","construction":false,"type":"line","a":1,"b":2},{"id":"k2","construction":false,"type":"line","a":2,"b":3},{"id":"k3","construction":false,"type":"line","a":3,"b":4},{"id":"k4","construction":false,"type":"line","a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,5.0]},{"id":"p2","fixed":false,"pos":[20.0,5.0]},{"id":"p3","fixed":false,"pos":[20.0,15.0]},{"id":"p4","fixed":false,"pos":[0.0,15.0]}]}},{"id":4,"name":"patch4","type":"patch","suppressed":false,"sketch":3,"profiles":{"type":"all"},"body_names":["Skin"],"stays_surface":true},{"id":6,"name":"surface_match6","type":"surface_match","suppressed":false,"body":"Skin","target":"Body1","edges":[[10.0,0.0,3.0]],"order":"g0"}]}
      ),
    ] {
    let model = Model::open(@utf8.encode(case))
    guard model.run.document.features.last() is Some(last) else {
      fail("no steps")
    }
    let finder = FaceFinder::new(model.run, last)
    let mut changed = 0
    for at, body in model.run.bodies {
      let shape = body.shape
      guard EdgeTable::of(shape, makers=model.run.makers()) is Some(table) else {
        continue
      }
      let former = former_edge_names(table.brep, shape.faces)
      for i, name in table.names {
        said_of_picks.val = []
        if former[i] != name &&
          table.locate(former[i], table.middle(i)) is One(hit) {
          assert_eq(hit.edge, i)
          assert_eq(said_of_picks.val.length(), 1)
          changed += 1
        }
      }
      for i, face in shape.faces {
        if face.before() != face.name {
          said_of_picks.val = []
          let p = @faces.point_inside(table.brep, i)
          guard finder.locate(Some(at), face.before(), p) is At(b, k) else {
            fail("not found: \{face.before()}")
          }
          assert_true(b == at && finder.halves(b, k).contains(i))
          assert_eq(said_of_picks.val.length(), 1)
          // away from it nothing has the name
          let off = p + @values.vec3(0.0, 0.0, 1000.0)
          assert_true(finder.locate(Some(at), face.before(), off) is Gone)
          changed += 1
        }
      }
    }
    assert_true(changed > 0)
  }
  said_of_picks.val = []
}
