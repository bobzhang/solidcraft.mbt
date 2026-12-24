///|
/// The volume of the only body, after `change` was made to the definition of step 2, and that of
/// the same design opened afresh.
fn both_volumes(
  step : String,
  change : (Map[String, Json]) -> Unit,
) -> (Double, Double) raise {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","next_id":9,"params":[],"features":[
    $|{"id":1,"name":"Box1","type":"box","corner":[0,0,0],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    $|{"id":2,"name":"Step1",\{step}}]}
  let model = @build.Model::open(@utf8.encode(text))
  let design = model.design
  let fields = design.feature_fields(2)
  guard fields.get("type") is Some(String(kind)) else { fail("no kind") }
  change(fields)
  design.redefine_feature(2, { kind, title: "", fields, inputs: 0, bodies: 0, })
  model.update()
  (
    kept_volume(model, "Body1"),
    kept_volume(@build.Model::open(model.save()), "Body1"),
  )
}

///|
test "a step built again on something else is what the design says" {
  // Hollowed out from the end of the box, then from its top: only the face differs.
  let (now, afresh) = both_volumes(
    "\"type\":\"shell\",\"faces\":[[30,10,5]],\"face_names\":[\"F1:+x\"],\"thickness\":\"1\"",
    fields => {
      fields["faces"] = [[15, 10, 10]]
      fields["face_names"] = ["F1:+z"]
    },
  )
  assert_true((now - afresh).abs() < 1.0e-9)
  assert_true((now - (6000.0 - 28.0 * 18.0 * 9.0)).abs() < 1.0e-6)
  // And with the same face, to the other side of it.
  let (now, afresh) = both_volumes(
    "\"type\":\"shell\",\"faces\":[[30,10,5]],\"face_names\":[\"F1:+x\"],\"thickness\":\"1\"",
    fields => fields["direction"] = "outside",
  )
  assert_true((now - afresh).abs() < 1.0e-9)
}
