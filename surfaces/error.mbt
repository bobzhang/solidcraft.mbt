// New in this port: this package's errors. The refusals carry the original's texts
// (crates/kernel-solidcore/src/surfaces.rs, checks.rs, surface_trim.rs, surface_extend.rs).

///|
/// Why a surface feature has no result. The input bodies are never touched.
#derive(Eq, @debug.Debug)
pub(all) suberror SurfacesError {
  /// The feature makes no sense as asked, as the original's kernel says it. The original shows
  /// these with `invalid input: ` before them.
  Refused(String)
  /// The feature is refused by the original's document, which shows these as they are.
  Unfit(String)
  /// The original may build this; this package can't build it right, so it doesn't.
  NotCovered(String)
  /// The body given is malformed, or what was built failed its own checks.
  Broken(String)
}

///|
pub impl Show for SurfacesError with fn output(self, logger) {
  match self {
    Refused(s) | Unfit(s) => logger.write_string(s)
    NotCovered(s) => logger.write_string("not supported yet: \{s}")
    Broken(s) => logger.write_string("malformed body: \{s}")
  }
}

///|
pub extend SurfacesError with Show::{to_string}
