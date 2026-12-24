// Shells opened at faces their walls run into smoothly, and at round ones: what the web app
// 0.70.0 gave for the same bodies (two pieces are added up), and what is refused.

///|
fn box(x : Double, y : Double, z : Double) -> @brep.Brep raise Error {
  @primitives.make_box(v3(0.0, 0.0, 0.0), v3(x, y, z)).brep
}

///|
fn can(r : Double, h : Double) -> @brep.Brep raise Error {
  @primitives.make_cylinder(v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), r, h).brep
}

///|
/// A block on a plate, rounded where it stands on it.
fn boss() -> @brep.Brep raise Error {
  let on = @primitives.make_box(v3(0.0, 0.0, 6.0), v3(12.0, 20.0, 8.0)).brep
  let b = combined(box(30.0, 20.0, 6.0), on, Union).0
  fillet(b, at_points([(12.0, 10.0, 6.0)]), 3.0).body
}

///|
/// A plate with half round ends.
fn slotted(l : Double, r : Double, h : Double) -> @brep.Brep raise Error {
  let mut b = box(l, 2.0 * r, h)
  for x in [0.0, l] {
    let end = @primitives.make_cylinder(v3(x, r, 0.0), v3(0.0, 0.0, 1.0), r, h).brep
    b = combined(b, end, Union).0
  }
  b
}

///|
fn shelled(
  name : String,
  b : @brep.Brep,
  volume : Double,
  area : Double,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  // (the app measures a wall that ends in mitres to about 5e-9)
  measures(name, b, volume, area, 1.0e-8)
  sized(name, b, volume, counts, within=1.0e-9)
}

///|
fn not_covered(
  b : @brep.Brep,
  at : Array[@values.Vec3],
  t : Double,
  why : String,
) -> Unit raise {
  ignore(shell(b, FacePicks::at(at), t)) catch {
    NotCovered(m) => {
      assert_eq(m, why)
      return
    }
    e => fail("\{e}")
  }
  fail("built, not refused: \{why}")
}

