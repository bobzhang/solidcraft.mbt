// Not a port: single situations, each with the numbers it must give.

///|
fn at(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn run(a : Body, b : Body, op : @boolean.Op) -> @brep.Brep raise {
  match @boolean.boolean(a.brep, b.brep, op).body {
    Some(b) => b
    None => fail("nothing left")
  }
}

///|
fn as_body(brep : @brep.Brep) -> Body {
  { brep, depth: _ => 0.0, text: "", }
}

///|
/// Faces, edges, vertices, shells and lumps.
fn counts(b : @brep.Brep) -> String {
  "\{b.faces.length()} \{b.edges.length()} \{b.vertices.length()} \{b.shells.length()} \{@boolean.material_regions(b).length()}"
}

///|
fn assert_near(a : Double, b : Double, within : Double) -> Unit raise {
  assert_true((a - b).abs() <= within, msg="\{a}, not \{b}")
}

///|
const PI : Double = 3.141592653589793

///|
test "a hole knows where its faces come from" {
  let plate = block(at(0.0, 0.0, 0.0), at(30.0, 20.0, 10.0))
  let drill = rod(at(10.0, 10.0, -1.0), still.z, 4.0, 12.0)
  let r = @boolean.boolean(plate.brep, drill.brep, Difference)
  guard r.body is Some(b) else { fail("nothing left") }
  inspect(counts(b), content="7 15 10 1 1")
  assert_near(@boolean.measure(b).0, 6000.0 - PI * 160.0, 1.0e-9)
  let from = r.origins.map(o => {
    o.faces.map(f => "\{if f.0 == 0 { "a" } else { "b" }}\{f.1}").join("+")
  })
  // the plate's six faces and the drill's side
  from.sort()
  inspect(from.join(" "), content="a0 a1 a2 a3 a4 a5 b0")
}

///|
test "faces that run on in one plane merge, and tell both origins" {
  let a = block(at(0.0, 0.0, 0.0), at(10.0, 10.0, 10.0))
  let b = block(at(10.0, 0.0, 0.0), at(5.0, 10.0, 10.0))
  let r = @boolean.boolean(a.brep, b.brep, Union)
  guard r.body is Some(c) else { fail("nothing left") }
  inspect(counts(c), content="6 12 8 1 1")
  assert_eq(@boolean.measure(c).0, 1500.0)
  let both = r.origins.filter(o => o.faces.length() == 2)
  inspect(both.length(), content="4")
}

///|
test "a body inside the other leaves a void, and one inside the void is a lump" {
  let a = block(at(0.0, 0.0, 0.0), at(10.0, 10.0, 10.0))
  let hollow = run(a, ball(at(5.0, 5.0, 5.0), 3.0), Difference)
  inspect(counts(hollow), content="7 13 10 2 1")
  let ball_volume = r => 4.0 / 3.0 * PI * r * r * r
  assert_near(@boolean.measure(hollow).0, 1000.0 - ball_volume(3.0), 1.0e-9)
  let pit = ball(at(5.0, 5.0, 5.0), 1.0)
  let both = run(as_body(hollow), pit, Union)
  inspect(counts(both), content="8 14 12 3 2")
  let lumps = @boolean.lumps(both)
  inspect(
    lumps.map(l => counts(l.brep)).join(", "),
    content="7 13 10 2 1, 1 1 2 1 1",
  )
  assert_near(@boolean.measure(lumps[1].brep).0, ball_volume(1.0), 1.0e-12)
  // filling the void gives the box back
  let full = run(as_body(hollow), ball(at(5.0, 5.0, 5.0), 3.0), Union)
  inspect(counts(full), content="6 12 8 1 1")
}

///|
test "bodies apart" {
  let a = block(at(0.0, 0.0, 0.0), at(1.0, 1.0, 1.0))
  let b = block(at(5.0, 0.0, 0.0), at(1.0, 1.0, 1.0))
  inspect(counts(run(a, b, Union)), content="12 24 16 2 2")
  assert_true(@boolean.boolean(a.brep, b.brep, Intersection).body is None)
  assert_true(@boolean.boolean(a.brep, a.brep, Difference).body is None)
  assert_eq(run(a, b, Difference), a.brep)
  assert_eq(run(a, a, Intersection), a.brep)
  assert_eq(run(a, a, Union), a.brep)
}

///|
test "touching along an edge or at a corner joins nothing" {
  let a = block(at(0.0, 0.0, 0.0), at(1.0, 1.0, 1.0))
  for b in [at(1.0, 1.0, 0.0), at(1.0, 1.0, 1.0)] {
    let b = block(b, at(1.0, 1.0, 1.0))
    let c = run(a, b, Union)
    inspect(counts(c), content="12 24 16 2 2")
    assert_near(@boolean.measure(c).0, 2.0, 1.0e-15)
    assert_true(@boolean.boolean(a.brep, b.brep, Intersection).body is None)
    assert_eq(run(a, b, Difference), a.brep)
  }
}

///|
test "a cut in two, taken apart and put together" {
  let a = block(at(0.0, 0.0, 0.0), at(30.0, 20.0, 10.0))
  let b = run(a, block(at(13.0, -5.0, -5.0), at(4.0, 40.0, 40.0)), Difference)
  inspect(counts(b), content="12 24 16 2 2")
  let lumps = @boolean.lumps(b)
  inspect(lumps.length(), content="2")
  for l in lumps {
    inspect(counts(l.brep), content="6 12 8 1 1")
    assert_eq(@boolean.measure(l.brep).0, 2600.0)
  }
  let whole = @boolean.compound(lumps.map(l => l.brep))
  inspect(counts(whole.brep), content="12 24 16 2 2")
  assert_eq(@boolean.measure(whole.brep).0, 5200.0)
  let regions = @boolean.material_regions(b)
  assert_eq(@boolean.part(b, regions).brep.faces.length(), 12)
  let e = try @boolean.part(b, [9]) catch {
    BadOperand(_) => "bad"
    _ => "other"
  } noraise {
    _ => "none"
  }
  inspect(e, content="bad")
}

///|
test "coaxial cylinders become one, wherever their seams are" {
  let a = rod(at(0.0, 0.0, 0.0), still.z, 2.0, 3.0)
  for th in [0.3, 1.7, 3.0, 4.5, 6.0] {
    let (s, c) = @det.sin_cos(th)
    let turn = {
      x: at(c, s, 0.0),
      y: at(-s, c, 0.0),
      z: still.z,
      at: at(0.0, 0.0, 0.0),
    }
    let b = rod(at(0.0, 0.0, 3.0), still.z, 2.0, 2.0).moved(turn)
    let u = run(a, b, Union)
    // one side and two caps; the second's own seam is gone, one end vertex of it stays (as
    // in the app's kernel)
    inspect(counts(u), content="3 4 3 1 1")
    assert_near(@boolean.measure(u).0, 20.0 * PI, 1.0e-12)
    assert_true(@boolean.boolean(a.brep, b.brep, Intersection).body is None)
    let c = rod(at(0.0, 0.0, 1.0), still.z, 2.0, 4.0).moved(turn)
    let u = run(a, c, Union)
    assert_near(@boolean.measure(u).0, 20.0 * PI, 1.0e-12)
    let i = run(a, c, Intersection)
    assert_near(@boolean.measure(i).0, 8.0 * PI, 1.0e-12)
  }
}

///|
test "a cut that all but goes through a sphere's poles" {
  // the quadrature must not miss the turn about the pole
  for d in [1.0e-4, 1.0e-3, 1.0e-2, 0.1, 1.0] {
    let b = ball(at(0.0, 0.0, 0.0), 3.0)
    let half = run(
      b,
      block(at(d, -5.0, -5.0), at(9.0, 10.0, 10.0)),
      Intersection,
    )
    let h = 3.0 - d
    let (v, a) = @boolean.measure(half)
    assert_near(v, PI * h * h * (9.0 - h) / 3.0, 1.0e-10)
    assert_near(a, 6.0 * PI * h + PI * (9.0 - d * d), 1.0e-10)
  }
}

///|
test "a cut that all but goes through a cone's apex" {
  for d in [1.0e-4, 1.0e-2, 0.5] {
    let cone : Body = as_body(
      @primitives.make_cone(at(0.0, 0.0, 0.0), still.z, 3.0, 0.0, 4.0).brep,
    )
    let tool = block(at(d, -5.0, -5.0), at(9.0, 10.0, 10.0))
    let (v, _) = @boolean.measure(cone.brep)
    assert_near(v, 12.0 * PI, 1.0e-12)
    // (the cut's edge, a hyperbola, is a fitted spline: at most 1e-6 off both surfaces,
    // over a length of about 10)
    let some = @boolean.measure(run(cone, tool, Intersection)).0
    let rest = @boolean.measure(run(cone, tool, Difference)).0
    assert_near(some + rest, v, 1.0e-6)
    // the slab between the axis and the cut is d times the triangle of 12, to first order
    assert_true((0.5 * v - some - 12.0 * d).abs() <= 6.0 * d * d + 1.0e-6)
  }
}

///|
test "the same cut again changes nothing" {
  // the ball's seam runs across the hollow and leaves it in two faces, which stay two
  let a = block(at(0.0, 0.0, 0.0), at(4.0, 4.0, 4.0))
  let b = ball(at(0.0, 2.0, 2.0), 1.5)
  let once = run(a, b, Difference)
  let twice = run(as_body(once), b, Difference)
  assert_eq(counts(twice), counts(once))
  assert_near(@boolean.measure(once).0, 64.0 - PI * 2.25, 1.0e-12)
  assert_near(@boolean.measure(twice).0, 64.0 - PI * 2.25, 1.0e-12)
}

///|
test "a crossing that starts at a pole, along the seam" {
  let a = rod(at(1.0, 0.0, -4.0), still.x, 4.0, 6.0)
  let b = ball(at(1.0, -4.0, 0.0), 4.0)
  let rng = { state: 9, }
  inspect(rng.check_pair(a, b), content="")
  inspect(counts(run(a, b, Union)), content="4 7 5 1 1")
}

///|
test "a plate with many holes, one after another" {
  let n = 6
  let size = 10.0 * n.to_double()
  let mut plate = block(at(0.0, 0.0, 0.0), at(size, size, 5.0))
  for i in 0..<n {
    for j in 0..<n {
      let c = at(5.0 + 10.0 * i.to_double(), 5.0 + 10.0 * j.to_double(), -1.0)
      plate = as_body(run(plate, rod(c, still.z, 3.0, 7.0), Difference))
    }
  }
  inspect(counts(plate.brep), content="42 120 80 1 1")
  assert_near(
    @boolean.measure(plate.brep).0,
    size * size * 5.0 - 36.0 * PI * 45.0,
    1.0e-9,
  )
}

///|
test "results are records like any other" {
  let a = block(at(0.0, 0.0, 0.0), at(8.0, 8.0, 8.0))
  let b = run(a, ball(at(8.0, 8.0, 8.0), 3.0), Difference)
  let c = run(
    as_body(b),
    rod(at(4.0, -1.0, 4.0), still.y, 2.0, 12.0),
    Difference,
  )
  let text = c.to_json().stringify()
  assert_eq(@brep.Brep::from_json(@json.parse(text)), c)
}

///|
test "what isn't covered is refused in words" {
  let ring = as_body(@primitives.make_torus(at(0.0, 0.0, 0.0), 5.0, 1.0).brep)
  let a = block(at(0.0, 0.0, -2.0), at(9.0, 9.0, 4.0))
  let bent = {
    ..a.brep,
    edges: a.brep.edges.mapi((i, e) => {
      if i == 0 {
        let (p, q) = (
          a.brep.vertices[e.vertices.0].point,
          a.brep.vertices[e.vertices.1].point,
        )
        {
          ..e,
          curve: Polyline(points=[p, (p + q).scale(0.5), q]),
          nurbs: None,
        }
      } else {
        e
      }
    }),
  }
  let e = try @boolean.boolean(bent, ring.brep, Union) catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
  assert_true(e.has_prefix("boolean: not covered yet: "), msg=e)
  // a torus out of reach is no matter
  let far = block(at(20.0, 0.0, -2.0), at(9.0, 9.0, 4.0))
  inspect(counts(run(far, ring, Union)).split(" ").to_array()[0], content="7")
  let nan = { ..a.brep, tolerance: @double.not_a_number, }
  let e = try @boolean.boolean(nan, a.brep, Union) catch {
    BadOperand(_) => "bad"
    e => e.to_string()
  } noraise {
    _ => "made"
  }
  inspect(e, content="bad")
}

///|
test "a quarter of a ring out of a block" {
  // (refused until the engine knew tori)
  let ring = as_body(@primitives.make_torus(at(0.0, 0.0, 0.0), 5.0, 1.0).brep)
  let a = block(at(0.0, 0.0, -2.0), at(9.0, 9.0, 4.0))
  let quarter = 2.0 * PI * PI * 5.0 / 4.0
  let skin = 4.0 * PI * PI * 5.0 / 4.0
  let cut = @boolean.measure(run(a, ring, Difference))
  assert_near(cut.0, 324.0 - quarter, 1.0e-9)
  assert_near(cut.1, 306.0 - 2.0 * PI + skin, 1.0e-9)
  let both = @boolean.measure(run(a, ring, Intersection))
  assert_near(both.0, quarter, 1.0e-9)
  assert_near(both.1, 2.0 * PI + skin, 1.0e-9)
  let all = @boolean.measure(run(a, ring, Union))
  assert_near(all.0, 324.0 + 3.0 * quarter, 1.0e-9)
  assert_near(all.1, 306.0 - 2.0 * PI + 3.0 * skin, 1.0e-9)
}

///|
/// Changes one number (or one flag, or one list's length) somewhere in a record.
fn Rng::damage(self : Rng, j : Json) -> Json {
  match j {
    Object(m) if m.length() > 0 => {
      let at = (self.next() * m.length().to_double()).to_int()
      let out = Map([])
      let mut i = 0
      for k, v in m {
        out[k] = if i == at { self.damage(v) } else { v }
        i += 1
      }
      Json::object(out)
    }
    Array(l) if l.length() > 0 => {
      let at = (self.next() * l.length().to_double()).to_int()
      if self.next() < 0.01 {
        let l = l.copy()
        l.remove(at) |> ignore
        Json::array(l)
      } else {
        Json::array(l.mapi((i, v) => if i == at { self.damage(v) } else { v }))
      }
    }
    Number(x, ..) => {
      let odd = [
        0.0, 1.0, -1.0, 2.0, 1.0e-300, 1.0e300, 1.0e9, -1.0e9, 1.0e-5, 0.5, 3.0,
        2147483647.0,
      ]
      let k = self.next()
      Json::number(
        if k < 0.4 {
          odd[(self.next() * 12.0).to_int()]
        } else if k < 0.7 {
          x + self.whole(-2, 2)
        } else {
          x * (1.0 + self.between(-1.0e-3, 1.0e-3))
        },
      )
    }
    True => Json::boolean(false)
    False => Json::boolean(true)
    _ => j
  }
}

///|
test "damaged records are refused or give a sound body, and never stop the program" {
  let rng = { state: 7, }
  let a = block(at(0.0, 0.0, 0.0), at(4.0, 4.0, 4.0))
  let c = rod(at(1.0, 1.0, 1.0), still.z, 2.0, 6.0)
  let whole = [
    a,
    c,
    ball(at(2.0, 2.0, 2.0), 2.0),
    taper(at(1.0, 1.0, -1.0), 2.0, 1.0, 4.0),
    as_body(run(a, c, Union)),
    as_body(run(a, ball(at(4.0, 4.0, 4.0), 2.0), Difference)),
  ]
  let json = whole.map(b => b.brep.to_json())
  let mut read = 0
  let mut made = 0
  for _ in 0..<2500 {
    let k = (rng.next() * 6.0).to_int()
    let mut j = json[k]
    for _ in 0..<(1 + (rng.next() * 2.0).to_int()) {
      j = rng.damage(j)
    }
    let b = @brep.Brep::from_json(j) catch { _ => continue }
    read += 1
    let other = whole[(rng.next() * 6.0).to_int()].brep
    let op : @boolean.Op = if rng.next() < 0.5 { Union } else { Difference }
    let r = try {
      if rng.next() < 0.5 {
        @boolean.boolean(b, other, op)
      } else {
        @boolean.boolean(other, b, op)
      }
    } catch {
      _ => continue
    }
    if r.body is Some(b) {
      b.validate()
      let (v, _) = @boolean.measure(b)
      assert_true(v > 0.0)
      made += 1
    }
  }
  assert_true(read > 500 && made > 100, msg="\{read} read, \{made} made")
}

///|
/// What the closed curve of `spline_column` encloses: 574/5, by Green's formula on its cubics.
const SPLINE_AREA : Double = 114.8

///|
/// A smooth closed curve through four points of a plane, swept from it over `height`.
fn spline_column(plane : @values.Plane, height : Double) -> Body raise {
  let p : Array[@values.Vec2] = [
    { x: 25.0, y: 5.0, },
    { x: 35.0, y: 6.0, },
    { x: 36.0, y: 15.0, },
    { x: 27.0, y: 14.0, },
  ]
  let segs = Array::makei(4, i => {
    let (a, b) = (p[(i + 3) % 4], p[i])
    let (c, d) = (p[(i + 1) % 4], p[(i + 2) % 4])
    @values.Seg2::Cubic(
      p0=b,
      p1=b + (c - a).scale(1.0 / 6.0),
      p2=c - (d - b).scale(1.0 / 6.0),
      p3=c,
    )
  })
  let (lo, hi) = if height < 0.0 { (height, 0.0) } else { (0.0, height) }
  as_body(
    @extrude.extrude_region(plane, { outer: { segs, }, holes: [], }, lo, hi, one_curve=(
      _,
      _,
    ) => true).brep,
  )
}

///|
test "a pocket the shape of a closed spline" {
  let plate = block(at(0.0, 0.0, 0.0), at(60.0, 40.0, 20.0))
  let side : @values.Plane = {
    origin: at(60.0, 0.0, 0.0),
    x: still.y,
    y: still.z,
  }
  let b = run(plate, spline_column(side, -8.0), Difference)
  // the wall and the floor; a rim each, and the wall's seam
  inspect(counts(b), content="8 15 10 1 1")
  assert_near(@boolean.measure(b).0, 48000.0 - 8.0 * SPLINE_AREA, 1.0e-8)
  // straight through, the wall runs from side to side
  let through = run(
    plate,
    spline_column({ ..side, origin: at(65.0, 0.0, 0.0), }, -70.0),
    Difference,
  )
  inspect(counts(through), content="7 15 10 1 1")
  assert_near(@boolean.measure(through).0, 48000.0 - 60.0 * SPLINE_AREA, 1.0e-8)
  // and the column between the two sides is what that took away
  let core = run(
    plate,
    spline_column({ ..side, origin: at(65.0, 0.0, 0.0), }, -70.0),
    Intersection,
  )
  inspect(counts(core), content="3 3 2 1 1")
  assert_near(@boolean.measure(core).0, 60.0 * SPLINE_AREA, 1.0e-8)
  // stacked, the walls are one again: two rods with their seams in line have one seam (as in
  // the app's kernel), these columns two pieces of it
  let rods = run(
    rod(at(0.0, 0.0, 0.0), still.z, 3.0, 5.0),
    rod(at(0.0, 0.0, 5.0), still.z, 3.0, 7.0),
    Union,
  )
  inspect(counts(rods), content="3 3 2 1 1")
  let low = spline_column(side, 5.0)
  let high = spline_column({ ..side, origin: at(65.0, 0.0, 0.0), }, 7.0)
  let both = run(low, high, Union)
  inspect(counts(both), content="3 4 3 1 1")
  assert_near(@boolean.measure(both).0, 12.0 * SPLINE_AREA, 1.0e-8)
}

///|
test "spline walls cut at random" {
  let rng = { state: 41, }
  let column = spline_column(@values.plane_xy, 12.0)
  let (va, _) = @boolean.measure(column.brep)
  assert_near(va, 12.0 * SPLINE_AREA, 1.0e-8)
  let mut cut = 0
  for k in 0..<45 {
    let c = at(
      rng.between(24.0, 37.0),
      rng.between(4.0, 16.0),
      rng.between(0.0, 12.0),
    )
    let way = at(
      rng.between(-1.0, 1.0),
      rng.between(-1.0, 1.0),
      rng.between(-1.0, 1.0),
    )
    let b = match k % 5 {
      0 => block(c, at(20.0, 20.0, 20.0))
      1 => rod(c, way, rng.between(1.0, 6.0), 25.0)
      2 => rod(c, still.z, rng.between(1.0, 6.0), 25.0)
      3 => ball(c, rng.between(1.0, 8.0))
      _ =>
        spline_column(
          { ..@values.plane_xy, origin: at(c.x - 27.0, c.y - 11.0, c.z), },
          9.0,
        )
    }
    let (vb, _) = @boolean.measure(b.brep)
    let size = (op : @boolean.Op) => {
      match @boolean.boolean(column.brep, b.brep, op).body {
        Some(x) => {
          x.validate()
          @boolean.measure(x).0
        }
        None => 0.0
      }
    }
    let common = size(Intersection)
    assert_near(size(Union) + common, va + vb, 2.0e-8 * (va + vb))
    assert_near(size(Difference) + common, va, 2.0e-8 * (va + vb))
    if common > 0.0 && common < va {
      cut += 1
    }
  }
  assert_true(cut > 30, msg="\{cut} cut")
}

///|
test "balls that overlap by less than the tolerance join at the rim of the lens" {
  let h = 1.0e-5
  let two = run(
    ball(at(0.0, 0.0, 0.0), 5.0),
    ball(at(0.0, 10.0 - h, 0.0), 5.0),
    Union,
  )
  assert_eq(two.shells.length(), 1)
  assert_eq(two.faces.length(), 2)
  let v = 2.0 * 4.0 / 3.0 * PI * 125.0 - PI * (20.0 - h) * h * h / 12.0
  assert_near(@boolean.measure(two).0, v, 1.0e-12 * v)
  // apart by the same, they stay two
  let apart = run(
    ball(at(0.0, 0.0, 0.0), 5.0),
    ball(at(0.0, 10.0 + h, 0.0), 5.0),
    Union,
  )
  assert_eq(apart.shells.length(), 2)
}

///|
test "a trough that touches the bottom, partly filled, leaves no slit in the bottom" {
  let trough = rod(at(109.0, 2.0, 100.0), still.y, 100.0, 86.0)
  let left = run(
    block(at(20.0, 0.0, 0.0), at(89.0, 90.0, 25.0)),
    trough,
    Difference,
  )
  let right = run(
    block(at(109.0, 0.0, 0.0), at(89.0, 90.0, 25.0)),
    trough,
    Difference,
  )
  let cradle = run(as_body(left), as_body(right), Union)
  // two halves of the trough, which meet in one edge; the bottom touches itself there
  inspect(counts(cradle), content="10 22 14 1 1")
  let fill = block(at(20.0, 20.0, 0.0), at(178.0, 50.0, 25.0))
  let b = run(as_body(cradle), fill, Union)
  // two pockets of four faces and nine edges each
  inspect(counts(b), content="14 30 20 1 1")
  let segment = 7227.342478134157 - 75.0 * 66.14378277661476
  assert_near(
    @boolean.measure(b).0,
    178.0 * 90.0 * 25.0 - 36.0 * segment,
    1.0e-6,
  )
}

///|
test "rods end to end, however their seams lie" {
  // the first's seam runs on over the second's wall, or is the second's own
  let a = rod(at(0.0, 0.0, 0.0), still.z, 3.0, 10.0)
  for turn in [0.0, 0.3, 0.5 * PI, PI, 1.5 * PI] {
    let (s, c) = @det.sin_cos(turn)
    let m : Motion = {
      x: at(c, s, 0.0),
      y: at(-s, c, 0.0),
      z: still.z,
      at: at(0.0, 0.0, 10.0),
    }
    let b = rod(at(0.0, 0.0, 0.0), still.z, 3.0, 7.0).moved(m)
    for pair in [(a, b), (b, a)] {
      let whole = run(pair.0, pair.1, Union)
      // as the app shows them
      let c = @counts.merged(whole)
      assert_eq((c.faces, c.edges, c.vertices), (3, 3, 2))
      assert_near(@boolean.measure(whole).0, PI * 9.0 * 17.0, 1.0e-9)
    }
  }
}

///|
test "a face that lies wholly inside the one it merges with is told of too" {
  let up = @values.vec3(0.0, 0.0, 1.0)
  let small = rod(at(0.0, 0.0, 0.0), up, 5.0, 10.0)
  let big = rod(at(0.0, 0.0, 0.0), up, 9.0, 10.0)
  let r = @boolean.boolean(small.brep, big.brep, Union)
  let two = r.origins.filter(o => {
    o.faces.iter().any(f => f.0 == 0) && o.faces.iter().any(f => f.0 == 1)
  })
  assert_eq((r.origins.length(), two.length()), (3, 2))
  // and only by the piece it lies in: the groove parts the top in two
  let slot = block(at(-1.0, -20.0, 5.0), at(2.0, 40.0, 10.0))
  let post = block(at(3.0, -1.0, 0.0), at(2.0, 2.0, 10.0))
  let plate = run(
    block(at(-9.0, -9.0, 0.0), at(18.0, 18.0, 10.0)),
    slot,
    Difference,
  )
  let r = @boolean.boolean(post.brep, plate, Union)
  let two = r.origins.filter(o => {
    o.faces.iter().any(f => f.0 == 0) && o.faces.iter().any(f => f.0 == 1)
  })
  // the top beside the post and the bottom
  assert_eq(two.length(), 2)
}

///|
test "a cone's skin a fiftieth thick, cut by a block" {
  // the plane's cuts are bent strips narrower than the chords of their sides are off
  let from = at(2.73, -2.93, 2.1)
  let outer = @primitives.make_cone(from, still.z, 12.21, 3.18, 21.57).brep
  let inner = @primitives.make_cone(from, still.z, 12.19, 3.16, 21.57).brep
  let block = block(at(6.38, -7.7, 4.05), at(5.16, 12.25, 4.49))
  let volume = (a : @brep.Brep) => {
    @boolean.measure(run(as_body(a), block, Intersection)).0
  }
  let skin = run(as_body(outer), as_body(inner), Difference)
  assert_near(volume(skin), volume(outer) - volume(inner), 1.0e-7)
}

///|
test "a hollow ball with a thin wall, cut flat near its top" {
  // two circles 0.014 apart: chords across the outer one reach into the inner one
  let middle = at(-3.0, 2.7, -1.0)
  let ball = (r : Double) => as_body(@primitives.make_sphere(middle, r).brep)
  let shell = run(ball(5.58), ball(5.575), Difference)
  let cap = block(at(-12.0, -8.0, 3.85), at(20.0, 20.0, 10.0))
  let below = @boolean.measure(run(as_body(shell), cap, Difference)).0
  let above = @boolean.measure(run(as_body(shell), cap, Intersection)).0
  // a cap of height h: pi h^2 (3 r - h) / 3
  let part = (r : Double) => {
    let h = r - 4.85
    PI * h * h * (3.0 * r - h) / 3.0
  }
  assert_near(above, part(5.58) - part(5.575), 1.0e-9)
  assert_near(above + below, @boolean.measure(shell).0, 1.0e-9)
}

///|
test "blocks and rods on one grid, where edges lie along the lines rods touch in" {
  let (x, y, z) = (still.x, still.y, still.z)
  let all = (first : Body, steps : Array[(@boolean.Op, Body)]) => {
    let mut b = first
    for s in steps {
      b = as_body(run(b, s.1, s.0))
    }
    b
  }
  let pairs : Array[(Body, Body)] = [
    // a rod touches the block above in a line, and a third has its edge there
    (
      all(rod(at(2.0, 1.0, 1.0), x, 1.0, 2.0), [
        (Union, block(at(1.0, 2.0, 0.0), at(4.0, 3.0, 2.0))),
      ]),
      all(block(at(3.0, 2.0, 3.0), at(3.0, 2.0, 2.0)), [
        (Union, block(at(0.0, 2.0, 0.0), at(4.0, 2.0, 1.0))),
        (Union, block(at(2.0, 3.0, 1.0), at(2.0, 2.0, 2.0))),
      ]),
    ),
    // walls that touch flatter than any circle does
    (
      all(rod(at(3.0, 3.0, 5.0), y, 3.0, 5.0), [
        (Union, block(at(2.0, 0.0, 3.0), at(4.0, 1.0, 2.0))),
        (Union, rod(at(4.0, 5.0, 1.0), z, 1.0, 5.0)),
        (Difference, block(at(4.0, 2.0, 0.0), at(2.0, 3.0, 1.0))),
      ]),
      all(block(at(3.0, 4.0, 2.0), at(3.0, 1.0, 2.0)), [
        (Difference, block(at(4.0, 3.0, 3.0), at(1.0, 3.0, 4.0))),
        (Difference, rod(at(1.0, 3.0, 2.0), y, 3.0, 5.0)),
      ]),
    ),
    (
      all(rod(at(5.0, 5.0, 5.0), y, 3.0, 4.0), [
        (Union, rod(at(4.0, 2.0, 5.0), x, 1.0, 1.0)),
      ]),
      all(block(at(3.0, 3.0, 1.0), at(2.0, 1.0, 2.0)), [
        (Union, rod(at(4.0, 4.0, 2.0), z, 1.0, 5.0)),
        (Union, rod(at(1.0, 4.0, 3.0), y, 3.0, 2.0)),
      ]),
    ),
  ]
  for p in pairs {
    let v = (a : @brep.Brep) => @boolean.measure(a).0
    let (a, b) = p
    let (one, two) = (v(a.brep), v(b.brep))
    let both = v(run(a, b, Union))
    let common = v(run(a, b, Intersection))
    let rest = v(run(a, b, Difference))
    assert_near(both + common, one + two, 1.0e-8 * (one + two))
    assert_near(rest + common, one, 1.0e-8 * one)
  }
}

///|
test "a bore that comes out just beside the line it touches the top in" {
  // (the crumb beyond that line would be 0.004 wide and 4e-6 thick)
  let post = as_body(
    run(
      block(at(0.0, 0.0, 0.0), at(47.5, 55.0, 5.0)),
      rod(at(47.5, 37.5, 0.0), still.z, 7.5, 17.5),
      Union,
    ),
  )
  inspect(
    app(
      post,
      rod(at(54.995646772172904, 15.0, 15.0), still.y, 2.5, 22.5),
      Difference,
      15678.063268,
      7075.39437974,
    ),
    // (12 31 21 in the app; with seams left out of the count both have 11 27 18)
    content="12 30 20",
  )
}

///|
test "a rod that touches a block along its edge has that line too" {
  // (counts of both bodies together, before seams are left out)
  let seen = [false, true].map(middle => {
    let y = if middle { -5.0 } else { 0.0 }
    let b = block(at(-10.0, y, 0.0), at(18.0, 10.0, 12.0))
    [(-2.0, 5.0), (2.0, 5.0), (-2.0, 20.0)].map(z => {
      let r = rod(at(12.0, 0.0, z.0), still.z, 4.0, z.1)
      let volume = 2160.0 + 16.0 * PI * z.1
      app(b, r, Union, volume, 1032.0 + 32.0 * PI + 8.0 * PI * z.1)
    })
  })
  // the rod's end is on the edge's side, both are, or neither
  debug_inspect(
    seen,
    content=(
      #|[
      #|  ["9 18 13", "10 20 14", "9 15 10"],
      #|  ["9 19 14", "10 18 12", "9 15 10"],
      #|]
    ),
  )
}

///|
/// A rod about the z axis whose top leans, as a pipe's end does at a mitre: `h (1 + s x)` high.
/// Its side's net runs from the level rim to the leaning one.
fn mitred(r : Double, h : Double, s : Double) -> Body raise {
  let b = rod(at(0.0, 0.0, 0.0), still.z, r, h).brep
  let up = (p : @values.Vec3) => at(p.x, p.y, p.z * (1.0 + s * p.x))
  let mut top : @brep.Curve? = None
  let faces = b.faces.map(f => {
    match (f.surface, f.nurbs) {
      (Cylinder(..), Some(RationalSpline(u_knots~, v_knots~, homogeneous=rows))) => {
        let rows = rows.map(row => {
          row.map(q => {
            let p = up(at(q.x / q.w, q.y / q.w, q.z / q.w))
            ({ x: q.x, y: q.y, z: p.z * q.w, w: q.w, } : @geom.HPoint)
          })
        })
        top = Some(
          RationalSpline(knots=u_knots, homogeneous=rows.map(row => row[1])),
        )
        {
          ..f,
          nurbs: Some(RationalSpline(u_knots~, v_knots~, homogeneous=rows)),
        }
      }
      (Plane(origin~, u_axis~, v_axis~), _) =>
        {
          ..f,
          surface: PlaneThrough(
            origin=up(origin),
            u_point=up(origin + u_axis),
            v_point=up(origin + v_axis),
          ),
        }
      _ => fail("a rod's face")
    }
  })
  let edges = b.edges.map(e => {
    match e.curve {
      Line(start~, end~) =>
        { ..e, curve: @brep.Curve::Line(start=up(start), end=up(end)), }
      _ =>
        if b.vertices[e.vertices.0].point.z > 0.0 && top is Some(c) {
          { ..e, curve: c, nurbs: None, }
        } else {
          e
        }
    }
  })
  let vertices = b.vertices.map(v => { ..v, point: up(v.point), })
  as_body({ ..b, faces, edges, vertices, })
}

///|
test "a rod with a mitred end is a cylinder like any other" {
  let (r, h, s) = (3.0, 8.0, 0.2)
  let pipe = mitred(r, h, s)
  let area = PI * r * r
  let lean = (1.0 + h * h * s * s).sqrt()
  let side = 2.0 * PI * r * h
  let (v, a) = @boolean.measure(pipe.brep)
  assert_near(v / (area * h), 1.0, 1.0e-12)
  assert_near(a / (area * (1.0 + lean) + side), 1.0, 1.0e-12)
  // cut across below the lean, and lengthwise through the axis
  inspect(
    app(
      pipe,
      block(at(-9.0, -9.0, 2.0), at(18.0, 18.0, 20.0)),
      Difference,
      area * 2.0,
      2.0 * area + 4.0 * PI * r,
    ),
    content="3 3 2",
  )
  inspect(
    app(
      pipe,
      block(at(0.0, -9.0, -1.0), at(9.0, 18.0, 20.0)),
      Intersection,
      h * (0.5 * area + s * 2.0 / 3.0 * r * r * r),
      0.5 * area * (1.0 + lean) + 2.0 * r * h + r * h * (PI + 2.0 * s * r),
    ),
    content="5 9 6",
  )
  // through the leaning rim, along the axis and across it
  for
    tool in [
      ball(at(3.0, 0.5, 12.0), 2.0),
      rod(at(2.0, 1.0, -1.0), still.z, 1.5, 20.0),
      rod(at(1.0, -9.0, 8.5), still.y, 1.5, 18.0),
      block(at(1.0, 1.0, 5.0), at(9.0, 9.0, 3.0)),
    ] {
    let mut sum = 0.0
    for op in [@boolean.Op::Difference, Intersection] {
      let part = run(pipe, tool, op)
      assert_true(agree(part))
      sum += @boolean.measure(part).0
    }
    assert_near(sum / v, 1.0, 1.0e-9)
    assert_true(agree(run(pipe, tool, Union)))
  }
}

///|
/// The counts are the app's for these very bodies, all but the first two ways with the rod
/// turned by a quarter or more: there it leaves two edges over (3 5 4), or its own check
/// refuses the result; the volume is known.
test "a part of a rod joined to a whole one is part of its wall" {
  let part = run(
    rod(at(0.0, 0.0, 0.0), still.z, 6.0, 8.0),
    block(at(0.0, -10.0, -1.0), at(20.0, 20.0, 20.0)),
    Intersection,
  )
  let half = PI * 36.0 / 2.0
  for turn in [0.0, 0.3, 0.5 * PI, PI, 1.5 * PI, 6.0] {
    let (s, c) = @det.sin_cos(turn)
    let whole = (low : Double, high : Double) => {
      let r = rod(at(0.0, 0.0, 0.0), still.z, 6.0, high - low)
      r.moved({
        x: at(c, s, 0.0),
        y: at(-s, c, 0.0),
        z: still.z,
        at: at(0.0, 0.0, low),
      })
    }
    for
      way in [
        (0.0, 12.0, 24.0 * half, (3, 3, 2)),
        (-3.0, 13.0, 32.0 * half, (3, 3, 2)),
        // the whole rod's seam lies on the part's wall, or beside it
        (
          2.0,
          6.0,
          12.0 * half,
          if c > 1.0e-9 || turn > 4.0 {
            (7, 15, 10)
          } else {
            (7, 12, 8)
          },
        ),
      ] {
      let (low, high, volume, want) = way
      let got = @boolean.boolean(part, whole(low, high).brep, Union)
      guard got.body is Some(b) else { fail("nothing left") }
      let n = @counts.merged(b)
      assert_eq((n.faces, n.edges, n.vertices), want)
      assert_near(@boolean.measure(b).0, volume, 1.0e-9)
    }
  }
}

///|
test "two parts of a rod that both leave the other's gap open" {
  // a rod with a flat cut off, and another turned by half a turn: neither wall holds the other
  let flat = (side : Double, low : Double) => {
    let r = rod(at(0.0, 0.0, low), still.z, 6.0, 8.0)
    let x = if side > 0.0 { 5.5 } else { -15.5 }
    run(r, block(at(x, -10.0, low - 1.0), at(10.0, 20.0, 10.0)), Difference)
  }
  let (a, b) = (flat(1.0, 0.0), flat(-1.0, 5.0))
  let one = @boolean.measure(a).0
  let r = @boolean.boolean(a, b, Union)
  guard r.body is Some(both) else { fail("nothing left") }
  let n = @counts.merged(both)
  assert_eq((n.faces, n.edges, n.vertices), (7, 15, 10))
  // where both are, both flats are cut
  let shared = 3.0 * (PI * 36.0 - 2.0 * (PI * 36.0 - one / 8.0))
  assert_near(@boolean.measure(both).0, 2.0 * one - shared, 1.0e-9)
}

///|
/// (the app's kernel counts: 3 3 2 for all of these)
test "vertices that nothing meets at any more are gone" {
  // two rods side by side, touching along a line, are joined, which marks both rims there; what
  // is left of the first has whole rims again
  let first = rod(at(0.0, 0.0, 0.0), still.z, 1.0, 2.0)
  let pair = run(first, rod(at(2.0, 0.0, 0.0), still.z, 1.0, 2.0), Union)
  let one = run(as_body(pair), first, Intersection)
  inspect(counts(one), content="3 3 2 1 1")
  assert_near(@boolean.measure(one).0, 2.0 * PI, 1.0e-9)
  // two rods end to end, with their seams in line: one seam, not two in a row
  let low = rod(at(0.0, 0.0, 0.0), still.z, 3.0, 10.0)
  let long = run(low, rod(at(0.0, 0.0, 10.0), still.z, 3.0, 7.0), Union)
  inspect(counts(long), content="3 3 2 1 1")
}

///|
test "a blind hole deepened by a rod of its own radius, however their seams lie" {
  // the hole's seam runs on over the rod's wall, and over the rim the rod makes in the bottom
  let block = block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 12.0))
  let blind = run(
    block,
    rod(at(10.0, 10.0, 6.0), still.z, 4.0, 6.0),
    Difference,
  )
  for turn in [0.0, 0.3, 0.5 * PI, 0.8 * PI, PI, 1.5 * PI] {
    let (s, c) = @det.sin_cos(turn)
    let m : Motion = {
      x: at(c, s, 0.0),
      y: at(-s, c, 0.0),
      z: still.z,
      at: at(10.0, 10.0, 0.0),
    }
    // up to its bottom, into it, and all the way
    for top in [6.0, 8.0, 12.0, 14.0] {
      let deep = rod(at(0.0, 0.0, -4.0), still.z, 4.0, top + 4.0).moved(m)
      let left = run(as_body(blind), deep, Difference)
      let c = @counts.merged(left)
      assert_eq((c.faces, c.edges, c.vertices), (7, 15, 10))
      assert_near(@boolean.measure(left).0, 4800.0 - PI * 192.0, 1.0e-9)
    }
  }
}

