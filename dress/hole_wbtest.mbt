// New in this port: holes against the bodies SolidCraft made of the same features.

///|
test "holes" {
  let drilled = (name, input, depth, kind : HoleKind, want) => {
    matches(name, want, () => {
      let b = record(input) catch { _ => raise Broken("fixture") }
      hole(b, {
        position: v3(12.0, 9.0, 10.0),
        direction: v3(-0.0, 0.0, -1.0),
        diameter: 5.0,
        depth,
        kind,
      })
    })
  }
  drilled("h_simple", h_simple_in, Some(6.0), Simple, h_simple_out)
  drilled("h_thru", h_thru_in, None, Simple, h_thru_out)
  drilled(
    "h_cb",
    h_cb_in,
    Some(8.0),
    Counterbore(diameter=9.0, depth=3.0),
    h_cb_out,
  )
}

///|
/// Four through holes, one after another.
fn drill_four(
  input : String,
  spots : Array[@values.Vec3],
  diameter : Double,
) -> Dressed raise DressError {
  let mut b = record(input) catch { _ => raise Broken("fixture") }
  let mut made = None
  for position in spots {
    let next = hole(b, {
      position,
      direction: v3(-0.0, 0.0, -1.0),
      diameter,
      depth: None,
      kind: Simple,
    })
    b = next.body
    made = Some(next)
  }
  made.unwrap()
}

///|
test "holes of the sample designs" {
  let spots = [
    v3(35.0, 20.0, 8.0),
    v3(-35.0, 20.0, 8.0),
    v3(35.0, -20.0, 8.0),
    v3(-35.0, -20.0, 8.0),
  ]
  matches("plate_4", plate_4, () => drill_four(plate_3, [spots[0]], 5.5))
  matches("plate_7", plate_7, () => drill_four(plate_3, spots, 5.5))
  let lid = [
    v3(8.0, 83.0, 2.5),
    v3(92.0, 83.0, 2.5),
    v3(8.0, 127.0, 2.5),
    v3(92.0, 127.0, 2.5),
  ]
  matches("lid_14", enclosure_14, () => drill_four(enclosure_13, [lid[0]], 3.4))
  matches("lid_17", enclosure_17, () => drill_four(enclosure_13, lid, 3.4))
  matches("plate_8", plate_8, () => {
    let b = record(plate_7) catch { _ => raise Broken("fixture") }
    fillet(b, EdgePicks::at([v3(18.0, 0.0, 8.0)]), 2.0)
  })
  matches("plate_9", plate_9, () => {
    let b = record(plate_8) catch { _ => raise Broken("fixture") }
    chamfer(b, EdgePicks::at([v3(18.0, 0.0, 26.0)]), 1.0)
  })
  matches(
    "case_2",
    enclosure_2,
    () => {
      let b = record(enclosure_1) catch { _ => raise Broken("fixture") }
      shell(b, FacePicks::at([v3(50.0, 30.0, 30.0)]), 2.5)
    },
    intervals=26.6,
  ) // (how far a hidden part of the inner planes' domains reaches)
}

///|
fn drill(
  body : @brep.Brep,
  position : @values.Vec3,
  diameter : Double,
  depth : Double?,
  kind : HoleKind,
) -> Dressed raise DressError {
  hole(body, {
    position,
    direction: v3(-0.0, 0.0, -1.0),
    diameter,
    depth,
    kind,
  })
}

///|
/// What a hole takes off the 30 × 20 × 10 block, and the faces it leaves.
fn taken(depth : Double?, kind : HoleKind) -> (Double, Int32) raise {
  let b = record(h_simple_in)
  let made = drill(b, v3(12.0, 9.0, 10.0), 5.0, depth, kind)
  (measure(b).0 - measure(made.body).0, made.body.faces.length())
}

