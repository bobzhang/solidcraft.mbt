// New in this port: the control nets of swept walls as SMLib's sweeps leave them, for the steps that work on
// a face's own net (Edit Face, Rebuild Surface, Fair Surface).

///|
/// A sheet of curves moved along a straight line, with every wall on the net that the original has it on: a
/// cylinder on its own exact form, a free-form wall with u along its curve and v along the way, its curve
/// in Bézier pieces. `way` is the way the curves are moved, `ran` gives for a face where its curve
/// starts and which way it leaves, and where it ends. The faces keep their sides and their places.
pub fn moved_on_own_nets(
  body : @brep.Brep,
  way : @values.Vec3,
  ran : (Int32) -> (@values.Vec3, @values.Vec3, @values.Vec3)?,
) -> @brep.Brep raise SurfacesError {
  let net = Net::of(body, 0)
  for i, f in net.faces.copy() {
    net.faces[i] = match (f.surface, f.nurbs) {
      (Cylinder(..), Some(_)) =>
        (if f.runs_along(way) { f.exchanged() } else { f })
        .on_own_form()
        .started(way)
      (Spline(..) | RationalSpline(..), None) => f.along(way, ran(i))
      _ => f
    }
  }
  let made = net.made().body
  let edges = made.edges.map(e => {
    match (e.curve, e.nurbs, e.interval) {
      (Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[a, b]), None, (0.0, 1.0)) =>
        { ..e, curve: Line(start=a, end=b), }
      _ => e
    }
  })
  { ..made, edges, }
}

///|
/// A cylinder's exact form with the parameter along the axis starting where the sweep does, the normal kept.
fn NFace::started(
  self : NFace,
  way : @values.Vec3,
) -> NFace raise SurfacesError {
  guard self.nurbs is Some(form) else { return self }
  let ((a, b), (c, d)) = self.domain
  let (_, du, dv) = surface_at(form, (a + b) / 2.0, (c + d) / 2.0)
  let along = if du.cross(way).len() < dv.cross(way).len() { du } else { dv }
  if along.dot(way) < 0.0 {
    self.run_back().exchanged().run_back().exchanged()
  } else {
    self
  }
}

///|
/// A sewn sheet with u and v exchanged on each net, exact forms included, against whose normal its wall
/// faces: SMLib's sewing turns a face over by exchanging them.
pub fn faced_by_nets(body : @brep.Brep) -> @brep.Brep raise SurfacesError {
  let net = Net::of(body, 0)
  let mut any = false
  for i, f in net.faces.copy() {
    if !f.forward && !(f.surface is (Plane(..) | PlaneThrough(..))) {
      net.faces[i] = f.exchanged()
      any = true
    }
  }
  if any {
    net.made().body
  } else {
    body
  }
}

///|
fn NFace::along(
  self : NFace,
  way : @values.Vec3,
  ran : (@values.Vec3, @values.Vec3, @values.Vec3)?,
) -> NFace raise SurfacesError {
  guard homogeneous_net(self.surface) is Some((_, _, points)) else {
    return self
  }
  // the ruled way of the net: two rows or two columns that lie `way` apart
  let ruled_over_v = points.iter().all(r => r.length() == 2) &&
    points.iter().all(r => runs_with(plain_point(r[0]), plain_point(r[1]), way))
  let ruled_over_u = points is [a, b] &&
    a
    .iter()
    .zip(b.iter())
    .all(c => runs_with(plain_point(c.0), plain_point(c.1), way))
  guard ruled_over_u || ruled_over_v else { return self }
  let f = if ruled_over_v { self } else { self.exchanged() }
  let back = {
    let ((a, _), (c, d)) = f.domain
    (surface_at(f.surface, a, d).0 - surface_at(f.surface, a, c).0).dot(way) <
    0.0
  }
  let f = if back { f.run_back() } else { f }
  let f = match ran {
    None => f
    Some((start, leaving, end)) => {
      let ((a, _), (c, _)) = f.domain
      let (p, du, _) = surface_at(f.surface, a, c)
      let (s, e) = (p.dist(start), p.dist(end))
      let against = if start.dist(end) > 1.0e-6 {
        // (the walls start in the curve's plane or end there)
        e < s
      } else {
        du.dot(leaving) < 0.0
      }
      if against {
        f.exchanged().run_back().exchanged()
      } else {
        f
      }
    }
  }
  f.in_pieces()
}

