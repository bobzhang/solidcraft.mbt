// Delete Face on more of the original's bodies with closed forms
// (crates/kernel-solidcore/src/delete_face.rs, its tests): turned posts, shafts with flats,
// plates with rounded pockets, and what growing takes in.

///|
fn spun(points : Array[(Double, Double)]) -> @brep.Brep raise {
  let n = points.length()
  turned(Array::makei(n, i => line2(points[i], points[(i + 1) % n])))
}

///|
/// One face deleted is refused both ways, never built.
fn kept_whole(b : @brep.Brep, p : (Double, Double, Double)) -> Unit raise {
  let f = pick(b, p.0, p.1, p.2)
  let plain = refusal(() => @faces.delete_faces(b, [f]))
  let grown = refusal(() => @faces.delete_faces(b, [f], grow=true))
  assert_eq(grown, plain)
}

///|
test "a wall short of a side is refused, and grown takes the side" {
  let body = join(
    block((0.0, 0.0, 0.0), (400.0, 200.0, 40.0)),
    block((180.0, 40.0, 40.0), (220.0, 160.0, 120.0)),
  )
  let picks = [
    (200.0, 100.0, 120.0),
    (220.0, 100.0, 80.0),
    (200.0, 40.0, 80.0),
    (200.0, 160.0, 80.0),
  ]
  ignore(not_deleted(body, picks))
  let r = deleted(body, picks, grow=true)
  check(r, 3200000.0, counts=(6, 12, 8))
  assert_eq(r.added, [pick(body, 180.0, 100.0, 80.0)])
  check(
    deleted(body, [..picks, (180.0, 100.0, 80.0)]),
    3200000.0,
    counts=(6, 12, 8),
  )
}

///|
test "a pocket's round inside the plate extends its walls" {
  let plate = rounded(
    block((0.0, 0.0, 0.0), (40.0, 20.0, 4.0)),
    [at3(0.0, 20.0, 2.0)],
    5.0,
  )
  let pocket = rounded(
    block((1.0, 1.0, 3.0), (30.0, 19.0, 5.0)),
    [
      at3(1.0, 1.0, 4.0),
      at3(30.0, 1.0, 4.0),
      at3(30.0, 19.0, 4.0),
      at3(1.0, 19.0, 4.0),
    ],
    2.0,
  )
  let body = cut(plate, pocket)
  let before = 3200.0 -
    (25.0 - 25.0 * PI / 4.0) * 4.0 -
    522.0 +
    4.0 * (4.0 - PI)
  close_to(@tess.measure(body).volume, before, "before")
  let q = 2.0 * 0.5.sqrt()
  let r = deleted(body, [(3.0 - q, 3.0 - q, 3.5)])
  check(r, before - (4.0 - PI))
  assert_eq(r.body.faces.length(), body.faces.length() - 1)
  // the corner at (1, 19) made sharp would break through the plate's side
  ignore(not_deleted(body, [(3.0 - q, 17.0 + q, 3.5)]))
  ignore(not_deleted(body, [(3.0 - q, 17.0 + q, 3.5), (3.0 - q, 3.0 - q, 3.5)]))
}

///|
test "a bracket's inner round deleted" {
  // legs 4 thick, 60 high and 60 wide, the outer corner rounded 10 and the inner 5
  let made = (r : Double) => {
    let l = join(
      block((0.0, -30.0, 0.0), (40.0, 30.0, 4.0)),
      block((0.0, -30.0, 0.0), (40.0, -26.0, 60.0)),
    )
    let l = rounded(l, [at3(20.0, -26.0, 4.0)], 5.0)
    rounded(l, [at3(20.0, -30.0, 0.0)], r)
  }
  let q = 5.0 - 5.0 * 0.5.sqrt()
  check(
    deleted(made(10.0), [(20.0, -26.0 + q, 4.0 + q)]),
    18560.0 - 40.0 * (100.0 - 25.0 * PI),
    faces=9,
  )
  // rounded 18 the sharp corner lies past the outer round: the original leaves two legs
  ignore(not_deleted(made(18.0), [(20.0, -26.0 + q, 4.0 + q)]))
}

