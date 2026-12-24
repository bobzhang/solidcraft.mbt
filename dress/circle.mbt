// New in this port, not ported: full circles as the record holds them, four rational quarters.

///|
let half_root : Double = 0.5.sqrt()

///|
/// The knots of four quarters over `[0, end]`.
fn quarter_knots(end : Double) -> Array[Double] {
  let k = (i : Int32) => end * i.to_double() / 4.0
  [0.0, 0.0, 0.0, k(1), k(1), k(2), k(2), k(3), k(3), end, end, end]
}

///|
/// The nine control points of a circle, homogeneous.
fn circle_net(
  center : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  radius : Double,
) -> Array[@geom.HPoint] {
  let places = [
    (1.0, 0.0),
    (1.0, 1.0),
    (0.0, 1.0),
    (-1.0, 1.0),
    (-1.0, 0.0),
    (-1.0, -1.0),
    (0.0, -1.0),
    (1.0, -1.0),
    (1.0, 0.0),
  ]
  places.mapi((i, p) => {
    let q = center + x.scale(radius * p.0) + y.scale(radius * p.1)
    weighted(q, if i % 2 == 1 { half_root } else { 1.0 })
  })
}

///|
/// A closed circular edge over [0, 1] from and to vertex `v`, at `center + radius x`.
fn circle_edge(
  center : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  radius : Double,
  v : Int32,
  tolerance : Double,
) -> DEdge {
  {
    curve: Circle(frame={ origin: center, x_axis: x, y_axis: y, }, radius~),
    nurbs: Some(
      RationalSpline(
        knots=quarter_knots(1.0),
        homogeneous=circle_net(center, x, y, radius),
      ),
    ),
    interval: (0.0, 1.0),
    ends: (v, v),
    tolerance,
  }
}
