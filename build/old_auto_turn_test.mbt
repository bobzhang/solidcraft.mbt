// A fillet's `auto` before format 80 sweeps its turns
// (`crates/doc/src/format/v80/fillet-auto-mitres-first.rs`). The volumes are SolidCraft's app's.

///|
fn boss_round(
  format : Int32,
  turn : String,
  floor : Bool,
) -> @build.Model raise {
  let (op, z, height, at) = if floor {
    ("cut", 6, 14, 6)
  } else {
    ("join", 11, 7, 12)
  }
  let text =
    $|{"format":"solidcraft/\{format}","name":"D","units":"mm","next_id":9,"params":[],"features":[
    $|{"id":1,"name":"Box1","type":"box","corner":[0,0,0],"length":"36","width":"36","height":"12","operation":"new_body","body_names":["A"]},
    $|{"id":2,"name":"Box2","type":"box","corner":[10,10,\{z}],"length":"8","width":"12","height":"\{height}","operation":"\{op}"},
    $|{"id":3,"name":"Fillet1","type":"fillet","radius":"1.5","turn":"\{turn}","edges":[[14,10,\{at}],[18,16,\{at}],[14,22,\{at}],[10,16,\{at}]]}]}
  @build.Model::open(@utf8.encode(text))
}

///|
test "an old design's auto turns are not mitred" {
  let done = (m : @build.Model) => {
    m.features().iter().all(r => r.outcome is Made)
  }
  assert_true(done(boss_round(99, "auto", false)))
  assert_true(done(boss_round(80, "auto", false)))
  assert_true(done(boss_round(79, "mitre", false)))
  assert_false(done(boss_round(79, "auto", false)))
  assert_false(done(boss_round(99, "swept", false)))
  // where nothing is to be swept they are the same
  assert_true(done(boss_round(79, "auto", true)))
  assert_true(done(boss_round(99, "swept", true)))
}
