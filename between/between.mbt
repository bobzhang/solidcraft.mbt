// What Measure says of one face or edge, and of two. Which numbers, and between which points
// round items are measured, follow crates/engine/src/cmd/measure_sel.rs and measure_shape.rs.

///|
/// One face or edge. A number it doesn't have is None.
pub(all) struct Measured {
  /// Such as "Circle" or "Cylinder".
  kind : String
  /// Of an edge.
  length : Double?
  /// Of a face.
  area : Double?
  radius : Double?
  /// The other radius of a torus: of the ring through the middle of its tube.
  ring_radius : Double?
  /// How far round an arc goes, in degrees.
  sweep : Double?
  /// The middle of a circle, an arc or a ball, or a point of an axis.
  centre : @values.Vec3?
  /// Out of the body, of a flat face; along, of a straight edge; or the axis of a round item.
  direction : @values.Vec3?
}

///|
/// Two faces or edges.
pub(all) struct Between {
  distance : Double
  /// The nearest points.
  from : @values.Vec3
  to : @values.Vec3
  /// Whether the distance is exact, not from a mesh.
  exact : Bool
  /// In degrees: between the outward normals of two flat faces, else the smaller angle.
  angle : Double?
  /// From centre to centre, axis to axis, or either to a flat face or a straight edge.
  centres : (Double, @values.Vec3, @values.Vec3)?
}

///|
/// How near its display mesh a curved item is followed, as a part of the body's size.
const CHORD : Double = 1.0e-4

///|
priv struct Item {
  shape : Shape
  mesh : Array[Piece]
  /// The edges round a face, each with its mesh. A seam is not one.
  rims : Array[(Shape, Array[Piece])]
  chord : Double
  size : Double
}

///|
fn line_pieces(line : Array[@values.Vec3]) -> Array[Piece] {
  if line.length() == 1 {
    return [Piece::of([line[0], line[0]])]
  }
  Array::makei(line.length() - 1, i => Piece::of([line[i], line[i + 1]]))
}

///|
fn item(brep : @brep.Brep, pick : Pick) -> Item raise MeasureError {
  let size = @tess.body_size(brep)
  let chord = most(size * CHORD, 1.0e-9)
  let found = match pick {
    Edge(i) => {
      guard brep.edges.get(i) is Some(_) else {
        raise MeasureError("the edge is not there any more")
      }
      let line = @tess.edge_curve_points(brep, i, { chord, angle: None, }, size) catch {
        e => raise MeasureError(e.message())
      }
      {
        shape: edge_shape(brep, i, line),
        mesh: line_pieces(line),
        rims: [],
        chord,
        size,
      }
    }
    Face(i) => {
      guard brep.faces.get(i) is Some(_) else {
        raise MeasureError("the face is not there any more")
      }
      face_item(brep, display(brep, chord), i, chord, size)
    }
  }
  guard !found.mesh.is_empty() else {
    raise MeasureError("it has no mesh to measure from")
  }
  found
}

///|
fn display(
  brep : @brep.Brep,
  chord : Double,
) -> @tess.BodyMesh raise MeasureError {
  @tess.tessellate(brep, Tolerance({ chord, angle: None, })) catch {
    e => raise MeasureError(e.message())
  }
}

///|
fn triangle(mesh : @tess.BodyMesh, t : Int32) -> Piece {
  let corners = mesh.triangles[t]
  Piece::of([
    mesh.positions[corners.0],
    mesh.positions[corners.1],
    mesh.positions[corners.2],
  ])
}

///|
fn face_item(
  brep : @brep.Brep,
  mesh : @tess.BodyMesh,
  i : Int32,
  chord : Double,
  size : Double,
) -> Item {
  let own = []
  for t, face in mesh.face_of_triangle {
    if face == i {
      own.push(triangle(mesh, t))
    }
  }
  let rims = []
  for e, edge in brep.edges {
    let sides = edge.uses.filter(used => used.face == i).length()
    if sides == 1 {
      rims.push(
        (edge_shape(brep, e, mesh.edges[e]), line_pieces(mesh.edges[e])),
      )
    }
  }
  { shape: face_shape(brep.faces[i].surface), mesh: own, rims, chord, size, }
}

///|
fn off(p : @values.Vec3, mesh : Array[Piece]) -> Double {
  meshes([Piece::of([p, p])], mesh).d.sqrt()
}

///|
/// The exact shapes the point `p` of the item's mesh may be on: the edges it is on, and the
/// surface.
fn Item::shapes_at(self : Item, p : @values.Vec3) -> Array[(Shape, Bool)] {
  let out = []
  for rim in self.rims {
    if off(p, rim.1) <= 1.0e-9 * self.size {
      out.push((rim.0, false))
    }
  }
  out.push((self.shape, !self.rims.is_empty()))
  out
}

