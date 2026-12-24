// Not a port: a new, compact boolean engine for solids whose faces are planes, cylinders,
// cones and spheres. The original's (`solidcore-kernel/src/boolean`, a radial-edge engine
// that carries over SMLib's) is far too large to port; this one is written to give its
// results. This file: why a boolean is refused.

///|
/// Why a boolean gives no body. It never gives a wrong one instead.
#derive(Eq, @debug.Debug)
pub(all) suberror BooleanError {
  /// An operand isn't a closed solid this engine can read: an index past its list, an edge
  /// off its face, an open shell.
  BadOperand(String)
  /// The operands meet in a way this engine doesn't cover; the text says which faces and how.
  NotCovered(String)
  /// The operands meet so nearly that the tolerance decides, and its answers contradict each
  /// other (a part thinner than the tolerance, say).
  Ambiguous(String)
  /// The result failed the engine's own checks, so it isn't given.
  Failed(String)
}

///|
/// The words of the refusal.
pub fn BooleanError::message(self : BooleanError) -> String {
  match self {
    BadOperand(m) => "boolean: the operand can't be used: \{m}"
    NotCovered(m) => "boolean: not covered yet: \{m}"
    Ambiguous(m) => "boolean: the bodies meet within the tolerance: \{m}"
    Failed(m) => "boolean: the result didn't pass its checks: \{m}"
  }
}

///|
pub impl Show for BooleanError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend BooleanError with Show::{to_string}
