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
/// The volume of the design's body, all its steps made.
fn volume_of_turned(
  format : Int32,
  turn : String,
  floor : Bool,
) -> Double raise {
  let m = boss_round(format, turn, floor)
  assert_true(m.features().iter().all(r => r.outcome is Made))
  guard m.bodies() is [body] && body.brep is Some(brep) else {
    fail("not one body")
  }
  @dress.measure(brep).0
}

///|
/// The rounds fill A = r^2 (1 - pi / 4) along the 40 of the four edges, and at each corner by
/// the boss, with M = r^3 (5 / 6 - pi / 4), 2 M where they are mitred and pi / 2 M where swept
/// (the original's `rounds_turning_round_a_boss_edge_are_mitred_or_swept`); a pocket's take 2 M
/// less there.
test "an old design's auto turns are swept" {
  let pi = 0.5 * @values.TAU
  let r = 1.5
  let a = r * r * (1.0 - pi / 4.0)
  let m = r * r * r * (5.0 / 6.0 - pi / 4.0)
  let near = (got : Double, want : Double) => {
    if (got - want).abs() > 1.0e-11 * want {
      fail("\{got}, want \{want}")
    }
  }
  let boss = 36.0 * 36.0 * 12.0 + 8.0 * 12.0 * 6.0 + 40.0 * a
  for c in [(99, "auto"), (80, "auto"), (79, "mitre"), (99, "mitre")] {
    near(volume_of_turned(c.0, c.1, false), boss + 8.0 * m)
  }
  for c in [(79, "auto"), (79, "swept"), (99, "swept")] {
    near(volume_of_turned(c.0, c.1, false), boss + 2.0 * pi * m)
  }
  // where no ball turns they are all mitred
  let pocket = 36.0 * 36.0 * 12.0 - 8.0 * 12.0 * 6.0 + 40.0 * a - 8.0 * m
  for c in [(79, "auto"), (99, "swept"), (99, "auto")] {
    near(volume_of_turned(c.0, c.1, true), pocket)
  }
}
