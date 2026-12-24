// The two kinds of `DocError` (`crates/doc/src/lib.rs`) that reading parameters gives.

///|
/// Why a list of parameters or a text can't be read. It shows as the original's
/// message: one about an expression has `expression: ` before it.
#derive(Eq, Debug)
pub(all) suberror TextError {
  /// About an expression or a text: `DocError::Expr`.
  Expression(String)
  /// About anything else: `DocError::Invalid`.
  Invalid(String)
}

///|
/// The message without the `expression: ` that `to_string` puts before it.
pub fn TextError::message(self : TextError) -> String {
  match self {
    Expression(message) | Invalid(message) => message
  }
}

///|
pub impl Show for TextError with fn output(self, logger) {
  if self is Expression(_) {
    logger.write_string("expression: ")
  }
  logger.write_string(self.message())
}

///|
pub extend TextError with Show::{to_string}
