// Leaning walls of circles that other curves cut in pieces. New in this port: SolidCraft 0.70.0
// gave the counts and names.

///|
test "a circle drawn in two pieces leans as two walls and stands as one" {
  let made = opened([
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[0,0],"fixed":false},{"id":"q2","pos":[10,0],"fixed":false},{"id":"q3","pos":[6,8],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":10,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":1,"b":3,"construction":false}]}}
    ),
    (
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","body_names":["A"],"extent":{"convention":"total_distance","direction":"positive","distance":"12","taper":"-12 deg"}}
    ),
  ])
  let b = body(made, "A")
  assert_eq(b.shape.faces.map(f => f.name).filter(n => n.contains("side")), [
    "F2:side:c0#1", "F2:side:c0#2",
  ])
  let made = opened([
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[-14,3],"fixed":false},{"id":"q2","pos":[14,3],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":10,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false}]}}
    ),
    (
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","body_names":["A"],"extent":{"convention":"total_distance","direction":"positive","distance":"12","taper":"8 deg"}}
    ),
  ])
  let b = body(made, "A")
  assert_eq(b.shape.faces.map(f => f.name).filter(n => n.contains("side")), [
    "F2:side:c0#1", "F2:side:c0#2",
  ])
  let made = opened([
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[0,0],"fixed":false},{"id":"q2","pos":[10,0],"fixed":false},{"id":"q3","pos":[6,8],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":10,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":1,"b":3,"construction":false}]}}
    ),
    (
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","body_names":["A"],"extent":{"convention":"total_distance","direction":"negative","distance":"12"}}
    ),
  ])
  let b = body(made, "A")
  assert_eq(b.shape.faces.map(f => f.name).filter(n => n.contains("side")), [
    "F2:side:c0",
  ])
}
