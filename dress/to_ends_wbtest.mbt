// The first test is ported from solidcore-ops/tests/blend_chamfer_corner.rs
// (`a_chamfer_running_into_two_earlier_ones_takes_what_lies_beyond_it` and
// `a_chamfer_is_not_cut_as_its_half_space_under_a_post_or_past_a_groove_or_a_step`); the others
// are new in this port, with the numbers of SolidCraft's app for the same designs.

///|
/// The tests' `block_with`: a block with two chamfers of 0.8 that meet at one end of an edge.
fn two_bevels(block : @brep.Brep) -> @brep.Brep raise Error {
  let b = chamfer(block, at_points([(0.0, 0.0, 5.0)]), 0.8).body
  chamfer(b, at_points([(0.0, 5.0, 10.0)]), 0.8).body
}

///|
fn a_box(
  corner : (Double, Double, Double),
  size : (Double, Double, Double),
) -> @brep.Brep raise Error {
  let (x, y, z) = corner
  let (a, b, c) = size
  @primitives.make_box(v3(x, y, z), v3(a, b, c)).brep
}

///|
test "a chamfer running into two earlier ones takes what lies beyond it" {
  let long = at_points([(5.0, 0.0, 10.0)])
  let plain = two_bevels(a_box((0.0, 0.0, 0.0), (20.0, 10.0, 10.0)))
  let (whole, _) = measure(plain)
  let made = chamfer(plain, long, 2.0).body
  let (v, _) = measure(made)
  let taken = 40.0 - 4.0 * (0.64 - 0.576 + 0.512 / 3.0)
  assert_true((whole - v - taken).abs() < 1.0e-9)
  // a step, a groove and a post shallower than the chamfer
  let block = a_box((0.0, 0.0, 0.0), (20.0, 10.0, 10.0))
  let step = less(block, a_box((14.0, -1.0, 9.5), (10.0, 12.0, 2.0)))
  let groove = less(block, a_box((12.0, -1.0, 8.5), (2.0, 12.0, 3.0)))
  let post = combined(block, a_box((10.0, 0.4, 9.0), (0.3, 0.3, 6.0)), Union).0
  for row in [(step, "0.5"), (groove, "1.5"), (post, "0.4")] {
    let (b, most) = row
    let b = two_bevels(b)
    assert_eq(
      why_not(() => chamfer(b, long, 2.0)),
      "the chamfer is larger than the faces beside its edges allow; the largest distance that fits is \{most} mm",
    )
  }
  let stepped = two_bevels(step)
  assert_eq(
    why_not(() => fillet(stepped, long, 2.0)),
    "the fillet is larger than the faces beside its edges allow",
  )
}

///|
test "a blend that ends at a slot stops in its wall's plane" {
  let slotted = less(
    a_box((0.0, 0.0, 0.0), (30.0, 10.0, 10.0)),
    a_box((20.0, -1.0, 9.5), (3.0, 12.0, 2.0)),
  )
  let long = at_points([(5.0, 0.0, 10.0)])
  let flat = chamfer(slotted, long, 2.0).body
  measures("chamfer", flat, 2945.0, 1381.8185424949238, 1.0e-9)
  assert_eq(flat.faces.length(), 12)
  let round = fillet(slotted, long, 2.0).body
  measures("round", round, 2967.831853071796, 1388.738476579751, 1.0e-9)
  let bevelled = two_bevels(slotted)
  measures(
    "chamfer past two bevels",
    chamfer(bevelled, long, 0.45).body,
    2976.8190729166668,
    1391.4882809353592,
    1.0e-9,
  )
  measures(
    "round past two bevels",
    fillet(bevelled, long, 0.45).body,
    2977.934532396638,
    1392.9407944218062,
    1.0e-9,
  )
}

///|
/// The block of curvature-rounds-drafted-0.69.0 with its sharper wall.
fn drafted_wall() -> @brep.Brep raise Error {
  let y = -20.0 * (2.0.sqrt() - 1.0)
  let outline = @values.Loop2::polygon([
    v2(40.0, y),
    v2(60.0, 0.0),
    v2(80.0, y),
    v2(80.0, 30.0),
    v2(40.0, 30.0),
  ])
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 1.0, 0.0),
  }
  let lean = -@det.tan(5.0 * 3.141592653589793 / 180.0)
  guard @extrude.extrude_tapered(
      plane,
      { outer: outline, holes: [], },
      0.0,
      20.0,
      lean,
    )
    is Some(wall) else {
    fail("no wall")
  }
  let block = a_box((40.0, -30.0, -10.0), (40.0, 60.0, 10.0))
  combined(block, wall.brep, Union).0
}

