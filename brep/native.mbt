// SolidCraft's native, versioned binary body file, `SCBREP05`: a body's record, its metadata
// and the values it measured about itself, as bounded tagged binary values. Ported from
// solidcore/crates/solidcore-record/src/native.rs. Exact: a decoded record is the encoded
// one, number for number. Checks are structural only.

///|
/// The file's first eight bytes.
pub let magic : Bytes = b"SCBREP05"

///|
/// The most bytes a file may have.
pub const MAX_BYTES : Int32 = 268_435_456

///|
/// The most items in one collection of a file, and faces or edges in one body (`MAX_ITEMS`
/// of the original's `native`; this package's is the record's).
pub const NATIVE_MAX_ITEMS : Int32 = 1_000_000

///|
/// The most values a file may hold.
pub const MAX_VALUES : Int32 = 20_000_000

///|
/// Why a file was refused or could not be written. It shows as `native B-rep: ` and the
/// message.
#derive(Eq, @debug.Debug)
pub(all) suberror NativeError {
  NativeError(String)
}

///|
pub impl Show for NativeError with fn output(self, logger) {
  let NativeError(message) = self
  logger.write_string("native B-rep: ")
  logger.write_string(message)
}

///|
pub extend NativeError with Show::{to_string}

///|
/// One body as saved.
#derive(Eq, @debug.Debug)
pub(all) struct Saved {
  /// The body's record.
  solid : Brep
  /// What it carries: colour, paint, boundaries, face sources, history.
  metadata : Metadata
  /// What it measured about itself.
  runtime : Runtime
}

///|
/// What a body measured about itself that later operations read.
#derive(Eq, @debug.Debug)
pub(all) struct Runtime {
  /// The body's size as stored (0: not measured).
  size : Double
  /// Saved by earlier versions (an orientation mesh's missing-face count); read and ignored.
  coarse_missing : (Double, UInt64)?
}

///|
/// The body as the value a file holds.
pub fn Saved::to_value(self : Saved) -> Value {
  Object({
    "solid": self.solid.value(),
    "metadata": self.metadata.value(),
    "runtime": Object({
      "size": real(self.runtime.size),
      "coarse_missing": maybe(self.runtime.coarse_missing, pair => {
        Array([real(pair.0), UInt(pair.1)])
      }),
    }),
  })
}

///|
/// The body a file's value holds. Not checked: see `check`.
pub fn Saved::from_value(value : Value) -> Saved raise DecodeError {
  let f = value.fields("struct Saved", ["solid", "metadata", "runtime"])
  let r = f.must("runtime").fields("struct Runtime", ["size", "coarse_missing"])
  {
    solid: Brep::read(f.must("solid")),
    metadata: Metadata::read(f.must("metadata")),
    runtime: {
      size: r.must("size").real(),
      coarse_missing: r.maybe("coarse_missing", value => {
        let items = value.fixed(2)
        (items[0].real(), items[1].u64())
      }),
    },
  }
}

///|
/// `saved` as a file: `check_built`, then written. The caps that bound a record from outside
/// the kernel do not refuse it here: a file past `MAX_ITEMS` items is read back when its
/// bytes pay for them.
pub fn encode(saved : Saved) -> Bytes raise NativeError {
  check_built(saved)
  let out = Buffer(capacity=4096)
  out.write_bytesview(magic)
  write_serialized(saved.to_value(), out)
  out.to_bytes()
}

///|
/// A file's body, from bounded untrusted bytes: its size, header, values and structure
/// checked before anything walks it.
pub fn decode(bytes : BytesView) -> Saved raise NativeError {
  if bytes.length() > MAX_BYTES || !bytes.has_prefix(magic) {
    raise NativeError("version or size")
  }
  let (value, rest) = read_value(bytes[8:], Ref(MAX_VALUES))
  if !rest.is_empty() {
    raise NativeError("trailing data")
  }
  check_value(value)
  let saved = Saved::from_value(value) catch {
    e => raise NativeError(e.to_string())
  }
  check_file(saved, bytes.length().to_uint64())
  saved
}

///|
/// The record's structure (`Brep::validate`), metadata agreement and finite metadata and
/// runtime values.
pub fn check(saved : Saved) -> Unit raise NativeError {
  saved.solid.validate() catch {
    e => raise NativeError(e.to_string())
  }
  check_metadata(saved)
}

///|
/// `check` of a body the kernel built (`Brep::validate_built`).
pub fn check_built(saved : Saved) -> Unit raise NativeError {
  saved.solid.validate_built() catch {
    e => raise NativeError(e.to_string())
  }
  check_metadata(saved)
}

///|
/// `check` of a body read from a file of `file_bytes` (`Brep::validate_file`).
pub fn check_file(saved : Saved, file_bytes : UInt64) -> Unit raise NativeError {
  saved.solid.validate_file(file_bytes) catch {
    e => raise NativeError(e.to_string())
  }
  check_metadata(saved)
}