///|
test "a rod through two holes in line, of its own radius, whose seams differ" {
  // the web between them goes, and the three walls are one with one seam
  // (the app keeps a loose piece of the first hole's seam besides: 7 17 12)
  let mut plate = block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 8.0))
  let turned = (turn : Double, z : Double, h : Double) => {
    let (s, c) = @det.sin_cos(turn)
    rod(at(0.0, 0.0, 0.0), still.z, 3.0, h).moved({
      x: at(c, s, 0.0),
      y: at(-s, c, 0.0),
      z: still.z,
      at: at(10.0, 10.0, z),
    })
  }
  plate = as_body(run(plate, turned(0.0, 6.0, 2.0), Difference))
  plate = as_body(run(plate, turned(2.0, 0.0, 5.0), Difference))
  for turn in [0.0, 1.0, 2.0, 4.0] {
    let left = run(plate, turned(turn, -2.0, 12.0), Difference)
    let c = @counts.merged(left)
    assert_eq((c.faces, c.edges, c.vertices), (7, 15, 10))
    assert_near(@boolean.measure(left).0, 3200.0 - PI * 72.0, 1.0e-9)
    // a rod that fills them both and the web leaves the plate whole
    let whole = run(as_body(left), turned(turn, 0.0, 8.0), Union)
    assert_near(@boolean.measure(whole).0, 3200.0, 1.0e-9)
  }
}

