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
  let found = self.held_faces(f, fields, plane)
  let n = plane.normal()
  let here = (face : @brep.Face) => {
    flat_face(face.surface) is Some((at, normal)) &&
    normal.cross(n).len() <= 1.0e-9 &&
    (at - plane.origin).dot(n).abs() <= OUTLINE_FIT
  }
  if found.is_empty() {
    return false
  }
  !found.any(hit => {
    here(hit.face) &&
    // It faces the way it did, as far as the pick tells.
    !((vector_in(fields, "at") is at && enters(hit.brep, at, n)) catch {
      _ => false
    })
  })
}

///|
/// What the anchor of a plane on a face holds.
fn held_target(fields : Map[String, Json]) -> Map[String, Json]? {
  match fields.get("anchor") {
    Some(Object({ "target": Object(target), .. })) => Some(target)
    _ => None
  }
}

///|
/// Whether a face's surface looks out of its body.
fn looks_out(brep : @brep.Brep, face : @brep.Face) -> Bool? {
  let faced = BoneBody::of(brep)
  for i, there in brep.faces {
    if physical_equal(there, face) {
      return faced.forward[i]
    }
  }
  None
}

///|
/// The faces a plane was saved on. The anchor tells the whole face, where the plane may have the
/// name of the piece picked; a cap held by its curves has one of four names.
fn Run::held_faces(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  plane : @values.Plane,
) -> Array[FoundFace] {
  guard text_in(fields, "name") is Some(name) else { return [] }
  guard held_target(fields) is Some(target) else {
    return self.faces_named(f, name, None)
  }
  let kind = match target.get("certificate") {
    Some(Object(certificate)) => text_in(certificate, "kind")
    _ => None
  }
  let whole = text_in(target, "name")
  let names = match (kind, whole) {
    (Some("lineage" | "box" | "extrude_side"), Some(whole)) => [whole, name]
    (Some("extrude_cap"), Some(whole)) => {
      let maker = whole.split(":").next().map_or("", v => v.to_owned())
      [name] + ["top", "bottom", "start", "end"].map(role => "\{maker}:\{role}")
    }
    _ => [name]
  }
  let n = plane.normal()
  for name in names {
    let found = self.faces_named(f, name, text_in(target, "body"))
    if !found.is_empty() &&
      found.all(hit => {
        flat_face(hit.face.surface) is Some((_, normal)) &&
        looks_out(hit.brep, hit.face) is Some(forward) &&
        ((if forward { normal } else { -normal }) - n).len() <= 1.0e-9
      }) {
      return found
    }
  }
  self.faces_named(f, name, text_in(target, "body"))
}

///|
/// Whether the face a plane was saved on can't be found by its name, and no other lies on that
/// plane under the pick. Where it is known to be gone the plane is refused (`face_plane` of
/// `crates/doc/src/eval.rs`), but one that holds what else is known of its face.
fn Run::face_lost(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  plane : @values.Plane,
) -> Bool raise Failure {
  guard text_in(fields, "name") is Some(_) &&
    fields.get("at") is Some(Array(_)) &&
    vector_in(fields, "at") is at else {
    return false
  }
  if held_target(fields) is Some(_) &&
    !self.held_faces(f, fields, plane).is_empty() {
    return false
  }
  let fields = fields.copy()
  if fields.get("anchor") is Some(Object({ "target": Object(target), .. })) &&
    target.get("body") is Some(body) {
    fields["body"] = body
  }
  let why = try self.found_faces(f, fields) catch {
    why => why
  } noraise {
    _ => return false
  }
  for body in self.bodies {
    guard EdgeTable::of(body.shape, makers=self.makers()) is Some({ brep, .. }) &&
      (Some(self.seen_from(f, body)) catch { _ => None }) is Some(by) &&
      by.inverse() is Some(back) else {
      continue
    }
    let (q, o) = (back.point(at), back.point(plane.origin))
    let n = back.vector(plane.normal())
    if (q - o).dot(n).abs() <= OUTLINE_FIT &&
      brep.faces.any(face => {
        flat_face(face.surface) is Some((p, m)) &&
        m.cross(n).len() <= 1.0e-9 &&
        (p - o).dot(n).abs() <= OUTLINE_FIT
      }) &&
      enters(brep, q, -n) {
      return false
    }
  }
  if fields.get("anchor") is (None | Some(Null)) {
    // A sheet's own name for a face, which the steps to format 62 could not tell the face of.
    if text_in(fields, "name") is Some(name) && name.has_prefix("sheet:") {
      raise Invalid(
        "lost face attachment: the sheet face `\{name}` no longer exists; reattach the sketch to a face",
      )
    }
    if why is Invalid(_) {
      raise why
    }
  }
  true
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
        // a whole circle is the same one wherever it starts
        if edge.vertices.0 != edge.vertices.1 {
          self.say_of_ends(edge)
        }
        Some([edge])
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// What the outline a link holds is beside what it was taken from, as that is now.
priv enum Outline {
  AsSaved
  Changed
  /// It can't be compared here.
  Untold
}

///|
/// The outline a link of a sketch holds of a body, a face or an edge, beside what that is now.
/// Other links aren't looked at.
fn Run::outline_now(
  self : Run,
  f : Feature,
  solved : Solved,
  link : Map[String, Json],
) -> Outline {
  guard text_in(link, "id") is Some(id) &&
    !is_on(link, "lost") &&
    !is_on(link, "frozen") &&
    link.get("source") is Some(Object(source)) else {
    return AsSaved
  }
  match text_in(source, "type") {
    Some("body" | "face" | "edge") => ()
    Some("sketch_curve" | "sketch_point") =>
      return self.drawn_now(solved, link, source, id)
    Some("vertex") => return self.corner_now(solved, link, source, id)
    _ => return AsSaved
  }
  if solved.sketch.wires.any(w => w.link == Some(id)) {
    return Untold
  }
  let traces = match text_in(link, "kind") {
    Some("intersect") => {
      guard self.cut_now(f, link, solved.plane) is Some((pieces, spots)) else {
        return Untold
      }
      if text_in(source, "type") is Some("edge") {
        let own = solved.sketch.points.filter(p => p.link == Some(id))
        return if own.length() == spots.length() &&
          own.all(p => spots.any(q => (p.pos - q).len() <= OUTLINE_FIT)) {
          AsSaved
        } else {
          Changed
        }
      }
      pieces.map(p => p.1.points())
    }
    Some("project" | "include") => {
      let named = link.copy()
      named["kind"] = "project"
      guard self.followed(f, named) is Some([_, ..] as edges) else {
        return Untold
      }
      edge_traces(edges, solved.plane)
    }
    _ => return AsSaved
  }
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
    return AsSaved
  }
  // Every edge has its curve, and every curve its edge.
  if traces.all(t => {
      [0, 8, 16, 24, 32].all(k => lines.any(line => on_trace(t[k], line)))
    }) &&
    lines.all(line => {
      [0, 32, 64, 96, 128].all(k => traces.any(t => on_trace(line[k], t)))
    }) {
    AsSaved
  } else {
    Changed
  }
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
