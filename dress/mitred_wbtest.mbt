// New in this port, not ported: blends that meet at a corner of their flat face, that end on a
// cylinder, a cone or a ball, and one along an edge a boolean left in two pieces, with the
// reference application's numbers for the same shapes.

///|
/// A block 60 by 40 cut off at a slant of 10 and 15 degrees, 30 high at the origin.
fn aslant() -> @brep.Brep raise Error {
  let (a, b) = (10.0 * PI / 180.0, 15.0 * PI / 180.0)
  let n = unit_of(v3(-@det.tan(a), -@det.tan(b), 1.0))
  let x = v3(@det.cos(a), 0.0, @det.sin(a))
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(60.0, 40.0, 60.0)).brep
  less(block, slab(v3(0.0, 0.0, 30.0), x, n.cross(x), 150.0, 80.0))
}

///|
fn sizes(b : @brep.Brep) -> (Int32, Int32, Int32) {
  (b.faces.length(), b.edges.length(), b.vertices.length())
}

///|
/// One upright is sharp, the others rounded: the rim's blends meet over the sharp one.
test "a rim with one sharp corner" {
  let ups = at_points([(0.0, 0.0, 15.0), (60.0, 40.0, 15.0), (0.0, 40.0, 15.0)])
  let body = fillet(aslant(), ups, 5.0, tangent_chain=true).body
  let rim = at_points([(30.0, 0.0, 30.0 + 30.0 * @det.tan(10.0 * PI / 180.0))])
  let round = fillet(body, rim, 1.5, tangent_chain=true).body
  measures("round", round, 96796.7101257, 12610.5038825, 1.0e-10)
  assert_eq(sizes(round), (16, 36, 22))
  let flat = chamfer(body, rim, 1.5, tangent_chain=true).body
  measures("chamfer", flat, 96689.8976224, 12575.5385067, 1.0e-8)
  assert_eq(sizes(flat), (16, 36, 22))
}

///|
/// The front of the block is bitten; the blend of what is left of its top edge ends there. The
/// counts are those of the record, where a round wall is in two at its seam.
test "a blend that ends on a bite" {
  let top = 30.0 + 30.0 * @det.tan(10.0 * PI / 180.0)
  let edge = at_points([(5.0, 0.0, 30.0 + 5.0 * @det.tan(10.0 * PI / 180.0))])
  let up = v3(0.0, 0.0, 1.0)
  let foot = v3(30.0, -4.0, -5.0)
  let round_hole = less(aslant(), cylinder(foot, up, 12.0, 90.0))
  let cone = @primitives.make_cone(foot, up, 14.0, 8.0, 90.0).brep
  let ball = @primitives.make_sphere(v3(30.0, -4.0, top - 3.0), 12.0).brep
  for
    c in [
      (
        "cylinder",
        round_hole,
        false,
        92776.6361291,
        13057.7383558,
        (10, 25, 17),
      ),
      ("chamfer", round_hole, true, 92760.6760815, 13050.8484133, (10, 25, 17)),
      (
        "cone",
        less(aslant(), cone),
        false,
        92255.1323574,
        13040.4371445,
        (9, 21, 14),
      ),
      (
        "ball",
        less(aslant(), ball),
        false,
        96141.6208656,
        13086.1519103,
        (8, 19, 13),
      ),
    ] {
    let (name, body, flat, volume, area, want) = c
    let made = if flat {
      chamfer(body, edge, 1.5, tangent_chain=true).body
    } else {
      fillet(body, edge, 1.5, tangent_chain=true).body
    }
    measures(name, made, volume, area, 1.0e-8)
    measures(name, made, volume, measure(made).1, 1.0e-9)
    assert_eq(sizes(made), want)
  }
}

