// New in this port, not ported: shells of lofts (swept_shell.mbt), whose walls run the other way
// round, may be flat among curved ones, and may lose their corners on the way. The volumes and
// areas are those the original's app shows for the same designs.

///|
const HALF_TURN : Double = 3.141592653589793

///|
/// A section at the height `z`.
fn section(z : Double, segs : Array[@values.Seg2]) -> @loft.Profile {
  @loft.Profile::new(
    {
      origin: @values.vec3(0.0, 0.0, z),
      x: @values.vec3(1.0, 0.0, 0.0),
      y: @values.vec3(0.0, 1.0, 0.0),
    },
    { outer: { segs, }, holes: [], },
  )
}

///|
/// A square about the origin with a corner at (x, y).
fn square(x : Double, y : Double) -> Array[@values.Seg2] {
  let at = @values.vec2
  let corners = [at(x, y), at(-y, x), at(-x, -y), at(y, -x)]
  Array::makei(4, k => Line(a=corners[k], b=corners[(k + 1) % 4]))
}

///|
fn round(r : Double, x : Double) -> Array[@values.Seg2] {
  [Arc(center=@values.vec2(x, 0.0), radius=r, start=0.0, sweep=2.0 * HALF_TURN)]
}

///|
/// A rectangle with rounded corners.
fn rounded(l : Double, w : Double, r : Double) -> Array[@values.Seg2] {
  let at = @values.vec2
  let (x, y) = (0.5 * l - r, 0.5 * w - r)
  let quarter = 0.5 * HALF_TURN
  let arc = (x, y, k) => {
    (
      Arc(center=at(x, y), radius=r, start=k * quarter, sweep=quarter) :
      @values.Seg2)
  }
  [
    arc(x, -y, -1.0),
    Line(a=at(x + r, -y), b=at(x + r, y)),
    arc(x, y, 0.0),
    Line(a=at(x, y + r), b=at(-x, y + r)),
    arc(-x, y, 1.0),
    Line(a=at(-x - r, y), b=at(-x - r, -y)),
    arc(-x, -y, 2.0),
    Line(a=at(-x, -y - r), b=at(x, -y - r)),
  ]
}

///|
fn shell_is(
  sections : Array[@loft.Profile],
  t : Double,
  open : Array[@values.Vec3],
  volume : Double,
  area : Double,
  faces : Int32,
) -> Unit raise {
  let body = @loft.loft(sections, measured=true).brep
  let made = @dress.shell(body, @dress.FacePicks::at(open), t).body
  let (v, a) = @dress.measure(made)
  assert_eq(@counts.merged(made).faces, faces)
  guard (v - volume).abs() < 1.0e-6 * volume && (a - area).abs() < 1.0e-6 * area else {
    fail("\{v} and \{a}, want \{volume} and \{area}")
  }
}

///|
test "a loft between squares that turn, opened at its end" {
  shell_is(
    [section(0.0, square(6.0, 6.0)), section(15.0, square(1.83, 6.83))],
    0.5,
    [@values.vec3(0.2, 0.3, 15.0)],
    369.524695649,
    1498.45603406,
    11,
  )
}

///|
test "a loft with flat walls between round ones, opened at its start" {
  shell_is(
    [
      section(0.0, rounded(14.0, 10.0, 1.5)),
      section(14.0, rounded(12.0, 7.0, 1.1)),
    ],
    0.6,
    [@values.vec3(0.2, 0.3, 0.0)],
    366.037908684,
    1247.39368721,
    19,
  )
}

///|
test "a loft from a square to a circle, closed" {
  shell_is(
    [section(0.0, square(6.0, 6.0)), section(14.0, round(7.0, 0.0))],
    0.4,
    [],
    350.825788499,
    1755.31521065,
    12,
  )
}

///|
test "a loft through three circles, opened at its end" {
  shell_is(
    [
      section(0.0, round(6.0, 0.0)),
      section(6.5, round(7.25, 0.0)),
      section(13.0, round(4.0, 2.0)),
    ],
    0.4,
    [@values.vec3(0.2, 0.3, 13.0)],
    262.45777185,
    1325.59980091,
    5,
  )
}
