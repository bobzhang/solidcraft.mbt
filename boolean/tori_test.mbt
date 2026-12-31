// Not a port: rings against everything else. The cases carry SolidCraft's own numbers for the
// same designs, as its web app measured them; the random ones are checked by what must hold.

///|
fn ring(c : @values.Vec3, big : Double, r : Double) -> Body raise {
  {
    brep: @primitives.make_torus(c, big, r).brep,
    depth: p => {
      let (x, y, z) = (p.x - c.x, p.y - c.y, p.z - c.z)
      let rho = (x * x + y * y).sqrt() - big
      r - (rho * rho + z * z).sqrt()
    },
    text: "ring(\{c.x},\{c.y},\{c.z}|\{big}|\{r})",
  }
}

///|
/// A round bar from a point, along any direction.
fn bar(
  c : @values.Vec3,
  a : @values.Vec3,
  r : Double,
  h : Double,
) -> Body raise {
  let l = length(a)
  rod(c, @values.vec3(a.x / l, a.y / l, a.z / l), r, h)
}

///|
/// The result's faces, edges and vertices, and its volume and area against the app's.
fn app(
  a : Body,
  b : Body,
  op : @boolean.Op,
  volume : Double,
  area : Double,
) -> String raise {
  let r = run(a, b, op)
  let (v, s) = @boolean.measure(r)
  assert_near(v, volume, 1.0e-8 * volume)
  assert_near(s, area, 1.0e-7 * area)
  "\{r.faces.length()} \{r.edges.length()} \{r.vertices.length()}"
}

///|
test "a ring and planes, as the app has them" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  let side = at(40.0, 40.0, 40.0)
  inspect(
    app(
      t,
      block(at(2.0, -20.0, -1.0), at(30.0, 40.0, 30.0)),
      Difference,
      1228.13803259,
      1066.29735998,
    ),
    content="4 12 8",
  )
  // (the area is the exact one, 554.404321745 of the ring and 56.854763953 of the cut, by
  // integration; the app says 611.259018659, a ten-millionth less)
  inspect(
    app(
      t,
      block(at(-20.0, 1.0, -20.0), side),
      Intersection,
      831.614059765,
      611.259085698,
    ),
    content="3 3 2",
  )
  // along the seam
  inspect(
    app(
      t,
      block(at(-20.0, 0.0, -20.0), side),
      Difference,
      888.264396098,
      648.72493183,
    ),
    content="3 3 2",
  )
  inspect(
    app(
      t,
      block(at(0.0, 0.0, -20.0), side),
      Difference,
      1332.39659415,
      944.813063863,
    ),
    content="3 3 2",
  )
  inspect(
    app(
      t,
      block(at(8.0, -20.0, -20.0), side),
      Difference,
      1435.16652883,
      1066.64190235,
    ),
    content="2 6 4",
  )
}

///|
test "a ring and cylinders, as the app has them" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  inspect(
    app(
      t,
      rod(at(0.0, 0.0, -10.0), still.z, 11.0, 20.0),
      Difference,
      613.157336384,
      961.66365656,
    ),
    content="3 8 5",
  )
  inspect(
    app(
      t,
      rod(at(0.0, 0.0, -6.0), still.z, 9.0, 12.0),
      Union,
      4406.56252046,
      1694.55540267,
    ),
    content="6 11 7",
  )
  inspect(
    app(
      t,
      rod(at(10.0, 0.0, -10.0), still.z, 2.0, 20.0),
      Difference,
      1705.58493495,
      1223.69209398,
    ),
    content="2 11 7",
  )
  inspect(
    app(
      t,
      rod(at(-20.0, 0.0, 1.0), still.x, 1.5, 40.0),
      Union,
      1982.44503282,
      1445.67442081,
    ),
    content="6 21 14",
  )
  inspect(
    app(
      t,
      bar(at(9.0, -9.0, -10.0), at(0.2, 0.3, 1.0), 2.0, 30.0),
      Difference,
      1741.74037525,
      1188.6390833,
    ),
    content="2 5 3",
  )
}

