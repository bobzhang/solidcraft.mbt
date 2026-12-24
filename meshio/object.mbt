///|
/// A colour: red, green and blue, 0 to 1.
pub type Color = (Float, Float, Float)

///|
/// A named triangle mesh (millimetres, counter-clockwise seen from outside).
#derive(Eq, Debug)
pub(all) struct MeshObject {
  name : String
  positions : Array[@values.Vec3]
  triangles : Array[@mesh.Triangle]
  /// Optional shading normals at triangle corners; independent of welded
  /// geometry.
  corner_normals : Array[(@values.Vec3, @values.Vec3, @values.Vec3)]
  color : Color?
  /// 0 = opaque, 1 = invisible (written as the colour's alpha).
  transparency : Float
  /// Colours of their own for some triangles (faces with appearances): colour
  /// and transparency; `tri_looks` gives each triangle's entry + 1 (0: the
  /// object's own), and is empty when no triangle has one.
  looks : Array[(Color, Float)]
  tri_looks : Array[UInt32]
  /// The B-rep face each triangle lies on, or empty for no face tags.
  tri_faces : Array[UInt32]
  /// Number of B-rep faces.
  faces : UInt32
  /// Vertex index pairs the reader marked as fan diagonals: sides its polygon
  /// fan split added inside a face (an OBJ's `f` with more than three corners).
  /// The viewport keeps them out of the drawn edges.
  fan_diagonals : Array[(UInt32, UInt32)]
}

///|
/// An object of the given parts, each empty (opaque, uncoloured) where left out.
pub fn MeshObject::new(
  name~ : String = "",
  positions~ : Array[@values.Vec3] = [],
  triangles~ : Array[@mesh.Triangle] = [],
  corner_normals~ : Array[(@values.Vec3, @values.Vec3, @values.Vec3)] = [],
  color? : Color,
  transparency~ : Float = 0.0,
  looks~ : Array[(Color, Float)] = [],
  tri_looks~ : Array[UInt32] = [],
  tri_faces~ : Array[UInt32] = [],
  faces~ : UInt32 = 0,
  fan_diagonals~ : Array[(UInt32, UInt32)] = [],
) -> MeshObject {
  {
    name,
    positions,
    triangles,
    corner_normals,
    color,
    transparency,
    looks,
    tri_looks,
    tri_faces,
    faces,
    fan_diagonals,
  }
}

///|
pub impl Default for MeshObject with fn default() {
  MeshObject::new()
}
