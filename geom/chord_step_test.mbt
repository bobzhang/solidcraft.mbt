// The tests of `chord_step.rs`.

///|
fn line_path(d : Double) -> @values.Vec3? {
  Some(@values.vec3(d, 0.0, 0.0))
}

///|
fn x_way(_ : Double) -> @values.Vec3? {
  Some(@values.vec3_x)
}

///|
/// A circle of radius `r` about the origin in the XY plane, from (r, 0, 0)
/// anticlockwise.
fn circle_path(r : Double) -> (Double) -> @values.Vec3? {
  d => Some(@values.vec3(r * @det.cos(d / r), r * @det.sin(d / r), 0.0))
}

///|
fn circle_tangent(r : Double) -> (Double) -> @values.Vec3? {
  d => Some(@values.vec3(-@det.sin(d / r), @det.cos(d / r), 0.0))
}

///|
/// The error `chord_copies` raises along +z, or `None`.
fn chord_refused(
  point : (Double) -> @values.Vec3?,
  tangent : (Double) -> @values.Vec3?,
  step : Double,
  n : Int32,
  end : Double?,
) -> @geom.ChordStepError? {
  try
    @geom.chord_copies(point, tangent, @values.vec3_z, true, 0.0, step, n, end)
  catch {
    e => Some(e)
  } noraise {
    _ => None
  }
}

///|
test "straight run spaces copies by the step" {
  let copies = @geom.chord_copies(
    line_path,
    x_way,
    @values.vec3_z,
    true,
    2.0,
    5.0,
    4,
    None,
  )
  assert_eq(copies.length(), 3)
  for i, c in copies {
    let k = (i + 1).to_double()
    assert_true((c.station - (2.0 + 5.0 * k)).abs() < 1.0e-9)
    assert_true((c.offset.x - 5.0 * k).abs() < 1.0e-9)
    assert_true(c.offset.y.abs() < 1.0e-12)
    assert_true(c.turn.abs() < 1.0e-9)
  }
}

///|
/// Each chord of 6 on a circle of radius 10 spans 2 asin(0.3) of turn.
test "a bend takes twice the half angle arc per copy" {
  let (r, step) = (10.0, 6.0)
  let half = @det.asin(step / (2.0 * r))
  let copies = @geom.chord_copies(
    circle_path(r),
    circle_tangent(r),
    @values.vec3_z,
    true,
    0.0,
    step,
    4,
    None,
  )
  assert_eq(copies.length(), 3)
  for i, c in copies {
    let k = (i + 1).to_double()
    assert_true((c.station - 2.0 * r * half * k).abs() < 1.0e-9)
    // The copy's start is the chord `step` from the previous one's.
    let p = @values.vec3(r, 0.0, 0.0) + c.offset
    let q = circle_path(r)(2.0 * r * half * (k - 1.0)).unwrap()
    assert_true((p.distance(q) - step).abs() < 1.0e-9)
    // Every copy turns by one chord's angle more than the one before.
    assert_true((c.turn - 2.0 * half * k).abs() < 1.0e-9)
  }
}

///|
test "copies without orient are only moved" {
  let copies = @geom.chord_copies(
    circle_path(10.0),
    circle_tangent(10.0),
    @values.vec3_z,
    false,
    0.0,
    6.0,
    3,
    None,
  )
  assert_true(copies.all(c => c.turn == 0.0))
}

///|
test "an open path refuses copies past its end" {
  let stops = d => Some(@values.vec3(@geom.cmin(d, 12.0), 0.0, 0.0))
  assert_eq(chord_refused(stops, x_way, 5.0, 4, Some(12.0)), Some(PastEnd))
  // Three copies fit: starts 0, 5, 10.
  let copies = @geom.chord_copies(
    stops,
    x_way,
    @values.vec3_z,
    true,
    0.0,
    5.0,
    3,
    Some(12.0),
  )
  assert_eq(copies.length(), 2)
}

///|
/// (0,0) to (8,0) to (8,8) to (4,8), 20 long: the point 14 along, (8,6), is 10 from the
/// start, though the points 10 and 20 along are both nearer than 10.
test "a point within reach between two whole steps is found" {
  let v = @values.vec3
  let corners = [
    v(0.0, 0.0, 0.0),
    v(8.0, 0.0, 0.0),
    v(8.0, 8.0, 0.0),
    v(4.0, 8.0, 0.0),
  ]
  let path = (d : Double) => {
    let mut left = d.clamp(min=0.0, max=20.0)
    for i in 1..<corners.length() {
      let a = corners[i - 1]
      let b = corners[i]
      let len = b.distance(a)
      if left <= len {
        return Some(a + (b - a).scale(left / len))
      }
      left -= len
    }
    Some(corners[3])
  }
  let s = @geom.next_station(path, 0.0, 10.0, Some(20.0))
  assert_true((s - 14.0).abs() < 1.0e-9, msg="\{s}")
}

///|
/// No two points of a circle of radius 2 are 5 apart.
test "a step wider than the bend is too tight" {
  assert_eq(
    chord_refused(circle_path(2.0), circle_tangent(2.0), 5.0, 2, None),
    Some(TooTight),
  )
}

///|
test "hostile input is refused, not a panic" {
  let not_finite = _ => Some(@values.vec3(nan, 0.0, 0.0))
  assert_eq(chord_refused(not_finite, x_way, 5.0, 3, None), Some(Invalid))
  assert_eq(chord_refused(line_path, x_way, nan, 3, None), Some(Invalid))
  assert_eq(chord_refused(line_path, x_way, -1.0, 3, None), Some(Invalid))
  assert_eq(chord_refused(_ => None, x_way, 5.0, 3, None), Some(Invalid))
  for n in [0, -5] {
    assert_eq(
      @geom.chord_copies(
        line_path,
        x_way,
        @values.vec3_z,
        true,
        0.0,
        5.0,
        n,
        None,
      ),
      [],
    )
  }
}
