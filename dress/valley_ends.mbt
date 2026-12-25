// New in this port, not ported: a chamfer whose edge ends in two valleys, as at the top of a
// window, and that reaches past the faces it ends at. The app takes off the wedge between the
// planes of those two faces, carried on past them. It mostly refuses where one of those faces
// goes on outwards, away from the wedge, and builds some; those are left out here.

///|
/// The body with the one straight edge of `cuts` chamfered between two valleys.
fn chamfer_between_valleys(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  guard cuts is [c] else { raise too_large() }
  let s = strip_of(draft, c.0, c.1, c.2, None)
  guard s.cut is Flat(_, _) &&
    !s.concave &&
    s.arc is None &&
    s.bent is None &&
    !draft.runs_past_side(s) &&
    draft.keeps_some(s.faces.0, [s]) &&
    draft.keeps_some(s.faces.1, [s]) else {
    raise too_large()
  }
  let corners = draft.corners()
  let ends = at(draft.edges, s.edge).ends
  let places = (
    at(draft.vertices, ends.0).point,
    at(draft.vertices, ends.1).point,
  )
  let stops : Array[Stop] = []
  for f in draft.end_faces(s) {
    guard at(draft.faces, f).surface is Plane(..) else { raise too_large() }
    let (o, n) = draft.flat_face(f)
    let off = (p : @values.Vec3) => (p - o).dot(n)
    let (a, b) = (off(places.0), off(places.1))
    // it looks along the edge towards the other end: the body goes on behind it
    guard fmin(a.abs(), b.abs()) <= 1.0e-6 && fmax(a, b) > 1.0e-6 else {
      raise too_large()
    }
    for
      side in [(s.faces.0, s.into.0, s.back.0), (s.faces.1, s.into.1, s.back.1)] {
      guard draft.goes_on_inwards(side.0, f, s, side.1, side.2, off) else {
        raise too_large()
      }
    }
    stops.push({ point: o, normal: -n, face: f, })
  }
  guard stops.length() == 2 &&
    at(corners, ends.0).length() == 3 &&
    at(corners, ends.1).length() == 3 else {
    raise too_large()
  }
  let prism : Prism = {
    pick: s.pick,
    edge: s.edge,
    start: s.start,
    d: s.d,
    outline: {
      center: None,
      corners: [
        (s.into.0.scale(s.back.0), Round_),
        (s.into.1.scale(s.back.1), Carried(s.faces.1)),
        (@values.vec3_zero, Carried(s.faces.0)),
      ],
    },
    bounds: [],
    ends: [],
    capped: false,
  }
  let (lo, hi) = bounds(draft)
  let size = (hi - lo).len()
  let along = ((lo + hi).scale(0.5) - s.start).dot(s.d)
  let first = prism.body(along - size, along + size)
  let mut tool = first.0
  let mut kinds = first.1
  for stop in stops {
    let next = cut_behind(tool, kinds, stop, s.start, 4.0 * size)
    tool = next.0
    kinds = next.1
  }
  // all of the wedge is material
  let (whole, _) = draft.measure()
  let (wedge, _) = Draft::reading(tool).measure()
  let (inside, _) = Draft::reading(combined(body, tool, Intersection).0).measure()
  guard (inside - wedge).abs() <= 1.0e-9 * wedge else { raise too_large() }
  let (made, from) = combined(body, tool, Difference)
  let faces = from.map(o => {
    match o {
      [(0, i), ..] => Operand(i)
      [(1, i), ..] =>
        match at(kinds, i) {
          Round_ => Blend(edge=s.edge, pick=s.pick)
          Carried(f) | Wall(f) => Operand(f)
          Air => raise too_large()
        }
      _ => raise Broken("a face of no origin")
    }
  })
  let after = Draft::of(made)
  let (left, _) = after.measure()
  guard (left - (whole - wedge)).abs() <= 1.0e-9 * whole else {
    raise Broken("a volume of \{left} where \{whole - wedge} is due")
  }
  after.check_joined()
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: made, faces, warning, }
}

///|
/// Whether what follows the edge of `side` and the end face `f` leads towards the other end of
/// the chamfer, if the chamfer, `back` wide along `into`, reaches past that edge.
fn Draft::goes_on_inwards(
  self : Draft,
  side : Int32,
  f : Int32,
  s : Strip,
  into : @values.Vec3,
  back : Double,
  off : (@values.Vec3) -> Double,
) -> Bool raise DressError {
  for ring in at(self.faces, side).loops {
    let n = ring.length()
    for i in 0..<n {
      let q = ring[i]
      let (a, b) = self.edge_faces(q.edge)
      guard (a == side && b == f) || (a == f && b == side) else { continue }
      let from = at(self.vertices, q.start(self)).point
      let to = at(self.vertices, q.end(self)).point
      let (h0, h1) = ((from - s.start).dot(into), (to - s.start).dot(into))
      guard fmax(h0, h1) > 1.0e-9 && fmax(h0, h1) < back - 1.0e-9 else {
        continue
      }
      let next = if h1 > h0 { ring[(i + 1) % n] } else { ring[(i + n - 1) % n] }
      guard at(self.edges, next.edge).curve is Line(..) else { return false }
      let far = if h1 > h0 { next.end(self) } else { next.start(self) }
      if off(at(self.vertices, far).point) < -1.0e-6 {
        return false
      }
    }
  }
  true
}