///|
test "a cone whose tip lies on a rod, a groove or a ring" {
  let cone = (c, up, r, h) => {
    as_body(@primitives.make_cone(c, up, r, 0.0, h).brep)
  }
  // on the rod's rim, their axes parallel: the crossing goes through the tip (the app's numbers)
  let bar = rod(at(10.0, 10.0, 0.0), still.z, 5.0, 12.0)
  let spike = cone(at(15.0, 10.0, 0.0), still.z, 5.0, 12.0)
  let both = run(bar, spike, Union)
  assert_near(@boolean.measure(both).0, 1125.00184422, 1.0e-6)
  let c = @counts.merged(both)
  assert_eq((c.faces, c.edges, c.vertices), (4, 6, 4))
  let left = run(bar, spike, Difference)
  assert_near(@boolean.measure(left).0, 810.842578859, 1.0e-6)
  let c = @counts.merged(left)
  assert_eq((c.faces, c.edges, c.vertices), (4, 6, 4))
  // a countersink as deep as the groove it is in: the tip only touches its floor
  let plate = block(at(0.0, 0.0, 0.0), at(40.0, 30.0, 8.0))
  let groove = run(
    plate,
    rod(at(0.0, 20.0, 8.0), still.x, 2.0, 30.0),
    Difference,
  )
  let hole = run(
    as_body(groove),
    rod(at(30.0, 20.0, 0.0), still.z, 2.0, 8.0),
    Difference,
  )
  let sunk = run(
    as_body(hole),
    cone(at(30.0, 20.0, 8.0), -still.z, 4.0, 2.0),
    Difference,
  )
  assert_near(@boolean.measure(sunk).0, 9309.39622117, 1.0e-6)
  let c = @counts.merged(sunk)
  assert_eq((c.faces, c.edges, c.vertices), (9, 24, 16))
  // a tip on top of a ring takes nothing from it
  let ring = as_body(@primitives.make_torus(at(14.0, 10.0, 4.0), 4.0, 2.0).brep)
  let whole = run(
    ring,
    cone(at(10.0, 10.0, 14.0), -still.z, 4.0, 8.0),
    Difference,
  )
  assert_near(@boolean.measure(whole).0, 315.827340835, 1.0e-8)
}

