// The original's test of crates/kernel-solidcore/src/surfaces.rs about the way a turned sheet's
// faces face, now and as designs saved before it did.

///|
/// The unit normal of the face of `body` whose surface passes through `p`.
fn facing_at(body : @brep.Brep, p : @values.Vec3) -> @values.Vec3 raise {
  let found = []
  for i, f in Net::of(body, 0).faces {
    let surface = body.faces[i].nurbs.unwrap_or(body.faces[i].surface)
    let ((u0, u1), (v0, v1)) = body.faces[i].domain
    let mut best = (@double.infinity, u0, v0)
    for a in 0..<=8 {
      for b in 0..<=8 {
        let u = u0 + (u1 - u0) * a.to_double() / 8.0
        let v = v0 + (v1 - v0) * b.to_double() / 8.0
        let d = surface_at(surface, u, v).0.dist(p)
        if d < best.0 {
          best = (d, u, v)
        }
      }
    }
    let mut u = best.1
    let mut v = best.2
    for _ in 0..<20 {
      let (q, su, sv) = surface_at(surface, u, v)
      let off = p - q
      let (a, b, c) = (su.dot(su), su.dot(sv), sv.dot(sv))
      let (x, y) = (su.dot(off), sv.dot(off))
      let det = a * c - b * b
      u += (x * c - y * b) / det
      v += (y * a - x * b) / det
    }
    let (q, su, sv) = surface_at(surface, u, v)
    if q.dist(p) < 1.0e-6 {
      let n = unit_of(su.cross(sv))
      found.push(if f.forward { n } else { -n })
    }
  }
  guard found is [one] else { fail("\{found.length()} faces through \{p}") }
  one
}

///|
test "revolve_sheet_faces_follow_the_curves" {
  let v3 = @values.vec3
  let quarter = PI / 2.0
  let sq = @values.Loop2::polygon([
    v2(2.0, 0.0),
    v2(3.0, 0.0),
    v2(3.0, 1.0),
    v2(2.0, 1.0),
  ])
  let walls = [
    (v3(2.0, 0.5, 0.0), v3(-1.0, 0.0, 0.0)),
    (v3(3.0, 0.5, 0.0), v3(1.0, 0.0, 0.0)),
    (v3(2.5, 0.0, 0.0), v3(0.0, -1.0, 0.0)),
    (v3(2.5, 1.0, 0.0), v3(0.0, 1.0, 0.0)),
  ]
  let turned = (chain, start, sweep, own_sides) => {
    revolve_sheet(
      @values.plane_xy,
      [chain],
      v2(0.0, 0.0),
      v2(0.0, 1.0),
      start,
      sweep,
      own_sides~,
    )
  }
  for x in [(0.0, quarter), (-quarter / 2.0, quarter), (0.0, -quarter)] {
    let ring = turned(sq.segs, x.0, x.1, false)
    for w in walls {
      assert_true(facing_at(ring.body, w.0).dist(w.1) < 1.0e-6)
    }
  }
  // The old build faces two walls into the square.
  let legacy = turned(sq.segs, 0.0, quarter, true)
  let inward = walls.filter(w => facing_at(legacy.body, w.0).dot(w.1) < 0.0)
  assert_eq(inward.length(), 2)
  for
    x in [(v2(3.0, 0.0), v2(3.0, 1.0), 1.0), (v2(3.0, 1.0), v2(3.0, 0.0), -1.0)] {
    let wall = turned([Line(a=x.0, b=x.1)], 0.0, quarter, false)
    let n = facing_at(wall.body, v3(3.0, 0.5, 0.0))
    assert_true(n.dist(v3(x.2, 0.0, 0.0)) < 1.0e-6)
    // An old cylinder faces out whichever way its line runs.
    let old = turned([Line(a=x.0, b=x.1)], 0.0, quarter, true)
    let n = facing_at(old.body, v3(3.0, 0.5, 0.0))
    assert_true(n.dist(v3(1.0, 0.0, 0.0)) < 1.0e-6)
  }
}
