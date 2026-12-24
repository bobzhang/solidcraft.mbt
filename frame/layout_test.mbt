// The tests of crates/doc/src/frame_layout_tests.rs, but for those that hold `graph` against its
// older self by counting probes (here in graph_wbtest.mbt, without the counts).

///|
/// Every member on the XY sketch plane, normal +Z, x +X.
fn xy(members : Array[@frame.Member]) -> Array[@frame.MemberPlane] {
  members.map(_ => Some((@values.vec3_z, @values.vec3_x)))
}

///|
/// Drawn in the order given.
fn in_order(members : Array[@frame.Member]) -> Array[Int32] {
  Array::makei(members.length(), i => i)
}

///|
/// The ids in laying order, each with whether it is outer.
fn laid(members : Array[@frame.Member]) -> Array[(String, Bool)] {
  @frame.ranks(members, xy(members), in_order(members)).map(r => {
    (members[r.who].id, r.outer)
  })
}

///|
fn p3(
  id : String,
  a : (Double, Double, Double),
  b : (Double, Double, Double),
) -> @frame.Member {
  { id, a: v3(a.0, a.1, a.2), b: v3(b.0, b.1, b.2), }
}

///|
/// The 600×400 rectangle, drawn anticlockwise from the origin: bottom, right, top, left.
fn rectangle() -> Array[@frame.Member] {
  [
    seg("bottom", (0.0, 0.0), (600.0, 0.0)),
    seg("right", (600.0, 0.0), (600.0, 400.0)),
    seg("top", (600.0, 400.0), (0.0, 400.0)),
    seg("left", (0.0, 400.0), (0.0, 0.0)),
  ]
}

///|
/// The rectangle with a cross-member at x = 300 and a diagonal from (0,0) to (300,400).
fn crossed() -> Array[@frame.Member] {
  let s = rectangle()
  s.push(seg("cross", (300.0, 0.0), (300.0, 400.0)))
  s.push(seg("diagonal", (0.0, 0.0), (300.0, 400.0)))
  s
}

///|
let long_sides_first : Array[(String, Bool)] = [
  ("bottom", true),
  ("top", true),
  ("right", true),
  ("left", true),
]

///|
test "a rectangle's long sides lay first" {
  assert_eq(laid(rectangle()), long_sides_first)
}

///|
test "a square's horizontal sides lay first" {
  // Drawn verticals first, so only the tie on the sketch's X axis puts the horizontals first.
  let members = [
    seg("right", (400.0, 0.0), (400.0, 400.0)),
    seg("left", (0.0, 400.0), (0.0, 0.0)),
    seg("bottom", (0.0, 0.0), (400.0, 0.0)),
    seg("top", (400.0, 400.0), (0.0, 400.0)),
  ]
  assert_eq(laid(members), long_sides_first)
}

///|
test "a rectangle with a cross member and a diagonal lays in order" {
  let want = long_sides_first.copy()
  want.append([("cross", false), ("diagonal", false)])
  assert_eq(laid(crossed()), want)
}

///|
test "an L shape has six outer tubes and its inner tube last" {
  let members = [
    seg("a", (0.0, 0.0), (600.0, 0.0)),
    seg("b", (600.0, 0.0), (600.0, 200.0)),
    seg("c", (600.0, 200.0), (200.0, 200.0)),
    seg("d", (200.0, 200.0), (200.0, 600.0)),
    seg("e", (200.0, 600.0), (0.0, 600.0)),
    seg("f", (0.0, 600.0), (0.0, 0.0)),
    seg("inner", (0.0, 0.0), (200.0, 200.0)),
  ]
  // Longest first, ties on the X axis then drawn order.
  assert_eq(laid(members), [
    ("a", true),
    ("f", true),
    ("c", true),
    ("d", true),
    ("e", true),
    ("b", true),
    ("inner", false),
  ])
}

///|
test "a tube sticking out is laid last and is not outer" {
  let members = rectangle()
  members.push(seg("out", (600.0, 200.0), (800.0, 200.0)))
  let want = long_sides_first.copy()
  want.push(("out", false))
  assert_eq(laid(members), want)
}