///|
test "drafted walls and wide chamfers are told from bevels" {
  // a drafted post's wall and the chamfer over it, neither told from the other
  let post = spun([(0.0, 0.0), (5.0, 0.0), (4.8, 9.0), (3.8, 10.0), (0.0, 10.0)])
  kept_whole(post, (4.9, 0.0, 4.5))
  kept_whole(post, (4.3, 0.0, 9.5))
  // a wide hole's drafted wall under its chamfer
  let pin = spun([
    (0.0, -1.0),
    (9.9, -1.0),
    (10.0, 4.0),
    (12.0, 6.0),
    (0.0, 6.0),
  ])
  let holed = cut(block((-20.0, -15.0, 0.0), (20.0, 15.0, 5.0)), pin)
  kept_whole(holed, (9.95, 0.0, 2.0))
  // a short drafted boss's
  let boss = spun([
    (0.0, 0.0),
    (20.0, 0.0),
    (20.0, 5.0),
    (5.0, 5.0),
    (4.98, 5.5),
    (2.0, 8.48),
    (0.0, 8.48),
  ])
  kept_whole(boss, (4.99, 0.0, 5.25))
  // a chamfer wider than the wall left
  let wide = chamfered_hole(3.0, 5.0, 3.0)
  kept_whole(wide, (24.5, 15.0, 3.5))
  check(deleted(wide, [(23.0, 15.0, 1.0)]), 6000.0 - 215.0 * PI / 3.0, faces=7)
  // a puck's
  let puck = spun([(0.0, 0.0), (10.0, 0.0), (10.0, 1.0), (8.0, 3.0), (0.0, 3.0)])
  kept_whole(puck, (9.0, 0.0, 2.0))
  kept_whole(puck, (10.0, 0.0, 0.5))
  // a dovetail's cone and the cylinder cut on it
  let dovetail = spun([
    (0.0, 0.0),
    (4.0, 0.0),
    (5.5, 3.0),
    (5.5, 4.0),
    (0.0, 4.0),
  ])
  kept_whole(dovetail, (4.75, 0.0, 1.5))
  kept_whole(dovetail, (5.5, 0.0, 3.5))
}

///|
test "a ridge's bevel and a round cut on a post deleted" {
  let ridge = spun([
    (0.0, -5.0),
    (5.0, -5.0),
    (9.5, -0.5),
    (9.5, 0.5),
    (5.0, 5.0),
    (0.0, 5.0),
  ])
  check(deleted(ridge, [(9.5, 0.0, 0.0)]), 1750.0 * PI / 3.0, faces=4)
  let post = turned([
    line2((0.0, 0.0), (5.0, 0.0)),
    line2((5.0, 0.0), (5.0, 9.0)),
    Arc(center=@values.vec2(4.0, 9.0), radius=1.0, start=0.0, sweep=PI / 2.0),
    line2((4.0, 10.0), (0.0, 10.0)),
    line2((0.0, 10.0), (0.0, 0.0)),
  ])
  let q = 0.5.sqrt()
  check(
    deleted(post, [(4.0 + q, 0.0, 9.0 + q)]),
    250.0 * PI,
    area=150.0 * PI,
    counts=(3, 3, 2),
  )
}

///|
fn shaft() -> @brep.Brep raise {
  rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 40.0)
}

///|
fn flatted() -> @brep.Brep raise {
  cut(shaft(), block((8.0, -11.0, -1.0), (13.0, 11.0, 41.0)))
}

///|
test "a shallow flat of a large shaft deleted" {
  let r = 1.0e5
  let x = r * @det.cos(0.01)
  let b = cut(
    rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), r, r),
    block((x, -1.1 * r, -1.0), (1.1 * r, 1.1 * r, r + 1.0)),
  )
  check(deleted(b, [(x, 0.0, 0.5 * r)]), PI * r * r * r, faces=3)
}

