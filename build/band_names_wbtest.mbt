// Bands between the same two faces, and what a saved name means of them: the app's answers for a
// chamfer picked by its names, on the edge and beside another one, and the names of version 21.1.

///|
/// Each design with the picks made on it by a later chamfer: the edge's name in SolidCraft, a
/// point, and the volume SolidCraft has then.
let bands : Array[(String, Array[(String, Double, Double, Double, Double)])] = [
  (
    (
      #|{"format":"solidcraft/98","name":"m","units":"mm","params":[],"features":[{"type":"box","corner":["-20","-20","0"],"length":"40","width":"40","height":"10","operation":"new_body","id":1,"name":"S1","suppressed":false,"body_names":["A"]},{"type":"cylinder","base":["0","0","-1"],"axis":[0,0,1],"radius":"8","height":"12","operation":"cut","id":2,"name":"S2","suppressed":false},{"type":"box","corner":["5","-2","7"],"length":"6","width":"4","height":"10","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"chamfer","edges":[[4.898587196589413e-16,8.0,10]],"distance":"0.8","id":4,"name":"S4","suppressed":false}],"next_id":6}
    ),
    [
      (
        "F2:side|F4:blend(F1:+z|F2:side~1)#[F3:+y]", 7.262057162694886, 3.355968677707214,
        9.199999999999994, 13937.0325944,
      ),
      (
        "F2:side|F4:blend(F1:+z|F2:side~1)#[F3:+y]", -7.262057162694886, -3.355968677707214,
        9.199999999999994, 13937.0325944,
      ),
      (
        "F2:side|F4:blend(F1:+z|F2:side~1)#[F3:-y]", -7.870448729999265, -1.4338886945829945,
        9.2, 13936.8891398,
      ),
      (
        "F2:side|F4:blend(F1:+z|F2:side~1)#[F3:-y]", 7.870448729999265, 1.4338886945829945,
        9.2, 13936.8891398,
      ),
      (
        "F1:+z|F4:blend(F1:+z|F2:side~1)#[F3:+y]", 8.03091374914291, 3.597836065447863,
        9.999999999999988, 13937.030877,
      ),
      (
        "F1:+z|F4:blend(F1:+z|F2:side~1)#[F3:+y]", -8.03091374914291, -3.597836065447863,
        9.999999999999988, 13937.030877,
      ),
      (
        "F1:+z|F4:blend(F1:+z|F2:side~1)#[F3:-y]", -8.638443909885023, -1.6784775291228495,
        10.0, 13936.873366,
      ),
      (
        "F1:+z|F4:blend(F1:+z|F2:side~1)#[F3:-y]", 8.638443909885023, 1.6784775291228495,
        10.0, 13936.873366,
      ),
    ],
  ),
  (
    (
      #|{"format":"solidcraft/98","name":"m","units":"mm","params":[],"features":[{"type":"cylinder","base":["0","0","0"],"axis":[0,0,1],"radius":"8","height":"10","operation":"new_body","id":1,"name":"S1","suppressed":false,"body_names":["A"]},{"type":"box","corner":["5","-2","7"],"length":"6","width":"4","height":"10","operation":"cut","id":2,"name":"S2","suppressed":false},{"type":"chamfer","edges":[[4.898587196589413e-16,8.0,10]],"distance":"0.8","id":3,"name":"S3","suppressed":false}],"next_id":5}
    ),
    [
      (
        "F1:top|F3:blend(F1:side|F1:top~1)#[F2:+y]", 6.491682253349583, 3.114171080969395,
        10.000000000000016, 1961.36642465,
      ),
      (
        "F1:top|F3:blend(F1:side|F1:top~1)#[F2:+y]", -6.491682253349583, -3.114171080969395,
        10.000000000000016, 1961.36642465,
      ),
      (
        "F1:top|F3:blend(F1:side|F1:top~1)#[F2:-y]", -7.10125191485068, -1.1883691521701314,
        10.0, 1961.23786938,
      ),
      (
        "F1:top|F3:blend(F1:side|F1:top~1)#[F2:-y]", 7.10125191485068, 1.1883691521701314,
        10.0, 1961.23786938,
      ),
      (
        "F1:side|F3:blend(F1:side|F1:top~1)#[F2:+y]", 7.262057162694247, 3.355968677708594,
        9.200000000000017, 1961.36470223,
      ),
      (
        "F1:side|F3:blend(F1:side|F1:top~1)#[F2:+y]", -7.262057162694247, -3.355968677708594,
        9.200000000000017, 1961.36470223,
      ),
      (
        "F1:side|F3:blend(F1:side|F1:top~1)#[F2:-y]", -7.87044872643873, -1.4338887141263623,
        9.199999999999996, 1961.2220905,
      ),
      (
        "F1:side|F3:blend(F1:side|F1:top~1)#[F2:-y]", 7.87044872643873, 1.4338887141263623,
        9.199999999999996, 1961.2220905,
      ),
    ],
  ),
  (
    (
      #|{"format":"solidcraft/98","name":"m","units":"mm","params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","id":1,"name":"S1","suppressed":false,"body_names":["A"]},{"type":"box","corner":["15","-1","6"],"length":"8","width":"12","height":"10","operation":"cut","id":2,"name":"S2","suppressed":false},{"type":"chamfer","edges":[[5,0,10],[30,0,10]],"distance":"0.8","id":3,"name":"S3","suppressed":false}],"next_id":5}
    ),
    [
      (
        "F1:+z|F3:blend(F1:+z|F1:-y~2)#[F1:+x,F2:+x]", 31.5, 0.7999999999999999,
        10.0, 11637.6998959,
      ),
      (
        "F1:+z|F3:blend(F1:+z|F1:-y~2)#[F1:+x,F2:+x]", 13.5, 0.7999999999999999,
        10.0, 11637.6998959,
      ),
      (
        "F1:+z|F3:blend(F1:+z|F1:-y~2)#[F1:-x,F2:-x]", 7.5, 0.7999999999999999, 10.0,
        11637.706967,
      ),
      (
        "F1:+z|F3:blend(F1:+z|F1:-y~2)#[F1:-x,F2:-x]", 37.5, 0.7999999999999999,
        10.0, 11637.706967,
      ),
      (
        "F1:-y|F3:blend(F1:+z|F1:-y~2)#[F1:+x,F2:+x]", 31.5, 0.0, 9.2, 11637.6998959,
      ),
      (
        "F1:-y|F3:blend(F1:+z|F1:-y~2)#[F1:+x,F2:+x]", 13.5, 0.0, 9.2, 11637.6998959,
      ),
      (
        "F1:-y|F3:blend(F1:+z|F1:-y~2)#[F1:-x,F2:-x]", 7.5, 0.0, 9.2, 11637.706967,
      ),
      (
        "F1:-y|F3:blend(F1:+z|F1:-y~2)#[F1:-x,F2:-x]", 37.5, 0.0, 9.2, 11637.706967,
      ),
    ],
  ),
  (
    (
      #|{"format":"solidcraft/98","name":"m","units":"mm","params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","id":1,"name":"S1","suppressed":false,"body_names":["A"]},{"type":"box","corner":["15","-1","6"],"length":"8","width":"12","height":"10","operation":"cut","id":2,"name":"S2","suppressed":false},{"type":"chamfer","edges":[[5,0,10]],"distance":"0.8","id":3,"name":"S3","suppressed":false}],"next_id":5}
    ),
    [
      ("F1:+z|F3:blend(0)", 7.5, 0.7999999999999999, 10.0, 11643.146967),
      ("F1:+z|F3:blend(0)", 37.5, 0.7999999999999999, 10.0, 11643.146967),
      ("F1:-y|F3:blend(0)", 7.5, 0.0, 9.2, 11643.146967),
      ("F1:-y|F3:blend(0)", 37.5, 0.0, 9.2, 11643.146967),
    ],
  ),
  (
    (
      #|{"format":"solidcraft/98","name":"m","units":"mm","params":[],"features":[{"type":"cylinder","base":["0","0","0"],"axis":[0,0,1],"radius":"8","height":"10","operation":"new_body","id":1,"name":"S1","suppressed":false,"body_names":["A"]},{"type":"box","corner":["5","-2","7"],"length":"6","width":"4","height":"10","operation":"cut","id":2,"name":"S2","suppressed":false},{"type":"box","corner":["-11","-2","7"],"length":"6","width":"4","height":"10","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"chamfer","edges":[[4.898587196589413e-16,8.0,10],[4.898587196589413e-16,-8.0,10]],"distance":"0.8","id":4,"name":"S4","suppressed":false}],"next_id":6}
    ),
    [
      (
        "F1:top|F4:blend(F1:side|F1:top~3)#[F2:+y]", 6.491682253349583, 3.114171080969395,
        10.000000000000016, 1927.67076048,
      ),
      (
        "F1:top|F4:blend(F1:side|F1:top~3)#[F2:+y]", -6.491682253349583, -3.114171080969395,
        10.000000000000016, 1927.67076048,
      ),
      (
        "F1:top|F4:blend(F1:side|F1:top~3)#[F3:+y]", -1.188368938081105, 7.1012519506777085,
        10.000000000000027, 1927.62206865,
      ),
      (
        "F1:top|F4:blend(F1:side|F1:top~3)#[F3:+y]", 1.188368938081105, -7.1012519506777085,
        10.000000000000027, 1927.62206865,
      ),
      (
        "F1:top|F4:blend(F1:side|F1:top~3)#[F2:-y,F3:-y]", 1.2771024682223242e-08,
        -7.199999999999996, 9.99999999999999, 1927.61364843,
      ),
      (
        "F1:top|F4:blend(F1:side|F1:top~3)#[F2:-y,F3:-y]", -1.2771024682223242e-08,
        7.199999999999996, 9.99999999999999, 1927.61364843,
      ),
      (
        "F1:side|F4:blend(F1:side|F1:top~3)#[F2:+y]", 7.262057162694247, 3.355968677708594,
        9.200000000000017, 1927.66903805,
      ),
      (
        "F1:side|F4:blend(F1:side|F1:top~3)#[F2:+y]", -7.262057162694247, -3.355968677708594,
        9.200000000000017, 1927.66903805,
      ),
      (
        "F1:side|F4:blend(F1:side|F1:top~3)#[F2:-y,F3:-y]", 1.460120468976811e-08,
        -7.999999999999994, 9.199999999999989, 1927.60487953,
      ),
      (
        "F1:side|F4:blend(F1:side|F1:top~3)#[F2:-y,F3:-y]", -1.460120468976811e-08,
        7.999999999999994, 9.199999999999989, 1927.60487953,
      ),
      (
        "F1:side|F4:blend(F1:side|F1:top~3)#[F3:+y]", -1.4338884256546154, 7.870448778994354,
        9.200000000000033, 1927.61502218,
      ),
      (
        "F1:side|F4:blend(F1:side|F1:top~3)#[F3:+y]", 1.4338884256546154, -7.870448778994354,
        9.200000000000033, 1927.61502218,
      ),
    ],
  ),
  (
    (
      #|{"format":"solidcraft/98","name":"m","units":"mm","params":[],"features":[{"type":"cylinder","base":["0","0","0"],"axis":[0,0,1],"radius":"8","height":"10","operation":"new_body","id":1,"name":"S1","suppressed":false,"body_names":["A"]},{"type":"box","corner":["5","-2","7"],"length":"6","width":"4","height":"10","operation":"cut","id":2,"name":"S2","suppressed":false},{"type":"box","corner":["-11","-2","7"],"length":"6","width":"4","height":"10","operation":"cut","id":3,"name":"S3","suppressed":false},{"type":"chamfer","edges":[[4.898587196589413e-16,8.0,10]],"distance":"0.8","id":4,"name":"S4","suppressed":false}],"next_id":6}
    ),
    [
      (
        "F1:top|F4:blend(0)#[F2:+y]", 6.491682253349583, 3.114171080969395, 10.000000000000016,
        1934.15041013,
      ),
      (
        "F1:top|F4:blend(0)#[F2:+y]", -6.491682253349583, -3.114171080969395, 10.000000000000016,
        1934.15041013,
      ),
      (
        "F1:top|F4:blend(0)#[F3:+y]", -1.188368938081105, 7.1012519506777085, 10.000000000000027,
        1934.10171831,
      ),
      (
        "F1:top|F4:blend(0)#[F3:+y]", 1.188368938081105, -7.1012519506777085, 10.000000000000027,
        1934.10171831,
      ),
      (
        "F1:side|F4:blend(0)#[F2:+y]", 7.262057162694247, 3.355968677708594, 9.200000000000017,
        1934.1486877,
      ),
      (
        "F1:side|F4:blend(0)#[F2:+y]", -7.262057162694247, -3.355968677708594, 9.200000000000017,
        1934.1486877,
      ),
      (
        "F1:side|F4:blend(0)#[F3:+y]", -1.4338884256546154, 7.870448778994354, 9.200000000000033,
        1934.09467184,
      ),
      (
        "F1:side|F4:blend(0)#[F3:+y]", 1.4338884256546154, -7.870448778994354, 9.200000000000033,
        1934.09467184,
      ),
    ],
  ),
]