///|
test "the lumps a join leaves as they were come before those it adds to" {
  // which of two that touch stays in the body goes by their order
  let p = (at(0.0, 0.0, 0.0), at(10.0, 10.0, 10.0))
  let q = (at(20.0, 20.0, 0.0), at(11.0, 11.0, 10.0))
  let m = (at(60.0, 60.0, 0.0), at(3.0, 3.0, 3.0))
  let volumes = (b : @brep.Brep) => {
    @boolean.lumps(b).map(l => @boolean.measure(l.brep).0.round().to_int())
  }
  for order in [[p, q, m], [q, p, m], [m, q, p], [p, m, q]] {
    let mut body = block(order[0].0, order[0].1)
    for x in order[1:] {
      body = as_body(run(body, block(x.0, x.1), Union))
    }
    let to_p = run(body, block(at(5.0, 5.0, 0.0), at(15.0, 15.0, 10.0)), Union)
    let to_q = run(
      body,
      block(at(10.0, 10.0, 0.0), at(15.0, 15.0, 10.0)),
      Union,
    )
    let first = volumes(to_p)
    assert_eq(first[2], 3000)
    assert_eq(first[0] + first[1], 1237)
    let first = volumes(to_q)
    assert_eq(first[2], 3210)
    assert_eq(first[0] + first[1], 1027)
  }
}

