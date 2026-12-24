// Ported from crates/kernel-solidcore/src/blend.rs of SolidCraft
// (`two_distance_chamfer_on_symmetric_upright_edges_is_symmetric`, #25844), and the same all
// round the box as in solidcore-blend/src/blend/chamfer_side.rs
// (`tied_edges_sharing_a_face_keep_that_face_on_one_side`); the turned over one is new.

///|
test "a chamfer of two sizes on symmetric upright edges is symmetric" {
  let at = @values.vec3
  let corners = [
    @values.vec2(-10.0, 0.0),
    @values.vec2(10.0, 0.0),
    @values.vec2(10.0, 10.0),
    @values.vec2(-10.0, 10.0),
  ]
  let segs : Array[@values.Seg2] = []
  for i in 0..<4 {
    segs.push(Line(a=corners[i], b=corners[(i + 1) % 4]))
  }
  let box = @extrude.extrude_region(
      { origin: at(0.0, 0.0, 0.0), x: at(1.0, 0.0, 0.0), y: at(0.0, 1.0, 0.0), },
      { outer: { segs, }, holes: [], },
      0.0,
      10.0,
    ).brep
  let four = corners.map(c => at(c.x, c.y, 5.0))
  // how far along x the chamfers reach at each corner
  let along_x = (picks : Array[@values.Vec3], flip : Bool) => {
    let made = @dress.chamfer(
      box,
      @dress.EdgePicks::at(picks),
      3.0,
      side=Distance(1.0),
      flip~,
    )
    let (volume, _) = @dress.measure(made.body)
    assert_true(
      (volume - (2000.0 - 15.0 * picks.length().to_double())).abs() < 1.0e-6,
    )
    picks.map(c => {
      let mut reach = 0.0
      for v in made.body.vertices {
        let p = v.point
        if (p.y - c.y).abs() < 1.0e-9 && (p.x - c.x).abs() < 5.0 {
          let far = (p.x - c.x).abs()
          if far > reach {
            reach = far
          }
        }
      }
      (reach * 1.0e6).round() / 1.0e6
    })
  }
  for picks in [[four[0], four[1]], four] {
    let one = along_x(picks, false)
    let other = along_x(picks, true)
    assert_true(one.iter().all(x => x == one[0]))
    assert_true(other.iter().all(x => x == other[0]))
    assert_eq(one[0] + other[0], 4.0)
  }
}
