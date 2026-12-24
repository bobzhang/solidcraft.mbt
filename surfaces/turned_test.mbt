// Sheets with sharp edges and turned faces, thickened and offset: against closed forms, the
// original's own tests (thicken_a_box_corner_across_its_sharp_edges,
// thicken_a_half_tube_on_every_origin_plane in crates/kernel-solidcore/src/surfaces.rs) and
// numbers the released app (0.70.0) reports.

///|
fn outline(points : Array[@values.Vec2]) -> Array[@values.Seg2] {
  let n = points.length()
  Array::makei(n, i => @values.Seg2::Line(a=points[i], b=points[(i + 1) % n]))
}

///|
fn raised(chain : Array[@values.Seg2]) -> @brep.Brep raise {
  @surfaces.extrude_sheet(@values.plane_xy, [chain], 0.0, 25.0).body
}

///|
/// The skin the size-10 box shows from its far corner.
fn box_corner() -> @brep.Brep raise {
  let b = @primitives.make_box(p3(0.0, 0.0, 0.0), p3(10.0, 10.0, 10.0)).brep
  let faces = []
  for i, f in b.faces {
    guard f.loops[0] is Edges(edges~) else { fail("a side") }
    let ends = edges.map(u => b.vertices[b.edges[u.edge].vertices.0].point)
    if ends.iter().all(p => p.x > 9.0) ||
      ends.iter().all(p => p.y > 9.0) ||
      ends.iter().all(p => p.z > 9.0) {
      faces.push(i)
    }
  }
  @surfaces.offset_surface(b, faces, 0.0, corners=Extended).body
}

///|
test "a box corner thickened across its sharp edges" {
  let c = box_corner()
  assert_eq(c.faces.length(), 3)
  let cube = (x : Double) => x * x * x
  for t, want in { 1.0: 331.0, -1.0: 271.0 } {
    let (volume, _, seen, _) = tuple(@surfaces.thicken(c, t, false))
    assert_true(near(volume.unwrap(), want))
    assert_eq(seen, [9, 21, 14])
  }
  let (volume, _, seen, _) = tuple(@surfaces.thicken(c, 1.0, true))
  assert_true(near(volume.unwrap(), cube(10.5) - cube(9.5)))
  assert_eq(seen, [9, 21, 14])
}

///|
test "a rectangle's skin thickened out, in and both ways" {
  let r = raised(
    outline([v(0.0, 0.0), v(60.0, 0.0), v(60.0, 40.0), v(0.0, 40.0)]),
  )
  let n = [10, 24, 16]
  let raw = [16, 32, 16]
  check(@surfaces.thicken(r, 2.0, false), Some(10400.0), 11232.0, n, raw)
  check(@surfaces.thicken(r, -2.0, false), Some(9600.0), 10368.0, n, raw)
  check(@surfaces.thicken(r, 3.0, true), Some(15000.0), 11200.0, n, raw)
  let all = [0, 1, 2, 3]
  let m = @surfaces.offset_surface(r, all, 2.0, corners=Extended)
  check(m, None, 5400.0, [4, 12, 8], [4, 12, 8])
  assert_eq(
    refusal(() => @surfaces.thicken(r, -20.0, false)),
    "SMLib thicken: operation: the offset is refused: an edge of its offset closes to nothing: a vertex moves onto or past the edge's other end",
  )
  // moved apart instead, as the original does, saying so
  let m = @surfaces.offset_surface(r, all, -25.0, corners=Extended)
  check(m, None, 5000.0, [4, 4, 4], [4, 16, 16])
  assert_eq(m.notes.length(), 1)
  assert_true(m.notes[0].contains("joined, nothing of face"))
}

///|
/// The part of a disc about the origin with `x > a`.
fn cap(r : Double, a : Double) -> Double {
  r * r * @det.acos(a / r) - a * (r * r - a * a).sqrt()
}

///|
test "a half disc's skin: a flat wall and a round one meeting at sharp edges" {
  let s = raised([
    Arc(center=v(0.0, 0.0), radius=20.0, start=-QUARTER, sweep=2.0 * QUARTER),
    Line(a=v(0.0, 20.0), b=v(0.0, -20.0)),
  ])
  for t in [2.0, -2.0] {
    let (volume, _, seen, raw) = tuple(@surfaces.thicken(s, t, false))
    let want = (cap(20.0 + t, -t) - cap(20.0, 0.0)).abs() * 25.0
    assert_true(near(volume.unwrap(), want))
    assert_eq(seen, [6, 12, 8])
    assert_eq(raw, [8, 16, 8])
    let m = @surfaces.offset_surface(s, [0, 1], t, corners=Extended)
    let (_, _, seen, _) = tuple(m)
    assert_eq(seen, [2, 6, 4])
  }
  // the original runs the round skin on straight there, 0.2 % off the true volume
  assert_eq(
    refusal(() => @surfaces.thicken(s, 3.0, true)),
    "not supported yet: a sharp edge a cylinder would have to run on round to",
  )
}

