// From the tests of `crates/feature-contact`, on bodies.

///|
extend @values.Plane with @geom.PlaneGeom::{normal}

///|
fn plate(
  outer : @values.Loop2,
  holes : Array[@values.Loop2],
  lo : Double,
  hi : Double,
) -> Array[@flats.Outline] raise {
  let made = @extrude.extrude_region(
    @values.plane_xy,
    { outer, holes, },
    lo,
    hi,
  )
  @flats.outlines(
    made.brep,
    100.0,
    s => {
      match s {
        Plane(origin~, u_axis~, v_axis~) =>
          Some(
            (
              origin,
              ({ origin, x: u_axis, y: v_axis, } : @values.Plane).normal(),
            ),
          )
        _ => None
      }
    },
    _ => None,
  )
}

///|
fn rect(x : Double, y : Double, w : Double, h : Double) -> @values.Loop2 {
  let v = @values.vec2
  @values.Loop2::polygon([v(x, y), v(x + w, y), v(x + w, y + h), v(x, y + h)])
}

///|
fn round(x : Double, y : Double, r : Double) -> @values.Loop2 {
  @values.Loop2::circle(@values.vec2(x, y), r)
}

///|
fn at(x : Double, y : Double, z : Double, turn~ : Double = 0.0) -> @joints.Mat {
  let (sin, cos) = (@det.sin(turn), @det.cos(turn))
  @joints.Mat::from_columns([
    [cos, sin, 0.0, 0.0],
    [-sin, cos, 0.0, 0.0],
    [0.0, 0.0, 1.0, 0.0],
    [x, y, z, 1.0],
  ]).unwrap()
}

///|
/// Whether the second, placed by `m`, overlaps the first, asked both ways round.
fn say(
  a : Array[@flats.Outline],
  b : Array[@flats.Outline],
  m : @joints.Mat,
) -> Bool raise {
  let still = @joints.Mat::identity()
  let one = @flats.Flats::of(a, still, b, m)
    .unwrap()
    .overlap(1.0e-6)
    .unwrap()
    .is_empty()
  let two = @flats.Flats::of(b, m, a, still)
    .unwrap()
    .overlap(1.0e-6)
    .unwrap()
    .is_empty()
  assert_true(one == two)
  !one
}

///|
test "a pin turns in a bore of its radius" {
  let bored = plate(
    rect(-20.0, -20.0, 40.0, 40.0),
    [round(0.0, 0.0, 5.0)],
    0.0,
    10.0,
  )
  for t in [(5.0, false), (5.01, true), (4.99, false)] {
    let pin = plate(round(0.0, 0.0, t.0), [], -5.0, 15.0)
    for k in 0..<36 {
      assert_true(
        say(bored, pin, at(0.0, 0.0, 0.0, turn=k.to_double() * 0.177)) == t.1,
      )
    }
  }
}

///|
test "plates edge to edge touch until pushed into each other" {
  let a = plate(rect(0.0, 0.0, 30.0, 20.0), [], 0.0, 5.0)
  let b = plate(rect(30.0, 0.0, 30.0, 20.0), [], 0.0, 5.0)
  for
    t in [
      (0.0, 0.0, false),
      (0.0, 7.0, false),
      (0.0, 20.0, false),
      (0.01, 0.0, false),
      (-0.01, 0.0, true),
      (-0.01, 7.0, true),
      (-0.01, 20.0, false),
    ] {
    assert_true(say(a, b, at(t.0, t.1, 0.0)) == t.2)
  }
  for
    t in [
      (5.0, false),
      (5.0 - 1.0e-9, false),
      (5.0 - 1.0e-5, false),
      (4.99, true),
      (-5.0, false),
      (-4.99, true),
    ] {
    assert_true(say(a, b, at(-20.0, 3.0, t.0)) == t.1)
  }
}

///|
test "tangent outlines touch" {
  let disc = plate(round(0.0, 0.0, 3.0), [], 0.0, 5.0)
  let edge = plate(rect(-20.0, -10.0, 40.0, 10.0), [], 0.0, 5.0)
  let other = plate(round(0.0, 0.0, 7.0), [], 0.0, 5.0)
  let hole = plate(
    rect(-20.0, -20.0, 40.0, 40.0),
    [round(0.0, 0.0, 8.0)],
    0.0,
    5.0,
  )
  for past in [-1.0e-3, 0.0, 1.0e-3] {
    let hit = past > 0.0
    assert_true(say(edge, disc, at(4.3, 3.0 - past, 0.0)) == hit)
    let out = 10.0 - past
    assert_true(say(other, disc, at(0.6 * out, 0.8 * out, 0.0)) == hit)
    let within = 5.0 + past
    assert_true(say(hole, disc, at(0.6 * within, 0.8 * within, 0.0)) == hit)
  }
}

///|
test "parts resting on each other have no gap" {
  let a = plate(rect(0.0, 0.0, 100.0, 100.0), [], 0.0, 10.0)
  let b = plate(rect(40.0, 40.0, 20.0, 20.0), [], 0.0, 10.0)
  let gap = (x : Double, z : Double) => {
    @flats.Flats::of(a, @joints.Mat::identity(), b, at(x, 0.0, z))
    .unwrap()
    .gap(@flats.Met::nothing())
  }
  for off in [-1.0e-9, -1.0e-13, 0.0, 1.0e-13, 1.0e-9] {
    assert_true(gap(0.0, 10.0 + off) <= 2.0e-9)
  }
  debug_inspect(
    [gap(0.0, 12.0), gap(63.0, 4.0), gap(63.0, 14.0)],
    content=(
      #|[2, 3, 5]
    ),
  )
}

///|
test "a part tilted out of the plane is not decided on outlines" {
  let a = plate(round(0.0, 0.0, 5.0), [], 0.0, 5.0)
  let tilted = @joints.Mat::from_columns([
    [1.0, 0.0, 0.0, 0.0],
    [0.0, @det.cos(0.1), @det.sin(0.1), 0.0],
    [0.0, -@det.sin(0.1), @det.cos(0.1), 0.0],
    [0.0, 0.0, 0.0, 1.0],
  ]).unwrap()
  assert_true(@flats.Flats::of(a, @joints.Mat::identity(), a, tilted) is None)
}
