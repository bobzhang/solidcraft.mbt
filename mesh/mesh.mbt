///|
/// A triangle as vertex indices.
pub type Triangle = (UInt32, UInt32, UInt32)

///|
/// Counts accepted by a consumer of display buffers and their face labels.
#derive(Eq, Debug)
pub(all) struct MeshBufferLimits {
  /// Maximum vertex positions and normals.
  positions : Int32
  /// Maximum indexed triangles.
  triangles : Int32
  /// Maximum edge polylines.
  edges : Int32
  /// Maximum total points across all edge polylines.
  stations : Int32
  /// Exclusive upper bound on face labels.
  faces : Int32
  /// An explicit label for unowned whole-surface display, allowed by the
  /// consumer's authoritative source rather than inferred from the buffers.
  unowned_face : UInt32?
}

///|
/// An indexed triangle mesh with per-vertex normals, a face id per triangle
/// (the B-rep face it came from) and edge polylines (B-rep edges for display
/// and picking, or mesh outlines).
#derive(Eq, Debug)
pub(all) struct Mesh {
  /// Vertex positions.
  positions : Array[@values.Vec3]
  /// Vertex normals, one per position.
  normals : Array[@values.Vec3]
  /// Triangles as vertex index triples (counter-clockwise seen from outside).
  mut triangles : Array[Triangle]
  /// B-rep face index per triangle.
  mut tri_face : Array[UInt32]
  /// Edge polylines; mesh outlines have `display_only_edges` set.
  edges : Array[Array[@values.Vec3]]
  /// These polylines belong to a triangle mesh, not selectable B-rep edges.
  /// Never saved.
  mut display_only_edges : Bool
  /// Per edge: a seam between two pieces of the same smooth surface (not drawn).
  seams : Array[Bool]
  /// Display-only tangent joins. Edge identities, picking and face groups stay
  /// intact. Never saved.
  smooth_edges : Array[Bool]
  /// Display-protected boundaries: certified current creases or authored
  /// splits. Overrides coarse seam fits; not a geometric or topological
  /// authority. Never saved.
  sharp_edges : Array[Bool]
  /// Per edge: the B-rep faces it bounds (one or two).
  edge_faces : Array[Array[UInt32]]
}

///|
/// A mesh of the given lists, each empty where left out.
pub fn Mesh::new(
  positions~ : Array[@values.Vec3] = [],
  normals~ : Array[@values.Vec3] = [],
  triangles~ : Array[Triangle] = [],
  tri_face~ : Array[UInt32] = [],
  edges~ : Array[Array[@values.Vec3]] = [],
  display_only_edges~ : Bool = false,
  seams~ : Array[Bool] = [],
  smooth_edges~ : Array[Bool] = [],
  sharp_edges~ : Array[Bool] = [],
  edge_faces~ : Array[Array[UInt32]] = [],
) -> Mesh {
  {
    positions,
    normals,
    triangles,
    tri_face,
    edges,
    display_only_edges,
    seams,
    smooth_edges,
    sharp_edges,
    edge_faces,
  }
}

///|
pub impl Default for Mesh with fn default() {
  Mesh::new()
}

///|
/// Whether every triangle has one normal at its three corners (a mesh of flat
/// facets, such as an imported STL), so its simplified levels are lit flat too.
/// Normals are compared as the renderer does: in single precision, with `-0`
/// and `0` the same.
pub fn Mesh::is_flat_lit(self : Mesh) -> Bool {
  let single = (x : Double) => {
    (Float::from_double(x) + 0.0).reinterpret_as_uint()
  }
  let normal = (i : UInt32) => {
    item(self.normals, i).map(n => (single(n.x), single(n.y), single(n.z)))
  }
  self.triangles.all(t => {
    normal(t.0) == normal(t.1) && normal(t.1) == normal(t.2)
  })
}

