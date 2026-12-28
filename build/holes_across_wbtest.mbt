// Flat parts with holes drilled across them, decided on their outlines and on their solids
// (`scattered_pairs_with_holes_across_are_decided_as_their_solids` of `crates/feature-contact`).

///|
test "outlines with holes across decide as the solids do" {
  let p = (x, y, z) => @values.vec3(x, y, z)
  let made = (a : @brep.Brep, b : @brep.Brep, op : @boolean.Op) => {
    @boolean.boolean(a, b, op).body.unwrap()
  }
  let rod = (x : Double, z : Double, r : Double) => {
    @primitives.make_cylinder(p(x, -40, z), p(0, 1, 0), r, 80).brep
  }
  let drilled = made(
    @primitives.make_box(p(0, 0, 0), p(40, 30, 10)).brep,
    rod(20, 5, 2),
    Difference,
  )
  // 4 round where it enters the side at y = 0, the hole's 2 at y = 2.
  let sunk = made(
    drilled,
    @primitives.make_cone(p(20, -1, 5), p(0, 1, 0), 5, 0.5, 4.5).brep,
    Difference,
  )
  let pin = made(
    made(
      @primitives.make_cylinder(p(0, 0, -5), p(0, 0, 1), 3, 17).brep,
      @primitives.make_cylinder(p(0, 0, 12), p(0, 0, 1), 6, 6).brep,
      Union,
    ),
    rod(0, 0, 1),
    Difference,
  )
  let bodies = [
    sunk,
    drilled,
    pin,
    @primitives.make_box(p(0, 0, 0), p(12, 6, 4)).brep,
    @primitives.make_cylinder(p(0, 0, -3), p(0, 0, 1), 2.5, 6).brep,
  ]
  let read = bodies.map(b => {
    flat_outlines(
      b,
      @tess.body_size(b),
      @geom.Aabb3::from_iter(b.vertices.iter().map(v => v.point)),
    )
  })
  debug_inspect(
    read.map(r => r.length()),
    content=(
      #|[2, 3, 1, 3, 1]
    ),
  )
  let mut seed = 20260102UL
  let next = () => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    (seed >> 33).to_double() / 2147483648.0
  }
  let still = @joints.Mat::identity()
  // Clear, in each other, undecided.
  let seen = [0, 0, 0]
  for a in 0..<3 {
    for b in a..<bodies.length() {
      for k in 0..<4 {
        let turn = 6.283185307179586 * next()
        let (c, s) = (@det.cos(turn), @det.sin(turn))
        let up = if k % 2 == 0 { 1.0 } else { -1.0 }
        let at = @joints.Mat::from_columns([
          [c, s, 0, 0],
          [-s * up, c * up, 0, 0],
          [0, 0, up, 0],
          [50.0 * next() - 5.0, 40.0 * next() - 5.0, 24.0 * next() - 7.0, 1],
        ]).unwrap()
        let one = @flats.Flats::of(read[a], still, read[b], at)
          .unwrap()
          .overlap(1.0e-6)
          .map(met => !met.is_empty())
        let two = @flats.Flats::of(read[b], at, read[a], still)
          .unwrap()
          .overlap(1.0e-6)
          .map(met => !met.is_empty())
        assert_eq(one, two)
        guard one is Some(hit) else {
          seen[2] += 1
          continue
        }
        seen[if hit { 1 } else { 0 }] += 1
        let volume = shared_volume(
          (bodies[a], false),
          still,
          (bodies[b], false),
          at,
        ) catch {
          _ => continue
        }
        assert_true(
          hit == (volume > 0.0),
          msg="\{a} \{b} \{k}: \{hit} \{volume}",
        )
      }
    }
  }
  debug_inspect(
    seen,
    content=(
      #|[24, 24, 0]
    ),
  )
}