///|
test "three cuts of a wall that leave a point side by side, bent alike" {
  // a groove, a ball and a rod of one radius: on the groove's wall the ball's cut, the rod's
  // and the groove's end leave (10, 7, 9) one way, and the first two part by a fourth power
  let plate = block(at(0.0, 0.0, 0.0), at(13.0, 20.0, 12.0))
  let groove = rod(at(10.0, 7.0, 12.0), still.y, 3.0, 10.0)
  let bored = run(
    as_body(run(plate, groove, Difference)),
    ball(at(10.0, 10.0, 9.0), 3.0),
    Difference,
  )
  let part = run(
    as_body(bored),
    rod(at(10.0, 10.0, 9.0), still.z, 3.0, 12.0),
    Union,
  )
  // (the app's numbers)
  assert_near(@boolean.measure(part).0, 3248.54866776, 1.0e-6)
  let c = @counts.merged(part)
  assert_eq((c.faces, c.edges, c.vertices), (15, 35, 21))
}

///|
test "holes of one radius from both sides of a rod they just reach the side of" {
  // each hole's wall touches the rod's middle line; the holes meet in a circle. (the app's
  // numbers)
  let bar = rod(at(0.0, 10.0, 5.0), still.x, 5.0, 40.0)
  let above = rod(at(10.0, 10.0, 12.0), -still.z, 4.0, 10.0)
  let below = rod(at(10.0, 10.0, 2.0), -still.z, 4.0, 4.0)
  let left = run(as_body(run(bar, above, Difference)), below, Difference)
  assert_near(@boolean.measure(left).0, 2683.29101798, 1.0e-6)
  let c = @counts.merged(left)
  assert_eq((c.faces, c.edges, c.vertices), (4, 6, 4))
  // with a column beside the hole, that touches its wall along a line
  let post = rod(at(18.0, 10.0, 0.0), still.z, 4.0, 16.0)
  let both = run(post, bar, Union)
  let left = run(
    as_body(run(as_body(both), above, Difference)),
    below,
    Difference,
  )
  assert_near(@boolean.measure(left).0, 3029.23710168, 1.0e-6)
  let c = @counts.merged(left)
  assert_eq((c.faces, c.edges, c.vertices), (9, 16, 9))
}

