// The tests of crates/doc/src/frame_sizes_tests.rs.

///|
test "every size builds with its published area" {
  let all = @frame.standard_sizes()
  for family in ["RSC", "PFC", "RSA", "SHS", "RHS", "CHS"] {
    assert_true(all.iter().any(s => s.family == family), msg=family)
  }
  let names : Map[String, Bool] = Map([])
  for s in all {
    let got = @frame.section(s.profile.region()).area
    assert_true(
      (got / s.area - 1.0).abs() <= 0.005,
      msg="\{s.name}: built \{got} mm², the table \{s.area} mm²",
    )
    assert_false(names.contains(s.name), msg="names are unique")
    names[s.name] = true
  }
}

///|
test "the taper flange channels bend as published" {
  // BS 4:1993 (roymech.org, chanA_dimprop): Ix, Iy (cm⁴) and the centroid's distance from the back
  // of the web Cy (cm). With parallel flanges Iy would be 15 % off; with the 5° slope it is within
  // the table's rounding.
  for
    row in [
      ("RSC 203x89", 2492.0, 265.0, 2.65),
      ("RSC 152x76", 852.0, 114.0, 2.21),
      ("RSC 432x102", 21373.0, 627.0, 2.31),
    ] {
    let (name, ix, iy, cy) = row
    let region = @frame.find_size(name).unwrap().profile.region()
    let s = @frame.section(region)
    for
      part in [
        (s.ixx / 1.0e4, ix),
        (s.iyy / 1.0e4, iy),
        ((s.centroid.x + s.width / 2.0) / 10.0, cy),
      ] {
      assert_true(
        (part.0 / part.1 - 1.0).abs() <= 0.005,
        msg="\{name}: \{part.0}, the table \{part.1}",
      )
    }
  }
}

///|
test "sizes are found by the names drawings use" {
  for
    row in [
      ("RSC 203x89", "RSC 203x89"),
      ("RSC203x89", "RSC 203x89"),
      ("rsc 203 × 89", "RSC 203x89"),
      ("RSC 203x89x30", "RSC 203x89"),
      ("RSC152x76", "RSC 152x76"),
      ("PFC 200x90x30", "PFC 200x90x30"),
      ("PFC 200x90", "PFC 200x90x30"),
      ("RSA50x50x5", "RSA 50x50x5"),
      ("EA 50x50x5", "RSA 50x50x5"),
      ("L 50x50x5.0", "RSA 50x50x5"),
      ("SHS 100x100x5", "SHS 100x100x5"),
      // A square named as an RHS, as some libraries name it.
      ("RHS100x100x5", "SHS 100x100x5"),
      ("RHS 200x100x6.3", "RHS 200x100x6.3"),
      ("CHS42.4x3.2", "CHS 42.4x3.2"),
      ("CHS 48.3x3.2", "CHS 48.3x3.2"),
    ] {
    assert_eq(@frame.find_size(row.0).map(s => s.name), Some(row.1))
  }
  for
    asked in [
      "",
      "RSC",
      "203x89",
      "RSC 203x89x31",
      "RSC 203",
      "XYZ 1x1",
      "RSC 203xx89",
      "RSC 1e400x89",
      "9".repeat(100),
      "RSC 203x89 y",
    ] {
    assert_true(@frame.find_size(asked) is None, msg="\{asked} is no size")
  }
}

///|
test "sizes carry their dimensions" {
  let profile = (name : String) => @frame.find_size(name).unwrap().profile
  assert_true(
    profile("RSC 203x89") ==
    Channel(
      height=203.2,
      width=88.9,
      web=8.1,
      flange=12.9,
      root_radius=Some(13.7),
      toe_radius=Some(3.2),
      flange_slope=Some(5.0),
    ),
  )
  // An RHS is named depth by width: the depth is its height.
  assert_true(
    profile("RHS 200x100x6.3") ==
    RectTube(
      width=100.0,
      height=200.0,
      wall=6.3,
      outer_radius=Some(1.5 * 6.3),
      inner_radius=Some(6.3),
    ),
  )
  assert_true(
    profile("RSA 50x50x5") ==
    Angle(
      width=50.0,
      height=50.0,
      thickness=5.0,
      root_radius=Some(7.0),
      toe_radius=Some(3.5),
    ),
  )
  assert_false(@frame.find_size("RSA 50x50x5").unwrap().additional)
  assert_true(@frame.find_size("RSA 150x150x18").unwrap().additional)
  assert_true(profile("CHS 42.4x3.2") == RoundTube(diameter=42.4, wall=3.2))
}
