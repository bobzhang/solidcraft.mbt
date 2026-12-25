// New in this port, not ported: shells of a block with a countersunk hole and of a cone cut at
// both ends, against the closed formulas of their volume and area.

///|
test "a shell of a block with a countersunk hole" {
  let body = hole(block_of(30.0, 20.0, 12.0), {
      position: v3(15.0, 10.0, 12.0),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 4.0,
      depth: None,
      kind: Countersink(diameter=10.0, angle=0.5 * PI),
    }).body
  for
    c in [
      (0.0, 1801.0650429527204, 3715.563983376179),
      (12.0, 1882.9388914440087, 3914.061639046199),
    ] {
    let (open, volume, area) = c
    let made = shell(body, FacePicks::at([v3(2.0, 2.0, open)]), 1.0)
    measures("open at \{open}", made.body, volume, area, 1.0e-10)
  }
}

///|
test "a shell of a cone cut at both ends" {
  let cone = @primitives.make_cone(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      12.0,
      6.0,
      12.0,
    ).brep
  let slab = @primitives.make_box(v3(-20.0, -20.0, 2.0), v3(40.0, 40.0, 8.0)).brep
  let (body, _) = combined(cone, slab, Intersection)
  let made = shell(body, FacePicks::at([v3(3.0, 3.0, 2.0)]), 1.0)
  measures("cone", made.body, 592.5632318172393, 1260.9050213809662, 1.0e-10)
}