///|
/// Most of a round bar, cut off at 25 degrees across its seam: the rim is one edge to blend.
test "an edge in two pieces" {
  let a = 25.0 * PI / 180.0
  let t = 130.0 * PI / 180.0
  let (c, s) = (20.0 * @det.cos(t), 20.0 * @det.sin(t))
  let segs : Array[@values.Seg2] = [
    Arc(center=v2(0.0, 0.0), radius=20.0, start=-t, sweep=2.0 * t),
    Line(a=v2(c, s), b=v2(c, -s)),
  ]
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  let ground : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 1.0, 0.0),
  }
  let bar = @extrude.extrude_region(ground, region, 0.0, 70.0).brep
  let x = v3(@det.cos(a), 0.0, @det.sin(a))
  let top = slab(v3(0.0, 0.0, 30.0), x, v3(0.0, 1.0, 0.0), 150.0, 80.0)
  let rim = at_points([(20.0, 0.0, 30.0 + 20.0 * @det.tan(a))])
  let made = fillet(less(bar, top), rim, 2.0, tangent_chain=true).body
  measures("rim", made, 34129.1860058, 5937.01635352, 1.0e-8)
  assert_eq(sizes(made), (5, 9, 6))
}

///|
/// Half a cone cut off at a slant: a chamfer of the cut's edge keeps its distance all along, and
/// says that the original may not. With `x`, `y` of the first plane the cut's curve closes on the
/// edge, which is in two pieces then; the original does differ there (21741.0966835).
test "a chamfer along the slanted cut of a cone says so" {
  let half : Array[@values.Seg2] = [
    Arc(center=v2(0.0, 0.0), radius=20.0, start=-0.5 * PI, sweep=PI),
    Line(a=v2(0.0, 20.0), b=v2(0.0, -20.0)),
  ]
  let bar = leaning(half, 70.0, 3.0)
  let cut = (x, y) => less(bar, slab(v3(0.0, 0.0, 30.0), x, y, 150.0, 80.0))
  let two = cut(
    v3(0.9975640502598242, 0.0, 0.0697564737441253),
    v3(-0.019184199266975857, 0.9614394327014544, 0.2743468311192793),
  )
  let one = cut(
    v3(0.9396926207859084, 0.0, -0.3420201433256687),
    v3(0.050349185624847685, 0.9891050860689733, 0.13833325059219828),
  )
  let made = chamfer(
    two,
    at_points([(18.36048080361655, 0.0, 31.283889888346927)]),
    2.0,
    tangent_chain=true,
  )
  // (the reference says the first part of it too)
  assert_eq(
    made.warning,
    "1 edge reference(s) re-found on the nearest edge; " + SLANTED_CONE_NOTE,
  )
  let made = chamfer(
    one,
    at_points([(18.78610924515909, 0.0, 23.162415417088976)]),
    2.0,
    tangent_chain=true,
  )
  assert_eq(made.warning, SLANTED_CONE_NOTE)
  measures("one", made.body, 18877.8775165, 4345.65174456, 1.0e-7)
  // on a cylinder the original keeps the distance too, and there is nothing to say
  let region : @values.Region2 = { outer: { segs: half, }, holes: [], }
  let round = @extrude.extrude_region(flat_xy, region, 0.0, 70.0).brep
  let a = 10.0 * PI / 180.0
  let x = v3(@det.cos(a), 0.0, @det.sin(a))
  let top = slab(v3(0.0, 0.0, 30.0), x, v3(0.0, 1.0, 0.0), 150.0, 80.0)
  let made = chamfer(
    less(round, top),
    at_points([(20.0, 0.0, 30.0 + 20.0 * @det.tan(a))]),
    2.0,
    tangent_chain=true,
  )
  assert_eq(made.warning, "")
}

