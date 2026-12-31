// Ported from `piece_overlap_and_resuffixed_lookup_survive_adjacent_neighbour_changes` and
// `qualifier_status_tracks_surviving_and_missing_context_for_whole_and_split_faces` of
// `crates/doc/src/history_names_tests.rs`; the names across a linked component are left out.

///|
fn beside(names : Array[String], adjacent : Array[(Int32, Int32)]) -> EdgeTable {
  let named : Array[Named] = names.map(name => {
    (
      {
        face: { name, synonyms: [], aliases: [], verified: true, level: false, },
        origins: [],
        place: None,
      } : Named)
  })
  let faces = qualified(named, adjacent, None)
  {
    brep: {
      version: 0,
      tolerance: 1.0e-6,
      regions: [],
      shells: [],
      faces: [],
      edges: [],
      vertices: [],
    },
    faces,
    names: [],
    sides: [],
    bounds: bounds_of(faces.length(), faces, adjacent),
    size: 1.0,
    makers: Makers::none(),
  }
}

///|
test "a piece is found by the faces still around it" {
  let before = beside(
    [
      "side", "side", "bottom", "hole1", "hole2", "hole3", "bevel", "top", "notch",
    ],
    [(0, 2), (0, 3), (0, 4), (0, 5), (0, 6), (1, 7), (1, 8)],
  )
  let stored = before.faces[0].name
  assert_eq(stored, "side#[bevel,bottom,hole1,hole2,hole3]")
  let after = beside(
    ["side", "side", "bottom", "hole1", "hole2", "hole3", "top", "notch"],
    [(0, 2), (0, 3), (0, 4), (0, 5), (1, 6), (1, 7)],
  )
  assert_true(after.level(0, stored) is Some(Stem))
  assert_eq(after.overlap(0, stored, false), Some((4, 5)))
  assert_eq(after.overlap(1, stored, false), Some((0, 5)))
  assert_eq(after.unique_resuffixed(stored), Some(0))
  // Two pieces that both keep some of those faces.
  let split = beside(["side", "side", "bottom", "hole1", "hole2", "hole3"], [
    (0, 2),
    (0, 3),
    (1, 4),
    (1, 5),
  ])
  assert_eq(split.overlap(0, stored, false), Some((2, 5)))
  assert_eq(split.overlap(1, stored, false), Some((2, 5)))
  assert_eq(split.unique_resuffixed(stored), None)
  // A whole face.
  let whole = beside(["side", "other"], [(0, 1)])
  assert_eq(whole.overlap(0, stored, false), None)
  assert_eq(whole.unique_resuffixed(stored), None)
  // Numbered pieces say nothing of the faces around them.
  assert_eq(after.overlap(0, "side#1", false), None)
  assert_eq(after.overlap(0, "side#[bottom,hole1]#2", false), None)
  assert_eq(after.unique_resuffixed("side#[bottom,hole1]#2"), None)
  // A pattern's copies are told apart by their place in it.
  let copy = beside(
    [
      "side#[bottom,hole1,hole2,hole3]@F9.1", "side#[back,top]@F9.1", "bottom@F9.1",
      "hole1@F9.1", "hole2@F9.1", "hole3@F9.1", "top@F9.1", "back@F9.1",
    ],
    [(0, 2), (0, 3), (0, 4), (0, 5), (1, 6), (1, 7)],
  )
  let first = "side#[bevel,bottom,hole1,hole2,hole3]@F9.1"
  let second = "side#[bevel,bottom,hole1,hole2,hole3]@F9.2"
  assert_eq(copy.overlap(0, first, false), Some((4, 5)))
  assert_eq(copy.overlap(0, "side#[bevel,bottom]@F9.2", false), None)
  assert_eq(copy.overlap(0, stored, false), None)
  assert_eq(copy.unique_resuffixed(first), Some(0))
  assert_eq(copy.unique_resuffixed(second), None)
}

///|
test "a qualifier tells what is still around a face and what is not" {
  let whole = beside(["F15:side:l15", "F10:side:l7", "F123:side:l2"], [
    (0, 1),
    (0, 2),
  ])
  guard whole.qualifier_status(
      0, "F15:side:l15#[F10:side:l7,F25:side:l2]", "F123:side:l2",
    )
    is Some(status) else {
    fail("the whole face matches by its stem")
  }
  assert_eq(status.matched, 1)
  assert_false(status.lists_other)
  assert_eq(status.missing, ["F25:side:l2"])
  let corner = beside(["F48:side:l2", "F48:side:l1"], [(0, 1)])
  guard corner.qualifier_status(
      0, "F48:side:l2#[F48:side:l1,F52:side:l1]", "F48:side:l1",
    )
    is Some(status) else {
    fail("the whole corner face matches")
  }
  assert_eq(status.matched, 1)
  assert_true(status.lists_other)
  assert_eq(status.missing, ["F52:side:l1"])
  assert_true(
    whole.qualifier_status(0, "F15:side:l15#1", "F123:side:l2") is None,
  )
  assert_true(
    whole.qualifier_status(0, "F15:side:l15#[F10:side:l7]#2", "F123:side:l2")
    is None,
  )
  let copied = beside(["F48:side:l2@F60.1", "F48:side:l1@F60.1"], [(0, 1)])
  guard copied.qualifier_status(
      0, "F48:side:l2#[F48:side:l1,F52:side:l1]@F60.1", "F48:side:l1@F60.1",
    )
    is Some(status) else {
    fail("the copy matches")
  }
  assert_eq(status.matched, 1)
  assert_true(status.lists_other)
  assert_true(
    copied.qualifier_status(
      0, "F48:side:l2#[F48:side:l1,F52:side:l1]@F60.2", "F48:side:l1@F60.2",
    )
    is None,
  )
  // A piece without a face of its own around it doesn't hide the other.
  let bare = beside(["side", "side", "common_a", "hole1", "hole2", "hole3"], [
    (0, 2),
    (0, 3),
    (0, 4),
    (0, 5),
    (1, 2),
  ])
  assert_eq(bare.faces[0].name, "side#[hole1,hole2,hole3]")
  assert_eq(bare.faces[1].name, "side")
  assert_eq(bare.unique_resuffixed("side#[bevel,hole1,hole2,hole3]"), Some(0))
}
