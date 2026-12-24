// Not a port: lofted bodies against everything else. The cases carry SolidCraft's own numbers
// for the same designs, as its web app measured them; the random ones are checked by what
// must hold, with the lofts' own formulas for what is inside.

///|
/// A loft through sections at heights, each a polygon's corners about a middle.
fn lofted(
  sections : Array[(@values.Vec3, Array[(Double, Double)])],
) -> @brep.Brep raise {
  @loft.loft(
    sections.map(s => {
      @loft.Profile::new({ origin: s.0, x: still.x, y: still.y, }, {
        outer: @values.Loop2::polygon(
          s.1.map(p => ({ x: p.0, y: p.1, } : @values.Vec2)),
        ),
        holes: [],
      })
    }),
  ).brep
}

///|
fn sides(a : Double, b : Double) -> Array[(Double, Double)] {
  [(-a, -b), (a, -b), (a, b), (-a, b)]
}

///|
fn turned(p : Array[(Double, Double)], th : Double) -> Array[(Double, Double)] {
  let (s, c) = @det.sin_cos(th)
  p.map(q => (c * q.0 - s * q.1, s * q.0 + c * q.1))
}

///|
test "a twisted loft, as the app has it" {
  let t = as_body(
    lofted([
      (at(0.0, 0.0, 0.0), sides(10.0, 8.0)),
      (at(3.0, 1.0, 20.0), turned(sides(6.0, 7.0), 0.4)),
    ]),
  )
  inspect(
    app(
      t,
      block(at(-30.0, -30.0, 8.0), at(60.0, 60.0, 30.0)),
      Difference,
      2254.30919263,
      1116.07304802,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      block(at(2.5, -30.0, -5.0), at(60.0, 60.0, 40.0)),
      Difference,
      2658.05374468,
      1250.6041691,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      rod(at(1.0, -30.0, 9.0), still.y, 3.0, 60.0),
      Difference,
      4280.05733739,
      1960.63608715,
    ),
    content="7 15 10",
  )
  inspect(
    app(
      t,
      rod(at(1.0, 2.0, -5.0), still.z, 3.0, 40.0),
      Union,
      5267.95597488,
      2112.89713953,
    ),
    content="10 18 12",
  )
}

///|
test "a loft through three sections, as the app has it" {
  let t = as_body(
    lofted([
      (at(0.0, 0.0, 0.0), sides(10.0, 8.0)),
      (at(3.0, 1.0, 12.0), sides(6.0, 7.0)),
      (at(-2.0, 0.0, 25.0), sides(9.0, 5.0)),
    ]),
  )
  inspect(
    app(
      t,
      block(at(-30.0, -30.0, 8.0), at(60.0, 60.0, 30.0)),
      Difference,
      2007.42880479,
      1060.10618397,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      block(at(2.5, -30.0, -5.0), at(60.0, 60.0, 40.0)),
      Difference,
      2692.24069793,
      1487.19873269,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      rod(at(1.0, -30.0, 9.0), still.y, 3.0, 60.0),
      Difference,
      4454.72737506,
      2191.72667221,
    ),
    content="7 15 10",
  )
  inspect(
    app(
      t,
      rod(at(1.0, 2.0, -5.0), still.z, 3.0, 40.0),
      Union,
      5292.6607631,
      2255.72651973,
    ),
    content="10 20 13",
  )
}

///|
/// A twisted loft of a polygon, with the formula of its inside: level sections are the
/// polygons between.
fn Rng::twist(self : Rng) -> Body raise {
  let n = self.whole(3, 5).to_int()
  let h = self.between(5.0, 12.0)
  let ring = (r : Double, th : Double) => {
    Array::makei(n, i => {
      let (s, c) = @det.sin_cos(th + 2.0 * PI * i.to_double() / n.to_double())
      (r * c, r * s)
    })
  }
  let th = self.between(0.0, 1.0)
  let low = ring(self.between(3.0, 6.0), th)
  let high = ring(self.between(3.0, 6.0), th + self.between(-0.6, 0.6))
  let (dx, dy) = (self.between(-2.0, 2.0), self.between(-2.0, 2.0))
  let foot = at(0.0, 0.0, -0.5 * h)
  {
    brep: lofted([(foot, low), (at(dx, dy, 0.5 * h), high)]),
    depth: p => {
      let v = p.z / h + 0.5
      let v = if v < 0.0 { 0.0 } else if v > 1.0 { 1.0 } else { v }
      let mut d = least(p.z + 0.5 * h, 0.5 * h - p.z)
      let q = low.mapi((i, a) => {
        (a.0 + v * (high[i].0 + dx - a.0), a.1 + v * (high[i].1 + dy - a.1))
      })
      for i, a in q {
        let b = q[(i + 1) % n]
        let (x, y) = (b.0 - a.0, b.1 - a.1)
        d = least(
          d,
          (x * (p.y - a.1) - y * (p.x - a.0)) / (x * x + y * y).sqrt(),
        )
      }
      d
    },
    text: "twist(\{n}|\{h})",
  }
}

///|
test "random lofts in general position" {
  let any = (rng : Rng) => {
    if rng.next() < 0.7 {
      rng.twist().moved(rng.motion(3.0))
    } else {
      rng.free(true)
    }
  }
  inspect(pairs(21, 40, any), content="40 right, 0 wrong, 0 refused")
}

