// From the tests of `crates/feature-contact`, on bodies.

///|
extend @values.Plane with @geom.PlaneGeom::{normal}

///|
fn plate(
  outer : @values.Loop2,
  holes : Array[@values.Loop2],
  lo : Double,
  hi : Double,
  on~ : @values.Plane = @values.plane_xy,
) -> Array[@flats.Outline] raise {
  let made = @extrude.extrude_region(on, { outer, holes, }, lo, hi)
  @flats.outlines(
    made.brep,
    100.0,
    @geom.Aabb3::from_iter(made.brep.vertices.iter().map(v => v.point)),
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
    (edge, part) => {
      match edge.curve {
        Line(start~, end~) => Some(start + (end - start).scale(part))
        // Every circle here is a whole one.
        Circle(frame~, radius~) => {
          let turn = 6.283185307179586 * part
          Some(
            frame.origin +
            frame.x_axis.scale(radius * @det.cos(turn)) +
            frame.y_axis.scale(radius * @det.sin(turn)),
          )
        }
        _ => None
      }
    },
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
    .gap(@flats.Met::nothing(), false)
    .unwrap()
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

///|
/// A plate 40 x 30 x 10 with a hole of radius 2 across it along y, its axis at x = 20, z = 5.
fn cross_drilled() -> Array[@flats.Outline] raise {
  plate(rect(0.0, 0.0, 40.0, 10.0), [round(20.0, 5.0, 2.0)], -30.0, 0.0, on={
    origin: @values.vec3(0.0, 0.0, 0.0),
    x: @values.vec3(1.0, 0.0, 0.0),
    y: @values.vec3(0.0, 0.0, 1.0),
  })
}

///|
/// What outlines make of two parts where the second is moved: whether they overlap, the same both
/// ways round. None: undecided.
fn decide(
  a : Array[@flats.Outline],
  b : Array[@flats.Outline],
  m : @joints.Mat,
) -> Bool? raise {
  let still = @joints.Mat::identity()
  let one = @flats.Flats::of(a, still, b, m).unwrap().overlap(1.0e-6)
  let two = @flats.Flats::of(b, m, a, still).unwrap().overlap(1.0e-6)
  let said = one.map(met => !met.is_empty())
  assert_eq(said, two.map(met => !met.is_empty()))
  said
}

///|
test "a part against a hole across: clear of it, in it as far as it is wide, or in the material" {
  let drilled = cross_drilled()
  // Along the hole, across the plate and along it.
  assert_eq(drilled.length(), 3)
  let pin = plate(round(0.0, 0.0, 0.9), [], -1.0, 1.0)
  let at = (x : Double, z : Double) => decide(drilled, pin, at(x, 15.0, z))
  debug_inspect(
    [
      // Above, below and beside the plate, and in its material away from the hole.
      at(20.0, 15.0),
      at(20.0, -1.5),
      at(45.0, 5.0),
      at(25.5, 5.0),
      at(5.0, 8.0),
      // In the hole, and beside it as wide as it is at the pin's caps, 1 from the axis.
      at(20.0, 5.0),
      at(20.82, 5.0),
      at(20.84, 5.0),
      // Over the hole.
      at(20.0, 8.0),
    ],
    content=(
      #|[
      #|  Some(false),
      #|  Some(false),
      #|  Some(false),
      #|  Some(true),
      #|  Some(true),
      #|  Some(false),
      #|  Some(false),
      #|  Some(true),
      #|  Some(true),
      #|]
    ),
  )
}

///|
test "how far a part is from a hole across, for moves that keep its levels and others" {
  let drilled = cross_drilled()
  let pin = plate(round(0.0, 0.0, 0.9), [], -1.0, 1.0)
  let pair = (x : Double, y : Double, z : Double) => {
    @flats.Flats::of(drilled, @joints.Mat::identity(), pin, at(x, y, z)).unwrap()
  }
  let none = @flats.Met::nothing()
  for kept in [true, false] {
    let gap = (x : Double, z : Double) => pair(x, 15.0, z).gap(none, kept)
    assert_true((gap(50.0, 5.0).unwrap() - 9.1).abs() < 1.0e-9)
    assert_true((gap(20.0, 12.0).unwrap() - 1.0).abs() < 1.0e-9)
    if kept {
      assert_true((gap(20.0, 5.0).unwrap() - (3.0.sqrt() - 0.9)).abs() < 1.0e-9)
    } else {
      assert_true(gap(20.0, 5.0) is None)
    }
  }
  let here = pair(20.0, 15.0, 5.0)
  let along = pair(20.0, 15.1, 5.0)
  let up = pair(20.0, 15.0, 5.1)
  assert_true(here.is_narrowed())
  assert_true(here.keeps_levels(along))
  assert_true(!here.keeps_levels(up))
  assert_true(here.apart_until(along, none, 0.1))
  assert_true(!here.apart_until(up, none, 0.1))
  assert_true(
    pair(20.0, 15.0, 12.0).apart_until(pair(25.0, 15.0, 12.0), none, 5.0),
  )
}

///|
test "a pin goes into a hole across an edge as far as the hole is wide at its caps" {
  // A block 16 high from y = 65 to 85, holes of radius 2 and 7 through its edge at z = 8.
  let block = plate(
    rect(0.0, 0.0, 80.0, 16.0),
    [round(25.0, 8.0, 2.0), round(55.0, 8.0, 7.0)],
    -85.0,
    -65.0,
    on={
      origin: @values.vec3(0.0, 0.0, 0.0),
      x: @values.vec3(1.0, 0.0, 0.0),
      y: @values.vec3(0.0, 0.0, 1.0),
    },
  )
  let pin = plate(round(0.0, 0.0, 5.0), [], 5.5, 10.5)
  let rim = 55.0 - 42.75.sqrt()
  let rows : Array[(Double, Double, Double?)] = [
    (48.0, 59.9, Some(0.1)),
    (25.0, 59.9, Some(0.1)),
    (25.0, 60.2, None),
    (53.4, 62.0, Some(@det.hypot(53.4 - rim, 3.0) - 5.0)),
    (52.0, 62.0, None),
    (55.0, 75.0, Some(42.75.sqrt() - 5.0)),
  ]
  for row in rows {
    let (x, y, want) = row
    let m = at(x, y, 0.0)
    assert_eq(decide(block, pin, m), Some(want is None))
    guard want is Some(want) else { continue }
    let still = @joints.Mat::identity()
    for
      two in [
        @flats.Flats::of(block, still, pin, m),
        @flats.Flats::of(pin, m, block, still),
      ] {
      let gap = two.unwrap().gap(@flats.Met::nothing(), true).unwrap()
      assert_true((gap - want).abs() < 1.0e-9)
    }
  }
}