///|
test "rounds and chamfers of a shaft's flat deleted give the flatted shaft" {
  let plain = flatted()
  let volume = @tess.measure(plain).volume
  let faces = 4
  let r = deleted(bevelled(plain, [at3(8.0, 0.0, 40.0)], 1.0), [
    (7.5, 0.0, 39.5),
  ])
  check(r, volume, faces~)
  let sides = [at3(8.0, 6.0, 20.0), at3(8.0, -6.0, 20.0)]
  for b in [rounded(plain, sides, 1.0), bevelled(plain, sides, 0.5)] {
    let list = []
    for i, f in b.faces {
      match f.surface {
        Plane(u_axis~, v_axis~, ..) => {
          let n = u_axis.cross(v_axis)
          if n.x.abs() < 1.0 - 1.0e-9 && n.z.abs() < 1.0 - 1.0e-9 {
            list.push(i)
          }
        }
        Cylinder(radius~, ..) =>
          if (radius - 10.0).abs() > 1.0e-9 {
            list.push(i)
          }
        _ => list.push(i)
      }
    }
    assert_eq(list.length(), 2)
    check(@faces.delete_faces(b, list), volume, faces~)
  }
}

///|
test "a split of the shaft stays when its flat is deleted" {
  let b = flatted()
  let split = @faces.split_faces(
    b,
    [pick(b, -10.0, 0.0, 20.0)],
    Plane({ ..ground, origin: at3(0.0, 0.0, 20.0), }),
  )
  let r = @faces.delete_faces(
    split.body,
    [pick(split.body, 8.0, 0.0, 20.0)],
    apart=Array::makei(split.body.faces.length(), i => i),
  )
  close_to(@tess.measure(r.body).volume, 4000.0 * PI, "volume")
  assert_eq(r.body.faces.length(), 4)
}

///|
test "a pocket's flat alone and a cross hole's chamfer are refused" {
  let b = cut(shaft(), block((8.0, -11.0, 10.0), (11.0, 11.0, 30.0)))
  ignore(not_deleted(b, [(8.0, 0.0, 20.0)]))
}

///|
test "the top beside a groove deleted: the groove's wall rises to the round side" {
  let post = rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 20.0)
  let vee = slab([(0.0, 14.0), (7.0, 21.0), (-7.0, 21.0)], -21.0, 21.0)
  let b = cut(post, vee)
  let a = @det.asin(0.6)
  close_to(
    @tess.measure(b).volume,
    2000.0 * PI - 1200.0 * a + 224.0 / 3.0,
    "before",
  )
  let r = deleted(b, [(8.0, 0.0, 20.0)])
  check(r, 1700.0 * PI - 600.0 * a + 704.0)
  assert_eq(r.body.faces.length(), b.faces.length() - 1)
}

///|
test "a cut across a shaft's notch deleted gives the notched shaft" {
  // beyond x = 0.3 z − 4 above z 30
  let notch = slab(
    [(5.0, 30.0), (13.0, 30.0), (13.0, 41.0), (8.3, 41.0)],
    -11.0,
    11.0,
  )
  let notched = cut(shaft(), notch)
  // y + z / 2 ≥ 22, as an outline in y and z swept along x
  let side : @values.Plane = { origin: ground.origin, x: ground.y, y: up, }
  let chunk = @extrude.extrude_region(
      side,
      {
        outer: @values.Loop2::polygon([
          @values.vec2(1.5, 41.0),
          @values.vec2(11.0, 22.0),
          @values.vec2(11.0, 41.0),
        ]),
        holes: [],
      },
      -11.0,
      11.0,
    ).brep
  let b = cut(notched, chunk)
  let f = (d : Double) => {
    let s = 100.0 - d * d
    100.0 * (d * @det.acos(d / 10.0) - s.sqrt()) + s * s.sqrt() / 3.0
  }
  check(
    deleted(b, [(0.0, 5.0, 34.0)]),
    4000.0 * PI - (f(8.0) - f(5.0)) / 0.3,
    faces=5,
  )
}

