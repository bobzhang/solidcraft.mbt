// Sketches on a face whose saved name is of none any more: they must not be drawn where the face
// was without a word.

///|
/// A plate 10 high, a sketch saved on the face `plane` and a pad on it: what each of the two came to.
fn pad_on(plane : String) -> String raise {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","next_id":9,"params":[],"features":[
    $|{"id":1,"name":"Box1","type":"box","corner":[0,0,0],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Plate"]},
    $|{"id":2,"name":"Sketch1","type":"sketch","plane":{"type":"face",\{plane}},"sketch":{"constraints":[],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[5,5]},{"id":"p2","pos":[13,5]},{"id":"p3","pos":[13,13]},{"id":"p4","pos":[5,13]}],"curves":[{"id":"l1","type":"line","a":1,"b":2},{"id":"l2","type":"line","a":2,"b":3},{"id":"l3","type":"line","a":3,"b":4},{"id":"l4","type":"line","a":4,"b":1}]}},
    $|{"id":3,"name":"Extrude1","type":"extrude","sketch":2,"profiles":{"type":"all"},"extent":{"convention":"total_distance","distance":"6","direction":"positive"},"operation":"new_body","body_names":["Pad"]}]}
  let model = @build.Model::open(@utf8.encode(text))
  model.features().to_owned()[1:]
  .iter()
  .map(f => {
    let said = match f.outcome {
      Failed(why) => why
      NotCovered(why) => "not built: \{why}"
      _ => f.bodies.map(b => b.name).join(" ")
    }
    "\{said} [\{f.notes.join(", ")}]"
  })
  .join("; ")
}

///|
test "a sketch on a face that is gone" {
  let up = "\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]"
  // The plate's top as it is named.
  inspect(
    pad_on(
      "\"plane\":{\"origin\":[0,0,10],\{up}},\"at\":[15,10,10],\"name\":\"F1:+z\"",
    ),
    content=(
      #| []; Pad []
    ),
  )
  // A name of none, with the top still where the sketch was put: SolidCraft 0.70.0 refuses it.
  inspect(
    pad_on(
      "\"plane\":{\"origin\":[0,0,10],\{up}},\"at\":[15,10,10],\"name\":\"F7:+z\"",
    ),
    content=(
      #|Sketch1: the reference `F7:+z` no longer exists as it was picked; reselect it []; sketch `Sketch1` failed: Sketch1: the reference `F7:+z` no longer exists as it was picked; reselect it []
    ),
  )
  // And with nothing there.
  inspect(
    pad_on(
      "\"plane\":{\"origin\":[0,0,14],\{up}},\"at\":[15,10,14],\"name\":\"F7:+z\"",
    ),
    content=(
      #|Sketch1: the reference `F7:+z` no longer exists as it was picked; reselect it []; sketch `Sketch1` failed: Sketch1: the reference `F7:+z` no longer exists as it was picked; reselect it []
    ),
  )
  // A name only a sheet gave.
  inspect(
    pad_on(
      "\"plane\":{\"origin\":[0,0,14],\{up}},\"at\":[15,10,14],\"name\":\"sheet:Plate:base:top\"",
    ),
    content=(
      #|lost face attachment: the sheet face `sheet:Plate:base:top` no longer exists; reattach the sketch to a face []; sketch `Sketch1` failed: lost face attachment: the sheet face `sheet:Plate:base:top` no longer exists; reattach the sketch to a face []
    ),
  )
  // On the plate's bottom, but facing up, as no face there does.
  inspect(
    pad_on(
      "\"plane\":{\"origin\":[0,0,0],\{up}},\"at\":[15,10,0],\"name\":\"F7:-z\"",
    ),
    content=(
      #|Sketch1: the reference `F7:-z` no longer exists as it was picked; reselect it []; sketch `Sketch1` failed: Sketch1: the reference `F7:-z` no longer exists as it was picked; reselect it []
    ),
  )
}
