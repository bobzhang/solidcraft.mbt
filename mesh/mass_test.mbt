///|
let cube_triangles : Array[@mesh.Triangle] = [
  (0, 2, 1),
  (1, 2, 3),
  (4, 5, 6),
  (5, 7, 6),
  (0, 1, 4),
  (1, 5, 4),
  (2, 6, 3),
  (3, 6, 7),
  (0, 4, 2),
  (2, 4, 6),
  (1, 3, 5),
  (3, 7, 5),
]

///|
/// The corners of the unit cube from (1, 2, 3).
fn cube_points() -> Array[@values.Vec3] {
  Array::makei(8, i => {
    @values.vec3(
      1.0 + (i & 1).to_double(),
      2.0 + ((i >> 1) & 1).to_double(),
      3.0 + ((i >> 2) & 1).to_double(),
    )
  })
}

///|
fn components(p : @values.Vec3) -> Array[Double] {
  [p.x, p.y, p.z]
}

///|
test "a unit cube has unit volume, its centre and a sixth on the diagonal" {
  guard! @mesh.closed_mesh_mass_properties(cube_points(), cube_triangles)
    is Some(m)
  assert_true((m.volume - 1.0).abs() < 1.0e-12)
  let want = [1.5, 2.5, 3.5]
  for i, c in components(m.centroid) {
    assert_true((c - want[i]).abs() < 1.0e-12)
  }
  for i, row in m.inertia {
    for j, v in row {
      let want = if i == j { 1.0 / 6.0 } else { 0.0 }
      assert_true((v - want).abs() < 1.0e-12, msg="inertia[\{i}][\{j}] = \{v}")
    }
  }
}

///|
/// The unit cube a million millimetres out, each triangle with corners of its
/// own: closed by position. Turned inside out, volume -1.
test "a far unwelded cube has its signed volume and centre" {
  let cube = cube_points()
  let far = @values.vec3(1.0e6, 1.0e6, 1.0e6)
  let points = []
  for t in cube_triangles {
    for i in [t.0, t.1, t.2] {
      points.push(cube[i.reinterpret_as_int()] + far)
    }
  }
  let corners : Array[@mesh.Triangle] = Array::makei(12, i => {
    let i = i.reinterpret_as_uint()
    (3 * i, 3 * i + 1, 3 * i + 2)
  })
  guard! @mesh.closed_surface_volume(points, corners)
    is Some((volume, Some(centroid)))
  assert_true((volume - 1.0).abs() < 1.0e-9)
  let want = [1.5, 2.5, 3.5]
  for i, c in components(centroid) {
    assert_true((c - 1.0e6 - want[i]).abs() < 1.0e-6)
  }
  let inward = corners.map(t => (t.0, t.2, t.1))
  guard! @mesh.closed_surface_volume(points, inward) is Some((volume, _))
  assert_true((volume + 1.0).abs() < 1.0e-9)
  assert_true(@mesh.closed_surface_volume(points, corners[1:]) is None)
  assert_true(@mesh.closed_surface_volume(points, []) is None)
}

///|
test "an open or repeated edge mesh has none" {
  let points = cube_points()
  let mass = (t : ArrayView[@mesh.Triangle]) => {
    @mesh.closed_mesh_mass_properties(points, t)
  }
  assert_true(mass(cube_triangles[1:]) is None)
  assert_true(mass([cube_triangles[0], cube_triangles[0]]) is None)
  assert_true(mass([(0, 1, 99)]) is None)
  assert_true(mass([(0xFFFF_FFFF, 1, 2)]) is None)
  assert_true(mass([]) is None)
}

///|
/// From solidcore-faceted's mesh tests.
test "a long thin tetrahedron keeps its moment about its long axis" {
  let length = 1.0e9
  let base = @values.vec3(100_000.0, -200_000.0, 50_000.0)
  let points = [
    base,
    base + @values.vec3(length, 0.0, 0.0),
    base + @values.vec3(0.0, 4.0, 0.0),
    base + @values.vec3(0.0, 0.0, 6.0),
  ]
  guard! @mesh.closed_mesh_mass_properties(points, [
      (0, 2, 1),
      (0, 1, 3),
      (0, 3, 2),
      (1, 2, 3),
    ])
    is Some(m)
  // Ixx = mass · (Var(y) + Var(z)) for a uniform right tetrahedron.
  let expected = length * 4.0 * 6.0 / 6.0 * 3.0 * (16.0 + 36.0) / 80.0
  assert_true((m.inertia[0][0] - expected).abs() < expected * 1.0e-12)
}

