///|
/// The largest entry of a tensor, and the largest difference of two.
fn tensor_off(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> (Double, Double) {
  let mut size = 0.0
  let mut off = 0.0
  for i in 0..<3 {
    for j in 0..<3 {
      size = size.fmax(b[i][j].abs())
      off = off.fmax((a[i][j] - b[i][j]).abs())
    }
  }
  (size, off)
}

///|
fn diagonal(x : Double, y : Double, z : Double) -> Array[Array[Double]] {
  [[x, 0.0, 0.0], [0.0, y, 0.0], [0.0, 0.0, z]]
}

///|
test "a box, a ball and a round of the usual shapes have the inertia of the formulas" {
  let near = (packed, want : (Double) -> Array[Array[Double]]) => {
    let (m, got) = measure_inertia(record(packed))
    let (size, off) = tensor_off(got, want(m.volume))
    if off > 1.0e-12 * size {
      fail("off by \{off / size}")
    }
  }
  near(f_box_10x6x4, v => {
    diagonal(v * 52.0 / 12.0, v * 116.0 / 12.0, v * 136.0 / 12.0)
  })
  near(f_sphere_r4, v => {
    let i = 0.4 * v * 16.0
    diagonal(i, i, i)
  })
  near(f_cylinder_r10_h5, v => {
    let side = v * (3.0 * 100.0 + 25.0) / 12.0
    diagonal(side, side, v * 50.0)
  })
  near(f_torus_6_1_5, v => {
    let side = v * (36.0 / 2.0 + 5.0 * 2.25 / 8.0)
    diagonal(side, side, v * (36.0 + 0.75 * 2.25))
  })
}

///|
/// Every entry against what the triangles of a fine mesh add up to, and the other measures
/// against those taken alone.
test "the inertia of every body is near its mesh's" {
  let bodies = [
    f_box_offset,
    f_cylinder_r2_h5_mirrored,
    f_cylinder_tilted,
    f_cylinder_with_cross_hole,
    f_thin_lune_prism,
    f_disc_with_boss_tangent_inside_its_rim,
    f_sphere_r10_with_pocket,
    f_block_with_sphere_void,
    f_rig_rivet_flush_heads_sheet,
    s_spline_extrude,
    ..samples.map(s => s.packed),
  ]
  for i, packed in bodies {
    let b = record(packed)
    let (m, got) = measure_inertia(b)
    let alone = measure(b)
    if (m.volume - alone.volume).abs() > 1.0e-12 * alone.volume ||
      m.centre.dist(alone.centre) > 1.0e-10 * body_size(b) {
      fail("body \{i}: \{m.volume} and \{alone.volume}")
    }
    let mesh = tessellate(b, Display(Ultra))
    guard @mesh.closed_mesh_mass_properties(
        mesh.positions,
        mesh.triangles.map(t => {
          (
            t.0.reinterpret_as_uint(),
            t.1.reinterpret_as_uint(),
            t.2.reinterpret_as_uint(),
          )
        }),
      )
      is Some(near) else {
      fail("body \{i}: its mesh is open")
    }
    let (size, off) = tensor_off(got, near.inertia)
    let chord = Spec::Display(Ultra).tolerance(body_size(b)).chord
    let share = (m.volume - near.volume).abs() / m.volume +
      chord / body_size(b) +
      1.0e-9
    if off > 6.0 * share * size {
      fail("body \{i}: off by \{off / size}, the volume by \{share}")
    }
  }
}

///|
test "an open sheet has no inertia" {
  let said = try {
    measure_inertia(cylinder_with_displaced_boundary(0.0)) |> ignore
    "measured"
  } catch {
    e => e.message()
  }
  inspect(said, content="tessellation: it encloses no volume")
}
