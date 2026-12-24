// New in this port, not ported: what is left of a flat face between two rounds that take all of
// it but a strip narrower than the body's tolerance. The original's kernel holds two lines that
// near for one: its rounds meet in the middle of the strip (seen in the bodies of the designs
// SolidCraft saved).

///|
/// The body with each such strip closed up.
fn without_strips(made : Dressed) -> Dressed raise DressError {
  let mut made = made
  // (one at a time: closing one numbers the faces anew)
  for _ in 0..<made.body.faces.length() {
    let draft = Draft::hollow(made.body)
    guard draft.closed_strip(made.faces) is Some((draft, gone)) else {
      return made
    }
    let (before, _) = measure(made.body)
    let next = draft.checked(v => (v - before).abs() <= 1.0e-7 * before.abs())
    let names = made.faces.copy()
    ignore(names.remove(gone))
    let faces : Array[FaceFrom] = []
    for f in next.faces {
      guard f is Operand(i) else { raise Broken("a face from nowhere") }
      faces.push(at(names, if i > gone { i - 1 } else { i }))
    }
    made = { body: next.body, faces, warning: made.warning, }
  }
  made
}

///|
/// The body with one strip closed up that a new round left, and which face that was; `names` are its
/// faces'. None without one.
fn Draft::closed_strip(
  self : Draft,
  names : Array[FaceFrom],
) -> (Draft, Int32)? raise DressError {
  let span = (q : DUse) => {
    let (a, b) = at(self.edges, q.edge).ends
    (at(self.vertices, a).point - at(self.vertices, b).point).len()
  }
  for i, f in self.faces {
    guard f.surface is Plane(..) &&
      f.loops is [[a, b, c, d]] &&
      [a, b, c, d].iter().all(q => at(self.edges, q.edge).is_straight()) else {
      continue
    }
    let (long, short) = if span(a) <= self.tolerance {
      ((b, d), (a, c))
    } else {
      ((a, c), (b, d))
    }
    guard span(short.0) <= self.tolerance &&
      span(short.1) <= self.tolerance &&
      span(long.0) > 100.0 * self.tolerance &&
      span(long.1) > 100.0 * self.tolerance else {
      continue
    }
    let beyond = (q : DUse) => {
      let (x, y) = self.edge_faces(q.edge)
      if x == i {
        y
      } else {
        x
      }
    }
    let (g, h) = (beyond(long.0), beyond(long.1))
    guard at(self.faces, g).surface is Cylinder(..) &&
      at(self.faces, h).surface is Cylinder(..) &&
      (at(names, g) is Blend(..) || at(names, h) is Blend(..)) else {
      continue
    }
    // each short edge becomes a place
    let place : Map[Int32, Int32] = Map([])
    let draft = {
      ..self,
      vertices: self.vertices.copy(),
      edges: self.edges.copy(),
      faces: [],
    }
    for q in [short.0, short.1] {
      let (x, y) = at(self.edges, q.edge).ends
      guard x != y && !place.contains(x) && !place.contains(y) else {
        return None
      }
      let middle = (at(self.vertices, x).point + at(self.vertices, y).point).scale(
        0.5,
      )
      let v = draft.vertex(middle, BLEND_TOLERANCE * self.tolerance)
      place[x] = v
      place[y] = v
    }
    // what ends on it goes on to there
    let moved : Map[Int32, Bool] = Map([])
    for k, e in self.edges {
      if place.contains(e.ends.0) || place.contains(e.ends.1) {
        draft.edges[k] = e.carried_to(
          place.get(e.ends.0).map(v => (v, draft.vertices[v].point)),
          place.get(e.ends.1).map(v => (v, draft.vertices[v].point)),
        )
        moved[k] = true
      }
    }
    // the long ones become the first
    let (kept, other) = (long.0.edge, long.1.edge)
    let e = at(draft.edges, kept)
    let o = at(draft.edges, other)
    draft.edges[kept] = {
      curve: Line(
        start=at(draft.vertices, e.ends.0).point,
        end=at(draft.vertices, e.ends.1).point,
      ),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: e.ends,
      tolerance: BLEND_TOLERANCE * self.tolerance,
    }
    let turned = e.ends.0 != o.ends.0
    for g in self.faces {
      let loops : Array[Array[DUse]] = []
      for l in g.loops {
        let out : Array[DUse] = []
        for q in l {
          if q.edge == short.0.edge || q.edge == short.1.edge {
            continue
          }
          if q.edge == kept || q.edge == other {
            out.push({
              edge: kept,
              forward: q.forward != (q.edge == other && turned),
              pcurve: g.laid(at(draft.edges, kept)),
            })
          } else if moved.contains(q.edge) {
            let e = at(draft.edges, q.edge)
            out.push({
              ..q,
              pcurve: if g.surface is Plane(..) {
                plane_pcurve(g.surface, e)
              } else {
                // the arc goes round as the wall does
                let (t0, t1) = at(self.edges, q.edge).interval
                let (p, _) = pcurve_at(q.pcurve, t0)
                let (r, _) = pcurve_at(q.pcurve, t1)
                let on = (t : Double) => p + (r - p).scale((t - t0) / (t1 - t0))
                straight2(e.interval, on(e.interval.0), on(e.interval.1))
              },
            })
          } else {
            out.push(q)
          }
        }
        loops.push(out)
      }
      let g : DFace = { ..g, loops, from: Operand(draft.faces.length()), }
      draft.faces.push(g.reaching())
    }
    ignore(draft.faces.remove(i))
    return Some((draft, i))
  }
  None
}

///|
/// The edge carried on, or cut short, to the vertices given for its ends, which lie next to them
/// on its curve.
fn DEdge::carried_to(
  self : DEdge,
  first : (Int32, @values.Vec3)?,
  last : (Int32, @values.Vec3)?,
) -> DEdge raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let end = (t : Double, to : (Int32, @values.Vec3)?, v : Int32) => {
    guard to is Some((v, p)) else { return (t, v) }
    // (one step: what it leaves goes with the cube of the way, and past its end a spline stands)
    let (q, d) = curve_at(curve, t)
    guard d.dot(d) > 0.0 else { raise too_large() }
    let t = t + (p - q).dot(d) / d.dot(d)
    (t, v)
  }
  let (t0, v0) = end(self.interval.0, first, self.ends.0)
  let (t1, v1) = end(self.interval.1, last, self.ends.1)
  let long : @brep.Curve = match curve {
    RationalSpline(knots~, homogeneous~) => {
      let (knots, homogeneous) = over(knots, homogeneous, t0, t1)
      RationalSpline(knots~, homogeneous~)
    }
    Spline(..) => raise NotCovered("a fitted edge beside a strip that closes")
    _ => curve
  }
  let whole = { ..self, interval: (t0, t1), ends: (v0, v1), }
  if self.nurbs is None {
    { ..whole, curve: long, }
  } else {
    { ..whole, nurbs: Some(long), }
  }
}
