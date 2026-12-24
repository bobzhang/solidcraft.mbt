// Surface lofts through a body's edges and through sampled points. New in this port: each
// design was given to SolidCraft 0.70.0, and the areas and counts here are its answers.

///|
/// The last body is an open surface of this area, these faces, edges and corners in its record.
fn blend_gives(
  features : Array[String],
  area : Double,
  count : (Int32, Int32, Int32),
) -> Unit raise {
  let model = @build.Model::open(design(features))
  guard model.bodies().last() is Some(shown) else { fail("no body") }
  assert_eq(shown.not_final, None)
  guard shown.brep is Some(brep) else { fail("no record") }
  let made = @tess.measure(brep).area
  if !((made - area).abs() <= 1.0e-6 * area) {
    fail("\{made} is not \{area}")
  }
  assert_eq(counts(body(model, shown.name)), count)
}

///|
test "a loft between two edges holds g0 to g3 to the faces beside them" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
    ],
    309.232921921,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g0\",\"g1\"]}",
    ],
    309.707503982,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"]}",
    ],
    309.555283277,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g2\"]}",
    ],
    309.924271919,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g3\",\"g3\"]}",
    ],
    310.209743929,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"],\"crown\":[0.5,-0.4]}",
    ],
    309.630475778,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,-6.0,5.0],\"length\":\"20\",\"width\":\"30\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g1\"]}",
    ],
    453.911018008,
    (1, 4, 4),
  )
}

///|
test "chains of edges run on in any order" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0],[10.0,15.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0],[50.0,15.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
    ],
    358.934741588,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[10.0,15.0,12.0],[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[50.0,15.0,17.0],[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
    ],
    358.934741588,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0],[10.0,15.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0],[50.0,15.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"]}",
    ],
    355.159872104,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"cylinder1\",\"type\":\"cylinder\",\"base\":[0.0,0.0,0.0],\"axis\":[0.0,0.0,1.0],\"radius\":\"10\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"cylinder2\",\"type\":\"cylinder\",\"base\":[0.0,0.0,30.0],\"axis\":[0.0,0.0,1.0],\"radius\":\"6\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[10.0,0.0,12.0],[-10.0,0.0,12.0],[0.0,10.0,12.0],[0.0,-10.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[6.0,0.0,30.0],[-6.0,0.0,30.0],[0.0,6.0,30.0],[0.0,-6.0,30.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
    ],
    926.849316291,
    (1, 3, 2),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"cylinder1\",\"type\":\"cylinder\",\"base\":[0.0,0.0,0.0],\"axis\":[0.0,0.0,1.0],\"radius\":\"10\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"cylinder2\",\"type\":\"cylinder\",\"base\":[0.0,0.0,30.0],\"axis\":[0.0,0.0,1.0],\"radius\":\"6\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[10.0,0.0,12.0],[-10.0,0.0,12.0],[0.0,10.0,12.0],[0.0,-10.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[6.0,0.0,30.0],[-6.0,0.0,30.0],[0.0,6.0,30.0],[0.0,-6.0,30.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g1\"]}",
    ],
    943.593083208,
    (1, 3, 2),
  )
}

///|
test "edges and sketches in one loft" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":4,\"name\":\"Sk4\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"60\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[2,20]},{\"id\":\"p2\",\"pos\":[13,26]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":4,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g0\"]}",
    ],
    565.711461332,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":4,\"name\":\"Sk4\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"60\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[7,20]},{\"id\":\"p2\",\"pos\":[0,20]},{\"id\":\"p3\",\"pos\":[14,20]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":4,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g0\"]}",
    ],
    675.893207846,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":4,\"name\":\"Sk4\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"60\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[7,20]},{\"id\":\"p2\",\"pos\":[0,20]},{\"id\":\"p3\",\"pos\":[14,20]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":4,\"curves\":[\"k1\"]},{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g0\",\"g1\"]}",
    ],
    681.309402862,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":5,\"name\":\"Sk5\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"30\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,22]},{\"id\":\"p2\",\"pos\":[15,22]}]}}",
      "{\"id\":6,\"name\":\"surface_loft6\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":5,\"curves\":[\"k1\"]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g2\"]}",
    ],
    390.51897521,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":5,\"name\":\"Sk5\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"30\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,22]},{\"id\":\"p2\",\"pos\":[15,22]}]}}",
      "{\"id\":7,\"name\":\"Sk7\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"34\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[7,20]},{\"id\":\"p2\",\"pos\":[0,20]},{\"id\":\"p3\",\"pos\":[14,20]}]}}",
      "{\"id\":8,\"name\":\"surface_loft8\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":5,\"curves\":[\"k1\"]},{\"sketch\":7,\"curves\":[\"k1\"]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g2\"]}",
    ],
    482.367189575,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
      "{\"id\":5,\"name\":\"Sk5\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"30\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,22]},{\"id\":\"p2\",\"pos\":[15,22]}]}}",
      "{\"id\":7,\"name\":\"Sk7\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"34\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[7,20]},{\"id\":\"p2\",\"pos\":[0,20]},{\"id\":\"p3\",\"pos\":[14,20]}]}}",
      "{\"id\":8,\"name\":\"surface_loft8\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":5,\"curves\":[\"k1\"]},{\"sketch\":7,\"curves\":[\"k1\"]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
    ],
    484.425382858,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
      "{\"id\":5,\"name\":\"W5\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"counters\":{\"w\":2},\"curves\":[],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]}],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"pts\":[[0,0,0],[4,3,2],[9,1,0]],\"fit\":[[0,0,0],[4,3,2],[9,1,0]]},{\"id\":\"w2\",\"space\":\"component\",\"pts\":[[0,20,3],[5,24,6],[9,21,2]],\"fit\":[[0,20,3],[5,24,6],[9,21,2]]}],\"wires_joined\":true}}",
      "{\"id\":6,\"name\":\"surface_loft6\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[10.0,0.0,12.0]]},{\"sketch\":5,\"curves\":[\"w2\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g0\"]}",
    ],
    383.893871324,
    (1, 4, 4),
  )
}

