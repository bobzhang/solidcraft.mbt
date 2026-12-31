// The section of every standard groove and of grooves that match no standard against closed-form
// areas, the contour of each face, the depth and its notes, and the refusals
// (`solidcore/tests/prism_fill.rs`).

///|
using @channel {
  type Channel,
  type Contour,
  type FillFailure,
  type Filled,
  type Fit,
}

///|
using @values {type Seg2, type Vec2}

///|
const PI : Double = 3.141592653589793

///|
/// Gap between the plates in every example.
const G : Double = 1.0

///|
const ZONE : Double = 1.0e-5

///|
fn p(x : Double, y : Double) -> Vec2 {
  { x, y, }
}

///|
fn line(ax : Double, ay : Double, bx : Double, by : Double) -> Seg2 {
  Line(a=p(ax, ay), b=p(bx, by))
}

///|
fn tan(deg : Double) -> Double {
  @det.tan(deg * (PI / 180.0))
}

///|
fn mirror(wall : Array[Seg2]) -> Array[Seg2] {
  wall.map(s => {
    match s {
      Line(a~, b~) => line(-a.x, a.y, -b.x, b.y)
      Arc(center~, radius~, start~, sweep~) =>
        Arc(
          center=p(-center.x, center.y),
          radius~,
          start=PI - start,
          sweep=-sweep,
        )
      other => other
    }
  })
}

///|
/// A groove and what it is filled with: flat faces and the whole groove unless a case says so.
priv struct Case {
  left : Array[Seg2]
  right : Array[Seg2]
  depth_normal : Vec2?
  face : Contour
  second_face : Contour?
  depth : Double?
  run_out : Double?
}

///|
let up : Vec2? = Some({ x: 0.0, y: 1.0, })

///|
fn channel(left : Array[Seg2], right : Array[Seg2]) -> Case {
  {
    left,
    right,
    depth_normal: None,
    face: Flat,
    second_face: None,
    depth: None,
    run_out: None,
  }
}

///|
fn both(right : Array[Seg2]) -> Case {
  channel(mirror(right), right)
}

///|
fn Case::channel(self : Case) -> Channel {
  { left: self.left, right: self.right, depth_normal: self.depth_normal, }
}

///|
fn section(c : Case) -> Filled raise {
  c
  .channel()
  .fill({
    face: c.face,
    second_face: c.second_face,
    depth: c.depth,
    run_out: c.run_out,
  })
}

///|
fn builds(c : Case) -> Bool {
  try section(c) catch {
    _ => false
  } noraise {
    _ => true
  }
}

///|
fn refused(c : Case) -> (FillFailure, Fit?) raise {
  try section(c) catch {
    @channel.FillError::Refused(why, fit) => (why, fit)
    e => raise e
  } noraise {
    _ => fail("built")
  }
}

///|
fn invalid(c : Case) -> String raise {
  try section(c) catch {
    @channel.FillError::Invalid(why) => why
    e => raise e
  } noraise {
    _ => fail("built")
  }
}

///|
fn fit_of(c : Case) -> Double raise {
  guard refused(c).1 is Some(fit) else { fail("no fit") }
  fit.size()
}

///|
fn area(c : Case) -> Double raise {
  let s = section(c)
  assert_true(s.region.holes.is_empty())
  @profile.Loop2Geom::signed_area(s.region.outer)
}

///|
fn close(got : Double, want : Double) -> Unit raise {
  if !((got - want).abs() <= 1.0e-9 * want.abs().max(1.0)) {
    fail("area \{got}, not \{want}")
  }
}

///|
fn near(got : Double, want : Double, tol : Double) -> Unit raise {
  if !((got - want).abs() <= tol) {
    fail("\{got}, not \{want}")
  }
}

///|
/// The circular segment between a chord of half-length `a` and its arc of sagitta `h`.
fn segment(a : Double, h : Double) -> Double {
  let r = (a * a + h * h) / (2.0 * h)
  let theta = 2.0 * @det.atan2(a, r - h)
  r * r / 2.0 * (theta - @det.sin(theta))
}

///|
/// A single-V (or Y with root face `c`) groove in plates `t` thick, included angle `angle`.
fn v_groove(t : Double, angle : Double, c : Double) -> Case {
  let top = G / 2.0 + (t - c) * tan(angle / 2.0)
  let right = [line(top, 0.0, G / 2.0, -(t - c))]
  if c > 0.0 {
    right.push(line(G / 2.0, -(t - c), G / 2.0, -t))
  }
  both(right)
}

///|
/// A single bevel (or HY with root face `c`): the left edge square, the right bevelled.
fn bevel(t : Double, angle : Double, c : Double) -> Case {
  let right = [line(G / 2.0 + (t - c) * tan(angle), 0.0, G / 2.0, -(t - c))]
  if c > 0.0 {
    right.push(line(G / 2.0, -(t - c), G / 2.0, -t))
  }
  channel([line(-G / 2.0, 0.0, -G / 2.0, -t)], right)
}

///|
/// The right half of a U groove 10 deep: a flank of 8 degrees, a quarter round of 3 at the
/// bottom, a root face of 1.5.
fn u_right() -> Array[Seg2] {
  let cx = G / 2.0
  [
    line(cx + 3.0 + 5.5 * tan(8.0), 0.0, cx + 3.0, -5.5),
    Arc(center=p(cx, -5.5), radius=3.0, start=0.0, sweep=-PI / 2.0),
    line(cx, -8.5, cx, -10.0),
  ]
}

///|
fn u_half_area() -> Double {
  3.0 * 5.5 + tan(8.0) * 5.5 * 5.5 / 2.0 + PI * 9.0 / 4.0
}

///|
/// A double V in plates `t` thick with a root face `c` in the middle, 60 degrees a side.
fn x_groove(t : Double, c : Double) -> Case {
  let d = (t - c) / 2.0
  let top = G / 2.0 + d * tan(30.0)
  both([
    line(top, 0.0, G / 2.0, -d),
    line(G / 2.0, -d, G / 2.0, -d - c),
    line(G / 2.0, -d - c, top, -t),
  ])
}

