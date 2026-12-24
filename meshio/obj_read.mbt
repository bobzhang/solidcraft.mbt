///|
priv struct Corner {
  vertex : UInt32
  normal : UInt32?
}

///|
priv struct Face {
  corners : (Corner, Corner, Corner)
  smoothing : UInt32
}

///|
/// An object while it is read: its triangles by file vertex, and the fan
/// diagonals (file-vertex pairs) their splits add inside a face.
priv struct Part {
  mut name : String
  faces : Array[Face]
  diagonals : Array[(UInt32, UInt32)]
}

///|
/// Most vertices and triangles we read from one file.
const MAX_OBJ_VERTICES : Int32 = 20_000_000

///|
const MAX_OBJ_TRIANGLES : Int32 = 20_000_000

///|
/// Whether a line is a data line (a vertex, normal, texture coordinate or
/// element) that ends in a backslash, which the format reads as continuing on
/// the next line. A name line is not one: a name may end in a backslash. A
/// backslash inside a comment continues nothing.
fn continues(line : StringView) -> Bool {
  let line = trim_end(before_comment(line))
  line.has_suffix("\\") &&
  words(line) is ["v" | "vn" | "vt" | "vp" | "f" | "l" | "p", ..]
}

///|
/// `first`, a line for which `continues` is true, joined with the lines after it
/// that its backslashes continue, one space where each backslash was.
fn join_continued(first : StringView, rest : Lines) -> String {
  let joined = StringBuilder()
  joined.write_view(trim_end(before_comment(first)).trim_end(chars="\\"))
  while rest.next() is Some(next) {
    joined.write_char(' ')
    let next = trim_end(before_comment(next))
    match next.strip_suffix("\\") {
      Some(more) => joined.write_view(more)
      None => {
        joined.write_view(next)
        break
      }
    }
  }
  joined.to_string()
}

///|
/// The item an OBJ index names among the `count` read so far: from 1 up, or
/// from -1 back.
fn index(token : StringView, count : Int32) -> UInt32? {
  guard parse_integer(token) is Some(value) else { return None }
  let count = count.to_int64()
  if value > count || value < -count || value == 0L {
    return None
  }
  let at = if value < 0L { count + value } else { value - 1L }
  Some(at.to_int().reinterpret_as_uint())
}

///|
/// The numbers among the first three of `rest`.
fn coordinates(rest : ArrayView[StringView]) -> @values.Vec3? {
  let first = rest.clamped_view(end=3)
  if first.filter_map(parse_double) is [x, y, z] {
    Some({ x, y, z, })
  } else {
    None
  }
}

///|
/// The name an `o` or `g` line gives: the rest of the line as written, with its
/// own spacing (`A  B` and `A B` are two names). A `#` in it is part of the name
/// (`o Part #2`, as the writer names a body called that), not a comment; one
/// right after the keyword (`o# note`) leaves no name at all. A tab or other
/// control character becomes a space.
fn object_name(raw : StringView) -> String {
  let line = trim_start(raw)
  if line.length() < 2 || !(line[0] is ('o' | 'g')) || !is_space(line[1]) {
    return ""
  }
  let spaced = without_controls(line.clamped_view(start=2))
  trim_end(trim_start(spaced)).to_owned()
}

///|
fn ordered(a : UInt32, b : UInt32) -> (UInt32, UInt32) {
  if a < b {
    (a, b)
  } else {
    (b, a)
  }
}

///|
/// Split a face into a fan from its first corner.
fn Part::add_face(
  self : Part,
  corners : Array[Corner],
  smoothing : UInt32,
) -> Unit {
  let n = corners.length()
  for k in 1..<(n - 1) {
    self.faces.push({
      corners: (corners[0], corners[k], corners[k + 1]),
      smoothing,
    })
  }
  if n == 3 {
    return
  }
  // The fan's diagonals: the sides it adds inside the polygon, from its first
  // corner to each corner the first triangle does not use. A pair that is a
  // side of the polygon's own perimeter is the outline, not a split's side (a
  // face listing its first corner again, as `f 1 2 3 1` does), so it is left
  // out: marking it would hide a boundary.
  let perimeter = Map([])
  for i in 0..<n {
    let a = corners[i].vertex
    let b = corners[(i + 1) % n].vertex
    if a != b {
      perimeter[ordered(a, b)] = ()
    }
  }
  for k in 2..<(n - 1) {
    let pair = ordered(corners[0].vertex, corners[k].vertex)
    if pair.0 != pair.1 && !perimeter.contains(pair) {
      self.diagonals.push(pair)
    }
  }
}

