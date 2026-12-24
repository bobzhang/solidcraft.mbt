///|
/// A body in an OBJ export.
#derive(Eq, Debug)
pub(all) struct ObjBody {
  /// The body's name, written in the `o` line.
  name : String
  mesh : @mesh.Mesh
  /// The colour of the body, when the design gives it one. The colours of its
  /// faces and its transparency are not carried.
  color : Color?
  /// How the body's topology is checked, when known from its B-rep:
  /// `Some(true)` for a closed solid, `Some(false)` for a single-face surface.
  /// A defect that stays is reported in `ObjFiles::warnings`.
  require_closed : Bool?
}

///|
/// The files of an OBJ export: the mesh file and the material library that goes
/// with it.
#derive(Eq, Debug)
pub(all) struct ObjFiles {
  /// The mesh file.
  obj : String
  /// The material library; empty when no body has a colour.
  mtl : String
  /// The topology defects of the bodies asked to be checked, each line led by
  /// its body's name.
  warnings : Array[String]
}

///|
/// Wavefront OBJ, one object per named mesh, without materials.
pub fn obj(meshes : ArrayView[(String, @mesh.Mesh)]) -> String {
  let bodies = meshes.map(m => ObjBody::{
    name: m.0,
    mesh: m.1,
    color: None,
    require_closed: None,
  })
  obj_files(bodies, "").obj
}

///|
/// Wavefront OBJ with the colours of the bodies: the mesh file and the material
/// library that goes with it. `mtl_name` is the name the `mtllib` line writes
/// (the library's file name beside the mesh file).
///
/// Only the colour of the body travels: a face colour needs material groups
/// inside one object. Positions and normals are each written once per distinct
/// value, so a face's vertices are shared while the normals keep edges between
/// faces sharp. Names are written as they are (OBJ takes the rest of the line);
/// a body's material takes its name with the characters a material name cannot
/// hold replaced by an underscore.
pub fn obj_files(bodies : ArrayView[ObjBody], mtl_name : String) -> ObjFiles {
  let materials = material_names(bodies)
  let obj = StringBuilder()
  obj.write_string("# SolidCraft OBJ export (mm)\n")
  let mtl = StringBuilder()
  if materials.any(m => m is Some(_)) {
    obj.write_string("mtllib \{mtl_name}\n")
    mtl.write_string("# SolidCraft material library\n")
  }
  let warnings = []
  let mut vertex_base = 1
  let mut normal_base = 1
  for i, b in bodies {
    obj.write_string("o \{without_controls(b.name)}\n")
    if (materials[i], b.color) is (Some(material), Some(color)) {
      obj.write_string("usemtl \{material}\n")
      mtl.write_string("newmtl \{material}\nKd \{kd(color)}\n")
    }
    let (vertices, normals, note) = write_mesh(
      obj,
      b.mesh,
      b.require_closed,
      vertex_base,
      normal_base,
    )
    if note is Some(note) {
      warnings.push("\{b.name}: \{note}")
    }
    vertex_base += vertices
    normal_base += normals
  }
  { obj: obj.to_string(), mtl: mtl.to_string(), warnings, }
}

///|
/// Weld a mesh at `eps`, or at a smaller distance where that keeps it closed,
/// or at least manifold, or at least there.
fn weld_obj_mesh(
  mesh : @mesh.Mesh,
  source : Array[UInt32],
  eps : Double,
) -> (Welded, Double) {
  let welded = (distance : Double) => {
    weld(mesh.positions, mesh.triangles, distance, tags=source)
  }
  let counts = (m : Welded) => {
    mesh_topology_counts(m.positions, m.triangles, false, true)
  }
  let original = welded(eps)
  if mesh.triangles.is_empty() {
    return (original, eps)
  }
  let collapsed = original.triangles.is_empty()
  let (once, over, flipped, _) = counts(original)
  if !collapsed && once == 0 && over == 0 && flipped == 0 {
    return (original, eps)
  }
  let mut manifold = None
  let mut nonempty = None
  for factor in finer {
    let distance = eps * factor
    let candidate = welded(distance)
    if candidate.triangles.is_empty() {
      continue
    }
    let (c_once, c_over, c_flipped, _) = counts(candidate)
    if c_once == 0 && c_over == 0 && c_flipped == 0 {
      return (candidate, distance)
    }
    if (collapsed || over > 0 || flipped > 0) &&
      manifold is None &&
      c_over == 0 &&
      c_flipped == 0 {
      manifold = Some((candidate, distance))
    } else if collapsed && nonempty is None {
      nonempty = Some((candidate, distance))
    }
  }
  match (manifold, nonempty) {
    (Some(best), _) | (None, Some(best)) => best
    (None, None) => (original, eps)
  }
}