///|
/// A sheet of curves turned about an axis whose `chosen` rings are held as the nets they are. u runs round
/// the axis from where the curves are and v along them, `ran` as for `moved_on_own_nets`.
pub fn rings_as_nets(
  body : @brep.Brep,
  chosen : (Int32) -> Bool,
  ran : (Int32) -> (@values.Vec3, @values.Vec3, @values.Vec3)?,
) -> @brep.Brep raise SurfacesError {
  let net = Net::of(body, 0)
  for i, f in net.faces.copy() {
    guard chosen(i) && (f.surface, f.nurbs) is (Torus(..), Some(form)) else {
      continue
    }
    let mut f = { ..f, surface: form, nurbs: None, }
    guard ran(i) is Some((start, leaving, end)) else {
      raise NotCovered("a ring turned as a net")
    }
    let corner = (f : NFace, last : (Bool, Bool)) => {
      let ((a, b), (c, d)) = f.domain
      surface_at(
        f.surface,
        if last.0 {
          b
        } else {
          a
        },
        if last.1 {
          d
        } else {
          c
        },
      )
    }
    let mut nearest = (false, false)
    let mut dist = @double.infinity
    for last in [(false, false), (true, false), (false, true), (true, true)] {
      let d = corner(f, last).0.dist(start)
      if d < dist - 1.0e-6 {
        dist = d
        nearest = last
      }
    }
    if nearest.1 {
      f = f.run_back()
    }
    if nearest.0 {
      f = f.exchanged().run_back().exchanged()
    }
    let round = start.dist(end) <= 1.0e-6
    let along_u = if round {
      let (_, du, dv) = corner(f, (false, false))
      unit_of(du).dot(leaving).abs() > unit_of(dv).dot(leaving).abs()
    } else {
      corner(f, (true, false)).0.dist(end) <
      corner(f, (false, true)).0.dist(end)
    }
    if along_u {
      f = f.exchanged()
    }
    if round && corner(f, (false, false)).2.dot(leaving) < 0.0 {
      f = f.run_back()
    }
    net.faces[i] = f
  }
  net.made().body
}

///|
fn runs_with(a : @values.Vec3, b : @values.Vec3, way : @values.Vec3) -> Bool {
  let d = b - a
  d.len() > 0.0 && d.cross(way).len() <= 1.0e-9 * d.len() * way.len()
}

