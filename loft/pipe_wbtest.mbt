// New in this port: pipes along lines and tangent arcs against their closed forms (Pappus), and
// what is refused.

///|
let half : Double = PI / 2.0

///|
fn on_flat(
  segs : Array[@values.Seg2],
  plane~ : @values.Plane = up(0.0),
) -> Array[@dress.PathPiece] {
  segs.map(seg => ({ plane, seg, } : @dress.PathPiece))
}

///|
/// 30 along x, a quarter turn of radius 10, 30 along y: 60 + 5 pi long.
fn bent(plane~ : @values.Plane = up(0.0)) -> Array[@dress.PathPiece] {
  on_flat(plane~, [
    line_of((0.0, 0.0), (30.0, 0.0)),
    Arc(center=v2(30.0, 10.0), radius=10.0, start=-half, sweep=half),
    line_of((40.0, 10.0), (40.0, 40.0)),
  ])
}

///|
/// Two straights of 30 joined by half circles of radius 10: 60 + 20 pi long.
fn stadium() -> Array[@dress.PathPiece] {
  on_flat([
    line_of((0.0, 0.0), (30.0, 0.0)),
    Arc(center=v2(30.0, 10.0), radius=10.0, start=-half, sweep=PI),
    line_of((30.0, 20.0), (0.0, 20.0)),
    Arc(center=v2(0.0, 10.0), radius=10.0, start=half, sweep=PI),
  ])
}

///|
fn arc_path(start : Double, sweep : Double) -> Array[@dress.PathPiece] {
  on_flat([Arc(center=v2(0.0, 0.0), radius=10.0, start~, sweep~)])
}

///|
/// Whether `s` is the pipe of diameter 4 and that length, hollow with walls of 0.5 or not.
fn is_pipe(
  s : Solid,
  length : Double,
  hollow : Bool,
  open : Bool,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  let m = sound(s)
  let bore = if hollow { 1.5 } else { 0.0 }
  let end = PI * (4.0 - bore * bore)
  close_to(m.volume, end * length, 1.0e-9, what="volume")
  let ends = if open { 2.0 * end } else { 0.0 }
  close_to(m.area, TAU * (2.0 + bore) * length + ends, 1.0e-9, what="area")
  assert_eq(counted(s), counts)
  let caps = s.origins.iter().filter(o => o is (StartCap | EndCap)).count()
  assert_eq(caps, if open { 2 } else { 0 })
  assert_eq(s.origins.iter().any(o => o is Side(loop_=1, ..)), hollow)
}

///|
test "pipes along tangent lines and arcs" {
  let around = 60.0 + 20.0 * PI
  let along = 60.0 + 5.0 * PI
  is_pipe(pipe(bent(), 4.0), along, false, true, (5, 7, 4))
  is_pipe(pipe(bent(), 4.0, wall=0.5), along, true, true, (8, 14, 8))
  is_pipe(pipe(stadium(), 4.0), around, false, false, (4, 8, 4))
  is_pipe(pipe(stadium(), 4.0, wall=0.5), around, true, false, (8, 16, 8))
  is_pipe(pipe(arc_path(0.3, -TAU), 4.0), 20.0 * PI, false, false, (1, 2, 1))
  is_pipe(pipe(arc_path(0.3, 2.0), 4.0), 20.0, false, true, (3, 3, 2))
  is_pipe(
    pipe(on_flat([line_of((0.0, 0.0), (30.0, 0.0))]), 4.0),
    30.0,
    false,
    true,
    (3, 3, 2),
  )
}

///|
test "a pipe ends where its path does" {
  // whichever way the arc turns, and on whichever side the profile's plane faces
  for sweep in [2.0, -2.0, 4.0] {
    let s = pipe(arc_path(0.3, sweep), 4.0)
    for a in [0.3, 0.3 + sweep] {
      let c = from_angle(a).scale(10.0)
      assert_true(
        s.brep.vertices
        .iter()
        .any(v => ((v.point - v3(c.x, c.y, 0.0)).len() - 2.0).abs() < 1.0e-9),
      )
    }
    let middle = from_angle(0.3 + 0.5 * sweep).scale(10.0)
    let m = @tess.measure(s.brep)
    // the centre of mass lies on the side of the arc's middle
    assert_true(dot2(v2(m.centre.x, m.centre.y), middle) > 0.0)
  }
  let m = @tess.measure(pipe(bent(), 4.0).brep)
  assert_true((m.min - v3(0.0, -2.0, -2.0)).len() < 1.0e-9)
  assert_true((m.max - v3(42.0, 40.0, 2.0)).len() < 1.0e-9)
}

