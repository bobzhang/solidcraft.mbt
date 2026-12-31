// Corners of openings: the tests of crates/feature-sheet-metal/src/flat/slit.rs.

///|
fn oblong(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> @values.Loop2 {
  polygon([v2(x0, y0), v2(x1, y0), v2(x1, y1), v2(x0, y1)]).outer
}

///|
/// A 50 x 50 plate with a 10 x 10 hole at (0, 0) … (10, 10).
fn plate_with_hole() -> @values.Region2 {
  {
    outer: oblong(-20.0, -20.0, 30.0, 30.0),
    holes: [oblong(0.0, 0.0, 10.0, 10.0)],
  }
}

///|
fn square_bend(length : Double) -> Bend {
  {
    angle: PI / 2.0,
    radius: 1.0,
    toward: false,
    datum: Sharp,
    length,
    near: (0.0, length),
    far: (0.0, length),
    relief: (Bare, Bare),
    k_factor: None,
    roll: None,
    keeps: [],
  }
}

///|
fn line_from(x : Double, y : Double, dx : Double, dy : Double) -> Anchor {
  { panel: 0, origin: v2(x, y), dir: v2(dx, dy), }
}

///|
let slit_rule : Rule = { ..Rule::of_thickness(1.0), k_factor: 0.44, gap: 0.5, }

///|
fn alike(a : Array[@values.Vec2], b : Array[@values.Vec2]) -> Bool {
  a.length() == b.length() &&
  a.mapi((i, p) => p.dist2(b[i]) < 1.0e-12).all(x => x)
}

///|
let root_half : Double = 0.5.sqrt()

///|
/// The slit's width, and how far it reaches into the plate and back out from the hole's corner.
fn slit_reach(s : Array[@values.Vec2]) -> (Double, Double, Double) {
  let into = v2(-root_half, -root_half)
  let mut lo = (0.0, 0.0)
  let mut hi = (0.0, 0.0)
  for p in s {
    let (a, c) = (p.dot2(into), p.cross2(into))
    lo = (fmin(lo.0, a), fmin(lo.1, c))
    hi = (fmax(hi.0, a), fmax(hi.1, c))
  }
  (hi.1 - lo.1, hi.0, -lo.0)
}

///|
test "an inside corner is slit on its bisector, the gap and the spread wide" {
  let slit = (a, b, spread : Double) => {
    inside_corner_slit(
      plate_with_hole(),
      v2(0.0, 0.0),
      a,
      b,
      gap=1.0,
      spread~,
      depth=3.0,
    )
  }
  let (a, b) = (v2(10.0, 0.0), v2(0.0, 10.0))
  guard! slit(a, b, 0.0) is Some(s)
  let (width, deep, back) = slit_reach(s)
  assert_true((width - 1.0).abs() < 1.0e-12)
  assert_true((deep - (3.0 / root_half + 1.0)).abs() < 1.0e-12)
  assert_true((back - 1.5).abs() < 1.0e-12)
  for s in [slit(a, b, 2.0), slit(b, a, 2.0)] {
    guard! s is Some(s)
    assert_true((slit_reach(s).0 - (1.0 + 4.0 * root_half)).abs() < 1.0e-12)
  }
}

///|
test "no slit where the material fills the corner or the edges run on" {
  let slit = (c, a, b, gap : Double, depth : Double) => {
    inside_corner_slit(plate_with_hole(), c, a, b, gap~, spread=0.0, depth~)
    is None
  }
  let o = v2(0.0, 0.0)
  let (a, b) = (v2(10.0, 0.0), v2(0.0, 10.0))
  assert_true(
    slit(v2(-20.0, -20.0), v2(30.0, -20.0), v2(-20.0, 30.0), 1.0, 3.0),
  )
  assert_true(slit(v2(5.0, 0.0), a, o, 1.0, 3.0))
  assert_true(slit(o, a, b, 0.0, 3.0))
  assert_true(slit(o, a, b, 1.0, @double.not_a_number))
}

///|
test "two walls whose lines end at a corner of the hole are parted by its slit" {
  let r = plate_with_hole()
  let bend = square_bend(10.0)
  let bottom = line_from(0.0, 0.0, 1.0, 0.0)
  let at_corner = (a, b) => {
    opening_corner(r, (a, bend), (b, bend), slit_rule, 1.0e-9)
  }
  guard! at_corner(bottom, line_from(0.0, 10.0, 0.0, -1.0)) is Some(c)
  assert_true(c.corner.dist2(v2(0.0, 0.0)) < 1.0e-12)
  assert_eq(c.at_end, (false, true))
  guard! inside_corner_slit(
      r,
      v2(0.0, 0.0),
      v2(10.0, 0.0),
      v2(0.0, 10.0),
      gap=0.5,
      spread=bend.allowance(slit_rule) - 2.0 * bend.setback(slit_rule),
      depth=bend.setback(slit_rule) + 1.0,
    )
    is Some(want)
  assert_true(alike(c.slit, want))
  assert_true(at_corner(bottom, line_from(0.0, 12.0, 0.0, -1.0)) is None)
  assert_true(
    at_corner(
      line_from(-20.0, -20.0, 1.0, 0.0),
      line_from(-20.0, -10.0, 0.0, -1.0),
    )
    is None,
  )
}

///|
test "two walls standing apart at a corner give up the square between them" {
  // the hole runs round a square of the plate between the walls' ends
  let holed = (more : Array[@values.Vec2], last : Array[@values.Vec2]) => {
    let ring = [
      v2(1.0, 0.0),
      v2(10.0, 0.0),
      v2(10.0, 10.0),
      v2(0.0, 10.0),
      v2(0.0, 1.0),
      ..more,
      v2(1.0, 1.0),
      ..last,
    ]
    (
      { ..plate_with_hole(), holes: [polygon(ring).outer.ccw()], } :
      @values.Region2)
  }
  let r = holed([], [])
  let bottom = line_from(1.0, 0.0, 1.0, 0.0)
  let left = line_from(0.0, 10.0, 0.0, -1.0)
  let b9 = square_bend(9.0)
  let apart = (r, a, b, second : Double, near : Double) => {
    opening_corner_apart(r, (a, b9), (b, square_bend(second)), slit_rule, near)
  }
  assert_true(
    opening_corner(r, (bottom, b9), (left, b9), slit_rule, 1.0e-9) is None,
  )
  guard! apart(r, bottom, left, 9.0, 1.0e-9) is Some(c)
  assert_true(c.corner.dist2(v2(0.0, 0.0)) < 1.0e-12)
  assert_eq(c.at_end, (false, true))
  guard! c.apart is Some((square, _))
  assert_true(
    alike(square, [v2(0.0, 0.0), v2(1.0, 0.0), v2(1.0, 1.0), v2(0.0, 1.0)]),
  )
  guard! inside_corner_slit(
      plate_with_hole(),
      v2(0.0, 0.0),
      v2(10.0, 0.0),
      v2(0.0, 10.0),
      gap=0.5,
      spread=b9.allowance(slit_rule) - 2.0 * b9.setback(slit_rule),
      depth=b9.setback(slit_rule) + 1.0,
    )
    is Some(want)
  assert_true(alike(c.slit, want))
  guard! apart(r, left, bottom, 9.0, 1.0e-9) is Some(back)
  assert_eq(back.at_end, (true, false))
  // the walls' ends split anywhere are the same ends; bent, they close no square
  for
    x in [
      (v2(0.5, 1.0), v2(1.0, 0.5), 1.0e-9),
      (v2(0.25, 1.0), v2(1.0, 1.0 / 3.0), 1.0e-9),
      (v2(0.5, 1.0), v2(1.0, 0.5), 0.6),
    ] {
    guard! apart(holed([x.0], [x.1]), bottom, left, 9.0, x.2) is Some(s)
    assert_true(alike(s.slit, c.slit))
  }
  assert_true(
    apart(holed([v2(0.5, 1.1)], [v2(1.0, 0.5)]), bottom, left, 9.0, 1.0e-9)
    is None,
  )
  // too short, on the other's line, parallel, or a plain hole's corner
  assert_true(apart(r, bottom, left, 8.0, 1.0e-9) is None)
  assert_true(
    apart(r, bottom, line_from(5.0, 10.0, 0.0, -1.0), 9.0, 1.0e-9) is None,
  )
  assert_true(
    apart(r, bottom, line_from(1.0, 10.0, 1.0, 0.0), 9.0, 1.0e-9) is None,
  )
  assert_true(apart(plate_with_hole(), bottom, left, 9.0, 1.0e-9) is None)
}

///|
test "no square goes at a corner of the outline" {
  let b = square_bend(48.0)
  let notched = polygon([
    v2(-20.0, -20.0),
    v2(-18.0, -20.0),
    v2(-18.0, -19.0),
    v2(30.0, -19.0),
    v2(30.0, 30.0),
    v2(-19.0, 30.0),
    v2(-19.0, -18.0),
    v2(-20.0, -18.0),
  ])
  assert_true(
    opening_corner_apart(
      notched,
      (line_from(-18.0, -19.0, 1.0, 0.0), b),
      (line_from(-19.0, 30.0, 0.0, -1.0), b),
      slit_rule,
      1.0e-9,
    )
    is None,
  )
  let round : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v2(-19.0, -20.0), b=v2(30.0, -20.0)),
        Line(a=v2(30.0, -20.0), b=v2(30.0, 30.0)),
        Line(a=v2(30.0, 30.0), b=v2(-20.0, 30.0)),
        Line(a=v2(-20.0, 30.0), b=v2(-20.0, -19.0)),
        Arc(center=v2(-19.0, -19.0), radius=1.0, start=PI, sweep=PI / 2.0),
      ],
    },
    holes: [],
  }
  let b = square_bend(49.0)
  assert_true(
    opening_corner_apart(
      round,
      (line_from(-19.0, -20.0, 1.0, 0.0), b),
      (line_from(-20.0, 30.0, 0.0, -1.0), b),
      slit_rule,
      1.0e-9,
    )
    is None,
  )
}

