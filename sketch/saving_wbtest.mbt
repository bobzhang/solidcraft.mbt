// Groups and weighted splines saved and read, ported from
// `crates/sketch/src/tests.rs`.

///|
fn read_back(sk : Sketch) -> Sketch raise {
  Sketch::from_json(@json.parse(sk.save()))
}

///|
test "groups save and load with the sketch" {
  let sk = Sketch::new()
  let (l, c) = group_profile(sk)
  guard! @json.parse(sk.save()) is Object(plain)
  assert_true(plain.get("groups") is None)
  sk.make_group(curve_ids(sk, [..l, c]), Free, name="Plate") |> ignore
  let back = read_back(sk)
  assert_eq(back, sk)
  assert_true(back.groups[0].scale is Free)
  back.validate_groups()
  back.groups[0] = { ..back.groups[0], length: 0.0 / 0.0, }
  let holds = try back.validate_groups() catch {
    _ => false
  } noraise {
    _ => true
  }
  assert_false(holds)
}

///|
/// A scale this version doesn't know reads as fixed, so the sketch still opens.
test "an unknown group scale reads as fixed" {
  let sk = Sketch::new()
  let (l, _) = group_profile(sk)
  sk.make_group(curve_ids(sk, l), Free) |> ignore
  let text = sk.save()
  let changed = text.replace(old="\"free\"", new="\"elastic\"")
  assert_true(changed != text)
  assert_true(Sketch::open(changed).sketch.groups[0].scale is Fixed)
}

///|
test "a spline with knots and weights reads as it was" {
  let sk = Sketch::new()
  let w = 0.7071067811865476
  let pts = [vec(2.0, 0.0), vec(2.0, 2.0), vec(0.0, 2.0)].map(p => {
    sk.add_point(p)
  })
  let nurbs : Nurbs = {
    knots: [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    weights: [1.0, w, 1.0],
  }
  sk.add_curve(
    Spline(pts~, control=true, degree=2, periodic=false, nurbs=Some(nurbs), handles=[]),
  )
  |> ignore
  assert_eq(read_back(sk), sk)
  assert_eq(Sketch::open(sk.save()).sketch, sk)
}
