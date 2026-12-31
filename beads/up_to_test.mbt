// The original's tests of a fillet's size measured up to a pick, with their numbers.

///|
/// The straight edge of `body` whose points all have the coordinates given.
fn edge_along(
  name : String,
  body : @brep.Brep,
  x? : Double,
  y? : Double,
  z~ : Double,
  bare~ : Bool = false,
) -> @weld.Pick raise {
  let part = @beads.Part::new(name, body)
  let same = (want : Double?, v : Double) => {
    want is None || (want is Some(w) && (v - w).abs() < 1.0e-9)
  }
  for i, e in part.edges() {
    if e.1.all(p => same(x, p.x) && same(y, p.y) && same(Some(z), p.z)) {
      return {
        ..no_pick(),
        edge: if bare {
          None
        } else {
          Some(part.edge_middle(i))
        },
        body: Some(name),
        index: Some(i.to_uint64()),
      }
    }
  }
  fail("no such edge of \{name}")
}

///|
fn vertex(p : Array[Double]) -> @weld.Pick {
  { ..no_pick(), point: Some(at(p)), }
}

///|
/// The size, or why there is none.
fn up_to(
  s : @weld.Settings,
  parts : Array[(String, @brep.Brep)],
  key : String,
  target : @weld.Pick,
) -> (Double, String) raise {
  (@beads.size_up_to(s, parts_of(parts), key, target), "") catch {
    @beads.Refusal::Refused(why) => (0.0, why)
    e => raise e
  }
}

///|
test "a fillet's size is taken up to an edge, a face or a vertex" {
  let web = block([-4.0, -20.0, 8.0], [4.0, 20.0, 40.0])
  let base = block([-30.0, -20.0, 0.0], [12.0, 20.0, 8.0])
  let parts = [("web", web), ("base", base)]
  let line = [
    face("web", web, [1.0, 0.0, 0.0], [4.0, 0.0, 20.0]),
    face("base", base, [0.0, 0.0, 1.0], [8.0, 0.0, 8.0]),
  ]
  let s = fillet([("z", 1.0)], line, edit=flat_by_leg)
  let size = (key, target) => up_to(s, parts, key, target)
  let edge = edge_along("base", base, x=12.0, z=8.0)
  for
    target in [
      edge,
      face("base", base, [1.0, 0.0, 0.0], [12.0, 0.0, 4.0]),
      vertex([12.0, 20.0, 8.0]),
    ] {
    assert_true(near(size("z", target).0, 8.0, 1.0e-9))
    assert_true(near(size("z2", target).0, 8.0, 1.0e-9))
  }
  assert_true(near(size("a", edge).0, 8.0 / 2.0.sqrt(), 1.0e-9))
  let top = edge_along("web", web, x=4.0, z=40.0)
  assert_true(near(size("z1", top).0, 32.0, 1.0e-9))
  assert_true(size("z1", edge).1.contains("other leg's face"))
  let across = edge_along("base", base, y=20.0, z=8.0)
  assert_true(size("z", across).1.contains("does not run along"))
  let air = size("z", vertex([50.0, 0.0, 50.0])).1
  assert_true(air.contains("not on one of the joint's faces"))
  assert_true(size("h", edge).1.contains("z, a, z1 or z2"))
  let spot = up_to({ ..s, weld_type: "spot", }, parts, "z", edge).1
  assert_true(spot.has_prefix("not built yet"))
  // a block standing on the plate, one wider than it, and one over it that doesn't reach it
  for case in [(20.0, 8.0, 6.0), (30.0, 8.0, 6.0), (20.0, 100.0, 0.0)] {
    let (y, z, leg) = case
    let end = block([10.0, -y, z], [14.0, y, z + 10.0])
    let target = face("end", end, [1.0, 0.0, 0.0], [10.0, 0.0, z + 5.0])
    let got = up_to(s, [..parts, ("end", end)], "z", target)
    assert_true(near(got.0, leg, 1.0e-9))
    assert_eq(got.1.contains("does not reach"), leg == 0.0)
  }
  // a part and an index alone are an edge
  let tee = op(web, base, Union)
  let line = [edge_along("tee", tee, x=4.0, z=8.0, bare=true)]
  let s = fillet([("z", 1.0)], line, edit=s => { ..s, face: "flat", })
  let target = edge_along("tee", tee, x=12.0, z=8.0, bare=true)
  assert_true(near(up_to(s, [("tee", tee)], "z", target).0, 8.0, 1.0e-9))
}

///|
test "a fillet's size is taken up to a separate step on the plate" {
  // FO26: the joint picked as the web's foot edge
  let web = block([-4.0, -20.0, 8.0], [4.0, 20.0, 40.0])
  let step = block([16.0, -20.0, 8.0], [20.0, 20.0, 18.0])
  let parts = [("web", web), ("step", step)]
  let line = [edge_along("web", web, x=4.0, z=8.0)]
  let s = fillet([("z", 1.0)], line, edit=s => { ..s, face: "flat", })
  for
    target in [
      edge_along("step", step, x=16.0, z=8.0),
      face("step", step, [1.0, 0.0, 0.0], [16.0, 5.0, 12.0]),
      vertex([16.0, 20.0, 8.0]),
      vertex([16.0, 3.0, 8.0]),
    ] {
    assert_true(near(up_to(s, parts, "z", target).0, 12.0, 1.0e-9))
    assert_true(near(up_to(s, parts, "a", target).0, 12.0 / 2.0.sqrt(), 1.0e-9))
  }
  let top = up_to(s, parts, "z", edge_along("step", step, x=16.0, z=18.0)).1
  assert_true(top.contains("does not lie on one of the joint's faces"))
}