///|
/// The walls of a bend turned by `turn` about an axis through `o` that passes `by` off the profile's plane, a
/// rounding, where `body` holds them turned about it moved into that plane. Each net's rows go where the axis
/// itself takes them, but for the one where the bend ends, so that its ends lean by as much as the original's:
/// its offset is no longer the turned one, and the wall across an end no longer a plane. Flat walls and those
/// on a surface of their own stay.
pub fn turned_off_plane(
  body : @brep.Brep,
  o : @values.Vec3,
  axis : @values.Vec3,
  turn : Double,
  by : @values.Vec3,
) -> @brep.Brep raise SurfacesError {
  let net = Net::of(body, 0)
  let axis = unit_of(axis)
  let square = (q : @values.Vec3) => q - axis.scale(q.dot(axis))
  let (c, s) = (@det.cos(turn), @det.sin(turn))
  let near = 1.0e-6
  let laid : Map[Int32, Bool] = Map([])
  for i, f in net.faces.copy() {
    guard f.nurbs is None &&
      homogeneous_net(f.surface) is Some((u_knots, v_knots, points)) else {
      continue
    }
    // whether the lines `rows`, each a point's way round, end where the turn takes them
    let goes = (rows : Array[Array[@geom.HPoint]]) => {
      rows
      .iter()
      .all(r => {
        guard r is [a, .., b] else { return false }
        let (a, b) = (plain_point(a) - o, plain_point(b) - o)
        let q = square(a)
        let to = a - q + q.scale(c) + axis.cross(q).scale(s)
        to.dist(b) <= near
      })
    }
    let back = (rows : Array[Array[@geom.HPoint]]) => rows.map(r => r.rev())
    let across = @nurbs.transposed(points)
    let (rows, over_v, ran_back) = if goes(points) {
      (points, true, false)
    } else if goes(back(points)) {
      (back(points), true, true)
    } else if goes(across) {
      (across, false, false)
    } else if goes(back(across)) {
      (back(across), false, true)
    } else {
      raise NotCovered("a bend's net that doesn't follow its turn")
    }
    // the point farthest from the axis tells how far each has come
    let mut wide = rows[0]
    for r in rows {
      if square(plain_point(r[0]) - o).len() >
        square(plain_point(wide[0]) - o).len() {
        wide = r
      }
    }
    let q = square(plain_point(wide[0]) - o)
    let r2 = q.dot(q)
    guard r2 > 0.0 else { raise Broken("a bend's net on its axis") }
    let last = wide.length() - 1
    let shift = wide.mapi((k, p) => {
      if k == 0 || k == last {
        return v3(0.0, 0.0, 0.0)
      }
      let to = square(plain_point(p) - o)
      let (x, y) = (to.dot(q) / r2, to.dot(axis.cross(q)) / r2)
      by - by.scale(x) - axis.cross(by).scale(y)
    })
    let moved = rows.map(r => {
      r.mapi((k, p) => @geom.HPoint::weighted(plain_point(p) + shift[k], p.w))
    })
    let ways = if over_v { v_knots } else { u_knots }
    // the edges round the bend are the net's own sides
    let sides = [moved[0], moved[moved.length() - 1]]
    for u in f.loops.flatten() {
      let e = at(net.edges, u.edge)
      let form = e.form()
      let (first, end) = (
        plain_point(form.points[0]),
        plain_point(form.points[form.points.length() - 1]),
      )
      for side in sides {
        let ends = (plain_point(side[0]), plain_point(side[last]))
        let same = first.dist(ends.0) <= near && end.dist(ends.1) <= near
        let other = first.dist(ends.1) <= near && end.dist(ends.0) <= near
        if (same || other) &&
          !laid.contains(u.edge) &&
          first.dist(end) > near &&
          form.points.length() == side.length() {
          guard form.knots.length() == ways.length() else {
            raise NotCovered("a bend's edge that isn't its net's side")
          }
          let along = if same { side } else { side.rev() }
          // another wall's edge may be the same circle in other pieces
          for k, p in along {
            guard plain_point(p).dist(plain_point(form.points[k])) <= 4.0e-6 else {
              raise NotCovered("a bend's edge that isn't its net's side")
            }
          }
          let curve : @brep.Curve = if along.iter().all(p => p.w == 1.0) {
            Spline(knots=form.knots, points=along.map(plain_point))
          } else {
            RationalSpline(knots=form.knots, homogeneous=along)
          }
          net.edges[u.edge] = { ..e, curve, nurbs: None, }
          laid[u.edge] = true
          break
        }
      }
    }
    let moved = if ran_back { back(moved) } else { moved }
    let points = if over_v { moved } else { @nurbs.transposed(moved) }
    net.faces[i] = {
      ..f,
      surface: net_like(f.surface, u_knots, v_knots, points),
    }
  }
  if laid.is_empty() {
    body
  } else {
    net.made().body
  }
}

///|
fn plain_point(p : @geom.HPoint) -> @values.Vec3 {
  v3(p.x / p.w, p.y / p.w, p.z / p.w)
}

///|
/// The knots and weighted points of a spline surface.
fn homogeneous_net(
  s : @brep.Surface,
) -> (Array[Double], Array[Double], Array[Array[@geom.HPoint]])? {
  match s {
    Spline(u_knots~, v_knots~, points~) =>
      Some(
        (
          u_knots,
          v_knots,
          points.map(r => r.map(p => @geom.HPoint::weighted(p, 1.0))),
        ),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      Some((u_knots, v_knots, homogeneous))
    _ => None
  }
}

///|
/// A spline surface of the kind of `like` on other knots and points.
fn net_like(
  like : @brep.Surface,
  u_knots : Array[Double],
  v_knots : Array[Double],
  points : Array[Array[@geom.HPoint]],
) -> @brep.Surface {
  if like is Spline(..) {
    Spline(u_knots~, v_knots~, points=points.map(r => r.map(plain_point)))
  } else {
    RationalSpline(u_knots~, v_knots~, homogeneous=points)
  }
}

///|
/// The face with every inner knot along u as often as its degree.
fn NFace::in_pieces(self : NFace) -> NFace raise SurfacesError {
  guard homogeneous_net(self.surface) is Some((u_knots, v_knots, points)) else {
    return self
  }
  let p = u_knots.length() - points.length() - 1
  let all = distinct(u_knots)
  guard all.length() > 2 && p >= 2 else { return self }
  let inner = all[1:all.length() - 1].to_owned()
  let mut knots = u_knots
  let columns = []
  for column in @nurbs.transposed(points) {
    let (k, c) = @nurbs.insert_to_multiplicity(p, u_knots, column, inner, p) catch {
      _ => raise Broken("a swept wall's knots")
    }
    knots = k
    columns.push(c)
  }
  if knots.length() == u_knots.length() {
    return self
  }
  let net = net_like(self.surface, knots, v_knots, @nurbs.transposed(columns))
  { ..self, surface: net, }
}