///|
test "a cone, a ball and a torus turned part of the way" {
  let line = (a, b) => @values.Seg2::Line(a~, b~)
  let cone = turned([line(v(20.0, 10.0), v(60.0, 25.0))], 200.0 / 180.0 * HALF)
  let near = (x : Double, y : Double) => (x - y).abs() <= 1.0e-9 * y
  for
    t, want in {
      2.0: (4939.98220273, 5342.13475129),
      -2.0: (5498.48756337, 5926.78735517),
    } {
    let (volume, area, seen, _) = tuple(@surfaces.thicken(cone.body, t, false))
    assert_true(near(volume.unwrap(), want.0) && near(area, want.1))
    assert_eq(seen, [6, 12, 8])
  }
  // a stepped cup: a disc with an opening, a cylinder, a cone and another disc
  let cup = turned(
      [
        line(v(0.0, 12.0), v(0.0, 30.0)),
        line(v(0.0, 30.0), v(40.0, 30.0)),
        line(v(40.0, 30.0), v(60.0, 18.0)),
        line(v(60.0, 18.0), v(60.0, 8.0)),
      ],
      2.0 * HALF,
    ).body
  for
    t, want in {
      2.0: (26568.2341577, 26841.3228002),
      -2.0: (30514.1220702, 30787.2107127),
    } {
    let (volume, area, seen, _) = tuple(@surfaces.thicken(cup, t, false))
    assert_true(near(volume.unwrap(), want.0) && near(area, want.1))
    assert_eq(seen, [10, 16, 10])
  }
  let (volume, _, _, _) = tuple(@surfaces.thicken(cup, 3.0, true))
  assert_true(near(volume.unwrap(), 42783.2055564))
  // half a tube round the axis
  let ring = turned(
      [Arc(center=v(15.0, 20.0), radius=15.0, start=HALF, sweep=-HALF)],
      2.0 * HALF,
    ).body
  let (volume, _, seen, _) = tuple(@surfaces.thicken(ring, 2.0, false))
  assert_eq(seen, [4, 8, 4])
  assert_true(
    near(volume.unwrap(), 19075.4529684) || near(volume.unwrap(), 15988.3517905),
  )
}

///|
test "a closed tank gets a hollow, and faces out whichever way it was drawn" {
  let line = (a, b) => @values.Seg2::Line(a~, b~)
  for flip in [false, true] {
    let chain = [
      line(v(0.0, 0.0), v(0.0, 20.0)),
      line(v(0.0, 20.0), v(40.0, 20.0)),
      line(v(40.0, 20.0), v(40.0, 0.0)),
    ]
    let chain = if flip {
      chain
      .rev()
      .map(s => {
        guard s is Line(a~, b~) else { fail("a line") }
        line(b, a)
      })
    } else {
      chain
    }
    let tank = turned(chain, 2.0 * HALF).body
    for t, want in { 2.0: 5296.0 * HALF, -2.0: 4336.0 * HALF } {
      let (volume, _, seen, _) = tuple(@surfaces.thicken(tank, t, false))
      assert_true(near(volume.unwrap(), want))
      assert_eq(seen, [6, 6, 4])
    }
  }
}

///|
test "sheets the original has no sure answer for" {
  let line = (a, b) => @values.Seg2::Line(a~, b~)
  let tip = turned(
    [line(v(0.0, 0.0), v(20.0, 10.0)), line(v(20.0, 10.0), v(40.0, 10.0))],
    2.0 * HALF,
  )
  assert_eq(
    refusal(() => @surfaces.thicken(tip.body, 2.0, false)),
    "not supported yet: offsetting the tip of a cone",
  )
  let bent = raised(chain([v(0.0, 0.0), v(30.0, 0.0), v(60.0, 0.18)]))
  assert_eq(
    refusal(() => @surfaces.thicken(bent, 2.0, false)),
    "not supported yet: faces that run almost smoothly into one another",
  )
}
