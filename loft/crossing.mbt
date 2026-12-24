// Ported from solidcore-sweep: sweep/api_surfaces.rs (`refuse_crossing_walls`): a loft whose
// straight wall reverses between two sections while the walls beside it leave to one side.

///|
/// The stations between the first and the last section at which a straight wall is measured.
const WALL_STATIONS : Int32 = 32

///|
fn axis_part(p : @values.Vec3, axis : Int32) -> (Double, @values.Vec2) {
  match axis {
    0 => (p.x, v2(p.y, p.z))
    1 => (p.y, v2(p.x, p.z))
    _ => (p.z, v2(p.x, p.y))
  }
}

///|
/// A rounding allowance for the coordinates of the points.
fn slack_of(rows : Array[Array[@values.Vec3]]) -> Double {
  let mut most = 0.0
  for r in rows {
    for p in r {
      most = fmax(most, largest(p))
    }
  }
  64.0 * EPSILON * most
}

///|
/// Which way the wall next to the straight wall `own` leaves it at `corner`: the offset, square
/// to `axis`, of the first control point of the next wall's profile curve that is off the
/// straight wall's line. `None` unless just one of `walls` ends there and leaves the line.
fn leaves_to(
  walls : Array[Array[@values.Vec3]],
  own : Int32,
  corner : @values.Vec3,
  slack : Double,
  axis : Int32,
) -> @values.Vec2? {
  let (_, c) = axis_part(corner, axis)
  let near = 2.0 * BODY_TOL
  let mut found : @values.Vec2? = None
  for i, given in walls {
    if i == own || given.is_empty() {
      continue
    }
    let row = match
      (
        distance(given[0], corner) <= near,
        distance(given[given.length() - 1], corner) <= near,
      ) {
      (true, false) => given
      (false, true) => given.rev()
      (false, false) => continue
      (true, true) => return None
    }
    if found is Some(_) {
      return None
    }
    for p in row {
      let d = axis_part(p, axis).1 - c
      if fmax(d.x.abs(), d.y.abs()) > 4.0 * slack {
        found = Some(d)
        break
      }
    }
    if found is None {
      return None
    }
  }
  found
}

///|
/// Refuses the walls, one loop's pieces, when two of them pass through each other where the
/// straight wall between them reverses.
fn refuse_crossing_walls(pieces : Array[Skin]) -> Unit raise LoftError {
  // every span of every wall: its rows across the sections, homogeneous
  let spans : Array[Array[Array[@geom.HPoint]]] = []
  let ruled : Array[Bool] = []
  for s in pieces {
    let rows : Array[Array[Array[@geom.HPoint]]] = []
    for r in s.rows {
      rows.push(beziers({ degree: s.v_degree, knots: s.v_knots, points: r, }).0)
    }
    let flat = s.flat() is Some(_)
    for k in 0..<at(rows, 0).length() {
      spans.push(rows.map(r => r[k]))
      ruled.push(flat)
    }
  }
  if pieces.is_empty() {
    return
  }
  let u_degree = pieces[0].u_degree
  let u_knots = pieces[0].u_knots
  let last = at(u_knots, u_knots.length() - 1)
  let row_at = (i : Int32, station : Int32) => {
    let net = spans[i]
    let across = Array::makei(net[0].length(), j => net.map(r => r[j]))
    curve_points(
      u_degree,
      u_knots,
      across,
      last * station.to_double() / WALL_STATIONS.to_double(),
    ).map(h_point)
  }
  for i, net in spans {
    // a wall that lies in a plane is made one before the original looks
    if ruled[i] ||
      !net
      .iter()
      .all(r => {
        r.iter().all(h => (h.w - r[0].w).abs() <= 8.0 * EPSILON * r[0].w)
      }) {
      continue
    }
    let points = net.map(r => r.map(h_point))
    let slack = slack_of(points)
    for axis in 0..<3 {
      let straight = points
        .iter()
        .all(r => {
          let c = axis_part(r[0], axis).1
          r
          .iter()
          .all(p => {
            let d = axis_part(p, axis).1 - c
            d.x.abs() <= slack && d.y.abs() <= slack
          })
        })
      if !straight {
        continue
      }
      let same_side = (station : Int32) => {
        let walls : Array[Array[@values.Vec3]] = []
        for k in 0..<spans.length() {
          walls.push(row_at(k, station))
        }
        let row = walls[i]
        match
          (
            leaves_to(walls, i, row[0], slack, axis),
            leaves_to(walls, i, row[row.length() - 1], slack, axis),
          ) {
          (Some(a), Some(b)) => dot2(a, b) > 0.0
          _ => false
        }
      }
      let mut before : (Int32, Bool)? = None
      for station in 0..<WALL_STATIONS {
        let row = row_at(i, station)
        let width = axis_part(row[row.length() - 1], axis).0 -
          axis_part(row[0], axis).0
        if width.abs() <= 4.0 * slack {
          continue
        }
        let forward = width > 0.0
        if before is Some((earlier, was)) &&
          was != forward &&
          same_side(earlier) &&
          same_side(station) {
          raise Invalid(
            "loft walls cross between sections: widen the narrow section or add an intermediate section to keep the walls apart",
          )
        }
        before = Some((station, forward))
      }
    }
  }
}
