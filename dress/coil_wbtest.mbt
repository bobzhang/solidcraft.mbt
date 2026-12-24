// New in this port: coils against the bodies SolidCraft made of the same features.

///|
let spring : CoilSpec = {
  base: v3(-79.0, -60.0, 95.0),
  axis: v3(0.0, 0.0, -1.0),
  reversed: false,
  diameter: 10.0,
  pitch: 2.8,
  turns: 5.0,
  section_size: 1.2,
  section: Circular,
  position: 0,
  start_angle: 0.0,
  clockwise: false,
  square_ends: false,
}

///|
test "coils" {
  matches("k_coil", k_coil_out, () => coil(spring))
  matches("k_sq", k_sq_out, () => {
    coil({
      ..spring,
      base: v3(0.0, 0.0, 0.0),
      axis: v3(0.0, 0.0, 1.0),
      pitch: 4.0,
      turns: 3.0,
      section_size: 2.0,
      section: Square,
    })
  })
}

///|
/// A coil of diameter 20, pitch 6 and section 2, each face as o, i, u or l for the outer, inner,
/// upper or lower side and the half turn it lies in, S and E for the caps.
fn face_order(
  section : CoilShape,
  clockwise : Bool,
  turns : Double,
) -> String raise {
  let made = coil({
    ..spring,
    base: v3(0.0, 0.0, 0.0),
    axis: v3(0.0, 0.0, 1.0),
    diameter: 20.0,
    pitch: 6.0,
    turns,
    section_size: 2.0,
    section,
    clockwise,
  })
  let out : Array[String] = []
  let d = Draft::hollow(made.body)
  for i, f in d.faces {
    out.push(
      match made.faces[i] {
        Cap(end~) => if end { "E" } else { "S" }
        Side(piece~, ..) =>
          (match f.surface {
            Cylinder(radius~, ..) => if radius > 10.0 { "o" } else { "i" }
            _ => {
              let mut z = 0.0
              let mut n = 0.0
              for l in f.loops {
                for q in l {
                  let (a, b) = d.edges[q.edge].ends
                  z += d.vertices[a].point.z + d.vertices[b].point.z
                  n += 2.0
                }
              }
              let start = piece.to_double() * 3.0
              let end = fmin(start + 3.0, 6.0 * turns)
              if z / n > 0.5 * (start + end) {
                "u"
              } else {
                "l"
              }
            }
          }) +
          piece.to_string()
        _ => "?"
      },
    )
  }
  out.join(" ")
}

///|
/// The app's own order for these. (It is another at some lengths, which this port doesn't follow:
/// a coil of a triangle and 1.6 turns starts with E o3 l3 u3.)
test "the order of a coil's faces" {
  inspect(face_order(Square, false, 0.5), content="u0 S o0 E l0 i0")
  inspect(face_order(Square, true, 0.5), content="S E o0 l0 i0 u0")
  inspect(face_order(Triangle, false, 0.5), content="o0 S l0 E u0")
  inspect(face_order(Triangle, true, 0.5), content="S E o0 l0 u0")
  inspect(
    face_order(Square, false, 2.0),
    content="E u3 i3 o3 l3 o2 l2 i2 u2 S u1 i1 o1 l1 o0 l0 i0 u0",
  )
  inspect(
    face_order(Square, true, 1.8),
    content="E i3 u3 o3 l3 o2 l2 u2 i2 S u1 i1 o1 l1 o0 l0 i0 u0",
  )
  inspect(
    face_order(Triangle, false, 2.9),
    content="E u5 o5 l5 o4 l4 u4 u3 o3 l3 o2 l2 u2 S u1 o1 l1 o0 l0 u0",
  )
  inspect(
    face_order(Triangle, true, 2.0),
    content="E u3 o3 l3 o2 l2 u2 S u1 o1 l1 o0 l0 u0",
  )
}

///|
/// Clockwise coils of a square and a triangle, with the app's numbers.
test "clockwise coils" {
  let made = (section, turns) => {
    coil({
      ..spring,
      base: v3(0.0, 0.0, 0.0),
      axis: v3(0.0, 0.0, 1.0),
      diameter: 20.0,
      pitch: 6.0,
      turns,
      section_size: 2.0,
      section,
      clockwise: true,
    }).body
  }
  measures("s", made(Square, 0.4), 100.530964915, 209.520791558, 1.0e-6)
  measures("s", made(Square, 3.0), 753.982236862, 1519.4059032, 1.0e-6)
  measures("t", made(Triangle, 0.9), 100.772599057, 353.324751266, 1.0e-6)
  measures("t", made(Triangle, 2.0), 223.939109015, 780.932204489, 1.0e-6)
}

///|
test "a length below nought is written with its sign and all its decimals" {
  assert_eq(decimals(-4.25, 3), "-4.250")
  assert_eq(decimals(-0.0625, 3), "-0.063")
  assert_eq(decimals(-0.004, 3), "-0.004")
  assert_eq(decimals(4.25, 3), "4.250")
  assert_eq(decimals(0.0, 3), "0.000")
}
