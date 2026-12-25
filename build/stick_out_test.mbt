// Shells whose wall comes out through the opened face, or stands in another wall, are refused, and
// only those: the volumes are the app's.

///|
fn hollowed(text : String) -> (String?, Double) raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features().last() is Some(last)
  guard! model.bodies()[:] is [{ brep: Some(brep), .. }]
  (last.reason(), @tess.measure(brep).volume)
}

///|
test "a pocket whose floor is nearer to the opened face than the wall is thick" {
  let (why, _) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"14","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"box","corner":["16","14","1.5"],"length":"14","width":"12","height":"30","operation":"cut","participants":["A"],"id":2,"name":"S2","suppressed":false},{"type":"shell","body":"A","faces":[[50.5,31.5,0]],"thickness":"2","id":3,"name":"S3","suppressed":false}]}
    ),
  )
  assert_eq(
    why,
    Some(
      "Not rebuilt: hollowing a pocket that ends nearer to an opened face than the wall is thick can't be rebuilt yet.",
    ),
  )
}

///|
test "the same where the opened face lies in a recess, so that the wall comes out within the box" {
  let (why, _) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"14","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"box","corner":["6","5","-1"],"length":"48","width":"30","height":"4","operation":"cut","participants":["A"],"id":2,"name":"S2","suppressed":false},{"type":"box","corner":["16","14","4.5"],"length":"14","width":"12","height":"30","operation":"cut","participants":["A"],"id":3,"name":"S3","suppressed":false},{"type":"shell","body":"A","faces":[[50.5,31.5,3]],"thickness":"2","id":4,"name":"S4","suppressed":false}]}
    ),
  )
  assert_eq(
    why,
    Some(
      "Not rebuilt: hollowing a pocket that ends nearer to an opened face than the wall is thick can't be rebuilt yet.",
    ),
  )
}

///|
test "the same with a wall to both sides, half of it inwards" {
  let (why, _) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"14","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"box","corner":["16","14","0.6"],"length":"14","width":"12","height":"30","operation":"cut","participants":["A"],"id":2,"name":"S2","suppressed":false},{"type":"shell","body":"A","faces":[[50.5,31.5,0]],"thickness":"2","direction":"both","id":3,"name":"S3","suppressed":false}]}
    ),
  )
  assert_eq(
    why,
    Some(
      "Not rebuilt: hollowing a pocket that ends nearer to an opened face than the wall is thick can't be rebuilt yet.",
    ),
  )
}

///|
test "a floor just as far from the opened face as the wall is thick" {
  let (why, volume) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"14","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"box","corner":["16","14","2"],"length":"14","width":"12","height":"30","operation":"cut","participants":["A"],"id":2,"name":"S2","suppressed":false},{"type":"shell","body":"A","faces":[[50.5,31.5,0]],"thickness":"2","id":3,"name":"S3","suppressed":false}]}
    ),
  )
  assert_eq(why, None)
  assert_true((volume - 10848).abs() < 1.0e-6 * volume)
}

///|
test "a floor farther away than that" {
  let (why, volume) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"14","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"box","corner":["16","14","2.5"],"length":"14","width":"12","height":"30","operation":"cut","participants":["A"],"id":2,"name":"S2","suppressed":false},{"type":"shell","body":"A","faces":[[50.5,31.5,0]],"thickness":"2","id":3,"name":"S3","suppressed":false}]}
    ),
  )
  assert_eq(why, None)
  assert_true((volume - 10788).abs() < 1.0e-6 * volume)
}

///|
test "a floor half a wall away, the wall to both sides" {
  let (why, volume) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"14","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"box","corner":["16","14","1"],"length":"14","width":"12","height":"30","operation":"cut","participants":["A"],"id":2,"name":"S2","suppressed":false},{"type":"shell","body":"A","faces":[[50.5,31.5,0]],"thickness":"2","direction":"both","id":3,"name":"S3","suppressed":false}]}
    ),
  )
  assert_eq(why, None)
  assert_true((volume - 11760).abs() < 1.0e-6 * volume)
}

///|
test "a floor near the opened face, the wall outwards" {
  let (why, volume) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"14","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"box","corner":["16","14","0.6"],"length":"14","width":"12","height":"30","operation":"cut","participants":["A"],"id":2,"name":"S2","suppressed":false},{"type":"shell","body":"A","faces":[[50.5,31.5,0]],"thickness":"2","direction":"outside","id":3,"name":"S3","suppressed":false}]}
    ),
  )
  assert_eq(why, None)
  assert_true((volume - 12635.2).abs() < 1.0e-6 * volume)
}

///|
test "a floor farther than the wall from a face opened in a recess" {
  let (why, volume) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"sc-recess-4","units":"mm","next_id":30,"params":[],"features":[{"type":"box","corner":[0,0,0],"length":"62.286802","width":"42.67093","height":"14.096342","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"box","corner":[8,8,-1],"length":"46.286802","width":"26.67093","height":"5.93372","operation":"cut","id":2,"name":"box2","suppressed":false},{"type":"box","corner":[19.087819,15.735403,7.15959],"length":"4.839762","width":"6.455817","height":"14.096342","operation":"cut","id":3,"name":"box3","suppressed":false},{"type":"shell","body":"A","faces":[[52.786802,33.17093,4.93372]],"thickness":"2.023519","id":4,"name":"shell4","suppressed":false}]}
    ),
  )
  assert_eq(why, None)
  assert_true((volume - 13699.9896077).abs() < 1.0e-6 * volume)
}

///|
test "a pocket whose wall would stand in a slanted one where that ends" {
  let (why, _) = hollowed(
    (
      #|{"format":"solidcraft/99","name":"slant2in","units":"mm","next_id":50,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"20","operation":"new_body","body_names":["A"],"id":1,"name":"S1","suppressed":false},{"type":"chamfer","edges":[[60,20,0]],"distance":"9","id":2,"name":"S2","suppressed":false},{"type":"box","corner":["36","10","1.9"],"length":"12","width":"12","height":"20","operation":"cut","participants":["A"],"id":3,"name":"S3","suppressed":false},{"type":"shell","body":"A","faces":[[5,5,0]],"thickness":"1.5","id":4,"name":"S4","suppressed":false}]}
    ),
  )
  assert_eq(
    why,
    Some(
      "Not rebuilt: hollowing walls that run into each other can't be rebuilt yet.",
    ),
  )
}
