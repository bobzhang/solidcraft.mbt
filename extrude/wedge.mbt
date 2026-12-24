// A wedge, of exact planes. Ported from `create_wedge` and `planar_polyhedron` of
// solidcore/crates/solidcore-kernel/src/primitive/api_primitives.rs and `wedge` of
// crates/kernel-solidcore/src/build.rs.

///|
const OP_WEDGE : String = "primitive::api_primitives::create_wedge"

///|
/// The wedge of the box `size` from `corner`: its face at the far `y` spans `x` in `top_x` and
/// `z` in `top_z`, each low and high measured from `corner`. A span past the box flares that face
/// outward, and one without length makes it an edge.
pub fn wedge(
  corner : Vec3,
  size : Vec3,
  top_x : (Double, Double),
  top_z : (Double, Double),
) -> @brep.Brep raise ExtrudeError {
  let finite = (v : Double) => !(v.is_nan() || v.is_inf())
  if !(finite(corner.x) && finite(corner.y) && finite(corner.z)) {
    raise Invalid("argument out of range")
  }
  let positive = (v : Double) => finite(v) && v > 0.0
  let ordered = (s : (Double, Double)) => {
    finite(s.0) && finite(s.1) && s.0 <= s.1
  }
  if !(positive(size.x) &&
    positive(size.y) &&
    positive(size.z) &&
    ordered(top_x) &&
    ordered(top_z)) {
    raise Invalid("\{OP_WEDGE}: non-positive size or unordered top span")
  }
  if top_x.0 == top_x.1 && top_z.0 == top_z.1 {
    raise Invalid("\{OP_WEDGE}: both top spans collapsed: an apex, not a wedge")
  }
  let at = (x : Double, y : Double, z : Double) => {
    corner + @values.vec3(x, y, z)
  }
  // The base at y = 0 (dx by dz), then the top at y = dy, over its spans.
  let corners = [
    at(0.0, 0.0, 0.0),
    at(size.x, 0.0, 0.0),
    at(size.x, 0.0, size.z),
    at(0.0, 0.0, size.z),
    at(top_x.0, size.y, top_z.0),
    at(top_x.1, size.y, top_z.0),
    at(top_x.1, size.y, top_z.1),
    at(top_x.0, size.y, top_z.1),
  ]
  // The six faces. The original lists each clockwise seen from outside and turns the body round
  // once it is closed; here they are turned as they are laid out.
  let faces = []
  for
    indices in [
      [0, 3, 2, 1],
      [4, 5, 6, 7],
      [0, 1, 5, 4],
      [2, 3, 7, 6],
      [0, 4, 7, 3],
      [1, 2, 6, 5],
    ] {
    let polygon : Array[Vec3] = []
    for i in indices {
      guard corners.get(i) is Some(p) else { continue }
      if polygon.last() != Some(p) {
        polygon.push(p)
      }
    }
    while polygon.length() > 1 && polygon.get(0) == polygon.last() {
      ignore(polygon.pop())
    }
    if polygon.length() >= 3 {
      faces.push(polygon.rev())
    }
  }
  polyhedron(faces)
}

///|
/// The closed solid of flat faces, each the polygon of its corners in order, counter-clockwise
/// seen from outside.
pub fn polyhedron(faces : Array[Array[Vec3]]) -> @brep.Brep raise ExtrudeError {
  let work = Work::new()
  for k, polygon in faces {
    let row : Array[EdgeCurve] = []
    for i, start in polygon {
      guard polygon.get((i + 1) % polygon.length()) is Some(end) &&
        LineCurve::segment(start, end) is Some(line) else {
        raise Failed("wedge: a side is too short to be an edge")
      }
      row.push(Straight(line))
    }
    guard cap_plane([row]) is Some(flat) else {
      raise Failed("wedge: a face has no plane")
    }
    let surface : FaceSurface = Flat(flat)
    work.add_face(
      Side(loop_=0, segments=[k]),
      surface,
      true,
      [row.map(c => (c, true, surface.drop_curve(c)))],
      true,
    )
  }
  work.glue_vertices()
  guard work.glue_edges() is Some(start) &&
    work.edges.all(e => !e.alive || e.uses.length() == 2) else {
    raise Failed("wedge: the faces do not close")
  }
  guard work.record(work.face_order(start)) is Some(out) &&
    out.brep.faces.length() == faces.length() else {
    raise Failed("wedge: a face has an edge off its surface")
  }
  out.brep
}
