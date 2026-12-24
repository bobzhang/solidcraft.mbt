///|
/// Why a spline could not be built or used. (`spline::SplineError`, and
/// `parameter_line::Error`, which has the same three kinds: its text is
/// `message`.)
#derive(Eq, Debug)
pub(all) suberror SplineError {
  /// Malformed input.
  Invalid(String)
  /// Input no spline here represents.
  Unsupported(String)
  /// An explicit storage or work budget was exceeded.
  TooLarge(String)
}

///|
/// The reason without the kind `to_string` puts before it.
pub fn SplineError::message(self : SplineError) -> String {
  match self {
    Invalid(message) | Unsupported(message) | TooLarge(message) => message
  }
}

///|
pub impl Show for SplineError with fn output(self, logger) {
  logger.write_string(
    match self {
      Invalid(message) => "invalid spline: \{message}"
      Unsupported(message) => "not supported yet: \{message}"
      TooLarge(message) => "spline too large: \{message}"
    },
  )
}

///|
pub extend SplineError with Show::{to_string}
