// A mesh as a file of a design's package: `encode_mesh` and `decode_mesh` of
// `crates/io/src/design.rs`. Little-endian: eight letters, how many coordinates, indices and with
// shading how many numbers of it, then the numbers themselves.

///|
const PLAIN : Bytes = b"SCMESH01"

///|
const SHADED : Bytes = b"SCMESH02"

///|
/// The mesh's points, triangles and shading as the package has them. Its name, colour and
/// diagonals are in the design's text.
pub fn Source::pack(self : Source) -> Bytes {
  let out = Buffer(
    capacity=32 + self.points.length() * 24 + self.triangles.length() * 12,
  )
  let count = (n : Int32) => out.write_uint64_le(n.to_uint64())
  let vec = (v : @values.Vec3) => {
    out.write_double_le(v.x)
    out.write_double_le(v.y)
    out.write_double_le(v.z)
  }
  let shaded = !self.shades.is_empty()
  out.write_bytesview(if shaded { SHADED } else { PLAIN })
  count(self.points.length() * 3)
  count(self.triangles.length() * 3)
  if shaded {
    count(self.shades.length() * 9)
  }
  for p in self.points {
    vec(p)
  }
  for t in self.triangles {
    out.write_int_le(t.0)
    out.write_int_le(t.1)
    out.write_int_le(t.2)
  }
  for s in self.shades {
    vec(s.0)
    vec(s.1)
    vec(s.2)
  }
  out.to_bytes()
}

///|
fn word(bytes : BytesView, at : Int32) -> UInt32 {
  bytes[at].to_uint() |
  (bytes[at + 1].to_uint() << 8) |
  (bytes[at + 2].to_uint() << 16) |
  (bytes[at + 3].to_uint() << 24)
}

///|
fn long(bytes : BytesView, at : Int32) -> UInt64 {
  word(bytes, at).to_uint64() | (word(bytes, at + 4).to_uint64() << 32)
}

///|
/// The mesh in a file of a package.
pub fn unpack(
  bytes : BytesView,
  name : String,
  diagonals~ : Array[(Int32, Int32)] = [],
  color? : (Float, Float, Float),
) -> Source raise Refused {
  let size = bytes.length()
  if size < 24 {
    refuse("truncated mesh blob")
  }
  let shaded = bytes[:8] == SHADED[:]
  if !shaded && bytes[:8] != PLAIN[:] {
    refuse("unsupported mesh blob version")
  }
  let start = if shaded { 32 } else { 24 }
  if size < start {
    refuse("truncated mesh blob")
  }
  let bad = "invalid mesh blob lengths"
  let count = (at : Int32) => {
    let n = long(bytes, at)
    if n > size.to_uint64() {
      refuse(bad)
    }
    n.reinterpret_as_int64()
  }
  let numbers = count(8)
  let corners = count(16)
  let shading = if shaded { count(24) } else { 0L }
  if start.to_int64() + numbers * 8 + corners * 4 + shading * 8 !=
    size.to_int64() ||
    numbers % 3 != 0 ||
    corners % 3 != 0 ||
    (shading != 0 && shading != corners * 3) {
    refuse(bad)
  }
  let triangles_at = start + numbers.to_int() * 8
  let shades_at = triangles_at + corners.to_int() * 4
  let vec = (at : Int32) => {
    let number = (at : Int32) => long(bytes, at).reinterpret_as_double()
    @values.vec3(number(at), number(at + 8), number(at + 16))
  }
  let corner = (at : Int32) => word(bytes, at).reinterpret_as_int()
  let made = Source::new(
    name,
    Array::makei(numbers.to_int() / 3, i => vec(start + i * 24)),
    Array::makei(corners.to_int() / 3, i => {
      let at = triangles_at + i * 12
      (corner(at), corner(at + 4), corner(at + 8))
    }),
    shades=Array::makei(shading.to_int() / 9, i => {
      let at = shades_at + i * 72
      (vec(at), vec(at + 24), vec(at + 48))
    }),
    diagonals~,
    color?,
  )
  made.check()
  made
}

///|
/// Refuses numbers that no mesh of a design may have.
fn Source::check(self : Source) -> Unit raise Refused {
  let fits = (p : @values.Vec3) => {
    p.is_finite() &&
    p.x.abs() <= MAX_COORD &&
    p.y.abs() <= MAX_COORD &&
    p.z.abs() <= MAX_COORD
  }
  let here = (i : Int32) => i >= 0 && i < self.points.length()
  let some = (v : @values.Vec3) => {
    v.is_finite() && (v.x != 0 || v.y != 0 || v.z != 0)
  }
  if !self.points.all(fits) ||
    !self.triangles.all(t => here(t.0) && here(t.1) && here(t.2)) ||
    !self.diagonals.all(d => here(d.0) && here(d.1)) ||
    !self.shades.all(s => some(s.0) && some(s.1) && some(s.2)) {
    refuse("invalid mesh coordinates or indices")
  }
}
