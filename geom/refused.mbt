///|
/// A computation refused for its input (numbers that are not finite, a map that
/// cannot be formed). Its words are the kernel's for the same refusal.
#derive(Eq, Debug)
pub(all) suberror Refused

///|
pub impl Show for Refused with fn output(_self, logger) {
  logger.write_string("invalid argument")
}

///|
pub extend Refused with Show::{to_string}