///|
test "every standard groove is filled to its closed form area" {
  let t = 6.0
  let v = v_groove(t, 60.0, 0.0)
  close(area(v), G * t + t * t * tan(30.0))
  let s = section(v)
  assert_true(s.through)
  near(s.channel_depth, t, 1.0e-12)
  assert_true(s.notes.is_empty())
  close(area(bevel(t, 45.0, 0.0)), G * t + t * t / 2.0)
  close(area(v_groove(t, 60.0, 2.0)), G * t + 16.0 * tan(30.0))
  close(area(bevel(t, 45.0, 2.0)), G * t + 8.0)
  close(area(both(u_right())), G * 10.0 + 2.0 * u_half_area())
  close(
    area(channel([line(-G / 2.0, 0.0, -G / 2.0, -10.0)], u_right())),
    G * 10.0 + u_half_area(),
  )
  close(area(x_groove(12.0, 2.0)), G * 12.0 + 50.0 * tan(30.0))
  let k = [
    line(G / 2.0 + 5.0, 0.0, G / 2.0, -5.0),
    line(G / 2.0, -5.0, G / 2.0, -7.0),
    line(G / 2.0, -7.0, G / 2.0 + 5.0, -12.0),
  ]
  close(
    area(channel([line(-G / 2.0, 0.0, -G / 2.0, -12.0)], k)),
    G * 12.0 + 25.0,
  )
}

///|
test "a groove that matches no standard is filled as modelled" {
  // unequal bevels, the right plate 1 mm thinner, flush underneath
  let (l, r) = (G / 2.0 + 8.0 * tan(25.0), G / 2.0 + 7.0 * tan(35.0))
  let case = channel([line(-l, 0.0, -G / 2.0, -8.0)], [
    line(r, -1.0, G / 2.0, -8.0),
  ])
  close(
    area(case),
    polygon([p(-l, 0.0), p(r, -1.0), p(G / 2.0, -8.0), p(-G / 2.0, -8.0)]),
  )
  // a square groove 6 wide whose left plate has its top corner rounded
  let left : Array[Seg2] = [
    Arc(center=p(-4.0, -1.0), radius=1.0, start=PI / 2.0, sweep=-PI / 2.0),
    line(-3.0, -1.0, -3.0, -6.0),
  ]
  close(area(channel(left, [line(3.0, 0.0, 3.0, -6.0)])), 37.0 - PI / 4.0)
}

///|
test "convex faces add their segments and a one-sided root stays flat" {
  let t = 6.0
  let half = G / 2.0 + t * tan(30.0)
  let v = { ..v_groove(t, 60.0, 0.0), face: Convex(1.5), }
  close(area(v), G * t + t * t * tan(30.0) + segment(half, 1.5))
  let s = section(v)
  near(lowest(s), -t, 1.0e-12)
  assert_true(s.notes.is_empty())
  // with a second face each follows its own contour
  let half = G / 2.0 + 5.0 * tan(30.0)
  let x = x_groove(12.0, 2.0)
  let plain = G * 12.0 + 50.0 * tan(30.0)
  close(
    area({ ..x, face: Convex(1.0), second_face: Some(Convex(1.2)), }),
    plain + segment(half, 1.0) + segment(half, 1.2),
  )
  close(
    area({ ..x, face: Convex(1.0), second_face: Some(Flat), }),
    plain + segment(half, 1.0),
  )
  close(
    area({ ..x, second_face: Some(Convex(1.2)), }),
    plain + segment(half, 1.2),
  )
}

///|
/// The blended face's area above the chord.
fn blended_cap(a : Double, h : Double, o : Double) -> Double {
  let x = a + o
  let sum = (x * x + h * h) / (2.0 * h)
  let big = a * sum / x
  let small = sum - big
  let main = 2.0 * a * (h - big) +
    a * (big * big - a * a).sqrt() +
    big * big * @det.asin(a / big)
  let blend = small * o -
    o / 2.0 * (small * small - o * o).sqrt() -
    small * small / 2.0 * @det.asin(o / small)
  main + 2.0 * blend
}

///|
fn arcs(w : Filled) -> Array[Seg2] {
  w.region.outer.segs.filter(s => s is Arc(..))
}

///|
fn samples(w : Filled, n : Int32) -> Array[Vec2] {
  let out = []
  for s in w.region.outer.segs {
    for i in 0..<=n {
      out.push(@geom.seg_point_at(s, i.to_double() / n.to_double()))
    }
  }
  out
}

///|
fn lowest(w : Filled) -> Double {
  samples(w, 16).fold(init=@double.infinity, (m, q) => m.min(q.y))
}

///|
/// Arcs that meet share their tangent there.
fn smooth_arcs(w : Filled) -> Unit raise {
  let segs = w.region.outer.segs
  for i, s in segs {
    let t = segs[(i + 1) % segs.length()]
    if s is Arc(..) && t is Arc(..) {
      let (d1, d2) = (@geom.seg_end_tangent(s), @geom.seg_start_tangent(t))
      assert_true(
        @geom.Vec2Geom::len2(@geom.seg_end(s) - @geom.seg_start(t)) < 1.0e-12,
      )
      let sizes = @geom.Vec2Geom::len2(d1) * @geom.Vec2Geom::len2(d2)
      assert_true(
        (d1.x * d2.y - d1.y * d2.x).abs() < 1.0e-9 * sizes &&
        d1.x * d2.x + d1.y * d2.y > 0.0,
      )
    }
  }
}

