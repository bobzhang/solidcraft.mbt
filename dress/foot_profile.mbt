// New in this port, not ported: a chamfer at the foot of a flat wall whose edge ends between
// rounds or walls square to it, and that reaches past the end of one of those. The app carries
// the wall's outline forward, square to it, and cuts it off at the chamfer's plane. It does so
// where the chamfer passes what is beside it at both ends, or at neither, and refuses a chamfer
// that passes one only, or that passes and isn't as high as wide (48 random designs).

///|
/// The outline of a flat face of straight edges and arcs in its own plane, counter-clockwise
/// about its outward normal, and the edge each of its segments is.
fn Draft::curved_outline(
  self : Draft,
  face : Int32,
) -> (@values.Plane, @values.Region2, Array[Int32]) raise DressError {
  let (o, n) = self.flat_face(face)
  guard at(self.faces, face).loops is [ring] else { raise too_large() }
  let side = if n.x.abs() < 0.6 { v3(1.0, 0.0, 0.0) } else { v3(0.0, 1.0, 0.0) }
  let x = unit_of(n.cross(side))
  let y = n.cross(x)
  let flat = (p : @values.Vec3) => v2((p - o).dot(x), (p - o).dot(y))
  let segs : Array[@values.Seg2] = []
  let edges : Array[Int32] = []
  for q in ring {
    let e = at(self.edges, q.edge)
    let a = flat(at(self.vertices, q.start(self)).point)
    let b = flat(at(self.vertices, q.end(self)).point)
    segs.push(
      match e.curve {
        Line(..) => Line(a~, b~)
        Circle(frame~, radius~) => {
          guard e.ends.0 != e.ends.1 else { raise too_large() }
          let center = flat(frame.origin)
          let p = a - center
          let m = flat(e.middle()) - center
          let half = @det.atan2(p.x * m.y - p.y * m.x, p.x * m.x + p.y * m.y)
          Arc(center~, radius~, start=@det.atan2(p.y, p.x), sweep=2.0 * half)
        }
        _ => raise too_large()
      },
    )
    edges.push(q.edge)
  }
  ({ origin: o, x, y, }, { outer: { segs, }, holes: [], }, edges)
}

///|
/// The body with the one straight valley of `cuts` chamfered so.
fn chamfer_on_a_profile(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  guard cuts is [c] else { raise too_large() }
  let s = strip_of(draft, c.0, c.1, c.2, None)
  guard s.cut is Flat(_, _) && s.concave && s.arc is None && s.bent is None else {
    raise too_large()
  }
  let mut found : Dressed? = None
  for
    way in [
      (s.faces.0, s.into.0.scale(s.back.0), s.faces.1, s.into.1.scale(s.back.1)),
      (s.faces.1, s.into.1.scale(s.back.1), s.faces.0, s.into.0.scale(s.back.0)),
    ] {
    let made = draft.on_profile(body, s, way.0, way.1, way.2, way.3, warning) catch {
      NotCovered(_) => continue
      e => raise e
    }
    // (which of the two is the wall must be plain)
    guard found is None else { raise too_large() }
    found = Some(made)
  }
  guard found is Some(made) else { raise too_large() }
  made
}

///|
/// The chamfer put on the flat face `wall`, whose contact is `up` it, over the face `ground`,
/// whose contact is `out` from it.
fn Draft::on_profile(
  self : Draft,
  body : @brep.Brep,
  s : Strip,
  wall : Int32,
  up : @values.Vec3,
  ground : Int32,
  out : @values.Vec3,
  warning : String,
) -> Dressed raise DressError {
  let (_, n) = self.flat_face(wall)
  let (_, g) = self.flat_face(ground)
  guard n.dot(g).abs() < 1.0e-9 else { raise too_large() }
  let (plane, region, edges) = self.curved_outline(wall)
  let kinds : Array[ToolFace] = []
  let mut top = 0.0
  for e in edges {
    if e == s.edge {
      kinds.push(Carried(ground))
      continue
    }
    let edge = at(self.edges, e)
    let mut low = @double.infinity
    for
      p in [
        at(self.vertices, edge.ends.0).point,
        at(self.vertices, edge.ends.1).point,
        edge.middle(),
      ] {
      let h = (p - s.start).dot(g)
      low = fmin(low, h)
      top = fmax(top, h)
    }
    let (a, b) = self.edge_faces(e)
    let beside = if a == wall { b } else { a }
    // what the chamfer reaches goes straight on from the wall
    if low < up.len() - 1.0e-9 {
      let square = match at(self.faces, beside).surface {
        Plane(..) => self.flat_face(beside).1.dot(n).abs() < 1.0e-9
        Cylinder(frame~, ..) =>
          frame.x_axis.cross(frame.y_axis).cross(n).len() < 1.0e-9
        _ => false
      }
      guard square else { raise too_large() }
    }
    kinds.push(Carried(beside))
  }
  guard top > up.len() + 1.0e-6 else { raise too_large() }
  let count = edges.length()
  guard edges.search(s.edge) is Some(foot) else { raise too_large() }
  let passed = [edges[(foot + 1) % count], edges[(foot + count - 1) % count]].map(e => {
      let ends = at(self.edges, e).ends
      let h = (v : Int32) => (at(self.vertices, v).point - s.start).dot(g)
      fmax(h(ends.0), h(ends.1)) < up.len() - 1.0e-9
    },
  )
  guard passed[0] == passed[1] &&
    (!passed[0] || (up.len() - out.len()).abs() <= 1.0e-9) else {
    raise too_large()
  }
  let made = @extrude.extrude_region(plane, region, 0.0, 2.0 * out.len()) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the outline of a wall: \{m}")
  }
  let kinds = made.origins.map(o => {
    match o {
      Side(segments=[i, ..], ..) => kinds.get(i).unwrap_or(Air)
      StartCap => Carried(wall)
      _ => Air
    }
  })
  let slope = unit_of((out - up).cross(s.d))
  let slope = if slope.dot(up) > 0.0 { slope } else { -slope }
  let (lo, hi) = bounds(self)
  let size = (hi - lo).len()
  let (tool, kinds) = cut_behind(
    made.brep,
    kinds,
    { point: s.start + up, normal: slope, face: -1, },
    s.start,
    4.0 * size,
  )
  let (wedge, _) = Draft::reading(tool).measure()
  let (whole, _) = self.measure()
  let (next, from) = combined(body, tool, Union)
  let faces = from.map(o => {
    match o {
      [(0, i), ..] => Operand(i)
      [(1, i), ..] =>
        match at(kinds, i) {
          Wall(-1) => Blend(edge=s.edge, pick=s.pick)
          // (not all of it on the ground, or against the wall)
          Carried(f) if f != ground && f != wall => Operand(f)
          _ => raise too_large()
        }
      _ => raise Broken("a face of no origin")
    }
  })
  let after = Draft::of(next)
  let (v, _) = after.measure()
  // nothing of it was in the body already
  guard (v - (whole + wedge)).abs() <= 1.0e-9 * whole else { raise too_large() }
  after.check_joined()
  next.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: next, faces, warning, }
}
