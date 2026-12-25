// Not a port: what is kept of a loop is what measuring it would give.

///|
test "a loop measures the same looked up as worked out, from wherever it is seen" {
  let bodies = [
    Shape::Rod(1.0, 2.0, 3.0, 0.2, -0.3, 1.0, 4.0, 7.0),
    Ball(1.0, -2.0, 0.5, 3.0),
    Taper(0.0, 1.0, 2.0, 0.1, 1.0, 0.2, 5.0, 2.0, 6.0),
    Block(0.0, 1.0, 2.0, 3.0, 4.0, 5.0),
    Tilted,
  ].map(s => s.make())
  bodies.push(
    @primitives.make_torus(@values.vec3(1.0, 2.0, 3.0), 9.0, 2.0).brep,
  )
  let v = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let leaf = (k : Double) => {
    (
      {
        outer: {
          segs: [
            Line(a=v(-4.0 * k, -3.0), b=v(5.0 * k, -3.0)),
            Cubic(
              p0=v(5.0 * k, -3.0),
              p1=v(9.0 * k, 2.0),
              p2=v(2.0, 1.0),
              p3=v(3.0, 5.0 * k),
            ),
            Line(a=v(3.0, 5.0 * k), b=v(-4.0 * k, -3.0)),
          ],
        },
        holes: [],
      } : @values.Region2)
  }
  bodies.push(
    @extrude.extrude_region(@values.plane_xy, leaf(1.0), 0.0, 9.0).brep,
  )
  bodies.push(
    @loft.loft(
      [(0.0, 1.0), (6.0, 1.3), (13.0, 0.9)].map(p => {
        @loft.Profile::new(
          { ..@values.plane_xy, origin: @values.vec3(0.0, 0.0, p.0), },
          leaf(p.1),
        )
      }),
    ).brep,
  )
  let bite = Shape::Rod(5.0, 3.0, -9.0, 0.1, 0.05, 1.0, 3.0, 40.0).make()
  for b in bodies.copy() {
    if (boolean(b, bite, Difference) catch { _ => continue }).body is Some(c) {
      bodies.push(c)
    }
  }
  assert_true(bodies.length() > 11)
  let mut nets = 0
  let mut walls = 0
  for b in bodies {
    let work = Work::new(2.0e-5, b.faces.length())
    work.read(b, 0)
    work.make_pieces()
    for f in work.faces {
      match f.srf {
        Net(_) => nets += 1
        Wall(_) => walls += 1
        _ => ()
      }
      for l in work.boundary(f) {
        for exact in [false, true] {
          for o in [@values.vec3_zero, @values.vec3(30.0, -20.0, 11.0)] {
            let (x, y) = loop_measure(f.srf, work.loop_chart(f, l), o, exact~)
            for _ in 0..<2 {
              let (u, v) = work.measure_loop(f, l, o, exact~)
              assert_true(
                (u - x).abs() < 1.0e-10 * (1.0 + x.abs() + 40.0 * y.abs()),
              )
              assert_true((v - y).abs() < 1.0e-12 * (1.0 + y.abs()))
            }
          }
        }
      }
    }
  }
  assert_true(nets > 1 && walls > 1)
}