///|
test "blended toes run out tangentially past the groove" {
  let t = 6.0
  let groove = G * t + t * t * tan(30.0)
  let a = G / 2.0 + t * tan(30.0)
  let h = 1.5
  let flat = { ..v_groove(t, 60.0, 0.0), depth_normal: up, }
  let w = { ..flat, face: ConvexBlended(height=h, overlap=h), }
  close(area(w), groove + blended_cap(a, h, h))
  let s = section(w)
  let points = samples(s, 64)
  let most = (f : (Vec2) -> Double) => {
    points.fold(init=-@double.infinity, (m, q) => m.max(f(q)))
  }
  near(most(q => q.y), h, 1.0e-6)
  near(most(q => q.x), a + h, 1.0e-9)
  near(most(q => -q.x), a + h, 1.0e-9)
  inspect(arcs(s).length(), content="3")
  smooth_arcs(s)
  close(
    area({ ..flat, face: ConvexBlended(height=h, overlap=0.5), }),
    groove + blended_cap(a, h, 0.5),
  )
  // no overlap is the plain convex face
  close(
    area({
      ..v_groove(t, 60.0, 0.0),
      face: ConvexBlended(height=h, overlap=0.0),
    }),
    groove + segment(a, h),
  )
}

///|
test "a concave face is built and says how deep it dips" {
  let t = 6.0
  let a = G / 2.0 + t * tan(30.0)
  let w = { ..v_groove(t, 60.0, 0.0), face: Concave(1.0), }
  close(area(w), G * t + t * t * tan(30.0) - segment(a, 1.0))
  assert_eq(section(w).notes, [
    BelowToes(side=Face, depth=1.0, below=(1.0, 1.0), ratio=1.0 / 6.0),
  ])
  let w = { ..x_groove(12.0, 2.0), second_face: Some(Concave(0.5)), }
  close(
    area(w),
    G * 12.0 + 50.0 * tan(30.0) - segment(G / 2.0 + 5.0 * tan(30.0), 0.5),
  )
  assert_eq(section(w).notes, [
    BelowToes(side=Second, depth=0.5, below=(0.5, 0.5), ratio=0.5 / 12.0),
  ])
}

///|
/// How far each side is grown towards a concave face, for line walls.
fn grown(c : Case) -> Double {
  let mut size = 1.0
  for s in [..c.left, ..c.right] {
    for q in [@geom.seg_start(s), @geom.seg_end(s)] {
      size = size.max(q.x.abs()).max(q.y.abs())
    }
  }
  2.0 * 100.0 * 1.0e-9 * size
}

///|
/// Where a concave face between the toes (-a, 0) and (a, 0) stops against a straight wall
/// leaving the toe at `angle` degrees below the chord.
fn toe_touch(c : Case, a : Double, angle : Double) -> Double {
  let b = grown(c)
  let t = angle * (PI / 180.0)
  let (dx, y) = (b * @det.cos(t), b * @det.sin(t))
  let k = (dx * (2.0 * a + dx) + y * y) / (2.0 * y)
  a * a / (@det.hypot(a, k) + k)
}

///|
test "a concave face across the walls is refused with the deepest that builds" {
  let v = v_groove(6.0, 60.0, 0.0)
  let a = G / 2.0 + 6.0 * tan(30.0)
  let w = { ..v, face: Concave(3.0), }
  assert_eq(refused(w).0, ConcaveFaceCrossesWall(Face, 3.0))
  let touch = toe_touch(w, a, 60.0)
  assert_true(touch < a * tan(30.0) && a * tan(30.0) - touch < 1.0e-6)
  let fit = fit_of(w)
  near(fit, touch - ZONE, 1.0e-12)
  near(w.channel().margin(), ZONE, 1.0e-18)
  let at = (depth : Double) => builds({ ..v, face: Concave(depth), })
  assert_true(at(fit))
  assert_false(at(fit + 1.0e-9))
  assert_false(at(touch))
  assert_false(at(a * tan(30.0)))
}

///|
test "a depth fills the channel only that deep" {
  let (t, s) = (6.0, 4.0)
  let v = v_groove(t, 60.0, 0.0)
  // a second face does not apply: the fill ends inside the groove
  let w = { ..v, depth: Some(s), second_face: Some(Convex(0.8)), }
  close(area(w), G * s + tan(30.0) * (t * t - (t - s) * (t - s)))
  assert_true(section(w).notes.is_empty())
  let whole = G * t + t * t * tan(30.0)
  let w = { ..v, depth: Some(t), }
  close(area(w), whole)
  assert_true(section(w).notes.is_empty())
  let w = { ..v, depth: Some(8.0), }
  close(area(w), whole)
  assert_eq(section(w).notes, [DeeperThanOpening(asked=8.0, opening=6.0)])
  // a U groove cut on its round
  let dy = 2.5
  let round = 4.5 * @det.asin(dy / 3.0) + dy / 2.0 * (9.0 - dy * dy).sqrt()
  let half = 3.0 * 5.5 + tan(8.0) * 5.5 * 5.5 / 2.0 + round
  close(area({ ..both(u_right()), depth: Some(8.0), }), G * 8.0 + 2.0 * half)
}

///|
test "a depth past a closed groove fills the groove and says so" {
  let w = {
    ..both([line(6.0 * tan(30.0), 0.0, 0.0, -6.0)]),
    depth: Some(8.0),
    second_face: Some(Convex(1.0)),
  }
  let s = section(w)
  assert_false(s.through)
  close(area(w), 36.0 * tan(30.0))
  assert_eq(s.notes, [DeeperThanChannel(asked=8.0, channel=6.0)])
}

