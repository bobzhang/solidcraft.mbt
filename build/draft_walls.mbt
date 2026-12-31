// What SolidCraft's kernel refuses of a draft that the faces package builds. Ported from
// `solidcore/crates/solidcore-kernel/src/offset/draft/definition.rs` (the cone that closes); the
// other two are its offset's limits, told from its results.

///|
const BESIDE_A_POLE : String = "SolidCraft may refuse this draft: it often fails beside a ball's pole or seam."

///|
/// Tilts the walls `faces` as `@faces.draft_faces` does, refusing what the original refuses. `said` gets a
/// word where the original's own result fails its check for some bodies and not for others.
fn drafted_walls(
  brep : @brep.Brep,
  faces : Array[Int32],
  neutral : @values.Plane,
  pull : @values.Vec3,
  angle : Double,
  apart : Array[Int32],
  doing : String,
  failed : (@faces.FacesError) -> Failure,
  said : Ref[String],
) -> @faces.Edited raise Failure {
  if cone_closes(brep, faces, neutral, pull, angle) {
    raise Kernel("draft: a drafted cone would close within the face")
  }
  let edges = edges_of_faces(brep)
  let walls = Array::make(brep.edges.length(), false)
  for i in faces {
    for e in edges.get(i).unwrap_or([]) {
      if e < walls.length() {
        walls[e] = true
      }
    }
  }
  if smooth_beside(brep, faces, walls) {
    raise NotCovered(
      "\{doing} a bevel or round that runs on smoothly past the edge between two drafted walls",
    )
  }
  let in_doubt = seam_near_hinge(brep, faces, walls, neutral, pull) ||
    kept_poles(brep, faces, edges).any(at => at.on_wall)
  let made = @faces.draft_faces(
    brep,
    faces,
    neutral.origin,
    neutral.normal(),
    pull,
    angle,
    apart~,
  ) catch {
    e => raise failed(e)
  }
  if in_doubt {
    if @faces.crossed_edges(made.body) is Some(_) {
      raise NotCovered("\{doing} a wall beside a ball's pole or seam")
    }
    said.val = BESIDE_A_POLE
  } else if gains_pole(brep, edges, made) {
    said.val = BESIDE_A_POLE
  }
  made
}

///|
/// Whether a ball's face has come to hold a pole that it didn't reach before, so that it has a new
/// seam: the app refuses all 24 of these recorded (designs f124228 to f124289, f454595).
fn gains_pole(
  brep : @brep.Brep,
  edges : Array[Array[Int32]],
  made : @faces.Edited,
) -> Bool {
  let now = edges_of_faces(made.body)
  for k, face in made.body.faces {
    guard face.surface is Sphere(frame~, radius~) &&
      frame.x_axis.cross(frame.y_axis).normalized() is Some(z) else {
      continue
    }
    let from = made.faces.get(k).unwrap_or([])
    for way in [1.0, -1.0] {
      let pole = frame.origin + z.scale(way * radius)
      let on = (body : @brep.Brep, e : Int32) => {
        body.edges.get(e) is Some(edge) && edge_distance(edge, pole) < 1.0e-6
      }
      if now[k].any(e => on(made.body, e)) &&
        !from.any(i => edges.get(i) is Some(l) && l.any(e => on(brep, e))) {
        return true
      }
    }
  }
  false
}

///|
/// Whether the cone a cylinder or cone becomes comes to its tip within the whole surface the face
/// is cut from (`drafted_about_plane`: its radius at a control point not positive): a hole's is as
/// long as the tool that cut it.
fn cone_closes(
  brep : @brep.Brep,
  faces : Array[Int32],
  neutral : @values.Plane,
  pull : @values.Vec3,
  angle : Double,
) -> Bool {
  guard pull.normalized() is Some(pull) &&
    neutral.normal().normalized() is Some(normal) else {
    return false
  }
  let forward = BoneBody::of(brep).forward
  for i in faces {
    guard brep.faces.get(i) is Some(face) &&
      forward.get(i) is Some(Some(forward)) &&
      face.nurbs is Some(RationalSpline(homogeneous=net, ..)) else {
      continue
    }
    // the axis along the pull, a point of it, and the radius and slope at the neutral plane
    let (o, z, at) = match analytic_of(face.surface) {
      Some(Round(o, z, r)) => (o, z, _ => (r, 0.0))
      Some(Pointed(o, z, half)) => {
        let k = @det.tan(half)
        let up = if z.dot(pull) < 0.0 { -k } else { k }
        (o, z, (p : @values.Vec3) => ((p - o).dot(z) * k, up))
      }
      _ => continue
    }
    if (z.dot(pull).abs() - 1.0).abs() > 1.0e-9 {
      continue
    }
    let along = if z.dot(pull) < 0.0 { -z } else { z }
    let centre = o +
      along.scale((neutral.origin - o).dot(normal) / along.dot(normal))
    let (r0, slope) = at(centre)
    let lean = if forward { 1.0 } else { -1.0 }
    let turned = @det.tan(@det.atan(slope) - lean * angle)
    for row in net {
      for p in row {
        let h = (h_position(p) - centre).dot(along)
        if !(r0 + h * turned > 0.0) {
          return true
        }
      }
    }
  }
  false
}

