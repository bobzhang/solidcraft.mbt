// New in this port, not ported: rounds and chamfers along straight and curved edges that run on
// into each other round a flat face, and over a sliver beside them, with the reference
// application's numbers.

///|
/// A block 60 by 40 with its uprights rounded, cut off at a slant: `a` and `b` along x and y,
/// 30 high at the corner of the picked edges.
fn cut_aslant(
  a : Double,
  b : Double,
  r : Double,
  all : Bool,
) -> (@brep.Brep, Double) raise Error {
  let (a, b) = (a * PI / 180.0, b * PI / 180.0)
  let n = unit_of(v3(-@det.tan(a), -@det.tan(b), 1.0))
  let x = v3(@det.cos(a), 0.0, @det.sin(a))
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(60.0, 40.0, 60.0)).brep
  let body = less(block, slab(v3(0.0, 0.0, 30.0), x, n.cross(x), 150.0, 80.0))
  let uprights = [(0.0, 0.0, 15.0), (60.0, 0.0, 15.0)]
  if all {
    uprights.append([(60.0, 40.0, 15.0), (0.0, 40.0, 10.0)])
  }
  (
    fillet(body, at_points(uprights), r, tangent_chain=true).body,
    30.0 + 30.0 * @det.tan(a),
  )
}

///|
/// The picked edge's chain round the slanted top: lines beside flat walls, ellipses beside round
/// ones; closed, or ending at the wall behind.
test "a slanted rim of flat and round walls" {
  for
    c in [
      (10.0, 0.0, 5.0, true, 83895.8995098, 11463.0737298, 18),
      (10.0, 0.0, 5.0, false, 84286.5199224, 11660.1674085, 13),
      (20.0, 0.0, 5.0, true, 97280.5441073, 12646.686571, 18),
      (20.0, 0.0, 5.0, false, 97732.0493029, 12869.4073873, 13),
      (30.0, 15.0, 5.0, true, 121582.39834, 14531.7857495, 16),
      (30.0, 15.0, 5.0, false, 122137.851493, 14796.5217441, 12),
    ] {
    let (a, b, r, all, volume, area, faces) = c
    let (body, z) = cut_aslant(a, b, r, all)
    let made = fillet(
      body,
      at_points([(30.0, 0.0, z)]),
      1.0,
      tangent_chain=true,
    )
    measures("round \{a} \{b} \{all}", made.body, volume, area, 1.0e-10)
    assert_eq(made.body.faces.length(), faces)
  }
}

///|
/// A chamfer keeps its setbacks at each place, as its flat walls stand at several angles to the
/// top.
test "a slanted rim chamfered along its chain" {
  for
    c in [
      (10.0, 0.0, true, 83843.2467427, 11433.9456255),
      (10.0, 0.0, false, 84249.6985218, 11639.8341639),
      (20.0, 0.0, true, 97231.6683488, 12622.9866532),
      (30.0, 15.0, true, 121540.828308, 14511.5814636),
      (30.0, 15.0, false, 122101.187889, 14777.9066277),
    ] {
    let (a, b, all, volume, area) = c
    let (body, z) = cut_aslant(a, b, 5.0, all)
    let made = chamfer(
      body,
      at_points([(30.0, 0.0, z)]),
      1.0,
      tangent_chain=true,
    )
    measures("chamfer \{a} \{b} \{all}", made.body, volume, area, 1.0e-8)
  }
}