///|
test "bad walls, contours and depths are refused" {
  let ok = v_groove(6.0, 60.0, 0.0)
  let (l, r) = (ok.left, ok.right)
  let nan = @double.not_a_number
  let cubic : Seg2 = Cubic(
    p0=p(-4.0, 0.0),
    p1=p(-3.0, -2.0),
    p2=p(-1.0, -4.0),
    p3=p(-0.5, -6.0),
  )
  let bad = [
    channel([], r),
    channel([cubic], r),
    channel([line(-4.0, 0.0, -2.0, -3.0), line(-1.9, -3.0, -0.5, -6.0)], r),
    channel([line(nan, 0.0, -0.5, -6.0)], r),
    channel(r, l),
    channel([line(-4.0, 0.0, 2.0, -6.0)], [line(4.0, 0.0, -2.0, -6.0)]),
    { ..ok, face: Convex(0.0), },
    { ..ok, face: Concave(-1.0), },
    { ..ok, second_face: Some(ConvexBlended(height=1.0, overlap=nan)), },
    { ..ok, depth: Some(0.0), },
  ]
  inspect(
    bad.map(c => invalid(c)).join("\n"),
    content=(
      #|an empty wall
      #|a wall segment that is not a line or an arc
      #|a wall whose segments do not join
      #|a wall segment that is not finite
      #|a wall that does not run away from the face (left and right swapped?)
      #|a section that crosses itself (walls that cross)
      #|a contour height or depth that is not finite and positive
      #|a contour height or depth that is not finite and positive
      #|a contour height or depth that is not finite and positive
      #|a depth that is not finite and positive
    ),
  )
  assert_true(builds(ok))
}

///|
fn polygon(corners : Array[Vec2]) -> Double {
  let mut sum = 0.0
  for i, a in corners {
    let b = corners[(i + 1) % corners.length()]
    sum += a.x * b.y - a.y * b.x
  }
  0.5 * sum.abs()
}

///|
test "the depth is measured from the deeper toe along the depth normal" {
  // a 60 degree V between plates 10 and 8 thick, their undersides flush
  let top = (t : Double) => G / 2.0 + t * tan(30.0)
  let g = G / 2.0
  let unequal = {
    ..channel([line(-top(10.0), 0.0, -g, -10.0)], [
      line(top(8.0), -2.0, g, -10.0),
    ]),
    depth_normal: up,
  }
  let w = { ..unequal, depth: Some(6.0), }
  let got = section(w)
  near(lowest(got), -8.0, 1.0e-12)
  near(got.filled_depth, 6.0, 1.0e-12)
  near(got.channel_depth, 8.0, 1.0e-12)
  assert_true(got.notes.is_empty())
  close(
    area(w),
    polygon([
      p(-top(10.0), 0.0),
      p(-top(2.0), -8.0),
      p(top(2.0), -8.0),
      p(top(8.0), -2.0),
    ]),
  )
  let w = { ..unequal, depth: Some(9.0), }
  let got = section(w)
  close(
    area(w),
    polygon([p(-top(10.0), 0.0), p(-g, -10.0), p(g, -10.0), p(top(8.0), -2.0)]),
  )
  near(got.filled_depth, 8.0, 1.0e-12)
  assert_eq(got.notes, [DeeperThanOpening(asked=9.0, opening=8.0)])
  // from the chord it is not level
  let chord = section({ ..unequal, depth: Some(6.0), depth_normal: None, })
  assert_true((lowest(chord) + 8.0).abs() > 0.1)
  // two 8 mm plates, the right one 2 lower
  let offset = {
    ..channel([line(-top(8.0), 0.0, -g, -8.0)], [line(top(8.0), -2.0, g, -10.0)]),
    depth_normal: up,
  }
  let w = { ..offset, depth: Some(5.0), }
  near(lowest(section(w)), -7.0, 1.0e-12)
  close(
    area(w),
    polygon([
      p(-top(8.0), 0.0),
      p(-top(1.0), -7.0),
      p(top(3.0), -7.0),
      p(top(8.0), -2.0),
    ]),
  )
  let w = { ..offset, depth: Some(7.0), }
  let got = section(w)
  close(
    area(w),
    polygon([p(-top(8.0), 0.0), p(-g, -8.0), p(g, -10.0), p(top(8.0), -2.0)]),
  )
  near(got.filled_depth, 8.0, 1.0e-12)
  assert_eq(got.notes, [DeeperThanOpening(asked=7.0, opening=6.0)])
  // a concave face between them: how deep below each toe
  let got = section({ ..offset, face: Concave(1.0), })
  guard got.notes is [BelowToes(side=Face, depth=1.0, below~, ..)] else {
    fail("no note")
  }
  near(below.0 - below.1, 2.0, 1.0e-9)
  assert_true(below.1 > 0.0)
  let mut low = 0.0
  for s in arcs(got) {
    for i in 0..<=4096 {
      low = low.min(@geom.seg_point_at(s, i.to_double() / 4096.0).y)
    }
  }
  near(low, -below.0, 1.0e-6)
}

///|
test "a depth normal of any length, but not into the channel" {
  let v = v_groove(6.0, 60.0, 0.0)
  for n in [p(0.0, -1.0), p(0.0, 0.0), p(@double.not_a_number, 1.0)] {
    invalid({ ..v, depth_normal: Some(n), }) |> ignore
  }
  let at = (n : Vec2) => {
    section({ ..v, depth_normal: Some(n), depth: Some(4.0), })
  }
  let unit = at(p(0.0, 1.0))
  for y in [1.0e-200, 1.0e200, 1.0e-310, 3.0] {
    assert_true(at(p(0.0, y)) == unit)
  }
  at(p(1.0e-320, 1.0e-310)) |> ignore
  assert_true(section({ ..v, depth: Some(4.0), }) == unit)
}

///|
test "a concave face on square walls is refused where it touches them" {
  let square = both([line(3.0, 0.0, 3.0, -6.0)])
  let w = { ..square, face: Concave(4.0), }
  let (why, fit) = refused(w)
  assert_eq(why, ConcaveFaceCrossesWall(Face, 4.0))
  guard fit is Some(AtMost(fit)) else { fail("no fit") }
  let touch = toe_touch(w, 3.0, 90.0)
  assert_true(touch < 3.0 && 3.0 - touch < 1.0e-6)
  near(fit, touch - ZONE, 1.0e-12)
  assert_true(builds({ ..square, face: Concave(fit), }))
}