///|
test "a ring and a cone, balls and rings, as the app has them" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  inspect(
    app(
      t,
      taper(at(0.0, 0.0, -5.0), 13.0, 6.0, 10.0),
      Difference,
      1132.27891059,
      1096.52491413,
    ),
    content="3 6 3",
  )
  inspect(
    app(
      t,
      ball(at(0.0, 0.0, 0.0), 10.5),
      Difference,
      864.70415573,
      1093.14926546,
    ),
    content="3 6 3",
  )
  inspect(
    app(
      t,
      ball(at(10.0, 1.0, 2.0), 4.0),
      Difference,
      1635.63430192,
      1199.35309505,
    ),
    content="2 8 6",
  )
  inspect(
    app(t, ball(at(10.0, 1.0, 2.0), 4.0), Union, 1903.71687503, 1242.80552058),
    content="2 8 6",
  )
  inspect(
    app(
      t,
      ring(at(0.0, 0.0, 2.0), 11.0, 3.0),
      Difference,
      775.36159079,
      1135.30308679,
    ),
    content="2 4 2",
  )
  inspect(
    app(
      t,
      ring(at(14.0, 0.0, 1.0), 9.0, 2.5),
      Union,
      2685.15921969,
      1819.92488842,
    ),
    content="5 19 12",
  )
}

///|
test "half a ring put back" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  let cutter = block(at(0.0, -20.0, -20.0), at(40.0, 40.0, 40.0))
  let r = run(as_body(run(t, cutter, Difference)), t, Union)
  let (v, s) = @boolean.measure(r)
  assert_near(v, 1776.5287922, 1.0e-7)
  assert_near(s, 1184.35252813, 1.0e-7)
  // A known difference: the app's record has 1 3 2. Here the seam round the ring is left in
  // three pieces, not two; the shape is the same, and so are the counts without seams (1 2 1).
  inspect(counts(r), content="1 4 3 1 1")
}

///|
test "random rings in general position" {
  let any = (rng : Rng) => {
    let body = if rng.next() < 0.6 {
      ring(at(0.0, 0.0, 0.0), rng.between(3.0, 7.0), rng.between(0.5, 2.8))
    } else {
      rng.free(true)
    }
    body.moved(rng.motion(3.0))
  }
  inspect(pairs(11, 60, any), content="60 right, 0 wrong, 0 refused")
}

///|
test "random rings on the axes" {
  let any = (rng : Rng) => {
    if rng.next() < 0.6 {
      ring(rng.spot(-3, 3), rng.whole(4, 7), rng.whole(1, 3))
    } else {
      rng.grid(true)
    }
  }
  inspect(pairs(12, 60, any), content="60 right, 0 wrong, 0 refused")
}

///|
test "pipes that part from a shared rim, as the app has them" {
  // a straight pipe up the z axis that goes on in a quarter bend towards -x
  let pipe = (big : Double) => {
    let bend = @boolean.boolean(
        ring(at(0.0, 0.0, 0.0), big, 10.0).moved({
          x: at(1.0, 0.0, 0.0),
          y: at(0.0, 0.0, 1.0),
          z: at(0.0, -1.0, 0.0),
          at: at(-big, 0.0, 25.0),
        }).brep,
        block(at(-big, -20.0, 25.0), at(big + 20.0, 40.0, big + 20.0)).brep,
        Intersection,
      ).body
    guard bend is Some(bend) else { fail("no bend") }
    as_body(
      run(as_body(bend), rod(at(0.0, 0.0, 0.0), still.z, 10.0, 25.0), Union),
    )
  }
  let about = (s : Double, c : Double) => {
    let m : Motion = {
      x: at(c, s, 0.0),
      y: at(-s, c, 0.0),
      z: still.z,
      at: at(0.0, 0.0, 0.0),
    }
    m
  }
  let one = pipe(30.0)
  let tall = rod(at(0.0, 0.0, 0.0), still.z, 10.0, 70.0)
  for
    x in [
      // the mirror image, a wider bend the other way, one in another plane, to the same side,
      // and a pipe that goes straight on
      (
        one.moved(about(0.0, -1.0)),
        [32314.4729005, 9656.08466486, 13002.3035707],
      ),
      (
        pipe(45.0).moved(about(0.0, -1.0)),
        [39302.7850022, 9242.19346579, 13416.1947698],
      ),
      (
        pipe(45.0).moved(about(-0.8, -0.6)),
        [39028.7516045, 8968.16006803, 13690.2281676],
      ),
      (pipe(50.0), [36269.6447015, 3741.6520648, 18916.7361708]),
      (tall, [29785.2522979, 7794.10372275, 14864.2845129]),
    ] {
    for tilt in [still, { state: 11, }.motion(8.0)] {
      let (a, b) = (one.moved(tilt), x.0.moved(tilt))
      for k, op in ([Union, Difference, Intersection] : Array[@boolean.Op]) {
        let body = run(a, b, op)
        assert_near(@boolean.measure(body).0 / x.1[k], 1.0, 1.0e-9)
        assert_true(agree(body))
      }
    }
  }
}

