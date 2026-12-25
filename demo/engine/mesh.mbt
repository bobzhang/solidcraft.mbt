///|
/// How close display meshes follow the body.
let quality : @tess.Spec = Display(Normal)

///|
/// The same, as a part of the body's size, for one a hundred pixels wide or less.
let rough = 0.01

///|
/// Put the mesh of a body in the memory: the counts of its vertices, triangles and edge
/// segments; then positions, normals, each vertex's face, the triangles, the segments,
/// and each segment's edge. Its length in bytes; 0 when there is no mesh.
#export_name("mesh")
pub fn mesh(body : Int32) -> Int32 {
  put_mesh(body, _ => quality)
}

///|
/// As `mesh`, with fewer triangles.
#export_name("rough_mesh")
pub fn rough_mesh(body : Int32) -> Int32 {
  put_mesh(body, brep => {
    let size = @tess.body_size(brep)
    Tolerance({
      chord: if size > 1.0 {
        size * rough
      } else {
        rough
      },
      angle: None,
    })
  })
}

///|
/// The vertices drawn, each a position, a normal and a face by their places in the mesh, and
/// the one at each corner of the triangles: a corner of two triangles of one face with one
/// normal is one vertex.
fn drawn(mesh : @tess.BodyMesh) -> (Array[(Int32, Int32, Int32)], Array[Int32]) {
  let vertices : Array[(Int32, Int32, Int32)] = []
  let last = Array::make(mesh.positions.length(), -1)
  let corners : Array[Int32] = []
  for t, triangle in mesh.triangles {
    let face = mesh.face_of_triangle[t]
    let at = [triangle.0, triangle.1, triangle.2]
    for k in 0..<3 {
      let p = at[k]
      let n = t * 3 + k
      let known = last[p]
      if known >= 0 &&
        vertices[known].2 == face &&
        alike(mesh.normals[vertices[known].1], mesh.normals[n]) {
        corners.push(known)
      } else {
        last[p] = vertices.length()
        corners.push(vertices.length())
        vertices.push((p, n, face))
      }
    }
  }
  (vertices, corners)
}

///|
fn put_mesh(body : Int32, quality : (@brep.Brep) -> @tess.Spec) -> Int32 {
  guard session.val is Some(s) &&
    s.shown.get(body) is Some(b) &&
    b.brep is Some(brep) else {
    return 0
  }
  let mesh = @tess.tessellate(brep, quality(brep)) catch { _ => return 0 }
  let (vertices, corners) = drawn(mesh)
  let mut segments = 0
  for line in mesh.edges {
    segments += Int32::max(line.length() - 1, 0)
  }
  let size = 12 + vertices.length() * 28 + corners.length() * 4 + segments * 28
  guard reserve(size) else { return 0 }
  let out = Writer::{ at: 0, }
  out.int(vertices.length())
  out.int(corners.length() / 3)
  out.int(segments)
  let point = (p : @values.Vec3) => {
    out.float(p.x)
    out.float(p.y)
    out.float(p.z)
  }
  for v in vertices {
    point(mesh.positions[v.0])
  }
  for v in vertices {
    point(mesh.normals[v.1])
  }
  for v in vertices {
    out.int(v.2)
  }
  for c in corners {
    out.int(c)
  }
  for line in mesh.edges {
    for i in 1..<line.length() {
      point(line[i - 1])
      point(line[i])
    }
  }
  for e, line in mesh.edges {
    for _ in 1..<line.length() {
      out.int(e)
    }
  }
  size
}

///|
fn alike(a : @values.Vec3, b : @values.Vec3) -> Bool {
  a.x * b.x + a.y * b.y + a.z * b.z > 0.99999
}