///|
/// Not in the original, which covers this function through the kernel.
test "faceted area: a flat square, a cube, and refusals" {
  let square = [
    @values.vec3(0.0, 0.0, 2.0),
    @values.vec3(2.0, 0.0, 2.0),
    @values.vec3(2.0, 2.0, 2.0),
    @values.vec3(0.0, 2.0, 2.0),
  ]
  let halves : Array[@mesh.Triangle] = [(0, 1, 2), (0, 2, 3)]
  guard! @mesh.faceted_area_properties(square, halves, () => false)
    is Some((area, centroid, Some(normal)))
  assert_eq(area, 4.0)
  assert_true((centroid - @values.vec3(1.0, 1.0, 2.0)).x.abs() < 1.0e-12)
  assert_eq(centroid.z, 2.0)
  assert_true(normal == @values.vec3_z)
  guard! @mesh.faceted_area_properties(cube_points(), cube_triangles, () => {
      false
    })
    is Some((area, _, direction))
  assert_true((area - 6.0).abs() < 1.0e-12)
  assert_true(direction is None)
  let area_of = (p, t : ArrayView[@mesh.Triangle], stop) => {
    @mesh.faceted_area_properties(p, t, () => stop)
  }
  assert_true(area_of(square, halves, true) is None)
  assert_true(area_of(square, [(0, 1, 9)], false) is None)
  assert_true(area_of(square, [], true) is Some((0.0, _, None)))
  square[0] = { ..square[0], x: @double.infinity, }
  assert_true(area_of(square, halves, false) is None)
}

