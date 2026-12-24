///|
/// Why an expression can't be read or evaluated. It shows as
/// `expression: <message>`; [`ExprError::message`] is the message alone, as a
/// parameter's error keeps it.
#derive(Eq, Debug)
pub(all) suberror ExprError {
  ExprError(String)
}

///|
/// The message without the `expression: ` that `to_string` puts before it.
pub fn ExprError::message(self : ExprError) -> String {
  let ExprError(message) = self
  message
}

///|
pub impl Show for ExprError with fn output(self, logger) {
  logger.write_string("expression: ")
  logger.write_string(self.message())
}

///|
pub extend ExprError with Show::{to_string}