///|
/// From 0 to 1.
fn fraction(x : Float) -> Bool {
  x >= 0.0 && x <= 1.0
}

///|
fn is_colour(c : (Float, Float, Float)) -> Bool {
  fraction(c.0) && fraction(c.1) && fraction(c.2)
}

///|
/// The metadata's agreement with the record and its finite values, and the runtime values.
fn check_metadata(saved : Saved) -> Unit raise NativeError {
  fn require(condition : Bool, message : String) -> Unit raise NativeError {
    if !condition {
      raise NativeError(message)
    }
  }

  let faces = saved.solid.faces.length()
  let edges = saved.solid.edges.length()
  let { size, coarse_missing, } = saved.runtime
  let saved = saved.metadata
  require(saved.version == METADATA_VERSION, "metadata version")
  if saved.face_sources is Some(sources) {
    require(sources.length() == faces, "face source count")
  }
  if saved.history is Some(history) {
    require(
      history.faces.length() == faces &&
      history.edges.length() == edges &&
      history.operands >= 0 &&
      history.operands <= NATIVE_MAX_ITEMS &&
      history.edges.all(e => e.faces.all(f => f >= 0 && f < faces)),
      "history topology",
    )
  }
  if saved.color is Some(c) {
    require(is_colour(c), "colour")
  }
  if saved.paint is Some(paint) {
    require(
      fraction(paint.opacity) &&
      paint.faces.all(p => {
        p.face >= 0 &&
        p.face < faces &&
        fraction(p.opacity) &&
        is_colour(p.color)
      }),
      "face paint",
    )
  }
  require(@values.is_finite(size) && size >= 0.0, "runtime values")
  let finite = (match coarse_missing {
      Some((x, _)) => @values.is_finite(x)
      None => true
    }) &&
    (match saved.boundaries {
      Some(boundaries) => boundaries.all(points => points_finite(points))
      None => true
    }) &&
    (match saved.face_sources {
      Some(sources) =>
        sources.all(source => {
          match source {
            Some(source) => source_finite(source)
            None => true
          }
        })
      None => true
    })
  require(finite, "non-finite metadata")
}

///|
fn plane_finite(plane : @values.Plane) -> Bool {
  points_finite([plane.origin, plane.x, plane.y])
}

///|
fn segment_finite(segment : @values.Seg2) -> Bool {
  match segment {
    Line(a~, b~) => all_finite([a.x, a.y, b.x, b.y])
    Arc(center~, radius~, start~, sweep~) =>
      all_finite([center.x, center.y, radius, start, sweep])
    Cubic(p0~, p1~, p2~, p3~) =>
      all_finite([p0.x, p0.y, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y])
    Conic(a~, apex~, b~, w~) =>
      all_finite([w, a.x, a.y, apex.x, apex.y, b.x, b.y])
    Bezier(points) => points.all(p => all_finite([p.x, p.y]))
  }
}

///|
/// A planar shell has one child, so this walks the chain without recursion or a limit.
fn source_finite(source : FaceSource) -> Bool {
  let mut source = source
  for ;; {
    match source {
      ExtrusionSide(segment~, plane~, ..) =>
        return segment_finite(segment) &&
          (match plane {
            Some(plane) => plane_finite(plane)
            None => true
          })
      CertifiedExtrusionSide(plane~, ..) =>
        return match plane {
          Some(plane) => plane_finite(plane)
          None => true
        }
      ExtrusionCap(region~, plane~, ..) =>
        return plane_finite(plane) &&
          region.loops().all(l => l.segs.all(segment_finite))
      CertifiedExtrusionCap(plane~, ..)
      | CylinderCap(plane~, ..)
      | BoxFace(plane~, ..) => return plane_finite(plane)
      PlanarShell(source=child, plane~, ..) => {
        if !plane_finite(plane) {
          return false
        }
        source = child
      }
      Imported(..) => return true
    }
  }
}

///|
/// A value's nesting, string sizes, numbers and collection sizes within a file's budgets.
pub fn check_value(value : Value) -> Unit raise NativeError {
  value_within(value, 0)
}

///|
fn value_within(value : Value, depth : Int32) -> Unit raise NativeError {
  if depth > MAX_NESTING {
    raise NativeError("nesting")
  }
  match value {
    String(s) =>
      if utf8_length(s) > MAX_STRING {
        raise NativeError("string budget")
      }
    Float(x) => if !sized(x) { raise NativeError("non-finite metadata") }
    Array(items) => {
      if items.length() > NATIVE_MAX_ITEMS {
        raise NativeError("array budget")
      }
      for x in items {
        value_within(x, depth + 1)
      }
    }
    Object(fields) => {
      if fields.length() > NATIVE_MAX_ITEMS {
        raise NativeError("object budget")
      }
      for entry in sorted_entries(fields) {
        if utf8_length(entry.0) > MAX_STRING {
          raise NativeError("string budget")
        }
        value_within(entry.1, depth + 1)
      }
    }
    Null | Bool(_) | UInt(_) | Int(_) => ()
  }
}