///|
test "a sketched chamfer beside a round corner deleted" {
  // a plate 160 × 100 whose corner is a round of 32.5 about (130, 67.5)
  let made = (bevel : Double?) => {
    let v = @values.vec2
    let r = 32.5
    let from = match bevel {
      Some(_) => PI * 2.0 / 9.0
      None => @det.atan2(12.5, 30.0)
    }
    let top = bevel.unwrap_or(80.0)
    let segs = [
      line2((0.0, 0.0), (160.0, 0.0)),
      line2((160.0, 0.0), (160.0, top)),
    ]
    if bevel is Some(_) {
      segs.push(
        line2(
          (160.0, top),
          (130.0 + r * @det.cos(from), 67.5 + r * @det.sin(from)),
        ),
      )
    }
    segs.push(
      Arc(center=v(130.0, 67.5), radius=r, start=from, sweep=PI / 2.0 - from),
    )
    segs.push(line2((130.0, 100.0), (0.0, 100.0)))
    segs.push(line2((0.0, 100.0), (0.0, 0.0)))
    @extrude.extrude_region(ground, { outer: { segs, }, holes: [], }, 0.0, 10.0).brep
  }
  let plain = made(None)
  let volume = @tess.measure(plain).volume
  for top in [70.0, 65.0] {
    check(
      deleted(made(Some(top)), [(157.5, 0.5 * top + 44.2, 5.0)]),
      volume,
      faces=7,
    )
  }
  let r = bevelled(plain, [at3(160.0, 80.0, 5.0)], 2.0)
  check(deleted(r, [(159.4, 80.0, 5.0)]), volume, faces=7)
}

///|
test "a boss or pocket that can't stand goes whole, one too large stays" {
  let p = block((0.0, 0.0, 0.0), (60.0, 40.0, 10.0))
  // a ramp from z 10 at x 20 to 20 at 40
  let ramp = join(p, slab([(18.0, 9.0), (40.0, 9.0), (40.0, 20.0)], 10.0, 30.0))
  let r = deleted(ramp, [(35.0, 10.0, 12.0)], grow=true)
  check(r, 24000.0, counts=(6, 12, 8))
  assert_eq(r.added.length(), 3)
  kept_whole(
    join(p, block((0.0, 10.0, 10.0), (20.0, 30.0, 20.0))),
    (20.0, 20.0, 15.0),
  )
  kept_whole(
    join(p, block((5.0, 5.0, 10.0), (55.0, 35.0, 40.0))),
    (5.0, 20.0, 25.0),
  )
  kept_whole(
    join(p, rod((30.0, 20.0, 10.0), (0.0, 0.0, 1.0), 19.0, 5.0)),
    (30.0, 20.0, 15.0),
  )
  // a hexagonal boss's side heals on its own
  let hex = Array::makei(6, k => {
    let t = PI / 3.0 * (k.to_double() + 0.5)
    let r = 8.0 / @det.cos(PI / 6.0)
    (30.0 + r * @det.cos(t), 20.0 + r * @det.sin(t))
  })
  let r = deleted(
    join(p, prism(hex, 9.0, 20.0)),
    [(38.0, 20.0, 15.0)],
    grow=true,
  )
  assert_eq(r.added, [])
  // the triangle past the side: half its base 8 tan 30° by 8 high
  let side = 16.0 * @det.tan(PI / 6.0)
  let whole = 24000.0 +
    10.0 * (3.0 * 8.0 * side + side * side * 3.0.sqrt() / 4.0)
  check(r, whole, faces=12)
}

///|
test "a ramp's slope takes the ramp along" {
  // the original names this another way of growing (Emptied), with the same result
  let p = block((0.0, 0.0, 0.0), (60.0, 40.0, 10.0))
  let ramp = join(p, slab([(18.0, 9.0), (40.0, 9.0), (40.0, 20.0)], 10.0, 30.0))
  let r = deleted(ramp, [(30.0, 20.0, 15.0)], grow=true)
  check(r, 24000.0, counts=(6, 12, 8))
  assert_eq(r.added.length(), 3)
}

///|
test "one wall of a notch is refused" {
  // the original takes the other wall along (Emptied), which isn't built here
  let b = slab(
    [
      (0.0, 0.0),
      (15.0, 0.0),
      (20.0, 5.0),
      (25.0, 0.0),
      (40.0, 0.0),
      (40.0, 20.0),
      (0.0, 20.0),
    ],
    0.0,
    10.0,
  )
  kept_whole(b, (17.5, 5.0, 2.5))
}