///|
test "a chamfer on a band finds the edge SolidCraft's name means" {
  let mut made = 0
  for design in bands {
    let (text, picks) = design
    guard! text.rev_split_once("],\"next_id\"") is Some((steps, _))
    for pick in picks {
      let (name, x, y, z, volume) = pick
      let model = Model::open(
        @utf8.encode(
          "\{steps},{\"type\":\"chamfer\",\"id\":9,\"name\":\"C\",\"suppressed\":false,\"edges\":[[\{x},\{y},\{z}]],\"edge_names\":[\"\{name}\"],\"distance\":\"0.1\",\"tangent_chain\":false}]}",
        ),
      )
      guard! model.features().last() is Some(last)
      match last.reason() {
        None => {
          guard! model.bodies() is [{ brep: Some(brep), not_final: None, .. }]
          let ours = @tess.measure(brep).volume
          assert_true((ours - volume).abs() <= 1.0e-7 * volume)
          made += 1
        }
        // The edge is found; the chamfer of it isn't made yet.
        Some(why) => assert_true(why.contains("a blend of an arc between"))
      }
    }
  }
  assert_true(made >= 14)
}

///|
test "a band's name of version 21 finds it by the pick, with a word" {
  let mut other = 0
  for design in bands {
    guard! Model::open(@utf8.encode(design.0)).own_bodies() is [body]
    guard! EdgeTable::of(body.shape) is Some(table)
    let former = former_edge_names(table.brep, table.faces)
    for i, name in table.names {
      if !name.contains(":blend(") {
        continue
      }
      let at = table.middle(i)
      let (found, said) = overhearing(() => table.locate(name, at))
      guard! found is One({ edge, .. })
      assert_true(edge == i)
      assert_true(said.length() == 0)
      let (found, said) = overhearing(() => table.locate(former[i], at))
      guard! found is One({ edge, .. })
      assert_true(edge == i)
      if former[i] != name {
        other += 1
        assert_true(said.length() == 1)
      }
      // Picked on a like one, it is that one.
      for k, one in table.names {
        if k != i &&
          one != name &&
          order_out(former[k], false) == order_out(former[i], false) {
          let (found, said) = overhearing(() => {
            table.locate(former[i], table.middle(k))
          })
          guard! found is One({ edge, .. })
          assert_true(edge == k)
          assert_true(said.length() == 1)
        }
      }
    }
  }
  assert_true(other > 20)
}