///|
test "shells opened where a wall runs on smoothly" {
  shelled(
    "one-t1",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([v3(15.0, 12.0, 12.0)]),
      1.0,
    ).body,
    1691.07078125,
    3475.71235857,
    (14, 34, 22),
  )
  shelled(
    "one-t5",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([v3(15.0, 12.0, 12.0)]),
      5.0,
    ).body,
    5696.99111843,
    2761.62830044,
    (12, 27, 18),
  )
  shelled(
    "two-t3",
    shell(
      fillet(
        box(30.0, 20.0, 12.0),
        at_points([(15.0, 0.0, 12.0), (15.0, 20.0, 12.0)]),
        3.0,
      ).body,
      FacePicks::at([v3(15.0, 10.0, 12.0)]),
      3.0,
    ).body,
    4060.11500823,
    2999.01767271,
    (14, 32, 20),
  )
  shelled(
    "all-t1",
    shell(
      fillet(
        box(30.0, 20.0, 12.0),
        at_points([
          (15.0, 0.0, 12.0),
          (30.0, 10.0, 12.0),
          (15.0, 20.0, 12.0),
          (0.0, 10.0, 12.0),
        ]),
        4.0,
      ).body,
      FacePicks::at([v3(15.0, 10.0, 12.0)]),
      1.0,
    ).body,
    1744.51619244,
    3563.69903378,
    (22, 44, 24),
  )
  shelled(
    "up-t4",
    shell(
      fillet(
        box(30.0, 20.0, 12.0),
        at_points([(0.0, 0.0, 6.0), (30.0, 0.0, 6.0)]),
        4.0,
      ).body,
      FacePicks::at([v3(15.0, 0.0, 6.0)]),
      4.0,
    ).body,
    5709.59289474,
    3177.06192983,
    (14, 32, 20),
  )
  shelled(
    "can-t1",
    shell(
      fillet(can(10.0, 15.0), at_points([(10.0, 0.0, 15.0)]), 3.0).body,
      FacePicks::at([v3(0.0, 0.0, 15.0)]),
      1.0,
    ).body,
    1183.26371392,
    2415.74571275,
    (7, 11, 6),
  )
  shelled(
    "can-t3",
    shell(
      fillet(can(10.0, 15.0), at_points([(10.0, 0.0, 15.0)]), 3.0).body,
      FacePicks::at([v3(0.0, 0.0, 15.0)]),
      3.0,
    ).body,
    2751.91003047,
    2013.67746824,
    (5, 7, 4),
  )
  shelled(
    "round-t1",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([v3(15.0, 1.1715728752538097, 10.82842712474619)]),
      1.0,
    ).body,
    2058.67457412,
    4235.6333884,
    (13, 30, 20),
  )
  shelled(
    "chain2",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([
        v3(15.0, 12.0, 12.0),
        v3(15.0, 1.1715728752538097, 10.82842712474619),
      ]),
      1.0,
    ).body,
    1587.90365767,
    3302.23262091,
    (12, 30, 20),
  )
  shelled(
    "chain3",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([
        v3(15.0, 12.0, 12.0),
        v3(15.0, 1.1715728752538097, 10.82842712474619),
        v3(15.0, 0.0, 4.0),
      ]),
      1.0,
    ).body,
    1341.13274123,
    2800.83185307,
    (12, 30, 20),
  )
  shelled(
    "chain-side",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([
        v3(15.0, 1.1715728752538097, 10.82842712474619),
        v3(15.0, 0.0, 4.0),
      ]),
      1.0,
    ).body,
    1811.90365767,
    3734.23262041,
    (12, 30, 20),
  )
  shelled(
    "out-one",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([v3(15.0, 12.0, 12.0)]),
      1.0,
      side=Outside,
    ).body,
    1904.6165386,
    3937.8761965,
    (13, 33, 22),
  )
  shelled(
    "both-one",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([v3(15.0, 12.0, 12.0)]),
      1.0,
      side=Both,
    ).body,
    1743.24796971,
    3615.61532037,
    (13, 33, 22),
  )
  shelled(
    "three",
    shell(
      fillet(
        box(30.0, 20.0, 12.0),
        at_points([(15.0, 0.0, 12.0), (30.0, 10.0, 12.0), (0.0, 10.0, 12.0)]),
        4.0,
      ).body,
      FacePicks::at([v3(15.0, 12.0, 12.0)]),
      1.5,
    ).body,
    2441.23834859,
    3380.01874973,
    (20, 44, 26),
  )
  shelled(
    "all-round",
    shell(
      fillet(
        box(30.0, 20.0, 12.0),
        at_points([
          (15.0, 0.0, 12.0),
          (30.0, 10.0, 12.0),
          (15.0, 20.0, 12.0),
          (0.0, 10.0, 12.0),
          (0.0, 0.0, 6.0),
          (30.0, 0.0, 6.0),
          (0.0, 20.0, 6.0),
          (30.0, 20.0, 6.0),
        ]),
        3.0,
      ).body,
      FacePicks::at([v3(15.0, 10.0, 12.0)]),
      1.0,
    ).body,
    1664.18284906,
    3409.60168588,
    (38, 76, 40),
  )
  shelled(
    "pillow-side",
    shell(
      fillet(
        fillet(
          box(30.0, 20.0, 12.0),
          at_points([
            (0.0, 0.0, 6.0),
            (30.0, 0.0, 6.0),
            (0.0, 20.0, 6.0),
            (30.0, 20.0, 6.0),
          ]),
          3.0,
        ).body,
        at_points([(15.0, 0.0, 12.0)]),
        2.0,
        tangent_chain=true,
      ).body,
      FacePicks::at([v3(15.0, 0.0, 6.0)]),
      1.0,
    ).body,
    1825.32354952,
    3721.8830867,
    (38, 86, 50),
  )
  shelled(
    "can-both",
    shell(
      fillet(
        can(10.0, 15.0),
        at_points([(10.0, 0.0, 15.0), (10.0, 0.0, 0.0)]),
        3.0,
      ).body,
      FacePicks::at([v3(0.0, 0.0, 15.0)]),
      1.0,
    ).body,
    1116.17355172,
    2280.51819079,
    (9, 15, 8),
  )
  shelled(
    "can-chain",
    shell(
      fillet(can(10.0, 15.0), at_points([(10.0, 0.0, 15.0)]), 3.0).body,
      FacePicks::at([
        v3(0.0, 0.0, 15.0),
        v3(9.121320343559642, 0.0, 14.121320343559642),
      ]),
      1.0,
    ).body,
    970.752129959,
    2004.33611299,
    (5, 7, 4),
  )
  shelled(
    "can-round",
    shell(
      fillet(can(10.0, 15.0), at_points([(10.0, 0.0, 15.0)]), 3.0).body,
      FacePicks::at([v3(9.121320343559642, 0.0, 14.121320343559642)]),
      1.0,
    ).body,
    1124.690169985,
    2356.194490192,
    (8, 10, 6),
  )
  shelled(
    "hollow-round",
    shell(
      boss(),
      FacePicks::at([v3(12.878679656440358, 10.0, 6.878679656440357)]),
      1.0,
    ).body,
    1941.86283306,
    3939.15044408,
    (20, 50, 32),
  )
  shelled(
    "hollow-top",
    shell(boss(), FacePicks::at([v3(24.0, 10.0, 6.0)]), 1.0).body,
    1788.82300165,
    3650.07520085,
    (18, 46, 30),
  )
  shelled(
    "hollow-wall",
    shell(boss(), FacePicks::at([v3(12.0, 10.0, 12.0)]), 1.0).body,
    1968.82300165,
    3990.07520688,
    (18, 46, 30),
  )
  shelled(
    "out-two",
    shell(
      fillet(
        box(30.0, 20.0, 12.0),
        at_points([(15.0, 0.0, 12.0), (15.0, 20.0, 12.0)]),
        4.0,
      ).body,
      FacePicks::at([v3(15.0, 10.0, 12.0)]),
      2.0,
      side=Outside,
    ).body,
    4165.62830044,
    4394.19467106,
    (14, 32, 20),
  )
  shelled(
    "out-can",
    shell(
      fillet(can(10.0, 15.0), at_points([(10.0, 0.0, 15.0)]), 3.0).body,
      FacePicks::at([v3(0.0, 0.0, 15.0)]),
      1.0,
      side=Outside,
    ).body,
    1318.13297168,
    2727.74541072,
    (5, 7, 4),
  )
  shelled(
    "both-can",
    shell(
      fillet(can(10.0, 15.0), at_points([(10.0, 0.0, 15.0)]), 3.0).body,
      FacePicks::at([v3(0.0, 0.0, 15.0)]),
      1.0,
      side=Both,
    ).body,
    1187.35895628,
    2471.15104765,
    (5, 7, 4),
  )
  shelled(
    "top-and-side",
    shell(
      fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body,
      FacePicks::at([v3(15.0, 12.0, 12.0), v3(30.0, 10.0, 5.0)]),
      1.0,
    ).body,
    1498.00219778,
    3116.28758074,
    (13, 32, 21),
  )
}

