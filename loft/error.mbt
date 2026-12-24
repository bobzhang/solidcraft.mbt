// New in this port: what this package refuses, and why.

///|
/// Why no body was made.
#derive(Eq, @debug.Debug)
pub(all) suberror LoftError {
  /// The input is one the original refuses too, in the original's words.
  Invalid(String)
  /// A step failed, or the result failed a check of this package's own. No body is returned.
  Failed(String)
  /// The original may build this; this port doesn't handle the configuration.
  Unsupported(String)
}

///|
pub fn LoftError::message(self : LoftError) -> String {
  match self {
    Invalid(m) | Failed(m) | Unsupported(m) => m
  }
}

///|
pub impl Show for LoftError with fn output(self, logger) {
  match self {
    Invalid(m) => logger.write_string(m)
    Failed(m) => {
      logger.write_string("loft failed: ")
      logger.write_string(m)
    }
    Unsupported(m) => {
      logger.write_string("not supported: ")
      logger.write_string(m)
    }
  }
}

///|
pub extend LoftError with Show::{to_string}