///|
test "a wall standing apart runs on to the corner on its material side" {
  let along = line_from(0.0, 0.0, 1.0, 0.0)
  let strip = (h : Double, an, side : Double, short : Double, at_end : Bool) => {
    wall_to_corner(oblong(0.0, 0.0, 30.0, h), an, side, 30.0, short, at_end)
  }
  let gives = (s : Array[@values.Vec2]?, x0 : Double, x1 : Double, h : Double) => {
    s is Some(s) && alike(s, [v2(x0, 0.0), v2(x1, 0.0), v2(x1, h), v2(x0, h)])
  }
  assert_true(gives(strip(20.0, along, 1.0, 0.8, false), -0.8, 0.0, 20.0))
  assert_true(gives(strip(20.0, along, 1.0, 0.8, true), 30.0, 30.8, 20.0))
  assert_true(
    gives(
      strip(20.0, line_from(30.0, 0.0, -1.0, 0.0), -1.0, 0.8, true),
      0.0,
      -0.8,
      20.0,
    ),
  )
  assert_true(gives(strip(2.0, along, 1.0, 1.0, true), 30.0, 31.0, 2.0))
  assert_true(strip(20.0, along, -1.0, 0.8, false) is None)
  assert_true(strip(20.0, along, 1.0, 0.0, false) is None)
  assert_true(
    wall_to_corner({ segs: [], }, along, 1.0, 30.0, 0.8, false) is None,
  )
}