///|
test "plates with half round ends opened" {
  let b = slotted(20.0, 6.0, 10.0)
  let at = (p : Array[@values.Vec3]) => shell(b, FacePicks::at(p), 1.0).body
  measures(
    "side",
    at([v3(10.0, 0.0, 5.0)]),
    1142.65482457,
    2347.59283446,
    1.0e-9,
  )
  measures(
    "end",
    at([v3(26.0, 6.0, 5.0)]),
    1200.43719272,
    2469.97889772,
    1.0e-9,
  )
  measures(
    "both",
    at([v3(26.0, 6.0, 5.0), v3(10.0, 0.0, 5.0)]),
    1022.43097027,
    2147.83453565,
    1.0e-8,
  )
  measures(
    "top",
    at([v3(10.0, 6.0, 10.0)]),
    1024.11500823,
    2125.92912831,
    1.0e-9,
  )
}

///|
test "openings that aren't covered" {
  let round = fillet(box(30.0, 20.0, 12.0), at_points([(15.0, 0.0, 12.0)]), 4.0).body
  let s = 4.0 * (1.0 - 0.5.sqrt())
  // the app: "an edge of the wall closes to nothing"
  not_covered(
    round,
    [v3(15.0, s, 12.0 - s)],
    1.3,
    "walls that close behind an opened round face",
  )
  let b = fillet(
      can(8.38, 17.34),
      at_points([(8.38, 0.0, 0.0), (8.38, 0.0, 17.34)]),
      3.39,
    ).body
  let s = 3.39 * (1.0 - 0.5.sqrt())
  not_covered(
    b,
    [v3(8.38, 0.0, 8.67), v3(8.38 - s, 0.0, 17.34 - s)],
    2.47,
    "a shell that comes apart into unlike pieces",
  )
}

///|
test "a chain that opens the whole body" {
  let b = fillet(
      can(10.0, 15.0),
      at_points([(10.0, 0.0, 0.0), (10.0, 0.0, 15.0)]),
      3.0,
    ).body
  ignore(shell(b, FacePicks::at([v3(0.0, 0.0, 15.0)]), 1.0, tangent_chain=true)) catch {
    Refused(m) => {
      assert_true(m.has_prefix("Tangent Chain opens every face of this body"))
      return
    }
    e => fail("\{e}")
  }
  fail("not refused")
}