///|
test "a U and an H lay longest first" {
  let u = [
    seg("left", (0.0, 400.0), (0.0, 0.0)),
    seg("bottom", (0.0, 0.0), (600.0, 0.0)),
    seg("right", (600.0, 0.0), (600.0, 300.0)),
  ]
  assert_eq(laid(u), [("bottom", false), ("left", false), ("right", false)])
  // The H: the bar's ends on the middles of the two uprights.
  let h = [
    seg("bar", (0.0, 300.0), (400.0, 300.0)),
    seg("left", (0.0, 0.0), (0.0, 600.0)),
    seg("right", (400.0, 0.0), (400.0, 600.0)),
  ]
  assert_eq(laid(h), [("left", false), ("right", false), ("bar", false)])
}

///|
/// A 400×400 square in XY and a 600×300 rectangle in XZ, sharing only the origin, with their planes.
fn two_groups() -> (Array[@frame.Member], Array[@frame.MemberPlane]) {
  let members = [
    p3("s1", (0.0, 0.0, 0.0), (400.0, 0.0, 0.0)),
    p3("s2", (400.0, 0.0, 0.0), (400.0, 400.0, 0.0)),
    p3("s3", (400.0, 400.0, 0.0), (0.0, 400.0, 0.0)),
    p3("s4", (0.0, 400.0, 0.0), (0.0, 0.0, 0.0)),
    p3("r1", (0.0, 0.0, 0.0), (-600.0, 0.0, 0.0)),
    p3("r2", (-600.0, 0.0, 0.0), (-600.0, 0.0, 300.0)),
    p3("r3", (-600.0, 0.0, 300.0), (0.0, 0.0, 300.0)),
    p3("r4", (0.0, 0.0, 300.0), (0.0, 0.0, 0.0)),
  ]
  let planes = members.mapi((i, _) => {
    let normal = if i < 4 { @values.vec3_z } else { -@values.vec3_y }
    let plane : @frame.MemberPlane = Some((normal, @values.vec3_x))
    plane
  })
  (members, planes)
}

///|
test "two groups lay by their longest tube" {
  let (members, planes) = two_groups()
  let got = @frame.ranks(members, planes, in_order(members)).map(r => {
    (members[r.who].id, r.group, r.outer)
  })
  assert_eq(got, [
    ("r1", 0, true),
    ("r3", 0, true),
    ("r2", 0, true),
    ("r4", 0, true),
    ("s1", 1, true),
    ("s3", 1, true),
    ("s2", 1, true),
    ("s4", 1, true),
  ])
}

///|
test "members in no plane come last, longest first" {
  let members = rectangle()
  members.push(p3("short", (0.0, 0.0, 0.0), (0.0, 0.0, 100.0)))
  members.push(p3("long", (600.0, 0.0, 0.0), (600.0, 0.0, 300.0)))
  let planes = xy(members)
  planes[4] = None
  planes[5] = None
  let got = @frame.ranks(members, planes, in_order(members)).map(r => {
    (members[r.who].id, r.group, r.outer)
  })
  assert_eq(got[4:].to_owned(), [("long", 1, false), ("short", 1, false)])
}

///|
test "pick order never changes the order" {
  let members = crossed()
  let order = (perm : Array[Int32]) => {
    let s = perm.map(i => members[i])
    @frame.ranks(s, xy(s), perm).map(r => {
      (s[r.who].id, r.group, r.outer, r.reverse)
    })
  }
  let want = order([0, 1, 2, 3, 4, 5])
  assert_eq(want.length(), 6)
  for perm in [[5, 4, 3, 2, 1, 0], [2, 5, 0, 3, 1, 4], [4, 0, 5, 1, 3, 2]] {
    assert_eq(order(perm), want)
  }
}

///|
test "outer tubes run anticlockwise" {
  let members = rectangle()
  members[0] = seg("bottom", (600.0, 0.0), (0.0, 0.0))
  let out = @frame.ranks(members, xy(members), in_order(members))
  assert_eq(out.map(r => (members[r.who].id, r.reverse)), [
    ("bottom", true),
    ("top", false),
    ("right", false),
    ("left", false),
  ])
  // Seen from behind (normal -Z), the same lines run the other way round.
  let behind : Array[@frame.MemberPlane] = members.map(_ => {
    Some((-@values.vec3_z, @values.vec3_x))
  })
  for r in @frame.ranks(members, behind, in_order(members)) {
    assert_eq(r.reverse, members[r.who].id != "bottom")
  }
}