///|
/// Read a Wavefront OBJ: polygon meshes (`v`, `f` with any of `v`, `v/vt`,
/// `v//vn`, `v/vt/vn`, negative indices counting back), one mesh per object
/// (`o`, else group `g`), and what could not be read. Polygons are split into
/// fans, and the diagonals a split adds inside a face are recorded. Authored
/// corner normals and smoothing groups are kept; texture coordinates and
/// materials are not read. The file is untrusted: counts are capped and bad
/// lines become warnings.
pub fn read_obj(
  bytes : BytesView,
  default_name : String,
) -> (Array[MeshObject], Array[String]) raise IoError {
  let nowhere = @values.vec3(
    @double.not_a_number, @double.not_a_number, @double.not_a_number,
  )
  let verts : Array[@values.Vec3] = []
  let normals : Array[@values.Vec3] = []
  let mut part : Part = { name: default_name, faces: [], diagonals: [], }
  let parts = [part]
  let warnings = []
  let mut bad_lines = 0
  // Elements that are not faces.
  let mut polylines = 0
  let mut points = 0
  let mut free_form = 0
  let mut triangles = 0
  // Face lines read, usable or not.
  let mut face_lines = 0
  let mut named_by_o = false
  let mut smoothing = 0U
  let lines : Lines = { text: @utf8.decode_lossy(bytes), at: 0, }
  while lines.next() is Some(first) {
    let raw : StringView = if continues(first) {
      join_continued(first, lines)
    } else {
      first
    }
    guard words(before_comment(raw)) is [keyword, .. rest] else { continue }
    match keyword {
      "v" => {
        match coordinates(rest) {
          Some(p) if p.is_finite() => verts.push(p)
          _ => {
            // Keep the numbering: later faces count vertices by position.
            verts.push(nowhere)
            bad_lines += 1
          }
        }
        if verts.length() > MAX_OBJ_VERTICES {
          raise Invalid("OBJ with more than \{MAX_OBJ_VERTICES} vertices")
        }
      }
      "vn" => {
        match coordinates(rest) {
          Some(n) if normalized(n) is Some(n) && n.is_finite() =>
            normals.push(n)
          _ => {
            normals.push(nowhere)
            bad_lines += 1
          }
        }
        if normals.length() > MAX_OBJ_VERTICES {
          raise Invalid("OBJ with more than \{MAX_OBJ_VERTICES} normals")
        }
      }
      "s" =>
        smoothing = match rest {
          [] | ["off" | "0", ..] => 0
          ["on", ..] => 1
          [v, ..] => parse_index(v).unwrap_or(0)
        }
      "o" | "g" => {
        let is_o = keyword == "o"
        let name = object_name(raw)
        if name.is_empty() || (!is_o && named_by_o) {
          continue
        }
        if is_o {
          named_by_o = true
        }
        if part.faces.is_empty() {
          // An empty object takes the name instead of starting another.
          part.name = name
        } else {
          part = { name, faces: [], diagonals: [], }
          parts.push(part)
        }
      }
      "f" => {
        face_lines += 1
        match face_corners(rest, verts, normals.length()) {
          Some(corners) => {
            let added = corners.length() - 2
            if added > MAX_OBJ_TRIANGLES - triangles {
              raise Invalid("OBJ with more than \{MAX_OBJ_TRIANGLES} triangles")
            }
            triangles += added
            part.add_face(corners, smoothing)
          }
          None => bad_lines += 1
        }
      }
      "l" => polylines += 1
      "p" => points += 1
      "curv" | "curv2" | "surf" => free_form += 1
      _ => ()
    }
  }
  if bad_lines > 0 {
    warnings.push(
      "\{bad_lines} vertex or face line(s) could not be read and were left out",
    )
  }
  // Only faces make a solid: say what else the file held that was left out.
  for
    left in [
      (polylines, "line (l)"),
      (points, "point (p)"),
      (free_form, "free-form curve or surface (curv, curv2, surf)"),
    ] {
    let (count, what) = left
    if count > 0 {
      warnings.push(
        "\{count} \{what} element(s) are not faces and were left out",
      )
    }
  }
  let out = []
  for part in parts {
    if !part.faces.is_empty() {
      out.push(part.finish(verts, normals))
    }
  }
  if out.is_empty() {
    // Faces that were all left out are not a file without faces: say what was
    // wrong with them.
    raise Invalid(
      if face_lines > 0 && bad_lines > 0 {
        "OBJ has no usable faces: \{bad_lines} vertex, normal or face line(s) could not be read (a coordinate is not a finite number, a normal does not have three numbers, or a face has fewer than three corners or names a vertex the file does not have)"
      } else {
        "OBJ has no faces"
      },
    )
  }
  (out, warnings)
}

