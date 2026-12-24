///|
/// Why a mesh file could not be read. It shows as its message.
#derive(Eq, Debug)
pub(all) suberror IoError {
  Invalid(String)
}

///|
pub impl Show for IoError with fn output(self, logger) {
  let Invalid(message) = self
  logger.write_string(message)
}

///|
pub extend IoError with Show::{to_string}
