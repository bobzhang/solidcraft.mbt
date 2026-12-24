// New in this port: why a file isn't written or read.

///|
/// Why a file was not written, or not read at all.
#derive(Eq, @debug.Debug)
pub(all) suberror StepError {
  /// The original refuses this too.
  Refused(String)
  /// The original may take this; this port doesn't.
  NotCovered(String)
}

///|
/// The reason, in words for a person.
pub fn StepError::message(self : StepError) -> String {
  match self {
    Refused(m) | NotCovered(m) => m
  }
}

///|
pub impl Show for StepError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend StepError with Show::{to_string}
