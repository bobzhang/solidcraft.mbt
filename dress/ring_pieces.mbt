// New in this port, not ported: curvature-continuous rounds along a ring that another boss or a
// hole interrupts, where the wall's seam leaves two pieces of it. The original's solver
// (solidcore-blend) fits a surface to each, so that they stay two faces, but takes a piece that
// is shorter than the round's radius together with the other. That was found by asking the
// reference application: it holds in all of 46 rounds made for it (pack 489200), with pieces of
// 0.98 and 1.02 times the radius on either side.

///|
const RING_IN_PIECES : String = "a curvature-continuous round whose ring another boss or a hole interrupts"

///|
/// `made`, with the two pieces of an interrupted ring on surfaces of their own where the original
/// has them so.
fn rings_apart(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  made : Dressed,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let cuts = draft.with_pieces(cuts)
  // the arcs that are pieces of one ring
  let rings : Array[Array[Int32]] = []
  for c in cuts {
    let e = at(draft.edges, c.1)
    guard e.curve is Circle(..) && e.ends.0 != e.ends.1 else { continue }
    guard draft.wall_beside(c.1) is Some(wall) else { continue }
    let middle = e.middle()
    let mut mine : Array[Int32]? = None
    for ring in rings {
      let other = at(ring, 0)
      if draft.wall_beside(other) is Some(o) &&
        draft.one_cylinder(o, wall) &&
        draft.on_circle(other, middle) {
        mine = Some(ring)
      }
    }
    match mine {
      Some(ring) => if !ring.contains(c.1) { ring.push(c.1) }
      None => rings.push([c.1])
    }
  }
  let mut made = made
  for ring in rings {
    let pieces : Array[Int32] = []
    for i, f in made.faces {
      if f is Blend(edge~, ..) && ring.contains(edge) {
        pieces.push(i)
      }
    }
    if pieces.length() < 2 {
      continue
    }
    let first = at(ring, 0)
    guard pieces.length() == 2 &&
      ring.length() == 2 &&
      place_of(cuts, c => c.1 == first) is Some(k) &&
      at(cuts, k).2 is Round(radius) &&
      draft.ring_splits(ring, radius) is Some(splits) else {
      raise NotCovered(RING_IN_PIECES)
    }
    if splits {
      let i = at(pieces, 0)
      let faces = made.body.faces.copy()
      let face = at(faces, i)
      faces[i] = {
        ..face,
        surface: refitted(face.nurbs.unwrap_or(face.surface)),
        nurbs: None,
      }
      made = { ..made, body: { ..made.body, faces, }, }
    }
  }
  made
}

///|
/// The cylinder beside an edge whose other face is flat.
fn Draft::wall_beside(self : Draft, edge : Int32) -> Int32? {
  guard self.both_faces(edge) is Some((a, b)) else { return None }
  match (self.faces.get(a), self.faces.get(b)) {
    (Some({ surface: Cylinder(..), .. }), Some({ surface: Plane(..), .. })) =>
      Some(a)
    (Some({ surface: Plane(..), .. }), Some({ surface: Cylinder(..), .. })) =>
      Some(b)
    _ => None
  }
}

///|
/// Whether `p` lies on the circle that `edge` is part of.
fn Draft::on_circle(
  self : Draft,
  edge : Int32,
  p : @values.Vec3,
) -> Bool raise DressError {
  guard at(self.edges, edge).curve is Circle(frame~, radius~) else {
    return false
  }
  let d = p - frame.origin
  d.dot(frame.x_axis.cross(frame.y_axis)).abs() < 1.0e-6 &&
  (d.len() - radius).abs() < 1.0e-6
}

///|
/// Whether the original has two faces along the ring, or `None` where that isn't known.
fn Draft::ring_splits(
  self : Draft,
  ring : Array[Int32],
  radius : Double,
) -> Bool? raise DressError {
  let mut splits = true
  for edge in ring {
    // only a boss's foot was asked for
    guard self.convex(edge) == Some(false) else { return None }
    let e = at(self.edges, edge)
    guard e.curve is Circle(radius=r, ..) else { return None }
    // from its middle: the chord to there is of half the arc
    let half = (e.middle() - at(self.vertices, e.ends.0).point).len()
    let length = 4.0 * r * @det.asin(fmin(0.5 * half / r, 1.0))
    if (length - radius).abs() < 1.0e-6 {
      return None
    }
    splits = splits && length > radius
  }
  Some(splits)
}

///|
/// The surface again, through places of it: not rational, by the same parameters.
fn refitted(surface : @brep.Surface) -> @brep.Surface raise DressError {
  guard surface is RationalSpline(u_knots~, v_knots~, homogeneous~) else {
    raise NotCovered(RING_IN_PIECES)
  }
  // along the ring it is made of arcs, of degree 2
  let line = (knots : Array[Double], count : Int32) => {
    let arcs = knots.length() - count - 1 == 2
    FitLine::over(distinct(knots), if arcs { 16 } else { 24 })
  }
  let us = line(u_knots, homogeneous.length())
  let vs = line(v_knots, at(homogeneous, 0).length())
  let columns = us.sites.map(u => {
    vs.solve(vs.sites.map(v => surface_at(surface, u, v).0))
  })
  let points : Array[Array[@values.Vec3]] = us.sites.map(_ => [])
  for j in 0..<vs.sites.length() {
    for i, p in us.solve(columns.map(c => c[j])) {
      points[i].push(p)
    }
  }
  let made : @brep.Surface = Spline(u_knots=us.knots, v_knots=vs.knots, points~)
  for i in 1..<us.sites.length() {
    for j in 1..<vs.sites.length() {
      let u = 0.5 * (us.sites[i - 1] + us.sites[i])
      let v = 0.5 * (vs.sites[j - 1] + vs.sites[j])
      guard (surface_at(made, u, v).0 - surface_at(surface, u, v).0).len() <
        1.0e-6 else {
        raise NotCovered(RING_IN_PIECES)
      }
    }
  }
  made
}

///|
const FIT_DEGREE : Int32 = 5

///|
/// Knots over one parameter and the places a spline over them is fitted at.
priv struct FitLine {
  knots : Array[Double]
  sites : Array[Double]
}

///|
/// `spans` spans between each two of `breaks`, where the surface isn't smooth.
fn FitLine::over(
  breaks : Array[Double],
  spans : Int32,
) -> FitLine raise DressError {
  guard breaks.length() >= 2 && breaks.length() <= 9 else {
    raise NotCovered(RING_IN_PIECES)
  }
  let knots = [at(breaks, 0)]
  for i, b in breaks {
    if i > 0 {
      let a = at(breaks, i - 1)
      for k in 1..<spans {
        knots.push(a + (b - a) * k.to_double() / spans.to_double())
      }
    }
    for _ in 0..<FIT_DEGREE {
      knots.push(b)
    }
  }
  knots.push(at(breaks, breaks.length() - 1))
  // the means of the inner knots of each B-spline
  let sites = Array::makei(knots.length() - FIT_DEGREE - 1, i => {
    let mut sum = 0.0
    for k in 1..<=FIT_DEGREE {
      sum += knots[i + k]
    }
    sum / FIT_DEGREE.to_double()
  })
  { knots, sites, }
}

///|
fn FitLine::solve(
  self : FitLine,
  places : Array[@values.Vec3],
) -> Array[@values.Vec3] raise DressError {
  let n = self.sites.length()
  let rows = self.sites.map(t => {
    let row = Array::make(n, 0.0)
    let (first, values, _) = basis(self.knots, n, t)
    for k, x in values {
      row[first + k] = x
    }
    row
  })
  solve_dense(rows, places)
}
