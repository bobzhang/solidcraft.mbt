// Which faces the colours given to faces are on.

///|
/// The faces of the first body that have a colour of their own, with its red part.
fn painted(text : String) -> (Array[(String, Int32)], String?) raise {
  guard! @build.Model::open(@utf8.encode(text)).bodies() is [body, ..]
  let faces = body.face_looks.map(l => (body.faces[l.0].name, l.1.0))
  faces.sort_by((a, b) => a.0.lexical_compare(b.0))
  (faces, body.face_looks_doubt)
}

///|
test "a face known by its number is told by where it was picked" {
  @debug.assert_eq(
    painted(
      (
        #|{"format":"solidcraft/99","name":"y1.json:f303171","units":"mm","params":[{"name":"SkP","expr":"23 mm","unit":"mm","model":false}],"features":[
        #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,0.0],"length":"57","width":"48","height":"28","operation":"new_body"},
        #|{"id":2,"name":"Shell1","suppressed":false,"param_names":["d4"],"face_names":["F1:+z"],"type":"shell","faces":[[19.0,16.0,28.0]],"thickness":"1"},
        #|{"id":3,"name":"Torus1","suppressed":false,"param_names":["d5","d6"],"name_kept_by":[],"type":"torus","center":[0.0,34.0,14.5],"major":"14","minor":"2","operation":"join"}],
        #|"appearances":{"faces":[
        #|{"body":"Body1","point":[4.882163553974666,49.1400132338884,14.98801387625744],"look":{"name":"Custom","color":[208,192,240],"opacity":1.0},"name":"F3:face:11"},
        #|{"body":"Body1","point":[19.0,32.0,0.0],"look":{"name":"Custom","color":[255,195,55],"opacity":1.0},"name":"F1:-z"},
        #|{"body":"Body1","point":[19.0,0.0,9.333333333333334],"look":{"name":"Custom","color":[51,130,192],"opacity":0.4},"name":"F1:-y"},
        #|{"body":"Body1","point":[0.0,46.28437207355979,21.060318166241135],"look":{"name":"Custom","color":[50,21,33],"opacity":0.4},"name":"F1:-x"}]}}
      ),
    ),
    ([("F1:-x", 50), ("F1:-y", 51), ("F1:-z", 255), ("F3:face:12", 208)], None),
  )
}

///|
test "a number no face has any more" {
  @debug.assert_eq(
    painted(
      (
        #|{"format":"solidcraft/99","name":"r1.json:f200051","units":"mm","params":[],"features":[
        #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,0.0],"length":"28","width":"40","height":"28","operation":"new_body"},
        #|{"id":2,"name":"Torus1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"torus","center":[9.0,0.0,0.0],"major":"13","minor":"4.5","operation":"intersect"},
        #|{"id":3,"name":"Move1","suppressed":false,"param_names":["d6","d7","d8","d9"],"type":"move","bodies":["Body1"],"translate":["0","-4","-2"],"rotate_axis":[0.0,0.0,1.0],"angle":"90 deg"}],
        #|"appearances":{"faces":[
        #|{"body":"Body1","point":[-6.4155258016437,-3.9999999999999996,-0.8977143981697798],"look":{"name":"Custom","color":[38,94,54],"opacity":0.4},"name":"F1:-x"},
        #|{"body":"Body1","point":[1.437426611963271e-15,19.47495805262486,-1.7270554213817828],"look":{"name":"Custom","color":[126,214,78],"opacity":0.4},"name":"F1:-y"},
        #|{"body":"Body1","point":[-0.9102932990783397,13.845918932326418,-0.18742741852290382],"look":{"name":"Custom","color":[118,110,161],"opacity":0.4},"name":"F2:face:1"}]}}
      ),
    ),
    (
      [
        ("F1:-x", 38),
        ("F1:-y", 126),
        ("F1:-y#[F1:-x]", 126),
        ("F2:face:4", 118),
      ],
      None,
    ),
  )
}

///|
test "all pieces of a coloured face that hang together" {
  @debug.assert_eq(
    painted(
      (
        #|{"format":"solidcraft/99","name":"g3.json:f41","units":"mm","params":[],"features":[
        #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,0.0],"length":"59","width":"37","height":"17","operation":"new_body"},
        #|{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[6.0,12.0,3.0],"axis":[0.0,0.0,1.0],"radius":"12","height":"19","operation":"cut"},
        #|{"id":3,"name":"RectangularPattern1","suppressed":false,"param_names":["d6","d7"],"type":"pattern","features":[],"pattern":{"type":"rectangular","dir1":[1.0,0.0,0.0],"count1":"2","spacing1":"29"},"bodies":["Body1"],"blend_copies_together":true}],
        #|"appearances":{"faces":[
        #|{"body":"Body1","point":[8.790149222793161,0.3554307966026123,9.222222222222223],"look":{"name":"Custom","color":[143,19,71],"opacity":1.0},"name":"F2:side"},
        #|{"body":"Body1 (2)","point":[88.0,12.333333333333334,5.666666666666667],"look":{"name":"Custom","color":[177,141,57],"opacity":1.0},"name":"F1:+x@F3.1"},
        #|{"body":"Body1","point":[29.462916318347894,0.843016887224012,17.0],"look":{"name":"Custom","color":[48,160,80],"opacity":1.0},"name":"F1:+z#[F1:+x,F1:+y]"},
        #|{"body":"Body1","point":[29.640076335887983,27.55916428852044,17.0],"look":{"name":"Custom","color":[223,35,23],"opacity":1.0},"name":"F1:+z#[F1:+x,F1:+y]"}]}}
      ),
    ),
    (
      [
        ("F1:+z#[F1:+x,F1:+y]", 223),
        ("F2:side", 143),
        ("F2:side#[F1:-x]#1", 143),
        ("F2:side#[F1:-x]#2", 143),
      ],
      None,
    ),
  )
}
