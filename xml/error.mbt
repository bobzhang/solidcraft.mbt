///|
/// Why a document could not be read, and where in it (bytes from its start). It
/// shows as its message.
#derive(Eq, Debug)
pub(all) suberror XmlError {
  XmlError(String, at~ : Int32)
}

///|
pub impl Show for XmlError with fn output(self, logger) {
  let XmlError(message, ..) = self
  logger.write_string(message)
}

///|
pub extend XmlError with Show::{to_string}

///|
fn[T] fail_at(message : String, at : Int32) -> T raise XmlError {
  raise XmlError(message, at~)
}