///|
/// The joined ring's wall is one face made of pieces of both, and its new net starts elsewhere
/// than either's: the face's domain has to follow the net.
test "a ring joined to its own half is a ring again" {
  let t = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  let half = as_body(
    run(t, block(at(0.0, -20.0, -20.0), at(40.0, 40.0, 40.0)), Difference),
  )
  let again = as_body(run(half, t, Union))
  assert_true(agree(again.brep))
  let whole = @boolean.measure(t.brep)
  assert_near(@boolean.measure(again.brep).0 / whole.0, 1.0, 1.0e-9)
  let dome = as_body(
    run(
      ball(at(6.37, -0.652, -1.765), 15.0),
      block(at(-50.0, -50.0, -50.0), at(100.0, 49.0, 100.0)),
      Difference,
    ),
  )
  for
    tool in [
      dome,
      ball(at(-8.0, 6.0, 1.0), 4.0),
      block(at(-20.0, 1.0, -1.0), at(40.0, 30.0, 30.0)),
    ] {
    for op in [@boolean.Op::Union, Difference, Intersection] {
      let (v, a) = @boolean.measure(run(t, tool, op))
      let joined = run(again, tool, op)
      let (w, b) = @boolean.measure(joined)
      assert_true(agree(joined))
      assert_near(w / v, 1.0, 1.0e-8)
      assert_near(b / a, 1.0, 1.0e-7)
    }
  }
}

///|
/// The ring's lowest circle reaches the block's lower edge in one point, to the fourth order.
/// The volumes are integrals over the ring's radius, 2 acos(R/rho) rho 2 h(rho); the app has
/// the same ones, with an edge more from y=19.9724 to y=20.2460, where the touch is at y=20.
test "a ring that reaches an edge of a block with its lowest circle" {
  let b = block(at(0.0, 0.0, 0.0), at(40.0, 36.0, 12.0))
  let t = ring(at(10.0, 20.0, 2.5), 10.0, 2.5)
  for
    want in [
      (@boolean.Op::Union, 17370.9181047079),
      (Difference, 16137.2175545717),
    ] {
    let r = run(b, t, want.0)
    assert_near(@boolean.measure(r).0, want.1, 1.0e-9 * want.1)
    let near = r.vertices
      .map(v => v.point)
      .filter(v => {
        v.x.abs() < 1.0e-6 && v.z.abs() < 1.0e-6 && (v.y - 20.0).abs() < 1.0
      })
    assert_eq(near.length(), 1)
    assert_near(near[0].y, 20.0, 1.0e-4)
  }
}

///|
test "a rod that touches a flat face where the ring's circle in it ends" {
  // at (23, 21, 4) the circle lies as good as on the rod for a tenth of a millimetre: one corner
  let part = run(
    ring(at(25.0, 21.0, 4.0), 3.0, 1.0),
    block(at(15.0, 21.0, 0.0), at(20.0, 3.0, 12.0)),
    Intersection,
  )
  let left = run(
    { brep: part, depth: _ => 0.0, text: "", },
    rod(at(23.0, 25.0, 0.0), still.z, 4.0, 14.0),
    Difference,
  )
  let mut found = false
  for l in @boolean.lumps(left) {
    // (the app's volume, as near as `measure` knows a traced edge, and its counts)
    let v = @boolean.measure(l.brep).0
    if (v - 0.500950046225).abs() < 5.0e-8 {
      let c = @counts.merged(l.brep)
      assert_eq((c.faces, c.edges, c.vertices), (3, 2, 1))
      found = true
    }
  }
  assert_true(found)
}