///|
test "a sketch and a colour on a band stay on it, by its name now and that of version 21" {
  let mut other = 0
  for design in bands {
    let model = Model::open(@utf8.encode(design.0))
    guard! model.own_bodies() is [body]
    guard! body.shape.brep is Some(brep)
    for i, face in body.shape.faces {
      guard face.name.contains(":blend(") &&
        flat_side(brep.faces[i].surface) is Some((p, n)) else {
        continue
      }
      let (_, at) = @tess.face_centre(brep, i)
      guard! plane_from_normal(at, n) is Some(own)
      let mut names = [face.name]
      if face.before() != face.name {
        names = [face.name, face.before()]
        other += 1
      }
      for name in names {
        let saved : Json = {
          "type": "face",
          "plane": {
            "origin": [at.x, at.y, at.z],
            "x_dir": [own.x.x, own.x.y, own.x.z],
            "y_dir": [own.y.x, own.y.y, own.y.z],
          },
          "at": [at.x, at.y, at.z],
          "name": name,
        }
        guard! saved is Object(picked)
        let f : Feature = { ..frame_of(0), fields: { "plane": saved }, }
        let (drawn, said) = overhearing(() => model.run.face_drawn_on(f))
        guard! drawn is Some(plane)
        assert_true(plane.normal().cross(n).len() < 1.0e-9)
        assert_true((plane.origin - p).dot(n).abs() < 1.0e-6)
        assert_true(said.is_empty() == (name == face.name))
        let (hits, said) = overhearing(() => model.run.found_faces(f, picked))
        guard! hits is [hit] && flat_side(hit.face.surface) is Some((q, m))
        assert_true(physical_equal(hit.face, brep.faces[i]))
        assert_true(m.cross(n).len() < 1.0e-9 && (q - p).dot(n).abs() < 1.0e-6)
        assert_true(said.is_empty() == (name == face.name))
        guard! FacePaint::read({
            "name": name,
            "point": [at.x, at.y, at.z],
            "look": { "color": [1, 0, 0] },
          })
          is Some(paint)
        let (faces, sure) = model.run.document.painted(body.shape, paint)
        assert_true(sure && faces.contains(i))
        assert_true(name == face.name || faces == [i])
      }
    }
  }
  assert_true(other >= 3)
}

///|
fn colour_goes_to(
  got : (Array[Int32], Bool),
  want : (Array[Int32], Bool),
) -> Unit raise {
  assert_eq(got.0, want.0)
  assert_eq(got.1, want.1)
}

///|
test "a colour saved with a band's name stays on it where the names have changed places since" {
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
    colour_goes_to(ask(face.name, point, false), ([i], true))
    if face.before() != face.name {
      swapped += 1
      // saved with the name it had: the point is on it, not on the one that has the name now
      colour_goes_to(ask(face.before(), point, false), ([i], false))
      guard shape.faces.search_by(f => f.name == face.before()) is Some(k) else {
        fail("no face has the name")
      }
      // without a point, or by the name alone, on that one, and in doubt
      colour_goes_to(ask(face.before(), None, false), ([k], false))
      colour_goes_to(ask(face.before(), point, true), ([k], false))
    }
  }
  assert_true(swapped > 0)
}