///|
/// The corners of a face line; `None` unless there are three or more, each on a
/// finite vertex.
fn face_corners(
  tokens : ArrayView[StringView],
  verts : Array[@values.Vec3],
  normal_count : Int32,
) -> Array[Corner]? {
  let corners = []
  for token in tokens {
    let fields = token.split("/").to_array()
    guard index(fields[0], verts.length()) is Some(vertex) &&
      verts[vertex.reinterpret_as_int()].is_finite() else {
      return None
    }
    // UVs do not replace the saved procedural material mapping.
    let normal = match fields.get(2) {
      Some(v) => index(v, normal_count)
      None => None
    }
    corners.push({ vertex, normal, })
  }
  if corners.length() >= 3 {
    Some(corners)
  } else {
    None
  }
}

///|
/// The object with only its own vertices, and its shading normals where the
/// file gives normals or smoothing groups.
fn Part::finish(
  self : Part,
  verts : Array[@values.Vec3],
  normals : Array[@values.Vec3],
) -> MeshObject raise IoError {
  let own : Map[UInt32, UInt32] = Map([])
  let positions = []
  let rename = (corner : Corner) => {
    match own.get(corner.vertex) {
      Some(i) => i
      None => {
        let next = positions.length().reinterpret_as_uint()
        positions.push(verts[corner.vertex.reinterpret_as_int()])
        own[corner.vertex] = next
        next
      }
    }
  }
  let triangles = self.faces.map(f => {
    let a = rename(f.corners.0)
    let b = rename(f.corners.1)
    let c = rename(f.corners.2)
    (a, b, c)
  })
  let fan_diagonals = self.diagonals.filter_map(pair => {
    match (own.get(pair.0), own.get(pair.1)) {
      (Some(a), Some(b)) => Some((a, b))
      _ => None
    }
  })
  let annotated = self.faces.any(f => {
    f.smoothing != 0 ||
    f.corners.0.normal is Some(_) ||
    f.corners.1.normal is Some(_) ||
    f.corners.2.normal is Some(_)
  })
  let corner_normals = if annotated {
    let shading = @mesh.Mesh::new(positions~, triangles~).crease_corner_normals(
      3.141592653589793,
      groups=self.faces.map(f => f.smoothing),
    ) catch {
      Invalid(message) => raise Invalid(message)
    }
    let authored = (corner : Corner, otherwise : @values.Vec3) => {
      match corner.normal {
        Some(k) if item(normals, k) is Some(n) && n.is_finite() => n
        _ => otherwise
      }
    }
    shading.mapi((i, n) => {
      let (a, b, c) = self.faces[i].corners
      (authored(a, n.0), authored(b, n.1), authored(c, n.2))
    })
  } else {
    []
  }
  MeshObject::new(
    name=self.name,
    positions~,
    triangles~,
    corner_normals~,
    fan_diagonals~,
  )
}