///|
test "a ring laid on another, where their circles touch" {
  // the lower one's top circle and the upper one's bottom circle touch in one point, from
  // outside: along them the gap grows by a fourth power only
  let low = ring(at(10.0, 10.0, 9.0), 3.0, 2.0)
  let high = ring(at(16.0, 10.0, 12.0), 3.0, 1.0)
  let both = run(low, high, Union)
  // (the app's volumes)
  assert_near(@boolean.measure(both).0, 236.870505626 + 59.2176264065, 1.0e-8)
  assert_eq(@boolean.lumps(both).length(), 2)
  assert_true(@boolean.touching(both))
  assert_near(
    @boolean.measure(run(low, high, Difference)).0,
    236.870505626,
    1.0e-8,
  )
}

///|
/// The top or bottom circle of a ring touches another round body as high as it in a point, and
/// there the two cross in two curves with one direction. Round sizes do this often.
test "a ring as high as another ring or a rod, as the app has them" {
  // (a traced curve lies on both surfaces to 5e-7 mm, which `measure` sees as a gap that wide
  // along all of it: more than `app` allows a lens as thin as these)
  let app = (
    a : Body,
    b : Body,
    op : @boolean.Op,
    volume : Double,
    area : Double,
  ) => {
    let r = run(a, b, op)
    let (v, s) = @boolean.measure(r)
    assert_near(v, volume, 1.0e-6)
    assert_near(s, area, 1.0e-5)
    "\{r.faces.length()} \{r.edges.length()} \{r.vertices.length()}"
  }
  let a = ring(at(10.0, 10.0, 6.0), 5.0, 1.0)
  let b = ring(at(20.0, 10.0, 7.0), 5.0, 2.0)
  inspect(app(a, b, Union, 474.228709716, 546.451322828), content="3 11 6")
  inspect(app(b, a, Union, 474.228709716, 546.451322828), content="3 11 6")
  inspect(app(a, b, Difference, 79.4445336721, 173.445324299), content="3 7 5")
  inspect(app(b, a, Difference, 375.532665705, 418.730938751), content="6 14 7")
  inspect(
    app(a, b, Intersection, 19.2515103388, 45.7249412372),
    content="6 10 6",
  )
  let c = ring(at(10.0, 20.0, 8.0), 5.0, 1.0)
  let d = bar(at(-5.0, 15.0, 11.0), still.x, 4.0, 30.0)
  inspect(app(c, d, Union, 1573.97660426, 976.295998814), content="5 10 6")
  inspect(app(c, d, Difference, 66.0121305358, 151.39409187), content="4 7 4")
  inspect(app(d, c, Difference, 1475.28056025, 900.511197928), content="5 8 5")
  inspect(
    app(c, d, Intersection, 32.6839134751, 75.6092909845),
    content="4 5 3",
  )
}

///|
/// A ball as thick as a ring's tube and in the middle of it touches it along a circle: half a
/// ring with a round end.
test "a ball in a ring of its own thickness" {
  let whole = ring(at(0.0, 0.0, 0.0), 10.0, 3.0)
  let ball = ball(at(10.0, 0.0, 0.0), 3.0)
  assert_near(
    @boolean.measure(run(whole, ball, Union)).0,
    180.0 * PI * PI,
    1.0e-9,
  )
  assert_near(
    @boolean.measure(run(whole, ball, Intersection)).0,
    36.0 * PI,
    1.0e-9,
  )
  assert_true(@boolean.boolean(ball.brep, whole.brep, Difference).body is None)
  let half = as_body(
    run(whole, block(at(-14.0, 0.0, -4.0), at(28.0, 14.0, 8.0)), Intersection),
  )
  let (v, s) = @boolean.measure(run(half, ball, Union))
  assert_near(v, 90.0 * PI * PI + 18.0 * PI, 1.0e-9)
  // half the tube's side, half the ball, and the other end
  assert_near(s, 60.0 * PI * PI + 18.0 * PI + 9.0 * PI, 1.0e-9)
  let (v, _) = @boolean.measure(run(half, ball, Difference))
  assert_near(v, 90.0 * PI * PI - 18.0 * PI, 1.0e-9)
}

