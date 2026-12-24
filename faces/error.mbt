// New in this port: this package's errors. The refusals of a pick carry the original's texts
// (crates/kernel-solidcore/src/delete_face.rs, splitface.rs, offset_backend.rs).

///|
/// Why a face edit has no result. The input body is never touched.
#derive(Eq, @debug.Debug)
pub(all) suberror FacesError {
  /// The edit makes no sense, as the original says it.
  Refused(String)
  /// The edit isn't one this package can build right.
  Unsupported(String)
  /// The body given is malformed, or what was built failed its own checks.
  Broken(String)
}

///|
pub impl Show for FacesError with fn output(self, logger) {
  match self {
    Refused(s) => logger.write_string(s)
    Unsupported(s) => logger.write_string("not supported yet: \{s}")
    Broken(s) => logger.write_string("malformed body: \{s}")
  }
}

///|
pub extend FacesError with Show::{to_string}