///|
/// Validate only buffer sizes, finite coordinates, indices and metadata shape.
/// This performs no geometric measurement or construction.
pub fn Mesh::buffers_within(self : Mesh, limits : MeshBufferLimits) -> Bool {
  let vertices = self.positions.length()
  let edges = self.edges.length()
  let valid_face = (face : UInt32) => {
    face.to_int64() < limits.faces.to_int64() ||
    limits.unowned_face == Some(face)
  }
  let valid_vertex = (i : UInt32) => i < vertices.reinterpret_as_uint()
  let finite = (p : @values.Vec3) => p.is_finite()
  let stations_fit = () => {
    let mut sum = 0L
    self.edges.all(edge => {
      sum += edge.length().to_int64()
      sum <= limits.stations.to_int64()
    })
  }
  vertices <= limits.positions &&
  self.normals.length() == vertices &&
  self.triangles.length() <= limits.triangles &&
  self.tri_face.length() == self.triangles.length() &&
  edges <= limits.edges &&
  self.seams.length() <= edges &&
  self.smooth_edges.length() <= edges &&
  self.sharp_edges.length() <= edges &&
  self.edge_faces.length() <= edges &&
  stations_fit() &&
  self.positions.all(finite) &&
  self.normals.all(finite) &&
  self.triangles.all(t => {
    valid_vertex(t.0) && valid_vertex(t.1) && valid_vertex(t.2)
  }) &&
  self.tri_face.all(valid_face) &&
  self.edges.all(edge => edge.all(finite)) &&
  self.edge_faces.all(faces => faces.length() <= 2 && faces.all(valid_face))
}

///|
/// Indexed corners in drawing order.
pub fn Mesh::triangle_indices(self : Mesh) -> ArrayView[Triangle] {
  self.triangles
}

///|
/// Append one display triangle together with its source face label.
pub fn Mesh::push_triangle(
  self : Mesh,
  corners : Triangle,
  face : UInt32,
) -> Unit {
  self.triangles.push(corners)
  self.tri_face.push(face)
}

///|
/// Keep and relabel triangles by source face: `map` gives a face's new label,
/// or `None` to drop its triangles. If `map` raises, both buffers stay intact.
pub fn Mesh::remap_faces(
  self : Mesh,
  map : (UInt32) -> UInt32? raise?,
) -> Unit raise? {
  let triangles = []
  let faces = []
  let n = self.triangles.length().min(self.tri_face.length())
  for i in 0..<n {
    if map(self.tri_face[i]) is Some(face) {
      triangles.push(self.triangles[i])
      faces.push(face)
    }
  }
  self.triangles = triangles
  self.tri_face = faces
}

///|
/// The number of triangles stored in the mesh.
pub fn Mesh::triangle_count(self : Mesh) -> Int32 {
  self.triangles.length()
}

///|
/// Visibility in shaded edge presentation, independent of selection/topology.
pub fn Mesh::shaded_edge_visible(self : Mesh, index : Int32) -> Bool {
  self.edge_visible(index) && !self.smooth_edges.get(index).unwrap_or(false)
}

///|
/// Visibility in wireframe, including triangle-mesh outlines without B-rep
/// identities.
pub fn Mesh::edge_visible(self : Mesh, index : Int32) -> Bool {
  !self.seams.get(index).unwrap_or(false) ||
  self.sharp_edges.get(index).unwrap_or(false)
}

///|
/// Whether edge `index` can be picked: a visible B-rep edge, not a mesh outline.
pub fn Mesh::edge_pickable(self : Mesh, index : Int32) -> Bool {
  !self.display_only_edges && self.edge_visible(index)
}

///|
/// Edges bounding face `f`.
pub fn Mesh::face_edges(self : Mesh, f : UInt32) -> Array[Int32] {
  let out = []
  for i, faces in self.edge_faces {
    if faces.contains(f) {
      out.push(i)
    }
  }
  out
}

///|
/// The corners of triangle `t`, `None` where an index is out of range.
pub fn Mesh::tri(
  self : Mesh,
  t : Triangle,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  match
    (
      item(self.positions, t.0),
      item(self.positions, t.1),
      item(self.positions, t.2),
    ) {
    (Some(a), Some(b), Some(c)) => Some((a, b, c))
    _ => None
  }
}