///|
/// Whether a point of a face's surface is in the face: nearest to it is not its rim. Where it
/// is, the rim itself was looked at.
fn Item::has(self : Item, p : @values.Vec3) -> Bool {
  let near = meshes([Piece::of([p, p])], self.mesh)
  if near.d.sqrt() > 4.0 * self.chord {
    return false
  }
  self.rims.iter().all(rim => off(near.q, rim.1) > 1.0e-9 * self.size)
}

///|
/// The nearest points of two items near these of their meshes, and whether they are exact.
fn settled(a : Item, b : Item, near : Pair) -> (Pair, Bool) {
  let straight = (it : Item) => {
    it.shape.is_straight() && it.rims.iter().all(rim => rim.0.is_straight())
  }
  if straight(a) && straight(b) {
    return (near, true)
  }
  let slack = 2.0 * (a.chord + b.chord)
  let mut found : Pair? = None
  let mut free = false
  for x in a.shapes_at(near.p) {
    for y in b.shapes_at(near.q) {
      if x.0 is Free || y.0 is Free {
        free = true
        continue
      }
      guard settle(x.0, y.0, near, most(a.size, b.size)) is Some(pair) else {
        // The middle of a circle, say: as far from all of it.
        continue
      }
      if (x.1 && !a.has(pair.p)) || (y.1 && !b.has(pair.q)) {
        continue
      }
      if found is Some(old) && old.d <= pair.d {
        continue
      }
      found = Some(pair)
    }
  }
  if found is Some(pair) && (pair.d.sqrt() - near.d.sqrt()).abs() <= slack {
    (pair, !free)
  } else {
    (near, false)
  }
}

///|
/// Measure two items, of one body or of two.
pub fn between(
  one : (@brep.Brep, Pick),
  other : (@brep.Brep, Pick),
) -> Between raise MeasureError {
  let a = item(one.0, one.1)
  let b = item(other.0, other.1)
  let (best, exact) = settled(a, b, meshes(a.mesh, b.mesh))
  let (da, db) = (way(one.0, one.1, a.shape), way(other.0, other.1, b.shape))
  {
    distance: best.d.sqrt(),
    from: best.p,
    to: best.q,
    exact,
    angle: match (da, db) {
      (Some((u, flat)), Some((v, other_flat))) => {
        let c = dot(u, v)
        let c = if flat && other_flat { c } else { c.abs() }
        let to_normal = @det.acos(most(least(c, 1.0), -1.0)) * 180.0 / PI
        Some(if flat == other_flat { to_normal } else { 90.0 - to_normal })
      }
      _ => None
    },
    centres: centres(a.shape, b.shape),
  }
}

///|
/// The direction of a straight edge, or the outward normal of a flat face and `true`.
fn way(brep : @brep.Brep, pick : Pick, shape : Shape) -> (@values.Vec3, Bool)? {
  match (pick, shape) {
    (Face(i), Flat(normal~, ..)) =>
      Some((if outward(brep, i) { normal } else { -normal }, true))
    (_, Straight(start~, end~)) => Some((unit(end - start), false))
    _ => None
  }
}

///|
fn outward(brep : @brep.Brep, face : Int32) -> Bool {
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for used in faces {
        if used.face == face {
          return used.forward
        }
      }
    }
  }
  true
}

///|
fn parallel(a : @values.Vec3, b : @values.Vec3) -> Bool {
  length(cross(a, b)) < 1.0e-6
}

///|
/// The points two lines come nearest at.
fn lines(
  p : @values.Vec3,
  u : @values.Vec3,
  q : @values.Vec3,
  v : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  let w = p - q
  let c = dot(u, v)
  if parallel(u, v) {
    return (p, q + v.scale(dot(w, v)))
  }
  let den = 1.0 - c * c
  let (uw, vw) = (dot(u, w), dot(v, w))
  (p + u.scale((c * vw - uw) / den), q + v.scale((vw - c * uw) / den))
}

