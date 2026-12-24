// The refusals of `solidcore-tess/src/lib.rs` this port gives.

///|
/// Why a body isn't tessellated or measured.
#derive(Eq, @debug.Debug)
pub(all) suberror TessError {
  /// The record is not one a mesh can be made of: an index past its list, a
  /// curve that doesn't evaluate.
  Invalid(String)
  /// A face or edge whose geometry this package doesn't cover: `kind` names it
  /// ("blend", "sphere"), `what` says where it is.
  Unsupported(kind~ : String, what~ : String)
  /// A face or edge that should mesh but didn't.
  Failed(String)
}

///|
/// The words of the refusal.
pub fn TessError::message(self : TessError) -> String {
  match self {
    Invalid(m) => "tessellation: \{m}"
    Unsupported(what~, ..) => "not supported yet: tessellation: \{what}"
    Failed(m) => "tessellation: \{m}"
  }
}

///|
pub impl Show for TessError with fn output(self, logger) {
  logger.write_string(self.message())
}
