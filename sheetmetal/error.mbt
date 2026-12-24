// New in this port: this package's errors. The refusals carry the original's texts
// (crates/doc/src/sheet.rs, sheet_surface_features.rs, sheet_surface_convert.rs, eval_more.rs).

///|
/// Why a sheet metal feature has no result. The sheet given is never touched.
#derive(Eq, @debug.Debug)
pub(all) suberror SheetError {
  /// The feature makes no sense as asked, in the original's words. The original shows these
  /// with `invalid input: ` before them.
  Refused(String)
  /// The original may build this; this package can't build it right, so it doesn't.
  NotCovered(String)
  /// The sheet given is malformed, or what was built failed its own checks.
  Broken(String)
}

///|
pub impl Show for SheetError with fn output(self, logger) {
  match self {
    Refused(s) => logger.write_string(s)
    NotCovered(s) => logger.write_string("not supported yet: \{s}")
    Broken(s) => logger.write_string("malformed sheet: \{s}")
  }
}

///|
pub extend SheetError with Show::{to_string}
