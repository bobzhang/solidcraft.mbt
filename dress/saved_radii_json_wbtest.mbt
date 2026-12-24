// The sizes of a reduced round as a design holds them: against what SolidCraft 0.70.0 writes, and
// the original's own tests of crates/doc/src/saved_radii.rs.

///|
/// What SolidCraft 0.70.0 puts into the design of `reduced-bar-round-0.69.0.sc`: a box of 10 by 25
/// by 9.9 whose four long edges, asked for 6, are rounded by 4.95.
let bar_radii : String =
  #|[{"asked":6.0,"edges":[{"radius":4.95,"at":[0.0,12.5,0.0],"shape":{"ends":[12.5,12.5],"turn":0.0,"faces":[{"away":0.0,"area":99.0,"centre":[14.344075432038135,7.035801304755557,25.9711859567483],"along":[-5.0,-4.95],"rim":[4,15.093519876922873,15.182349949859542],"spread":[37.5,36.753750000000004]},{"away":0.0,"area":247.5,"centre":[4.95,13.444422635427674,13.444422635427674],"along":[0.0,-4.95],"rim":[4,9.197211317713837,10.718150493438689],"spread":[0.0,36.753750000000004]},{"away":0.0,"area":99.0,"centre":[14.344075432038135,25.9711859567483,7.035801304755557],"along":[-5.0,-4.95],"rim":[4,15.093519876922873,15.182349949859542],"spread":[37.5,36.753750000000004]},{"away":0.0,"area":250.0,"centre":[5.000000000000001,13.462912017836258,13.462912017836262],"along":[-5.000000000000001,0.0],"rim":[4,9.23145600891813,10.752906583803284],"spread":[37.5,0.0]}]}},{"radius":4.95,"at":[10.0,12.5,0.0],"shape":{"ends":[12.5,12.5],"turn":0.0,"faces":[{"away":0.0,"area":99.0,"centre":[14.344075432038135,25.9711859567483,7.035801304755557],"along":[-5.0,-4.95],"rim":[4,15.093519876922873,15.182349949859542],"spread":[37.5,36.753750000000004]},{"away":0.0,"area":99.0,"centre":[14.344075432038135,7.035801304755557,25.9711859567483],"along":[-5.0,-4.95],"rim":[4,15.093519876922873,15.182349949859542],"spread":[37.5,36.753750000000004]},{"away":0.0,"area":247.5,"centre":[4.95,13.444422635427674,13.444422635427674],"along":[0.0,-4.95],"rim":[4,9.197211317713837,10.718150493438689],"spread":[0.0,36.753750000000004]},{"away":0.0,"area":250.0,"centre":[4.999999999999999,13.462912017836262,13.462912017836258],"along":[-4.999999999999999,0.0],"rim":[4,9.23145600891813,10.752906583803284],"spread":[37.5,0.0]}]}},{"radius":4.95,"at":[0.0,12.5,9.9],"shape":{"ends":[12.5,12.5],"turn":0.0,"faces":[{"away":0.0,"area":250.0,"centre":[5.0,13.46291201783626,13.46291201783626],"along":[0.0,-5.0],"rim":[4,9.23145600891813,10.752906583803284],"spread":[0.0,37.5]},{"away":0.0,"area":99.0,"centre":[14.344075432038135,7.035801304755557,25.9711859567483],"along":[-4.95,-5.0],"rim":[4,15.093519876922873,15.182349949859542],"spread":[36.753750000000004,37.5]},{"away":0.0,"area":247.5,"centre":[4.95,13.444422635427674,13.444422635427674],"along":[-4.95,0.0],"rim":[4,9.197211317713837,10.71815049343869],"spread":[36.753750000000004,0.0]},{"away":0.0,"area":99.0,"centre":[14.344075432038135,25.9711859567483,7.035801304755557],"along":[-4.95,-5.0],"rim":[4,15.093519876922873,15.182349949859542],"spread":[36.753750000000004,37.5]}]}},{"radius":4.95,"at":[10.0,12.5,9.9],"shape":{"ends":[12.5,12.5],"turn":0.0,"faces":[{"away":0.0,"area":250.0,"centre":[5.0,13.46291201783626,13.46291201783626],"along":[0.0,-5.0],"rim":[4,9.23145600891813,10.752906583803284],"spread":[0.0,37.5]},{"away":0.0,"area":99.0,"centre":[14.344075432038135,25.9711859567483,7.035801304755557],"along":[-4.95,-5.0],"rim":[4,15.093519876922873,15.182349949859542],"spread":[36.753750000000004,37.5]},{"away":0.0,"area":99.0,"centre":[14.344075432038135,7.035801304755557,25.9711859567483],"along":[-4.95,-5.0],"rim":[4,15.093519876922873,15.182349949859542],"spread":[36.753750000000004,37.5]},{"away":0.0,"area":247.5,"centre":[4.95,13.444422635427674,13.444422635427674],"along":[-4.95,0.0],"rim":[4,9.197211317713837,10.71815049343869],"spread":[36.753750000000004,0.0]}]}}]}]