///|
/// tunnel-rim-round-0.69.0.sc: a tunnel that falls away meets a level one 0.05 before the wall
/// they come out at, which leaves a sliver of the level one's wall there. The round takes it whole.
test "a round over a sliver beside its edge" {
  let across : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(0.0, 1.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  let segs : Array[@values.Seg2] = [
    Line(a=v2(0.0, -1.0), b=v2(0.0, 1.2)),
    Arc(center=v2(-3.0, 1.2), radius=3.0, start=0.0, sweep=0.5 * PI),
    Line(a=v2(-3.0, 4.2), b=v2(-6.0, 4.2)),
    Line(a=v2(-6.0, 4.2), b=v2(-6.0, -1.0)),
    Line(a=v2(-6.0, -1.0), b=v2(0.0, -1.0)),
  ]
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  let path : PathPiece = {
    plane: {
      origin: v3(0.0, 0.0, 0.0),
      x: v3(1.0, 0.0, 0.0),
      y: v3(0.0, 0.0, 1.0),
    },
    seg: Line(a=v2(0.0, 0.0), b=v2(3.0, 0.6926045733766893)),
  }
  let block = @primitives.make_box(v3(-2.0, -2.2, 0.0), v3(3.5, 4.2, 5.0)).brep
  let slanted = sweep(across, region, [path]).body
  let level = @extrude.extrude_region(across, region, -3.0, 0.0).brep
  // the wall they come out at: from (0.9957, -20) to (-1.1006, 20)
  let (from, to) = (
    v3(0.995747806377783, -20.0, 0.0),
    v3(-1.1005633649438653, 20.0, 0.0),
  )
  let far = slab(from, unit_of(to - from), v3(0.0, 0.0, 1.0), 100.0, -60.0)
  let body = less(less(less(block, slanted), level), far)
  let made = fillet(
    body,
    at_points([
      (-0.05240777928304121, 0.0, 0.6),
      (-0.026203889641520605, -0.5, 2.8583123951777),
      (0.015722333784912366, -1.3, 3.6754712056228502),
    ]),
    0.3,
    tangent_chain=true,
  )
  measures("tunnel", made.body, 20.8795653779, 52.9029445268, 1.0e-6)
  measures(
    "tunnel's volume",
    made.body,
    20.8795653779,
    measure(made.body).1,
    1.0e-10,
  )
  assert_eq(
    (
      made.body.faces.length(),
      made.body.edges.length(),
      made.body.vertices.length(),
    ),
    (11, 26, 17),
  )
}

///|
/// drafted-tray-chamfer-round-0.69.0.sc before its last step: walls that all lean out by 5
/// degrees ask for the same two offsets, which the chamfer keeps round the uprights too. The
/// volume is the one its test names.
test "a chamfer round a drafted tray" {
  let s = 10.0 * @det.tan(5.0 * PI / 180.0)
  // the walls, by the planes that cut a block
  let (a, b) = (@det.cos(5.0 * PI / 180.0), @det.sin(5.0 * PI / 180.0))
  let mut body = @primitives.make_box(
      v3(-60.0, -45.0, 0.0),
      v3(120.0, 90.0, 10.0),
    ).brep
  for
    w in [
      (v3(50.0, 0.0, 0.0), v3(a, 0.0, -b), v3(0.0, 1.0, 0.0)),
      (v3(-50.0, 0.0, 0.0), v3(-a, 0.0, -b), v3(0.0, 1.0, 0.0)),
      (v3(0.0, 35.0, 0.0), v3(0.0, a, -b), v3(1.0, 0.0, 0.0)),
      (v3(0.0, -35.0, 0.0), v3(0.0, -a, -b), v3(1.0, 0.0, 0.0)),
    ] {
    let (o, n, x) = w
    body = less(body, slab(o, x, n.cross(x), 200.0, 60.0))
  }
  let (x, y) = (50.0 + 0.5 * s, 35.0 + 0.5 * s)
  let uprights = at_points([
    (x, y, 5.0),
    (x, -y, 5.0),
    (-x, y, 5.0),
    (-x, -y, 5.0),
  ])
  let made = chamfer(
    fillet(body, uprights, 10.0).body,
    at_points([(0.0, -35.0, 0.0)]),
    3.0,
    tangent_chain=true,
  )
  assert_true(close(measure(made.body).0, 69236.63742083109, 1.0e-10))
  assert_eq(made.body.faces.length(), 18)
}

///|
/// The block of the next two, its top cut off at a slant.
fn slanted_block(y : @values.Vec3) -> @brep.Brep raise Error {
  let x = v3(0.9396926207859084, 0.0, -0.3420201433256687)
  let block = @primitives.make_box(v3(-20.0, -20.0, 0.0), v3(100.0, 80.0, 70.0)).brep
  less(block, slab(v3(0.0, 0.0, 25.0), x, y, 150.0, 80.0))
}

///|
/// A slot's rim on a slanted top: each half ellipse, cut in two where its wall's seam is, has
/// one round.
test "a slanted rim whose curve is in two pieces" {
  let mut body = slanted_block(
    v3(0.05590813834185794, 0.9865492233164636, 0.15360634765799988),
  )
  body = less(
    body,
    @primitives.make_box(v3(15.0, 13.0, 2.0), v3(30.0, 14.0, 70.0)).brep,
  )
  for x in [15.0, 45.0] {
    body = less(body, cylinder(v3(x, 20.0, 2.0), v3(0.0, 0.0, 1.0), 7.0, 70.0))
  }
  let made = fillet(
    body,
    at_points([(30.0, 13.0, 16.373143721223975)]),
    0.5,
    tangent_chain=true,
  )
  measures("slot", made.body, 133055.179257, 23819.6099037, 1.0e-10)
  // (the far end's wall is two faces, its seam between them)
  inspect(made.body.faces.length(), content="17")
}

///|
/// The rim of a pocket one of whose corners is rounded: the block's own edges are in the rim's
/// plane, but nowhere near it.
test "a slanted pocket's rim with one round corner" {
  let body = less(
    slanted_block(v3(0.0, 1.0, 0.0)),
    @primitives.make_box(v3(10.0, 5.0, -5.0), v3(40.0, 30.0, 80.0)).brep,
  )
  let corner = at_points([(10.0, 5.0, 20.360297657337977)])
  let made = fillet(
    fillet(body, corner, 4.0, tangent_chain=true).body,
    at_points([(30.0, 5.0, 14.08089297201393)]),
    0.5,
    tangent_chain=true,
  )
  measures("pocket", made.body, 97682.7640565, 19543.4017879, 1.0e-10)
  inspect(made.body.faces.length(), content="13")
}