///|
/// The rod's rim crosses the ring's highest circle a hair before an arc of the rim ends, both
/// within the tolerance of the ring: one touch, and where the two are nearest.
test "a rim that touches a ring beside the end of one of its arcs" {
  let a = bar(at(15.0, 0.0, 5.0), still.z, 4.0, 30.0)
  let b = ring(at(10.0, 0.0, 2.0), 8.0, 3.0)
  inspect(
    app(
      a,
      b,
      Union,
      1507.96447372 + 1421.22303376,
      854.513201776 + 947.482022505,
    ),
    content="5 12 9",
  )
}

///|
/// The mirror image of a body in a plane through the origin, square to x or to y.
fn image(a : Body, across_x~ : Bool) -> Body raise {
  let (x, y) = if across_x { (-1.0, 1.0) } else { (1.0, -1.0) }
  // (whose faces they are doesn't matter here)
  let origin = @primitives.make_sphere(at(0.0, 0.0, 0.0), 1.0).origins[0]
  let solid : @primitives.Solid = {
    brep: a.brep,
    origins: a.brep.faces.map(_ => origin),
  }
  let mirror = @geom.Matrix::of_axes(
    at(x, 0.0, 0.0),
    at(0.0, y, 0.0),
    at(0.0, 0.0, 1.0),
    at(0.0, 0.0, 0.0),
  )
  as_body(@primitives.transform(solid, mirror).brep)
}

///|
/// Mirror a turned part and join the two, as one does to make a part symmetric: of the image's
/// rounding the record has only the net, which is a piece of the same ring all the same. The
/// numbers are the app's; it leaves both seams on the rounding, and on a ball.
test "a rounded rod and a ball joined with their mirror images" {
  let rod = bar(at(0.0, 0.0, 0.0), still.z, 10.0, 8.0)
  let round = as_body(
    @dress.fillet(rod.brep, @dress.EdgePicks::at([at(10.0, 0.0, 8.0)]), 1.5).body,
  )
  for across_x in [true, false] {
    let other = image(round, across_x~)
    inspect(
      app(round, other, Union, 2483.95200422, 1089.5210026),
      content="5 8 5",
    )
    assert_true(
      @boolean.boolean(round.brep, other.brep, Difference).body is None,
    )
  }
  let whole = ball(at(0.0, 0.0, 0.0), 8.0)
  inspect(
    app(whole, image(whole, across_x=true), Union, 2144.66058485, 804.247719319),
    content="2 2 2",
  )
  let cap = as_body(
    run(whole, block(at(-20.0, -20.0, 3.0), at(40.0, 40.0, 30.0)), Difference),
  )
  inspect(
    app(cap, image(cap, across_x=true), Union, 1647.24174803, 725.707902979),
    content="3 4 3",
  )
}

///|
/// Two rings of one height whose highest circles touch each other from within: refused once.
/// The volumes and areas are the app's (which fails at the cut).
/// (Summing the shared area of the two circular rings at each height gives 62.08630664616 too. The
/// surfaces cross at so small an angle that a written curve a hair off tells in the sixth digit.)
test "rings whose crests touch" {
  let low = ring(at(0.0, 0.0, 0.0), 6.0, 1.0)
  let wide = ring(at(0.0, 3.0, -3.0), 9.0, 4.0)
  let (v, s) = @boolean.measure(run(low, wide, Intersection))
  assert_near(v, 62.0863066462, 1.0e-5)
  assert_near(s, 144.412232754, 2.0e-5)
  let (v, s) = @boolean.measure(run(low, wide, Union))
  assert_near(v, 2898.79501368, 1.0e-5)
  assert_near(s, 1513.68129025, 4.0e-5)
  let (v, _) = @boolean.measure(run(low, wide, Difference))
  assert_near(v, 12.0 * PI * PI - 62.0863066462, 1.0e-5)
}