///|
test "rounds at the foot of a drafted wall end on its leaning end" {
  let b = drafted_wall()
  measures("bare", b, 48609.9105765834, 9582.9348367852, 1.0e-9)
  let y = -10.0 * (2.0.sqrt() - 1.0)
  let feet = at_points([(50.0, y, 0.0), (70.0, y, 0.0)])
  let one = fillet(b, feet, 1.0).body
  measures("1", one, 48617.4618839878, 9568.1851600917, 1.0e-8)
  assert_eq(one.faces.length(), 14)
  measures(
    "2",
    fillet(b, feet, 2.0).body,
    48640.0891736286,
    9554.1679922011,
    1.0e-8,
  )
  measures(
    "G2 1",
    fillet(b, feet, 1.0, style=Curvature).body,
    48617.4619559421,
    9568.2474961494,
    1.0e-6,
  )
}

///|
/// A block with a wall rounded or hollowed at x = 0, cut down or hollowed out from `y` on.
fn block_with_lip(
  made : (Double, Double, Double, Double),
  y : Double,
  scoop : Double?,
) -> @brep.Brep raise {
  let (w, r, h, down) = made
  let block = if r > 0.0 {
    // a round at each end, as wide as the block
    let round = (y : Double) => {
      @primitives.make_cylinder(v3(r, y, 0.0), v3(0.0, 0.0, 1.0), r, h).brep
    }
    let block = a_box((0.0, r, 0.0), (w, 60.0, h))
    let block = combined(block, round(r), Union).0
    combined(block, round(r + 60.0), Union).0
  } else {
    // the wall drawn back by a quarter hollow
    let r = -r
    let far = 10.0 + r
    let drill = @primitives.make_cylinder(
        v3(0.0, far, -1.0),
        v3(0.0, 0.0, 1.0),
        r,
        h + 2.0,
      ).brep
    let block = a_box((0.0, 0.0, 0.0), (w, 60.0, h))
    less(less(block, a_box((-1.0, 0.0, -1.0), (1.0 + r, far, h + 2.0))), drill)
  }
  less(
    block,
    match scoop {
      None => a_box((-1.0, y, h - down), (w + 2.0, 200.0, down + 1.0))
      Some(q) =>
        @primitives.make_cylinder(
          v3(-1.0, y + q, h),
          v3(1.0, 0.0, 0.0),
          q,
          w + 2.0,
        ).brep
    },
  )
}

///|
/// The volumes and areas are the app's (0.70.0).
test "a lip's blend runs on over the walls its ends join" {
  let lip = (
    made : (Double, Double, Double, Double),
    y : Double,
    scoop : Double?,
    size : Double,
    round : Bool,
    volume : Double,
    area : Double,
  ) => {
    let b = block_with_lip(made, y, scoop)
    let (w, _, h, _) = made
    let edge = at_points([(w - 0.5, y, h)])
    let done = if round {
      fillet(b, edge, size)
    } else {
      chamfer(b, edge, size)
    }
    // (the app's own areas beside a curved face are good to about 3e-9)
    measures("\{y} \{size}", done.body, volume, area, 1.0e-8)
  }
  // a flat wall and the round it runs into
  lip(
    (12.0, 6.0, 60.0, 19.7),
    7.0,
    None,
    1.7,
    false,
    34906.89471606879,
    8653.756619327392,
  )
  // a quarter hollow, from past its ledge, from within it past its start, and from the ledge
  lip(
    (12.0, -5.4, 40.0, 11.7),
    21.48,
    None,
    1.6,
    true,
    19142.83141372572,
    5983.982922722242,
  )
  lip(
    (24.0, -2.8, 40.0, 9.5),
    15.0,
    None,
    2.3,
    false,
    45609.500404196435,
    8547.821100373227,
  )
  lip(
    (20.0, -9.3, 40.0, 0.0),
    28.6,
    Some(54.0),
    2.2,
    false,
    17307.90571868521,
    5228.849894158736,
  )
}

///|
test "a step's edge rounded near the seam of a drum" {
  let drum = @primitives.make_cylinder(
      v3(20.0, 20.0, 0.0),
      v3(0.0, 0.0, 1.0),
      20.0,
      40.0,
    ).brep
  let b = less(drum, a_box((-1.0, 30.81, 27.2), (42.0, 200.0, 13.8)))
  measures(
    "drum",
    fillet(b, at_points([(20.0, 30.81, 40.0)]), 2.8).body,
    47417.10324120835,
    7415.026051008897,
    1.0e-8,
  )
}