///|
test "a cone cuts with the side it has, not with the one past its tip" {
  // the skin past the tip meets the ring too. (the app's numbers)
  let ring = as_body(@primitives.make_torus(at(20.0, 10.0, 8.0), 6.0, 1.5).brep)
  let cone = @primitives.make_cone(
    at(10.0, 10.0, 8.0),
    @values.vec3(3.0, 4.0, 0.0),
    6.0,
    0.0,
    2.0,
  )
  let left = run(ring, as_body(cone.brep), Difference)
  assert_near(@boolean.measure(left).0, 263.261331118, 1.0e-6)
  let c = @counts.merged(left)
  assert_eq((c.faces, c.edges, c.vertices), (3, 8, 5))
}

///|
test "a cut that leaves a ball's pole the way another came to it" {
  // the slanted bore's rim and the box's edge are tangent in the pole (20, 10, 0): nothing of
  // the hollow lies between them, not a whole turn. (the app's numbers)
  let plate = block(at(0.0, 0.0, 0.0), at(40.0, 30.0, 10.0))
  let hollow = run(plate, ball(at(20.0, 10.0, 6.0), 6.0), Difference)
  let bored = run(
    as_body(hollow),
    rod(at(20.0, 10.0, 0.0), @values.vec3(1.0, 0.0, -1.0), 4.0, 16.0),
    Difference,
  )
  let left = run(
    as_body(bored),
    block(at(10.0, 6.0, 0.0), at(10.0, 8.0, 10.0)),
    Difference,
  )
  assert_near(@boolean.measure(left).0, 10690.8003494, 1.0e-6)
  let c = @counts.merged(left)
  assert_eq((c.faces, c.edges, c.vertices), (15, 35, 21))
}

///|
test "a wall that rests on its flat middle is joined, and what the original does is said" {
  // a curve that comes down to y = 0, runs along it from x = 4 to 8 and leaves it again
  let v = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let cubic = (a, b, c, d) => @values.Seg2::Cubic(p0=a, p1=b, p2=c, p3=d)
  let line = (a, b) => @values.Seg2::Line(a~, b~)
  let low : Array[@values.Seg2] = [
    cubic(v(0.0, 1.0), v(1.0, 1.0), v(3.0, 0.0), v(4.0, 0.0)),
    cubic(v(4.0, 0.0), v(5.0, 0.0), v(7.0, 0.0), v(8.0, 0.0)),
    cubic(v(8.0, 0.0), v(9.0, 0.0), v(11.0, 1.0), v(12.0, 1.0)),
  ]
  let segs = [
    ..low,
    line(v(12.0, 1.0), v(12.0, 3.0)),
    line(v(12.0, 3.0), v(0.0, 3.0)),
    line(v(0.0, 3.0), v(0.0, 1.0)),
  ]
  let xy : @values.Plane = {
    origin: at(0.0, 0.0, 0.0),
    x: still.x,
    y: still.y,
  }
  let bridge = as_body(
    @extrude.extrude_region(xy, { outer: { segs, }, holes: [], }, 0.0, 2.0, one_curve=(
      _,
      _,
    ) => true).brep,
  )
  let base = block(at(-2.0, -4.0, -1.0), at(16.0, 4.0, 4.0))
  let joined = @boolean.boolean(bridge.brep, base.brep, Union)
  guard joined.body is Some(both) else { fail("nothing left") }
  assert_eq(both.regions.length(), 2)
  // 12 by 3 without the bent strips under it, each 4 by 1 less half of it on the average
  assert_near(@boolean.measure(both).0, 2.0 * (36.0 - 4.0) + 256.0, 1.0e-8)
  assert_true(joined.note is Some(_))
  // where they overlap there is nothing to say
  let deep = block(at(-2.0, -4.0, -1.0), at(16.0, 4.5, 4.0))
  assert_true(@boolean.boolean(bridge.brep, deep.brep, Union).note is None)
  assert_true(@boolean.boolean(bridge.brep, base.brep, Difference).note is None)
}

///|
/// The app's picture of a body needs every face's triangles to follow its outline. Here the
/// outline of the ball that is cut out runs along a slit from its pole and back.
test "a ball's hollow with a slit from its pole is meshed" {
  let rod0 = rod(at(15.0, 0.0, 5.0), still.y, 5.0, 20.0)
  let cone = @primitives.make_cone(at(10.0, 10.0, 0.0), still.z, 5.0, 4.0, 6.0)
  let hollow = run(
    as_body(run(rod0, as_body(cone.brep), Union)),
    ball(at(15.0, 10.0, 5.0), 5.0),
    Difference,
  )
  @tess.tessellate(hollow, Display(Normal)) |> ignore
}

///|
/// A flat side that cuts the rim off a ring by a hair. The original leaves the ring whole at a
/// depth of 1e-6 and cuts it from 5e-6 on; then the ring's seam, which runs over the cap, is cut
/// where the cap's rim crosses it. (It used to run on over the hole, which said nothing.)
test "a ring's seam is cut with the shallowest cap" {
  let whole = ring(at(0.0, 0.0, 0.0), 3.0, 1.0)
  let left = (depth : Double) => {
    let side = block(at(-10.0, -4.0 + depth, -10.0), at(20.0, 20.0, 20.0))
    let r = run(side, whole, Intersection)
    let c = @counts.merged(r)
    (c.faces, c.edges, c.vertices)
  }
  for depth in [5.0e-6, 9.0e-6, 1.0e-5, 1.1e-5, 1.0e-4] {
    assert_eq(left(depth), (2, 5, 3))
  }
  // whole (ours keeps the corner where they touch on the seam)
  assert_eq(left(1.0e-6).0, 1)
}

///|
/// The same beside other edges and other walls, 7e-6 deep; the counts are the app's.
test "bulges that dip a hair into a wall are cut all round" {
  let counts = (a, b) => {
    let c = @counts.merged(run(a, b, Union))
    (c.faces, c.edges, c.vertices)
  }
  let whole = ring(at(0.0, 0.0, 0.0), 3.0, 1.0)
  let d = 7.0e-6
  let wall = block(at(4.0 - d, -10.0, -10.0), at(10.0, 20.0, 20.0))
  assert_eq(counts(ball(at(0.0, 0.0, 0.0), 4.0), wall), (7, 16, 12))
  assert_eq(counts(whole, wall), (7, 18, 12))
  assert_eq(
    counts(whole, rod(at(-6.0 + d, 0.0, -10.0), still.z, 2.0, 20.0)),
    (4, 8, 5),
  )
  assert_eq(
    counts(
      ball(at(0.0, 0.0, 0.0), 4.0),
      rod(at(6.0 - d, 0.0, -10.0), still.z, 2.0, 20.0),
    ),
    (4, 7, 6),
  )
}