///|
test "countersinks and drill points" {
  let right = PI / 2.0
  // the cone from radius 4 to 2.5, 1.5 high, less the bore through it
  let ring = PI * 1.5 / 3.0 * (16.0 + 10.0 + 6.25) - PI * 6.25 * 1.5
  let bore = PI * 6.25
  let (v, n) = taken(None, Countersink(diameter=8.0, angle=right))
  assert_true(close(v, bore * 10.0 + ring, 1.0e-9))
  assert_eq(n, 8)
  let (v, n) = taken(Some(6.0), Countersink(diameter=8.0, angle=right))
  assert_true(close(v, bore * 6.0 + ring, 1.0e-9))
  assert_eq(n, 9)
  // deeper than its hole: cut to the hole's depth
  let (v, n) = taken(Some(1.0), Countersink(diameter=8.0, angle=right))
  assert_true(close(v, PI / 3.0 * (16.0 + 12.0 + 9.0), 1.0e-9))
  assert_eq(n, 8)
  // as wide as its hole: a plain hole
  let (v, n) = taken(None, Countersink(diameter=5.0, angle=right))
  assert_true(close(v, bore * 10.0, 1.0e-9))
  assert_eq(n, 7)
  let tip = 118.0 * PI / 180.0
  let (v, n) = taken(Some(6.0), Drilled(tip_angle=tip))
  assert_true(
    close(v, bore * 6.0 + bore * 2.5 / @det.tan(tip / 2.0) / 3.0, 1.0e-9),
  )
  assert_eq(n, 8)
  // exactly as deep as the block: through, and no drill point left in the air
  let (v, n) = taken(Some(10.0), Drilled(tip_angle=tip))
  assert_true(close(v, bore * 10.0, 1.0e-9))
  assert_eq(n, 7)
  let b = record(h_simple_in)
  let spot = v3(12.0, 9.0, 10.0)
  assert_eq(
    outcome(() => {
      drill(b, spot, 5.0, None, Countersink(diameter=4.0, angle=right))
    }),
    "refused: the countersink must be at least as wide as the hole",
  )
  assert_eq(
    outcome(() => drill(b, spot, 5.0, None, Countersink(diameter=8.0, angle=PI))),
    "refused: the countersink angle must be more than 0.115° and less than 180°, not 180°",
  )
}

///|
/// The plate sample at corner = 35 mm: its fillet refused, its bolt holes land inside the
/// bearing's bore and cut notches in the boss's wall up to where they start, not above.
test "holes that start in a bore" {
  let whole = (region : @values.Region2, height : Double) => {
    @extrude.extrude_region(flat_xy, region, 0.0, height).brep catch {
      _ => raise Broken("operand")
    }
  }
  let joined = (a, b, op) => {
    match
      (@boolean.boolean(a, b, op) catch { _ => raise Broken("operand") }).body {
      Some(b) => b
      None => raise Broken("operand")
    }
  }
  let plate = whole(
    {
      outer: @values.Loop2::polygon([
        v2(-45.0, -30.0),
        v2(45.0, -30.0),
        v2(45.0, 30.0),
        v2(-45.0, 30.0),
      ]),
      holes: [],
    },
    8.0,
  )
  let mut b = joined(plate, whole(disc(18.0), 26.0), Union)
  b = joined(b, whole(disc(13.0), 26.0), Difference)
  for p in [(10.0, -5.0), (-10.0, -5.0), (10.0, 5.0), (-10.0, 5.0)] {
    b = drill(b, v3(p.0, p.1, 8.0), 5.5, None, Simple).body
  }
  b = fillet(b, EdgePicks::at([v3(18.0, 0.0, 8.0)]), 2.0).body
  b = chamfer(b, EdgePicks::at([v3(18.0, 0.0, 26.0)]), 1.0).body
  let (v, a) = measure(b)
  assert_true(close(v, 47668.46108117245, 1.0e-9))
  assert_true(close(a, 16157.121347149683, 1.0e-9))
  // SolidCraft's counts, which take the fourth drill's seam across its notch as nothing
  let shown = @counts.merged(b)
  assert_eq((shown.faces, shown.edges, shown.vertices), (19, 46, 30))
}