///|
/// Each side of the triangles once, by its two corners: a side two triangles
/// share is one entry, though a display mesh may give every triangle corners of
/// its own, and a side of no length is left out. Triangles with an index out of
/// range are skipped.
pub fn Mesh::triangle_sides(self : Mesh) -> Array[(@values.Vec3, @values.Vec3)] {
  let seen = Map([])
  let out = []
  for t in self.triangles {
    guard self.tri(t) is Some((a, b, c)) else { continue }
    for side in [(a, b), (b, c), (c, a)] {
      let kp = bits_unsigned_zero(side.0)
      let kq = bits_unsigned_zero(side.1)
      if kp != kq {
        let key = if kp < kq { (kp, kq) } else { (kq, kp) }
        if !seen.contains(key) {
          seen[key] = ()
          out.push(side)
        }
      }
    }
  }
  out
}

///|
/// About how many bytes this mesh holds, for a cache with a byte budget: every
/// list by its length times the packed size of an item (24 for a vector and for
/// a list's header, 12 for a triangle, 4 for an index, 1 for a flag), each
/// edge's polyline and face list too. The original counts the capacity its
/// allocator gave; a MoonBit list's real footprint depends on the backend, and
/// this figure is the same on all of them.
pub fn Mesh::heap_bytes(self : Mesh) -> Int64 {
  fn size(count : Int32, item : Int64) -> Int64 {
    count.to_int64() * item
  }

  let mut n = size(self.positions.length(), 24L) +
    size(self.normals.length(), 24L) +
    size(self.triangles.length(), 12L) +
    size(self.tri_face.length(), 4L) +
    size(self.edges.length(), 24L) +
    size(self.seams.length(), 1L) +
    size(self.smooth_edges.length(), 1L) +
    size(self.sharp_edges.length(), 1L) +
    size(self.edge_faces.length(), 24L)
  for edge in self.edges {
    n += size(edge.length(), 24L)
  }
  for faces in self.edge_faces {
    n += size(faces.length(), 4L)
  }
  n
}

///|
/// How many B-rep faces have triangles: fewer than the body's faces when one
/// could not be meshed.
pub fn Mesh::faces_with_triangles(self : Mesh) -> Int32 {
  let seen = Map([])
  for f in self.tri_face {
    seen[f] = ()
  }
  seen.length()
}

///|
fn triangle_json(t : Triangle) -> Json {
  [t.0, t.1, t.2]
}

///|
/// As saved: the display-only lists (`display_only_edges`, `smooth_edges`,
/// `sharp_edges`) are left out.
pub impl ToJson for Mesh with fn to_json(self) {
  {
    "positions": self.positions,
    "normals": self.normals,
    "triangles": Json::array(self.triangles.map(triangle_json)),
    "tri_face": self.tri_face,
    "edges": self.edges,
    "seams": self.seams,
    "edge_faces": self.edge_faces,
  }
}

///|
/// `seams` and `edge_faces` may be missing; the display-only lists are empty.
pub impl @json.FromJson for Mesh with fn from_json(json, path) {
  guard json is Object(fields) else {
    raise @json.JsonDecodeError((path, "expected a mesh object"))
  }
  fn required(name : String) -> Json raise @json.JsonDecodeError {
    match fields.get(name) {
      Some(v) => v
      None => raise @json.JsonDecodeError((path, "missing field `\{name}`"))
    }
  }

  let triangles : Array[Array[UInt32]] = @json.FromJson::from_json(
    required("triangles"),
    path.add_key("triangles"),
  )
  Mesh::new(
    positions=@json.FromJson::from_json(
      required("positions"),
      path.add_key("positions"),
    ),
    normals=@json.FromJson::from_json(
      required("normals"),
      path.add_key("normals"),
    ),
    triangles=triangles.map(t => {
      guard t is [a, b, c] else {
        raise @json.JsonDecodeError(
          (path.add_key("triangles"), "expected three vertex indices"),
        )
      }
      (a, b, c)
    }),
    tri_face=@json.FromJson::from_json(
      required("tri_face"),
      path.add_key("tri_face"),
    ),
    edges=@json.FromJson::from_json(required("edges"), path.add_key("edges")),
    seams=match fields.get("seams") {
      Some(v) => @json.FromJson::from_json(v, path.add_key("seams"))
      None => []
    },
    edge_faces=match fields.get("edge_faces") {
      Some(v) => @json.FromJson::from_json(v, path.add_key("edge_faces"))
      None => []
    },
  )
}