///|
/// Dips less than half as deep as the bodies' tolerance: whether a part's inside lies on the
/// other body used to be left open for them. The counts, volumes and depths are the app's.
test "the shallowest dips of round bodies are cut too" {
  let sums = (a, b) => {
    let both = run(a, b, Union)
    let c = @counts.merged(both)
    ((c.faces, c.edges, c.vertices), @tess.measure(both).volume)
  }
  let agrees = (got : ((Int32, Int32, Int32), Double), want, volume : Double) => {
    assert_eq(got.0, want)
    assert_true((got.1 / volume - 1.0).abs() < 1.0e-9)
  }
  let cone = as_body(
    @primitives.make_cone(at(0.0, 0.0, -10.0), still.z, 3.0, 2.0, 20.0).brep,
  )
  let (x, z) = (4.497500083494931, 0.09987500417474653)
  let whole = ring(at(0.0, 0.0, 0.0), 3.0, 1.0)
  agrees(
    sums(cone, rod(at(x, -9.0, z), still.y, 2.0, 18.0)),
    (6, 9, 6),
    624.129740513,
  )
  agrees(sums(cone, ball(at(x, 0.0, z), 2.0)), (4, 7, 6), 431.445391093)
  agrees(
    sums(
      rod(at(0.0, 0.0, -10.0), still.z, 3.0, 20.0),
      ring(at(6.9999954, 0.0, 0.0), 3.0, 1.0),
    ),
    (4, 8, 5),
    624.704304053,
  )
  agrees(
    sums(ball(at(0.0, 5.9999954, 0.0), 2.0), whole),
    (2, 6, 5),
    92.7279480448,
  )
}

///|
/// Bodies that touch in one point, up to the places after the decimal point that a design is
/// written with, stay apart; the original goes by the depth, whatever the radii. (Two balls that
/// overlapped by 1e-9 used to become one body, held together by a ring of 7e-5.)
test "round bodies that only touch stay apart" {
  // (the outside is one of the regions)
  let parts = (a, b) => run(a, b, Union).regions.length() - 1
  let cone = as_body(
    @primitives.make_cone(at(0.0, 0.0, -10.0), still.z, 3.0, 2.0, 20.0).brep,
  )
  let n = (1.0025 : Double).sqrt()
  // a place `t` off the cone's wall half way up, straight out
  let off = (t : Double) => at(2.5 + t / n, 0.0, 0.05 * t / n)
  for d in [1.0e-9, 5.0e-7, 1.5e-6] {
    for r in [4.0, 400.0] {
      let ball4 = ball(at(0.0, 0.0, 0.0), r)
      assert_eq(parts(ball4, ball(at(0.0, 1.5 * r - d, 0.0), 0.5 * r)), 2)
      let side = block(at(-r, r - d, -r), at(2.0 * r, 10.0, 2.0 * r))
      assert_eq(parts(ball4, side), 2)
    }
    assert_eq(parts(cone, ball(off(2.0 - d), 2.0)), 2)
    let c = off(2.0 - d)
    assert_eq(parts(cone, rod(at(c.x, -9.0, c.z), still.y, 2.0, 18.0)), 2)
  }
  for d in [7.0e-6, 1.3e-5] {
    assert_eq(
      parts(ball(at(0.0, 0.0, 0.0), 4.0), ball(at(0.0, 6.0 - d, 0.0), 2.0)),
      1,
    )
    let c = off(2.0 - d)
    let both = run(cone, rod(at(c.x, -9.0, c.z), still.y, 2.0, 18.0), Union)
    let k = @counts.merged(both)
    // the cone's seam is cut where the rod dips into it
    assert_eq((k.faces, k.edges, k.vertices), (6, 9, 6))
  }
}

///|
/// The box of a slice of a ball a hundredth thick, whose dome is far smaller than its ball
/// (`f947178`; the app gives the same box).
test "the box of a thin slice of a ball holds its dome" {
  let wall = block(
    @values.vec3(-10.0, -12.0, -12.0),
    @values.vec3(24.0, 24.0, 24.0),
  )
  let far = block(
    @values.vec3(0.0, -12.0, -12.0),
    @values.vec3(24.0, 24.0, 24.0),
  )
  let drop = ball(@values.vec3(1.49, 0.0, 0.0), 1.5)
  let slice = run(as_body(run(wall, far, Difference)), drop, Intersection)
  let m = @tess.measure(slice)
  let rim = (1.5 * 1.5 - 1.49 * 1.49 : Double).sqrt()
  assert_true((m.min.x + 0.01).abs() < 1.0e-9)
  assert_true(m.max.x.abs() < 1.0e-9)
  assert_true((m.max.y - rim).abs() < 1.0e-9)
  assert_true((m.min.z + rim).abs() < 1.0e-9)
}

///|
/// Where a ring's seam is only touched the original leaves it whole, but for a join that
/// touches to the last digits and for two seams that meet (f947405, f947454, f947472, f947552
/// and f947554; the counts are the app's).
test "a ring's seam is cut where it is touched exactly" {
  let whole = ring(at(0.0, 0.0, 0.0), 3.0, 1.0)
  let counts = (a, b, op) => {
    let c = @counts.merged(run(a, b, op))
    (c.faces, c.edges, c.vertices)
  }
  let beside = (d : Double) => ball(at(0.0, 4.5 - d, 0.0), 0.5)
  // (a ball has one face, one edge and two vertices)
  assert_eq(counts(whole, beside(1.0e-9), Union), (2, 3, 3))
  assert_eq(counts(whole, beside(1.0e-6), Union), (2, 2, 3))
  let post = rod(at(-5.999998, 0.0, -10.0), still.z, 2.0, 20.0)
  assert_eq(counts(whole, post, Difference), (1, 1, 1))
  let other = ring(at(0.0, 7.999998, 0.0), 3.0, 1.0)
  assert_eq(counts(whole, other, Difference), (1, 2, 1))
  let round = block(at(-10.0, -4.0, -10.0), at(20.0, 20.0, 20.0))
  assert_eq(counts(round, whole, Intersection), (1, 1, 1))
}

///|
/// Between 2 and 5 millionths of a millimetre the original counts some pairs as touching and
/// others not, so the result says that it may differ; not where they are deeper or apart.
test "a dip of a few millionths of a millimetre is spoken of" {
  let whole = ring(at(0.0, 0.0, 0.0), 3.0, 1.0)
  let says = (d : Double, op : @boolean.Op) => {
    let small = ball(at(0.0, 4.5 - d, 0.0), 0.5)
    @boolean.boolean(whole.brep, small.brep, op).note is Some(_)
  }
  for op in ([Union, Difference, Intersection] : Array[@boolean.Op]) {
    assert_true(says(3.0e-6, op))
    assert_false(says(1.0e-4, op))
  }
  assert_false(says(1.0e-6, Union))
  assert_false(says(1.0e-6, Difference))
}

///|
/// A pin in a hole of its own width, the plate turned by a hair about a line in its bottom:
/// the hole's lower rim stays on the pin while the walls part above. (The numbers are the
/// app's; slices give the same volumes.)
test "a pin that leans in a hole of its width" {
  let plate = block(at(-18.0, -16.0, 1.0), at(36.0, 32.0, 8.0))
  let hole = rod(at(0.0, 0.0, 0.0), still.z, 3.0, 10.0)
  let plate = as_body(run(plate, hole, Difference))
  // the pin as the plate sees it, turned about the y axis through (-18, 0, 1)
  let pin = (by : Double) => {
    let (s, c) = @det.sin_cos(by)
    let base = at(-18.0 + 18.0 * c - s, 0.0, 1.0 - 18.0 * s - c)
    rod(base, at(s, 0.0, c), 3.0, 18.0)
  }
  // less than the tolerance: one wall, and the result says so
  for op in ([Union, Difference] : Array[@boolean.Op]) {
    assert_true(
      @boolean.boolean(plate.brep, pin(1.0e-6).brep, op).note is Some(_),
    )
    assert_true(@boolean.boolean(plate.brep, pin(0.0).brep, op).note is None)
  }
  let cases = [
    (1.0e-5, 0.00192004885472, 8989.80340889, 7),
    (1.0e-4, 0.0192048855224, 8989.78612406, 8),
    (1.0e-3, 0.192488584299, 8989.61284036, 8),
  ]
  for c in cases {
    let pin = pin(c.0)
    // (the rim is off the pin's wall by half the turn's square times 18, within the tolerance:
    // a gap the sum over the faces feels)
    let gap = 1.0e2 * c.0 * c.0
    let shared = run(plate, pin, Intersection)
    assert_near(@boolean.measure(shared).0, c.1, gap)
    let n = @counts.merged(shared)
    assert_eq((n.faces, n.edges, n.vertices), (3, 3, 2))
    let rest = run(plate, pin, Difference)
    assert_near(@boolean.measure(rest).0, c.2, gap + 1.0e-7)
    assert_eq(@counts.merged(rest).faces, c.3)
    assert_true(agree(rest))
  }
}

