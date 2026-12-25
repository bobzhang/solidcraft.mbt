// Rounds of a window's outer edges that run into its walls: the tests of the original's
// crates/engine/src/tests/window_round_saved.rs, on bodies made here.

///|
/// `window_round_removed`: what a round `r` of the outer top edge of a window takes when the
/// window's walls, carried on up, cut it off, over the window's `width`, which bends at `bend`.
fn window_round_removed(
  r : Double,
  bend : Double,
  width : (Double) -> Double,
) -> Double {
  let f = (t : Double) => {
    let x = t * t
    2.0 * t * (r - fmax(r * r - (r - x) * (r - x), 0.0).sqrt()) * width(x)
  }
  let simpson = (lo : Double, hi : Double) => {
    let n = 2000
    let h = (hi - lo) / n.to_double()
    let mut inner = 0.0
    for i in 1..<n {
      inner += (if i % 2 == 1 { 4.0 } else { 2.0 }) * f(lo + i.to_double() * h)
    }
    (f(lo) + f(hi) + inner) * h / 3.0
  }
  if bend >= r {
    return simpson(0.0, r.sqrt())
  }
  simpson(0.0, bend.sqrt()) + simpson(bend.sqrt(), r.sqrt())
}

///|
/// A wall `thick` by 60 by 60 with a window of this outline from `lo` to `hi` up.
fn wall_with_window(
  thick : Double,
  outline : Array[(Double, Double)],
  lo : Double,
  hi : Double,
) -> @brep.Brep raise {
  let wall = @primitives.make_box(v3(0.0, -30.0, 0.0), v3(thick, 60.0, 60.0)).brep
  let window = @extrude.extrude_region(
      { origin: v3(0.0, 0.0, 0.0), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 1.0, 0.0), },
      {
        outer: @values.Loop2::polygon(outline.map(p => v2(p.0, p.1))),
        holes: [],
      },
      lo,
      hi,
    ).brep
  less(wall, window)
}

///|
/// `a_window_s_top_and_bottom_rounded_in_one_fillet_match_a_fillet_each`.
test "a window's top and bottom rounded in one fillet or in two" {
  let width = (x : Double) => {
    2.0 * (if x <= 0.96 { 4.2 + 0.4 * x } else { 4.584 - 1.15 * (x - 0.96) })
  }
  let window = 14.0 * (width(0.48) * 0.96 + width(1.58) * 1.24)
  let want = 2.2 * 60.0 * 60.0 -
    window -
    2.0 * window_round_removed(1.9, 0.96, width)
  let body = wall_with_window(
    2.2,
    [
      (-1.0, -3.8),
      (0.96, -4.584),
      (2.7, -2.583),
      (2.7, 2.583),
      (0.96, 4.584),
      (-1.0, 3.8),
    ],
    15.0,
    29.0,
  )
  let top = v3(0.0, 0.0, 29.0)
  let bottom = v3(0.0, 0.0, 15.0)
  for
    fillets in [
      [[top, bottom]],
      [[bottom, top]],
      [[top], [bottom]],
      [[bottom], [top]],
    ] {
    let mut made = body
    for edges in fillets {
      made = fillet(made, EdgePicks::at(edges), 1.9).body
    }
    let got = measure(made).0
    guard close(got, want, 1.0e-9) else { fail("\{got}, want \{want}") }
  }
}

///|
/// The wall of `window-round-into-square-walls-refused-0.69.0.sc`, whose round of 2.8 that version
/// refused, at several radii: the inner corners of its window are filled.
test "a window round of any radius the wall has room for" {
  let width = (x : Double) => {
    2.0 * (if x <= 2.6 { 15.0 + 0.2 * x } else { 15.52 - 1.05 * (x - 2.6) })
  }
  let body = wall_with_window(
    3.0,
    [
      (0.0, -15.0),
      (2.6, -15.52),
      (3.0, -15.1),
      (3.0, 15.1),
      (2.6, 15.52),
      (0.0, 15.0),
    ],
    15.0,
    45.0,
  )
  let sharp = 3.0 * 60.0 * 60.0 - 30.0 * (2.6 * 30.52 + 0.4 * 30.62)
  assert_true(close(measure(body).0, sharp, 1.0e-9))
  let edge = EdgePicks::at([v3(0.0, 0.0, 45.0)])
  for r in [0.5, 2.0, 2.6, 2.8, 2.95] {
    let got = measure(fillet(body, edge, r).body).0
    let want = sharp - window_round_removed(r, 2.6, width)
    guard close(got, want, 1.0e-9) else { fail("\{r}: \{got}, want \{want}") }
  }
  // a chamfer takes its triangle over the same width: 2 deep, before the bend
  let flat = measure(chamfer(body, edge, 2.0).body).0
  let taken = 30.0 * 2.0 + 0.4 * 2.0 * 2.0 * 2.0 / 6.0
  guard close(flat, sharp - taken, 1.0e-9) else {
    fail("chamfer: \{sharp - flat}, want \{taken}")
  }
  // past the bend the original's chamfer has two more faces there: this is its f471008
  let made = chamfer(body, edge, 2.8).body
  measures("past the bend", made, 7932.9365333333335, 6450.628097526549, 1.0e-9)
  assert_eq(counted(made), (15, 37, 24))
  // none as wide as the wall is thick
  let made = Some(fillet(body, edge, 3.0)) catch { _ => None }
  assert_true(made is None)
}
