// What `serde` refuses when the original reads a feature (`crates/doc/src/document.rs`),
// as far as the inputs depend on it.

///|
/// Why a feature's inputs can't be told: its type is not known here, or a field on the
/// way to an input is missing or is not what it should be.
#derive(Eq, Debug)
pub(all) suberror InputError {
  InputError(String)
}

///|
pub fn InputError::message(self : InputError) -> String {
  let InputError(message) = self
  message
}

///|
pub impl Show for InputError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend InputError with Show::{to_string}

///|
/// Refuse what is at `at`.
fn[T] refuse(at : Array[Step], why : String) -> T raise InputError {
  let place = StringBuilder()
  for step in at {
    match step {
      Key(name) => {
        if !place.is_empty() {
          place.write_char('.')
        }
        place.write_string(name)
      }
      At(i) => place.write_string("[\{i}]")
    }
  }
  raise InputError(if place.is_empty() { why } else { "\{place}: \{why}" })
}