///|
test "a pipe far from the origin and aslant" {
  let c = @det.cos(0.7)
  let s = @det.sin(0.7)
  let plane : @values.Plane = {
    origin: v3(400.0, -300.0, 1000.0),
    x: v3(c, s, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let m = sound(pipe(bent(plane~), 4.0))
  close_to(m.volume, 4.0 * PI * (60.0 + 5.0 * PI), 1.0e-8)
}

///|
let upright : @values.Plane = across(0.0)

///|
fn region_of(segs : Array[@values.Seg2]) -> @values.Region2 {
  { outer: { segs, }, holes: [], }
}

///|
test "other sections along a path" {
  // Pappus: the section's centre runs 0.5 inside the bend
  let s = sweep(upright, region_of(rect(-1.0, -1.0, 2.0, 1.0)), bent())
  let m = sound(s)
  close_to(m.volume, 6.0 * (60.0 + half * 9.5), 1.0e-9)
  close_to(
    m.area,
    10.0 * 60.0 + half * (2.0 * 11.0 + 2.0 * 8.0 + 2.0 * 3.0 * 9.5) + 12.0,
    1.0e-9,
  )
  assert_eq(counted(s), (14, 28, 16))
}

///|
fn[T] why_not(make : () -> T raise LoftError) -> LoftError raise {
  let _ = make() catch { e => return e }
  fail("built")
}

///|
test "pipes that are refused" {
  let crossing = on_flat([
    line_of((0.0, 0.0), (30.0, 0.0)),
    Arc(center=v2(30.0, 10.0), radius=10.0, start=-half, sweep=3.0 * half),
    line_of((20.0, 10.0), (20.0, -20.0)),
  ])
  assert_true(why_not(() => pipe(crossing, 4.0)) is Unsupported(_))
  assert_true(why_not(() => pipe(stadium(), 21.0)) is Invalid(_))
  assert_eq(
    why_not(() => pipe(bent(), 0.0)),
    Invalid("pipe diameter must be positive"),
  )
  assert_eq(
    why_not(() => pipe(bent(), @double.not_a_number)),
    Invalid("pipe diameter must be positive"),
  )
  assert_true(why_not(() => pipe(bent(), 4.0, wall=0.0)) is Invalid(_))
  assert_eq(
    why_not(() => pipe(bent(), 4.0, wall=2.0)),
    Invalid("the wall must be thinner than the radius"),
  )
  assert_true(why_not(() => pipe([], 4.0)) is Invalid(_))
  assert_eq(
    why_not(() => {
      pipe(
        on_flat([
          line_of((0.0, 0.0), (30.0, 0.0)),
          line_of((31.0, 0.0), (60.0, 0.0)),
        ]),
        4.0,
      )
    }),
    Invalid("the path curves are not connected end to end"),
  )
  // a profile more than an eighth of a turn aslant to a path with a bend
  let square = region_of(sq(1.0))
  let aslant = { ..upright, y: v3(0.96, 0.0, 0.28), }
  assert_true(why_not(() => sweep(aslant, square, bent())) is Unsupported(_))
}

///|
/// The arc of a sketch from `a` to `b` the short way round `c`, its radius from `a`.
fn short_arc(
  c : (Double, Double),
  a : (Double, Double),
  b : (Double, Double),
) -> @values.Seg2 {
  let start = @det.atan2(a.1 - c.1, a.0 - c.0)
  let mut sweep = @det.atan2(b.1 - c.1, b.0 - c.0) - start
  if sweep > PI {
    sweep = sweep - TAU
  }
  if sweep < -PI {
    sweep = sweep + TAU
  }
  let radius = @det.hypot(a.0 - c.0, a.1 - c.1)
  Arc(center=v2(c.0, c.1), radius~, start~, sweep~)
}

///|
/// The app's numbers (0.70.0) for the two pipes of demo/web/designs/coffee.solidcraft. The
/// lever's bends, from its saved points, are 4e-7 rad off the lines beside them.
test "the pipes of the coffee machine" {
  let front : @values.Plane = {
    origin: v3(0.0, -28.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let (c, d) = ((-61.999994, 364.999994), (61.999994, 364.999994))
  let lever = pipe(
    on_flat(plane=front, [
      line_of((-77.0, 306.0), (-77.0, 365.0)),
      short_arc(c, (-77.0, 365.0), (-62.0, 380.0)),
      line_of((-62.0, 380.0), (62.0, 380.0)),
      short_arc(d, (62.0, 380.0), (77.0, 365.0)),
      line_of((77.0, 365.0), (77.0, 306.0)),
    ]),
    9.0,
  )
  let m = sound(lever)
  close_to(m.volume, 18393.2668155, 1.0e-9)
  close_to(m.area, 8302.01975379, 1.0e-9)
  assert_eq(counted(lever), (7, 11, 6))
  let floor = { ..up(9.0), origin: v3(70.0, -75.0, 9.0), }
  let cable = pipe(
    on_flat(plane=floor, [
      Arc(center=v2(92.0, 94.0), radius=40.0, start=PI, sweep=PI),
      Arc(center=v2(172.0, 94.0), radius=40.0, start=PI, sweep=-PI),
      line_of((212.0, 94.0), (212.0, 66.0)),
    ]),
    5.0,
  )
  let m = sound(cable)
  close_to(m.volume, 5484.58091492, 1.0e-11)
  close_to(m.area, 4426.93464011, 1.0e-11)
  assert_eq(counted(cable), (5, 7, 4))
}
