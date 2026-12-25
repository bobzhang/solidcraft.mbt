// New in this port, not ported: curvature-continuous rounds of a post's foot up to pins whose
// seams are near where the round ends, with the numbers SolidCraft 1.0.1's own app gives for the
// same designs (packs 489200, 489400 and 489450).

///|
test "a smooth round of a post's foot up to pins with their seams in its way" {
  for
    case in (
      [
        (
          "a pin's seam near its end",
          [
            (0.0, 0.0, 10.0, 10.0),
            (10.108893, 3.857809, 2.0, 6.0),
            (-9.304219, 5.523035, 2.0, 7.0),
          ],
          (4.210358133674911, 9.070440142914649, 20.0),
          0.69,
          (131269.120255696, 19885.047351606918),
          (14, 32, 21),
        ),
        (
          "and within the round",
          [
            (0.0, 0.0, 10.0, 10.0),
            (7.02577, -7.749204, 2.5, 6.0),
            (6.261224, 8.379062, 2.5, 7.0),
          ],
          (9.960410654107696, 0.8889429686644155, 20.0),
          1.08,
          (131308.46218285616, 19881.257574121915),
          (13, 30, 20),
        ),
        (
          "both and the post's",
          [
            (0.0, 0.0, 12.0, 10.0),
            (13.292, 0.69, 3.8, 10.0),
            (-9.586, 9.233, 3.8, 7.0),
          ],
          (7.2264154310284106, 9.580131524055108, 20.0),
          1.24,
          (133102.2446508765, 20092.983435847826),
          (13, 30, 20),
        ),
        (
          "one pin",
          [(0.0, 0.0, 10.0, 10.0), (-2.216, 8.051, 3.4, 6.0)],
          (2.6536651243086746, -9.641476101097167, 20.0),
          0.94,
          (131202.97552595293, 19816.83084401444),
          (12, 26, 17),
        ),
        (
          "an arc's joint near its end",
          [(0.0, 0.0, 12.0, 10.0), (8.186, 7.789, 3.2, 13.0)],
          (-8.693552438916267, -8.271768008824536, 20.0),
          1.35,
          (132773.38830189302, 20005.113620951368),
          (11, 24, 16),
        ),
        (
          "two such",
          [
            (0.0, 0.0, 8.0, 10.0),
            (2.971, -9.129, 3.0, 6.0),
            (6.782, 6.794, 3.0, 7.0),
          ],
          (7.75553151820801, 1.9625827040107522, 20.0),
          1.05,
          (130323.53720203266, 19813.736636464382),
          (13, 30, 20),
        ),
      ] :
      Array[
        (
          String,
          Array[(Double, Double, Double, Double)],
          (Double, Double, Double),
          Double,
          (Double, Double),
          (Int32, Int32, Int32),
        ),
      ]) {
    let (name, pins, place, size, (volume, area), counts) = case
    let mut body = a_box((-40.0, -40.0, 0.0), (80.0, 80.0, 20.0))
    for p in pins {
      body = combined(body, pin(p.2, p.3, p.0, p.1, 20.0), Union).0
    }
    let made = fillet(
        body,
        at_points([place]),
        size,
        style=Curvature,
        tangent_chain=true,
      ).body
    measures(name, made, volume, area, 5.0e-9)
    assert_eq(counted(made), counts)
  }
}
