///|
/// The threads noted on the bodies of a design of these steps: the body, the size, the two ends
/// of the axis and the two radii.
fn noted(steps : String) -> Array[String] raise {
  let text =
    $|{"format":"solidcraft/99","name":"T","units":"mm","next_id":50,"params":[],"features":[
    $|{"id":1,"name":"Box","type":"box","suppressed":false,"corner":[0,0,0],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["Plate"]},
    $|\{steps}]}
  let model = @build.Model::open(@utf8.encode(text))
  let out = []
  let n = (x : Double) => ((x * 1.0e6).round() / 1.0e6 + 0.0).to_string()
  let p = (v : @values.Vec3) => "\{n(v.x)} \{n(v.y)} \{n(v.z)}"
  for feature in model.features() {
    assert_true(feature.outcome is Made)
  }
  for body in model.own_bodies() {
    for t in body.threads {
      out.push(
        "\{body.name} \{t.designation} \{p(t.origin + t.axis.scale(t.start))} | \{p(t.origin + t.axis.scale(t.end))} | \{n(t.crest)} \{n(t.root)}",
      )
    }
    if body.threads_doubt is Some(why) {
      out.push("\{body.name}: \{why}")
    }
  }
  out
}

///|
let tapped : String =
  #|{"id":2,"name":"Hole","type":"hole","suppressed":false,"position":[10,10,10],"direction":[0,0,-1],"diameter":"5","thread":"M6","thread_depth":"4","depth":"7"}

///|
test "a tapped hole's thread goes as deep as it says, and with its copies and its body" {
  assert_eq(noted(tapped), ["Plate M6 10 10 6 | 10 10 10 | 2.5 3"])
  let patterned =
    $|\{tapped},
    #|{"id":3,"name":"Pattern","type":"pattern","suppressed":false,"features":[2],"bodies":[],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"15"}}
  assert_eq(noted(patterned), [
    "Plate M6 10 10 6 | 10 10 10 | 2.5 3", "Plate M6 25 10 6 | 25 10 10 | 2.5 3",
  ])
  let moved =
    $|\{tapped},
    #|{"id":3,"name":"Move","type":"move","suppressed":false,"bodies":["Plate"],"translate":["5","0","2"],"rotate_axis":[0,0,1],"angle":"90 deg"}
  assert_eq(noted(moved), ["Plate M6 -5 10 8 | -5 10 12 | 2.5 3"])
  // Another copy of the body has them too, a scaled body none.
  let copied =
    $|\{tapped},
    #|{"id":3,"name":"Pattern","type":"pattern","suppressed":false,"features":[],"bodies":["Plate"],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"50"},"body_names":["Second"]}
  assert_eq(noted(copied), [
    "Plate M6 10 10 6 | 10 10 10 | 2.5 3", "Second M6 60 10 6 | 60 10 10 | 2.5 3",
  ])
  let scaled =
    $|\{tapped},
    #|{"id":3,"name":"Scale","type":"scale","suppressed":false,"bodies":["Plate"],"factor":"2","origin":["0","0","0"]}
  assert_eq(noted(scaled), [])
}

///|
test "a thread noted on a shaft stays when the shaft is joined to another body" {
  let shaft =
    #|{"id":2,"name":"Pin","type":"cylinder","suppressed":false,"base":["20","15","10"],"axis":[0,0,1],"radius":"4","height":"20","operation":"new_body","body_names":["Pin"]},
    #|{"id":3,"name":"Thread","type":"thread","suppressed":false,"face":[24,15,20],"designation":"M8","series":"iso_metric_coarse","length":"12","from":[24,15,30]}
  let got = noted(shaft)
  assert_eq(got.length(), 1)
  assert_true(got[0].has_prefix("Pin M8 20 15 18 | 20 15 30 | 4 3."))
  let joined = (step : String) => {
    (
      $|\{shaft},
      $|{"id":4,"name":"Join","suppressed":false,\{step}}
    )
  }
  let bridged = joined(
    (
      #|"type":"box","corner":[14,9,8],"length":"12","width":"12","height":"4","operation":"join"
    ),
  )
  assert_eq(noted(bridged).map(s => s.replace(old="Plate", new="Pin")), got)
  // Combine leaves the threads of its tools behind, and the body says so.
  let onto_pin = joined(
    (
      #|"type":"combine","target":"Pin","tools":["Plate"],"keep_tools":false,"operation":"join"
    ),
  )
  assert_eq(noted(onto_pin), got)
  let onto_plate = joined(
    (
      #|"type":"combine","target":"Plate","tools":["Pin"],"keep_tools":false,"operation":"join"
    ),
  )
  assert_eq(noted(onto_plate), [
    "Plate: the threads of `Pin`, combined with it, aren't followed",
  ])
}

///|
/// What becomes of the last of a design's steps, and what it says.
fn last_step(steps : String) -> (String, Array[String]) raise {
  let text =
    $|{"format":"solidcraft/99","name":"T","units":"mm","next_id":50,"params":[],"features":[
    $|{"id":1,"name":"Box","type":"box","suppressed":false,"corner":[0,0,0],"length":"80","width":"40","height":"16","operation":"new_body","body_names":["Plate"]},
    $|\{steps}]}
  let last = @build.Model::open(@utf8.encode(text)).features().last().unwrap()
  (
    match last.outcome {
      Failed(why) => why
      Made => "made"
      _ => "neither"
    },
    last.notes,
  )
}

///|
test "a tapped hole says where its thread is cut short, and fails where a cut took its wall" {
  let hole = (depth : String, thread : String) => {
    (
      $|{"id":2,"name":"Hole","type":"hole","suppressed":false,"position":[10,10,16],"direction":[0,0,-1],"diameter":"5","thread":"M6","thread_depth":"\{thread}","depth":"\{depth}"}
    )
  }
  assert_eq(
    last_step(hole("7", "9")),
    (
      "made",
      [
        "thread depth 9 mm is longer than the 7 mm wall; threaded along the whole wall",
      ],
    ),
  )
  assert_eq(last_step(hole("7", "7")), ("made", []))
  // A hole as deep as the plate leaves it, and says nothing.
  assert_eq(last_step(hole("16", "20")), ("made", []))
  // A slot has cut the wall away half way along the hole, on the side the original looks at.
  let cut =
    #|{"id":2,"name":"Slot","type":"box","suppressed":false,"corner":[-1,18,4],"length":"82","width":"5","height":"3","operation":"cut"},
    #|{"id":3,"name":"Hole","type":"hole","suppressed":false,"position":[12.5,0,8],"direction":[0,1,0],"diameter":"5","thread":"M6","thread_depth":"24"}
  assert_eq(last_step(cut), ("no cylindrical face there to thread", []))
}
