// The areas and corners follow from the shapes; the original has no test of `offset_loop` on its own
// for a weld gap (its frame tests measure the gap on whole frames).

///|
fn area_of(outline : @values.Loop2) -> Double {
  @profile.Loop2Geom::signed_area(outline)
}

///|
fn as_reckoned(a : Double, b : Double) -> Unit raise {
  if !((a - b).abs() < 1.0e-9) {
    fail("\{a} isn't \{b}")
  }
}

///|
test "a square grows by the gap with sharp corners" {
  let square = @values.Loop2::polygon([
    @values.vec2(0.0, 0.0),
    @values.vec2(40.0, 0.0),
    @values.vec2(40.0, 40.0),
    @values.vec2(0.0, 40.0),
  ])
  as_reckoned(area_of(@frame.offset_loop(square, 2.0)), 44.0 * 44.0)
}

///|
test "a rounded tube's outline grows round its corners' centres" {
  let square = [
    @values.vec2(0.0, 0.0),
    @values.vec2(40.0, 0.0),
    @values.vec2(40.0, 40.0),
    @values.vec2(0.0, 40.0),
  ]
  let grown = @frame.offset_loop(
    @frame.rounded_polygon(square, [6.0, 6.0, 6.0, 6.0]),
    2.0,
  )
  as_reckoned(area_of(grown), 44.0 * 44.0 - (4.0 - 3.141592653589793) * 64.0)
}

///|
test "a circle grows by the gap" {
  let circle : @values.Loop2 = {
    segs: [
      Arc(
        center=@values.vec2(3.0, 4.0),
        radius=10.0,
        start=0.0,
        sweep=2.0 * 3.141592653589793,
      ),
    ],
  }
  as_reckoned(
    area_of(@frame.offset_loop(circle, 1.5)),
    3.141592653589793 * 132.25,
  )
}

///|
test "an angle grows into its inside corner, and an inside round that would vanish is refused" {
  let angle = [
    @values.vec2(0.0, 0.0),
    @values.vec2(50.0, 0.0),
    @values.vec2(50.0, 5.0),
    @values.vec2(5.0, 5.0),
    @values.vec2(5.0, 50.0),
    @values.vec2(0.0, 50.0),
  ]
  // 54 x 54 less the 45 x 45 its legs leave open once each grew by 2 to 9 thick.
  as_reckoned(
    area_of(@frame.offset_loop(@values.Loop2::polygon(angle), 2.0)),
    54.0 * 54.0 - 45.0 * 45.0,
  )
  let filleted = @frame.rounded_polygon(angle, [0.0, 0.0, 0.0, 1.5, 0.0, 0.0])
  let refused = try @frame.offset_loop(filleted, 2.0) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
  // Its fillet squared first, it grows to the same outline.
  as_reckoned(
    area_of(@frame.offset_loop(@frame.sharpened(filleted, 2.0), 2.0)),
    54.0 * 54.0 - 45.0 * 45.0,
  )
}

///|
test "a side the offset swallows goes" {
  // A square notch 3 wide in a plate's top closes when the plate grows by 2.
  let notched = @values.Loop2::polygon([
    @values.vec2(0.0, 0.0),
    @values.vec2(40.0, 0.0),
    @values.vec2(40.0, 20.0),
    @values.vec2(22.0, 20.0),
    @values.vec2(20.5, 15.0),
    @values.vec2(19.0, 20.0),
    @values.vec2(0.0, 20.0),
  ])
  let grown = @frame.offset_loop(notched, 0.5)
  assert_eq(grown.segs.length(), 7)
  assert_true(area_of(grown) > area_of(notched))
}