///|
fn centres(a : Shape, b : Shape) -> (Double, @values.Vec3, @values.Vec3)? {
  let apart = (p, q) => Some((length(q - p), p, q))
  match (a, b) {
    (
      Arc(centre=p, ..)
      | Ball(centre=p, ..),
      Arc(centre=q, ..)
      | Ball(centre=q, ..),
    ) => apart(p, q)
    (Arc(centre=p, ..) | Ball(centre=p, ..), Round(base~, axis~, ..)) =>
      apart(p, base + axis.scale(dot(p - base, axis)))
    (Round(base~, axis~, ..), Round(base=q, axis=v, ..)) => {
      let (p, q) = lines(base, axis, q, v)
      apart(p, q)
    }
    (Arc(centre=p, ..) | Ball(centre=p, ..), Flat(point~, normal~)) =>
      apart(p, p - normal.scale(dot(p - point, normal)))
    (Round(base~, axis~, ..), Flat(point~, normal~)) =>
      if dot(axis, normal).abs() < 1.0e-6 {
        apart(base, base - normal.scale(dot(base - point, normal)))
      } else {
        None
      }
    (Arc(centre=p, ..) | Ball(centre=p, ..), Straight(..)) =>
      if b.nearest(p) is Some(q) {
        apart(p, q)
      } else {
        None
      }
    (Round(base~, axis~, ..), Straight(start~, end~)) => {
      let (p, q) = lines(base, axis, start, unit(end - start))
      apart(p, q)
    }
    (_, Arc(..) | Ball(..) | Round(..)) if !(a
      is (Arc(..) | Ball(..) | Round(..))) =>
      match centres(b, a) {
        Some((d, p, q)) => Some((d, q, p))
        None => None
      }
    (Round(..), Arc(..) | Ball(..)) =>
      match centres(b, a) {
        Some((d, p, q)) => Some((d, q, p))
        None => None
      }
    _ => None
  }
}

///|
/// Measure one face or edge.
pub fn measure(brep : @brep.Brep, pick : Pick) -> Measured raise MeasureError {
  let none = {
    kind: "Curve",
    length: None,
    area: None,
    radius: None,
    ring_radius: None,
    sweep: None,
    centre: None,
    direction: None,
  }
  match pick {
    Edge(i) => {
      guard brep.edges.get(i) is Some(_) else {
        raise MeasureError("the edge is not there any more")
      }
      let size = @tess.body_size(brep)
      let follow = chord => {
        @tess.edge_curve_points(brep, i, { chord, angle: None, }, size) catch {
          e => raise MeasureError(e.message())
        }
      }
      let shape = edge_shape(brep, i, follow(size * CHORD))
      match shape {
        Straight(start~, end~) =>
          {
            ..none,
            kind: "Line",
            length: Some(length(end - start)),
            direction: Some(unit(end - start)),
          }
        Arc(centre~, x~, y~, radius~, turn~, ..) => {
          let whole = turn.abs() >= 2.0 * PI - 1.0e-9
          {
            ..none,
            kind: if whole {
              "Circle"
            } else {
              "Arc"
            },
            length: Some(radius * turn.abs()),
            radius: Some(radius),
            sweep: if whole {
              None
            } else {
              Some(turn.abs() * 180.0 / PI)
            },
            centre: Some(centre),
            direction: Some(unit(cross(x, y))),
          }
        }
        _ => {
          let line = follow(size * 1.0e-7)
          let mut sum = 0.0
          for i in 1..<line.length() {
            sum += length(line[i] - line[i - 1])
          }
          { ..none, length: Some(sum), }
        }
      }
    }
    Face(i) => {
      guard brep.faces.get(i) is Some(face) else {
        raise MeasureError("the face is not there any more")
      }
      let area = Some(@tess.face_area(brep, i)) catch { _ => None }
      let none = { ..none, kind: "Free-form", area, }
      match face_shape(face.surface) {
        Flat(normal~, ..) =>
          {
            ..none,
            kind: "Flat",
            direction: Some(if outward(brep, i) { normal } else { -normal }),
          }
        Round(base~, axis~, radius~) =>
          {
            ..none,
            kind: "Cylinder",
            radius: Some(radius),
            centre: Some(level(brep, i, base, axis)),
            direction: Some(axis),
          }
        Tapered(base~, axis~, ..) =>
          {
            ..none,
            kind: "Cone",
            centre: Some(level(brep, i, base, axis)),
            direction: Some(axis),
          }
        Ball(centre~, radius~) =>
          {
            ..none,
            kind: "Sphere",
            radius: Some(radius),
            centre: Some(centre),
          }
        Ring(centre~, axis~, major~, minor~) =>
          {
            ..none,
            kind: "Torus",
            radius: Some(minor),
            ring_radius: Some(major),
            centre: Some(centre),
            direction: Some(axis),
          }
        _ => none
      }
    }
  }
}

///|
/// The point of the axis level with the middle of the face.
fn level(
  brep : @brep.Brep,
  face : Int32,
  base : @values.Vec3,
  axis : @values.Vec3,
) -> @values.Vec3 {
  let mut lo = 1.0 / 0.0
  let mut hi = -1.0 / 0.0
  for edge in brep.edges {
    if edge.uses.iter().any(used => used.face == face) {
      for v in [edge.vertices.0, edge.vertices.1] {
        let h = dot(brep.vertices[v].point - base, axis)
        lo = least(lo, h)
        hi = most(hi, h)
      }
    }
  }
  if lo <= hi {
    base + axis.scale((lo + hi) * 0.5)
  } else {
    base
  }
}
