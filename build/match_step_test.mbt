// Surface matches. New in this port: each design was given to SolidCraft 0.70.0, and the areas and
// counts here are its answers.

///|
test "a match rebuilds a flat sheet up to a box" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,0.0]],\"order\":\"g0\"}",
    ],
    300.0,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,0.0]],\"order\":\"g3\"}",
    ],
    300.0,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g0\"}",
    ],
    306.04500505,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g1\"}",
    ],
    306.012617629,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g2\"}",
    ],
    306.08867986,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-5.0,-15.0,-6.0],\"length\":\"30\",\"width\":\"15\",\"height\":\"8\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,2.0]],\"order\":\"g2\",\"faces\":[[10,10,0]]}",
    ],
    381.047061989,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,0.0]]}",
    ],
    300.0,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0],[20.0,-5.0,3.0]],\"order\":\"g1\"}",
    ],
    337.479666042,
    (1, 4, 4),
  )
}

///|
test "a match leaves another sheet with its slope and curvature" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Slope\",\"edges\":[[12.0,-2.0,1.0]],\"order\":\"g0\"}",
    ],
    372.755740226,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Slope\",\"edges\":[[12.0,-2.0,1.0]],\"order\":\"g1\"}",
    ],
    379.401477639,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Slope\",\"edges\":[[12.0,-2.0,1.0]],\"order\":\"g2\"}",
    ],
    382.011810002,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Slope\",\"edges\":[[12.0,-2.0,1.0]],\"order\":\"g3\"}",
    ],
    385.335646801,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Slope\",\"target\":\"Skin\",\"edges\":[[10.0,5.0,0.0]],\"order\":\"g1\"}",
    ],
    200.0,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-10,-8]},{\"id\":\"p2\",\"pos\":[-10,2]},{\"id\":\"p3\",\"pos\":[0,-8]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Arc\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Arc\",\"edges\":[[10.0,-10.0,2.0]],\"order\":\"g0\"}",
    ],
    501.625463603,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-10,-8]},{\"id\":\"p2\",\"pos\":[-10,2]},{\"id\":\"p3\",\"pos\":[0,-8]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Arc\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Arc\",\"edges\":[[10.0,-10.0,2.0]],\"order\":\"g1\"}",
    ],
    501.616722014,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-10,-8]},{\"id\":\"p2\",\"pos\":[-10,2]},{\"id\":\"p3\",\"pos\":[0,-8]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Arc\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Arc\",\"edges\":[[10.0,-10.0,2.0]],\"order\":\"g2\"}",
    ],
    506.416912646,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-10,-8]},{\"id\":\"p2\",\"pos\":[-10,2]},{\"id\":\"p3\",\"pos\":[0,-8]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Arc\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Arc\",\"edges\":[[10.0,-10.0,2.0]],\"order\":\"g3\"}",
    ],
    505.612958384,
    (1, 4, 4),
  )
}

///|
test "a match takes the place of whatever side was there" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,3]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Slope\",\"edges\":[[12.0,-2.0,1.0]],\"order\":\"g1\"}",
    ],
    379.401477639,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[3,5]},{\"id\":\"p2\",\"pos\":[17,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Slope\",\"edges\":[[12.0,-2.0,1.0]],\"order\":\"g1\"}",
    ],
    379.401477639,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-9,4]},{\"id\":\"p2\",\"pos\":[-2,1]}]}}",
      "{\"id\":2,\"name\":\"surface_extrude2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"24\"},\"operation\":\"new_body\",\"body_names\":[\"Slope\"],\"stays_surface\":true}",
      "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":7},{\"id\":\"k7\",\"type\":\"line\",\"a\":7,\"b\":8},{\"id\":\"k8\",\"type\":\"line\",\"a\":8,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[8,5]},{\"id\":\"p3\",\"pos\":[8,7]},{\"id\":\"p4\",\"pos\":[12,7]},{\"id\":\"p5\",\"pos\":[12,5]},{\"id\":\"p6\",\"pos\":[20,5]},{\"id\":\"p7\",\"pos\":[20,15]},{\"id\":\"p8\",\"pos\":[0,15]}]}}",
      "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Slope\",\"edges\":[[12.0,-2.0,1.0]],\"order\":\"g1\"}",
    ],
    379.401477639,
    (1, 4, 4),
  )
}

