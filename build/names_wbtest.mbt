// Ported from `crates/doc/src/history_names_tests.rs` (the parts about giving names; what
// looks a stored name up isn't ported), and `unique_body_name_matches_searching_the_bodies`
// of `crates/doc/src/eval.rs`.

///|
fn named(names : Array[String]) -> Array[Named] {
  names.map(name => {
    face: { name, synonyms: [], aliases: [], verified: true, level: false, },
    origins: [],
    place: None,
  })
}

///|
fn told_apart(
  names : Array[String],
  adjacent : Array[(Int32, Int32)],
) -> Array[FaceName] {
  qualified(named(names), adjacent, None)
}

///|
test "piece names parse into stem and bounding faces" {
  assert_eq(strip_piece("F2:top#[F2:side:l4,F4:side:l4]"), "F2:top")
  assert_eq(strip_piece("F2:top#[a]#[b]"), "F2:top")
  assert_eq(parent_piece("F2:top#[a]#[b]"), Some("F2:top#[a]"))
  assert_eq(strip_piece("F2:top#[a]#2"), "F2:top")
  assert_eq(strip_piece("F2:top#2"), "F2:top")
  assert_eq(strip_piece("F2:top"), "F2:top")
  assert_eq(parent_piece("F2:top"), None)
  assert_eq(
    split_piece("F2:top#[F2:side:l4,F5:blend:A#[x,y]|B]"),
    ("F2:top", ["F2:side:l4", "F5:blend:A#[x,y]|B"], None),
  )
  // Hostile names never panic and are their own stems.
  for
    n in [
      "", "#", "#[", "]", "a#[", "a]", "#[]", "a#[b", "x#[[]]]", "é#[ü]", "#1",
      "a#[b]#", "~", "a~",
    ] {
    ignore((strip_piece(n), parent_piece(n), split_piece(n)))
  }
  assert_eq(strip_piece("#[]"), "#[]")
}

///|
test "sphere pieces keep their bounds without renaming their neighbours" {
  let faces = named([
    "F1:top", "F1:top", "F2:side", "F2:side", "F1:bottom", "F3:side",
  ])
  for i in 2..<4 {
    faces[i].face.synonyms.push("F2:sphere")
  }
  // One top piece touches the sphere, the other a cylinder, also named "side".
  let names = qualified(faces, [(0, 2), (1, 5), (3, 4)], None)
  assert_eq(names[0].name, "F1:top")
  assert_eq(names[1].name, "F1:top#[F3:side]")
  assert_eq(names[2].name, "F2:side#[F1:top]")
  assert_eq(names[3].name, "F2:side#[F1:bottom]")
  assert_true(names[2].verified && names[3].verified)
}

///|
test "pieces are told apart by the faces only they touch" {
  // A top face cut in two by a slot: each piece touches the front and back walls (common),
  // its own end wall and its own slot wall.
  let names = told_apart(
    ["top", "top", "front", "back", "left", "right", "slot:a", "slot:b"],
    [(0, 2), (0, 3), (0, 4), (0, 6), (1, 2), (1, 3), (1, 5), (1, 7)],
  )
  assert_eq(names[0].name, "top#[left,slot:a]")
  assert_eq(names[1].name, "top#[right,slot:b]")
  assert_true(names[0].verified && names[1].verified)
}

///|
test "pieces nothing tells apart are numbered and unverified" {
  let names = told_apart(["top", "top", "ring"], [(0, 2), (1, 2)])
  assert_eq(names[0].name, "top#1")
  assert_eq(names[1].name, "top#2")
  assert_true(!names[0].verified && !names[1].verified)
}

///|
test "a piece split again does not grow its name" {
  let first = told_apart(["top", "top", "wall:a", "wall:b"], [(0, 2), (1, 3)])
  assert_eq(first[0].name, "top#[wall:a]")
  assert_eq(first[1].name, "top#[wall:b]")
  let mut piece = first[0].name
  for _ in 0..<10 {
    piece = told_apart([piece, piece, "wall:a", "wall:b"], [(0, 2), (1, 3)])[0].name
  }
  assert_eq(piece, "top#[wall:a]")
}

///|
test "a piece with many faces around it keeps a name that can be used" {
  let faces = ["top", "top", ..Array::makei(80, i => "F\{i}:blend:face:\{i}")]
  let adjacent = Array::makei(80, i => (if i < 40 { 0 } else { 1 }, i + 2))
  let names = told_apart(faces, adjacent)
  assert_true(names.all(n => @utf8.encode(n.name).length() <= 512))
  assert_true(names[0].name != names[1].name)
}

///|
test "a merged face takes the shared stem or the first name and answers to the others" {
  let merge = (names : Array[String]) => {
    merged(named(names).map(n => n.face)).unwrap()
  }
  let m = merge(["top#[a]", "top#[b]"])
  assert_eq(m.name, "top")
  assert_eq(m.aliases, ["top#[a]", "top#[b]"])
  assert_eq(merge(["top#1", "top#2"]).name, "top")
  let m = merge(["F2:top", "F9:top"])
  assert_eq(m.name, "F2:top")
  assert_eq(m.aliases, ["F9:top"])
}

///|
test "a face made from several roles keeps them when merged" {
  let side : FaceName = {
    name: "F2:side:c1",
    synonyms: ["F2:side:c2"],
    aliases: [],
    verified: true,
    level: false,
  }
  let other : FaceName = {
    name: "F9:side:a",
    synonyms: ["F9:side:b"],
    aliases: [],
    verified: true,
    level: false,
  }
  let m = merged([side, other]).unwrap()
  assert_eq(m.name, "F2:side:c1")
  assert_eq(m.synonyms, ["F2:side:c2"])
  assert_eq(m.aliases, ["F9:side:a", "F9:side:b"])
  // Split by a cut: each piece is a piece of what either role names.
  let names = qualified(
    [
      { face: side, origins: [], place: None, },
      { face: side, origins: [], place: None, },
      ..named(["F4:side:x"]),
    ],
    [(0, 2)],
    None,
  )
  assert_eq(names[0].name, "F2:side:c1#[F4:side:x]")
}

///|
test "body names are numbered as a search would" {
  let by_search = (taken : Set[String], base : String) => {
    let base = if base.trim().is_empty() {
      "Body"
    } else {
      base.trim().to_owned()
    }
    let mut name = base
    let mut i = 2
    while taken.contains(name) {
      name = "\{base} (\{i})"
      i += 1
    }
    name
  }
  let pool = [
    "R", "R (2)", "R (2)", "R (4)", "R (02)", "R(3)", " R (5)", "R (0)", "R (2) (2)",
    "Rx (2)", "Body", "Body (3)", "",
  ]
  let bases = ["R", " R ", "R (2)", "Rx", "", "  ", "Body", "R (02)", "Q"]
  let mut seed = 28619UL
  let next = (n : Int32) => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    ((seed >> 33) % n.to_uint64()).to_int()
  }
  for _ in 0..<40 {
    let taken = Set([])
    for _ in 0..<next(12) {
      taken.insert(pool[next(pool.length())])
    }
    for _ in 0..<30 {
      let base = bases[next(bases.length())]
      let expected = by_search(taken, base)
      assert_eq(unique_among(taken, base), expected)
      taken.insert(expected)
    }
  }
}
