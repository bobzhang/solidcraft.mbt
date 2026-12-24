// Blends of curved edges between a flat face and a wall. The numbers are the reference
// application's for the same shapes (the designs named in each test), or its own tests'.

///|
/// A slab `h` thick on a square 2 `size` wide in the plane through `o`.
fn slab(
  o : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  size : Double,
  h : Double,
) -> @brep.Brep raise DressError {
  let segs : Array[@values.Seg2] = [
    Line(a=v2(-size, -size), b=v2(size, -size)),
    Line(a=v2(size, -size), b=v2(size, size)),
    Line(a=v2(size, size), b=v2(-size, size)),
    Line(a=v2(-size, size), b=v2(-size, -size)),
  ]
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  @extrude.extrude_region({ origin: o, x, y, }, region, 0.0, h).brep catch {
    _ => raise Broken("slab")
  }
}

///|
fn cylinder(
  base : @values.Vec3,
  axis : @values.Vec3,
  r : Double,
  h : Double,
) -> @brep.Brep raise DressError {
  @primitives.make_cylinder(base, axis, r, h).brep catch {
    _ => raise Broken("cylinder")
  }
}

///|
fn measures(
  name : String,
  b : @brep.Brep,
  volume : Double,
  area : Double,
  within : Double,
) -> Unit raise {
  let (v, s) = measure(b)
  guard close(v, volume, within) && close(s, area, within) else {
    fail("\{name}: \{v} \{s}, want \{volume} \{area}")
  }
}

///|
/// chamfer-slanted-rim-width-0.69.0.sc: a bar of radius 8, 25 degrees aslant to its top.
test "a slanted rim chamfered" {
  let a = 25.0 * PI / 180.0
  let axis = v3(@det.sin(a), 0.0, @det.cos(a))
  let bar = less(
    cylinder(v3(0.0, 0.0, 0.0), axis, 8.0, 60.0),
    slab(v3(0.0, 0.0, 20.0), v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), 150.0, 200.0),
  )
  let far = 8.0 / @det.cos(a)
  let mid = 20.0 * @det.sin(a) / @det.cos(a)
  let picks = at_points([(mid - far, 0.0, 20.0), (mid + far, 0.0, 20.0)])
  let made = chamfer(bar, picks, 1.0, tangent_chain=true)
  measures("rim", made.body, 4412.79341025, 1499.16263181, 1.0e-7)
  // a round takes the same from the rim, whichever part of it is picked
  let round = fillet(bar, picks, 1.0, tangent_chain=true)
  let (v, _) = measure(round.body)
  assert_true(v > 4412.79341025 && v < 4436.9458)
}

///|
/// plate-chamfered-bore-0.67.0.sc: a bore of radius 5, 30 degrees aslant, 1 along the top and
/// 0.8 down its wall.
test "a slanted bore's mouth chamfered by two distances" {
  let plate = @primitives.make_box(
      v3(-20.0, -20.0, -10.0),
      v3(40.0, 40.0, 10.0),
    ).brep
  let up = 0.75.sqrt()
  let b = less(
    plate,
    cylinder(v3(-7.5, 0.0, -15.0 * up), v3(0.5, 0.0, up), 5.0, 30.0),
  )
  let made = chamfer(
    b,
    at_points([(0.0, 5.0, 0.0)]),
    1.0,
    side=Distance(0.8),
    tangent_chain=true,
  )
  measures("mouth", made.body, 15079.5450387, 4963.87757288, 1.0e-8)
}

///|
/// The part of a cylinder of radius 100 and height 100 this side of the plane
/// y + `lean` z = `far`.
fn slanted_flat(lean : Double, far : Double) -> @brep.Brep raise DressError {
  let l = (1.0 + lean * lean).sqrt()
  less(
    cylinder(v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), 100.0, 100.0),
    slab(
      v3(0.0, far, 0.0),
      v3(1.0, 0.0, 0.0),
      v3(0.0, lean / l, -1.0 / l),
      400.0,
      400.0,
    ),
  )
}

