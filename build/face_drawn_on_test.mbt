// Sketches on faces held by a name or a pick alone. New in this port: SolidCraft 0.70.0 gave the
// volumes, areas and messages.

///|
fn drawn_on_face_gives(
  features : String,
  volume : Double,
  area : Double,
  said : Array[String],
) -> Unit raise {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[\{features.split("\n").map(l => l.to_owned()).join(",")}]}",
    ),
  )
  guard! model.bodies() is [{ brep: Some(brep), .. }, ..]
  let m = @tess.measure(brep)
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-9 * b
  if !(near(m.volume, volume) && near(m.area, area)) {
    fail("\{m.volume} \{m.area}")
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
test "a sketch lies on the face of its name" {
  drawn_on_face_gives(
    (
      #|{"id":1,"name":"S1","type":"box","corner":[0,0,0],"length":"49","width":"43","height":"10","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"move","bodies":["P"],"translate":["-14","6","7"]}
      #|{"id":12,"name":"S12","type":"cylinder","base":[24.5,21.5,-50],"axis":[0,0,1],"radius":"5","height":"150","operation":"new_body","body_names":["C"]}
      #|{"id":13,"name":"S13","type":"combine","target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":5,"name":"S5","type":"sketch","plane":{"type":"face","plane":{"origin":[-14,1,7],"x_dir":[1,0,0],"y_dir":[0,0,1]},"at":[10.5,1,12.0],"name":"F1:-y"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[16.333333333333332,5.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":0,"r":2,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","sketch":5,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"12"},"operation":"join","body_names":[]}
    ),
    20435.398284,
    6361.87608005,
    [],
  )
}

///|
test "without a name it lies on the nearest flat face that looks its way" {
  drawn_on_face_gives(
    (
      #|{"id":1,"name":"S1","type":"box","corner":[0,0,0],"length":"55","width":"52","height":"25","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"move","bodies":["P"],"translate":["-12","3","7"]}
      #|{"id":12,"name":"S12","type":"cylinder","base":[27.5,26.0,-50],"axis":[0,0,1],"radius":"5","height":"150","operation":"new_body","body_names":["C"]}
      #|{"id":13,"name":"S13","type":"combine","target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":5,"name":"S5","type":"sketch","plane":{"type":"face","plane":{"origin":[-12,-11,7],"x_dir":[1,0,0],"y_dir":[0,0,1]},"at":[15.5,-11,19.5]},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[18.333333333333332,12.5],"fixed":false}],"curves":[{"id":"o","type":"circle","c":0,"r":2,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","sketch":5,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"6"},"operation":"join","body_names":[]}
    ),
    69611.9028152,
    11773.7167544,
    [],
  )
  drawn_on_face_gives(
    (
      #|{"id":1,"name":"S1","type":"box","corner":[0,0,0],"length":"46","width":"33","height":"23","operation":"new_body","body_names":["P"]}
      #|{"id":12,"name":"S12","type":"cylinder","base":[23.0,16.5,-50],"axis":[0,0,1],"radius":"5","height":"150","operation":"new_body","body_names":["C"]}
      #|{"id":13,"name":"S13","type":"combine","target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":5,"name":"S5","type":"sketch","plane":{"type":"face","plane":{"origin":[60,0,0],"x_dir":[0,1,0],"y_dir":[0,0,1]},"at":[60,16.5,11.5]},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[15.333333333333334,11.5],"fixed":false}],"curves":[{"id":"o","type":"circle","c":0,"r":3,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","sketch":5,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"-6"},"operation":"cut","body_names":[]}
    ),
    32937.9382209,
    7348.58401318,
    [],
  )
}

///|
test "a pick on no face is said" {
  drawn_on_face_gives(
    (
      #|{"id":1,"name":"S1","type":"box","corner":[0,0,0],"length":"39","width":"32","height":"22","operation":"new_body","body_names":["P"]}
      #|{"id":12,"name":"S12","type":"cylinder","base":[19.5,16.0,-50],"axis":[0,0,1],"radius":"5","height":"150","operation":"new_body","body_names":["C"]}
      #|{"id":13,"name":"S13","type":"combine","target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":5,"name":"S5","type":"sketch","plane":{"type":"face","plane":{"origin":[0,0,19],"x_dir":[1,0,0],"y_dir":[0,1,0]},"at":[19.5,16.0,19],"centred":true},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[13.0,10.666666666666666],"fixed":false}],"curves":[{"id":"o","type":"circle","c":0,"r":3,"construction":false}]}}
      #|{"id":6,"name":"S6","type":"extrude","sketch":5,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"-6"},"operation":"new_body","body_names":["Q"]}
    ),
    25728.1240405,
    6154.07075111,
    [
      "no face is at the point the sketch was placed on, [19.5, 16, 19]; the sketch is on the plane of the nearest flat face facing the same way: check it",
    ],
  )
}