///|
/// A round bar with a flat key along it, cut off at 10 degrees. The blend of the key's edge ends
/// on the round, whose own rim runs on around 335 degrees and is fitted again from there.
test "a blend that ends on a long round" {
  let a = 10.0 * PI / 180.0
  let half = @det.atan2(3.0, 187.0.sqrt())
  let (c, s) = (187.0.sqrt(), 3.0)
  let segs : Array[@values.Seg2] = [
    Arc(center=v2(0.0, 0.0), radius=14.0, start=half, sweep=2.0 * (PI - half)),
    Line(a=v2(c, -s), b=v2(18.0, -s)),
    Line(a=v2(18.0, -s), b=v2(18.0, s)),
    Line(a=v2(18.0, s), b=v2(c, s)),
  ]
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  let ground : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 1.0, 0.0),
  }
  let bar = @extrude.extrude_region(ground, region, 0.0, 70.0).brep
  let x = v3(@det.cos(a), 0.0, @det.sin(a))
  let top = slab(v3(0.0, 0.0, 30.0), x, v3(0.0, 1.0, 0.0), 150.0, 80.0)
  let key = at_points([(16.0, -3.0, 30.0 + 16.0 * @det.tan(a))])
  let made = fillet(less(bar, top), key, 0.8, tangent_chain=true).body
  measures("key", made, 19280.6840523, measure(made).1, 1.0e-10)
  measures("key", made, 19280.6840523, 4214.5954972, 1.0e-8)
  // (the reference's count with pieces joined over a seam: this bar's round is in one)
  assert_eq(sizes(made), (7, 15, 10))
}

///|
/// The bar with a key, cut off at another slant: the long round of its rim and two edges of the
/// key in one step, straight and curved ones round one flat face.
test "straight and curved edges of one rim" {
  let (c, s) = (187.0.sqrt(), 3.0)
  let half = @det.atan2(s, c)
  let segs : Array[@values.Seg2] = [
    Arc(center=v2(0.0, 0.0), radius=14.0, start=half, sweep=2.0 * (PI - half)),
    Line(a=v2(c, -s), b=v2(18.0, -s)),
    Line(a=v2(18.0, -s), b=v2(18.0, s)),
    Line(a=v2(18.0, s), b=v2(c, s)),
  ]
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  let bar = @extrude.extrude_region(flat_xy, region, 0.0, 70.0).brep
  let top = slab(
    v3(0.0, 0.0, 30.0),
    v3(0.9986295347545738, 0.0, 0.052335956242943835),
    v3(-0.021262596079218453, 0.9137525073971808, 0.40571450212352117),
    150.0,
    80.0,
  )
  let picks = at_points([
    (18.0, 0.0, 30.94334002709474),
    (15.837397165588673, -3.0, 29.494316759146425),
    (-14.0, 0.0, 29.266291090037424),
  ])
  let made = fillet(less(bar, top), picks, 0.8, tangent_chain=true).body
  measures("rim", made, 19217.2509941, 4208.51606212, 1.0e-8)
}

///|
/// A block with a round boss on one side, cut off at a slant: the boss's rim and an edge beside
/// it. The rim's chamfer keeps one offset then, that of its middle.
test "a curved chamfer beside a straight one" {
  let segs : Array[@values.Seg2] = [
    Line(a=v2(-20.0, -12.0), b=v2(20.0, -12.0)),
    Line(a=v2(20.0, -12.0), b=v2(20.0, 12.0)),
    Line(a=v2(20.0, 12.0), b=v2(6.0, 12.0)),
    Arc(center=v2(0.0, 12.0), radius=6.0, start=0.0, sweep=PI),
    Line(a=v2(-6.0, 12.0), b=v2(-20.0, 12.0)),
    Line(a=v2(-20.0, 12.0), b=v2(-20.0, -12.0)),
  ]
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  let block = @extrude.extrude_region(flat_xy, region, 0.0, 70.0).brep
  let top = slab(
    v3(0.0, 0.0, 30.0),
    v3(0.9902680687415704, 0.0, 0.13917310096006544),
    v3(-0.01918425173311595, 0.9904538775146066, 0.13650304392841003),
    150.0,
    80.0,
  )
  let picks = at_points([
    (0.0, 18.0, 32.529735024643045),
    (20.0, 0.0, 32.81081669404783),
  ])
  let made = chamfer(less(block, top), picks, 3.0, tangent_chain=true).body
  measures("boss", made, 30437.9831208, 6027.65847783, 1.0e-8)
  assert_eq(sizes(made), (10, 24, 16))
}
