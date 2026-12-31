// New in this port, not ported: blends along the arcs of partly turned bodies. Counts, volumes and
// areas are the ones the SolidCraft app gives for the same designs (packs 455500 and 455600).

///|
test "rounds along the arcs of partly turned bodies" {
  as_the_app(
    @dress.fillet(
      turned(
        [(0.0, 21.0), (17.0, 11.0)],
        [(0, (3.743109650681335, 7.913286406158269))],
        angle=@values.TAU * 90.0 / 360.0,
      ),
      at_points([point(19.54111613121871, 7.690564371112431, 0.0)]),
      1.5,
    ),
    5101.731735363341,
    1725.5058536066974,
    (6, 12, 8),
  )
  as_the_app(
    @dress.fillet(
      turned(
        [(0.0, 17.0), (14.0, 15.0), (38.0, 17.0), (50.0, 14.0)],
        [],
        angle=@values.TAU * 90.0 / 360.0,
      ),
      at_points([
        point(6.572298402508848, 15.678166146216835, 0.0),
        point(11.014841618866248, 8.641369342372306, 50.0),
      ]),
      3.0,
    ),
    9831.467235224156,
    3158.523066093477,
    (9, 21, 14),
  )
  as_the_app(
    @dress.fillet(
      turned(
        [(0.0, 14.0), (27.0, 14.0), (46.0, 29.0)],
        [],
        angle=@values.TAU * 30.0 / 360.0,
      ),
      at_points([point(13.435630065050653, 3.9349516839609375, 27.0)]),
      3.0,
    ),
    3778.893863080534,
    2314.633506608363,
    (7, 15, 10),
  )
}

///|
test "chamfers along the arcs of partly turned bodies" {
  as_the_app(
    @dress.chamfer(
      turned(
        [(0.0, 29.0), (15.0, 19.0), (43.0, 14.0)],
        [(0, (-10.178673465906193, -2.5180101988592902))],
        angle=@values.TAU * 180.0 / 360.0,
      ),
      at_points([
        point(-10.432078167897428, 9.336581017635837, 43.0),
        point(-22.802843419655797, 17.91731933015261, 0.0),
      ]),
      0.5,
      side=Distance(0.35),
    ),
    26979.34524550246,
    6153.772464919096,
    (7, 15, 10),
  )
  as_the_app(
    @dress.chamfer(
      turned(
        [(0.0, 24.0), (13.0, 11.0), (33.0, 28.0), (54.0, 12.0)],
        [],
        angle=@values.TAU * 270.0 / 360.0,
      ),
      at_points([point(-10.983774954032777, -0.5972334210024368, 13.0)]),
      0.5,
    ),
    49719.93845690474,
    10174.745613202249,
    (8, 18, 12),
  )
  as_the_app(
    @dress.chamfer(
      turned(
        [(0.0, 11.0), (28.0, 30.0), (40.0, 9.0), (62.0, 10.0)],
        [],
        angle=@values.TAU * 30.0 / 360.0,
      ),
      at_points([point(27.584824306757916, 11.79311103845366, 28.0)]),
      2.0,
    ),
    5101.115010326696,
    2786.88943291917,
    (8, 18, 12),
  )
}