///|
/// Write the mesh of a body, welded as STL and 3MF are, so neighbouring faces
/// share their edge points and the file opens again as a closed solid. Each
/// corner keeps the normal it had, so edges between faces stay sharp. Gives how
/// many vertices and normals it wrote, and any topology defect.
fn write_mesh(
  out : StringBuilder,
  mesh : @mesh.Mesh,
  require_closed : Bool?,
  vertex_base : Int32,
  normal_base : Int32,
) -> (Int32, Int32, String?) {
  let eps = weld_distance(bounds_diagonal(mesh.positions))
  // Each welded triangle is tagged with the triangle it came from, for its
  // normals.
  let source = Array::makei(mesh.triangles.length(), k => {
    k.reinterpret_as_uint()
  })
  let (welded, used_eps, note) = match require_closed {
    Some(require_closed) => {
      let w = weld_closed(
        mesh.positions,
        mesh.triangles,
        eps,
        tags=source,
        require_closed~,
        as_f32=false,
      )
      (w.mesh, w.distance, w.note)
    }
    None => {
      let (m, distance) = weld_obj_mesh(mesh, source, eps)
      (m, distance, None)
    }
  }
  for p in welded.positions {
    out.write_string("v \{plain(p.x)} \{plain(p.y)} \{plain(p.z)}\n")
  }
  let written = Map([])
  let faces = StringBuilder()
  for k, t in welded.triangles {
    let name = (i : UInt32) => i.reinterpret_as_int() + vertex_base
    let (a, b, c) = (name(t.0), name(t.1), name(t.2))
    let own = item(mesh.triangles, welded.tags[k])
    let at = (
      item(welded.positions, t.0),
      item(welded.positions, t.1),
      item(welded.positions, t.2),
    )
    guard own is Some(own) &&
      at is (Some(pa), Some(pb), Some(pc)) &&
      corner_normals(mesh, own, [pa, pb, pc], used_eps) is Some(normals) else {
      faces.write_string("f \{a} \{b} \{c}\n")
      continue
    }
    let names = normals.map(n => {
      let key = bits(n)
      match written.get(key) {
        Some(i) => i
        None => {
          let next = normal_base + written.length()
          written[key] = next
          out.write_string("vn \{plain(n.x)} \{plain(n.y)} \{plain(n.z)}\n")
          next
        }
      }
    })
    faces.write_string(
      "f \{a}//\{names[0]} \{b}//\{names[1]} \{c}//\{names[2]}\n",
    )
  }
  out.write_string(faces.to_string())
  (welded.positions.length(), written.length(), note)
}

///|
/// The normals at the corners `at` of a welded piece of triangle `t` of `mesh`
/// (the whole triangle, or a piece of it split where another face's vertex lies
/// on a side): a corner within `eps` of one of `t`'s own corners takes that
/// corner's normal; a point a side was split at takes the normal between the
/// side's ends. `None` when the mesh has no normals there.
fn corner_normals(
  mesh : @mesh.Mesh,
  t : @mesh.Triangle,
  at : Array[@values.Vec3],
  eps : Double,
) -> Array[@values.Vec3]? {
  guard mesh.tri(t) is Some((p0, p1, p2)) else { return None }
  guard (
      item(mesh.normals, t.0),
      item(mesh.normals, t.1),
      item(mesh.normals, t.2),
    )
    is (Some(n0), Some(n1), Some(n2)) else {
    return None
  }
  Some(
    at.map(q => {
      if distance(p0, q) <= eps {
        n0
      } else if distance(p1, q) <= eps {
        n1
      } else if distance(p2, q) <= eps {
        n2
      } else {
        normal_at((p0, p1, p2), (n0, n1, n2), q)
      }
    }),
  )
}

///|
/// The normal at `q` on the triangle with corners `p` and corner normals `n`:
/// the corners' normals weighted by where `q` lies (barycentric), of unit
/// length. The first corner's when the triangle has no area.
fn normal_at(
  p : (@values.Vec3, @values.Vec3, @values.Vec3),
  n : (@values.Vec3, @values.Vec3, @values.Vec3),
  q : @values.Vec3,
) -> @values.Vec3 {
  let e1 = p.1 - p.0
  let e2 = p.2 - p.0
  let d = q - p.0
  let d11 = dot(e1, e1)
  let d12 = dot(e1, e2)
  let d22 = dot(e2, e2)
  let d1 = dot(d, e1)
  let d2 = dot(d, e2)
  let den = d11 * d22 - d12 * d12
  if !(den.abs() > 0.0) {
    return n.0
  }
  let v = (d22 * d1 - d12 * d2) / den
  let w = (d11 * d2 - d12 * d1) / den
  normalized(n.0.scale(1.0 - v - w) + n.1.scale(v) + n.2.scale(w)).unwrap_or(
    n.0,
  )
}

///|
/// The material of each body: its name, safe to write in a material library and
/// unique among the bodies. A body without a colour has no material.
fn material_names(bodies : ArrayView[ObjBody]) -> Array[String?] {
  let taken = Map([])
  let out = []
  for b in bodies {
    if b.color is None {
      out.push(None)
      continue
    }
    let safe = safe_name(b.name)
    let base = if safe.is_empty() { "body" } else { safe }
    let mut name = base
    let mut n = 2
    while taken.contains(name) {
      name = "\{base}_\{n}"
      n += 1
    }
    taken[name] = ()
    out.push(Some(name))
  }
  out
}

///|
/// A name a material library can hold: every character that is not an ASCII
/// letter, a digit or an underscore replaced by one, cut to 64 characters.
fn safe_name(name : String) -> String {
  let out = StringBuilder()
  let mut n = 0
  for c in name {
    if n == 64 {
      break
    }
    let safe = c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_'
    out.write_char(if safe { c } else { '_' })
    n += 1
  }
  out.to_string()
}

///|
/// The diffuse colour of a material: three fractions between 0 and 1, as the
/// OBJ convention writes them.
fn kd(color : Color) -> String {
  let fraction = (v : Float) => {
    let finite : Float = if v.is_nan() || v.is_inf() { 0.0 } else { v }
    three_places(finite.clamp(min=0.0, max=1.0))
  }
  "\{fraction(color.0)} \{fraction(color.1)} \{fraction(color.2)}"
}