///|
test "a picked face of a sheet of several is rebuilt alone" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":7,\"name\":\"Sk7\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,0]},{\"id\":\"p2\",\"pos\":[8,2]},{\"id\":\"p3\",\"pos\":[12,-1]},{\"id\":\"p4\",\"pos\":[16,1]}]}}",
      "{\"id\":8,\"name\":\"surface_extrude8\",\"type\":\"surface_extrude\",\"sketch\":7,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":9,\"name\":\"surface_match9\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g1\",\"faces\":[[10,6.5,1.1]]}",
    ],
    161.404894669,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":7,\"name\":\"Sk7\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,0]},{\"id\":\"p2\",\"pos\":[8,2]},{\"id\":\"p3\",\"pos\":[12,-1]},{\"id\":\"p4\",\"pos\":[16,1]}]}}",
      "{\"id\":8,\"name\":\"surface_extrude8\",\"type\":\"surface_extrude\",\"sketch\":7,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":9,\"name\":\"surface_match9\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g1\",\"faces\":[[10,10,0.6]]}",
    ],
    254.621123184,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":7,\"name\":\"Sk7\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,0]},{\"id\":\"p2\",\"pos\":[8,2]},{\"id\":\"p3\",\"pos\":[12,-1]},{\"id\":\"p4\",\"pos\":[16,1]}]}}",
      "{\"id\":8,\"name\":\"surface_extrude8\",\"type\":\"surface_extrude\",\"sketch\":7,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Skin\"],\"stays_surface\":true}",
      "{\"id\":9,\"name\":\"surface_match9\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g1\",\"faces\":[[10,14,-0.2]]}",
    ],
    323.421340785,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":7,\"name\":\"Sk7\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,0]},{\"id\":\"p2\",\"pos\":[8,2]},{\"id\":\"p3\",\"pos\":[12,-1]},{\"id\":\"p4\",\"pos\":[16,1]}]}}",
      "{\"id\":8,\"name\":\"surface_extrude8\",\"type\":\"surface_extrude\",\"sketch\":7,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Skin\"],\"stays_surface\":true,\"whole_curves\":true}",
      "{\"id\":9,\"name\":\"surface_match9\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g2\"}",
    ],
    330.898480372,
    (1, 4, 4),
  )
}

///|
test "what a match refuses" {
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
          "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,0.0]],\"order\":\"g4\"}",
        ]),
      ),
      3,
    ).contains("they hold only g3 there, so a seam cannot hold g4"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
          "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[],\"order\":\"g1\"}",
        ]),
      ),
      3,
    ).contains("a match needs a chain of the target's edges"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
          "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Body1\",\"target\":\"Skin\",\"edges\":[[10.0,5.0,0.0]],\"order\":\"g1\"}",
        ]),
      ),
      3,
    ).contains("match rebuilds a surface body: this one is closed"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]}]}}",
          "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"BodyX\",\"edges\":[[10.0,0.0,0.0]],\"order\":\"g1\"}",
        ]),
      ),
      3,
    ).contains("unknown body `BodyX`"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":9.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[10,-10]}]}}",
          "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"type\":\"distance\",\"distance\":\"6\"},\"body_names\":[\"Body1\"]}",
          "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"12\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":9.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[10,-10]}]}}",
          "{\"id\":4,\"name\":\"surface_extrude4\",\"type\":\"surface_extrude\",\"sketch\":3,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[19.0,-10.0,6.0]],\"order\":\"g1\",\"faces\":[[19,-10,16]]}",
        ]),
      ),
      4,
    ).contains("the face has no edges along the boundary a match would keep"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"circle\",\"c\":5,\"r\":3.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,25]},{\"id\":\"p4\",\"pos\":[0,25]},{\"id\":\"p5\",\"pos\":[10,16]}]}}",
          "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"indices\",\"indices\":[0]},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,0.0]],\"order\":\"g1\"}",
        ]),
      ),
      3,
    ).contains("the holes of a matched face"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"6\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":3,\"name\":\"Sk3\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":7},{\"id\":\"k7\",\"type\":\"line\",\"a\":7,\"b\":8},{\"id\":\"k8\",\"type\":\"line\",\"a\":8,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,5]},{\"id\":\"p3\",\"pos\":[20,15]},{\"id\":\"p4\",\"pos\":[0,15]},{\"id\":\"p5\",\"pos\":[0,11]},{\"id\":\"p6\",\"pos\":[3,11]},{\"id\":\"p7\",\"pos\":[3,8]},{\"id\":\"p8\",\"pos\":[0,8]}]}}",
          "{\"id\":4,\"name\":\"patch4\",\"type\":\"patch\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":6,\"name\":\"surface_match6\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,0.0]],\"order\":\"g1\"}",
        ]),
      ),
      3,
    ).contains("a notch in a side of a matched face"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,-15.0,-6.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":7,\"name\":\"Sk7\",\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,0]},{\"id\":\"p2\",\"pos\":[8,2]},{\"id\":\"p3\",\"pos\":[12,-1]},{\"id\":\"p4\",\"pos\":[16,1]}]}}",
          "{\"id\":8,\"name\":\"surface_extrude8\",\"type\":\"surface_extrude\",\"sketch\":7,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"20\"},\"operation\":\"new_body\",\"body_names\":[\"Skin\"],\"stays_surface\":true}",
          "{\"id\":9,\"name\":\"surface_match9\",\"type\":\"surface_match\",\"body\":\"Skin\",\"target\":\"Body1\",\"edges\":[[10.0,0.0,3.0]],\"order\":\"g1\"}",
        ]),
      ),
      3,
    ).contains("of several faces, none of them picked"),
  )
}