///|
test "a loft leaves curved walls with their curvature" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[-10,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"30\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[3,0]},{\"id\":\"p2\",\"pos\":[12,0]},{\"id\":\"p3\",\"pos\":[-6,0]}]}}",
      "{\"id\":3,\"name\":\"surface_extrude3\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"A\"],\"stays_surface\":true}",
      "{\"id\":4,\"name\":\"surface_extrude4\",\"type\":\"surface_extrude\",\"sketch\":2,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"6\"},\"operation\":\"new_body\",\"body_names\":[\"B\"],\"stays_surface\":true}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"A\",\"edges\":[[0.0,10.0,8.0]]},{\"sketch\":0,\"body\":\"B\",\"edges\":[[3.0,9.0,30.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"]}",
    ],
    660.443368841,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[-10,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"30\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[3,0]},{\"id\":\"p2\",\"pos\":[12,0]},{\"id\":\"p3\",\"pos\":[-6,0]}]}}",
      "{\"id\":3,\"name\":\"surface_extrude3\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"A\"],\"stays_surface\":true}",
      "{\"id\":4,\"name\":\"surface_extrude4\",\"type\":\"surface_extrude\",\"sketch\":2,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"6\"},\"operation\":\"new_body\",\"body_names\":[\"B\"],\"stays_surface\":true}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"A\",\"edges\":[[0.0,10.0,8.0]]},{\"sketch\":0,\"body\":\"B\",\"edges\":[[3.0,9.0,30.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g3\",\"g2\"],\"crown\":[0.3,0.2]}",
    ],
    664.634361933,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[-10,0]}]}}",
      "{\"id\":3,\"name\":\"surface_extrude3\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"A\"],\"stays_surface\":true}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XZ\",\"type\":\"origin\"},\"distance\":\"-20\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[8,-2]},{\"id\":\"p2\",\"pos\":[14,10]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"A\",\"edges\":[[10.0,0.0,4.0]]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g0\"]}",
    ],
    202.534867366,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[-10,0]}]}}",
      "{\"id\":3,\"name\":\"surface_extrude3\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"A\"],\"stays_surface\":true}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XZ\",\"type\":\"origin\"},\"distance\":\"-20\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[8,-2]},{\"id\":\"p2\",\"pos\":[14,10]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"A\",\"edges\":[[10.0,0.0,4.0]]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g3\",\"g0\"]}",
    ],
    201.051844299,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,4]},{\"id\":\"p3\",\"pos\":[12,-1]},{\"id\":\"p4\",\"pos\":[20,3]}]}}",
      "{\"id\":3,\"name\":\"surface_extrude3\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"A\"],\"stays_surface\":true}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"YZ\",\"type\":\"origin\"},\"distance\":\"34\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[6,0]},{\"id\":\"p2\",\"pos\":[9,9]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"A\",\"edges\":[[20.0,3.0,4.0]]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g0\"]}",
    ],
    127.12995731,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,4]},{\"id\":\"p3\",\"pos\":[12,-1]},{\"id\":\"p4\",\"pos\":[20,3]}]}}",
      "{\"id\":3,\"name\":\"surface_extrude3\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"A\"],\"stays_surface\":true}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"30\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[20,8]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"A\",\"edges\":[[9.3,1.0,8.0]]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g0\"]}",
    ],
    286.765616324,
    (1, 4, 4),
  )
}

