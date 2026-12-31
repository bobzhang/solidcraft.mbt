// Fillets round and along bars and tubes: the original's own tests
// (`crates/feature-weld/src/weld_build_tests.rs`), and welds laid in the app.

///|
let up : Array[Double] = [0.0, 0.0, 1.0]

///|
fn rod(
  from : Array[Double],
  way : Array[Double],
  radius : Double,
  length : Double,
) -> @brep.Brep raise {
  @primitives.make_cylinder(at(from), at(way), radius, length).brep
}

///|
/// The round face of `body` through `p`, picked there.
fn round_face(
  name : String,
  body : @brep.Brep,
  p : Array[Double],
) -> @weld.Pick raise {
  let near = @faces.Nearness::of(body).distances(at(p))
  for i, f in body.faces {
    if f.surface is Cylinder(..) && near[i] < 1.0e-3 {
      return {
        ..no_pick(),
        face: Some(at(p)),
        body: Some(name),
        index: Some(i.to_uint64()),
      }
    }
  }
  fail("no round face at \{p[0]}, \{p[1]}, \{p[2]}")
}

///|
fn stud_and_plate() -> Array[(String, @brep.Brep)] raise {
  [
    ("stud", rod([0.0, 0.0, 0.0], up, 5.0, 40.0)),
    ("plate", block([-40.0, -40.0, -8.0], [40.0, 40.0, 0.0])),
  ]
}

///|
fn at_foot(
  parts : Array[(String, @brep.Brep)],
  radius : Double,
  z : Double,
  edit : (@weld.Settings) -> @weld.Settings,
) -> @weld.Settings raise {
  let line = [
    round_face(parts[0].0, parts[0].1, [radius, 0.0, 20.0]),
    face(parts[1].0, parts[1].1, up, [radius + 7.0, 0.0, 0.0]),
  ]
  fillet([("z", z)], line, edit=s => edit({ ..s, face: "flat", }))
}

///|
test "a fillet round a stud runs closed whatever its face, ends or side" {
  let parts = stud_and_plate()
  let ring = (edit : (@weld.Settings) -> @weld.Settings) => {
    let made = built(at_foot(parts, 5.0, 4.0, edit), parts)
    assert_eq(made.beads.length(), 1)
    volume(made.beads)
  }
  // legs of 4 round a stud of radius 5: a triangle of area 8 turned about the axis
  let flat = ring(s => s)
  let want = 2.0 * PI * (5.0 + 4.0 / 3.0) * 8.0
  assert_true(near(flat, want, 1.0e-9 * want))
  // a closed run has no ends, and a solid stud no inside
  assert_true(near(ring(s => { ..s, ends: "tapered", }), flat, 1.0e-6 * flat))
  assert_true(near(ring(s => { ..s, both_sides: true, }), flat, 1.0e-6 * flat))
  assert_true(near(ring(s => { ..s, all_around: true, }), flat, 1.0e-6 * flat))
  let other = at_foot(parts, 5.0, 4.0, s => { ..s, side: "other", })
  assert_true(refusal(other, parts).contains("no inside"))
  let both = at_foot(parts, 5.0, 4.0, s => { ..s, both_sides: true, })
  assert_true(built(both, parts).notices.any(n => n is OtherSideNotBuilt(_)))
  let convex = ring(s => { ..s, face: "convex", })
  let concave = ring(s => { ..s, face: "concave", })
  assert_true(convex > flat * 1.01)
  assert_true(concave < flat * 0.99 && concave > 0.0)
}

///|
test "a tube's other side is its inside" {
  let tube = op(
    rod([0.0, 0.0, 0.0], up, 20.0, 40.0),
    rod([0.0, 0.0, -1.0], up, 16.0, 42.0),
    Difference,
  )
  let parts = [
    ("tube", tube),
    ("plate", block([-60.0, -60.0, -8.0], [60.0, 60.0, 0.0])),
  ]
  let laid = (edit : (@weld.Settings) -> @weld.Settings) => {
    built(at_foot(parts, 20.0, 4.0, edit), parts).beads
  }
  let outside = 2.0 * PI * (20.0 + 4.0 / 3.0) * 8.0
  let inside = 2.0 * PI * (16.0 - 4.0 / 3.0) * 8.0
  let arrow = laid(s => s)
  assert_eq(arrow.length(), 1)
  assert_true(near(volume(arrow), outside, 1.0e-6))
  let other = laid(s => { ..s, side: "other", })
  assert_eq(other.length(), 1)
  assert_true(near(volume(other), inside, 1.0e-6))
  let both = laid(s => { ..s, both_sides: true, })
  assert_eq(both.length(), 2)
  assert_true(near(volume(both), outside + inside, 1.0e-6))
}

///|
fn lying_rod() -> Array[(String, @brep.Brep)] raise {
  [
    ("rod", rod([-30.0, 0.0, 10.0], [1.0, 0.0, 0.0], 10.0, 60.0)),
    ("plate", block([-40.0, -40.0, -8.0], [40.0, 40.0, 0.0])),
  ]
}