///|
test "a convex face past half a circle is refused with the highest that builds" {
  let a = G / 2.0 + 6.0 * tan(30.0)
  let flat = { ..v_groove(6.0, 60.0, 0.0), depth_normal: up, }
  let (why, fit) = refused({ ..flat, face: Convex(4.5), })
  assert_eq(why, ConvexFaceTooHigh(Face, 4.5))
  guard fit is Some(AtMost(fit)) else { fail("no fit") }
  near(fit, a, 1.0e-12)
  assert_true(builds({ ..flat, face: Convex(fit), }))
  let blended = (height : Double) => {
    ..flat,
    face: ConvexBlended(height~, overlap=1.0),
  }
  let (why, _) = refused(blended(a + 1.5))
  assert_eq(why, ConvexFaceTooHigh(Face, a + 1.5))
  let fit = fit_of(blended(a + 1.5))
  near(fit, a + 1.0, 1.0e-12)
  assert_true(builds(blended(fit)))
  assert_true(builds(blended(fit * (1.0 - 1.0e-9))))
}

///|
test "blended toes the sides beyond the toes cannot take are refused" {
  let blended : Contour = ConvexBlended(height=1.0, overlap=1.0)
  // no common plate normal, also below the blended toes' height floor
  for
    c in [v_groove(6.0, 60.0, 0.0), both([line(1.0e5, 0.0, 1.0e5 - 1.0, -6.0)])] {
    let (why, fit) = refused({ ..c, face: blended, })
    assert_eq(why, BlendedToesOffChord(Face))
    assert_eq(fit, None)
  }
  // plates too far apart in level for the blend
  let top = G / 2.0 + 8.0 * tan(30.0)
  let (why, fit) = refused({
    ..channel([line(-top, 0.0, -G / 2.0, -8.0)], [
      line(top, -4.0, G / 2.0, -12.0),
    ]),
    face: ConvexBlended(height=1.5, overlap=2.0),
    depth_normal: up,
  })
  assert_eq(why, BlendedToesOffChord(Face))
  assert_eq(fit, None)
  // a fit the blends cannot take is not offered
  let (why, fit) = refused({
    ..channel([line(-1000.0, 0.0, -999.0, -6.0)], [
      line(1000.0, -2.0, 999.0, -8.0),
    ]),
    face: ConvexBlended(height=1.0e-4, overlap=1.0),
    depth_normal: up,
  })
  assert_eq(why, BlendedToesOffChord(Face))
  assert_eq(fit, None)
}

///|
test "an overlap within the zone tolerance is built with sharp toes" {
  let o = 1.0e-6
  let a = G / 2.0 + 6.0 * tan(30.0)
  for depth_normal in [up, None] {
    let w = { ..v_groove(6.0, 60.0, 0.0), depth_normal, }
    let at = (height : Double) => {
      ..w,
      face: ConvexBlended(height~, overlap=o),
    }
    for one in [(1.0, 1.0), (a + 0.5e-6, a)] {
      let (asked, height) = one
      let got = section(at(asked))
      assert_true(got.region == section({ ..w, face: Convex(height), }).region)
      assert_eq(got.notes, [SharpToes(side=Face, overlap=o, asked~, height~)])
    }
    // the second face, capped at its own half chord
    let asked = 0.5 + 0.5e-6
    let got = section({
      ..w,
      second_face: Some(ConvexBlended(height=asked, overlap=o)),
    })
    assert_true(
      got.region == section({ ..w, second_face: Some(Convex(0.5)), }).region,
    )
    assert_eq(got.notes, [SharpToes(side=Second, overlap=o, asked~, height=0.5)])
    let (why, _) = refused(at(a + 1.0e-4))
    assert_eq(why, ConvexFaceTooHigh(Face, a + 1.0e-4))
    let fit = fit_of(at(a + 1.0e-4))
    near(fit, a, 1.0e-12)
    section(at(fit)) |> ignore
  }
}

///|
test "the crossing check flags a corner within its tolerance of a side" {
  let corners = [
    p(0.0, 0.0),
    p(10.0, 0.0),
    p(10.0, 5.0),
    p(5.0, 0.105),
    p(4.0, 0.005),
    p(3.0, 0.105),
    p(0.0, 5.0),
  ]
  let segs : Array[Seg2] = corners.mapi((i, a) => {
    Seg2::Line(a~, b=corners[(i + 1) % corners.length()])
  })
  assert_true(@channel.loop_crosses(segs, [], 0.01))
  assert_false(@channel.loop_crosses(segs, [], 0.001))
}

///|
test "a section past the profile budget is refused before the crossing check" {
  let n = 10_000
  let wall = (x : Double) => {
    let y = (j : Int32) => -6.0 * j.to_double() / n.to_double()
    Array::makei(n, i => line(x, y(i), x, y(i + 1)))
  }
  let (right, wide) = (both(wall(3.0)), both(wall(1.0e5)))
  for
    one in [
      (Contour::Flat, right),
      (Concave(5.0), right),
      (Convex(100.0), right),
      (ConvexBlended(height=100.0, overlap=1.0e-6), right),
      (ConvexBlended(height=100.0, overlap=0.5), right),
      (Convex(1.0e-7), right),
      (Convex(1.0), wide),
    ] {
    let why = invalid({ ..one.1, face: one.0, depth_normal: up, })
    assert_true(why.contains("MAX_SEGMENTS"))
  }
}

