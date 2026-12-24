// The tests of crates/doc/src/frame_corners_tests.rs, but for those of the records a design holds
// (read in build/) and of the pairwise scans against their older selves: here the index is held
// against every member tested one by one.

///|
fn square(lo : Double, hi : Double) -> Array[@values.Region2] {
  let pts = [v2(lo, lo), v2(hi, lo), v2(hi, hi), v2(lo, hi)]
  [{ outer: @values.Loop2::polygon(pts), holes: [], }]
}

///|
/// Each member's section placed square to its line at `at`, with the profile point `anchor` on the
/// line.
fn placer(
  members : Array[@frame.Member],
  anchor : @values.Vec2,
) -> (Int32, @values.Vec3) -> @values.Plane {
  (m, at) => {
    let s = members[m]
    let (x, y) = @frame.member_axes(s.b - s.a, 0.0, Z).unwrap()
    @geom.plane_new(at - x.scale(anchor.x) - y.scale(anchor.y), x, y).unwrap()
  }
}

///|
fn near(a : @values.Vec3, b : @values.Vec3) -> Bool {
  a.dist(b) < 1.0e-9
}

///|
/// The L of the cut tests: (0,0)→(600,0) and (0,0)→(0,400), meeting at the origin.
fn ell() -> Array[@frame.Member] {
  [seg("a", (0.0, 0.0), (600.0, 0.0)), seg("b", (0.0, 0.0), (0.0, 400.0))]
}

///|
let x_axis : @values.Vec3 = @values.vec3_x

///|
test "a rectangle has four corners" {
  let members = [
    seg("a", (0.0, 0.0), (600.0, 0.0)),
    seg("b", (600.0, 0.0), (600.0, 400.0)),
    seg("c", (600.0, 400.0), (0.0, 400.0)),
    seg("d", (0.0, 400.0), (0.0, 0.0)),
  ]
  let corners = @frame.find_corners(members)
  // In member-pair order: (a, b), (a, d), (b, c), (c, d).
  assert_true(
    corners.map(c => c.point) ==
    [
      v3(600.0, 0.0, 0.0),
      v3(0.0, 0.0, 0.0),
      v3(600.0, 400.0, 0.0),
      v3(0.0, 400.0, 0.0),
    ],
  )
  assert_true(
    corners.map(c => c.ends) ==
    [
      ((0, false), (1, true)),
      ((0, true), (3, false)),
      ((1, false), (2, true)),
      ((2, false), (3, true)),
    ],
  )
}

///|
test "three ends at a point or an end on a middle is no corner" {
  let tee = [
    seg("a", (0.0, 0.0), (100.0, 0.0)),
    seg("b", (0.0, 0.0), (0.0, 100.0)),
    seg("c", (0.0, 0.0), (-100.0, 0.0)),
  ]
  assert_true(@frame.find_corners(tee).is_empty())
  // Three ends at a point: crowded, every end by member index.
  assert_true(
    @frame.find_crowded(tee) ==
    [(v3(0.0, 0.0, 0.0), [(0, true), (1, true), (2, true)])],
  )
  let on_middle = [
    seg("a", (-100.0, 0.0), (100.0, 0.0)),
    seg("b", (0.0, 0.0), (0.0, 100.0)),
  ]
  assert_true(@frame.find_corners(on_middle).is_empty())
  // Two ends meet, but a third line passes through the point.
  let crossed = [
    seg("a", (0.0, 0.0), (100.0, 0.0)),
    seg("b", (0.0, 0.0), (0.0, 100.0)),
    seg("c", (-50.0, -50.0), (50.0, 50.0)),
  ]
  assert_true(@frame.find_corners(crossed).is_empty())
  // Three ends meet, and a fourth line passes through: neither.
  tee.push(seg("d", (-50.0, -50.0), (50.0, 50.0)))
  assert_true(@frame.find_corners(tee).is_empty())
  assert_true(@frame.find_crowded(tee).is_empty())
}

///|
test "ends within a thousandth meet" {
  let met = [
    seg("a", (0.0, 0.0), (100.0, 0.0)),
    seg("b", (100.0, 0.0009), (100.0, 100.0)),
  ]
  assert_eq(@frame.find_corners(met).length(), 1)
  let apart = [
    seg("a", (0.0, 0.0), (100.0, 0.0)),
    seg("b", (100.0, 0.0011), (100.0, 100.0)),
  ]
  assert_true(@frame.find_corners(apart).is_empty())
}

///|
fn first_through(members : Array[@frame.Member], x : @values.Vec3?) -> Bool {
  let c = @frame.find_corners(members)[0]
  @frame.first_runs_through(members, c, @frame.segment_length(members), x, [])
}