///|
/// fillet-slanted-flat-seam-0.67.1.sc and chamfer_beside_a_seam_saved.rs: edges that end aslant
/// at the cylinder's two ends.
test "a slanted flat's edge blended" {
  let round = fillet(
    slanted_flat(0.4, 60.0),
    at_points([(-91.6515, 40.0, 50.0)]),
    3.5,
  )
  measures("round", round.body, 2342931.62488, 105825.907387, 1.0e-10)
  let flat = chamfer(
    slanted_flat(0.8, 70.0),
    at_points([(-95.39392, 30.0, 50.0)]),
    3.5,
  )
  let (v, _) = measure(flat.body)
  assert_true((v - 2143595.471).abs() < 1.0e-3)
}

///|
/// The same edge on the side of the cylinder's seam, which cuts it and its wall in two: the
/// other side's numbers, whichever piece is picked, also where the round takes all of the wall's
/// smaller piece (fillet-slanted-flat-seam-0.67.1.sc).
test "a slanted flat's edge that a seam cuts" {
  let b = slanted_flat(0.4, 60.0)
  let long = (91.6515, 40.0, 50.0)
  let short = (80.903, 58.777, 3.057)
  for
    c in [
      (3.5, 2342931.62488, 105825.907387),
      (4.91, 2342813.70846, 105795.571493),
      (10.0, 2342007.37811, 105672.165534),
    ] {
    let (r, volume, area) = c
    for picks in [[long], [short], [long, short]] {
      let made = fillet(b, at_points(picks), r)
      measures("seam \{r}", made.body, volume, area, 1.0e-10)
    }
  }
}

///|
/// The original has one round along both pieces where the wall's smaller one is no wider than
/// the round's radius, and one on either side elsewhere; for a chamfer the second is refused.
test "how many blends an edge has that a seam cuts" {
  let long = at_points([(91.6515, 40.0, 50.0)])
  let count = (d : Dressed) => {
    d.faces.iter().filter(f => f is Blend(..)).count()
  }
  for
    c in [
      (0.4, 60.0, 2.7, 2),
      (0.4, 60.0, 2.8, 1),
      (0.4, 60.0, 3.5, 1),
      (0.25, 61.5, 4.6, 2),
      (0.25, 61.5, 4.8, 1),
    ] {
    let (lean, far, r, blends) = c
    let y = far - lean * 50.0
    let made = fillet(
      slanted_flat(lean, far),
      at_points([((10000.0 - y * y).sqrt(), y, 50.0)]),
      r,
      tangent_chain=true,
    )
    assert_eq((r, count(made)), (r, blends))
  }
  let made = chamfer(slanted_flat(0.4, 60.0), long, 3.5, tangent_chain=true)
  measures("", made.body, 2342431.94251, 105747.842058, 1.0e-9)
  inspect(count(made), content="1")
  let made = outcome(() => {
    chamfer(slanted_flat(0.4, 60.0), long, 2.5, tangent_chain=true)
  })
  inspect(made.has_prefix("not covered"), content="true")
}

///|
/// chamfer-open-rim-inclined-hole-0.67.0.sc: the slanted bore's mouth cut open to one side, the
/// bore's seam just under one end.
test "a slanted bore's open mouth chamfered" {
  let plate = @primitives.make_box(
      v3(-20.0, -20.0, -10.0),
      v3(40.0, 40.0, 10.0),
    ).brep
  let up = 0.75.sqrt()
  let b = less(
    less(
      plate,
      cylinder(v3(-7.5, 0.0, -15.0 * up), v3(0.5, 0.0, up), 5.0, 30.0),
    ),
    @primitives.make_box(v3(-3.7, -0.6, -3.0), v3(23.7, 20.6, 3.0)).brep,
  )
  let picks = at_points([(-4.08248290463863, -3.5355339059327373, 0.0)])
  let made = chamfer(b, picks, 1.0)
  measures("mouth", made.body, 13741.8261729, 4896.46372357, 1.0e-8)
}

///|
/// Too large for the wall or for the edge's bend, or two flats that share a face: refused.
test "curved edges that are not blended" {
  let b = slanted_flat(0.4, 60.0)
  let at_edge = at_points([(-91.6515, 40.0, 50.0)])
  for r in [90.0, 150.0, 1.0e6] {
    let made = Some(fillet(b, at_edge, r)) catch {
      Refused(_) | NotCovered(_) => None
      Broken(_) => fail("radius \{r}")
    }
    assert_true(made is None)
  }
}
