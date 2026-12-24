// Ported from crates/geom/src/drawing_view_tests.rs.

///|
fn close(a : Vec3, b : Vec3) -> Bool {
  (a - b).len() < 1.0e-12
}

///|
let minus_y : Vec3 = vec3(0.0, -1.0, 0.0)

///|
test "each named view looks from where its name says" {
  let r = 1.0 / 3.0.sqrt()
  for
    row in [
      (NamedView::Front, minus_y),
      (Back, vec3(0.0, 1.0, 0.0)),
      (Top, vec3(0.0, 0.0, 1.0)),
      (Bottom, vec3(0.0, 0.0, -1.0)),
      (Left, vec3(-1.0, 0.0, 0.0)),
      (Right, vec3(1.0, 0.0, 0.0)),
      (IsoFrontRight, vec3(r, -r, r)),
      (IsoFrontLeft, vec3(-r, -r, r)),
      (IsoBackRight, vec3(r, r, r)),
      (IsoBackLeft, vec3(-r, r, r)),
    ] {
    let basis = row.0.basis()
    assert_true(close(basis.x.cross(basis.y), row.1))
    assert_true(basis.y.z >= 0.0)
    // The same basis from the direction and an up, the principal ones exactly.
    let up = match row.0 {
      Top => vec3(0.0, 1.0, 0.0)
      Bottom => minus_y
      _ => vec3(0.0, 0.0, 1.0)
    }
    let built = basis_looking(
      vec3(0.0, 0.0, 0.0) - basis.x.cross(basis.y),
      up,
      vec3_zero,
    )
    assert_true(close(built.x, basis.x) && close(built.y, basis.y))
  }
  for
    bad in [
      (vec3_zero, vec3(0.0, 0.0, 1.0), vec3_zero),
      (vec3(@double.not_a_number, 1.0, 0.0), vec3(0.0, 0.0, 1.0), vec3_zero),
      (vec3(0.0, 1.0, 0.0), vec3_zero, vec3_zero),
      (vec3(0.0, 0.0, 1.0), vec3(1.0e-12, 0.0, 1.0), vec3_zero),
      (vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, 1.0e13, 0.0)),
    ] {
    assert_true(fails(() => basis_looking(bad.0, bad.1, bad.2)))
  }
}

///|
test "the view's centre lands on its position" {
  let frame = ViewFrame::new(
    Front.basis(),
    Scale::parse("2:1"),
    vec2(50.0, 10.0),
    vec2(210.0, 148.5),
  )
  assert_eq(frame.to_paper(vec3(50.0, 0.0, 10.0)), vec2(210.0, 148.5))
  assert_eq(frame.to_paper(vec3(0.0, 7.0, 0.0)), vec2(110.0, 128.5))
  assert_eq(
    frame.boundary(rect(0.0, 0.0, 100.0, 20.0)),
    rect(110.0, 128.5, 310.0, 168.5),
  )
  for
    bad in [
      rect(10.0, 0.0, 0.0, 10.0),
      rect(@double.not_a_number, 0.0, 10.0, 10.0),
      rect(0.0, 0.0, 1.0e308, 10.0),
    ] {
    assert_true(fails(() => frame.boundary(bad)))
  }
}

///|
test "a scale reads as paper to model, a number or a fraction" {
  for
    row in [
      ("1:1", "1:1"),
      ("1:2.5", "1:2.5"),
      ("1:100000", "1:100000"),
      ("3:7", "3:7"),
      ("3", "3:1"),
      ("0.1", "1:10"),
      ("0.50", "1:2"),
      ("2.5", "5:2"),
      ("0.75", "3:4"),
      ("007", "7:1"),
      (" 2 ", "2:1"),
      ("0.00001", "1:100000"),
      ("1/4", "1:4"),
      (" 1 / 2.5 ", "1:2.5"),
    ] {
    assert_eq("\{Scale::parse(row.0)}", row.1)
  }
  for
    text in [
      "", "1:", ":2", "1:2:3", "0:1", "1:0", "-1:2", "1:100001", "1001:1", "1 0:1",
      "1e3:1", "NaN:1", "1..5:1", "1:2.", "١:٢", "0", "-3", "+3", "1001", "0.000009",
      "0.1234567", ".5", "5.", "1/0", "1/4/2", "1/2:3", "/", "99999999999999999999999",
      "½", "1000001:1000001",
    ] {
    assert_true(fails(() => Scale::parse(text)))
  }
  for
    row in [
      ("1:1", "2:1"),
      ("1.5:1", "3:1"),
      ("1:2", "1:1"),
      ("1:5", "1:2.5"),
      ("2:3", "4:3"),
      ("1.5:2", "3:2"),
    ] {
    assert_eq("\{Scale::parse(row.0).doubled()}", row.1)
  }
}

///|
test "the fitted scale is the largest preset that fits" {
  let a3 = vec2(400.0, 277.0)
  for
    row in [
      (vec2(100.0, 20.0), Some("2:1")),
      (vec2(400.0, 10.0), Some("1:1")),
      (vec2(400.1, 10.0), Some("1:2")),
      (vec2(250.0, 10.0), Some("1.5:1")),
      (vec2(2001.0, 10.0), Some("1:6")),
      (vec2(1.0, 1.0), Some("50:1")),
      (vec2(4.0e6, 1.0), Some("1:10000")),
      (vec2(5.0e6, 1.0), None),
      (vec2(0.0, 20.0), Some("10:1")),
      (vec2(0.0, 0.0), Some("50:1")),
      (vec2(-1.0, 1.0), None),
      (vec2(@double.not_a_number, 1.0), None),
    ] {
    assert_eq(Scale::fit(row.0, a3).map(s => "\{s}"), row.1)
  }
  // It fits exactly though its factor rounds.
  assert_eq(
    Scale::fit(vec2(1675.75, 1.0), vec2(335.15, 1000.0)).map(s => "\{s}"),
    Some("1:5"),
  )
}

///|
test "projected views of the front are the named views in either angle" {
  for
    row in [
      (ProjectedSide::Right, NamedView::Right, NamedView::Left),
      (Left, Left, Right),
      (Above, Top, Bottom),
      (Below, Bottom, Top),
    ] {
    assert_eq(projected_basis(Front.basis(), row.0, Third), row.1.basis())
    assert_eq(projected_basis(Front.basis(), row.0, First), row.2.basis())
  }
  let leaning = basis_looking(
    vec3(0.3, 1.0, -0.2),
    vec3(0.1, 0.2, 1.0),
    vec3(5.0, -7.0, 2.0),
  )
  for side in ([Left, Right, Above, Below] : Array[ProjectedSide]) {
    let mut basis = leaning
    for _ in 0..<4 {
      basis = projected_basis(basis, side, Third)
    }
    assert_true(close(basis.x, leaning.x) && close(basis.y, leaning.y))
  }
}
