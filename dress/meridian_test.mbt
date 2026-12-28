// New in this port, not ported: blends round turned bodies whose sides are arcs. Counts, volumes
// and areas are the ones the SolidCraft app gives for the same designs, and so are the refusals
// (packs 455100, 455200 and 455300).

///|
/// A body turned about the z axis from the outline through `points` (along the axis, away from it),
/// straight between them but for the `arcs`: the first point's index and the middle.
fn turned(
  points : Array[(Double, Double)],
  arcs : Array[(Int32, (Double, Double))],
  angle? : Double = @values.TAU,
) -> @brep.Brep raise {
  let v2 = (p : (Double, Double)) => ({ x: p.0, y: p.1, } : @values.Vec2)
  let n = points.length()
  let foot = (i : Int32) => (points[i].0, 0.0)
  let segs : Array[@values.Seg2] = [
    Line(a=v2(foot(0)), b=v2(foot(n - 1))),
    Line(a=v2(foot(n - 1)), b=v2(points[n - 1])),
  ]
  for i = n - 2; i >= 0; i = i - 1 {
    let (p, q) = (points[i + 1], points[i])
    match arcs.iter().find_first(a => a.0 == i) {
      None => segs.push(Line(a=v2(p), b=v2(q)))
      Some((_, c)) => {
        let start = @det.atan2(p.1 - c.1, p.0 - c.0)
        let mut sweep = @det.atan2(q.1 - c.1, q.0 - c.0) - start
        if sweep > @values.TAU / 2.0 {
          sweep -= @values.TAU
        } else if sweep < -@values.TAU / 2.0 {
          sweep += @values.TAU
        }
        let radius = ((p.0 - c.0) * (p.0 - c.0) + (p.1 - c.1) * (p.1 - c.1)).sqrt()
        segs.push(Arc(center=v2(c), radius~, start~, sweep~))
      }
    }
  }
  segs.push(Line(a=v2(points[0]), b=v2(foot(0))))
  @primitives.revolve_region(
    {
      origin: point(0.0, 0.0, 0.0),
      x: point(0.0, 0.0, 1.0),
      y: point(1.0, 0.0, 0.0),
    },
    { outer: { segs, }, holes: [], },
    v2((0.0, 0.0)),
    v2((1.0, 0.0)),
    angle,
  ).brep
}

///|
fn refused(blend : () -> @dress.Dressed raise) -> Unit raise {
  let made = Some(blend()) catch { _ => None }
  assert_true(made is None)
}

///|
test "rounds beside arcs that turn" {
  as_the_app(
    @dress.fillet(
      turned([(0.0, 25.0), (25.0, 21.0), (39.0, 15.0)], [
        (0, (8.82, 0.0)),
        (1, (24.285714285714285, 0.0)),
      ]),
      at_points([point(20.857155034489853, -13.783290023330949, 0.0)]),
      1.5,
    ),
    66091.04788556045,
    8636.54255396036,
    (5, 7, 4),
  )
  as_the_app(
    @dress.fillet(
      turned([(0.0, 23.0), (25.0, 11.0), (38.0, 14.0), (51.0, 15.0)], [
        (0, (32.97731450965547, 59.66107189511557)),
      ]),
      at_points([point(-21.53453816201899, 8.078593079772478, 0.0)]),
      1.5,
    ),
    34561.7482685912,
    6964.41615358436,
    (6, 9, 5),
  )
}

///|
test "chamfers beside arcs that turn" {
  as_the_app(
    @dress.chamfer(
      turned([(0.0, 19.0), (14.0, 13.0), (36.0, 15.0)], [
        (0, (12.5115313168086, 28.860239739220066)),
      ]),
      at_points([point(-4.415220139940574, -18.4798763825915, 0.0)]),
      1.0,
    ),
    23009.967617270835,
    5107.41810595148,
    (5, 7, 4),
  )
  as_the_app(
    @dress.chamfer(
      turned([(0.0, 12.0), (18.0, 24.0), (41.0, 20.0), (59.0, 29.0)], [
        (0, (-9.719755336678734, 46.0796330050181)),
      ]),
      at_points([
        point(-10.62970765402238, 21.51765124705803, 18.0),
        point(-5.31485382701119, 10.758825623529015, 0.0),
      ]),
      3.0,
      side=Distance(1.5),
      flip=true,
    ),
    85287.78000115852,
    11628.282618072151,
    (7, 11, 6),
  )
  // by an angle, the arc bent away from the corner
  as_the_app(
    @dress.chamfer(
      turned([(0.0, 23.0), (28.0, 11.0), (40.0, 29.0), (67.0, 13.0)], [
        (2, (59.56901707568392, 31.24146631521661)),
      ]),
      at_points([point(-18.6883920390435, 22.175301643833745, 40.0)]),
      2.0,
      side=Angle(@values.TAU / 12.0),
      flip=true,
    ),
    62062.67208056215,
    11653.081273344682,
    (6, 9, 5),
  )
}

///|
test "chamfers wider than an arc's sides allow are refused" {
  refused(() => {
    @dress.chamfer(
      turned([(0.0, 9.0), (25.0, 12.0), (53.0, 12.0)], [
        (0, (8.349173222354901, 45.09022314704249)),
      ]),
      at_points([point(7.135189362915494, -9.64826786295538, 25.0)]),
      3.0,
      side=Distance(4.2),
    )
  })
  refused(() => {
    @dress.chamfer(
      turned([(0.0, 27.0), (25.0, 29.0), (40.0, 22.0)], [
        (0, (8.957885705673114, 72.2764286790861)),
      ]),
      at_points([
        point(1.1815126356211143, 28.975921519286796, 25.0),
        point(1.1000290055782789, 26.97758210416357, 0.0),
      ]),
      1.0,
      side=Angle(@values.TAU / 8.0),
    )
  })
}