///|
fn bar(height : Double) -> @brep.Brep raise {
  @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 25.0, height)).brep
}

///|
fn bar_edges(height : Double) -> EdgePicks {
  EdgePicks::at([
    v3(0.0, 12.5, 0.0),
    v3(10.0, 12.5, 0.0),
    v3(0.0, 12.5, height),
    v3(10.0, 12.5, height),
  ])
}

///|
fn read(text : String) -> SavedRadii raise {
  SavedRadii::from_json(@json.parse(text)).unwrap()
}

///|
test "the original's shapes are the ones told here" {
  let app = read(bar_radii)
  let held = (height : Double) => {
    app.radii_for(bar(height), bar_edges(height), 6.0)
  }
  assert_eq(held(9.9), Some([4.95, 4.95, 4.95, 4.95]))
  assert_eq(held(9.90001), None)
  let own = SavedRadii::recorded(
    [bar(9.9)],
    bar_edges(9.9).points.map(p => (p, 4.95)),
    6.0,
  ).unwrap()
  // the same round, so the design has it once
  assert_true(own.shapes[0].same_round(app.shapes[0]))
  let both = SavedRadii::recorded(
    [bar(9.9)],
    bar_edges(9.9).points.map(p => (p, 4.95)),
    6.0,
    before=app,
  ).unwrap()
  assert_eq(both.shapes.length(), 1)
  // written and read again it is as it was
  let text = own.to_json().unwrap().stringify()
  assert_eq(read(text).to_json().unwrap().stringify(), text)
  assert_eq(
    read(text).radii_for(bar(9.9), bar_edges(9.9), 6.0),
    Some([4.95, 4.95, 4.95, 4.95]),
  )
}

///|
/// Each number of a shape counts, but the order of an edge's ends and of its faces.
test "another number is another shape" {
  let other = (old : String, new : String) => {
    assert_true(bar_radii.contains(old))
    read(bar_radii.replace(old~, new~)).radii_for(bar(9.9), bar_edges(9.9), 6.0)
  }
  assert_eq(
    other("\"area\":99.0", "\"area\":99.0000001"),
    Some([4.95, 4.95, 4.95, 4.95]),
  )
  assert_eq(other("\"area\":99.0", "\"area\":99.00001"), None)
  assert_eq(other("\"away\":0.0", "\"away\":0.1"), None)
  assert_eq(other("\"turn\":0.0", "\"turn\":0.1"), None)
  assert_eq(other("[12.5,12.5]", "[12.5,12.6]"), None)
  assert_eq(other("\"rim\":[4,", "\"rim\":[5,"), None)
  assert_eq(other("[37.5,36.753750000000004]", "[37.5,36.8]"), None)
  assert_eq(other("[-5.0,-4.95]", "[5.0,-4.95]"), None)
}

///|
test "saved sizes that can't be read or can't be" {
  let unread = (old : String, new : String) => {
    assert_true(bar_radii.contains(old))
    let text = bar_radii.replace(old~, new~)
    assert_true(SavedRadii::from_json(@json.parse(text)) is None, msg=new)
  }
  unread("\"asked\":6.0", "\"asked\":null")
  unread("\"asked\":6.0", "\"asked\":\"6\"")
  unread("\"edges\":[", "\"edges\":[3,")
  unread("\"radius\":4.95", "\"radius\":[4.95]")
  unread("\"at\":[0.0,12.5,0.0]", "\"at\":[0.0,12.5]")
  unread("\"shape\"", "\"other\"")
  unread("\"rim\":[4,", "\"rim\":[4.5,")
  unread("\"rim\":[4,", "\"rim\":[-4,")
  unread("\"rim\":[4,", "\"rim\":[1e30,")
  unread("\"spread\":[37.5,", "\"spread\":[37.5,1.0,")
  for text in ["{}", "3", "null", "[3]", "[{}]", "[[]]"] {
    assert_true(SavedRadii::from_json(@json.parse(text)) is None)
  }
  let none = (old : String, new : String) => {
    assert_true(bar_radii.contains(old))
    let saved = read(bar_radii.replace_all(old~, new~))
    assert_eq(saved.radii_for(bar(9.9), bar_edges(9.9), 6.0), None)
  }
  // larger than asked, none smaller, next to nothing
  none("\"radius\":4.95", "\"radius\":6.5")
  none("\"radius\":4.95", "\"radius\":6.0")
  none("\"radius\":4.95", "\"radius\":-1.0")
  none("\"radius\":4.95", "\"radius\":1e-7")
  none("\"asked\":6.0", "\"asked\":6.1")
  let empty = read("[]")
  assert_eq(empty.radii_for(bar(9.9), bar_edges(9.9), 6.0), None)
  let bare = read("[{\"asked\":6.0,\"edges\":[]}]")
  assert_eq(bare.radii_for(bar(9.9), bar_edges(9.9), 6.0), None)
}