///|
test "hostile members never stop it and each is laid once" {
  let nan = 0.0 / 0.0
  let members = [
    seg("a", (0.0, 0.0), (600.0, 0.0)),
    seg("nan", (nan, 0.0), (1.0, 1.0)),
    seg("point", (5.0, 5.0), (5.0, 5.0)),
    seg("huge", (-1.0e300, 0.0), (1.0e300, 0.0)),
    seg("b", (600.0, 0.0), (0.0, 0.0)),
  ]
  let planes = xy(members)
  planes[0] = Some((v3(nan, 0.0, 1.0), @values.vec3_x))
  let laid = @frame.ranks(members, planes, []).map(r => r.who)
  laid.sort()
  assert_eq(laid, [0, 1, 2, 3, 4])
  let p = @frame.plan(members, planes, [], (_, _) => true, [])
  assert_eq(p.ranks.length(), 5)
}

///|
test "a bridge between two closed shapes is laid last and is not outer" {
  let members = [seg("bridge", (200.0, 100.0), (400.0, 100.0))]
  for s in [("a", 0.0), ("b", 400.0)] {
    let (n, x) = s
    members.push(seg("\{n}1", (x, 0.0), (x + 200.0, 0.0)))
    members.push(seg("\{n}2", (x + 200.0, 0.0), (x + 200.0, 200.0)))
    members.push(seg("\{n}3", (x + 200.0, 200.0), (x, 200.0)))
    members.push(seg("\{n}4", (x, 200.0), (x, 0.0)))
  }
  let out = laid(members)
  assert_eq(out.length(), 9)
  assert_true(out[:8].iter().all(o => o.1))
  assert_eq(out[8], ("bridge", false))
}

///|
test "a tube crossing the outline is in its group" {
  let members = rectangle()
  members.push(seg("across", (-100.0, 200.0), (100.0, 200.0)))
  let out = @frame.ranks(members, xy(members), in_order(members))
  assert_eq(out.length(), 5)
  let last = out[4]
  assert_eq(
    (members[last.who].id, last.group, last.outer),
    ("across", 0, false),
  )
}

// --- The plan ---

///|
fn planned(
  members : Array[@frame.Member],
  overrides : Array[@frame.Override],
) -> @frame.Plan raise {
  @frame.plan(
    members,
    xy(members),
    in_order(members),
    (_, _) => true,
    overrides,
  )
}

///|
fn auto(members : Array[String], flip : Bool) -> @frame.Override {
  { members, corner: Auto, flip, gap: 0.0, coped: None, }
}

///|
fn fit(
  who : Int32,
  at_start : Bool,
  against : Array[Int32],
  gap? : Double,
  coped? : Bool,
) -> @frame.Fit {
  { who, at_start, against, gap, coped, }
}

///|
fn same_fits(got : Array[@frame.Fit], want : Array[@frame.Fit]) -> Unit raise {
  assert_true(got == want, msg=@debug.to_string(got))
}

///|
test "the angle table" {
  let rows : Array[(Double, @frame.Joint)] = [
    (20.0, AngledButt),
    (30.0, AngledButt),
    (45.0, Mitred),
    (60.0, Butted),
    (90.0, Butted),
    (120.0, Butted),
    (140.0, Mitred),
    (29.996, AngledButt), // rounds to 30.00
  ]
  for row in rows {
    assert_true(@frame.table(row.0) == row.1)
  }
}

///|
test "a rectangle is four butts with the long sides long" {
  let members = rectangle()
  let p = planned(members, [])
  assert_eq(p.corners.length(), 4)
  assert_true(p.fits.is_empty() && p.chained.is_empty())
  for c in p.corners {
    assert_true(c.joint == Butted && c.kind == Auto && !c.flip)
    close(c.angle_deg, 90.0, "angle")
    assert_true(["bottom", "top"].contains(members[c.long.0].id))
    assert_true(["right", "left"].contains(members[c.short.0].id))
  }
  // At the origin: the bottom's start and the left's end.
  let origin = p.corners
    .iter()
    .find_first(c => c.point.dist(v3(0.0, 0.0, 0.0)) < 1.0e-9)
    .unwrap()
  assert_eq((origin.long, origin.short), ((0, true), (3, false)))
}