///|
test "ends above g0 through sampled points" {
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"15\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[1,4]},{\"id\":\"p2\",\"pos\":[11,6]}]}}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"k1\"]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g0\"]}",
    ],
    158.756105787,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"15\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[1,4]},{\"id\":\"p2\",\"pos\":[11,6]}]}}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"k1\"]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g2\",\"g2\"]}",
    ],
    158.905172704,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"15\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[1,4]},{\"id\":\"p2\",\"pos\":[11,6]}]}}",
      "{\"id\":4,\"name\":\"Sk4\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"24\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,9]},{\"id\":\"p2\",\"pos\":[12,9]}]}}",
      "{\"id\":5,\"name\":\"surface_loft5\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"k1\"]},{\"sketch\":2,\"curves\":[\"k1\"]},{\"sketch\":4,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"],\"crown\":[1,-0.5]}",
    ],
    264.761377131,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"k2\",\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[8,0]},{\"id\":\"p3\",\"pos\":[0,8]},{\"id\":\"p4\",\"pos\":[-6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"15\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,2]},{\"id\":\"p2\",\"pos\":[6,2]},{\"id\":\"p3\",\"pos\":[-6,2]}]}}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"k1\",\"k2\"]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"],\"sampled_ends\":true}",
    ],
    272.380845402,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"k2\",\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[8,0]},{\"id\":\"p3\",\"pos\":[0,8]},{\"id\":\"p4\",\"pos\":[-6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"15\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,2]},{\"id\":\"p2\",\"pos\":[6,2]},{\"id\":\"p3\",\"pos\":[-6,2]}]}}",
      "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"k1\",\"k2\"]},{\"sketch\":2,\"curves\":[\"k1\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g0\",\"g1\"],\"sampled_ends\":true}",
    ],
    272.735252758,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"W1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"counters\":{\"w\":2},\"curves\":[],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]}],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"pts\":[[0,0,0],[4,3,2],[9,1,0]],\"fit\":[[0,0,0],[4,3,2],[9,1,0]]},{\"id\":\"w2\",\"space\":\"component\",\"pts\":[[0,20,3],[5,24,6],[9,21,2]],\"fit\":[[0,20,3],[5,24,6],[9,21,2]]}],\"wires_joined\":true}}",
      "{\"id\":2,\"name\":\"surface_loft2\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"w1\"]},{\"sketch\":1,\"curves\":[\"w2\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"]}",
    ],
    212.913949885,
    (1, 4, 4),
  )
  blend_gives(
    [
      "{\"id\":1,\"name\":\"W1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"counters\":{\"w\":2},\"curves\":[],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]}],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"pts\":[[0,0,0],[4,3,2],[9,1,0]],\"fit\":[[0,0,0],[4,3,2],[9,1,0]]},{\"id\":\"w2\",\"space\":\"component\",\"pts\":[[0,20,3],[5,24,6],[9,21,2]],\"fit\":[[0,20,3],[5,24,6],[9,21,2]]}],\"wires_joined\":true}}",
      "{\"id\":2,\"name\":\"surface_loft2\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"w1\"]},{\"sketch\":1,\"curves\":[\"w2\"]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"sampled_sections\":true}",
    ],
    212.804739645,
    (1, 4, 4),
  )
}

///|
test "what a loft from edges refuses" {
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
          "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g4\",\"g4\"]}",
        ]),
      ),
      2,
    ).contains("is built with g0, g1, g2 or g3 by solidcore, not g4"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
          "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"],\"continuity\":[\"g1\",\"g1\"],\"crown\":[4,0]}",
        ]),
      ),
      2,
    ).contains("crown is between -0.9 and 3"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
          "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0],[0.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
        ]),
      ),
      2,
    ).contains(
      "picked edges 1 and 2 (numbered from 1 in the order picked) end 20.000 mm apart; the body's edge between them is not picked",
    ),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
          "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[200.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
        ]),
      ),
      2,
    ).contains("no edge near a picked point"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
          "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
        ]),
      ),
      2,
    ).contains("needs a chain of its edges"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
          "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"BodyX\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body2\",\"edges\":[[40.0,7.0,17.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
        ]),
      ),
      2,
    ).contains("unknown body `BodyX`"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
          "{\"id\":2,\"name\":\"box2\",\"type\":\"box\",\"corner\":[40.0,0.0,5.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
          "{\"id\":3,\"name\":\"surface_loft3\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]},{\"sketch\":0,\"body\":\"Body1\",\"edges\":[[20.0,7.0,12.0]]}],\"faced\":true,\"stays_surface\":true,\"body_names\":[\"Loft\"]}",
        ]),
      ),
      2,
    ).contains("the leave direction must be a finite vector"),
  )
}