///|
test "a concave face is sized against every other side of the section" {
  let v = v_groove(6.0, 60.0, 0.0)
  // filled 1 deep: the cut line under the face is what the arc reaches first
  let cut = (depth : Double) => { ..v, face: Concave(depth), depth: Some(1.0), }
  let want = 1.0 - grown(v) - ZONE
  assert_eq(refused(cut(1.5)).0, ConcaveFaceCrossesWall(Face, 1.5))
  near(fit_of(cut(1.5)), want, 1.0e-12)
  let fit = fit_of(cut(1.0 - 1.0e-7))
  near(fit, want, 1.0e-12)
  assert_false(builds(cut(1.0)))
  assert_true(builds(cut(fit)))
  assert_false(builds(cut(fit + 1.0e-9)))
  // both faces concave on a thin X, each past what builds: the face first
  let x = {
    ..x_groove(2.0, 0.0),
    face: Concave(1.5),
    second_face: Some(Concave(1.5)),
  }
  assert_true(refused(x).0 is ConcaveFaceCrossesWall(Face, _))
  let touch = toe_touch(x, 0.5 + tan(30.0), 60.0)
  near(touch, 0.6220084679281462, 1.0e-6)
  near(fit_of(x), touch - ZONE, 1.0e-12)
  // a square groove 10 wide and 4 deep: a concave face meets a concave second face
  let square = both([line(5.0, 0.0, 5.0, -4.0)])
  let off = grown(square)
  let two = { ..square, second_face: Some(Concave(2.0)), }
  assert_eq(
    refused({ ..two, face: Concave(2.0), }).0,
    ConcaveFaceCrossesWall(Face, 2.0),
  )
  let fit = fit_of({ ..two, face: Concave(2.0), })
  near(fit, 2.0 - off - ZONE, 1.0e-12)
  assert_true(builds({ ..two, face: Concave(fit), }))
  // the second face against a flat face 4 above it
  let second = (depth : Double) => {
    ..square,
    second_face: Some(Concave(depth)),
  }
  assert_eq(refused(second(4.0)).0, ConcaveFaceCrossesWall(Second, 4.0))
  let fit = fit_of(second(4.0))
  near(fit, 4.0 - off - ZONE, 1.0e-12)
  assert_true(builds(second(fit)))
  assert_false(builds(second(fit + 1.0e-9)))
}

///|
test "a concave face that touches nothing builds up to its half circle" {
  let under = both([line(3.0, 0.0, 9.0, -6.0)])
  assert_true(builds({ ..under, face: Concave(3.0), }))
  assert_eq(
    refused({ ..under, face: Concave(3.5), }).0,
    ConcaveFaceTooDeep(Face, 3.5),
  )
  near(fit_of({ ..under, face: Concave(3.5), }), 3.0, 1.0e-12)
}

///|
test "a face shallower than any arc is built flat or refused with the smallest arc" {
  let v = v_groove(6.0, 60.0, 0.0)
  for depth in [1.0e-300, 1.0e-12, 1.0e-9, ZONE] {
    let got = section({ ..v, face: Concave(depth), })
    assert_true(got.region == section(v).region)
    assert_eq(got.notes, [BuiltFlat(side=Face, asked=depth)])
  }
  // 2000 wide: past the zone tolerance and below a² / 2e9 no arc builds
  let wide = both([line(1000.0, 0.0, 999.0, -6.0)])
  for face in [x => Contour::Concave(x), x => Convex(x)] {
    let (why, fit) = refused({ ..wide, face: face(1.0e-4), })
    assert_eq(why, FaceTooShallow(Face, 1.0e-4))
    guard fit is Some(AtLeast(fit)) else { fail("no fit") }
    near(fit, 5.0e-4, 1.0e-9)
    assert_true(builds({ ..wide, face: face(fit), }))
  }
  // filled 3e-4 deep the cut line is touched below the smallest arc: only the flat face builds
  let w = { ..wide, face: Concave(1.0e-3), depth: Some(3.0e-4), }
  let (why, fit) = refused(w)
  assert_true(why is ConcaveFaceCrossesWall(_, _))
  assert_eq(fit, Some(AtMost(ZONE)))
  assert_true(section({ ..w, face: Concave(ZONE), }).notes is [BuiltFlat(..)])
}

///|
test "shallow blended toes build or are refused with a fit that builds" {
  let groove = (a : Double, height : Double, overlap : Double) => {
    ..both([line(a, 0.0, a - 1.0, -6.0)]),
    depth_normal: up,
    face: ConvexBlended(height~, overlap~),
  }
  for one in [(3.0, 1.0e-3), (100.0, 1.0e-2), (1000.0, 1.0e-3)] {
    section(groove(one.0, one.1, 1.0)) |> ignore
  }
  assert_eq(
    refused(groove(1000.0, 1.0e-4, 1.0)).0,
    FaceTooShallow(Face, 1.0e-4),
  )
  let fit = fit_of(groove(1000.0, 1.0e-4, 1.0))
  near(fit, 1001.0 * 1000.0 / 2.0e9, 1.0e-9)
  section(groove(1000.0, fit, 1.0)) |> ignore
  // an overlap longer than half the groove: the blend arcs are the largest
  let fit = fit_of(groove(500.0, 1.0e-4, 1000.0))
  near(fit, 1500.0 * 1000.0 / 2.0e9, 1.0e-9)
  section(groove(500.0, fit, 1000.0)) |> ignore
}

///|
test "a face is checked against the walls as built, not as its chord" {
  // walls that lean out over the plates before running down to the root
  let over = (x : Double, y : Double) => {
    ..both([line(5.0, 0.0, -x, y), line(-x, y, 1.0, -6.0)]),
    depth_normal: up,
  }
  invalid({ ..over(-5.5, 0.3), face: ConvexBlended(height=0.5, overlap=1.0), })
  |> ignore
  assert_true(builds({ ..over(-3.0, 2.0), face: Convex(3.0), }))
}

///|
/// An arc wall of radius `rho` leaving the toe (1, 0) at `t` degrees below the chord, towards the
/// other toe: curving down half a unit long, or curving up through half its angle.
fn toe_arc(t : Double, rho : Double, down : Bool) -> Seg2 {
  let t = t * (PI / 180.0)
  let (side, sweep) = if down {
    (1.0, (0.5 / rho).min(0.25))
  } else {
    (-1.0, -(0.5 / rho).min(0.5 * t))
  }
  let center = p(1.0 + side * rho * @det.sin(t), -side * rho * @det.cos(t))
  let start = @det.atan2(0.0 - center.y, 1.0 - center.x)
  Arc(center~, radius=rho, start~, sweep~)
}

///|
fn grow(s : Seg2, f : Double) -> Seg2 {
  match s {
    Line(a~, b~) => line(a.x * f, a.y * f, b.x * f, b.y * f)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(
        center=p(center.x * f, center.y * f),
        radius=radius * f,
        start~,
        sweep~,
      )
    other => other
  }
}