///|
/// A hole takes the rounded end of a band off a ring, its seam with it, and the mirror image has
/// just that piece: the band is whole again, or has two such holes. The numbers are the app's.
test "a band whose seam a hole took is closed by its mirror image" {
  let ring = as_body(
    run(
      ring(at(0.0, 0.0, 0.0), 5.0, 2.0),
      block(at(-20.0, -20.0, 0.5), at(40.0, 40.0, 30.0)),
      Difference,
    ),
  )
  let band = as_body(
    run(ring, block(at(-20.0, -20.0, -30.5), at(40.0, 40.0, 30.0)), Difference),
  )
  let holed = (x : Double, y : Double) => {
    as_body(run(band, bar(at(x, y, -10.0), still.z, 2.4, 19.2), Difference))
  }
  for c in [(6.0, 0.0), (6.0, 0.5), (5.5, 2.0)] {
    let c = holed(c.0, c.1)
    let whole = as_body(run(c, image(c, across_x=true), Union))
    let (v, s) = @boolean.measure(whole.brep)
    assert_near(v, 124.342154801, 1.0e-8)
    assert_near(s, 306.852195219, 1.0e-8)
    // two flat ends, and the two walls, one of them in two parts
    assert_eq(whole.brep.faces.length(), 5)
  }
  let c = holed(5.5, 2.0)
  let (v, s) = @boolean.measure(run(c, image(c, across_x=false), Union))
  assert_near(v, 122.901657004, 1.0e-8)
  assert_near(s, 309.593780844, 1.0e-8)
}

///|
/// A round more than half as wide as its post is a part of a ring that would cut itself, and is
/// worked with as a net. Two such posts of one height touch where the rims of their flat tops
/// cross, with half of the place past the net's edge: refused once. The numbers are the app's.
test "posts of one height with rounds wider than their tops" {
  let post = (x : Double, y : Double, r : Double, h : Double, round : Double) => {
    let rod = bar(at(x, y, 0.0), still.z, r, h)
    as_body(
      @dress.fillet(rod.brep, @dress.EdgePicks::at([at(x + r, y, h)]), round).body,
    )
  }
  let (a, b) = (
    post(0.0, 0.0, 7.5, 11.0, 4.28),
    post(5.1, 0.0, 6.0, 11.0, 1.08),
  )
  inspect(app(a, b, Union, 2253.59146389, 945.290298749), content="8 17 11")
  let (c, d) = (
    post(0.0, 0.0, 4.6, 11.8, 3.7),
    post(-3.6, -2.6, 4.9, 11.8, 1.06),
  )
  inspect(app(c, d, Union, 1269.61978555, 645.350293061), content="8 17 11")
  // the bodies' volumes add up
  for pair in [(a, b), (c, d)] {
    let (a, b) = pair
    let sum = @boolean.measure(a.brep).0 + @boolean.measure(b.brep).0
    let (one, _) = @boolean.measure(run(a, b, Union))
    let (both, _) = @boolean.measure(run(a, b, Intersection))
    let (less, _) = @boolean.measure(run(a, b, Difference))
    assert_near(one + both, sum, 1.0e-5)
    assert_near(less + @boolean.measure(b.brep).0, one, 1.0e-5)
  }
}

///|
test "a ring a hair off touching the edge of a block" {
  // past the edge the ring and the block's side only touch along their crossing line: no edge has
  // to end it. The volumes are exact, by integration in circles about the ring's axis; the app's
  // are the same (it keeps two crumbs of 1e-5 mm more as edges)
  for
    c in [
      (at(-12.9999, 19.0, 3.0), 13.0, 3.0, 19426.7848377),
      (at(-10.0 + 1.0e-4, 19.0, 10.0), 10.0, 2.0, 18018.2079288),
    ] {
    let (o, big, r, volume) = c
    let whole = run(
      block(at(0.0, 0.0, 0.0), at(40.0, 36.0, 12.0)),
      ring(o, big, r),
      Union,
    )
    assert_near(@boolean.measure(whole).0, volume, 1.0e-9 * volume)
  }
}
