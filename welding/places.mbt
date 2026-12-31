// A place on a flat face kept by its distances in from two straight edges of the face, so that it
// goes along when the face slides in its plane. Ported from
// `crates/feature-weld/src/edge_place.rs`.

///|
/// Two edges whose ways in are nearer the same than this (the cosine) are parallel.
const PARALLEL = 0.999

///|
fn crossing(a : @beads.FaceEdge, b : @beads.FaceEdge) -> Bool {
  dot(a.inward, b.inward).abs() < PARALLEL
}

///|
fn same_place(a : @values.Vec3, b : @values.Vec3) -> Bool {
  (a.x - b.x).abs() <= 1.0e-9 &&
  (a.y - b.y).abs() <= 1.0e-9 &&
  (a.z - b.z).abs() <= 1.0e-9
}

///|
/// The point so far in from either edge.
fn place_between(
  a : @beads.FaceEdge,
  b : @beads.FaceEdge,
  inward : (Double, Double),
) -> @values.Vec3? {
  if !crossing(a, b) {
    return None
  }
  let c = dot(a.inward, b.inward)
  let e = inward.1 - dot(a.origin - b.origin, b.inward)
  let det = 1.0 - c * c
  let x = (inward.0 - c * e) / det
  let y = (e - c * inward.0) / det
  let p = a.origin + a.inward.scale(x) + b.inward.scale(y)
  if p.is_finite() {
    Some(p)
  } else {
    None
  }
}

///|
/// Where a face's two edges put a place on it now.
fn World::placed_from(
  self : World,
  part : Int32,
  face : Int32,
  from : @weld.FromEdges,
  at : @values.Vec3,
) -> @values.Vec3? raise @beads.Refusal {
  let edge = (name : String) => {
    match self.shown[part].locate_edge(name, at).0 {
      At(edge, ..) => self.parts[part].face_edge(edge, face)
      _ => None
    }
  }
  guard edge(from.edges.0) is Some(a) &&
    edge(from.edges.1) is Some(b) &&
    place_between(a, b, from.inward) is Some(p) &&
    self.parts[part].on_face(face, p) else {
    return None
  }
  Some(p)
}

///|
/// The two straight edges of a flat face nearest `p` that aren't parallel, and how far in from
/// them it is.
fn World::from_edges_at(
  self : World,
  part : Int32,
  face : Int32,
  p : @values.Vec3,
) -> @weld.FromEdges? raise @beads.Refusal {
  let body = self.parts[part]
  let names = self.shown[part].edge_names()
  let edges = []
  for i, name in names {
    if !name.is_empty() && body.face_edge(i, face) is Some(edge) {
      edges.push((body.edge_distance(i, p), i, edge))
    }
  }
  edges.sort_by((x, y) => {
    let by = x.0.compare(y.0)
    if by == 0 {
      x.1.compare(y.1)
    } else {
      by
    }
  })
  guard edges is [(_, ia, a), .. rest] &&
    rest.iter().find_first(e => crossing(a, e.2)) is Some((_, ib, b)) else {
    return None
  }
  let inward = (dot(p - a.origin, a.inward), dot(p - b.origin, b.inward))
  guard place_between(a, b, inward) is Some(back) && same_place(back, p) else {
    return None
  }
  Some({ edges: (names[ia], names[ib]), inward, })
}