///|
/// Asked for a concave face past the half circle or past what it touches: refused with a fit
/// that builds. `None` where it builds or does so.
fn retried(c : Case, deep : Double) -> String? {
  let asked = { ..c, face: Concave(deep), }
  let fit = try section(asked) catch {
    @channel.FillError::Refused(_, Some(fit)) => fit.size()
    e => return Some("no fit: \{e}")
  } noraise {
    _ => return None
  }
  try section({ ..c, face: Concave(fit), }) catch {
    e => Some("the fit \{fit} does not build: \{e}")
  } noraise {
    _ => None
  }
}

///|
test "concave fits build when retried on every scale" {
  let sizes = [1.0, 10.0, 100.0, 1.0e3, 1.0e4, 1.0e5]
  let step = [
    line(1.0, 0.0, 1.0, -0.001),
    line(1.0, -0.001, 0.9, -0.0015),
    line(0.9, -0.0015, 0.9, -2.0),
  ]
  let wrong = []
  let flat_refused = []
  for f in sizes {
    let walls : Array[(String, Array[Seg2])] = [
      ("u", u_right()),
      ("square", [line(3.0, 0.0, 3.0, -6.0)]),
      ("step", step),
    ]
    for
      one in [
        (0.01, -0.02),
        (0.01, -2.0),
        (0.001, -0.01),
        (-0.01, -0.03),
        (0.05, -0.01),
        (0.5, -0.043_744),
        (0.5, -0.017_455),
      ] {
      walls.push(
        ("line \{one.0} \{one.1}", [line(1.0, 0.0, 1.0 - one.0, one.1)]),
      )
    }
    for t in [0.5, 0.05, 0.002] {
      let r = t * (PI / 180.0)
      walls.push(
        (
          "line \{t}",
          [line(1.0, 0.0, 1.0 - 0.5 * @det.cos(r), -0.5 * @det.sin(r))],
        ),
      )
    }
    for
      one in [
        (5.0, true),
        (1.0, true),
        (0.05, true),
        (0.01, true),
        (5.0, false),
        (1.0, false),
        (0.2, false),
        (0.05, false),
        (0.01, false),
        (0.002, false),
      ] {
      for rho in [0.5, 2.0, 5.0, 10.0, 30.0, 100.0, 300.0, 1000.0] {
        walls.push(
          ("arc \{one.0} \{one.1} \{rho}", [toe_arc(one.0, rho, one.1)]),
        )
      }
    }
    for wall in walls {
      let right = wall.1.map(s => grow(s, f))
      let top = @geom.seg_start(right[0]).x
      let c = both(right)
      if !builds(c) {
        flat_refused.push("\{wall.0} x \{f}")
        continue
      }
      for want in [0.5, 0.9, 2.0] {
        for depth in [None, Some(0.02 * top), Some(0.5 * top)] {
          let c = { ..c, depth, }
          if retried(c, want * top) is Some(why) {
            wrong.push("\{wall.0} x \{f}, \{want}: \{why}")
          } else if want > 1.0 && builds({ ..c, face: Concave(want * top), }) {
            wrong.push("\{wall.0} x \{f}, \{want}: built")
          }
        }
      }
    }
  }
  inspect(wrong.join("\n"), content="")
  let want = []
  for f in sizes {
    for rho in [0.5, 2.0, 5.0] {
      want.push("arc 0.01 false \{rho} x \{f}")
    }
    for rho in [0.5, 2.0, 5.0, 10.0, 30.0, 100.0] {
      want.push("arc 0.002 false \{rho} x \{f}")
    }
  }
  assert_eq(flat_refused, want)
}

///|
test "wide sections, near-flat walls and very wide blends build or have a fit that builds" {
  // a groove 200 wide filled 2 deep
  let wide = { ..both([line(100.0, 0.0, 99.0, -200.0)]), depth: Some(2.0), }
  assert_true(
    refused({ ..wide, face: Concave(3.0), }).0 is ConcaveFaceCrossesWall(_, _),
  )
  inspect(retried(wide, 3.0).unwrap_or(""), content="")
  // blended toes running 1000 past toes 7.9 apart, at small heights
  let blend = (height : Double) => {
    ..v_groove(6.0, 60.0, 0.0),
    face: ConvexBlended(height~, overlap=1000.0),
    depth_normal: up,
  }
  for h in [1.0e-3, 2.0e-3, 5.0e-3, 1.0e-2, 0.1] {
    section(blend(h)) |> ignore
  }
  assert_eq(refused(blend(1.0e-4)).0, FaceTooShallow(Face, 1.0e-4))
  section(blend(fit_of(blend(1.0e-4)))) |> ignore
  let walls = [(toe_arc(0.05, 2.0, true), 1.0)]
  for
    one in [
      (0.002, 1000.0),
      (0.001, 100.0),
      (0.001, 1.0e4),
      (3.0e-4, 100.0),
      (1.0e-4, 100.0),
    ] {
    let t = one.0 * (PI / 180.0)
    walls.push(
      (line(1.0, 0.0, 1.0 - 0.5 * @det.cos(t), -0.5 * @det.sin(t)), one.1),
    )
  }
  for
    one in [
      (0.002, 3000.0, false, [100.0, 1.0e3]),
      (0.002, 1.0e4, false, [10.0, 100.0, 1.0e3]),
      (0.2, 1.0, false, [10.0, 100.0, 1.0e3]),
      (3.0e-5, 30.0, true, [100.0]),
      (3.0e-5, 1000.0, true, [100.0]),
      (1.0e-4, 1000.0, true, [100.0]),
      (0.002, 1.0e5, false, [1.0, 100.0]),
      (0.002, 1.0e6, false, [1.0, 100.0]),
      (0.002, 3.0e6, false, [1.0, 100.0]),
    ] {
    for f in one.3 {
      walls.push((toe_arc(one.0, one.1, one.2), f))
    }
  }
  let wrong = []
  for one in walls {
    let c = both([grow(one.0, one.1)])
    section(c) |> ignore
    for want in [0.5, 0.9, 2.0] {
      if retried(c, want * one.1) is Some(why) {
        wrong.push(why)
      }
    }
  }
  inspect(wrong.join("\n"), content="")
}

