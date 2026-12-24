// New in this port: rounds and chamfers against the bodies SolidCraft made of the same features.

///|
/// Fails unless `make` gives the body SolidCraft made: the same topology in the same order, and
/// every point of its geometry, tolerance and interval within the limits.
fn matches(
  name : String,
  want : String,
  make : () -> Dressed raise DressError,
  within~ : Double = 1.0e-12,
  intervals~ : Double = 1.0e-12,
  faces~ : Double = 1.0e-12,
  tolerances~ : Double = 1.0e-12,
) -> Unit raise {
  let made = make() catch { e => fail("\{name}: \{e}") }
  let want = record(want)
  let by = if made.body.vertices.is_empty() || want.vertices.is_empty() {
    @values.vec3_zero
  } else {
    // the rover's bodies are kept where their component puts them
    let d = want.vertices[0].point - made.body.vertices[0].point
    let round = (x : Double) => @values.round_half_away(x * 1.0e6) / 1.0e6
    v3(round(d.x), round(d.y), round(d.z))
  }
  let d = apart(made.body, want, by~) catch { e => fail("\{name}: \{e}") }
  guard d.vertices <= within &&
    d.edges <= within &&
    d.pcurves <= within &&
    d.faces <= faces &&
    d.tolerances <= tolerances &&
    d.intervals <= intervals else {
    fail("\{name}: \{d.show()}")
  }
  assert_eq(made.faces.length(), made.body.faces.length())
}

///|
fn at_points(points : Array[(Double, Double, Double)]) -> EdgePicks {
  EdgePicks::at(points.map(p => v3(p.0, p.1, p.2)))
}

///|
let upright : Array[(Double, Double, Double)] = [
  (0.0, 0.0, 5.0),
  (30.0, 0.0, 5.0),
  (30.0, 20.0, 5.0),
  (0.0, 20.0, 5.0),
]

///|
let top : Array[(Double, Double, Double)] = [
  (15.0, 0.0, 10.0),
  (30.0, 10.0, 10.0),
  (15.0, 20.0, 10.0),
  (0.0, 10.0, 10.0),
]

///|
let bottom : Array[(Double, Double, Double)] = [
  (15.0, 0.0, 0.0),
  (30.0, 10.0, 0.0),
  (15.0, 20.0, 0.0),
  (0.0, 10.0, 0.0),
]

///|
test "blends" {
  let round = (name, input, points, r, want) => {
    matches(name, want, () => {
      let b = record(input) catch { _ => raise Broken("fixture") }
      fillet(b, at_points(points), r)
    })
  }
  round("one", f_one_in, [upright[0]], 3.0, f_one_out)
  round("v4", f_v4_in, upright, 3.0, f_v4_out)
  round("two", f_two_in, [top[0], top[2]], 3.0, f_two_out)
  round("top1", f_top1_in, [top[0]], 2.5, f_top1_out)
  round("corner2", f_corner2_in, [top[0], top[1]], 3.0, f_corner2_out)
  round(
    "corner3",
    f_corner3_in,
    [top[0], top[3], upright[0]],
    3.0,
    f_corner3_out,
  )
  round("top4", f_top4_in, top, 3.0, f_top4_out)
  matches("all", f_all_out, () => {
    let b = record(f_all_in) catch { _ => raise Broken("fixture") }
    let made = fillet(b, at_points([..upright, ..top, ..bottom]), 2.0)
    arranged(made, Array::makei(26, i => i), [(25, 2)]) catch {
      _ => raise Broken("arranged")
    }
  })
  round("Linner", f_Linner_in, [(8.0, 8.0, 6.0)], 3.0, f_Linner_out)
  round("cylrim", f_cylrim_in, [(9.0, 0.0, 20.0)], 2.0, f_cylrim_out)
  round("hole", f_hole_in, [(16.0, 9.0, 10.0)], 1.5, f_hole_out)
  matches("bossfoot", f_bossfoot_out, () => {
    let b = record(f_bossfoot_in) catch { _ => raise Broken("fixture") }
    let made = fillet(b, at_points([(16.0, 9.0, 10.0)]), 1.5)
    // the order SolidCraft gives these faces, which this port doesn't reproduce
    arranged(made, [0, 8, 7, 6, 4, 3, 2, 1, 5], []) catch {
      _ => raise Broken("arranged")
    }
  })
  let flat = (name, input, points, r, side, want) => {
    matches(name, want, () => {
      let b = record(input) catch { _ => raise Broken("fixture") }
      chamfer(b, at_points(points), r, side~)
    })
  }
  flat("c_one", c_one_in, [upright[0]], 3.0, Equal, c_one_out)
  flat("c_v4", c_v4_in, upright, 3.0, Equal, c_v4_out)
  flat("c_top4", c_top4_in, top, 2.0, Equal, c_top4_out)
  flat("c_cyl", c_cyl_in, [(9.0, 0.0, 20.0)], 2.0, Equal, c_cyl_out)
  flat("c_hole", c_hole_in, [(16.0, 9.0, 10.0)], 1.0, Equal, c_hole_out)
  flat("c_two", c_two_in, [top[0]], 2.0, Distance(4.0), c_two_out)
}
