// Blends of a straight edge that ends on a ball, a cone or a cylinder it runs through aslant: new
// in this port, each volume against its integral. The counts are those of SolidCraft's own app
// (random designs of the comparison, 481900).

///|
/// What a blend takes off a square bar's edge up to 40 from a wall: `long` is the length there, so
/// far in from the edge along the one face and along the other. `round`: a round, not a chamfer.
fn bar_loss(
  size : Double,
  round : Bool,
  long : (Double, Double) -> Double,
) -> Double raise DressError {
  let mut sum = 0.0
  for i in 0..<8 {
    let from = i.to_double() / 8.0
    gauss(from, from + 0.125, (x, w) => {
      // the blend's own place there, and how fast it goes along the one face
      let (a, b, rate) = if round {
        let (s, c) = (@det.sin(0.5 * PI * x), @det.cos(0.5 * PI * x))
        (size * (1.0 - s), size * (1.0 - c), 0.5 * PI * size * c)
      } else {
        (size * (1.0 - x), size * x, size)
      }
      gauss(0.0, b, (h, k) => sum += w * k * rate * long(a, h))
    })
  }
  sum
}

///|
/// (the curves a union leaves lie on their walls to 1e-6 mm, so the volumes tell no more than that)
fn blended(
  what : String,
  body : @brep.Brep,
  made : @brep.Brep,
  taken : Double,
) -> Unit raise {
  let (v, _) = measure(body)
  let (w, _) = measure(made)
  guard (v - w - taken).abs() < 1.0e-9 * v + 1.0e-6 * taken else {
    fail("\{what}: \{v - w} for \{taken}")
  }
}

///|
test "a bar's edges blended up to a ball, a cone and a slanted cylinder" {
  let up = v3(0.0, 0.0, 1.0)
  let aslant = v3(0.0, 0.6, 0.8)
  let ball = @primitives.make_sphere(v3(0.0, 0.0, 0.0), 20.0).brep
  let cone = @primitives.make_cone(v3(0.0, 0.0, 0.0), up, 16.0, 8.0, 40.0).brep
  let drum = @primitives.make_cylinder(aslant.scale(-30.0), aslant, 12.0, 60.0).brep
  let cases : Array[(String, @brep.Brep, Double, (Double, Double) -> Double)] = [
    ("ball", ball, 6.0, (y, z) => 400.0 - y * y - z * z),
    (
      "cone",
      cone,
      22.0,
      (y, z) => {
        let r = 16.0 - 0.2 * z
        r * r - y * y
      },
    ),
    (
      "drum",
      drum,
      4.0,
      (y, z) => {
        let off = 0.8 * y - 0.6 * z
        144.0 - off * off
      },
    ),
  ]
  for case in cases {
    let (what, wall, top, square) = case
    let bar = @primitives.make_box(v3(0.0, 2.0, top - 8.0), v3(40.0, 7.0, 8.0)).brep
    let body = combined(wall, bar, Union).0
    let (f, e, v) = counted(body)
    let one = at_points([(30.0, 2.0, top)])
    let four = at_points([
      (30.0, 2.0, top),
      (30.0, 9.0, top),
      (30.0, 2.0, top - 8.0),
      (30.0, 9.0, top - 8.0),
    ])
    for size in [0.5, 1.7] {
      for round in [false, true] {
        let blend = (picks : EdgePicks) => {
          if round {
            fillet(body, picks, size, tangent_chain=true).body
          } else {
            chamfer(body, picks, size, tangent_chain=true).body
          }
        }
        let loss = (y : Double, z : Double, in_y : Double, in_z : Double) => {
          bar_loss(size, round, (a, b) => {
            40.0 - square(y + in_y * a, z + in_z * b).sqrt()
          })
        }
        let first = loss(2.0, top, 1.0, -1.0)
        let made = blend(one)
        blended("\{what} \{size} \{round}", body, made, first)
        assert_eq(counted(made), (f + 1, e + 3, v + 2))
        let all = first +
          loss(9.0, top, -1.0, -1.0) +
          loss(2.0, top - 8.0, 1.0, 1.0) +
          loss(9.0, top - 8.0, -1.0, 1.0)
        let made = blend(four)
        blended("\{what}, all four \{size} \{round}", body, made, all)
        assert_eq(counted(made), (f + 4, e + 12, v + 8))
      }
    }
  }
}

///|
test "a blend past the seam of the wall it ends on" {
  // the seam is at y = 0, 1.5 along the bar's sides
  let ball = @primitives.make_sphere(v3(0.0, 0.0, 0.0), 20.0).brep
  let bar = @primitives.make_box(v3(0.0, -1.5, -2.0), v3(40.0, 7.0, 8.0)).brep
  let body = combined(ball, bar, Union).0
  let one = at_points([(30.0, -1.5, 6.0)])
  ignore(chamfer(body, one, 1.4, tangent_chain=true))
  ignore(fillet(body, one, 1.4, tangent_chain=true))
  let said = try chamfer(body, one, 1.6, tangent_chain=true) catch {
    Refused(why) => why
    e => e.to_string()
  } noraise {
    _ => "made"
  }
  assert_true(said.contains("the edge at (29.5"))
  assert_true(
    said.contains("the chamfer's contact line leaves the face it runs along"),
  )
  let said = try fillet(body, one, 1.6, tangent_chain=true) catch {
    Refused(why) => why
    e => e.to_string()
  } noraise {
    _ => "made"
  }
  assert_true(said.contains("the blend runs off a face into the material"))
}

///|
test "an arc that is known as a spline only turns away as the arc does" {
  // (as the outlines of a thickened patch are, in patch-face-side-left-0.69.0.sc)
  let draft = Draft::hollow(
    drawn(
      [
        Line(a=v2(0.0, 0.0), b=v2(20.0, 0.0)),
        Arc(center=v2(20.0, 5.0), radius=5.0, start=-0.5 * PI, sweep=PI),
        Line(a=v2(20.0, 10.0), b=v2(0.0, 10.0)),
        Line(a=v2(0.0, 10.0), b=v2(0.0, 0.0)),
      ],
      3.0,
    ),
  )
  let mut seen = 0
  for i, e in draft.edges {
    guard e.curve is Circle(..) && e.nurbs is Some(curve) else { continue }
    let edges = draft.edges.copy()
    edges[i] = { ..e, curve, }
    let other = { ..draft, edges, }
    for v in [e.ends.0, e.ends.1] {
      let along = v3(1.0, 0.0, 0.0)
      let into = v3(0.0, 1.0, 0.0)
      let (a1, a2, a3) = draft.heights(i, v, along, into)
      let (b1, b2, b3) = other.heights(i, v, along, into)
      assert_true((a1 - b1).abs() < 1.0e-9)
      assert_true((a2 - b2).abs() < 1.0e-6)
      assert_true((a3 - b3).abs() < 1.0e-5)
      assert_true((a2.abs() - 0.1).abs() < 1.0e-9)
      seen += 1
    }
  }
  assert_eq(seen, 4)
}