///|
test "a T junction is a fit against the through tube" {
  let members = [
    seg("bar", (0.0, 0.0), (600.0, 0.0)),
    seg("stem", (300.0, 0.0), (300.0, 400.0)),
  ]
  let p = planned(members, [])
  assert_true(p.corners.is_empty())
  same_fits(p.fits, [fit(1, true, [0])])
}

///|
/// Three lines ending at the origin: a along x (600), b along y (400), c at 45° (283).
fn three_ends() -> Array[@frame.Member] {
  [
    seg("c", (0.0, 0.0), (200.0, 200.0)),
    seg("a", (0.0, 0.0), (600.0, 0.0)),
    seg("b", (0.0, 400.0), (0.0, 0.0)),
  ]
}

///|
test "three ends make one corner and one fit" {
  let p = planned(three_ends(), [])
  assert_eq(p.corners.length(), 1)
  let corner = p.corners[0]
  assert_eq((corner.long, corner.short), ((1, true), (2, false)))
  assert_true(corner.joint == Butted)
  same_fits(p.fits, [fit(0, true, [1, 2])])
}

///|
test "mixed sections butt instead of mitre" {
  let members = [
    seg("a", (0.0, 0.0), (600.0, 0.0)),
    seg("b", (0.0, 0.0), (-300.0, 300.0)),
  ]
  for same in [true, false] {
    let p = @frame.plan(
      members,
      xy(members),
      in_order(members),
      (_, _) => same,
      [],
    )
    assert_eq(p.corners.length(), 1)
    close(p.corners[0].angle_deg, 45.0, "angle")
    assert_true(p.corners[0].joint == (if same { Mitred } else { Butted }))
  }
}

///|
test "an override at three ends flips the long and short" {
  let members = three_ends()
  let (a, b, c) = (1, 2, 0)
  let p = planned(members, [auto(["a", "b", "c"], true)])
  let corner = p.corners[0]
  assert_eq((corner.long, corner.short), ((b, false), (a, true)))
  assert_true(corner.kind == Auto && corner.flip)
  // Its first two make the corner, here a and c, not the two laid first; b is fitted against them.
  let p = planned(members, [auto(["c", "a", "b"], false)])
  assert_eq((p.corners[0].long, p.corners[0].short), ((a, true), (c, true)))
  // It stands off by the override's gap.
  same_fits(p.fits, [fit(b, false, [a, c], gap=0.0)])
  // It is coped as the override says, but for a Mitre, which has no Coped.
  let rows : Array[(@frame.CornerType, Bool?, Bool?)] = [
    (Auto, Some(true), Some(true)),
    (Auto, Some(false), Some(false)),
    (Butt, Some(true), Some(true)),
    (Butt, None, None),
    (Mitre, Some(true), None),
  ]
  for row in rows {
    let (corner, coped, want) = row
    let o = { ..auto(["c", "a", "b"], false), corner, coped, }
    same_fits(planned(members, [o]).fits, [
      { ..fit(b, false, [a, c], gap=0.0), coped: want, },
    ])
  }
  // A Mitre override has nothing to flip.
  let mitre = { ..auto(["a", "b", "c"], true), corner: Mitre, }
  let corner = planned(members, [mitre]).corners[0]
  assert_eq((corner.long, corner.short), ((a, true), (b, false)))
  assert_true(corner.kind == Mitre)
}

///|
test "an override whose tubes changed fails" {
  let members = [
    seg("l1", (0.0, 0.0), (600.0, 0.0)),
    seg("l2", (0.0, 400.0), (0.0, 0.0)),
    seg("l3", (600.0, 0.0), (600.0, 400.0)),
  ]
  let none = "A corner override is not at a corner of the frame"
  assert_eq(
    message(() => ignore(planned(members, [auto(["l1", "l2", "l3"], false)]))),
    none,
  )
  // Where one tube passes through, there is no corner to override either.
  let t = [
    seg("bar", (0.0, 0.0), (600.0, 0.0)),
    seg("stem", (300.0, 0.0), (300.0, 400.0)),
  ]
  assert_eq(
    message(() => ignore(planned(t, [auto(["bar", "stem"], false)]))),
    none,
  )
  ignore(planned(members, [auto(["l1", "l2"], false)]))
}

///|
test "crossing tubes make no corner and the later is cut" {
  let members = [
    seg("a", (0.0, 0.0), (400.0, 400.0)),
    seg("b", (0.0, 400.0), (400.0, 0.0)),
  ]
  let p = planned(members, [])
  assert_true(p.corners.is_empty() && p.chained.is_empty())
  same_fits(p.fits, [fit(1, false, [0]), fit(2, true, [0])])
}