///|
/// A made-up shape, as the original's tests have it.
fn shape_of_width(width : Double) -> RoundedShape {
  let face = (area : Double, along : (Double, Double)) => {
    let f : NearFace = {
      away: 0.0,
      area,
      centre: area / 2.0,
      from_ends: (6.0, 7.0),
      along,
      rim: (4, 1.0, 2.0),
      spread: (3.0, 0.0),
    }
    f
  }
  {
    ends: (5.0, 5.0),
    turn: 0.0,
    faces: [face(width, (0.0, -2.0)), face(20.0, (-3.0, 0.0))],
  }
}

///|
fn round_at(radius : Double, x : Double, width : Double) -> SavedRound {
  { radius, at: v3(x, 0.0, 0.0), shape: Told(shape_of_width(width)), }
}

///|
/// `saved_radii_are_for_the_same_shape_and_radius` and
/// `edges_of_one_shape_with_two_radii_have_them_in_place_only`, of one shape at a time.
test "the radii of the same shape in any order" {
  let small : SavedShape = {
    asked: 1.0,
    edges: [
      round_at(0.5, 0.0, 3.0),
      round_at(1.0, 9.0, 7.0),
      round_at(0.5, 20.0, 3.0),
    ],
  }
  let held = (saved : SavedShape, now : Array[(Double, Double)]) => {
    saved.radii_of(now.map(n => (v3(n.0, 0.0, 0.0), shape_of_width(n.1))), 1.0)
  }
  assert_true(small.sound())
  // moved, in another order
  assert_eq(
    held(small, [(9.0, 7.0), (19.0, 3.0), (1.0, 3.0)]),
    Some([1.0, 0.5, 0.5]),
  )
  assert_eq(held(small, [(0.0, 3.0)]), Some([0.5]))
  assert_eq(held(small, [(0.0, 3.0), (9.0, 7.0), (20.0, 4.0)]), None)
  assert_eq(held(small, [(0.0, 3.00001)]), None)
  let two : SavedShape = {
    asked: 1.0,
    edges: [round_at(0.5, 0.0, 3.0), round_at(0.25, 20.0, 3.0)],
  }
  assert_eq(held(two, [(20.0, 3.0), (0.0, 3.0)]), Some([0.25, 0.5]))
  assert_eq(held(two, [(20.5, 3.0), (0.5, 3.0)]), None)
}

///|
/// `a_shape_is_the_same_told_the_other_way_round`.
test "a shape told the other way round" {
  let one = shape_of_width(3.0)
  let turned = (f : NearFace) => {
    let f : NearFace = {
      ..f,
      along: (f.along.1, f.along.0),
      spread: (f.spread.1, f.spread.0),
      from_ends: (f.from_ends.1, f.from_ends.0),
    }
    f
  }
  let other = { ..one, faces: one.faces.rev().map(turned), }
  assert_true(one.same(other) && other.same(one))
  let first = one.faces[0]
  let mixed = {
    ..one,
    faces: [{ ..first, along: (first.along.1, first.along.0), }, one.faces[1]],
  }
  assert_false(one.same(mixed))
  let more = { ..one, faces: [..one.faces, first], }
  assert_false(one.same(more) || more.same(one))
}

///|
/// The newest of several shapes counts, and the oldest go first once there are more than 16.
test "several shapes of one fillet" {
  let mut saved : SavedRadii? = None
  for i in 0..<20 {
    let height = 9.0 + 0.05 * i.to_double()
    saved = SavedRadii::recorded(
      [bar(height)],
      bar_edges(height).points.map(p => (p, height / 2.0)),
      6.0,
      before?=saved,
    )
  }
  let saved = read(saved.unwrap().to_json().unwrap().stringify())
  assert_eq(saved.shapes.length(), 16)
  let held = (i : Int32) => {
    let height = 9.0 + 0.05 * i.to_double()
    saved.radii_for(bar(height), bar_edges(height), 6.0).map(r => r[0])
  }
  assert_eq(held(3), None)
  assert_eq(held(4), Some(4.6))
  assert_eq(held(19), Some(4.975))
}