///|
test "a wall's end runs on from the slit's side facing it" {
  guard! inside_corner_slit(
      plate_with_hole(),
      v2(0.0, 0.0),
      v2(10.0, 0.0),
      v2(0.0, 10.0),
      gap=1.0,
      spread=0.0,
      depth=3.0,
    )
    is Some(s)
  let off = 0.5 / root_half
  for
    x in [
      (line_from(0.0, 0.0, 1.0, 0.0), -1.0, false, off, 1.0),
      (line_from(0.0, 0.0, 0.0, 1.0), 1.0, false, off, 1.0),
      (line_from(10.0, 0.0, -1.0, 0.0), 1.0, true, 10.0 - off, -1.0),
    ] {
    guard! slit_side_across(s, x.0, x.1, x.2) is Some((along, slant))
    assert_true((along - x.3).abs() < 1.0e-12 && (slant - x.4).abs() < 1.0e-12)
  }
}

///|
test "a wall gives up what lies toward the corner past the slit's side" {
  let wall = oblong(0.0, 0.0, 30.0, 20.0)
  let on = (p : @values.Vec2) => (p.x - p.y - 2.0).abs() < 1.0e-9
  let beyond = (p : @values.Vec2) => p.x - p.y < 2.0
  let near = line_from(0.0, 0.0, 1.0, 0.0)
  guard! wall_beyond_slit(wall, near, 1.0, 2.0, 1.0, false) is Some(q)
  assert_true(on(q[0]) && on(q[1]) && !on(q[2]) && beyond(q[2]) && beyond(q[3]))
  for p in [v2(0.0, 0.0), v2(0.0, 20.0), v2(1.0, 0.5)] {
    assert_true(quad(q).holds(p))
  }
  let far = line_from(30.0, 0.0, -1.0, 0.0)
  guard! wall_beyond_slit(wall, far, -1.0, 28.0, -1.0, true) is Some(q)
  assert_true(on(q[0]) && on(q[1]) && beyond(q[2]) && beyond(q[3]))
  assert_true(
    wall_beyond_slit({ segs: [], }, near, 1.0, 2.0, 1.0, false) is None,
  )
}