///|
test "tubes in no plane chain and mitre" {
  let members = rectangle()
  // Up from the bottom tube's middle, then across: point pairs, in no sketch plane.
  members.push(p3("pair1", (300.0, 0.0, 0.0), (300.0, 0.0, 300.0)))
  members.push(p3("pair2", (300.0, 0.0, 300.0), (300.0, 300.0, 300.0)))
  let planes = xy(members)
  planes[4] = None
  planes[5] = None
  let p = @frame.plan(members, planes, in_order(members), (_, _) => true, [])
  assert_eq(p.corners.length(), 4, msg="the rectangle's corners only")
  let want : @frame.ChainCorner = {
    a: (4, false),
    b: (5, true),
    kind: Mitre,
    flip: false,
    overridden: false,
    gap: None,
    coped: None,
  }
  assert_true(p.chained == [want])
  same_fits(p.fits, [fit(4, true, [0])])
  // An override at the chained corner is at a corner of the frame.
  let o = { ..auto(["pair1", "pair2"], false), corner: Butt, }
  ignore(@frame.plan(members, planes, in_order(members), (_, _) => true, [o]))
}

///|
test "an override on a chained corner reaches the plan" {
  let members = [
    p3("pair1", (0.0, 0.0, 0.0), (0.0, 0.0, 300.0)),
    p3("pair2", (0.0, 0.0, 300.0), (300.0, 300.0, 300.0)),
  ]
  // An Auto override is the chain's own joint, a mitre.
  let rows : Array[(@frame.CornerType, Bool, @frame.CornerType)] = [
    (Butt, true, Butt),
    (Auto, false, Mitre),
  ]
  for row in rows {
    let (corner, flip, want) = row
    let o = { ..auto(["pair1", "pair2"], flip), corner, }
    let p = @frame.plan(members, [None, None], [0, 1], (_, _) => true, [o])
    assert_eq(p.chained.length(), 1)
    assert_true(p.chained[0].kind == want && p.chained[0].flip == flip)
  }
}

///|
test "groups sharing a point fit the later group" {
  let (members, planes) = two_groups()
  let p = @frame.plan(members, planes, in_order(members), (_, _) => true, [])
  let origin = p.corners.filter(c => c.point.dist(v3(0.0, 0.0, 0.0)) < 1.0e-9)
  assert_eq(origin.length(), 1)
  // The earlier group's r1 and r4.
  assert_eq((origin[0].long, origin[0].short), ((4, true), (7, false)))
  assert_eq(p.corners.length(), 7)
  same_fits(p.fits, [fit(0, true, [4, 7]), fit(3, false, [4, 7, 0])])
}

// --- Crossings ---

///|
/// The 600×400 rectangle with both diagonals: d1 from the origin, d2 from (600, 0).
fn x_brace() -> Array[@frame.Member] {
  let s = rectangle()
  s.push(seg("d1", (0.0, 0.0), (600.0, 400.0)))
  s.push(seg("d2", (600.0, 0.0), (0.0, 400.0)))
  s
}

///|
fn piece_ids(p : @frame.Plan) -> Array[String] {
  p.pieces.map(q => q.id)
}

///|
/// The piece index named id.
fn piece(p : @frame.Plan, id : String) -> Int32 {
  p.pieces.search_by(q => q.id == id).unwrap()
}