///|
/// The rod's side `z` above the plate, on the side of +y.
fn rod_side(z : Double) -> Array[Double] {
  [0.0, (100.0 - (10.0 - z) * (10.0 - z)).sqrt(), z]
}

///|
test "a fillet along a rod lying on a plate builds on either side, on both and all around" {
  let parts = lying_rod()
  let line = [
    round_face("rod", parts[0].1, rod_side(5.0)),
    face("plate", parts[1].1, up, [0.0, 15.0, 0.0]),
  ]
  let laid = (edit : (@weld.Settings) -> @weld.Settings) => {
    built(
      fillet([("z", 5.0)], line, edit=s => edit({ ..s, face: "flat", })),
      parts,
    )
  }
  // 5 out on the plate past the rod's side, 5 up the rod, the groove under it filled
  let arrow = laid(s => s)
  assert_eq(arrow.beads.length(), 1)
  assert_true(arrow.notices.all(n => !(n is LargerThanParts(..))))
  let (lo, hi) = box_of(arrow.beads[0])
  assert_true(lo.y > 0.0 && lo.y < 1.0 && near(hi.y, 15.0, 1.0e-6))
  assert_true(near(lo.z, 0.0, 1.0e-6) && near(hi.z, 5.0, 1.0e-6))
  assert_true(near(lo.x, -30.0, 1.0e-6) && near(hi.x, 30.0, 1.0e-6))
  // under the rod from where it stands 0.02 off the plate to the toe up its side, then the flat
  // face down to the toe on the plate
  let (from, toe) = ((100.0 - 9.98 * 9.98).sqrt(), 75.0.sqrt())
  let steps = 20000
  let mut under = 0.0
  for i in 0..<steps {
    let x = from + (toe - from) * (i.to_double() + 0.5) / steps.to_double()
    under += (10.0 - (100.0 - x * x).sqrt()) * (toe - from) / steps.to_double()
  }
  let want = 60.0 * (under + 0.5 * 5.0 * (15.0 - toe))
  let here = volume(arrow.beads)
  assert_true(near(here, want, 1.0e-3 * here))
  let other = laid(s => { ..s, side: "other", })
  assert_eq(other.beads.length(), 1)
  let (lo, hi) = box_of(other.beads[0])
  assert_true(hi.y < 0.0 && near(lo.y, -15.0, 1.0e-6))
  assert_true(near(volume(other.beads), here, 1.0e-6 * here))
  assert_eq(laid(s => { ..s, both_sides: true, }).beads.length(), 2)
  // all around: a bead across each end as well, as wide as the side beads reach
  let around = laid(s => { ..s, all_around: true, })
  assert_eq(around.beads.length(), 4)
  for x in [-1.0, 1.0] {
    let ends = around.beads.filter(b => {
      let (lo, hi) = box_of(b)
      (lo.x + hi.x) / 2.0 * x > 31.0
    })
    assert_eq(ends.length(), 1)
    let (lo, hi) = box_of(ends[0])
    assert_true(near(lo.x.abs().min(hi.x.abs()), 30.0, 1.0e-6))
    assert_true(near(lo.x.abs().max(hi.x.abs()), 35.0, 1.0e-6))
    assert_true(near(lo.y, -15.0, 1.0e-6) && near(hi.y, 15.0, 1.0e-6))
    assert_true(near(lo.z, 0.0, 1.0e-6) && near(hi.z, 5.0, 1.0e-6))
    // kept inside the side beads seen along the rod
    let caster = @boolean.Caster::new(ends[0])
    for
      at in [
        (0.0, 2.0, true),
        (12.0, 1.0, true),
        (-12.0, 1.0, true),
        (14.0, 2.0, false),
        (-11.0, 3.5, false),
      ] {
      assert_eq(
        caster.hits(vec3(31.0 * x, at.0, at.1), vec3(0.1, 0.2, 1.0)).length() %
        2 ==
        1,
        at.2,
      )
    }
  }
}

///|
test "a rod's face picked just above the plate it lies on is the rod's" {
  let parts = lying_rod()
  let (lying, plate) = (parts[0], parts[1])
  let line = [
    round_face("rod", lying.1, rod_side(0.04)),
    face("plate", plate.1, up, [0.0, 15.0, 0.0]),
  ]
  let s = fillet([("z", 5.0)], line, edit=s => { ..s, face: "flat", })
  let made = built(s, [plate, lying])
  assert_eq(made.beads.length(), 1)
  let (lo, hi) = box_of(made.beads[0])
  assert_true(near(lo.x, -30.0, 1.0e-6) && near(hi.x, 30.0, 1.0e-6))
}

