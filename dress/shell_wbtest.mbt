// New in this port: shells against the bodies SolidCraft made of the same features.

///|
test "shells" {
  let hollow = (name, input, points, t, side, want) => {
    matches(name, want, () => {
      let b = record(input) catch { _ => raise Broken("fixture") }
      shell(b, FacePicks::at(points), t, side~)
    })
  }
  let up = v3(15.0, 10.0, 10.0)
  hollow("s_box", s_box_in, [up], 2.0, Inside, s_box_out)
  hollow("s_two", s_two_in, [up, v3(30.0, 10.0, 5.0)], 2.0, Inside, s_two_out)
  hollow("s_closed", s_closed_in, [], 2.0, Inside, s_closed_out)
  hollow("s_L", s_L_in, [v3(4.0, 4.0, 12.0)], 2.0, Inside, s_L_out)
  // Known differences: one vertex's tolerance; how far the inner planes' domains reach.
  let differs = (name, input, points, side, want, faces, intervals, tolerances) => {
    matches(
      name,
      want,
      () => {
        let b = record(input) catch { _ => raise Broken("fixture") }
        shell(b, FacePicks::at(points), 2.0, side~)
      },
      faces~,
      intervals~,
      tolerances~,
    )
  }
  let same = 1.0e-12
  differs(
    "s_cyl",
    s_cyl_in,
    [v3(0.0, 0.0, 20.0)],
    Inside,
    s_cyl_out,
    same,
    same,
    5.1e-6,
  )
  differs("s_out", s_out_in, [up], Outside, s_out_out, 14.2, 10.1, same)
  differs("s_round", s_round_in, [up], Inside, s_round_out, same, 7.3, same)
}
