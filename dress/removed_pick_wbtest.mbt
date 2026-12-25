// New in this port, not ported: a picked edge that a larger round takes away. The numbers are
// SolidCraft's own app's for the same designs.

///|
/// A box 39 x 38 x 17 with the uprights at (39, 0) and (0, 0) cut flat, `right` and `left` wide.
fn cut_box(right : Double, left : Double) -> @brep.Brep raise DressError {
  let flat = (x : Double, y : Double, w : Double) => {
    if w > 0.0 {
      let s = if x > 0.0 { -1.0 } else { 1.0 }
      if x > 0.0 {
        [v2(x + s * w, y), v2(x, y + w)]
      } else {
        [v2(x, y + w), v2(x + s * w, y)]
      }
    } else {
      [v2(x, y)]
    }
  }
  let points = [
    ..flat(0.0, 0.0, left),
    ..flat(39.0, 0.0, right),
    v2(39.0, 38.0),
    v2(0.0, 38.0),
  ]
  let segs : Array[@values.Seg2] = []
  for i, p in points {
    segs.push(Line(a=p, b=at(points, (i + 1) % points.length())))
  }
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  @extrude.extrude_region(flat_xy, region, 0.0, 17.0).brep catch {
    _ => raise Broken("cut_box")
  }
}

///|
fn blends_of(d : Dressed) -> Array[Int32] {
  let out = d.faces.filter_map(f => {
    if f is Blend(pick~, ..) {
      Some(pick)
    } else {
      None
    }
  })
  out.sort()
  out
}

///|
/// uj-1-r2-RF: the front's round runs over the short edge at its other end, which isn't picked.
test "a short edge that the larger round removes" {
  let picks = at_points([(38.5, 0.5, 0.0), (19.5, 0.0, 0.0)])
  let made = fillet(cut_box(1.0, 1.0), picks, 2.0)
  assert_eq(
    made.warning,
    "the edge at (38.5, 0.5, 0) was removed by the larger round, so it is not rounded",
  )
  measures("removed", made.body, 25144.5147513, 5526.50990742, 1.0e-9)
  assert_eq(counted(made.body), (9, 21, 14))
  assert_eq(blends_of(made), [1])
  // with the far edge too (uk-05-RFB is of a left cut 1.9 wide)
  let picks = at_points([(38.5, 0.5, 0.0), (19.5, 0.0, 0.0), (19.5, 38.0, 0.0)])
  let made = fillet(cut_box(1.0, 1.9), picks, 2.0)
  measures("removed two", made.body, 25089.6030406, 5480.49062876, 1.0e-9)
  assert_eq(counted(made.body), (10, 24, 16))
  assert_eq(blends_of(made), [1, 2])
}

///|
/// ui-1-r2 and uj-2p1-r2: nothing else runs over, or it isn't reached whole.
test "a short edge that stays beside a larger round" {
  let picks = at_points([(38.5, 0.5, 0.0), (19.5, 0.0, 0.0)])
  let made = fillet(cut_box(1.0, 0.0), picks, 2.0)
  assert_eq(made.warning, "")
  assert_eq(blends_of(made), [0, 1])
  measures("beside", made.body, 25151.6007545, 5535.18438835, 1.0e-9)
  assert_eq(counted(made.body), (9, 20, 13))
  let picks = at_points([(37.95, 1.05, 0.0), (19.5, 0.0, 0.0)])
  let made = fillet(cut_box(2.1, 2.1), picks, 2.0)
  assert_eq(made.warning, "")
  assert_eq(blends_of(made), [0, 1])
  measures("past", made.body, 25086.1588082, 5496.83676255, 1.0e-9)
  assert_eq(counted(made.body), (10, 23, 15))
}