///|
test "a depth cut on a large section lies at its level" {
  let (f, d) = (1.0e5, 0.1)
  let w = {
    ..both([line(f, 0.0, f, -0.4 * f), line(f, -0.4 * f, 0.1 * f, -1.4 * f)]),
    depth: Some(0.4 * f + d),
  }
  near(area(w), 0.8 * f * f + 2.0 * f * d - 0.9 * d * d, 1.0e-3)
}

///|
test "blended toes on sides at two levels are tangent to each side" {
  let corner = (w : Filled, x : Double, y : Double) => {
    w.region.outer.segs
    .iter()
    .any(s => {
      let q = @geom.seg_start(s)
      (q.x - x).abs() < 1.0e-9 && (q.y - y).abs() < 1.0e-9
    })
  }
  let (h, o) = (1.5, 2.0)
  let g = G / 2.0
  let top = g + 8.0 * tan(30.0)
  let w = section({
    ..channel([line(-top, 0.0, -g, -8.0)], [line(top, -2.0, g, -10.0)]),
    face: ConvexBlended(height=h, overlap=o),
    depth_normal: up,
  })
  assert_true(corner(w, -top - o, 0.0) && corner(w, top + o, -2.0))
  let chord = 2.0 * top
  let long = (chord * chord + 4.0).sqrt()
  let mut crest = 0.0
  for q in samples(w, 4096) {
    assert_true(q.x >= -top - o - 1.0e-9 && q.x <= top + o + 1.0e-9)
    // nothing dips below either plate's surface beside the groove
    assert_true(!(q.x < -top) || q.y >= -1.0e-9)
    assert_true(!(q.x > top) || q.y >= -2.0 - 1.0e-9)
    crest = crest.max((2.0 * (q.x + top) + chord * q.y) / long)
  }
  near(crest, h, 1.0e-6)
  smooth_arcs(w)
  let round = arcs(w)
  inspect(round.length(), content="3")
  assert_true(@geom.seg_start_tangent(round[0]).y.abs() < 1.0e-9 * 100.0)
  assert_true(@geom.seg_end_tangent(round[2]).y.abs() < 1.0e-9 * 100.0)
  // the root side of plates of unequal thickness
  let w = section({
    ..channel([line(-g - 10.0 * tan(30.0), 0.0, -g, -10.0)], [
      line(top, 0.0, g, -8.0),
    ]),
    second_face: Some(ConvexBlended(height=1.0, overlap=1.0)),
    depth_normal: up,
  })
  assert_true(corner(w, g + 1.0, -8.0) && corner(w, -g - 1.0, -10.0))
  smooth_arcs(w)
  // a crest 0.001 over a chord 2000 long: the blends' radii against 60-digit values
  let w = section({
    ..channel([line(-1000.0, 0.0, -999.0, -6.0)], [
      line(1000.0, -0.001, 999.0, -8.0),
    ]),
    face: ConvexBlended(height=0.001, overlap=0.1),
    depth_normal: up,
  })
  guard arcs(w) is [Arc(radius=a, ..), _, Arc(radius=b, ..)] else {
    fail("not three arcs")
  }
  near(a / 48_004.607_981_583_87, 1.0, 1.0e-9)
  near(b / 44_448.395_017_954_43, 1.0, 1.0e-9)
}

///|
/// A fillet's corner: the root at 0, the legs `z` up the left wall and along the right one.
fn fillet_corner(z : Double) -> Case {
  channel([line(0.0, z, 0.0, 0.0)], [line(z, 0.0, 0.0, 0.0)])
}

///|
test "a run-out blends a fillet's flat face into both legs" {
  let (z, o) = (6.0, 2.0)
  let filled = section({ ..fillet_corner(z), run_out: Some(o), })
  // each run-out: the circle tangent to its leg's side `o` past the toe and to the chord, of
  // radius o (√2 + 1), meeting the chord `o` from the toe an eighth of a turn round
  let r = o * (2.0.sqrt() + 1.0)
  let corner = 0.5 * o * r * (1.0 - 1.0 / 2.0.sqrt())
  let sliver = 0.5 * r * r * (PI / 4.0 - @det.sin(PI / 4.0))
  near(
    @profile.Loop2Geom::signed_area(filled.region.outer),
    0.5 * z * z + 2.0 * (corner - sliver),
    1.0e-9,
  )
  assert_eq(filled.region.outer.segs.length(), 7)
  for end in [p(0.0, z + o), p(z + o, 0.0)] {
    assert_true(
      filled.region.outer.segs.any(s => {
        let d = @geom.seg_start(s) - end
        d.x.abs() < 1.0e-9 && d.y.abs() < 1.0e-9
      }),
    )
  }
}

///|
test "a run-out blends a convex or concave fillet face and grows it" {
  for face in ([Convex(1.0), Concave(1.0)] : Array[Contour]) {
    let sharp = area({ ..fillet_corner(6.0), face, })
    let blended = area({ ..fillet_corner(6.0), face, run_out: Some(1.5), })
    assert_true(blended > sharp)
  }
}

///|
test "a run-out past half the face or on blended toes is refused" {
  let (why, fit) = refused({ ..fillet_corner(6.0), run_out: Some(5.0), })
  assert_eq(why, BlendedToesOffChord(Face))
  assert_eq(fit, None)
  for
    c in (
      [
        (ConvexBlended(height=1.0, overlap=1.0), 1.0),
        (Flat, 0.0),
        (Flat, @double.not_a_number),
      ] : Array[(Contour, Double)]) {
    let why = invalid({ ..fillet_corner(6.0), face: c.0, run_out: Some(c.1), })
    assert_true(why.contains("run-out"))
  }
}