///|
/// The coordinates of a cube's eight corners knocked about, then volume, centroid
/// and inertia, all as bits: computed outside MoonBit, one operation after the
/// other as the Rust source writes them.
let measured : Array[(Array[UInt64], Array[UInt64])] = [
  (
    [
      0xBFB8630ECFB014E5UL, 0x3FBE9ACB65A5636DUL, 0x3FEB26B21ADF9727UL, 0xBFB82C92216714ABUL,
      0x3FBE9AF4572B1A0BUL, 0x3FEB26E7946704DCUL, 0xBFB8562FD4F0E019UL, 0x3FBECC0FFE3F075DUL,
      0x3FEB254CC55D1A71UL, 0xBFB83044434A12EAUL, 0x3FBEE832AA063A48UL, 0x3FEB27378D257EDEUL,
      0xBFB873B89DF9EC48UL, 0x3FBEAD7261D2A57FUL, 0x3FEB30BE1A1F3D77UL, 0xBFB81A1E61F2AA06UL,
      0x3FBE9F07C1A94BCDUL, 0x3FEB2CC65449888EUL, 0xBFB874C7322D30C4UL, 0x3FBEDD236019EB25UL,
      0x3FEB2C4B16A44EF8UL, 0xBFB82C5A48863F7FUL, 0x3FBED1DFFE585B5EUL, 0x3FEB2C26022B1D0AUL,
    ],
    [
      0x3E08C0FFE2A68FAFUL, 0xBFB8489FA9D90833UL, 0x3FBEBC1568063C47UL, 0x3FEB29FE15F5293CUL,
      0x3C9C975E65CE8C3CUL, 0x3C50DEAEA8FB9DE0UL, 0x3C6AC3D1567FB1A0UL, 0x3C50DEAEA8FB9DE0UL,
      0x3C9ECE46EAD63770UL, 0x3C5B4BBAEE6D1140UL, 0x3C6AC3D1567FB1A0UL, 0x3C5B4BBAEE6D1140UL,
      0x3CA018DC0AA8A5C0UL,
    ],
  ),
  (
    [
      0xC05207A793B22F56UL, 0xC05DB6A13EEC0986UL, 0x408566D53D5A720BUL, 0xC051C226A1794C68UL,
      0xC05DBDA7D56F1B28UL, 0x408565C4ECCBAFD2UL, 0xC051F5476A4575D8UL, 0xC05D68FB85B42D52UL,
      0x4085687793457E1EUL, 0xC051C068B9121655UL, 0xC05D831C44AB6928UL, 0x4085658954F58CEBUL,
      0xC052107D65765D15UL, 0xC05DCC853E8ABEFDUL, 0x4085701CBBA3B51EUL, 0xC051CC36AF346393UL,
      0xC05DAEB5505273EAUL, 0x40856E4A10F51534UL, 0xC051F6CCD5B4D349UL, 0xC05D6EAE2CE6F62CUL,
      0x40856C6FC9BC5EEFUL, 0xC051D3892B26DB4BUL, 0xC05D6C433B739915UL, 0x40856EB0A386DE36UL,
    ],
    [
      0x3FEED597778DEFE8UL, 0xC051E5DE1857091DUL, 0xC05D9E3BC01043AFUL, 0x40856A80B92B21E3UL,
      0x3FC7D911BDAA9744UL, 0xBF968C582CD89188UL, 0x3F96900A301C3548UL, 0xBF968C582CD89188UL,
      0x3FC2E90FC44B8480UL, 0x3F7DC8FCF29568C0UL, 0x3F96900A301C3548UL, 0x3F7DC8FCF29568C0UL,
      0x3FC82ABA83940C14UL,
    ],
  ),
  (
    [
      0x412D52371C4FBF58UL, 0xC10905C0F048BC41UL, 0xC12A105AE4DAA098UL, 0x412D577C5675D040UL,
      0xC1090E1D6135F01CUL, 0xC12A0D19BBB3579FUL, 0x412D52D169CF2DFFUL, 0xC108F2E36E406871UL,
      0xC12A1076F5895114UL, 0x412D578D05304737UL, 0xC108F3FA4D69EA3CUL, 0xC12A0DE232E7E61BUL,
      0x412D5018FA7BC3E2UL, 0xC10909DD2C8EA82BUL, 0xC12A07B5B6FDEECDUL, 0x412D57F89603CD5DUL,
      0xC10906A0B2D0A37CUL, 0xC12A093176D3803FUL, 0x412D5248390C6922UL, 0xC108F2EA8D697C4AUL,
      0xC12A07D5B7C9E69FUL, 0x412D58133418E3A4UL, 0xC108F00AC65BFA99UL, 0xC12A054182821AE6UL,
    ],
    [
      0x41BEEA24CBF6D3E5UL, 0x412D5490F00612CDUL, 0xC108FE5E78853521UL, 0xC12A0B4FDC81C76AUL,
      0x42CCD946FB1B2C3CUL, 0xC28F8E48DE93EFD0UL, 0xC28C279044EA71C0UL, 0xC28F8E48DE93EFD0UL,
      0x42CE06151A6265B7UL, 0xC28C0CB4D803C7A0UL, 0xC28C279044EA71C0UL, 0xC28C0CB4D803C7A0UL,
      0x42C7E0E582CE114BUL,
    ],
  ),
  (
    [
      0xC1C2145E2C260436UL, 0x41B759FBCF79CC92UL, 0xC1C6F232A1D1C986UL, 0xC1C21DF885C76FBAUL,
      0x41B75CACBC9B5164UL, 0xC1C6F2D0BF421AF6UL, 0xC1C214612417B790UL, 0x41B74BF84DB92A74UL,
      0xC1C6F1D2E7A7E93DUL, 0xC1C21C89DDB5B13EUL, 0x41B74B9F216684A7UL, 0xC1C6EE9F6C50A304UL,
      0xC1C213D0DA3BE4CDUL, 0x41B758421B610E0AUL, 0xC1C6F70750A000CCUL, 0xC1C21DC9003C3287UL,
      0x41B75A30B5D47F25UL, 0xC1C6F7FDA32E2DE9UL, 0xC1C217CB3B7BDB79UL, 0x41B749E7E989BE87UL,
      0xC1C6F88BDC1F62B4UL, 0xC1C21EFFD4C84C29UL, 0x41B74CA923A0E8E7UL, 0xC1C6F69F29583AE5UL,
    ],
    [
      0x43AAE1C3799EA77DUL, 0xC1C21971641414F1UL, 0x41B7526D8CD92D44UL, 0xC1C6F49A97C25381UL,
      0x45FC60063AA2CC2BUL, 0xC587355F5CB05E00UL, 0x45834A129771CF00UL, 0xC587355F5CB05E00UL,
      0x4601513AF1FEE97EUL, 0x45B839CE93D20260UL, 0x45834A129771CF00UL, 0x45B839CE93D20260UL,
      0x46036009632C2894UL,
    ],
  ),
]

///|
test "mass properties are the original's bit for bit" {
  for row in measured {
    let v = row.0.map(b => b.reinterpret_as_double())
    let points = Array::makei(8, i => {
      @values.vec3(v[3 * i], v[3 * i + 1], v[3 * i + 2])
    })
    guard! @mesh.closed_mesh_mass_properties(points, cube_triangles) is Some(m)
    let got = [m.volume, ..components(m.centroid), ..m.inertia.flatten()]
    assert_true(got.map(x => x.reinterpret_as_uint64()) == row.1)
  }
}
