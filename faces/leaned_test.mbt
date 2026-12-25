// New in this port, not ported: drafted walls with rounds beside them, by their closed forms.
// The round keeps its radius and leans with the edge it rounds (`move_draft_onto` in
// solidcore's offset_faces.rs).

///|
/// What a round of radius `r` takes off an edge between two walls that meet at the angle
/// `phi` in the material, cut square to the edge.
fn off_edge(r : Double, phi : Double) -> Double {
  r * r * (1.0 / @det.tan(phi / 2.0) - (PI - phi) / 2.0)
}

///|
test "a round beside a drafted wall leans with it" {
  let b = block((0.0, 0.0, 0.0), (60.0, 50.0, 16.0))
  let b = rounded(b, [at3(0.0, 0.0, 8.0)], 8.0)
  for degrees in [2.0, -3.5, 7.0] {
    let a = degrees * PI / 180.0
    let t = @det.tan(a)
    let v = 48000.0 -
      50.0 * 128.0 * t -
      off_edge(8.0, PI / 2.0) * 16.0 / @det.cos(a)
    let r = leaned(b, [(0.0, 25.0, 8.0)], 0.0, a)
    check(r, v, counts=(7, 15, 10))
  }
}

///|
test "a round between two drafted walls" {
  let b = block((0.0, 0.0, 0.0), (60.0, 50.0, 16.0))
  let b = rounded(b, [at3(0.0, 0.0, 8.0)], 6.0)
  for degrees in [2.0, 5.0, -4.0] {
    let a = degrees * PI / 180.0
    let t = @det.tan(a)
    let s = @det.sin(a)
    let phi = @det.acos(-s * s)
    let v = 48000.0 -
      110.0 * 128.0 * t +
      t * t * 4096.0 / 3.0 -
      off_edge(6.0, phi) * 16.0 * (1.0 + 2.0 * t * t).sqrt()
    let walls = [(0.0, 25.0, 8.0), (30.0, 0.0, 8.0)]
    check(leaned(b, walls, 0.0, a), v, counts=(7, 15, 10))
  }
}

///|
test "all walls of a rounded box drafted from half its height" {
  let b = block((0.0, 0.0, 0.0), (60.0, 50.0, 16.0))
  let ends = [(0.0, 0.0), (60.0, 0.0), (60.0, 50.0), (0.0, 50.0)]
  let b = rounded(b, ends.map(p => at3(p.0, p.1, 8.0)), 5.0)
  let a = 3.0 * PI / 180.0
  let t = @det.tan(a)
  let s = @det.sin(a)
  // the edges' lines differ from half the height up and down alike
  let v = 48000.0 +
    4.0 * t * t * 2.0 * 512.0 / 3.0 -
    4.0 * off_edge(5.0, @det.acos(-s * s)) * 16.0 * (1.0 + 2.0 * t * t).sqrt()
  let walls = [
    (0.0, 25.0, 8.0),
    (60.0, 25.0, 8.0),
    (30.0, 0.0, 8.0),
    (30.0, 50.0, 8.0),
  ]
  check(leaned(b, walls, 8.0, a), v, counts=(10, 24, 16))
}