///|
test "an X brace cuts the later diagonal" {
  let members = x_brace()
  let p = planned(members, [])
  assert_eq(piece_ids(p), [
    "bottom", "right", "top", "left", "d1", "d2", "d2>d1",
  ])
  let d1 = piece(p, "d1")
  let d2 = piece(p, "d2")
  let d2b = piece(p, "d2>d1")
  let whole : @frame.Piece = { parent: 4, from: 0.0, to: 1.0, id: "d1", }
  assert_true(p.pieces[d1] == whole)
  assert_eq((p.pieces[d2].parent, p.pieces[d2].from), (5, 0.0))
  close(p.pieces[d2].to, 0.5, "to")
  close(p.pieces[d2b].from, 0.5, "from")
  assert_eq((p.pieces[d2b].parent, p.pieces[d2b].to), (5, 1.0))
  assert_eq(p.crossings.length(), 1)
  let middle = v3(300.0, 200.0, 0.0)
  assert_true(p.crossings[0].dist(middle) < 1.0e-9)
  // Each crossing end fits the whole diagonal, and only it: never its sibling.
  assert_true(p.fits.contains(fit(d2, false, [d1])))
  assert_true(p.fits.contains(fit(d2b, true, [d1])))
  for f in p.fits {
    assert_false(f.who == d2 && f.against.contains(d2b))
    assert_false(f.who == d2b && f.against.contains(d2))
  }
  // The pieces take their line's place in the laying order, in order along it.
  assert_eq(p.ranks.map(r => p.pieces[r.who].id), [
    "bottom", "top", "right", "left", "d1", "d2", "d2>d1",
  ])
  assert_true(p.corners.iter().all(c => c.point.dist(middle) > 1.0))
}

///|
test "a crossing override with flip keeps the other whole" {
  let members = x_brace()
  let p = planned(members, [auto(["d1", "d2"], true)])
  assert_eq(piece_ids(p), [
    "bottom", "right", "top", "left", "d1", "d1>d2", "d2",
  ])
  let d2 = piece(p, "d2")
  assert_true(p.fits.contains(fit(piece(p, "d1"), false, [d2], gap=0.0)))
  assert_true(p.fits.contains(fit(piece(p, "d1>d2"), true, [d2], gap=0.0)))
  assert_eq(p.crossing_overrides, [0])
  // Without Flip it matches and changes nothing else: its pieces' ends there take its gap.
  let plain = planned(members, [{ ..auto(["d2", "d1"], false), gap: 3.0, }])
  assert_eq(plain.crossing_overrides, [0])
  let diagonal = (k : Int32) => plain.pieces[k].id.has_prefix("d")
  let mut there = 0
  let fits = plain.fits.map(f => {
    if diagonal(f.who) && f.against.iter().any(diagonal) {
      there += 1
      if f.gap == Some(3.0) {
        return { ..f, gap: None, }
      }
    }
    f
  })
  assert_eq(there, 2)
  let without = planned(members, [])
  same_fits(fits, without.fits)
  assert_true({ ..plain, fits, crossing_overrides: [], } == without)
}

///|
test "three lines through one point and a fourth ending there" {
  let members = [
    seg("d", (300.0, 300.0), (500.0, 100.0)),
    seg("c", (100.0, 100.0), (450.0, 450.0)),
    seg("b", (300.0, 0.0), (300.0, 500.0)),
    seg("a", (0.0, 300.0), (600.0, 300.0)),
  ]
  let p = planned(members, [])
  assert_eq(piece_ids(p), ["d", "c", "c>a", "b", "b>a", "a"])
  assert_eq(p.crossings.length(), 1)
  let (d, c, c2, b, b2, a) = (0, 1, 2, 3, 4, 5)
  same_fits(p.fits, [
    fit(b, false, [a]),
    fit(b2, true, [a]),
    fit(c, false, [a, b, b2]),
    fit(c2, true, [a, b, b2]),
    fit(d, true, [a, b, b2, c, c2]),
  ])
  assert_true(p.corners.is_empty() && p.chained.is_empty())
}

///|
/// A line L drawn first, crossed by two longer lines X1 and X2 (left out without x2).
fn crossed_twice(x2 : Bool) -> Array[@frame.Member] {
  let s = [
    seg("L", (50.0, 0.0), (350.0, 0.0)),
    seg("X1", (100.0, -200.0), (100.0, 200.0)),
  ]
  if x2 {
    s.push(seg("X2", (300.0, -200.0), (300.0, 200.0)))
  }
  s
}

///|
test "a line crossed twice has three pieces, and removing a crossing keeps the other ids" {
  let twice = planned(crossed_twice(true), [])
  assert_eq(piece_ids(twice), ["L", "L>X1", "L>X2", "X1", "X2"])
  for k, span in [(0.0, 1.0), (1.0, 5.0), (5.0, 6.0)] {
    close(twice.pieces[k].from * 6.0, span.0, "from")
    close(twice.pieces[k].to * 6.0, span.1, "to")
  }
  assert_eq(twice.crossings.length(), 2)
  let once = planned(crossed_twice(false), [])
  assert_eq(piece_ids(once), ["L", "L>X1", "X1"])
  // L's first piece is unchanged; L>X1 grows over where L>X2 was.
  assert_true(twice.pieces[0] == once.pieces[0])
  assert_eq(twice.pieces[1].from, once.pieces[1].from)
  assert_eq(once.pieces[1].to, 1.0)
}

