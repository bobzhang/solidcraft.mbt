// The extents a gusset measures its supports by. The original has no test of its own for them (its
// `gusset_tests.rs` is about chaining loops, which come in order here); the numbers are exact ones.

///|
fn reach(s : @values.Seg2, e : @values.Vec2) -> (Double, Double) raise {
  @frame.seg_extent(s, e)
}

///|
fn is_reach(got : (Double, Double), lo : Double, hi : Double) -> Unit raise {
  if !((got.0 - lo).abs() <= 2.0e-9 && (got.1 - hi).abs() <= 2.0e-9) {
    fail("\{got.0} to \{got.1}, not \{lo} to \{hi}")
  }
}

///|
test "seg_extent of every kind of piece" {
  let v = @values.vec2
  let x = v(1.0, 0.0)
  let y = v(0.0, 1.0)
  is_reach(reach(Line(a=v(3.0, 1.0), b=v(-2.0, 5.0)), x), -2.0, 3.0)
  // half a circle over its top
  let half : @values.Seg2 = Arc(
    center=v(1.0, 2.0),
    radius=10.0,
    start=0.0,
    sweep=@values.TAU / 2.0,
  )
  is_reach(reach(half, y), 2.0, 12.0)
  is_reach(reach(half, x), -9.0, 11.0)
  // back along it
  let back : @values.Seg2 = Arc(
    center=v(1.0, 2.0),
    radius=10.0,
    start=@values.TAU / 2.0,
    sweep=-@values.TAU / 2.0,
  )
  is_reach(reach(back, y), 2.0, 12.0)
  // a parabola's top is half its control height
  is_reach(reach(Bezier([v(0.0, 0.0), v(1.0, 8.0), v(2.0, 0.0)]), y), 0.0, 4.0)
  // half an ellipse 30 by 10 as conics: to √((30·0.6)² + (10·0.8)²) along (0.6, 0.8)
  let w = 0.5.sqrt()
  let quarters : Array[@values.Seg2] = [
    Conic(a=v(30.0, 0.0), apex=v(30.0, 10.0), b=v(0.0, 10.0), w~),
    Conic(a=v(0.0, 10.0), apex=v(-30.0, 10.0), b=v(-30.0, 0.0), w~),
  ]
  is_reach(reach(quarters[0], v(0.6, 0.8)), 8.0, 388.0.sqrt())
  is_reach(reach(quarters[1], v(0.6, 0.8)), -18.0, 8.0)
}
