// The box of a body with free faces: a modelled thread's flanks lie within its rod, a coil's
// bulge out of all its edges.

///|
fn box_of_design(features : Array[String]) -> Box raise {
  let text = "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[\{features.join(",")}]}"
  let model = Model::open(@utf8.encode(text))
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  exact_box(brep)
}

///|
test "a threaded rod with a keyway" {
  let box = box_of_design([
    (
      #|{"id":1,"name":"C1","suppressed":false,"type":"cylinder","base":[0,0,0],"axis":[0,0,1],"radius":"5","height":"24","operation":"new_body","body_names":["Body1"]}
    ),
    (
      #|{"id":2,"name":"X2","suppressed":false,"type":"box","corner":[3,-1.5,-1],"length":"5","width":"3","height":"30","operation":"cut","targets":["Body1"]}
    ),
    (
      #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[-0.8682408883346515,4.92403876506104,4],"face_names":["F1:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[-0.8682408883346515,4.92403876506104,0]}
    ),
  ])
  let far = fmax(
    (box.lo - @values.vec3(-5.0, -5.0, 0.0)).len(),
    (box.hi - @values.vec3((25.0 - 2.25).sqrt(), 5.0, 24.0)).len(),
  )
  if far > 1.0e-6 {
    fail(
      "\{box.lo.x} \{box.lo.y} \{box.lo.z}, \{box.hi.x} \{box.hi.y} \{box.hi.z}",
    )
  }
}

///|
test "a coil's box isn't told by its control points" {
  let said = try
    box_of_design([
      (
        #|{"id":2,"name":"S2","type":"coil","diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
    ])
  catch {
    NotCovered(why) => why
    e => "\{e}"
  } noraise {
    _ => "a box"
  }
  assert_true(said == "the box of a body with a face like this")
}
