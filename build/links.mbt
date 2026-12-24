// Whether what a sketch saved of the bodies it was drawn on is still so. The original takes a
// sketch's face and its projected outlines from the bodies as they are now
// (`resolve_attached_plane_noted` of `crates/doc/src/face_anchor.rs`, `refresh_links` of
// `crates/doc/src/project.rs`); this package draws them as they were saved, and here finds
// out where that is not the same.

///|
/// How far a saved outline may lie from the edge it follows and still be it.
const OUTLINE_FIT : Double = 1.0e-5

///|
/// The faces a saved name means now, on bodies that stand where `f` does; none when that
/// can't be told: a body a step was left out of says nothing of what it should be.
fn Run::faces_named(
  self : Run,
  f : Feature,
  name : String,
  body : String?,
) -> Array[FoundFace] {
  let fields : Map[String, Json] = {
    "name": Json::string(name),
    "at": Json::array([Json::number(0.0), Json::number(0.0), Json::number(0.0)]),
  }
  if body is Some(body) {
    fields["body"] = Json::string(body)
  }
  let found = self.found_faces(f, fields) catch { _ => return [] }
  if found.all(hit => hit.by.is_identity() && !hit.body.differs()) {
    found
  } else {
    []
  }
}

///|
/// Whether the face a plane was saved on is found, and lies elsewhere now.
fn Run::face_left(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  plane : @values.Plane,
) -> Bool {
  guard text_in(fields, "name") is Some(name) else { return false }
  let body = match fields.get("anchor") {
    Some(Object({ "target": Object(target), .. })) => text_in(target, "body")
    _ => None
  }
  let found = self.faces_named(f, name, body)
  let n = plane.normal()
  !found.is_empty() &&
  !found.any(hit => {
    flat_side(hit.face.surface) is Some((at, normal)) &&
    normal.cross(n).len() <= 1.0e-9 &&
    (at - plane.origin).dot(n).abs() <= OUTLINE_FIT
  })
}

///|
/// The edges a link's outline follows, `None` when that can't be told.
fn Run::followed(
  self : Run,
  f : Feature,
  link : Map[String, Json],
) -> Array[@brep.Edge]? {
  guard text_in(link, "kind") is Some("project") &&
    !is_on(link, "lost") &&
    link.get("source") is Some(Object(source)) else {
    return None
  }
  match text_in(source, "type") {
    Some("face") => {
      guard text_in(link, "face_name") is Some(name) &&
        self.faces_named(f, name, text_in(source, "body")) is [hit] else {
        return None
      }
      let out = []
      for l in hit.face.loops {
        if l is Edges(edges~) {
          for used in edges {
            if hit.brep.edges.get(used.edge) is Some(edge) {
              out.push(edge)
            }
          }
        }
      }
      Some(out)
    }
    Some("edge") => {
      guard text_in(link, "edge_name") is Some(name) else { return None }
      let at = vector_in(source, "at") catch { _ => return None }
      let (body, _, edge, by) = self.found_edge(f, name, at) catch {
        _ => return None
      }
      if by.is_identity() && !body.differs() {
        Some([edge])
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// Whether the outline a link of a sketch holds of a face or an edge is not that of the face
/// or edge now. One that can't be compared counts as unchanged.
fn Run::outline_left(
  self : Run,
  f : Feature,
  solved : Solved,
  link : Map[String, Json],
) -> Bool {
  guard text_in(link, "id") is Some(id) &&
    self.followed(f, link) is Some([_, ..] as edges) else {
    return false
  }
  let traces = edge_traces(edges, solved.plane)
  let lines = []
  for i, curve in solved.sketch.curves {
    if curve.link == Some(id) {
      for seg in drawn_pieces(solved.sketch, i) {
        lines.push(
          Array::makei(129, k => @geom.seg_point_at(seg, k.to_double() / 128.0)),
        )
      }
    }
  }
  if lines.is_empty() {
    return false
  }
  // Every edge has its curve, and every curve its edge.
  !(traces.all(t => {
    [0, 8, 16, 24, 32].all(k => lines.any(line => on_trace(t[k], line)))
  }) &&
  lines.all(line => {
    [0, 32, 64, 96, 128].all(k => traces.any(t => on_trace(line[k], t)))
  }))
}

///|
/// Points along each edge, dropped onto the sketch. One square to it leaves no curve.
fn edge_traces(
  edges : Array[@brep.Edge],
  plane : @values.Plane,
) -> Array[Array[@values.Vec2]] {
  edges
  .map(edge => {
    let (a, b) = edge.interval
    Array::makei(33, k => {
      plane.to_local(curve_point(edge, a + (b - a) * (k.to_double() / 32.0)))
    })
  })
  .filter(t => t.any(p => (p - t[0]).len() > OUTLINE_FIT))
}

///|
/// Whether `p` lies on the curve the points `line` were taken from, as far as they tell.
fn on_trace(p : @values.Vec2, line : Array[@values.Vec2]) -> Bool {
  let mut bend = 0.0
  for k in 2..<line.length() {
    bend = fmax(bend, planar_distance(line[k - 1], line[k - 2], line[k]))
  }
  for k in 1..<line.length() {
    if planar_distance(p, line[k - 1], line[k]) <= OUTLINE_FIT + bend {
      return true
    }
  }
  false
}

///|
fn planar_distance(
  p : @values.Vec2,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Double {
  let d = b - a
  let square = d.dot(d)
  let t = if square > 0.0 { (p - a).dot(d) / square } else { 0.0 }
  (a + d.scale(fmax(0.0, fmin(1.0, t))) - p).len()
}