///|
test "the longer member runs through" {
  // The longer one, though the other lies along X.
  let longer = [
    seg("a", (0.0, 0.0), (400.0, 0.0)),
    seg("b", (0.0, 0.0), (0.0, 600.0)),
  ]
  assert_false(first_through(longer, Some(x_axis)))
  // Within 1 mm: the one nearer X.
  let tie = [
    seg("a", (0.0, 0.0), (0.0, 400.5)),
    seg("b", (0.0, 0.0), (400.0, 0.0)),
  ]
  assert_false(first_through(tie, Some(x_axis)))
  // Both at 45° to X and within 1 mm: the earlier.
  let diagonal = [
    seg("a", (0.0, 0.0), (300.0, 300.0)),
    seg("b", (0.0, 0.0), (-300.5, 300.5)),
  ]
  assert_true(first_through(diagonal, Some(x_axis)))
  // No sketch plane: the earlier.
  assert_true(first_through(tie, None))
}

///|
fn cuts_of(
  kind : @frame.CornerType,
  flip : Bool,
  members : Array[@frame.Member],
  x : @values.Vec3?,
) -> @frame.CornerCuts raise {
  let c = @frame.find_corners(members)[0]
  @frame.corner_cuts(
    kind,
    flip,
    0.0,
    c,
    members,
    @frame.segment_length(members),
    placer(members, v2(0.0, 0.0)),
    square(-20.0, 20.0),
    x,
    [],
  )
}

///|
test "mitre cuts on the bisector" {
  let members = ell()
  let (cuts, cope) = cuts_of(Mitre, false, members, Some(x_axis))
  assert_true(cope is None)
  assert_eq(cuts.length(), 2)
  let half = 0.7071067811865476
  let d = v3(half, -half, 0.0)
  for cut in cuts {
    let (m, at_start, cut) = cut
    assert_true(at_start)
    assert_true(near(cut.origin, v3(0.0, 0.0, 0.0)))
    assert_true(near(cut.normal, if m == 0 { d } else { -d }))
    // Each member keeps its own side: its far end is kept.
    assert_true((members[m].b - cut.origin).dot(cut.normal) > 0.0)
  }
}

///|
fn cut_of(cuts : Array[(Int32, Bool, @frame.Cut)], m : Int32) -> @frame.Cut {
  cuts.iter().find_first(c => c.0 == m).unwrap().2
}

///|
test "butt through member is flush with the other outer face" {
  let members = ell()
  let (cuts, cope) = cuts_of(Butt, false, members, Some(x_axis))
  assert_eq(cuts.length(), 2)
  assert_true(cope is None)
  // T is the 600 member: it keeps x ≥ −20, and U keeps y ≥ 20.
  let t = cut_of(cuts, 0)
  assert_true(near(t.normal, @values.vec3_x))
  close(t.origin.x, -20.0, "T's cut")
  let u = cut_of(cuts, 1)
  assert_true(near(u.normal, @values.vec3_y))
  close(u.origin.y, 20.0, "U's cut")
  // Flipped, T is the 400 member: it keeps y ≥ −20, and U keeps x ≥ 20.
  let (cuts, _) = cuts_of(Butt, true, members, Some(x_axis))
  let t = cut_of(cuts, 1)
  assert_true(near(t.normal, @values.vec3_y))
  close(t.origin.y, -20.0, "T's cut, flipped")
  let u = cut_of(cuts, 0)
  assert_true(near(u.normal, @values.vec3_x))
  close(u.origin.x, 20.0, "U's cut, flipped")
  // Coped Butt: T's cut only, and the pair (T, U) to cope.
  let (cuts, cope) = cuts_of(CopedButt, false, members, Some(x_axis))
  assert_eq(cuts.length(), 1)
  assert_eq(cuts[0].0, 0)
  assert_true(cope == Some((0, 1)))
}

///|
test "none, in line and too sharp" {
  let (cuts, cope) = cuts_of(Plain, false, ell(), None)
  assert_true(cuts.is_empty() && cope is None)
  let straight = [
    seg("a", (0.0, 0.0), (100.0, 0.0)),
    seg("b", (100.0, 0.0), (200.0, 0.0)),
  ]
  let c = @frame.find_corners(straight)[0]
  close(@frame.interior(straight, c), PI, "in line")
  let (cuts, cope) = cuts_of(Butt, false, straight, None)
  assert_true(cuts.is_empty() && cope is None)
  let p = (12.5, -0.001)
  let angle = 3.0 * (PI / 180.0)
  let sharp = [
    seg("a", p, (p.0 + 100.0, p.1)),
    seg("b", p, (p.0 + 100.0 * @det.cos(angle), p.1 + 100.0 * @det.sin(angle))),
  ]
  assert_eq(
    message(() => ignore(cuts_of(Mitre, false, sharp, None))),
    "Corner at (12.5, 0, 0) is too sharp to finish",
  )
  ignore(cuts_of(Plain, false, sharp, None))
}