///|
test "a far end override survives a new crossing" {
  // L and M meet at (300, 0); the brace B crosses L at x = 100 and is longer, so it stays whole.
  let members = [
    seg("L", (0.0, 0.0), (300.0, 0.0)),
    seg("M", (300.0, 0.0), (300.0, 300.0)),
  ]
  for short in ["L", "L>B"] {
    let p = planned(members, [auto(["M", "L"], true)])
    let c = p.corners
      .iter()
      .find_first(c => c.point.dist(v3(300.0, 0.0, 0.0)) < 1.0e-9)
      .unwrap()
    assert_true(c.overridden && c.flip)
    assert_eq((p.pieces[c.long.0].id, p.pieces[c.short.0].id), ("M", short))
    members.push(seg("B", (100.0, -300.0), (100.0, 300.0)))
  }
}

///|
test "pair ends on a group tube are fitted, not chained" {
  // On the bottom tube's middle: pair2 (the longer) fits it, then pair1 fits it and pair2; and at
  // the rectangle's corner, where group ends meet.
  for row in [(300.0, [0]), (600.0, [0, 1])] {
    let (x, met) = row
    let members = rectangle()
    members.push(p3("pair1", (x, 0.0, 0.0), (x, 0.0, 300.0)))
    members.push(p3("pair2", (x, 0.0, 0.0), (x, -300.0, 300.0)))
    let planes = xy(members)
    planes[4] = None
    planes[5] = None
    let p = @frame.plan(members, planes, in_order(members), (_, _) => true, [])
    assert_true(p.chained.is_empty())
    let later = met.copy()
    later.push(5)
    same_fits(p.fits, [fit(5, true, met), fit(4, true, later)])
  }
}

///|
test "pick order never changes the pieces" {
  let members = x_brace()
  let micro = (t : Double) => @values.round_half_away(t * 1.0e6).to_int()
  fn shape(perm : Array[Int32]) raise {
    let s = perm.map(i => members[i])
    let p = @frame.plan(s, xy(s), perm, (_, _) => true, [])
    let id = (k : Int32) => p.pieces[k].id
    let pieces = p.pieces.map(q => {
      (q.id, s[q.parent].id, micro(q.from), micro(q.to))
    })
    pieces.sort()
    let fits = p.fits.map(f => (id(f.who), f.at_start, f.against.map(id)))
    (pieces, fits, p.ranks.map(r => id(r.who)), p.crossings)
  }

  let want = shape([0, 1, 2, 3, 4, 5])
  assert_eq(want.0.length(), 7)
  for perm in [[5, 4, 3, 2, 1, 0], [2, 5, 0, 3, 1, 4], [4, 0, 5, 1, 3, 2]] {
    assert_true(shape(perm) == want)
  }
}

///|
test "no crossings outside groups" {
  let members = rectangle()
  // A pair across the bottom tube, and two pairs crossing each other above the rectangle.
  members.push(p3("across", (300.0, -100.0, 0.0), (300.0, 100.0, 0.0)))
  members.push(p3("p1", (100.0, 100.0, 100.0), (300.0, 300.0, 100.0)))
  members.push(p3("p2", (100.0, 300.0, 100.0), (300.0, 100.0, 100.0)))
  let planes = xy(members)
  for i in 4..<7 {
    planes[i] = None
  }
  let p = @frame.plan(members, planes, in_order(members), (_, _) => true, [])
  assert_eq(piece_ids(p), members.map(m => m.id))
  assert_true(p.crossings.is_empty())
}

///|
test "without crossings each line is one whole piece" {
  let members = crossed()
  let p = planned(members, [])
  let whole : Array[@frame.Piece] = members.mapi((parent, m) => {
    parent,
    from: 0.0,
    to: 1.0,
    id: m.id,
  })
  assert_true(p.pieces == whole)
  assert_true(p.crossings.is_empty())
  assert_eq(
    p.ranks.map(r => r.who),
    @frame.ranks(members, xy(members), in_order(members)).map(r => r.who),
  )
}