///|
test "rings and beads along a rod, as in the app" {
  // a rod of radius 27.8 picked by its rim
  let post = rod([100.0, 100.0, 0.0], up, 27.8, 30.0)
  let plate = block([0.0, 0.0, -12.0], [220.0, 220.0, 0.0])
  let parts = [("Post", post), ("Plate", plate)]
  let rims = []
  for i, e in post.edges {
    if near(post.vertices[e.vertices.0].point.z, 0.0, 1.0e-9) &&
      e.vertices.0 == e.vertices.1 {
      rims.push(i)
    }
  }
  assert_eq(rims.length(), 1)
  let line = [
    {
      ..no_pick(),
      edge: Some(vec3(127.60426753479833, 103.29308576676655, 0.0)),
      body: Some("Post"),
      index: Some(rims[0].to_uint64()),
    },
  ]
  let made = built(fillet([("z", 4.2)], line, edit=flat_by_leg), parts)
  assert_eq(made.beads.length(), 1)
  assert_true(near(volume(made.beads), 1618.1966767522601, 1.0e-7))
  assert_eq(made.beads[0].faces.length(), 3)
  assert_eq(made.beads[0].edges.length(), 5)
  // two sizes on a rod of 10.7 lying on a plate, on both sides
  let parts = [
    ("Post", rod([100.0, 100.0, 10.7], [1.0, 0.0, 0.0], 10.7, 67.0)),
    ("Plate", block([0.0, 0.0, -13.0], [220.0, 220.0, 0.0])),
  ]
  let line = [
    round_face("Post", parts[0].1, [146.9, 89.3, 10.7]),
    face("Plate", parts[1].1, up, [146.9, 87.3, 0.0]),
  ]
  let s = fillet([("a", 3.5)], line, edit=s => {
    ..flat_by_leg(s),
    both_sides: true,
  })
  let made = built(s, parts)
  assert_eq(made.beads.length(), 2)
  assert_true(near(volume([made.beads[0]]), 1980.591053777017, 1.0e-7))
  assert_true(near(volume([made.beads[1]]), 1980.591053777017, 1.0e-7))
}

///|
test "a post grown from its plate is welded round its picked foot, as in the app" {
  let one = op(
    block([0.0, 0.0, -8.0], [220.0, 220.0, 0.0]),
    rod([100.0, 100.0, 0.0], up, 10.3, 24.0),
    Union,
  )
  let q : Array[Double] = [89.71940838792072, 100.6320095771783, 0.0]
  let mut foot = -1
  for i, e in one.edges {
    if e.curve is Circle(radius~, ..) &&
      near(radius, 10.3, 1.0e-9) &&
      near(one.vertices[e.vertices.0].point.z, 0.0, 1.0e-9) {
      foot = i
    }
  }
  let line = [
    {
      ..no_pick(),
      edge: Some(at(q)),
      body: Some("Plate"),
      index: Some(foot.to_uint64()),
    },
  ]
  let made = built(
    fillet([("z", 3.5)], line, edit=s => { ..s, face: "flat", }),
    [("Plate", one)],
  )
  assert_eq(made.beads.length(), 1)
  assert_true(near(volume(made.beads), 441.2890480742464, 1.0e-7))
}

///|
test "blended toes run out over the plate and round the bar, as in the app" {
  let parts = [
    ("Post", rod([100.0, 100.0, 11.0], [1.0, 0.0, 0.0], 11.0, 80.0)),
    ("Plate", block([0.0, 0.0, -15.0], [220.0, 220.0, 0.0])),
  ]
  let line = [
    round_face("Post", parts[0].1, [156.0, 89.0, 11.0]),
    face("Plate", parts[1].1, up, [156.0, 87.0, 0.0]),
  ]
  let s = fillet([("z", 6.8)], line, edit=s => {
    ..s,
    face: "flat",
    blend_toes: true,
  })
  let made = built(s, parts)
  assert_eq(made.beads.length(), 1)
  assert_true(near(volume(made.beads), 3712.5153272002976, 1.0e-7))
}

///|
test "a hole under the toe of a ring is told, as in the app" {
  // both holes lie partly under the post; the second is over a tenth of the joint
  let drilled = (x : Double, y : Double, radius : Double, thick : Double) => {
    op(
      block([0.0, 0.0, -thick], [220.0, 220.0, 0.0]),
      rod([x, y, -thick - 1.0], up, radius, thick + 2.0),
      Difference,
    )
  }
  let ring = (post : Double, plate : @brep.Brep, z : Double) => {
    let parts = [
      ("Post", rod([100.0, 100.0, 0.0], up, post, 33.0)),
      ("Plate", plate),
    ]
    let line = [
      round_face("Post", parts[0].1, [100.0 + post, 100.0, 16.5]),
      face("Plate", plate, up, [101.0 + post, 100.0, 0.0]),
    ]
    built(fillet([("z", z)], line, edit=s => { ..s, face: "flat", }), parts)
  }
  let one = ring(
    26.3,
    drilled(89.78084281425336, 125.53074277049149, 1.5, 4.0),
    6.9,
  )
  assert_true(one.notices.any(n => n is HoleUnderToe(..)))
  let two = ring(
    20.2,
    drilled(82.90696932536125, 113.20561631866754, 2.3, 19.0),
    2.8,
  )
  assert_false(two.notices.any(n => n is HoleUnderToe(..)))
}