///|
test "damaged rings and lofts are refused or give a sound body" {
  let rng = { state: 8, }
  let t = ring(at(2.0, 2.0, 0.0), 4.0, 1.5)
  let l = as_body(
    lofted([
      (at(0.0, 0.0, -3.0), sides(4.0, 3.0)),
      (at(1.0, 0.0, 4.0), turned(sides(2.0, 3.0), 0.3)),
    ]),
  )
  let a = block(at(0.0, 0.0, -2.0), at(9.0, 9.0, 4.0))
  let whole = [
    t,
    l,
    a,
    as_body(run(t, a, Difference)),
    as_body(run(l, a, Difference)),
  ]
  let json = whole.map(b => b.brep.to_json())
  let mut read = 0
  let mut made = 0
  for _ in 0..<400 {
    let k = (rng.next() * 5.0).to_int()
    let mut j = json[k]
    for _ in 0..<(1 + (rng.next() * 2.0).to_int()) {
      j = rng.damage(j)
    }
    let b = @brep.Brep::from_json(j) catch { _ => continue }
    read += 1
    let other = whole[(rng.next() * 5.0).to_int()].brep
    let r = @boolean.boolean(
      b,
      other,
      if rng.next() < 0.5 {
        Union
      } else {
        Difference
      },
    ) catch {
      _ => continue
    }
    if r.body is Some(b) {
      b.validate()
      let (v, _) = @boolean.measure(b)
      assert_true(v > 0.0)
      made += 1
    }
  }
  assert_true(read > 80 && made > 10, msg="\{read} read, \{made} made")
}

///|
/// A loft through round sections, whose wall closes on itself at a seam.
fn Rng::funnel(self : Rng) -> @brep.Brep raise {
  let n = self.whole(2, 3).to_int()
  let h = self.between(6.0, 12.0)
  @loft.loft(
    Array::makei(n, i => {
      let c = at(
        self.between(-1.5, 1.5),
        self.between(-1.5, 1.5),
        h * i.to_double() / (n - 1).to_double(),
      )
      let (s, k) = @det.sin_cos(self.between(0.0, 6.0))
      let r = self.between(2.0, 5.0)
      @loft.Profile::new(
        { origin: c, x: @values.vec3(k, s, 0.0), y: @values.vec3(-s, k, 0.0), },
        { outer: @values.Loop2::circle({ x: 0.0, y: 0.0, }, r), holes: [], },
      )
    }),
  ).brep
}

///|
/// Whether every piece measures the same by its edges as by its faces' own parameters, to
/// within the 1e-6 its curves are good to: a curve on the wrong side of a seam shows in the
/// second alone.
fn agree(b : @brep.Brep) -> Bool raise {
  for l in @boolean.lumps(b) {
    let (v, a) = @boolean.measure(l.brep)
    let m = @tess.measure(l.brep)
    if (m.volume - v).abs() > 1.0e-6 * (v.abs() + 2.0 * a) ||
      (m.area - a).abs() > 4.0e-6 * (a + 1.0) {
      return false
    }
  }
  true
}

///|
/// A plane that leans a little, across the middle of a funnel: its cut is one ring.
fn Rng::across(self : Rng) -> Motion {
  let (s, c) = @det.sin_cos(self.between(-0.3, 0.3))
  let (t, d) = @det.sin_cos(self.between(0.0, 6.0))
  {
    x: @values.vec3(c * d, c * t, s),
    y: @values.vec3(-t, d, 0.0),
    z: @values.vec3(-s * d, -s * t, c),
    at: @values.vec3(0.0, 0.0, 3.0),
  }
}

///|
test "walls that close on themselves, crossing and cut across" {
  let rng = { state: 77, }
  let mut made = 0
  for i in 0..<10 {
    let a = rng.funnel()
    // one lying across the first, at half its height
    let m : Motion = {
      x: still.y,
      y: still.z,
      z: still.x,
      at: @values.vec3(-5.0, rng.between(-1.0, 1.0), rng.between(2.0, 5.0)),
    }
    let b = if i % 2 == 0 {
      as_body(rng.funnel()).moved(m)
    } else {
      rod(at(0.0, 0.0, 0.0), still.z, rng.between(0.5, 3.0), 12.0).moved(m)
    }
    for op in [@boolean.Union, Difference, Intersection] {
      if @boolean.boolean(a, b.brep, op).body is Some(r) {
        assert_true(agree(r), msg="crossing \{i}")
        made += 1
      }
    }
    // cut across, then a slab over a part of the ring
    let m = rng.across()
    let tool = block(at(-40.0, -40.0, -40.0), at(80.0, 80.0, 40.0)).moved(m)
    let slab = block(at(-20.0, -20.0, 0.0), at(20.5, 40.0, 2.0)).moved(m)
    guard! @boolean.boolean(a, tool.brep, Intersection).body is Some(low)
    guard! @boolean.boolean(low, slab.brep, Union).body is Some(r)
    assert_true(agree(low) && agree(r), msg="across \{i}")
    made += 1
  }
  inspect(made, content="40")
}