///|
/// Whether two faces that stay meet smoothly along an edge that ends between two drafted walls: the
/// kernel finds no place where the four meet.
fn smooth_beside(
  brep : @brep.Brep,
  faces : Array[Int32],
  walls : Array[Bool],
) -> Bool {
  // the walls at each vertex
  let beside : Array[Array[Int32]] = Array::makei(brep.vertices.length(), _ => {
    []
  })
  for e, wall in walls {
    if wall {
      let edge = brep.edges[e]
      for u in edge.uses {
        for v in [edge.vertices.0, edge.vertices.1] {
          if faces.contains(u.face) &&
            beside.get(v) is Some(there) &&
            !there.contains(u.face) {
            there.push(u.face)
          }
        }
      }
    }
  }
  let between = (v : Int32) => {
    beside.get(v) is Some(there) && there.length() > 1
  }
  for e, edge in brep.edges {
    if walls[e] || !(between(edge.vertices.0) || between(edge.vertices.1)) {
      continue
    }
    guard edge.uses is [a, b] &&
      a.face != b.face &&
      !faces.contains(a.face) &&
      !faces.contains(b.face) &&
      brep.faces.get(a.face) is Some(one) &&
      brep.faces.get(b.face) is Some(other) else {
      continue
    }
    // (two parts of one surface, with its seam between them, stay together)
    let same = match (analytic_of(one.surface), analytic_of(other.surface)) {
      (Some(Flat(_, _)), Some(Flat(_, _))) => true
      (Some(Round(o, z, r)), Some(Round(q, _, s))) =>
        off_line(o, z, q) < 1.0e-7 && (r - s).abs() < 1.0e-7
      (Some(Pointed(o, _, a)), Some(Pointed(q, _, b))) =>
        (o - q).len() < 1.0e-7 && (a - b).abs() < 1.0e-9
      (Some(Ball(o, r)), Some(Ball(q, s))) =>
        (o - q).len() < 1.0e-7 && (r - s).abs() < 1.0e-7
      (Some(Ring(o, _, r, t)), Some(Ring(q, _, s, u))) =>
        (o - q).len() < 1.0e-7 &&
        (r - s).abs() < 1.0e-7 &&
        (t - u).abs() < 1.0e-7
      _ => false
    }
    if !same && is_smooth_edge(brep, e) {
      return true
    }
  }
  false
}

///|
/// Whether a ball's seam runs from one point of the drafted walls' edges to another and the
/// neutral plane passes between the two, or near them: the kernel's checked result mostly fails
/// there (for rounding, it seems: which of the near ones pass follows no rule).
fn seam_near_hinge(
  brep : @brep.Brep,
  faces : Array[Int32],
  walls : Array[Bool],
  neutral : @values.Plane,
  pull : @values.Vec3,
) -> Bool {
  let on_wall = Array::make(brep.vertices.length(), false)
  for e, wall in walls {
    if wall {
      for v in [brep.edges[e].vertices.0, brep.edges[e].vertices.1] {
        if v >= 0 && v < on_wall.length() {
          on_wall[v] = true
        }
      }
    }
  }
  let normal = neutral.normal()
  let rise = normal.dot(pull)
  for e, edge in brep.edges {
    guard !walls[e] &&
      edge.uses is [a, b] &&
      !faces.contains(a.face) &&
      !faces.contains(b.face) &&
      brep.faces.get(a.face) is Some({ surface: Sphere(..), .. }) &&
      brep.faces.get(b.face) is Some({ surface: Sphere(..), .. }) &&
      on_wall.get(edge.vertices.0) is Some(true) &&
      on_wall.get(edge.vertices.1) is Some(true) &&
      brep.vertices.get(edge.vertices.0) is Some(one) &&
      brep.vertices.get(edge.vertices.1) is Some(other) else {
      continue
    }
    let one = (one.point - neutral.origin).dot(normal) / rise
    let other = (other.point - neutral.origin).dot(normal) / rise
    let near = (one - other).abs() * 0.25
    if fmin(one, other) - near < 0.0 && fmax(one, other) + near > 0.0 {
      return true
    }
  }
  false
}

///|
/// A pole of a round face beside a drafted wall, on its boundary.
priv struct KeptPole {
  /// Whether it lies on an edge of the wall.
  on_wall : Bool
}

///|
/// The poles on the edges of the spheres' faces beside the walls `faces`, those left as they are.
fn kept_poles(
  brep : @brep.Brep,
  faces : Array[Int32],
  edges : Array[Array[Int32]],
) -> Array[KeptPole] {
  let out = []
  for i, face in brep.faces {
    guard !faces.contains(i) && face.surface is Sphere(frame~, radius~) else {
      continue
    }
    let shared = edges[i].filter(e => {
      faces.any(w => edges.get(w) is Some(l) && l.contains(e))
    })
    guard !shared.is_empty() &&
      frame.x_axis.cross(frame.y_axis).normalized() is Some(z) else {
      continue
    }
    for way in [1.0, -1.0] {
      let pole = frame.origin + z.scale(way * radius)
      let near = (e : Int32) => {
        brep.edges.get(e) is Some(edge) && edge_distance(edge, pole) < 1.0e-6
      }
      if edges[i].any(near) {
        out.push({ on_wall: shared.any(near), })
      }
    }
  }
  out
}

///|
/// The edges of each face.
fn edges_of_faces(brep : @brep.Brep) -> Array[Array[Int32]] {
  brep.faces.map(face => {
    let out = []
    for l in face.loops {
      guard l is Edges(edges~) else { continue }
      for u in edges {
        if !out.contains(u.edge) {
          out.push(u.edge)
        }
      }
    }
    out
  })
}
