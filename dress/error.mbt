// New in this port: what this package refuses, and why.

///|
/// Why no body was made.
#derive(Eq, @debug.Debug)
pub(all) suberror DressError {
  /// The input is one the original refuses too, in the original's words.
  Refused(String)
  /// The original may build this; this port doesn't handle the configuration.
  NotCovered(String)
  /// The result failed a check of this package's own. No body is returned.
  Broken(String)
}

///|
pub impl Show for DressError with fn output(self, logger) {
  match self {
    Refused(m) => logger.write_string(m)
    NotCovered(m) => {
      logger.write_string("not covered: ")
      logger.write_string(m)
    }
    Broken(m) => {
      logger.write_string("the result failed its check: ")
      logger.write_string(m)
    }
  }
}

///|
pub extend DressError with Show::{to_string}
