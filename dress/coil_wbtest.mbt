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