///|
/// The axes crossing a little above or below the hole's rim, where the walls are still nearer
/// than the tolerance: the rim is where the bodies part, and not also the walls' crossing beside
/// it. (The numbers are the app's; slices give the same volumes.)
test "a pin whose axis crosses the hole's by its rim" {
  let plate = (h : Double, r : Double) => {
    as_body(
      run(
        block(at(-20.0, -20.0, 0.0), at(40.0, 40.0, h)),
        rod(at(0.0, 0.0, -1.0), still.z, r, h + 2.0),
        Difference,
      ),
    )
  }
  let holed = plate(9.1, 4.7)
  let pin = rod(
    at(-0.009029847299255106, 0.0, -1.999996327110102),
    at(0.0008134997566896492, 0.0, 0.9999996691090182),
    4.7,
    13.1,
  )
  let rest = run(holed, pin, Difference)
  assert_near(@boolean.measure(rest).0, 13928.163462, 1.0e-4)
  let n = @counts.merged(rest)
  assert_eq((n.faces, n.edges, n.vertices), (8, 18, 12))
  assert_true(agree(rest))
  let holed = plate(11.7, 3.5)
  let pin = rod(
    at(-0.0012726749412272018, -0.0010778596000058107, -1.9999993046291733),
    at(0.0006363374706136009, 0.0005389298000029053, 0.9999996523145867),
    3.5,
    13.7,
  )
  let rest = run(pin, holed, Difference)
  assert_near(@boolean.measure(rest).0, 526.838336608, 1.0e-4)
  let n = @counts.merged(rest)
  assert_eq((n.faces, n.edges, n.vertices), (4, 6, 4))
  assert_true(agree(rest))
}

///|
/// The tool that cuts a gap between the teeth of a shaft, straight and then up in a bend: the
/// round corner of the one and the cone of the other's side touch in a corner of both, and
/// nothing else of them meets, as the plane both end on lies between them.
test "a straight cutter that runs on in a bend is one body" {
  let v = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let tilt = PI / 8.0
  let (r, half) = (0.6505, 1.8)
  let (c, s) = (@det.cos(tilt), @det.sin(tilt))
  let inner = (way : Double) => v(r - r * s, way * (half + r * c))
  let outer = (way : Double) => {
    v(r - r * s + 2.3 * c, way * (half + r * c + 2.3 * s))
  }
  let region : @values.Region2 = {
    outer: {
      segs: [
        Line(a=v(0.0, half), b=v(0.0, -half)),
        Arc(center=v(r, -half), radius=r, start=PI, sweep=0.5 * PI - tilt),
        Line(a=inner(-1.0), b=outer(-1.0)),
        Line(a=outer(-1.0), b=outer(1.0)),
        Line(a=outer(1.0), b=inner(1.0)),
        Arc(
          center=v(r, half),
          radius=r,
          start=0.5 * PI + tilt,
          sweep=0.5 * PI - tilt,
        ),
      ],
    },
    holes: [],
  }
  // (whether rounding let them meet in that corner was chance: turned a few ways)
  for turn in [0.0, 0.375, 1.0, 2.3] {
    let plane : @values.Plane = {
      origin: at(5.0, 1.0, 22.17),
      x: at(@det.cos(turn), @det.sin(turn), 0.0),
      y: at(-@det.sin(turn), @det.cos(turn), 0.0),
    }
    let straight = @extrude.extrude_region(plane, region, -20.0, 0.0).brep
    let bend = way => {
      @primitives.revolve_region(plane, region, v(18.3, 0.0), v(0.0, 1.0), way).brep
    }
    let up = bend(1.2)
    let up = if up.vertices.iter().any(p => p.point.z < 21.0) {
      bend(-1.2)
    } else {
      up
    }
    let (v0, a0) = @boolean.measure(straight)
    let (v1, a1) = @boolean.measure(up)
    for pair in [(straight, up), (up, straight)] {
      guard @boolean.boolean(pair.0, pair.1, Union).body is Some(b) else {
        fail("nothing left")
      }
      let (w, a) = @boolean.measure(b)
      assert_near(w, v0 + v1, 1.0e-9)
      // (the end between them is gone from both)
      assert_near(a, a0 + a1 - 2.0 * v0 / 20.0, 1.0e-9)
      // of 8 faces each one end is gone
      inspect(counts(b), content="14 30 18 1 1")
    }
    assert_true(@boolean.boolean(straight, up, Intersection).body is None)
  }
}

///|
/// Three rounds of a block meet in a ball, whose net has a form of its own. Whatever comes to
/// that corner cuts it like any other ball; the numbers are the app's.
test "a corner where three rounds meet can be cut and joined" {
  let sharp = block(at(0.0, 0.0, 0.0), at(12.0, 10.0, 8.0))
  let round = as_body(
    @dress.fillet(
      sharp.brep,
      @dress.EdgePicks::at([
        at(6.0, 0.0, 8.0),
        at(12.0, 5.0, 8.0),
        at(12.0, 0.0, 4.0),
      ]),
      2.0,
    ).body,
  )
  let say = (b : Body, op : @boolean.Op, volume : Double, area : Double) => {
    let r = run(round, b, op)
    let (v, s) = @boolean.measure(r)
    assert_near(v, volume, 1.0e-6)
    assert_near(s, area, 1.0e-5)
    "\{r.faces.length()} \{r.edges.length()} \{r.vertices.length()}"
  }
  let pin = rod(at(11.0, 1.0, 3.0), still.z, 1.5, 7.0)
  inspect(say(pin, Difference, 914.91741191, 570.038967211), content="11 27 18")
  inspect(say(pin, Union, 964.397496204, 599.241919268), content="12 30 20")
  inspect(
    say(pin, Intersection, 20.6696019814, 43.9748803527),
    content="9 18 11",
  )
  let bead = ball(at(11.5, 0.5, 7.5), 1.2)
  inspect(
    say(bead, Difference, 934.803615498, 563.456676655),
    content="11 22 14",
  )
  inspect(say(bead, Union, 942.041844972, 575.616385915), content="11 23 16")
  inspect(
    say(bead, Intersection, 0.783398392997, 5.58537472391),
    content="2 1 1",
  )
}

///|
/// A hole of radius `r` through a plate `h` thick, and a rod of the same radius whose axis leans
/// away from the hole's by `lean` from the plate's lower side on.
fn leaning_rod(r : Double, h : Double, lean : Double) -> (Body, Body) raise {
  let plate = block(at(-20.0, -20.0, 0.0), at(40.0, 40.0, h))
  let hole = run(
    plate,
    rod(at(0.0, 0.0, -1.0), still.z, r, h + 2.0),
    Difference,
  )
  let z = at(lean, 0.0, 1.0)
  (
    as_body(hole),
    rod(at(-2.0 * lean, 0.0, -2.0), z.scale(1.0 / length(z)), r, h + 4.0),
  )
}

///|
test "a rod leaning in its own hole takes a sliver, or says what it leaves out" {
  // SolidCraft has 0.000118554 mm3 for the second (r 2.1, h 5.1): `r lean h^2`. A sliver's corners
  // may be closer than the bodies' tolerance: they are two all the same, for `measure` too
  let (r, h) = (2.1, 5.1)
  let mut built = 0
  for lean in [1.0e-6, 2.17047e-6, 3.0e-6, 6.0e-6, 2.0e-5, 1.0e-4, 1.0e-3] {
    let sliver = r * lean * h * h
    let (a, b) = leaning_rod(r, h, lean)
    let whole = @boolean.measure(a.brep).0
    let rod = PI * r * r * (h + 4.0)
    let side = block(at(0.5, -30.0, -30.0), at(60.0, 60.0, 60.0))
    let of = (x : @brep.Brep) => {
      @boolean.measure(run(as_body(x), side, Intersection)).0
    }
    let (whole2, rod2) = (of(a.brep), of(b.brep))
    let sliver2 = (r * r - 0.25).sqrt() * lean * h * h
    for
      x in [
        (@boolean.Op::Intersection, sliver),
        (Difference, whole - sliver),
        (Union, whole + rod - sliver),
      ] {
      let got = @boolean.boolean(a.brep, b.brep, x.0) catch {
        NotCovered(_) | Ambiguous(_) => continue
        e => raise e
      }
      guard got.note is None else { continue }
      guard got.body is Some(c) else { fail("nothing left of \{lean}") }
      assert_near(@boolean.measure(c).0, x.1, 0.01 * sliver)
      built += 1
      // the same body cut once more
      let want = match x.0 {
        Intersection => sliver2
        Difference => whole2 - sliver2
        Union => whole2 + rod2 - sliver2
      }
      let cut = @boolean.boolean(c, side.brep, Intersection) catch {
        NotCovered(_) | Ambiguous(_) => continue
        e => raise e
      }
      guard cut.note is None else { continue }
      guard cut.body is Some(d) else {
        fail("nothing left beside the cut of \{lean}")
      }
      assert_near(@boolean.measure(d).0, want, 0.01 * sliver)
    }
  }
  assert_eq(built, 15)
}

///|
test "a ray meets both walls of a sliver thinner than the tolerance" {
  let lean = 3.0e-6
  let (a, b) = leaning_rod(2.1, 5.1, lean)
  let sliver = run(a, b, Intersection)
  let caster = @boolean.Caster::new(sliver)
  for x in [(1.0, 1.0), (2.55, 1.0), (4.9, 1.0), (4.9, -1.0)] {
    // outwards from the middle: into it on one side, past nothing at all on the other
    let (z, way) = x
    let hits = caster.hits(at(0.0, 0.3, z), at(way, 0.0, 0.0))
    let ds = hits.map(h => h.distance)
    ds.sort()
    if way < 0.0 {
      assert_eq(ds.length(), 0)
      continue
    }
    guard ds is [near, far] else { fail("\{ds.length()} walls at \{z}") }
    let wall = (2.1 * 2.1 - 0.09).sqrt()
    assert_near(near, wall, 1.0e-9)
    assert_near(far, wall + lean * z, 1.0e-9)
  }
}