///|
test "reach of a centred square and a bottom left one" {
  let regions = square(-20.0, 20.0)
  let o = v3(0.0, 0.0, 0.0)
  close(@frame.reach(@values.plane_xy, regions, o, x_axis), 20.0, "centred")
  // Anchored at its bottom left: the plane's origin sits that far from the line.
  let at = @frame.anchor_point(regions, BottomLeft)
  let plane : @values.Plane = {
    ..@values.plane_xy,
    origin: v3(-at.x, -at.y, 0.0),
  }
  close(@frame.reach(plane, regions, o, x_axis), 40.0, "to the right")
  close(@frame.reach(plane, regions, o, -x_axis), 0.0, "to the left")
  // An arc's extreme, not only its ends: a circle of radius 10 reaches 10 along a diagonal.
  let circle : Array[@values.Region2] = [
    { outer: @values.Loop2::circle(v2(0.0, 0.0), 10.0), holes: [], },
  ]
  let half = 0.7071067811865476
  close(
    @frame.reach(@values.plane_xy, circle, o, v3(half, half, 0.0)),
    10.0,
    "circle",
  )
}

///|
/// How far past the corner each member a corner cuts is built, in `corner_cuts` order.
fn built(
  members : Array[@frame.Member],
  kind : @frame.CornerType,
) -> Array[Double] raise {
  let c = @frame.find_corners(members)[0]
  let place = placer(members, v2(0.0, 0.0))
  let (cuts, _) = cuts_of(kind, false, members, None)
  cuts.map(cut => {
    let (m, s, cut) = cut
    @frame.extension(
      place(m, c.point),
      square(-20.0, 20.0),
      c.point,
      @frame.away(members, (m, s)).unwrap(),
      cut,
    ).unwrap()
  })
}

///|
test "extension reaches every point of each cut" {
  // A square mitre: the section's far corner is 20 back from the corner, and 1 mm more.
  for e in built(ell(), Mitre) {
    close(e, 21.0, "mitre")
  }
  // A butt at 150°: T (along +x) runs back to U's outer face, 20 (1 + cos 30°) / sin 150° = 74.641
  // at its far side. U is cut short of the corner and needs only the 1 mm.
  let c = @det.cos(150.0 * (PI / 180.0))
  let s = @det.sin(150.0 * (PI / 180.0))
  let wide = [
    seg("t", (0.0, 0.0), (400.0, 0.0)),
    seg("u", (0.0, 0.0), (300.0 * c, 300.0 * s)),
  ]
  let e = built(wide, Butt)
  assert_eq(e.length(), 2)
  close(e[0], 20.0 * (1.0 + @det.cos(PI / 6.0)) / s + 1.0, "T")
  close(e[1], 1.0, "U")
}

///|
test "a member not at a corner has no end there" {
  let c = @frame.find_corners(ell())[0]
  assert_true(@frame.end_at(c, 0) == c.ends.0)
  assert_true(@frame.end_at(c, 1) == c.ends.1)
  assert_true(
    message(() => ignore(@frame.end_at(c, 7))).contains("not at the corner"),
  )
}

///|
test "coped cuts a butt as coped butt" {
  let kinds : Array[@frame.CornerType] = [Plain, Auto, Mitre, Butt]
  for kind in kinds {
    let want = if kind == Butt { @frame.CornerType::CopedButt } else { kind }
    assert_true(kind.coped(true) == want)
    assert_true(kind.coped(false) == kind)
  }
}

///|
/// A small deterministic generator (splitmix64).
struct Rng {
  mut state : UInt64
}

///|
fn Rng::next(self : Rng) -> UInt64 {
  self.state = self.state + 0x9E3779B97F4A7C15UL
  let z = self.state
  let z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  let z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
fn Rng::below(self : Rng, n : Int32) -> Int32 {
  (self.next() % n.to_uint64()).to_int()
}

///|
/// A planar truss of `n` bars on a lattice of 50 mm: random bars up to three cells long, so some end
/// on another's middle, some cross, some run on another and some repeat.
fn truss(n : Int32, seed : UInt64) -> Array[@frame.Member] {
  let rng = Rng::{ state: seed, }
  Array::makei(n, k => {
    let x = rng.below(12)
    let y = rng.below(12)
    let x2 = @cmp.maximum(x + rng.below(7) - 3, 0)
    let y2 = @cmp.maximum(y + rng.below(7) - 3, 0)
    let p = (i : Int32) => i.to_double() * 50.0
    seg("m\{k}", (p(x), p(y)), (p(x2), p(y2)))
  })
}

///|
test "the index holds every member near a point" {
  for seed in 1..<9 {
    let members = truss(60, seed.to_uint64())
    let index = @frame.SegmentIndex::of(members)
    let grid = @frame.PointGrid::of(members.map(m => m.a))
    for m in members {
      let near = index.near(m.a)
      let ends = grid.near(m.a)
      for k, o in members {
        if @frame.dist_to_seg(m.a, o.a, o.b) <= @frame.CORNER_TOL {
          assert_true(near.contains(k))
        }
        if m.a.dist(o.a) <= @frame.CORNER_TOL {
          assert_true(ends.contains(k))
        }
      }
    }
  }
}
