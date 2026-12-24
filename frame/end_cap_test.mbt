// The end cap tests of `crates/doc/src/frame_tests.rs` whose subject is the outline alone.

///|
fn cap_close(got : Double, want : Double, what : String) -> Unit raise {
  if !((got - want).abs() <= 1.0e-9 * (1.0 + want.abs())) {
    fail("\{what}: \{got} is not \{want}")
  }
}

///|
fn outer_of(
  kind : String,
  sizes : Array[(String, Double)],
) -> @values.Loop2 raise {
  let fields : Map[String, Double] = Map([])
  for one in sizes {
    fields[one.0] = one.1
  }
  @frame.Profile::of(kind, fields).region().outer
}

///|
fn no_cap(run : () -> @values.Loop2 raise) -> Bool {
  try run() catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
fn cap_area(outline : @values.Loop2) -> Double {
  @profile.Loop2Geom::signed_area(outline)
}

///|
const CAP_PI : Double = 3.141592653589793

///|
test "end_cap_outlines_inset_and_chamfer_exactly" {
  let inset = @frame.cap_inset
  let chamfered = @frame.cap_chamfered
  // A 40 square with corners of radius 6, in by 3: a 34 square with corners of radius 3.
  let tube = outer_of("rect_tube", [
    ("width", 40.0),
    ("height", 40.0),
    ("wall", 3.0),
    ("outer_radius", 6.0),
  ])
  let lp = inset(tube, 3.0)
  cap_close(cap_area(lp), 34.0 * 34.0 - (4.0 - CAP_PI) * 9.0, "rounded inset")
  // In by 8, past the rounding: a sharp 24 square.
  cap_close(cap_area(inset(tube, 8.0)), 24.0 * 24.0, "sharp inset")
  // Chamfers at least the rounding cut it away; shorter ones are refused.
  cap_close(cap_area(chamfered(lp, 3.0)), 34.0 * 34.0 - 4.0 * 4.5, "chamfer")
  assert_true(no_cap(() => chamfered(lp, 2.0)))
  assert_true(no_cap(() => chamfered(lp, 17.0)))
  let round = outer_of("round_tube", [("diameter", 40.0), ("wall", 3.0)])
  cap_close(cap_area(inset(round, 2.0)), CAP_PI * 324.0, "round inset")
  assert_true(no_cap(() => inset(round, 20.0)))
  assert_true(no_cap(() => chamfered(inset(round, 2.0), 1.0)))
  // A 40 x 40 x 4 angle in by 1: an L 38 long each way and 2 thick, 38 * 2 + 36 * 2.
  let angle = outer_of("angle", [
    ("width", 40.0),
    ("height", 40.0),
    ("thickness", 4.0),
    ("root_radius", 0.0),
    ("toe_radius", 0.0),
  ])
  let l = inset(angle, 1.0)
  cap_close(cap_area(l), 148.0, "angle inset")
  // Five outside corners lose 0.5 * 0.5 / 2 each; the inside corner stays. A chamfer of 1 eats
  // the 2 mm toes whole.
  cap_close(cap_area(chamfered(l, 0.5)), 148.0 - 5.0 * 0.125, "angle chamfer")
  assert_true(no_cap(() => chamfered(l, 1.0)))
  // Half the leg thickness or more leaves no plate.
  assert_true(no_cap(() => inset(angle, 2.0)))
  assert_true(no_cap(() => inset(angle, 2.5)))
  // A root rounding of 3 grows to 4 and keeps its fillet: 16 - 4 pi more than the sharp L.
  let rooted = outer_of("angle", [
    ("width", 40.0),
    ("height", 40.0),
    ("thickness", 4.0),
    ("root_radius", 3.0),
    ("toe_radius", 0.0),
  ])
  cap_close(
    cap_area(inset(rooted, 1.0)),
    148.0 + 16.0 - 4.0 * CAP_PI,
    "rooted angle inset",
  )
  // A 100 x 50 I-beam (web 4.5, flanges 7) in by 1: flanges 48 x 5, a web 2.5 x 88.
  let beam = outer_of("i_beam", [
    ("height", 100.0),
    ("width", 50.0),
    ("web", 4.5),
    ("flange", 7.0),
    ("root_radius", 0.0),
  ])
  cap_close(
    cap_area(inset(beam, 1.0)),
    2.0 * 48.0 * 5.0 + 2.5 * 88.0,
    "beam inset",
  )
  assert_true(no_cap(() => inset(beam, 2.3)))
  let channel = outer_of("channel", [
    ("height", 100.0),
    ("width", 50.0),
    ("web", 6.0),
    ("flange", 8.0),
    ("root_radius", 5.0),
    ("toe_radius", 2.0),
  ])
  let c = inset(channel, 1.5)
  // 3 + 3 is more than the 5 mm flange tip
  assert_true(no_cap(() => chamfered(c, 3.0)))
  let cut = cap_area(chamfered(c, 2.0))
  assert_true(cut < cap_area(c) && cut > cap_area(c) - 30.0)
  for d in [@double.not_a_number, @double.infinity, -1.0, 1.0e300] {
    no_cap(() => chamfered(inset(tube, d), d)) |> ignore
  }
}

///|
test "end_caps_close_open_sections_with_the_outside_of_the_profile" {
  let outline = @frame.cap_outline
  // Closed sections keep their own outline: the rounded tube, the round tube.
  let tube = outer_of("rect_tube", [
    ("width", 40.0),
    ("height", 30.0),
    ("wall", 3.0),
    ("outer_radius", 6.0),
  ])
  cap_close(cap_area(outline(tube)), cap_area(tube), "rect tube")
  let round = outer_of("round_tube", [("diameter", 40.0), ("wall", 3.0)])
  cap_close(cap_area(outline(round)), cap_area(round), "round tube")
  // Open sections (an L, a C, an I) get the rectangle round them.
  for
    one in [
      (
        outer_of("angle", [
          ("width", 40.0),
          ("height", 30.0),
          ("thickness", 4.0),
          ("root_radius", 3.0),
          ("toe_radius", 1.0),
        ]),
        40.0 * 30.0,
      ),
      (
        outer_of("channel", [
          ("height", 100.0),
          ("width", 50.0),
          ("web", 6.0),
          ("flange", 8.0),
          ("root_radius", 5.0),
          ("toe_radius", 2.0),
        ]),
        100.0 * 50.0,
      ),
      (
        outer_of("i_beam", [
          ("height", 100.0),
          ("width", 50.0),
          ("web", 4.5),
          ("flange", 7.0),
          ("root_radius", 4.5),
        ]),
        100.0 * 50.0,
      ),
    ] {
    cap_close(cap_area(outline(one.0)), one.1, "open section")
  }
  // The outside of the profile, rounds and chamfers included: a 40 x 40 extrusion with r 3
  // corners but a 2 x 2 chamfer at the bottom left, and a 6 wide, 5 deep slot in each side,
  // gets the rounded, chamfered square with the slots closed: 1600 - 3 r² (1 - π/4) - 2.
  let (h, r, w, dp) = (20.0, 3.0, 3.0, 5.0)
  let line = (ax : Double, ay : Double, bx : Double, by : Double) => {
    let s : @values.Seg2 = Line(a=@values.vec2(ax, ay), b=@values.vec2(bx, by))
    s
  }
  let turn = (x : Double, y : Double, start : Double) => {
    let s : @values.Seg2 = Arc(
      center=@values.vec2(x, y),
      radius=r,
      start~,
      sweep=CAP_PI / 2.0,
    )
    s
  }
  let segs = [
    line(-h + 2.0, -h, -w, -h),
    line(-w, -h, -w, -h + dp),
    line(-w, -h + dp, w, -h + dp),
    line(w, -h + dp, w, -h),
    line(w, -h, h - r, -h),
    turn(h - r, -h + r, -CAP_PI / 2.0),
    line(h, -h + r, h, -w),
    line(h, -w, h - dp, -w),
    line(h - dp, -w, h - dp, w),
    line(h - dp, w, h, w),
    line(h, w, h, h - r),
    turn(h - r, h - r, 0.0),
    line(h - r, h, w, h),
    line(w, h, w, h - dp),
    line(w, h - dp, -w, h - dp),
    line(-w, h - dp, -w, h),
    line(-w, h, -h + r, h),
    turn(-h + r, h - r, CAP_PI / 2.0),
    line(-h, h - r, -h, w),
    line(-h, w, -h + dp, w),
    line(-h + dp, w, -h + dp, -w),
    line(-h + dp, -w, -h, -w),
    line(-h, -w, -h, -h + 2.0),
    line(-h, -h + 2.0, -h + 2.0, -h),
  ]
  let cap = outline({ segs, })
  cap_close(
    cap_area(cap),
    1600.0 - 3.0 * r * r * (1.0 - CAP_PI / 4.0) - 2.0,
    "slotted extrusion",
  )
  // its three rounds are kept
  assert_eq(cap.segs.filter(s => s is Arc(_)).length(), 3)
}
